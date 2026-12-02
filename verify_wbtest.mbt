// Fixed values produced by the upstream clean() with Python Unicode 15.1.

///|
test "NFKC and the producer's dash and whitespace classes" {
  for
    pair in [
      ("　计划：\t开放　ＡＢＣ１２３　", "计划: 开放 ABC123"),
      ("‐‑‒–—―−－~～", "----------"),
      ("库存\u001c\u001d\u0085\u2003\u2029  正常", "库存 正常"),
      (
        "Ａe\u0301 丽麗 ﬃ ① ㍿ 𝕂 🧪 𠮷", "Aé 丽麗 ffi 1 株式会社 K 🧪 𠮷",
      ),
      ("\u1100\u1161\u11a8 ＋９．５％", "각 +9.5%"),
      ("冻结：－１２．５万元", "冻结:-12.5万元"),
      ("　A\r\n  B　", "A B"),
      ("  计划：不开放  ", "计划:不开放"),
    ] {
    assert_eq(clean(pair.0), pair.1)
  }
}

///|
test "truncate the normalized sequence at the 240th scalar" {
  let prefix = "甲".repeat(239)
  assert_eq(quote_of(prefix + "😀后"), prefix + "😀")
  assert_eq(quote_of("ﬃ" + "😀".repeat(238)), "ffi" + "😀".repeat(237))
}

///|
test "anchors use raw and normalized code-point coordinates" {
  let s = "😀ﬃ  甲。    复核。"
  let raw = compare_sentence(s, "复核。", 10, no_origin)
  let norm = compare_sentence(s, "复核。", 8, no_origin)
  assert_eq(raw.code, "QUOTE_OK")
  assert_true(raw.message.contains("原文码点"))
  assert_eq(norm.code, "QUOTE_OK")
  assert_true(norm.message.contains("规范化段落"))
  assert_eq(
    compare_sentence(s, "复核。", 5, no_origin).code,
    "QUOTE_MISMATCH",
  )
}

///|
test "repeated sentences stay at the requested location" {
  let s = "同句。不同。同句。"
  for offset in [0, 6] {
    assert_eq(
      compare_sentence(s, "同句。", offset, no_origin).code,
      "QUOTE_OK",
    )
  }
  for offset in [-1, 1, 3, 9, 999] {
    assert_eq(
      compare_sentence(s, "同句。", offset, no_origin).code,
      "QUOTE_MISMATCH",
    )
  }
  assert_eq(
    compare_sentence("甲。  乙。", "乙。", 2, no_origin).code,
    "QUOTE_MISMATCH",
  )
}

///|
test "sentence length and explicit signs, values, units and negation" {
  for
    quote in [
      "计划:开放 -12元", "计划:不开放 12元", "计划:不开放 -13元",
      "计划:不开放 -12万",
    ] {
    assert_eq(
      compare_sentence("计划：不开放 −12元", quote, 0, no_origin).code,
      "QUOTE_MISMATCH",
    )
  }
  let long = "一".repeat(241)
  assert_eq(compare_sentence(long, long, 0, no_origin).code, "QUOTE_MISMATCH")
}

///|
test "public in-memory API verifies a relation with whole-paragraph evidence" {
  let graph : Source = {
    name: "graph",
    value: {
      "schema": "hkg-graph/2.1",
      "documents": [{ "doc": "D", "fact_source": true }],
      "events": [],
      "relations": [{ "id": "R", "evidence": ["block"] }],
      "evidence": [
        {
          "id": "block",
          "kind": "paragraph",
          "doc": "D",
          "quote": "计划:开放",
        },
      ],
    },
  }
  let source : Source = {
    name: "material",
    value: {
      "ir_version": "0.3",
      "doc": { "doc_id": "D" },
      "tables": [],
      "blocks": [{ "id": "block", "text": "计划：开放" }],
    },
  }
  let chain : Source = {
    name: "chain",
    value: {
      "schema": "suzhi-chain/1",
      "steps": [
        {
          "step_id": "S",
          "claim": "开放计划",
          "target": { "kind": "relation", "id": "R" },
          "evidence_ids": ["block"],
        },
      ],
    },
  }
  let report = verify(graph, [source], chain)
  assert_eq(report.status.exit_code(), 0)
  assert_eq(report.steps[0].checks.map(c => c.code), [
    "REFERENCE_OK", "QUOTE_OK",
  ])
  assert_eq(report.steps[0].claim, "开放计划")
  assert_true(
    @json.to_json(report).stringify().contains("\"schema\":\"suzhi-check/1\""),
  )
}
