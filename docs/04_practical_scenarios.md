# 第4章：実務シナリオ演習

---

## はじめに

この章では、実際の現場で発生しやすい3つのシナリオを通じて、
第3章で学んだコマンドを**組み合わせて使う**練習をします。

```
シナリオ1: 容量逼迫アラートへの対応
シナリオ2: 特定共有のアクセス権確認依頼
シナリオ3: ノード障害発生時の初期確認
```

---

## シナリオ1：容量逼迫時の確認手順

### 状況

> 監視ツールから「Isilonの使用率が85%を超えた」というアラートが届きました。
> 上長から「どこがどれだけ使っているか調査して報告するよう」指示されました。

### 調査フロー

```
[アラート受信]
     ↓
[STEP1] クラスタ全体の容量確認
     ↓
[STEP2] どのプールが逼迫しているか特定
     ↓
[STEP3] 大量消費しているディレクトリを特定
     ↓
[STEP4] クォータ設定の確認
     ↓
[STEP5] 結果をレポートとして出力
```

### STEP1: クラスタ全体の容量確認

```powershell
#=============================================================
# シナリオ1 - STEP1: 全体容量確認
#=============================================================

# セッション確立（未実施の場合）
. "C:\Scripts\IsilonConnection.ps1"
$session = Connect-Isilon -HostName "192.168.1.100" -Credential (Get-Credential)

# 容量単位変換関数
function Convert-BytesToReadable {
    param([long]$Bytes)
    if ($Bytes -ge 1TB) { return "{0:N2} TB" -f ($Bytes / 1TB) }
    elseif ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
    else { return "{0:N2} MB" -f ($Bytes / 1MB) }
}

# 全体容量取得
$pools = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/storagepool/storagepools"

Write-Host "=== [STEP1] ストレージプール容量確認 ===" -ForegroundColor Cyan
Write-Host "確認日時: $(Get-Date -Format 'yyyy/MM/dd HH:mm:ss')"
Write-Host ""

$alertPools = @()

foreach ($pool in $pools.storagepools) {
    $total   = $pool.usage.total
    $used    = $pool.usage.used
    $avail   = $pool.usage.avail
    $pct     = [math]::Round(($used / $total) * 100, 1)

    $statusMark = switch ($true) {
        ($pct -ge 90) { "✖ 危険" }
        ($pct -ge 80) { "⚠ 警告" }
        default       { "✓ 正常" }
    }

    Write-Host "プール: $($pool.name)"
    Write-Host "  総容量  : $(Convert-BytesToReadable $total)"
    Write-Host "  使用済み: $(Convert-BytesToReadable $used) ($pct%)"
    Write-Host "  空き容量: $(Convert-BytesToReadable $avail)"
    Write-Host "  状態    : $statusMark"
    Write-Host ""

    if ($pct -ge 80) { $alertPools += $pool.name }
}

if ($alertPools.Count -gt 0) {
    Write-Host "⚠ 警告対象プール: $($alertPools -join ', ')" -ForegroundColor Yellow
}
```

### STEP2: 大量消費しているディレクトリの特定

```powershell
#=============================================================
# シナリオ1 - STEP2: ディレクトリ別使用量確認
#=============================================================

# クォータ設定からディレクトリ別使用量を取得
$quotas = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/quota/quotas?type=directory"

Write-Host "=== [STEP2] ディレクトリ別使用量（上位10件） ===" -ForegroundColor Cyan
Write-Host ""

# 使用量の多い順にソートして上位10件を表示
$sortedQuotas = $quotas.quotas |
    Sort-Object { $_.usage.logical } -Descending |
    Select-Object -First 10

foreach ($quota in $sortedQuotas) {
    $usedReadable = Convert-BytesToReadable -Bytes $quota.usage.logical
    $limitReadable = if ($quota.thresholds.hard) {
        Convert-BytesToReadable -Bytes $quota.thresholds.hard
    } else {
        "制限なし"
    }

    Write-Host "パス      : $($quota.path)"
    Write-Host "  使用量  : $usedReadable"
    Write-Host "  上限    : $limitReadable"
    Write-Host ""
}
```

### STEP3: 特定ディレクトリの詳細調査

```powershell
#=============================================================
# シナリオ1 - STEP3: 問題のディレクトリを詳しく確認
#=============================================================

# 調査対象パスを指定（STEP2で特定した大容量ディレクトリ）
$targetPath = "/ifs/data/dept_video"

# そのパス配下のクォータ一覧を取得
$subQuotas = Invoke-IsilonAPI -Session $session `
    -Endpoint "/platform/1/quota/quotas?path=$([uri]::EscapeDataString($targetPath))&recurse_path_children=true"

Write-Host "=== [STEP3] $targetPath 配下の使用量 ===" -ForegroundColor Cyan

$subQuotas.quotas |
    Sort-Object { $_.usage.logical } -Descending |
    ForEach-Object {
        Write-Host "  $($_.path): $(Convert-BytesToReadable $_.usage.logical)"
    }
```

### STEP4: レポート出力

```powershell
#=============================================================
# シナリオ1 - STEP4: 調査レポートの出力
#=============================================================

$reportPath = "C:\Reports\capacity_report_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"

$reportData = $sortedQuotas | ForEach-Object {
    [PSCustomObject]@{
        パス       = $_.path
        使用量_GB  = [math]::Round($_.usage.logical / 1GB, 2)
        上限_GB    = if ($_.thresholds.hard) { [math]::Round($_.thresholds.hard / 1GB, 2) } else { "制限なし" }
        確認日時   = (Get-Date -Format 'yyyy/MM/dd HH:mm:ss')
    }
}

$reportData | Export-Csv -Path $reportPath -NoTypeInformation -Encoding UTF8BOM
Write-Host "レポート出力完了: $reportPath" -ForegroundColor Green
```

---

## シナリオ2：特定共有のアクセス権確認

### 状況

> 「情報システム部の田中さんから、`dept_finance`共有にアクセスできないという問い合わせがあった。
> DOMAIN\tanaka がその共有にどんな権限を持っているか確認してほしい。」

### 調査フロー

```
[問い合わせ受信]
     ↓
[STEP1] 対象共有の権限設定を確認
     ↓
[STEP2] 対象ユーザーの所属グループを確認
     ↓
[STEP3] ユーザー/グループでの権限を突き合わせ
     ↓
[STEP4] 問題箇所を特定して報告
```

### STEP1: 対象共有の権限確認

```powershell
#=============================================================
# シナリオ2 - STEP1: 共有のアクセス権限確認
#=============================================================

$targetShare = "dept_finance"   # 調査対象の共有名
$targetUser  = "DOMAIN\tanaka" # 問い合わせユーザー

# 共有情報を取得
$shareDetail = Invoke-IsilonAPI -Session $session `
    -Endpoint "/platform/4/protocols/smb/shares/$targetShare"

Write-Host "=== [STEP1] 共有権限確認: $targetShare ===" -ForegroundColor Cyan
Write-Host "パス: $($shareDetail.shares[0].path)"
Write-Host ""
Write-Host "設定されている権限:"

foreach ($perm in $shareDetail.shares[0].permissions) {
    $permColor = switch ($perm.permission) {
        "full"   { "Red" }
        "change" { "Yellow" }
        "read"   { "Green" }
        default  { "White" }
    }
    Write-Host "  $($perm.trustee.name): $($perm.permission)" -ForegroundColor $permColor
}
```

### 出力例

```
=== [STEP1] 共有権限確認: dept_finance ===
パス: /ifs/data/finance

設定されている権限:
  DOMAIN\finance_managers: full
  DOMAIN\finance_users: change
  DOMAIN\admins: full
```

### STEP2: ユーザーの所属グループ確認

```powershell
#=============================================================
# シナリオ2 - STEP2: ユーザーの所属グループ確認
#=============================================================

Write-Host "=== [STEP2] $targetUser の所属グループ確認 ===" -ForegroundColor Cyan
Write-Host ""
Write-Host "※ Active Directoryユーザーのグループは PowerShellで確認可能です"
Write-Host ""

# Active Directoryモジュールが使える場合（ADに参加しているPC）
# Import-Module ActiveDirectory
# $adUser = Get-ADUser -Identity "tanaka" -Properties MemberOf
# $adUser.MemberOf

# Isilonのローカルユーザーの場合
$userName = "tanaka"
try {
    $userInfo = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/auth/users/$userName"
    Write-Host "ユーザー名: $($userInfo.users[0].name)"
    Write-Host "所属グループ:"
    foreach ($group in $userInfo.users[0].member_of) {
        Write-Host "  - $($group.name)"
    }
} catch {
    Write-Host "ローカルユーザーが見つかりません。ADユーザーの可能性があります。" -ForegroundColor Yellow
    Write-Host "ADの管理者に所属グループを確認してください。"
}
```

### STEP3: 権限の突き合わせと判定

```powershell
#=============================================================
# シナリオ2 - STEP3: アクセス可否の判定
#=============================================================

Write-Host "=== [STEP3] アクセス権判定結果 ===" -ForegroundColor Cyan
Write-Host ""

# 調査結果のまとめ（実際の環境ではSTEP1・2の結果を使う）
Write-Host "■ 共有: $targetShare"
Write-Host "  パス: /ifs/data/finance"
Write-Host ""
Write-Host "■ 確認ユーザー: $targetUser"
Write-Host ""
Write-Host "■ 共有に設定されている権限:"
Write-Host "  - DOMAIN\finance_managers: フルコントロール"
Write-Host "  - DOMAIN\finance_users: 変更"
Write-Host "  - DOMAIN\admins: フルコントロール"
Write-Host ""
Write-Host "■ $targetUser の所属グループ:"
Write-Host "  - DOMAIN\Domain Users"
Write-Host "  - DOMAIN\general_staff"
Write-Host ""
Write-Host "■ 判定: $targetUser はいずれの権限にも該当しないため、アクセス不可" -ForegroundColor Red
Write-Host ""
Write-Host "■ 推奨対処:"
Write-Host "  DOMAIN\tanaka を DOMAIN\finance_users グループに追加する"
Write-Host "  または、共有に直接 DOMAIN\tanaka: read の権限を付与する"
```

---

## シナリオ3：ノード障害確認

### 状況

> 監視から「Isilonのノードに関するアラート」が届いた。
> 何が起きているか確認し、影響範囲を把握して上長に報告する。

### 調査フロー

```
[アラート受信]
     ↓
[STEP1] ノードの全体状態確認
     ↓
[STEP2] 障害ノードの詳細確認
     ↓
[STEP3] ドライブ状態確認
     ↓
[STEP4] イベントログ確認
     ↓
[STEP5] 影響範囲の確認・報告
```

### STEP1: 全ノードの状態確認

```powershell
#=============================================================
# シナリオ3 - STEP1: ノード全体ステータス確認
#=============================================================

$nodes = Invoke-IsilonAPI -Session $session -Endpoint "/platform/3/cluster/nodes"

Write-Host "=== [STEP1] ノード状態一覧 ===" -ForegroundColor Cyan
Write-Host "確認日時: $(Get-Date -Format 'yyyy/MM/dd HH:mm:ss')"
Write-Host ""

$problemNodes = @()

foreach ($node in $nodes.nodes) {
    $status = $node.state.status
    $isHealthy = $status -match "L3N|HEALTHY|OK"

    if ($isHealthy) {
        Write-Host "ノード $($node.id): 正常 ($status)" -ForegroundColor Green
    } else {
        Write-Host "ノード $($node.id): 異常！ ($status)" -ForegroundColor Red
        $problemNodes += $node
    }
}

Write-Host ""
if ($problemNodes.Count -gt 0) {
    Write-Host "異常検知ノード数: $($problemNodes.Count)" -ForegroundColor Red
    Write-Host "対象ノード: $($problemNodes.id -join ', ')"
} else {
    Write-Host "すべてのノードは正常です。" -ForegroundColor Green
}
```

### STEP2: 障害ノードの詳細確認

```powershell
#=============================================================
# シナリオ3 - STEP2: 障害ノードの詳細情報
#=============================================================

# 障害ノードIDを指定（STEP1で特定したノードID）
$problemNodeId = 2

$nodeDetail = Invoke-IsilonAPI -Session $session `
    -Endpoint "/platform/3/cluster/nodes/$problemNodeId"

Write-Host "=== [STEP2] ノード$problemNodeId 詳細情報 ===" -ForegroundColor Cyan

$n = $nodeDetail.nodes[0]
Write-Host "ノード番号  : $($n.id)"
Write-Host "ホスト名    : $($n.name)"
Write-Host "モデル      : $($n.hardware.model)"
Write-Host "シリアル番号: $($n.hardware.serial_number)"
Write-Host "ステータス  : $($n.state.status)" -ForegroundColor Red
Write-Host "接続状態    : $($n.state.readonly)"
Write-Host "IPアドレス  :"
foreach ($ip in $n.interfaces) {
    Write-Host "  - $($ip.name): $($ip.ip)"
}
```

### STEP3: ドライブ状態確認

```powershell
#=============================================================
# シナリオ3 - STEP3: ドライブ状態確認
#=============================================================

$drives = Invoke-IsilonAPI -Session $session `
    -Endpoint "/platform/3/cluster/nodes/$problemNodeId/drives"

Write-Host "=== [STEP3] ノード$problemNodeId ドライブ状態 ===" -ForegroundColor Cyan
Write-Host ""

$problemDrives = @()

foreach ($drive in $drives.nodes[0].drives) {
    $driveColor = switch ($drive.ui_state) {
        "HEALTHY"   { "Green" }
        "SMARTFAIL" { "Yellow" }
        "DEAD"      { "Red" }
        default     { "Gray" }
    }

    Write-Host "  ベイ $($drive.bay_number): $($drive.ui_state) - $($drive.model)" `
        -ForegroundColor $driveColor

    if ($drive.ui_state -ne "HEALTHY") {
        $problemDrives += $drive
    }
}

Write-Host ""
if ($problemDrives.Count -gt 0) {
    Write-Host "問題のあるドライブ: $($problemDrives.Count) 台" -ForegroundColor Red
    Write-Host ""
    Write-Host "■ ドライブ状態の説明:"
    Write-Host "  HEALTHY   : 正常"
    Write-Host "  SMARTFAIL : 劣化中（交換推奨）"
    Write-Host "  DEAD      : 故障（即座に交換が必要）"
    Write-Host "  REPLACE   : 交換済みスロット（新ドライブ待ち）"
}
```

### STEP4: イベントログ確認

```powershell
#=============================================================
# シナリオ3 - STEP4: イベントログ確認
#=============================================================

# 直近のクリティカルイベントを確認
$events = Invoke-IsilonAPI -Session $session `
    -Endpoint "/platform/3/event/events?resolved=false&severity=critical"

Write-Host "=== [STEP4] 未解決のクリティカルイベント ===" -ForegroundColor Cyan
Write-Host ""

if ($events.events.Count -eq 0) {
    Write-Host "クリティカルイベントはありません。" -ForegroundColor Green
} else {
    foreach ($event in $events.events | Select-Object -First 10) {
        $eventTime = [DateTimeOffset]::FromUnixTimeSeconds($event.time).ToLocalTime()
        Write-Host "発生時刻 : $($eventTime.ToString('yyyy/MM/dd HH:mm:ss'))"
        Write-Host "  ID     : $($event.id)"
        Write-Host "  メッセージ: $($event.message)"
        Write-Host "  重要度 : $($event.severity)"
        Write-Host ""
    }
}
```

### STEP5: 報告用サマリー作成

```powershell
#=============================================================
# シナリオ3 - STEP5: 上長への報告サマリー出力
#=============================================================

$reportPath = "C:\Reports\node_incident_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"

$summary = @"
===================================================
Isilonノード障害 調査レポート
===================================================
確認日時    : $(Get-Date -Format 'yyyy/MM/dd HH:mm:ss')
確認者      : $env:USERNAME
対象クラスタ: $($session.BaseURL)

【概要】
- 障害ノード数 : $($problemNodes.Count) 台
- 問題ドライブ数: $($problemDrives.Count) 台

【ノード状況】
$(foreach ($n in $problemNodes) { "  - ノード $($n.id): $($n.state.status)`n" })

【影響範囲】
- データアクセスへの影響: 保護レベルにより継続可能（要確認）
- パフォーマンスへの影響: 一部低下の可能性あり

【推奨対応】
1. Dellサポートへの障害連絡（保守契約の確認）
2. 障害ノードのIsolate対応（既存データ保護のため）
3. 代替ノードの手配（必要な場合）

【参考：イベントID一覧】
$(foreach ($e in $events.events | Select-Object -First 5) { "  - $($e.id): $($e.message)`n" })
===================================================
"@

$summary | Out-File -FilePath $reportPath -Encoding UTF8
Write-Host "報告書を保存しました: $reportPath" -ForegroundColor Green
Write-Output $summary
```

---

## 演習問題

学習の確認として、以下の問題を自分の環境で試してください：

### 問題1（レベル：初級）
クラスタ内のすべてのSMB共有を取得し、「共有名・パス・権限数」をCSVに出力してください。

### 問題2（レベル：中級）
使用率が70%を超えているストレージプールを抽出し、
「プール名・使用率・空き容量」を表示するスクリプトを作成してください。

### 問題3（レベル：上級）
DOMAIN\tanaka というユーザーがアクセス可能なすべてのSMB共有と、
その権限レベルを一覧表示するスクリプトを作成してください。

---

**次のステップ：[第5章 トラブルシューティング](05_troubleshooting.md)**
