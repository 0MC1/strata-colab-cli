#!/usr/bin/env bash
# После изменения config.env или config.local.env перезапускает только Strata, оставляя рантайм.
# Загруженная модель используется как есть. Если изменён MODEL, заново загружается только новая модель.
source "$(dirname "$0")/lib/common.sh"

require_cmds colab ssh curl ss
session_exists || die "$(msg runtime_missing_start "$COLAB_SESSION")"

# Наблюдатель в другом окне использует настройки, актуальные на момент запуска, поэтому сначала останавливаем его
if [[ -f "$TUNNEL_PID_FILE" ]]; then
    log "$(msg rs_closing_window)"
    stop_tunnel
fi

log "$(msg rs_restarting)"
remote_start 2
log "$(msg rs_waiting)"
wait_healthy
log "$(msg started)"

run_tunnel_foreground
