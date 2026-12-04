### CI / packaging

This fork keeps one workflow, `.github/workflows/packages.yml`. The upstream `ci.yml`, `release.yml`, `docker.yml`, `report.yml`, `weekly.yml`, `reload-benchmark.yml` and `template-check.yml` were deleted; `git log -- .github/workflows` still carries them, and the release conventions they encoded do not apply here. Nothing runs on push or pull request: every build is a manual `workflow_dispatch`.

Inputs: `tag` (defaults to `[workspace.package] version` in `Cargo.toml`), `pkgrel` (`N` in `-N` for opkg and deb, `N` in `-rN` for apk), `variant` (`full`, `clash-api`, `native-api`), `publish_image`, `rootfs_test`.

Jobs: `prepare` resolves the version once, `ebpf` builds the object, `binary` compiles `honk-core` for `x86_64-unknown-linux-musl` with `ci/build-musl.sh` (static, `readelf` zero-`INTERP` gate), and three lanes consume that single artifact:

- `openwrt` runs `openwrt/build-packages.sh`, which stages `honk` with the procd init script, `/etc/config/honk`, a starter `config.dae` and `luci-app-honk`, then writes both formats through `openwrt/build-ipk.sh` and `openwrt/build-apk.sh` and checks them with `openwrt/verify-packages.sh`. It installs both into `openwrt/rootfs` 24.10 (`opkg`) and 25.12 (`apk`, `--repositories-file /dev/null` keeps it offline, `--force-broken-world` installs `luci-app-honk` without the absent `luci-base`).
- `ubuntu` reassembles the release archive layout `.github/ci/build-packages.sh` expects, then runs it with `NFPM_ARCHES=x86_64 NFPM_TARGETS=deb` against `install/nfpm.yaml`, and installs the result in `ubuntu:24.04` with `dpkg`.
- `image` runs `ci/build-image.sh`, which stages the binary, `install/docker.dae` and the pinned geodata, builds `ci/image.Dockerfile`, runs `--version` inside the image, exports a tarball and pushes `ghcr.io/<owner>/<repo>:<version>` (plus `latest` for a release version) when `publish_image` is set.

Format invariants worth keeping:

- The OpenWrt `.ipk` is the outer-tar.gz layout `ipk-build` writes (`./debian-binary`, `./data.tar.gz`, `./control.tar.gz`), not Debian's `ar` container, which the libarchive-based opkg rejects as malformed.
- The `.apk` comes from apk-tools v3 `apk mkpkg`, run natively when the host is root with apk 3 and otherwise inside the digest-pinned `alpine:3.23`; the `/lib/apk/packages` file list and conffile hashes travel inside the payload, as `include/package-ipkg.mk` does.
- OpenWrt packages are unsigned: `opkg install` needs no signature, `apk` needs `--allow-untrusted`.
- `.github/ci/build-packages.sh` reads `NFPM_ARCHES` and `NFPM_TARGETS` to narrow its loops; leaving both unset still packages every architecture and format. Its doona walk only covers directories that exist, so lean variants package too.
- `install/nfpm.yaml` is unchanged: package `honk-core`, unit `honk-core.service`, `config.dae` as `/etc/honk/example.dae`.
- The image built here uses the local binary; the root `Dockerfile` is the consumer-facing one and downloads a published upstream archive.

Version mapping: tag `v0.1.0-beta.4` becomes `0.1.0~beta.4-1` for opkg and deb and `0.1.0_beta4-r1` for apk, so a prerelease sorts below its release in each package manager.
