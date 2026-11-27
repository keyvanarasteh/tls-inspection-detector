#!/usr/bin/env bash
# tls-inspection-detector — one-line installer (Linux & macOS)
#
#   curl -fsSL https://raw.githubusercontent.com/keyvanarasteh/tls-inspection-detector/main/install.sh | bash
#
# Downloads detect.sh into ~/.local/bin (override with PREFIX=/usr/local/bin)
# and makes it runnable as `tls-inspect`. Review before piping to a shell:
#   curl -fsSL .../install.sh | less
set -euo pipefail

RAW="https://raw.githubusercontent.com/keyvanarasteh/tls-inspection-detector/main/scripts/detect.sh"
PREFIX="${PREFIX:-$HOME/.local/bin}"
DEST="$PREFIX/tls-inspect"

mkdir -p "$PREFIX"
echo "Indiriliyor: $RAW"
if command -v curl >/dev/null 2>&1; then
  curl -fsSL "$RAW" -o "$DEST"
elif command -v wget >/dev/null 2>&1; then
  wget -qO "$DEST" "$RAW"
else
  echo "curl veya wget gerekli." >&2; exit 1
fi
chmod +x "$DEST"
echo "Kuruldu: $DEST"

case ":$PATH:" in
  *":$PREFIX:"*) echo "Calistir: tls-inspect  (veya: tls-inspect --json)";;
  *) echo "NOT: $PREFIX PATH'te degil. Su an: $DEST --json";;
esac
