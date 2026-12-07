# The API token comes from the environment, never from a file in the repo:
#   export PROXMOX_VE_API_TOKEN='tofu@pve!tofu=<secret>'
# Snippets (the cloud-init files) are copied over SSH as root, with the keys in your ssh-agent.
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
