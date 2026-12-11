# infra/edge

Remote access, an extra on top of the cluster (docs/plan.md D16): one small VM, `wasify-edge`, is the only
machine on the tailnet and carries the home LAN (`192.168.1.0/24`) to it. From outside the home the app,
Grafana, Headlamp, SSH and Proxmox answer on their LAN addresses. It has its own state, so `just up`,
`just down` and `just rebuild` never touch it, and the route to the lab stays up through a rebuild.

| | |
|---|---|
| VM | 119, `wasify-edge`, 192.168.1.19, on pve02; 2 cores, 2 GB, 24 GB |
| Image | The Wasify OS server qcow2 (its own copy); k3s stays off without a k3s config |
| Cloud-init | The admin user `wasify`, IP forwarding on |

```bash
just edge          # make it if needed, then put it on the tailnet; safe to rerun
just edge status   # up, on the tailnet, and is a newer image out?
just edge update   # the newest image: bootc upgrade, reboot, back on the tailnet (remote access drops ~2 min)
just edge down     # log it out and destroy it (asks)
```

The key, needed only the first time it joins: `TAILSCALE_AUTH_KEY` in `~/.config/wasify-os/tofu.env`, tagged
`tag:wasify-os` (the policy needs `tagOwners` for the tag and `autoApprovers` for `192.168.1.0/24`). It reaches
the VM over SSH's stdin, never a command line, the state or a cloud-init file. Once joined, the key can be
revoked: a tagged machine's login does not expire.

Updates are `just edge update`, never part of `just roll` (the cluster's). After `just edge down`, Tailscale still lists
the machine (offline): remove it in the admin console before making it again, or the new one is
`wasify-edge-1`. One edge, so remote access is down while pve02 is; a second can be added later.
