#!/usr/bin/env bash
# Build a honk-core container image from a locally compiled static binary and
# export it as a compressed tarball.
#
# Usage: ci/build-image.sh <binary> <tag> <outdir>
#
# The tag is a release tag such as v0.1.0-beta.4: it names the archive and, with
# the leading v removed, the image tag.
#
# Environment:
#   HONK_PINS   defaults to .github/ci/pins.env; the geodata pins come from it
#   HONK_IMAGE  tag to build, defaults to honk-core:<version>
#   HONK_GEODATA_DIR
#               reuse geodata already on disk instead of downloading it; the
#               files are still checked against the pinned SHA-256 values
set -euo pipefail

die() {
	printf 'build-image.sh: %s\n' "$*" >&2
	exit 1
}

(( $# == 3 )) || die "usage: build-image.sh <binary> <tag> <outdir>"
binary=$1
tag=$2
outdir=$3

[ -f "$binary" ] || die "not a file: $binary"
[ -n "$tag" ] || die "empty tag"
version=${tag#v}

root=$(cd "$(dirname "$0")/.." && pwd -P)
# shellcheck disable=SC1091
source "${HONK_PINS:-$root/.github/ci/pins.env}"
image=${HONK_IMAGE:-honk-core:$version}

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

install -m 0755 "$binary" "$stage/honk-core"
install -m 0600 "$root/install/docker.dae" "$stage/docker.dae"
mkdir -p "$stage/geodata"

fetch() {
	local name=$1 url=$2 sum=$3

	if [ -n "${HONK_GEODATA_DIR:-}" ]; then
		cp "$HONK_GEODATA_DIR/$name" "$stage/geodata/$name"
	else
		curl -fsSL --retry 5 --retry-all-errors --retry-delay 5 \
			-o "$stage/geodata/$name" "$url"
	fi
	echo "$sum  $stage/geodata/$name" | sha256sum -c -
}

# The same two files and pins the release image bundles; without them geosite
# rules in the configuration cannot resolve.
fetch geosite.dat \
	"https://github.com/v2fly/domain-list-community/releases/download/$GEOSITE_TAG/dlc.dat" \
	"$GEOSITE_SHA256"
fetch geoip.dat \
	"https://github.com/v2fly/geoip/releases/download/$GEOIP_TAG/geoip.dat" \
	"$GEOIP_SHA256"

docker build --pull -f "$root/ci/image.Dockerfile" -t "$image" "$stage"
docker run --rm "$image" --version

mkdir -p "$outdir"
outdir=$(cd "$outdir" && pwd -P)
out="$outdir/honk-$tag-docker-amd64.tar.gz"
docker save "$image" | gzip -1 >"$out"
echo "built $image -> $out"
