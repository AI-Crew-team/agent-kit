#!/usr/bin/env bash
# bin/tests-affected runs only the suites a change affects, and nothing when it affects none. The test policy around it:
# no commit hook runs a suite, and the tag push still runs them all (bin/release-gate).
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
mkdir -p "$repo/bin" "$repo/docs" "$repo/kit/bin" "$repo/kit/skills/foo" "$repo/tests/lib" "$repo/tests/live" "$repo/tests/area"
cp "$src/bin/tests-affected" "$repo/bin/"
printf '#!/usr/bin/env bash\necho "suites ran: $*"\n' >"$repo/tests/run.sh"; chmod +x "$repo/tests/run.sh"
printf 'source lib/lib.sh\ncat kit/skills/foo/SKILL.md\n' >"$repo/tests/area/foo.test.sh"
printf 'source lib/lib.sh\n"$k/kit/bin/tool"\n' >"$repo/tests/area/tool.test.sh"
printf 'cat kit/skills/foo/SKILL.md\n' >"$repo/tests/live/net.test.sh"
echo a >"$repo/kit/skills/foo/SKILL.md"; echo t >"$repo/kit/bin/tool"; echo h >"$repo/tests/lib/lib.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm base
affected() { ( cd "$repo" && bin/tests-affected "$@" 2>&1 ); }
reset() { git -C "$repo" checkout -q -- .; git -C "$repo" clean -qfd; }

out="$(affected)"; rc=$?; check "no change" 0 "$rc"; contains "nothing to run" "nothing to run" "$out"; lacks "no run" "suites ran" "$out"
echo d >"$repo/docs/d.md"
out="$(affected)"; contains "a file no suite names" "nothing to run" "$out"
reset; echo b >>"$repo/kit/skills/foo/SKILL.md"
out="$(affected)"; contains "the suite naming the file, recorded" "suites ran: --record tests/area/foo.test.sh" "$out"
lacks "not another" "tool.test.sh" "$out"; lacks "never a live suite" "tests/live/" "$out"
reset; echo u >"$repo/kit/bin/tool"
check "--list prints and runs none" "tests/area/tool.test.sh" "$(affected --list)"
reset; echo i >>"$repo/tests/lib/lib.sh"
out="$(affected --list)"; contains "a test helper affects the suites that source it: foo" "foo.test.sh" "$out"; contains "and tool" "tool.test.sh" "$out"
reset; echo '# c' >>"$repo/tests/run.sh"
out="$(affected)"; contains "a runner change no suite names runs nothing" "nothing to run" "$out"
reset; printf 'true\n' >"$repo/tests/area/new.test.sh"
check "an untracked suite is run" "tests/area/new.test.sh" "$(affected --list)"
reset; git -C "$repo" checkout -q -b work; echo v >"$repo/kit/bin/tool"; git -C "$repo" commit -qam tool
check "a committed change counts against main" "tests/area/tool.test.sh" "$(affected --list)"
out="$(affected --nope)"; rc=$?; check "an unknown flag" "$EXIT_USAGE" "$rc"

# another clone merged work: a local main left behind does not make that work part of this change
other_base="$(git -C "$repo" rev-parse main)"
git -C "$repo" update-ref refs/remotes/origin/main work; git -C "$repo" checkout -q -b later work
echo b >>"$repo/kit/skills/foo/SKILL.md"; git -C "$repo" commit -qam foo
check "the change counts from origin/main" "tests/area/foo.test.sh" "$(affected --list)"
check "a BASE given by hand wins" "$(printf 'tests/area/%s.test.sh\n' foo tool)" "$(affected --list "$other_base")"
git -C "$repo" update-ref -d refs/remotes/origin/main

# a root file: only a suite that reads the repo's own copy, not one that makes a fixture of that name
git -C "$repo" checkout -q main; reset
printf 'cat "$src/README.md"\n' >"$repo/tests/area/reads.test.sh"; printf 'echo x >"$tmp/repo/README.md"\n' >"$repo/tests/area/fixture.test.sh"
printf 'cd "$src" || exit 1\ncat README.md\n' >"$repo/tests/area/cds.test.sh"
git -C "$repo" add tests; git -C "$repo" commit -qm roots; echo r >"$repo/README.md"
check "a root file: the readers of the repo copy" "$(printf 'tests/area/cds.test.sh\ntests/area/reads.test.sh')" "$(affected --list)"

# a hook test runs when its hook changes; on main the change is everything since the last release tag
reset; mkdir -p "$repo/kit/hooks/guard"; echo true >"$repo/kit/hooks/guard/test.sh"; echo r >"$repo/kit/hooks/guard/run.sh"
git -C "$repo" add kit; git -C "$repo" commit -qm hook; git -C "$repo" tag v1.0.0
check "nothing since the tag" "tests-affected: the change affects no suite; nothing to run" "$(affected --list)"
echo s >>"$repo/kit/hooks/guard/run.sh"; git -C "$repo" commit -qam "change the hook"
check "a change committed on main counts since the tag" "kit/hooks/guard/test.sh" "$(affected --list)"

# a suite that reads the folder of a changed file is affected; one that only makes a folder of that name, or reads all of kit/, is not
reset; mkdir -p "$repo/kit/notes"; echo n >"$repo/kit/notes/n.md"
printf 'find "$src/kit/notes" -type f\n' >"$repo/tests/area/folder.test.sh"; printf 'cat "$src/kit/notes/$n.md"\n' >"$repo/tests/area/names.test.sh"
printf 'mkdir -p "$tmp/kit/notes"\n# reads $src/kit/notes\ncat "$src/kit/notes-old/$n.md"\n' >"$repo/tests/area/makes.test.sh"
printf 'cp -R "$src"/kit/notes/. "$tmp/"\n' >"$repo/tests/area/dot.test.sh"; printf 'cp -R "$src/kit" "$tmp/"\n' >"$repo/tests/area/top.test.sh"
printf '# reads: bin kit\ngrep -r x kit\n' >"$repo/tests/area/says.test.sh"; printf 'mkdir "$tmp/kit"; ls kit\n' >"$repo/tests/area/bare.test.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm folders; git -C "$repo" tag v1.1.0; echo m >>"$repo/kit/notes/n.md"
check "a file in a folder: the suites that read the folder" "$(printf 'tests/area/%s.test.sh\n' dot folder names)" "$(affected --list)"
reset

# a folder of three parts counts however deep the file is; one of two parts (kit/bin) only for a file right in it
mkdir -p "$repo/kit/bin/gates/parts" "$repo/kit/bin/host"; echo g >"$repo/kit/bin/gates/parts/g"; echo h >"$repo/kit/bin/host/h"
printf 'ls "$src/kit/bin"\n' >"$repo/tests/area/bins.test.sh"; printf '# reads: kit/bin/gates\n' >"$repo/tests/area/gates.test.sh"
printf 'cat kit/bin/gates/other\n' >"$repo/tests/area/sibling.test.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm deep; git -C "$repo" tag v1.2.0; echo m >>"$repo/kit/bin/gates/parts/g"
check "a file deep in a folder: the readers of the near folder" "tests/area/gates.test.sh" "$(affected --list)"
reset; echo m >>"$repo/kit/bin/new"
check "a file right in kit/bin: the readers of kit/bin" "tests/area/bins.test.sh" "$(affected --list)"
reset

# a top folder other than kit, bin and tests is small: a suite that reads it whole is affected
mkdir -p "$repo/packaging/linux"; echo p >"$repo/packaging/linux/p"; printf '# reads: packaging\n' >"$repo/tests/area/pack.test.sh"
printf 'cp -R "$src/packaging" "$tmp/"\n' >"$repo/tests/area/packs.test.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm packaging; git -C "$repo" tag v1.3.0; echo m >>"$repo/packaging/linux/p"
check "a small top folder: its readers" "$(printf 'tests/area/%s.test.sh\n' pack packs)" "$(affected --list)"
reset

# kit/README.md is not every README.md
printf 'cat "$src/kit/README.md"\n' >"$repo/tests/area/kitreadme.test.sh"; printf 'cat "$k/README.md"\n' >"$repo/tests/area/kreadme.test.sh"
echo k >"$repo/kit/README.md"; git -C "$repo" add -A; git -C "$repo" commit -qm readme; git -C "$repo" tag v1.4.0; echo m >>"$repo/kit/README.md"
check "a file right in kit/: by its path, not its bare name" "$(printf 'tests/area/%s.test.sh\n' kitreadme kreadme)" "$(affected --list)"
reset

# the policy in lefthook.yml: nothing before the tag push starts a suite
hooks="$(awk '/^[a-z][a-z-]*:/ { on = ($0 != "pre-push:") } on' "$src/lefthook.yml")"
lacks "no commit hook runs the runner" "tests/run.sh" "$hooks"
lacks "nor the affected runner" "tests-affected" "$hooks"
contains "the tag push keeps the release gate" "release-gate" "$(cat "$src/lefthook.yml")"

[ "$fails" = 0 ] && echo "tests-affected: all tests pass"
exit "$fails"
