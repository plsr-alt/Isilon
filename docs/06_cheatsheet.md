# まとめ資料：チートシート

---

## よく使うコマンド TOP 10

現場で最もよく使う10のコマンド/操作をまとめました。
これだけ覚えれば日常業務の8割は対応できます。

---

### TOP 1: 接続（毎回最初に実行）

```powershell
# 接続関数を読み込んで接続
. "C:\Scripts\IsilonConnection.ps1"
$session = Connect-Isilon -HostName "192.168.1.100" -Credential (Get-Credential)
```

**活用シーン：** 作業開始時、毎回必ず実行

---

### TOP 2: クラスタ基本情報確認

```powershell
$info = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/cluster/config"
Write-Host "クラスタ名: $($info.name) / バージョン: $($info.onefs_version.release)"
```

**活用シーン：** 環境確認、接続先の確認

---

### TOP 3: 容量確認（使用率確認）

```powershell
$pools = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/storagepool/storagepools"
$pools.storagepools | ForEach-Object {
    $pct = [math]::Round(($_.usage.used / $_.usage.total) * 100, 1)
    Write-Host "$($_.name): $pct% 使用中"
}
```

**活用シーン：** 日次の容量監視、容量アラート対応

---

### TOP 4: ノード状態確認

```powershell
$nodes = Invoke-IsilonAPI -Session $session -Endpoint "/platform/3/cluster/nodes"
$nodes.nodes | ForEach-Object {
    Write-Host "ノード$($_.id): $($_.state.status)"
}
```

**活用シーン：** 日次の死活監視、障害発生時

---

### TOP 5: SMB共有一覧取得

```powershell
$shares = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/smb/shares"
$shares.shares | Select-Object name, path | Format-Table -AutoSize
```

**活用シーン：** 共有の棚卸し、設定確認

---

### TOP 6: 特定共有の権限確認

```powershell
$shareName = "target_share"
$share = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/smb/shares/$shareName"
$share.shares[0].permissions | ForEach-Object {
    Write-Host "$($_.trustee.name): $($_.permission)"
}
```

**活用シーン：** アクセス権の問い合わせ対応

---

### TOP 7: NFSエクスポート一覧取得

```powershell
$exports = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/nfs/exports"
$exports.exports | ForEach-Object {
    Write-Host "ID:$($_.id) パス:$($_.paths -join ',')"
}
```

**活用シーン：** Linuxからのマウント設定確認

---

### TOP 8: クォータ（容量制限）確認

```powershell
$quotas = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/quota/quotas?type=directory"
$quotas.quotas | ForEach-Object {
    $usedGB = [math]::Round($_.usage.logical / 1GB, 2)
    Write-Host "$($_.path): $usedGB GB"
}
```

**活用シーン：** ディレクトリ別使用量の把握

---

### TOP 9: イベント（アラート）確認

```powershell
$events = Invoke-IsilonAPI -Session $session -Endpoint "/platform/3/event/events?resolved=false&severity=critical"
Write-Host "未解決の重大アラート: $($events.events.Count) 件"
$events.events | Select-Object -First 5 | ForEach-Object {
    Write-Host "  $($_.message)"
}
```

**活用シーン：** 障害発生時の原因調査

---

### TOP 10: 結果のCSV出力

```powershell
# 例：共有一覧をCSVに出力
$shares = Invoke-IsilonAPI -Session $session -Endpoint "/platform/4/protocols/smb/shares"
$shares.shares | Select-Object name, path, description |
    Export-Csv -Path "C:\Reports\shares_$(Get-Date -Format 'yyyyMMdd').csv" -NoTypeInformation -Encoding UTF8BOM
Write-Host "出力完了"
```

**活用シーン：** レポート作成、棚卸し資料作成

---

## フルコマンドリファレンス

### 接続・セッション管理

| コマンド | 説明 |
|---------|------|
| `Connect-Isilon -HostName <IP> -Credential (Get-Credential)` | Isilonに接続してセッションを作成 |
| `Invoke-IsilonAPI -Session $session -Endpoint "<path>"` | API呼び出しのラッパー関数 |
| `Test-NetConnection -ComputerName <IP> -Port 8080` | ネットワーク疎通確認 |

---

### クラスタ情報

| エンドポイント | 説明 |
|--------------|------|
| `GET /platform/1/cluster/config` | クラスタ基本情報 |
| `GET /platform/1/cluster/identity` | クラスタ識別情報 |
| `GET /platform/1/cluster/time` | クラスタの時刻情報 |
| `GET /platform/1/statistics/current` | リアルタイム統計 |

---

### ノード情報

| エンドポイント | 説明 |
|--------------|------|
| `GET /platform/3/cluster/nodes` | 全ノード一覧 |
| `GET /platform/3/cluster/nodes/{id}` | 特定ノードの詳細 |
| `GET /platform/3/cluster/nodes/{id}/drives` | ノードのドライブ状態 |
| `GET /platform/3/cluster/nodes/{id}/hardware` | ノードのハードウェア情報 |

---

### ストレージ・容量

| エンドポイント | 説明 |
|--------------|------|
| `GET /platform/1/storagepool/storagepools` | ストレージプール一覧・容量 |
| `GET /platform/1/storagepool/tiers` | ストレージティア一覧 |
| `GET /platform/1/quota/quotas` | クォータ一覧 |
| `GET /platform/1/quota/quotas?type=directory` | ディレクトリクォータのみ |
| `GET /platform/1/quota/quotas?path=<path>` | 特定パスのクォータ |

---

### プロトコル設定（共有）

| エンドポイント | 説明 |
|--------------|------|
| `GET /platform/4/protocols/smb/shares` | SMB共有一覧 |
| `GET /platform/4/protocols/smb/shares/{name}` | 特定SMB共有の詳細 |
| `GET /platform/4/protocols/nfs/exports` | NFSエクスポート一覧 |
| `GET /platform/4/protocols/nfs/exports/{id}` | 特定NFSエクスポートの詳細 |

---

### ユーザー・権限管理

| エンドポイント | 説明 |
|--------------|------|
| `GET /platform/1/auth/users` | ユーザー一覧 |
| `GET /platform/1/auth/users/{name}` | 特定ユーザーの詳細 |
| `GET /platform/1/auth/groups` | グループ一覧 |
| `GET /platform/1/auth/groups/{name}` | 特定グループの詳細 |
| `GET /platform/1/auth/roles` | 管理者ロール一覧 |
| `GET /platform/1/auth/id` | 現在のログインユーザー情報 |

---

### イベント・監視

| エンドポイント | 説明 |
|--------------|------|
| `GET /platform/3/event/events` | イベント一覧 |
| `GET /platform/3/event/events?resolved=false` | 未解決イベント |
| `GET /platform/3/event/events?severity=critical` | クリティカルイベント |
| `GET /platform/3/event/alertconditions` | アラート設定一覧 |

---

## 現場で覚えておくべきポイント

### 1. セキュリティ面

```
✓ パスワードはスクリプトに直書きしない
  → Get-Credential を使って対話入力する

✓ 読み取り専用で十分な場合は ReadOnly権限のアカウントを使う
  → 誤操作リスクを最小化

✓ 本番環境での設定変更は必ず事前に承認を得る
  → 変更管理プロセスを守ること

✓ -SkipCertificateCheck は本番では代替手段を検討する
  → セキュリティ部門と相談
```

### 2. 操作面

```
✓ エンドポイントのAPIバージョン（/platform/1/ など）はOneFSバージョンによって異なる
  → 動かない場合はバージョンを変えて試す（1→3→4→5）

✓ パスに日本語・スペースが入る場合は URLエンコードが必要
  → [uri]::EscapeDataString($path)

✓ 大量のデータを取得する場合はページングが必要
  → ?limit=1000&resume=<token> パラメータを使う

✓ コマンド実行結果は必ずCSV等で保存する習慣をつける
  → 後からの確認・証跡として使える
```

### 3. トラブル時

```
✓ まず HTTPステータスコードを確認する
  → 401=認証エラー, 403=権限エラー, 404=パス間違い

✓ エラーレスポンスのボディにヒントがある
  → ConvertFrom-Json してエラー内容を確認

✓ わからなければエスカレーション
  → ノード障害・ドライブ障害はDellサポートへ

✓ 本番環境での操作は2人体制で確認しながら行う
  → 設定変更は特に慎重に
```

### 4. 覚えておくべき重要な概念

```
クラスタ名   : Isilonの環境名（管理者に確認）
管理IP       : APIアクセス用のIPアドレス（ポート8080）
APIポート    : 8080（HTTPSのみ）
ルートパス   : /ifs（すべてのデータがここ以下に格納）
保護レベル   : +1n, +2n など（障害耐性のレベル）
アクセスゾーン: System（デフォルト）/ カスタムゾーン
```

---

## クイックリファレンスカード（印刷用）

```
╔══════════════════════════════════════════════════════════════╗
║         Isilon PowerShell 操作 クイックリファレンス           ║
╠══════════════════════════════════════════════════════════════╣
║ 【接続】                                                      ║
║   . "C:\Scripts\IsilonConnection.ps1"                       ║
║   $s = Connect-Isilon -HostName <IP> -Credential (Get-Cred) ║
╠══════════════════════════════════════════════════════════════╣
║ 【クラスタ確認】                                              ║
║   Invoke-IsilonAPI -Session $s -Endpoint "/platform/1/cluster/config"
║                                                             ║
║ 【ノード確認】                                                ║
║   Invoke-IsilonAPI -Session $s -Endpoint "/platform/3/cluster/nodes"
║                                                             ║
║ 【容量確認】                                                  ║
║   Invoke-IsilonAPI -Session $s -Endpoint "/platform/1/storagepool/storagepools"
║                                                             ║
║ 【SMB共有確認】                                               ║
║   Invoke-IsilonAPI -Session $s -Endpoint "/platform/4/protocols/smb/shares"
║                                                             ║
║ 【NFS確認】                                                   ║
║   Invoke-IsilonAPI -Session $s -Endpoint "/platform/4/protocols/nfs/exports"
║                                                             ║
║ 【イベント確認】                                              ║
║   Invoke-IsilonAPI -Session $s -Endpoint "/platform/3/event/events?resolved=false"
╠══════════════════════════════════════════════════════════════╣
║ 【エラー早見表】                                              ║
║   401 = 認証エラー（ユーザー名/パスワード確認）              ║
║   403 = 権限エラー（ロール確認）                              ║
║   404 = パスエラー（エンドポイント確認）                      ║
║   接続不可 → Test-NetConnection <IP> -Port 8080              ║
╚══════════════════════════════════════════════════════════════╝
```

---

**次のステップ：[90分研修構成案](07_training_plan.md)**
