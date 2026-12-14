# Wasify OS: plan for v1

Written 2026-12-07; simplified, then reshaped the same day around the Proxmox home lab. Status:
planning, nothing built. Answers to the open questions at the end change this plan; record each
answer there with its date.

## Purpose

Learn how to build an operating system as images, run CI/CD for it, provision it as code, and add
or remove features on demand. v1 is deliberately small. GPUs and local models wait in "Later".

## Where it runs

| Place | What runs there |
|---|---|
| **Home lab: 6 PCs with Proxmox VE** | One Proxmox cluster (the hypervisor; Wasify OS does not replace it). On each PC, one VM running **Wasify OS server**. The 6 VMs form one **k3s** cluster. A test environment: the PCs have between 12 GB and 64 GB RAM each. |
| **The k3s cluster** | **Wasify AI web**, deployed by Argo CD with the Helm chart from the `wasify-ai` repo (its "Staging (home lab)" environment). Cloud models only, no GPU. |
| **Intel MacBook (32 GB)** | **Wasify OS desktop** in UTM or VirtualBox, to test that the **Wasify AI desktop app** runs on Linux. |
| **Apple Silicon MacBook** | Where the code is written. Can build the server image natively for arm64 checks. |
| **GitHub** | The repo (https://github.com/wasif-danesh/wasify-os, public), CI, and the images on GHCR. |

Access: on the LAN inside the home; through Tailscale from outside.

## v1 scope

| | Server | Desktop |
|---|---|---|
| Job | A Kubernetes (k3s) node; holds no app | Runs the Wasify AI desktop app |
| Base | Fedora bootc (`quay.io/fedora/fedora-bootc`) | Aurora (Universal Blue, KDE Plasma) |
| Runs as | 6 Proxmox VMs, made by OpenTofu | A VM on the Intel Mac (UTM or VirtualBox) |
| Set up by | A qcow2 template + cloud-init per VM | A qcow2 (UTM) or VMDK (VirtualBox) from image-builder |
| AI | None in the OS; the app on the cluster uses cloud models | The desktop app, with cloud models |
| GPU | None | None |
| Image | `ghcr.io/wasif-danesh/wasify-os-server` | `ghcr.io/wasif-danesh/wasify-os` |

Two images, one variant each, x86_64 (the server also builds for arm64 for local checks).

## Decisions

| # | Decision | Why |
|---|---|---|
| D1 | **Fedora, not Debian** | bootc (image-based updates and rollback) is native on Fedora; Debian packages none of the bootc stack. |
| D2 | **bootc images built from Containerfiles** | Builds are ordinary container builds, pushed to a registry; machines pull updates with `bootc upgrade` and go back with `bootc rollback`. |
| D3 | **One repo for both images** | They share branding, build scripts, features, CI and the signing key. Decided 2026-12-07. |
| D4 | **Desktop on Aurora (KDE Plasma)** | Chosen 2026-12-04. Flathub, codecs and a finished KDE setup. |
| D5 | **Server on Fedora bootc with cloud-init** | Owner 2026-12-07: "do what works". Proxmox sets VMs up with cloud-init (name, SSH key, network, first-boot data); uCore and Fedora CoreOS use Ignition, which Proxmox does not support except by hand-editing each VM's QEMU arguments on the host. Fedora bootc with cloud-init fits a Proxmox template cloned six times. uCore stays an option for a later GPU node. |
| D6 | **Plain Containerfile + scripts, not BlueBuild YAML** | Better for learning what each step does. |
| D7 | **Features are folders, switched on by a list per image** | One feature = one folder; one line in an image's list turns it on. See "Features". |
| D8 | **The server OS holds no app** | Owner 2026-12-07: the server is a k3s node. Wasify AI web is deployed onto the cluster by Argo CD from the `wasify-ai` repo, and updates there, never by rebuilding the OS. |
| D9 | **k3s: 3 control-plane nodes + 3 workers** | Owner 2026-12-07. The 3 servers run embedded etcd, so the cluster survives one of them going down. The k3s version is pinned in the image, so k3s upgrades arrive as OS updates. |
| D10 | **Proxmox as code: OpenTofu, worked through the Proxmox MCP server** | Owner 2026-12-07. OpenTofu (the `bpg/proxmox` provider) declares the template and the 6 VMs; `tofu apply` makes or remakes them. Claude Code uses the Proxmox MCP server to read the cluster (nodes, storage, networks, VMs), check results and do one-off operations. The code lives in this repo, `infra/proxmox/`. |
| D11 | **Desktop apps are Flatpaks; the Wasify AI desktop app is an RPM** | Flatpaks through Flatpak's preinstall lists. The Wasify AI desktop app is built as `.rpm` (and `.deb`) by the `wasify-ai` repo; it goes into the image as an RPM because there is no Flatpak of it, and it needs to be installed before first login. |
| D12 | **Disk images with image-builder** | bootc-image-builder was merged into image-builder (its repo is archived). qcow2 for Proxmox and UTM, VMDK for VirtualBox. ISOs come later. |
| D13 | **`os-release` keeps `ID=fedora`** | Tools, image-builder among them, read `ID` to recognise the system. We change `NAME`, `PRETTY_NAME`, `VARIANT_ID`, the URLs and `LOGO` only. |
| D14 | **LAN inside, Tailscale outside** | Owner 2026-12-07. No ports forwarded from the internet. |
| D16 | **Building is three layers; Tailscale is not one of them** | Owner 2026-12-11, after two rebuilds tangled in Tailscale (the nodes were the subnet routers, so a rebuild cut this Mac's own route to the lab, and old tailnet machines blocked the names). (1) Infra: `just up` / `just down` / `just rebuild` make and remove the six k3s VMs and everything on them with no Tailscale, nothing to do by hand, and nothing changed on the Mac. (2) Data: `just restore`, optional. (3) Remote access, a separate extra that may or may not be used: one small VM, `wasify-edge` (VM 119, 192.168.1.19, pve02), is the only machine on the tailnet and carries the LAN; it has its own OpenTofu folder (`infra/edge/`) and state, so the cluster's commands never touch it. It is the server image with k3s left off. Supersedes the node part of Q4. One-time setup only: root SSH to the Proxmox hosts, the keys files, one Tailscale auth key when the edge is first made. One router, not two: remote access is down while pve02 is; a second edge can be added later. **Built and proved 2026-12-11:** `just edge` made the edge VM and it joined (the first run's SSH session hung as the route moved: keepalives, and the state is checked afresh); the nodes logged out and their machines were deleted, the edge alone carries the LAN (app, Grafana, Headlamp, Proxmox, kubectl answer through it). `infra/tailscale.sh`, `infra/tailnet.sh`, the OAuth client and the Mac route switching are gone. `just up` on the running cluster changed only the cloud-init files; then `just rebuild --yes`: backup 5d4097d6, 13 destroyed, 13 made, six Ready, `just roll`, `just cluster`, the restore, exit 0, nothing touched on the Mac or the tailnet; a backup check gives 211 tables, every count equal but LiteLLM's heartbeat. Grafana was still starting when `up` ended, so `up` now waits for every Argo CD app. **Follow-ups 2026-12-11:** `just edge update` (bootc upgrade, reboot, back on the tailnet; run for real, 2.5 min, the app answered right after; `just edge status` says when a newer image is out); a real media restore (a 200 kB probe in the bucket, backed up, deleted, `just restore --apply`: back with the same SHA-256, then removed); alert rule `BackupMissing` (PrometheusRule in `infra/cluster/apps/backup.yaml`: no successful backup for 26 h, or none for 26 h on a fresh cluster; tested with a short threshold), routed nowhere for now (owner), seen in Grafana's Alerting page. Seen in passing: `PodNotReady` fires for the chart's completed hook pods (`wasifyai-migrate`, `wasifyai-storage-init`), noise. |
| D15 | **Object storage stays SeaweedFS** | Owner 2026-12-07: SeaweedFS keeps the app's S3 interface, the same as on other clouds. |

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
in list order. To add a feature, make the folder and add a line; to remove one, delete the line.
Nothing outside `features/` may depend on a feature being present.

### v1 features

| Feature | Server | Desktop | What it does |
|---|---|---|---|
| `branding` | yes | yes | `os-release` names; server: login message; desktop: wallpapers, look-and-feel, boot splash, login screen (art in `branding/`) |
| `vm-guest` | yes | yes | QEMU guest agent (Proxmox and UTM use it); SPICE agent and VirtualBox guest tools on the desktop |
| `cloud-init` | yes | | cloud-init, so Proxmox can set each VM's name, user, SSH key, network and k3s role |
| `ssh` | yes | | sshd with keys only |
| `k3s` | yes | | The k3s binary and its SELinux policy, pinned; units for a control-plane node and a worker; the role, token and first server come from cloud-init at first boot |
| `tailscale` | yes | | Tailscale in the image; only the edge VM joins the tailnet (D16), so the LAN and the app are reachable from outside |
| `flatpaks` | | yes | A Flatpak preinstall list, and the removal of Aurora apps we do not want |
| `wasify-ai-desktop` | | yes | The Wasify AI desktop app's `.rpm`, from a `wasify-ai` release |

Good first exercises after v1: `cockpit` (web admin on the nodes), `node-exporter`.

## Server image

- `Containerfile.server`: `FROM quay.io/fedora/fedora-bootc:45` (the major version; digest pins
  with Renovate come later), then `build/apply-features.sh server`, then
  `bootc container lint`. Headless. Built and linted 2026-12-07 (arm64, locally): 14 checks
  passed, no warnings; 2.38 GB.
- **No automatic updates on nodes:** Fedora bootc turns on `bootc-fetch-apply-updates.timer`,
  which upgrades and reboots each machine by itself. The `k3s` feature masks it.
- **k3s on bootc:** the binary goes in `/usr/bin` (the install script would write to
  `/usr/local`, which is not part of the image). The SELinux policy comes from the `k3s-selinux`
  RPM. k3s keeps its state in `/var/lib/rancher` and reads `/etc/rancher/k3s/config.yaml`, which
  cloud-init writes at first boot (role, cluster token, the first server's address, node labels).
  Only the matching unit is enabled: `k3s.service` on control-plane nodes, `k3s-agent.service` on
  workers.
- **Updates:** a new image reaches the nodes with `bootc upgrade` and a reboot, one node at a time:
  drain, upgrade, reboot, uncordon. In v1 a script does this (`just roll`); a controller (kured or
  the system-upgrade-controller) comes later.
- **The cluster token** is a secret: never in the image or the repo. OpenTofu reads it from an
  environment variable or a local, ignored file and passes it to cloud-init.

## Proxmox and OpenTofu (`infra/proxmox/`)

- **Provider:** `bpg/proxmox`, with an API token for a Proxmox user made for OpenTofu (made by the
  owner; never committed).
- **What it declares** (`infra/proxmox/main.tf`, written 2026-12-07):
  - the server qcow2, published by the `disk` workflow as a GitHub release
    (`server-disk-YYYYMMDD-N`) and downloaded by each node into `local` (content `import`); no
    Proxmox template, since there is no shared storage: each VM imports the qcow2 on its node;
  - the `local` storage (adds `import`, `snippets`) and the `hdd` storage, taken over with
    `import` blocks;
  - 6 VMs, one per Proxmox node: 3 k3s servers and 3 agents, sized in `local.vms` from
    `docs/homelab.md` (VMIDs 120 to 125, IPs 192.168.1.20 to .25);
  - cloud-init for each VM (a snippet copied over root SSH): hostname, admin user `wasify` with
    the owner's SSH key, static IP, `/etc/rancher/k3s/config.yaml` (role, token from
    `random_password`, first server), the data disk on wasify-w-2; no Tailscale (D16).
  - `infra/edge/` (own state): the edge VM `wasify-edge`, 119, 192.168.1.19 on pve02, the only machine on
    the tailnet (D16).
- **Remaking:** a new image release does not rebuild VMs (`ignore_changes`); nodes update with
  `bootc upgrade`. The cluster's lifecycle is `just up` / `just down` / `just rebuild` (D16); `just down`
  destroys with `-target` (VMs, cloud-init files, k3s token), and only with the owner's yes.
- **The Proxmox MCP server** is how Claude Code reads the cluster (the inventory in phase 0, the
  VMs' state after an apply) and does one-off work. Changes that should last go into the OpenTofu
  code, not into one-off MCP calls.
- **State:** OpenTofu's state file stays local and ignored in v1 (it holds secrets). A remote
  backend is later.

## Wasify AI on the cluster (work in the `wasify-ai` repo)

The OS repo provides the nodes; deploying the app is `wasify-ai`'s job. What that repo needs:

- **Images on GHCR:** its CI pushes images only on a release tag or a manual run; none are
  published yet (checked 2026-12-07). A release `v0.1.0` (or a manual run) publishes them.
- **The home-lab overlay:** `deploy/helm/wasifyai/values/cloud/homelab.yaml` assumes a
  Debian/Ubuntu k3s host; it needs the host name for the LAN and Tailscale, and a storage choice
  (Q3).
- **Argo CD:** installed once on the cluster; then `deploy/argocd/application-staging.yaml`.
- **Seccomp profiles** (2026-12-11, owner: a DaemonSet, not the image): Wasify AI's CPU engine worker (its ADR-0113)
  runs with a `Localhost` seccomp profile. `infra/cluster/apps/seccomp-profiles.yaml` copies `apps/seccomp/*.json`
  onto every node at `/var/lib/kubelet/seccomp/profiles/`, so the image stays app-free (D8) and `just cluster` puts it
  back after a rebuild. The JSON is a copy of wasify-ai's `deploy/seccomp/wasifyai-engine-worker.json`; copy it again
  when that one changes. Tried on kind 2026-12-11 (the file lands unchanged; a pod with the profile makes user
  namespaces); the SELinux type `spc_t` it needs on the nodes is not yet seen on the cluster.
- **Secrets:** `scripts/k8s-secrets.sh` creates `wasifyai-secrets` (provider keys); never in Git.
- **The desktop app as `.rpm` and `.deb`:** its CI builds only a `.deb` on Linux today; the
  desktop image needs the `.rpm` (owner 2026-12-07: both are part of Wasify AI). Written 2026-12-12 on
  wasify-ai branch `desktop-rpm`: `--bundles deb,rpm`, the `.rpm` installed on Fedora 45 in CI (no library
  missing), and a by-hand workflow `desktop-linux-release` that publishes both as release
  `desktop-linux-YYYYMMDD-N` with `SHA256SUMS`. Merged 2026-12-13 (wasify-ai PR 69; its CI installed the `.rpm`
  on Fedora 45 with every library found); first release `desktop-linux-20261213-1` (`.rpm` 19.6 MB), pinned in
  `features/wasify-ai-desktop/release.conf`.

## Desktop image

- `Containerfile.desktop`: `FROM ghcr.io/ublue-os/aurora:stable` (the non-NVIDIA, non-DX image), then
  `build/apply-features.sh desktop`. Checked 2026-12-12: Aurora stable is on Fedora 45 (release
  45.20261208.1, amd64); we follow whatever Fedora Aurora is on.
- Apps: what Aurora ships, the Flatpaks in the `flatpaks` feature (Firefox, ONLYOFFICE, VLC; Aurora itself
  preinstalls only its Bazaar store and offers the rest through `ujust`), and the Wasify AI desktop app.
- First boot: KDE's own setup (`plasma-setup`, enabled in Aurora) asks for the person's name and password,
  so the disk images carry no user.
- Branding over Aurora (`features/branding/desktop.sh`): Aurora sets `ID=aurora`, so os-release gets
  `ID=fedora` back (rule 9; `ID_LIKE=fedora` stays) and loses Aurora's own fields; our look-and-feel
  `os.wasify.desktop` (Aurora's Breeze Dark variant, our splash logo and wallpaper) is the default for new
  users through Fedora's KDE profile; About, the lock screen, the login screen (Plasma Login Manager:
  `/usr/lib/plasmalogin/plasmalogin.conf.d/50-wasify.conf`), the launcher logo, the terminal greeting and
  Aurora's image-info (now `ghcr.io/wasif-danesh/wasify-os`) are ours; Aurora's community and documentation
  menu entries are hidden. The boot splash is our Plymouth theme `wasify` (the spinner with our lockup and
  navy), so the initramfs is made again in the build with dracut. Built locally 2026-12-12 (amd64,
  emulated): lint passes (14 checks); none of Aurora's names left in os-release, the KDE profile, the menu
  or the greeting. Not yet seen on a screen.
- Runs on the Intel Mac: qcow2 for UTM, VMDK for VirtualBox, with 4 CPU, 8 GB RAM, 50 GB disk.

## Rules for the image

- `/usr` is read-only at runtime: defaults go in `/usr/lib` and `/usr/share`. `/etc` holds only
  what an admin may edit. Nothing is written into `/var` at build time; state is created by
  `systemd-tmpfiles` or by the services.
- Every build script starts with `set -euo pipefail`, is safe to run twice, uses `dnf5 -y`, and
  cleans package caches at the end.
- `bootc container lint` runs at the end of every Containerfile.

## Build, sign, release

- **CI (GitHub Actions):** on every push to `main`, build both images, lint, push to GHCR with
  tags `:latest`, `:<git sha>` and `:<YYYYMMDD>`. A daily run rebuilds on the latest bases. Pull
  requests build but do not push. The desktop job frees runner disk space first (Aurora is
  several GB). A manual workflow makes the disk images: the server qcow2 as a release file; the
  desktop qcow2 and VMDK as workflow artifacts for 7 days (a release file is capped at 2 GB).
- **Updates:** `bootc upgrade` pulls `:latest`; `bootc rollback` goes back one;
  `bootc switch ghcr.io/...:<YYYYMMDD>` pins an older build.
- **Signing (phase 5):** cosign signs each pushed image in CI. The image ships the public key,
  `/etc/containers/policy.json` and a `registries.d` file, so `bootc upgrade` checks signatures.
- **Build hosts:** CI does the real builds. The Apple Silicon Mac builds the server for arm64
  for quick checks; the Intel Mac can build x86_64 natively in a Podman machine.

## Phases

| Phase | Work | Done when |
|---|---|---|
| 0. Proxmox ready | Proxmox MCP server connected to Claude Code; a Proxmox user and API token for OpenTofu (owner); a read-only inventory of the 6 nodes written to `docs/homelab.md` (CPU, RAM, disk, storage, network, existing VMs) | The inventory is written and each node's VM size is agreed |
| 1. Server image | `Containerfile.server`, features `branding`, `vm-guest`, `cloud-init`, `ssh`, `k3s`, `tailscale`; CI build, lint, push (`.github/workflows/build.yml`); the qcow2 (`disk.yml`) | CI pushes `wasify-os-server`; the lint passes; the qcow2 is made. **Done 2026-12-07:** CI run 47775578517 built, linted (14 checks) and pushed `:latest`, `:<sha>`, `:20261207` (public on GHCR); `disk` run 47775972538 made the qcow2 (1.4 GB, kept as an artifact until 2026-12-14). Not yet booted |
| 2. Proxmox VMs and k3s | `infra/proxmox/` OpenTofu: template, 6 VMs, cloud-init; `just roll` | `tofu apply` makes the 6 VMs; `kubectl get nodes` shows 3 control-plane and 3 workers Ready; an image change rolls through all 6 nodes. **VMs and k3s done 2026-12-07:** `tofu apply` made the 6 VMs from release `server-disk-20261207-2`; all 6 nodes Ready on k3s v1.37.3+k3s1 (3 control-plane + etcd, 3 agents), SELinux enforcing, wasify-w-2's 3.3 TB data disk mounted and labelled. Fixed on the way: cloud-init set every hostname to `fedora` (Proxmox gives no local-hostname); the template now sets `fqdn` and k3s `node-name`. `just roll` (`infra/roll.sh`) built and run 2026-12-07: the image of 09:28 rolled through all 6 nodes, control plane first, about 1 minute each (25 to 30 s reboot); each kept its name and data disk and has the old image as `bootc rollback`. **Phase 2 done** |
| 3. Wasify AI on the cluster | In `wasify-ai`: images published, home-lab overlay, Argo CD, secrets | Wasify AI web answers a chat on a cloud model on the LAN and through Tailscale. **Done 2026-12-10.** **Started 2026-12-07:** Argo CD v3.6.4 and the `local-path-hdd` StorageClass on the cluster (`infra/cluster`, `just cluster`); app images on GHCR (public, amd64 + arm64); `wasifyai-secrets` created; the home-lab overlay written in `wasify-ai` (host `wasifyai.192.168.1.20.nip.io`, GitHub sign-in, Postgres and SeaweedFS on `local-path-hdd`). **2026-12-08:** overlay on `main` (wasify-ai PR #54), GitHub OAuth app "Wasify AI (home lab)", Argo CD app `wasifyai-staging` Synced and Healthy; a chat on Claude Sonnet 5.5 answers on the LAN. Rebuild with nothing typed: `just cluster` applies Argo CD, then `wasifyai-secrets` from `~/.config/wasify-os/cluster.env` (0600, outside the repo; lab-only keys are made by openssl the first time, outside keys must be there; values go through pipes only), then the Application (`infra/cluster/wasifyai-app.yaml`, admin email filled in from that file). **Monitoring 2026-12-09:** wasify-ai's stack (ADR-0048: kube-prometheus-stack 92.3.0, loki-stack 2.10.3, tempo 1.24.4, its base values) as Argo CD apps in `infra/cluster/apps`, home-lab values inline: volumes on `local-path-hdd` (Prometheus 50 Gi / 30 d, Loki 50 Gi / 30 d, Tempo 20 Gi, Grafana 5 Gi), Grafana at `grafana.192.168.1.20.nip.io` (admin password generated into `cluster.env`), alerts routed nowhere, the app's traces to Tempo (`tracing.otlpEndpoint` on the Application). Prometheus scrapes the API servers, kubelets, node-exporter on all 6 nodes, and the app's API and media worker; Loki has logs from every namespace. Fixes for Wasify OS: Promtail runs as SELinux `container_logreader_t` with its positions file in an emptyDir; loki-stack's own Loki data source is off (Grafana 13 refuses two defaults). pve-exporter reads all 6 Proxmox nodes, 7 VMs and the storages (dashboard "Proxmox via Prometheus"); Python 3.14 rejects the Proxmox cluster CA (no keyUsage extension), so a sitecustomize.py clears only VERIFY_X509_STRICT, chain and host name still checked (owner's choice 2026-12-09). **Headlamp 2026-12-10:** chart 0.46.0 as an Argo CD app at `headlamp.192.168.1.20.nip.io`, to look at the cluster from a phone; signs in with the token of `headlamp-viewer` (the built-in `view` role: reads pods, logs and events; no Secrets, exec or changes), copied into `cluster.env` as `HEADLAMP_TOKEN` by `infra/secrets.sh`; the chart's default cluster-admin binding for Headlamp itself is off. **Tailscale 2026-12-10:** the six nodes on the tailnet (`just tailscale`), cp-1 and cp-2 carry the LAN; from this Mac over Tailscale (route on `utun4`) the app, its sign-in, Grafana and Headlamp all answer. The owner sent a chat through Tailscale and it answered (2026-12-10). **Phase 3 done.** Media links (2026-12-10): SeaweedFS on `storage.192.168.1.20.nip.io` through the chart's new optional `storage.ingress` (wasify-ai PR #56), tested on the cluster from a branch: a signed link opens, unsigned and listing get 403; merged and live from `main` 2026-12-10. **Backups 2026-12-10 (owner: to another Proxmox node):** a CronJob in `backup` (`infra/cluster/apps/backup.yaml`) at 03:30 UTC dumps Postgres (`pg_dump -Fc`, the server's own image) and copies the media bucket (rclone), and restic 0.20.0 encrypts both into `sftp:wasify-backup@192.168.1.12:/restic` on pve03's root disk (83 GB free; keeps 7 daily, 4 weekly, 6 monthly; `restic check` each run). `infra/backup-target.sh` made the user: SFTP only, chrooted, no shell, key-only; the job pins pve03's host key. `just restore` restores into a scratch database and compares: first run 210 tables, same row counts as live; a test media file matched. Not covered: monitoring history (rebuilt from scratch); a copy away from the house; `--apply` not yet run for real (it replaces live data); RESTIC_PASSWORD lives only in `cluster.env` on this Mac. **Rebuild 2026-12-10:** the storages `local` and `hdd` are `prevent_destroy` (a plain `tofu destroy` stops with an error); `just rebuild` (`infra/rebuild.sh`) checks the private files, that pve01 answers without Tailscale, Proxmox and pve03, takes a backup and keeps its snapshot id, asks (type `rebuild`; `--yes` skips it), destroys only the six VMs (`-target`), applies, forgets the old SSH host keys (new ones taken on first contact), writes the kubeconfig (0600, context `wasify-os`), waits for six Ready nodes, runs `just roll` and `just cluster`, waits for Wasify AI, then `just restore --apply --yes SNAPSHOT` (Argo CD auto-sync paused and the app's Deployments at 0 while the data goes back) and checks every address. Run with `--dry-run` (checks and the destroy plan: the six VMs only) on 2026-12-10. **Rehearsal 2026-12-10 (real run, `--yes`):** backup f42e85a3, six VMs destroyed and remade, all six Ready on the newest image, `just cluster`, every Argo CD app Synced/Healthy, the app, Grafana, Headlamp and storage answer, all six back on the tailnet with cp-1 carrying 192.168.1.0/24, a backup from the new cluster restores with every row count equal. Faults found and fixed: (1) `pg_restore --clean` failed because the fresh app's newer LiteLLM had made a table the dump lacks; `--apply` now restores into `restore_new` and swaps it in by renames, dropping the old database last (the first try's `drop database ... with (force)` crashed a Postgres backend and left the live database invalid; nothing lost, as it held only the fresh app); rerun end to end, it passed. (2) Retention kept only the newest snapshot of each day, so the next backup pruned the rebuild's own snapshot; now `--keep-within 2d` too. (3) `tailscale logout` does not remove a machine from the tailnet (and cut the SSH session on the two routers), so the new nodes joined as `wasify-cp-1-1` etc.; the step is gone and the script says to remove the old machines in the admin console, then run `just tailscale`, which gives each node its name back (hostname changed and changed back; the console has no rename for these). Done 2026-12-10: all six back to their own names. **Tailnet by API 2026-12-10 (owner: no manual steps):** `infra/tailnet.sh` (`just tailnet`) uses a Tailscale OAuth client (scopes Devices: Core and Auth Keys, tag `tag:wasify-os`; `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_CLIENT_SECRET` in `tofu.env`) to make a 2-hour reusable tagged auth key and to delete named `tag:wasify-os` machines. With it, `just rebuild` checks the client before anything else, makes the key for the new VMs, and removes the six old machines right after the destroy; `just tailscale` makes its own key and removes offline machines holding a node's name. Without the client both work as before. Tested: no client, a refused client (401 from Tailscale), the dry run, `just tailscale`. With the owner's real client (2026-12-10): `just tailnet check` lists the six nodes, a key is made, `remove --offline` finds nothing to remove, `just tailscale` runs. **Second rebuild 2026-12-11, no manual steps:** the first try failed in the destroy: this Mac takes the LAN through the subnet routers even at home, so shutting down cp-1 and cp-2 cut its route to the Proxmox API mid-task (the first rehearsal escaped only because its logout step had already dropped the route). Fix: on a Mac, `just rebuild` turns off Tailscale's "Use Tailscale subnets" (`--accept-routes=false`) for the run, waits for the LAN route to leave `utun`, and turns it back on when it exits, failed or not. Resumed with `--snapshot 3fd0e016`: exit 0; the API removed the six old machines and the new ones joined as `wasify-cp-1` etc.; six Ready nodes, every Argo CD app Synced/Healthy, the app, Grafana, Headlamp and storage answer, the subnets back on; a check of the newest backup gives 211 tables, every count equal except LiteLLM's worker heartbeat (written after the restore). Media restore ran with 0 files (none in the bucket). |
| 4. Desktop | `Containerfile.desktop`, features `branding`, `vm-guest`, `flatpaks`, `wasify-ai-desktop`; the `.rpm` from `wasify-ai` | The desktop VM boots on the Intel Mac with Wasify branding and the Wasify AI desktop app starts and runs a chat. **Started 2026-12-12:** the app's `.rpm` from wasify-ai (PR 69, release `desktop-linux-20261213-1`); `Containerfile.desktop`, `images/desktop.features`, the desktop branding, `flatpaks`, `wasify-ai-desktop`, the CI job and the desktop disks in `disk.yml`. **2026-12-14:** CI built and pushed `ghcr.io/wasif-danesh/wasify-os` (public; build run 49199041310, both jobs green); `disk` run 49201219901 made the qcow2 (4.9 GB) and the VMDK (4.7 GB) in 25 minutes, artifacts until 2026-12-21. Same day, ONLYOFFICE instead of LibreOffice: build run 49250085066, then `disk` run 49251025400 on that image (`:32ec7d6…`): qcow2 4.9 GB, VMDK 4.7 GB, until 2026-12-21. Not yet booted |
| 5. Signing and exercises | cosign in CI, policy in the images; add then remove `cockpit` | `bootc upgrade` refuses an unsigned image; a feature lands and leaves through CI and `bootc upgrade` alone |

Phase 0 and phase 1 can run at the same time: the image does not depend on Proxmox, and Proxmox
only needs the image from phase 2.

## Later (not v1)

- GPU nodes (passthrough to a VM) with an `nvidia` server variant; local models.
- Longhorn or Ceph for volumes that survive a node's loss (Q3).
- A remote OpenTofu state backend; kured or the system-upgrade-controller for node updates.
- `:testing` and `:stable` channels with promotion; Renovate pinning base images by digest.
- Installer ISOs, Secure Boot key enrollment.
- More desktop apps: an IDE, Blender, the AI terminal, AI browser, AI agent.

## Open questions

Answer inline with the date.

| # | Question | Default if unanswered | Affects |
|---|---|---|---|
| Q1 | Desktop hypervisor on the Intel Mac: UTM or VirtualBox? | Both supported; UTM first | Desktop disk images, `vm-guest` |
| Q2 | Answered 2026-12-07 (inventory in `docs/homelab.md`): one cluster `homelab` of 6 nodes on Proxmox 9.1.5; no rebuild; the cluster is for the k3s VMs only: `truenas` removed, `tailscale-router-01` (pve01) kept for now. MCP server: `@samik081/mcp-pve`, read-only token `mcp@pve!claude` | Nothing is deleted without asking | Phase 0, phase 2 |
| Q3 | Volumes for Postgres and SeaweedFS's data: `local-path` (the data lives on one node's disk; simple) or Longhorn across the nodes? | `local-path` for v1 | `wasify-ai` home-lab overlay |
| Q4 | Answered 2026-12-10 (owner): every node joins the tailnet, tagged `tag:wasify-os` (logins never expire); wasify-cp-1 and wasify-cp-2 (`subnet_router = true` in `infra/proxmox/main.tf`) also carry `192.168.1.0/24`, approved by the policy's `autoApprovers`; the old `tailscale-router-01` (offline since May, login expired) was deleted. Running nodes: `just tailscale`; new VMs: cloud-init with `TF_VAR_tailscale_auth_key` from `~/.config/wasify-os/tofu.env` | Every node, through the `tailscale` feature; the auth key from OpenTofu, never committed | `tailscale` feature | **Changed 2026-12-11 (D16):** the k3s nodes leave the tailnet; only `wasify-edge` joins it and carries the LAN.
| Q5 | Static IPs and the LAN host name for the app (for example `wasifyai.home.arpa`)? | Static IPs from a range you give; `wasifyai.home.arpa` | `infra/proxmox`, overlay |
| Q6 | Desktop Flatpaks for v1: LibreOffice and VLC enough? | Answered 2026-12-14 (owner): ONLYOFFICE instead of LibreOffice, VLC; Firefox added 2026-12-12 (Aurora preinstalls no browser) | `flatpaks` |
| Q7 | Answered: name and art (2026-12-07) | "Wasify OS"; wordmark, lockup, icon and backgrounds in `branding/` | `branding` |

## Sources

- bootc-image-builder deprecation and merge into image-builder:
  https://osbuild.org/docs/bootc/deprecation-notice/
- Aurora release streams and image names: https://docs.getaurora.dev/guides/release-streams/
  and https://github.com/ublue-os/aurora/releases
- Flatpak preinstall: https://man7.org/linux/man-pages/man1/flatpak-preinstall.1.html
- uCore images: https://github.com/ublue-os/ucore
- The Wasify AI deploy this cluster serves: in the `wasify-ai` repo, `docs/environments.md`
  ("Staging (home lab)"), `deploy/helm/wasifyai/`, `deploy/argocd/application-staging.yaml`.
