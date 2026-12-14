#!/usr/bin/env bash
#
#  push.sh — отправка изменений репозитория на GitHub
#
#  Использование:
#    ./push.sh "сообщение коммита"
#    ./push.sh -y "message"        # пропустить подтверждение
#    ./push.sh                     # сообщение запросится интерактивно
#
#  Баннер сгенерирован через веб-генератор figlet-api.onrender.com (шрифт: big)
#
#  Учётные данные для push берутся из credentials.env (в корне репозитория,
#  файл игнорируется гитом). Если данных нет — скрипт сообщит и завершится.
#
set -euo pipefail

# Никаких интерактивных запросов логина/пароля от git —
# только credentials.env или сохранённые креды (keyring).
export GIT_TERMINAL_PROMPT=0

# ─────────────────────────── Цвета ───────────────────────────
if [[ -t 1 ]]; then
    R=$'\e[31m'  G=$'\e[32m'  Y=$'\e[33m'  B=$'\e[34m'
    M=$'\e[35m'  C=$'\e[36m'  D=$'\e[2m'  BOLD=$'\e[1m'  RST=$'\e[0m'
else
    R='' G='' Y='' B='' M='' C='' D='' BOLD='' RST=''
fi

ok()   { echo "  ${G}✔${RST} $*"; }
warn() { echo "  ${Y}▲${RST} $*"; }
fail() { echo "  ${R}✘${RST} $*" >&2; exit 1; }
info() { echo "  ${C}•${RST} $*"; }

# ─────────────────────────── Баннер ──────────────────────────
banner() {
    local art=(
        '  _____ _______ _____         _______       '
        ' / ____|__   __|  __ \     /\|__   __|/\    '
        '| (___    | |  | |__) |   /  \  | |  /  \   '
        ' \___ \   | |  |  _  /   / /\ \ | | / /\ \  '
        ' ____) |  | |  | | \ \  / ____ \| |/ ____ \ '
        '|_____/   |_|  |_|  \_\/_/    \_\_/_/    \_\'
    )
    local w=0 l border
    for l in "${art[@]}"; do (( ${#l} > w )) && w=${#l}; done
    border="$(printf '═%.0s' $(seq 1 $((w + 2))))"
    echo
    echo "    ${M}╔${border}╗${RST}"
    for l in "${art[@]}"; do
        echo "    ${M}║${RST} ${BOLD}$(printf '%-*s' "$w" "$l")${RST} ${M}║${RST}"
    done
    echo "    ${M}╚${border}╝${RST}"
    echo "        ${D}git → github · add · commit · push${RST}"
    echo
}

# ─────────────────────────── Аргументы ───────────────────────
ASSUME_YES=0
COMMIT_MSG=''
while [[ $# -gt 0 ]]; do
    case "$1" in
        -y|--yes) ASSUME_YES=1; shift ;;
        -h|--help)
            grep '^#' "$0" | grep -v '^#!/' | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) COMMIT_MSG="$1"; shift ;;
    esac
done

banner

# ─────────────────────── Проверки окружения ──────────────────
git rev-parse --git-dir >/dev/null 2>&1 || fail "Это не git-репозиторий"
cd "$(git rev-parse --show-toplevel)"

BRANCH="$(git symbolic-ref --short HEAD 2>/dev/null || echo 'HEAD')"

echo "${BOLD}${C}┌─ Репозиторий ─────────────────────────────────────${RST}"
info "ветка:   ${BOLD}$BRANCH${RST}"

# Операция в процессе (merge/rebase)?
GIT_DIR="$(git rev-parse --git-dir)"
if [[ -e "$GIT_DIR/MERGE_HEAD" || -e "$GIT_DIR/rebase-merge" || -e "$GIT_DIR/rebase-apply" ]]; then
    fail "В репозитории незавершённая операция (merge/rebase). Сначала завершите её."
fi

# ─────────────────────────── Учётные данные ──────────────────
echo "${BOLD}${C}├─ Учётные данные ─────────────────────────────────${RST}"
CRED_FILE="$PWD/credentials.env"
PUSH_CRED=()

if [[ -n "${GITHUB_USER:-}" && -n "${GITHUB_PASS:-}" ]]; then
    export GITHUB_USER GITHUB_PASS
    CRED_HELPER="$(mktemp)"
    chmod 700 "$CRED_HELPER"
    cat > "$CRED_HELPER" <<'HELPER'
#!/bin/sh
[ "$1" = get ] || exit 0
echo "username=$GITHUB_USER"
echo "password=$GITHUB_PASS"
HELPER
    trap 'rm -f "$CRED_HELPER"' EXIT
    PUSH_CRED=(-c "credential.helper=$CRED_HELPER")
    ok "креды из окружения ${D}(user: $GITHUB_USER)${RST}"
elif [[ -f "$CRED_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$CRED_FILE"
    if [[ -n "${GITHUB_USER:-}" && -n "${GITHUB_PASS:-}" ]]; then
        export GITHUB_USER GITHUB_PASS
        CRED_HELPER="$(mktemp)"
        chmod 700 "$CRED_HELPER"
        cat > "$CRED_HELPER" <<'HELPER'
#!/bin/sh
[ "$1" = get ] || exit 0
echo "username=$GITHUB_USER"
echo "password=$GITHUB_PASS"
HELPER
        trap 'rm -f "$CRED_HELPER"' EXIT
        PUSH_CRED=(-c "credential.helper=$CRED_HELPER")
        ok "credentials.env ${D}(user: $GITHUB_USER)${RST}"
    else
        fail "Файл credentials.env пуст. Заполните его в корне репозитория:
       GITHUB_USER=ваш_логин
       GITHUB_PASS=ваш_токен (Personal Access Token, не пароль)"
    fi
else
    GH_HOST="$(git remote get-url origin 2>/dev/null | sed -n 's#^https://[^@]*@\([^:/]*\).*#\1#p')"
    [[ -n "$GH_HOST" ]] || GH_HOST="github.com"
    if printf 'protocol=https\nhost=%s\n\n' "$GH_HOST" | git credential fill >/dev/null 2>&1; then
        info "источник: ${D}system keyring ($GH_HOST)${RST}"
    else
        fail "Нет учётных данных для GitHub ($GH_HOST).
       Создайте файл credentials.env в корне репозитория и заполните:
         GITHUB_USER=ваш_логин
         GITHUB_PASS=ваш_токен (Personal Access Token, не пароль)"
    fi
fi

# ─────────────────────────── Изменения ───────────────────────
echo "${BOLD}${C}├─ Изменения ───────────────────────────────────────${RST}"
STATUS="$(git status --short)"
if [[ -z "$STATUS" ]]; then
    warn "Нет изменений для коммита"
    CHANGES=0
else
    CHANGES=1
    while IFS= read -r line; do
        code="${line:0:2}"; file="${line:3}"
        case "$code" in
            *D) echo "    ${R}-${RST} $file" ;;
            *A) echo "    ${G}+${RST} $file" ;;
            *M) echo "    ${Y}~${RST} $file" ;;
            *R) echo "    ${M}→${RST} $file" ;;
            *?) echo "    ${D}?${RST} $file ${D}(новый)${RST}" ;;
            *)  echo "    ${D}${code}${RST} $file" ;;
        esac
    done <<< "$STATUS"
fi

# Превью коммита, если изменения уже в индексе
if git diff --cached --quiet 2>/dev/null; then :; else
    echo "${D}    ── уже в индексе ──${RST}"
    git diff --cached --stat | sed 's/^/    /'
fi

# Отображение на remotе
AHEAD="$(git rev-list --count "@{upstream}..HEAD" 2>/dev/null || echo 0)"
BEHIND="$(git rev-list --count "HEAD..@{upstream}" 2>/dev/null || echo 0)"
if [[ "$AHEAD" != "0" || "$BEHIND" != "0" ]]; then
    echo "    ${D}отставание: ${BEHIND}, впереди: ${AHEAD}${RST}"
fi

# ─────────────────────── Сообщение коммита ───────────────────
echo "${BOLD}${C}├─ Коммит ──────────────────────────────────────────${RST}"
if [[ -z "$COMMIT_MSG" ]]; then
    read -r -p "  Сообщение коммита: " COMMIT_MSG
fi
[[ -n "$COMMIT_MSG" ]] || fail "Сообщение коммита пустое"

# ─────────────────────────── Подтверждение ───────────────────
echo
echo "${BOLD}${M}    Буду выполнено:${RST}"
echo "      ${G}git add -A${RST}"
echo "      ${G}git commit -m \"$COMMIT_MSG\"${RST}"
echo "      ${G}git push origin $BRANCH${RST}"
echo
if [[ "$CHANGES" == "0" && "$AHEAD" == "0" ]]; then
    warn "Нечего отправлять — выходим"
    exit 0
fi
if [[ "$ASSUME_YES" != "1" ]]; then
    read -r -p "  Отправить на GitHub? [y/N] " ans
    [[ "$ans" =~ ^[yY] ]] || { warn "Отменено"; exit 0; }
fi

# ─────────────────────────── Выполнение ──────────────────────
echo
echo "${BOLD}${C}┌─ Выполнение ──────────────────────────────────────${RST}"
git add -A
ok "Файлы добавлены в индекс"
git commit -m "$COMMIT_MSG" >/dev/null
ok "Создан коммит: ${D}$(git rev-parse --short HEAD)${RST}"
info "Отправка на origin/$BRANCH…"
if git "${PUSH_CRED[@]+"${PUSH_CRED[@]}"}" push origin "$BRANCH"; then
    ok "${BOLD}Готово!${RST} Изменения на GitHub 🚀"
else
    fail "Push не удался. Проверьте доступ к репозиторию (ветка защищена? нужны права?).
       Если 'Authentication failed' / 401 — обновите GITHUB_PASS (токен) в credentials.env."
fi
echo "${C}└──────────────────────────────────────────────────${RST}"
echo
