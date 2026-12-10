#!/usr/bin/env bash
# Make the place the cluster's backups go (infra/cluster/apps/backup.yaml): a folder on pve03's SSD,
# reached over SFTP by a user that can do nothing else. Safe to run twice.
#
# On pve03 (as root, over the SSH this Mac already has):
#   user wasify-backup        no password, no shell; SFTP only, locked into /srv/wasify-backup
#   /srv/wasify-backup/restic the restic repository (encrypted by restic before it leaves the cluster)
#   sshd_config               a Match block for that user, checked with sshd -t before sshd is reloaded
# On this Mac (0600, never in a repo):
#   ~/.config/wasify-os/backup_ed25519      the key the backup job signs in with
#   ~/.config/wasify-os/backup_known_hosts  pve03's host key, read over root SSH (not a scan)
# infra/secrets.sh puts both into the Secret backup/restic.
#
# Usage: infra/backup-target.sh   (or: just backup-target)
set -euo pipefail

HOST="${BACKUP_HOST:-192.168.1.12}" # pve03: the most free SSD space, not pve01 (where the data lives)
DIR="${WASIFY_CONFIG_DIR:-$HOME/.config/wasify-os}"
KEY="$DIR/backup_ed25519"
KNOWN="$DIR/backup_known_hosts"

umask 077
mkdir -p "$DIR"
if [ ! -f "$KEY" ]; then
  ssh-keygen -q -t ed25519 -N "" -C "wasify-os backup job" -f "$KEY"
  echo "Made $KEY"
fi

echo "$HOST $(ssh -o BatchMode=yes "root@$HOST" cat /etc/ssh/ssh_host_ed25519_key.pub | cut -d' ' -f1,2)" >"$KNOWN.tmp"
mv "$KNOWN.tmp" "$KNOWN"

# The script below runs as root on pve03; only the public key is passed in.
ssh -o BatchMode=yes "root@$HOST" "PUB='$(cut -d' ' -f1,2 "$KEY.pub")' bash -s" <<'REMOTE'
set -euo pipefail
user=wasify-backup root=/srv/wasify-backup
id "$user" >/dev/null 2>&1 || useradd --system --home-dir /var/lib/$user --create-home --shell /usr/sbin/nologin "$user"
passwd -l "$user" >/dev/null 2>&1 || true

# The chroot must be root's and not writable by others; the repository inside is the user's.
install -d -o root -g root -m 755 "$root"
install -d -o "$user" -g "$user" -m 700 "$root/restic"

install -d -o "$user" -g "$user" -m 700 /var/lib/$user/.ssh
echo "restrict $PUB wasify-os backup job" >/var/lib/$user/.ssh/authorized_keys
chown "$user:$user" /var/lib/$user/.ssh/authorized_keys
chmod 600 /var/lib/$user/.ssh/authorized_keys

# Appended at the end of sshd_config (a Match block in sshd_config.d would catch what follows the Include).
cfg=/etc/ssh/sshd_config
if ! grep -q '^# wasify-os backup' "$cfg"; then
  cp "$cfg" "$cfg.wasify-os.bak"
  cat >>"$cfg" <<EOF

# wasify-os backup: the cluster's backup job, SFTP into $root only (wasify-os infra/backup-target.sh)
Match User $user
	ChrootDirectory $root
	ForceCommand internal-sftp
	AllowTcpForwarding no
	AllowAgentForwarding no
	X11Forwarding no
	PermitTTY no
	PasswordAuthentication no
EOF
  if ! sshd -t; then
    mv "$cfg.wasify-os.bak" "$cfg"
    echo "sshd -t failed; sshd_config put back" >&2
    exit 1
  fi
  systemctl reload ssh
  echo "pve03: sshd allows $user (SFTP only)"
else
  echo "pve03: sshd already allows $user"
fi
echo "pve03: $root/restic ready ($(df -h --output=avail $root | tail -1 | tr -d ' ') free)"
REMOTE

# Prove the user gets SFTP into its folder and nothing else.
sftp_out=$(echo "ls -la /" | sftp -q -b - -i "$KEY" -o IdentitiesOnly=yes -o UserKnownHostsFile="$KNOWN" -o StrictHostKeyChecking=yes "wasify-backup@$HOST" 2>&1)
echo "$sftp_out" | grep -q restic && echo "wasify-backup@$HOST: SFTP works, sees only /restic"
if ssh -i "$KEY" -o IdentitiesOnly=yes -o UserKnownHostsFile="$KNOWN" -o StrictHostKeyChecking=yes -o BatchMode=yes "wasify-backup@$HOST" id >/dev/null 2>&1; then
  echo "wasify-backup@$HOST can run commands: it must not" >&2
  exit 1
fi
echo "wasify-backup@$HOST: no shell, as it should be"
