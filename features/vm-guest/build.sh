#!/usr/bin/env bash
# Guest tools, so the hypervisor can see the VM's address, shut it down cleanly and freeze its
# disks for backups. Proxmox and UTM use the QEMU guest agent.
set -euo pipefail

dnf5 -y install qemu-guest-agent
# The desktop also runs in UTM (SPICE: clipboard, screen size) and VirtualBox (phase 4).
if [ "$WASIFY_IMAGE" = desktop ]; then
  dnf5 -y install spice-vdagent virtualbox-guest-additions
fi
# Started by udev when the VM has the agent's virtio port; enabling it as well does no harm.
systemctl enable qemu-guest-agent.service

# made at build time; tmpfiles makes it again at boot
rm -rf /var/log/qemu-ga
