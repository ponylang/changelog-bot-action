use editor = "../_corral/editor"
use peg = "peg"

class val _Change
  let number: I64
  let _entry: String
  let _sections: Array[String] val

  new val create(
    id: I64,
    title: String,
    url: String,
    labels: Array[String] val)
  =>
    number = id
    _entry = title + " ([PR #" + id.string() + "](" + url + "))"
    let sections = recover iso Array[String] end
    for label in labels.values() do
      match label
      | "changelog - fixed" => sections.push("fixed")
      | "changelog - added" => sections.push("added")
      | "changelog - changed" => sections.push("changed")
      end
    end
    _sections = consume sections

  fun empty(): Bool => _sections.size() == 0

  fun apply(old: String): String ? =>
    let source = peg.Source.from_string(old)
    match recover val editor.ChangelogParser().parse(source) end
    | (_, let tree: peg.AST) =>
      let log = editor.Changelog(tree)?
      log.create_unreleased()
      for section in _sections.values() do log.add_entry(section, _entry)? end
      log.string()
    else
      error
    end
