# Wasify OS

A custom, image-based Linux server and desktop for [Wasify AI](https://github.com/wasif-danesh/wasify-ai),
built as [bootc](https://bootc-dev.github.io/bootc/) container images on Fedora.

> **Status: phase 1.** The branding and the server image are written; the server image builds
> and passes `bootc container lint`. The plan, phases and open questions are in
> [docs/plan.md](docs/plan.md). Commands marked planned will change as the work lands.

## Why

Wasify OS is a learning project: building an operating system as container images, running
CI/CD for it, provisioning it as code, and adding or removing features on demand. Version 1 is
deliberately small. GPU support and local AI models come later.

## What it is

The whole OS is a container image. CI builds it, pushes it to GitHub Container Registry, and each
machine pulls the new image with `bootc upgrade`. The update applies on the next reboot, and
`bootc rollback` goes back to the previous image in one step.

| | Server | Desktop |
|---|---|---|
| Image | `ghcr.io/wasif-danesh/wasify-os-server` | `ghcr.io/wasif-danesh/wasify-os` |
| Base | [Fedora bootc](https://docs.fedoraproject.org/en-US/bootc/) | [Aurora](https://getaurora.dev) (KDE Plasma) |
| Job | A [k3s](https://k3s.io) Kubernetes node | Runs the Wasify AI desktop app |
| Runs on | VMs on a [Proxmox VE](https://www.proxmox.com/en/proxmox-virtual-environment) cluster | A VM in UTM or VirtualBox |
| Set up by | [OpenTofu](https://opentofu.org) + cloud-init | A disk image from image-builder |

### The home lab

```
6 PCs running Proxmox VE (one cluster)
 └─ one Wasify OS server VM on each PC, made by OpenTofu
     └─ one k3s cluster: 3 control-plane nodes + 3 workers
         └─ Wasify AI web, deployed by Argo CD from the wasify-ai repo (cloud models)

Intel Mac
 └─ Wasify OS desktop in UTM or VirtualBox
     └─ the Wasify AI desktop app
```

The server OS holds no app: Wasify AI is deployed onto the cluster and updates there. It is
reached on the LAN at home. Remote access is an extra, apart from the cluster: one small VM, `wasify-edge`,
is the only machine on the tailnet and carries the home network to it (`just edge`).

## Features

Everything optional is a feature: a folder under `features/`, switched on by one line in an
image's list.

```
features/<name>/
  README.md     what it adds and which images use it
  build.sh      optional; runs while the image is built
  files/        optional; copied into the image root
images/
  server.features
  desktop.features
```

To add a feature, create its folder and add its name to a list. To remove it, delete the line.
CI builds the new image, and machines pick it up with `bootc upgrade`.

| Feature | Server | Desktop | What it does |
|---|---|---|---|
| `branding` | yes | yes | Wasify names, wallpapers, boot splash, login screen |
| `vm-guest` | yes | yes | Guest tools for Proxmox, UTM and VirtualBox |
| `cloud-init` | yes | | Lets Proxmox set each VM's name, user, key, network and role |
| `ssh` | yes | | SSH with keys only |
| `k3s` | yes | | k3s, pinned, as a control-plane node or a worker |
| `tailscale` | yes | | Access from outside the home |
| `flatpaks` | | yes | Desktop apps from Flathub, installed at first boot |
| `wasify-ai-desktop` | | yes | The Wasify AI desktop app |

## Repository layout

```
Containerfile.server        FROM Fedora bootc, applies the server features
Containerfile.desktop       FROM Aurora, applies the desktop features
build/apply-features.sh     copies and runs each listed feature
images/                     the feature list per image
features/                   one folder per feature
branding/                   logo, wordmark, wallpapers, login and boot art
disk/                       image-builder configs for the disk images
infra/proxmox/              OpenTofu: the 6 server VMs and their cloud-init
infra/cluster/              what runs on the cluster: Argo CD, monitoring, Headlamp, backups, Wasify AI
infra/edge/                 OpenTofu: the edge VM, the lab's one machine on the tailnet (remote access)
infra/*.sh                  the scripts behind just up, down, rebuild, roll, cluster, restore, edge
.github/workflows/          build, lint, push and sign the images
Justfile                    local commands
docs/plan.md                the plan
```

## Building

Requirements: [Podman](https://podman.io) and [just](https://just.systems).

```bash
just build server           # build the server image locally
just check server           # show its os-release, features and k3s version
just disk server            # the qcow2 for the Proxmox template (rootful Podman)
```

The desktop builds the same way: `just build desktop` and `just check desktop` (x86_64 only, as Aurora
is). Its disks, a qcow2 for UTM and a VMDK for VirtualBox, come from the `disk` workflow (image `desktop`)
as workflow artifacts. On first boot KDE's setup asks for your name and password.

CI builds both images on every push to `main` and pushes them with the tags `:latest`,
`:<git sha>` and `:<YYYYMMDD>`. A daily run rebuilds them on the latest upstream bases.

## Deploying

**The server VMs**: run the `disk` workflow (it publishes the qcow2 as a GitHub release), then
OpenTofu, with a Proxmox API token in the environment. The one-time setup is in
[`infra/proxmox/README.md`](infra/proxmox/README.md).

```bash
cd infra/proxmox
```
```bash
tofu apply
```

**Updates and rollback** on any machine:

```bash
sudo bootc upgrade          # pull the newest image; applies on reboot
```
```bash
sudo bootc rollback         # go back to the previous image
```

On the cluster, `just roll` updates the nodes one at a time (drain, upgrade, reboot, uncordon).
`just cluster` puts Argo CD, the Secrets (from a private file on the Mac, never the repo), monitoring
(Prometheus, Grafana, Loki, Tempo), Headlamp (a read-only web view of the cluster), a nightly encrypted backup of the app's data to another
Proxmox node (restic; `just restore` checks it) and the Wasify AI
Argo CD app onto a new or rebuilt cluster in one go. The cluster comes and goes in three
commands, with nothing done by hand: `just up` makes it from nothing (VMs, the newest image, everything on it),
`just down` takes a backup and removes it, and `just rebuild` is down, up, then the backup back. Tailscale is not
part of any of them: the edge VM has its own OpenTofu state, so the route in from outside stays up through a rebuild.

The commands for the cluster, run from this repo on the Mac (private keys in `~/.config/wasify-os/`):

```bash
just up                     # the cluster from nothing (an empty Wasify AI), or check it is all there; safe to rerun
just down                   # a backup, then the six VMs go (asks you to type "down"; --dry-run changes nothing)
just rebuild                # down, up, then the data back (asks; --yes skips that, --dry-run changes nothing)
just rebuild --snapshot ID  # the same when the old cluster is already gone: restores that backup
just roll [--check]         # update the nodes to the newest image, one at a time
just cluster                # Argo CD, the Secrets, monitoring, Headlamp, backups and Wasify AI
just restore [--list]       # check the latest backup restores (changes nothing)
just restore --apply ID     # put a backup back (replaces the live data)
just edge [status | update | down]  # remote access: the edge VM on the tailnet (an extra; the commands above never touch it)
```

A full rebuild takes about an hour:

```bash
caffeinate -i just rebuild 2>&1 | tee ~/rebuild-$(date +%Y%m%d-%H%M).log
```

## Roadmap

v1 has six phases: Proxmox inventory, the server image, the VMs and k3s, Wasify AI on the
cluster, the desktop, then signing and feature exercises. After v1: GPU nodes, local AI, shared
storage across nodes, installer ISOs and release channels. See [docs/plan.md](docs/plan.md).

## Credits

Wasify OS builds on the work of:

- [Fedora](https://fedoraproject.org) and [bootc](https://bootc-dev.github.io/bootc/)
- [Universal Blue](https://universal-blue.org) and [Aurora](https://getaurora.dev)
- [k3s](https://k3s.io), [OpenTofu](https://opentofu.org) and
  [Proxmox VE](https://www.proxmox.com/en/proxmox-virtual-environment)
- [osbuild image-builder](https://osbuild.org), [Podman](https://podman.io) and
  [Flathub](https://flathub.org)
- [Inter](https://rsms.me/inter/) for the wordmark

Wasify OS is not affiliated with or endorsed by these projects. Their names and logos belong to
their owners and are not used in what Wasify OS shows its users.

## License

The code in this repository is under the [MIT License](LICENSE). The base images and the
software inside them keep their own licences.
