# infra/proxmox

OpenTofu for the home lab (docs/homelab.md): six Wasify OS server VMs, one per Proxmox node,
that form a k3s cluster at first boot. Provider: [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox).

| File | What it holds |
|---|---|
| `main.tf` | The layout (`local.vms`), the `local` and `hdd` storages, the qcow2 download, cloud-init snippets, the VMs |
| `cloud-init.yaml.tftpl` | First boot: admin user `wasify`, `/etc/rancher/k3s/config.yaml`, start k3s, the data disk on wasify-w-2 (no Tailscale: remote access is `infra/edge`) |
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

Day to day, through `just` (no prompts but one before destroying; nothing to do by hand):

```bash
just up        # the VMs from nothing, the kubeconfig, the newest image, everything on the cluster; safe to rerun
just down      # a backup first, then the VMs, their cloud-init files and the k3s token go (type "down")
just rebuild   # down, up, then the backup down took goes back
```

`--dry-run` on `down` and `rebuild` shows what would be destroyed and changes nothing; `--yes` skips the typed
answer; `just rebuild --snapshot ID` is for a cluster already gone or broken (no backup, that snapshot back).
`down` keeps the downloaded image, the storages, the backups on pve03 and the edge VM.

Never `tofu destroy` on its own: the two storages (`local` on every node, pve01's `hdd`) are
`prevent_destroy`, so it stops with an error. `just down` destroys with `-target` instead.

The nodes are not on the tailnet. Remote access is one separate VM, `wasify-edge` (`infra/edge/`,
`just edge`), which carries the LAN and is never touched by these commands (docs/plan.md D16).

By hand, if ever: `tofu plan` (nothing existing should be destroyed), `tofu apply`, then the kubeconfig
(`tofu output -raw kubeconfig_command`).

## How changes behave

- **New image releases** do not rebuild VMs (`ignore_changes` on the imported disk). Running
  nodes update with `bootc upgrade` (`just roll`, one node at a time).
- **Cloud-init** runs only at first boot; editing the template changes new VMs only.
- **Secrets** (the k3s token from `random_password`) are in the state file and
  in the snippets under `/var/lib/vz/snippets/` on the nodes (root only). State is git-ignored.
- **Destroying a VM** needs the owner's yes, naming it (CLAUDE.md rule 5).
