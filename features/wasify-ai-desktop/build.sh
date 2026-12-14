#!/usr/bin/env bash
# The Wasify AI desktop app, installed from the .rpm of a wasify-ai release (docs/plan.md D11), pinned in release.conf
# by tag and SHA-256. The app keeps its engine and data in the person's home, so /usr stays read-only.
set -euo pipefail

. "$WASIFY_CTX/features/wasify-ai-desktop/release.conf"
[ "${TARGETARCH:-amd64}" = amd64 ] || { echo "wasify-ai-desktop: only an x86_64 .rpm is released (TARGETARCH=$TARGETARCH)" >&2; exit 1; }

rpm_file="/tmp/$RPM"
curl -fsSL --retry 3 -o "$rpm_file" "https://github.com/wasif-danesh/wasify-ai/releases/download/$RELEASE/$RPM"
echo "$SHA256  $rpm_file" | sha256sum -c -
dnf5 -y install "$rpm_file"
rm -f "$rpm_file"

# Every library the app loads must be there (the .rpm's Requires bring webkit2gtk4.1, gtk3 and alsa-lib).
missing="$(ldd /usr/bin/wasifyai-desktop | grep 'not found' || true)"
[ -z "$missing" ] || { echo "wasify-ai-desktop: missing libraries:"; echo "$missing"; exit 1; } >&2

# A favourite in the launcher, when the desktop's KDE profile has a favourites list
fav=/usr/share/kde-settings/kde-profile/default/xdg/kicker-extra-favoritesrc
entry=""  # the app's menu entry (its name has a space: "Wasify AI.desktop")
for f in /usr/share/applications/*.desktop; do
  if grep -q '^Exec=wasifyai-desktop' "$f"; then entry="$(basename "$f")"; break; fi
done
if [ -f "$fav" ] && [ -n "$entry" ] && ! grep -q "$entry" "$fav"; then
  sed -i "s|^Prepend=preferred://browser;|Prepend=preferred://browser;$entry;|" "$fav"
fi
