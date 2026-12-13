#!/usr/bin/env bash
# Пересоздание тоннеля при работающем рантайме Colab.
# Если Strata упала, сначала заново выполняем настройку на стороне Colab, затем подключаемся.
source "$(dirname "$0")/lib/common.sh"

require_cmds colab ssh curl ss
session_exists || die "$(msg runtime_missing_start "$COLAB_SESSION")"
if ! remote_healthy; then
    warn "$(msg strata_unresponsive_redo)"
    remote_start 0
    wait_healthy
fi
run_tunnel_foreground
