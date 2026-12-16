# SSH Debug

GitHub Action to log in to the runner with ssh for debugging.

This action starts `sshd` on the runner and exposes it with [Cloudflare quick tunnel] (no Cloudflare account is required).
The ssh connection is end-to-end encrypted, and the host key fingerprint is shown in the log so you can verify it.

By default, this action waits in the step until you log in and run `touch <path shown in the log>`.
`sshd` keeps running in background after that, so you can stay logged in while the following steps are running.
At the end of the job, the post step of this action waits until all ssh sessions are closed,
so the job (and the runner) is kept while you are logged in.

Only Linux runners are supported. `openssh-server` is required (installed on GitHub-hosted ubuntu runners).

[Cloudflare quick tunnel]: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/do-more-with-tunnels/trycloudflare/

## Usage

```yaml
name: ci

on:
  workflow_dispatch:
    inputs:
      ssh:
        description: 'Enable ssh debugging'
        type: boolean
        default: false

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: anatawa12/sh-actions/ssh-debug@master
        if: ${{ github.event_name == 'workflow_dispatch' && inputs.ssh }}
      # ... the steps you want to debug ...

      # If you want to stop again after steps (e.g. when failed), use this action again.
      # This reuses the already running sshd and tunnel.
      - uses: anatawa12/sh-actions/ssh-debug@master
        if: ${{ always() && github.event_name == 'workflow_dispatch' && inputs.ssh }}
```

The connection information is shown in the log and the job summary.

To connect, [cloudflared] is required on your machine.
Add the following to your `~/.ssh/config`:

```
Host *.trycloudflare.com
    ProxyCommand cloudflared access ssh --hostname %h
```

then connect with `ssh runner@<hostname shown in the log>`.

[cloudflared]: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/

## Security

Anyone who can log in can do anything on the runner, including reading secrets used in the job.

- By default, only the user who triggered or re-ran the workflow (`github.triggering_actor`) can log in with ssh keys registered on GitHub.
- Specify `actor` to allow only the specific user, regardless of who triggered or re-ran the workflow.
  ```yaml
  - uses: anatawa12/sh-actions/ssh-debug@master
    with:
      actor: anatawa12
  ```
  If you use this action multiple times in a job, specify it every time. The last one is applied to new connections.
- Password authentication is disabled.
- Do not enable this action for workflows that can be triggered by others, like `pull_request_target`.

## Customizing

### inputs

Following inputs can be used as `step.with` keys:

| Name                   | Type   | Default         | Description                                                                                                                     |
|------------------------|--------|-----------------|---------------------------------------------------------------------------------------------------------------------------------|
| `authorized-keys`      | String | (GitHub keys)   | Public keys allowed to log in, one per line. By default, keys of `actor` registered on GitHub are used.                         |
| `actor`                | String | (who ran it)    | GitHub user allowed to log in. By default, `github.triggering_actor`. Ignored if `authorized-keys` is specified.                |
| `wait`                 | Bool   | `true`          | Wait in this step until `touch <state-dir>/continue` is executed in the ssh session. The exact command is shown in the log.    |
| `wait-for-sessions`    | Bool   | `true`          | At the end of the job, wait until all ssh sessions are closed. The job timeout will be applied.                                 |

### outputs

| Name       | Description                                                 |
|------------|-------------------------------------------------------------|
| `hostname` | Hostname of the quick tunnel, like `xxxx.trycloudflare.com` |

## Notes

- This is a JavaScript action only to have a post step. The main logic is written in bash.
- Job timeout and cancellation still terminate the ssh sessions.

- Environment variables of the workflow are not set in the ssh session.
- `sudo` can be used without password on GitHub-hosted runners.
