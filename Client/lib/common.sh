#!/usr/bin/env bash
# Общие для всех скриптов загрузка настроек и функции. Используется через source.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="$ROOT/.state"
TUNNEL_PID_FILE="$STATE_DIR/tunnel.pid"
mkdir -p "$STATE_DIR"

# При сохранении редактором Windows переводы строк становятся CRLF и в конец значений попадает \r, поэтому читаем файл после их удаления
# shellcheck disable=SC1090
load_config() { source <(tr -d '\r' < "$1"); }
load_config "$ROOT/config.env"
if [[ -f "$ROOT/config.local.env" ]]; then
    load_config "$ROOT/config.local.env"
fi
# shellcheck source=messages.sh
source "$ROOT/lib/messages.sh"

# Значения по умолчанию для параметров, которых нет в старых config.env
HF_TOKEN="${HF_TOKEN:-}"
MODEL_FAMILY="${MODEL_FAMILY:-}"
MODEL_REPO="${MODEL_REPO:-}"
MODEL_FILES="${MODEL_FILES:-}"
MODEL_REVISION="${MODEL_REVISION:-}"
KV_CACHE="${KV_CACHE:-}"
DRAFTER="${DRAFTER:-}"

# Значения, которые принимает setup.sh. Если указать другие, setup.sh упадёт на стороне Colab, поэтому проверяем локально перед отправкой
KV_CACHE_CHOICES=(int8 q4_0 k8v4 fp16 fp8 k8v8)
DRAFTER_CHOICES=(mtp dflash2 dfly2 dspark off)

# ssh_config ссылается на $COLAB_SESSION
export COLAB_SESSION
command -v colab >/dev/null 2>&1 || export PATH="$HOME/.local/bin:$PATH"

SSH_HOST="${SSH_HOST:-colab-strata}"
SSH_OPTS=(-F "$ROOT/ssh_config")
# Место для сокета общего SSH-соединения
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"

log()  { printf '\033[36m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
warn() { printf '\033[33m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*" >&2; }
die()  { printf '\033[31m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*" >&2; exit 1; }

require_cmds() {
    local c
    for c in "$@"; do
        command -v "$c" >/dev/null 2>&1 || die "$(msg cmd_missing "$c")"
    done
}

# Определяем наличие рантайма по выводу colab status
session_exists() {
    local out
    out="$(colab status -s "$COLAB_SESSION" 2>&1)" || return 1
    ! grep -qi "not found" <<<"$out"
}

# Управление общим SSH-соединением, созданным через ControlMaster в ssh_config. Новое соединение не создаётся
ctl() { ssh "${SSH_OPTS[@]}" -O "$1" "${@:2}" "$SSH_HOST"; }

# Подготовка общего SSH-соединения. К рантайму Colab можно подключить только одно SSH-соединение одновременно,
# поэтому все ssh пользуются этим одним.
ensure_master() {
    ctl check >/dev/null 2>&1 && return 0
    (
        flock 9
        ctl check >/dev/null 2>&1 && exit 0
        setsid -w ssh "${SSH_OPTS[@]}" -o ControlMaster=yes -N -f "$SSH_HOST"
    ) 9>"$HOME/.ssh/colab-cm-$COLAB_SESSION.lock"
}

# Выполнение команды на VM Colab.
# Так как colab ssh создаёт рантайм заново, если его нет, сначала проверяем его существование.
rssh() {
    if ! session_exists; then
        warn "$(msg no_runtime_skip_ssh "$COLAB_SESSION")"
        return 255
    fi
    ensure_master || return 255
    ssh "${SSH_OPTS[@]}" "$SSH_HOST" "$@"
}

# Превращает указанные переменные в вид «NAME=значение ...», чтобы их можно было подставить перед удалённой командой
remote_env() {
    local v out=""
    for v in "$@"; do out+="$v=$(printf '%q' "${!v}") "; done
    printf '%s' "$out"
}

# Проверяем, входит ли значение настройки в список допустимых. Если пусто — оставляем на усмотрение Strata
check_choice() {
    local name="$1" value="$2" c
    shift 2
    [[ -z "$value" ]] && return 0
    for c in "$@"; do [[ "$value" == "$c" ]] && return 0; done
    die "$(msg bad_choice "$name" "$value" "$*")"
}

remote_healthy() {
    rssh "curl -sf -m 5 http://127.0.0.1:$REMOTE_PORT/health >/dev/null" 2>/dev/null
}

# Должно совпадать со значением в remote-setup.sh
EXIT_MARK='[strata-colab-cli] setup.sh exited'
PORT_ERR_RE='already in use|address in use|eaddrinuse'

# Запуск Strata на VM Colab. Если уже запущен или запускается — ничего не делает. Аргумент 1 — останавливает и запускает заново.
remote_start() {
    local FORCE_RESTART="${1:-0}"
    check_choice KV_CACHE "$KV_CACHE" "${KV_CACHE_CHOICES[@]}"
    check_choice DRAFTER "$DRAFTER" "${DRAFTER_CHOICES[@]}"
    # Тексты сообщений отправляются вместе, язык берётся уже выбранный локально.
    # Секретные значения не помещаем в командную строку, а передаём строками присваивания в начале отправляемого тела
    {
        printf 'API_KEY=%q\nHF_TOKEN=%q\n' "$API_KEY" "$HF_TOKEN"
        cat "$ROOT/lib/messages.sh" "$ROOT/../Server/remote-setup.sh"
    } | rssh "$(remote_env STRATA_REPO REMOTE_DIR DATA_DIR MODEL CONTEXT REMOTE_PORT STRATA_EXTRA_ARGS REMOTE_LOG \
                MODEL_FAMILY MODEL_REPO MODEL_FILES MODEL_REVISION KV_CACHE DRAFTER FORCE_RESTART MSG_LANG) bash -s"
}

# Проверка состояния на стороне Colab за один SSH-запрос: HEALTHY / PORT_IN_USE / EXITED / последняя строка лога
remote_poll() {
    local q_log
    q_log="$(printf '%q' "$REMOTE_LOG")"
    rssh "if curl -sf -m 5 http://127.0.0.1:$REMOTE_PORT/health >/dev/null 2>&1; then echo HEALTHY;
          elif tail -n 40 $q_log 2>/dev/null | grep -qiE '$PORT_ERR_RE'; then echo PORT_IN_USE;
          elif tail -n 5 $q_log 2>/dev/null | grep -qF '$EXIT_MARK'; then echo EXITED;
          elif ! tmux has-session -t strata 2>/dev/null; then echo NOT_RUNNING;
          else tail -c 400 $q_log 2>/dev/null | tr '\r' '\n' | grep -v '^[[:space:]]*\$' | tail -n 1; fi" \
        2>/dev/null || msg ssh_no_response
}

# Ожидание завершения запуска. Если setup.sh упал, например из-за занятого порта, повторяем до SETUP_RETRIES раз.
wait_healthy() {
    local deadline=$((SECONDS + HEALTH_TIMEOUT_MIN * 60)) status why retries=0
    while true; do
        status="$(remote_poll)"
        case "$status" in
            HEALTHY) return 0 ;;
            PORT_IN_USE|EXITED|NOT_RUNNING)
                case "$status" in
                    PORT_IN_USE) why="$(msg why_port_in_use "$REMOTE_PORT")" ;;
                    EXITED)      why="$(msg why_setup_exited)" ;;
                    *)           why="$(msg why_not_running)" ;;
                esac
                (( retries < SETUP_RETRIES )) ||
                    die "$(msg retry_exhausted "$why" "$SETUP_RETRIES")"
                retries=$((retries + 1))
                warn "$(msg retry_setup "$why" "$retries" "$SETUP_RETRIES")"
                remote_start 1
                deadline=$((SECONDS + HEALTH_TIMEOUT_MIN * 60))
                ;;
            *) if [[ -n "${status//[[:space:]]/}" ]]; then printf '    %s\n' "${status:0:160}"; fi ;;
        esac
        (( SECONDS < deadline )) || die "$(msg start_timeout "$HEALTH_TIMEOUT_MIN")"
        sleep "$POLL_SEC"
    done
}

local_healthy() { curl -sf -m 5 "http://127.0.0.1:$LOCAL_PORT/health" >/dev/null 2>&1; }

local_port_in_use() { ss -ltnH "sport = :$LOCAL_PORT" 2>/dev/null | grep -q .; }

# Ждём, пока SSH станет доступен. Сразу после запуска VM это занимает немного времени
wait_ssh() {
    local i err
    for i in 1 2 3 4 5 6; do
        err="$(rssh true 2>&1 >/dev/null)" && return 0
        if grep -q "429" <<<"$err"; then
            warn "$(msg ssh_busy_429 "$i")"
        else
            warn "$(msg ssh_waiting "$i")"
        fi
        sleep 10
    done
    die "$(msg ssh_failed)"
}

# ---- Тоннель через общее SSH-соединение ----
stop_master() { ctl exit >/dev/null 2>&1 || true; }

FWD_SPEC="127.0.0.1:$LOCAL_PORT:127.0.0.1:$REMOTE_PORT"
KEEPALIVE_PID=""

# Добавление проброса порта к общему SSH-соединению.
# Пока окно открыто, держим одно пустое соединение, чтобы не разрывать связь.
open_link() {
    rssh true || return 1
    if [[ -z "$KEEPALIVE_PID" ]] || ! kill -0 "$KEEPALIVE_PID" 2>/dev/null; then
        # shellcheck disable=SC2016
        ssh "${SSH_OPTS[@]}" "$SSH_HOST" 'while kill -0 $PPID 2>/dev/null; do sleep 30; done' \
            </dev/null >/dev/null 2>&1 &
        KEEPALIVE_PID=$!
    fi
    ctl forward -L "$FWD_SPEC" >/dev/null 2>&1
}

close_link() {
    if [[ -n "$KEEPALIVE_PID" ]]; then
        kill "$KEEPALIVE_PID" 2>/dev/null || true
        KEEPALIVE_PID=""
    fi
    ctl cancel -L "$FWD_SPEC" >/dev/null 2>&1 || true
}

open_browser() {
    local url="http://localhost:$LOCAL_PORT"
    if command -v cmd.exe >/dev/null 2>&1; then
        (cd /mnt/c 2>/dev/null || true; cmd.exe /c start "" "$url" >/dev/null 2>&1) || true
    elif command -v xdg-open >/dev/null 2>&1; then
        xdg-open "$url" >/dev/null 2>&1 || true
    fi
}

print_endpoints() {
    local base="http://localhost:$LOCAL_PORT"
    echo
    echo "  $(msg ep_webui "$base")"
    echo "  $(msg ep_openai "$base/v1")"
    echo "  $(msg ep_anthropic "$base/v1/messages")"
    echo "  $(msg ep_apikey "${API_KEY:-$(msg ep_apikey_unset)}")"
    echo
}

# Останавливаем up.sh / tunnel.sh, которые держат тоннель в другом окне. Тоннель закроется в их обработчике завершения
stop_tunnel() {
    local pid
    pid="$(cat "$TUNNEL_PID_FILE" 2>/dev/null)" || return 0
    if kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || true
        local i
        for i in 1 2 3 4 5; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    fi
    rm -f "$TUNNEL_PID_FILE"
}

# Тоннель удерживается этим процессом. Закрыть окно или нажать Ctrl+C можно, отключив только тоннель.
run_tunnel_foreground() {
    local other
    other="$(cat "$TUNNEL_PID_FILE" 2>/dev/null || true)"
    if [[ -n "$other" && "$other" != "$$" ]] && kill -0 "$other" 2>/dev/null && local_healthy; then
        log "$(msg tunnel_already)"
        [[ "$OPEN_BROWSER" == 1 ]] && open_browser
        print_endpoints
        return 0
    fi
    # Если от предыдущего окна остался проброс, убираем его, а затем проверяем, свободен ли порт
    close_link
    if local_port_in_use; then
        die "$(msg local_port_busy "$LOCAL_PORT")"
    fi

    echo "$$" > "$TUNNEL_PID_FILE"
    trap 'close_link; rm -f "$TUNNEL_PID_FILE"; echo; warn "$(msg tunnel_closed)"' EXIT
    trap 'exit 130' INT TERM

    open_link || die "$(msg tunnel_failed)"
    local i
    for i in $(seq 1 30); do
        local_healthy && break
        sleep 2
    done
    local_healthy || die "$(msg tunnel_unreachable)"

    log "$(msg ready)"
    [[ "$OPEN_BROWSER" == 1 ]] && open_browser
    print_endpoints
    log "$(msg tunnel_hold)"
    watch_strata
}

# Пока тоннель удерживается, следим, отвечает ли Strata.
# Если на стороне Colab всё упало — заново выполняем настройку; если отключился только тоннель — восстанавливаем его.
watch_strata() {
    local fails=0
    while true; do
        sleep "$WATCH_SEC"
        if local_healthy; then
            fails=0
            continue
        fi
        fails=$((fails + 1))
        (( fails >= 2 )) || continue    # одиночный сбой — подождём и посмотрим
        fails=0

        session_exists || { warn "$(msg runtime_stopped "$COLAB_SESSION")"; break; }
        if remote_healthy; then
            warn "$(msg tunnel_stuck)"
            open_link || warn "$(msg relink_retry_later)"
            continue
        fi
        warn "$(msg strata_down_recovering)"
        remote_start 0
        wait_healthy
        open_link || warn "$(msg relink_retry_later)"
        log "$(msg recovered)"
    done
}
