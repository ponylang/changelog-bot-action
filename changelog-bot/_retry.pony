use "time"
use req = "github_rest_api/request"
use git = "git"
use https = "git/https"

primitive _Retry
  fun lookup(err: req.RequestError, failures: U64, now: I64): (U64 | None) =>
    if failures >= 5 then return None end
    let delay = U64(60) << failures
    match err
    | let limited: req.RateLimited =>
      match limited.retry_at()
      | let deadline: I64 if deadline > now =>
        let wait = deadline.u64() - now.u64()
        if wait > (U64.max_value() / 1_000_000_000) then return None end
        delay.max(wait)
      else
        delay
      end
    | let failed: req.ConnectionFailed
    | req.RequestNotSent | req.ConnectionClosedEarly | req.RequestTimedOut =>
      delay
    end

  fun write(err: https.Failure, failures: U64): (U64 | None) =>
    if failures >= 5 then return None end
    match err
    | git.StaleRef | git.Rejected | https.TransportError =>
      U64(10) << failures
    | let status: https.Status =>
      if (status.code < 500) and (status.code != 429) then return None end
      U64(10) << failures
    end

  fun verify(result: (Bool | git.GitError), depth: U16): (Bool | U16) =>
    match result
    | true => true
    | git.MissingObject if depth < 64 => depth * 2
    else false
    end

primitive _After
  fun apply(env: Env, reason: String, seconds: U64, run: {()} val) =>
    env.out.print(reason + " Retrying in " + seconds.string() + "s.")
    let notify =
      object iso is TimerNotify
        let _run: {()} val = run
        fun ref apply(timer: Timer, count: U64): Bool =>
          _run()
          false
      end
    Timers()(Timer(consume notify, seconds * 1_000_000_000))
