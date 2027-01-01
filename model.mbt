///|
pub(all) enum Status {
  Pass
  Review
  Fail
}

///|
pub fn Status::exit_code(self : Status) -> Int32 {
  match self {
    Pass => 0
    Fail => 1
    Review => 3
  }
}

///|
fn Status::label(self : Status) -> String {
  match self {
    Pass => "pass"
    Review => "review"
    Fail => "fail"
  }
}

///|
pub impl @json.ToJson for Status with fn to_json(self) {
  Json::string(self.label())
}

///|
fn Status::combine(self : Status, other : Status) -> Status {
  match (self, other) {
    (Fail, _) | (_, Fail) => Fail
    (Review, _) | (_, Review) => Review
    _ => Pass
  }
}

///|
pub struct Check {
  code : String
  status : Status
  message : String
  evidence_id : String?
  doc : String?
  cite : String?
  expected : String?
  observed : String?
}

///|
pub impl @json.ToJson for Check with fn to_json(self) {
  let fields : Map[String, Json] = {
    "code": Json::string(self.code),
    "status": @json.to_json(self.status),
    "message": Json::string(self.message),
  }
  for
    pair in [
      ("evidence_id", self.evidence_id),
      ("doc", self.doc),
      ("cite", self.cite),
      ("expected", self.expected),
      ("observed", self.observed),
    ] {
    let (key, value) = pair
    if value is Some(s) {
      fields[key] = Json::string(s)
    }
  }
  Json::object(fields)
}

///|
#derive(@json.ToJson)
pub struct StepResult {
  step_id : String
  claim : String
  target : Target
  status : Status
  checks : Array[Check]
}

///|
#derive(@json.ToJson)
pub struct Summary {
  pass : Int32
  fail : Int32
  review : Int32
}

///|
#derive(@json.ToJson)
pub struct Report {
  schema : String
  status : Status
  summary : Summary
  steps : Array[StepResult]
}

///|
fn checks_status(checks : Array[Check]) -> Status {
  checks.fold(init=Pass, (status, check) => status.combine(check.status))
}

///|
fn summarize(items : Iter[Status]) -> (Status, Summary) {
  let mut pass = 0
  let mut fail_count = 0
  let mut review = 0
  let mut status = Pass
  for item in items {
    status = status.combine(item)
    match item {
      Pass => pass += 1
      Fail => fail_count += 1
      Review => review += 1
    }
  }
  (status, { pass, fail: fail_count, review, })
}

///|
fn Summary::header(self : Summary, status : Status) -> StringBuilder {
  let out = StringBuilder()
  out.write_string(
    "\{status.label()}  通过 \{self.pass}，失败 \{self.fail}，待复核 \{self.review}",
  )
  out
}

///|
pub fn Report::text(self : Report) -> String {
  let out = self.summary.header(self.status)
  for s in self.steps {
    out.write_string(
      "\n\{s.step_id} [\{s.status.label()}] \{s.claim} (\{s.target.kind} \{s.target.id})",
    )
    write_checks(out, s.checks)
  }
  out.to_string()
}

///|
fn write_checks(out : StringBuilder, checks : Array[Check]) -> Unit {
  for c in checks {
    out.write_string("\n  \{c.code} [\{c.status.label()}] \{c.message}")
    if c.evidence_id is Some(id) {
      out.write_string("  证据 \{id}")
    }
    if c.doc is Some(doc) {
      out.write_string("  文档 \{doc}")
    }
    if c.cite is Some(cite) {
      out.write_string("  出处 \{cite}")
    }
    if c.expected is Some(s) {
      out.write_string("\n    期望 \{Json::string(s).stringify()}")
    }
    if c.observed is Some(s) {
      out.write_string("\n    实际 \{Json::string(s).stringify()}")
    }
  }
}

///|
priv struct Origin {
  id : String?
  doc : String?
  cite : String?
}

///|
fn Origin::check(
  self : Origin,
  code : String,
  status : Status,
  message : String,
  expected? : String,
  observed? : String,
) -> Check {
  {
    code,
    status,
    message,
    evidence_id: self.id,
    doc: self.doc,
    cite: self.cite,
    expected,
    observed,
  }
}

///|
let no_origin : Origin = { id: None, doc: None, cite: None, }
