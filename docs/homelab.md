# Home lab inventory

Read 2026-12-07 through the Proxmox API with the read-only token `mcp@pve!claude` (role
`PVEAuditor` on `/`). Re-read it with the `pve` MCP server before changing anything; this file is
a snapshot.

## Cluster

| | |
|---|---|
| Name | `homelab`, quorate, 6 nodes, config version 8 |
| Proxmox | 9.1.5 on Debian 13 (trixie), kernel 6.17.9-1-pve, UEFI boot on every node |
| Repos | `debian.sources` + `proxmox.sources` (`pve-no-subscription`, trixie) on every node; no warnings, no updates (2026-12-07) |
| Corosync | one link (link 0) on the LAN, `192.168.1.0/24` |
| Network | one bridge `vmbr0` per node on the LAN; gateway `192.168.1.1`; no VLANs, no SDN |
| Shared storage | none (no Ceph, NFS or ZFS pool shared across nodes) |
| HA, replication, backup jobs, pools | none |
| Users | `root@pam`, `mcp@pve` (read-only, for the MCP server) |
| TLS | self-signed by the cluster CA (`/etc/pve/pve-root-ca.pem`, copy at `~/.config/wasify-os/`), valid to Aug 2027 |
| Domain | `lab.local` (`.local` is meant for mDNS; see "Left as they are") |

## Nodes

| Node | IP | CPU | Threads | RAM | Boot disk | `local-lvm` (thin) | Notes |
|---|---|---|---|---|---|---|---|
| pve01 | 192.168.1.10 | Intel i7-4770 (2013) | 8 | 31 GB | 128 GB ORICO SSD | 54 GB | also 2 x 2 TB HDD, unused (old TrueNAS ZFS on them, not wiped) |
| pve02 | 192.168.1.11 | Intel i7-6700 (2015) | 8 | 62.7 GB | 256 GB SK hynix SSD | 141 GB | biggest node |
| pve03 | 192.168.1.12 | Intel N100 | 4 | 11.4 GB | 512 GB SSD | 349 GB | holds the backups: `/srv/wasify-backup` on its root disk, SFTP-only user `wasify-backup` (2026-12-10) |
| pve04 | 192.168.1.13 | Intel N100 | 4 | 11.4 GB | 512 GB SSD | 349 GB | |
| pve06 | 192.168.1.15 | Intel N95 | 4 | 7.5 GB | 256 GB SSD | 142 GB | below the 12 GB the plan assumed |
| pve07 | 192.168.1.16 | AMD Ryzen 5 3550H | 8 | 12.6 GB | 512 GB NVMe | 349 GB | |

Every node also has a `local` directory store (ISOs, templates, backups) on its boot disk.
There is no pve05: the names skip it and `192.168.1.14` does not answer.

## VMs today

| VMID | Node | Name | What it is |
|---|---|---|---|
| 120 to 125 | all | `wasify-cp-1` to `wasify-w-3` | The k3s VMs, made by OpenTofu (`infra/proxmox`) on 2026-12-07; see "k3s VM layout" |

Removed 2026-12-10 (owner): VM 101 `tailscale-router-01` (Ubuntu 24.04, the old subnet router on pve01). It had been
off the tailnet since 2026-05-06 and its login expired 2026-08-08; nobody could sign in to it. The k3s nodes are on
the tailnet themselves now, and wasify-cp-1 and wasify-cp-2 carry the LAN (`just tailscale`). Its Ubuntu ISO was deleted
from pve01's `local` storage the same day.

The cluster is for the k3s VMs only (owner, 2026-12-07).

## Changes made 2026-12-07 (by hand, owner's yes)

1. Removed the `truenas` VM (100), its disks on `local-lvm` and the TrueNAS ISO. The two 2 TB
   HDDs on pve01 were detached, not wiped.
2. Removed the stale `nvme-vg` storage entry (pve02 has no NVMe disk).
3. On every node: removed `pve-enterprise.list` and `pve-no-subscription.list` (both
   `bookworm`; the no-subscription one was switched on in five nodes, mixing Debian 12 into
   Debian 13), and moved the duplicate `/etc/apt/sources.list` to `sources.list.old`.

## Left as they are

- `lab.local` clashes with mDNS (macOS uses `.local`). Harmless while everything uses IPs.
- pve06 has 7.5 GB of RAM, so it only fits a small VM.
- No backup jobs yet; the k3s VMs get them in OpenTofu (phase 2).
- The two 2 TB HDDs on pve01: becoming the `hdd` store (see below).

## k3s VM layout (agreed and applied 2026-12-07)

The cluster exists to run apps, so each VM takes almost all of its host. Each host keeps about
2 GB of RAM for Proxmox itself (3 GB on pve01, which ran the old Tailscale router until 2026-12-10) and about
10% of its thin pool free. vCPUs match the host's threads; Proxmox shares them.

All six nodes run apps: k3s lets its servers run pods too, so the control-plane VMs are
workers as well. Stateful pods (Postgres, SeaweedFS) are pinned to `wasify-w-2` on pve01,
which has a second, 3,300 GB data disk on the `hdd` store; `local-path` keeps a volume on one
node's disk. `wasify-w-1` (pve02, most RAM) runs the busy stateless pods.

| VM | IP | Node | Role | vCPU | RAM | Disk |
|---|---|---|---|---|---|---|
| wasify-cp-1 | 192.168.1.20 | pve03 | control plane + apps | 4 | 9 GB | 300 GB |
| wasify-cp-2 | 192.168.1.21 | pve04 | control plane + apps | 4 | 9 GB | 300 GB |
| wasify-cp-3 | 192.168.1.22 | pve07 | control plane + apps | 8 | 10 GB | 300 GB |
| wasify-w-1 | 192.168.1.23 | pve02 | worker | 8 | 56 GB | 120 GB |
| wasify-w-2 | 192.168.1.24 | pve01 | worker (stateful apps) | 8 | 26 GB | 45 GB SSD + 3,300 GB HDD |
| wasify-w-3 | 192.168.1.25 | pve06 | worker | 4 | 5.5 GB | 120 GB |
| **Total** | | | | **36** | **115.5 GB** | **about 5 TB** |

pve06 (7.5 GB) is too small for an etcd member that also runs apps, so the third control plane
moved to pve07. Gateway `192.168.1.1`; the IPs answered no ping on 2026-12-07 and must sit
outside the router's DHCP range.

There is no shared storage, so each node gets its own copy of the template.

### pve01's 2 TB HDDs: the `hdd` store

Owner 2026-12-07: wipe both and join them into one LVM-thin store `hdd` (volume group `hdd`,
thin pool `data`, 3,651 GiB, pve01 only; made 2026-12-07) for the most space. **No redundancy:** if either
disk dies, everything on `hdd` is lost. SMART on 2026-12-07: both PASSED, no bad sectors; the
Seagate ST2000VX002 has 33,776 power-on hours (about 3.9 years), the WD WD20EZBX 781.
Zeroing is off (`lvchange -Zn hdd/data`) for faster first writes.
Back up what matters on it once backups exist.
