///|
let usage = "suzhi-check verify --graph <file> --ir-dir <dir> --chain <file> [--format text|json]"

///|
priv struct Options {
  graph : String
  ir_dir : String
  chain : String
  format : String
}

///|
fn options(args : ArrayView[String]) -> Options raise {
  guard args is ["verify", .. rest] else { fail(usage) }
  let flags : Map[String, String] = Map([])
  for remaining = rest {
    match remaining {
      [] => break
      [flag, value, .. tail] => {
        guard flag == "--graph" ||
          flag == "--ir-dir" ||
          flag == "--chain" ||
          flag == "--format" else {
          fail("未知参数 \{flag}\n\{usage}")
        }
        if flags.contains(flag) || value.is_empty() || value.has_prefix("--") {
          fail("参数 \{flag} 重复或缺值\n\{usage}")
        }
        flags[flag] = value
        continue tail
      }
      [flag] => fail("参数 \{flag} 缺值\n\{usage}")
    }
  }
  fn require_flag(flag : String) -> String raise {
    guard flags.get(flag) is Some(value) else {
      fail("缺少参数 \{flag}\n\{usage}")
    }
    value
  }
  let format = flags.get_or_default("--format", "text")
  guard format == "text" || format == "json" else {
    fail("--format 需要 text 或 json")
  }
  {
    graph: require_flag("--graph"),
    ir_dir: require_flag("--ir-dir"),
    chain: require_flag("--chain"),
    format,
  }
}

///|
async fn read_source(path : String) -> @checker.Source {
  let bytes = @fs.read_binary(path) catch {
    e => fail("\{path} 无法读取文件 \{e}")
  }
  let text = @utf8.decode(bytes, ignore_bom=true) catch {
    _ => fail("\{path} UTF-8 编码错误")
  }
  let value = @json.parse(text, reject_duplicate_keys=true) catch {
    e => fail("\{path} JSON 解析错误 \{e}")
  }
  { name: path, value, }
}

///|
async fn run() -> Int32 {
  let args = @env.args()[1:]
  if args is (["--help"] | ["-h"] | ["verify", "--help"]) {
    @stdio.stdout.text.write(usage + "\n")
    return 0
  }
  let opt = options(args)
  let graph = read_source(opt.graph)
  let chain = read_source(opt.chain)
  let ir = []
  let names = @fs.readdir(opt.ir_dir, sort=true, include_hidden=true) catch {
    e => fail("\{opt.ir_dir} 无法读取 IR 目录 \{e}")
  }
  for name in names {
    if name.to_lower().has_suffix(".json") {
      let path = opt.ir_dir + "/" + name
      let kind = @fs.kind(path) catch {
        e => fail("\{path} 无法检查文件 \{e}")
      }
      if kind is Regular {
        ir.push(read_source(path))
      }
    }
  }
  let report = @checker.verify(graph, ir, chain)
  let output = if opt.format == "json" {
    @json.to_json(report).stringify()
  } else {
    report.text()
  }
  @stdio.stdout.text.write(output + "\n")
  report.status.exit_code()
}

///|
async fn main {
  let code = run() catch {
    e => {
      let message = match e {
        Failure(s) => s
        _ => e.to_string()
      }
      @stdio.stderr.text.write("INPUT_ERROR \{message}\n")
      2
    }
  }
  @env.exit(code)
}
