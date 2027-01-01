# 溯知证据链校验器 · Windows x64

在解压目录打开 PowerShell。程序在本地运行，可直接读取自制样例。

```powershell
.\suzhi-check.exe verify --graph examples/basic/graph.json --ir-dir examples/basic/ir --chain examples/basic/chain.json
.\suzhi-check.exe verify --graph examples/basic/graph-wrong-row.json --ir-dir examples/basic/ir --chain examples/basic/chain-wrong-row.json
.\suzhi-check.exe verify --graph examples/multistep/graph.json --ir-dir examples/multistep/ir --chain examples/multistep/chain.json --format json
```

前两条命令分别通过和报告 J109 错行，退出码为 0、1。第三条应报告第二步缺少证据，并继续核查第三步。每个交付文件的 SHA-256 在 `SHA256SUMS`，ZIP 自身的校验文件随包提供。

没有图谱时，可以直接在解析材料里定位短引文。第一条返回两处原文范围。第二条依次展示唯一命中、同段重复、错块和错页，退出码为 1。

```powershell
.\suzhi-check.exe verify-refs --refs examples/refs/refs.json --ir-dir examples/refs/ir --format json
.\suzhi-check.exe verify-refs --refs examples/refs/issues.json --ir-dir examples/refs/ir
```

本项目采用 Apache-2.0。程序使用 MoonBit 核心库及运行时与 moonbit-community 的 unicode-normalization、unicode-data。相应许可和声明位于 `LICENSE` 与 `licenses/`。[项目与源码](https://github.com/alltwobnice-web/suzhi-evidence-check)
