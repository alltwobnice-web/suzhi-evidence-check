///|
/// An application can supply parsed JSON directly and handle typed diagnostics.
fn audit() -> @checker.Report raise @checker.InputError {
  let graph : @checker.Source = {
    name: "graph",
    value: {
      "schema": "hkg-graph/2.1",
      "documents": [{ "doc": "A", "fact_source": true }],
      "events": [],
      "relations": [{ "id": "R", "evidence": ["p1"] }],
      "evidence": [
        { "id": "p1", "kind": "paragraph", "doc": "A", "quote": "已归档" },
      ],
    },
  }
  let ir : @checker.Source = {
    name: "ir",
    value: {
      "ir_version": "0.3",
      "doc": { "doc_id": "A" },
      "tables": [],
      "blocks": [{ "id": "p1", "type": "paragraph", "text": "待归档" }],
    },
  }
  let chain : @checker.Source = {
    name: "chain",
    value: {
      "schema": "suzhi-chain/1",
      "steps": [
        {
          "step_id": "S1",
          "claim": "记录已归档",
          "target": { "kind": "relation", "id": "R" },
          "evidence_ids": ["p1"],
        },
      ],
    },
  }
  @checker.verify(graph, [ir], chain)
}

///|
fn main {
  let report = audit() catch { @checker.InputError(message) => abort(message) }
  for step in report.steps {
    for check in step.checks {
      if check.status is Fail {
        println(
          "\{step.step_id} \{check.code}：\{check.expected.unwrap_or("")} / \{check.observed.unwrap_or("")}",
        )
      }
    }
  }
}

///|
test "consumer reads the public report and failure fields" {
  let report = audit()
  assert_true(report.status is Fail)
  assert_eq(report.summary.fail, 1)
  let issue = report.steps[0].checks[1]
  assert_eq(issue.code, "QUOTE_MISMATCH")
  assert_eq(issue.expected, Some("已归档"))
  assert_eq(issue.observed, Some("待归档"))
}

///|
test "a renderer can use a verified UTF-16 range without a graph" {
  let text = "📌 集合点\n设在 2 号门。"
  let source : @checker.Source = {
    name: "handbook",
    value: {
      "ir_version": "0.3",
      "doc": { "doc_id": "H" },
      "blocks": [
        { "id": "H:notice", "type": "list_item", "text": Json::string(text) },
      ],
      "tables": [],
    },
  }
  let refs : @checker.Source = {
    name: "refs",
    value: [
      { "doc_id": "H", "block": "H:notice", "quote": "集合点设在2号门" },
    ],
  }
  let report = @checker.verify_refs([source], refs)
  assert_true(report.status is Pass)
  let span = report.refs[0].span.unwrap()
  assert_eq(span.start_utf16, 3)
  assert_eq(span.end_utf16, 14)
  assert_eq(text[span.start_utf16:span.end_utf16].to_owned(), span.raw_quote)
}
