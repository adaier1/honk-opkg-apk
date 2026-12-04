#!/usr/bin/env bash
# Build the OpenWrt package set for honk from one static musl honk-core binary:
#
#   honk-<tag>-openwrt-{opkg,apk}-<arch>.<ext>        engine, procd service, config
#   luci-app-honk-<tag>-openwrt-{opkg,apk}-<arch>.<ext>  status page, config editor
#
# <tag> is the release tag verbatim (v0.1.0-beta.4); the package metadata still
# uses each manager's own spelling (0.1.0~beta.4-1, 0.1.0_beta4-r1).
#
# opkg and apk spell versions differently (0.1.0~beta.4-1 versus
# 0.1.0_beta4-r1); one release tag maps to both.
#
# apk refuses unsigned packages, so --sign-key is what makes the .apk installable
# from LuCI; the matching public key is written next to the packages as
# honk-apk-public.pem. OpenWrt's opkg does not verify individual .ipk files.
#
# Usage:
#   build-packages.sh --binary PATH --tag TAG --outdir DIR [--pkgrel N] [--arch ARCH]
#                     [--sign-key FILE]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
repo=$(cd "$here/.." && pwd -P)

die() {
	printf 'build-packages.sh: %s\n' "$*" >&2
	exit 1
}

binary=""
tag=""
outdir=""
pkgrel="1"
arch="x86_64"
sign_key=""

while (($#)); do
	case $1 in
		--binary) binary=$2; shift 2 ;;
		--tag) tag=$2; shift 2 ;;
		--outdir) outdir=$2; shift 2 ;;
		--pkgrel) pkgrel=$2; shift 2 ;;
		--arch) arch=$2; shift 2 ;;
		--sign-key) sign_key=$2; shift 2 ;;
		-h | --help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
		*) die "unknown option: $1" ;;
	esac
done

for req in binary tag outdir; do
	[ -n "${!req}" ] || die "missing --$req"
done
[ -f "$binary" ] || die "not a file: $binary"
case $pkgrel in '' | *[!0-9]*) die "--pkgrel must be a number" ;; esac
if [ -n "$sign_key" ] && [ ! -r "$sign_key" ]; then
	die "cannot read signing key: $sign_key"
fi

version=${tag#v}
case $version in
	[0-9]*.[0-9]*.[0-9]*) ;;
	*) die "tag '$tag' is not a release version such as v0.1.0 or v0.1.0-beta.4" ;;
esac

base=${version%%-*}
pre=""
[[ $version == *-* ]] && pre=${version#*-}
# dpkg and rpm sort a prerelease below its release with `~`; apk does it with
# an underscore suffix, which must not contain dots.
ipk_version="$base${pre:+~$pre}-$pkgrel"
apk_version="$base${pre:+_${pre//./}}-r$pkgrel"

mkdir -p "$outdir"
outdir=$(cd "$outdir" && pwd -P)

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

honk_root="$stage/honk"
luci_root="$stage/luci-app-honk"

install -d "$honk_root/usr/bin" "$honk_root/usr/libexec" \
	"$honk_root/etc/init.d" "$honk_root/etc/config" "$honk_root/etc/honk" \
	"$honk_root/etc/uci-defaults" "$honk_root/usr/share/licenses/honk" \
	"$luci_root/www/luci-static/resources" "$luci_root/usr/share/luci/menu.d" \
	"$luci_root/usr/share/rpcd/acl.d"

install -m 0755 "$binary" "$honk_root/usr/bin/honk-core"
install -m 0755 "$here/honk/files/usr/libexec/honk-ctl" "$honk_root/usr/libexec/honk-ctl"
install -m 0755 "$here/honk/files/etc/init.d/honk" "$honk_root/etc/init.d/honk"
install -m 0644 "$here/honk/files/etc/config/honk" "$honk_root/etc/config/honk"
install -m 0644 "$here/honk/files/etc/honk/config.dae" "$honk_root/etc/honk/config.dae"
install -m 0755 "$here/honk/files/etc/uci-defaults/90_honk" "$honk_root/etc/uci-defaults/90_honk"
install -m 0644 "$repo/LICENSE" "$honk_root/usr/share/licenses/honk/LICENSE"

cp -R "$here/luci-app-honk/root/." "$luci_root/"
cp -R "$here/luci-app-honk/htdocs/luci-static/." "$luci_root/www/luci-static/"

# cp -R keeps the checkout's modes, which differ per filesystem. `X` only adds
# the execute bit to directories and to files that already carry it.
chmod -R u=rwX,go=rX "$honk_root" "$luci_root"

honk_desc="honk is a transparent proxy engine for Linux built on eBPF. This \
package ships honk-core with its embedded web UI, the procd service and a \
starter configuration. It needs Linux 6.12+ and raw BTF."
luci_desc="LuCI support for honk: service status, start, stop, restart and \
reload, the last log lines, and an editor for /etc/honk/config.dae."

bash "$here/build-ipk.sh" \
	--root "$honk_root" --package honk --version "$ipk_version" --arch "$arch" \
	--depends libc --section net --description "$honk_desc" \
	--conf /etc/config/honk --conf /etc/honk/config.dae \
	--postinst "$here/honk/scripts/postinst" --prerm "$here/honk/scripts/prerm" \
	--output "$outdir/honk-${tag}-openwrt-opkg-${arch}.ipk"

bash "$here/build-ipk.sh" \
	--root "$luci_root" --package luci-app-honk --version "$ipk_version" --arch all \
	--depends luci-base,honk --section luci --description "$luci_desc" \
	--postinst "$here/luci-app-honk/scripts/postinst" \
	--output "$outdir/luci-app-honk-${tag}-openwrt-opkg-all.ipk"

sign_args=()
[ -n "$sign_key" ] && sign_args=(--sign-key "$sign_key")

bash "$here/build-apk.sh" \
	--root "$honk_root" --package honk --version "$apk_version" --arch "$arch" \
	--depends libc --origin honk --description "$honk_desc" \
	--conf /etc/config/honk --conf /etc/honk/config.dae \
	--post-install "$here/honk/scripts/postinst" \
	--post-upgrade "$here/honk/scripts/postinst" \
	--pre-deinstall "$here/honk/scripts/prerm" \
	"${sign_args[@]}" \
	--output "$outdir/honk-${tag}-openwrt-apk-${arch}.apk"

bash "$here/build-apk.sh" \
	--root "$luci_root" --package luci-app-honk --version "$apk_version" --arch noarch \
	--depends "luci-base honk" --origin luci-app-honk --description "$luci_desc" \
	--post-install "$here/luci-app-honk/scripts/postinst" \
	--post-upgrade "$here/luci-app-honk/scripts/postinst" \
	"${sign_args[@]}" \
	--output "$outdir/luci-app-honk-${tag}-openwrt-apk-noarch.apk"

if [ -n "$sign_key" ]; then
	# apk tries every key in /etc/apk/keys, so the name here is only a
	# suggestion for the operator.
	openssl rsa -in "$sign_key" -pubout -out "$outdir/honk-apk-public.pem" 2>/dev/null ||
		die "cannot derive the public key from $sign_key"
	chmod 0644 "$outdir/honk-apk-public.pem"
fi

(cd "$outdir" && sha256sum -- *.ipk *.apk >SHA256SUMS)

echo "opkg version: $ipk_version"
echo "apk version:  $apk_version"
if [ -n "$sign_key" ]; then
	echo "signed with:  $sign_key"
	echo "public key:   $outdir/honk-apk-public.pem"
	echo "              install it once: cp honk-apk-public.pem /etc/apk/keys/"
else
	echo "packages are unsigned: APK NEEDS --allow-untrusted, AND LUCI CANNOT INSTALL IT"
fi
ls -l "$outdir"
