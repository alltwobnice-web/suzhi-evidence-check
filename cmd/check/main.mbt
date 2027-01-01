///|
let usage = "suzhi-check verify --graph <file> --ir-dir <dir> --chain <file> [--format text|json]\nsuzhi-check verify-refs --refs <file> --ir-dir <dir> [--format text|json]"

///|
priv enum Command {
  Verify(String, String)
  VerifyRefs(String)
}

///|
priv struct Options {
  command : Command
  ir_dir : String
  format : String
}

///|
fn options(args : ArrayView[String]) -> Options raise {
  guard args is [command, .. rest] && command is ("verify" | "verify-refs") else {
    fail(usage)
  }
  let specific = if command == "verify" {
    ["--graph", "--chain"]
  } else {
    ["--refs"]
  }
  let flags : Map[String, String] = Map([])
  for remaining = rest {
    match remaining {
      [] => break
      [flag, value, .. tail] => {
        guard specific.contains(flag) ||
          flag == "--ir-dir" ||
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
    command: if command == "verify" {
      Verify(require_flag("--graph"), require_flag("--chain"))
    } else {
      VerifyRefs(require_flag("--refs"))
    },
    ir_dir: require_flag("--ir-dir"),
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
  if args is (["--help"] | ["-h"] | ["verify" | "verify-refs", "--help"]) {
    @stdio.stdout.text.write(usage + "\n")
    return 0
  }
  let opt = options(args)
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
  let json = opt.format == "json"
  let (status, output) = match opt.command {
    Verify(graph, chain) => {
      let report = @checker.verify(read_source(graph), ir, read_source(chain))
      (
        report.status,
        if json {
          @json.to_json(report).stringify()
        } else {
          report.text()
        },
      )
    }
    VerifyRefs(path) => {
      let report = @checker.verify_refs(ir, read_source(path))
      (
        report.status,
        if json {
          @json.to_json(report).stringify()
        } else {
          report.text()
        },
      )
    }
  }
  @stdio.stdout.text.write(output + "\n")
  status.exit_code()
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
