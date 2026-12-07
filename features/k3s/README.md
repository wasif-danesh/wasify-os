# k3s

[k3s](https://k3s.io), pinned in `version.conf` with the sha256 of each binary, installed as
`/usr/bin/k3s` (with `kubectl`, `crictl` and `ctr` pointing to it), its SELinux policy
(`k3s-selinux` from Rancher's signed stable repo), and two units that are both off:
`k3s.service` (control-plane) and `k3s-agent.service` (worker). A node starts only when
`/etc/rancher/k3s/config.yaml` exists: cloud-init writes it and enables the right unit
(phase 2). `/etc/rancher/k3s/config.yaml.d/10-wasify.yaml` turns on SELinux for every node.

It also masks `bootc-fetch-apply-updates.timer`, which Fedora bootc turns on to upgrade and
reboot by itself: cluster nodes must update one at a time (`just roll`).

A new k3s release is a change to `version.conf` and a new image, rolled through the nodes.

Images: server.
