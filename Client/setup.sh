#!/usr/bin/env bash
# Устанавливает всё необходимое для работы на нативном Linux. Запускается всего один раз при первой установке.
set -euo pipefail

# shellcheck source=lib/messages.sh
source "$(dirname "$0")/lib/messages.sh"

msg sl_apt; echo
# Определяем пакетный менеджер
if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq openssh-client curl iproute2
elif command -v dnf >/dev/null 2>&1; then
    sudo dnf install -y openssh-clients curl iproute
elif command -v pacman >/dev/null 2>&1; then
    sudo pacman -Sy --noconfirm openssh curl iproute2
elif command -v zypper >/dev/null 2>&1; then
    sudo zypper install -y openssh curl iproute2
else
    warn "$(msg sl_unsupported_pkg)"
    exit 1
fi

export PATH="$HOME/.local/bin:$PATH"

msg sl_uv; echo
if ! command -v uv >/dev/null 2>&1; then
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$PATH"
fi
uv --version

msg sl_colab; echo
if command -v colab >/dev/null 2>&1; then
    uv tool upgrade google-colab-cli
else
    uv tool install google-colab-cli
fi

msg sl_key; echo
if [[ ! -f "$HOME/.ssh/id_ed25519" ]]; then
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
    ssh-keygen -t ed25519 -N "" -f "$HOME/.ssh/id_ed25519" -C "strata-colab-cli"
else
    msg sl_key_exists; echo
fi

msg sl_done