use "json"
use git = "git"

class val _Event
  let owner: String
  let repo: String
  let sha: String
  let branch: String
  let subject: String

  new val parse(data: String) ? =>
    let event = JSONNav(JSONParser.parse(data) as JSONValue)
    let parts = event("repository")("full_name").as_string()?.split_by("/")
    if parts.size() != 2 then error end
    owner = parts(0)?
    repo = parts(1)?
    let head = event("head_commit")
    sha = git.ObjectId.from_hex(head("id").as_string()?)?.hex
    subject = head("message").as_string()?.split_by("\n", 2)(0)?
    let reference = event("ref").as_string()?
    branch =
      if reference.at("refs/heads/") then
        reference.trim("refs/heads/".size())
      else
        reference
      end
    if (owner == "") or (repo == "") or (branch == "") then error end

  fun matches(base: String, merged_at: (String | None)): Bool =>
    (base == branch) and (merged_at isnt None)

primitive _NamesPR
  fun apply(subject: String): Bool =>
    try
      let start = subject.rfind("(#")?.usize() + 2
      if (subject.size() < (start + 2)) or (subject(subject.size() - 1)? != ')')
      then
        return false
      end
      for c in subject.trim(start, subject.size() - 1).values() do
        if (c < '0') or (c > '9') then return false end
      end
      true
    else
      false
    end
