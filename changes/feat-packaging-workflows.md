Added

- One manual `Packages` workflow takes a release tag, builds `honk-core` once
  and packages it three ways: OpenWrt `.ipk` and `.apk` for x86_64 with a
  `luci-app-honk` companion, an Ubuntu `.deb`, and a container image pushed to
  GitHub Container Registry. Each lane installs its own artifact before the run
  succeeds, then every file is attached to a GitHub Release for that tag as an
  individual asset, alongside the apk signing public key and one `SHA256SUMS`.
- Artefacts are named `<project>-<tag>-<platform>-<arch>.<ext>`, for example
  `honk-v0.1.0-beta.7-openwrt-apk-x86_64.apk`. The tag appears verbatim while
  package metadata keeps each manager's own spelling.
- The upstream `ci`, `release`, `docker`, `report`, `weekly`,
  `reload-benchmark` and `template-check` workflows are removed, so this fork
  packages on demand only.
