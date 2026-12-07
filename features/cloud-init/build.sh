#!/usr/bin/env bash
# cloud-init: Proxmox hands each VM its name, user, SSH key, network and first-boot data.
set -euo pipefail

dnf5 -y install cloud-init
systemctl enable cloud-init-local.service cloud-init-main.service cloud-config.service cloud-final.service

# made at build time; tmpfiles makes /var/lib/cloud again at boot, and /run is for runtime
rm -rf /var/lib/cloud /run/cloud-init
