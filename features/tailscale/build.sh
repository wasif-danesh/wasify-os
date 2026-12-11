#!/usr/bin/env bash
# Tailscale, for reaching the lab from outside the home (docs/plan.md D14, D16). Only the edge VM
# joins the tailnet (infra/edge.sh, with an auth key over SSH); the k3s nodes stay off it.
set -euo pipefail

cat > /etc/yum.repos.d/tailscale.repo <<'REPO'
[tailscale-stable]
name=Tailscale stable
baseurl=https://pkgs.tailscale.com/stable/fedora/$basearch
enabled=1
type=rpm
repo_gpgcheck=1
gpgcheck=1
gpgkey=https://pkgs.tailscale.com/stable/fedora/repo.gpg
REPO
dnf5 -y install tailscale
rm -f /etc/yum.repos.d/tailscale.repo  # updates come with new images, not dnf
systemctl enable tailscaled.service

# made at build time; tmpfiles (files/usr/lib/tmpfiles.d) makes it again at boot
rm -rf /var/cache/tailscale
