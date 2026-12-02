///|
fn compare_text(
  ir : Node,
  expected : String?,
  origin : Origin,
  checks : Array[Check],
  offset? : Int32,
) -> Unit raise InputError {
  let ir_cite : String? = ir.optional("cite")
  if origin.cite is Some(graph_cite) &&
    !graph_cite.is_empty() &&
    ir_cite is Some(actual) &&
    !actual.is_empty() &&
    graph_cite != actual {
    checks.push(
      origin.check(
        "LOCATION_MISMATCH",
        Fail,
        "图谱和解析材料的出处不同",
        expected=graph_cite,
        observed=actual,
      ),
    )
  }
  let raw : String? = ir.optional("text")
  guard raw is Some(text) else {
    checks.push(
      origin.check(
        "SOURCE_TEXT_MISSING",
        Review,
        "指定位置缺少可比对的来源文本",
        expected?,
      ),
    )
    return
  }
  guard expected is Some(quote) else { return }
  if offset is Some(n) {
    checks.push(compare_sentence(text, quote, n, origin))
  } else if quote == quote_of(text) {
    checks.push(origin.check("QUOTE_OK", Pass, "指定位置的引文相符"))
  } else {
    checks.push(
      origin.check(
        "QUOTE_MISMATCH",
        Fail,
        "指定位置的原文与图谱引文不同",
        expected=quote,
        observed=text,
      ),
    )
  }
}

///|
fn verify_cell(
  ev : Node,
  quote : String?,
  ir : DocumentIR,
  origin : Origin,
  checks : Array[Check],
) -> Unit raise InputError {
  let missing = origin.check(
    "LOCATION_NOT_FOUND",
    Fail,
    "未找到指定表、工作表、行号或列键",
  )
  guard ev.lookup("loc") is Some(value) && !(value is Null) else {
    checks.push(missing)
    return
  }
  let loc = ev.child("loc")
  let key : String? = loc.optional("table")
  let sheet : String? = loc.optional("sheet")
  let row : Int32? = loc.optional("row")
  let col : String? = loc.optional("col")
  guard key is Some(id) &&
    ir.tables.get(id) is Some(table) &&
    sheet is Some(expected) &&
    !expected.is_empty() &&
    table.sheet is Some(actual) else {
    checks.push(missing)
    return
  }
  if expected != actual {
    checks.push(
      origin.check(
        "LOCATION_MISMATCH",
        Fail,
        "工作表名称不符",
        expected~,
        observed=actual,
      ),
    )
    return
  }
  guard row is Some(r) &&
    col is Some(c) &&
    table.rows.get(r) is Some(cells) &&
    cells.get(c) is Some(cell) else {
    checks.push(missing)
    return
  }
  compare_text(cell, quote, origin, checks)
}

///|
fn verify_reference(
  id : String,
  direct : Array[String],
  graph : Graph,
  ir_docs : Map[String, DocumentIR],
  checks : Array[Check],
) -> Unit raise InputError {
  let base : Origin = { ..no_origin, id: Some(id), }
  let owned = direct.contains(id)
  guard graph.evidence.get(id) is Some(ev) else {
    checks.push(
      base.check("EVIDENCE_NOT_FOUND", Fail, "图谱中找不到该证据"),
    )
    if !owned {
      checks.push(
        base.check(
          "EVIDENCE_NOT_ON_TARGET",
          Fail,
          "该证据不属于目标对象的直接引用",
        ),
      )
    }
    return
  }
  let doc_id = ev.id("doc")
  let origin = { ..base, doc: Some(doc_id), cite: ev.optional("cite"), }
  if !owned {
    checks.push(
      origin.check(
        "EVIDENCE_NOT_ON_TARGET",
        Fail,
        "该证据不属于目标对象的直接引用",
      ),
    )
  }
  guard graph.documents.get(doc_id) is Some(doc) else {
    checks.push(
      origin.check("DOC_NOT_FOUND", Fail, "找不到证据所属文档"),
    )
    return
  }
  let fact : Bool = doc.field("fact_source")
  if !fact {
    checks.push(
      origin.check(
        "NON_FACT_SOURCE",
        Fail,
        "该文档已被排除为事实来源",
      ),
    )
  } else if owned {
    checks.push(
      origin.check(
        "REFERENCE_OK",
        Pass,
        "目标直接引用了该事实文档中的证据",
      ),
    )
  }
  let kind : String = ev.field("kind")
  let format = doc.document_format()
  let source = ir_docs.get(doc_id)
  if source is None {
    checks.push(
      origin.check(
        "SOURCE_IR_MISSING",
        Review,
        "指定目录中缺少该文档的 IR",
      ),
    )
  }
  let source_format = match format {
    Some(_) => format
    None => source.bind(ir => ir.format)
  }
  if kind != "paragraph" &&
    !(kind == "table_cell" && source_format == Some("xlsx")) {
    checks.push(
      origin.check(
        "UNSUPPORTED_EVIDENCE_KIND",
        Review,
        "该证据类型尚待人工核对 \{kind}",
      ),
    )
    return
  }
  let declared : String? = ev.optional("quote")
  let quote = match declared {
    Some(s) if !clean(s).is_empty() => Some(s)
    _ => {
      checks.push(
        origin.check(
          "EMPTY_QUOTE",
          Fail,
          "图谱引文为空",
          expected?=declared,
        ),
      )
      None
    }
  }
  guard source is Some(ir) else { return }
  if kind == "paragraph" {
    verify_paragraph(ev, quote, ir, origin, checks)
  } else if ir.format is Some(actual) && actual != "xlsx" {
    checks.push(
      origin.check(
        "LOCATION_MISMATCH",
        Fail,
        "解析文档格式与图谱不符",
        expected="xlsx",
        observed=actual,
      ),
    )
  } else {
    verify_cell(ev, quote, ir, origin, checks)
  }
}

///|
fn check_status(
  step : Step,
  object : Node,
  checks : Array[Check],
) -> Unit raise InputError {
  guard step.asserted is Some(expected) else { return }
  let observed = object.realization("realization")
  let check = match observed {
    None | Some("unknown") =>
      no_origin.check(
        "STATUS_UNDETERMINED",
        Review,
        "图谱事件状态待判定",
        expected~,
        observed?,
      )
    Some(value) if expected == "unknown" =>
      no_origin.check(
        "STATUS_UNDETERMINED",
        Review,
        "步骤声明的事件状态待判定",
        expected~,
        observed=value,
      )
    Some(value) if value == expected =>
      no_origin.check(
        "STATUS_OK",
        Pass,
        "事件状态一致",
        expected~,
        observed=value,
      )
    Some(value) =>
      no_origin.check(
        "STATUS_MISMATCH",
        Fail,
        "步骤声明与图谱事件状态不同",
        expected~,
        observed=value,
      )
  }
  checks.push(check)
}

///|
fn verify_step(
  step : Step,
  graph : Graph,
  ir : Map[String, DocumentIR],
) -> StepResult raise InputError {
  let checks = []
  let targets = if step.target.kind == "event" {
    graph.events
  } else {
    graph.relations
  }
  if step.evidence_ids.is_empty() {
    checks.push(no_origin.check("NO_EVIDENCE", Fail, "步骤未指定证据"))
  }
  if targets.get(step.target.id) is Some(object) {
    let direct : Array[String] = object.field("evidence")
    for id in step.evidence_ids {
      verify_reference(id, direct, graph, ir, checks)
    }
    check_status(step, object, checks)
  } else {
    checks.push(
      no_origin.check(
        "TARGET_NOT_FOUND",
        Fail,
        "图谱中找不到指定目标",
      ),
    )
  }
  let mut status = Pass
  for check in checks {
    status = status.combine(check.status)
  }
  {
    step_id: step.step_id,
    claim: step.claim,
    target: step.target,
    status,
    checks,
  }
}

///|
/// Check already-parsed inputs in memory. No file, network, or environment access.
pub fn verify(
  graph : Source,
  ir : Array[Source],
  chain : Source,
) -> Report raise InputError {
  let graph = read_graph(graph.root())
  let ir = read_ir(ir)
  let steps = []
  let mut pass = 0
  let mut fail_count = 0
  let mut review = 0
  let mut status = Pass
  for step in read_steps(chain.root()) {
    let result = verify_step(step, graph, ir)
    status = status.combine(result.status)
    match result.status {
      Pass => pass += 1
      Fail => fail_count += 1
      Review => review += 1
    }
    steps.push(result)
  }
  {
    schema: "suzhi-check/1",
    status,
    summary: { pass, fail: fail_count, review, },
    steps,
  }
}
