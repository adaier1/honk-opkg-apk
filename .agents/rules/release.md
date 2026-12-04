### CI / packaging

This fork keeps one workflow, `.github/workflows/packages.yml`. The upstream `ci.yml`, `release.yml`, `docker.yml`, `report.yml`, `weekly.yml`, `reload-benchmark.yml` and `template-check.yml` were deleted; `git log -- .github/workflows` still carries them, and the release conventions they encoded do not apply here. Nothing runs on push or pull request: every build is a manual `workflow_dispatch`.

Inputs: `tag` (required; `prepare` strips whitespace, prepends `v` when missing and rejects anything that is not `vMAJOR.MINOR.PATCH[-suffix]`, because a stray space otherwise breaks apk, docker and the release tag in three unrelated ways), `pkgrel` (`N` in `-N` for opkg, `N` in `-rN` for apk), `variant` (`full`, `clash-api`, `native-api`), `publish_image`, `rootfs_test`.

Jobs: `prepare` resolves the version once, `ebpf` builds the object, `binary` compiles `honk-core` for `x86_64-unknown-linux-musl` with `ci/build-musl.sh` (static, `readelf` zero-`INTERP` gate), and two lanes consume that single artifact, followed by `release` which attaches every file to a GitHub Release for that tag:

- `openwrt` runs `openwrt/build-packages.sh`, which stages `honk` with the procd init script, `/etc/config/honk`, a starter `config.dae` and `luci-app-honk`, then writes both formats through `openwrt/build-ipk.sh` and `openwrt/build-apk.sh` and checks them with `openwrt/verify-packages.sh`. It installs both into `openwrt/rootfs` 24.10 (`opkg`) and 25.12 (`apk`, `--repositories-file /dev/null` keeps it offline, `--force-broken-world` installs `luci-app-honk` without the absent `luci-base`).
- `release` downloads the two lane artifacts, replaces their per-lane checksum files (`SHA256SUMS-openwrt`, `SHA256SUMS-docker`) with one merged `SHA256SUMS`, and creates or updates the release for the tag: assets are uploaded individually, never as a bundle. Re-running a tag replaces the assets and leaves hand-edited notes alone; a `-suffix` tag publishes as a prerelease. The lane artifacts still exist on the run page, but only as transport between jobs.
- `image` runs `ci/build-image.sh`, which stages the binary, `install/docker.dae` and the pinned geodata, builds `ci/image.Dockerfile`, runs `--version` inside the image, exports a tarball and pushes `ghcr.io/<owner>/<repo>:<version>` (plus `latest` for a release version) when `publish_image` is set.

Format invariants worth keeping:

- The OpenWrt `.ipk` is the outer-tar.gz layout `ipk-build` writes (`./debian-binary`, `./data.tar.gz`, `./control.tar.gz`), not Debian's `ar` container, which the libarchive-based opkg rejects as malformed.
- The `.apk` comes from apk-tools v3 `apk mkpkg`, run natively when the host is root with apk 3 and otherwise inside the digest-pinned `alpine:3.23`; the `/lib/apk/packages` file list and conffile hashes travel inside the payload, as `include/package-ipkg.mk` does.
- OpenWrt packages are unsigned: `opkg install` needs no signature, `apk` needs `--allow-untrusted`.
- `.github/ci/build-packages.sh` reads `NFPM_ARCHES` and `NFPM_TARGETS` to narrow its loops; leaving both unset still packages every architecture and format. Its doona walk only covers directories that exist, so lean variants package too.
- `install/nfpm.yaml` is unchanged: package `honk-core`, unit `honk-core.service`, `config.dae` as `/etc/honk/example.dae`.
- The image built here uses the local binary; the root `Dockerfile` is the consumer-facing one and downloads a published upstream archive.

Version mapping: tag `v0.1.0-beta.4` becomes `0.1.0~beta.4-1` for opkg and deb and `0.1.0_beta4-r1` for apk, so a prerelease sorts below its release in each package manager.
