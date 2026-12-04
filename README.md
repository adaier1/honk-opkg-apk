<div align="center">

# honk

**OpenWrt packages and a container image for [honk](https://github.com/daeuniverse/honk), an experimental transparent-proxy engine for Linux.**

[Releases](https://github.com/adaier1/honk-opkg-apk/releases) / [Upstream documentation](https://daeuniverse.org/honk/)

English / [简体中文](README.zh.md)

</div>

Two install paths: OpenWrt packages (opkg for 24.10, apk for 25.12 and newer) and Docker Compose. Every path needs Linux 6.12+ with raw BTF; anything older will refuse to start.

## OpenWrt

Each release carries both formats, so pick the one your firmware uses:

| Firmware | Package manager | Files |
| --- | --- | --- |
| OpenWrt 24.10 | opkg | `honk-<tag>-openwrt-opkg-x86_64.ipk`, `luci-app-honk-<tag>-openwrt-opkg-all.ipk` |
| OpenWrt 25.12+ | apk | `honk-<tag>-openwrt-apk-x86_64.apk`, `luci-app-honk-<tag>-openwrt-apk-noarch.apk` |

`honk` is the engine, the procd service and `/etc/honk/config.dae`; `luci-app-honk` adds the LuCI page. Install both unless you only want the CLI.

### apk (25.12+)

The `.apk` files are signed. Import the public key once on each router, then any of them installs without flags — including from LuCI:

```sh
wget -O /etc/apk/keys/honk-apk.pem \
  https://github.com/adaier1/honk-opkg-apk/releases/download/<tag>/honk-apk-public.pem

apk add ./honk-<tag>-openwrt-apk-x86_64.apk ./luci-app-honk-<tag>-openwrt-apk-noarch.apk
```

Or upload both files in **System → Package Manager**, which skips the key step only if the key is already in place.

### opkg (24.10)

```sh
opkg install ./honk-<tag>-openwrt-opkg-x86_64.ipk ./luci-app-honk-<tag>-openwrt-opkg-all.ipk
```

### First start

Installation never starts the service, so a misconfiguration cannot cut your own access:

```sh
/etc/init.d/honk enable
/etc/init.d/honk start
```

Edit `/etc/honk/config.dae` first, or use **Services → honk** in LuCI, which has a status page, a log view and an editor for that file. The shipped file routes everything directly; replace it with your own nodes and routing rules.

```sh
/etc/init.d/honk reload    # after editing the configuration
/etc/init.d/honk stop      # or: stop before removing the package
```

## Docker Compose

The image is `ghcr.io/adaier1/honk-opkg-apk:<tag>`, published to GitHub Container Registry. It carries the static `honk-core`, the pinned geosite/geoip data and `iproute2`/`nftables`.

Save this as `docker-compose.yml` — every value is inline, there is no `.env`:

```yaml
services:
  honk:
    image: ghcr.io/adaier1/honk-opkg-apk:0.1.0-beta.7
    container_name: honk
    restart: unless-stopped
    privileged: true
    network_mode: host
    pid: host
    volumes:
      - /etc/honk:/etc/honk
      - /var/lib/honk:/var/lib/honk
      - /sys:/sys
      - /run/honk-core.lock:/run/honk-core.lock
```

`privileged`, `network_mode: host` and the `/sys` mount are required: honk attaches eBPF programs to the host's interfaces, so it cannot live in its own network namespace.

Before the first start, create the lock file and the state directory. Compose would otherwise create a *directory* at the lock path and honk would refuse to run:

```sh
sudo touch /run/honk-core.lock     # no truncation; recreate it after every reboot
sudo mkdir -p /var/lib/honk /etc/honk
docker compose up -d
docker compose logs -f
```

`/run` is a tmpfs, so the lock file is gone after a reboot — create it again before the container starts, for example from a systemd unit or a `tmpfiles.d` entry:

```sh
echo 'f /run/honk-core.lock 0600 root root -' | sudo tee /etc/tmpfiles.d/honk.conf
```

The image ships a direct-only configuration at `/etc/honk/config.dae`. Put your own file at the same path on the host (the mount above already points there) and run `docker compose restart` to apply it. The image ships no editor and no web UI.

## Notes

- Only one instance per host. Native and container instances contend for the same interface names, BPF pins and `/run/honk-core.lock`.
- `honk` and `dae` cannot run at the same time; both attach to the same interfaces.
- Upgrade by installing the newer package over the old one, or by changing the image tag and running `docker compose up -d`.
- Checksums for every asset are in `SHA256SUMS` on the release page.

## License

[GPL-3.0-only](LICENSE).
