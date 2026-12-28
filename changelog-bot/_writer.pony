use git = "git"
use https = "git/https"

type _Fetch is (git.Snapshot | https.Failure)
type _Push is (None | https.Failure)

actor _Writer
  let _env: Env
  let _server: https.Server
  let _branch: String
  let _author: git.Signature
  let _change: _Change

  new create(
    env: Env,
    server: https.Server,
    branch: String,
    author: git.Signature,
    change: _Change)
  =>
    _env = env
    _server = server
    _branch = branch
    _author = author
    _change = change
    _fetch(0)

  be _fetch(failures: U64) =>
    let writer: _Writer tag = this
    _server.fetch(_branch, writer~_prepare(failures) where depth = 1)

  be _prepare(failures: U64, result: _Fetch) =>
    let snapshot =
      match \exhaustive\ result
      | let s: git.Snapshot => s
      | let err: https.Failure =>
        _retry(err, failures)
        return
      end
    let path: String = "CHANGELOG.md"
    let contents =
      match \exhaustive\ snapshot.file(path)
      | let old: String =>
        try _change(old)? else
          _Fail(_env, "Cannot add the PR to CHANGELOG.md.")
          return
        end
      | let err: git.GitError =>
        _Fail(_env, "Cannot read CHANGELOG.md. " + err.string())
        return
      end
    let message: String =
      "Update CHANGELOG for PR #" + _change.number.string() + "\n"
    let edit = git.Put(path, contents)
    match \exhaustive\ snapshot.edit([edit], _author, message)
    | let update: git.Update =>
      match update.new_id
      | let id: git.ObjectId =>
        let writer: _Writer tag = this
        _server.push(update, writer~_pushed(failures, id))
      else
        _Fail(_env, "The changelog edit produced no commit.")
      end
    | let err: git.GitError => _Fail(_env, "Cannot commit. " + err.string())
    end

  be _pushed(failures: U64, id: git.ObjectId, result: _Push) =>
    match \exhaustive\ result
    | None => _env.out.print("Pushed " + id.hex)
    | git.UnknownOutcome =>
      _env.out.print("Checking whether the branch contains " + id.hex)
      _verify(id, 2)
    | let err: https.Failure => _retry(err, failures)
    end

  fun _retry(err: https.Failure, failures: U64) =>
    match _Retry.write(err, failures)
    | let seconds: U64 =>
      _After(
        _env,
        err.string(),
        seconds,
        {()(writer: _Writer tag = this) => writer._fetch(failures + 1) } val)
    else
      _Fail(_env, "Cannot update the branch. " + err.string())
    end

  fun _verify(id: git.ObjectId, depth: U16) =>
    let writer: _Writer tag = this
    _server.fetch(_branch, writer~_verified(id, depth), depth)

  be _verified(id: git.ObjectId, depth: U16, result: _Fetch) =>
    match \exhaustive\ result
    | let snapshot: git.Snapshot =>
      let found = snapshot.includes(id)
      match \exhaustive\ _Retry.verify(found, depth)
      | true =>
        _env.out.print("Confirmed " + id.hex)
        return
      | let more: U16 =>
        _verify(id, more)
        return
      | false =>
        match found
        | let err: git.GitError => _env.err.print(err.string())
        else _env.err.print("The commit was absent from the branch history.")
        end
      end
    | let err: https.Failure => _env.err.print(err.string())
    end
    // Even a complete negative search can race a push still in flight.
    _Fail(_env, "Check for " + id.hex + " before rerunning the action.")
