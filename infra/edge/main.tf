# wasify-edge: the one machine on the tailnet; it carries the home LAN to it (docs/plan.md D16).
# Its own folder and state, so the cluster's commands (just up, down, rebuild) never touch it.
# The Wasify OS server image with k3s left off (its units stay disabled without a k3s config).
# Joining the tailnet is not done here: infra/edge.sh does it over SSH, so the key is never in
# the state or a cloud-init file.

locals {
  name    = "wasify-edge"
  node    = "pve02"
  vm_id   = 119
  ip      = "192.168.1.19"
  gateway = "192.168.1.1"

  proxmox_nodes = { pve02 = "192.168.1.11" }
}

resource "proxmox_download_file" "image" {
  node_name          = local.node
  datastore_id       = "local"
  content_type       = "import"
  file_name          = "wasify-edge-${var.image_release}.qcow2"
  url                = "https://github.com/wasif-danesh/wasify-os/releases/download/${var.image_release}/wasify-os-server.qcow2"
  checksum           = var.image_sha256
  checksum_algorithm = var.image_sha256 == null ? null : "sha256"
  overwrite          = false
}

resource "proxmox_virtual_environment_file" "cloud_init" {
  node_name    = local.node
  datastore_id = "local"
  content_type = "snippets"

  source_raw {
    file_name = "${local.name}.cloud-init.yaml"
    data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
      hostname       = local.name
      ssh_public_key = trimspace(file(pathexpand(var.ssh_public_key_file)))
    })
  }
}

resource "proxmox_virtual_environment_vm" "edge" {
  name        = local.name
  node_name   = local.node
  vm_id       = local.vm_id
  description = "Wasify OS edge: the tailnet's way into the home LAN. Managed by OpenTofu: wasify-os/infra/edge."
  tags        = ["wasify-os", "edge"]

  on_boot       = true
  started       = true
  machine       = "q35"
  bios          = "ovmf"
  scsi_hardware = "virtio-scsi-single"

  agent {
    enabled = true
  }

  cpu {
    cores = 2
    type  = "host"
  }

  memory {
    dedicated = 2048
  }

  efi_disk {
    datastore_id      = "local-lvm"
    type              = "4m"
    pre_enrolled_keys = false
  }

  # The image's virtual size is 21.5 GiB, so the disk cannot be smaller.
  disk {
    interface    = "scsi0"
    datastore_id = "local-lvm"
    import_from  = proxmox_download_file.image.id
    size         = 24
    iothread     = true
    discard      = "on"
    ssd          = true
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
        address = "${local.ip}/24"
        gateway = local.gateway
      }
    }

    user_data_file_id = proxmox_virtual_environment_file.cloud_init.id
  }

  lifecycle {
    # Updates come with `sudo bootc upgrade`, not a new VM; cloud-init only runs at first boot.
    ignore_changes = [
      disk[0].import_from,
      initialization[0].user_data_file_id,
    ]
  }
}
