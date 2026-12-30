ARG BUILDER=ghcr.io/ponylang/shared-docker-ci-standard-builder-with-libressl-4.3.3:nightly
FROM ${BUILDER} AS source

RUN apk list -I musl | grep -q '^musl-1\.2\.6-' \
    && apk list -I gcc | grep -q '^gcc-15\.2\.0-' \
    && /usr/local/bin/openssl version | grep -qx 'LibreSSL 4.3.3'

WORKDIR /src
COPY corral.json lock.json Makefile ./
RUN corral fetch
COPY changelog-bot ./changelog-bot

FROM source AS test
RUN make test

FROM source AS build
RUN make binary

FROM alpine:3.24 AS certs

RUN apk add --no-cache ca-certificates

FROM scratch
COPY --from=certs /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY LICENSE LICENSES/ /usr/share/licenses/changelog-bot-action/
COPY --from=build /src/build/changelog-bot /usr/local/bin/changelog-bot

RUN ["/usr/local/bin/changelog-bot", "--ponyhelp"]

ENTRYPOINT ["/usr/local/bin/changelog-bot"]
