#!/usr/bin/env bash
# Assemble an OpenWrt .apk (apk-tools v3, OpenWrt 25.12+) from a staged root.
#
# OpenWrt calls `apk mkpkg` from include/package-ipkg.mk; this script does the
# same things outside the build tree: metadata via --info, maintainer scripts
# via --script, and the package bookkeeping that OpenWrt keeps under
# /lib/apk/packages/ (file list plus conffiles hashes) inside the payload.
#
# apk mkpkg records file ownership as found on disk, so the payload must be
# owned by root. The container path hands it a root-owned copy instead.
#
# An unsigned package is refused by apk ("UNTRUSTED signature"), including from
# LuCI's package manager, which offers no override. Pass --sign-key with an RSA
# private key to sign; the router then accepts the package once the matching
# public key sits in /etc/apk/keys.
#
# Usage:
#   build-apk.sh --root DIR --package NAME --version VERSION --arch ARCH \
#                --description TEXT [--depends LIST] [--conf PATH]... \
#                [--post-install FILE] [--post-upgrade FILE] \
#                [--pre-deinstall FILE] [--sign-key FILE] --output FILE
set -euo pipefail

# Pinned so a release does not depend on whatever Alpine ships today.
APK_IMAGE=${HONK_APK_IMAGE:-alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2}

die() {
	printf 'build-apk.sh: %s\n' "$*" >&2
	exit 1
}

root=""
package=""
version=""
arch=""
desc=""
depends="libc"
license="GPL-3.0-only"
origin=""
url="https://github.com/adaier1/honk-opkg-apk"
maintainer="honk contributors"
output=""
conffiles=()
scripts=()
sign_key=""

while (($#)); do
	case $1 in
		--root) root=$2; shift 2 ;;
		--package) package=$2; shift 2 ;;
		--version) version=$2; shift 2 ;;
		--arch) arch=$2; shift 2 ;;
		--description) desc=$2; shift 2 ;;
		--depends) depends=$2; shift 2 ;;
		--license) license=$2; shift 2 ;;
		--origin) origin=$2; shift 2 ;;
		--conf) conffiles+=("$2"); shift 2 ;;
		--post-install) scripts+=("post-install:$2"); shift 2 ;;
		--post-upgrade) scripts+=("post-upgrade:$2"); shift 2 ;;
		--pre-deinstall) scripts+=("pre-deinstall:$2"); shift 2 ;;
		--sign-key) sign_key=$2; shift 2 ;;
		--output) output=$2; shift 2 ;;
		-h | --help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
		*) die "unknown option: $1" ;;
	esac
done

for req in root package version arch desc output; do
	[ -n "${!req}" ] || die "missing --$req"
done
[ -d "$root" ] || die "not a directory: $root"
case $version in *-r[0-9]*) ;; *) die "version '$version' is not apk-style; use X.Y.Z-rN" ;; esac
[ -n "$origin" ] || origin=$package
if [ -n "$sign_key" ]; then
	[ -r "$sign_key" ] || die "cannot read signing key: $sign_key"
	# apk finds the matching public key by trying everything in /etc/apk/keys, so
	# the file name here carries no meaning.
	sign_key=$(cd "$(dirname "$sign_key")" && pwd -P)/$(basename "$sign_key")
fi

native_apk_ok() {
	local v

	[ "$(id -u)" = 0 ] || return 1
	command -v apk >/dev/null 2>&1 || return 1
	v=$(apk --version 2>/dev/null | awk '/^apk-tools /{print $2}')
	[ -n "$v" ] || return 1
	[ "${v%%.*}" -ge 3 ] 2>/dev/null || return 1
}

# One staging directory so the container needs a single mount.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -a "$root" "$stage/root"
mkdir -p "$stage/scripts"

for spec in "${scripts[@]}"; do
	type=${spec%%:*}
	src=${spec#*:}
	[ -f "$src" ] || die "missing script: $src"
	install -m 0755 "$src" "$stage/scripts/$type"
done

# OpenWrt's bookkeeping: the owned-file list and the conffile hashes travel
# inside the payload, not as mkpkg arguments.
meta="$stage/root/lib/apk/packages"
mkdir -p "$meta"
# Written outside the tree first, so the list does not describe itself.
(cd "$stage/root" && find . \( -type f -o -type l \) -printf '/%P\n' | LC_ALL=C sort) \
	>"$stage/pkg.list"
mv "$stage/pkg.list" "$meta/$package.list"

if ((${#conffiles[@]})); then
	: >"$meta/$package.conffiles"
	: >"$meta/$package.conffiles_static"
	for conf in "${conffiles[@]}"; do
		printf '%s\n' "$conf" >>"$meta/$package.conffiles"
		if [ -f "$stage/root$conf" ]; then
			printf '%s %s\n' "$conf" "$(sha256sum "$stage/root$conf" | cut -d' ' -f1)" \
				>>"$meta/$package.conffiles_static"
		fi
	done
fi
chmod -R u=rwX,go=rX "$stage/root/lib"

desc=$(printf '%s' "$desc" | tr '\n' ' ')
epoch=${SOURCE_DATE_EPOCH:-0}
outname=$(basename "$output")

info=(
	--info "name:$package"
	--info "version:$version"
	--info "description:$desc"
	--info "arch:$arch"
	--info "license:$license"
	--info "origin:$origin"
	--info "url:$url"
	--info "maintainer:$maintainer"
	--info "depends:$depends"
)

native_args=("${info[@]}")
container_args=("${info[@]}")
for f in "$stage"/scripts/*; do
	[ -f "$f" ] || continue
	type=$(basename "$f")
	native_args+=(--script "$type:$f")
	container_args+=(--script "$type:/stage/scripts/$type")
done

mkdir -p "$(dirname "$output")"
outdir=$(cd "$(dirname "$output")" && pwd -P)
rm -f "$outdir/$outname"

mounts=(-v "$stage:/stage:ro" -v "$outdir:/out")
if [ -n "$sign_key" ]; then
	native_args+=(--sign-key "$sign_key")
	# The key is mounted by its own directory so the container only ever sees
	# this one file.
	container_args+=(--sign-key "/keys/$(basename "$sign_key")")
	mounts+=(-v "$(dirname "$sign_key"):/keys:ro")
fi

if native_apk_ok; then
	chown -R 0:0 "$stage/root"
	SOURCE_DATE_EPOCH=$epoch apk mkpkg "${native_args[@]}" \
		--files "$stage/root" --output "$outdir/$outname"
	chmod 0644 "$outdir/$outname"
else
	command -v docker >/dev/null 2>&1 ||
		die "neither root with apk-tools >= 3 nor docker is available"
	# mkpkg writes the output as root, so the mode is set here too: the job on
	# the other side of the mount runs as an ordinary user and cannot chmod a
	# root-owned file.
	docker run --rm --user 0:0 \
		-e "SOURCE_DATE_EPOCH=$epoch" \
		-e "OUT_NAME=$outname" \
		"${mounts[@]}" \
		"$APK_IMAGE" \
		sh -eu -c 'cp -a /stage/root /tmp/root
			chown -R 0:0 /tmp/root
			apk mkpkg "$@" --files /tmp/root --output "/out/$OUT_NAME"
			chmod 0644 "/out/$OUT_NAME"' \
		mkpkg "${container_args[@]}"
fi

[ -s "$outdir/$outname" ] || die "mkpkg produced no package"
echo "built $outdir/$outname ($package $version, $arch)"
