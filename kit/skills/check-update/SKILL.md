---
name: check-update
description: Check that the kit update took in this profile and this project. Use when the user types /check-update, after pulling a new kit version or when the session-start update check printed a finding. Runs kit-bin/doctor with --live on the profile and the current folder, explains every failure in plain words with the command or edit that fixes it, and makes a named edit only after the user's yes.
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  reviewed: 2026-12-09
---
# Check update

Confirms that the profile runs the newest kit and that the project in the current folder has every manual step a release asked for. It ends with a pass or a list of fixes.

1. **Run doctor.** The profile is `$CLAUDE_CONFIG_DIR`, or `~/.claude` when that is unset. Run this with the Bash tool's `run_in_background: true`. It takes one to three minutes, and the live part starts one headless session that costs about a cent:

   ```
   kit-bin/doctor --profile PROFILE --project "$PWD" --live
   ```

   `kit-bin` is the link in the profile folder. When the current folder is the user's home or holds no project, leave out `--project` only, and say that the project checks were skipped. The live part still runs, in the current folder.

2. **Read the result.** The last line is `doctor: N failed, M warnings`. Take every `FAIL` and `warn` line, plus the indented lines under a `FAIL`, which hold the fix.

3. **Report.** All passed: say so in one line, with the cost line. Otherwise give one bullet per finding:
   - what is wrong, in plain words
   - the exact command or edit that fixes it, from doctor's line
   - who acts: a command for the user to run, or an edit you can make

   Leave out the warning "installed from a working checkout" for a profile installed from a git clone. Installing from a clone with `kit/bin/install` is supported.

4. **Fix only on a yes.** For an edit inside the project, such as a line in `.mcp.json`, show the edit and ask. Make it only after the user's yes for that edit. Commands that rerun install, pull or update change the profile: give them for the user to run, and never run them yourself. For an account of the `agent-kit` command, the update is `agent-kit update`. Then run step 1 again and report the new result.

## Gotchas

- `doctor --live` runs the project's own hooks and MCP servers without a trust prompt. Run it only in a folder the user named or is working in.
- A live failure saying that bg-job "did not refuse" can mean the model never ran the command. Before you call it a broken hook, read the events file that doctor names.
- doctor reads and never writes. A finding stays until its fix is made and install is rerun. Running doctor again changes nothing on its own.

## Done when

- doctor ran to its last line, `doctor: N failed, M warnings`.
- Each FAIL and warn line has a bullet with its fix, or the reply says all passed.
- Every file you changed was an edit that the user said yes to.
