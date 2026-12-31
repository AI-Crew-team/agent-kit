#!/usr/bin/env bash
# The README's two Homebrew lines, as written there; .github/workflows/published.yml runs them on a Mac after a release.
# A test compares them with README.md and docs/guide.md. Installing by the full name is what trusts the formula.
set -euo pipefail
brew tap AI-Crew-team/agent-kit https://github.com/AI-Crew-team/agent-kit.git
brew install AI-Crew-team/agent-kit/agent-kit
