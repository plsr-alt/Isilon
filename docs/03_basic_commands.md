# 第3章：基本操作コマンド集

---

## 前提：セッション変数の準備

この章のすべてのコマンドは、第2章で作成した接続ヘルパー関数を使います。
まず以下を実行してセッションを確立してください：

```powershell
# IsilonConnection.ps1 を読み込む（ファイルのパスは環境に合わせて変更）
. "C:\Scripts\IsilonConnection.ps1"

# 接続
$session = Connect-Isilon -HostName "192.168.1.100" -Credential (Get-Credential)
```

---

## 3-1. クラスタ情報取得

### 何をしているか

クラスタ全体の基本情報（名前、OneFSバージョン、ライセンス状況など）を取得します。
初めて接続したとき、または環境確認のために最初に実行するコマンドです。

### 実行コマンド

```powershell
#------------------------------------------------------------
# クラスタ基本情報の取得
#------------------------------------------------------------
$clusterConfig = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/cluster/config"

# 主要な情報を表示
Write-Host "=== クラスタ基本情報 ===" -ForegroundColor Cyan
Write-Host "クラスタ名    : $($clusterConfig.name)"
Write-Host "OneFSバージョン: $($clusterConfig.onefs_version.release)"
Write-Host "クラスタGUID  : $($clusterConfig.guid)"
Write-Host "タイムゾーン  : $($clusterConfig.timezone.name)"
```

### 出力例

```
=== クラスタ基本情報 ===
クラスタ名    : myisilon-cluster
OneFSバージョン: v9.3.0.0
クラスタGUID  : 0000-0000-1234-5678
タイムゾーン  : Japan Standard Time
```

### 実務での活用シーン

- 環境調査時にクラスタの基本情報を記録する
- OneFSバージョンを確認してパッチ適用の必要性を判断する
- 複数クラスタを管理する際に接続先の確認をする

---

### クラスタの統計情報（パフォーマンス概要）

```powershell
#------------------------------------------------------------
# クラスタ統計情報（CPU・メモリ使用率など）
#------------------------------------------------------------
$clusterStats = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/statistics/current"

# 統計の一部を表示する例
# ※ キーは環境によって異なる場合があります
$stats = $clusterStats.stats
foreach ($stat in $stats | Select-Object -First 10) {
    Write-Host "$($stat.key) : $($stat.value)"
}
```

---

## 3-2. ノード情報確認

### 何をしているか

クラスタを構成している各ノードの状態を確認します。
ノードが正常に動作しているか、何台のノードがあるかを把握できます。

### 実行コマンド

```powershell
#------------------------------------------------------------
# ノード一覧の取得
#------------------------------------------------------------
$nodeList = Invoke-IsilonAPI -Session $session -Endpoint "/platform/3/cluster/nodes"

Write-Host "=== ノード一覧 ===" -ForegroundColor Cyan
Write-Host ("総ノード数: " + $nodeList.nodes.Count)
Write-Host ""

foreach ($node in $nodeList.nodes) {
    Write-Host "--- ノード $($node.id) ---"
    Write-Host "  論理名      : $($node.lnn)"          # LNN = Logical Node Number
    Write-Host "  ステータス  : $($node.state.status)"
    Write-Host "  モデル      : $($node.hardware.model)"
    Write-Host ""
}
```

### 出力例

```
=== ノード一覧 ===
総ノード数: 3

--- ノード 1 ---
  論理名      : 1
  ステータス  : L3N (正常)
  モデル      : PowerScale F200

--- ノード 2 ---
  論理名      : 2
  ステータス  : L3N (正常)
  モデル      : PowerScale F200

--- ノード 3 ---
  論理名      : 3
  ステータス  : L3N (正常)
  モデル      : PowerScale F200
```

### ノードの詳細情報（特定ノードを指定）

```powershell
#------------------------------------------------------------
# 特定ノードの詳細情報（ノード番号1の場合）
#------------------------------------------------------------
$nodeDetail = Invoke-IsilonAPI -Session $session -Endpoint "/platform/3/cluster/nodes/1"

Write-Host "=== ノード詳細情報 ===" -ForegroundColor Cyan
Write-Host "ノード番号   : $($nodeDetail.nodes[0].id)"
Write-Host "ホスト名     : $($nodeDetail.nodes[0].name)"
Write-Host "シリアル番号 : $($nodeDetail.nodes[0].hardware.serial_number)"
Write-Host "CPUモデル   : $($nodeDetail.nodes[0].hardware.cpu)"
Write-Host "メモリ       : $($nodeDetail.nodes[0].hardware.memory) bytes"
```

### ノードのドライブ状態確認

```powershell
#------------------------------------------------------------
# ノードのドライブ状態確認
#------------------------------------------------------------
$nodeDrives = Invoke-IsilonAPI -Session $session -Endpoint "/platform/3/cluster/nodes/1/drives"

Write-Host "=== ノード1 ドライブ状態 ===" -ForegroundColor Cyan
foreach ($drive in $nodeDrives.nodes[0].drives) {
    $statusColor = if ($drive.ui_state -eq "HEALTHY") { "Green" } else { "Red" }
    Write-Host "  スロット $($drive.bay_number): $($drive.ui_state) - $($drive.model)" -ForegroundColor $statusColor
}
```

### 出力例

```
=== ノード1 ドライブ状態 ===
  スロット 1: HEALTHY - SEAGATE ST12000NM0117
  スロット 2: HEALTHY - SEAGATE ST12000NM0117
  スロット 3: HEALTHY - SEAGATE ST12000NM0117
  スロット 4: SMARTFAIL - SEAGATE ST12000NM0117   ← 要注意！
```

### 実務での活用シーン

- 定期的なノード正常性確認（死活監視）
- ドライブ障害の早期発見
- ノード追加後の確認作業

---

## 3-3. 容量確認

### 何をしているか

クラスタ全体の容量（総容量、使用量、空き容量）を確認します。
容量管理は日常的に行う重要な監視業務です。

### 全体容量の確認

```powershell
#------------------------------------------------------------
# クラスタ全体の容量情報
#------------------------------------------------------------
$storageStats = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/storagepool/storagepools"

# 容量をGB/TB単位に変換する関数
function Convert-BytesToReadable {
    param([long]$Bytes)
    if ($Bytes -ge 1TB) { return "{0:N2} TB" -f ($Bytes / 1TB) }
    elseif ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
    elseif ($Bytes -ge 1MB) { return "{0:N2} MB" -f ($Bytes / 1MB) }
    else { return "$Bytes bytes" }
}

Write-Host "=== ストレージプール容量 ===" -ForegroundColor Cyan
foreach ($pool in $storageStats.storagepools) {
    $totalGB = Convert-BytesToReadable -Bytes $pool.usage.total
    $usedGB  = Convert-BytesToReadable -Bytes $pool.usage.used
    $freeGB  = Convert-BytesToReadable -Bytes $pool.usage.avail
    $usagePct = [math]::Round(($pool.usage.used / $pool.usage.total) * 100, 1)

    Write-Host ""
    Write-Host "プール名    : $($pool.name)"
    Write-Host "  総容量    : $totalGB"
    Write-Host "  使用済み  : $usedGB ($usagePct%)"
    Write-Host "  空き容量  : $freeGB"

    # 80%超えたら警告
    if ($usagePct -ge 80) {
        Write-Host "  ⚠ 警告: 使用率が80%を超えています！" -ForegroundColor Yellow
    }
    if ($usagePct -ge 90) {
        Write-Host "  ✖ 危険: 使用率が90%を超えています！至急対応が必要です！" -ForegroundColor Red
    }
}
```

### 出力例

```
=== ストレージプール容量 ===

プール名    : ssd_pool
  総容量    : 50.00 TB
  使用済み  : 32.50 TB (65.0%)
  空き容量  : 17.50 TB

プール名    : hdd_pool
  総容量    : 200.00 TB
  使用済み  : 185.00 TB (92.5%)
  空き容量  : 15.00 TB
  ✖ 危険: 使用率が90%を超えています！至急対応が必要です！
```

### ディレクトリ別の使用量確認

```powershell
#------------------------------------------------------------
# 特定ディレクトリの使用量確認
# ※ ディレクトリパスをURLエンコードする必要あり
#------------------------------------------------------------
$dirPath = "/ifs/data"
$encodedPath = [uri]::EscapeDataString($dirPath)

$quotaList = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/quota/quotas"

Write-Host "=== クォータ（容量制限）設定一覧 ===" -ForegroundColor Cyan
foreach ($quota in $quotaList.quotas) {
    if ($quota.type -eq "directory") {
        $usedGB  = Convert-BytesToReadable -Bytes $quota.usage.logical
        $limitGB = if ($quota.thresholds.hard) {
                       Convert-BytesToReadable -Bytes $quota.thresholds.hard
                   } else { "制限なし" }

        Write-Host "  パス      : $($quota.path)"
        Write-Host "  使用量    : $usedGB"
        Write-Host "  上限      : $limitGB"
        Write-Host ""
    }
}
```

### 実務での活用シーン

- 毎日/毎週の容量監視レポート作成
- 容量アラートへの対応（拡張計画の立案）
- ユーザー・部門別の使用量把握

---

## 3-4. 共有設定確認

### SMB共有の確認

```powershell
#------------------------------------------------------------
# SMB共有一覧の取得
#------------------------------------------------------------
$smbShares = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/smb/shares"

Write-Host "=== SMB共有一覧 ===" -ForegroundColor Cyan
Write-Host ("総共有数: " + $smbShares.shares.Count)
Write-Host ""

foreach ($share in $smbShares.shares) {
    Write-Host "共有名    : $($share.name)"
    Write-Host "  パス    : $($share.path)"
    Write-Host "  説明    : $($share.description)"
    Write-Host "  有効    : $($share.browsable)"

    # アクセス権限の表示
    if ($share.permissions) {
        Write-Host "  権限:"
        foreach ($perm in $share.permissions) {
            Write-Host "    - $($perm.trustee.name): $($perm.permission)"
        }
    }
    Write-Host ""
}
```

### 出力例

```
=== SMB共有一覧 ===
総共有数: 3

共有名    : data_share
  パス    : /ifs/data/shared
  説明    : 共有データ領域
  有効    : True
  権限:
    - Everyone: read
    - DOMAIN\data_editors: change
    - DOMAIN\admins: full

共有名    : dept_finance
  パス    : /ifs/data/finance
  説明    : 経理部門専用
  有効    : True
  権限:
    - DOMAIN\finance_users: change
    - DOMAIN\admins: full
```

### 特定の共有を名前で検索

```powershell
#------------------------------------------------------------
# 特定の共有を名前で検索
#------------------------------------------------------------
$searchName = "data_share"  # 検索する共有名

$allShares = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/smb/shares"
$found = $allShares.shares | Where-Object { $_.name -eq $searchName }

if ($found) {
    Write-Host "=== 共有詳細: $searchName ===" -ForegroundColor Cyan
    $found | Format-List
} else {
    Write-Host "共有が見つかりませんでした: $searchName" -ForegroundColor Yellow
}
```

### NFS共有（エクスポート）の確認

```powershell
#------------------------------------------------------------
# NFSエクスポート一覧の取得
#------------------------------------------------------------
$nfsExports = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/nfs/exports"

Write-Host "=== NFSエクスポート一覧 ===" -ForegroundColor Cyan
Write-Host ("総エクスポート数: " + $nfsExports.exports.Count)
Write-Host ""

foreach ($export in $nfsExports.exports) {
    Write-Host "ID       : $($export.id)"
    Write-Host "  パス   : $($export.paths -join ', ')"
    Write-Host "  クライアント許可: $($export.clients -join ', ')"
    Write-Host "  読み書き許可ホスト: $($export.read_write_clients -join ', ')"
    Write-Host "  読み取り専用ホスト: $($export.read_only_clients -join ', ')"
    Write-Host ""
}
```

### 実務での活用シーン

- 共有設定の棚卸し・ドキュメント化
- セキュリティ監査（意図しない権限設定の発見）
- 新規共有設定後の確認

---

## 3-5. ユーザー/権限確認

### ユーザー一覧の取得

```powershell
#------------------------------------------------------------
# ローカルユーザー一覧の取得
#------------------------------------------------------------
$users = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/auth/users"

Write-Host "=== ローカルユーザー一覧 ===" -ForegroundColor Cyan
foreach ($user in $users.users) {
    Write-Host "ユーザー名  : $($user.name)"
    Write-Host "  UID       : $($user.uid.id)"
    Write-Host "  有効      : $(-not $user.locked)"
    Write-Host "  ホームDir : $($user.home_directory)"
    Write-Host ""
}
```

### グループ一覧の取得

```powershell
#------------------------------------------------------------
# ローカルグループ一覧の取得
#------------------------------------------------------------
$groups = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/auth/groups"

Write-Host "=== ローカルグループ一覧 ===" -ForegroundColor Cyan
foreach ($group in $groups.groups) {
    Write-Host "グループ名 : $($group.name)"
    Write-Host "  GID      : $($group.gid.id)"
    Write-Host "  メンバー : $($group.members.Count) 名"
    Write-Host ""
}
```

### 管理者ロールの確認

```powershell
#------------------------------------------------------------
# 管理者ロールとメンバーの確認
#------------------------------------------------------------
$roles = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/auth/roles"

Write-Host "=== 管理者ロール一覧 ===" -ForegroundColor Cyan
foreach ($role in $roles.roles) {
    Write-Host "ロール名    : $($role.name)"
    Write-Host "  説明      : $($role.description)"
    Write-Host "  メンバー  :"
    foreach ($member in $role.members) {
        Write-Host "    - $($member.name)"
    }
    Write-Host ""
}
```

### 出力例

```
=== 管理者ロール一覧 ===
ロール名    : SystemAdmin
  説明      : System administrators
  メンバー  :
    - root
    - admin
    - DOMAIN\isilon_admins

ロール名    : AuditAdmin
  説明      : Audit administrators
  メンバー  :
    - DOMAIN\audit_team
```

### 特定ユーザーの権限調査

```powershell
#------------------------------------------------------------
# 特定ユーザーのアクセス権調査
# （SMB共有での権限を横断的に確認する）
#------------------------------------------------------------
$targetUser = "DOMAIN\john.doe"  # 調べたいユーザー名

$allShares = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/smb/shares"

Write-Host "=== $targetUser のSMBアクセス権一覧 ===" -ForegroundColor Cyan
Write-Host ""

foreach ($share in $allShares.shares) {
    foreach ($perm in $share.permissions) {
        # 対象ユーザーがEveryoneまたは直接指定されている共有を抽出
        if ($perm.trustee.name -eq $targetUser -or $perm.trustee.name -eq "Everyone") {
            Write-Host "共有名: $($share.name)"
            Write-Host "  パス    : $($share.path)"
            Write-Host "  権限    : $($perm.permission) ($($perm.trustee.name))"
            Write-Host ""
        }
    }
}
```

### 実務での活用シーン

- 退職者・異動者のアカウント確認
- セキュリティ監査でのアクセス権棚卸し
- 権限過多なアカウントの発見

---

## 3-6. コマンド実行結果の保存

調査結果はCSVやテキストとして保存しておくと、レポートやエスカレーション資料として使えます。

```powershell
#------------------------------------------------------------
# 調査結果をCSVに保存する例
#------------------------------------------------------------
$outputPath = "C:\Reports\isilon_shares_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"

$allShares = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/smb/shares"

$reportData = foreach ($share in $allShares.shares) {
    [PSCustomObject]@{
        共有名     = $share.name
        パス       = $share.path
        説明       = $share.description
        有効       = $share.browsable
        権限設定数 = $share.permissions.Count
    }
}

$reportData | Export-Csv -Path $outputPath -NoTypeInformation -Encoding UTF8

Write-Host "レポートを保存しました: $outputPath" -ForegroundColor Green
```

---

## 章のまとめ

| 操作 | エンドポイント |
|------|--------------|
| クラスタ情報 | `/platform/1/cluster/config` |
| ノード一覧 | `/platform/3/cluster/nodes` |
| ノード詳細 | `/platform/3/cluster/nodes/{id}` |
| ドライブ状態 | `/platform/3/cluster/nodes/{id}/drives` |
| ストレージプール容量 | `/platform/1/storagepool/storagepools` |
| クォータ一覧 | `/platform/1/quota/quotas` |
| SMB共有一覧 | `/platform/4/protocols/smb/shares` |
| NFSエクスポート一覧 | `/platform/4/protocols/nfs/exports` |
| ユーザー一覧 | `/platform/1/auth/users` |
| グループ一覧 | `/platform/1/auth/groups` |
| 管理者ロール | `/platform/1/auth/roles` |

---

**次のステップ：[第4章 実務シナリオ演習](04_practical_scenarios.md)**
