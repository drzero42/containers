# containers

Container images I build and publish for my own use. Each image lives in its own directory and is published to GitHub Container Registry.

## Layout

- `images/<name>/` — one directory per image, containing either a `Dockerfile` or a `default.nix` (never both) plus any context files. The directory name is the image name.
- `flake.nix` / `flake.lock` — Nix builds (see below), pinned to a NixOS release branch. Exposes `packages.x86_64-linux.<name>` for each image with a `default.nix`, plus `skopeo`. devenv keeps its own nixpkgs and is only the dev shell.
- `.github/workflows/build.yml` — CI that discovers images, builds them on every push/PR, and pushes to `ghcr.io/<owner>/<name>` on `main`. One matrix leg per builder: `docker` for a `Dockerfile`, `nix` for a `default.nix`.

## Building locally

Docker, buildx, and git come from the host — not from devenv. The devenv scaffold exists so per-image build tooling (e.g. `uv`, `node`) can be added to `devenv.nix` when an image needs it.

```sh
docker buildx build -t <name>:dev images/<name>
```

Nix-built images (`dockerTools.streamLayeredImage`, so the result is a script that streams the tarball):

```sh
nix build .#<name> && ./result | docker load
```

## Publishing

CI handles publishing — on push to `main`, each image is tagged `YYYY-MM-DD-N` (N starts at 1 and increments per same-day rebuild) and `latest`, then pushed to `ghcr.io/<owner>/<name>`. PRs build but do not push. Consumers should pin by tag and digest.

Nix-built images are pushed with `skopeo` from the flake (`nix run .#skopeo`), not the runner's copy. The push is skipped when the image config digest equals the current `latest`, so a lock bump that doesn't change the closure creates no tag.

## Nix images

`unifi-backup` is built with Nix (`images/unifi-backup/default.nix`, issue #21); the others still use a `Dockerfile`. Nix images hold only the closure: no distro base, no package manager, no writable `/tmp` (the runtime mounts one: `emptyDir` in the cluster, `--tmpfs /tmp:mode=1777` locally). Tool versions come from nixpkgs, with no per-tool pins. Older `nix-YYYY-MM-DD-N` / `nix-latest` tags in GHCR are from the pilot and no longer move.

Updates: Renovate's `nix` manager opens a weekly `lockFileMaintenance` PR for `flake.lock` that auto-merges once the `build-ok` check is green; the NixOS release-branch bump in `flake.nix` is detected by Renovate but its PR fails to open, so `.github/workflows/nixos-release-check.yml` checks weekly and opens an issue when a newer `nixos-YY.MM` branch exists. Do that bump by hand in a PR; it never auto-merges.

## Adding a new image

1. Create `images/<name>/Dockerfile` (plus any context files), or `images/<name>/default.nix` plus a `packages.x86_64-linux.<name>` entry in `flake.nix`.
2. Push. CI picks it up automatically from the `images/*` directory glob — no workflow edits needed.

## Conventions

- Secrets: every secret input on a k8s-bound image accepts both `FOO` env var and `FOO_FILE` (path to mounted Secret volume); both set is an error. Files are preferred for security — env vars are the fallback for local runs.
- Pinned downloads: a release pinned by `ARG <X>_VERSION` + `ARG <X>_SHA256` gets a `# checksum-sync: sha256Arg=<X>_SHA256 url=<download-url with ${VERSION} refs>` annotation right after the SHA arg. Renovate bumps only the version (it can't track these hashes — `cli-v` tags vs bare-version asset names defeat its digest support). `scripts/sync-checksums.sh` recomputes the hash from the pinned version; CI runs it before each build (so a bump builds green) and the `persist-checksums` job commits the corrected hash onto the PR branch. That commit is authored by `github-actions[bot]`, whose email is in `renovate.json`'s `gitIgnoredAuthors` so Renovate doesn't treat the branch as foreign-edited and stop managing it (its `keepUpdatedLabel` does NOT cover bot edits — `gitIgnoredAuthors` is the right knob). Tradeoff: the build-time `sha256sum -c` still guards against corrupted downloads, but auto-sync adopts whatever bytes upstream serves at bump time rather than detecting upstream re-publishing a version.

## Intentionally not here

- No task runner (no `Taskfile.yml`, no `Makefile`) — `docker buildx build` is short enough.
- No Dockerfile linter or image scanner in CI yet. Add when an image actually warrants it.
- No multi-arch builds yet (linux/amd64 only). Extend `build.yml` with `platforms:` when needed.
