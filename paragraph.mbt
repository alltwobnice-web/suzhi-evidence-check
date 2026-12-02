///|
fn verify_paragraph(
  ev : Node,
  quote : String?,
  ir : DocumentIR,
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
        "找不到引文指定的段落",
        expected?=block_id,
      ),
    )
    return
  }
  let kind : String? = block.optional("type")
  if kind is Some(actual) && actual != "paragraph" {
    checks.push(
      origin.check(
        "LOCATION_MISMATCH",
        Fail,
        "IR 块类型与普通段落不符",
        expected="paragraph",
        observed=actual,
      ),
    )
    return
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
