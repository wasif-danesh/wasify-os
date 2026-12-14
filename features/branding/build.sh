#!/usr/bin/env bash
# Wasify OS names in os-release, the logo as an icon, and the login message.
# ID stays "fedora" (docs/plan.md D13): tools read it to recognise the system.
set -euo pipefail

f=/usr/lib/os-release
case "$WASIFY_IMAGE" in
  server)  variant="Server";  variant_id="wasify-os-server"; image_id="wasify-os-server" ;;
  desktop) variant="Desktop"; variant_id="wasify-os";        image_id="wasify-os" ;;
  *) echo "branding: unknown image $WASIFY_IMAGE" >&2; exit 1 ;;
esac
VERSION_ID="$(. "$f"; echo "$VERSION_ID")"  # of the Fedora base (in a subshell: os-release may set IMAGE_VERSION too)
repo="https://github.com/wasif-danesh/wasify-os"

set_key() {  # set_key KEY VALUE: replace the line, or add it
  if grep -q "^$1=" "$f"; then
    sed -i "s|^$1=.*|$1=\"$2\"|" "$f"
  else
    echo "$1=\"$2\"" >> "$f"
  fi
}
set_key NAME "Wasify OS"
set_key PRETTY_NAME "Wasify OS $variant (Fedora $VERSION_ID)"
set_key VARIANT "$variant"
set_key VARIANT_ID "$variant_id"
set_key IMAGE_ID "$image_id"
set_key IMAGE_VERSION "${IMAGE_VERSION:-dev}"
set_key HOME_URL "$repo"
set_key DOCUMENTATION_URL "$repo/blob/main/docs/plan.md"
set_key SUPPORT_URL "$repo/issues"
set_key BUG_REPORT_URL "$repo/issues"
set_key LOGO "wasify-os"
sed -i '/^REDHAT_/d' "$f"  # Red Hat bug tracker fields point at Fedora's, not ours

# The icon named by LOGO
install -Dm0644 "$WASIFY_CTX/branding/logo/wasify-os.svg" /usr/share/pixmaps/wasify-os.svg
install -Dm0644 "$WASIFY_CTX/branding/logo/wasify-os.svg" /usr/share/icons/hicolor/scalable/apps/wasify-os.svg

# The login message (pam_motd reads /usr/lib/motd.d)
cat > /usr/lib/motd.d/10-wasify <<EOF

  Wasify OS $variant  ·  image ${IMAGE_VERSION:-dev}  ·  Fedora $VERSION_ID
  Features: cat /usr/lib/wasify/features    Updates: bootc status

EOF

# The desktop's look: Aurora's names and logos replaced where a person sees them (rule 9).
if [ "$WASIFY_IMAGE" = desktop ]; then
  bash "$WASIFY_CTX/features/branding/desktop.sh"
fi
