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
# the fixture's own bin/hook-inputs.tsv; tests/selection/hook-inputs.test.sh tests the repository's
table="$repo/bin/hook-inputs.tsv"; echo '# hook, kind, path' >"$table"
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3"; }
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

# the Linux package suites belong to the check of the pull request: only --linux-only gives them, and the others say so
printf '# reads: packaging/one README.md\n' >"$repo/tests/linux-a.test.sh"; printf 'cat "$src/packaging/two"\n' >"$repo/tests/linux-b.test.sh"
mkdir "$repo/packaging"; touch "$repo/packaging/one" "$repo/packaging/two"
git -C "$repo" add -A; git -C "$repo" commit -qm linux
check "no change: no Linux suite" "" "$(affected --list-paths --linux-only HEAD)"
echo x >"$repo/packaging/one"; echo x >"$repo/kit/bin/tool"
check "--linux-only: the affected Linux suite alone" tests/linux-a.test.sh "$(affected --list-paths --linux-only HEAD)"
for kind in "" --non-hooks; do
  # shellcheck disable=SC2086  # no kind is no argument
  check "${kind:-no kind}: without the Linux suites" tests/area/tool.test.sh "$(cd "$repo" && bin/tests-affected --list-paths $kind HEAD 2>/dev/null)"
  # shellcheck disable=SC2086
  contains "${kind:-no kind}: says which are left out" "left to the pull request's check 'linux package tests': tests/linux-a.test.sh" "$(affected --list-paths $kind HEAD)"
done
check "--hooks-only says nothing of them" "" "$(affected --list-paths --hooks-only HEAD)"
git -C "$repo" checkout -q -- kit
out="$(affected)"; check "only a Linux suite is affected: a good end" 0 $?; contains "only a Linux suite is affected: nothing runs here" "nothing to run" "$out"; lacks "and no runner" "suites ran" "$out"
reset; echo x >"$repo/README.md"
check "a root file on a reads line" tests/linux-a.test.sh "$(affected --list-paths --linux-only HEAD)"
reset

# which real Linux suites a real file picks: the repository as it is, with one line more in that file
clone="$tmp/clone"; git clone -q --no-hardlinks "$src" "$clone"
(cd "$src" && git ls-files -co --exclude-standard -z | while IFS= read -r -d '' f; do [ ! -e "$f" ] || printf '%s\0' "$f"; done | tar --null -T - -cf -) | tar -C "$clone" -xf -
git -C "$clone" add -A; git -C "$clone" -c user.name=t -c user.email=t@example.com commit -qm now --allow-empty --no-gpg-sign
# picks FILE NAME...: a change to FILE selects tests/linux-NAME.test.sh, each of them and no other
picks() {
  local file="$1" name want=""; shift
  for name in "$@"; do want="$want${want:+$'\n'}tests/linux-$name.test.sh"; done
  [ -f "$clone/$file" ] || { echo "  no $file"; fails=$((fails + 1)); return; }
  echo >>"$clone/$file"
  check "$file picks its Linux suites" "$want" "$(cd "$clone" && bin/tests-affected --list-paths --linux-only HEAD 2>&1)"
  git -C "$clone" checkout -q -- .
}
for file in packaging/lib.sh tests/linux/build.sh tests/linux/common.sh tests/lib/dist.sh tests/results/incomplete.sh .github/workflows/linux-package-tests.yml; do
  picks "$file" package publish repo wrapper-takeover wrapper
done
picks packaging/linux/agent-kit.sh package publish wrapper-takeover wrapper
picks agent-kit wrapper-takeover wrapper
picks install.sh wrapper-takeover wrapper
picks LICENSE package
picks packaging/apk.py package publish repo
picks packaging/build-linux-repo package publish repo
picks packaging/build-linux-packages package publish
picks packaging/publish-linux package publish
picks .github/workflows/linux.yml publish
picks docs/guide.md

# a hook test runs when its hook changes; on main the change is everything since the last release tag
reset; mkdir -p "$repo/kit/hooks/guard"; echo true >"$repo/kit/hooks/guard/test.sh"; echo r >"$repo/kit/hooks/guard/run.sh"
row guard none - >>"$table"
git -C "$repo" add kit bin; git -C "$repo" commit -qm hook; git -C "$repo" tag v1.0.0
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

# a helper reaches the suites that source it, by a path from their own folder or from $src, also through another helper; a line
# that only prints a source line does not count
mkdir -p "$repo/tests/area/parts" "$repo/tests/far"; echo d >"$repo/tests/area/parts/deep.sh"
printf 'source "$(dirname "${BASH_SOURCE[0]}")/deep.sh"\n' >"$repo/tests/area/parts/near.sh"
printf 'source "$(dirname "$0")/parts/near.sh"\n' >"$repo/tests/area/beside.test.sh"
printf '  . "$(dirname "$0")/../area/parts/near.sh"   # shared\n' >"$repo/tests/far/across.test.sh"
printf 'source "$src/tests/area/parts/near.sh"\n' >"$repo/tests/far/root.test.sh"
printf "put 'source \"\$(dirname \"\$0\")/../area/parts/near.sh\"'\n" >"$repo/tests/far/prints.test.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm helpers; git -C "$repo" tag v1.5.0
sourcing="$(printf 'tests/%s.test.sh\n' area/beside far/across far/root)"
echo m >>"$repo/tests/area/parts/deep.sh"; check "a helper of a helper" "$sourcing" "$(affected --list)"
reset; rm "$repo/tests/area/parts/deep.sh"; check "a deleted helper" "$sourcing" "$(affected --list)"
reset; git -C "$repo" mv tests/area/parts/deep.sh tests/area/parts/other.sh; check "a renamed helper: its old name" "$sourcing" "$(affected --list)"
git -C "$repo" reset -q --hard

# a folder name is compared as it is written, not as a pattern
mkdir -p "$repo/kit/a+(b)"; echo n >"$repo/kit/a+(b)/n.md"; printf 'ls "$src/kit/a+(b)"\n' >"$repo/tests/area/odd.test.sh"; printf 'ls "$src/kit/aab"\n' >"$repo/tests/area/like.test.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm odd; git -C "$repo" tag v1.6.0; echo m >>"$repo/kit/a+(b)/n.md"
check "a folder with signs in its name" "tests/area/odd.test.sh" "$(affected --list)"
reset

# --list-paths, for a program: paths and nothing else, and a BASE that is said
check "paths of no change: no output" "" "$(affected --list-paths HEAD)"
echo m >>"$repo/kit/hooks/guard/run.sh"; echo m >>"$repo/kit/bin/tool"
readers="$(printf 'tests/area/%s.test.sh\n' bins tool)"
check "paths of both kinds" "$(printf '%s\n' kit/hooks/guard/test.sh "$readers")" "$(affected --list-paths HEAD)"
check "only the hooks" "kit/hooks/guard/test.sh" "$(affected --list-paths --hooks-only HEAD)"
check "only the others" "$readers" "$(affected --list-paths --non-hooks HEAD)"
refuses() {   # refuses LABEL TEXT ARG...: exit 2, TEXT on stderr, nothing on stdout
  local label="$1" text="$2" out rc; shift; shift
  out="$(cd "$repo" && bin/tests-affected "$@" 2>"$tmp/err")"; rc=$?
  check "$label" "$EXIT_USAGE" "$rc"; check "$label: no list" "" "$out"; contains "$label" "$text" "$(cat "$tmp/err")"
}
refuses "paths without a BASE" usage --list-paths
refuses "both filters" usage --list-paths --hooks-only --non-hooks HEAD
refuses "two bases" usage --list-paths HEAD main
refuses "a BASE that is not there" "no merge base of nowhere" --list-paths nowhere
refuses "an unknown option" usage --list-paths --hooks HEAD
refuses "two kinds" usage --list-paths --linux-only --hooks-only HEAD
reset

# the hook table must fit the hooks, or there is no answer
broken() { refuses "$1" "$2" --list-paths HEAD; git -C "$repo" reset -q --hard; git -C "$repo" clean -qfd; }
echo x >"$repo/kit/bin/new"
row gone none - >>"$table"; broken "a row for no hook" "not there: gone"
row guard runtime kit/bin/gone >>"$table"; broken "an input that is gone" "not there: kit/bin/gone"
row guard runtime kit/bin >>"$table"; broken "a folder without its slash" "not there: kit/bin"
row guard runtime kit/bin/tool >>"$table"; broken "none and an input" "none and an input"
row guard needs kit/bin/tool >>"$table"; broken "an unknown kind" "malformed row"
echo "guard runtime kit/bin/tool" >>"$table"; broken "a row without tabs" "malformed row"
row guard none - >>"$table"; broken "a row twice" "twice"
mkdir "$repo/kit/hooks/late"; echo true >"$repo/kit/hooks/late/test.sh"; broken "a hook without a row" "no row for the hook late"
rm "$repo/kit/hooks/guard/test.sh"; broken "a hook without its test" "no test.sh in kit/hooks/guard"
rm "$table"; broken "no table" "cannot read"
rm -r "${repo:?}/kit/hooks/guard"; echo '# none' >"$table"
check "a hook removed with its row" "" "$(affected --list-paths --hooks-only HEAD)"
git -C "$repo" reset -q --hard

# a git that fails is no small change
real_git="$(command -v git)"; mkdir "$tmp/shim"
for part in "ls-files -z" "--others" "diff"; do
  printf '#!/usr/bin/env bash\ncase " $* " in *" %s "*) exit 1 ;; esac\nexec "%s" "$@"\n' "$part" "$real_git" >"$tmp/shim/git"; chmod +x "$tmp/shim/git"
  PATH="$tmp/shim:$PATH" refuses "git $part fails" "tests-affected: cannot" --list-paths HEAD
done

# the policy in lefthook.yml: nothing before the tag push starts a suite
hooks="$(awk '/^[a-z][a-z-]*:/ { on = ($0 != "pre-push:") } on' "$src/lefthook.yml")"
lacks "no commit hook runs the runner" "tests/run.sh" "$hooks"
lacks "nor the affected runner" "tests-affected" "$hooks"
contains "the tag push keeps the release gate" "release-gate" "$(cat "$src/lefthook.yml")"

[ "$fails" = 0 ] && echo "tests-affected: all tests pass"
exit "$fails"
