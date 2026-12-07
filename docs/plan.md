# Wasify OS: plan for v1

Written 2026-12-07, simplified the same day. Status: planning, nothing built. Answers to the open
questions at the end change this plan; record each answer there with its date.

## Purpose

Learn how to build an operating system as images, run CI/CD for it, and add or remove features
on demand. v1 is deliberately small. Bigger goals (GPUs, local AI, real hardware) wait in
"Later" until new hardware arrives.

## v1 scope

| | Desktop | Server |
|---|---|---|
| Runs on | a VM on the Intel MacBook (32 GB) | a VM on the same MacBook |
| Job | a branded KDE desktop that opens Wasify AI | runs the Wasify AI web app |
| AI | none locally; uses the server | cloud models only (LiteLLM to the vendors; media on Runware, WaveSpeed, fal.ai) |
| GPU | none (the VM's virtual display) | none |
| Base | Aurora (Universal Blue, KDE Plasma) | uCore minimal (Universal Blue, on Fedora CoreOS) |
| Installed by | a qcow2 disk image from image-builder | Fedora CoreOS + an Ignition file that rebases it to our image |
| Image | `ghcr.io/wasif-danesh/wasify-os` | `ghcr.io/wasif-danesh/wasify-os-server` |

Two images, one variant each, x86_64 only. Both VMs can run at the same time (about 16 GB
between them). Repo: https://github.com/wasif-danesh/wasify-os (public).

## Decisions

| # | Decision | Why |
|---|---|---|
| D1 | **Fedora, not Debian** | bootc (image-based updates and rollback) is native on Fedora; Debian packages none of the bootc stack. |
| D2 | **bootc images built from Containerfiles** | Builds are ordinary container builds, pushed to a registry; machines pull updates with `bootc upgrade` and go back with `bootc rollback`. |
| D3 | **One repo for both images** | They share branding, build scripts, features, CI and the signing key. Per-image tags let each release on its own. Decided 2026-12-07. |
| D4 | **Desktop on Aurora (KDE Plasma)** | Chosen 2026-12-04. Aurora brings Flathub, codecs and a finished KDE setup. |
| D5 | **Server on uCore minimal** | Owner 2026-12-07: uCore preferred, Fedora bootc acceptable. uCore runs in an x86_64 VM, and its `stable-nvidia` tags make a later GPU server a tag change. It installs the CoreOS way: Fedora CoreOS boots with an Ignition file (written in Butane) that rebases it to our image, which is itself something to learn. `-minimal` so our features add what the server needs. Fallback if the install path fails in the VM: `quay.io/fedora/fedora-bootc` with a qcow2 from image-builder, like the desktop. |
| D6 | **Plain Containerfile + scripts, not BlueBuild YAML** | Better for learning what each step does. |
| D7 | **Features are folders, switched on by a list per image** | The project's goal is adding and removing features. One feature = one folder; one line in an image's list turns it on. See "Features". |
| D8 | **Wasify AI runs as containers under Podman Quadlets** | Same images as the `wasify-ai` repo's `compose.yaml`. The app updates through `podman auto-update`, without an OS rebuild. |
| D9 | **Desktop apps are Flatpaks** | Through Flatpak's own preinstall lists (`/usr/share/flatpak/preinstall.d/`), not a script of our own. |
| D10 | **Desktop disk image with image-builder; server through Ignition** | bootc-image-builder was merged into image-builder (its repo is archived). v1 makes a qcow2 for the desktop VM; the server installs the CoreOS way (D5). ISOs come later. |
| D11 | **`os-release` keeps `ID=fedora`** | Tools, image-builder among them, read `ID` to recognise the system. We change `NAME`, `PRETTY_NAME`, `VARIANT_ID`, the URLs and `LOGO` only. |

## Features

A feature is a folder under `features/`:

```
features/<name>/
  README.md     one paragraph: what it adds, which images use it
  build.sh      optional; runs at image build (installs packages, enables units)
  files/        optional; copied into the image root (usr/lib, usr/share, etc/)
```

Each image lists its features, one per line, in `images/<image>.features`.
`build/apply-features.sh <image>` copies each listed feature's `files/` and runs its `build.sh`,
in list order. To add a feature, make the folder and add a line; to remove one, delete the line
(the folder can stay). Nothing outside `features/` may depend on a feature being present.

### v1 features

| Feature | Desktop | Server | What it does |
|---|---|---|---|
| `branding` | yes | yes | `os-release` names, wallpapers, look-and-feel, boot splash, login screen (desktop); `os-release` and login message (server) |
| `vm-guest` | yes | yes | Guest tools for the hypervisor (QEMU guest agent, SPICE agent for clipboard and screen size) |
| `flatpaks` | yes | | A Flatpak preinstall list, and the removal of Aurora apps we do not want |
| `wasify-web-link` | yes | | A menu entry and desktop shortcut that open the server's Wasify AI in the browser |
| `wasify-ai` | | yes | The Wasify AI stack as Quadlets (see "Server image") |
| `ssh` | | yes | sshd hardening (password login off); the key comes from the Ignition file |

Good first exercises after v1: `cockpit` (web admin on the server), `tailscale`, `ollama-cpu`.

## Desktop image

- `Containerfile.desktop`: `FROM` Aurora (the non-NVIDIA, non-DX stable image; exact name and
  digest checked when the work starts), then `build/apply-features.sh desktop`.
- Aurora is on Fedora 44 as of its 2026-11-03 release. We follow whatever Fedora Aurora is on.
- Apps: what Aurora ships (Firefox and the KDE apps), plus the Flatpaks in the `flatpaks`
  feature (Q6).
- Wasify AI is reached in the browser at the server's address. The Wasify AI desktop app comes
  later, once there is a Linux build.

## Server image

- `Containerfile.server`: `FROM ghcr.io/ublue-os/ucore-minimal:stable` (name and digest checked
  when the work starts), then `build/apply-features.sh server`. Headless. uCore follows Fedora
  CoreOS stable, so its Fedora version can differ from the desktop's; that is fine.
- Checked in phase 1: which update service uCore turns on (it replaces CoreOS's Zincati), and
  that `dnf5` works in its container builds.
- **Install (phase 2):** `disk/server.bu` is a Butane file holding the admin user, the SSH
  public key and two first-boot units, following uCore's own auto-rebase template: rebase to
  `ostree-unverified-registry:ghcr.io/wasif-danesh/wasify-os-server:latest`, reboot (and, from
  phase 4, rebase again to the signed reference). `just ignition` compiles it to `server.ign`
  with the Butane container (the `.ign` file is not committed). In UTM: boot the Fedora CoreOS
  live ISO, then `sudo coreos-installer install /dev/vda --ignition-url <url of server.ign>`,
  with the file served from the Mac over the VM network. This works in any hypervisor; passing
  Ignition through QEMU's `fw_cfg` is the shortcut to try later.
- The `wasify-ai` feature ships Quadlet files in `/usr/share/containers/systemd/` (system
  services, run as root by Podman). They mirror `wasify-ai/compose.yaml`:

| Unit | Image | Notes |
|---|---|---|
| `wasify.network` | | One Podman network, so containers reach each other by name (`postgres`, `api`, ...), as in compose |
| `postgres.container` | `pgvector/pgvector:pg16` | Named volume |
| `redis.container` | `redis:7` | |
| `seaweedfs.container` + `seaweedfs-init` | `chrislusf/seaweedfs` | Object storage; the init unit (one-shot) creates the bucket |
| `litellm.container` | `ghcr.io/berriai/litellm` | Vendor keys from the env file |
| `embedder-model` + `embedder.container` | `ghcr.io/ggml-org/llama.cpp:server-*` | The one local model: bge-m3 on the CPU for search (635 MB, fetched once into a volume, checksum checked) |
| `migrate` | `wasify-ai/api` | One-shot: `alembic upgrade head` before the API starts |
| `api.container` | `ghcr.io/wasif-danesh/wasify-ai/api` | Port 8000 |
| `media-worker.container` | `.../media-worker` | `COMFYUI_MODE=cloud` |
| `notebooks-worker.container` | `.../wasifyai-notebooks` | |
| `web.container` | `.../web` | Port 3000, the one port opened to the network |

- **Settings and secrets:** never in the image. The admin writes `/etc/wasify/wasify.env`
  (mode 600) after install, from `wasify-ai/.env.example`; the units read it with
  `EnvironmentFile=`. The services wait for the file to exist and stay stopped without it.
- **Updates:** Wasify AI images use `AutoUpdate=registry` on `:latest`. Note that `wasify-ai`'s
  CI pushes images only on a release tag or a manual run.
- **Pulling private images:** the OS images are public (the repo is). If the `wasify-ai`
  packages on GHCR are private, the admin puts a read-only token where Podman finds it across
  reboots (root's default auth file is under `/run` and is lost; the exact setup is settled in
  phase 2) (Q4).
- **Sizing:** 4 CPU, 8 GB RAM, 40 GB disk for the VM (the notebooks worker and its document
  models are the largest part). The desktop VM: 4 CPU, 8 GB RAM, 50 GB disk.

## Rules for the image

- `/usr` is read-only at runtime: defaults go in `/usr/lib` and `/usr/share`. `/etc` holds only
  what an admin may edit. Nothing is written into `/var` at build time; state is created by
  `systemd-tmpfiles` or by the services.
- Every build script starts with `set -euo pipefail`, is safe to run twice, uses `dnf5 -y`, and
  cleans package caches at the end.
- `bootc container lint` runs at the end of every Containerfile.

## Build, sign, release

- **CI (GitHub Actions):** on every push to `main`, build both images, run
  `bootc container lint`, push to GHCR with tags `:latest`, `:<git sha>` and `:<YYYYMMDD>`. A
  daily run rebuilds on the latest Aurora and Fedora bases. Pull requests build but do not push.
  The desktop job frees runner disk space first (Aurora is several GB).
- **Updates on the VMs:** `bootc upgrade` pulls `:latest`; `bootc rollback` goes back one;
  `bootc switch ghcr.io/...:<YYYYMMDD>` pins an older build.
- **Signing (phase 4):** cosign signs each pushed image in CI. The image ships the public key,
  `/etc/containers/policy.json` and a `registries.d` file, so `bootc upgrade` checks signatures.
  A machine moves to signed updates in two steps: first an unverified switch to our image (its
  old policy does not know our key yet), then a switch to the signed reference.
- **Disk images:** `just disk desktop` runs image-builder on the Intel Mac (Podman machine in
  rootful mode) and writes a qcow2 with a user and an SSH key from `disk/desktop.toml`.
  `just ignition` makes the server's Ignition file from `disk/server.bu`.
- **Build hosts:** CI does the real builds. The Intel Mac builds x86_64 natively in its Podman
  machine; the Apple Silicon Mac would emulate x86_64 and is slow.

## Phases

| Phase | Work | Done when |
|---|---|---|
| 0. Setup | Repo on GitHub (created 2026-12-07), Intel Mac with UTM (Q1) and Podman machine | `just build server` works on the Intel Mac |
| 1. Server image | `Containerfile.server`, features `branding`, `ssh`, `vm-guest`, `wasify-ai`; CI build and push | CI pushes `wasify-os-server`; image passes lint |
| 2. Server VM | `disk/server.bu`, `just ignition`, Fedora CoreOS install in UTM that rebases to our image, `/etc/wasify/wasify.env` | Wasify AI opens at `http://<vm>:3000` from the Mac and answers a chat on a cloud model; a change pushed to `main` arrives through `bootc upgrade`; `bootc rollback` works |
| 3. Desktop image and VM | `Containerfile.desktop`, features `branding`, `vm-guest`, `flatpaks`, `wasify-web-link` | Desktop VM boots with Wasify branding, the Flatpaks install, the shortcut opens the server's Wasify AI |
| 4. Signing and checks | cosign in CI, policy in the images, smoke-test script run in CI | `bootc upgrade` refuses an unsigned image; CI fails on a broken image |
| 5. Feature exercises | Add `cockpit`, remove it again; add `tailscale` | Each lands through CI and `bootc upgrade` with no other file changed |

## Later (not v1)

Kept from the first plan of 2026-12-07; each becomes a feature or a variant when its hardware or
need arrives:

- NVIDIA variants (Aurora nvidia-open; uCore minimal `stable-nvidia` for the server) and AMD/Intel GPU
  support, with GPU detection at boot.
- Local AI on the desktop or server: Ollama and ComfyUI as Quadlets, models fetched at first
  boot by VRAM tier.
- `:testing` and `:stable` channels with promotion; Renovate pinning base images by digest.
- Installer ISOs, real hardware, Secure Boot key enrollment.
- Joining the home-lab k3s cluster.
- More desktop apps: an IDE, Blender, the AI terminal, AI browser, AI agent, the Wasify AI
  desktop app.

## Open questions

Answer inline with the date.

| # | Question | Default if unanswered | Affects |
|---|---|---|---|
| Q1 | Hypervisor on the Intel Mac: UTM (QEMU, opens qcow2 directly), VMware Fusion or VirtualBox? | UTM | Disk images, `vm-guest` |
| Q2 | ~~Does the server VM also run on the Intel Mac? How much RAM?~~ | **Answered 2026-12-07:** both VMs on the Intel Mac, which has 32 GB | Phases 2 and 3 |
| Q3 | ~~Name and art?~~ | **Answered 2026-12-07:** "Wasify OS"; a "Wasify OS" wordmark and lockup (the W tile + the name, Inter) on the boot and login screens and in About, the Wasify AI "W" as the small icon (SVG), and wallpapers, login and boot backgrounds made with GPT Image 2.6 in the Wasify AI app, in `branding/` (see its README) | `branding` |
| Q4 | Are the `wasify-ai` images on GHCR public or private? (**Answered in part 2026-12-07:** the `wasify-os` repo is public, so its images are too.) | A pull token for private `wasify-ai` images | Server |
| Q5 | ~~Server base: uCore or Fedora bootc?~~ | **Answered 2026-12-07:** uCore preferred, Fedora bootc as the fallback (D5) | Server image |
| Q6 | Desktop Flatpaks for v1: LibreOffice and VLC enough? | LibreOffice, VLC | `flatpaks` |

## Sources

- bootc-image-builder deprecation and merge into image-builder:
  https://osbuild.org/docs/bootc/deprecation-notice/
- Aurora release streams and image names: https://docs.getaurora.dev/guides/release-streams/
  and https://github.com/ublue-os/aurora/releases
- Flatpak preinstall: https://man7.org/linux/man-pages/man1/flatpak-preinstall.1.html
- uCore images, tags and the auto-rebase Butane template: https://github.com/ublue-os/ucore
- Fedora CoreOS on QEMU (Ignition through `fw_cfg`):
  https://docs.fedoraproject.org/en-US/fedora-coreos/provisioning-qemu/
- The Wasify AI stack the server mirrors: `~/Projects/wasify-ai/compose.yaml` and
  `docs/environments.md` in that repo.
