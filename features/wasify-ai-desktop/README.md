# wasify-ai-desktop

The Wasify AI desktop app, as an RPM (the one RPM allowed on the desktop: docs/plan.md D11).

- From a `desktop-linux-YYYYMMDD-N` release of [wasify-ai](https://github.com/wasif-danesh/wasify-ai/releases),
  made by its `desktop-linux-release` workflow, pinned in `release.conf` by tag and SHA-256.
- Installs `/usr/bin/wasifyai-desktop` and its menu entry. On first start the app downloads uv and Python and
  installs its engine into the person's home (`~/.local/share`), so nothing is written to `/usr`.
- The build fails if the download's SHA-256 differs or a library the app loads is missing.
- x86_64 only: the release has no arm64 `.rpm`.

To move to a newer app: run the release workflow in wasify-ai, then put its tag, `.rpm` name and SHA-256 in
`release.conf`.

Remove: delete its line from `images/desktop.features`.
