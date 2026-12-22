#!/usr/bin/python3
# pylint: disable=C0103
# pylint: disable=C0114

import time
import json
import os
import re
import subprocess
import sys
import git
from git.exc import GitCommandError
from github import Github
from github.GithubException import RateLimitExceededException
from github.GithubException import GithubException
import requests.exceptions

CHANGELOG_LABELS = ['changelog - added',
                    'changelog - changed',
                    'changelog - fixed']

ENDC = '\033[0m'
ERROR = '\033[31m'
INFO = '\033[34m'
NOTICE = '\033[33m'

def github_api_call(fn, description):
    """Call fn() with retry and exponential backoff on rate limits and connection errors."""
    api_failures = 0
    while True:
        try:
            return fn()
        except (RateLimitExceededException,
                requests.exceptions.ConnectionError):
            api_failures += 1
            if api_failures <= 5:
                backoff = 60 * (2 ** (api_failures - 1))
                print(NOTICE
                      + description + " failed. "
                      + "Sleeping " + str(backoff) + "s and trying again."
                      + ENDC)
                time.sleep(backoff)
            else:
                print(ERROR + description + " failed again. Giving up." + ENDC)
                raise
        except GithubException as e:
            err_msg = e.data.get('message', '') if isinstance(e.data, dict) else ''
            if "You have exceeded a secondary rate limit" in err_msg:
                api_failures += 1
                if api_failures <= 5:
                    backoff = 60 * (2 ** (api_failures - 1))
                    print(NOTICE
                          + description + " failed due to secondary rate limit. "
                          + "Sleeping " + str(backoff) + "s and trying again."
                          + ENDC)
                    time.sleep(backoff)
                else:
                    print(ERROR
                          + description + " failed again. Giving up."
                          + ENDC)
                    raise
            else:
                raise


def find_merged_pr(repository, commit_sha, branch):
    """
    Return the PR that put the commit on the branch, or None.

    This asks GitHub for the commit's PRs. A search for the commit can miss its PR.
    """
    for pull in repository.get_commit(sha=commit_sha).get_pulls():
        if pull.merged_at is not None and pull.base.ref == branch:
            return pull
    return None


if 'GITHUB_TOKEN' not in os.environ:
    print(ERROR + "GITHUB_TOKEN needs to be set in env. Exiting." + ENDC)
    sys.exit(1)

# login
github = Github(os.environ['GITHUB_TOKEN'])

# get json data for our event
event_data = ""
with open(os.environ['GITHUB_EVENT_PATH'], 'r', encoding='utf-8') as f:
    event_data = json.load(f)

# grab info needed to find PR
sha = event_data['head_commit']['id']
pushed_branch = event_data['ref'].removeprefix('refs/heads/')
repo_name = event_data['repository']['full_name']

repo = github_api_call(lambda: github.get_repo(repo_name), "Get repo")

# find associated PR
print(INFO + "Finding PR associated with " + sha + " in " + repo_name + ENDC)
no_pr_failures = 0
while True:
    pull_request = github_api_call(
        lambda: find_merged_pr(repo, sha, pushed_branch), "Find PR")
    if pull_request is not None:
        pr_id = pull_request.number
        print(INFO + "PR found " + str(pr_id) + ENDC)
        break

    no_pr_failures += 1
    if no_pr_failures <= 2:
        delay = 15 * no_pr_failures
        print(NOTICE
              + "No merged PR associated with " + sha + " yet. "
              + "Sleeping " + str(delay) + "s and trying again."
              + ENDC)
        time.sleep(delay)
    else:
        # A commit pushed without a PR is fine. GitHub puts the PR's number at the
        # end of the first line when it squashes a PR.
        subject = event_data['head_commit']['message'].split('\n')[0]
        if re.search(r'\(#\d+\)$', subject):
            print(ERROR
                  + "No merged PR associated with " + sha
                  + ", but its message names one. Giving up."
                  + ENDC)
            sys.exit(1)
        print(NOTICE
              + "No merged PR associated with " + sha
              + ". Exiting."
              + ENDC)
        sys.exit(0)

# check to make sure that the PR had at least one changelog label
pr_changelog_labels = []
for l in pull_request.labels:
    print(INFO + "PR had label: " + l.name + ENDC)
    if l.name in CHANGELOG_LABELS:
        pr_changelog_labels.append(l.name)

if not pr_changelog_labels:
    print(NOTICE
          + "No changelog labels associated with PR #"
          + str(pr_id)
          + ". Exiting."
          + ENDC)
    sys.exit(0)

print(INFO + "Cloning repo." + ENDC)
clone_from = "https://" + os.environ['GITHUB_ACTOR'] \
              + ":" + os.environ['GITHUB_TOKEN'] \
              + "@github.com/" \
              + repo_name
pr_base_branch = pull_request.base.ref
clone_options = ["--branch=" + pr_base_branch]
git = git.Repo.clone_from(clone_from, '.', multi_options=clone_options).git

print(INFO + "Setting up git configuration." + ENDC)
git.config('--global', 'user.name', os.environ['INPUT_GIT_USER_NAME'])
git.config('--global', 'user.email', os.environ['INPUT_GIT_USER_EMAIL'])
git.config('--global', '--add', 'safe.directory', os.environ['GITHUB_WORKSPACE'])

# construct changelog_entry
pull_request_title = pull_request.title
pr_html_url = pull_request.html_url
changelog_entry = pull_request_title \
                  + " ([PR #" + str(pr_id) \
                  + "](" \
                  + pr_html_url \
                  + "))"


def update():
    """Commit the change to CHANGELOG.md."""
    print(INFO + "Updating CHANGELOG.md." + ENDC)
    for prcl in pr_changelog_labels:
        change_type = re.sub('changelog - ', '', prcl)
        subprocess.call(['changelog-tool',
                         'add',
                         change_type,
                         changelog_entry,
                         '-e'])

    print(INFO + "Adding git changes." + ENDC)
    git.add('CHANGELOG.md')
    git.commit('-m', "Update CHANGELOG for PR #" + str(pr_id))


update()
our_commit = git.rev_parse('HEAD')
push_failures = 0
while True:
    try:
        if push_failures > 0:
            git.fetch('origin')
            remote_branch = 'origin/' + pr_base_branch
            if git.merge_base(our_commit, remote_branch) == our_commit:
                print(INFO + "The last push worked." + ENDC)
                break
            # A push fails when another run pushed first. Its commit can change
            # the same lines as ours, so start again from it instead of
            # rebasing onto it.
            git.reset('--hard', remote_branch)
            update()
            our_commit = git.rev_parse('HEAD')
        print(INFO + "Pushing changes." + ENDC)
        git.push()
        break
    except GitCommandError:
        push_failures += 1
        if push_failures <= 5:
            delay = 10 * (2 ** (push_failures - 1))
            print(NOTICE
                  + "Failed to push. Sleeping " + str(delay)
                  + "s, then checking " + pr_base_branch
                  + " and trying again."
                  + ENDC)
            time.sleep(delay)
        else:
            print(ERROR + "Failed to push again. Giving up." + ENDC)
            raise
