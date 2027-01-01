///|
test "full raw excerpt is available past the graph's 240-scalar prefix" {
  let prefix = "甲".repeat(240) + "📌 "
  let raw = prefix + "😀 \n𠮷  "
  let checks = []
  let span = find_excerpt(raw, "😀𠮷", no_origin, checks).unwrap()
  assert_eq(span.start_utf16, 243)
  assert_eq(span.end_utf16, 249)
  assert_eq(span.raw_quote, "😀 \n𠮷")
  assert_eq(checks.map(c => c.code), ["QUOTE_OK"])
}

///|
test "ref whitespace follows ECMAScript and preserves Unicode and numeric distinctions" {
  assert_eq(compact_ref(" \uFEFF\t\u3000甲\r\n乙\u00a0\u2028"), "甲乙")
  assert_eq(compact_ref("甲\u001c\u0085\u200b乙"), "甲\u001c\u0085\u200b乙")
  for
    quote in [
      "-12元", "−１２元", "−12万", "−13元", "e\u0301", "不得",
    ] {
    let checks = []
    let span = find_excerpt(
      "金额为−12元。é。", quote, no_origin, checks,
    )
    assert_true(span is None)
    assert_eq(checks.map(c => c.code), ["QUOTE_MISMATCH"])
  }
}

///|
test "overlapping and whitespace-separated duplicate excerpts never pick a winner" {
  for
    pair in [
      ("甲甲甲", "甲甲"),
      ("😀 😀😀", "😀😀"),
      ("归档。归\n档。", "归档"),
    ] {
    let checks = []
    assert_true(find_excerpt(pair.0, pair.1, no_origin, checks) is None)
    assert_eq(checks.map(c => c.code), ["QUOTE_AMBIGUOUS"])
    assert_eq(checks_status(checks).exit_code(), 3)
  }
}

///|
test "document-local block IDs and independent cite diagnostics" {
  fn ir(id : String, text : String) -> Source {
    {
      name: id,
      value: {
        "ir_version": "0.3",
        "doc": { "doc_id": Json::string(id) },
        "tables": [],
        "blocks": [
          {
            "id": "b",
            "type": "paragraph",
            "text": Json::string(text),
            "cite": "第1页",
          },
        ],
      },
    }
  }
  let refs : Source = {
    name: "refs",
    value: [
      { "doc_id": "A", "block": "b", "quote": "未开放" },
      { "doc_id": "B", "block": "b", "quote": "未开放", "cite": "第2页" },
      { "doc_id": "B", "block": "b", "quote": "未开放", "cite": "第1页" },
      { "doc_id": "C", "block": "b", "quote": "未开放" },
    ],
  }
  let report = verify_refs([ir("A", "已开放"), ir("B", "未开放")], refs)
  assert_eq(report.summary.pass, 1)
  assert_eq(report.summary.review, 1)
  assert_eq(report.summary.fail, 2)
  assert_eq(report.refs[0].checks[0].code, "QUOTE_MISMATCH")
  assert_eq(report.refs[1].checks.map(c => c.code), [
    "LOCATION_MISMATCH", "QUOTE_OK",
  ])
  assert_eq(report.refs[1].checks[0].observed, Some("第1页"))
  assert_eq(report.refs[2].span.unwrap().raw_quote, "未开放")
  assert_eq(report.refs[3].checks[0].code, "SOURCE_IR_MISSING")
}

///|
test "hidden, untyped and visual material cannot certify a literal ref" {
  let ir : Source = {
    name: "ir",
    value: {
      "ir_version": "0.3",
      "doc": { "doc_id": "A" },
      "tables": [],
      "blocks": [
        {
          "id": "h",
          "type": "shape_text",
          "text": "归档",
          "flags": ["hidden:excluded"],
        },
        { "id": "x", "type": "chart", "text": "归档" },
        { "id": "b", "text": "归档" },
        { "id": "m", "type": "list_item" },
      ],
    },
  }
  let refs : Source = {
    name: "refs",
    value: [
      { "doc_id": "A", "block": "h", "quote": "归档" },
      { "doc_id": "A", "block": "x", "quote": "归档" },
      { "doc_id": "A", "block": "b", "quote": "归档" },
      { "doc_id": "A", "block": "m", "quote": "归档" },
    ],
  }
  let report = verify_refs([ir], refs)
  assert_eq(report.status.exit_code(), 3)
  assert_eq(report.summary.review, 4)
  assert_true(report.refs.all(r => r.span is None))
  assert_eq(report.refs.map(r => r.checks[0].code), [
    "HIDDEN_SOURCE", "UNSUPPORTED_EVIDENCE_KIND", "UNSUPPORTED_EVIDENCE_KIND", "SOURCE_TEXT_MISSING",
  ])
}
