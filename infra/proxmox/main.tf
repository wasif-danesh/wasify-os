locals {
  # docs/homelab.md "k3s VM layout". Each VM takes almost all of its host.
  proxmox_nodes = {
    pve01 = "192.168.1.10"
    pve02 = "192.168.1.11"
    pve03 = "192.168.1.12"
    pve04 = "192.168.1.13"
    pve06 = "192.168.1.15"
    pve07 = "192.168.1.16"
  }

  gateway = "192.168.1.1"
  # The first control-plane node starts the cluster (embedded etcd); the others join it.
  first_server = "192.168.1.20"

  vms = {
    # subnet_router: also carries the LAN (lan_cidr) on the tailnet; two, so one may be down.
    wasify-cp-1 = { vm_id = 120, node = "pve03", ip = "192.168.1.20", role = "server", cores = 4, memory_gb = 9, disk_gb = 300, subnet_router = true }
    wasify-cp-2 = { vm_id = 121, node = "pve04", ip = "192.168.1.21", role = "server", cores = 4, memory_gb = 9, disk_gb = 300, subnet_router = true }
    wasify-cp-3 = { vm_id = 122, node = "pve07", ip = "192.168.1.22", role = "server", cores = 8, memory_gb = 10, disk_gb = 300 }
    wasify-w-1  = { vm_id = 123, node = "pve02", ip = "192.168.1.23", role = "agent", cores = 8, memory_gb = 56, disk_gb = 120 }
    # Stateful apps: a second disk on pve01's hdd store holds k3s local-path volumes.
    wasify-w-2 = { vm_id = 124, node = "pve01", ip = "192.168.1.24", role = "agent", cores = 8, memory_gb = 26, disk_gb = 45, data_disk_gb = 3300 }
    wasify-w-3 = { vm_id = 125, node = "pve06", ip = "192.168.1.25", role = "agent", cores = 4, memory_gb = 5.5, disk_gb = 120 }
  }

  server_ips = [for name, vm in local.vms : vm.ip if vm.role == "server"]

  # The home LAN, reached from outside through the subnet routers on the tailnet (D14).
  lan_cidr = "192.168.1.0/24"
}

# --- Storage -----------------------------------------------------------------------------------

# `local` (/var/lib/vz on each node) was made by the Proxmox installer; OpenTofu adds `import`
# (the qcow2) and `snippets` (cloud-init files) to what it may hold.
import {
  to = proxmox_storage_directory.local
  id = "local"
}

resource "proxmox_storage_directory" "local" {
  id      = "local"
  path    = "/var/lib/vz"
  content = ["backup", "images", "import", "iso", "snippets", "vztmpl"]
  shared  = false

  # Every node's own storage: a plain `tofu destroy` must stop here, never remove it.
  # To rebuild the VMs only: just rebuild (infra/rebuild.sh).
  lifecycle {
    prevent_destroy = true
  }
}

# pve01's two 2 TB HDDs, made by hand on 2026-12-07 (docs/homelab.md).
import {
  to = proxmox_storage_lvmthin.hdd
  id = "hdd"
}

resource "proxmox_storage_lvmthin" "hdd" {
  id           = "hdd"
  volume_group = "hdd"
  thin_pool    = "data"
  content      = ["images", "rootdir"]
  nodes        = ["pve01"]

  # Holds the cluster's data disk (wasify-w-2). Never removed by OpenTofu.
  lifecycle {
    prevent_destroy = true
  }
}

# --- The server disk image, downloaded by each node from the GitHub release ----------------------

resource "proxmox_download_file" "server_image" {
  for_each = toset([for vm in values(local.vms) : vm.node])

  node_name          = each.key
  datastore_id       = proxmox_storage_directory.local.id
  content_type       = "import"
  file_name          = "wasify-os-server-${var.image_release}.qcow2"
  url                = "https://github.com/wasif-danesh/wasify-os/releases/download/${var.image_release}/wasify-os-server.qcow2"
  checksum           = var.image_sha256
  checksum_algorithm = var.image_sha256 == null ? null : "sha256"
  overwrite          = false
}

# --- Cloud-init ------------------------------------------------------------------------------------

resource "random_password" "k3s_token" {
  length  = 48
  special = false
}

resource "proxmox_virtual_environment_file" "cloud_init" {
  for_each = local.vms

  node_name    = each.value.node
  datastore_id = proxmox_storage_directory.local.id
  content_type = "snippets"

  source_raw {
    file_name = "${each.key}.cloud-init.yaml"
    data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
      hostname         = each.key
      ip               = each.value.ip
      role             = each.value.role
      cluster_init     = each.value.ip == local.first_server
      first_server     = local.first_server
      server_ips       = local.server_ips
      k3s_token        = random_password.k3s_token.result
      ssh_public_key   = trimspace(file(pathexpand(var.ssh_public_key_file)))
      data_disk        = lookup(each.value, "data_disk_gb", 0) > 0
      tailscale_key    = var.tailscale_auth_key
      tailscale_routes = lookup(each.value, "subnet_router", false) ? local.lan_cidr : ""
    })
  }
}

# --- The six VMs -----------------------------------------------------------------------------------

resource "proxmox_virtual_environment_vm" "node" {
  for_each = local.vms

  name        = each.key
  node_name   = each.value.node
  vm_id       = each.value.vm_id
  description = "Wasify OS server, k3s ${each.value.role}. Managed by OpenTofu: wasify-os/infra/proxmox."
  tags        = ["wasify-os", "k3s", each.value.role]

  on_boot       = true
  started       = true
  machine       = "q35"
  bios          = "ovmf"
  scsi_hardware = "virtio-scsi-single"

  # qemu-guest-agent is in the image (vm-guest feature); OpenTofu reads the VM's IP through it.
  agent {
    enabled = true
  }

  cpu {
    cores = each.value.cores
    type  = "host"
  }

  memory {
    dedicated = floor(each.value.memory_gb * 1024)
  }

  efi_disk {
    datastore_id      = "local-lvm"
    type              = "4m"
    pre_enrolled_keys = false
  }

  # System disk from the qcow2; bootc grows the root filesystem to fill it at first boot.
  disk {
    interface    = "scsi0"
    datastore_id = "local-lvm"
    import_from  = proxmox_download_file.server_image[each.value.node].id
    size         = each.value.disk_gb
    iothread     = true
    discard      = "on"
    ssd          = true
  }

  dynamic "disk" {
    for_each = lookup(each.value, "data_disk_gb", 0) > 0 ? [each.value.data_disk_gb] : []
    content {
      interface    = "scsi1"
      datastore_id = proxmox_storage_lvmthin.hdd.id
      size         = disk.value
      iothread     = true
      discard      = "on"
      file_format  = "raw"
    }
  }

  network_device {
    bridge = "vmbr0"
    model  = "virtio"
  }

  operating_system {
    type = "l26"
  }

  serial_device {}

  initialization {
    datastore_id = "local-lvm"

    dns {
      servers = [local.gateway]
    }

    ip_config {
      ipv4 {
        address = "${each.value.ip}/24"
        gateway = local.gateway
      }
    }

    user_data_file_id = proxmox_virtual_environment_file.cloud_init[each.key].id
  }

  lifecycle {
    # A new image release must not rebuild running nodes: they update with `bootc upgrade`
    # (`just roll`). Cloud-init only runs at first boot, so later changes to it do nothing.
    ignore_changes = [
      disk[0].import_from,
      initialization[0].user_data_file_id,
    ]
  }
}
