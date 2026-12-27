# Vetting a tool before adopting it

Before the kit, a project or a machine takes on a new tool, skill, plugin, MCP server or package, it goes through these six checks. A check may fail with a written reason; the verdict and the reason go in a log you keep yourself. Weigh the checks by what the tool can touch (check 6): a local read-only linter needs less than anything that runs with your credentials.

1. **Age and activity.** Older than a year, and active in the last 12 months (a release or commits).
2. **Maintainers.** More than one active person, or an organisation. A single maintainer is a risk to name, not a veto.
3. **Adoption.** Packaged by Homebrew or mise, or in wide use (stars, downloads, dependants).
4. **Licence.** Known and compatible with how it is used. A GPL tool that runs locally and isn't shipped is fine.
5. **Pinned version.** An exact version in a committed file (`mise.toml`, a lockfile, a plugin version). For npm packages, pnpm's `minimumReleaseAge` holds a release back until it is a week old.
6. **What it can touch.** Files, network, credentials, other processes. Prefer read-only and local; anything with network or credential access needs a reason in the log.

Skills and plugins also need: read every file before installing, and no named tracker or project in a shared skill.
