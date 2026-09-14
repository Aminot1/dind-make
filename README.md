# dind-make

Docker-in-Docker image with the toolchain the [ci-templates](../ci-templates) GitLab CI
library needs: GNU Make, git, helm, kubectl, bash and openssl on top of the official
`docker` image.

Published to Docker Hub as `aminmukh/dind-make-git`.

## Merging to `deploy` is a release

The `deploy` branch publishes `aminmukh/dind-make-git:deploy`, which is the default `image:`
for both ci-templates strategies (`strategies/auto-ci/main.yml`,
`strategies/manifests-cd/main.yml`). All 17 consumer pipelines pull that tag on essentially
every job, and there is no staging tag — so whatever lands on `deploy` is live everywhere
within one pull.

That is why the Dockerfile pins everything, and why CI will not push a tag that has not
passed the smoke test.

## What's in it

| Tool | Version | Pinned by |
|---|---|---|
| docker | 28.4.0 | `FROM` tag **and** digest |
| kubectl | v1.33.13 | `ARG KUBECTL_VERSION` |
| helm | v3.19.0 | `ARG HELM_VERSION` |
| alpine | 3.22.x | inherited from the `docker` base |
| git, make, curl, openssl, bash, ca-certificates | whatever the pinned Alpine branch has | not pinned — see below |

**Alpine package versions are deliberately unpinned.** Alpine repositories do not retain old
package versions, so `apk add pkg=1.2.3` starts failing as soon as the repo moves on. Pinning
the base image fixes the Alpine branch (3.22); packages still float within it. If you need a
specific one frozen, pin the base image to an older digest rather than pinning the package.

**`bash` and `ca-certificates` are load-bearing.** Apple's corporate CA script
(`$PRIVATE_CERT_BASH` in the consuming pipelines) refuses to run without bash, and returns 1
— which *fails the job* rather than warning — if `update-ca-certificates` is missing. They are
named explicitly in the Dockerfile for that reason, not for convenience.

## Bumping a version

1. Edit the relevant `ARG` in the `Dockerfile` (or the `FROM` tag *and* digest for docker).
2. Open a PR. CI builds and smoke-tests it without publishing anything.
3. Merge to `deploy`. That publishes `:deploy` and an immutable `:<commit-sha>` tag.

The smoke test reads the expected versions out of the `ARG` defaults, so there is no second
place to update.

### kubectl and cluster skew

kubectl must stay within ±1 minor of the cluster's API server, which is currently **1.33**.
Check before bumping:

```sh
kubectl version -o json | jq .serverVersion
```

Do **not** reintroduce `storage.googleapis.com/kubernetes-release/release/stable.txt`. That
legacy bucket is frozen at v1.31.0 — reading it is how this image ended up two minors out of
skew while appearing to track "stable". Use `https://dl.k8s.io/release/stable-1.33.txt` or an
explicit version.

## Building locally

```sh
docker build -t dind-make:candidate .
```

The build asserts the installed kubectl and helm match the `ARG`s and that every required
binary resolves, so a bad pin fails here rather than in someone's pipeline.

## Branches

`deploy` is the only branch that publishes. `master` and `main` carry an older, much smaller
variant of this image (docker + make + git only) and are not consumed by ci-templates.
