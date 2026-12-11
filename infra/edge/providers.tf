# The API token comes from the environment (PROXMOX_VE_API_TOKEN in ~/.config/wasify-os/tofu.env).
# The cloud-init file is copied over SSH as root, with the keys in your ssh-agent.
provider "proxmox" {
  endpoint = var.proxmox_endpoint
  insecure = var.proxmox_insecure

  ssh {
    agent    = true
    username = "root"

    dynamic "node" {
      for_each = local.proxmox_nodes
      content {
        name    = node.key
        address = node.value
      }
    }
  }
}
