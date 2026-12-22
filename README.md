# claude-remote-container

Container image for a long-lived Claude Code agent host, driven over SSH with
[herdr](https://github.com/herdrdev/herdr) (`herdr --remote <host>`), the Herdr
desktop app (`hc machine add <host>` on the laptop, whose terminals run in
`herdr-core`), or [T3 Code](https://github.com/pingdotgg/t3code)
(**Settings → Environments → Add environment → SSH**). The runtimes are
independent and do not share sessions. It is meant to run as a single Kubernetes
pod with a persistent home volume.

## What is in it

- Ubuntu 26.04, `openssh-server` on port 2222, `tini` as PID 1.
- An unprivileged agent account (uid 1000, no sudo, no `adm`), named at start
  from `$USER`.
- Kubernetes and IaC tooling: `kubectl`, `kubectx` and `kubens` (with `fzf` for
  their pickers), `helm` (with the diff, s3, unittest and values-schema
  plugins), `helmfile`, `helm-docs`, `kubeconform`, `vals`, `velero`, `tofu`,
  `terraform`, `ansible-core`, `ansible-lint`.
- Language runtimes through [mise](https://mise.jdx.dev): `go`, `node`, `python`.
- General tooling: `gh`, `glab`, `infisical`, `rclone`, `trivy`, `yq`, `uv`,
  `pre-commit`, `lsof`, `herdr`, `herdr-core` (`hc`), `aws-sso`
  ([aws-sso-cli](https://github.com/synfinatic/aws-sso-cli)), Homebrew.
- [T3 Code](https://github.com/pingdotgg/t3code) (`t3`) unpacked under `/opt/t3`
  with an exec wrapper at `/usr/local/bin/t3`, so T3 Desktop's SSH launcher
  reuses it immediately when versions match.
- [OpenCode](https://opencode.ai) (`opencode`, V2 line) beside Claude Code, with
  its self-update off: the image pins the version.
- [oh-my-pi](https://github.com/can1357/oh-my-pi) (`omp`) on [Bun](https://bun.sh),
  installed under `/opt/omp`, where `omp update` cannot write: the image pins
  the version, and Renovate leaves its bumps for review.
- [ccstatusline](https://github.com/sirmalloc/ccstatusline) as the Claude Code
  status line, seeded with a default layout.
- zsh as the agent's login shell, with [starship](https://starship.rs) and
  `bat`; see [Shell](#shell).

Every downloaded binary is checked against the publisher's SHA-256 before it is
installed. herdr publishes no checksums file, so its hash comes from the GitHub
release API's asset digest; herdr-core's builds are not on GitHub, so its hash
comes from the per-version `manifest.json` on releases.herdr.dev, which is what
its own installer checks. mise verifies the runtimes itself: go against its
`.sha256`, node against GPG-signed `SHASUMS256`, python by GitHub attestation.

## Shell

The agent logs in to zsh. `/etc/zsh/zshenv` sources the same profile as bash,
so `ssh host cmd` gets the same `PATH` in either shell. Interactive shells, zsh
and bash alike, get the image defaults from `/usr/local/share/claude-remote/`:

- aliases `ll` (`ls -la`), `la` (`ls -A`), `k` (`kubectl`, with completion) and
  `cat` (`bat --paging=never`, which prints the file unchanged off a terminal);
- the starship prompt, and in zsh a 50,000-line shared history.

They load before `~/.zshrc` and `~/.bashrc`, so anything personal goes there,
on the home volume, along with `~/.config/starship.toml`. A one-line `~/.zshrc`
is seeded on first start, which keeps zsh's new-user wizard away.

sshd accepts the client's `LANG` and `LC_*`. The image builds `en_GB.UTF-8` and
`en_US.UTF-8`; for any other client locale, or none, the profile sets
`LC_ALL=C.UTF-8`, because libc otherwise falls back to ASCII and zsh garbles
non-Latin input such as Cyrillic.

## Language runtimes

mise works like tfenv for go, node and python. The image installs one default
version of each into `/usr/local/share/mise` and puts its shims on `PATH`. A
project picks another with `.go-version`, `.nvmrc` / `.node-version`,
`.python-version` or a `mise.toml`; the shim installs it on first use into
`~/.local/share/mise`, on the home volume, so it survives a restart.

```bash
cd ~/project && echo 24 > .nvmrc && node --version   # v24.x, installed on demand
mise use -g python@3.13                             # change the default for this user
mise ls                                             # (system) = image default
```

A `mise.toml` must be trusted once with `mise trust`. Ubuntu's own `python3`
stays at `/usr/bin/python3`; ansible, ansible-lint and pre-commit run on it.

## Runtime contract

The entrypoint refuses to start unless all of these are set:

| Input | Content |
| --- | --- |
| `USER` env var | The agent's login name. The uid 1000 account is renamed to it, and it is the only user `sshd` admits. Not `root`, not `linuxbrew`, not an existing system account or group. |
| `/mnt/claude-remote/hostkey/ssh_host_ed25519_key` | The SSH host key, unreadable by uid 1000. The image ships none. |
| `/mnt/claude-remote/authorized-keys/authorized_keys` | Keys allowed to log in as `$USER`. |

Optional: `CLAUDE_REMOTE_T3_PORT` starts an always-on T3 Code server on that
port (see [Always-on T3 Code server](#always-on-t3-code-server-optional)); a
value that is not a port number stops the entrypoint.

The keys are copied to root-owned paths before `sshd` starts, so the agent user
cannot change who may log in. The host key must not be readable by uid 1000, or
the entrypoint refuses to start: in Kubernetes mount its Secret with
`defaultMode: 0400` and do not set the pod's `fsGroup` to 1000, which makes it
group-readable; for a bind mount, make the file root-owned and 0400.

`/home/$USER` is expected to be a volume, mounted at the path matching `USER`;
anything the image needs lives outside `/home` (`/opt`, `/usr/local`), except
Homebrew in `/home/linuxbrew`. It is the only place that survives a restart, so
projects belong under it, conventionally `~/dev/<project>`. A project that needs
its own volume (size, backup policy) can be mounted below the home: on every
start the agent is given each root-owned mount root there, never the files in
it, which is what `fsGroup` would otherwise be needed for.

```bash
docker run -d -p 2222:2222 -e USER=jane \
  -v ./hostkey:/mnt/claude-remote/hostkey:ro \
  -v ./keys:/mnt/claude-remote/authorized-keys:ro \
  -v jane-home:/home/jane \
  ghcr.io/alekc/claude-remote-container:latest
```

Homebrew is the scratch tier: the agent user owns it, so `brew install` needs no
root, and it is outside the home volume, so it resets on every restart. Tools
that must survive a restart belong in this image.

On every start, `seed-home` copies defaults into the home volume where the file
is missing, and never over an existing one: the ccstatusline layout to
`~/.config/ccstatusline/settings.json`, a `statusLine` entry into
`~/.claude/settings.json` when it has none, and a symlink from `~/.t3/runtime`
to `/var/cache/claude-remote/t3/runtime` (recreating the cache target on every
start). It runs as the agent user, and a failure is logged without blocking
`sshd`. The defaults live in `/usr/local/share/claude-remote`.

`sshd` permits local TCP forwarding to loopback literals only
(`AllowTcpForwarding local`, `PermitOpen 127.0.0.1:* [::1]:*`,
`PermitListen none`), which is what T3 Code Desktop uses for its SSH tunnel;
`-L …:localhost:…`, non-loopback targets, remote forwarding (`-R`), X11, agent,
Unix-socket and tunnel forwarding are refused. Because an authenticated shell
user already has `nc` and pod-loopback access, `PermitOpen` guards against
accidental forwarding rather than serving as an isolation boundary (Kubernetes
network policies enforce isolation). An SSH-launched `t3 serve` stays bound to
`127.0.0.1`.

### Always-on T3 Code server (optional)

Set `CLAUDE_REMOTE_T3_PORT` (for example `3773`) and the entrypoint keeps
`t3 serve --host 0.0.0.0 --port $CLAUDE_REMOTE_T3_PORT --base-dir ~/.t3`
running as the agent user, restarting it 15 seconds after it exits, with the
same login-shell environment as an SSH session. Its output goes to
`~/.t3/always-on/server.log` (mode 0600, replaced on each start), not the
container log, because `t3 serve` prints a one-time administrative pairing
token at startup; the container log only records restarts. Clients that cannot use SSH (the T3 Code mobile app, a linked
environment on another machine) then pair with it directly over the network.
Unset, nothing listens beyond `sshd`.

- A wildcard bind records a loopback origin in `~/.t3/userdata/server-runtime.json`,
  so T3 Code Desktop's SSH launcher adopts this server rather than starting its
  own. Only one server can own `~/.t3`: if the launcher's own server is already
  running, this one retries until it exits.
- Off loopback, an unpaired caller can only read the environment descriptor,
  pair with a one-time credential or run OAuth flows. The port is still meant
  for a private network: expose it only through a network policy and a VPN or
  tailnet ACL, never publicly. Plain HTTP is only as private as that path.
- Mint a pairing code inside the container with
  `t3 auth pairing create --ttl 10m`.

In Kubernetes, `sshd` starts each login without the pod's environment, so
kubectl would miss the in-cluster `KUBERNETES_SERVICE_HOST` and `PORT` and fall
back to `localhost:8080`. The entrypoint copies both into `/etc/environment`,
which `pam_env` loads for every SSH session. When a service account token is
mounted, `seed-home` also writes `~/.kube/config` with an `in-cluster` context
that reads the token through `tokenFile`, so rotation keeps working. kubectl
ignores in-cluster config once any kubeconfig exists, so add other contexts to
that file beside `in-cluster` rather than replacing it.

Caches are kept off the home volume so they cannot fill it:
`XDG_CACHE_HOME=/var/cache/claude-remote` covers Go's build cache, uv, pip,
mise downloads, trivy, helm, T3 Code's compile cache and Homebrew, and
`GOMODCACHE` and npm's cache are pointed under it. `seed-home` also points
`~/.t3/runtime` into `/var/cache/claude-remote/t3/runtime` so fallback T3 Code
archives (~470 MiB unpacked per version, downloaded automatically whenever
Desktop's version differs from `/opt/t3`) stay off the home volume. Note that
T3 Code worktrees default to `~/.t3/worktrees` on the home volume; configure
`worktreesDirectory` in T3 Code if you want them on a separate volume. Without a
volume `/var/cache/claude-remote` lives in the container's writable layer,
which a new container starts without. In Kubernetes mount an `emptyDir` with a
`sizeLimit` there: it bounds the growth, survives container restarts, and is
emptied when the Pod is deleted. `go install` and `npm install -g` write to `~/.local/bin`,
which persists.

## Building

```bash
docker buildx build --platform linux/amd64 --load -t claude-remote:local .
docker run --rm --entrypoint /usr/local/libexec/claude-remote/smoke-test claude-remote:local
```

The smoke test runs every tool's version command, checks that `set-user` rejects
bad names and renames idempotently, that no host key and no sudo shipped, and
validates the sshd config. CI then starts the real entrypoint twice: with a host
key uid 1000 can read, which must refuse, and with a root-only one, which must
accept an SSH key login as `$USER` with the home seeded, the profile loaded for
a non-interactive command, and a fresh volume below the home writable.

On an Apple Silicon machine whose Docker runtime emulates amd64 with Rosetta,
the final stage fails: Ubuntu 26.04's `tar` needs the `openat2` syscall, which
Rosetta lacks, and the Homebrew installer runs `tar`.
The download stages run natively and are unaffected; CI builds the whole image
on native amd64.

## CI and tags

`.github/workflows/image.yml` builds once, tests, and only then pushes that same
image, never a rebuild, to `ghcr.io/alekc/claude-remote-container`:

| Event | Tags |
| --- | --- |
| Push to `main` | `latest`, `sha-<short>` |
| Pull request from this repo | `pr-<number>`, deleted when the PR closes |
| Pull request from a fork | built and tested, not pushed |
| Manual run on another branch | built and tested, not pushed |

## Updates

Renovate tracks the base image digest, every tool version (a `# renovate:`
comment above each `ARG`), the Homebrew installer's pinned commit and the
pinned action digests, after a 3-day release age. The installer commit has no
release timestamp to age, so its bumps skip that wait.

| PR | Contents | Merges itself |
| --- | --- | --- |
| `tooling` | Every tool and runtime minor or patch bump | Only if every bump in it may: a `gh`, `glab`, `infisical` bump or a go / node / python minor holds it for review |
| `tooling` (major) | Major bumps, in a separate PR | No |
| `tofu and terraform` | Both binaries | Minors and patches yes, majors no |
| `omp` | `@oh-my-pi/pi-coding-agent` | No |
| `t3code` | `pingdotgg/t3code` (stable semver only) | Minors and patches yes, majors no |
| base image, actions | Separate PRs | Actions yes, base image no |

`kubectl` stays on the cluster's minor (1.36).

## Not done yet

- Guard the agent from acting on production by default (preflight checks, managed
  Claude Code settings).
- A herdr, herdr-core, t3 or opencode binary left in `~/.local/bin` on the home
  volume shadows the image's copy; decide whether the image or the user owns it.
  `hc machine add --install` and `hc machine update` put one there when the
  image's `hc` is older than the laptop's, so keep the two on one version. For
  T3 Code, `~/.t3/runtime` is only used as a version-mismatch fallback; only
  `~/.local/bin/t3` (e.g. from `t3 update`) shadows `/usr/local/bin/t3`.
