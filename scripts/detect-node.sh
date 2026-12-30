#!/usr/bin/env bash
set -euo pipefail

if command -v node >/dev/null 2>&1; then
  echo "available=true" >> "${GITHUB_OUTPUT}"
  echo "Using runner Node.js $(node -v)"
else
  echo "available=false" >> "${GITHUB_OUTPUT}"
  echo "Node.js not found on runner; setup-node will install it."
fi
