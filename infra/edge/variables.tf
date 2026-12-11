variable "proxmox_endpoint" {
  description = "Proxmox API URL (any node of the cluster)."
  type        = string
  default     = "https://192.168.1.10:8006/"
}

variable "proxmox_insecure" {
  description = "Skip TLS checks. Leave false: the cluster CA is trusted in the macOS keychain."
  type        = bool
  default     = false
}

variable "image_release" {
  description = "GitHub release with the server qcow2 (server-disk-YYYYMMDD-N)."
  type        = string
}

variable "image_sha256" {
  description = "SHA-256 of the qcow2, from the release's .sha256 file. Optional."
  type        = string
  default     = null
}

variable "ssh_public_key_file" {
  description = "Public key put on the VM for the admin user."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}
