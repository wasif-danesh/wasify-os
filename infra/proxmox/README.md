# infra/proxmox

OpenTofu for the home lab (docs/homelab.md): six Wasify OS server VMs, one per Proxmox node,
that form a k3s cluster at first boot. Provider: [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox).

| File | What it holds |
|---|---|
| `main.tf` | The layout (`local.vms`), the `local` and `hdd` storages, the qcow2 download, cloud-init snippets, the VMs |
| `cloud-init.yaml.tftpl` | First boot: admin user `wasify`, `/etc/rancher/k3s/config.yaml`, start k3s, the data disk on wasify-w-2, Tailscale (optional) |
| `variables.tf`, `terraform.tfvars` | Settings; `terraform.tfvars` holds no secret |
| `outputs.tf` | The nodes, and how to fetch the kubeconfig |

## What it makes

| VM | VMID | IP | Proxmox node | k3s |
|---|---|---|---|---|
| wasify-cp-1 | 120 | 192.168.1.20 | pve03 | server, starts the cluster |
| wasify-cp-2 | 121 | 192.168.1.21 | pve04 | server |
| wasify-cp-3 | 122 | 192.168.1.22 | pve07 | server |
| wasify-w-1 | 123 | 192.168.1.23 | pve02 | agent |
| wasify-w-2 | 124 | 192.168.1.24 | pve01 | agent, 3,300 GB data disk on `hdd`, label `wasify-os/storage=hdd` |
| wasify-w-3 | 125 | 192.168.1.25 | pve06 | agent |

It also adds `import` and `snippets` to the `local` storage and takes over the `hdd` storage
(both through `import` blocks, so nothing is recreated).

## Once, before the first apply

1. **A token for OpenTofu.** On pve01 (asks for root's password):

   ```bash
   ssh -t root@192.168.1.10 'pveum user add tofu@pve --comment "OpenTofu: wasify-os/infra/proxmox" && pveum acl modify / --users tofu@pve --roles Administrator && pveum user token add tofu@pve tofu --privsep 0'
   ```

   Keep the secret out of the repo. Each shell where you run `tofu`:

   ```bash
   export PROXMOX_VE_API_TOKEN='tofu@pve!tofu=<secret>'
   ```

2. **Root SSH with your key** on every node (snippets are copied over SSH):

   ```bash
   for ip in 10 11 12 13 15 16; do ssh-copy-id root@192.168.1.$ip; done
   ```

   and the key in your agent: `ssh-add ~/.ssh/id_ed25519`.

3. **Trust the cluster CA** on this Mac, so TLS stays checked (`proxmox_insecure = false`):

   ```bash
   security add-trusted-cert -r trustRoot -k ~/Library/Keychains/login.keychain-db ~/.config/wasify-os/pve-root-ca.pem
   ```

4. **A disk release.** Run the `disk` workflow (Actions > disk > Run workflow). It publishes
   `server-disk-YYYYMMDD-N`; put that tag in `terraform.tfvars` as `image_release`, and
   optionally the hash from its `.sha256` file as `image_sha256`.

## Apply

```bash
cd infra/proxmox
tofu init
tofu plan     # read it: nothing existing should be destroyed
tofu apply
```

Tailscale on every node: `TF_VAR_tailscale_auth_key` in `~/.config/wasify-os/tofu.env` (a reusable key tagged
`tag:wasify-os`; the policy needs `tagOwners` for the tag and `autoApprovers` for `192.168.1.0/24`). New VMs join at
first boot; the ones marked `subnet_router = true` carry the LAN. For VMs already running: `just tailscale`.

Then the kubeconfig (`tofu output -raw kubeconfig_command` prints the command) and
`KUBECONFIG=~/.kube/wasify-os.yaml kubectl get nodes`.

## Rebuilding

Never `tofu destroy` on its own: the two storages (`local` on every node, pve01's `hdd`) are
`prevent_destroy`, so it stops with an error. To rebuild the cluster: `just rebuild` (`infra/rebuild.sh`).
It takes a backup, asks (`--yes` skips that), destroys only the six VMs
(`-target`), applies again, forgets the old SSH host keys, writes the kubeconfig (0600, context `wasify-os`),
rolls the newest image, runs `just cluster` and restores the backup. `just rebuild --dry-run` changes nothing.
Run it on the home network: the old nodes carry the LAN on the tailnet until they go. With a Tailscale OAuth
client in `tofu.env` (below) it makes a fresh auth key for the new VMs and removes the old machines from the
tailnet once their VMs are gone, so the new ones keep the same names. Without one, the old machines stay
listed (offline) and the new ones get `-1` names: remove the old ones in the admin console, then run
`just tailscale` (it gives the new ones their names back).

The OAuth client, once: Tailscale admin console > Settings > Trust credentials > new OAuth client, scopes
Devices: Core (write) and Auth Keys (write), tag `tag:wasify-os`. Put its id and secret in
`~/.config/wasify-os/tofu.env` as `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_CLIENT_SECRET`, then `just tailnet check`.
It can only remove machines tagged `tag:wasify-os`, and the scripts remove only the six named nodes.

## How changes behave

- **New image releases** do not rebuild VMs (`ignore_changes` on the imported disk). Running
  nodes update with `bootc upgrade` (`just roll`, one node at a time).
- **Cloud-init** runs only at first boot; editing the template changes new VMs only.
- **Secrets** (the k3s token from `random_password`, the Tailscale key) are in the state file and
  in the snippets under `/var/lib/vz/snippets/` on the nodes (root only). State is git-ignored.
- **Destroying a VM** needs the owner's yes, naming it (CLAUDE.md rule 5).
