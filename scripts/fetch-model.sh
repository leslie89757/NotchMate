#!/usr/bin/env bash
# Downloads the optional local model used by the Clipboard actions
# (Summarize / Translate / Polish / Explain). Not needed to build or run the app.
set -euo pipefail

MODEL="MiniCPM5-1B-Q4_K_M.gguf"
DEST="${HOME}/Library/Application Support/NotchMate/Models"
ENDPOINT="${HF_ENDPOINT:-https://huggingface.co}"
URL="${ENDPOINT}/openbmb/MiniCPM5-1B-GGUF/resolve/main/${MODEL}"

mkdir -p "$DEST"

if [[ -f "${DEST}/${MODEL}" ]]; then
  echo "already present: ${DEST}/${MODEL}"
  exit 0
fi

echo "downloading ${MODEL} (~657 MB) from ${ENDPOINT}"
echo "Apache-2.0, https://huggingface.co/openbmb/MiniCPM5-1B-GGUF"

curl --fail --location --progress-bar \
  --retry 3 --retry-delay 2 \
  "${URL}" \
  --output "${DEST}/${MODEL}.part"

mv "${DEST}/${MODEL}.part" "${DEST}/${MODEL}"
echo "saved to ${DEST}/${MODEL}"
