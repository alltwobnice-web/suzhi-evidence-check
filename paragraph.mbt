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
  if evidence_kind == "shape_text" {
    guard kind == Some("shape_text") &&
      ev.nested_location() is Some(want) &&
      block.nested_location() is Some(got) else {
      checks.push(ambiguous_location(origin))
      return
    }
    let slide : Int32? = want.optional("slide")
    let name : String? = want.optional("shape")
    let id : Json? = want.optional("shape_id")
    guard slide is Some(n) &&
      n > 0 &&
      ((name is Some(s) && !s.is_empty()) || id is Some(_)) else {
      checks.push(ambiguous_location(origin))
      return
    }
    for field in ["slide", "shape", "shape_id"] {
      if want.optional(field) is Some(expected) {
        guard got.optional(field) is Some(observed) else {
          checks.push(ambiguous_location(origin))
          return
        }
        if expected != observed {
          checks.push(
            origin.check(
              "LOCATION_MISMATCH",
              Fail,
              "幻灯片文本框坐标 " + field + " 不符",
              expected=location_label(expected),
              observed=location_label(observed),
            ),
          )
          return
        }
      }
    }
  }
  compare_text(block, block.optional("text"), quote, origin, checks, offset?)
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
