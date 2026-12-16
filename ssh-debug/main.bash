#!/bin/bash
set -eu

# shellcheck source=./common.bash
source "$(dirname "$0")/common.bash"

SSH_PORT=2222

is_running() {
    [ -f "$STATE_DIR/hostname" ] && is_alive "$STATE_DIR/sshd.pid" && is_alive "$STATE_DIR/cloudflared.pid"
}

cloudflared_url() {
    local arch
    case "$(uname -m)" in
        x86_64 )          arch=amd64 ;;
        aarch64 | arm64 ) arch=arm64 ;;
        * ) die "unsupported arch: $(uname -m)" ;;
    esac

    echo "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-$arch"
}

setup_authorized_keys() {
    # sshd may be already running with the current file, so replace it only after the new keys are validated
    local new_keys="$STATE_DIR/authorized_keys.new"
    if [ -n "$AUTHORIZED_KEYS" ]; then
        printf '%s\n' "$AUTHORIZED_KEYS" > "$new_keys"
    else
        [ -n "$ACTOR" ] || die "both authorized-keys and actor are empty"
        echo "fetching public keys of $ACTOR from GitHub" >&2
        curl -fsS "${GITHUB_SERVER_URL:-https://github.com}/$ACTOR.keys" > "$new_keys" \
            || die "failed to fetch public keys of $ACTOR. specify authorized-keys instead"
    fi
    ssh-keygen -l -f "$new_keys" > /dev/null 2>&1 \
        || die "no valid public keys to authorize. register your ssh key on GitHub or specify authorized-keys"
    chmod 600 "$new_keys"
    mv "$new_keys" "$STATE_DIR/authorized_keys"
}

start_sshd() {
    local sshd=/usr/sbin/sshd

    # GitHub-hosted ubuntu runners have openssh-server installed (via `ssh` package)
    [ -x "$sshd" ] || die "$sshd not found. please install openssh-server"

    ssh-keygen -q -t ed25519 -N '' -C '' -f "$STATE_DIR/host_ed25519_key"

    # sshd needs to run as root to allocate pty for the user, but only the current user is allowed to log in
    cat > "$STATE_DIR/sshd_config" <<EOC
Port $SSH_PORT
ListenAddress 127.0.0.1
HostKey "$STATE_DIR/host_ed25519_key"
PidFile "$STATE_DIR/sshd.pid"
AuthorizedKeysFile "$STATE_DIR/authorized_keys"
AllowUsers $(id -un)
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
# with UsePAM no, sshd rejects login to locked accounts even with public key.
# password authentication is still disabled by PasswordAuthentication and KbdInteractiveAuthentication
UsePAM yes
StrictModes no
PrintMotd no
ClientAliveInterval 30
EOC

    # privilege separation directory may not exist if ssh service has never been started
    sudo mkdir -p /run/sshd
    # sshd requires to be executed with absolute path
    if sudo "$sshd" -f "$STATE_DIR/sshd_config" -E "$STATE_DIR/sshd.log"; then
        for _ in $(seq 1 50); do
            [ -s "$STATE_DIR/sshd.pid" ] && return 0
            sleep 0.1
        done
    fi
    sudo cat "$STATE_DIR/sshd.log" >&2 || true
    die "sshd did not start"
}

start_cloudflared() {
    local url hostname
    url="$(cloudflared_url)"
    echo "downloading cloudflared from $url" >&2
    curl -fsSL -o "$STATE_DIR/cloudflared" "$url"
    chmod +x "$STATE_DIR/cloudflared"

    nohup "$STATE_DIR/cloudflared" tunnel --no-autoupdate --url "ssh://127.0.0.1:$SSH_PORT" \
        > "$STATE_DIR/cloudflared.log" 2>&1 < /dev/null &
    echo "$!" > "$STATE_DIR/cloudflared.pid"

    for _ in $(seq 1 120); do
        hostname="$(grep -oE 'https://[a-z0-9]+(-[a-z0-9]+)+\.trycloudflare\.com' "$STATE_DIR/cloudflared.log" | head -1 | sed 's#^https://##' || true)"
        if [ -n "$hostname" ]; then
            echo "$hostname" > "$STATE_DIR/hostname"
            return 0
        fi
        is_alive "$STATE_DIR/cloudflared.pid" || break
        sleep 0.5
    done
    cat "$STATE_DIR/cloudflared.log" >&2 || true
    stop_daemons
    die "failed to start cloudflared quick tunnel"
}

print_info() {
    local hostname user info
    hostname="$(cat "$STATE_DIR/hostname")"
    user="$(id -un)"

    info="$(cat <<EOI
Add the following to your ~/.ssh/config (cloudflared is required on your machine):

    Host *.trycloudflare.com
        ProxyCommand cloudflared access ssh --hostname %h

then connect with:

    ssh $user@$hostname

or without ~/.ssh/config:

    ssh -o ProxyCommand='cloudflared access ssh --hostname %h' $user@$hostname

Host key (verify this when connecting):

    $(ssh-keygen -l -f "$STATE_DIR/host_ed25519_key.pub")

To trust the host key without prompt, add this line to known_hosts:

    $hostname $(cut -d' ' -f1,2 "$STATE_DIR/host_ed25519_key.pub")

At the end of the job, the job waits until all ssh sessions are closed unless wait-for-sessions is false.

Note: environment variables of the workflow are not set in the ssh session.
GITHUB_WORKSPACE is ${GITHUB_WORKSPACE:-(unknown)}
EOI
)"

    echo "$info"
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        printf '## SSH Debug\n\n```\n%s\n```\n' "$info" >> "$GITHUB_STEP_SUMMARY"
    fi
    if [ -n "${GITHUB_OUTPUT:-}" ]; then
        echo "hostname=$hostname" >> "$GITHUB_OUTPUT"
    fi
}

wait_for_continue() {
    local continue_file="$STATE_DIR/continue"
    rm -f "$continue_file"

    echo ""
    echo "Waiting. Run the following command in the ssh session to continue:"
    echo ""
    echo "    touch '$continue_file'"
    echo ""

    while ! [ -e "$continue_file" ]; do
        is_running || die "sshd or cloudflared exited while waiting"
        sleep 5
    done
    rm -f "$continue_file"
    echo "continuing"
}

main() {
    AUTHORIZED_KEYS="${AUTHORIZED_KEYS:-}"
    ACTOR="${ACTOR:-}"
    WAIT="${WAIT:-true}"

    [ "$(uname)" = Linux ] || die "ssh-debug supports only Linux runners"

    STATE_DIR="$(state_dir)"

    if is_running; then
        echo "ssh-debug is already running" >&2
        setup_authorized_keys
    else
        stop_daemons
        rm -rf "$STATE_DIR"
        mkdir -p "$STATE_DIR"
        chmod 700 "$STATE_DIR"

        setup_authorized_keys
        start_sshd
        start_cloudflared
    fi

    print_info

    if [ "$WAIT" = true ]; then
        wait_for_continue
    fi
}

main "$@"
