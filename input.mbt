///|
/// A parsed JSON value and its diagnostic name (normally a file path).
pub(all) struct Source {
  name : String
  value : Json
}

///|
pub(all) suberror InputError {
  InputError(String)
}

///|
impl Show for InputError with fn output(self, logger) {
  let InputError(message) = self
  logger.write_string(message)
}

///|
priv struct Node {
  value : Json
  path : String
}

///|
fn Source::root(self : Source) -> Node {
  { value: self.value, path: self.name, }
}

///|
fn Node::lookup(self : Node, key : String) -> Json? raise InputError {
  guard self.value is Object(fields) else {
    raise InputError("\{self.path} 应为对象")
  }
  fields.get(key)
}

///|
fn[T : @json.FromJson] Node::field(
  self : Node,
  key : String,
) -> T raise InputError {
  guard self.lookup(key) is Some(value) else {
    raise InputError("\{self.path}.\{key} 缺少字段")
  }
  @json.from_json(value) catch {
    err => raise InputError("\{self.path}.\{key} \{err}")
  }
}

///|
fn[T : @json.FromJson] Node::optional(
  self : Node,
  key : String,
) -> T? raise InputError {
  match self.lookup(key) {
    None | Some(Null) => None
    Some(_) => Some(self.field(key))
  }
}

///|
fn Node::child(self : Node, key : String) -> Node raise InputError {
  { value: self.field(key), path: "\{self.path}.\{key}", }
}

///|
fn Node::entries(self : Node, key : String) -> Array[Node] raise InputError {
  let items : Array[Json] = self.field(key)
  items.mapi((i, value) => { value, path: "\{self.path}.\{key}[\{i}]", })
}

///|
fn Node::id(self : Node, key : String) -> String raise InputError {
  let id : String = self.field(key)
  guard id.trim().length() > 0 else {
    raise InputError("\{self.path}.\{key} 标识符为空")
  }
  id
}

///|
fn[K : Hash + Eq + Show, V] insert_unique(
  index : Map[K, V],
  key : K,
  value : V,
  path : String,
) -> Unit raise InputError {
  if index.contains(key) {
    raise InputError("\{path} 索引键重复 \{key}")
  }
  index[key] = value
}

///|
fn Node::index(
  self : Node,
  collection : String,
  key : String,
) -> Map[String, Node] raise InputError {
  let index = Map([])
  for item in self.entries(collection) {
    insert_unique(index, item.id(key), item, "\{item.path}.\{key}")
  }
  index
}

///|
fn Node::version(
  self : Node,
  key : String,
  expected : String,
) -> Unit raise InputError {
  let value : String = self.field(key)
  if value != expected {
    raise InputError("\{self.path}.\{key} 需要 \{expected}，读到 \{value}")
  }
}

///|
priv struct Graph {
  documents : Map[String, Node]
  events : Map[String, Node]
  relations : Map[String, Node]
  evidence : Map[String, Node]
}

///|
fn read_graph(root : Node) -> Graph raise InputError {
  root.version("schema", "hkg-graph/2.1")
  {
    documents: root.index("documents", "doc"),
    events: root.index("events", "id"),
    relations: root.index("relations", "id"),
    evidence: root.index("evidence", "id"),
  }
}

///|
priv struct TableRow {
  node : Node
  cells : Map[String, Node?]
}

///|
priv struct Table {
  node : Node
  rows : Map[Int32, TableRow?]
}

///|
priv struct DocumentIR {
  format : String?
  blocks : Map[String, Node]
  tables : Map[String, Table?]
}

///|
fn Node::document_format(self : Node) -> String? raise InputError {
  let format : String? = self.optional("format")
  if format is Some(value) && !value.is_empty() {
    return Some(value.to_lower())
  }
  let file : String? = self.optional("file")
  if file is Some(name) {
    for ext in ["xlsx", "pdf", "docx", "pptx"] {
      if name.to_lower().has_suffix("." + ext) {
        return Some(ext)
      }
    }
  }
  None
}

///|
fn[K : Hash + Eq + Show, V] index_location(
  index : Map[K, V?],
  key : K,
  value : V,
  strict : Bool,
  path : String,
) -> Unit raise InputError {
  if index.contains(key) {
    if strict {
      raise InputError("\{path} 索引键重复 \{key}")
    }
    index[key] = None
  } else {
    index[key] = Some(value)
  }
}

///|
fn office_table(format : String?) -> Bool {
  format is Some("xlsx" | "pdf" | "docx" | "pptx")
}

///|
fn read_ir(sources : Array[Source]) -> Map[String, DocumentIR] raise InputError {
  let docs = Map([])
  for source in sources {
    let root = source.root()
    root.version("ir_version", "0.3")
    let doc = root.child("doc")
    let id = doc.id("doc_id")
    let format = doc.document_format()
    let tables = Map([])
    for table in root.entries("tables") {
      let key = table.id("id")
      let rows = Map([])
      let strict = !(format is Some("pdf" | "docx" | "pptx"))
      if office_table(format) || format is None {
        for row in table.entries("rows") {
          let number : Int32 = row.field("row")
          let cells = Map([])
          for cell in row.entries("cells") {
            index_location(
              cells,
              cell.id("col"),
              cell,
              strict,
              "\{cell.path}.col",
            )
          }
          index_location(
            rows,
            number,
            { node: row, cells, },
            strict,
            "\{row.path}.row",
          )
        }
      }
      index_location(
        tables,
        key,
        { node: table, rows, },
        strict,
        "\{table.path}.id",
      )
    }
    let blocks = root.index("blocks", "id")
    insert_unique(docs, id, { format, tables, blocks, }, "\{doc.path}.doc_id")
  }
  docs
}

///|
#derive(@json.ToJson)
pub struct Target {
  kind : String
  id : String
}

///|
priv struct Step {
  step_id : String
  claim : String
  target : Target
  evidence_ids : Array[String]
  asserted : String?
}

///|
fn Node::realization(self : Node, key : String) -> String? raise InputError {
  let value : String? = self.optional(key)
  match value {
    None
    | Some(
      "actual"
      | "planned"
      | "forecast"
      | "requested"
      | "proposed"
      | "negated"
      | "hypothetical"
      | "question"
      | "unknown",
    ) => value
    Some(other) =>
      raise InputError("\{self.path}.\{key} 未知事件状态 \{other}")
  }
}

///|
fn read_steps(root : Node) -> Array[Step] raise InputError {
  root.version("schema", "suzhi-chain/1")
  let entries = root.entries("steps")
  guard !entries.is_empty() else {
    raise InputError("\{root.path}.steps 链为空")
  }
  let seen = Map([])
  let steps = []
  for node in entries {
    let step_id = node.id("step_id")
    insert_unique(seen, step_id, (), "\{node.path}.step_id")
    let t = node.child("target")
    let kind : String = t.field("kind")
    guard kind == "event" || kind == "relation" else {
      raise InputError("\{t.path}.kind 未知目标类型 \{kind}")
    }
    let asserted = node.realization("asserted_realization")
    if node.lookup("asserted_realization") is Some(_) &&
      (kind != "event" || asserted is None) {
      raise InputError(
        "\{node.path}.asserted_realization 仅支持在事件上指定有效状态",
      )
    }
    let ids : Array[String] = node.field("evidence_ids")
    for i, id in ids {
      if id.trim().is_empty() {
        raise InputError("\{node.path}.evidence_ids[\{i}] 标识符为空")
      }
    }
    steps.push({
      step_id,
      claim: node.field("claim"),
      target: { kind, id: t.id("id"), },
      evidence_ids: ids,
      asserted,
    })
  }
  steps
}
