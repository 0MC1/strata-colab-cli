#!/usr/bin/env bash
# Создаёт рантайм в Colab, запускает Strata и подключает WebUI / API к локальной машине.
# Даже если что-то упадёт по ходу, повторный запуск пропустит выполненные шаги и продолжит с места остановки.
source "$(dirname "$0")/lib/common.sh"

check_gpu() {
    local gpu
    gpu="$(rssh "nvidia-smi --query-gpu=name,memory.total --format=csv,noheader" 2>/dev/null | head -n 1 || true)"
    log "$(msg gpu_line "${gpu:-$(msg gpu_unknown)}")"
    [[ "$gpu" =~ $EXPECT_GPU_REGEX ]] && return 0

    warn "$(msg gpu_mismatch "$EXPECT_GPU_REGEX")"
    local ans
    case "$ON_GPU_MISMATCH" in
        continue) return 0 ;;
        stop) ans=n ;;
        *) read -r -p "$(msg gpu_continue_prompt)" ans || ans=n ;;
    esac
    [[ "$ans" =~ ^[yY] ]] && return 0

    log "$(msg stopping_to_save)"
    stop_master
    colab stop -s "$COLAB_SESSION" || true
    die "$(msg gpu_aborted)"
}

main() {
    require_cmds colab ssh curl ss

    log "$(msg units_left)"
    colab usage 2>/dev/null | sed 's/^/    /' || true

    # 1. Рантайм
    if session_exists; then
        log "$(msg runtime_exists "$COLAB_SESSION")"
    else
        local new_args=(-s "$COLAB_SESSION" --gpu "$GPU")
        [[ "$HIGH_MEM" == 1 ]] && new_args+=(--high-mem)
        # Если осталось общее SSH-соединение к предыдущему рантайму, закрываем его
        stop_master
        log "$(msg runtime_creating "colab new ${new_args[*]}")"
        colab new "${new_args[@]}"
    fi

    # 2. SSH и GPU
    log "$(msg ssh_connecting)"
    wait_ssh
    check_gpu

    # 3. Настройка и запуск Strata. Работает в tmux на VM
    log "$(msg preparing)"
    remote_start 0

    # 4. Ожидание завершения запуска. Если упадёт, автоматически заново выполняет настройку на стороне Colab
    log "$(msg waiting_start)"
    wait_healthy
    log "$(msg started)"

    # 5. Тоннель → браузер
    run_tunnel_foreground
}

main "$@"
