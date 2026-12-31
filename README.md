# agent-kit

> **agent-kit is new.** Things can still change between versions. The [changelog](CHANGELOG.md) says what each version brings and what has been tried.

agent-kit is a free set of plain files for working with coding agents. It adds three things:

- **A memory.** You explain how you like to work once. Sessions in every project start from the same notes on your computer.
- **A routine.** A change goes from idea to release in four steps. One agent writes the tests, a second writes the code, a third reviews it, and another uses the result like a person would.
- **Limits.** Small programs look at a command before it runs and refuse some risky ones, such as a push to the main branch.

![You start a session in your coding tool. The session reads the brain and the rules, uses skills and helpers, and its commands pass the refusals before they reach your project.](docs/images/kit-parts.svg)

The brain and most skills also work without the four steps.

## Does it work with my tool?

<!-- generated: tools -->

| Tool | Status | You type |
| --- | --- | --- |
| Antigravity | Ready, not tested by us in a real session | `/planning` |
| Claude Code | Supported | `/planning` |
| Codex | Supported | `$planning` |
| Grok | Supported | `/planning` |
| Muse | Coming | - |

<!-- end generated -->

"Supported" means that the kit installs there and its automatic tests pass. We have not run all four steps in every tool yet. Claude Code has all of the kit. In Antigravity, Codex and Grok some skills and checks are missing. [Tools](docs/reference/tools.md) lists every gap.

<!-- generated: systems -->

Mac and Linux are supported. Windows is experimental.

<!-- end generated -->

## Install

### Mac

With [Homebrew](https://brew.sh):

```sh
brew tap AI-Crew-team/agent-kit https://github.com/AI-Crew-team/agent-kit.git
brew install AI-Crew-team/agent-kit/agent-kit
```

Then type `agent-kit`, which downloads the newest release of the kit on the first start.

Without Homebrew, use the [install script](#other-linux-the-install-script), from its step 2. On a Mac it needs only `git` and `jq`.

### Linux

One command installs agent-kit and the programs it needs. It is for x86_64 and aarch64 computers with one of the systems below. For any other Linux, use the [install script](#other-linux-the-install-script).

Ubuntu 24.04 and 26.04, Debian 12 and 13:

```sh
d=$(mktemp -d) && chmod 755 "$d" && wget -qO "$d/agent-kit.deb" https://github.com/AI-Crew-team/agent-kit/releases/latest/download/agent-kit_$(dpkg --print-architecture).deb && sudo apt-get update && sudo apt-get install "$d/agent-kit.deb"
```

If you are root, leave out `sudo`. A bare container has no `wget`, so run `apt-get update && apt-get install -y wget ca-certificates` there first.

Fedora 44 and 45, RHEL 10, AlmaLinux 10 and Rocky Linux 10:

```sh
sudo dnf install https://github.com/AI-Crew-team/agent-kit/releases/latest/download/agent-kit.$(uname -m).rpm
```

openSUSE Leap 16:

```sh
sudo rpm --import https://packages.ai-crew.dev/agent-kit.asc && sudo zypper install https://github.com/AI-Crew-team/agent-kit/releases/latest/download/agent-kit.$(uname -m).rpm
```

Alpine 3.22 and later, as root:

```sh
wget -qO /etc/apk/keys/agent-kit.rsa.pub https://packages.ai-crew.dev/apk/agent-kit.rsa.pub && echo https://packages.ai-crew.dev/apk/stable >>/etc/apk/repositories && apk -U add agent-kit
```

Then type `agent-kit`.

The first install trusts HTTPS: the package comes from GitHub, and the signing key for openSUSE and Alpine comes from `packages.ai-crew.dev`. Updates are checked by signature.

**Updates** come with your system's updates: `sudo apt update && sudo apt upgrade`, `sudo dnf upgrade`, `sudo zypper refresh && sudo zypper update`, or `apk -U upgrade` as root. Then type `agent-kit update` to move your accounts to the new version.

**To remove it**, type `agent-kit remove` first and then remove the package. [Troubleshooting](docs/reference/troubleshooting.md#remove-the-linux-package) has the command for each system.

#### Other Linux: the install script

Use this on a Linux that the list above does not name, such as Ubuntu 22.04, Debian 11 or RHEL 9.

**Step 1.** Install the programs that agent-kit needs.

Ubuntu or Debian:

```sh
sudo apt install curl git jq perl
```

Fedora:

```sh
sudo dnf install curl git jq perl perl-Digest-SHA
```

Any other Linux: use its package manager to install `curl`, `git`, `jq`, `perl` and `shasum`.

**Step 2.** Install agent-kit. This command is the same on every Linux:

```sh
curl -fsSL https://raw.githubusercontent.com/AI-Crew-team/agent-kit/main/install.sh | bash
```

If a program is missing, the script says so and changes nothing.

### Windows

Windows support is experimental. It runs in PowerShell, without WSL, and needs [Git for Windows](https://gitforwindows.org):

```powershell
winget install --id Git.Git -e --source winget
```

Download `agent-kit-VERSION-windows.zip` from the [newest release](https://github.com/AI-Crew-team/agent-kit/releases/latest), under **Assets**. Extract it into a new folder, open PowerShell there and look at the plan first. Then install:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

It installs for your user only and needs no administrator rights. The [guide](docs/guide.md#windows) has the T3 Code setup, and [Tools](docs/reference/tools.md#windows) lists what does not work there yet.

### After the install

The kit lists the settings folders your coding tools already use, such as `~/.claude` and `~/.claude-work`, and asks which ones to set up. A tool with no folder yet is offered as a new account. After that, `agent-kit` starts a session. The [guide](docs/guide.md) takes you through a first change.

## What you still decide

- **What gets built.** A medium or larger change can't be built before you approve its goal.
- **What merges.** The agent merges after you type "merge", unless you turn on automatic merging for a project or type `/auto-ship`, which merges the one change you give it.
- **What gets released.** You see the list first, and the release waits for your word. If your project goes live straight from its development branch, the merge is what makes a change live.
- **What it remembers.** A note becomes a rule in the brain only with your yes.

## What changes on your computer

- `~/brain` holds your notes. It is made if you have none.
- `~/.local/share/agent-kit` holds the downloaded kit, and the script puts the command at `~/.local/bin/agent-kit`. Homebrew keeps it in its own folder, a Linux package puts the command at `/usr/bin/agent-kit`, and Windows in `%LOCALAPPDATA%\Programs\agent-kit\bin`. Settings and logs go to `~/.config/agent-kit` and `~/.local/state/agent-kit`.
- The kit goes into the settings folders you pick, such as `~/.claude`. They stay where they are, with your login, sessions and settings. A new account gets a folder of its own, such as `~/.claude-work`, where you log in once. Antigravity has only one folder, `~/.gemini`.
- A project stays as it is until you type `/scaffold` in it.

`agent-kit remove` takes the kit out. Your brain and your settings folders stay. The guide lists [everything that is left](docs/guide.md#remove-it).

## What it costs

- **Money:** the kit is free. You pay for your coding tool as before.
- **Tokens:** more than a plain prompt. Every session reads the rules and the brain's index, and the four steps start at least four agents for a typical change.
- **Setup:** a few lines to install, then one session of questions for each project that should use the four steps.
- **Habits:** you keep a task list, open a new session for each step and answer questions before any code is written.

## When not to use it

- **For a small one-off script.** A plain prompt does the job.
- **When speed or tokens matter most.** The four steps use more of both.
- **As protection from an attack.** The refusals stop accidents and habits. An agent that runs a script can get around them.

## Read on

- [Guide](docs/guide.md): one change from idea to release, then the brain, accounts, updating and removing.
- Look something up: [skills](docs/reference/skills.md), [refusals](docs/reference/refusals.md), [tools](docs/reference/tools.md), [commands and settings](docs/reference/commands.md), [troubleshooting](docs/reference/troubleshooting.md).
- Report a bug: type `/report-bug` in a session, or write to [reports@ai-crew.dev](mailto:reports@ai-crew.dev). For a security problem, read [SECURITY.md](SECURITY.md) first.
- Change the kit: read [CONTRIBUTING.md](CONTRIBUTING.md).

Commands are written `/planning` in these docs. Codex uses `$planning`; Antigravity, Claude Code and Grok use `/planning`.

## Who makes this

AI Crew is a small team that builds software with AI agents, shares its tools and helps other teams do the same. See [our site](https://ai-crew.dev), [SEO Checker](https://ai-crew.dev/projects/seo-checker), [Lanify](https://ai-crew.dev/projects/lanify) and [the lessons](https://ai-crew.dev/learn), or write to [welcome@ai-crew.dev](mailto:welcome@ai-crew.dev).

The kit is under the [MIT licence](LICENSE).
