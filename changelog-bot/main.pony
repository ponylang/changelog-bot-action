use "cli"
use "files"
use "net"
use "pony_test"
use req = "github_rest_api/request"

actor Main
  """
  Update the changelog for a GitHub push event.
  """
  new create(env: Env) =>
    """
    Read the event and look for the merged pull request.
    """
    ifdef "changelog_tests" then
      PonyTest(env, _Tests)
    else
      let vars = EnvVars(env.vars)
      let token =
        try req.MakeGitHubToken(vars("GITHUB_TOKEN")?) as req.GitHubToken
        else
          _Fail(env, "Set GITHUB_TOKEN to a GitHub token.")
          return
        end
      let auth = FileAuth(env.root)
      let event =
        try
          let file = File.open(FilePath(auth, vars("GITHUB_EVENT_PATH")?))
          if file.errno() isnt FileOK then error end
          let data: String val = file.read_string(file.size())
          let status = file.errno()
          file.dispose()
          if status isnt FileOK then error end
          _Event.parse(data)?
        else
          _Fail(env, "Cannot read a push from GITHUB_EVENT_PATH.")
          return
        end

      try
        let roots =
          try FilePath(auth, vars("SSL_CERT_FILE")?)
          else _SystemRoots(auth)?
          end
        let ssl =
          recover val
            SSLContext .> set_client_verify(true) .> set_authority(roots)?
          end
        let creds = req.Credentials(TCPConnectAuth(env.root), token, ssl)
        _Lookup(env, event, creds, roots).start()
      else
        _Fail(env, "Cannot load the TLS certificate bundle.")
      end
    end

primitive _SystemRoots
  fun apply(auth: FileAuth): FilePath ? =>
    for path in
      [ "/etc/ssl/certs/ca-certificates.crt"
        "/etc/pki/tls/certs/ca-bundle.crt"
        "/etc/ssl/cert.pem" ].values()
    do
      try
        let file = FilePath(auth, path).canonical()?
        if FileInfo(file)?.file then return file end
      end
    end
    error

primitive _Fail
  fun apply(env: Env, message: String) =>
    env.err.print(message)
    env.exitcode(1)
