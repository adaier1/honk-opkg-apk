#!/usr/bin/env bash
# Structural checks for the packages openwrt/build-packages.sh produced.
#
# This is the cheap gate that runs everywhere; the workflow's rootfs step is the
# expensive one that proves opkg and apk actually accept the files.
#
# Usage: verify-packages.sh DIR
set -euo pipefail

dir=${1:?usage: verify-packages.sh DIR}
dir=$(cd "$dir" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rc=0

fail() {
	printf 'FAIL %s\n' "$*" >&2
	rc=1
}

expect_ipk() {
	local ipk=$1 name
	name=$(basename "$ipk")
	local d="$work/$(basename "$ipk" .ipk)"
	mkdir -p "$d/control" "$d/data"

	local members
	members=$(tar -tzf "$ipk" | paste -sd' ' -)
	[ "$members" = "./debian-binary ./data.tar.gz ./control.tar.gz" ] ||
		fail "$name: members are '$members'"

	tar -xzOf "$ipk" ./control.tar.gz | tar -xz -C "$d/control" 2>/dev/null ||
		fail "$name: control.tar.gz does not extract"
	tar -xzOf "$ipk" ./data.tar.gz | tar -xz -C "$d/data" 2>/dev/null ||
		fail "$name: data.tar.gz does not extract"

	[ -f "$d/control/control" ] || {
		fail "$name: no control file"
		return
	}

	local field
	for field in Package Version Architecture Description; do
		grep -q "^$field: .\+" "$d/control/control" ||
			fail "$name: control has no $field"
	done

	case $name in
		honk-*)
			for path in usr/bin/honk-core etc/init.d/honk etc/honk/config.dae usr/libexec/honk-ctl; do
				[ -f "$d/data/$path" ] || fail "$name: missing /$path"
			done
			[ -x "$d/data/usr/bin/honk-core" ] || fail "$name: honk-core is not executable"
			grep -qx '/etc/honk/config.dae' "$d/control/conffiles" 2>/dev/null ||
				fail "$name: /etc/honk/config.dae is not a conffile"
			[ -x "$d/control/postinst" ] || fail "$name: no postinst"
			;;
		luci-app-honk-*)
			for path in www/luci-static/resources/view/honk/overview.js \
				usr/share/rpcd/acl.d/luci-app-honk.json \
				usr/share/luci/menu.d/luci-app-honk.json; do
				[ -f "$d/data/$path" ] || fail "$name: missing /$path"
			done
			;;
	esac
}

expect_apk() {
	local apk=$1 name magic
	name=$(basename "$apk")

	# apk-tools v3 writes an ADB container; apk-tools 2 packages were tar.gz.
	magic=$(head -c 4 "$apk")
	[ "$magic" = "ADBd" ] || fail "$name: not an ADB container (magic '$magic')"

	if command -v apk >/dev/null 2>&1 &&
		apk --version 2>/dev/null | awk '/^apk-tools /{split($2,v,"."); exit !(v[1] >= 3)}'; then
		apk adbdump "$apk" >"$work/$name.dump" 2>/dev/null ||
			fail "$name: adbdump failed"
	fi
}

shopt -s nullglob
for ipk in "$dir"/*.ipk; do expect_ipk "$ipk"; done
for apk in "$dir"/*.apk; do expect_apk "$apk"; done

if ((rc)); then
	exit 1
fi
echo "verified $(ls "$dir"/*.ipk "$dir"/*.apk | wc -l) packages in $dir"
