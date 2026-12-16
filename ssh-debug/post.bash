#!/bin/bash
set -eu

# shellcheck source=./common.bash
source "$(dirname "$0")/common.bash"

count_sessions() {
    # Anyone who knows the tunnel hostname can connect, so connections before authentication must not be counted.
    # They are titled like `sshd: user [priv]`, and logged in ones are `sshd: user` or `sshd: user@pts/0`.
    # The prefix is `sshd-session:` since OpenSSH 9.8.
    # Logged in processes are grandchildren of the listener, but direct children if the user is root on older OpenSSH.
    local listener connections
    listener="$(cat "$STATE_DIR/sshd.pid")"
    connections="$(pgrep -d, -P "$listener" || true)"
    ps -ww -o args= --ppid "$listener${connections:+,$connections}" \
        | awk -v user="$(id -un)" '
            ($1 == "sshd:" || $1 == "sshd-session:") && NF == 2 && ($2 == user || index($2, user "@") == 1) { count++ }
            END { print count + 0 }'
}

main() {
    WAIT_FOR_SESSIONS="${WAIT_FOR_SESSIONS:-true}"
    STATE_DIR="$(state_dir)"

    # not started or already stopped by another post step
    is_alive "$STATE_DIR/sshd.pid" || exit 0

    if [ "$WAIT_FOR_SESSIONS" = true ]; then
        local sessions last_print=0
        while sessions="$(count_sessions)" && [ "$sessions" -gt 0 ]; do
            if [ "$(( $(date +%s) - last_print ))" -ge 60 ]; then
                echo "waiting for $sessions ssh session(s) to be closed. exit the ssh session(s) to finish the job."
                last_print="$(date +%s)"
            fi
            sleep 5
        done
    fi

    echo "stopping sshd and cloudflared"
    kill "$(cat "$STATE_DIR/cloudflared.pid")" 2>/dev/null || true
    sudo kill "$(cat "$STATE_DIR/sshd.pid")" 2>/dev/null || true
}

main "$@"
