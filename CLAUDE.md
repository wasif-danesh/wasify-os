# wasify-os: instructions for Claude Code

wasify-os builds **Wasify OS**, a custom, image-based Linux. Its purpose is learning: building an
OS as images, CI/CD for it, provisioning it as code, and adding or removing features on demand.
v1 is kept small.

One repo builds two Fedora **bootc** images and provisions the home lab:

- **server** (`wasify-os-server`): Fedora bootc base, headless, a **k3s node** with no app in it.
  Six of them run as VMs, one on each PC of the owner's **Proxmox VE** cluster, made by
  **OpenTofu** (`infra/proxmox/`) and set up by cloud-init: 3 control-plane nodes + 3 workers.
  **Wasify AI web** runs on that cluster, deployed by Argo CD from the `wasify-ai` repo. Cloud
  models only, no GPU.
- **desktop** (`wasify-os`): Aurora (KDE Plasma) base, a VM in UTM or VirtualBox on the Intel
  MacBook, to test that the **Wasify AI desktop app** (its `.rpm`) runs on Linux.

Access: LAN inside the home, Tailscale from outside.

Repo: https://github.com/wasif-danesh/wasify-os (public). Images on GHCR are public too. Push over
SSH.

**Status (2026-12-07):** branding done (`branding/`); phase 1 done: CI builds, lints and pushes
`ghcr.io/wasif-danesh/wasify-os-server` (public), and the `disk` workflow makes its qcow2. Not
yet booted: the first boot is phase 2 on Proxmox. Phase 2: the Proxmox cluster is cleaned and inventoried
(`docs/homelab.md`); `tofu apply` made the 6 VMs and all 6 k3s nodes are Ready (kubeconfig at
`~/.kube/wasify-os.yaml` on the Mac); `just roll` rolled a new image through all 6. Phase 2 done.
Phase 3 done (2026-12-10): Wasify AI web answers a chat on the LAN and through Tailscale; `just cluster` puts everything back
on a rebuilt cluster with nothing typed (keys come from `~/.config/wasify-os/cluster.env`). Monitoring (2026-12-09):
Grafana on http://grafana.192.168.1.20.nip.io with Prometheus, Loki and Tempo. Proxmox hosts too (pve-exporter).
Headlamp (2026-12-10), a read-only web view of the cluster, on http://headlamp.192.168.1.20.nip.io. Remote access (2026-12-11, D16): the nodes are not on the tailnet; one VM, `wasify-edge` (119, 192.168.1.19, pve02, `infra/edge/`, own state), is the only machine on it and carries the LAN (`just edge`); the cluster's commands never touch it. Backups (2026-12-10): every night at 03:30 UTC the database and media go to pve03, encrypted by restic (`just restore` checks one; a media file was restored for real 2026-12-11). Alert `BackupMissing` (no good backup for 26 h) shows in Grafana; routed nowhere (owner 2026-12-11). The cluster's lifecycle is three commands with nothing by hand and no Tailscale: `just up` (from nothing, or check; safe to rerun), `just down` (backup, then the VMs, cloud-init files and k3s token go), `just rebuild` (down, up, restore). Never a plain `tofu destroy`: the storages are `prevent_destroy`. Phase 4 started 2026-12-12: the desktop image (`Containerfile.desktop`) with the app's `.rpm` from wasify-ai release `desktop-linux-20261213-1` (pinned in `features/wasify-ai-desktop/release.conf`). The plan, phases and open questions are in `docs/plan.md`.
Update this file whenever commands, layout or conventions change.

## Read before you work

| When you are... | Read |
|---|---|
| Doing anything non-trivial | `docs/plan.md` (where it runs, decisions, features, phases) |
| Adding, changing or removing a feature | `docs/plan.md` "Features" |
| Touching k3s, cloud-init or node updates | `docs/plan.md` "Server image" |
| Touching Proxmox, OpenTofu or the Proxmox MCP server | `docs/plan.md` "Proxmox and OpenTofu", and `docs/homelab.md` (the inventory) |
| Touching how Wasify AI is deployed | `docs/plan.md` "Wasify AI on the cluster": that work belongs in `~/Projects/wasify-ai` |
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
3. **The server OS holds no app.** Wasify AI web is deployed onto k3s from the `wasify-ai` repo
   and updates there. Never bake app containers, models or app config into the server image.
4. **No secrets in the image or the repo.** The k3s token, Tailscale auth key, Proxmox API token
   and provider keys come from local, ignored files or environment variables at `tofu apply` or
   deploy time. OpenTofu state is ignored (it holds secrets).
5. **Proxmox changes that should last are OpenTofu code.** Use the Proxmox MCP server to read the
   cluster and check results; never leave a lasting change made only through MCP calls. Never
   delete or overwrite a VM or storage on Proxmox without the owner's yes, naming what goes.
6. **Desktop apps are Flatpaks**, through `/usr/share/flatpak/preinstall.d/`. An RPM needs a
   written reason in `docs/plan.md` (the Wasify AI desktop app has one).
7. **Respect bootc's filesystem model.** `/usr` is read-only at runtime: defaults go in
   `/usr/lib` and `/usr/share`; binaries in `/usr/bin`, never `/usr/local`. `/etc` holds only what
   an admin may edit. Never write into `/var` at build time; create state with `systemd-tmpfiles`
   (`usr/lib/tmpfiles.d/`).
8. **Never edit upstream** (Aurora, Fedora). Override in our own layer.
9. **`os-release` keeps `ID=fedora`.** Change `NAME`, `PRETTY_NAME`, `VARIANT_ID`, URLs and
   `LOGO` only. No Aurora or Universal Blue names or logos left where a user sees them; upstream
   credit goes in `README.md`.
10. **Every build script** starts with `set -euo pipefail`, is safe to run twice, uses
    `dnf5 -y`, and cleans package caches at the end. Every Containerfile ends with
    `bootc container lint`.
11. **Engine-neutral scripts** on the build host: `${CONTAINER_ENGINE:-podman}`, never a
    hard-coded `docker`.

## Layout (planned)

```
Containerfile.server        FROM fedora-bootc, runs build/apply-features.sh server
Containerfile.desktop       FROM Aurora, runs build/apply-features.sh desktop
build/apply-features.sh     copies each listed feature's files/ and runs its build.sh
images/                     server.features, desktop.features (one feature name per line)
features/<name>/            README.md, build.sh (optional), files/ (optional)
branding/                   logo SVGs, wallpapers, login and boot backgrounds; README says where each came from
disk/                       image-builder configs: server.toml (Proxmox qcow2), desktop.toml (qcow2, VMDK; no user: plasma-setup asks on first boot)
infra/proxmox/              OpenTofu: storages, the qcow2 download, the 6 VMs with cloud-init (README.md there)
.github/workflows/          build, lint, push to GHCR; disk images on demand; sign (phase 5)
Justfile                    local commands
infra/roll.sh               `just roll`: update the k3s nodes one at a time
infra/cluster/              kustomization: Argo CD (pinned), the local-path-hdd StorageClass; wasifyai-app.yaml (the Argo CD Application)
infra/cluster/apps/         Argo CD apps for monitoring (wasify-ai's charts and base values + home-lab values inline), pve-exporter, Headlamp; backup.yaml (the nightly restic CronJob); seccomp-profiles.yaml (a DaemonSet that copies seccomp/*.json to every node's /var/lib/kubelet/seccomp/profiles/; app profiles live in the cluster, not the image, D8)
infra/cluster.sh            `just cluster`: infra/cluster, the Secrets, infra/cluster/apps, then the Wasify AI Application
infra/edge/                 OpenTofu for the edge VM (own state): the one machine on the tailnet, carries the LAN
infra/edge.sh               `just edge`: make the edge VM and put it on the tailnet (key: TAILSCALE_AUTH_KEY in tofu.env), status, down
infra/lib.sh                shared by up, down, rebuild: checks, waits, the backup, the look at every address
infra/up.sh                 `just up`: the cluster from nothing or a check: VMs, kubeconfig, `just roll`, `just cluster`
infra/down.sh               `just down`: a backup, then the VMs, their cloud-init files and the k3s token go
infra/backup-target.sh      `just backup-target`: the SFTP-only user and folder on pve03 that the backups go to
infra/rebuild.sh            `just rebuild`: `just down`, `just up`, then the backup down took goes back
infra/restore.sh            `just restore`: check a backup restores (default) or put it back (--apply)
infra/secrets.sh            `just secrets`: the cluster's Secrets from ~/.config/wasify-os/cluster.env (0600, never in the repo)
docs/plan.md                the plan
docs/homelab.md             the Proxmox inventory (phase 0)
README.md                   overview for visitors; keep its features, layout and commands in step
LICENSE                     MIT
```

## Commands

Built (`brew install just` for the `just` lines; or run the podman command inside each recipe):

```
just build server           # podman build -f Containerfile.server -t localhost/wasify-os-server:dev .
just check server           # os-release, features and k3s version of the local image
just disk server            # qcow2 into output/ (needs a rootful Podman machine)
just roll --check           # which k3s nodes have a newer image
just roll [node ...]        # update them one at a time: drain, bootc upgrade, reboot, uncordon
just cluster                # all of it: Argo CD, the StorageClass, the Secrets, monitoring and Wasify AI (after a rebuild)
just up                     # the cluster from nothing (empty app) or a check that it is all there; safe to rerun
just down [--dry-run] [--yes] [--no-backup]       # a backup, then the six VMs go (asks unless --yes)
just rebuild [--dry-run] [--yes] [--snapshot ID]  # down, up, then the data back (asks unless --yes)
just edge [status | update | down]  # remote access: the edge VM on the tailnet; update = its newest image (not in just roll)
just backup-target          # once: the backups' SFTP-only user and folder on pve03, and the job's key here
just restore [--apply|--list] [SNAPSHOT]  # check the latest backup restores (changes nothing); --apply puts it back
just secrets                # only the Secrets, from ~/.config/wasify-os/cluster.env; restarts what reads a changed one
```

CI: `.github/workflows/build.yml` (build, lint, push on main; build only on pull requests;
daily), `.github/workflows/disk.yml` (by hand: the server qcow2 as a GitHub release
`server-disk-YYYYMMDD-N` and an artifact).

`just build desktop` and `just check desktop` work like the server's (amd64 only: Aurora has no arm64 image; on the Apple Silicon Mac add `--arch amd64`, emulated and slow). Desktop disks: `disk.yml` with image `desktop` (qcow2 and VMDK as artifacts).

OpenTofu: `source ~/.config/wasify-os/tofu.env && cd infra/proxmox && tofu plan && tofu apply`
(needs root SSH keys on the nodes and the cluster CA trusted; see `infra/proxmox/README.md`).
The cluster: `KUBECONFIG=~/.kube/wasify-os.yaml kubectl get nodes`; VMs: `ssh wasify@192.168.1.20`.
Backups: restic repository `sftp:wasify-backup@192.168.1.12:/restic` (pve03, `/srv/wasify-backup`); its password is
RESTIC_PASSWORD in `cluster.env`, and without it no backup can be read. A run now: `kubectl -n backup create job --from=cronjob/backup backup-now`.
Grafana: http://grafana.192.168.1.20.nip.io, user admin, password: the value of GRAFANA_ADMIN_PASSWORD in `cluster.env`.
Headlamp: http://headlamp.192.168.1.20.nip.io, sign in with the value of HEADLAMP_TOKEN in `cluster.env` (read-only:
the built-in `view` role; no Secrets, exec or changes; Headlamp's own service account has no role).
Monitoring's charts and base values belong to wasify-ai (`deploy/monitoring/`, also used by local dev and the
cloud): put home-lab differences in `infra/cluster/apps/monitoring.yaml`, never in those files.

A feature's `build.sh` runs with `WASIFY_IMAGE` (server or desktop), `WASIFY_CTX` (the repo,
read-only) and `TARGETARCH`. Clean up what it leaves in `/var` and `/run`, and add a
`usr/lib/tmpfiles.d` entry for any folder a package makes in `/var`; the lint fails otherwise.

The Apple Silicon Mac builds the server for arm64 (quick checks). x86_64 builds run in CI or on
the Intel Mac's Podman machine (rootful for `just disk`).
