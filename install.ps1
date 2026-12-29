# Installs agent-kit for one Windows user. No administrator rights. Works in Windows PowerShell 5.1 and PowerShell 7.
#
# Usage: powershell -ExecutionPolicy Bypass -File .\install.ps1 [-Package DIR | -Repo URL] [-Tools "claude codex"]
#          [-DryRun] [-Yes] [-NoSetup] [-Remove]
#   -Package DIR  the extracted Windows package; the default is the folder of this script when it holds one.
#                 The package is agent-kit-VERSION-windows.zip, under Assets of
#                 https://github.com/AI-Crew-team/agent-kit/releases/latest
#   -Repo URL     download from GitHub instead, when there is no package
#   -Tools LIST   set these tools up without asking: every settings folder each one uses, or a new account
#   -DryRun       print the plan and write nothing
#   -Yes          do not ask before writing
#   -NoSetup      install the command only
#   -Remove       remove the command and the download; settings, brain and tool folders stay
# This file is ASCII only: Windows PowerShell reads a script without a byte order mark in the local code page.
param(
    [string]$Package = '',
    [string]$Repo = '',
    [string]$Tools = '',
    [switch]$DryRun,
    [switch]$Yes,
    [switch]$Remove,
    [switch]$NoSetup
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:PackageFolder = $Package
$script:RepoUrl = $Repo
$script:ToolList = $Tools
$script:OnlyPlan = [bool]$DryRun
$script:Confirmed = [bool]$Yes
$script:Removing = [bool]$Remove
$script:SkipSetup = [bool]$NoSetup
$script:ScriptFolder = $PSScriptRoot
$script:NativeExit = 0

$script:DefaultRepo = 'https://github.com/AI-Crew-team/agent-kit.git'
$script:BundleName = 'agent-kit.bundle'
$script:SumsName = 'SHA256SUMS'
$script:InfoName = 'PACKAGE.json'
$script:JqName = 'jq.exe'
$script:PackageVersionPattern = '^v\d+\.\d+\.\d+(-rc\d+)?$'
$script:ReleaseVersionPattern = '^v\d+\.\d+\.\d+$'
$script:SumsLinePattern = '^([0-9a-fA-F]{64}) [ *](.+)$'
$script:WindowsMarker = 'kit/bin/windows/run'
$script:GitHint = 'winget install --id Git.Git -e --source winget'
$script:JqHint = 'winget install jqlang.jq'
$script:JqVersionPattern = '^jq-(\d+)\.(\d+)'
$script:JqMajor = 1
$script:JqMinor = 7
# The official jq release that is downloaded when there is no package, and its SHA-256.
$script:JqBaseUrl = 'https://github.com/jqlang/jq/releases/download/jq-1.8.2/'
$script:JqDownloads = @{
    'AMD64' = @{ Name = 'jq-windows-amd64.exe'; Hash = 'a6fc67fedaf9128a3309a1e2ebb8b986aeccf70122ee46d2cb4849e423f0c627' }
    'ARM64' = @{ Name = 'jq-windows-arm64.exe'; Hash = '083b5377392bc57cf27052b6d20a2d927770683bca844632901ff38b4b7b0ac7' }
}
$script:PathValueName = 'Path'
$script:DefaultEnvKey = 'Environment'

function Initialize-Layout {
    if (-not $env:USERPROFILE -or -not $env:LOCALAPPDATA) {
        throw 'USERPROFILE and LOCALAPPDATA must be set'
    }
    $script:UserFolder = $env:USERPROFILE
    $local = $env:LOCALAPPDATA
    $script:DataFolder = [IO.Path]::Combine($script:UserFolder, '.local\share\agent-kit')
    $script:SourceFolder = [IO.Path]::Combine($script:DataFolder, 'source')
    $script:ReleasesFolder = [IO.Path]::Combine($script:DataFolder, 'releases')
    $script:ConfigFolder = [IO.Path]::Combine($script:UserFolder, '.config\agent-kit')
    $script:StateFolder = [IO.Path]::Combine($script:UserFolder, '.local\state\agent-kit')
    $script:AccountsFile = [IO.Path]::Combine($script:ConfigFolder, 'accounts.tsv')
    $script:BrainFolder = [IO.Path]::Combine($script:UserFolder, 'brain')
    $script:LocalFolder = [IO.Path]::Combine($local, 'agent-kit')
    $script:ToolsFolder = [IO.Path]::Combine($script:LocalFolder, 'tools')
    $script:JqPath = [IO.Path]::Combine($script:ToolsFolder, $script:JqName)
    $script:PackageCopyFolder = [IO.Path]::Combine($script:LocalFolder, 'package')
    $script:BundleCopy = [IO.Path]::Combine($script:PackageCopyFolder, $script:BundleName)
    $script:RecordFile = [IO.Path]::Combine($script:LocalFolder, 'install.json')
    $script:ProgramFolder = [IO.Path]::Combine($local, 'Programs\agent-kit')
    $script:BinFolder = [IO.Path]::Combine($script:ProgramFolder, 'bin')
    $script:CommandFile = [IO.Path]::Combine($script:BinFolder, 'agent-kit.cmd')
    $script:EnvKey = $script:DefaultEnvKey
    # For tests: another key under HKCU, as a name or as HKCU:\name.
    if ($env:AGENT_KIT_ENV_KEY) { $script:EnvKey = $env:AGENT_KIT_ENV_KEY -replace '^(HKCU:|HKEY_CURRENT_USER)\\', '' }
}

# Runs a program and leaves its exit code in NativeExit. Its output goes where the caller sends this function's output.
function Invoke-Native {
    param([string]$Program, [string[]]$Arguments)
    $previous = $ErrorActionPreference
    # Windows PowerShell turns a line on standard error into a terminating error under Stop.
    $ErrorActionPreference = 'Continue'
    try {
        & $Program @Arguments
        $script:NativeExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
}

function Invoke-Git {
    param([string[]]$Arguments, [string]$Failure)
    Invoke-Native -Program $script:GitProgram -Arguments $Arguments
    if ($script:NativeExit -ne 0) { throw $Failure }
}

function Get-Field {
    param($Object, [string]$Name, $Default)
    if ($null -eq $Object) { return $Default }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $Default }
    return $property.Value
}

function Get-RegistryText {
    param([string]$Key, [string]$Name)
    $item = Get-ItemProperty -LiteralPath $Key -ErrorAction SilentlyContinue
    return [string](Get-Field -Object $item -Name $Name -Default '')
}

# Git for Windows only. System32\bash.exe is the Linux subsystem and is never used.
function Find-GitForWindows {
    $roots = @()
    foreach ($key in @('HKCU:\Software\GitForWindows', 'HKLM:\Software\GitForWindows', 'HKLM:\Software\WOW6432Node\GitForWindows')) {
        $roots += Get-RegistryText -Key $key -Name 'InstallPath'
    }
    if ($env:ProgramFiles) { $roots += [IO.Path]::Combine($env:ProgramFiles, 'Git') }
    if (${env:ProgramFiles(x86)}) { $roots += [IO.Path]::Combine(${env:ProgramFiles(x86)}, 'Git') }
    $roots += [IO.Path]::Combine($env:LOCALAPPDATA, 'Programs\Git')
    foreach ($root in $roots) {
        if (-not $root) { continue }
        $bash = [IO.Path]::Combine($root, 'bin\bash.exe')
        $git = [IO.Path]::Combine($root, 'cmd\git.exe')
        if ((Test-Path -LiteralPath $bash -PathType Leaf) -and (Test-Path -LiteralPath $git -PathType Leaf)) {
            $script:BashProgram = $bash
            $script:GitProgram = $git
            return
        }
    }
    throw "Git for Windows is missing. Install it with: $($script:GitHint)"
}

function Get-Sha256 {
    param([string]$Path)
    # .NET directly: Get-FileHash is missing when PowerShell 7 started this Windows PowerShell.
    $hasher = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [IO.File]::OpenRead($Path)
        try { $bytes = $hasher.ComputeHash($stream) } finally { $stream.Dispose() }
    } finally {
        $hasher.Dispose()
    }
    return ([BitConverter]::ToString($bytes) -replace '-', '').ToLowerInvariant()
}

# Every file in the package is listed in SHA256SUMS and matches it. Nothing is written before this passes.
function Test-Package {
    param([string]$Folder)
    $root = (Get-Item -LiteralPath $Folder -Force).FullName
    $sums = [IO.Path]::Combine($root, $script:SumsName)
    if (-not (Test-Path -LiteralPath $sums -PathType Leaf)) { throw "the package has no $($script:SumsName): $root" }
    $listed = @{}
    foreach ($line in [IO.File]::ReadAllLines($sums)) {
        if (-not $line.Trim()) { continue }
        $match = [regex]::Match($line, $script:SumsLinePattern)
        if (-not $match.Success) { throw "$($script:SumsName) has a line the installer cannot read" }
        $hash = $match.Groups[1].Value.ToLowerInvariant()
        $name = $match.Groups[2].Value
        if ($name -match '[\\/:]' -or $name -eq '..' -or $listed.ContainsKey($name)) {
            throw "$($script:SumsName) has a bad or repeated file name: $name"
        }
        $listed[$name] = $hash
    }
    foreach ($needed in @($script:BundleName, $script:InfoName)) {
        if (-not $listed.ContainsKey($needed)) { throw "$($script:SumsName) does not list $needed" }
    }
    foreach ($name in $listed.Keys) {
        $file = [IO.Path]::Combine($root, $name)
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "a package file is missing: $name" }
        if ((Get-Sha256 -Path $file) -ne $listed[$name]) { throw "a package file does not match $($script:SumsName): $name" }
    }
    foreach ($file in @(Get-ChildItem -LiteralPath $root -Recurse -Force | Where-Object { -not $_.PSIsContainer })) {
        $name = $file.FullName.Substring($root.Length).TrimStart('\', '/')
        if ($name -ne $script:SumsName -and -not $listed.ContainsKey($name)) {
            throw "the package folder has a file that $($script:SumsName) does not list: $name. Extract the archive into a new, empty folder."
        }
    }
}

# Sets Mode (package or repo), and for a package its folder and version.
function Resolve-Origin {
    if ($script:PackageFolder -and $script:RepoUrl) { throw 'give -Package or -Repo, not both' }
    $folder = $script:PackageFolder
    if (-not $folder -and -not $script:RepoUrl -and $script:ScriptFolder) {
        if (Test-Path -LiteralPath ([IO.Path]::Combine($script:ScriptFolder, $script:BundleName)) -PathType Leaf) {
            $folder = $script:ScriptFolder
        }
    }
    if (-not $folder) {
        $script:Mode = 'repo'
        if (-not $script:RepoUrl) { $script:RepoUrl = $script:DefaultRepo }
        return
    }
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { throw "no such package folder: $folder" }
    $script:Mode = 'package'
    $script:PackageFolder = (Get-Item -LiteralPath $folder -Force).FullName
}

function Read-PackageVersion {
    $file = [IO.Path]::Combine($script:PackageFolder, $script:InfoName)
    $info = [IO.File]::ReadAllText($file) | ConvertFrom-Json
    $version = [string](Get-Field -Object $info -Name 'version' -Default '')
    if ($version -notmatch $script:PackageVersionPattern) { throw "$($script:InfoName) names no version" }
    $script:Version = $version
}

function Test-Jq {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try { $text = [string](Invoke-Native -Program $Path -Arguments @('--version')) } catch { return $false }
    $match = [regex]::Match($text, $script:JqVersionPattern)
    if (-not $match.Success) { return $false }
    $major = [int]$match.Groups[1].Value
    $minor = [int]$match.Groups[2].Value
    return ($major -gt $script:JqMajor) -or ($major -eq $script:JqMajor -and $minor -ge $script:JqMinor)
}

# Sets JqFrom: have (nothing to do), package or download.
function Resolve-Jq {
    if (Test-Jq -Path $script:JqPath) { $script:JqFrom = 'have'; return }
    foreach ($command in @(Get-Command -Name $script:JqName -CommandType Application -ErrorAction SilentlyContinue)) {
        if (Test-Jq -Path $command.Path) { $script:JqFrom = 'have'; return }
    }
    if ($script:Mode -eq 'package') {
        if (Test-Path -LiteralPath ([IO.Path]::Combine($script:PackageFolder, $script:JqName)) -PathType Leaf) {
            $script:JqFrom = 'package'
            return
        }
        throw "jq 1.7 or newer is missing and the package has none. Install it with: $($script:JqHint)"
    }
    $script:JqFrom = 'download'
}

function Get-JqDownload {
    $architecture = $env:PROCESSOR_ARCHITECTURE
    if ($env:PROCESSOR_ARCHITEW6432) { $architecture = $env:PROCESSOR_ARCHITEW6432 }
    if ($architecture -eq 'ARM64') { return $script:JqDownloads['ARM64'] }
    return $script:JqDownloads['AMD64']
}

function New-Folder {
    param([string]$Path)
    [void][IO.Directory]::CreateDirectory($Path)
}

# Moves a finished temporary file over the target in one step, so a run that dies leaves the old file.
function Move-IntoPlace {
    param([string]$Temporary, [string]$Target)
    try {
        [IO.File]::SetAttributes($Temporary, [IO.FileAttributes]::Normal)
        if ([IO.File]::Exists($Target)) {
            [IO.File]::SetAttributes($Target, [IO.FileAttributes]::Normal)
            [IO.File]::Replace($Temporary, $Target, [NullString]::Value)
        } else {
            [IO.File]::Move($Temporary, $Target)
        }
    } catch {
        $reason = $_.Exception.Message
        if ([IO.File]::Exists($Temporary)) { [IO.File]::Delete($Temporary) }
        throw "could not write $Target. Close the programs that use it, then run this again. ($reason)"
    }
}

function Copy-FileSafely {
    param([string]$From, [string]$To)
    if ([IO.File]::Exists($To) -and (Get-Sha256 -Path $From) -eq (Get-Sha256 -Path $To)) { return }
    New-Folder -Path ([IO.Path]::GetDirectoryName($To))
    $temporary = "$To.new-$PID"
    [IO.File]::Copy($From, $temporary, $true)
    Move-IntoPlace -Temporary $temporary -Target $To
}

function Write-TextSafely {
    param([string]$Path, [string]$Text)
    New-Folder -Path ([IO.Path]::GetDirectoryName($Path))
    $temporary = "$Path.new-$PID"
    [IO.File]::WriteAllText($temporary, $Text, (New-Object System.Text.UTF8Encoding($false)))
    Move-IntoPlace -Temporary $temporary -Target $Path
}

function Install-Jq {
    if ($script:JqFrom -eq 'package') {
        Copy-FileSafely -From ([IO.Path]::Combine($script:PackageFolder, $script:JqName)) -To $script:JqPath
        return
    }
    if ($script:JqFrom -ne 'download') { return }
    $download = Get-JqDownload
    New-Folder -Path $script:ToolsFolder
    $temporary = "$($script:JqPath).new-$PID"
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Write-Host 'Downloading jq'
    Invoke-WebRequest -UseBasicParsing -Uri ($script:JqBaseUrl + $download.Name) -OutFile $temporary
    if ((Get-Sha256 -Path $temporary) -ne $download.Hash) {
        [IO.File]::Delete($temporary)
        throw 'the downloaded jq does not match its pinned SHA-256'
    }
    Move-IntoPlace -Temporary $temporary -Target $script:JqPath
}

# Deletes a folder, clearing read-only bits (release copies are read-only). A junction or link is removed as itself,
# so nothing behind it is touched.
function Remove-Entry {
    param($Item)
    $isLink = [bool]($Item.Attributes -band [IO.FileAttributes]::ReparsePoint)
    if ($Item.PSIsContainer) {
        if (-not $isLink) {
            foreach ($child in @(Get-ChildItem -LiteralPath $Item.FullName -Force)) { Remove-Entry -Item $child }
            $Item.Attributes = [IO.FileAttributes]::Directory
        }
    } else {
        $Item.IsReadOnly = $false
    }
    $Item.Delete()
}

function Remove-Tree {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    try {
        Remove-Entry -Item (Get-Item -LiteralPath $Path -Force)
    } catch {
        throw "could not remove $Path. Close the programs that use it, then run this again. ($($_.Exception.Message))"
    }
}

function Remove-FolderIfEmpty {
    param([string]$Path)
    if ((Test-Path -LiteralPath $Path -PathType Container) -and @(Get-ChildItem -LiteralPath $Path -Force).Count -eq 0) {
        [IO.Directory]::Delete($Path)
    }
}

# The checkout at this path is the kit's own. Another project there, or a person's files, is never changed or deleted.
function Test-KitSource {
    $source = $script:SourceFolder
    if (-not (Test-Path -LiteralPath ([IO.Path]::Combine($source, '.git')))) { return $false }
    foreach ($file in @('agent-kit', 'kit\bin\install')) {
        if (Test-Path -LiteralPath ([IO.Path]::Combine($source, $file)) -PathType Leaf) { return $true }
    }
    return $false
}

# Clones into a new folder first, so a download that breaks off never looks like a finished one.
function Install-Source {
    $origin = $script:RepoUrl
    if ($script:Mode -eq 'package') { $origin = $script:BundleCopy.Replace('\', '/') }
    $failure = 'could not get the kit. If GitHub asked for a sign-in, run gh auth login, then gh auth setup-git, and try again.'
    $source = $script:SourceFolder
    if (Test-KitSource) {
        Invoke-Git -Arguments @('-C', $source, 'remote', 'set-url', 'origin', $origin) -Failure "could not change $source"
        Invoke-Git -Arguments @('-C', $source, 'config', 'core.autocrlf', 'false') -Failure "could not change $source"
        Invoke-Git -Arguments @('-C', $source, 'fetch', '--quiet', '--force', '--prune', '--prune-tags', '--tags', 'origin') -Failure $failure
    } else {
        if ((Test-Path -LiteralPath $source) -and @(Get-ChildItem -LiteralPath $source -Force).Count -gt 0) {
            throw "$source exists and is not the kit's download. Move it away, then run this again."
        }
        Remove-FolderIfEmpty -Path $source
        New-Folder -Path $script:DataFolder
        $temporary = "$source.new-$PID"
        try {
            Invoke-Git -Arguments @('clone', '--quiet', '-c', 'core.autocrlf=false', '-c', 'core.eol=lf', $origin, $temporary) -Failure $failure
            [IO.Directory]::Move($temporary, $source)
        } finally {
            Remove-Tree -Path $temporary
        }
    }
    $version = $script:Version
    if ($script:Mode -eq 'repo') {
        $tags = @(Invoke-Native -Program $script:GitProgram -Arguments @('-C', $source, 'tag', '--sort=-v:refname'))
        $version = [string]($tags | Where-Object { $_ -match $script:ReleaseVersionPattern } | Select-Object -First 1)
        if (-not $version) { throw 'no released version found' }
        $marker = @(Invoke-Native -Program $script:GitProgram -Arguments @('-C', $source, 'ls-tree', '--name-only', $version, '--', $script:WindowsMarker))
        if ($marker.Count -eq 0) { throw "the newest release, $version, has no Windows support yet. Use the Windows package: agent-kit-VERSION-windows.zip, under Assets of https://github.com/AI-Crew-team/agent-kit/releases/latest" }
    }
    Invoke-Git -Arguments @('-C', $source, 'checkout', '--quiet', $version) -Failure "could not switch $source to $version. Close the programs that use it, then run this again."
}

# A path for the .cmd file. The user's own folders are written as variables, so a name outside ASCII never has to
# survive the console's code page.
function ConvertTo-CmdText {
    param([string]$Path)
    $result = $Path.Replace('%', '%%')
    foreach ($name in @('LOCALAPPDATA', 'USERPROFILE')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not $value) { continue }
        $prefix = $value.TrimEnd('\') + '\'
        if ($Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            $result = "%$name%\" + $Path.Substring($prefix.Length).Replace('%', '%%')
            break
        }
    }
    if ($result -match '[^\x20-\x7E]') { throw "cannot write this path into a .cmd file: $Path" }
    return $result
}

function Install-Command {
    $bash = ConvertTo-CmdText -Path $script:BashProgram
    $launcher = ConvertTo-CmdText -Path ([IO.Path]::Combine($script:SourceFolder, 'agent-kit'))
    $lines = @(
        '@echo off',
        'setlocal',
        'set "AGENT_KIT_FROM_WINDOWS=1"',
        "`"$bash`" `"$launcher`" %*",
        'exit /b %ERRORLEVEL%'
    )
    Write-TextSafely -Path $script:CommandFile -Text (($lines -join "`r`n") + "`r`n")
}

# The user PATH as it is stored, with its variables unexpanded, and the kind of the value.
function Read-UserPath {
    $result = @{ Value = ''; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Exists = $false }
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:EnvKey, $false)
    if ($null -eq $key) { return $result }
    try {
        $value = $key.GetValue($script:PathValueName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if ($null -ne $value) {
            $result.Value = [string]$value
            $result.Kind = $key.GetValueKind($script:PathValueName)
            $result.Exists = $true
        }
    } finally {
        $key.Close()
    }
    return $result
}

function Test-PathEntry {
    param([string]$Value, [string]$Folder)
    foreach ($entry in $Value.Split(';')) {
        if ([Environment]::ExpandEnvironmentVariables($entry).TrimEnd('\') -ieq $Folder.TrimEnd('\')) { return $true }
    }
    return $false
}

# Tells running programs, such as Explorer, that the environment changed.
function Send-EnvironmentChange {
    try {
        if (-not ('AgentKit.Native' -as [type])) {
            Add-Type -Namespace AgentKit -Name Native -MemberDefinition '[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
        }
        $broadcast = [IntPtr]0xffff
        $settingChange = [uint32]0x1A
        $abortIfHung = [uint32]2
        $milliseconds = [uint32]5000
        $reply = [UIntPtr]::Zero
        [void][AgentKit.Native]::SendMessageTimeout($broadcast, $settingChange, [UIntPtr]::Zero, 'Environment', $abortIfHung, $milliseconds, [ref]$reply)
    } catch {
        Write-Host 'Sign out and in again if new terminals do not see the changed PATH.'
    }
}

function Write-UserPath {
    param([string]$Value, $Kind, [bool]$Delete)
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($script:EnvKey)
    try {
        if ($Delete) { $key.DeleteValue($script:PathValueName, $false) }
        else { $key.SetValue($script:PathValueName, $Value, $Kind) }
    } finally {
        $key.Close()
    }
    Send-EnvironmentChange
}

function Read-Record {
    if (-not (Test-Path -LiteralPath $script:RecordFile -PathType Leaf)) { return $null }
    try { return [IO.File]::ReadAllText($script:RecordFile) | ConvertFrom-Json } catch { return $null }
}

# Adds the command's folder to the user PATH once. The record is written first: a run that dies in between leaves a
# record of an entry that is not there, which removal handles.
function Add-ToUserPath {
    $path = Read-UserPath
    $old = Read-Record
    $added = [bool](Get-Field -Object $old -Name 'pathAdded' -Default $false)
    $appended = [string](Get-Field -Object $old -Name 'pathAppended' -Default '')
    $created = [bool](Get-Field -Object $old -Name 'pathCreated' -Default $false)
    $present = Test-PathEntry -Value $path.Value -Folder $script:BinFolder
    if (-not $present) {
        $added = $true
        $created = -not $path.Exists
        $appended = $script:BinFolder
        if ($path.Value -and -not $path.Value.EndsWith(';')) { $appended = ';' + $script:BinFolder }
    }
    $record = @{
        pathAdded = $added
        pathAppended = $appended
        pathCreated = $created
        folder = $script:BinFolder
        version = $script:Version
    }
    Write-TextSafely -Path $script:RecordFile -Text (ConvertTo-Json -InputObject $record)
    if (-not $present) { Write-UserPath -Value ($path.Value + $appended) -Kind $path.Kind -Delete $false }
    if (-not (Test-PathEntry -Value ([string]$env:Path) -Folder $script:BinFolder)) { $env:Path = "$($env:Path);$($script:BinFolder)" }
}

# Takes out only the entry this installer added; every other one stays byte for byte.
function Remove-FromUserPath {
    param($Record)
    if (-not [bool](Get-Field -Object $Record -Name 'pathAdded' -Default $false)) { return }
    $folder = [string](Get-Field -Object $Record -Name 'folder' -Default $script:BinFolder)
    $appended = [string](Get-Field -Object $Record -Name 'pathAppended' -Default '')
    $path = Read-UserPath
    if (-not $path.Exists) { return }
    $value = $path.Value
    if ($appended -and $value.EndsWith($appended, [StringComparison]::Ordinal)) {
        $value = $value.Substring(0, $value.Length - $appended.Length)
    } else {
        $value = @($value.Split(';') | Where-Object { $_ -cne $folder }) -join ';'
    }
    if ($value -ceq $path.Value) { return }
    $delete = (-not $value) -and [bool](Get-Field -Object $Record -Name 'pathCreated' -Default $false)
    Write-UserPath -Value $value -Kind $path.Kind -Delete $delete
}

function Confirm-Plan {
    param([string]$Question)
    if ($script:Confirmed) { return }
    try { $answer = [string](Read-Host -Prompt "$Question [y/N]") }
    catch { throw 'cannot ask here; run again with -Yes' }
    if ($answer -notmatch '^(y|yes)$') { throw 'nothing was changed' }
}

function Show-Plan {
    Write-Host 'This will write:'
    if ($script:Mode -eq 'package') {
        Write-Host "  $($script:BundleCopy)  (the package, version $($script:Version))"
    }
    if ($script:JqFrom -eq 'package') { Write-Host "  $($script:JqPath)  (jq from the package)" }
    if ($script:JqFrom -eq 'download') { Write-Host "  $($script:JqPath)  (jq, downloaded and checked)" }
    $from = 'from the package'
    if ($script:Mode -eq 'repo') { $from = "from $($script:RepoUrl)" }
    Write-Host "  $($script:SourceFolder)  (the kit, $from)"
    Write-Host "  $($script:CommandFile)  (the agent-kit command)"
    Write-Host "  $($script:RecordFile)  (what to undo)"
    if (-not $script:SkipSetup) {
        Write-Host "Setup then writes $($script:ReleasesFolder), $($script:ConfigFolder), $($script:StateFolder),"
        Write-Host "  $($script:BrainFolder) when you have none, and the settings folder of each account you choose."
    }
    if (Test-PathEntry -Value (Read-UserPath).Value -Folder $script:BinFolder) {
        Write-Host "PATH: $($script:BinFolder) is in your user PATH already."
    } else {
        Write-Host "PATH: $($script:BinFolder) is added at the end of your user PATH."
    }
}

function Invoke-Setup {
    $oldFlag = $env:AGENT_KIT_FROM_WINDOWS
    $oldTools = $env:AGENT_KIT_TOOLS
    try {
        $env:AGENT_KIT_FROM_WINDOWS = '1'
        $list = ($script:ToolList -replace ',', ' ').Trim()
        if ($list) { $env:AGENT_KIT_TOOLS = $list }
        $launcher = [IO.Path]::Combine($script:SourceFolder, 'agent-kit').Replace('\', '/')
        Invoke-Native -Program $script:BashProgram -Arguments @($launcher, 'setup')
    } finally {
        $env:AGENT_KIT_FROM_WINDOWS = $oldFlag
        $env:AGENT_KIT_TOOLS = $oldTools
    }
    if ($script:NativeExit -ne 0) {
        throw 'the command is installed, but setup did not finish; the lines above say why. Run: agent-kit setup'
    }
}

function Invoke-Install {
    Resolve-Origin
    Find-GitForWindows
    $script:Version = ''
    if ($script:Mode -eq 'package') {
        Test-Package -Folder $script:PackageFolder
        Read-PackageVersion
    }
    Resolve-Jq
    Show-Plan
    if ($script:OnlyPlan) {
        Write-Host 'Dry run: nothing was written.'
        return
    }
    Confirm-Plan -Question 'Install?'
    Install-Jq
    if ($script:Mode -eq 'package') {
        Copy-FileSafely -From ([IO.Path]::Combine($script:PackageFolder, $script:BundleName)) -To $script:BundleCopy
    }
    Install-Source
    Install-Command
    Add-ToUserPath
    Write-Host 'agent-kit is installed.'
    if ($script:SkipSetup) {
        Write-Host 'To set up your tools, open a new terminal and run: agent-kit setup'
        return
    }
    Invoke-Setup
}

function Invoke-Removal {
    if ((Test-Path -LiteralPath $script:AccountsFile -PathType Leaf) -and [IO.File]::ReadAllText($script:AccountsFile).Trim()) {
        throw 'accounts are still set up. Take the kit out of them first: agent-kit remove'
    }
    $record = Read-Record
    # Without the record and without the kit's checkout, nothing says that the two big folders are the kit's.
    $kept = @()
    $folders = @()
    foreach ($folder in @($script:ReleasesFolder, $script:SourceFolder)) {
        if (-not (Test-Path -LiteralPath $folder)) { continue }
        if (($null -ne $record) -or (Test-KitSource)) { $folders += $folder } else { $kept += $folder }
    }
    $files = @($script:CommandFile, $script:JqPath, $script:BundleCopy)
    Write-Host 'This will remove:'
    foreach ($path in $files + $folders) { Write-Host "  $path" }
    Write-Host "  $($script:RecordFile)"
    if ([bool](Get-Field -Object $record -Name 'pathAdded' -Default $false)) {
        Write-Host "  the entry $($script:BinFolder) in your user PATH"
    }
    Write-Host 'These stay:'
    Write-Host "  your settings in $($script:ConfigFolder) and $($script:StateFolder)"
    Write-Host "  your brain, $($script:BrainFolder) unless you chose another folder"
    Write-Host "  the tools' own settings folders, with your sign-ins"
    foreach ($folder in $kept) { Write-Host "  $folder, because nothing shows that this installer made it" }
    if ($script:OnlyPlan) {
        Write-Host 'Dry run: nothing was removed.'
        return
    }
    Confirm-Plan -Question 'Remove?'
    # Windows cannot delete the folder a process stands in.
    Set-Location -LiteralPath $script:UserFolder
    [Environment]::CurrentDirectory = $script:UserFolder
    # The source goes last: it is what tells a second run, after one that broke off, that the releases are the kit's.
    foreach ($path in $files + $folders) { Remove-Tree -Path $path }
    Remove-FromUserPath -Record $record
    Remove-Tree -Path $script:RecordFile
    foreach ($folder in @($script:BinFolder, $script:ProgramFolder, $script:ToolsFolder, $script:PackageCopyFolder, $script:LocalFolder, $script:DataFolder)) {
        Remove-FolderIfEmpty -Path $folder
    }
    Write-Host 'agent-kit is removed.'
}

function Invoke-Main {
    try {
        Initialize-Layout
        if ($script:Removing) { Invoke-Removal } else { Invoke-Install }
    } catch {
        [Console]::Error.WriteLine("agent-kit: $($_.Exception.Message)")
        exit 1
    }
    exit 0
}

Invoke-Main
