variable "proxmox_endpoint" {
  description = "Proxmox API URL (any node of the cluster)."
  type        = string
  default     = "https://192.168.1.10:8006/"
}

variable "proxmox_insecure" {
  description = "Skip TLS checks. Leave false: trust the cluster CA in the macOS keychain instead (see README)."
  type        = bool
  default     = false
}

variable "image_release" {
  description = "GitHub release with the server qcow2, made by the disk workflow (server-disk-YYYYMMDD-N)."
  type        = string
}

variable "image_sha256" {
  description = "SHA-256 of the qcow2, from the release's .sha256 file. Optional; checked by Proxmox when set."
  type        = string
  default     = null
}

variable "ssh_public_key_file" {
  description = "Public key put on every VM for the admin user."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "tailscale_auth_key" {
  description = "Tailscale auth key (reusable, tagged tag:wasify-os); when set, every VM joins the tailnet at first boot. Pass with TF_VAR_tailscale_auth_key (in ~/.config/wasify-os/tofu.env)."
  type        = string
  default     = ""
  sensitive   = true
}
