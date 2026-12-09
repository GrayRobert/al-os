#!/bin/sh
# Qwen4-on-Mac spike. Runs Alice's loop in a Linux container (dev mode, stand-in memory folder), with her language core
# swapped for a model server running NATIVELY on this Mac (Metal). Nothing is installed on the Mac but the model server.
# Needs: Docker Desktop, and a model server on this Mac that speaks the OpenAI chat API:
#   ollama:       ollama serve   (then: ollama pull <qwen4 tag>)       URL http://localhost:11434/v1
#   llama-server: llama-server -m <qwen4.gguf> --port 8080 -ngl 99      URL http://localhost:8080/v1
# Usage: ALOS_CORE_MODEL=<model name the server knows> [ALOS_CORE_URL=http://host.docker.internal:11434/v1] sh tools/mac-spike/spike.sh
set -eu
cd "$(dirname "$0")/../.."
[ -n "${ALOS_CORE_MODEL:-}" ] || { echo "Set ALOS_CORE_MODEL to the model name your server uses (ollama list)."; exit 1; }
URL=${ALOS_CORE_URL:-http://host.docker.internal:11434/v1}
H=${HOME}/alice-spike; mkdir -p "$H/data"
echo "Memory for this spike lives in $H/data (a normal folder; delete it to start over)."
exec docker run --rm -it --add-host=host.docker.internal:host-gateway \
  -v "$PWD":/al-os:ro -v "$H/data":/spike-data \
  -e ALOS_CORE_URL="$URL" -e ALOS_CORE_MODEL="$ALOS_CORE_MODEL" -e ALOS_CORE_REASONING="${ALOS_CORE_REASONING:-off}" -e ALOS_CORE_TIMEOUT="${ALOS_CORE_TIMEOUT:-300}" \
  debian:bookworm-slim sh /al-os/tools/mac-spike/inside.sh
