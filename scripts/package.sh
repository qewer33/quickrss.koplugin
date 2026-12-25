#!/usr/bin/env bash
# Build quickrss.koplugin.zip for KOReader install (plugins/quickrss.koplugin/)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${ROOT}/quickrss.koplugin.zip"
STAGE="${ROOT}/.package-stage"

rm -rf "$STAGE" "$OUT"
mkdir -p "$STAGE/quickrss.koplugin"

shopt -s dotglob nullglob
for item in "${ROOT}/quickrss.koplugin"/*; do
  base="$(basename "$item")"
  cp -a "$item" "${STAGE}/quickrss.koplugin/"
done

cp "${ROOT}/LICENSE" "${STAGE}/quickrss.koplugin/"

(
  cd "$STAGE"
  zip -r "$OUT" quickrss.koplugin -x "*.DS_Store" >/dev/null
)

rm -rf "$STAGE"

echo "Created $OUT"
unzip -l "$OUT" | head -25