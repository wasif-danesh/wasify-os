#!/usr/bin/env bash
# k3s, pinned (version.conf), in /usr/bin; its SELinux policy; units for both roles, both off.
# cloud-init turns on the one this VM needs (k3s.service or k3s-agent.service) in phase 2.
set -euo pipefail
here="$WASIFY_CTX/features/k3s"
. "$here/version.conf"

case "${TARGETARCH:-amd64}" in
  amd64) bin=k3s;       sum="$K3S_SHA256_AMD64" ;;
  arm64) bin=k3s-arm64; sum="$K3S_SHA256_ARM64" ;;
  *) echo "k3s: no build for ${TARGETARCH}" >&2; exit 1 ;;
esac
curl -fsSL --retry 3 -o /tmp/k3s \
  "https://github.com/k3s-io/k3s/releases/download/${K3S_VERSION//+/%2B}/$bin"
echo "$sum  /tmp/k3s" | sha256sum -c -
install -m0755 /tmp/k3s /usr/bin/k3s
rm -f /tmp/k3s
for tool in kubectl crictl ctr; do ln -sf k3s "/usr/bin/$tool"; done

# SELinux policy for k3s, from Rancher's signed repo (stable channel, built for CoreOS/Fedora).
cat > /etc/yum.repos.d/rancher-k3s-common.repo <<'REPO'
[rancher-k3s-common-stable]
name=Rancher k3s common (stable)
baseurl=https://rpm.rancher.io/k3s/stable/common/coreos/noarch
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://rpm.rancher.io/public.key
REPO
dnf5 -y install k3s-selinux
rm -f /etc/yum.repos.d/rancher-k3s-common.repo  # updates come with new images, not dnf

# Nodes update one at a time under our control (`just roll`), never all at once on a timer.
systemctl mask bootc-fetch-apply-updates.timer

k3s --version | head -1
