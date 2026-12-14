# flatpaks

The desktop's apps, as Flatpaks from Flathub (docs/plan.md D11): a list in
`/usr/share/flatpak/preinstall.d/wasify.preinstall`. Flatpak's own `flatpak-preinstall.service`
installs what is listed on the first boot with a network, and again after an update adds an app.

| App | Flatpak |
|---|---|
| Firefox | `org.mozilla.firefox` (the launcher's browser favourite; Aurora only offers it through `ujust`) |
| ONLYOFFICE | `org.onlyoffice.desktopeditors` (replaced LibreOffice, owner 2026-12-14) |
| VLC | `org.videolan.VLC` |

Aurora's own list (`bazaar.preinstall`: the Bazaar app store, and `hwe.preinstall`: hardware runtimes) stays.

- Add an app: a `[Flatpak Preinstall <app id>]` section with `Branch=stable`.
- Taking an app off the list does not uninstall it from a machine that has it.
- Desktop only. Remove: delete its line from `images/desktop.features`.
