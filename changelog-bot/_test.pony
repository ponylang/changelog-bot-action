use "pony_test"
use "net"
use https = "git/https"
use git = "git"
use req = "github_rest_api/request"

primitive \nodoc\ _Tests is TestList
  fun tag tests(test: PonyTest) =>
    test(_TestEvent)
    test(_TestSubject)
    test(_TestChange)
    test(_TestRetry)

class \nodoc\ iso _TestEvent is UnitTest
  fun name(): String => "changelog/push"

  fun apply(h: TestHelper) ? =>
    let event =
      _Event.parse(
        """
        {
          "repository": {"full_name": "ponylang/action-testing"},
          "ref": "refs/heads/test/port",
          "head_commit": {
            "id": "68bddfd854b8eec2da96054d37ec18b00700acea",
            "message": "Foo (#197)\n\nDetails"
          }
        }
        """)?
    h.assert_eq[String]("ponylang", event.owner)
    h.assert_eq[String]("action-testing", event.repo)
    h.assert_eq[String]("68bddfd854b8eec2da96054d37ec18b00700acea", event.sha)
    h.assert_eq[String]("Foo (#197)", event.subject)
    h.assert_false(event.matches("main", "2026-04-05"))
    h.assert_false(event.matches("test/port", None))
    h.assert_true(event.matches("test/port", "2026-04-05"))
    h.assert_error({()? => _Event.parse("{}")? })
    let tagged = _Event.parse(_PushJSON("refs/tags/1.0.0"))?
    h.assert_eq[String]("refs/tags/1.0.0", tagged.branch)
    h.assert_error({()? => _Event.parse(_PushJSON("refs/heads/"))? })
    h.assert_error({()? => _Event.parse(_PushJSON("main", "bad"))? })
    let malformed = _PushJSON("main", event.sha, "a/b/c")
    h.assert_error({()? => _Event.parse(malformed)? })

primitive \nodoc\ _PushJSON
  fun apply(
    reference: String,
    sha: String = "68bddfd854b8eec2da96054d37ec18b00700acea",
    name': String = "a/b")
    : String
  =>
    "{\"ref\":\"" + reference + "\",\"repository\":{\"full_name\":\"" + name' +
      "\"},\"head_commit\":{\"id\":\"" + sha + "\",\"message\":\"test\"}}"

class \nodoc\ iso _TestSubject is UnitTest
  fun name(): String => "changelog/subject"

  fun apply(h: TestHelper) =>
    h.assert_true(_NamesPR("Title (#1)"))
    h.assert_true(_NamesPR("Revert (#12) (#345)"))
    for s in ["Title"; "Title (#)"; "(#1a)"; "(#1) "; "(1)"; "(#2"].values() do
      h.assert_false(_NamesPR(s), s)
    end

class \nodoc\ iso _TestChange is UnitTest
  fun name(): String => "changelog/edit"

  fun apply(h: TestHelper) ? =>
    let old = "# Change Log\n\n## [1.0.0] - 2026-01-02\n\n"
    let url = "https://github.com/ponylang/action-testing/pull/197"
    let labels: Array[String] val =
      ["changelog - added"; "ignored"; "changelog - changed"]
    let change = _Change(197, "Foo", url, labels)
    h.assert_false(change.empty())
    let first = change(old)?
    let line: String = "- Foo ([PR #197](" + url + "))\n"
    h.assert_true(first.contains("### Added\n\n" + line))
    h.assert_true(first.contains("### Changed\n\n" + line))
    h.assert_eq[USize](2, first.count(line))
    h.assert_true(first.contains("## [1.0.0] - 2026-01-02"))
    let other = _Change(2, "Fix", "url", ["changelog - fixed"])
    let updated = change(other(old)?)?
    h.assert_true(updated.contains("### Fixed\n\n- Fix ([PR #2](url))\n"))
    h.assert_eq[USize](2, updated.count(line))
    h.assert_true(_Change(3, "None", url, ["changelog - removed"]).empty())
    h.assert_error({()? => change("invalid")? })

class \nodoc\ iso _TestRetry is UnitTest
  fun name(): String => "changelog/retries"

  fun apply(h: TestHelper) ? =>
    let closed = req.ConnectionClosedEarly
    h.assert_eq[U64](60, _Retry.lookup(req.RequestNotSent, 0, 0) as U64)
    h.assert_eq[U64](960, _Retry.lookup(req.RequestTimedOut, 4, 0) as U64)
    h.assert_is[None](None, _Retry.lookup(closed, 5, 0) as None)
    h.assert_is[None](None, _Retry.lookup(req.InvalidJSON, 0, 0) as None)
    let failed = req.ConnectionFailed(ConnectionFailedTimeout)
    let limit = req.RateLimited(429, "", 3_700)
    let huge = req.RateLimited(403, "", I64.max_value())
    h.assert_eq[U64](60, _Retry.lookup(closed, 0, 0) as U64)
    h.assert_eq[U64](120, _Retry.lookup(failed, 1, 0) as U64)
    h.assert_eq[U64](3_600, _Retry.lookup(limit, 0, 100) as U64)
    h.assert_eq[U64](60, _Retry.lookup(limit, 0, 3_699) as U64)
    h.assert_is[None](None, _Retry.lookup(huge, 0, 0) as None)
    h.assert_eq[U64](10, _Retry.write(https.TransportError, 0) as U64)
    h.assert_eq[U64](10, _Retry.write(git.StaleRef, 0) as U64)
    h.assert_eq[U64](160, _Retry.write(git.Rejected, 4) as U64)
    h.assert_is[None](None, _Retry.write(git.Rejected, 5) as None)
    h.assert_is[None](None, _Retry.write(git.UnknownOutcome, 0) as None)
    h.assert_eq[U16](4, _Retry.verify(git.MissingObject, 2) as U16)
    h.assert_true(_Retry.verify(true, 4) as Bool)
    h.assert_false(_Retry.verify(false, 4) as Bool)
    h.assert_false(_Retry.verify(git.MissingObject, 64) as Bool)
