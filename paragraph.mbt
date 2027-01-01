///|
fn Node::has_hidden_text(self : Node) -> Bool raise InputError {
  let flags : Array[String]? = self.optional("flags")
  flags is Some(items) &&
  items.any(f => f.has_prefix("hidden:") || f is ("partly_hidden" | "deleted"))
}

///|
fn hidden_block(origin : Origin) -> Check {
  origin.check(
    "HIDDEN_SOURCE",
    Review,
    "文本被标记为隐藏、部分隐藏或已删除，需核对可见原件",
  )
}

///|
fn verify_block(
  ev : Node,
  quote : String?,
  ir : DocumentIR,
  evidence_kind : String,
  origin : Origin,
  checks : Array[Check],
) -> Unit raise InputError {
  let offset : Int32? = ev.optional("sentence_offset")
  let explicit : String? = ev.optional("block")
  let block_id = if offset is None && explicit is None {
    ev.id("id") |> Some
  } else {
    explicit
  }
  guard block_id is Some(id) && ir.blocks.get(id) is Some(block) else {
    checks.push(
      origin.check(
        "LOCATION_NOT_FOUND",
        Fail,
        "找不到引文指定的文本块",
        expected?=block_id,
      ),
    )
    return
  }
  let kind : String? = block.optional("type")
  if kind is Some(actual) && actual != evidence_kind {
    checks.push(
      origin.check(
        "LOCATION_MISMATCH",
        Fail,
        "IR 块类型与证据类型不符",
        expected=evidence_kind,
        observed=actual,
      ),
    )
    return
  }
  if ev.has_hidden_text() || block.has_hidden_text() {
    checks.push(hidden_block(origin))
    return
  }
  if kind is None && evidence_kind != "paragraph" {
    checks.push(ambiguous_location(origin))
    return
  }
  let loc = ev.nested_location()
  let shape = evidence_kind == "shape_text"
  if shape {
    guard loc is Some(want) else {
      checks.push(ambiguous_location(origin))
      return
    }
    let slide : Int32? = want.optional("slide")
    let name : String? = want.optional("shape")
    let id = want.coordinate("shape_id")
    guard slide is Some(n) &&
      n > 0 &&
      ((name is Some(s) && !s.is_empty()) || id is Some(_)) else {
      checks.push(ambiguous_location(origin))
      return
    }
  }
  if loc is Some(want) {
    let issues = block_location_issues(want, block, origin, shape~)
    checks.append(issues)
    if shape && !issues.is_empty() {
      return
    }
  }
  compare_text(block, block.optional("text"), quote, origin, checks, offset?)
}

///|
/// A block ID identifies text, but cannot prove a separately declared page or section.
fn block_location_issues(
  want : Node,
  block : Node,
  origin : Origin,
  shape~ : Bool,
) -> Array[Check] raise InputError {
  let checks = []
  let loc = block.nested_location()
  let fields = if shape {
    ["page", "slide", "section", "shape", "shape_id"]
  } else {
    ["page", "slide", "section"]
  }
  for field in fields {
    guard want.coordinate(field) is Some(expected) else { continue }
    let observed = match loc {
      None => None
      Some(got) => got.coordinate(field)
    }
    guard observed is Some(actual) &&
      !(expected is (String("") | Array([]))) &&
      !(expected is Number(n, ..) && n <= 0 && field != "shape_id") else {
      checks.push(
        origin.check(
          "LOCATION_AMBIGUOUS",
          Review,
          "无法核对文本块坐标 " + field,
          expected=location_label(expected),
          observed?=observed.map(location_label),
        ),
      )
      continue
    }
    if expected != actual {
      checks.push(
        origin.check(
          "LOCATION_MISMATCH",
          Fail,
          "文本块坐标 " + field + " 不符",
          expected=location_label(expected),
          observed=location_label(actual),
        ),
      )
    }
  }
  checks
}

// Upstream first searches the raw block, then its normalized form. Only the
// supplied code-point offset is admissible in either coordinate system.

///|
fn compare_sentence(
  raw : String,
  quote : String,
  offset : Int32,
  origin : Origin,
) -> Check {
  let original = raw.to_array()
  let normalized = clean(raw).to_array()
  let width = quote.char_length()
  let raw_valid = offset >= 0 && offset < original.length()
  let normalized_valid = offset >= 0 && offset < normalized.length()
  let at_raw = if raw_valid {
    Some(String::from_array(original[offset:]))
  } else {
    None
  }
  if width <= 240 &&
    at_raw is Some(s) &&
    !upstream_space(original[offset]) &&
    clean(s).has_prefix(quote) {
    return origin.check(
      "QUOTE_OK",
      Pass,
      "引文与段落原文码点偏移 \{offset} 相符",
    )
  }
  let at_normalized = if normalized_valid {
    Some(
      String::from_array(
        normalized[offset:offset + width.min(normalized.length() - offset)],
      ),
    )
  } else {
    None
  }
  if width <= 240 && at_normalized == Some(quote) {
    return origin.check(
      "QUOTE_OK",
      Pass,
      "引文与规范化段落码点偏移 \{offset} 相符",
    )
  }
  let detail = match at_normalized {
    Some(s) => "规范化位置读到 \{Json::string(s).stringify()}"
    None => "规范化位置越界"
  }
  let observed = at_raw.map(s => String::from_iter(s.iter().take(width)))
  origin.check(
    "QUOTE_MISMATCH",
    Fail,
    "段落码点偏移 \{offset} 引文不符，\{detail}",
    expected=quote,
    observed?,
  )
}
