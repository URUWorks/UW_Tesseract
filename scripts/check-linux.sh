#!/usr/bin/env bash
# Falla si el ejecutable necesita algo más nuevo que glibc 2.17 (MAX_GLIBC) o enlaza
# libstdc++/libgcc_s/libgomp/libz/libpng/liblept de forma dinámica.
set -euo pipefail
OUT="$1"; MAX="${MAX_GLIBC:-2.17}"
F="$OUT/tesseract"
NEED=$(objdump -T "$F" | grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -Vu | tail -1)
echo "glibc máxima requerida: $NEED (límite $MAX)"
[ "$(printf '%s\n%s\n' "$NEED" "$MAX" | sort -V | tail -1)" = "$MAX" ] || { echo "ERROR: requiere glibc $NEED"; exit 1; }
objdump -p "$F" | grep NEEDED
if objdump -p "$F" | grep NEEDED | grep -Eq 'libstdc\+\+|libgcc_s|libgomp|libz\.|libpng|lept|libarchive|libcurl|libtiff'; then
  echo "ERROR: dependencia dinámica no permitida"; exit 1
fi
