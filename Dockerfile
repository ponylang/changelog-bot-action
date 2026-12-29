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

FROM alpine:3.24

RUN apk add --no-cache ca-certificates
COPY LICENSE LICENSES/ /usr/share/licenses/changelog-bot-action/
COPY --from=build /src/build/changelog-bot /usr/local/bin/changelog-bot

RUN /usr/local/bin/changelog-bot --ponyhelp > /dev/null

ENTRYPOINT ["/usr/local/bin/changelog-bot"]
