#!/usr/bin/env bash
# The report service (services/bug-report, never exported): its node tests, so the kit's runner covers them.
source "$(dirname "$0")/../lib/lib.sh"
service="$src/services/bug-report"
node --test "$service"/test/*.test.mjs
