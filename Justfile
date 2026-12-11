# Local commands for Wasify OS. Needs Podman (or set CONTAINER_ENGINE) and just.

engine := env_var_or_default("CONTAINER_ENGINE", "podman")
builder := "quay.io/centos-bootc/bootc-image-builder:latest"

# list the commands
default:
    @just --list

# the image's name: server -> wasify-os-server, desktop -> wasify-os
[private]
name image:
    @if [ "{{image}}" = server ]; then echo wasify-os-server; elif [ "{{image}}" = desktop ]; then echo wasify-os; else echo "unknown image: {{image}}" >&2; exit 1; fi

# build an image locally: just build server
build image:
    {{engine}} build -f Containerfile.{{image}} \
      --build-arg IMAGE_VERSION=local-$(date +%Y%m%d) \
      -t localhost/$(just name {{image}}):dev .

# what is inside a locally built image: os-release, features, k3s
check image:
    {{engine}} run --rm localhost/$(just name {{image}}):dev bash -c \
      'grep -E "^(PRETTY_NAME|ID|IMAGE_VERSION)=" /usr/lib/os-release; echo "features: $(tr "\n" " " < /usr/lib/wasify/features)"; command -v k3s >/dev/null && k3s --version | head -1 || true'

# a qcow2 disk image of a locally built image, into output/ (needs a rootful Podman machine)
disk image:
    mkdir -p output
    {{engine}} run --rm --privileged --pull=newer \
      --security-opt label=type:unconfined_t \
      -v ./output:/output \
      -v ./disk/{{image}}.toml:/config.toml:ro \
      -v /var/lib/containers/storage:/var/lib/containers/storage \
      {{builder}} --type qcow2 --rootfs xfs \
      localhost/$(just name {{image}}):dev

# update the k3s nodes to the newest image, one at a time: just roll [--check] [node ...]
roll *args:
    infra/roll.sh {{args}}

# everything on the k3s cluster: Argo CD, the hdd StorageClass, the Secrets, monitoring and Wasify AI
cluster:
    infra/cluster.sh

# remote access, an extra: the edge VM carries the LAN on the tailnet: just edge [up | status | down]
edge *args:
    infra/edge.sh {{args}}

# only the Secrets, from ~/.config/wasify-os/cluster.env (restarts what reads one that changed)
secrets:
    infra/secrets.sh

# the backups' place on pve03: an SFTP-only user and folder, and the job's key on this Mac (once)
backup-target:
    infra/backup-target.sh

# check the latest backup restores (changes nothing); --apply SNAPSHOT puts it back; --list
restore *args:
    infra/restore.sh {{args}}

# the cluster from nothing, or check it is all there: VMs, newest image, everything on it (safe to rerun)
up:
    infra/up.sh

# remove the cluster's VMs, a backup first (asks; --yes, --dry-run, --no-backup)
down *args:
    infra/down.sh {{args}}

# down, up, then the backup down took goes back (asks; --yes, --dry-run, --snapshot ID)
rebuild *args:
    infra/rebuild.sh {{args}}
