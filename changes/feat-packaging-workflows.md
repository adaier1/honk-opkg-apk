Added

- OpenWrt packages: a manual workflow builds `honk` and `luci-app-honk` for
  x86_64 in both opkg (`.ipk`) and apk-tools v3 (`.apk`) form, and installs them
  into OpenWrt 24.10 and 25.12 rootfs images as proof.
- Ubuntu package: a manual workflow builds the static musl `honk-core` and its
  `.deb`, then installs it in an Ubuntu 24.04 container.
