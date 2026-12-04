<div align="center">

# honk

**面向 [honk](https://github.com/daeuniverse/honk) 的 OpenWrt 软件包与容器镜像**——honk 是一个实验性的 Linux 透明代理引擎。

[Releases](https://github.com/adaier1/honk-opkg-apk/releases) / [上游文档](https://daeuniverse.org/honk/)

[English](README.md) / 简体中文

</div>

两种安装方式：OpenWrt 软件包（24.10 用 opkg，25.12 及以后用 apk）和 Docker Compose。都要求 Linux 6.12+ 且内核带 BTF，更老的内核会直接拒绝启动。

## OpenWrt

每个 Release 同时提供两种格式，按你的固件选：

| 固件 | 包管理器 | 文件 |
| --- | --- | --- |
| OpenWrt 24.10 | opkg | `honk-<tag>-openwrt-opkg-x86_64.ipk`、`luci-app-honk-<tag>-openwrt-opkg-all.ipk` |
| OpenWrt 25.12+ | apk | `honk-<tag>-openwrt-apk-x86_64.apk`、`luci-app-honk-<tag>-openwrt-apk-noarch.apk` |

`honk` 是引擎本体、procd 服务与 `/etc/honk/config.dae`；`luci-app-honk` 是 LuCI 页面。除非只要你命令行用，两个都装。

### apk（25.12+）

apk 包已签名。每台路由器导入一次公钥，之后这些包无需任何参数即可安装——LuCI 里也一样：

```sh
wget -O /etc/apk/keys/honk-apk.pem \
  https://github.com/adaier1/honk-opkg-apk/releases/download/<tag>/honk-apk-public.pem

apk add ./honk-<tag>-openwrt-apk-x86_64.apk ./luci-app-honk-<tag>-openwrt-apk-noarch.apk
```

也可以在 **系统 → 软件包** 里直接上传这两个文件安装（公钥仍需先放好）。

### opkg（24.10）

```sh
opkg install ./honk-<tag>-openwrt-opkg-x86_64.ipk ./luci-app-honk-<tag>-openwrt-opkg-all.ipk
```

### 首次启动

安装不会自动启动服务，避免配置有问题时把自己网络切断：

```sh
/etc/init.d/honk enable
/etc/init.d/honk start
```

启动前先改 `/etc/honk/config.dae`，或者用 LuCI 的 **服务 → honk**，那里有状态页、日志和这个文件的编辑器。包内附带的配置是"全部直连"，请换成你自己的节点和分流规则。

```sh
/etc/init.d/honk reload    # 改完配置后
/etc/init.d/honk stop      # 卸载包之前也要先停
```

## Docker Compose

镜像为 `ghcr.io/adaier1/honk-opkg-apk:<tag>`，发布在 GitHub Container Registry。内含静态 `honk-core`、固定版本的 geosite/geoip 以及 `iproute2`/`nftables`。

把下面内容存成 `docker-compose.yml`，所有值都写在文件里，**不需要 `.env`**：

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

`privileged`、`network_mode: host` 和挂载 `/sys` 是硬性要求：honk 要把 eBPF 程序挂到宿主网卡上，不能待在自己的网络命名空间里。

首次启动前先建好锁文件和状态目录。否则 Compose 会在锁文件路径上建一个**目录**，honk 会拒绝启动：

```sh
sudo touch /run/honk-core.lock     # 不要截断；每次重启后都要重新创建
sudo mkdir -p /var/lib/honk /etc/honk
docker compose up -d
docker compose logs -f
```

`/run` 是 tmpfs，重启后锁文件就没了。用 systemd 或 `tmpfiles.d` 在容器启动前补上：

```sh
echo 'f /run/honk-core.lock 0600 root root -' | sudo tee /etc/tmpfiles.d/honk.conf
```

镜像里 `/etc/honk/config.dae` 是一份"全部直连"的默认配置。把你自己那份放到宿主机的同一路径（上面的挂载已经指过去了），再 `docker compose restart` 生效。镜像不带编辑器，也不带 Web UI。

## 说明

- 一台机器只能跑一个实例。宿主机安装和容器安装会争抢同一批网卡名、BPF pin 和 `/run/honk-core.lock`。
- `honk` 不能和 `dae` 同时运行，两者挂接到同一批网卡。
- 升级方法：装新包覆盖旧包，或改镜像 tag 后 `docker compose up -d`。
- 每个资产的校验值都在 Release 页的 `SHA256SUMS` 里。

## 许可证

[GPL-3.0-only](LICENSE)。
