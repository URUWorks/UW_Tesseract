#!/usr/bin/env bash
# Prueba el paquete como lo usa Tero: PNG de un subtítulo -> texto por stdout,
# con --tessdata-dir y debug_file=/dev/null. Falla si no reconoce el texto o si
# escribe algo más en la salida (Tero mezcla stderr con el texto).
# Uso: test.sh <ejecutable> <carpeta tessdata con eng.traineddata> [imagen]
set -euo pipefail
EXE="$1"; TD="$2"; IMG="${3:-$(cd "$(dirname "$0")/.." && pwd)/tests/hello.png}"
"$EXE" --version 2>&1 | sed 's/^/  /'
OUT=$("$EXE" "$IMG" - -l eng --tessdata-dir "$TD" -c debug_file=/dev/null 2>&1)
printf 'Salida: %s\n' "$OUT"
[ "$(printf '%s' "$OUT" | tr -d '\r' | sed '/^[[:space:]]*$/d')" = "Hello from Tero Subtitler" ] || { echo "ERROR: salida inesperada"; exit 1; }
# un idioma que no existe tiene que dar el error que Tero reconoce
ERR=$("$EXE" "$IMG" - -l zzz --tessdata-dir "$TD" -c debug_file=/dev/null 2>&1 || true)
printf '%s' "$ERR" | grep -q 'Could not initialize tesseract' || { echo "ERROR: sin mensaje de idioma: $ERR"; exit 1; }
echo "OK"
