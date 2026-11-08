#!/usr/bin/env bash
# Descarga las fuentes de zlib, libpng, Leptonica y Tesseract en <carpeta>.
# Uso: fetch-sources.sh <tag de tesseract> <carpeta>
set -euo pipefail
TESS="$1"; DST="$2"
. "$(cd "$(dirname "$0")/.." && pwd)/versions.env"
mkdir -p "$DST"
clone() { [ -d "$DST/$2" ] || git -c advice.detachedHead=false clone -q --depth 1 -b "$3" "https://github.com/$1.git" "$DST/$2"; }
clone madler/zlib           zlib      "$ZLIB_VERSION"
clone pnggroup/libpng       libpng    "$LIBPNG_VERSION"
clone DanBloomberg/leptonica leptonica "$LEPTONICA_VERSION"
clone tesseract-ocr/tesseract tesseract "$TESS"
echo "zlib $ZLIB_VERSION, libpng $LIBPNG_VERSION, leptonica $LEPTONICA_VERSION, tesseract $TESS"
