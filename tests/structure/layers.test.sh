#!/usr/bin/env bash
# family-depth, module-layer and module-entry: strict modules (vue), loose modules (Go, Swift, js-service), two family levels.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly ROOTS=3 ROUTE_FINDINGS=2

# vue: strict modules
new_repo vue-good; flat vue
put src/modules/tasks/index.ts
put src/modules/tasks/domain/task.ts
put src/modules/tasks/data/api.ts
put src/modules/tasks/ui/TaskList.vue
put src/modules/tasks/__tests__/flow.spec.ts
checked
clean "a strict module of layers, entry and __tests__"
put src/modules/tasks/store/state.ts
put src/modules/tasks/extra.ts
put src/modules/billing/domain/invoice.ts
checked
exits "vue: exit" "$EXIT_FINDINGS"
rule_says "a folder beside the layers" module-layer src/modules/tasks store
rule_says "a file beside the layers" module-layer src/modules/tasks extra
rule_says "a strict module without its entry" module-entry src/modules/billing index.ts

# vue: an area's lazy routes may stand beside its entry; they are optional and replace nothing
new_repo vue-routes; flat vue
put src/modules/tasks/index.ts
put src/modules/tasks/routes.ts
put src/modules/tasks/domain/task.ts
checked
clean "routes.ts beside index.ts"
put src/modules/billing/routes.ts
put src/modules/tasks/router.ts
checked
rule_says "routes.ts does not stand in for the entry" module-entry src/modules/billing index.ts
rule_says "another file beside the layers" module-layer src/modules/tasks/router.ts
total "routes.ts itself is no finding" "$ROUTE_FINDINGS"

# loose modules: judged only once the area has a layer folder
new_repo go-loose; flat go-server
put internal/tasks/domain/task.go
put internal/tasks/module.go
put internal/tasks/reports/report.go
put internal/billing/invoice.go
put internal/billing/reports/report.go
put internal/platform/domain/clock.go
put internal/platform/logging/log.go
put internal/shared/app/id.go
put internal/shared/money/money.go
checked
finds "go: a folder that is no layer" module-layer internal/tasks/reports
total "go: entry files, areas without layers, platform and shared pass" 1
new_repo swift-loose; flat swift-macos
put Sources/Planner/Tasks/domain/Task.swift
put Sources/Planner/Tasks/TasksModule.swift
put Sources/Planner/Tasks/Widgets/Widget.swift
put Sources/Planner/Billing/Sheets/Sheet.swift
checked
finds "swift: a folder that is no layer" module-layer Sources/Planner/Tasks/Widgets
total "swift: an area without layers passes" 1
new_repo js-loose; flat js-service
put src/modules/tasks/app/create.js
put src/modules/tasks/index.js
put src/modules/tasks/jobs/nightly.js
put src/modules/billing/jobs/nightly.js
checked
finds "js-service: a folder that is no layer" module-layer src/modules/tasks/jobs
total "js-service: loose modules" 1

# at most two family levels below a family root
new_repo depth; flat vue
put src/lib/dates/format/iso.ts
put src/lib/dates/parse/__tests__/iso.spec.ts
put src/components/ui/forms/inputs/Text.vue
put src/modules/tasks/index.ts
put src/modules/tasks/ui/board/columns/Column.vue
checked
clean "two levels below a family root, __tests__ not counted"
put src/lib/dates/format/long/iso.ts
put src/components/ui/forms/inputs/masked/Phone.vue
put src/modules/tasks/ui/board/columns/cells/Cell.vue
checked
finds "three levels below src/lib" family-depth src/lib/dates/format/long
finds "three levels below components/ui" family-depth src/components/ui/forms/inputs/masked
finds "three levels below a module layer" family-depth src/modules/tasks/ui/board/columns/cells
total "depth: one finding each" "$ROOTS"
new_repo depth-data; flat astro-worker
put src/worker/mail/queue/testdata/sample.ts
put src/components/nav/menu/fixtures/links.ts
checked
clean "testdata and fixtures are not levels"
put src/worker/mail/queue/retry/later.ts
checked
finds "astro-worker: three levels" family-depth src/worker/mail/queue/retry
exit "$fails"
