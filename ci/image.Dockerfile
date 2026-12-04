# Image built by ci/build-image.sh from a locally compiled honk-core.
#
# The repository's release Dockerfile instead downloads a published archive and
# is meant for consumers; this one exists so CI can picture the same runtime
# without waiting for a release. Keep the two in step: Alpine base, iproute2 and
# nftables for inspecting the host, and the same entry file and command.
FROM alpine:3.24

RUN apk add --no-cache iproute2 nftables

COPY honk-core /usr/local/bin/honk-core
COPY docker.dae /etc/honk/config.dae
COPY geodata/ /usr/local/share/honk/

ENTRYPOINT ["honk-core", "--config", "/etc/honk/config.dae"]
