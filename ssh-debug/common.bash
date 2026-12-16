# shellcheck source=../common/utils.bash
source "$(dirname "${BASH_SOURCE[0]}")/../common/utils.bash"

state_dir() {
    echo "${RUNNER_TEMP:-/tmp}/ssh-debug"
}

is_pid_alive() {
    # sshd runs as root so we cannot use `kill -0`.
    # dead processes may be left as zombies in container jobs since no init reaps them
    case "$(ps -o stat= -p "$1")" in
        '' | Z* ) return 1 ;;
    esac
}

is_alive() {
    [ -s "$1" ] && is_pid_alive "$(cat "$1")"
}

stop_daemons() {
    local sshd_pid connections
    if is_alive "$STATE_DIR/cloudflared.pid"; then
        kill "$(cat "$STATE_DIR/cloudflared.pid")" 2>/dev/null || true
    fi
    if is_alive "$STATE_DIR/sshd.pid"; then
        # sshd removes the pid file on exit
        sshd_pid="$(cat "$STATE_DIR/sshd.pid")"
        # stopping the listener does not close established connections, which are handled by its children
        connections="$(pgrep -P "$sshd_pid" || true)"
        # shellcheck disable=SC2086
        sudo -n kill "$sshd_pid" $connections || true
        for _ in $(seq 1 50); do
            is_pid_alive "$sshd_pid" || return 0
            sleep 0.1
        done
        die "failed to stop sshd (pid $sshd_pid)"
    fi
}
