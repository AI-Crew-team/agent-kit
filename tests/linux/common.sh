# shellcheck shell=bash
# Names shared by the scripts of .github/workflows/linux.yml. Sourced, never run.
# shellcheck disable=SC2034  # each script reads some of them
readonly OLD_VERSION=v9000.0.0 NEW_VERSION=v9000.0.1
# What dpkg-query and rpm report for the two test packages.
readonly OLD_PACKAGE=9000.0.0-1 NEW_PACKAGE=9000.0.1-1 RPM_OLD_NAME=agent-kit-9000.0.0
readonly SERVE_PORT=8000
readonly REPO_URL="http://localhost:$SERVE_PORT" RELEASE_HOST=https://github.com
# Where the first-install files are served: the path of the real address.
readonly FIRST_PATH=AI-Crew-team/agent-kit/releases/latest/download
readonly SITE_OLD=site-old SITE_NEW=site-new SITE_TAMPERED=site-tampered SITE_BADMETA=site-badmeta SITE_LIVE=current
# The one cell that also runs the checks that do not depend on the image.
readonly EXTRA_IMAGE=ubuntu:24.04 EXTRA_ARCH=x86_64
readonly IMAGES="ubuntu:24.04 ubuntu:26.04 debian:12 debian:13 fedora:44 fedora:45"
readonly ARCHES="x86_64 aarch64" SUITES_ARCH=x86_64
readonly SUITE_PARTS=3
readonly TEST_USER=agentkit
