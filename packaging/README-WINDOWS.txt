agent-kit for Windows
=====================

The kit adds a way of working to your coding agents (Claude Code, Codex, Grok).
Antigravity is not supported on Windows yet, because its hooks let a command through when they fail.


1. Check the requirements
-------------------------

- Windows 10 or 11, with Windows PowerShell 5.1 or PowerShell 7. No administrator rights are needed.
- Git for Windows. Install it with:
      winget install --id Git.Git -e --source winget
- At least one of Claude Code, Codex or Grok, installed and on your PATH.
- jq 1.7 or newer. You only need to install it when this folder has no jq.exe:
      winget install jqlang.jq

WSL is not needed. The kit runs in the bash that comes with Git for Windows.


2. Install
----------

Extract the whole archive into a new, empty folder. Do not run the installer from inside the zip window.
Open PowerShell in that folder and run:

    powershell -ExecutionPolicy Bypass -File .\install.ps1

The installer first checks every file against SHA256SUMS. A file that is changed, missing or added stops it
before it writes anything. It then prints every file it will write and the change to your PATH, and asks.

Useful options:

    -DryRun             print the plan and write nothing
    -Tools "claude codex"
                        set these tools up without asking which
    -NoSetup            install the command only; run "agent-kit setup" later
    -Yes                do not ask before writing

It writes under your user folder only:

    %USERPROFILE%\.local\share\agent-kit      the kit and its releases
    %LOCALAPPDATA%\agent-kit                  the package copy, jq and the install record
    %LOCALAPPDATA%\Programs\agent-kit\bin     the agent-kit command, added to your PATH

Your settings and accounts are in %USERPROFILE%\.config\agent-kit, and the brain (your notes and rules) is in
%USERPROFILE%\brain.


3. Open it in PowerShell
------------------------

Open a new terminal window, so that it sees the new PATH. Go to a project folder and run:

    agent-kit

Choose an account and sign in to your tool when it asks. Codex and Grok need one more step: the install names it
(trusting the kit's guard hook).

    agent-kit accounts          list your accounts
    agent-kit check             test that every part works (needs gitleaks and node)
    agent-kit add claude-work   add another account


4. Open it in T3 Code
---------------------

T3 Code starts the tool itself, so it does not pick the account. Tell it which settings folder to use:

    agent-kit inspect codex-main

In T3 Code, add a provider for the tool, and type the value it shows into "Config folder". For a tool's usual
folder you can leave the field empty. Then start a new thread and check that a kit skill is listed.


5. Update
---------

Download the newer agent-kit-VERSION-windows.zip, under Assets of
https://github.com/AI-Crew-team/agent-kit/releases/latest (sign in to GitHub first).
Extract it into a new folder and run its install.ps1 the same way. It updates the kit and every account, and
keeps your settings.

When you installed with -Repo (from GitHub), run:

    agent-kit update


6. Remove
---------

First take the kit out of your accounts:

    agent-kit remove

Then remove the command and the download:

    powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.local\share\agent-kit\source\install.ps1" -Remove

Your brain, your settings and the tools' own folders (with your sign-ins) stay.


If something fails
------------------

- "close the programs that use it": a running agent session or terminal holds a file. Close it and run again.
- "Git for Windows is missing": install it with the command in step 1, open a new terminal, and run again.
- The installer can be run again at any time. A run that stopped half way leaves the old install working.
