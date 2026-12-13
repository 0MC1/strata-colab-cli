#!/usr/bin/env bash
# Постоянно показывает логи setup.sh / Strata на VM Colab. Выход по Ctrl+C.
source "$(dirname "$0")/lib/common.sh"

rssh "tail -n 50 -F $(printf '%q' "$REMOTE_LOG")"
