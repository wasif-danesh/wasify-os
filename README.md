# Wasify OS

A custom, image-based Linux desktop and server for [Wasify AI](https://github.com/wasif-danesh),
built as [bootc](https://bootc-dev.github.io/bootc/) container images on Fedora.

> **Status: planning.** Nothing is built yet. The plan, phases and open questions are in
> [docs/plan.md](docs/plan.md). The commands below are planned and will change as the work lands.

## Why

Wasify OS is a learning project: building an operating system as container images, running
CI/CD for it, and adding or removing features on demand. Version 1 is deliberately small. GPU
support, local AI models and real hardware come later.

## What it is

The whole OS is a container image. CI builds it, pushes it to GitHub Container Registry, and each
machine pulls the new image with `bootc upgrade`. The update applies on the next reboot, and
`bootc rollback` goes back to the previous image in one step.

| | Desktop | Server |
|---|---|---|
| Image | `ghcr.io/wasif-danesh/wasify-os` | `ghcr.io/wasif-danesh/wasify-os-server` |
| Base | [Aurora](https://getaurora.dev) (KDE Plasma) | [uCore minimal](https://github.com/ublue-os/ucore) (Fedora CoreOS) |
| Job | A branded desktop that opens Wasify AI | Runs the Wasify AI web app |
| AI | None locally; uses the server | Cloud models only |
| Runs on (v1) | A VM on an Intel Mac | A VM on the same Mac |
| Architecture | x86_64 | x86_64 |

The server runs Wasify AI as containers under Podman Quadlets: Postgres, Redis, SeaweedFS,
LiteLLM, a CPU search embedder, the API, the workers and the web app. They update through
`podman auto-update` without an OS rebuild. Settings and API keys live in
`/etc/wasify/wasify.env` on the machine, never in the image.

## Features

Everything optional is a feature: a folder under `features/`, switched on by one line in an
image's list.

```
features/<name>/
  README.md     what it adds and which images use it
  build.sh      optional; runs while the image is built
  files/        optional; copied into the image root
images/
  desktop.features
  server.features
```

To add a feature, create its folder and add its name to a list. To remove it, delete the line.
CI builds the new image, and machines pick it up with `bootc upgrade`.

| Feature | Desktop | Server | What it does |
|---|---|---|---|
| `branding` | yes | yes | Wasify names, wallpapers, boot splash, login screen |
| `vm-guest` | yes | yes | Guest tools for the hypervisor (QEMU guest agent, SPICE agent) |
| `flatpaks` | yes | | Desktop apps from Flathub, installed at first boot |
| `wasify-web-link` | yes | | A menu entry that opens the server's Wasify AI |
| `wasify-ai` | | yes | The Wasify AI stack as Quadlets |
| `ssh` | | yes | SSH with keys only |

## Repository layout

```
Containerfile.desktop       FROM Aurora, applies the desktop features
Containerfile.server        FROM uCore minimal, applies the server features
build/apply-features.sh     copies and runs each listed feature
images/                     the feature list per image
features/                   one folder per feature
disk/                       desktop.toml (image-builder), server.bu (Butane / Ignition)
.github/workflows/          build, lint, push and sign the images
Justfile                    local commands
docs/plan.md                the plan
```

## Building (planned)

Requirements: [Podman](https://podman.io) and [just](https://just.systems). Builds are x86_64;
on an Apple Silicon Mac they run under emulation and are slow.

```bash
just build server           # build the server image locally
just build desktop          # build the desktop image locally
just disk desktop           # make a qcow2 for a VM with image-builder
just ignition               # make the server's Ignition file from disk/server.bu
```

CI builds both images on every push to `main` and pushes them with the tags `:latest`,
`:<git sha>` and `:<YYYYMMDD>`. A daily run rebuilds them on the latest upstream bases.

## Installing (planned)

**Desktop:** make the qcow2 with `just disk desktop` and open it in UTM (or another QEMU-based
hypervisor).

**Server:** boot the Fedora CoreOS live ISO in a VM, then install with the Ignition file. On
first boot it switches to the Wasify OS server image and reboots:

```bash
sudo coreos-installer install /dev/vda --ignition-url http://<your-mac>:8000/server.ign
```

After install, write `/etc/wasify/wasify.env` (from `.env.example` in the Wasify AI repo) and the
services start.

**Updates and rollback**, on either machine:

```bash
sudo bootc upgrade          # pull the newest image; applies on reboot
```
```bash
sudo bootc rollback         # go back to the previous image
```
```bash
sudo bootc switch ghcr.io/wasif-danesh/wasify-os-server:20261207   # pin a dated build
```

## Roadmap

v1 has five phases: setup, the server image, the server VM, the desktop image and VM, then
signing and feature exercises. After v1, as hardware arrives: NVIDIA, AMD and Intel GPU support,
local AI (Ollama, ComfyUI and models fetched at first boot), installer ISOs, release channels and
real hardware. See [docs/plan.md](docs/plan.md).

## Credits

Wasify OS builds on the work of:

- [Universal Blue](https://universal-blue.org): [Aurora](https://getaurora.dev) and
  [uCore](https://github.com/ublue-os/ucore)
- [Fedora](https://fedoraproject.org), [Fedora CoreOS](https://fedoraproject.org/coreos/) and
  [bootc](https://bootc-dev.github.io/bootc/)
- [osbuild image-builder](https://osbuild.org)
- [Podman](https://podman.io) and [Flathub](https://flathub.org)

Wasify OS is not affiliated with or endorsed by these projects. Their names and logos belong to
their owners and are not used in what Wasify OS shows its users.

## License

The code in this repository is under the [MIT License](LICENSE). The base images and the
software inside them keep their own licences.
