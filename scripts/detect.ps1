<#
  tls-inspection-detector — Windows (PowerShell 5+ / PowerShell 7+)

  Detects whether a network (corporate firewall, proxy, captive gateway)
  is performing HTTPS/TLS interception ("SSL inspection") on your traffic,
  and whether any non-public root CA is installed in your Windows trust stores.

  Read-only. Opens TLS connections to a few well-known hosts and reads your
  certificate stores. It changes nothing.

  Usage:
    powershell -ExecutionPolicy Bypass -File .\detect.ps1
    .\detect.ps1 -Hosts github.com,example.com
    .\detect.ps1 -Json                 # machine-readable JSON output
#>

[CmdletBinding()]
param(
  [string[]]$Hosts = @('www.google.com','github.com','www.youtube.com','www.cloudflare.com','wikipedia.org'),
  [switch]$Json
)

$PublicCa  = 'DigiCert|Google Trust|Sectigo|Let.?s Encrypt|GlobalSign|GeoTrust|Amazon|Microsoft|Entrust|ISRG|Cloudflare|USERTrust|Comodo|Baltimore|Actalis|Buypass|SSL\.com|Certum|QuoVadis|Starfield|GoDaddy'
$Suspect   = 'sophos|fortinet|fortigate|palo ?alto|zscaler|forcepoint|bluecoat|blue coat|checkpoint|check point|cisco umbrella|netskope|mcafee|web ?gateway|proxy|firewall|portswigger|burp|mitmproxy|charles|fiddler|interception|ssl ?inspect|deep ?packet'
$script:Found = $false
$script:JHosts = @(); $script:JSys = @(); $script:JNss = @()

function Write-Head($t){ if (-not $Json){ Write-Host "`n$t" -ForegroundColor Cyan; Write-Host ('-'*60) } }
function Say($t,$c){ if (-not $Json){ if($c){Write-Host $t -ForegroundColor $c}else{Write-Host $t} } }

# ---- 1. live connection check ----------------------------------------------
function Test-Hosts {
  Write-Head '1) Canli baglanti kontrolu (sertifika verenine bakiliyor)'
  foreach ($h in $Hosts) {
    $issuer = $null
    try {
      $tcp = New-Object System.Net.Sockets.TcpClient
      $tcp.Connect($h, 443)
      # Accept any cert so we can read the one actually presented (incl. a MITM cert)
      $ssl = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false, ({ $true } -as [System.Net.Security.RemoteCertificateValidationCallback]))
      $ssl.AuthenticateAsClient($h)
      $issuer = $ssl.RemoteCertificate.Issuer
      $ssl.Dispose(); $tcp.Close()
    } catch { }
    if (-not $issuer) {
      $status = 'unreachable'
      Say ('{0,-22} {1}' -f $h,'baglanti yok / zaman asimi') Yellow
    } elseif ($issuer -match $Suspect) {
      $status = 'inspection'; $script:Found = $true
      Say ('{0,-22} INSPECTION  {1}' -f $h,$issuer) Red
    } elseif ($issuer -match $PublicCa) {
      $status = 'ok'
      Say ('{0,-22} OK          {1}' -f $h,$issuer) Green
    } else {
      $status = 'unknown'
      Say ('{0,-22} ??          {1}' -f $h,$issuer) Yellow
    }
    $script:JHosts += [pscustomobject]@{ host=$h; status=$status; issuer=[string]$issuer }
  }
  Say "`n  OK = gercek genel CA (uctan uca sifreli)"
  Say  '  INSPECTION = firewall/proxy araya girmis'
  Say  '  ?? = taninmayan veren, elle incele'
}

# ---- 2. Windows trust stores -----------------------------------------------
function Test-Stores {
  Write-Head '2) Windows guven depolari (Root + CA, makine & kullanici)'
  $stores = 'Cert:\LocalMachine\Root','Cert:\LocalMachine\CA','Cert:\CurrentUser\Root','Cert:\CurrentUser\CA'
  $hit = $false
  foreach ($s in $stores) {
    Get-ChildItem $s -ErrorAction SilentlyContinue | ForEach-Object {
      $txt = "$($_.Subject) $($_.Issuer) $($_.FriendlyName)"
      if ($txt -match $Suspect) {
        Say ("  {0}" -f $s)
        Say ("    {0}" -f $_.Subject) Red
        Say ("    thumbprint {0}  expires {1:yyyy-MM-dd}" -f $_.Thumbprint,$_.NotAfter)
        $script:JSys += [pscustomobject]@{ store=$s; subject=$_.Subject; thumbprint=$_.Thumbprint; expires=('{0:yyyy-MM-dd}' -f $_.NotAfter) }
        $hit = $true; $script:Found = $true
      }
    }
  }
  if (-not $hit) { Say '(Windows depolarinda kurumsal/MITM kok yok)' Green }
}

# ---- 3. Firefox / NSS profiles (Firefox uses its own store) ----------------
function Test-Nss {
  Write-Head '3) Firefox profilleri (Firefox kendi deposunu kullanir)'
  $base = Join-Path $env:APPDATA 'Mozilla\Firefox\Profiles'
  if (-not (Test-Path $base)) { Say '(Firefox profili bulunamadi)' Yellow; return }
  $hit = $false
  Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $db = Join-Path $_.FullName 'cert9.db'
    if (Test-Path $db) {
      try {
        $bytes = [System.IO.File]::ReadAllBytes($db)
        $ascii = -join ($bytes | ForEach-Object { if ($_ -ge 32 -and $_ -lt 127) {[char]$_} else {' '} })
        $m = [regex]::Matches($ascii, "(?i)$Suspect") | ForEach-Object { $_.Value } | Sort-Object -Unique
        if ($m) {
          Say ("  profil: {0}" -f $_.FullName)
          Say ("    {0}" -f ($m -join ', ')) Red
          $script:JNss += [pscustomobject]@{ profile=$_.FullName; matches=@($m) }
          $hit = $true; $script:Found = $true
        }
      } catch { }
    }
  }
  if (-not $hit) { Say '(Firefox depolarinda kurumsal/MITM kok yok)' Green }
}

if (-not $Json) { Write-Host ("TLS Inspection Detector  (Windows)  {0:yyyy-MM-dd HH:mm}" -f (Get-Date)) -ForegroundColor White }
Test-Hosts
Test-Stores
Test-Nss

if ($Json) {
  [pscustomobject]@{
    tool                  = 'tls-inspection-detector'
    os                    = 'Windows'
    arch                  = $env:PROCESSOR_ARCHITECTURE
    time                  = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    hosts                 = $script:JHosts
    system_store_matches  = $script:JSys
    browser_store_matches = $script:JNss
    intercepted           = [bool]$script:Found
  } | ConvertTo-Json -Depth 6
} else {
  Write-Head 'SONUC'
  if ($script:Found) {
    Write-Host 'TLS inspection ve/veya ozel kok TESPIT EDILDI.' -ForegroundColor Red
    Write-Host 'HTTPS trafiginin icerigi ag tarafindan okunabilir.'
  } else {
    Write-Host 'Interception belirtisi yok — HTTPS uctan uca sifreli gorunuyor.' -ForegroundColor Green
    Write-Host 'Not: ag politikasi her an degisebilir; ara ara tekrar calistir.'
  }
}
if ($script:Found) { exit 1 } else { exit 0 }
