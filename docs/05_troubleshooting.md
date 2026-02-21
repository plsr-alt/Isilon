# 第5章：トラブルシューティング

---

## トラブル対応の基本的な考え方

問題が発生したときは、以下の順番で考えましょう：

```
┌─────────────────────────────────────────────────────┐
│   1. 現象を正確に把握する                            │
│      エラーメッセージ・HTTPステータスコードを確認      │
│                    ↓                               │
│   2. 原因を絞り込む                                  │
│      ネットワーク？認証？権限？コマンド？             │
│                    ↓                               │
│   3. 確認方法を実施する                              │
│      疎通確認、ログ確認、設定確認                    │
│                    ↓                               │
│   4. 解決策を実施する                               │
│      設定修正、再接続、管理者へエスカレーション       │
└─────────────────────────────────────────────────────┘
```

---

## トラブル1：接続できない

### 症状

```
エラー例1：
Invoke-RestMethod: Unable to connect to the remote server

エラー例2：
Test-NetConnection: WARNING: TCP connect to (192.168.1.100 : 8080) failed

エラー例3：
The operation has timed out
```

### 考えられる原因

| 原因 | 可能性 |
|------|--------|
| IPアドレスが間違っている | ★★★ |
| ネットワーク疎通がない | ★★★ |
| ファイアウォールでブロックされている | ★★☆ |
| Isilonサービスが停止している | ★☆☆ |
| ポート番号が間違っている | ★★☆ |

### 確認方法と解決策

#### STEP1: IPアドレスと疎通を確認

```powershell
# まずICMPで到達確認（pingが通るか）
$isilonIP = "192.168.1.100"
$pingResult = Test-Connection -ComputerName $isilonIP -Count 2 -Quiet

if ($pingResult) {
    Write-Host "PING: 到達可能" -ForegroundColor Green
} else {
    Write-Host "PING: 到達不可 → IPアドレスまたはネットワーク経路を確認" -ForegroundColor Red
}
```

#### STEP2: APIポートの疎通確認

```powershell
# ポート8080への接続確認
$portResult = Test-NetConnection -ComputerName $isilonIP -Port 8080

if ($portResult.TcpTestSucceeded) {
    Write-Host "ポート8080: 接続可能" -ForegroundColor Green
} else {
    Write-Host "ポート8080: 接続不可 → ファイアウォールを確認" -ForegroundColor Red
    Write-Host "  確認先1: Windowsファイアウォール"
    Write-Host "  確認先2: ネットワーク機器（スイッチ、ルーター）のACL"
    Write-Host "  確認先3: Isilonの管理ネットワーク設定"
}
```

#### STEP3: Isilon管理ポートを確認

```powershell
# Isilonが使用するポートの一覧
Write-Host "=== Isilon 主要ポート一覧 ===" -ForegroundColor Cyan
$ports = @(
    @{Port=8080; 用途="Platform API (PAPI) - PowerShellで使用"},
    @{Port=443;  用途="HTTPS管理画面"},
    @{Port=80;   用途="HTTP管理画面（8080にリダイレクト）"},
    @{Port=445;  用途="SMB共有"},
    @{Port=2049; 用途="NFS共有"}
)

foreach ($p in $ports) {
    $result = Test-NetConnection -ComputerName $isilonIP -Port $p.Port -WarningAction SilentlyContinue
    $status = if ($result.TcpTestSucceeded) { "○ 接続可" } else { "✕ 接続不可" }
    Write-Host "  ポート $($p.Port): $status - $($p.用途)"
}
```

#### STEP4: 別の接続手段で確認

```powershell
# Webブラウザでも確認できる
Write-Host "以下のURLをブラウザで開いて確認してください："
Write-Host "  https://$($isilonIP):8080/platform/1/cluster/config"
Write-Host ""
Write-Host "JSONが返れば接続OK、エラーページが返ればサービス確認が必要"
```

### 解決策まとめ

```
原因：IPアドレスが間違い
解決：管理者にIsilonの正しい管理IPを確認する

原因：ファイアウォールブロック
解決：ネットワーク担当者にポート8080の許可を依頼する

原因：Isilonサービス停止
解決：Isilonの管理担当者に確認・サービス再起動を依頼する

原因：VPN未接続
解決：社内ネットワークへのVPN接続を確認する
```

---

## トラブル2：認証エラー

### 症状

```
エラー例：
Invoke-RestMethod: The remote server returned an error: (401) Unauthorized.
```

### 考えられる原因

| 原因 | 可能性 |
|------|--------|
| パスワードが間違っている | ★★★ |
| ユーザー名の形式が間違っている | ★★☆ |
| アカウントがロックされている | ★★☆ |
| アカウントが無効になっている | ★☆☆ |
| 認証ヘッダーの生成が間違っている | ★☆☆ |

### 確認方法と解決策

#### STEP1: 認証情報を再確認

```powershell
# 認証情報の再入力
$Credential = Get-Credential -Message "正しいIsilonアカウントを入力してください"

# 入力されたユーザー名を確認（パスワードは表示しない）
Write-Host "入力されたユーザー名: $($Credential.UserName)"

# ユーザー名の形式を確認
# パターン1: ローカルアカウント → admin, root
# パターン2: ADアカウント → DOMAIN\username または username@domain.com
if ($Credential.UserName -notmatch "\\|@") {
    Write-Host "ヒント: ADユーザーの場合は 'DOMAIN\ユーザー名' 形式で入力してください" -ForegroundColor Yellow
}
```

#### STEP2: 認証ヘッダーの検証

```powershell
# Basic認証ヘッダーを手動で確認
$testUser = "admin"
$testPass = "password123"  # ← 実際のパスワードに変更

$authString = "${testUser}:${testPass}"
$base64     = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($authString))

Write-Host "Base64エンコード結果: $base64"

# デコードして確認（デバッグ用）
$decoded = [Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($base64))
Write-Host "デコード確認: $decoded"
```

#### STEP3: アカウントロック確認

```powershell
# アカウントのロック状態をIsilon WebUI（GUI）で確認する手順
Write-Host "=== アカウントロック確認手順 ===" -ForegroundColor Cyan
Write-Host ""
Write-Host "1. ブラウザで https://<Isilon_IP> にアクセス"
Write-Host "2. 管理者権限でログイン"
Write-Host "3. [Access] → [Authentication] → [Users] を開く"
Write-Host "4. 対象ユーザーを検索してロック状態を確認"
Write-Host ""
Write-Host "または、別の管理者アカウントで接続してPowerShellから確認："

# 別の管理者アカウントで接続してユーザー確認（rootなど）
$adminSession = Connect-Isilon -HostName "192.168.1.100" -Credential (Get-Credential -Message "root等の別管理者で入力")
if ($adminSession) {
    $userInfo = Invoke-IsilonAPI -Session $adminSession -Endpoint "/platform/1/auth/users/admin"
    Write-Host "アカウント状態 - ロック中: $($userInfo.users[0].locked)"
}
```

### 解決策まとめ

```
原因：パスワード間違い
解決：正しいパスワードで再試行。わからない場合はパスワードリセットを依頼

原因：ユーザー名形式の間違い
解決：
  - ローカル管理者: admin
  - ADユーザー: CORP\tanaka または tanaka@corp.example.com

原因：アカウントロック
解決：Isilon管理者にアカウントアンロックを依頼

原因：アカウント無効
解決：Isilon管理者にアカウント有効化を依頼
```

---

## トラブル3：コマンドが動かない（APIエラー）

### 症状

```
エラー例1：
Invoke-RestMethod: The remote server returned an error: (404) Not Found.

エラー例2：
Invoke-RestMethod: The remote server returned an error: (400) Bad Request.

エラー例3：
Invoke-RestMethod: The remote server returned an error: (500) Internal Server Error.
```

### HTTPステータスコード早見表

| コード | 意味 | よくある原因 |
|--------|------|------------|
| 200 | 成功 | 正常 |
| 400 | リクエスト不正 | パラメータの形式が間違っている |
| 401 | 認証失敗 | ユーザー名/パスワードが間違い |
| 403 | 権限なし | アカウントに必要な権限がない |
| 404 | 見つからない | エンドポイントのパスが間違い |
| 500 | サーバーエラー | Isilon側の問題 |
| 503 | サービス停止 | Isilonのサービスが停止 |

### 確認方法と解決策

#### 404エラーの対処

```powershell
# APIエンドポイントのバージョンを確認する
$apiVersions = Invoke-RestMethod `
    -Uri "https://192.168.1.100:8080/platform" `
    -Headers $session.Headers `
    -SkipCertificateCheck

Write-Host "利用可能なAPIバージョン:"
foreach ($v in $apiVersions.latest) {
    Write-Host "  - $v"
}

# バージョンの違いによる対処
Write-Host ""
Write-Host "エンドポイントのバージョンを確認してください："
Write-Host "  古い: /platform/1/protocols/smb/shares"
Write-Host "  新しい: /platform/4/protocols/smb/shares"
Write-Host ""
Write-Host "OneFSバージョンと対応するAPIバージョンを合わせてください"
```

#### 400エラーの対処

```powershell
# リクエストパラメータを確認する
# 例：パスにスペースや特殊文字が含まれる場合は URLエンコードが必要

$path = "/ifs/data/my folder"  # スペースを含むパス
$encodedPath = [uri]::EscapeDataString($path)
Write-Host "エンコード前: $path"
Write-Host "エンコード後: $encodedPath"

# 正しい使用例
$quotas = Invoke-IsilonAPI -Session $session `
    -Endpoint "/platform/1/quota/quotas?path=$encodedPath"
```

#### エラーの詳細情報を取得する

```powershell
# エラー詳細をキャプチャする改良版呼び出し
try {
    $result = Invoke-RestMethod `
        -Uri "$($session.BaseURL)/platform/1/quota/quotas" `
        -Method GET `
        -Headers $session.Headers `
        -SkipCertificateCheck
}
catch {
    # エラーの詳細情報を取得
    $statusCode = $_.Exception.Response.StatusCode.value__
    $statusDescription = $_.Exception.Response.StatusDescription

    Write-Host "HTTPステータス: $statusCode - $statusDescription" -ForegroundColor Red

    # レスポンスボディ（エラーメッセージ）を取得
    try {
        $reader = [System.IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
        $responseBody = $reader.ReadToEnd()
        $reader.Close()

        $errorDetail = $responseBody | ConvertFrom-Json
        Write-Host "エラー詳細: $($errorDetail.errors[0].message)" -ForegroundColor Red
    }
    catch {
        Write-Host "エラー詳細の取得に失敗しました" -ForegroundColor Yellow
    }
}
```

---

## トラブル4：権限不足

### 症状

```
エラー例：
Invoke-RestMethod: The remote server returned an error: (403) Forbidden.
```

### 考えられる原因

| 原因 | 説明 |
|------|------|
| 必要な権限ロールがない | Isilon独自の権限設定が不足 |
| アクセスゾーンが違う | 別のアクセスゾーンのリソースを操作しようとしている |
| 読み取り専用ロール | 変更操作を試みているが読み取り専用権限しかない |

### Isilonの主要権限ロール

```
┌─────────────────────────────────────────────────────────┐
│  SystemAdmin   : すべての操作が可能                       │
│  AuditAdmin    : 監査ログのみアクセス可能                 │
│  SecurityAdmin : セキュリティ設定の管理                   │
│  StorageAdmin  : ストレージプールの管理                   │
│  BackupAdmin   : バックアップ操作の実行                   │
│  ISI_PRIV_LOGIN_PAPI: API接続の最低限権限（必須）         │
└─────────────────────────────────────────────────────────┘
```

### 確認方法と解決策

#### STEP1: 自分のアカウントのロールを確認

```powershell
# 現在ログイン中のユーザーのロールを確認
$whoami = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/auth/id"

Write-Host "=== 現在のログインユーザー ===" -ForegroundColor Cyan
Write-Host "ユーザー名: $($whoami.uid.name)"

# ロール一覧を取得して自分が含まれているか確認
$roles = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/auth/roles"
Write-Host ""
Write-Host "所属しているロール:"
foreach ($role in $roles.roles) {
    $isMember = $role.members | Where-Object { $_.name -eq $whoami.uid.name }
    if ($isMember) {
        Write-Host "  - $($role.name)" -ForegroundColor Green
    }
}
```

#### STEP2: 必要な権限の確認と依頼

```powershell
# 操作に必要な権限を把握して管理者に依頼する
Write-Host "=== よく使う操作と必要な権限 ===" -ForegroundColor Cyan
Write-Host ""
Write-Host "操作                    必要な権限"
Write-Host "─────────────────────   ─────────────────────────────"
Write-Host "API接続（ログイン）     ISI_PRIV_LOGIN_PAPI"
Write-Host "クラスタ情報参照        ISI_PRIV_SYS_UPGRADE（読み取り）"
Write-Host "ストレージ情報参照      ISI_PRIV_STORAGE_POOLS（読み取り）"
Write-Host "SMB共有の参照          ISI_PRIV_SMB（読み取り）"
Write-Host "SMB共有の変更          ISI_PRIV_SMB（書き込み）"
Write-Host "ユーザー管理           ISI_PRIV_AUTH（書き込み）"
Write-Host "ログ参照               ISI_PRIV_EVENT（読み取り）"
Write-Host ""
Write-Host "管理者に上記権限の付与を依頼してください"
```

---

## トラブル5：SSL/TLS証明書エラー

### 症状

```
エラー例：
Invoke-RestMethod: The underlying connection was closed:
Could not establish trust relationship for the SSL/TLS secure channel.
```

### 確認方法と解決策

```powershell
# PowerShell 7.x の場合（推奨）
# -SkipCertificateCheck を付けるだけでOK
Invoke-RestMethod -Uri $url -SkipCertificateCheck -Headers $headers

# PowerShell 5.x の場合
# セッション内のみ有効な証明書スキップ設定
if ($PSVersionTable.PSVersion.Major -lt 7) {
    Add-Type @"
using System.Net;
using System.Security.Cryptography.X509Certificates;
public class TrustAllCertsPolicy : ICertificatePolicy {
    public bool CheckValidationResult(
        ServicePoint srvPoint, X509Certificate certificate,
        WebRequest request, int certificateProblem) {
        return true;
    }
}
"@
    [System.Net.ServicePointManager]::CertificatePolicy = New-Object TrustAllCertsPolicy
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
    Write-Host "証明書の検証を無効化しました（PowerShell 5.x）" -ForegroundColor Yellow
}
```

---

## トラブル6：PowerShell実行ポリシーエラー

### 症状

```
エラー例：
このシステムではスクリプトの実行が無効にされているため、ファイルを読み込めません。
```

### 解決策

```powershell
# 現在の実行ポリシーを確認
Get-ExecutionPolicy

# 現在のユーザーのみスクリプト実行を許可（推奨）
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser

# 確認
Get-ExecutionPolicy -List

# 実行ポリシーの意味：
# Restricted    : スクリプト実行不可（デフォルト）
# RemoteSigned  : ローカルスクリプトは実行可、ダウンロードは署名必要
# Unrestricted  : すべて実行可（セキュリティリスクあり）
```

---

## トラブルシューティング チェックリスト

問題が発生したら、このリストを上から順にチェックしてください：

```
□ 1. PowerShellのバージョンを確認した（$PSVersionTable.PSVersion）
□ 2. IsilonのIPアドレスを正確に確認した
□ 3. ポート8080への疎通を確認した（Test-NetConnection）
□ 4. ユーザー名・パスワードが正しいことを確認した
□ 5. ユーザー名の形式を確認した（DOMAIN\username形式か）
□ 6. アカウントがロックされていないか確認した
□ 7. 必要な権限ロールが付与されているか確認した
□ 8. APIエンドポイントのバージョンが正しいか確認した
□ 9. 証明書エラーの場合は -SkipCertificateCheck を付けた
□ 10. エラーメッセージのHTTPステータスコードを確認した
```

---

## エスカレーションの判断基準

自分で解決できない場合は、以下の基準でエスカレーションを判断しましょう：

| 状況 | エスカレーション先 |
|------|-----------------|
| ネットワーク疎通がない | ネットワーク担当者 |
| 権限不足 | Isilon管理者 |
| アカウントロック | Isilon管理者 |
| ノード障害 | Isilon管理者 → Dellサポート |
| ドライブ故障 | Isilon管理者 → Dellサポート（保守契約確認） |
| APIバージョン不一致 | Isilon管理者 / システム担当者 |

---

**次のステップ：[まとめ資料（チートシート）](06_cheatsheet.md)**
