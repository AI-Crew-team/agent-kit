# Guide

This guide follows one change from idea to release. After that it explains the brain, accounts, daily use, updating and removing.

- [Install and start](#install-and-start)
- [Set up a project](#set-up-a-project)
- [One change, four steps](#one-change-four-steps)
- [Smaller changes](#smaller-changes)
- [The brain](#the-brain)
- [Choose a brain](#choose-a-brain)
- [Accounts](#accounts)
- [Every day](#every-day)
- [Update](#update)
- [Remove it](#remove-it)

Commands are written `/planning` here. That is what you type in Antigravity, Claude Code and Grok. In Codex you type `$planning`.

## Install and start

You need a Mac or a Linux computer and at least one of the supported tools: [Claude Code](https://code.claude.com/docs/en/setup), [Codex](https://github.com/openai/codex), [Grok](https://docs.grok.com/build/overview) or [Antigravity](https://antigravity.google/download). [Windows](#windows) is experimental.

### Mac

Use [Homebrew](https://brew.sh). It also installs the programs the kit uses, `jq`, `gitleaks` and `node`:

```sh
brew tap AI-Crew-team/agent-kit https://github.com/AI-Crew-team/agent-kit.git
brew install AI-Crew-team/agent-kit/agent-kit
```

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

**To remove it**, type `agent-kit remove` first and then remove the package. [Troubleshooting](reference/troubleshooting.md#remove-the-linux-package) has the command for each system.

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

The script does not install `gitleaks` and `node`, which `agent-kit check` needs. [Troubleshooting](reference/troubleshooting.md#agent-kit-check-says-that-a-program-is-missing) has the commands for each system.

### Windows

Windows support is experimental. It uses PowerShell and Git for Windows. You need neither WSL nor administrator rights. Codex, Claude Code and Grok can be set up. Antigravity can't yet.

**Step 1.** Install [Git for Windows](https://gitforwindows.org) and at least one tool, and start the tool once in PowerShell.

```powershell
winget install --id Git.Git -e --source winget
```

**Step 2.** Download `agent-kit-VERSION-windows.zip` from the [newest release](https://github.com/AI-Crew-team/agent-kit/releases/latest), under **Assets**. Extract it into a new, empty folder and open PowerShell in it. The first line shows what will be written and changes nothing. The second installs:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

The installer compares every file with the package's list of checksums before it writes. It asks which tools to set up.

**Step 3.** Open a new PowerShell window and type `agent-kit`. In Codex, type `/hooks` once and trust the entry with `command-guard`. Until then the refusals are off.

To update, download the newer package from the [newest release](https://github.com/AI-Crew-team/agent-kit/releases/latest), under **Assets**. Extract it into a new folder and run its `install.ps1`.

To remove the kit, first type `agent-kit remove`. Then remove the command and the download. Your brain and the tools' folders stay.

```powershell
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.local\share\agent-kit\source\install.ps1" -Remove
```

**In T3 Code.** T3 Code starts a tool itself, so it has to know the folder of your account. Type this for the account's name:

```powershell
agent-kit inspect codex-main
```

In T3 Code's settings, add another provider for that tool and put the printed folder into its `Config folder` field. Open a thread on a project that is on your Windows disk.

- **Local Windows project:** use the folder that `inspect` prints on Windows.
- **WSL project:** install the Linux version inside WSL and use the folder that `inspect` prints there. The two installs know nothing of each other.
- **Remote computer:** install the kit on that computer and set the folder in its T3 Code environment.

### First start

1. With Homebrew or a Linux package, type `agent-kit` in a project folder. This first start fetches the kit: Homebrew downloads it, and a Linux package already has it. The script downloads it by itself.
2. The kit lists the settings folders your coding tools already use, and offers a new account to a tool that has none. All rows are ticked: press Enter to keep them all, or untick one with Space first. It connects each account to the brain in `~/brain`, and makes an empty one if you have none. A folder that has the kit already keeps its brain. For another choice, see [Choose a brain](#choose-a-brain) before you start. [Folders you already have](#folders-you-already-have) says what is found.
3. With Homebrew or a Linux package, the list of accounts comes next. With the script, type `agent-kit` in a project folder to see it.
4. Pick an account, and log in to your tool when it asks.
5. In Codex and Grok, turn the kit's check on. The install names this step too:
   - **Codex:** type `/hooks` in a session and trust the entry with `command-guard`. Until then Codex skips it, and only the blocked commands in its own rules file are refused.
   - **Grok:** when Grok asks whether you trust the project folder, say yes if you do. In a folder you don't trust, a session runs without the check.

If the last line of the script names a longer path instead of `agent-kit`, use that path or do what the line below it says.

## Set up a project

The brain and most skills work in any folder. The four steps need to know your project first: how to start the app, how to test it, where your task list is and how it goes live.

1. The project must be a Git repository with at least one commit. Commit or put aside open changes first. In an empty folder the kit creates a new project instead.
2. Start a session in the project folder and type `/scaffold`. It proposes an answer to each question from what it reads in the project, so you can often say yes.
3. Choose whether the kit's files are committed or stay private on your computer. They are `agent-kit.json`, a few scripts and a section in your `AGENTS.md`. Private files put that section in `CLAUDE.local.md`, which only Claude Code is sure to read. If you use another tool in this project, choose committed files.
4. If you chose committed files, they are on a new branch, `kit-setup`. Look at them, then run `git merge kit-setup`. The four steps don't work before that. Private files need no merge.
5. Read the list of settings that are "not set" at the end, such as the command that starts the app. Fill them in `agent-kit.json`, or ask the agent to. `/playtest` and `/release` stop at a missing one.

Two things change in the project from then on. Git refuses a commit message that doesn't start with a type, such as `feat: move a booking`. It also refuses to push a new branch that isn't named like `feat/12-move-booking`. If the project already has its own Git hooks, the kit leaves them alone and shows you the line to add.

`/scaffold` also asks about automatic merging. It is off unless you turn it on.

### Work on one item with a team

`/scaffold` also asks where specs and plans live. Private is the usual answer when you work alone: the files stay on your computer, in `private/`. Choose shared when someone else should be able to build from your plan.

In a shared project, planning ends with a small request on GitHub or GitLab that holds only the spec and the plan. One of the people you named approves it there. The task card then links to the approved text, so a teammate can start in their own copy of the project. When the work lands, both files leave the project, and the link on the card still opens them.

Anyone who can read the repository can read these files, also later in its history. In a public repository that is everyone.

For a project that is already set up, ask the agent to switch feature docs with `/scaffold`. Items you already started finish the way they began. The details are in [Feature docs](../kit/docs/feature-docs.md).

## One change, four steps

You have a booking app. Customers want to move a booking to another day, and that wish is item 12 in your task list. If it isn't there yet, type `/idea customers want to move a booking to another day`. It files the task with a size from XS to XL.

Type each command in a new session. Sessions leave files for each other in the project's `private/` folder, so nothing depends on an old chat. In a [shared project](#work-on-one-item-with-a-team) a teammate's session can start from the approved plan.

![The change goes through planning, build, playtest and release. You approve the goal after planning, usually do nothing during build, and say merge after playtest and in the release.](images/one-change.svg)

### 1. Planning

> **You:** `/planning 12`
>
> **Agent:** I read the item and the booking code. This is a medium change. Can a customer move a booking to a day that is full? I recommend no, because the calendar already hides full days.
>
> **You:** No. And not less than two hours before it starts.
>
> **Agent:** Here is the goal. 1. A customer can move a booking to a free day. 2. Full days can't be chosen. 3. Less than two hours before the start, the button is gone. Each point has a way to prove it. Payments are out of scope. Do you approve?
>
> **You:** Yes.

The agent asks only what the code can't answer and recommends an answer each time. Before you see the goal, a fresh agent that saw none of the talk reads it and marks what is unclear. No code is written in this step, and a medium or larger change can't be built before your yes.

**Try it before you approve it.** When a medium or larger change alters a screen, as this one does, the agent also asks whether you want a small prototype, and says what it recommends. The example leaves that question out. With a yes you get one page with made-up data to click through. Say what you don't need, what is missing and what comes in the wrong order. Your answers go into the goal before you approve it, and your one yes then covers the screens you tried. The page is never part of your product and is deleted after the release. With a no, planning goes on as usual.

**The build order in plain words.** After your yes, the agent cuts the change into slices, small parts that are built one after another. Its last message says what each one does, for example: `3 waves: #57 (import screen) and #59 (CSV export), then #58 (undo an import), then #60 (help page)`. Slices in the same wave don't need each other. With more than four slices, each wave gets its own line.

**One slice per session.** With the autoloop off, `/build 12` builds the first slice that is ready and then names the next command, such as `/build 12 slice:58`. Slices that don't wait for each other can be built in several sessions at once. The session that merges the last one finishes the item. This works in Claude Code and in Codex inside T3 Code; elsewhere one session builds every slice.

### 2. Build

> **You:** `/build 12`

Now you can leave. Separate agents do the work, because an agent that judges its own code tends to like it:

1. The first writes tests for the three points of the goal. The kit checks that they fail, since a test that passes without any code proves nothing.
2. The second writes the code until the tests pass. It may not change them.
3. The third reviews the change against the goal. It reports and never repairs. What it finds goes to a new agent.

After two rounds of review the agent stops and asks you, so a review can't go on without end. A small change gets one round.

With the autoloop on, the agents go from planning to the playtest on their own. When the change has several slices, the autoloop builds each slice in its own session, or its own thread in T3 Code, and at most three at once.

### 3. Playtest

> **You:** `/playtest 12`
>
> **Agent:** Item 12 is ready. I moved a booking from Monday to Wednesday and it showed on Wednesday. Sunday was full and could not be chosen. One hour before the start the button was gone. The confirmation email is the one thing only you can check: open the one sent to the test customer. When you say "merge #12", the change goes to the development version. Production stays as it is.
>
> **You:** merge #12

An agent opens the running app and uses it like a customer. Each point of the goal gets its proof, such as a screenshot. A point it could not prove is named, and then the change is not ready.

The merge waits for your word. A question does not count, and an earlier "merge" covers only what it was about.

**In Antigravity, Codex and Grok** the agent merges only when the session proves that you typed the word. If it can't, it says why and gives you the exact command, which you run in your own terminal. [Refusals](reference/refusals.md#merging) explains what counts. In Antigravity this is ready, but we have not tested it in a real session yet.

**Automatic merging.** If you turned it on for the project, a ready change that your own agents opened merges by itself after a quiet hour, and you can stop it by saying "hold".

### 4. Release

> **You:** `/release`
>
> **Agent:** Three finished items go out: 9, 11 and 12. All tests passed on the development version. No database changes. Production needs no new settings. Say "merge" to release.
>
> **You:** merge

One release takes everything merged since the last one. The full tests run first, and one failure stops the release. After your word the agent merges, gives the version a number and looks at the live app without changing anything in it. If the live app is broken, it tells you at once and undoes the release only when you say so. In Antigravity, Codex and Grok the same proof is needed as for the merge in step 3. Without it you get the commands in the right order and run them yourself.

If merging into your development branch already puts a change live, the "merge" in step 3 is the moment it goes live.

## Smaller changes

Not every change needs four steps.

| The change | Type |
|---|---|
| Small, in a project that is set up | `/build 12`, then `/playtest 12`. Planning is skipped |
| Small, and you want it finished without questions | `/approve-ship fix the typo on the login page`. You get a pull request to merge |
| The same, merged too | `/auto-ship` with the same words. Typing it is your yes to the merge |
| Something is broken | Say what you see. The agent finds the proven cause before it changes anything |
| A script you use once | Ask in plain words, without the kit's steps |

If a change turns out to be hard to undo, `/auto-ship` stops and asks before it merges.

In a project that is set up, both commands check the task's size first. A task of size M or larger needs `/planning`, so they stop and say so. A task that is split into slices, by its plan or by subtasks in your tracker, is built slice by slice and ends in one pull request.

Both commands also start from a plan file. Plan the change in one session and ask for a ship plan. The agent saves it and prints its path. Then open a new session and type one of these with that path:

```text
/approve-ship private/ship/login-page.md
/auto-ship private/ship/login-page.md
```

One agent writes the tests and another writes the code. After that two new agents review the result, one on Opus and one on Sol. If Opus isn't available, the work stops and asks you. If only Sol is missing, Opus reviews alone and the report says so. [Tools](reference/tools.md#models-for-the-two-ship-commands) says which tool can reach which model.

## The brain

An agent forgets you when a session ends. The brain is a folder of notes on your computer, usually `~/brain`. Every session of an account that is connected to it reads its index first, in every project, so you explain a thing once.

A new brain starts empty. This is how one opinion gets in and stays:

1. You say it: "Save this to my brain: no pop-ups for errors. People close them unread."
2. It waits in the inbox as one small file. Nothing else changes, so a wrong note does no harm.
3. You type `/brain-triage`. The agent proposes the rule and where it goes, and you say yes or no.
4. Next week, in another project, a new screen shows its errors in the page.

`/brain-ask` answers a question from your notes and names the file. `/brain-lint` repairs the index and lists notes that disagree.

To write a rule yourself, add a line to `~/brain/rules.local.md`. New sessions get it after the next `agent-kit update`.

Keep passwords, figures about money or health, and facts about other people out of the brain. What an agent reads goes to the company that runs its model, like any prompt, and the agent may repeat it.

## Choose a brain

A brain does not belong to an account. It is an ordinary folder, and each [account](#accounts) is connected to one brain or to none. Several accounts can share one. What you save from one of them, the others can read.

You choose when you add the account:

| You want | Add the account with | What happens |
|---|---|---|
| The usual brain | no option | Connects to `~/brain`, and makes it if it is missing |
| A brain you already have | `--brain DIR` | Connects to that folder and keeps your notes |
| A new, separate brain | `--brain DIR`, with a folder that does not exist yet | Makes an empty brain there and connects to it |
| No brain | `--no-brain` | The account has no notes to read or save to |

`~/brain` is the usual brain even when other accounts use another one. To connect a new account to any other brain, name its folder.

The examples use Claude Code. For another tool, start the name with `codex`, `grok` or `antigravity`.

**If you installed with Homebrew or a Linux package and have not started the kit yet,** `agent-kit add` as your first command makes only the account you name, with the brain you choose. A bare `agent-kit` would instead connect every account you pick to `~/brain`, except a folder that has the kit already. The install script does that as part of installing. To change the choice afterwards, see [Change an account's brain](#change-an-accounts-brain).

### Example 1: make a new brain

You want one client's notes kept apart from your own:

```sh
agent-kit add claude-client --brain ~/client-brain
```

`~/client-brain` does not exist, so the kit makes an empty brain there. `~/brain` stays as it is, and `claude-client` does not read it.

If you have no brain at all, you don't need the option. Your first account makes `~/brain`.

### Example 2: connect to a brain you already have

You have an account that uses `~/brain`, and you want a second one that knows the same things:

```sh
agent-kit add claude-work
```

Your brain is in another folder, such as the one from example 1:

```sh
agent-kit add claude-client2 --brain ~/client-brain
```

Both accounts now read and write the same notes. Nothing is copied.

To bring a brain from another computer, copy the folder to this one. Put it at `~/brain` before you install, or name its folder with `--brain`.

### Example 3: work without a brain

```sh
agent-kit add claude-plain --no-brain
```

The account gets the refusals and every skill except the four for the brain. It reads none of your notes, and `agent-kit update` keeps it that way.

### See which brain an account uses

Ask the account's settings folder. It is named after the account unless you chose another with `--folder`:

```sh
jq -r .brain ~/.claude-work/.agent-kit/manifest.json
```

It prints the brain's folder, or `null` for an account without a brain.

### Change an account's brain

`agent-kit add` refuses an account that exists. Take the kit out of the account, then add it again with the brain you want:

```sh
agent-kit remove claude-work
agent-kit add claude-work --brain ~/client-brain
```

The settings folder, your login and both brains stay. If the account has its own settings folder, name it again with `--folder`. Always say which brain you want here: without `--brain` or `--no-brain` the account goes to `~/brain`, not to the brain it had before. Then start a new session.

## Accounts

An account is one coding tool plus one settings folder, under one name: the tool, a hyphen and a word of yours, such as `claude-work`. Two accounts of the same tool have separate logins, settings and histories. The first start makes one account for each row you keep in its list.

| Type | What happens |
|---|---|
| `agent-kit` | Lists your accounts, with the cursor on the one you last used in this project. Enter starts it. See [the list](#the-list) |
| `agent-kit claude-work` | Starts that account. Words after the name go to the tool |
| `agent-kit claude` | Starts your only Claude Code account, or lists them if there are several |
| `agent-kit add` | Lists the settings folders you have that are no account yet, and adds the ones you keep ticked |
| `agent-kit add claude-work` | Adds an account in the folder `~/.claude-work`, new or existing |
| `agent-kit add claude-old --folder ~/.claude` | Adds a folder you already have. You stay logged in |
| `agent-kit add claude-client --brain ~/client-brain` | Adds an account connected to the brain in that folder, new or existing. `--no-brain` gives it none. See [Choose a brain](#choose-a-brain) |
| `agent-kit accounts` | Lists your accounts and the folders that are not connected. Starts nothing |
| `agent-kit ignore ~/.grok` | Hides a folder you leave out on purpose. See [Folders you already have](#folders-you-already-have) |

### Folders you already have

The kit looks in each tool's usual folder, `~/.claude`, `~/.codex`, `~/.gemini` and `~/.grok`. It also looks in folders named like `~/.claude-work`, `~/.codex-work` and `~/.grok-work`, and in the folder that `CLAUDE_CONFIG_DIR`, `CODEX_HOME` or `GROK_HOME` names. A folder counts when it holds settings, a login, sessions or the kit. Only file names are looked at, plus the kit's own manifest.

The account is named after the folder: `~/.claude-work` becomes `claude-work`. The usual folder becomes `claude-main`, or `claude-default` when `~/.claude-main` exists or the name is taken. Adding a folder keeps its place, your login, sessions, settings and rules. When the folder has its own `CLAUDE.md` or `AGENTS.md`, the kit asks before it moves your text.

For a folder whose name can't be an account name, or one kept somewhere else, the kit prints the command that adds it. Put your own word in place of `NAME`:

```sh
agent-kit add claude-NAME --folder ~/.claude-My_Work
```

A tool that is not installed is left out, and the kit says so. If one account can't be added, the others still are, and the failed names are listed at the end.

`agent-kit accounts` shows what is connected and what is not, and `agent-kit` names the folders that are not before its list:

```
Connected:
claude-work            Claude Code
codex-main             Codex

Not connected:
~/.claude              Claude Code
~/.grok                Grok
To connect one: agent-kit add. To hide one: agent-kit ignore FOLDER
```

To leave a folder out on purpose, hide it. It is then neither named nor offered, and nothing in it changes:

```sh
agent-kit ignore ~/.grok
```

`agent-kit ignore` lists the hidden folders, and `agent-kit ignore --undo ~/.grok` shows one again. Adding a hidden folder with `agent-kit add NAME --folder FOLDER` also takes it off the list.

### The list

Move with the arrow keys or `j` and `k`, and press Enter to choose. To narrow the list, type part of a name: the letters only have to appear in that order, so `cseo` finds `claude-seo`. Once you type, `j` and `k` are letters too. To search for a name starting with one of them, press `/` first. Esc clears what you typed, and a second Esc leaves without starting anything.

If a folder you add already has its own `CLAUDE.md` or `AGENTS.md`, the kit asks before it touches it. With your yes it moves your text to `AGENTS.own.md` and adds it below its own rules, so every session still reads it. From then on edit `AGENTS.own.md`, then run `agent-kit update`.

Antigravity can have only one account, because it always uses `~/.gemini`. Claude Code, Codex and Grok can have as many as you like.

## Every day

- **Before a plan:** `/interview` questions it until the important choices are made. `/brainstorm` does the same and writes nothing down.
- **When you doubt something:** `/fresh-review` has a plan read by an agent that did not write it (Claude Code only). `/adversarial-tester` attacks a finished change.
- **When you stop:** `/handoff` writes the session down so another one can go on.
- **When you come back:** `/sup` says what changed and what waits for you (Claude Code only).
- **When a mistake returns:** correct it. If you correct the same thing twice, the agent proposes a check instead of another promise. `/correct` looks for such mistakes in the whole project.

The [skills page](reference/skills.md) lists them all. A few start by themselves when they fit. The others wait until you type their name.

In every session the agent also follows one page of rules. You will notice these first: it writes plainly, it tries a change before it says "done", and it cleans up the servers and temporary files its own work made.

When the agent says a command was refused, [refusals](reference/refusals.md) explains which one and why.

## Update

```sh
agent-kit update
```

This moves every account to the newest version and brings in the rules you added to your brain. On Windows with the package, it can't get a newer version: download the newer package, as under [Windows](#windows). Sessions that are already open keep the old version until you start a new one. When a newer version is out, `agent-kit` says so above your list of accounts, for every tool:

```
v0.0.6 is out (you have v0.0.5). Run: agent-kit update
```

It asks GitHub at most once a day and in the background, so the line can first show the next time you run the command. If GitHub can't be reached or you are not signed in, nothing shows. In Claude Code the kit also tells you at the start of a session. You can [delay the message in the session](reference/commands.md#settings-for-this-computer) by some days.

Some releases change the script that merges a release in your projects. The update then opens a merge request with the new script in each project where you turned on automatic merging, and prints its link. It replaces only a copy that nobody edited. In a project without checks on GitHub or GitLab, the request waits until the project's check has run, and the update prints where.

To check that everything arrived, type `agent-kit check` in the terminal, or `/check-update` in a Claude Code session. `agent-kit check` takes a few minutes and needs `gitleaks` and `node`, which Homebrew or the Linux package installed with the kit. After the script, install them yourself.

If you installed with Homebrew, `agent-kit update` is still the way to get a new version of the kit. `brew upgrade agent-kit` renews only the small command that starts it. That command changes seldom, so most releases of the kit bring nothing for `brew upgrade`.

With a Linux package, the new version of the kit comes with your system's updates, as under [Linux](#linux). `agent-kit update` then moves your accounts to it. The line about a newer version then shows after your system has installed the new package.

## Remove it

```sh
agent-kit remove
```

This takes the kit out of every account. To take it out of one, add the name: `agent-kit remove claude-work`. If the kit moved your own rules to `AGENTS.own.md`, your text goes back where it was, with the changes you made since.

If you installed with Homebrew, remove the command after that, not before, because it is the command that takes the kit out:

```sh
brew uninstall agent-kit
```

`jq`, `gitleaks` and `node` stay if you had them before.

With a Linux package, remove it after `agent-kit remove` too. [Troubleshooting](reference/troubleshooting.md#remove-the-linux-package) has the command for each system.

If you want the kit back later, install it again. It asks which tools to set up and uses the account folders that are still there.

On Windows, remove the command with `install.ps1 -Remove`, as under [Windows](#windows). That also deletes the downloaded kit.

These stay, and you can delete them yourself:

| What | Where |
|---|---|
| Your brain | `~/brain` |
| Account folders, with your logins and chat history | `~/.claude-main` and similar |
| The downloaded kit | `~/.local/share/agent-kit` |
| Your list of accounts and settings for the kit | `~/.config/agent-kit` |
| Logs and files that a cleanup set aside | `~/.local/state/agent-kit` |
| Files `/scaffold` added to a project | `agent-kit.json`, `private/` and the kit's files in `scripts/` |
| The section in a project's `AGENTS.md` or `CLAUDE.local.md` | Between the two lines with `agent-kit:task-tracking` |
| The checks on commit messages and branch names | `commit-msg`, `pre-push`, `hook-scope.sh`, `check-commits.sh` and `check-branch.sh` in the project's `.git/hooks` |

The checks in `.git/hooks` go on refusing after the kit is gone, so delete those five files in each project you set up. A project the kit created from an empty folder may also have a `.mcp.json`, which lets the agent open a browser.

Look into `~/.local/state/agent-kit/held` before you delete the logs. A cleanup puts files there that it was not sure about.
