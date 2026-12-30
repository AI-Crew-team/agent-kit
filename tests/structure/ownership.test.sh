#!/usr/bin/env bash
# Which profile owns which file: parts, a flat repository, nested roots, folders with a fixed meaning; and the findings for
# source and build files that no profile accepts (unowned, unsupported-source, unowned-build, no-profile, unknown-profile).
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly TWO=2 REFUSED=3
readonly GO_PROFILES=(go-server go-command)
readonly PARTS='"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server","profile":"go-server"}}'

new_repo parts; settings "{$PARTS}"
put web/src/main.ts
put web/package.json '{}'
put server/cmd/api/main.go
put server/go.mod 'module example.com/api'
put dev.sh
put scripts/release.py
put docs/schema.sql
put contracts/api.graphql
put .github/scripts/label.js
put web/scripts/build.js
put web/docs/tables.sql
put web/contracts/api.proto
put server/.tools/gen.py
checked
clean "parts, top files and the folders with a fixed meaning"

put tools/a.sh
put tools/deep/b.sh
checked
finds "source outside every root" unowned tools
total "unowned: once per top-most folder" 1

new_repo top-owned; settings "{$PARTS}"; files . "$OVER" .sh top; checked
rule_says "the top files of a parts repository are one owned folder" folder-size "$OVER"
no_rule "top files are owned" unowned

# the folders with a fixed meaning keep their own profile
new_repo fixed; settings "{$PARTS}"
put web/docs/example.ts
put contracts/gen.go
put docs/package.json '{}'
checked
rule_says "code in docs: register a nested root" unsupported-source web/docs roots
finds "code in contracts" unsupported-source contracts
rule_says "docs accepts no build file" unowned-build docs/package.json
new_repo override; settings "{$PARTS,\"layout\":{\"roots\":[{\"path\":\"docs\",\"profile\":\"scripts\"}]}}"
put docs/site/build.ts
checked
clean "a root registered at docs replaces the fixed meaning"

# nested roots take a folder from their parent; the deepest one owns a file
new_repo nested
settings "{$PARTS,\"layout\":{\"roots\":[{\"path\":\"server/trials\",\"profile\":\"scripts\"},{\"path\":\"server/trials/schema\",\"profile\":\"assets\"}]}}"
put server/trials/run.ts
put server/trials/package.json '{}'
put server/trials/schema/api.graphql
checked
clean "a nested root owns its folder"
put server/trials/schema/gen.ts
checked
finds "the deepest root owns the file" unsupported-source server/trials/schema
total "nested: only the deepest root complains" 1

# a flat repository
new_repo flat; flat vue
put src/main.ts
put scripts/build.py
put docs/schema.sql
checked
clean "a flat repository with a profile"

# unsupported-source: once per top-most folder and language; shell and HTML are accepted everywhere
new_repo unsupported; flat vue
put src/native/a.swift
put src/native/deep/b.swift
put src/native/c.kt
put src/setup.sh
put src/index.html
checked
rule_says "a language the profile does not cover" unsupported-source src/native roots
total "once per folder and language" "$TWO"
for profile in go-server swift-ios android python assets; do
  new_repo "shell-$profile"; flat "$profile"; put tools/run.sh; put tools/page.html; checked
  clean "$profile accepts shell and HTML"
done
new_repo scripts-vue; flat scripts; put ui/App.vue; put site/Page.astro; checked
rule_says "scripts has no Vue" unsupported-source ui
rule_says "scripts has no Astro" unsupported-source site

# Go profiles take the CSS and JavaScript of embedded pages, and still no TypeScript, Vue or Python
for profile in "${GO_PROFILES[@]}"; do
  new_repo "pages-$profile"; flat "$profile"
  put internal/platform/pages/page.css
  put internal/platform/pages/page.js
  checked
  clean "$profile accepts CSS and JavaScript"
  put internal/platform/typed/page.ts
  put internal/platform/views/Page.vue
  put internal/platform/tools/gen.py
  checked
  rule_says "$profile has no TypeScript" unsupported-source internal/platform/typed
  rule_says "$profile has no Vue" unsupported-source internal/platform/views
  rule_says "$profile has no Python" unsupported-source internal/platform/tools
  total "$profile: only the three refused languages" "$REFUSED"
done
new_repo scripts-graphql; flat scripts; put tools/query.graphql; put tools/schema.gql; checked
clean "scripts accepts GraphQL"

# testdata and fixtures take any language and ignore build files
new_repo data; flat go-server
put internal/platform/testdata/app.swift
put internal/platform/fixtures/package.json '{}'
put internal/platform/fixtures/page.vue
checked
clean "any language and build file below testdata and fixtures"

# unowned-build: an app cannot pose as scripts or assets
builds=(go.mod Package.swift Cargo.toml pyproject.toml App.csproj build.gradle build.gradle.kts)
new_repo builds; flat scripts
put package.json '{}'
checked
clean "scripts accepts package.json"
for b in "${builds[@]}"; do put "app/$b"; done
checked
for b in "${builds[@]}"; do rule_says "scripts does not accept $b" unowned-build "$b"; done
new_repo assets-build; flat assets; put package.json '{}'; checked
rule_says "assets accepts no build file" unowned-build package.json

# no-profile: never chosen silently
new_repo no-part-profile; settings '{"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server"}}}'
put web/src/main.ts
put server/main.go
put server/go.mod 'module example.com/api'
checked
exits "no profile: exit" "$EXIT_FINDINGS"
rule_says "a part without a profile: both Go profiles fit" no-profile server go-server go-command
rule_says "the line to add and the doc" no-profile '"profile"' docs/structure.md
new_repo no-flat-profile; settings '{}'
put main.py
put pyproject.toml '[project]'
checked
rule_says "a flat repository without a profile: suggestion from the build file" no-profile python docs/structure.md
new_repo no-source; settings '{}'; put README.md; checked
clean "no source, no profile needed"

new_repo unknown; settings '{"parts":{"web":{"path":"web","profile":"vuw"}}}'
put web/src/main.ts
checked
rule_says "an unknown profile lists the known ones" unknown-profile vuw vue scripts
exit "$fails"
