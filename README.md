# Changelog-bot action

Automatically adds a new changelog entry to a Pony project standard format CHANGELOG once a PR is merged. One of 3 labels must be applied to the PR in order for a CHANGELOG entry to be added:

- changelog - added
- changelog - fixed
- changelog - changed

See the Pony [changelog-tool](https://github.com/ponylang/changelog-tool) for additional information on standard Pony project formats.

## Example workflow

```yml
name: Changelog Bot

permissions:
  contents: write
  pull-requests: read

on:
  push:
    branches:
      - main
    tags-ignore:
      - '**'
    paths-ignore:
      - CHANGELOG.md

jobs:
  changelog-bot:
    runs-on: ubuntu-latest
    name: Update CHANGELOG.md
    steps:
      - name: Update Changelog
        uses: docker://ghcr.io/ponylang/changelog-bot-action:0.3.13
        with:
          git_user_name: "Ponylang Main Bot"
          git_user_email: "ponylang.main@gmail.com"
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

GitHub supplies the workflow token. The bot reads the pull requests for the pushed commit and selects the first merged pull request whose base matches the pushed branch. It adds an entry for each matching label in one commit.

The Pony version of the bot reads a shallow Git snapshot over HTTPS. It leaves the workspace unchanged. If another push changes the branch, the bot reads the new tip and applies the entries again. If GitHub loses the connection during a push, the bot checks the branch history for its commit. If the check fails, check whether the target branch contains the commit ID from the log. Rerun the job only if you confirm the push failed. A second run can add duplicate entries.

## Run the Linux binary

Starting with the first Pony release, download `changelog-bot-action-x86-64-unknown-linux.tar.gz` and its `.sha512` file from the same GitHub release. Compare the output of `sha512sum` with the digest in the file. Extract the archive.

Set `GITHUB_EVENT_PATH` to the push event JSON file. Set `GITHUB_TOKEN` to a token with the permissions in the example. Set `INPUT_GIT_USER_NAME` and `INPUT_GIT_USER_EMAIL` to the commit author’s name and email address. The binary uses the system CA bundle. To select another bundle, set `SSL_CERT_FILE` to a regular PEM file. Run `changelog-bot` from the version directory.
