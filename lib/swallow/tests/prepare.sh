#!/usr/bin/env bash
# Run by hosttest.sh before the host test build: writes swift-syntax's own
# parser tests (vendor/swift-syntax/Tests), adapted to Embedded Swift, into
# <outdir> as pt_*.swift.
set -euo pipefail
exec python3 "$(dirname "$0")/../../../tools/swallow/parsertests/generate.py" "${1:?outdir}"
