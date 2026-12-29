# The Windows package on a real Windows machine: install, use, update, roll back, remove, install again.
# Usage: powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\windows\package.ps1 -Zip PATH [-NextZip PATH]
#        (and the same with pwsh). Needs Git for Windows. Without -NextZip the update checks are skipped.
# Everything goes into a throwaway folder and a test registry key: AGENT_KIT_ENV_KEY names the key that
# install.ps1 uses in place of HKCU:\Environment. ASCII only and Windows PowerShell 5.1 syntax.
param(
    [Parameter(Mandatory = $true)][string]$Zip,
    [string]$NextZip = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$script:Failures = 0
$script:ChildSeconds = 240
$script:HookSeconds = 60
$script:KillWaitSeconds = 120
$script:PollMs = 100
$script:ExpandKind = [Microsoft.Win32.RegistryValueKind]::ExpandString
$script:RawOption = [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
$script:Utf8 = New-Object System.Text.UTF8Encoding $false
$script:HostExe = (Get-Process -Id $PID).Path
$script:Token = 'SECRET-TOKEN-7f3a'

function Check([string]$Label, $Condition, [string]$Detail = '') {
    if ($Condition) {
        Write-Host "ok   $Label"
    } else {
        $script:Failures++
        if ($Detail.Length -gt 1500) { $Detail = $Detail.Substring($Detail.Length - 1500) }
        Write-Host "FAIL $Label $Detail"
    }
}

# One section that throws is one failure; the sections after it still run.
function Section([string]$Name, [scriptblock]$Body) {
    Write-Host "== $Name"
    try { & $Body } catch { Check "$Name ran to its end" $false ("$_ " + $_.InvocationInfo.PositionMessage) }
}

function ConvertTo-Argument([string]$Value) {
    if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
    $escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
    $escaped = [regex]::Replace($escaped, '(\\+)$', '$1$1')
    return '"' + $escaped + '"'
}

function New-StartInfo([string]$File, [string[]]$Arguments) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $File
    $info.Arguments = (($Arguments | ForEach-Object { ConvertTo-Argument $_ }) -join ' ')
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = $script:Utf8
    $info.StandardErrorEncoding = $script:Utf8
    $info.WorkingDirectory = $script:Root
    # pwsh's module path breaks a Windows PowerShell child.
    if ($PSVersionTable.PSEdition -eq 'Core' -and $File -match 'powershell(\.exe)?$') {
        $info.EnvironmentVariables.Remove('PSModulePath')
    }
    return $info
}

# Runs a program with a time limit. Returns Code and Text (stdout and stderr).
function Invoke-Child([string]$File, [string[]]$Arguments, [string]$StdIn = '', [int]$Seconds = 0) {
    if ($Seconds -eq 0) { $Seconds = $script:ChildSeconds }
    $process = [System.Diagnostics.Process]::Start((New-StartInfo $File $Arguments))
    $out = $process.StandardOutput.ReadToEndAsync()
    $err = $process.StandardError.ReadToEndAsync()
    if ($StdIn.Length -gt 0) {
        $bytes = $script:Utf8.GetBytes($StdIn)
        $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $process.StandardInput.BaseStream.Flush()
    }
    $process.StandardInput.Close()
    if (-not $process.WaitForExit($Seconds * 1000)) {
        Stop-Tree $process.Id
        return New-Object psobject -Property @{ Code = -1; Text = "timed out after $Seconds s" }
    }
    # A process the child left behind may hold the pipes open.
    $text = ''
    if ($out.Wait(10000)) { $text += $out.Result }
    if ($err.Wait(10000)) { $text += $err.Result }
    return New-Object psobject -Property @{ Code = $process.ExitCode; Text = $text }
}

# Stops a process this test started, with its children and anything that names the test folder.
function Stop-Tree([int]$Id) {
    cmd.exe /c "taskkill /T /F /PID $Id >nul 2>&1"
    $mine = Get-CimInstance Win32_Process | Where-Object {
        $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.Contains($script:RootName)
    }
    foreach ($item in $mine) { Stop-Process -Id $item.ProcessId -Force -ErrorAction SilentlyContinue }
}

# A command line as a person types it in PowerShell, in a new shell of the same edition.
function Invoke-Typed([string]$Command, [string[]]$Arguments) {
    $line = "& '" + $Command.Replace("'", "''") + "'"
    foreach ($argument in $Arguments) { $line += " '" + $argument.Replace("'", "''") + "'" }
    $code = "`$ProgressPreference = 'SilentlyContinue'; try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding `$false } catch { }; $line; exit `$LASTEXITCODE"
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($code))
    return Invoke-Child $script:HostExe @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded)
}

function Invoke-Kit([string[]]$Arguments) { return Invoke-Typed $script:KitCmd $Arguments }

function Get-InstallArguments([string]$Folder, [string[]]$Arguments) {
    return @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Folder 'install.ps1')) + $Arguments
}

function Invoke-Install([string]$Folder, [string[]]$Arguments) {
    return Invoke-Child $script:HostExe (Get-InstallArguments $Folder $Arguments)
}

function Get-Hash([string]$Path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try { return [BitConverter]::ToString($sha.ComputeHash($stream)) } finally { $stream.Dispose() }
    } finally { $sha.Dispose() }
}

# One line per file, folder and link under a folder. Links are never followed.
function Get-Snapshot([string]$Folder, [string]$Skip = '') {
    $lines = @()
    if (-not (Test-Path -LiteralPath $Folder)) { return 'absent' }
    foreach ($item in (Get-ChildItem -LiteralPath $Folder -Force | Sort-Object Name)) {
        if ($Skip -ne '' -and $item.Name -match $Skip) { continue }
        if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            $lines += "$($item.FullName) link"
        } elseif ($item.PSIsContainer) {
            $lines += "$($item.FullName) folder"
            $lines += Get-Snapshot $item.FullName $Skip
        } else {
            $lines += "$($item.FullName) $(Get-Hash $item.FullName)"
        }
    }
    return ($lines -join "`n")
}

# Windows itself writes caches under these names while a shell runs.
function Get-MachineSnapshot { return Get-Snapshot $script:UserDir '^(AppData|Microsoft|\.cache)$' }
function Get-LocalSnapshot { return Get-Snapshot $script:LocalDir '^(Microsoft|Temp)$' }

function Get-UserPath([string]$SubKey) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($SubKey)
    if ($null -eq $key) { return New-Object psobject -Property @{ Value = $null; Kind = 'none' } }
    try {
        $value = $key.GetValue('Path', $null, $script:RawOption)
        $kind = 'none'
        if ($null -ne $value) { $kind = [string]$key.GetValueKind('Path') }
        return New-Object psobject -Property @{ Value = $value; Kind = $kind }
    } finally { $key.Close() }
}

# The test key's Path holds the original entries byte for byte, plus exactly one entry for the kit's bin folder.
function Test-PathAddedOnce([string]$Label) {
    $now = Get-UserPath $script:TestSubKey
    Check "$Label the Path value stays REG_EXPAND_SZ" ($now.Kind -eq 'ExpandString') "kind is $($now.Kind)"
    $entries = @([string]$now.Value -split ';')
    $mine = @($entries | Where-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') -ieq $script:BinDir })
    $others = @($entries | Where-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') -ine $script:BinDir -and $_ -ne '' })
    Check "$Label the kit's bin folder is on the Path once" ($mine.Count -eq 1) "Path is $($now.Value)"
    Check "$Label every other entry is unchanged" (($others -join ';') -ceq $script:OriginalPath) "Path is $($now.Value)"
}

function Get-Manifest([string]$Folder) {
    return Get-Content -LiteralPath (Join-Path $Folder '.agent-kit\manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
}

# The kit's guard command in codex-main's hooks.json.
function Get-GuardCommand {
    $hooks = Get-Content -LiteralPath (Join-Path $script:CodexMain 'hooks.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($group in @($hooks.hooks.PreToolUse)) {
        foreach ($hook in @($group.hooks)) {
            if ([string]$hook.command -match 'command-guard') { return [string]$hook.command }
        }
    }
    return ''
}

# Runs the guard as Codex does: the hook's command line in Windows PowerShell, the call as JSON on stdin.
function Invoke-Guard([string]$Command) {
    $payload = @{
        session_id = 'package-test'; cwd = $script:Repo; hook_event_name = 'PreToolUse'
        tool_name = 'Bash'; tool_input = @{ command = $Command }
    } | ConvertTo-Json -Compress
    return Invoke-Child 'powershell.exe' @('-NoProfile', '-NonInteractive', '-Command', (Get-GuardCommand)) $payload $script:HookSeconds
}

function Test-Guard([string]$Label) {
    Check "$Label codex-main has the kit's guard hook" ((Get-GuardCommand) -ne '')
    $denied = Invoke-Guard 'git push origin main'
    Check "$Label the guard refuses git push origin main" ($denied.Text -match '"(permissionDecision|decision)"\s*:\s*"deny"') $denied.Text
    $allowed = Invoke-Guard 'git status'
    Check "$Label the guard lets git status pass" ($allowed.Code -eq 0 -and $allowed.Text -notmatch '"deny"') $allowed.Text
}

function Get-Inspect([string]$Account) {
    $result = Invoke-Kit @('inspect', $Account, '--json')
    $json = $null
    try {
        $start = $result.Text.IndexOf('{')
        $end = $result.Text.LastIndexOf('}')
        $json = $result.Text.Substring($start, $end - $start + 1) | ConvertFrom-Json
    } catch { }
    return New-Object psobject -Property @{ Code = $result.Code; Text = $result.Text; Json = $json }
}

function Test-Account([string]$Label, [string]$Version) {
    $list = Invoke-Kit @('accounts')
    Check "$Label agent-kit.cmd accounts lists codex-main" ($list.Code -eq 0 -and $list.Text -match 'codex-main') $list.Text
    $inspect = Get-Inspect 'codex-main'
    Check "$Label inspect codex-main --json answers" ($inspect.Code -eq 0 -and $null -ne $inspect.Json) $inspect.Text
    Check "$Label inspect shows version $Version" ($null -ne $inspect.Json -and $inspect.Json.version -eq $Version) $inspect.Text
    Check "$Label inspect shows the hook" ($null -ne $inspect.Json -and ($inspect.Json.hook -eq $true -or $inspect.Json.hook -eq 'yes')) $inspect.Text
}

function Expand-Package([string]$Archive, [string]$Name) {
    $folder = Join-Path $script:Root $Name
    Expand-Archive -LiteralPath $Archive -DestinationPath $folder -Force
    return $folder
}

function Get-PackageVersion([string]$Folder) {
    return (Get-Content -LiteralPath (Join-Path $Folder 'PACKAGE.json') -Raw | ConvertFrom-Json).version
}

function Write-Text([string]$Path, [string]$Text) {
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    [System.IO.File]::WriteAllText($Path, $Text, $script:Utf8)
}

# Rules and hooks of the person's own, there before the kit.
function Add-OwnFiles([string]$Folder, [string]$HooksFile) {
    Write-Text (Join-Path $Folder 'rules\mine.rules') "# my own rule`n"
    Write-Text (Join-Path $Folder $HooksFile) '{"env":{"MINE":"1"},"hooks":{"PreToolUse":[{"matcher":"Read","hooks":[{"type":"command","command":"echo my-own-hook"}]}]}}'
}

function Test-OwnFiles([string]$Label, [string]$Folder, [string]$HooksFile) {
    $rule = Join-Path $Folder 'rules\mine.rules'
    Check "$Label own rules file is unchanged" ((Test-Path -LiteralPath $rule) -and ([System.IO.File]::ReadAllText($rule) -eq "# my own rule`n"))
    $hooks = Join-Path $Folder $HooksFile
    Check "$Label own hook is still there" ((Test-Path -LiteralPath $hooks) -and ([System.IO.File]::ReadAllText($hooks) -match 'echo my-own-hook'))
}

# ----------------------------------------------------------------------------------------------------------------------
function Main {
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $zipPath = (Resolve-Path -LiteralPath $Zip).Path
    $nextPath = ''
    if ($NextZip -ne '') { $nextPath = (Resolve-Path -LiteralPath $NextZip).Path }

    $number = Get-Random -Maximum 1000000
    $accent = [string][char]0x00E9
    $script:RootName = "ak t$accent $number"
    $script:Root = Join-Path ([System.IO.Path]::GetTempPath()) $script:RootName
    $script:UserDir = Join-Path $script:Root "Jos$accent User"
    $script:LocalDir = Join-Path $script:UserDir 'AppData\Local'
    $script:BinDir = Join-Path $script:LocalDir 'Programs\agent-kit\bin'
    $script:KitCmd = Join-Path $script:BinDir 'agent-kit.cmd'
    $script:DataDir = Join-Path $script:UserDir '.local\share\agent-kit'
    $script:PackageCopy = Join-Path $script:LocalDir 'agent-kit\package\agent-kit.bundle'
    $script:CodexMain = Join-Path $script:UserDir '.codex-main'
    $script:ClaudeWork = Join-Path $script:UserDir '.claude-work'
    $script:Repo = Join-Path $script:Root 'a repo'
    $script:TestSubKey = "Software\agent-kit-test-$number"
    $script:OriginalPath = '%SystemRoot%\ak-test-entry;C:\Some Folder\bin;%USERPROFILE%\tools'
    $realBefore = Get-UserPath 'Environment'
    $savedEnv = @{}
    foreach ($name in 'USERPROFILE', 'LOCALAPPDATA', 'APPDATA', 'HOMEDRIVE', 'HOMEPATH', 'HOME', 'PATH', 'AGENT_KIT_ENV_KEY', 'CLAUDE_CONFIG_DIR', 'CODEX_HOME', 'AGENT_KIT_TOOLS', 'AGENT_KIT_JQ', 'AGENT_KIT_OS') {
        $savedEnv[$name] = [Environment]::GetEnvironmentVariable($name)
    }

    try {
        foreach ($folder in $script:UserDir, $script:LocalDir, (Join-Path $script:UserDir 'AppData\Roaming'), $script:Repo) {
            [void][System.IO.Directory]::CreateDirectory($folder)
        }
        # Both commands of an npm install: the .cmd for Windows shells, the sh script for Git Bash.
        $stubs = Join-Path $script:Root 'stubs'
        foreach ($tool in 'claude', 'codex') {
            Write-Text (Join-Path $stubs "$tool.cmd") "@echo off`r`necho STUB $tool %*`r`n"
            Write-Text (Join-Path $stubs $tool) "#!/bin/sh`necho STUB $tool `"`$@`"`n"
        }

        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($script:TestSubKey)
        $key.SetValue('Path', $script:OriginalPath, $script:ExpandKind)
        $key.Close()

        $env:USERPROFILE = $script:UserDir
        $env:LOCALAPPDATA = $script:LocalDir
        $env:APPDATA = Join-Path $script:UserDir 'AppData\Roaming'
        $env:HOMEDRIVE = $script:UserDir.Substring(0, 2)
        $env:HOMEPATH = $script:UserDir.Substring(2)
        $env:AGENT_KIT_ENV_KEY = "HKCU:\$($script:TestSubKey)"
        $env:PATH = "$stubs;$env:PATH"
        foreach ($name in 'HOME', 'CLAUDE_CONFIG_DIR', 'CODEX_HOME', 'AGENT_KIT_TOOLS', 'AGENT_KIT_JQ', 'AGENT_KIT_OS') {
            [Environment]::SetEnvironmentVariable($name, $null)
        }

        [void](Invoke-Child 'git.exe' @('-C', $script:Repo, 'init', '-q'))
        [void](Invoke-Child 'git.exe' @('-C', $script:Repo, 'symbolic-ref', 'HEAD', 'refs/heads/main'))
        [void](Invoke-Child 'git.exe' @('-C', $script:Repo, '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', 'commit', '-q', '--allow-empty', '-m', 'first'))

        $pkg = Expand-Package $zipPath 'package one'
        $version = Get-PackageVersion $pkg
        Add-OwnFiles $script:CodexMain 'hooks.json'
        Write-Text (Join-Path $script:CodexMain 'auth.json') "{`"token`":`"$($script:Token)`"}"

        Section 'dry run' {
            $before = (Get-MachineSnapshot) + (Get-LocalSnapshot)
            $result = Invoke-Install $pkg @('-Tools', 'codex', '-DryRun', '-Yes')
            Check 'dry run exits 0' ($result.Code -eq 0) $result.Text
            Check 'dry run writes no file' (((Get-MachineSnapshot) + (Get-LocalSnapshot)) -ceq $before) $result.Text
            Check 'dry run leaves the Path value' ((Get-UserPath $script:TestSubKey).Value -ceq $script:OriginalPath)
        }

        Section 'tampered package' {
            foreach ($case in 'changed', 'unlisted', 'missing') {
                $bad = Expand-Package $zipPath "bad $case"
                if ($case -eq 'changed') { [System.IO.File]::AppendAllText((Join-Path $bad 'agent-kit.bundle'), 'x') }
                if ($case -eq 'unlisted') { Write-Text (Join-Path $bad 'extra.txt') 'extra' }
                if ($case -eq 'missing') { Remove-Item -LiteralPath (Join-Path $bad 'README-WINDOWS.txt') }
                $before = (Get-MachineSnapshot) + (Get-LocalSnapshot)
                $result = Invoke-Install $bad @('-Tools', 'codex', '-Yes')
                Check "a package with a $case file is refused" ($result.Code -gt 0) $result.Text
                Check "a package with a $case file: nothing is written" (((Get-MachineSnapshot) + (Get-LocalSnapshot)) -ceq $before -and (Get-UserPath $script:TestSubKey).Value -ceq $script:OriginalPath) $result.Text
            }
        }

        Section 'another project in the folder' {
            $foreign = Join-Path $script:DataDir 'source'
            Write-Text (Join-Path $foreign 'mine.txt') 'my own work'
            Write-Text (Join-Path $script:DataDir 'releases\mine.txt') 'my own work'
            [void](Invoke-Child 'git.exe' @('-C', $foreign, 'init', '-q'))
            [void](Invoke-Child 'git.exe' @('-C', $foreign, 'remote', 'add', 'origin', 'https://example.invalid/mine.git'))
            $before = Get-Snapshot $foreign
            $result = Invoke-Install $pkg @('-Tools', 'codex', '-Yes')
            Check 'install refuses a folder that is another project' ($result.Code -gt 0 -and $result.Text -match "not the kit's download") $result.Text
            Check 'install leaves the other project as it was' ((Get-Snapshot $foreign) -ceq $before)
            $result = Invoke-Install $pkg @('-Remove', '-Yes')
            Check '-Remove without a record exits 0' ($result.Code -eq 0) $result.Text
            Check '-Remove leaves the other project as it was' ((Get-Snapshot $foreign) -ceq $before) $result.Text
            Check '-Remove leaves foreign files in releases' (Test-Path -LiteralPath (Join-Path $script:DataDir 'releases\mine.txt')) $result.Text
            cmd.exe /c "rmdir /s /q `"$($script:DataDir)`" >nul 2>&1"
        }

        Section 'clean install' {
            $result = Invoke-Install $pkg @('-Tools', 'codex', '-Yes')
            Check 'clean install exits 0' ($result.Code -eq 0) $result.Text
            Check 'agent-kit.cmd is there' (Test-Path -LiteralPath $script:KitCmd) $result.Text
            Check 'the package copy is there' (Test-Path -LiteralPath $script:PackageCopy)
            Check 'the source clone is there' (Test-Path -LiteralPath (Join-Path $script:DataDir 'source\agent-kit'))
            Check 'the install record is there' (Test-Path -LiteralPath (Join-Path $script:LocalDir 'agent-kit\install.json'))
            Check 'the brain is there' (Test-Path -LiteralPath (Join-Path $script:UserDir 'brain'))
            Test-PathAddedOnce 'after install:'
            Test-OwnFiles 'after install:' $script:CodexMain 'hooks.json'
        }

        Section 'commands from PowerShell' {
            Test-Account 'installed:' $version
            $inspect = Get-Inspect 'codex-main'
            $json = $inspect.Json
            Check 'inspect shows the profile folder in Windows form' ($null -ne $json -and $json.profile -ieq $script:CodexMain) $inspect.Text
            Check 'inspect shows the brain' ($null -ne $json -and ($json.brain -eq $true -or $json.brain -eq 'yes')) $inspect.Text
            Check 'inspect shows the T3 Code setting' ($null -ne $json -and $json.t3.field -eq 'Config folder' -and $json.t3.value -ieq $script:CodexMain) $inspect.Text
            Check 'inspect shows no token' ($inspect.Text -notmatch $script:Token)
            $started = Invoke-Kit @('codex-main', 'hello')
            Check 'agent-kit codex-main starts the tool' ($started.Code -eq 0 -and $started.Text -match 'STUB codex') $started.Text
        }

        Section 'the guard hook' { Test-Guard 'installed:' }

        Section 'second install' {
            $files = @((Join-Path $script:UserDir 'brain'), (Join-Path $script:UserDir '.config\agent-kit'), $script:BinDir)
            $take = {
                $all = @($files | ForEach-Object { Get-Snapshot $_ })
                $all += Get-Snapshot $script:CodexMain '^\.agent-kit$'
                $manifest = Get-Manifest $script:CodexMain
                $all += [string]$manifest.release
                $all += [string](Get-UserPath $script:TestSubKey).Value
                $all -join "`n"
            }
            $before = & $take
            $result = Invoke-Install $pkg @('-Tools', 'codex', '-Yes')
            Check 'second install exits 0' ($result.Code -eq 0) $result.Text
            Check 'second install changes nothing' ((& $take) -ceq $before) $result.Text
            Test-PathAddedOnce 'after the second install:'
        }

        Section 'second account' {
            Add-OwnFiles $script:ClaudeWork 'settings.json'
            $result = Invoke-Kit @('add', 'claude-work', '--no-brain')
            Check 'add claude-work exits 0' ($result.Code -eq 0) $result.Text
            $list = Invoke-Kit @('accounts')
            Check 'both accounts are listed' ($list.Text -match 'codex-main' -and $list.Text -match 'claude-work') $list.Text
            Test-OwnFiles 'second account:' $script:ClaudeWork 'settings.json'
            $settings = [System.IO.File]::ReadAllText((Join-Path $script:ClaudeWork 'settings.json'))
            Check 'own setting survives' ($settings -match '"MINE"')
            Check 'claude-work has the kit hooks' ($settings -match 'command-guard|merge-word|push-guard')
            Write-Text (Join-Path $script:ClaudeWork '.credentials.json') "{`"token`":`"$($script:Token)`"}"
        }

        if ($nextPath -eq '') {
            Write-Host 'skip update, rollback and interrupted update: no -NextZip'
        } else {
            $nextPkg = Expand-Package $nextPath 'package two'
            $next = Get-PackageVersion $nextPkg

            Section 'interrupted update' {
                $releases = Join-Path $script:DataDir 'releases'
                $seen = @(Get-ChildItem -LiteralPath $releases -Force).Count
                $pending = Join-Path $script:CodexMain '.agent-kit\manifest.pending'
                $info = New-StartInfo $script:HostExe (Get-InstallArguments $nextPkg @('-Tools', 'codex', '-Yes'))
                $process = [System.Diagnostics.Process]::Start($info)
                $out = $process.StandardOutput.ReadToEndAsync()
                $err = $process.StandardError.ReadToEndAsync()
                $process.StandardInput.Close()
                $limit = [System.Diagnostics.Stopwatch]::StartNew()
                # Kill it once it has started on the new release.
                while (-not $process.HasExited -and $limit.Elapsed.TotalSeconds -lt $script:KillWaitSeconds) {
                    if (@(Get-ChildItem -LiteralPath $releases -Force).Count -gt $seen -or (Test-Path -LiteralPath $pending)) { break }
                    Start-Sleep -Milliseconds $script:PollMs
                }
                $running = -not $process.HasExited
                Stop-Tree $process.Id
                [void]$process.WaitForExit(10000)
                Check 'the update was killed before it finished' $running
                $list = Invoke-Kit @('accounts')
                Check 'after the kill the command still works' ($list.Code -eq 0 -and $list.Text -match 'codex-main') $list.Text
                Test-Guard 'after the kill:'
                $result = Invoke-Install $nextPkg @('-Tools', 'codex', '-Yes')
                Check 'running the update again exits 0' ($result.Code -eq 0) $result.Text
            }

            Section 'update' {
                Test-Account 'updated:' $next
                Check 'the manifest remembers the previous release' ((Get-Manifest $script:CodexMain).previous_release -eq $version)
                Check 'claude-work moved too' ((Get-Manifest $script:ClaudeWork).release -eq $next)
                Test-PathAddedOnce 'after the update:'
                Test-OwnFiles 'updated:' $script:CodexMain 'hooks.json'
                Test-Guard 'updated:'
            }

            Section 'rollback' {
                # The bash.exe the installer chose is the first quoted word of the hook command.
                $bash = [regex]::Match((Get-GuardCommand), "'([^']+bash\.exe)'").Groups[1].Value
                Check 'the hook command names bash.exe by full path' ($bash -ne '' -and (Test-Path -LiteralPath $bash)) (Get-GuardCommand)
                $run = Join-Path $script:DataDir 'source\kit\bin\windows\run'
                $result = Invoke-Typed $bash @($run, 'update', '--profile', $script:CodexMain, '--rollback')
                Check 'rollback exits 0' ($result.Code -eq 0) $result.Text
                Test-Account 'rolled back:' $version
                Test-Guard 'rolled back:'
                $result = Invoke-Kit @('update')
                Check 'agent-kit update goes forward again' ($result.Code -eq 0) $result.Text
                Test-Account 'updated again:' $next
            }
        }

        $last = $pkg
        if ($nextPath -ne '') { $last = Join-Path $script:Root 'package two' }

        Section 'remove' {
            $cmdBefore = Get-Snapshot $script:BinDir
            $result = Invoke-Install $last @('-Remove', '-Yes')
            Check '-Remove is refused while accounts exist' ($result.Code -gt 0 -and $result.Text -match 'agent-kit remove') $result.Text
            Check '-Remove refused: the command is untouched' ((Get-Snapshot $script:BinDir) -ceq $cmdBefore)
            Test-PathAddedOnce 'after the refused -Remove:'

            $result = Invoke-Kit @('remove', 'codex-main')
            Check 'agent-kit remove codex-main exits 0' ($result.Code -eq 0) $result.Text
            $list = Invoke-Kit @('accounts')
            $connected = ($list.Text -split 'Not connected:')[0]   # its folder stays, so the second list names it
            Check 'only codex-main is removed' ($connected -notmatch 'codex-main' -and $connected -match 'claude-work') $list.Text
            $result = Invoke-Kit @('remove')
            Check 'remove all exits 0' ($result.Code -eq 0) $result.Text
            $list = Invoke-Kit @('accounts')
            Check 'no account is left' ($list.Code -eq 0 -and $list.Text -match 'no accounts yet') $list.Text

            $result = Invoke-Install $last @('-Remove', '-Yes')
            Check '-Remove exits 0' ($result.Code -eq 0) $result.Text
            $now = Get-UserPath $script:TestSubKey
            Check 'the Path value is back to its original bytes' ($now.Value -ceq $script:OriginalPath -and $now.Kind -eq 'ExpandString') "Path is $($now.Value) ($($now.Kind))"
            foreach ($gone in $script:KitCmd, $script:PackageCopy, (Join-Path $script:LocalDir 'agent-kit\tools\jq.exe'), (Join-Path $script:DataDir 'source'), (Join-Path $script:DataDir 'releases')) {
                Check "removed: $($gone.Substring($script:UserDir.Length))" (-not (Test-Path -LiteralPath $gone))
            }
            Check 'the brain stays' (Test-Path -LiteralPath (Join-Path $script:UserDir 'brain\taste.md'))
            Check 'the codex login file stays' (Test-Path -LiteralPath (Join-Path $script:CodexMain 'auth.json'))
            Check 'the claude login file stays' (Test-Path -LiteralPath (Join-Path $script:ClaudeWork '.credentials.json'))
            Check 'the settings folder stays' (Test-Path -LiteralPath (Join-Path $script:UserDir '.config\agent-kit'))
            Test-OwnFiles 'removed:' $script:CodexMain 'hooks.json'
            Test-OwnFiles 'removed:' $script:ClaudeWork 'settings.json'
            Check 'the kit guard is out of hooks.json' ((Get-GuardCommand) -eq '')
        }

        Section 'reinstall' {
            $result = Invoke-Install $pkg @('-Tools', 'codex', '-Yes')
            Check 'reinstall exits 0' ($result.Code -eq 0) $result.Text
            Test-PathAddedOnce 'after reinstall:'
            Test-Account 'reinstalled:' $version
            Test-Guard 'reinstalled:'
        }
    } finally {
        $realNow = Get-UserPath 'Environment'
        Check 'the real user Path was never touched' ($realNow.Value -ceq $realBefore.Value) "now $($realNow.Value)"
        if ($realNow.Value -cne $realBefore.Value -and $null -ne $realBefore.Value) {
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
            $key.SetValue('Path', $realBefore.Value, [Microsoft.Win32.RegistryValueKind]$realBefore.Kind)
            $key.Close()
        }
        foreach ($name in $savedEnv.Keys) { [Environment]::SetEnvironmentVariable($name, $savedEnv[$name]) }
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($script:TestSubKey, $false)
        # rmdir removes a junction itself and not what it points at, and takes read-only files.
        cmd.exe /c "rmdir /s /q `"$($script:Root)`" >nul 2>&1"
        Check 'the throwaway folder is removed' (-not (Test-Path -LiteralPath $script:Root))
        Write-Host ("{0} failed, {1:N0} s" -f $script:Failures, $clock.Elapsed.TotalSeconds)
    }
    if ($script:Failures -gt 0) { exit 1 }
    exit 0
}

Main
