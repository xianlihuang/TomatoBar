#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
install -m 755 "$ROOT/.githooks/pre-push" "$ROOT/.git/hooks/pre-push"
echo "Installed pre-push hook: $ROOT/.git/hooks/pre-push"
echo "Every push will now build a local testable app in .build/local/."
echo "Set SKIP_LOCAL_BUILD=1 to skip a single build."
