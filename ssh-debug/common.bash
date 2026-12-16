# shellcheck source=../common/utils.bash
source "$(dirname "${BASH_SOURCE[0]}")/../common/utils.bash"

state_dir() {
    echo "${RUNNER_TEMP:-/tmp}/ssh-debug"
}

is_alive() {
    # sshd runs as root so we cannot use `kill -0`
    [ -s "$1" ] && [ -d "/proc/$(cat "$1")" ]
}
