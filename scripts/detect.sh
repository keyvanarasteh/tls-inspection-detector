#!/usr/bin/env bash
# tls-inspection-detector — Linux & macOS
#
# Detects whether a network (corporate firewall, proxy, captive gateway)
# is performing HTTPS/TLS interception ("SSL inspection") on your traffic,
# and whether any non-public root CA is installed in your trust stores.
#
# Read-only. Makes outbound TLS connections to a few well-known hosts and
# reads your local certificate stores. It changes nothing.
#
# Usage:
#   ./detect.sh                 # run all checks
#   ./detect.sh host1 host2 ... # check specific hosts instead of defaults
#
# Exit code: 0 = no interception detected, 1 = interception/custom root found.

set -u

# ---- config -----------------------------------------------------------------
DEFAULT_HOSTS=(www.google.com github.com www.youtube.com www.cloudflare.com wikipedia.org)
# Issuer-name fragments that indicate a legit *public* CA (not interception).
PUBLIC_CA_REGEX='DigiCert|Google Trust|Sectigo|Let.?s Encrypt|GlobalSign|GeoTrust|Amazon|Microsoft|Entrust|ISRG|Cloudflare|USERTrust|Comodo|Baltimore|Actalis|Buypass|SSL\.com|Certum|QuoVadis|Starfield|GoDaddy'
# Fragments that strongly suggest an interception / corporate / MITM root.
SUSPECT_REGEX='sophos|fortinet|fortigate|palo ?alto|zscaler|forcepoint|bluecoat|blue coat|checkpoint|check point|cisco umbrella|netskope|mcafee|web ?gateway|proxy|firewall|portswigger|burp|mitmproxy|charles|fiddler|interception|ssl ?inspect|deep ?packet'

RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; BLU=$'\033[34m'; BLD=$'\033[1m'; RST=$'\033[0m'
[ -t 1 ] || { RED=; GRN=; YEL=; BLU=; BLD=; RST=; }

FOUND_INTERCEPT=0

hr(){ printf '%s\n' "------------------------------------------------------------"; }
head(){ printf '\n%s%s%s\n' "$BLD$BLU" "$1" "$RST"; hr; }

# ---- 1. live connection check -----------------------------------------------
check_hosts(){
  head "1) Canli baglanti kontrolu (sertifika verenine bakiliyor)"
  if ! command -v openssl >/dev/null 2>&1; then
    printf '%s\n' "${YEL}openssl bulunamadi, canli kontrol atlandi.${RST}"
    return
  fi
  local hosts=("$@"); [ ${#hosts[@]} -eq 0 ] && hosts=("${DEFAULT_HOSTS[@]}")
  for h in "${hosts[@]}"; do
    local issuer
    issuer=$(echo | openssl s_client -connect "$h:443" -servername "$h" 2>/dev/null \
             | openssl x509 -noout -issuer 2>/dev/null | sed 's/^issuer=//')
    if [ -z "$issuer" ]; then
      printf '  %-22s %s\n' "$h" "${YEL}baglanti yok / zaman asimi${RST}"
      continue
    fi
    if echo "$issuer" | grep -qiE "$SUSPECT_REGEX"; then
      printf '  %-22s %sINSPECTION%s  %s\n' "$h" "$RED" "$RST" "$issuer"
      FOUND_INTERCEPT=1
    elif echo "$issuer" | grep -qiE "$PUBLIC_CA_REGEX"; then
      printf '  %-22s %sOK%s          %s\n' "$h" "$GRN" "$RST" "$issuer"
    else
      printf '  %-22s %s??%s          %s\n' "$h" "$YEL" "$RST" "$issuer"
    fi
  done
  printf '\n  OK = gercek genel CA (uctan uca sifreli)\n'
  printf '  INSPECTION = firewall/proxy araya girmis\n'
  printf '  ?? = taninmayan veren, elle incele\n'
}

# ---- 2. system trust store --------------------------------------------------
check_system_store(){
  head "2) Sistem guven deposunda ozel/kurumsal kok"
  local os; os=$(uname -s)
  if [ "$os" = "Darwin" ]; then
    # macOS keychains
    for kc in \
      /Library/Keychains/System.keychain \
      /System/Library/Keychains/SystemRootCertificates.keychain \
      "$HOME/Library/Keychains/login.keychain-db"; do
      [ -e "$kc" ] || continue
      security find-certificate -a -p "$kc" 2>/dev/null \
      | awk '/BEGIN CERT/{p="/tmp/_c.pem";print>p;next}/END CERT/{print>>p;close(p);c="openssl x509 -noout -subject -in /tmp/_c.pem 2>/dev/null";c|getline s;close(c);print s;next}{print>>p}' \
      | grep -iE "$SUSPECT_REGEX" && FOUND_INTERCEPT=1
    done
    rm -f /tmp/_c.pem
    printf '%s\n' "${GRN}(yukarida satir yoksa sistem keychain temiz)${RST}"
  else
    # Linux bundles
    local bundles=(/etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem)
    local hit=0
    for b in "${bundles[@]}"; do
      [ -f "$b" ] || continue
      awk '/BEGIN CERT/{p="/tmp/_c.pem";print>p;next}/END CERT/{print>>p;close(p);c="openssl x509 -noout -subject -in /tmp/_c.pem 2>/dev/null";c|getline s;close(c);print s;next}{print>>p}' "$b" 2>/dev/null \
      | grep -iE "$SUSPECT_REGEX" && { hit=1; FOUND_INTERCEPT=1; }
    done
    # user-added certs
    for d in /usr/local/share/ca-certificates /etc/pki/ca-trust/source/anchors; do
      [ -d "$d" ] && grep -rliE "$SUSPECT_REGEX" "$d" 2>/dev/null && { hit=1; FOUND_INTERCEPT=1; }
    done
    rm -f /tmp/_c.pem
    [ "$hit" -eq 0 ] && printf '%s\n' "${GRN}(sistem CA deposunda kurumsal/MITM kok yok)${RST}"
  fi
}

# ---- 3. Firefox / NSS profiles ----------------------------------------------
check_nss(){
  head "3) Firefox / NSS profilleri (tarayici kendi deposunu kullanir)"
  local dirs=()
  case "$(uname -s)" in
    Darwin) dirs+=("$HOME/Library/Application Support/Firefox/Profiles"/*) ;;
    *)      dirs+=("$HOME/.mozilla/firefox"/* "$HOME/snap/firefox/common/.mozilla/firefox"/* "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox"/*) ;;
  esac
  dirs+=("$HOME/.pki/nssdb")
  local any=0 hit=0
  for p in "${dirs[@]}"; do
    [ -f "$p/cert9.db" ] || continue
    any=1
    local names
    if command -v certutil >/dev/null 2>&1; then
      names=$(certutil -L -d "sql:$p" 2>/dev/null | grep -iE "$SUSPECT_REGEX")
    else
      names=$(strings "$p/cert9.db" 2>/dev/null | grep -iE "$SUSPECT_REGEX" | sort -u)
    fi
    if [ -n "$names" ]; then
      printf '  %sprofil:%s %s\n' "$BLD" "$RST" "$p"
      printf '    %s%s%s\n' "$RED" "$names" "$RST"
      hit=1; FOUND_INTERCEPT=1
    fi
  done
  [ "$any" -eq 0 ] && { printf '%s\n' "${YEL}(Firefox/NSS profili bulunamadi)${RST}"; return; }
  [ "$hit" -eq 0 ] && printf '%s\n' "${GRN}(tarayici depolarinda kurumsal/MITM kok yok)${RST}"
  command -v certutil >/dev/null 2>&1 || printf '%s\n' "${YEL}not: 'certutil' (libnss3-tools) yok; strings ile yaklasik tarama yapildi.${RST}"
}

# ---- run --------------------------------------------------------------------
printf '%s\n' "${BLD}TLS Inspection Detector${RST}  ($(uname -s) $(uname -m))  $(date '+%Y-%m-%d %H:%M')"
check_hosts "$@"
check_system_store
check_nss

head "SONUC"
if [ "$FOUND_INTERCEPT" -eq 1 ]; then
  printf '%sTLS inspection ve/veya ozel kok TESPIT EDILDI.%s\n' "$RED$BLD" "$RST"
  printf 'HTTPS trafiginin icerigi ag tarafindan okunabilir.\n'
  exit 1
else
  printf '%sInterception belirtisi yok — HTTPS uctan uca sifreli gorunuyor.%s\n' "$GRN$BLD" "$RST"
  printf 'Not: ag politikasi her an degisebilir; ara ara tekrar calistir.\n'
  exit 0
fi
