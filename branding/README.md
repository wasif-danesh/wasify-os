# Branding

The art for Wasify OS. The `branding` feature copies it into the image (phase 3 for the desktop).

| File | Use | Size |
|---|---|---|
| `logo/wasify-os-lockup-dark.svg` | The W tile + "Wasify OS", for dark backgrounds: boot splash, login screen | vector |
| `logo/wasify-os-lockup-light.svg` | The same for light backgrounds: About dialog, README, documents | vector |
| `logo/wasify-os-wordmark-dark.svg` | "Wasify OS" alone, for dark backgrounds | vector |
| `logo/wasify-os-wordmark-light.svg` | "Wasify OS" alone, for light backgrounds | vector |
| `logo/wasify-os.svg` | The icon: the Wasify AI "W" on its navy tile, for small places (launcher, taskbar, distributor logo, fastfetch) | vector |
| `logo/wasify-os-mark.svg` | The W alone, in `currentColor` (monochrome and symbolic icons) | vector |

**Which to use:** the name wherever there is room (the lockup on the boot and login screens and in
About), the icon only where words would be too small to read (under about 64 px).
| `wallpapers/wasify-dark.png` | Default desktop wallpaper, dark | 1360x768 |
| `wallpapers/wasify-light.png` | Desktop wallpaper, light | 1360x768 |
| `login/background.png` | Login screen (SDDM) background | 1360x768 |
| `boot/background.png` | Boot splash (Plymouth) background; the logo goes in the centre | 1360x768 |

Colours, from the Wasify AI app icon: navy `#1A1A2E`, periwinkle `#7C9CFF`; on white, "OS" uses
the deeper `#4F6FE8` so it reads.

## Where it came from

- The icon is the Wasify AI desktop app's icon (`apps/desktop/src-tauri/icons/icon.png` in the
  `wasify-ai` repo), redrawn by hand as SVG.
- The wordmark and lockups are made by `tools/make-wordmark.py` from Inter (SIL Open Font
  Licence): "Wasify" at weight 650, "OS" at 400, with Inter's kerning. The letters are outlines, so
  no font is needed to show them. To make them again (needs fontTools and brotli):
  `python tools/make-wordmark.py <path to Inter variable .woff2 or .ttf> .`
- The pictures were made on 2026-12-07 with the Wasify AI app's Images tool on GPT Image 2.6
  Sunburst (WaveSpeed, $0.06 each). The app makes them at its 1K setting, so they are 1360x768:
  enough for the VMs; sharp 4K versions need an upscale later.

The prompts, so a picture can be made again or varied:

- **wasify-dark:** Abstract desktop wallpaper for an operating system. Deep navy background
  (#1A1A2E). Soft, glowing ribbons of periwinkle blue light (#7C9CFF) with hints of lavender flow
  in gentle waves across the lower third, rising and falling like the bars of an audio equaliser
  blurred into smooth curves. Subtle depth, faint film grain, calm and premium. Large quiet empty
  area in the upper and centre parts for desktop icons. No text, no letters, no logos, no people.
- **wasify-light:** Abstract OS desktop wallpaper, light version. Pale cool white background with
  a faint lavender tint (#F4F5FB). Soft translucent ribbons of periwinkle blue (#7C9CFF) and a
  touch of deep navy (#1A1A2E) flow in gentle waves across the lower third, like equaliser bars
  blurred into smooth curves. Airy, calm, premium, faint grain. Empty upper area for icons. No
  text, logos or people.
- **login/background:** Background for a computer login screen. Deep navy (#1A1A2E) fading to
  near black at the edges. A wide, very soft out-of-focus glow of periwinkle blue light (#7C9CFF)
  with hints of lavender, like distant flowing ribbons seen through frosted glass, low in the
  frame. The centre is calm and dark enough for white text and a login box to read clearly.
  Minimal, premium. No text, no letters, no logos, no people.
- **boot/background:** Background for an operating system boot screen. Almost black deep navy
  (#0F0F1C to #1A1A2E), very dark and plain. A single thin, faint arc of periwinkle blue light
  (#7C9CFF) near the bottom edge, like the horizon of a wave. The centre is completely empty and
  dark for a logo. Extremely minimal. No text, no letters, no logos, no people.

Prompts in the Images tool must stay under 500 characters.
