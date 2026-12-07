# vm-guest

The QEMU guest agent, which Proxmox and UTM use to read the VM's IP address, shut it down
cleanly and freeze its disks for backups. On the desktop, also the SPICE agent (UTM) and the
VirtualBox guest additions. In Proxmox, turn on "QEMU Guest Agent" in the VM's options (OpenTofu
does it in phase 2).

Images: server, desktop.
