#!/usr/bin/env bash
# Assemble an OpenWrt .ipk (opkg) from a staged filesystem root.
#
# OpenWrt does not use Debian's `ar` container: ipk-build writes an outer
# tar.gz holding ./debian-binary, ./data.tar.gz and ./control.tar.gz, and the
# libarchive-based opkg in 23.05+ rejects the older ar spelling as malformed.
#
# Usage:
#   build-ipk.sh --root DIR --package NAME --version VERSION --arch ARCH \
#                --description TEXT [--depends LIST] [--section net] \
#                [--conf PATH]... [--postinst FILE] [--prerm FILE] --output FILE
set -euo pipefail

die() {
	printf 'build-ipk.sh: %s\n' "$*" >&2
	exit 1
}

root=""
package=""
version=""
arch=""
desc=""
depends="libc"
section="net"
conflicts=""
url="https://github.com/adaier1/honk-opkg-apk"
maintainer="honk contributors"
output=""
conffiles=()
postinst=""
prerm=""

while (($#)); do
	case $1 in
		--root) root=$2; shift 2 ;;
		--package) package=$2; shift 2 ;;
		--version) version=$2; shift 2 ;;
		--arch) arch=$2; shift 2 ;;
		--description) desc=$2; shift 2 ;;
		--depends) depends=$2; shift 2 ;;
		--section) section=$2; shift 2 ;;
		--conflicts) conflicts=$2; shift 2 ;;
		--conf) conffiles+=("$2"); shift 2 ;;
		--postinst) postinst=$2; shift 2 ;;
		--prerm) prerm=$2; shift 2 ;;
		--output) output=$2; shift 2 ;;
		-h | --help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
		*) die "unknown option: $1" ;;
	esac
done

for req in root package version arch desc output; do
	[ -n "${!req}" ] || die "missing --$req"
done
[ -d "$root" ] || die "not a directory: $root"
case $version in *[!0-9A-Za-z.+~:_-]*) die "unsupported version string: $version" ;; esac
case $version in *-*) ;; *) die "version '$version' needs an opkg revision suffix, e.g. $version-1" ;; esac

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/control"

# The payload is packed as root:root with fixed timestamps so that the same
# binary yields the same archive; opkg runs postinst as root either way.
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
	-C "$root" -czf "$work/data.tar.gz" .

# opkg prints Installed-Size in bytes; `du -b` counts file contents rather than
# filesystem blocks, so the number does not depend on where the tree was staged.
if size=$(du -sb "$root" 2>/dev/null | cut -f1) && [ -n "$size" ]; then
	:
else
	size=$(($(du -sk "$root" | cut -f1) * 1024))
fi

{
	printf 'Package: %s\n' "$package"
	printf 'Version: %s\n' "$version"
	[ -n "$depends" ] && printf 'Depends: %s\n' "$depends"
	[ -n "$conflicts" ] && printf 'Conflicts: %s\n' "$conflicts"
	printf 'Source: %s\n' "$package"
	printf 'SourceName: %s\n' "$package"
	printf 'License: GPL-3.0-only\n'
	printf 'Section: %s\n' "$section"
	printf 'URL: %s\n' "$url"
	printf 'Maintainer: %s\n' "$maintainer"
	printf 'Architecture: %s\n' "$arch"
	printf 'Installed-Size: %s\n' "$size"
	printf 'Description: %s\n' "$desc"
} >"$work/control/control"

if ((${#conffiles[@]})); then
	printf '%s\n' "${conffiles[@]}" >"$work/control/conffiles"
fi

[ -n "$postinst" ] && install -m 0755 "$postinst" "$work/control/postinst"
[ -n "$prerm" ] && install -m 0755 "$prerm" "$work/control/prerm"

tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
	-C "$work/control" -czf "$work/control.tar.gz" .
printf '2.0\n' >"$work/debian-binary"

mkdir -p "$(dirname "$output")"
outdir=$(cd "$(dirname "$output")" && pwd -P)
out="$outdir/$(basename "$output")"
rm -f "$out"

mkdir -p "$work/outer"
mv "$work/debian-binary" "$work/data.tar.gz" "$work/control.tar.gz" "$work/outer/"
# Member order and names follow OpenWrt's ipk-build: ./debian-binary,
# ./data.tar.gz, ./control.tar.gz.
(cd "$work/outer" && tar --mtime=@0 --owner=0 --group=0 --numeric-owner \
	-czf "$out" ./debian-binary ./data.tar.gz ./control.tar.gz)
chmod 0644 "$out"

echo "built $out ($package $version, $arch, ${size} B installed)"
