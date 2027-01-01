///|
/// Half-open UTF-16 indices into the original block, suitable for JS String.slice.
#derive(@json.ToJson)
pub struct QuoteSpan {
  start_utf16 : Int32
  end_utf16 : Int32
  raw_quote : String
}

///|
#derive(@json.ToJson)
pub struct RefResult {
  doc_id : String
  block : String
  quote : String
  status : Status
  span : QuoteSpan?
  checks : Array[Check]
}

///|
#derive(@json.ToJson)
pub struct RefReport {
  schema : String
  status : Status
  summary : Summary
  refs : Array[RefResult]
}

///|
pub fn RefReport::text(self : RefReport) -> String {
  let out = self.summary.header(self.status)
  for i, item in self.refs {
    out.write_string(
      "\nrefs[\{i}] [\{item.status.label()}] \{item.doc_id} / \{item.block}  \{Json::string(item.quote).stringify()}",
    )
    write_checks(out, item.checks)
    if item.span is Some(span) {
      out.write_string(
        "\n    原文 UTF-16 [\{span.start_utf16}, \{span.end_utf16}) \{Json::string(span.raw_quote).stringify()}",
      )
    }
  }
  out.to_string()
}

///|
/// ECMAScript whitespace includes BOM but excludes NEL and information separators.
/// Record each retained UTF-16 unit's original index, including both halves of a pair.
fn compact_ref(text : String, offsets? : Array[Int32]) -> String {
  let out = StringBuilder()
  let mut pos = 0
  for c in text {
    let width = c.utf16_len()
    let space = match c {
      '\ufeff' => true
      '\u001c'..<='\u001f' | '\u0085' => false
      _ => upstream_space(c)
    }
    if !space {
      out.write_char(c)
      if offsets is Some(map) {
        map.push(pos)
        if width == 2 {
          map.push(pos + 1)
        }
      }
    }
    pos += width
  }
  out.to_string()
}

///|
/// First and last occurrence must agree, including when the occurrences overlap.
fn find_excerpt(
  raw : String,
  needle : String,
  origin : Origin,
  checks : Array[Check],
) -> QuoteSpan? {
  guard !needle.is_empty() else { return None }
  let offsets = []
  let view = compact_ref(raw, offsets~)
  guard view.find(needle) is Some(first) else {
    checks.push(
      origin.check(
        "QUOTE_MISMATCH",
        Fail,
        "指定文本块中找不到这段引文",
      ),
    )
    return None
  }
  if view.rev_find(needle) != Some(first) {
    checks.push(
      origin.check(
        "QUOTE_AMBIGUOUS",
        Review,
        "同一文本块有多处匹配，请延长引文",
      ),
    )
    return None
  }
  let start = offsets[first]
  let end = offsets[first + needle.length() - 1] + 1
  checks.push(
    origin.check("QUOTE_OK", Pass, "引文在指定文本块中唯一匹配"),
  )
  Some({
    start_utf16: start,
    end_utf16: end,
    raw_quote: raw[start:end].to_owned(),
  })
}

///|
fn check_ref(
  item : Node,
  doc : DocumentIR?,
  origin : Origin,
  id : String,
  quote : String,
  checks : Array[Check],
) -> QuoteSpan? raise InputError {
  let needle = compact_ref(quote)
  if needle.is_empty() {
    checks.push(origin.check("EMPTY_QUOTE", Fail, "引文为空"))
  }
  let loc = item.nested_location()
  guard doc is Some(ir) else {
    checks.push(
      origin.check("SOURCE_IR_MISSING", Review, "缺少指定文档的 IR"),
    )
    return None
  }
  guard ir.blocks.get(id) is Some(block) else {
    checks.push(
      origin.check(
        "LOCATION_NOT_FOUND",
        Fail,
        "指定文档中找不到该文本块",
      ),
    )
    return None
  }
  if block.has_hidden_text() {
    checks.push(hidden_block(origin))
    return None
  }
  let kind : String? = block.optional("type")
  guard kind is Some(k) && (plain_block(k) || k == "shape_text") else {
    checks.push(
      origin.check(
        "UNSUPPORTED_EVIDENCE_KIND",
        Review,
        "需要明确的文本块类型",
        observed?=kind,
      ),
    )
    return None
  }
  if loc is Some(want) {
    checks.append(block_location_issues(want, block, origin))
  }
  compare_cite(block, origin, checks)
  let text : String? = block.optional("text")
  guard text is Some(raw) else {
    checks.push(
      origin.check(
        "SOURCE_TEXT_MISSING",
        Review,
        "指定位置缺少可比对的来源文本",
      ),
    )
    return None
  }
  find_excerpt(raw, needle, origin, checks)
}

///|
/// Verify a nonempty array of {doc_id, block, quote, cite?, loc?} against IR 0.3.
/// No claim, target ownership or fact-source checks are implied by this mode.
pub fn verify_refs(
  ir : Array[Source],
  refs : Source,
) -> RefReport raise InputError {
  guard refs.value is Array(items) && !items.is_empty() else {
    raise InputError("\{refs.name} 需要非空引文数组")
  }
  let docs = read_ir(ir)
  let results : Array[RefResult] = []
  for i, value in items {
    let item : Node = { value, path: "\{refs.name}[\{i}]", }
    let doc_id = item.id("doc_id")
    let block = item.id("block")
    let quote : String = item.field("quote")
    let origin = {
      ..no_origin,
      doc: Some(doc_id),
      cite: item.optional("cite"),
    }
    let checks = []
    let span = check_ref(item, docs.get(doc_id), origin, block, quote, checks)
    results.push({
      doc_id,
      block,
      quote,
      status: checks_status(checks),
      span,
      checks,
    })
  }
  let (status, summary) = summarize(results.iter().map(r => r.status))
  { schema: "suzhi-refs-check/1", status, summary, refs: results, }
}
