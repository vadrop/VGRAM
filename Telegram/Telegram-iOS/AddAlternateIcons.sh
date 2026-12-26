#!/bin/bash
set -euo pipefail
# The Bazel genrule appends GhostIcons.py and the closing heredoc delimiter.
python3 - install "$1" <<'VGRAM_PY'
