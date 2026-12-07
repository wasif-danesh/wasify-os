terraform {
  required_version = ">= 1.9"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.125"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
}
