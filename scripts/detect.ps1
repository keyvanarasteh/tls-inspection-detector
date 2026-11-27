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
#>

[CmdletBinding()]
param(
  [string[]]$Hosts = @('www.google.com','github.com','www.youtube.com','www.cloudflare.com','wikipedia.org')
)

$PublicCa  = 'DigiCert|Google Trust|Sectigo|Let.?s Encrypt|GlobalSign|GeoTrust|Amazon|Microsoft|Entrust|ISRG|Cloudflare|USERTrust|Comodo|Baltimore|Actalis|Buypass|SSL\.com|Certum|QuoVadis|Starfield|GoDaddy'
$Suspect   = 'sophos|fortinet|fortigate|palo ?alto|zscaler|forcepoint|bluecoat|blue coat|checkpoint|check point|cisco umbrella|netskope|mcafee|web ?gateway|proxy|firewall|portswigger|burp|mitmproxy|charles|fiddler|interception|ssl ?inspect|deep ?packet'
$script:Found = $false

function Write-Head($t){ Write-Host "`n$t" -ForegroundColor Cyan; Write-Host ('-'*60) }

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
      '{0,-22} {1}' -f $h,'baglanti yok / zaman asimi' | Write-Host -ForegroundColor Yellow
    } elseif ($issuer -match $Suspect) {
      '{0,-22} INSPECTION  {1}' -f $h,$issuer | Write-Host -ForegroundColor Red
      $script:Found = $true
    } elseif ($issuer -match $PublicCa) {
      '{0,-22} OK          {1}' -f $h,$issuer | Write-Host -ForegroundColor Green
    } else {
      '{0,-22} ??          {1}' -f $h,$issuer | Write-Host -ForegroundColor Yellow
    }
  }
  Write-Host "`n  OK = gercek genel CA (uctan uca sifreli)"
  Write-Host  '  INSPECTION = firewall/proxy araya girmis'
  Write-Host  '  ?? = taninmayan veren, elle incele'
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
        Write-Host ("  {0}" -f $s) -ForegroundColor Bold
        Write-Host ("    {0}" -f $_.Subject) -ForegroundColor Red
        Write-Host ("    thumbprint {0}  expires {1:yyyy-MM-dd}" -f $_.Thumbprint,$_.NotAfter)
        $hit = $true; $script:Found = $true
      }
    }
  }
  if (-not $hit) { Write-Host '(Windows depolarinda kurumsal/MITM kok yok)' -ForegroundColor Green }
}

# ---- 3. Firefox / NSS profiles (Firefox uses its own store) ----------------
function Test-Nss {
  Write-Head '3) Firefox profilleri (Firefox kendi deposunu kullanir)'
  $base = Join-Path $env:APPDATA 'Mozilla\Firefox\Profiles'
  if (-not (Test-Path $base)) { Write-Host '(Firefox profili bulunamadi)' -ForegroundColor Yellow; return }
  $hit = $false
  Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $db = Join-Path $_.FullName 'cert9.db'
    if (Test-Path $db) {
      try {
        $bytes = [System.IO.File]::ReadAllBytes($db)
        $ascii = -join ($bytes | ForEach-Object { if ($_ -ge 32 -and $_ -lt 127) {[char]$_} else {' '} })
        $m = [regex]::Matches($ascii, "(?i)$Suspect") | ForEach-Object { $_.Value } | Sort-Object -Unique
        if ($m) {
          Write-Host ("  profil: {0}" -f $_.FullName)
          Write-Host ("    {0}" -f ($m -join ', ')) -ForegroundColor Red
          $hit = $true; $script:Found = $true
        }
      } catch { }
    }
  }
  if (-not $hit) { Write-Host '(Firefox depolarinda kurumsal/MITM kok yok)' -ForegroundColor Green }
}

Write-Host ("TLS Inspection Detector  (Windows)  {0:yyyy-MM-dd HH:mm}" -f (Get-Date)) -ForegroundColor White
Test-Hosts
Test-Stores
Test-Nss

Write-Head 'SONUC'
if ($script:Found) {
  Write-Host 'TLS inspection ve/veya ozel kok TESPIT EDILDI.' -ForegroundColor Red
  Write-Host 'HTTPS trafiginin icerigi ag tarafindan okunabilir.'
  exit 1
} else {
  Write-Host 'Interception belirtisi yok — HTTPS uctan uca sifreli gorunuyor.' -ForegroundColor Green
  Write-Host 'Not: ag politikasi her an degisebilir; ara ara tekrar calistir.'
  exit 0
}
