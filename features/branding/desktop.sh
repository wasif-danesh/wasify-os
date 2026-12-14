#!/usr/bin/env bash
# Desktop branding over Aurora: os-release leftovers, logos, wallpapers, the KDE look-and-feel and splash,
# About, the lock and login screens, the boot splash, the terminal greeting and Aurora's menu entries.
# Upstream files are never edited in place by hand: this script, in our layer, overrides them (rule 8).
set -euo pipefail

art="$WASIFY_CTX/branding"
repo="https://github.com/wasif-danesh/wasify-os"

# --- os-release: ID back to fedora (rule 9, D13); Aurora's own fields go
f=/usr/lib/os-release
sed -i -e 's|^ID=.*|ID=fedora|' -e 's|^DEFAULT_HOSTNAME=.*|DEFAULT_HOSTNAME="wasify-os"|' \
  -e 's|^VERSION=.*|VERSION="'"${IMAGE_VERSION:-dev}"'"|' \
  -e 's|^CPE_NAME=.*|CPE_NAME="cpe:/o:wasify:wasify-os"|' \
  -e '/^VERSION_CODENAME=/d' -e '/^OSTREE_VERSION=/d' -e '/^RELEASE_TYPE=/d' -e '/^BUILD_ID=/d' "$f"
grep -q '^ID_LIKE=' "$f" || echo 'ID_LIKE="fedora"' >> "$f"

# Where the image comes from, for Aurora's update and greeting scripts
cat > /usr/share/ublue-os/image-info.json <<JSON
{
  "image-name": "wasify-os",
  "image-flavor": "main",
  "image-vendor": "wasif-danesh",
  "image-ref": "ostree-unverified-registry:ghcr.io/wasif-danesh/wasify-os",
  "image-tag": "latest",
  "base-image-name": "aurora",
  "fedora-version": "$(. "$f"; echo "$VERSION_ID")"
}
JSON

# --- logos: the distributor logo (About, the launcher) and the icon themes
install -Dm0644 "$art/png/wasify-os-256.png" /usr/share/pixmaps/system-logo.png
install -Dm0644 "$art/png/wasify-os-256.png" /usr/share/pixmaps/system-logo-white.png
install -Dm0644 "$art/png/wasify-os-256.png" /usr/share/pixmaps/wasify-os.png
for name in start-here-kde start-here-kde-plasma start-here distributor-logo; do
  install -Dm0644 "$art/logo/wasify-os.svg" "/usr/share/icons/hicolor/scalable/apps/$name.svg"
done
for theme in breeze breeze-dark; do  # the launcher button reads Breeze's start-here icon first
  for name in start-here-kde start-here-kde-plasma; do
    for size in 16 22 24 32 48 64; do
      d="/usr/share/icons/$theme/places/$size"
      [ -d "$d" ] && install -Dm0644 "$art/logo/wasify-os.svg" "$d/$name.svg"
    done
  done
done
rm -f /usr/share/pixmaps/aurora-banner.svg

# --- wallpapers, as Plasma wallpaper packages
wallpaper() {  # wallpaper ID NAME LIGHT DARK
  local d="/usr/share/wallpapers/$1"
  install -Dm0644 "$art/$3" "$d/contents/images/1360x768.png"
  install -Dm0644 "$art/$4" "$d/contents/images_dark/1360x768.png"
  cat > "$d/metadata.json" <<JSON
{ "KPlugin": { "Id": "$1", "Name": "$2", "Authors": [ { "Name": "Wasify OS" } ], "License": "MIT" } }
JSON
}
wallpaper Wasify "Wasify" wallpapers/wasify-light.png wallpapers/wasify-dark.png
wallpaper WasifyLogin "Wasify login" login/background.png login/background.png
ln -sfn Wasify /usr/share/wallpapers/Default
for n in default default-dark; do
  ln -sfn ../wallpapers/Wasify/contents/images_dark/1360x768.png "/usr/share/backgrounds/$n.png"
  rm -f "/usr/share/backgrounds/$n.jxl"
done

# --- our look-and-feel: Aurora's (a Breeze Dark variant) under our name, with our splash logo and wallpaper
lnf=/usr/share/plasma/look-and-feel
src="$lnf/dev.getaurora.aurora.desktop"
dst="$lnf/os.wasify.desktop"
rm -rf "$dst"
cp -a "$src" "$dst"
cat > "$dst/metadata.json" <<'JSON'
{
    "KPackageStructure": "Plasma/LookAndFeel",
    "KPlugin": {
        "Authors": [ { "Name": "Wasify OS" } ],
        "Description": "Wasify OS: Breeze Dark with the Wasify wallpaper and splash",
        "Id": "os.wasify.desktop",
        "License": "GPLv2+",
        "Name": "Wasify OS",
        "Version": "1",
        "Website": "https://github.com/wasif-danesh/wasify-os"
    },
    "X-Plasma-MainScript": "defaults",
    "X-Plasma-RootContainmentLayout": "org.kde.plasma.desktop-layout.js"
}
JSON
sed -i 's|^Theme=.*|Theme=os.wasify.desktop|' "$dst/contents/defaults"
rm -f "$dst/contents/splash/images/aurora_logo.svgz"
install -m0644 "$art/logo/wasify-os-lockup-dark.svg" "$dst/contents/splash/images/wasify-os.svg"
sed -i 's|images/aurora_logo.svgz|images/wasify-os.svg|' "$dst/contents/splash/Splash.qml"
grep -q 'images/wasify-os.svg' "$dst/contents/splash/Splash.qml" || { echo "branding: Aurora's splash changed; the logo line was not found" >&2; exit 1; }
sed -i 's|/usr/share/backgrounds/default.jxl|/usr/share/wallpapers/Wasify/|' "$dst/contents/plasmoidsetupscripts/org.kde.plasma.folder.js"
rm -rf "$dst/contents/previews"  # pictures of Aurora's desktop

# --- KDE's defaults for every new user (Fedora's kde-settings profile, which Aurora fills in)
k=/usr/share/kde-settings/kde-profile/default/xdg
sed -i 's|^LookAndFeelPackage=.*|LookAndFeelPackage=os.wasify.desktop|' "$k/kdeglobals"
printf '[KSplash]\nTheme=os.wasify.desktop\n' > "$k/ksplashrc"
cat > "$k/kcm-about-distrorc" <<EOT
[General]
LogoPath=/usr/share/pixmaps/wasify-os.png
Name=Wasify OS
Website=$repo
EOT
cat > "$k/kscreenlockerrc" <<'EOT'
[Greeter]
WallpaperPlugin=org.kde.image

[Greeter][Wallpaper][org.kde.image][General]
Image=file:///usr/share/wallpapers/WasifyLogin/
PreviewImage=file:///usr/share/wallpapers/WasifyLogin/
EOT
# The launcher's favourites: Aurora's documentation entry out
sed -i -e 's|dev.getaurora.aurora-docs.desktop;||' "$k/kicker-extra-favoritesrc"

# --- the login screen (Plasma Login Manager), vendor defaults
install -Dm0644 /dev/stdin /usr/lib/plasmalogin/plasmalogin.conf.d/50-wasify.conf <<'EOT'
[Greeter]
WallpaperPluginId=org.kde.image

[Greeter][Wallpaper][org.kde.image][General]
Image=file:///usr/share/wallpapers/WasifyLogin/
EOT

# --- Plasma's welcome app: Aurora's donation page out; its words name Aurora
rm -f /usr/share/plasma/plasma-welcome/extra-pages/02-Donate.qml
grep -rl 'Aurora' /usr/share/plasma/plasma-welcome 2>/dev/null | xargs -r sed -i 's/Aurora/Wasify OS/g'

# --- Aurora's menu entries that lead to Aurora's community and documentation
for app in dev.getaurora.discussions dev.getaurora.documentation dev.getaurora.offline-docs; do
  f="/usr/share/applications/$app.desktop"
  [ -f "$f" ] && { sed -i '/^NoDisplay=/d' "$f"; sed -i '/^\[Desktop Entry\]/a NoDisplay=true' "$f"; }
done
sed -i 's/Aurora/Wasify OS/g' /usr/share/applications/dev.getaurora.system-update.desktop
[ -f /usr/share/applications/kcm_ublue.desktop ] && sed -i 's/^Name=Aurora Preferences/Name=System Preferences/' /usr/share/applications/kcm_ublue.desktop

# --- the terminal greeting and fastfetch
cat > /usr/share/ublue-os/motd/template.md <<'EOT'
# Welcome to Wasify OS

`${MOTD_IMAGE_NAME}:${MOTD_IMAGE_TAG}`

|  Command | Description |
| ------- | ----------- |
| `bootc status` | Which image this is, and the next one |
| `cat /usr/lib/wasify/features` | The features of this image |
| `ujust toggle-user-motd` | Toggle this banner on/off |

- [Wasify OS](https://github.com/wasif-danesh/wasify-os)
EOT
rm -f /usr/share/ublue-os/motd/tips/*.md  # Aurora's tips point at Aurora's pages
printf '\n  W  Wasify OS\n\n' > /usr/share/ublue-os/aurora-ascii-logo.txt

# --- the boot splash: our own Plymouth theme (the spinner's script, our logo and colours)
pt=/usr/share/plymouth/themes
rm -rf "$pt/wasify"
cp -a "$pt/spinner" "$pt/wasify"
mv "$pt/wasify/spinner.plymouth" "$pt/wasify/wasify.plymouth"
sed -i -e 's|^Name=.*|Name=Wasify OS|' -e 's|^Description=.*|Description=Wasify OS boot splash|' \
  -e 's|/themes/spinner|/themes/wasify|g' "$pt/wasify/wasify.plymouth"
install -m0644 "$art/png/wasify-os-lockup-dark-480.png" "$pt/wasify/watermark.png"
grep -q '^BackgroundStartColor' "$pt/wasify/wasify.plymouth" || sed -i '/^\[two-step\]/a BackgroundStartColor=0x0f0f1c\nBackgroundEndColor=0x1a1a2e' "$pt/wasify/wasify.plymouth"
sed -i -e 's|^BackgroundStartColor=.*|BackgroundStartColor=0x0f0f1c|' -e 's|^BackgroundEndColor=.*|BackgroundEndColor=0x1a1a2e|' \
  -e 's|^WatermarkVerticalAlignment=.*|WatermarkVerticalAlignment=.5|' "$pt/wasify/wasify.plymouth"
mkdir -p /etc/plymouth
printf '[Daemon]\nTheme=wasify\n' > /etc/plymouth/plymouthd.conf
# The splash lives in the initramfs: make it again with the new theme
kver="$(ls /usr/lib/modules | head -1)"
# (/root links to /var/roothome, which only exists on a running machine; dracut copies it)
made_roothome=; [ -e /var/roothome ] || { mkdir -p /var/roothome; made_roothome=1; }
dracut --no-hostonly --kver "$kver" --reproducible --zstd -f "/usr/lib/modules/$kver/initramfs.img" 2>&1 | grep -v 'dev/log' || true
[ -z "$made_roothome" ] || rm -rf /var/roothome
contents="$(lsinitrd "/usr/lib/modules/$kver/initramfs.img")"  # (not piped into grep -q: pipefail and SIGPIPE)
grep -q 'themes/wasify/watermark.png' <<<"$contents" || { echo "branding: the boot splash is not in the initramfs" >&2; exit 1; }

echo "branding: desktop done"
