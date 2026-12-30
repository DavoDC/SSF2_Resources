#!/usr/bin/env bash
# Runs the Player Guide sync tests.
set -euo pipefail
cd "$(dirname "$0")"
PY=$(command -v python || command -v python3)
"$PY" test_guide_sync.py
"$PY" test_guide_clean.py
"$PY" test_guide_site.py
