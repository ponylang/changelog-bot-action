# How to cut a changelog-bot-action release

This document is aimed at members of the team who might be cutting a release of changelog-bot-action. It serves as a checklist that can take you through doing a release step-by-step.

## Prerequisites

* You must have commit access to the changelog-bot-action repository.

## Releasing

Please note that this document was written with the assumption that you are using a clone of the `changelog-bot` repo. You have to be using a clone rather than a fork. It is advised to your do this by making a fresh clone of the `changelog-bot-action` repo from which you will release.

```bash
git clone git@github.com:ponylang/changelog-bot-action.git changelog-bot-action-release-clean
cd changelog-bot-action-release-clean
```

Before getting started, you will need a number for the version that you will be releasing as well as an agreed upon "golden commit" that will form the basis of the release.

The "golden commit" must be `HEAD` on the `main` branch of this repository. At this time, releasing from any other location is not supported.

For the duration of this document, that we are releasing version is `0.3.1`. Any place you see those values, please substitute your own version.

```bash
git tag release-0.3.1
git push origin release-0.3.1
```

The PR and release builds use the nightly Pony compiler until a release supports the locked dependencies. The compiler breakage checks continue to use nightly after that switch.

The release workflow creates a GitHub release and publishes the image, the static Linux archive and its SHA-512 checksum. Use `git show <version>:action.yml` to check that the release tag references the image for that version. Check that the versioned image and the archive contain the same `changelog-bot` executable. The announcement job checks the checksum and compares the executables before it publishes the release notes.

If an upload fails, rerun the publish job before announcement. The job replaces existing assets. Check both files after a retry. If the announcement fails, rerun the failed job. If the uploads succeed and no announcement starts, push an `announce-x.y.z` tag on a commit on main after the release commit.

## Nightly images

Dispatch Nightlies on main. The workflow tests and builds with the same builder digest. It publishes `ghcr.io/ponylang/nightly/changelog-bot-action` with a UTC `YYYYMMDD` tag. Check that the repository has admin access to the package for retention and that users can pull it. The workflow removes tags older than 90 days.

## Test in action-testing

Use a temporary base branch in `ponylang/action-testing`. Configure a push workflow on that branch with the candidate image and the permissions in the README. Merge a fixture pull request with two changelog labels into the temporary branch. Check that the bot commits only CHANGELOG.md and adds one entry per label under the correct headings. Verify the author and the pull request link. A direct push without a pull request should produce no commit.
