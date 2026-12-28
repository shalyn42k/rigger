#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
PYTHONPATH=src/settings exec python3 -m unittest discover -s tests/settings -t tests/settings "$@"
