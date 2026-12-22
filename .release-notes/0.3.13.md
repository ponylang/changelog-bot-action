## Fix CHANGELOG entries being lost

There were two ways for the bot to lose a PR's CHANGELOG entry.

When two PRs merged close together, both runs could add their entries at the same place in `CHANGELOG.md`. The run that pushed second then got a merge conflict and failed. It now starts again from the other run's commit and adds its entry to that.

The bot looked for a commit's PR with a GitHub search, and a search can miss a PR. The bot then did nothing and reported success. It now asks GitHub for the commit's PRs directly. If the commit's message ends its first line with a PR number, as in `(#123)`, and GitHub has no PR for the commit, the bot fails, so a workflow that sends an alert on failure will send one.

