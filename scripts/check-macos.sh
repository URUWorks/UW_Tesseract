#!/usr/bin/env bash
# Falla si el ejecutable usa la libc++ del sistema (en Intel), alguna librería fuera de /usr/lib
# o /System, o pide un macOS más nuevo que MACOS_MIN.
set -euo pipefail
OUT="$1"
for f in "$OUT"/tesseract "$OUT"/*.dylib; do
  [ -f "$f" ] || continue
  otool -L "$f"
  if [ -n "${LIBCXX:-}" ] && otool -L "$f" | grep -q '/usr/lib/libc++'; then echo "ERROR: $f usa la libc++ del sistema"; exit 1; fi
  if otool -L "$f" | tail -n +2 | awk '{print $1}' | grep -Ev '^(/usr/lib/|/System/|@rpath/libc\+\+)' | grep -q .; then
    echo "ERROR: $f depende de librerías que no van en el paquete"; exit 1
  fi
  MIN=$(otool -l "$f" | awk '/LC_VERSION_MIN_MACOSX/{v=1} v&&/version/{print $2; exit} /LC_BUILD_VERSION/{b=1} b&&/minos/{print $2; exit}')
  echo "$(basename "$f"): minos=$MIN"
  [ "$MIN" = "$MACOS_MIN" ] || { echo "ERROR: $f requiere macOS $MIN"; exit 1; }
done
