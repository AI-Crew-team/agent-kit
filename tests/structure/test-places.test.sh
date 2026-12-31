#!/usr/bin/env bash
# test-place: each profile names where its test files live; one finding per folder, with the count.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly TWO=2 THREE=3

for profile in vue astro-worker; do
  new_repo "web-$profile"; flat "$profile"
  put src/lib/__tests__/date.spec.ts
  put e2e/login.spec.ts
  put tests/smoke.test.ts
  put test/render.testing.ts
  checked
  clean "$profile: tests in their places"
  put src/lib/date.spec.ts
  put src/lib/time.test.ts
  put src/lib/zone.testing.ts
  put src/tests/nested.test.ts
  checked
  counts "$profile: tests beside the code, counted per folder" test-place src/lib "$THREE"
  finds "$profile: tests/ counts only directly under the root" test-place src/tests
  total "$profile: one finding per folder" "$TWO"
done

new_repo part-root; settings '{"parts":{"web":{"path":"web","profile":"vue"}}}'
put web/e2e/login.spec.ts
checked
clean "e2e directly under a part root"

new_repo scripts; flat scripts
put tools/tests/run.test.sh
put tools/test/run.spec.js
put tools/__tests__/run.test.js
checked
clean "scripts: below tests, test or __tests__"
put tools/run.test.sh
checked
counts "scripts: a test beside the tool" test-place tools 1

new_repo service; flat js-service
put test/api.test.js
put tests/db.test.js
put src/platform/__tests__/log.test.js
checked
clean "js-service: test places"
put src/platform/log.test.js
checked
finds "js-service: a test beside the code" test-place src/platform

new_repo swift; flat swift-macos
put Tests/PlannerTests/TaskTests.swift
put PlannerUITests/LaunchTest.swift
checked
clean "swift: test places"
put Sources/Planner/Tasks/TaskTests.swift
put Sources/Planner/Tasks/OtherTest.swift
checked
counts "swift: tests in Sources" test-place Sources/Planner/Tasks "$TWO"

new_repo android; flat android
put app/src/test/java/tasks/TaskTest.kt
put app/src/androidTest/java/tasks/ScreenTest.java
checked
clean "android: tests outside src/main"
put app/src/main/java/tasks/TaskTest.kt
put app/src/main/java/tasks/OtherTest.java
checked
counts "android: tests in src/main" test-place app/src/main/java/tasks "$TWO"

new_repo csharp; flat winui
put Planner.Tests/TaskTests.cs
checked
clean "c#: a folder ending in Tests"
put Planner/TaskTests.cs
put Planner/OtherTest.cs
checked
counts "c#: tests beside the code" test-place Planner "$TWO"

new_repo python; flat python
put tests/test_task.py
put test/task_test.py
checked
clean "python: test places"
put billing/test_invoice.py
put billing/invoice_test.py
checked
counts "python: tests beside the code" test-place billing "$TWO"

new_repo go; flat go-server
put internal/platform/clock_test.go
checked
clean "go: the toolchain decides"
new_repo rust; flat rust
put src/billing/invoice_test.rs
checked
clean "rust: the toolchain decides"
exit "$fails"
