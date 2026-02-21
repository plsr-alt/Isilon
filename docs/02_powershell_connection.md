# 第2章：PowerShell接続

---

## 2-1. IsilonとPowerShellの関係

IsilonはWebベースの**REST API**を提供しています。PowerShellはこのAPIに対してHTTPSリクエストを送ることで、Isilonを操作します。

```
┌──────────────────────────────────────────────────────┐
│                                                      │
│  [あなたのPC]                  [Isilonクラスタ]       │
│                                                      │
│  PowerShell ──HTTPS(8080)──→ Isilon PAPI             │
│                               (Platform API)        │
│                                                      │
│  ※ PAPI = Platform API（Isilon独自のREST API）       │
└──────────────────────────────────────────────────────┘
```

### 接続方式

IsilonをPowerShellから操作する主な方法は2つあります：

| 方式 | 特徴 | 用途 |
|------|------|------|
| **REST API直接呼び出し** | モジュール不要、柔軟 | 詳細な操作全般 |
| **Isilon PowerShell Toolkit** | コマンドが簡潔 | 基本操作 |

本教材では、**REST APIを直接呼び出す方法**を主に説明します。
モジュールなしで動作するため、環境依存が少なく実務でも応用しやすいためです。

---

## 2-2. 必要な環境

### 最低要件

```
OS:           Windows 10 / Windows Server 2016 以降
PowerShell:   5.1 以降（バージョン確認: $PSVersionTable.PSVersion）
ネットワーク:  IsilonのIPアドレス（ポート8080）への疎通
権限:         Isilonの管理者アカウント（またはReadOnly管理者）
```

### PowerShellバージョン確認

```powershell
# PowerShellのバージョン確認
$PSVersionTable.PSVersion

# 出力例：
# Major  Minor  Build  Revision
# -----  -----  -----  --------
# 5      1      19041  4412
```

### ネットワーク疎通確認

```powershell
# Isilonの管理IPへのポート8080疎通テスト
# ※ <ISILON_IP> を実際のIPアドレスに置き換えてください
Test-NetConnection -ComputerName <ISILON_IP> -Port 8080

# 出力例（成功時）：
# ComputerName     : 192.168.1.100
# RemoteAddress    : 192.168.1.100
# RemotePort       : 8080
# InterfaceAlias   : Ethernet
# SourceAddress    : 192.168.1.200
# TcpTestSucceeded : True   ← Trueであれば接続可能
```

---

## 2-3. TLS/SSL証明書の設定

Isilonは**自己署名証明書**を使っていることが多く、PowerShellはデフォルトで自己署名証明書を拒否します。
学習・検証環境では証明書の検証をスキップする設定が必要です。

> ⚠️ **注意：** 本番環境では正規の証明書を使用するか、セキュリティポリシーに従った対応をしてください。

```powershell
# 自己署名証明書を許可する（セッション内のみ有効）
# PowerShell 5.x 用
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

# PowerShell 7.x 用（こちらが推奨）
# -SkipCertificateCheck パラメータを Invoke-RestMethod に付けるだけでOK
```

---

## 2-4. 接続（セッション確立）

### 基本的な接続コマンド

IsilonへのログインはAPIセッションを作成することで行います。

```powershell
#=============================================================
# Isilon接続スクリプト（基本版）
#=============================================================

# 接続先の設定（環境に合わせて変更してください）
$IsilonHost = "192.168.1.100"   # Isilon管理IPアドレス
$IsilonPort = "8080"             # APIポート（通常8080）
$BaseURL    = "https://${IsilonHost}:${IsilonPort}"

# 認証情報の入力（実行時にダイアログが出る）
$Credential = Get-Credential -Message "Isilonの管理者アカウントを入力してください"

# 認証情報をBase64エンコード（Basic認証用）
$AuthString = "$($Credential.UserName):$($Credential.GetNetworkCredential().Password)"
$Base64Auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($AuthString))

# HTTPリクエスト用ヘッダーの作成
$Headers = @{
    "Authorization" = "Basic $Base64Auth"
    "Content-Type"  = "application/json"
}

# 接続テスト（クラスタ情報を1件取得してみる）
try {
    $Response = Invoke-RestMethod `
        -Uri "$BaseURL/platform/1/cluster/config" `
        -Method GET `
        -Headers $Headers `
        -SkipCertificateCheck  # 自己署名証明書を許可（PowerShell 7.x）

    Write-Host "接続成功！クラスタ名: $($Response.name)" -ForegroundColor Green
}
catch {
    Write-Host "接続失敗: $($_.Exception.Message)" -ForegroundColor Red
}
```

### 出力例（成功時）

```
資格情報の要求
  Isilonの管理者アカウントを入力してください
  ユーザー名: admin
  パスワード: ********

接続成功！クラスタ名: myisilon-cluster
```

---

## 2-5. 接続スクリプトの整理（再利用可能な形式）

毎回同じ設定を書くのは大変なので、関数としてまとめておきましょう。

```powershell
#=============================================================
# IsilonConnection.ps1 - 接続ヘルパー関数
#=============================================================

function Connect-Isilon {
    <#
    .SYNOPSIS
        Isilonクラスタへの接続情報を設定します
    .EXAMPLE
        $session = Connect-Isilon -Host "192.168.1.100" -Credential (Get-Credential)
    #>
    param(
        [Parameter(Mandatory=$true)]
        [string]$HostName,

        [Parameter(Mandatory=$false)]
        [int]$Port = 8080,

        [Parameter(Mandatory=$true)]
        [System.Management.Automation.PSCredential]$Credential
    )

    $BaseURL    = "https://${HostName}:${Port}"
    $AuthString = "$($Credential.UserName):$($Credential.GetNetworkCredential().Password)"
    $Base64Auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($AuthString))

    $Session = @{
        BaseURL = $BaseURL
        Headers = @{
            "Authorization" = "Basic $Base64Auth"
            "Content-Type"  = "application/json"
        }
    }

    # 接続テスト
    try {
        $Test = Invoke-RestMethod `
            -Uri "$($Session.BaseURL)/platform/1/cluster/config" `
            -Method GET `
            -Headers $Session.Headers `
            -SkipCertificateCheck

        Write-Host "接続成功: $($Test.name)" -ForegroundColor Green
        return $Session
    }
    catch {
        Write-Host "接続失敗: $($_.Exception.Message)" -ForegroundColor Red
        return $null
    }
}

function Invoke-IsilonAPI {
    <#
    .SYNOPSIS
        Isilon APIを呼び出すラッパー関数
    .EXAMPLE
        $result = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/cluster/config"
    #>
    param(
        [Parameter(Mandatory=$true)]
        [hashtable]$Session,

        [Parameter(Mandatory=$true)]
        [string]$Endpoint,

        [Parameter(Mandatory=$false)]
        [string]$Method = "GET",

        [Parameter(Mandatory=$false)]
        [string]$Body = $null
    )

    $Params = @{
        Uri                  = "$($Session.BaseURL)$Endpoint"
        Method               = $Method
        Headers              = $Session.Headers
        SkipCertificateCheck = $true
    }

    if ($Body) {
        $Params.Body = $Body
    }

    try {
        return Invoke-RestMethod @Params
    }
    catch {
        $StatusCode = $_.Exception.Response.StatusCode.value__
        Write-Host "APIエラー (HTTP $StatusCode): $($_.Exception.Message)" -ForegroundColor Red
        throw $_
    }
}

#=============================================================
# 使用例
#=============================================================

# 接続
$session = Connect-Isilon -HostName "192.168.1.100" -Credential (Get-Credential)

# API呼び出し
if ($session) {
    $clusterInfo = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/cluster/config"
    Write-Output $clusterInfo
}
```

---

## 2-6. Isilon PowerShell Toolkit（補足）

Dell EMCが提供する公式PowerShellモジュール「**Isilon PowerShell Toolkit**」を使う方法もあります。

### インストール方法

```powershell
# PowerShell Galleryからインストール（インターネット接続が必要）
Install-Module -Name Isilon.PowerShell.Toolkit -Scope CurrentUser

# インストール確認
Get-Module -ListAvailable | Where-Object { $_.Name -like "Isilon*" }
```

> **注意：** 公式モジュールはバージョンによってサポートされるOneFSが異なります。
> 環境のOneFSバージョンと互換性があるか確認してください。

### モジュール使用例

```powershell
# モジュールを使った接続（Toolkitがインストールされている場合）
Import-Module Isilon.PowerShell.Toolkit

# 接続
New-isiSession -IPAddress "192.168.1.100" -Credential (Get-Credential)

# クラスタ情報取得
Get-isiClusterConfig
```

---

## 2-7. よくあるエラーと対処法

### エラー1: 証明書エラー

```
エラーメッセージ：
The underlying connection was closed: Could not establish trust relationship
for the SSL/TLS secure channel.
```

**原因：** 自己署名証明書が信頼されていない

**対処法：**
```powershell
# PowerShell 7.x の場合は -SkipCertificateCheck を付ける
Invoke-RestMethod -Uri $url -SkipCertificateCheck

# PowerShell 5.x の場合は証明書ポリシーを変更する（2-3章参照）
```

---

### エラー2: 接続タイムアウト

```
エラーメッセージ：
Unable to connect to the remote server
```

**原因：** ネットワーク疎通がない、またはIPアドレスが間違っている

**対処法：**
```powershell
# ポート疎通確認
Test-NetConnection -ComputerName "192.168.1.100" -Port 8080

# pingで基本疎通確認
Test-Connection -ComputerName "192.168.1.100" -Count 2
```

---

### エラー3: 認証エラー（HTTP 401）

```
エラーメッセージ：
Invoke-RestMethod: The remote server returned an error: (401) Unauthorized.
```

**原因：** ユーザー名またはパスワードが間違っている

**対処法：**
```powershell
# 認証情報を再入力する
$Credential = Get-Credential -Message "正しいIsilon管理者アカウントを入力"

# ユーザー名に「ドメイン\ユーザー名」形式が必要な場合あり
# 例：CORP\isilon_admin
```

---

### エラー4: 権限エラー（HTTP 403）

```
エラーメッセージ：
Invoke-RestMethod: The remote server returned an error: (403) Forbidden.
```

**原因：** ログインユーザーに操作権限がない

**対処法：**
- Isilonの管理画面（WebUI）でユーザーのロールを確認する
- 最低でも`ISI_PRIV_LOGIN_PAPI`（API接続）権限が必要
- 情報参照のみなら`ReadOnly`管理者ロールで十分

---

### エラー5: エンドポイントが見つからない（HTTP 404）

```
エラーメッセージ：
Invoke-RestMethod: The remote server returned an error: (404) Not Found.
```

**原因：** APIのエンドポイントURLが間違っている、またはOneFSバージョンが異なる

**対処法：**
```powershell
# Isilon APIドキュメントの確認
# WebブラウザでIsilonの管理画面にアクセスし、APIドキュメントを確認
# URL例：https://192.168.1.100:8080/platform/1/

# APIのバージョンを確認
$resp = Invoke-RestMethod -Uri "https://192.168.1.100:8080/platform" -SkipCertificateCheck -Headers $Headers
$resp  # サポートされているAPIバージョン一覧が返る
```

---

## 2-8. 章のまとめ

この章で学んだこと：

- IsilonはREST API（PAPI）経由でPowerShellから操作する
- 接続にはBasic認証とHTTPSを使う
- 自己署名証明書のスキップが必要な場合がある
- 接続情報はセッション変数にまとめると再利用しやすい
- エラーはHTTPステータスコードで原因が判断できる

---

**次のステップ：[第3章 基本操作コマンド集](03_basic_commands.md)**
