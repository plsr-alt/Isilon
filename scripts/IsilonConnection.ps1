#Requires -Version 5.1
<#
.SYNOPSIS
    Isilon（Dell EMC PowerScale）PowerShell接続ヘルパー

.DESCRIPTION
    IsilonのREST API（PAPI）に接続するための関数セットです。
    本教材の各章で使用します。

.NOTES
    作成日  : 2024
    バージョン: 1.0
    対象OS  : Windows 10 / Windows Server 2016以降
    PowerShell: 5.1 以降（7.x推奨）

.EXAMPLE
    # 接続
    . .\IsilonConnection.ps1
    $session = Connect-Isilon -HostName "192.168.1.100" -Credential (Get-Credential)

    # API呼び出し
    $result = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/cluster/config"
#>

#=============================================================
# PowerShell 5.x 向けSSL証明書スキップ設定
#=============================================================
function Set-SkipCertificateValidation {
    <#
    .SYNOPSIS
        PowerShell 5.x で自己署名証明書を許可する設定を行います。
    .NOTES
        PowerShell 7.x では -SkipCertificateCheck パラメータを使うため不要。
    #>
    if ($PSVersionTable.PSVersion.Major -lt 7) {
        if (-not ([System.Management.Automation.PSTypeName]'TrustAllCertsPolicy').Type) {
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
        }
        [System.Net.ServicePointManager]::CertificatePolicy = New-Object TrustAllCertsPolicy
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
        Write-Verbose "SSL証明書の検証を無効化しました（PowerShell 5.x モード）"
    }
}

#=============================================================
# Connect-Isilon: Isilonへの接続
#=============================================================
function Connect-Isilon {
    <#
    .SYNOPSIS
        IsilonクラスタへのAPIセッションを確立します。

    .PARAMETER HostName
        IsilonのIPアドレスまたはホスト名（管理IP）

    .PARAMETER Port
        APIポート番号（デフォルト: 8080）

    .PARAMETER Credential
        Isilonの管理者アカウント（PSCredentialオブジェクト）

    .EXAMPLE
        $session = Connect-Isilon -HostName "192.168.1.100" -Credential (Get-Credential)

    .EXAMPLE
        # ホスト名で接続する場合
        $session = Connect-Isilon -HostName "isilon-mgmt.example.com" -Credential (Get-Credential)

    .OUTPUTS
        Hashtable（BaseURL, Headers を含むセッション情報）
        接続失敗時は $null を返します。
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, HelpMessage = "IsilonのIPアドレスまたはホスト名")]
        [string]$HostName,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 65535)]
        [int]$Port = 8080,

        [Parameter(Mandatory = $true, HelpMessage = "Isilonの管理者認証情報")]
        [System.Management.Automation.PSCredential]$Credential
    )

    # PowerShell 5.x の場合は証明書スキップを設定
    Set-SkipCertificateValidation

    $BaseURL    = "https://${HostName}:${Port}"
    $AuthString = "$($Credential.UserName):$($Credential.GetNetworkCredential().Password)"
    $Base64Auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($AuthString))

    $Session = @{
        BaseURL  = $BaseURL
        HostName = $HostName
        Port     = $Port
        Headers  = @{
            "Authorization" = "Basic $Base64Auth"
            "Content-Type"  = "application/json"
            "Accept"        = "application/json"
        }
    }

    # 接続テスト
    Write-Host "Isilon ($HostName) に接続中..." -ForegroundColor Cyan

    try {
        $invokeParams = @{
            Uri     = "$BaseURL/platform/1/cluster/config"
            Method  = "GET"
            Headers = $Session.Headers
        }

        # PowerShell バージョンによって証明書スキップパラメータを変える
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $invokeParams.SkipCertificateCheck = $true
        }

        $TestResult = Invoke-RestMethod @invokeParams
        $Session.ClusterName = $TestResult.name
        $Session.OneFSVersion = $TestResult.onefs_version.release

        Write-Host "接続成功！" -ForegroundColor Green
        Write-Host "  クラスタ名    : $($Session.ClusterName)"
        Write-Host "  OneFSバージョン: $($Session.OneFSVersion)"
        Write-Host ""

        return $Session
    }
    catch {
        $StatusCode = $null
        if ($_.Exception.Response) {
            $StatusCode = $_.Exception.Response.StatusCode.value__
        }

        Write-Host "接続失敗！" -ForegroundColor Red
        switch ($StatusCode) {
            401 { Write-Host "  原因: 認証エラー（ユーザー名またはパスワードを確認してください）" -ForegroundColor Yellow }
            403 { Write-Host "  原因: 権限エラー（API接続権限が必要です）" -ForegroundColor Yellow }
            404 { Write-Host "  原因: エンドポイントが見つかりません（IPアドレス・ポートを確認してください）" -ForegroundColor Yellow }
            $null { Write-Host "  原因: ネットワーク到達不能（疎通確認: Test-NetConnection $HostName -Port $Port）" -ForegroundColor Yellow }
            default { Write-Host "  原因: HTTPエラー $StatusCode - $($_.Exception.Message)" -ForegroundColor Yellow }
        }
        return $null
    }
}

#=============================================================
# Invoke-IsilonAPI: API呼び出しラッパー
#=============================================================
function Invoke-IsilonAPI {
    <#
    .SYNOPSIS
        Isilon REST APIを呼び出すラッパー関数です。

    .PARAMETER Session
        Connect-Isilon で取得したセッション情報

    .PARAMETER Endpoint
        APIエンドポイントのパス（例: "/platform/1/cluster/config"）

    .PARAMETER Method
        HTTPメソッド（GET/POST/PUT/DELETE）。デフォルト: GET

    .PARAMETER Body
        リクエストボディ（JSON文字列）。POST/PUT時に使用。

    .EXAMPLE
        # 基本的な情報取得
        $result = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/cluster/config"

    .EXAMPLE
        # クエリパラメータの使用
        $result = Invoke-IsilonAPI -Session $session -Endpoint "/platform/1/quota/quotas?type=directory"

    .OUTPUTS
        APIレスポンス（PowerShellオブジェクト）
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Session,

        [Parameter(Mandatory = $true)]
        [string]$Endpoint,

        [Parameter(Mandatory = $false)]
        [ValidateSet("GET", "POST", "PUT", "DELETE")]
        [string]$Method = "GET",

        [Parameter(Mandatory = $false)]
        [string]$Body = $null
    )

    $invokeParams = @{
        Uri     = "$($Session.BaseURL)$Endpoint"
        Method  = $Method
        Headers = $Session.Headers
    }

    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $invokeParams.SkipCertificateCheck = $true
    }

    if ($Body) {
        $invokeParams.Body = $Body
    }

    try {
        Write-Verbose "API呼び出し: $Method $($invokeParams.Uri)"
        return Invoke-RestMethod @invokeParams
    }
    catch {
        $StatusCode = $null
        $ErrorMessage = $_.Exception.Message

        if ($_.Exception.Response) {
            $StatusCode = $_.Exception.Response.StatusCode.value__

            # エラーレスポンスの詳細を取得
            try {
                $reader = [System.IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
                $responseBody = $reader.ReadToEnd()
                $reader.Close()
                $errorDetail = $responseBody | ConvertFrom-Json
                if ($errorDetail.errors) {
                    $ErrorMessage = $errorDetail.errors[0].message
                }
            }
            catch {
                # レスポンスボディの解析に失敗した場合は元のメッセージを使用
            }
        }

        $errorInfo = "APIエラー"
        switch ($StatusCode) {
            401 { $errorInfo = "認証エラー (401): $ErrorMessage" }
            403 { $errorInfo = "権限エラー (403): $ErrorMessage" }
            404 { $errorInfo = "エンドポイント未発見 (404): $Endpoint が存在しません。バージョン番号を確認してください。" }
            400 { $errorInfo = "リクエストエラー (400): $ErrorMessage" }
            500 { $errorInfo = "サーバーエラー (500): Isilon側の問題の可能性があります。" }
            $null { $errorInfo = "接続エラー: $ErrorMessage" }
            default { $errorInfo = "HTTPエラー ($StatusCode): $ErrorMessage" }
        }

        Write-Host "エラー: $errorInfo" -ForegroundColor Red
        throw $_
    }
}

#=============================================================
# Convert-BytesToReadable: バイト数を読みやすい単位に変換
#=============================================================
function Convert-BytesToReadable {
    <#
    .SYNOPSIS
        バイト数を TB/GB/MB の単位で読みやすく変換します。

    .PARAMETER Bytes
        変換するバイト数（long型）

    .EXAMPLE
        Convert-BytesToReadable -Bytes 1073741824
        # 出力: 1.00 GB
    #>
    param(
        [Parameter(Mandatory = $true)]
        [long]$Bytes
    )

    if ($Bytes -ge 1TB)      { return "{0:N2} TB" -f ($Bytes / 1TB) }
    elseif ($Bytes -ge 1GB)  { return "{0:N2} GB" -f ($Bytes / 1GB) }
    elseif ($Bytes -ge 1MB)  { return "{0:N2} MB" -f ($Bytes / 1MB) }
    elseif ($Bytes -ge 1KB)  { return "{0:N2} KB" -f ($Bytes / 1KB) }
    else                     { return "$Bytes bytes" }
}

#=============================================================
# Get-IsilonClusterSummary: クラスタ概要の表示
#=============================================================
function Get-IsilonClusterSummary {
    <#
    .SYNOPSIS
        Isilonクラスタの概要を一画面で表示します。

    .PARAMETER Session
        Connect-Isilon で取得したセッション情報

    .EXAMPLE
        Get-IsilonClusterSummary -Session $session
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Session
    )

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "  Isilonクラスタ概要ダッシュボード" -ForegroundColor Cyan
    Write-Host "  確認日時: $(Get-Date -Format 'yyyy/MM/dd HH:mm:ss')" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan

    # クラスタ情報
    $cluster = Invoke-IsilonAPI -Session $Session -Endpoint "/platform/1/cluster/config"
    Write-Host ""
    Write-Host "【クラスタ情報】"
    Write-Host "  名前         : $($cluster.name)"
    Write-Host "  OneFSバージョン: $($cluster.onefs_version.release)"

    # ノード情報
    $nodes = Invoke-IsilonAPI -Session $Session -Endpoint "/platform/3/cluster/nodes"
    Write-Host ""
    Write-Host "【ノード状態】"
    $healthyCount = 0
    $problemCount = 0
    foreach ($node in $nodes.nodes) {
        $isHealthy = $node.state.status -match "L3N|HEALTHY|OK"
        if ($isHealthy) {
            $healthyCount++
            Write-Host "  ノード$($node.id): " -NoNewline
            Write-Host "正常" -ForegroundColor Green
        } else {
            $problemCount++
            Write-Host "  ノード$($node.id): " -NoNewline
            Write-Host "異常！($($node.state.status))" -ForegroundColor Red
        }
    }

    # 容量情報
    $pools = Invoke-IsilonAPI -Session $Session -Endpoint "/platform/1/storagepool/storagepools"
    Write-Host ""
    Write-Host "【容量状態】"
    foreach ($pool in $pools.storagepools) {
        $pct = [math]::Round(($pool.usage.used / $pool.usage.total) * 100, 1)
        $usedStr  = Convert-BytesToReadable -Bytes $pool.usage.used
        $totalStr = Convert-BytesToReadable -Bytes $pool.usage.total

        $statusColor = if ($pct -ge 90) { "Red" } elseif ($pct -ge 80) { "Yellow" } else { "Green" }
        Write-Host "  $($pool.name): " -NoNewline
        Write-Host "$usedStr / $totalStr ($pct%)" -ForegroundColor $statusColor
    }

    Write-Host ""
    Write-Host "============================================================"
    Write-Host ""
}

#=============================================================
# 読み込み完了メッセージ
#=============================================================
Write-Host "IsilonConnection.ps1 を読み込みました" -ForegroundColor Green
Write-Host "利用可能な関数:" -ForegroundColor Cyan
Write-Host "  Connect-Isilon          - Isilonに接続してセッションを作成"
Write-Host "  Invoke-IsilonAPI        - IsilonのAPIを呼び出す"
Write-Host "  Convert-BytesToReadable - バイト数を読みやすい単位に変換"
Write-Host "  Get-IsilonClusterSummary - クラスタ概要をダッシュボード表示"
Write-Host ""
Write-Host "使用例:"
Write-Host "  `$session = Connect-Isilon -HostName '192.168.1.100' -Credential (Get-Credential)"
Write-Host "  Get-IsilonClusterSummary -Session `$session"
