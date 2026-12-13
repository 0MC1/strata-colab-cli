#!/usr/bin/env bash
# Отключает тоннель и останавливает рантайм Colab. Загруженная модель также будет удалена.
source "$(dirname "$0")/lib/common.sh"

require_cmds colab

if [[ -f "$TUNNEL_PID_FILE" ]]; then
    log "$(msg closing_tunnel)"
    stop_tunnel
fi
# Закрываем общее SSH-соединение. Пользующиеся им ./ssh.sh и другие соединения тоже отключатся
close_link
stop_master

if session_exists; then
    log "$(msg stopping_runtime "$COLAB_SESSION")"
    colab stop -s "$COLAB_SESSION"
else
    log "$(msg runtime_already_gone "$COLAB_SESSION")"
fi

log "$(msg usage_after_stop)"
colab usage | sed 's/^/    /'
