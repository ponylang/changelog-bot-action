use "cli"
use "files"
use "promises"
use "time"
use gh = "github_rest_api"
use req = "github_rest_api/request"
use git = "git"
use https = "git/https"

type _Page is (gh.PaginatedList[gh.PullRequest] | req.RequestError)

class val _Lookup
  let _env: Env
  let _event: _Event
  let _creds: req.Credentials
  let _roots: FilePath

  new val create(
    env: Env,
    event: _Event,
    creds: req.Credentials,
    roots: FilePath)
  =>
    _env = env
    _event = event
    _creds = creds
    _roots = roots

  fun val start(misses: U64 = 0, failures: U64 = 0) =>
    gh.GetCommitPullRequests(_event.owner, _event.repo, _event.sha, _creds)
      .next[None](this~_page(misses, failures))

  fun val _page(misses: U64, failures: U64, result: _Page) =>
    match \exhaustive\ result
    | let page: gh.PaginatedList[gh.PullRequest] =>
      for pr in page.results.values() do
        if _event.matches(pr.base.reference, pr.merged_at) then
          _found(pr)
          return
        end
      end
      match page.next_page()
      | let next: Promise[_Page] =>
        next.next[None](this~_page(misses, failures))
      else
        if misses < 2 then
          _After(
            _env,
            "No merged PR yet.",
            15 * (misses + 1),
            {()(lookup = this) => lookup.start(misses + 1) } val)
        elseif _NamesPR(_event.subject) then
          _Fail(_env, "The commit names a PR but GitHub found no merged PR.")
        else
          _env.out.print("No merged PR for " + _event.sha + ".")
        end
      end
    | let err: req.RequestError =>
      match _Retry.lookup(err, failures, Time.now()._1)
      | let seconds: U64 =>
        _After(
          _env,
          "GitHub request failed.",
          seconds,
          {()(lookup = this) => lookup.start(misses, failures + 1) } val)
      else
        let reason =
          match err
          | let redirect: req.RedirectRefused => "Redirect refused."
          else err.message()
          end
        _Fail(_env, "Cannot list PRs for " + _event.sha + ". " + reason)
      end
    end

  fun _found(pr: gh.PullRequest) =>
    let labels = recover iso Array[String] end
    for label in pr.labels.values() do labels.push(label.name) end
    let change = _Change(pr.number, pr.title, pr.html_url, consume labels)
    if change.empty() then
      _env.out.print("No changelog labels on PR #" + pr.number.string() + ".")
      return
    end

    let vars = EnvVars(_env.vars)
    let author =
      try
        git.Signature(
          vars("INPUT_GIT_USER_NAME")?,
          vars("INPUT_GIT_USER_EMAIL")?,
          Time.now()._1.u64())?
      else
        _Fail(_env, "Check INPUT_GIT_USER_NAME and INPUT_GIT_USER_EMAIL.")
        return
      end
    try
      let token = _creds.token as req.GitHubToken
      let basic = https.Basic("x-access-token", token())?
      let path: String = "/" + _event.owner + "/" + _event.repo + ".git"
      let server =
        https.Server(
          _creds.auth, "github.com", path
          where credentials = basic, roots = _roots)?
      _Writer(_env, server, "refs/heads/" + _event.branch, author, change)
    else
      _Fail(_env, "Cannot configure Git HTTPS for the repository.")
    end
