# wasify-os: instructions for Claude Code

wasify-os builds **Wasify OS**, a custom, image-based Linux. Its purpose is learning: building an
OS as images, CI/CD for it, and adding or removing features on demand. v1 is kept small.

One repo builds two Fedora **bootc** images, x86_64 only:

- **desktop** (`wasify-os`): Aurora (KDE Plasma) base, runs in a VM on the Intel MacBook, opens
  the server's Wasify AI in the browser. No local AI, no GPU.
- **server** (`wasify-os-server`): uCore minimal base (Fedora CoreOS), headless, runs the Wasify
  AI web stack as Podman Quadlets with cloud models only. No GPU. Installed by Fedora CoreOS +
  Ignition, which rebases to our image. Fallback base: Fedora bootc.

Repo: https://github.com/wasif-danesh/wasify-os (public). Images on GHCR are public too.

**Status (2026-12-07):** planning. Nothing is built yet. The plan, phases and open questions are
in `docs/plan.md`. Update this file whenever commands, layout or conventions change.

## Read before you work

| When you are... | Read |
|---|---|
| Doing anything non-trivial | `docs/plan.md` (scope, decisions, features, phases) |
| Adding, changing or removing a feature | `docs/plan.md` "Features" |
| Touching the server's Wasify AI units | `docs/plan.md` "Server image", and `compose.yaml` in `~/Projects/wasify-ai` |
| Touching CI, tags, signing or disk images | `docs/plan.md` "Build, sign, release" |
| Tempted to add GPUs, local models, ISOs or channels | `docs/plan.md` "Later": not in v1; ask first |
| Answering an open question | `docs/plan.md` "Open questions"; record the answer there with its date |

Decisions are in `docs/plan.md` under "Decisions". Do not reverse one without asking. When an
answer changes a decision, update the plan first, then the code.

## Non-negotiable rules

1. **Keep v1 small.** No GPU variants, local models, ISOs or release channels until the plan
   moves them out of "Later".
2. **Everything optional is a feature.** A folder `features/<name>/` (`README.md`, optional
   `build.sh`, optional `files/`), switched on by one line in `images/<image>.features`. Nothing
   outside `features/` may depend on a feature being present. Removing a feature means deleting
   its line, nothing else.
3. **The image holds only the system.** No app data, models or secrets in the image. Settings
   and secrets live in `/etc/wasify/wasify.env`, written by the admin after install.
4. **Wasify AI runs as containers** under Podman Quadlets in `/usr/share/containers/systemd/`,
   using the images the `wasify-ai` repo publishes. It updates through `podman auto-update`,
   never by rebuilding the OS.
5. **Desktop apps are Flatpaks**, through `/usr/share/flatpak/preinstall.d/`. An RPM needs a
   written reason in `docs/plan.md`.
6. **Respect bootc's filesystem model.** `/usr` is read-only at runtime: defaults go in
   `/usr/lib` and `/usr/share`. `/etc` holds only what an admin may edit. Never write into
   `/var` at build time; create state with `systemd-tmpfiles` (`usr/lib/tmpfiles.d/`).
7. **Never edit upstream** (Aurora, Fedora). Override in our own layer.
8. **`os-release` keeps `ID=fedora`.** Change `NAME`, `PRETTY_NAME`, `VARIANT_ID`, URLs and
   `LOGO` only. No Aurora or Universal Blue names or logos left where a user sees them; upstream
   credit goes in `README.md`.
9. **Every build script** starts with `set -euo pipefail`, is safe to run twice, uses
   `dnf5 -y`, and cleans package caches at the end. Every Containerfile ends with
   `bootc container lint`.
10. **Engine-neutral scripts** on the build host: `${CONTAINER_ENGINE:-podman}`, never a
    hard-coded `docker`.

## Layout (planned)

```
Containerfile.desktop       FROM Aurora, runs build/apply-features.sh desktop
Containerfile.server        FROM ucore-minimal, runs build/apply-features.sh server
build/apply-features.sh     copies each listed feature's files/ and runs its build.sh
images/                     desktop.features, server.features (one feature name per line)
features/<name>/            README.md, build.sh (optional), files/ (optional)
branding/                   logo SVGs, wallpapers, login and boot backgrounds; README says where each came from
disk/                       desktop.toml (image-builder: user, SSH key), server.bu (Butane:
                            user, SSH key, auto-rebase to our image)
.github/workflows/          build, lint, push to GHCR; sign (phase 4)
Justfile                    local commands
docs/plan.md                the plan
README.md                   overview for visitors; keep its features, layout and commands in step
LICENSE                     MIT
```

## Commands (planned; fill in as they are built)

```
just build server           # build an image locally
just build desktop
just disk desktop           # qcow2 via image-builder, for UTM
just ignition               # disk/server.bu -> server.ign (not committed)
```

Local builds run on the Intel MacBook (x86_64, Podman machine; rootful for `just disk`). The
Apple Silicon Mac would emulate x86_64 and is slow. CI does the real builds.
