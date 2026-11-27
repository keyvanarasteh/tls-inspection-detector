# TLS Inspection Detector

Cross-platform scripts (Linux · macOS · Windows) that tell you whether the
network you are on — a corporate firewall, a proxy, or a captive gateway — is
performing **HTTPS/TLS interception** ("SSL inspection"), and whether any
non-public **root CA** has been installed in your trust stores that would let
it do so silently.

All checks are **read-only**: the scripts open TLS connections to a handful of
well-known hosts and read your local certificate stores. They change nothing.

---

## Why this matters

HTTPS is end-to-end encrypted between your device and the server. A firewall on
the path can normally see only *metadata*:

| The network can see | Even without interception? |
|---|---|
| Which domain you visit (TLS **SNI** + DNS) | ✅ yes — always in the clear |
| Connection time, IP, bytes transferred | ✅ yes |
| Full URL path/query (`/private/page?x=1`) | ❌ no |
| Passwords, form data, page content | ❌ no |
| Files you up/download | ❌ no |

**SSL inspection** changes this. The firewall terminates your TLS connection,
opens one of its own to the real server, and re-signs every certificate with
**its own root CA**. If that root CA is trusted by your device, your browser
shows no warning — and the firewall now sees **everything**: full URLs, form
data, passwords, downloads.

This only works if the inspection root CA is installed in your trust store.
This tool finds out (a) whether interception is happening *right now*, and
(b) whether such a root is installed, ready to be used the moment the network
policy turns inspection on.

---

## How it works

Each script runs three checks:

1. **Live connection check** — connects to several well-known sites and reads
   the **issuer** of the certificate actually presented.
   - Issuer is a real public CA (DigiCert, Google Trust, Let's Encrypt, …) → **OK**, end-to-end encrypted.
   - Issuer is a firewall/proxy vendor (Sophos, Fortinet, Zscaler, Palo Alto, Burp/PortSwigger, mitmproxy, …) → **INSPECTION**, the content is being read.
2. **System trust store** — scans the OS certificate store for any custom /
   corporate / MITM root.
   - Linux: `/etc/ssl/certs`, `/etc/pki`, user anchor dirs
   - macOS: System & login keychains
   - Windows: `LocalMachine\Root`, `LocalMachine\CA`, `CurrentUser\Root`, `CurrentUser\CA`
3. **Browser / NSS store** — Firefox and Chrome keep their *own* trust stores.
   The scripts scan Firefox/NSS profiles (`cert9.db`). A root present only in a
   browser profile means **that browser** can be inspected silently while other
   apps would show a certificate error.

A match on steps 2 or 3 but **not** step 1 means: inspection is not active at
this moment, but the root is installed and inspection could be enabled silently
later.

---

## Quick install (Linux / macOS)

```bash
curl -fsSL https://raw.githubusercontent.com/keyvanarasteh/tls-inspection-detector/main/install.sh | bash
tls-inspect            # run it
tls-inspect --json     # JSON output
```

> Piping to a shell runs code from the internet. Review it first if you like:
> `curl -fsSL https://raw.githubusercontent.com/keyvanarasteh/tls-inspection-detector/main/install.sh | less`

## Usage

### Linux / macOS

```bash
chmod +x scripts/detect.sh
./scripts/detect.sh                      # default host set
./scripts/detect.sh github.com corp.local  # specific hosts
./scripts/detect.sh --json               # machine-readable JSON
```

Optional but recommended for accurate browser scanning:

```bash
# Debian/Ubuntu/Kali
sudo apt install libnss3-tools openssl
# Fedora/RHEL
sudo dnf install nss-tools openssl
# macOS (openssl via Homebrew; security/keychain is built in)
brew install openssl nss
```

### Windows (PowerShell 5+ / 7+)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\detect.ps1
# or specific hosts
.\scripts\detect.ps1 -Hosts github.com,corp.local
# JSON output
.\scripts\detect.ps1 -Json
```

Uses only built-in .NET and `Cert:\` providers — no extra tools needed.

### JSON output

Both scripts accept `--json` (bash) / `-Json` (PowerShell) and print a single
object, handy for logging or piping into `jq`:

```jsonc
{
  "tool": "tls-inspection-detector",
  "os": "Linux", "arch": "x86_64", "time": "2026-11-27T12:07:05Z",
  "hosts": [
    { "host": "github.com", "status": "ok",         "issuer": "... Sectigo ..." },
    { "host": "corp.srv",   "status": "inspection",  "issuer": "... Sophos ..." }
  ],
  "system_store_matches": [],
  "browser_store_matches": [
    { "profile": "/home/you/.mozilla/firefox/xxxx", "matches": ["..."] }
  ],
  "intercepted": true
}
```

`status` is one of `ok` | `inspection` | `unknown` | `unreachable`.

### Exit codes

- `0` — no interception or custom root detected
- `1` — interception active and/or a custom/MITM root found

---

## Reading the output

```
1) Live connection check
  github.com             OK          issuer=... Sectigo ...
  www.google.com         INSPECTION  issuer=... Sophos ...
  corp.local             ??          issuer=... Unknown Corp ...
```

- **OK** — genuine public CA, end-to-end encrypted.
- **INSPECTION** — a firewall/proxy is sitting in the middle and reading content.
- **??** — issuer not recognised as either; inspect it manually (it may be a
  private corporate PKI that is legitimate, or an interception root).

---

## On a phone (Android / iOS)

There is no script, but you can check manually:

**Is interception active right now?** Open any HTTPS site in the browser and
tap the **padlock → certificate**. If "Issued by / Issuer" is your
organisation or a firewall vendor instead of a public CA (DigiCert, Google,
Let's Encrypt…), that connection is being inspected.

**Is an interception root installed?**

- **Android**: Settings → Security & privacy → More security settings →
  **Encryption & credentials → Trusted credentials → USER** tab. Anything your
  org/IT asked you to install appears here. (Since Android 7, apps ignore
  user-added roots unless they opt in, so a user root mainly affects the
  browser.) Also check Settings → search **"VPN"** and **"Private DNS"** — a
  configured VPN/proxy profile can route and inspect traffic.
- **iOS / iPadOS**: Settings → General → **VPN & Device Management** — look for
  a **Configuration Profile** (MDM) from your organisation; it can install a
  trusted root and a proxy. Installed roots: Settings → General → About →
  **Certificate Trust Settings**. A managed device ("This device is supervised
  by …") can be inspected by policy.

**Quick cross-check from a computer on the same Wi-Fi:** run `detect.sh` /
`detect.ps1` while connected to the same network — if it reports inspection
there, the phone on that network is almost certainly subject to the same policy
(the phone just may not warn you, if the root is installed).

> On a personal phone you can remove an unwanted user certificate or profile. On
> a **work-managed** phone (MDM) the profile may be reinstalled and removing it
> can cut access to company resources.

## Verifying a certificate by hand

Any platform, in a browser: click the **padlock → certificate → "Issued by"**.
If the issuer is your organisation / a firewall vendor instead of a public CA,
that connection is being inspected.

Command line:

```bash
# Linux / macOS
echo | openssl s_client -connect example.com:443 -servername example.com 2>/dev/null \
  | openssl x509 -noout -issuer -subject -dates
```

```powershell
# Windows
$h='example.com'; $t=[Net.Sockets.TcpClient]::new($h,443)
$s=[Net.Security.SslStream]::new($t.GetStream(),$false,({$true}))
$s.AuthenticateAsClient($h); $s.RemoteCertificate.Issuer
```

---

## Removing an interception root (optional)

If you find an inspection root you did not knowingly accept and you want to stop
silent interception on your own device:

- **Firefox**: Settings → Privacy & Security → Certificates → View Certificates
  → *Authorities* → select the root → Delete or Distrust.
- **Windows**: `certmgr.msc` → Trusted Root Certification Authorities →
  Certificates → remove the entry.
- **macOS**: Keychain Access → System → select the cert → set trust to *Never*
  or delete it.
- **Linux**: remove the `.crt` from `/usr/local/share/ca-certificates/` (or the
  distro's anchor dir) and run `sudo update-ca-certificates`.

> ⚠️ On a **managed / work-owned device** the root may be reinstalled by policy,
> and removing it can break access to internal sites or violate your acceptable-use
> policy. On your **own** device it simply means inspection attempts will produce a
> visible certificate error instead of happening silently.

---

## Scope & limitations

- Heuristic: detection relies on issuer/subject name matching. A private PKI with
  a neutral name can read as `??`; confirm manually.
- A root present in one browser profile does not mean every app is affected.
- Detects **TLS interception**, not metadata collection — the network can always
  see which domains you connect to regardless of this tool.
- This is a **defensive / awareness** tool for checking networks and devices you
  are authorised to use.

## Guides

- [pfSense'i Windows'ta VirtualBox'a kurma (TR)](docs/pfsense-virtualbox-windows.md)
  — kendi lab ağında bir güvenlik duvarı/router kurup, bu repodaki tespit
  betikleriyle arkasındaki HTTPS trafiğini gözlemleme.

## License

MIT — see [LICENSE](LICENSE).
