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
#   ./detect.sh                 # run all checks (human-readable)
#   ./detect.sh --json          # machine-readable JSON output
#   ./detect.sh host1 host2 ... # check specific hosts instead of defaults
#   ./detect.sh --json host1    # combine
#
# Exit code: 0 = no interception detected, 1 = interception/custom root found.

set -u

# ---- config -----------------------------------------------------------------
DEFAULT_HOSTS=(www.google.com github.com www.youtube.com www.cloudflare.com wikipedia.org)
PUBLIC_CA_REGEX='DigiCert|Google Trust|Sectigo|Let.?s Encrypt|GlobalSign|GeoTrust|Amazon|Microsoft|Entrust|ISRG|Cloudflare|USERTrust|Comodo|Baltimore|Actalis|Buypass|SSL\.com|Certum|QuoVadis|Starfield|GoDaddy'
SUSPECT_REGEX='sophos|fortinet|fortigate|palo ?alto|zscaler|forcepoint|bluecoat|blue coat|checkpoint|check point|cisco umbrella|netskope|mcafee|web ?gateway|proxy|firewall|portswigger|burp|mitmproxy|charles|fiddler|interception|ssl ?inspect|deep ?packet'

# ---- args -------------------------------------------------------------------
JSON=0; HOSTS=()
for a in "$@"; do
  case "$a" in
    --json) JSON=1 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) HOSTS+=("$a") ;;
  esac
done
[ ${#HOSTS[@]} -eq 0 ] && HOSTS=("${DEFAULT_HOSTS[@]}")

RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; BLU=$'\033[34m'; BLD=$'\033[1m'; RST=$'\033[0m'
{ [ -t 1 ] && [ "$JSON" -eq 0 ]; } || { RED=; GRN=; YEL=; BLU=; BLD=; RST=; }

FOUND_INTERCEPT=0
# JSON accumulators
J_HOSTS=(); J_SYS=(); J_NSS=()

jstr(){ local s=${1//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\t'/ }; s=${s//$'\n'/ }; printf '%s' "$s"; }

hr(){ printf '%s\n' "------------------------------------------------------------"; }
sec(){ [ "$JSON" -eq 0 ] && { printf '\n%s%s%s\n' "$BLD$BLU" "$1" "$RST"; hr; }; }
say(){ [ "$JSON" -eq 0 ] && printf '%s\n' "$1"; }

# ---- 1. live connection check -----------------------------------------------
check_hosts(){
  sec "1) Canli baglanti kontrolu (sertifika verenine bakiliyor)"
  if ! command -v openssl >/dev/null 2>&1; then
    say "${YEL}openssl bulunamadi, canli kontrol atlandi.${RST}"
    return
  fi
  for h in "${HOSTS[@]}"; do
    local issuer status
    issuer=$(echo | openssl s_client -connect "$h:443" -servername "$h" 2>/dev/null \
             | openssl x509 -noout -issuer 2>/dev/null | sed 's/^issuer=//')
    if [ -z "$issuer" ]; then
      status="unreachable"
      [ "$JSON" -eq 0 ] && printf '  %-22s %s\n' "$h" "${YEL}baglanti yok / zaman asimi${RST}"
    elif echo "$issuer" | grep -qiE "$SUSPECT_REGEX"; then
      status="inspection"; FOUND_INTERCEPT=1
      [ "$JSON" -eq 0 ] && printf '  %-22s %sINSPECTION%s  %s\n' "$h" "$RED" "$RST" "$issuer"
    elif echo "$issuer" | grep -qiE "$PUBLIC_CA_REGEX"; then
      status="ok"
      [ "$JSON" -eq 0 ] && printf '  %-22s %sOK%s          %s\n' "$h" "$GRN" "$RST" "$issuer"
    else
      status="unknown"
      [ "$JSON" -eq 0 ] && printf '  %-22s %s??%s          %s\n' "$h" "$YEL" "$RST" "$issuer"
    fi
    J_HOSTS+=("{\"host\":\"$(jstr "$h")\",\"status\":\"$status\",\"issuer\":\"$(jstr "$issuer")\"}")
  done
  say ""
  say "  OK = gercek genel CA (uctan uca sifreli)"
  say "  INSPECTION = firewall/proxy araya girmis"
  say "  ?? = taninmayan veren, elle incele"
}

# ---- 2. system trust store --------------------------------------------------
check_system_store(){
  sec "2) Sistem guven deposunda ozel/kurumsal kok"
  local os; os=$(uname -s) hit=0
  if [ "$os" = "Darwin" ]; then
    for kc in /Library/Keychains/System.keychain \
              /System/Library/Keychains/SystemRootCertificates.keychain \
              "$HOME/Library/Keychains/login.keychain-db"; do
      [ -e "$kc" ] || continue
      while IFS= read -r line; do
        [ -z "$line" ] && continue
        hit=1; FOUND_INTERCEPT=1
        [ "$JSON" -eq 0 ] && printf '  %s%s%s\n' "$RED" "$line" "$RST"
        J_SYS+=("\"$(jstr "$line")\"")
      done < <(security find-certificate -a -p "$kc" 2>/dev/null \
        | awk '/BEGIN CERT/{p="/tmp/_c.pem";print>p;next}/END CERT/{print>>p;close(p);c="openssl x509 -noout -subject -in /tmp/_c.pem 2>/dev/null";c|getline s;close(c);print s;next}{print>>p}' \
        | grep -iE "$SUSPECT_REGEX")
    done
    rm -f /tmp/_c.pem
  else
    for b in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem; do
      [ -f "$b" ] || continue
      while IFS= read -r line; do
        [ -z "$line" ] && continue
        hit=1; FOUND_INTERCEPT=1
        [ "$JSON" -eq 0 ] && printf '  %s%s%s\n' "$RED" "$line" "$RST"
        J_SYS+=("\"$(jstr "$line")\"")
      done < <(awk '/BEGIN CERT/{p="/tmp/_c.pem";print>p;next}/END CERT/{print>>p;close(p);c="openssl x509 -noout -subject -in /tmp/_c.pem 2>/dev/null";c|getline s;close(c);print s;next}{print>>p}' "$b" 2>/dev/null \
        | grep -iE "$SUSPECT_REGEX")
    done
    for d in /usr/local/share/ca-certificates /etc/pki/ca-trust/source/anchors; do
      [ -d "$d" ] || continue
      while IFS= read -r f; do
        [ -z "$f" ] && continue
        hit=1; FOUND_INTERCEPT=1
        [ "$JSON" -eq 0 ] && printf '  %s%s%s\n' "$RED" "$f" "$RST"
        J_SYS+=("\"$(jstr "$f")\"")
      done < <(grep -rliE "$SUSPECT_REGEX" "$d" 2>/dev/null)
    done
    rm -f /tmp/_c.pem
  fi
  [ "$hit" -eq 0 ] && say "${GRN}(sistem CA deposunda kurumsal/MITM kok yok)${RST}"
}

# ---- 3. Firefox / NSS profiles ----------------------------------------------
check_nss(){
  sec "3) Firefox / NSS profilleri (tarayici kendi deposunu kullanir)"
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
      hit=1; FOUND_INTERCEPT=1
      [ "$JSON" -eq 0 ] && { printf '  %sprofil:%s %s\n' "$BLD" "$RST" "$p"; printf '    %s%s%s\n' "$RED" "$names" "$RST"; }
      local jn=""; while IFS= read -r l; do [ -z "$l" ] && continue; jn+="\"$(jstr "$l")\","; done <<< "$names"
      jn=${jn%,}
      J_NSS+=("{\"profile\":\"$(jstr "$p")\",\"matches\":[$jn]}")
    fi
  done
  [ "$any" -eq 0 ] && { say "${YEL}(Firefox/NSS profili bulunamadi)${RST}"; return; }
  [ "$hit" -eq 0 ] && say "${GRN}(tarayici depolarinda kurumsal/MITM kok yok)${RST}"
  { [ "$JSON" -eq 0 ] && ! command -v certutil >/dev/null 2>&1; } && \
    say "${YEL}not: 'certutil' (libnss3-tools) yok; strings ile yaklasik tarama yapildi.${RST}"
}

# ---- run --------------------------------------------------------------------
[ "$JSON" -eq 0 ] && printf '%s\n' "${BLD}TLS Inspection Detector${RST}  ($(uname -s) $(uname -m))  $(date '+%Y-%m-%d %H:%M')"
check_hosts
check_system_store
check_nss

if [ "$JSON" -eq 1 ]; then
  join(){ local IFS=,; echo "$*"; }
  printf '{'
  printf '"tool":"tls-inspection-detector","os":"%s","arch":"%s","time":"%s",' \
    "$(uname -s)" "$(uname -m)" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  printf '"hosts":[%s],' "$(join "${J_HOSTS[@]:-}")"
  printf '"system_store_matches":[%s],' "$(join "${J_SYS[@]:-}")"
  printf '"browser_store_matches":[%s],' "$(join "${J_NSS[@]:-}")"
  printf '"intercepted":%s}' "$( [ "$FOUND_INTERCEPT" -eq 1 ] && echo true || echo false )"
  printf '\n'
else
  sec "SONUC"
  if [ "$FOUND_INTERCEPT" -eq 1 ]; then
    printf '%sTLS inspection ve/veya ozel kok TESPIT EDILDI.%s\n' "$RED$BLD" "$RST"
    printf 'HTTPS trafiginin icerigi ag tarafindan okunabilir.\n'
  else
    printf '%sInterception belirtisi yok — HTTPS uctan uca sifreli gorunuyor.%s\n' "$GRN$BLD" "$RST"
    printf 'Not: ag politikasi her an degisebilir; ara ara tekrar calistir.\n'
  fi
fi

exit "$FOUND_INTERCEPT"
