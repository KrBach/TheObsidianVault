#!/bin/bash
# The ghost's model tier sidecar (ADR 0001): a small local model behind the rules, served by llama.cpp
# on localhost only. The game works without it; with it, lines the rules can't place go to the model.
#
#   scripts/ghost/model.sh start [small|medium|large]   download on first use, then serve on :8091 (default large)
#   scripts/ghost/model.sh stop | status
#   scripts/ghost/model.sh disk                          what model downloads take on disk
#   scripts/ghost/model.sh prune [size] [--yes]          list (or with --yes delete) every downloaded
#                                                        GGUF model except the chosen size (default large)
#
# small = Qwen3-0.6B, medium = Qwen3-1.7B, large = Qwen3.5-4B (the default since #210), qwen3-4b = the
# old default; all Apache-2.0, Q4_K_M. The bake-off behind the choice is in docs/parser-eval.md.
# Measured on an M2 (docs/parser-eval.md): 4B is the only size that cuts false accepts below the rules
# alone, at 2-3 s an answer; 1.7B takes about 1 s; 0.6B misreads too often to use.
# Needs llama.cpp (macOS: brew install llama.cpp). Models are downloaded on first start into the
# Hugging Face cache (~/.cache/huggingface/hub), never into the repo.
set -e
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"  # started from the game, PATH may be bare
PORT=${GHOST_MODEL_PORT:-8091}
case "${2:-large}" in
  small) MODEL=unsloth/Qwen3-0.6B-GGUF:Q4_K_M ;;
  medium) MODEL=unsloth/Qwen3-1.7B-GGUF:Q4_K_M ;;
  large) MODEL=unsloth/Qwen3.5-4B-GGUF:Q4_K_M ;;   # the bake-off winner (#210)
  qwen3-4b) MODEL=unsloth/Qwen3-4B-GGUF:Q4_K_M ;;  # the default before #210
  *) echo "size: small, medium, large or qwen3-4b"; exit 2 ;;
esac
LOG="${TMPDIR:-/tmp}/ghost-model.log"
HUB="${HF_HUB_CACHE:-$HOME/.cache/huggingface/hub}"
BENCH="$HOME/Library/Caches/ghost-models"   # bake-off downloads, if any (docs/parser-eval.md)
KEEP="models--$(echo "${MODEL%%:*}" | sed 's#/#--#')"
case "$1" in
  start)
    command -v llama-server >/dev/null || { echo "llama-server not found: install llama.cpp first"; exit 1; }
    if curl -sf "http://127.0.0.1:$PORT/health" >/dev/null; then echo "already running on :$PORT"; exit 0; fi
    nohup llama-server -hf "$MODEL" --host 127.0.0.1 --port "$PORT" -c "${GHOST_MODEL_CTX:-16384}" --jinja > "$LOG" 2>&1 &
    echo "starting $MODEL on :$PORT (first start downloads it; log: $LOG)"
    for _ in $(seq 1 600); do curl -sf "http://127.0.0.1:$PORT/health" >/dev/null && { echo ready; exit 0; }; sleep 1; done
    echo "not ready after 10 minutes; see $LOG"; exit 1 ;;
  stop) pkill -f "llama-server .*--port $PORT" && echo stopped || echo "not running" ;;
  status) curl -sf "http://127.0.0.1:$PORT/v1/models" | head -c 300; echo ;;
  disk)
    for d in "$HUB"/models--*GGUF* "$BENCH"/*; do [ -e "$d" ] && du -sh "$d"; done
    echo "keep for '${2:-large}': $KEEP" ;;
  prune)
    found=0
    for d in "$HUB"/models--*GGUF* "$BENCH"/*.gguf; do
      [ -e "$d" ] || continue; [ "$(basename "$d")" = "$KEEP" ] && continue
      found=1; du -sh "$d"
      [ "$3" = "--yes" ] && rm -rf "$d"
    done
    [ $found = 0 ] && echo "nothing to prune; keeping $KEEP"
    [ $found = 1 ] && [ "$3" != "--yes" ] && echo "dry run: add --yes (after the size) to delete these; keeping $KEEP"
    true ;;
  *) sed -n '2,13p' "$0"; exit 2 ;;
esac
