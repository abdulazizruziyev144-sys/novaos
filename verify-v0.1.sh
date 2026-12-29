#!/usr/bin/env bash
# Read-only check that profile/ and the v0.1 ISO are still the frozen baseline.
set -Eeuo pipefail
shopt -s inherit_errexit
HERE=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
# shellcheck source=lib-v0.2.sh
. "$HERE/scripts/lib-v0.2.sh"
verify_v01
