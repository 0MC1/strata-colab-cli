#!/usr/bin/env bash
# Вход на VM Colab с использованием ssh_config. Аргументы, начинающиеся с - в начале, — опции ssh, остальное — команда на удалённой машине.
#   ./ssh.sh                 Войти в оболочку
#   ./ssh.sh nvidia-smi      Выполнить команду
#   ./ssh.sh -v true         Показать подробности подключения. Используется при настройке ssh_config
#   ./ssh.sh -t tmux attach -t strata   Посмотреть консоль Strata. Выход — Ctrl-b d
#   ./ssh.sh -O exit         Закрыть общее SSH-соединение
source "$(dirname "$0")/lib/common.sh"

# ProxyCommand автоматически создаст рантайм, если его нет, поэтому сначала проверяем
session_exists || die "$(msg runtime_missing_start "$COLAB_SESSION")"

# -O exit и -O check — это команды для основного соединения, поэтому новое основное не создаём
if [[ "${1:-}" != -O ]]; then
    ensure_master || die "$(msg ssh_failed_429)"
fi

opts=()
while [[ $# -gt 0 && "$1" == -* ]]; do opts+=("$1"); shift; done

exec ssh "${SSH_OPTS[@]}" "${opts[@]}" "$SSH_HOST" "$@"
