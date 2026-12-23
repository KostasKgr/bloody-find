#!/usr/bin/env bash
# Checks, lints, tests and builds. The executable is build/bloody-find.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
scripts/blood check
scripts/blood lint
scripts/blood test
mkdir -p build
scripts/blood build bloody_find.main -o build/bloody-find
