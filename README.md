# 溯知证据链校验器

`verify` 逐步核对回答引用的图谱对象、解析材料中的原文和事件状态。`verify-refs` 可直接在材料里定位摘录，返回原文和高亮范围。两种方式都支持 MoonBit 库调用与本地命令行。溯知提供既有图谱和 IR 格式，仓库样例均为自制数据。

## 没有图谱时，直接核对引文

`verify-refs` 适合讲义、笔记和检索问答中的原文回查。这个命令从 0.3.0 源码开始提供。使用旧版可执行文件的用户请先从当前源码构建。

```powershell
moon run --target native cmd/check -- verify-refs --refs examples/refs/refs.json --ir-dir examples/refs/ir --format json
moon run --target native cmd/check -- verify-refs --refs examples/refs/issues.json --ir-dir examples/refs/ir
```

第一条核对[参观手册](examples/refs/ir/handbook.json)两页上的引文，退出 0。第二条依次演示唯一命中、同段重复、引用了另一块的文字、文字正确但页码写错，退出 1。把第二条样例中重复的“试运行”补成“周五试运行”，即可消除该条歧义。

`--refs` 接受一个非空的 JSON 数组。可直接取笔记的 `refs` 数组。每条必填 `doc_id`、`block` 和 `quote`，可附 `cite` 及 `loc` 核对显示出处、页码、章节或幻灯片等坐标。`--ir-dir` 使用下文相同的 IR 0.3 目录。

```json
[
  {"doc_id":"H","block":"H:notice","quote":"集合点设在2号门","loc":{"page":4}}
]
```

匹配范围限于该文档的指定文本块，要求 `type` 为 `paragraph`、`list_item`、`heading`、`caption` 或 `shape_text`。搜索整个块，只忽略 JavaScript 的空白字符，保留全半角、标点、正负号和单位差异。空白引文或找不到原文为 `fail`，同块多处匹配（包括重叠）为 `QUOTE_AMBIGUOUS / review`。一条引文不能跨块拼接，跨页引用按块分条填写。

`suzhi-refs-check/1` 报告按输入顺序列出 `refs` 并按条汇总。唯一命中时，`span.raw_quote` 保留原文内部的换行和空格。示例返回 `[3, 14)`，前面的 📌 占两个 UTF-16 代码单元。前端可用 `block.text.slice(span.start_utf16, span.end_utf16)` 取回原文。出处错误时仍可查看匹配范围，是否通过请读取该条的 `status`。

这一模式只核对文字和已声明的出处。它不判断摘录是否保留了完整语义，也不检查图谱归属、事实来源或事件状态。需要这些图谱检查时使用下方 `verify`。

## 两次运行，复现一次错行

在项目根目录打开 PowerShell。本机交付的 Windows x64 程序位于 `bin/suzhi-check.exe`；ZIP 用户在解压目录把下列命令中的 `.\bin\` 换为 `.\`。程序可直接运行，运行时无需 MoonBit、Python、溯知桌面版、模型或网络服务。

```powershell
.\bin\suzhi-check.exe verify --graph examples/basic/graph.json --ir-dir examples/basic/ir --chain examples/basic/chain.json --format json
.\bin\suzhi-check.exe verify --graph examples/basic/graph-wrong-row.json --ir-dir examples/basic/ir --chain examples/basic/chain-wrong-row.json
```

第一条返回 `pass`，退出 0。第二条中，调用链、事件和证据表的 ID 都指向 J109，图谱却保留了 J108 的引文。出处和两段文字见文本报告，退出 1。

```text
S1 [fail] 计划在周五开放预约 (event V001)
  REFERENCE_OK [pass] 目标直接引用了该事实文档中的证据  证据 D01:t1:r109:J  文档 D01  出处 里程碑!J109
  QUOTE_MISMATCH [fail] 指定位置的原文与图谱引文不同  证据 D01:t1:r109:J  文档 D01  出处 里程碑!J109
    期望 "计划:周五开放预约"
    实际 "周五复核库存"
  STATUS_OK [pass] 事件状态一致
    期望 "planned"
    实际 "planned"
```

## 三步复盘示例

`examples/multistep` 是一份自制的试点复盘。第一步核对预约计划，第二步声称已复核库存但漏填证据，第三步核对归档关系。

```powershell
moon run --target native cmd/check -- verify --graph examples/multistep/graph.json --ir-dir examples/multistep/ir --chain examples/multistep/chain.json --format json
```

程序退出 1，三步依次为 `pass / fail / pass`，第二步给出 `NO_EVIDENCE`。完整预期输出在 [示例报告](examples/multistep/expected-report.json)。复制链文件，把第二步的 `evidence_ids` 改为 `["P01:b2"]`，将 `--chain` 指向副本，即可复验三步全部通过。

## 从源码构建

Windows 上需要 MoonBit 工具链与可用的原生 C 编译环境。首次安装后运行 `moon update` 初始化 MoonCakes 索引，构建时会获取依赖。运行 PowerShell 验收脚本需要 PowerShell 7。构建和运行命令见下方。[MoonBit 官方安装说明](https://www.moonbitlang.com/download/) · [命令参考](https://docs.moonbitlang.com/en/latest/toolchain/moon/commands.html)

```powershell
moon version
moon update
moon check --target native
moon test --target native
pwsh -NoProfile -File tests/cli.ps1
moon run --target native cmd/check -- verify --graph examples/basic/graph.json --ir-dir examples/basic/ir --chain examples/basic/chain.json --format json
moon run --target native cmd/check -- verify --graph examples/basic/graph-wrong-row.json --ir-dir examples/basic/ir --chain examples/basic/chain-wrong-row.json --format text
```

默认运行 `tests/cli.ps1` 会从当前源码构建原生程序，使用本次构建报告的可执行文件。要验收已有发布包，可运行 `pwsh -File tests/cli.ps1 -Executable ./bin/suzhi-check.exe`。

从源码检出后，可以用以下命令生成同名独立程序。这里创建的 `bin` 目录只存放本机构建产物。

```powershell
moon build --target native --release
New-Item -ItemType Directory -Force bin | Out-Null
Copy-Item _build/native/release/build/cmd/check/check.exe bin/suzhi-check.exe
```

## Windows x64 发布包

在含有 MoonBit 和 MSVC 的 x64 PowerShell 7.2+ 中运行 `pwsh -File scripts/package-windows.ps1`，即可在 `_build/dist` 得到版本化 ZIP 和外部 SHA-256 文件。包内含原生程序、自制样例、运行说明、许可证和逐文件校验清单。脚本在解压目录实际运行 J108、J109 与参观手册引文样例，核对退出码、错行诊断与命中原文。打包命令本身成功时退出 0，可用于发行流水线。同一工具链下采用确定性链接、固定 ZIP 顺序和时间戳，可通过两次独立构建比对散列。

## 接入自己的材料

| 输入 | 如何填写 |
| --- | --- |
| `--graph` | UTF-8 JSON，版本为 `hkg-graph/2.1`。按 ID 读取 `documents`、`events`、`relations`、`evidence`，允许额外集合和字段。 |
| `--ir-dir` | 指定 IR 目录。只读取顶层 JSON 文件，以 `doc.doc_id` 识别文档，版本为 `ir_version: "0.3"`。文件名可以与 ID 不同。 |
| `--chain` | 版本为 `suzhi-chain/1`。按 `steps` 顺序填写唯一的 `step_id`、原句 `claim`、`target` 和本步实际使用的 `evidence_ids`。目标支持 `event` 或 `relation`。事件可选填 `asserted_realization`。 |
| `--format` | 默认 `text`，传 `json` 返回机器可读报告。 |

图谱索引使用文档 ID、证据 ID 和分类型的目标 ID。每步独立检查；同一证据可被多步引用。一份图谱中适用的证据，仍须属于该步目标的直接引用并来自 `fact_source: true` 的文档。只核查步骤声明的证据。调用者负责拆分结论和指定状态。

| 核查对象 | 规则 |
| --- | --- |
| Excel、PDF、Word、PPT 单元格 | 在同一文档按表 ID、实际行号和列键定位。Excel 校验工作表；文档表格还会核对证据给出的页码、幻灯片或章节。PDF、Word、PPT 的地址缺项或重复时报告待复核。取 `cell.text`。支持稀疏行列；双方都有 `cite` 时核对出处。 |
| 表格整行 | 在同一表中找到实际行号，按 IR 单元格次序拼接“列名=原文”。跳过缺列和空字符串，保留有空白的值，缺列名时采用列键。核对行出处和规范化后的前 240 码点。 |
| 段落、列表项、图注和标题 | `paragraph`、`list_item`、`caption`、`heading` 用 `block` 在同一文档定位。整块证据缺省 `block` 时以证据 ID 查找。整块和单元格均比对规范化后的前 240 个 Unicode 码点。仅普通段落允许 IR 块省略 `type`。 |
| PPT 形状文本 | 按文本块 ID 回查指定幻灯片和文本框名称或形状 ID。完整文本框和其中的句子均可比对；缺少必要坐标时交给人工复核。 |
| 段中句子 | 用 `block` 与 `sentence_offset` 定位。在同一偏移分别尝试原文与规范化段落，核对非空引文前缀；成功消息注明使用的坐标。 |
| 事件状态 | `actual / planned / forecast / requested / proposed / negated / hypothetical / question / unknown`。明确冲突为 `fail`，任一方未知或图谱缺状态为 `review`。省略声明则省略此项。 |
| 其他证据 | 图片视觉节点、隐藏文字及其他未支持的类型返回 `UNSUPPORTED_EVIDENCE_KIND / review`。位置存在但缺少来源文字返回 `SOURCE_TEXT_MISSING / review`。 |

即使两页文字相同，文本块仍会逐项核对图谱声明的 `loc.page`、`loc.slide` 和 `loc.section`。章节路径按完整顺序比较。坐标冲突为 `LOCATION_MISMATCH`，IR 缺少相应坐标为 `LOCATION_AMBIGUOUS`。文档格式声明冲突也会失败。证据或文本块的 `flags` 含 `hidden:` 前缀、`partly_hidden` 或 `deleted` 时返回 `HIDDEN_SOURCE / review`，不把隐藏文字当作可见原文。

图谱声明了显示出处时，优先对照 IR 的 `cite`。Excel 单元格缺少 `cite` 时可由工作表、列键、行号重建地址。其他来源缺少独立出处时报告 `CITE_UNVERIFIABLE / review`，同时保留引文比对结果。

`verify` 按顺序执行 NFKC、统一横线、合并空白、去首尾空白与码点截断。保留数字、负号、单位和否定词。比对对象是图谱引文和 IR 中指定位置的文字。原始 Office 文件的解析质量、自然语言结论的语义和步骤间的因果关系仍需人工判断。

## 报告与退出码

`suzhi-check/1` JSON 报告包含 `status`、按步骤计数的 `summary` 和有序的 `steps`。每步保留原句、目标及各项 `checks`。适用时提供 `evidence_id`、`doc`、`cite`、`expected` 和 `observed`。缺失的诊断值省略，已有空串保留。

| 退出码 | 含义 |
| --- | --- |
| 0 | `pass`。所有已请求的检查均通过。 |
| 1 | `fail`。有具体错误，如缺证、引错位置、非事实来源、引文或状态冲突。 |
| 2 | `INPUT_ERROR`。路径、编码、JSON、版本、索引键或输入字段出错。页码和幻灯片编号要求整数，工作表和文本框名称要求字符串。诊断写入 stderr，stdout 为空。 |
| 3 | `review`。存在需要人工判断的检查项，如缺 IR、类型未支持、缺来源文本或状态未知。 |

遇到能独立判断的问题会保留各项结果，按 `fail > review > pass` 汇总。因此缺一份 IR 可以与同一步的明确状态矛盾一同出现在报告中。

## 作为 MoonBit 库使用

在调用包的 `moon.pkg` 中导入 `"alltwobnice-web/evidence-check" @checker` 和 `"moonbitlang/core/json"`。核心接受已解析 JSON，`Source.name` 用于错误定位。文件读取和进程退出均在 `cmd/check` 中处理。

```moonbit
fn check_inputs(graph : Json, ir : Array[Json], chain : Json) -> Json raise @checker.InputError {
  let materials : Array[@checker.Source] = ir.mapi((i, value) => {
    name: "ir[\{i}]", value,
  })
  let report = @checker.verify(
    { name: "graph", value: graph }, materials, { name: "chain", value: chain },
  )
  @json.to_json(report)
}
```

只核对短引文时调用 `@checker.verify_refs(materials, { name: "refs", value: refs })`，其中 `materials` 是上例的材料数组，`refs` 是已解析的 JSON 数组。返回类型为 `@checker.RefReport`。

独立模块 [audit-client](examples/library-client) 通过自身 `moon.mod` 声明依赖。进入其目录运行 `moon run --target native .`，输出 `S1 QUOTE_MISMATCH：已归档 / 待归档`。`moon test --target native -p example/audit-client` 会从库外断言报告状态、期望与实际字段，并用短引文范围截取原文。示例的 `moon.work` 使用同次检出的库源码。

## 验收记录

| 项目 | Windows x64 本机结果 |
| --- | --- |
| 工具链 | `moon 0.1.20261126 (ccd306a)`，`moonc v1.0.0-rc1+3c0520448`，配套 `moonbitlang/core`。 |
| 规范化 | `moonbit-community/unicode-normalization 0.8.1` 与 `unicode-data 0.8.1`，包声明 Apache-2.0、Unicode 18.0.0。已用上游 `clean`（Python 3.13.14、Unicode 15.1）生成固定样例，覆盖全角、中英混排、横线、组合字符和非 BMP。两版 Unicode 的所有码点未做穷举比对。 |
| 核心与库外测试 | 核心 11/11，库外调用 2/2。包括 240 码点边界、两种句子偏移、重复句、文档隔离、隐藏内容和原文高亮范围。 |
| 原生 CLI | 源码构建和解压后的 Windows 程序各通过 112/112 场景。直接断言子进程的 0、1、2、3 退出码、输出通道、字段、顺序与重复运行结果。 |
| 本地演示图谱 | 用一份图谱和六份 IR 核对 363 条有直接事件或关系引用的证据，全部通过。仅把其中 13 条 PDF 段落的页码加一，13 条均报错页。另用临时关系单测 3,309 条没有直接引用的证据，均通过定位和引文检查。37 条列表项中 7 条有直接引用，9 条图注均只测了定位和引文。仓库仅包含自制样例。 |
| 源码复现 | 已在 Windows 的新本地 Git 检出中执行 native 检查、测试、构建、CLI 验收及 J108/J109 两条演示命令。 |
| 跨平台 CI | [Windows 与 Linux 双端通过记录](https://github.com/alltwobnice-web/suzhi-evidence-check/actions/runs/46900142779)。每次推送在 Windows Server 2022 和 Ubuntu 24.04 构建，并运行核心、CLI 验收与库外调用方测试。各次执行结果见 [Native verification](https://github.com/alltwobnice-web/suzhi-evidence-check/actions/workflows/native.yml)。macOS 尚未验证。 |

## 许可证

本项目采用 Apache License 2.0。完整条款见 [LICENSE](LICENSE)。

Unicode 依赖的接口、版本及上游许可说明见 [规范化包](https://mooncakes.io/docs/moonbit-community/unicode-normalization%400.8.1) 与 [数据包](https://mooncakes.io/docs/moonbit-community/unicode-data%400.8.1)。
