# Suggested technologies

Offer these only to a person who cannot name a technology. They are suggestions, not a limit: a person who names another technology goes through the lookup in SKILL.md.

Each line below is `- key: ` and one value in backticks. A list is a JSON array. The skill copies a row into the answers file with `jq`. These keys are answers file keys: `generator`, `needs`, `check`, `test_paths`, `test_file`, `runtime_paths`, `profile`, `preview`, `preview_stop`, `package_manager`, `mutation_tool`, `mutation_reader`, `mutation_test`, `mutation_install`. These three are not: `package` is the generator's package, the key of its vetting row; `recommended` marks the choice to recommend; `sources` are the pages the facts come from, shown at the playback.

These are the kit's house rows. Three are proven by a real run: Vue 3, the Go server and the SwiftUI Mac app. Four are written from the official docs and marked `Not run here`: iOS, Android, WinUI 3 and GTK 4. The checks name the lines `Run on <date>:` for a proven row.

Rules that hold for every row:

- The generator asks no questions and writes in the current folder, which the script has made empty. It leaves its dependencies installed, because the script's stack check runs right after it.
- The four `mutation_*` keys go together. A row without them can only have mutation testing off. Only the Vue row has them. The tool command mutates only the lines in `$MUTATION_RANGES` and writes its report to `$MUTATION_REPORT` (`kit-docs/project-adapter.md` in the agent config folder). The install command pins the tool's major version, writes its config and adds the folders a run leaves behind to `.gitignore`.
- A row may have the optional lines `lint`, `format` and `up`, the commands of the root task runner when the product has several parts (`references/layout.md`). The skill copies a row into `part_stacks` for each part; the web row's `mutation_*` lines do not go into `part_stacks`.
- No generator command writes AGENTS.md or CLAUDE.md. The script writes both and would overwrite them.
- `<name>` in a generator is the project name, filled in by the skill. A row whose tool restricts names (a C# namespace, an Android package) says so in its prose. When the name does not fit, ask for another name before the playback.
- A web preview refuses to start when anything already answers on its port. Otherwise it starts the app in its own process group in the background with its output thrown away, writes the group leader's PID to `private/preview-PORT.pid`, waits up to 60 or 90 seconds for the address to answer, then prints it. When the server dies or never answers, it ends its group, removes the file and exits 1. Its stop command ends the group in that file and removes the file. With no file it ends nothing. No row ends a process by port or by name. A desktop or mobile row keeps the template's placeholder, because nothing prints an address. A server row starts the server the same way a web row does.

## Rows

### Vue 3 (web)
- generator: `pnpm create vue@3 . --ts --pinia --vitest --playwright --bare --force && pnpm install && pnpm add @vueuse/core && pnpm add -D oxlint oxlint-tsgolint oxfmt && pnpm pkg set scripts.test="vitest run --dir src" scripts.lint="oxlint --type-aware" scripts.fmt=oxfmt && mkdir -p src/modules/tasks/domain/__tests__ src/modules/tasks/data src/modules/tasks/ui && printf '%s\n' 'export interface Task {' '  id: string;' '  title: string;' '  done: boolean;' '}' '' 'export function createTask(id: string, title: string): Task {' '  if (title.trim() === "") {' '    throw new Error("task title is empty");' '  }' '  return { id, title, done: false };' '}' '' 'export function complete(task: Task): Task {' '  return { ...task, done: true };' '}' >src/modules/tasks/domain/task.ts && printf '%s\n' 'import { describe, expect, it } from "vitest";' '' 'import { complete, createTask } from "../task";' '' 'describe("task", () => {' '  it.each([' '    ["valid", "write the report", false],' '    ["empty", "  ", true],' '  ])("createTask with a %s title", (_name, title, fails) => {' '    if (fails) {' '      expect(() => createTask("1", title)).toThrow();' '    } else {' '      expect(createTask("1", title).title).toBe(title);' '    }' '  });' '' '  it("completes a task", () => {' '    expect(complete(createTask("1", "write the report")).done).toBe(true);' '  });' '});' >src/modules/tasks/domain/__tests__/task.spec.ts && printf '%s\n' 'import { createTask, type Task } from "../domain/task";' '' 'export const tasks: Task[] = [];' '' 'export function addTask(title: string): Task {' '  const task = createTask(String(tasks.length + 1), title);' '  tasks.push(task);' '  return task;' '}' >src/modules/tasks/data/tasks.ts && printf '\074script setup lang="ts"\076\nimport { tasks } from "../data/tasks";\n\074/script\076\n\n\074template\076\n  \074ul\076\n    \074li v-for="task in tasks" :key="task.id"\076{{ task.title }}\074/li\076\n  \074/ul\076\n\074/template\076\n' >src/modules/tasks/ui/TaskList.vue && printf '%s\n' 'export type { Task } from "./domain/task";' 'export { default as TaskList } from "./ui/TaskList.vue";' >src/modules/tasks/index.ts && printf '%s\n' '{' '  "$schema": "./node_modules/oxlint/configuration_schema.json",' '  "ignorePatterns": ["scripts/lint/**", "scripts/structure/**"],' '  "overrides": [' '    {' '      "files": ["src/modules/*/domain/**"],' '      "rules": {' '        "no-restricted-imports": [' '          "error",' '          { "patterns": [{ "group": ["../**", "@/**"], "message": "A domain file imports nothing from the project: no other layer and no other module." }] }' '        ]' '      }' '    },' '    {' '      "files": ["src/modules/*/domain/__tests__/**"],' '      "rules": { "no-restricted-imports": "off" }' '    },' '    {' '      "files": ["src/modules/*/data/**"],' '      "rules": {' '        "no-restricted-imports": [' '          "error",' '          {' '            "patterns": [' '              {' '                "group": ["../ui", "../ui/**", "../../*/domain/**", "../../*/data/**", "../../*/ui/**", "@/modules/*/ui/**"],' '                "message": "A data file imports domain only, and another module only through its index.ts."' '              }' '            ]' '          }' '        ]' '      }' '    },' '    {' '      "files": ["src/modules/*/ui/**"],' '      "rules": {' '        "no-restricted-imports": [' '          "error",' '          {' '            "patterns": [' '              {' '                "group": ["../../*/domain/**", "../../*/data/**", "../../*/ui/**"],' '                "message": "Another module is imported only through its index.ts."' '              }' '            ]' '          }' '        ]' '      }' '    }' '  ]' '}' >.oxlintrc.json`
- needs: `["node","pnpm","curl"]`
- check: `pnpm test`
- lint: `pnpm lint`
- format: `pnpm fmt`
- test_paths: `["src/**/*.spec.ts","e2e/**/*.ts"]`
- test_file: `src/__tests__/App.spec.ts`
- runtime_paths: `["src/**","public/**","index.html","package.json","pnpm-lock.yaml"]`
- profile: `vue`
- preview: `mkdir -p private; curl -s -o /dev/null --max-time 2 http://localhost:5173 && { echo "port 5173 is already in use" >&2; exit 1; }; set -m; (exec pnpm dev --port 5173 --strictPort >/dev/null 2>&1 </dev/null) & echo $! >private/preview-5173.pid; set +m; for i in $(seq 1 60); do kill -0 $(cat private/preview-5173.pid) 2>/dev/null || break; curl -s -o /dev/null --max-time 2 http://localhost:5173 && { echo http://localhost:5173; exit 0; }; sleep 1; done; echo "the server did not come up on port 5173" >&2; kill -- -$(cat private/preview-5173.pid) 2>/dev/null; rm -f private/preview-5173.pid; exit 1`
- preview_stop: `[ -f private/preview-5173.pid ] || exit 0; kill -- -$(cat private/preview-5173.pid) 2>/dev/null; rm -f private/preview-5173.pid`
- mutation_tool: `r=$(grep -E '^src/.*\.(ts|js|vue):' "$MUTATION_RANGES" | grep -vE '\.(spec|test)\.(ts|js):|\.d\.ts:' | sed 's/\[/[[]/g' | paste -sd, -); if [ -z "$r" ]; then echo '{"files":{}}' >"$MUTATION_REPORT"; else pnpm exec stryker run --mutate "$r"; fi`
- mutation_reader: `stryker`
- mutation_test: `pnpm test`
- mutation_install: `pnpm add -D --save-exact @stryker-mutator/core@10 @stryker-mutator/vitest-runner@10 && printf '%s\n' 'export default {' '  testRunner: "vitest",' '  vitest: { configFile: "vitest.config.ts" },' '  reporters: ["clear-text", "json"],' '  jsonReporter: { fileName: process.env.MUTATION_REPORT ?? "reports/mutation/mutation.json" }' '};' >stryker.config.mjs && printf '\n# What a mutation run leaves behind (agent-kit)\n.stryker-tmp/\nreports/\n' >>.gitignore`
- package_manager: `pnpm`
- package: `create-vue`
- recommended: `yes`
- sources: `["https://github.com/vuejs/create-vue/blob/main/index.ts","https://github.com/vuejs/create-vue/blob/main/README.md","https://oxc.rs/docs/guide/usage/linter/type-aware.html","https://oxc.rs/docs/guide/usage/formatter/quickstart.html","https://vitest.dev/guide/cli.html","https://stryker-mutator.io/docs/stryker-js/vitest-runner/","https://vueuse.org/guide/","https://oxc.rs/docs/guide/usage/linter/rules/eslint/no-restricted-imports.html","https://oxc.rs/docs/guide/usage/linter/config-file-reference.html"]`

Run on 19 Dec 2026: the generator as written (it installs the packages), the check, and a real `pnpm dev` start and stop. create-vue writes TypeScript 6, Pinia, Vitest and the Playwright config. It adds no `test` script and its `test:unit` script watches, so the generator sets `test` to `vitest run --dir src`: the kit copies scripts with a test of their own to `scripts/`, which the app's runner and `pnpm lint` leave out. oxlint runs type-aware through `oxlint-tsgolint` (`pnpm lint`). oxfmt formats `pnpm fmt` with its defaults: double quotes, semicolons, two spaces. Run `scripts/fmt-probe.sh` before choosing it: on 19 Dec 2026 oxfmt gave the fixture's expected output for the template, script and style blocks, and when it does not the project gets Prettier. The generator leaves `node_modules` in the folder. Tailwind 4, shadcn-vue on Reka UI and TanStack Query are not in the generator: each needs edits to the app's own files, so they are the first items of the project. VueUse (`@vueuse/core`) needs no such edit, since a component imports a composable where it uses one, so the generator adds it. Run on 21 Dec 2026 with VueUse added: the generator, `pnpm test` and `pnpm lint` pass, and `package.json` gets `@vueuse/core` ^15.1.0. The generator also writes the sample module `src/modules/tasks/` with `domain`, `data`, `ui` and `index.ts` ([layers](layout.md#layers)), a spec for the domain in `domain/__tests__/` (the one place where the domain rule is off), and `.oxlintrc.json`, whose `overrides` set `no-restricted-imports` per layer ([rule](https://oxc.rs/docs/guide/usage/linter/rules/eslint/no-restricted-imports.html), [overrides](https://oxc.rs/docs/guide/usage/linter/config-file-reference.html)): `domain` may import nothing outside its folder, `data` may not import `ui`, and a module reaches another only through its `index.ts`. The config lists each override with severity `error` and its options, because the docs do not say whether an override can enable a rule that is off at the top level. Run on 20 Dec 2026 as one of the two parts of a monorepo project (`tests/scaffold/layout-lint.test.sh`): the generator, `pnpm lint` and `pnpm test` pass, and `pnpm lint` fails for domain importing ui, data importing ui and domain importing data. The docs did not say whether a group pattern matches a relative specifier such as `../ui/TaskList.vue`; this run proved it does. The four `mutation_*` fields come from the Stryker docs and are not run here. Stryker's major is 10, and the vitest runner reads `vitest.config.ts`, which create-vue writes.

### Go server (server)
- generator: `go mod init <name> && export GOFLAGS="$GOFLAGS -modcacherw" && printf '%s\n' 'package main' '' 'import (' '"log"' '"net/http"' '' '"github.com/go-chi/chi/v5"' ')' '' 'func newRouter() http.Handler {' 'r := chi.NewRouter()' 'r.Get("/health", func(w http.ResponseWriter, _ *http.Request) {' '_, _ = w.Write([]byte("ok"))' '})' 'return r' '}' '' 'func main() {' 'log.Fatal(http.ListenAndServe(":8080", newRouter()))' '}' >main.go && printf '%s\n' 'package main' '' 'import (' '"net/http"' '"net/http/httptest"' '"testing"' ')' '' 'func TestHealth(t *testing.T) {' 'cases := []struct {' 'name string' 'path string' 'want int' '}{' '{"health", "/health", http.StatusOK},' '}' 'for _, c := range cases {' 't.Run(c.name, func(t *testing.T) {' 'rec := httptest.NewRecorder()' 'newRouter().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, c.path, nil))' 'if rec.Code != c.want {' 't.Fatalf("GET %s: got %d, want %d", c.path, rec.Code, c.want)' '}' '})' '}' '}' >main_test.go && mkdir -p internal/tasks/domain internal/tasks/app internal/tasks/adapters/memory && printf '%s\n' 'package domain' '' 'import (' '	"errors"' '	"strings"' ')' '' 'var ErrEmptyTitle = errors.New("task title is empty")' '' 'type Task struct {' '	ID    string' '	Title string' '	Done  bool' '}' '' 'func NewTask(id, title string) (Task, error) {' '	if strings.TrimSpace(title) == "" {' '		return Task{}, ErrEmptyTitle' '	}' '	return Task{ID: id, Title: title}, nil' '}' '' 'func (t Task) Complete() Task {' '	t.Done = true' '	return t' '}' >internal/tasks/domain/task.go && printf '%s\n' 'package domain' '' 'import (' '	"errors"' '	"testing"' ')' '' 'func TestNewTask(t *testing.T) {' '	cases := []struct {' '		name    string' '		title   string' '		wantErr error' '	}{' '		{"valid", "write the report", nil},' '		{"empty", "  ", ErrEmptyTitle},' '	}' '	for _, c := range cases {' '		t.Run(c.name, func(t *testing.T) {' '			_, err := NewTask("1", c.title)' '			if !errors.Is(err, c.wantErr) {' '				t.Fatalf("got %v, want %v", err, c.wantErr)' '			}' '		})' '	}' '}' '' 'func TestComplete(t *testing.T) {' '	task, _ := NewTask("1", "write the report")' '	if !task.Complete().Done {' '		t.Fatal("the task is not done")' '	}' '}' >internal/tasks/domain/task_test.go && printf '%s\n' 'package app' '' 'import "<name>/internal/tasks/domain"' '' '// Store is the port: the one thing a use case reaches outside the process.' 'type Store interface {' '	Save(task domain.Task) error' '	List() ([]domain.Task, error)' '}' '' 'type Service struct {' '	store Store' '}' '' 'func NewService(store Store) *Service {' '	return &Service{store: store}' '}' '' 'func (s *Service) Add(id, title string) (domain.Task, error) {' '	task, err := domain.NewTask(id, title)' '	if err != nil {' '		return domain.Task{}, err' '	}' '	return task, s.store.Save(task)' '}' '' 'func (s *Service) List() ([]domain.Task, error) {' '	return s.store.List()' '}' >internal/tasks/app/service.go && printf '%s\n' 'package app' '' 'import (' '	"testing"' '' '	"<name>/internal/tasks/domain"' ')' '' 'type fakeStore struct {' '	saved []domain.Task' '}' '' 'func (f *fakeStore) Save(task domain.Task) error {' '	f.saved = append(f.saved, task)' '	return nil' '}' '' 'func (f *fakeStore) List() ([]domain.Task, error) {' '	return f.saved, nil' '}' '' 'func TestAdd(t *testing.T) {' '	cases := []struct {' '		name    string' '		title   string' '		wantErr bool' '		want    int' '	}{' '		{"valid", "write the report", false, 1},' '		{"empty", "", true, 0},' '	}' '	for _, c := range cases {' '		t.Run(c.name, func(t *testing.T) {' '			store := &fakeStore{}' '			_, err := NewService(store).Add("1", c.title)' '			if (err != nil) != c.wantErr {' '				t.Fatalf("error %v, want error %v", err, c.wantErr)' '			}' '			if len(store.saved) != c.want {' '				t.Fatalf("saved %d tasks, want %d", len(store.saved), c.want)' '			}' '		})' '	}' '}' >internal/tasks/app/service_test.go && printf '%s\n' 'package memory' '' 'import (' '	"sync"' '' '	"<name>/internal/tasks/domain"' ')' '' 'type Store struct {' '	mu    sync.Mutex' '	tasks []domain.Task' '}' '' 'func NewStore() *Store {' '	return &Store{}' '}' '' 'func (s *Store) Save(task domain.Task) error {' '	s.mu.Lock()' '	defer s.mu.Unlock()' '	s.tasks = append(s.tasks, task)' '	return nil' '}' '' 'func (s *Store) List() ([]domain.Task, error) {' '	s.mu.Lock()' '	defer s.mu.Unlock()' '	return append([]domain.Task(nil), s.tasks...), nil' '}' >internal/tasks/adapters/memory/store.go && printf '%s\n' '// Package tasks is the public entry of the tasks module. Other modules import only this package.' 'package tasks' '' 'import (' '	"<name>/internal/tasks/adapters/memory"' '	"<name>/internal/tasks/app"' ')' '' 'type Service = app.Service' '' 'func NewService() *Service {' '	return app.NewService(memory.NewStore())' '}' >internal/tasks/tasks.go && printf '%s\n' 'version: "2"' 'linters:' '  default: standard' '  enable:' '    - depguard' '  settings:' '    depguard:' '      rules:' '        domain:' '          list-mode: strict' '          files:' '            - "**/internal/*/domain/**"' '          allow:' '            - $gostd' '        app:' '          list-mode: strict' '          files:' '            - "**/internal/*/app/**"' '          allow:' '            - $gostd' '            - <name>/internal/tasks/domain' '        tasks-entry-only:' '          list-mode: lax' '          files:' '            - "!**/internal/tasks/**"' '          deny:' '            - pkg: <name>/internal/tasks/domain' '              desc: other modules import only the entry package internal/tasks' '            - pkg: <name>/internal/tasks/app' '              desc: other modules import only the entry package internal/tasks' '            - pkg: <name>/internal/tasks/adapters' '              desc: other modules import only the entry package internal/tasks' 'formatters:' '  enable:' '    - gofumpt' >.golangci.yml && go mod tidy && go get github.com/jackc/pgx/v5 && golangci-lint fmt`
- needs: `["go","golangci-lint","curl"]`
- check: `go test ./...`
- lint: `golangci-lint run ./...`
- format: `golangci-lint fmt`
- test_paths: `["**/*_test.go"]`
- test_file: `main_test.go`
- runtime_paths: `["**/*.go","go.mod","go.sum"]`
- profile: `go-server`
- preview: `mkdir -p private; curl -s -o /dev/null --max-time 2 http://localhost:8080 && { echo "port 8080 is already in use" >&2; exit 1; }; set -m; (exec go run . >/dev/null 2>&1 </dev/null) & echo $! >private/preview-8080.pid; set +m; for i in $(seq 1 60); do kill -0 $(cat private/preview-8080.pid) 2>/dev/null || break; curl -s -o /dev/null --max-time 2 http://localhost:8080/health && { echo http://localhost:8080; exit 0; }; sleep 1; done; echo "the server did not come up on port 8080" >&2; kill -- -$(cat private/preview-8080.pid) 2>/dev/null; rm -f private/preview-8080.pid; exit 1`
- preview_stop: `[ -f private/preview-8080.pid ] || exit 0; kill -- -$(cat private/preview-8080.pid) 2>/dev/null; rm -f private/preview-8080.pid`
- package_manager: `none`
- package: `go`
- recommended: `yes`
- sources: `["https://go.dev/ref/mod","https://pkg.go.dev/github.com/go-chi/chi/v5","https://pkg.go.dev/github.com/jackc/pgx/v5","https://golangci-lint.run/docs/configuration/file/","https://golangci-lint.run/docs/linters/configuration/","https://golangci-lint.run/docs/formatters/configuration/","https://raw.githubusercontent.com/golangci/golangci-lint/main/.golangci.reference.yml","https://raw.githubusercontent.com/OpenPeeDeeP/depguard/main/README.md"]`

Run on 19 Dec 2026: the generator as written, `go test ./...`, `golangci-lint run` (0 issues) and a real `go run .` start and stop on the port. The module name is the project name. The server answers `GET /health` with `ok` and has one test, a table of one case. pgx v5 is in `go.mod` and no code imports it yet, so the first database item wires it, and a `go mod tidy` before then drops it. The generator ends with `golangci-lint fmt`, which applies gofumpt from the `formatters` section of `.golangci.yml`. The generator also writes the sample module `internal/tasks/` with the three [layers](layout.md#layers) of a Go service: `domain` (the task and its rules), `app` (the service and the `Store` port), `adapters/memory`, and the entry file `tasks.go`, with a table test in `domain` and one in `app`. `.golangci.yml` enforces the import rule with `depguard` (rules with `list-mode`, `files` and `allow` or `deny`; [reference file](https://raw.githubusercontent.com/golangci/golangci-lint/main/.golangci.reference.yml), [depguard README](https://raw.githubusercontent.com/OpenPeeDeeP/depguard/main/README.md)): `domain` allows the standard library only, `app` the standard library and `domain`, and any file outside `internal/tasks/` may not import its `domain`, `app` or `adapters`, only the entry package. A second module needs its own rule of the last kind. Run on 20 Dec 2026 as one of the two parts of a monorepo project (`tests/scaffold/layout-lint.test.sh`): the generator, `golangci-lint run ./...` and `go test ./...` pass, and `golangci-lint run` fails, naming depguard, for a domain file importing another module's package and for another module importing `tasks/domain`, fails for a domain file importing `adapters/memory`, and passes for another module importing the entry package. The docs did not confirm whether `files` globs match absolute or relative paths, so the `**/internal/*/domain/**` form was proven by this run, not read from the docs. goose is not in the generator: the first database item adds it. A Go preview that fails to build exits 1 after its wait.

### SwiftUI Mac (desktop)
- generator: `swift package init --type library --name AppCore && printf '%s\n' '// swift-tools-version: 6.0' 'import PackageDescription' '' 'let package = Package(' '    name: "<name>",' '    platforms: [.macOS(.v14)],' '    products: [.library(name: "AppCore", targets: ["AppCore"])],' '    targets: [' '        .target(name: "AppCore"),' '        .executableTarget(name: "App", dependencies: ["AppCore"]),' '        .testTarget(name: "AppCoreTests", dependencies: ["AppCore"]),' '    ]' ')' >Package.swift && printf '%s\n' 'public func greeting(for name: String) -> String {' '    "Hello, \(name)"' '}' >Sources/AppCore/AppCore.swift && mkdir -p Sources/App && printf '%s\n' 'import AppCore' 'import SwiftUI' '' '@main' 'struct DesktopApp: App {' '    var body: some Scene {' '        WindowGroup {' '            Text(greeting(for: "world"))' '                .padding()' '        }' '    }' '}' >Sources/App/DesktopApp.swift && printf '%s\n' 'import Testing' '@testable import AppCore' '' '@Test func greetsByName() {' '    #expect(greeting(for: "Ada") == "Hello, Ada")' '}' >Tests/AppCoreTests/AppCoreTests.swift`
- needs: `["swift"]`
- check: `swift test`
- test_paths: `["Tests/**/*.swift"]`
- test_file: `Tests/AppCoreTests/AppCoreTests.swift`
- runtime_paths: `["Sources/**","Package.swift","Package.resolved"]`
- profile: `swift-macos`
- preview: `echo 'set preview in agent-kit.json: start the app in the background and print its address' >&2; exit 2`
- preview_stop: `echo 'set preview_stop in agent-kit.json' >&2; exit 2`
- package_manager: `none`
- package: `swift`
- recommended: `yes`
- sources: `["https://github.com/swiftlang/swift-package-manager/blob/main/Sources/Commands/PackageCommands/Init.swift","https://docs.swift.org/swiftpm/","https://github.com/swiftlang/swift-format/blob/main/README.md"]`

Run on 19 Dec 2026: the generator as written and `swift test` (one Swift Testing test passed; the SwiftUI app target builds on the way). The package has no third-party dependency. Logic lives in the `AppCore` library, the window in the `App` executable, and the test imports the library only. `swift package init` writes `.gitignore` with `/.build`. The names `AppCore` and `App` are fixed: a Swift package name may hold hyphens, a module name may not, so only the package takes the project name. swift-format ships with the toolchain (`swift format`); the generator writes no configuration for it. Neither this row nor the iOS row has `mutation_*` fields: the mutation gate reads no Swift tool's report. The app has no window until `swift run App` on a Mac, so the preview stays the placeholder.

### SwiftUI iOS (mobile)
- generator: `swift package init --type library --name AppCore`
- needs: `["swift","xcodebuild"]`
- check: `xcodebuild test -scheme AppCore -destination 'platform=iOS Simulator,name=iPhone 16'`
- test_paths: `["Tests/**/*.swift"]`
- test_file: `Tests/AppCoreTests/AppCoreTests.swift`
- runtime_paths: `["Sources/**","Package.swift","Package.resolved"]`
- profile: `swift-ios`
- preview: `echo 'set preview in agent-kit.json: start the app in the background and print its address' >&2; exit 2`
- preview_stop: `echo 'set preview_stop in agent-kit.json' >&2; exit 2`
- package_manager: `none`
- package: `swift`
- recommended: `no`
- sources: `["https://developer.apple.com/library/archive/technotes/tn2339/_index.html","https://github.com/swiftlang/swift-package-manager/blob/main/Sources/Commands/PackageCommands/Init.swift"]`

Not run here: no iOS simulator was started. The lookup of 19 Dec 2026 found no official non-interactive generator for an iOS app target. This row makes only a Swift package for the app's logic, so the first real run must confirm that `xcodebuild test` runs a package scheme on a simulator with that name, and must settle how the app target is made (a hand-written Xcode project, or XcodeGen or Tuist, which are third-party and not vetted). With a Mac app too, each app has its own package in its own folder. To share logic between them, one package in `packages/apple/` names both platforms, with `platforms: [.iOS(.v17)]` added. The simulator name is a guess to check with `xcrun simctl list devices`. For the part `ipad`, put the name of an iPad simulator there.

### Compose Android (mobile)
- generator: `android create --name <name> --application-id com.example.app --output .`
- needs: `["android","java","sh"]`
- check: `sh ./gradlew test`
- test_paths: `["app/src/test/**/*.kt","app/src/androidTest/**/*.kt"]`
- test_file: `app/src/test/java/com/example/app/ExampleUnitTest.kt`
- runtime_paths: `["app/src/main/**","app/build.gradle.kts","build.gradle.kts","gradle/libs.versions.toml"]`
- profile: `android`
- preview: `echo 'set preview in agent-kit.json: start the app in the background and print its address' >&2; exit 2`
- preview_stop: `echo 'set preview_stop in agent-kit.json' >&2; exit 2`
- package_manager: `none`
- package: `android-cli`
- recommended: `no`
- sources: `["https://developer.android.com/tools/agents/android-cli/commands/create.md.txt","https://developer.android.com/build/building-cmdline","https://developer.android.com/develop/ui/compose/bom/bom-mapping","https://developer.android.com/build/releases/gradle-plugin"]`

Not run here: the Android command line tool is not installed on the machine that wrote this row. The first real run must confirm the flags of `android create`, that the default template is a Compose project with an example unit test at the path above, and that `./gradlew test` passes without a device. On 19 Dec 2026 the docs showed Compose BOM 2026.12.00 and Android Gradle Plugin 9.5.3 as the latest stable. The project name must make a valid folder name; the application id is a placeholder to change. ktlint and detekt, the house linters for Kotlin, are not checked yet: the first real run adds them and finds their current setup.

### WinUI 3 (desktop)
- generator: `winapp new --name <name> --template winui --use-defaults && dotnet new winui-unittest --name Tests --output Tests`
- needs: `["winapp","dotnet"]`
- check: `dotnet test`
- test_paths: `["Tests/**/*.cs"]`
- test_file: `Tests/UnitTest1.cs`
- runtime_paths: `["**/*.cs","**/*.xaml","**/*.csproj","Package.appxmanifest"]`
- profile: `winui`
- preview: `echo 'set preview in agent-kit.json: start the app in the background and print its address' >&2; exit 2`
- preview_stop: `echo 'set preview_stop in agent-kit.json' >&2; exit 2`
- package_manager: `none`
- package: `winapp`
- recommended: `no`
- sources: `["https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/guides/winui","https://learn.microsoft.com/en-us/windows/apps/windows-app-sdk/downloads","https://learn.microsoft.com/en-us/windows/msix/app-installer/create-appinstallerfile-vs"]`

Not run here: it builds only on Windows. The `winapp` command line tool is in public preview and needs the .NET 10 SDK. On 19 Dec 2026 the latest stable Windows App SDK was 2.7.2. The first real run must confirm the `winapp new` flags, that the test template makes `Tests/UnitTest1.cs` and passes under `dotnet test`, and that the C# namespace accepts the project name (hyphens may not). CSharpier is the house formatter (`dotnet csharpier format .`), and the .NET analyzers are the linter: neither is in the generator. The `.appinstaller` update file has no documented command line generator: the docs show only the Visual Studio wizard, so the first real run decides how the file is made. The driver for interface tests (FlaUI or Appium) is still open.

### GTK 4 (desktop)
- generator: `cargo init --name <name> . && cargo add gtk4@0.11 libadwaita@0.9 && printf '%s\n' 'fn greeting(name: &str) -> String {' '    format!("Hello, {name}")' '}' '' 'fn main() {' '    println!("{}", greeting("world"));' '}' '' '#[cfg(test)]' 'mod tests {' '    use super::*;' '' '    #[test]' '    fn greets_by_name() {' '        assert_eq!(greeting("Ada"), "Hello, Ada");' '    }' '}' >src/main.rs`
- needs: `["cargo","pkg-config"]`
- check: `cargo test`
- test_paths: `["src/**/*.rs","tests/**/*.rs"]`
- test_file: `src/main.rs`
- runtime_paths: `["src/**","Cargo.toml","Cargo.lock"]`
- profile: `gtk4`
- preview: `echo 'set preview in agent-kit.json: start the app in the background and print its address' >&2; exit 2`
- preview_stop: `echo 'set preview_stop in agent-kit.json' >&2; exit 2`
- package_manager: `none`
- package: `cargo`
- recommended: `no`
- sources: `["https://crates.io/api/v1/crates/gtk4","https://crates.io/api/v1/crates/libadwaita","https://gtk-rs.org/gtk4-rs/stable/latest/book/installation_linux.html"]`

Not run here: no Linux machine. The lookup of 19 Dec 2026 read crates.io: `gtk4` 0.11.5 and `libadwaita` 0.9.2, both stable releases. The first real run must confirm that the two versions build together, the system packages the Linux page lists (GTK 4 and libadwaita development files) are installed, that `cargo add` writes the compatible versions, and that clippy and rustfmt, the house linter and formatter, pass. The test checks plain logic only: the generator opens no window.

## Watch list

A `researcher` agent checks these on every run, with the versions of the chosen row's tools. Scaffold proposes a switch only when the condition is met.

- Laravel for Go: when: it has a stable release (it was in beta on 2 Dec 2026); then: propose it as the Go row's main framework in place of chi.
- oxfmt: when: it reaches 1.0 and its docs list Vue files as supported; then: drop the dry run (`scripts/fmt-probe.sh`) and use it for every web project.
- TypeScript 7: when: Vue Language Tools 4 supports it; then: propose TypeScript 7 for the Vue row.
- Gir.Core: when: it reaches 1.0; then: propose C# with GTK 4 in place of Rust for the Linux client.

## Dropped

React Native: its command line tool cannot write into the current folder. Next.js, Vite, Tauri and Electron Forge create no test. A person who names one of these, or any stack not in the rows above, goes through the lookup.
