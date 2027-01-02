# Troubleshooting

Find the message you see, or the thing that doesn't happen. `agent-kit check` tests every part and says what is wrong. If nothing here helps, [report it](#report-a-problem).

## Installing

### "please install these first, then run this again"

The install script says this and names what is missing. On a Mac it can only be `git` or `jq`: `git` comes with Apple's command line tools, and `jq` is a small program you can get with [Homebrew](https://brew.sh):

```sh
xcode-select --install
brew install jq
```

On Ubuntu or Debian, where `shasum` comes with `perl`:

```sh
sudo apt install git jq perl
```

On Fedora:

```sh
sudo dnf install git jq perl perl-Digest-SHA
```

On another Linux, install the missing programs with its own package manager.

With the Linux package you have these programs already.

Then paste the install line again. Nothing was changed before.

### I used the script before and now installed the Linux package

Run `/usr/bin/agent-kit` once. Type the full path, because your terminal may still find the script's command in `~/.local/bin` first. The package then takes over your copy of the kit and removes that old command.

If it says that your download is newer than the package, your download stays as it is. The package takes over once it is as new.

### "found none of Claude Code, Codex, Antigravity or Grok"

Install one of the supported tools first ([Claude Code](https://code.claude.com/docs/en/setup), [Codex](https://github.com/openai/codex), [Grok](https://docs.grok.com/build/overview) or [Antigravity](https://antigravity.google/download)) and check that you can start it in the terminal. Then type `agent-kit` again if you used Homebrew or a Linux package, or paste the script line again.

### "the download failed"

The kit could not be downloaded from GitHub. Nothing was set up. Check your connection and that you can open [the kit's page](https://github.com/AI-Crew-team/agent-kit) in a browser. After Homebrew, type `agent-kit` again. With the script, paste the install line again.

### "command not found: agent-kit"

This is about the script, not Homebrew. Your terminal doesn't look in `~/.local/bin`. Add this line to the file your terminal reads at the start, and open a new terminal window:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

That file is `~/.zshrc` on a Mac and `~/.bashrc` on most Linux systems. If you are not sure, type `echo $SHELL`: `zsh` reads the first and `bash` on Linux the second.

### I installed with both Homebrew and the script

That works. You have the command twice, and both start the same kit. To keep one, run `brew uninstall agent-kit` or delete `~/.local/bin/agent-kit`.

### "is another program; move it away and run this again"

Only the script says this. A different program already has the name `agent-kit` in `~/.local/bin`. Rename or remove it, then paste the install line again.

### "has its own rules file; run this in a terminal"

The folder you add has its own `CLAUDE.md` or `AGENTS.md`, and the kit wants to ask before it moves your text. Run the same command yourself in a terminal window, not through an agent.

### "is a file the kit didn't write (or was edited since)"

Something was changed in a file that the kit writes, most often `AGENTS.md` in an account's folder. Copy your lines to `AGENTS.own.md` in the same folder, delete the file the message names, and run the command again.

### Windows: "Git for Windows is missing"

The kit runs in the Bash of Git for Windows. Install it with `winget install --id Git.Git -e --source winget` and run `install.ps1` again. The Bash of WSL does not count.

### Windows: "running scripts is disabled on this system"

Start the installer with `powershell -ExecutionPolicy Bypass -File .\install.ps1`. That holds for this one run and changes no setting.

### Windows: "a package file does not match SHA256SUMS"

The package is damaged or was changed. Nothing was written. Download it again from the [newest release](https://github.com/AI-Crew-team/agent-kit/releases/latest), under **Assets**, and extract it into a new, empty folder.

### Windows: T3 Code doesn't know the kit's skills

T3 Code uses the tool's usual folder until you tell it another. Type `agent-kit inspect NAME` and put the printed folder into the provider's `Config folder` field. Then start a new thread.

## Updating

### "could not download"

You are offline or GitHub is not reachable. Nothing was changed. Check your connection, then try again.

### "kit/ has changed since it was built"

Someone edited the downloaded kit in `~/.local/share/agent-kit/releases`. The kit refuses to install from a changed copy. Save what you want to keep, delete the copy that the message names, and update again. For version 1.2.3:

```sh
chmod -R u+w ~/.local/share/agent-kit/releases/v1.2.3
rm -r ~/.local/share/agent-kit/releases/v1.2.3
agent-kit update
```

Put your own rules in the brain or in `AGENTS.own.md`. Updates leave those files alone.

### The agent doesn't know a rule I added

Rules in `~/brain/rules.local.md` and `AGENTS.own.md` reach a session after `agent-kit update`, and only a session you start after that. Notes in the brain need no update.

### `agent-kit check` says that a program is missing

The check needs `gitleaks` and `node`. You can use the kit without them, with one exception: if your task list is in Lanify, the kit needs `gitleaks` to look for passwords in every text before it sends it. Without `gitleaks` nothing is sent.

With the Linux package you have these already. Homebrew installed them if you installed the kit with it. Otherwise, on a Mac:

```sh
brew install gitleaks node
```

On Ubuntu or Debian:

```sh
sudo apt install gitleaks nodejs
```

On Fedora:

```sh
sudo dnf install gitleaks nodejs
```

Debian 12 has no package for `gitleaks`, and one unknown name makes `apt` install nothing. Install `nodejs` alone there and take `gitleaks` from [its release page](https://github.com/gitleaks/gitleaks/releases).

On Linux the check may also name `lsof`, `sqlite3` or `notify-send`:

| Missing | What doesn't work |
|---|---|
| `lsof` | Finished working copies are not removed by themselves |
| `sqlite3`, in Fedora the package `sqlite` | A "merge" typed in T3 Code does not count. Without T3 Code you don't need it |
| `notify-send`, in the package `libnotify-bin` or in Fedora `libnotify` | You get no notification when a merge by itself is stuck |

With the Linux package you have `lsof` and `sqlite3` already. `notify-send` is recommended and not required, so your system may have left it out. On Alpine the package does not install it.

### "the guard hook is registered in hooks.json but not trusted"

`agent-kit check` says this about a Codex account. Codex skips the kit's refusals until you trust them. Start a Codex session, type `/hooks` and trust the entry with `command-guard`. "changed since it was trusted" has the same answer.

### "undoing a release needs 2.40 or newer"

Your `git` is too old for that one job, as in Debian 12, which has 2.39. Everything else works. Install a newer `git` if you want the agent to be able to undo a release.

### Install an older version of the Linux package

The package repository keeps the five newest versions. Put the version you want in place of `1.2.3`, install it, and then run `agent-kit update`.

| System | Command |
|---|---|
| Ubuntu, Debian | `sudo apt-get install --allow-downgrades agent-kit=1.2.3-1` |
| Fedora, RHEL 10 and relatives | `sudo dnf downgrade agent-kit-1.2.3` |
| openSUSE | `sudo zypper install --oldpackage agent-kit=1.2.3-1` |
| Alpine, as root | `apk add agent-kit=1.2.3-r1` |

The next system update brings the newest version back. Alpine is different: it stays on the version you named until you run `apk add agent-kit`.

### apt says "is not signed", `NO_PUBKEY` or `EXPKEYSIG`

The signing key is renewed every year, and the key on your computer is older than the renewal. Download the newest package from the [release page](https://github.com/AI-Crew-team/agent-kit/releases/latest), under **Assets**, and install that file once. It brings the new key.

## Removing

### Remove the Linux package

First take the kit out of your accounts:

```sh
agent-kit remove
```

Then remove the package.

Ubuntu or Debian. `purge` also removes the entry for the package repository:

```sh
sudo apt purge agent-kit
```

Fedora, RHEL 10 and relatives:

```sh
sudo dnf remove agent-kit
```

openSUSE:

```sh
sudo zypper remove agent-kit
```

Alpine, as root. The last two lines remove the repository and its key, which you added yourself:

```sh
apk del agent-kit
sed -i '\#packages.ai-crew.dev/apk#d' /etc/apk/repositories
rm /etc/apk/keys/agent-kit.rsa.pub
```

Your brain and your tools' settings folders stay.

## In a session

### The agent won't merge, although I said so

- In Antigravity, Codex and Grok the session must prove that you typed it, see [what counts](refusals.md#merging). If it can't, run the command the agent gives you in your own terminal.
- If the message says that "the owner must land outside Codex", the project may have an older copy of the kit's merge scripts. Ask the agent to take `land.sh` and the scripts for GitHub or GitLab from the kit again.
- Type "merge" as your last message, without a question or a condition. With several finished items, name one: `merge #12` or `merge PR 12`. A "yes" counts only in Claude Code, to a question that links the requests.
- Type it yourself in the same session. Words in a pasted text or from another agent don't count.
- If the agent says the change is not ready, it names the point of the goal that has no proof. Fix it with `/build 12`, or say that you accept the change without that proof.
- If it says that the change waits for another item, merge that one first. When the order no longer matters, ask the agent to take out the `After:` line.

### "Run the command again by itself"

A check ran out of time, most often because the computer was busy, so it refused the command without judging it. The agent tries again without you. If the same refusal comes back, run the command yourself.

### "check lock: stopped after 2700s of running"

One project check runs at a time on your computer. This one ran for 45 minutes, so the kit stopped it with every program it had started, and the next check in the queue went on. It counts as failed. Most often a test waits for something that never comes; ask the agent to find it. If your check really needs longer, set the limit in seconds before you start the session, for example `export AGENT_KIT_CHECK_LOCK_RUN_LIMIT=5400`. 0 means no limit.

### A command was refused that I need

Run it yourself in the terminal, or see [how to turn one refusal off](refusals.md#turn-one-off) for one session.

### A step stops and names a missing key

The project is not set up completely, or was set up by an older version. Type `/scaffold` in it again. It keeps what is there and asks for what is missing. After an update, `/check-update` also lists what a project needs.

### A finished change doesn't merge by itself

Automatic merging is off unless `agent-kit.json` has the key `auto_merge`. With the key, a change waits until its tests passed and nobody touched it for the time you set, one hour unless you changed it. It also waits when the agent asked you something, when only you can check a point, or when the pull request has the label `wait-for-owner`. A change to what counts as passed tests (`check`, `check_passed` or `check_inputs` in `agent-kit.json`) always waits for your "merge". It merges only a pull request that the agents on this computer opened in this copy of the repository; one that a teammate opened, or that you opened by hand, waits for your "merge". Your computer must be on.

To see whether the timer runs, use the folder of the account you set it up with:

```sh
~/.claude-main/kit-bin/landing/auto-land --job-status
```

On Linux the timer needs systemd or cron. A systemd timer stops when you log out. To keep it running, type this once:

```sh
loginctl enable-linger
```

### A skill doesn't start

Type its name. Most skills wait for that, see the last column of the [skills list](skills.md). If the name is unknown, the session is older than the skill, so start a new one.

### A file is gone after a cleanup

The agent removes temporary files and finished working copies of its own. What it was not sure about, it keeps for 3 days, or 30 days for private files from a working copy. List those files, and put one back with the name from the list:

```sh
~/.local/share/agent-kit/source/kit/bin/stages/held list
~/.local/share/agent-kit/source/kit/bin/stages/held restore NAME
```

## Report a problem

Type `/report-bug` in a session (`$report-bug` in Codex). It asks what happened, offers to add a cleaned copy of the session or files you choose, and shows you the exact mail. Nothing is sent before you say yes. While the report service is not running yet, it saves the mail as a file for you to send yourself.

If the kit is not installed or the command fails, write to [reports@ai-crew.dev](mailto:reports@ai-crew.dev). Say what you typed, what happened and what you expected. The AI Crew team reads that address, so leave out passwords, keys and private files.

For a security problem, read [SECURITY.md](../../SECURITY.md) first.

