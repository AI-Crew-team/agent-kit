#!/usr/bin/env bash
# install --target grok: AGENTS.md, kit-bin, kit-docs, kit-agents and the skills tagged grok, the deny list and BRAIN_DIR
# merged into config.toml, the guard hook in hooks/agent-kit.json; update and doctor know the target; the Lanify
# connector's entries stay as they are. Fake kit and fake homes under mktemp; never a real ~/.grok, no grok run.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/fake-kit.sh"
readonly EXIT_USAGE=2
readonly TARGET=grok
readonly HOOK_LIMIT_S=60
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/user"; mkdir -p "$HOME"
export AGENT_KIT_KILL_GUARD_LOG="$tmp/kg.jsonl"
kit="$tmp/kit"; brain="$tmp/brain"; home="$tmp/grok-home"
readonly OTHER_LIMIT_S=5   # a limit that is not the kit's
fake_kit "$kit" "$brain"
fake_skill "$kit/skills" tagged 'claude, grok'
fake_skill "$kit/skills" plain 'claude, codex'
fake_skill "$kit/skills" typed grok 'disable-model-invocation: true'
fake_skill "$brain/skills" btagged grok
fake_skill "$brain/skills" bplain codex
config="$home/config.toml"; hooks="$home/hooks/agent-kit.json"; rules="$home/AGENTS.md"
gk() { "$kit/bin/install" --target "$TARGET" --profile "$home" "$@" 2>&1; }

# The home as a person with the Lanify connector has it.
lanify="exec '$HOME/.local/bin/lanify' hook "
mkdir -p "$home/hooks" "$home/skills/mine"; echo mine >"$home/skills/mine/SKILL.md"; echo '{"k":1}' >"$home/auth.json"
jq -n --arg c "$lanify" --argjson t "$OTHER_LIMIT_S" '{hooks: {PreToolUse: [{hooks: [{type: "command", command: ($c + "pre-tool-use"), timeout: $t}]}]}}' >"$home/hooks/lanify.json"
cat >"$config" <<'T'
# my settings
model = "x"

[mcp_servers.lanify]
command = "/usr/local/bin/lanify"
args = ["mcp"]

[permission]
deny = ["Bash(sudo *)"]
allow = ["Bash(git status)"]
T
original="$(snap_dir "$home")"; original_config="$(cat "$config")"; lanify_hooks="$(cat "$home/hooks/lanify.json")"

# Dry run writes nothing.
out="$(gk --brain "$brain" --dry-run)"; check "dry run" 0 $?
same "dry run changed the home" "$original" "$(snap_dir "$home")"
contains "dry run lists the tagged link" "skills/tagged" "$out"
contains "dry run lists a deny rule" "Bash(rm -r*)" "$out"
contains "dry run lists the guard hook" "hooks/agent-kit.json" "$out"

# Install.
out="$(gk --brain "$brain")"; check "grok install" 0 $?
grep -qx '# global rules' "$rules" || { echo "  AGENTS.md lacks the kit rules"; fails=$((fails+1)); }
grep -qx -e '- brain rule' "$rules" || { echo "  AGENTS.md lacks the brain rules"; fails=$((fails+1)); }
grep -qxF "Read \`$brain/index.md\` at the start of every session." "$rules" || { echo "  AGENTS.md lacks the brain pointer"; fails=$((fails+1)); }
[ ! -L "$rules" ] || { echo "  AGENTS.md is a link"; fails=$((fails+1)); }
for l in kit-bin:bin kit-docs:docs kit-agents:agents skills/tagged:skills/tagged skills/typed:skills/typed; do
  [ "$(readlink "$home/${l%%:*}")" = "$kit/${l#*:}" ] || { echo "  ${l%%:*} not linked"; fails=$((fails+1)); }
done
[ "$(readlink "$home/skills/btagged")" = "$brain/skills/btagged" ] || { echo "  tagged brain skill not linked"; fails=$((fails+1)); }
[ ! -e "$home/skills/plain" ] && [ ! -e "$home/skills/bplain" ] || { echo "  an untagged skill was linked"; fails=$((fails+1)); }
for f in CLAUDE.md settings.json rules agents .env; do [ ! -e "$home/$f" ] || { echo "  $f written for grok"; fails=$((fails+1)); }; done

# The deny list, in the forms Grok reads; the person's own settings stay.
holds "the config keeps the person's settings" "$config" \
  '.model == "x" and .permission.allow == ["Bash(git status)"] and .mcp_servers.lanify.args == ["mcp"]'
want="$(jq -cn '["Bash(sudo *)", "Bash(git reset --hard*)", "Bash(rm -r*)", "Bash(security find-generic-password * -w*)",
  "Read(~/.ssh/**)", "Read(**/.env)", "Read(**/.env.*.local)"] | sort')"
same "deny list" "$want" "$(toml "$config" '.permission.deny | sort')"
holds "BRAIN_DIR reaches Grok's commands" "$config" ".env.BRAIN_DIR == \"$brain\""
contains "names what has no Grok rule" "no Grok rule for: Read(/.claude.json)" "$out"
contains "names the Edit entry" "no Grok rule for: Edit(/hooks/**)" "$out"

# The guard hook: the whole limit its header asks for, a deny when it fails, and the installed command really refuses.
jq -e --arg c "bash '$kit/hooks/command-guard/run.sh' grok" --argjson t "$HOOK_LIMIT_S" \
  '.hooks.PreToolUse == [{hooks: [{type: "command", command: $c, timeout: $t, failClosed: true}]}]' "$hooks" >/dev/null ||
  { echo "  hooks/agent-kit.json is wrong:"; sed 's/^/    /' "$hooks"; fails=$((fails+1)); }
guard="$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$hooks")"
payload="$(jq -nc --arg d "$tmp" '{toolName: "run_terminal_command", toolInput: {command: "rm -rf build"}, cwd: $d, sessionId: "s"}')"
contains "the installed guard denies" '"decision":"deny"' "$(GROK_HOME="$home" sh -c "$guard" <<<"$payload")"
same "the Lanify hook file changed" "$lanify_hooks" "$(cat "$home/hooks/lanify.json")"
jq -e --arg t "$TARGET" '.target == $t and ([.rendered[].kind] == ["rules"])' "$home/.agent-kit/manifest.json" >/dev/null ||
  { echo "  manifest wrong"; fails=$((fails+1)); }

# Rerun is a no-op; target changes and --project are refused.
before="$(snap_dir "$home")"; out="$(gk --brain "$brain")"; check "rerun" 0 $?; contains "rerun no-op" "nothing to change" "$out"
same "rerun changed the home" "$before" "$(snap_dir "$home")"
out="$("$kit/bin/install" --profile "$home" 2>&1)"; check "grok to claude refused" "$EXIT_USAGE" $?; contains "target change named" "installed as --target grok" "$out"
out="$(gk --project x)"; check "--project refused" "$EXIT_USAGE" $?

# Doctor: clean, then drift.
doctor() { "$kit/bin/doctor" --profile "$home" 2>&1; }
out="$(doctor)"; check "doctor clean" 0 $?
lacks "doctor: no link or render failure" "rerun install" "$out"
contains "doctor: guard ok" "guard hook registered in hooks/agent-kit.json" "$out"
contains "doctor: folder trust" "trust" "$out"
contains "doctor: deny rules" "deny rules present" "$out"
cp "$hooks" "$tmp/hooks.bak"; cp "$config" "$tmp/config.bak"
rm "$hooks"; out="$(doctor)"; check "doctor: no guard file fails" 1 $?; contains "doctor: guard removed" "guard hook is not registered" "$out"
jq --argjson t "$OTHER_LIMIT_S" '.hooks.PreToolUse[0].hooks[0].timeout = $t' "$tmp/hooks.bak" >"$hooks"; out="$(doctor)"; contains "doctor: short limit" "guard hook is not registered" "$out"
for extra in '{}' "$(cat "$tmp/hooks.bak")"; do
  { cat "$tmp/hooks.bak"; echo "$extra"; } >"$hooks"
  out="$(doctor)"; check "doctor: more than one object in the hooks file" 1 $?
  contains "doctor: more than one object in the hooks file" "guard hook is not registered" "$out"
done
cp "$tmp/hooks.bak" "$hooks"
grep -v 'rm -r' "$tmp/config.bak" >"$config"; out="$(doctor)"; contains "doctor: a deny rule is gone" "Bash(rm -r*)" "$out"
cp "$tmp/config.bak" "$config"
mkdir -p "$kit/skills/late"; fake_skill "$kit/skills" late grok
out="$(doctor)"; contains "doctor: new tagged skill" "skills/late: in the kit but not installed" "$out"
lacks "doctor: untagged skill ignored" "skills/plain" "$out"
rm -rf "$kit/skills/late"

# A kit that drops a deny entry takes its rule out again.
cp "$kit/settings/claude/deny.json" "$tmp/deny.bak"
jq '.permissions.deny -= ["Bash(rm -r*)"]' "$tmp/deny.bak" >"$kit/settings/claude/deny.json"
out="$(gk --brain "$brain")"; check "a dropped entry" 0 $?
holds "the dropped rule is gone" "$config" '(.permission.deny | index("Bash(rm -r*)")) == null'
holds "the person's rule stays" "$config" '.permission.deny | index("Bash(sudo *)") != null'
cp "$tmp/deny.bak" "$kit/settings/claude/deny.json"
out="$(gk --brain "$brain")"; check "the entry back" 0 $?

# Uninstall leaves the home as it was, byte for byte.
out="$(gk --uninstall)"; check "uninstall" 0 $?
same "home differs after uninstall" "$original" "$(snap_dir "$home")"
same "config.toml differs after uninstall" "$original_config" "$(cat "$config")"
same "the Lanify hook file after uninstall" "$lanify_hooks" "$(cat "$home/hooks/lanify.json")"

# Another writer reformats config.toml between install and uninstall: the kit's entries still go, the person's stay.
out="$(gk --brain "$brain")"; check "install again" 0 $?
"$TOML_PYTHON" -I - "$config" <<'PY'
import sys, tomllib
path = sys.argv[1]
data = tomllib.load(open(path, "rb"))
def q(v):
    if isinstance(v, list):
        return "[" + ",".join(q(x) for x in v) + "]"
    return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'
lines = ['model = ' + q(data["model"]), "[env]"] + ["%s = %s" % (k, q(v)) for k, v in data["env"].items()]
lines += ["[permission]"] + ["%s = %s" % (k, q(v)) for k, v in data["permission"].items()]
open(path, "w").write("\n".join(lines) + "\n")
PY
out="$(gk --uninstall)"; check "uninstall after a rewrite" 0 $?
holds "only the person's entries are left" "$config" '.permission.deny == ["Bash(sudo *)"] and (.env.BRAIN_DIR == null)'

# A home with nothing in it gets both files, and loses them again.
fresh="$tmp/fresh"; mkdir -p "$fresh"
out="$("$kit/bin/install" --target "$TARGET" --profile "$fresh" 2>&1)"; check "fresh home" 0 $?
holds "fresh home has the deny list" "$fresh/config.toml" '.permission.deny | index("Bash(rm -r*)") != null'
holds "no brain, no BRAIN_DIR" "$fresh/config.toml" '.env == null'
[ -f "$fresh/hooks/agent-kit.json" ] || { echo "  fresh home has no guard hook"; fails=$((fails+1)); }
out="$("$kit/bin/install" --target "$TARGET" --profile "$fresh" --uninstall 2>&1)"; check "fresh uninstall" 0 $?
[ ! -e "$fresh/config.toml" ] && [ ! -e "$fresh/hooks/agent-kit.json" ] || { echo "  the kit's files stay after uninstall: $(ls -R "$fresh")"; fails=$((fails+1)); }

# A person's own rules file stops the install unless --keep-own-rules moves it, as in the other tools.
own="$tmp/own"; mkdir -p "$own"; echo 'my rules' >"$own/AGENTS.md"
out="$("$kit/bin/install" --target "$TARGET" --profile "$own" 2>&1)"; check "own rules stop the install" 1 $?; contains "names the flag" "--keep-own-rules" "$out"
out="$("$kit/bin/install" --target "$TARGET" --profile "$own" --keep-own-rules 2>&1)"; check "--keep-own-rules" 0 $?
grep -qx 'my rules' "$own/AGENTS.md" && [ "$(cat "$own/AGENTS.own.md")" = 'my rules' ] || { echo "  own rules not kept"; fails=$((fails+1)); }
out="$("$kit/bin/install" --target "$TARGET" --profile "$own" --uninstall 2>&1)"; check "own rules back" 0 $?
[ "$(cat "$own/AGENTS.md")" = 'my rules' ] && [ ! -e "$own/AGENTS.own.md" ] || { echo "  own rules not restored"; fails=$((fails+1)); }

# update knows the target.
repo="$tmp/repo"; remote="$tmp/remote.git"; uhome="$tmp/uhome"; mkdir -p "$repo" "$uhome"
cp -R "$kit" "$repo/kit"
git init -q --bare "$remote"; git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" add kit; git -C "$repo" commit -qm kit; git -C "$repo" tag v1.0.0
git -C "$repo" remote add origin "$remote"; git -C "$repo" push -q origin main v1.0.0
export AGENT_KIT_RELEASES="$tmp/releases"
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.0 --target "$TARGET" 2>&1)"; check "update first install" 0 $?
[ -L "$uhome/skills/tagged" ] || { echo "  update did not install the skills: $out"; fails=$((fails+1)); }
contains "the release's guard is registered" "$AGENT_KIT_RELEASES" "$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$uhome/hooks/agent-kit.json")"
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.0 2>&1)"; check "update reads the target from the manifest" 0 $?
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.0 --target claude 2>&1)"; check "update refuses another target" "$EXIT_USAGE" $?

# An update to the next release leaves the connector's entries as they are.
cp "$home/hooks/lanify.json" "$uhome/hooks/lanify.json"
printf '\n[mcp_servers.lanify]\ncommand = "/usr/local/bin/lanify"\n' >>"$uhome/config.toml"
connector="$(cat "$uhome/hooks/lanify.json")"; connector_config="$(toml "$uhome/config.toml" .mcp_servers.lanify.command)"
same "the connector's server is in the file before the update" '"/usr/local/bin/lanify"' "$connector_config"
echo more >>"$repo/kit/docs/note.txt"; git -C "$repo" commit -qam more; git -C "$repo" tag v1.0.1; git -C "$repo" push -q origin main v1.0.1
out="$("$repo/kit/bin/update" --profile "$uhome" --tag v1.0.1 2>&1)"; check "update to the next release" 0 $?
same "update changed the Lanify hook file" "$connector" "$(cat "$uhome/hooks/lanify.json")"
same "update changed the Lanify server" "$connector_config" "$(toml "$uhome/config.toml" .mcp_servers.lanify.command)"
exit "$((fails > 0))"
