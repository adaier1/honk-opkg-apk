Added

- One manual `Packages` workflow builds `honk-core` once and packages it three
  ways: OpenWrt `.ipk` and `.apk` for x86_64 with a `luci-app-honk` companion,
  an Ubuntu `.deb`, and a container image pushed to GitHub Container Registry.
  Each lane installs its own artifact before the run succeeds. The upstream
  `ci`, `release`, `docker`, `report`, `weekly`, `reload-benchmark` and
  `template-check` workflows are removed, so this fork packages on demand only.
