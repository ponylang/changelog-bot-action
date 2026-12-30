## Use scratch for the action image

The action image now contains only the bot, the CA certificate bundle and the license notices. Workflows that run the action need no changes.

If you use the image as a base for another image, it no longer includes a shell or `apk`. To keep those tools, start from Alpine and copy the bot from the action image. The old Dockerfile can use the package manager from the action image.

```dockerfile
FROM ghcr.io/ponylang/changelog-bot-action:0.4.0
RUN apk add --no-cache git
```

The new Dockerfile installs packages in its own Alpine stage.

```dockerfile
FROM ghcr.io/ponylang/changelog-bot-action:latest AS action
FROM alpine:3.24
RUN apk add --no-cache ca-certificates git
COPY --from=action /usr/local/bin/changelog-bot /usr/local/bin/changelog-bot
COPY --from=action /usr/share/licenses/ /usr/share/licenses/
ENTRYPOINT ["/usr/local/bin/changelog-bot"]
```

