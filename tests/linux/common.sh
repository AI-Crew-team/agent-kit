# shellcheck shell=bash
# Names shared by the scripts of .github/workflows/linux.yml. Sourced, never run.
# shellcheck disable=SC2034  # each script reads some of them
readonly OLD_VERSION=v9000.0.0 NEW_VERSION=v9000.0.1
# What dpkg-query and rpm report for the two test packages.
readonly OLD_PACKAGE=9000.0.0-1 NEW_PACKAGE=9000.0.1-1 RPM_OLD_NAME=agent-kit-9000.0.0
# The address, not the name: busybox's wget takes ::1 for localhost and tries no other.
readonly SERVE_HOST=127.0.0.1 SERVE_PORT=8000
readonly REPO_URL="http://$SERVE_HOST:$SERVE_PORT" RELEASE_HOST=https://github.com
# Where the first-install files are served: the path of the real address.
readonly FIRST_PATH=AI-Crew-team/agent-kit/releases/latest/download
readonly SITE_OLD=site-old SITE_NEW=site-new SITE_TAMPERED=site-tampered SITE_BADMETA=site-badmeta SITE_LIVE=current
# The one cell that also runs the checks that do not depend on the image.
readonly EXTRA_IMAGE=ubuntu:24.04 EXTRA_ARCH=x86_64
# The install job's images, and those the suites run in. The matrices of linux.yml name the same.
readonly IMAGES="ubuntu:24.04 ubuntu:26.04 debian:12 debian:13 fedora:44 fedora:45 alpine:3.22 alpine:3.23 alpine:3.24 alpine:3.25 almalinux:10 rockylinux/rockylinux:10 opensuse/leap:16.0"
readonly SUITE_IMAGES="ubuntu:24.04 ubuntu:26.04 debian:12 debian:13 fedora:44 fedora:45 alpine:3.25 almalinux:10"
# The host of the repositories in the documented lines.
readonly PACKAGES_HOST=https://packages.ai-crew.dev
readonly ARCHES="x86_64 aarch64" SUITES_ARCH=x86_64
readonly SUITE_PARTS=3
readonly TEST_USER=agentkit
# A job's name holds its image, and an artifact's name takes neither ':' nor '/'.
job_of() { local image="${1//:/-}"; echo "${image//\//-}"; }
