# cloud-init

cloud-init, looking only for Proxmox's data (a NoCloud or ConfigDrive disk). Proxmox, driven by
OpenTofu in phase 2, uses it to give each VM its hostname, user, SSH key, static IP and the k3s
settings (`/etc/rancher/k3s/config.yaml` and which k3s unit to start).

Images: server.
