# Base image for a shared GitLab CI template library.
#
# EVERYTHING HERE IS PINNED ON PURPOSE. This image is published as
# aminmukh/dind-make-git:deploy and is the default `image:` for every pipeline
# consuming that library -- pulled on essentially every job. There is no
# staging tag, so merging to the `deploy` branch IS the release: an unpinned
# input means a README typo can reship a different toolchain to every consumer
# at once.
#
# To bump a version: edit the ARG, open a PR, let the smoke test run. See README.

# yq: copied from the official image, pinned by tag AND digest (an index digest, so it resolves per platform).
# The deploy jobs edit values.yaml with it; without it they have to `docker run mikefarah/yq`, which needs the
# Docker socket and a build dir at the same path on the host. Bump the tag and the digest together; the smoke
# test fails if `yq --version` disagrees with YQ_VERSION.
ARG YQ_VERSION=4.48.2
FROM mikefarah/yq:${YQ_VERSION}@sha256:f7fe014cd27b255ee16416999a7cb7eb29dd30f6f61a331ee3e09febf80ee1de AS yq

# Pinned by tag AND digest. The tag is for humans; the digest is what actually
# binds. (The old `docker:28` floated: a rebuild would have silently moved to
# whatever 28.x was current.)
#
# 29.8.0 rather than the 28.4.0 the live image shipped: the CI templates run
# their docker:build job on docker:29.8.0-cli for a buildx/BuildKit skew fix,
# and keeping the default job image on the same docker CLI means one version to
# reason about instead of two. Verified against the runner's podman 5.8.2 --
# CLI 29.8.0 negotiates to API 1.44 exactly as 28.4.0 did.
#
# This also moves the Alpine base 3.22 -> 3.24, so every apk package below moves
# with it (see the unpinned-packages note further down).
FROM docker:29.8.0@sha256:5efed980cba3fc126cf54e21a5a6ff8849d05b6e0623d6e7612f48e9cd6cd17e

ARG YQ_VERSION
ARG KUBECTL_VERSION=v1.33.13
ARG HELM_VERSION=v3.19.0

LABEL org.opencontainers.image.source="https://github.com/Aminot1/dind-make"
LABEL org.opencontainers.image.description="docker + make + git + helm + kubectl, for GitLab CI"

# ca-certificates is listed explicitly even though the base pulls it in
# transitively today. It is a hard requirement, not a nicety: the CA-trust
# bootstrap these pipelines run refuses to work without bash, and returns 1 --
# which FAILS the job rather than warning -- when `update-ca-certificates` is
# missing. A future base image dropping either would break every job that
# installs a private CA, so both are named here where that is visible.
#
# No `apk update`: redundant with --no-cache, and it leaves the index in the layer.
#
# Package VERSIONS are deliberately not pinned. Alpine repos do not retain old
# package versions, so `apk add pkg=1.2.3` breaks on rebuild once the repo moves
# on. Pinning the base image fixes the repo branch (3.24); packages still float
# within it. That is the tradeoff -- see README.
RUN apk add --no-cache \
      bash \
      ca-certificates \
      curl \
      git \
      make \
      openssl

# kubectl from dl.k8s.io, NOT storage.googleapis.com/kubernetes-release.
#
# That legacy bucket is frozen: its stable.txt still returns v1.31.0 while the
# real stable is far ahead. The old Dockerfile read it, which is the only reason
# kubectl never drifted -- the build was reproducible by accident, and would
# have broken outright when the bucket is decommissioned.
#
# v1.33.13 matches the target cluster's API server exactly. The previous
# v1.31.0 was two minors behind it, outside Kubernetes' supported +/-1 skew
# window.
#
# The checksum is verified before install so a truncated or substituted download
# fails the build here, rather than surfacing as a strange kubectl error inside
# a consumer's deploy job.
RUN set -eux; \
    cd /tmp; \
    curl -fsSLO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"; \
    curl -fsSLO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl.sha256"; \
    echo "$(cat kubectl.sha256)  kubectl" | sha256sum -c -; \
    chmod +x kubectl; \
    mv kubectl /usr/local/bin/kubectl; \
    rm -f kubectl.sha256

# The installer is fetched from the ${HELM_VERSION} tag, not master, and told
# which version to install. Both mattered: the old line took get-helm-3 from a
# moving branch AND let it resolve "latest", so a rebuild would have moved helm
# 3.19.0 -> 3.22.0 without any change to this file.
RUN set -eux; \
    cd /tmp; \
    curl -fsSL -o get_helm.sh \
      "https://raw.githubusercontent.com/helm/helm/${HELM_VERSION}/scripts/get-helm-3"; \
    chmod +x get_helm.sh; \
    ./get_helm.sh --version "${HELM_VERSION}"; \
    rm -f get_helm.sh

# Fail the build, not a consumer pipeline, if a download silently returned the
# wrong thing. The CI smoke test repeats these on the built image; keeping them
# here means `docker build` alone is enough to catch it locally.
COPY --from=yq /usr/bin/yq /usr/local/bin/yq

RUN set -eux; \
    kubectl version --client | grep -q "${KUBECTL_VERSION}"; \
    helm version --short | grep -q "${HELM_VERSION}"; \
    yq --version | grep -q "${YQ_VERSION}"; \
    command -v bash make git docker update-ca-certificates >/dev/null
