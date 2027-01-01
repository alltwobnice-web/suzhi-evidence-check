#requires -Version 7.0
param([string]$Executable)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (!$Executable) {
    $Executable = & (Join-Path $root 'scripts/build-native.ps1')
}
$exe = (Resolve-Path -LiteralPath $Executable).Path
$basic = Join-Path $root 'examples/basic'
$build = [IO.Path]::GetFullPath((Join-Path $root '_build'))
$temp = Join-Path $build ('核查 样例-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temp)
$total = 0

function Require($Condition, [string]$Message) {
    if (!$Condition) { throw $Message }
}

function Invoke-Check([string[]]$Arguments, [int]$Code) {
    $psi = [Diagnostics.ProcessStartInfo]::new($exe)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    foreach ($arg in $Arguments) { $psi.ArgumentList.Add($arg) }
    $p = [Diagnostics.Process]::Start($psi)
    try {
        $stdout = $p.StandardOutput.ReadToEndAsync()
        $stderr = $p.StandardError.ReadToEndAsync()
        $p.WaitForExit()
        $out = $stdout.GetAwaiter().GetResult()
        $err = $stderr.GetAwaiter().GetResult()
        Require ($p.ExitCode -eq $Code) "预期退出 $Code，实际 $($p.ExitCode) / $out / $err"
        if ($Code -eq 2) {
            Require (($out.Length -eq 0) -and $err.StartsWith('INPUT_ERROR ')) "输入错误输出异常 / $out / $err"
            return $err
        }
        Require ($err.Length -eq 0) "stderr 有额外输出 / $err"
        return $out
    } finally { $p.Dispose() }
}

function Read-Data([string]$Path) {
    Get-Content -Raw -Encoding utf8 -LiteralPath $Path | ConvertFrom-Json -AsHashtable
}

function Save-Data($Data, [string]$Path) {
    [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Data -Depth 32 -Compress))
}

# All ordinary scenarios start from the published fixture. Each run gets its
# own files, including tests that deliberately introduce invalid input.
function Scenario([string]$Name, [int]$ExitCode, [string]$Expected, [scriptblock]$Edit,
                  [scriptblock]$AssertReport, [scriptblock]$Files) {
    $dir = Join-Path $temp $Name
    $irDir = Join-Path $dir '解析 材料'
    [void][IO.Directory]::CreateDirectory($irDir)
    $g = Read-Data (Join-Path $basic 'graph.json')
    $c = Read-Data (Join-Path $basic 'chain.json')
    $i = Read-Data (Join-Path $basic 'ir/D01.json')
    if ($Edit) { & $Edit $g $c $i }
    $gp = Join-Path $dir '图谱.json'
    $cp = Join-Path $dir '步骤.json'
    $ip = Join-Path $irDir '文件名并非文档ID.JSON'
    Save-Data $g $gp
    Save-Data $c $cp
    Save-Data $i $ip
    if ($Files) { & $Files $gp $cp $ip $irDir }
    $arguments = @('verify', '--graph', $gp, '--ir-dir', $irDir, '--chain', $cp, '--format', 'json')
    $out = Invoke-Check $arguments $ExitCode
    if ($ExitCode -eq 2) {
        Require ($out.Contains($Expected)) "$Name 缺少诊断位置 $Expected / $out"
    } else {
        $report = $out | ConvertFrom-Json -AsHashtable
        $states = @($report.steps | ForEach-Object { $_.status })
        $codes = @($report.steps | ForEach-Object { $_.checks | ForEach-Object { $_.code } }) -join ','
        Require ($codes -ceq $Expected) "$Name 检查次序或结果不符 / $codes"
        Require ($report.schema -ceq 'suzhi-check/1') "$Name 报告版本不符"
        $status = @{0='pass'; 1='fail'; 3='review'}[$ExitCode]
        Require ($report.status -ceq $status) "$Name 报告总状态错误"
        foreach ($s in @('pass','fail','review')) {
            Require ($report.summary[$s] -eq @($states | Where-Object { $_ -ceq $s }).Count) "$Name 汇总错误"
        }
        if ($AssertReport) { & $AssertReport $report }
    }
    $script:total++
}

$ok = 'REFERENCE_OK,QUOTE_OK,STATUS_OK'
try {
    $badArgs = @('verify','--graph',(Join-Path $basic 'graph-wrong-row.json'),'--ir-dir',(Join-Path $basic 'ir'),
                 '--chain',(Join-Path $basic 'chain-wrong-row.json'))
    $wrong = Invoke-Check ($badArgs + @('--format','json')) 1 | ConvertFrom-Json -AsHashtable
    $delta = $wrong.steps[0].checks[1]
    Require ($wrong.steps[0].step_id -ceq 'S1' -and $delta.code -ceq 'QUOTE_MISMATCH' -and
        $delta.cite -ceq '里程碑!J109' -and $delta.expected -ceq '计划:周五开放预约' -and
        $delta.observed -ceq '周五复核库存') '公开错行样例未给出精确诊断'
    $total++
    $multi = Join-Path $root 'examples/multistep'
    $multiArgs = @('verify','--graph',(Join-Path $multi 'graph.json'),'--ir-dir',(Join-Path $multi 'ir'),'--format','json','--chain')
    $chainPath = Join-Path $multi 'chain.json'
    $report = Invoke-Check ($multiArgs + $chainPath) 1 | ConvertFrom-Json -AsHashtable
    $expected = Read-Data (Join-Path $multi 'expected-report.json')
    Require (($report | ConvertTo-Json -Depth 32 -Compress) -ceq ($expected | ConvertTo-Json -Depth 32 -Compress)) '三步演示与预期报告不符'
    $total++
    $fixed = Read-Data $chainPath
    $fixed.steps[1].evidence_ids = @('P01:b2')
    $fixedPath = Join-Path $temp 'fixed.json'
    Save-Data $fixed $fixedPath
    $rechecked = Invoke-Check ($multiArgs + $fixedPath) 0 | ConvertFrom-Json -AsHashtable
    Require ($rechecked.summary.pass -eq 3) '补齐第二步后应全部通过'
    $total++
    $text = Invoke-Check $badArgs 1
    foreach ($value in @('S1','QUOTE_MISMATCH',$delta.cite,$delta.expected,$delta.observed)) {
        Require ($text.Contains($value)) "默认文本报告缺少 $value"
    }
    $total++

    Scenario '稀疏行' 0 $ok { param($g,$c,$i)
        $i.tables[0].rows[0].cells = @(@{col='B';text=''}, $i.tables[0].rows[0].cells[0])
        [array]::Reverse($i.tables[0].rows)
        $g.documents[0].path = '../untrusted.json'
    }
    Scenario '出处矛盾' 1 'REFERENCE_OK,LOCATION_MISMATCH,QUOTE_OK,STATUS_OK' { param($g)
        $g.evidence[0].cite = '里程碑!J109'
    }
    foreach ($format in @('pdf','docx','pptx')) {
        $office = { param($g,$i)
            $g.documents[0].format = $i.doc.format = $format
            $loc = $g.evidence[0].loc
            $loc.Remove('sheet')
            $i.tables[0].loc = @{}
            switch ($format) {
                pdf { $loc.page = $i.tables[0].rows[0].page = 4; $i.tables[0].rows[1].page = 4 }
                pptx { $loc.slide = $i.tables[0].loc.slide = 5 }
                docx { $loc.section = $i.tables[0].loc.section = @('排期') }
            }
            $g.evidence[0].cite = $i.tables[0].rows[0].cells[0].cite = "$format 表1 第108行 J列"
            $i.tables[0].rows[1].cells[0].cite = "$format 表1 第109行 J列"
        }
        Scenario "$format 单元格" 0 $ok { param($g,$c,$i) & $office $g $i }
        Scenario "$format 错格" 1 'REFERENCE_OK,QUOTE_MISMATCH,STATUS_OK' { param($g,$c,$i)
            & $office $g $i
            $g.evidence[0].loc.row=109
            $g.evidence[0].cite=$i.tables[0].rows[1].cells[0].cite
        } { param($r)
            $d=$r.steps[0].checks[1]
            Require ($d.cite -ceq "$format 表1 第109行 J列" -and $d.observed -ceq '周五复核库存') '单元格定位错误'
        }
        Scenario "$format 歧义" 3 'REFERENCE_OK,LOCATION_AMBIGUOUS,STATUS_OK' { param($g,$c,$i)
            & $office $g $i
            $i.tables[0].rows += $i.tables[0].rows[0]
        }
    }
    Scenario '工作表矛盾' 1 'REFERENCE_OK,LOCATION_MISMATCH,STATUS_OK' { param($g)
        $g.evidence[0].loc.sheet = '另一个工作表'
    }
    Scenario '找不到列' 1 'REFERENCE_OK,LOCATION_NOT_FOUND,STATUS_OK' { param($g)
        $g.evidence[0].loc.col = 'K'
    }
    Scenario '多步骤' 1 "$ok,NO_EVIDENCE,$ok" { param($g,$c)
        $c.steps += @{step_id='S2';claim='材料不足';target=$c.steps[0].target;evidence_ids=@()}
        $c.steps += @{step_id='S3';claim='第三步';target=$c.steps[0].target;evidence_ids=$c.steps[0].evidence_ids;asserted_realization='planned'}
    } { param($r)
        Require (($r.steps.step_id -join ',') -ceq 'S1,S2,S3') '步骤次序不符'
        Require (($r.steps.status -join ',') -ceq 'pass,fail,pass') '步骤状态不符'
    }
    Scenario '多证据' 1 'REFERENCE_OK,QUOTE_OK,EVIDENCE_NOT_FOUND,EVIDENCE_NOT_ON_TARGET,REFERENCE_OK,QUOTE_OK,STATUS_OK' { param($g,$c)
        $e = $g.evidence[0].Clone()
        $e.id = '另一证据'
        $g.evidence += $e
        $g.events[0].evidence += $e.id
        $c.steps[0].evidence_ids += @('不存在', $e.id)
    }
    Scenario '状态矛盾' 1 'REFERENCE_OK,QUOTE_OK,STATUS_MISMATCH' { param($g,$c)
        $c.steps[0].asserted_realization = 'actual'
    } { param($r)
        $s = $r.steps[0].checks[-1]
        Require ($s.expected -ceq 'actual' -and $s.observed -ceq 'planned') '状态双方取值错误'
    }
    Scenario '没有状态声明' 0 'REFERENCE_OK,QUOTE_OK' { param($g,$c) $c.steps[0].Remove('asserted_realization') }
    Scenario '目标缺失' 1 'TARGET_NOT_FOUND' { param($g) $g.events = @() }
    Scenario '文档缺失' 1 'DOC_NOT_FOUND,STATUS_OK' { param($g) $g.documents = @() }
    Scenario '归属错误' 1 'EVIDENCE_NOT_ON_TARGET,QUOTE_OK,STATUS_OK' { param($g)
        $g.events[0].evidence = @()
        $g.relations = @(@{id='R1'; evidence=@($g.evidence[0].id)})
    }
    Scenario '非事实文档' 1 'NON_FACT_SOURCE,QUOTE_OK,STATUS_OK' { param($g) $g.documents[0].fact_source = $false }
    Scenario '空引文' 1 'REFERENCE_OK,EMPTY_QUOTE,STATUS_OK' { param($g) $g.evidence[0].quote = '' } { param($r)
        $x = $r.steps[0].checks[1]
        Require ($x.Contains('expected') -and $x.expected -ceq '') '空值未保留'
    }
    Scenario '缺引文' 1 'REFERENCE_OK,EMPTY_QUOTE,STATUS_OK' { param($g) $g.evidence[0].Remove('quote') } { param($r)
        Require (!$r.steps[0].checks[1].Contains('expected')) '缺失值误作空串'
    }
    Scenario '否定' 1 'REFERENCE_OK,QUOTE_MISMATCH,STATUS_OK' { param($g,$c,$i)
        $i.tables[0].rows[0].cells[0].text = '计划：周五不开放预约'
    }
    foreach ($badQuote in @('金额:12万元','金额:-13万元','金额:-12元')) {
        Scenario ('金额' + $total) 1 'REFERENCE_OK,QUOTE_MISMATCH,STATUS_OK' { param($g,$c,$i)
            $g.evidence[0].quote = $badQuote
            $i.tables[0].rows[0].cells[0].text = '金额：−１２万元'
        }
    }
    Scenario '截断' 0 $ok { param($g,$c,$i)
        $g.evidence[0].quote = ('词' * 236) + ': A😀'
        $i.tables[0].rows[0].cells[0].text = ('词' * 236) + "：  Ａ😀更多"
    }
    $removeIR = { param($gp,$cp,$ip) [IO.File]::Delete($ip) }
    Scenario '无IR' 3 'REFERENCE_OK,SOURCE_IR_MISSING,STATUS_OK' -Files $removeIR
    Scenario '无IR但状态矛盾' 1 'REFERENCE_OK,SOURCE_IR_MISSING,STATUS_MISMATCH' { param($g,$c)
        $c.steps[0].asserted_realization = 'actual'
    } -Files $removeIR
    Scenario '缺原文' 3 'REFERENCE_OK,SOURCE_TEXT_MISSING,STATUS_OK' { param($g,$c,$i)
        $i.tables[0].rows[0].cells[0].Remove('text')
    }
    foreach ($kind in @('vision_node','hidden_text')) {
        Scenario $kind 3 'REFERENCE_OK,UNSUPPORTED_EVIDENCE_KIND,STATUS_OK' { param($g) $g.evidence[0].kind = $kind }
    }
    $rowFixture = { param($g,$i)
        $g.evidence[0].kind='table_row'
        $g.evidence[0].loc.Remove('col')
        $i.tables[0].columns=@(@{key='J';name='金额'},@{key='K';name='未填'},@{key='M';name='缺列'})
        $row=$i.tables[0].rows[0]
        $row.cite=$g.evidence[0].cite='里程碑!108'
        $row.cells=@(@{col='L';text='　'},@{col='K';text=''},@{col='J';text='－１２元'})
        $g.evidence[0].quote='L= ;金额=-12元'
        $i.tables[0].rows[1].cite='里程碑!109'
        $i.tables[0].rows[1].cells=@(@{col='L';text=' '},@{col='J';text='－１３元'})
    }
    Scenario '稀疏整行与空白' 0 $ok { param($g,$c,$i) & $rowFixture $g $i }
    Scenario '相似行引错' 1 'REFERENCE_OK,QUOTE_MISMATCH,STATUS_OK' { param($g,$c,$i)
        & $rowFixture $g $i
        $g.evidence[0].loc.row=109
        $g.evidence[0].cite=$i.tables[0].rows[1].cite
    } { param($r)
        $diff=$r.steps[0].checks[1]
        Require ($diff.cite -ceq '里程碑!109' -and $diff.observed -ceq 'L= ；金额=－１３元') '整行原文错误'
    }
    Scenario '行不存在' 1 'REFERENCE_OK,LOCATION_NOT_FOUND,STATUS_OK' { param($g,$c,$i)
        & $rowFixture $g $i
        $g.evidence[0].loc.row=110
    }
    Scenario '未知状态' 3 'REFERENCE_OK,QUOTE_OK,STATUS_UNDETERMINED' { param($g) $g.events[0].realization='unknown' }
    Scenario '缺状态' 3 'REFERENCE_OK,QUOTE_OK,STATUS_UNDETERMINED' { param($g) $g.events[0].Remove('realization') }
    Scenario '声明未知' 3 'REFERENCE_OK,QUOTE_OK,STATUS_UNDETERMINED' { param($g,$c) $c.steps[0].asserted_realization='unknown' }
    $paragraph = { param($g,$c,$i)
        $g.relations = @(@{id='R';evidence=@('P~6')})
        $g.evidence = @(@{id='P~6';doc='D01';kind='paragraph';block='P';sentence_offset=6;quote='同句。'})
        $i.blocks = @(@{id='P';type='paragraph';text='同句。不同。同句。'})
        $c.steps[0].target = @{kind='relation';id='R'}
        $c.steps[0].evidence_ids = @('P~6')
        $c.steps[0].Remove('asserted_realization')
    }
    $blockFixture = { param($g,$c,$i,$kind)
        & $paragraph $g $c $i
        $ev=$g.evidence[0]
        $ev.kind=$i.blocks[0].type=$kind
        $g.documents[0].format=$i.doc.format='pdf'
        $ev.loc=@{page=4;section=@('试点','复核')}
        $i.blocks[0].loc=$ev.loc.Clone()
    }
    foreach ($kind in @('paragraph','heading','list_item','caption')) {
        Scenario "$kind 整块" 0 'REFERENCE_OK,QUOTE_OK' { param($g,$c,$i)
            & $blockFixture $g $c $i $kind
            $ev=$g.evidence[0]
            $ev.Remove('block')
            $ev.Remove('sentence_offset')
            $i.blocks[0].id=$ev.id
            $ev.quote=$i.blocks[0].text
        }
        Scenario "$kind 同句错页" 1 'REFERENCE_OK,LOCATION_MISMATCH,QUOTE_OK' { param($g,$c,$i)
            & $blockFixture $g $c $i $kind
            $i.blocks[0].loc.page=5
        } { param($r)
            $d=$r.steps[0].checks[1]
            Require ($d.expected -ceq '4' -and $d.observed -ceq '5' -and $d.message.Contains('page')) '必须指出错页和两个页码'
        }
    }
    Scenario 'Word列表章节错且引文错' 1 'REFERENCE_OK,LOCATION_MISMATCH,QUOTE_MISMATCH' { param($g,$c,$i)
        & $blockFixture $g $c $i list_item
        $g.documents[0].format=$i.doc.format='docx'
        $g.evidence[0].loc=@{section=@('归档','复核')}
        $g.evidence[0].quote='异句。'
    } { param($r)
        $d=$r.steps[0].checks[1]
        Require ($d.expected -ceq '["归档","复核"]' -and $d.observed -ceq '["试点","复核"]') '章节须核对完整路径'
    }
    Scenario '图注缺独立坐标' 3 'REFERENCE_OK,LOCATION_AMBIGUOUS,QUOTE_OK' { param($g,$c,$i)
        & $blockFixture $g $c $i caption
        $i.blocks[0].loc.Remove('page')
    }
    Scenario '缺页码仍报告章节冲突' 1 'REFERENCE_OK,LOCATION_AMBIGUOUS,LOCATION_MISMATCH,QUOTE_OK' { param($g,$c,$i)
        & $blockFixture $g $c $i paragraph
        $i.blocks[0].loc=@{section='其他'}
    }
    Scenario '不能把标题当图注' 1 'REFERENCE_OK,LOCATION_MISMATCH' { param($g,$c,$i)
        & $blockFixture $g $c $i caption
        $i.blocks[0].type='heading'
    }
    Scenario '列表缺类型' 3 'REFERENCE_OK,LOCATION_AMBIGUOUS' { param($g,$c,$i)
        & $blockFixture $g $c $i list_item
        $i.blocks[0].Remove('type')
    }
    Scenario '段落文档格式不符' 1 'REFERENCE_OK,LOCATION_MISMATCH' { param($g,$c,$i)
        & $blockFixture $g $c $i paragraph
        $i.doc.format='docx'
    }
    Scenario '段落坐标类型错' 2 '.loc.page' { param($g,$c,$i)
        & $blockFixture $g $c $i paragraph
        $g.evidence[0].loc.page='4'
    }
    Scenario '标题章节类型错' 2 '.loc.section' { param($g,$c,$i)
        & $blockFixture $g $c $i heading
        $i.blocks[0].loc.section=@('试点',2)
    }
    Scenario '图注文字隐藏' 3 'REFERENCE_OK,HIDDEN_SOURCE' { param($g,$c,$i)
        & $blockFixture $g $c $i caption
        $i.blocks[0].flags=@('hidden:white_text')
    }
    Scenario '图谱列表项标为删除' 3 'REFERENCE_OK,HIDDEN_SOURCE' { param($g,$c,$i)
        & $blockFixture $g $c $i list_item
        $g.evidence[0].flags=@('deleted')
    }
    Scenario '普通标记仍核对' 0 'REFERENCE_OK,QUOTE_OK' { param($g,$c,$i)
        & $blockFixture $g $c $i paragraph
        $i.blocks[0].flags=@('ocr')
    }
    $shapeFixture = { param($g,$c,$i)
        & $paragraph $g $c $i
        $g.documents[0].format=$i.doc.format='pptx'
        $ev=$g.evidence[0]
        $ev.kind=$i.blocks[0].type='shape_text'
        $ev.loc=@{slide=5;shape='说明框';shape_id='12'}
        $i.blocks[0].loc=$ev.loc.Clone()
        $i.blocks+=@{id='P2';type='shape_text';text='同句。不同。同句。';loc=@{slide=6;shape='说明框';shape_id='12'}}
    }
    Scenario 'PPT文本框句子' 0 'REFERENCE_OK,QUOTE_OK' $shapeFixture
    Scenario '同名文本框跨页' 1 'REFERENCE_OK,LOCATION_MISMATCH' { param($g,$c,$i)
        & $shapeFixture $g $c $i
        $g.evidence[0].block='P2'
    } { param($r)
        $d=$r.steps[0].checks[1]
        Require ($d.expected -ceq '5' -and $d.observed -ceq '6') '应指出错页'
    }
    Scenario 'PPT文本框坐标不足' 3 'REFERENCE_OK,LOCATION_AMBIGUOUS' { param($g,$c,$i)
        & $shapeFixture $g $c $i
        $g.evidence[0].loc.Remove('slide')
    }
    Scenario '显示出处错但原文正确' 1 'REFERENCE_OK,LOCATION_MISMATCH,QUOTE_OK,STATUS_OK' { param($g,$c,$i)
        $g.evidence[0].cite='里程碑!J109'
        $i.tables[0].rows[0].cells[0].Remove('cite')
    } { param($r)
        $diff=$r.steps[0].checks[1]
        Require ($diff.expected -ceq '里程碑!J109' -and $diff.observed -ceq '里程碑!J108') '应独立重建 Excel 地址'
    }
    Scenario 'Excel独立确认出处' 0 $ok { param($g,$c,$i) $i.tables[0].rows[0].cells[0].Remove('cite') }
    Scenario '段落显示出处无法独证' 3 'REFERENCE_OK,CITE_UNVERIFIABLE,QUOTE_OK' { param($g,$c,$i)
        & $paragraph $g $c $i
        $g.evidence[0].cite='第九段'
    }
    Scenario '相同段落文字错显示出处' 1 'REFERENCE_OK,LOCATION_MISMATCH,QUOTE_OK' { param($g,$c,$i)
        & $paragraph $g $c $i
        $g.evidence[0].cite='第九段'
        $i.blocks[0].cite='第二段'
        $i.blocks+=@{id='Q';type='paragraph';cite='第九段';text=$i.blocks[0].text}
    }
    Scenario '关系句子' 0 'REFERENCE_OK,QUOTE_OK' $paragraph
    Scenario '错误句子偏移' 1 'REFERENCE_OK,QUOTE_MISMATCH' { param($g,$c,$i)
        & $paragraph $g $c $i
        $g.evidence[0].sentence_offset=3
    }
    Scenario '缺段落' 1 'REFERENCE_OK,LOCATION_NOT_FOUND' { param($g,$c,$i)
        & $paragraph $g $c $i
        $g.evidence[0].Remove('block')
    }
    Scenario '空链' 2 '步骤.json.steps' { param($g,$c) $c.steps=@() }
    Scenario '未知目标类型' 2 '.target.kind' { param($g,$c) $c.steps[0].target.kind='metric' }
    Scenario '关系声明状态' 2 '.asserted_realization' { param($g,$c) $c.steps[0].target.kind='relation' }
    Scenario '非法状态' 2 '.asserted_realization' { param($g,$c) $c.steps[0].asserted_realization='cancelled' }
    Scenario '版本错误' 2 '图谱.json.schema' { param($g) $g.schema='hkg-graph/1' }
    Scenario 'IR版本错误' 2 '.JSON.ir_version' { param($g,$c,$i) $i.ir_version='0.2' }
    Scenario '链版本错误' 2 '步骤.json.schema' { param($g,$c) $c.schema='suzhi-chain/2' }
    Scenario '工作表字段类型错' 2 '.loc.sheet' { param($g) $g.evidence[0].loc.sheet=42 }
    Scenario 'IR幻灯片字段类型错' 2 '.loc.slide' { param($g,$c,$i)
        & $shapeFixture $g $c $i
        $i.blocks[0].loc.slide='5'
    }
    Scenario '字段类型错' 2 '.loc.row' { param($g) $g.evidence[0].loc.row='108' }
    Scenario '步骤重复' 2 '.steps[1].step_id' { param($g,$c) $c.steps += $c.steps[0] }
    Scenario '证据重复' 2 '.evidence[1].id' { param($g) $g.evidence += $g.evidence[0] }
    Scenario '文档重复' 2 '.documents[1].doc' { param($g) $g.documents += $g.documents[0] }
    Scenario '对象重复' 2 '.events[1].id' { param($g) $g.events += $g.events[0] }
    Scenario '行号重复' 2 '.rows[2].row' { param($g,$c,$i) $i.tables[0].rows += $i.tables[0].rows[0] }
    Scenario '列键重复' 2 '.cells[1].col' { param($g,$c,$i) $i.tables[0].rows[0].cells += $i.tables[0].rows[0].cells[0] }
    Scenario '重复IR身份' 2 '.doc.doc_id' -Files { param($gp,$cp,$ip,$dir)
        [IO.File]::Copy($ip,(Join-Path $dir '副本.json'))
    }
    Scenario '坏JSON' 2 '步骤.json' -Files { param($gp,$cp) [IO.File]::WriteAllText($cp,'{') }
    Scenario '重复JSON键' 2 '图谱.json' -Files { param($gp) [IO.File]::WriteAllText($gp,'{"schema":"a","schema":"b"}') }
    Scenario '坏编码' 2 'UTF-8' -Files { param($gp) [IO.File]::WriteAllBytes($gp,[byte[]](255,254,0)) }
    Scenario '无目录' 2 '解析 材料' -Files { param($gp,$cp,$ip,$dir)
        [IO.File]::Delete($ip)
        [IO.Directory]::Delete($dir)
    }
    Scenario '有BOM' 0 $ok -Files { param($gp)
        [IO.File]::WriteAllText($gp,[IO.File]::ReadAllText($gp),[Text.UTF8Encoding]::new($true))
    }
    Scenario '忽略子目录' 0 $ok -Files { param($gp,$cp,$ip,$dir)
        $folder = [IO.Directory]::CreateDirectory((Join-Path $dir '子目录.json'))
        [IO.File]::WriteAllText((Join-Path $folder.FullName '无效.json'),'{')
    }
    Scenario '文件扩展名识别Excel' 0 $ok { param($g,$c,$i)
        $g.documents[0].Remove('format')
        $i.doc.Remove('format')
    }
    Scenario '空引文和无IR' 1 'REFERENCE_OK,SOURCE_IR_MISSING,EMPTY_QUOTE,STATUS_OK' { param($g)
        $g.evidence[0].quote=''
    } -Files $removeIR
    Scenario '仅指定证据参与核查' 0 $ok { param($g)
        $g.events[0].evidence += '没有被该步引用的证据'
    }
    $first = Invoke-Check ($badArgs + @('--format','json')) 1
    $again = Invoke-Check ($badArgs + @('--format','json')) 1
    Require ($first -ceq $again) '相同输入产生了不同输出'
    $total++
    $refsDir = Join-Path $root 'examples/refs'
    $refsArgs = @('verify-refs','--ir-dir',(Join-Path $refsDir 'ir'),'--refs')
    $asJson = @('--format','json')
    $refFile = Join-Path $refsDir 'refs.json'
    $issueFile = Join-Path $refsDir 'issues.json'
    $pass = Invoke-Check ($refsArgs + $refFile + $asJson) 0 | ConvertFrom-Json -AsHashtable
    $span = $pass.refs[0].span
    Require ($pass.schema -ceq 'suzhi-refs-check/1' -and $pass.summary.pass -eq 2 -and
        $span.start_utf16 -eq 3 -and $span.end_utf16 -eq 14 -and $span.raw_quote -ceq "集合点`n设在 2 号门") '短引文应返回原文和 UTF-16 范围'
    $total++
    $issues = Invoke-Check ($refsArgs + $issueFile + $asJson) 1 | ConvertFrom-Json -AsHashtable
    Require (($issues.refs.status -join ',') -ceq 'pass,review,fail,fail' -and
        $issues.refs[1].checks[0].code -ceq 'QUOTE_AMBIGUOUS' -and !$issues.refs[1].Contains('span') -and
        $issues.refs[2].checks[0].code -ceq 'QUOTE_MISMATCH' -and !$issues.refs[2].Contains('span') -and
        ($issues.refs[3].checks.code -join ',') -ceq 'LOCATION_MISMATCH,QUOTE_OK' -and
        $issues.refs[3].checks[0].observed -ceq '5') '重复、错块与错页必须分别诊断'
    $total++
    $text = Invoke-Check ($refsArgs + $issueFile) 1
    foreach ($value in @('refs[0] [pass]', 'UTF-16 [3, 14)', '集合点\n设在 2 号门', 'refs[1] [review]', 'QUOTE_AMBIGUOUS', 'H:times')) {
        Require ($text.Contains($value)) "引文文本报告缺少 $value"
    }
    $total++
    $inputPath = Join-Path $temp '短引文.json'
    foreach ($case in @(
        @{data=@{doc_id='H';block='H:times';quote='试运行'}; exitCode=3; expected='QUOTE_AMBIGUOUS'}
        @{data=@{doc_id='H';block='H:times';quote=' 　'}; exitCode=1; expected='EMPTY_QUOTE'}
        @{data=@{doc_id='H';block='missing';quote='试运行'}; exitCode=1; expected='LOCATION_NOT_FOUND'}
        @{data=@{doc_id='H';block='H:times';quote='周六试运行';cite='第六页'}; exitCode=1; expected='LOCATION_MISMATCH'}
        @{data=@{doc_id='H';block='H:times';quote='周六试运行';loc=@{page='5'}}; exitCode=2; expected='[0].loc.page'}
        @{data=@{doc_id='H';block='H:times';quote=42}; exitCode=2; expected='[0].quote'}
        @{data=@{doc_id='H';quote='试运行'}; exitCode=2; expected='[0].block'}
        @{data=@{block='H:times';quote='试运行'}; exitCode=2; expected='[0].doc_id'}
    )) {
        Save-Data @($case.data) $inputPath
        $output = Invoke-Check ($refsArgs + $inputPath + $asJson) $case.exitCode
        Require ($output.Contains($case.expected)) "引文核对缺少 $($case.expected) / $output"
        $total++
    }
    Save-Data @() $inputPath
    $empty = Invoke-Check ($refsArgs + $inputPath) 2
    Require ($empty.Contains('非空引文数组')) '不能接受空引文清单'
    $total++
    $mixed = Invoke-Check ($refsArgs + $refFile + @('--graph','unused')) 2
    Require ($mixed.Contains('--graph')) '单独校对引文时不能默默忽略图谱'
    $total++
    Write-Output "通过 $total 个原生 CLI 场景"
} finally {
    $resolved = [IO.Path]::GetFullPath($temp)
    if ([IO.Path]::GetDirectoryName($resolved) -eq $build -and [IO.Path]::GetFileName($resolved) -match '^核查 样例-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
