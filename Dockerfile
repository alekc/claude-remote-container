# syntax=docker/dockerfile:1
# Agent host for remote Claude Code sessions driven through `herdr --remote`,
# the Herdr desktop app (`hc machine add`), or T3 Code over SSH.
# One download stage per tool, so a version bump rebuilds only its own layer.

# Downloads run natively: every asset is named amd64 explicitly, and tar needs
# openat2, which Rosetta's amd64 emulation lacks on an arm64 builder.
FROM --platform=$BUILDPLATFORM ubuntu:26.04@sha256:d66b366dac61b575bee2aef07e9c26e8070096fbe84a3d4d3eb0da069b5d76db AS dl
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl jq unzip xz-utils \
  && rm -rf /var/lib/apt/lists/*
COPY build/fetch.sh /usr/local/lib/fetch.sh
WORKDIR /w

FROM dl AS helm
# renovate: datasource=github-releases depName=helm/helm
ARG HELM_VERSION=4.3.2
RUN . /usr/local/lib/fetch.sh; f=helm-v${HELM_VERSION}-linux-amd64.tar.gz; \
  fetch https://get.helm.sh/$f $f; fetch https://get.helm.sh/$f.sha256sum sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 linux-amd64/helm /out/helm

FROM dl AS yq
# renovate: datasource=github-releases depName=mikefarah/yq
ARG YQ_VERSION=4.54.3
# yq's checksums file lists many hashes per asset; SHA-256 is column 19.
RUN . /usr/local/lib/fetch.sh; u=https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}; \
  f=yq_linux_amd64; fetch $u/$f $f; fetch $u/checksums sums; \
  verify "$(awk -v n=$f '$1 == n { print $19 }' sums)" $f; install -D -m 0755 $f /out/yq

FROM dl AS kubeconform
# renovate: datasource=github-releases depName=yannh/kubeconform
ARG KUBECONFORM_VERSION=0.8.0
RUN . /usr/local/lib/fetch.sh; u=https://github.com/yannh/kubeconform/releases/download/v${KUBECONFORM_VERSION}; \
  f=kubeconform-linux-amd64.tar.gz; fetch $u/$f $f; fetch $u/CHECKSUMS sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 kubeconform /out/kubeconform

FROM dl AS helm-docs
# renovate: datasource=github-releases depName=norwoodj/helm-docs
ARG HELM_DOCS_VERSION=1.14.2
RUN . /usr/local/lib/fetch.sh; u=https://github.com/norwoodj/helm-docs/releases/download/v${HELM_DOCS_VERSION}; \
  f=helm-docs_${HELM_DOCS_VERSION}_Linux_x86_64.tar.gz; fetch $u/$f $f; fetch $u/checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 helm-docs /out/helm-docs

FROM dl AS velero
# renovate: datasource=github-releases depName=vmware-tanzu/velero
ARG VELERO_VERSION=1.19.0
RUN . /usr/local/lib/fetch.sh; u=https://github.com/vmware-tanzu/velero/releases/download/v${VELERO_VERSION}; \
  d=velero-v${VELERO_VERSION}-linux-amd64; f=$d.tar.gz; fetch $u/$f $f; fetch $u/CHECKSUM sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 $d/velero /out/velero

FROM dl AS vals
# renovate: datasource=github-releases depName=helmfile/vals
ARG VALS_VERSION=0.51.1
RUN . /usr/local/lib/fetch.sh; u=https://github.com/helmfile/vals/releases/download/v${VALS_VERSION}; \
  f=vals_${VALS_VERSION}_linux_amd64.tar.gz; fetch $u/$f $f; fetch $u/vals_${VALS_VERSION}_checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 vals /out/vals

FROM dl AS helmfile
# renovate: datasource=github-releases depName=helmfile/helmfile
ARG HELMFILE_VERSION=1.8.5
RUN . /usr/local/lib/fetch.sh; u=https://github.com/helmfile/helmfile/releases/download/v${HELMFILE_VERSION}; \
  f=helmfile_${HELMFILE_VERSION}_linux_amd64.tar.gz; fetch $u/$f $f; fetch $u/helmfile_${HELMFILE_VERSION}_checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 helmfile /out/helmfile

FROM dl AS trivy
# renovate: datasource=github-releases depName=aquasecurity/trivy
ARG TRIVY_VERSION=0.76.2
RUN . /usr/local/lib/fetch.sh; u=https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}; \
  f=trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz; fetch $u/$f $f; fetch $u/trivy_${TRIVY_VERSION}_checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 trivy /out/trivy

FROM dl AS rclone
# renovate: datasource=github-releases depName=rclone/rclone
ARG RCLONE_VERSION=1.76.0
RUN . /usr/local/lib/fetch.sh; u=https://github.com/rclone/rclone/releases/download/v${RCLONE_VERSION}; \
  d=rclone-v${RCLONE_VERSION}-linux-amd64; f=$d.zip; fetch $u/$f $f; fetch $u/SHA256SUMS sums; \
  verify "$(sum_of sums $f)" $f; unzip -q $f; install -D -m 0755 $d/rclone /out/rclone

FROM dl AS uv
# renovate: datasource=github-releases depName=astral-sh/uv
ARG UV_VERSION=0.13.10
RUN . /usr/local/lib/fetch.sh; u=https://github.com/astral-sh/uv/releases/download/${UV_VERSION}; \
  d=uv-x86_64-unknown-linux-gnu; f=$d.tar.gz; fetch $u/$f $f; fetch $u/$f.sha256 sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 -t /out $d/uv $d/uvx

FROM dl AS herdr
# renovate: datasource=github-releases depName=herdrdev/herdr
ARG HERDR_VERSION=0.9.5
# No checksums file upstream: verify against the asset digest GitHub's
# release API reports. The optional token only lifts the API rate limit.
RUN --mount=type=secret,id=github_token,required=false . /usr/local/lib/fetch.sh; \
  f=herdr-linux-x86_64; auth=; \
  if [ -s /run/secrets/github_token ]; then auth="Authorization: Bearer $(cat /run/secrets/github_token)"; fi; \
  curl -fsSL --retry 3 ${auth:+-H "$auth"} https://api.github.com/repos/herdrdev/herdr/releases/tags/v${HERDR_VERSION} -o rel.json; \
  sum=$(jq -r --arg n $f '.assets[] | select(.name == $n) | .digest | ltrimstr("sha256:")' rel.json); \
  fetch https://github.com/herdrdev/herdr/releases/download/v${HERDR_VERSION}/$f $f; \
  verify "$sum" $f; install -D -m 0755 $f /out/herdr

FROM dl AS herdr-core
# Tags live on GitHub, builds on releases.herdr.dev: the hash comes from the
# per-version manifest there, as the upstream installer does. hc runs whatever
# herdr-core PATH finds, as the laptop's connect does, so a newer copy that
# `hc machine update` drops in ~/.local/bin cannot split hc from the server.
# renovate: datasource=github-tags depName=herdrdev/herdr-core
ARG HERDR_CORE_VERSION=0.1.22
RUN . /usr/local/lib/fetch.sh; u=https://releases.herdr.dev/core/${HERDR_CORE_VERSION}; \
  f=herdr-core-linux-x86_64.tar.gz; fetch $u/manifest.json m.json; fetch $u/$f $f; \
  verify "$(jq -r '.targets."linux-x86_64".sha256 // empty' m.json)" $f; tar -xzf $f herdr-core; \
  install -D -m 0755 herdr-core /out/herdr-core; \
  printf '#!/bin/sh\nexec herdr-core "$@"\n' > /out/hc; chmod 0755 /out/hc

FROM dl AS t3
# Self-contained T3 Code CLI + server runtime (~470 MiB unpacked). Desktop's SSH
# launcher reuses /usr/local/bin/t3 when its version matches exactly, and falls
# back to ~/.t3/runtime (seeded onto the cache volume) otherwise.
# renovate: datasource=github-releases depName=pingdotgg/t3code
ARG T3_VERSION=0.1.17
RUN . /usr/local/lib/fetch.sh; u=https://github.com/pingdotgg/t3code/releases/download/v${T3_VERSION}; \
  f=t3-${T3_VERSION}-linux-x64.tar.gz; fetch $u/$f $f; fetch $u/SHA256SUMS sums; \
  verify "$(sum_of sums $f)" $f; mkdir -p /out; \
  tar --no-same-owner --no-same-permissions -xzf "$f" -C /out --strip-components=1

FROM dl AS bun
# renovate: datasource=github-releases depName=oven-sh/bun
ARG BUN_VERSION=1.4.5
RUN . /usr/local/lib/fetch.sh; u=https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}; \
  f=bun-linux-x64.zip; fetch $u/$f $f; fetch $u/SHASUMS256.txt sums; \
  verify "$(sum_of sums $f)" $f; unzip -q $f; install -D -m 0755 bun-linux-x64/bun /out/bun \
  && ln -s bun /out/bunx

FROM dl AS opencode
# renovate: datasource=github-releases depName=anomalyco/opencode
ARG OPENCODE_VERSION=2.4.1
RUN . /usr/local/lib/fetch.sh; u=https://github.com/anomalyco/opencode/releases/download/v${OPENCODE_VERSION}; \
  f=opencode-linux-x64.tar.gz; fetch $u/$f $f; fetch $u/SHA256SUMS sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f opencode; install -D -m 0755 opencode /out/opencode

FROM dl AS gh
# renovate: datasource=github-releases depName=cli/cli
ARG GH_VERSION=2.105.0
RUN . /usr/local/lib/fetch.sh; u=https://github.com/cli/cli/releases/download/v${GH_VERSION}; \
  d=gh_${GH_VERSION}_linux_amd64; f=$d.tar.gz; fetch $u/$f $f; fetch $u/gh_${GH_VERSION}_checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 $d/bin/gh /out/gh

FROM dl AS glab
# renovate: datasource=gitlab-releases depName=gitlab-org/cli
ARG GLAB_VERSION=1.133.0
RUN . /usr/local/lib/fetch.sh; u=https://gitlab.com/gitlab-org/cli/-/releases/v${GLAB_VERSION}/downloads; \
  f=glab_${GLAB_VERSION}_linux_amd64.tar.gz; fetch $u/$f $f; fetch $u/checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 bin/glab /out/glab

FROM dl AS infisical
# renovate: datasource=github-releases depName=Infisical/cli
ARG INFISICAL_VERSION=0.45.14
RUN . /usr/local/lib/fetch.sh; u=https://github.com/Infisical/cli/releases/download/v${INFISICAL_VERSION}; \
  f=cli_${INFISICAL_VERSION}_linux_amd64.tar.gz; fetch $u/$f $f; fetch $u/checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f; install -D -m 0755 infisical /out/infisical

FROM dl AS aws-sso
# renovate: datasource=github-releases depName=synfinatic/aws-sso-cli
ARG AWS_SSO_VERSION=2.4.1
# A bare binary, no checksums file: verified like herdr, on the asset digest.
RUN --mount=type=secret,id=github_token,required=false . /usr/local/lib/fetch.sh; \
  f=aws-sso-${AWS_SSO_VERSION}-linux-amd64; auth=; \
  if [ -s /run/secrets/github_token ]; then auth="Authorization: Bearer $(cat /run/secrets/github_token)"; fi; \
  curl -fsSL --retry 3 ${auth:+-H "$auth"} https://api.github.com/repos/synfinatic/aws-sso-cli/releases/tags/v${AWS_SSO_VERSION} -o rel.json; \
  sum=$(jq -r --arg n $f '.assets[] | select(.name == $n) | .digest | ltrimstr("sha256:")' rel.json); \
  fetch https://github.com/synfinatic/aws-sso-cli/releases/download/v${AWS_SSO_VERSION}/$f $f; \
  verify "$sum" $f; install -D -m 0755 $f /out/aws-sso

FROM dl AS tofu
# Matches the laptop: a newer binary rewrites state irreversibly. No automerge.
# renovate: datasource=github-releases depName=opentofu/opentofu
ARG TOFU_VERSION=1.13.13
RUN . /usr/local/lib/fetch.sh; u=https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}; \
  f=tofu_${TOFU_VERSION}_linux_amd64.tar.gz; fetch $u/$f $f; fetch $u/tofu_${TOFU_VERSION}_SHA256SUMS sums; \
  verify "$(sum_of sums $f)" $f; tar -xzf $f tofu; install -D -m 0755 tofu /out/tofu

FROM dl AS terraform
# Same state-version hazard as tofu. No automerge.
# renovate: datasource=github-releases depName=hashicorp/terraform
ARG TERRAFORM_VERSION=1.17.3
RUN . /usr/local/lib/fetch.sh; u=https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}; \
  f=terraform_${TERRAFORM_VERSION}_linux_amd64.zip; fetch $u/$f $f; fetch $u/terraform_${TERRAFORM_VERSION}_SHA256SUMS sums; \
  verify "$(sum_of sums $f)" $f; unzip -q $f terraform; install -D -m 0755 terraform /out/terraform

FROM dl AS kubectl
# Tracks the cluster's minor; renovate.json holds it there.
# renovate: datasource=github-releases depName=kubernetes/kubernetes
ARG KUBECTL_VERSION=1.36.6
RUN . /usr/local/lib/fetch.sh; u=https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64; \
  fetch $u/kubectl kubectl; fetch $u/kubectl.sha256 sums; \
  verify "$(cat sums)" kubectl; install -D -m 0755 kubectl /out/kubectl

FROM dl AS kubectx
# renovate: datasource=github-releases depName=ahmetb/kubectx
ARG KUBECTX_VERSION=0.11.0
RUN . /usr/local/lib/fetch.sh; u=https://github.com/ahmetb/kubectx/releases/download/v${KUBECTX_VERSION}; \
  fetch $u/checksums.txt sums; for t in kubectx kubens; do f=${t}_v${KUBECTX_VERSION}_linux_x86_64.tar.gz; \
  fetch $u/$f $f; verify "$(sum_of sums $f)" $f; tar -xzf $f $t; install -D -m 0755 $t /out/$t; done

FROM dl AS starship
# renovate: datasource=github-releases depName=starship/starship
ARG STARSHIP_VERSION=1.27.0
# The .sha256 file holds the bare hash, no file name.
RUN . /usr/local/lib/fetch.sh; u=https://github.com/starship/starship/releases/download/v${STARSHIP_VERSION}; \
  f=starship-x86_64-unknown-linux-musl.tar.gz; fetch $u/$f $f; fetch $u/$f.sha256 sums; \
  verify "$(cut -d' ' -f1 sums)" $f; tar -xzf $f starship; install -D -m 0755 starship /out/starship

FROM dl AS mise
# renovate: datasource=github-releases depName=jdx/mise
ARG MISE_VERSION=2026.11.14
RUN . /usr/local/lib/fetch.sh; u=https://github.com/jdx/mise/releases/download/v${MISE_VERSION}; \
  f=mise-v${MISE_VERSION}-linux-x64; fetch $u/$f $f; fetch $u/SHASUMS256.txt sums; \
  verify "$(sum_of sums $f)" $f; install -D -m 0755 $f /out/mise

# Helm plugins: each release archive already holds the binary its plugin.yaml
# runs, so a verified unpack replaces `helm plugin install` and its hooks.
FROM dl AS helm-diff
# renovate: datasource=github-releases depName=databus23/helm-diff
ARG HELM_DIFF_VERSION=3.15.15
RUN . /usr/local/lib/fetch.sh; u=https://github.com/databus23/helm-diff/releases/download/v${HELM_DIFF_VERSION}; \
  f=helm-diff-linux-amd64.tgz; fetch $u/$f $f; fetch $u/helm-diff_${HELM_DIFF_VERSION}_checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; mkdir -p /out; untar_root $f /out

FROM dl AS helm-s3
# renovate: datasource=github-releases depName=hypnoglow/helm-s3
ARG HELM_S3_VERSION=0.17.2
RUN . /usr/local/lib/fetch.sh; u=https://github.com/hypnoglow/helm-s3/releases/download/v${HELM_S3_VERSION}; \
  f=helm-s3_${HELM_S3_VERSION}_linux_amd64.tar.gz; fetch $u/$f $f; fetch $u/helm-s3_${HELM_S3_VERSION}_checksums.txt sums; \
  verify "$(sum_of sums $f)" $f; mkdir -p /out/s3; untar_root $f /out/s3

FROM dl AS helm-unittest
# renovate: datasource=github-releases depName=helm-unittest/helm-unittest
ARG HELM_UNITTEST_VERSION=1.2.1
RUN . /usr/local/lib/fetch.sh; u=https://github.com/helm-unittest/helm-unittest/releases/download/v${HELM_UNITTEST_VERSION}; \
  f=helm-unittest-linux-amd64-${HELM_UNITTEST_VERSION}.tgz; fetch $u/$f $f; fetch $u/helm-unittest-checksum.sha sums; \
  verify "$(sum_of sums $f)" $f; mkdir -p /out/unittest; untar_root $f /out/unittest

FROM dl AS helm-schema
# renovate: datasource=github-releases depName=losisin/helm-values-schema-json
ARG HELM_SCHEMA_VERSION=2.6.1
RUN . /usr/local/lib/fetch.sh; u=https://github.com/losisin/helm-values-schema-json/releases/download/v${HELM_SCHEMA_VERSION}; \
  f=helm-values-schema-json_${HELM_SCHEMA_VERSION}_linux_amd64.tgz; fetch $u/$f $f; fetch $u/helm-values-schema-json-checksum.sha sums; \
  verify "$(sum_of sums $f)" $f; mkdir -p /out/schema; untar_root $f /out/schema

FROM ubuntu:26.04@sha256:d66b366dac61b575bee2aef07e9c26e8070096fbe84a3d4d3eb0da069b5d76db
ARG DEBIAN_FRONTEND=noninteractive
# The host keys openssh-server's postinst generates would ship in a public
# image; the entrypoint installs the real one from a mount.
RUN apt-get update \
  && apt-get install -y --no-install-recommends \
    bash-completion bat bats build-essential ca-certificates curl direnv dnsutils \
    file fzf git gnupg iproute2 iputils-ping jq less libatomic1 locales lsof netcat-openbsd \
    openssh-client openssh-server procps python3 python3-pip python3-venv \
    ripgrep rsync shellcheck tini tmux unzip vim xz-utils zip zsh \
  && rm -rf /var/lib/apt/lists/* /etc/ssh/ssh_host_* \
  && ln -s /usr/bin/batcat /usr/local/bin/bat

# sshd takes the client's LANG and LC_*; profile.d covers any locale not built.
RUN locale-gen en_GB.UTF-8 en_US.UTF-8

# The base image's uid 1000 becomes a neutral agent account without sudo or
# adm; the entrypoint renames it to $USER on every start.
RUN usermod -l agent -d /home/agent -c agent -s /usr/bin/zsh ubuntu \
  && groupmod -n agent ubuntu \
  && for g in sudo adm; do gpasswd -d agent "$g" >/dev/null 2>&1 || true; done \
  && rm -rf /home/ubuntu

COPY --from=helm /out/ /usr/local/bin/
COPY --from=yq /out/ /usr/local/bin/
COPY --from=kubeconform /out/ /usr/local/bin/
COPY --from=helm-docs /out/ /usr/local/bin/
COPY --from=velero /out/ /usr/local/bin/
COPY --from=vals /out/ /usr/local/bin/
COPY --from=helmfile /out/ /usr/local/bin/
COPY --from=trivy /out/ /usr/local/bin/
COPY --from=rclone /out/ /usr/local/bin/
COPY --from=uv /out/ /usr/local/bin/
COPY --from=herdr /out/ /usr/local/bin/
COPY --from=herdr-core /out/ /usr/local/bin/
COPY --from=bun /out/ /usr/local/bin/
COPY --from=opencode /out/ /usr/local/bin/
COPY --from=gh /out/ /usr/local/bin/
COPY --from=glab /out/ /usr/local/bin/
COPY --from=infisical /out/ /usr/local/bin/
COPY --from=aws-sso /out/ /usr/local/bin/
COPY --from=tofu /out/ /usr/local/bin/
COPY --from=terraform /out/ /usr/local/bin/
COPY --from=kubectl /out/ /usr/local/bin/
COPY --from=kubectx /out/ /usr/local/bin/
COPY --from=mise /out/ /usr/local/bin/
COPY --from=starship /out/ /usr/local/bin/

# Everything below lives outside /home, which the home volume hides.
ENV HELM_PLUGINS=/opt/helm/plugins
COPY --from=helm-diff /out/ /opt/helm/plugins/
COPY --from=helm-s3 /out/ /opt/helm/plugins/
COPY --from=helm-unittest /out/ /opt/helm/plugins/
COPY --from=helm-schema /out/ /opt/helm/plugins/

ENV UV_TOOL_DIR=/opt/uv/tools UV_TOOL_BIN_DIR=/usr/local/bin UV_PYTHON_PREFERENCE=only-system
# renovate: datasource=pypi depName=ansible-core
ARG ANSIBLE_CORE_VERSION=2.22.0
# renovate: datasource=pypi depName=ansible-lint
ARG ANSIBLE_LINT_VERSION=26.11.1
# renovate: datasource=pypi depName=pre-commit
ARG PRE_COMMIT_VERSION=4.7.0
RUN uv tool install --no-cache --python /usr/bin/python3 ansible-core==${ANSIBLE_CORE_VERSION} \
  && uv tool install --no-cache --python /usr/bin/python3 ansible-lint==${ANSIBLE_LINT_VERSION} \
  && uv tool install --no-cache --python /usr/bin/python3 pre-commit==${PRE_COMMIT_VERSION}

# Language runtimes come from mise, tfenv-style: these are the defaults, and a
# project's .go-version, .nvmrc, .python-version or mise.toml picks another,
# installed on first use into the home volume. mise verifies each download.
# renovate: datasource=golang-version depName=go
ARG GO_VERSION=1.27.4
# renovate: datasource=node-version depName=node
ARG NODE_VERSION=26.13.1
# renovate: datasource=python-version depName=python
ARG PYTHON_VERSION=3.15.2
RUN install -d /etc/mise \
  && printf '%s\n' '[tools]' "go = \"${GO_VERSION}\"" "node = \"${NODE_VERSION}\"" \
    "python = \"${PYTHON_VERSION}\"" '[settings]' \
    'idiomatic_version_file_enable_tools = ["go", "node", "python"]' \
    > /etc/mise/config.toml \
  && mise install --system \
  && mise reshim --system \
  && rm -rf /root/.cache /root/.local
ENV PATH=/usr/local/share/mise/shims:$PATH

# Claude Code status line. Its own prefix keeps it off any one node version:
# the shebang finds node through the mise shim, whichever version is active.
# renovate: datasource=npm depName=ccstatusline
ARG CCSTATUSLINE_VERSION=2.2.34
RUN npm install --global --prefix /opt/ccstatusline --cache /tmp/npm-cache \
    --no-fund --no-audit ccstatusline@${CCSTATUSLINE_VERSION} \
  && ln -s /opt/ccstatusline/bin/ccstatusline /usr/local/bin/ccstatusline \
  && rm -rf /tmp/npm-cache

# oh-my-pi runs on Bun. A root-owned prefix keeps `omp update` from replacing
# the pinned version, which ai-worker's guard was tested against.
# renovate: datasource=npm depName=@oh-my-pi/pi-coding-agent
ARG OMP_VERSION=19.8.11
RUN install -d /opt/omp \
  && printf '%s\n' '{"name": "omp-pin", "private": true}' > /opt/omp/package.json \
  && cd /opt/omp \
  && BUN_INSTALL_CACHE_DIR=/tmp/bun-cache bun add --exact --no-progress \
    @oh-my-pi/pi-coding-agent@${OMP_VERSION} \
  && ln -s /opt/omp/node_modules/.bin/omp /usr/local/bin/omp \
  && rm -rf /tmp/bun-cache

# Homebrew is the scratch tier: owned by the agent user, so installs need no
# sudo, and outside the home volume, so they reset on every restart.
# The installer is pinned to a commit, which fixes its content; it then clones
# Homebrew's latest release over git, which no checksum here can pin.
RUN install -d -o 1000 -g 1000 /home/linuxbrew
USER 1000:1000
# renovate: datasource=git-refs depName=https://github.com/Homebrew/install branch=main
ARG HOMEBREW_INSTALL_REF=e09ddecb4d4f4a3e776c00c62e010276133d1eed
RUN curl -fsSL --proto '=https' -o /tmp/brew-install.sh \
    "https://raw.githubusercontent.com/Homebrew/install/${HOMEBREW_INSTALL_REF}/install.sh" \
  && HOME=/tmp/brew-home NONINTERACTIVE=1 HOMEBREW_NO_ANALYTICS=1 bash /tmp/brew-install.sh \
  && rm -rf /tmp/brew-home /tmp/brew-install.sh
USER root

# Placed after Homebrew so frequent T3 Code releases do not invalidate the
# runtime or Homebrew layers. Exec wrapper (not a symlink) keeps argv[0] under
# /opt/t3 so sibling native helpers resolve beside the binary.
COPY --from=t3 /out/ /opt/t3/
RUN printf '#!/bin/sh\nexec /opt/t3/t3 "$@"\n' > /usr/local/bin/t3 \
  && chmod 0755 /usr/local/bin/t3

COPY rootfs/ /
# Sourced at the top: bash.bashrc returns early when non-interactive, and bash
# reads it for `ssh host cmd` too. zsh reads zshenv for every shell. The
# profile prints nothing, so scp is safe. Interactive defaults go last.
RUN chmod 0755 /usr/local/sbin/claude-remote-entrypoint /usr/local/libexec/claude-remote/* \
  && sed -i '1i . /etc/profile.d/claude-remote.sh' /etc/bash.bashrc \
  && head -n1 /etc/bash.bashrc | grep -qx '. /etc/profile.d/claude-remote.sh' \
  && echo '. /etc/profile.d/claude-remote.sh' >> /etc/zsh/zshenv \
  && echo '. /usr/local/share/claude-remote/bashrc' >> /etc/bash.bashrc \
  && echo '. /usr/local/share/claude-remote/zshrc' >> /etc/zsh/zshrc

EXPOSE 2222
# -g: SIGTERM reaches the entrypoint's whole group, so an always-on t3 serve
# gets it too. sshd's sessions run setsid and are not in that group.
ENTRYPOINT ["/usr/bin/tini", "-g", "--", "/usr/local/sbin/claude-remote-entrypoint"]
