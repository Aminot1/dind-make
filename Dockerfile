# Base image for the ci-templates GitLab CI library.
#
# EVERYTHING HERE IS PINNED ON PURPOSE. This image is published as
# aminmukh/dind-make-git:deploy, which is the default `image:` for both CI
# strategies (strategies/{auto-ci,manifests-cd}/main.yml) and is pulled by all
# 17 consumer pipelines on essentially every job. There is no staging tag, so
# merging to the `deploy` branch IS the release -- an unpinned input means a
# README typo can reship a different toolchain to every consumer at once.
#
# To bump a version: edit the ARG, open a PR, let the smoke test run. See README.

# Pinned by tag AND digest. The tag is for humans; the digest is what actually
# binds. 28.4.0 is the version the live image has shipped since 2025-09-29 --
# this pin reproduces it rather than changing it. (The old `docker:28` floated:
# a rebuild would have silently moved to whatever 28.x was current.)
FROM docker:28.4.0@sha256:2ceb471176ad51e37145d43ce7cbf0fa5d644a2b185bd537f0ef695fb3a37497

ARG KUBECTL_VERSION=v1.33.13
ARG HELM_VERSION=v3.19.0

LABEL org.opencontainers.image.source="https://github.com/Aminot1/dind-make"
LABEL org.opencontainers.image.description="docker + make + git + helm + kubectl, for GitLab CI"

# ca-certificates is listed explicitly even though the base pulls it in
# transitively today. It is a hard requirement, not a nicety: the corporate CA
# script ($PRIVATE_CERT_BASH) refuses to run without bash, and returns 1 -- which
# FAILS the job -- if `update-ca-certificates` is missing. A future base image
# dropping either would break every .trust-ca job simultaneously, so both are
# named here where that is visible.
#
# No `apk update`: redundant with --no-cache, and it leaves the index in the layer.
#
# Package VERSIONS are deliberately not pinned. Alpine repos do not retain old
# package versions, so `apk add pkg=1.2.3` breaks on rebuild once the repo moves
# on. Pinning the base image fixes the repo branch (3.22); packages still float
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
# v1.33.13 matches the cluster's API server (1.33) exactly. The previous v1.31.0
# was two minors behind, outside Kubernetes' supported +/-1 skew window.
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
RUN set -eux; \
    kubectl version --client | grep -q "${KUBECTL_VERSION}"; \
    helm version --short | grep -q "${HELM_VERSION}"; \
    command -v bash make git docker update-ca-certificates >/dev/null
