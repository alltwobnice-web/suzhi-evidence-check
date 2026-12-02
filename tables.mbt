///|
fn Node::nested_location(self : Node) -> Node? raise InputError {
  match self.lookup("loc") {
    None | Some(Null) => None
    Some(Object(_)) => Some(self.child("loc"))
    _ => raise InputError("\{self.path}.loc 应为对象")
  }
}

///|
/// Read location coordinates through their schema before comparing their values.
fn Node::coordinate(self : Node, field : String) -> Json? raise InputError {
  guard self.lookup(field) is Some(value) && !(value is Null) else {
    return None
  }
  match field {
    "page" | "slide" => {
      let _ : Int32 = self.field(field)
    }
    "sheet" | "shape" => {
      let _ : String = self.field(field)
    }
    "section" =>
      if !(value is String(_)) {
        let _ : Array[String] = self.field(field)
      }
    "shape_id" => if !(value is String(_)) { let _ : Int32 = self.field(field) }
    _ => raise InputError("\{self.path}.\{field} 未知定位字段")
  }
  Some(value)
}

///|
fn ambiguous_location(origin : Origin) -> Check {
  origin.check(
    "LOCATION_AMBIGUOUS",
    Review,
    "来源材料不足以唯一确认指定位置",
  )
}

///|
fn resolve_row(
  ev : Node,
  ir : DocumentIR,
  format : String?,
  origin : Origin,
  checks : Array[Check],
) -> (Table, TableRow)? raise InputError {
  let missing = origin.check(
    "LOCATION_NOT_FOUND",
    Fail,
    "找不到指定的表或行",
  )
  let incomplete = if format == Some("xlsx") {
    missing
  } else {
    ambiguous_location(origin)
  }
  guard ev.nested_location() is Some(loc) else {
    checks.push(incomplete)
    return None
  }
  let id : String? = loc.optional("table")
  let number : Int32? = loc.optional("row")
  guard id is Some(key) && number is Some(n) else {
    checks.push(incomplete)
    return None
  }
  guard ir.tables.get(key) is Some(table_slot) else {
    checks.push(missing)
    return None
  }
  guard table_slot is Some(table) else {
    checks.push(ambiguous_location(origin))
    return None
  }
  guard table.rows.get(n) is Some(row_slot) else {
    checks.push(missing)
    return None
  }
  guard row_slot is Some(row) else {
    checks.push(ambiguous_location(origin))
    return None
  }
  let table_loc = table.node.nested_location()
  for field in ["sheet", "page", "slide", "section"] {
    let expected = loc.coordinate(field)
    if expected is None && !(field == "sheet" && format == Some("xlsx")) {
      continue
    }
    let observed : Json? = if field == "page" {
      row.node.coordinate("page")
    } else {
      match table_loc {
        Some(tloc) => tloc.coordinate(field)
        None => None
      }
    }
    guard expected is Some(want) &&
      observed is Some(got) &&
      !(want is String("")) else {
      checks.push(incomplete)
      return None
    }
    if want != got {
      checks.push(
        origin.check(
          "LOCATION_MISMATCH",
          Fail,
          "表格来源坐标 \{field} 不符",
          expected=location_label(want),
          observed=location_label(got),
        ),
      )
      return None
    }
  }
  Some((table, row))
}

///|
fn location_label(value : Json) -> String {
  match value {
    String(s) => s
    _ => value.stringify()
  }
}

///|
fn verify_cell(
  ev : Node,
  quote : String?,
  ir : DocumentIR,
  format : String?,
  origin : Origin,
  checks : Array[Check],
) -> Unit raise InputError {
  guard resolve_row(ev, ir, format, origin, checks) is Some((table, row)) else {
    return
  }
  let col : String? = ev.child("loc").optional("col")
  guard col is Some(c) else {
    checks.push(
      if format == Some("xlsx") {
        origin.check("LOCATION_NOT_FOUND", Fail, "缺少列键")
      } else {
        ambiguous_location(origin)
      },
    )
    return
  }
  guard row.cells.get(c) is Some(slot) else {
    checks.push(
      origin.check("LOCATION_NOT_FOUND", Fail, "指定列 \{c} 不存在"),
    )
    return
  }
  guard slot is Some(cell) else {
    checks.push(ambiguous_location(origin))
    return
  }
  let address = if format == Some("xlsx") &&
    table.node.nested_location() is Some(loc) {
    let sheet : String = loc.field("sheet")
    let number : Int32 = row.node.field("row")
    Some("\{sheet}!\{c}\{number}")
  } else {
    None
  }
  compare_text(cell, cell.optional("text"), quote, origin, checks, address?)
}

///|
/// Rebuild the producer's unnormalized row quote in IR cell order. Missing
/// columns have no cell; a present whitespace-only value is still a value.
fn verify_row(
  ev : Node,
  quote : String?,
  ir : DocumentIR,
  format : String?,
  origin : Origin,
  checks : Array[Check],
) -> Unit raise InputError {
  guard resolve_row(ev, ir, format, origin, checks) is Some((table, row)) else {
    return
  }
  let names : Map[String, String] = Map([])
  if table.node.lookup("columns") is Some(_) {
    for column in table.node.entries("columns") {
      let key = column.id("key")
      if names.contains(key) {
        checks.push(ambiguous_location(origin))
        return
      }
      let label : String? = column.optional("name")
      names[key] = label.unwrap_or(key)
    }
  }
  let fields = []
  for cell in row.node.entries("cells") {
    let col = cell.id("col")
    if row.cells.get(col) is Some(None) {
      checks.push(ambiguous_location(origin))
      return
    }
    let text : String? = cell.optional("text")
    if text is Some(s) && !s.is_empty() {
      fields.push(names.get_or_default(col, col) + "=" + s)
    }
  }
  compare_text(row.node, Some(fields.join("；")), quote, origin, checks)
}
