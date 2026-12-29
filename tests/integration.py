"""Run the release binary against a local Git server and two pages of PRs."""

import http.server
import json
import os
from pathlib import Path
import ssl
import subprocess
import tempfile
import threading
import unittest


def pull(number, branch="main", merged=True):
    user = dict.fromkeys("""
        login node_id avatar_url url html_url followers_url following_url
        gists_url starred_url subscriptions_url organizations_url repos_url
        events_url received_events_url type
    """.split(), "")
    user.update(id=1, gravatar_id=None, site_admin=False)
    repo = dict.fromkeys("""
        node_id created_at pushed_at updated_at default_branch url html_url
        archive_url assignees_url blobs_url branches_url comments_url commits_url
        compare_url contents_url contributors_url deployments_url downloads_url
        events_url forks_url git_commits_url git_refs_url git_tags_url
        issue_comment_url issue_events_url issues_url keys_url labels_url
        languages_url merges_url milestones_url notifications_url pulls_url
        releases_url stargazers_url statuses_url subscribers_url subscription_url
        tags_url trees_url clone_url git_url ssh_url svn_url
    """.split(), "")
    repo.update(dict.fromkeys("""
        size forks forks_count open_issues open_issues_count stargazers_count
        watchers watchers_count
    """.split(), 0))
    repo.update(dict.fromkeys("""
        private fork archived disabled has_issues has_pages has_projects has_wiki
    """.split(), False))
    repo.update(id=1, name="test", full_name="org/test", owner=user,
                description=None, homepage=None, language=None, mirror_url=None)
    base = dict(label="", ref=branch, sha="a" * 40, user=user, repo=repo)
    labels = [dict(id=i, node_id="", url="", name="changelog - " + section,
                   color="", default=False, description=None)
              for i, section in enumerate(["fixed", "added"], 1)]
    return dict(number=number, title="A change", body=None, state="closed",
                labels=labels, base=base, url="", comments_url="",
                html_url=f"https://github.com/org/test/pull/{number}",
                merged_at="2026-01-01T00:00:00Z" if merged else None)


def git(*args, data=None):
    return subprocess.check_output(["git", *args], input=data)


class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, data, kind, link=None):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        if link:
            self.send_header("Link", link)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.endswith("/pulls"):
            self.server.lookups += 1
            if self.server.outcome in ("direct", "squash"):
                self.reply(b"[]", "application/json")
                return
            page = [pull(1, "other"), pull(2, merged=False)]
            self.reply(json.dumps(page).encode(), "application/json",
                       f'<https://api.github.com{self.path}?page=2>; rel="next"')
            return
        if self.path.endswith("/pulls?page=2"):
            self.reply(json.dumps([pull(3), pull(4)]).encode(), "application/json")
            return

        service = self.path.partition("?service=")[2]
        if service not in ("git-upload-pack", "git-receive-pack"):
            self.send_error(404)
            return
        if service == "git-upload-pack":
            self.server.fetches += 1
            if self.server.fetches == 1 and isinstance(self.server.outcome, int):
                self.send_error(self.server.outcome)
                return
        if service == "git-receive-pack" and self.server.race:
            self.server.race = False
            Path("CHANGELOG.md").write_text("# Change Log\n\nConcurrent edit\n\n")
            git("commit", "-qam", "Concurrent change")
        refs = git(service[4:], "--stateless-rpc", "--advertise-refs", ".")
        header = f"# service={service}\n".encode()
        pkt = f"{len(header) + 4:04x}".encode() + header + b"0000"
        self.reply(pkt + refs, f"application/x-{service}-advertisement")

    def do_POST(self):
        service = self.path.rsplit("/", 1)[-1]
        if service not in ("git-upload-pack", "git-receive-pack"):
            self.send_error(404)
            return
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if service == "git-receive-pack":
            self.server.pushes += 1
            if self.server.outcome == "missing":
                return
        result = git(service[4:], "--stateless-rpc", ".", data=body)
        if service == "git-receive-pack" and self.server.outcome == "lost":
            # Move the accepted commit beyond the first verification fetch.
            for _ in range(2):
                git("commit", "--allow-empty", "-qm", "Later change")
            return
        self.reply(result, f"application/x-{service}-result")


class Integration(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(directory.name)
        git("init", "-q", "-b", "main")
        git("config", "user.name", "Tester")
        git("config", "user.email", "test@example.org")
        git("config", "receive.denyCurrentBranch", "updateInstead")
        Path("CHANGELOG.md").write_text("# Change Log\n\n")
        git("add", "CHANGELOG.md")
        git("commit", "-qm", "Initial")

    def run_bot(self, outcome, exit_code=0, pushes=1):
        subject = "Direct push" if outcome == "direct" else "A change (#3)"
        Path("event.json").write_text(json.dumps({
            "repository": {"full_name": "org/test"}, "ref": "refs/heads/main",
            "head_commit": {"id": "a" * 40, "message": subject}
        }))

        with http.server.HTTPServer(("127.0.0.1", 443), Handler) as server:
            ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            ctx.load_cert_chain("/tmp/cert", "/tmp/key")
            server.socket = ctx.wrap_socket(server.socket, server_side=True)
            server.lookups = server.fetches = server.pushes = 0
            server.race = outcome == "race"
            server.outcome = outcome
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            try:
                result = subprocess.run(
                    ["/usr/local/bin/changelog-bot"], timeout=80,
                    env=dict(os.environ, GITHUB_EVENT_PATH="event.json",
                             GITHUB_TOKEN="fixture", SSL_CERT_FILE="/tmp/cert",
                             INPUT_GIT_USER_NAME="Bot",
                             INPUT_GIT_USER_EMAIL="bot@example.org"))
            finally:
                server.shutdown()
                thread.join()
            self.assertEqual(server.pushes, pushes)
            if outcome in ("direct", "squash"):
                self.assertEqual(server.lookups, 3)
                self.assertEqual(server.fetches, 0)
            if isinstance(outcome, int):
                self.assertEqual(server.fetches, 1 if outcome == 403 else 2)
        self.assertEqual(result.returncode, exit_code)
        if pushes and not exit_code:
            log = Path("CHANGELOG.md").read_text()
            entry = "- A change ([PR #3](https://github.com/org/test/pull/3))"
            self.assertEqual(log.count(entry), 2)

    def test_direct_push(self):
        self.run_bot("direct", pushes=0)

    def test_missing_squash_pr(self):
        self.run_bot("squash", exit_code=1, pushes=0)

    def test_forbidden(self):
        self.run_bot(403, exit_code=1, pushes=0)

    def test_throttled(self):
        self.run_bot(429)

    def test_server_error(self):
        self.run_bot(500)

    def test_recompute_on_new_tip(self):
        self.run_bot("race")
        self.assertIn("Concurrent edit", Path("CHANGELOG.md").read_text())

    def test_lost_reply_with_descendants(self):
        self.run_bot("lost")

    def test_unconfirmed_push(self):
        self.run_bot("missing", exit_code=1)
        self.assertEqual(git("log", "--format=%s"), b"Initial\n")


if __name__ == "__main__":
    unittest.main()
