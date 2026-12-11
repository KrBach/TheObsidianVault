#!/bin/bash
# Distillation (ADR 0001): train a small model (Qwen3-1.7B) on a bigger one's readings (Qwen3-4B), so the
# small one needs no worked examples in its prompt. Apple Silicon only (MLX); data and weights stay in
# ~/Library/Caches/ghost-models/distill, never in the repo. Measured in docs/parser-eval.md (#209).
#
#   scripts/ghost/distill.sh lines     the teacher writes player lines (needs the 4B: model.sh start)
#   scripts/ghost/distill.sh label     the teacher reads each line -> train.jsonl / valid.jsonl
#   scripts/ghost/distill.sh train     LoRA on mlx-community/Qwen3-1.7B-4bit (about 50 min on an M2)
#   scripts/ghost/distill.sh serve     the student on :8093 (OpenAI-style; check with eval_parser --no-examples)
set -e
cd "$(dirname "$0")/../.."
D="$HOME/Library/Caches/ghost-models/distill"
V="$HOME/Library/Caches/ghost-models/venv"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
STUDENT=mlx-community/Qwen3-1.7B-4bit
mkdir -p "$D"
[ -x "$V/bin/python" ] || { python3 -m venv "$V" && "$V/bin/pip" install -q mlx-lm; }
case "$1" in
  lines) python3 scripts/ghost/distill_lines.py "$D/lines.txt" godot/content/ghost/things.json \
           godot/content/ghost/golden.json godot/content/ghost/golden-holdout.json ;;
  label) "$GODOT" --headless --path godot -s res://tools/distill_data.gd -- --lines "$D/lines.txt" --out "$D" ;;
  # The prompt is masked (only the answer is learned); 2048 tokens so no answer is cut off.
  train) "$V/bin/python" -m mlx_lm lora --model "$STUDENT" --train --data "$D" --mask-prompt --batch-size 2 \
           --iters 200 --num-layers 16 --max-seq-length 2048 --grad-checkpoint --adapter-path "$D/adapter" ;;
  serve) "$V/bin/python" -m mlx_lm server --model "$STUDENT" --adapter-path "$D/adapter" --port 8093 --temp 0 \
           --chat-template-args '{"enable_thinking": false}' ;;
  *) sed -n 2,10p "$0"; exit 2 ;;
esac
