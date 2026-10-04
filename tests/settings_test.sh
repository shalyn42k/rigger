#!/usr/bin/env bash
# The settings window's pure modules — no display needed.
set -euo pipefail
cd "$(dirname "$0")/.."
PYTHONPATH=src/settings exec python3 -m unittest discover -s tests/settings -t tests/settings "$@"
