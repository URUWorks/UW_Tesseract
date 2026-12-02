#!/usr/bin/env bash
# Compila Tesseract como un único ejecutable con todo estático (zlib, libpng, Leptonica),
# sin libarchive, libcurl, libtiff, OpenMP ni ScrollView, para Linux y macOS.
# Tero solo le pasa imágenes PNG, así que el resto de formatos de Leptonica no hace falta.
#
# Uso: build-unix.sh <carpeta con las fuentes> <carpeta salida>
#   Linux: se ejecuta dentro de manylinux2014 (glibc 2.17, gcc 10); libstdc++ y libgcc estáticas.
#   macOS: TARGET_ARCH=arm64|x86_64 y MACOS_MIN. En x86_64, LIBCXX=<prefijo> con la libc++ propia
#          (Tesseract usa std::filesystem, que la libc++ del sistema solo trae desde macOS 10.15).
#
# Tesseract detecta en tiempo de ejecución SSE4.1/AVX/AVX2/FMA/AVX-512 (x86) y NEON (arm),
# así que el mismo binario va en CPUs viejas y aprovecha las nuevas.
set -euo pipefail
SRC="$(cd "$1" && pwd)"; OUT="$2"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
PREFIX="$SRC/_prefix"; BUILD="$SRC/_build"
OS="$(uname -s)"
if [ "$OS" = Darwin ]; then J=$(sysctl -n hw.ncpu); else J=$(nproc); fi

COMMON=(-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_PREFIX_PATH="$PREFIX"
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_LIBDIR=lib
        -DCMAKE_DISABLE_FIND_PACKAGE_PkgConfig=ON -DCMAKE_FIND_FRAMEWORK=NEVER
        # que no encuentre las librerías de Homebrew/MacPorts del runner en lugar de las nuestras
        "-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local;/opt/local")
# Sin TIFF, Leptonica no puede crear la fuente de las imágenes de depuración y escribe
# "Error in pixReadMemTiff" en stderr cada vez (Tero mezcla stderr con el texto).
CXXF="-DTESSERACT_DISABLE_DEBUG_FONTS"; LDF=""
if [ "$OS" = Darwin ]; then
  ARCH="${TARGET_ARCH:?TARGET_ARCH=arm64|x86_64}"
  : "${MACOS_MIN:=$([ "$ARCH" = arm64 ] && echo 11.0 || echo 10.11)}"
  export MACOS_MIN
  export MACOSX_DEPLOYMENT_TARGET="$MACOS_MIN"
  COMMON+=(-DCMAKE_OSX_ARCHITECTURES="$ARCH" -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOS_MIN")
  if [ "$ARCH" = x86_64 ]; then
    [ -n "${LIBCXX:-}" ] || { echo "falta LIBCXX (libc++ propia)"; exit 1; }
    CXXF="$CXXF -nostdinc++ -isystem $LIBCXX/include/c++/v1"
    LDF="-nostdlib++ -L$LIBCXX/lib -lc++ -lc++abi -Wl,-rpath,@loader_path"
  fi
else
  LDF="-static-libstdc++ -static-libgcc"
fi

# zlib
cmake -S "$SRC/zlib" -B "$BUILD/zlib" "${COMMON[@]}" -DZLIB_BUILD_SHARED=OFF -DZLIB_BUILD_TESTING=OFF -DZLIB_BUILD_EXAMPLES=OFF
cmake --build "$BUILD/zlib" -j"$J" && cmake --install "$BUILD/zlib"
# solo la estática, para que nadie enlace la .so/.dylib por error
rm -f "$PREFIX"/lib/libz.so* "$PREFIX"/lib/libz*.dylib
ZOPT=(-DZLIB_LIBRARY="$PREFIX/lib/libz.a" -DZLIB_INCLUDE_DIR="$PREFIX/include")

# libpng
cmake -S "$SRC/libpng" -B "$BUILD/libpng" "${COMMON[@]}" -DPNG_SHARED=OFF -DPNG_STATIC=ON -DPNG_TESTS=OFF \
  -DPNG_TOOLS=OFF -DPNG_FRAMEWORK=OFF "${ZOPT[@]}"
cmake --build "$BUILD/libpng" -j"$J" && cmake --install "$BUILD/libpng"
rm -f "$PREFIX"/lib/libpng*.so* "$PREFIX"/lib/libpng*.dylib
POPT=(-DPNG_LIBRARY="$PREFIX/lib/libpng16.a" -DPNG_PNG_INCLUDE_DIR="$PREFIX/include")

# Leptonica: solo zlib y PNG
cmake -S "$SRC/leptonica" -B "$BUILD/leptonica" "${COMMON[@]}" -DSW_BUILD=OFF -DBUILD_PROG=OFF \
  -DENABLE_ZLIB=ON -DENABLE_PNG=ON -DENABLE_GIF=OFF -DENABLE_JPEG=OFF -DENABLE_TIFF=OFF \
  -DENABLE_WEBP=OFF -DENABLE_OPENJPEG=OFF "${ZOPT[@]}" "${POPT[@]}"
cmake --build "$BUILD/leptonica" -j"$J" && cmake --install "$BUILD/leptonica"

# Tesseract
# GCC 10 (manylinux2014 aarch64) no puede insertar vdotq_s32 en una función con
# target("+dotprod"): "inlining failed ... target specific option mismatch" (arreglado en GCC 11).
# Con target("arch=armv8.2-a+dotprod") sí compila y sigue usando SDOT solo si la CPU lo tiene
# (Tesseract lo detecta en tiempo de ejecución).
NEON_CPP="$SRC/tesseract/src/arch/intsimdmatrixneon.cpp"
if [ "$OS" != Darwin ] && [ -f "$NEON_CPP" ] && grep -q '__GNUC__ >= 10' "$NEON_CPP"; then
  sed -i '/__GNUC__ >= 10/,/endif/ s/target("+dotprod")/target("arch=armv8.2-a+dotprod")/' "$NEON_CPP"
fi
cmake -S "$SRC/tesseract" -B "$BUILD/tesseract" "${COMMON[@]}" \
  -DCMAKE_CXX_FLAGS="$CXXF" -DCMAKE_EXE_LINKER_FLAGS="$LDF" \
  -DLeptonica_DIR="$PREFIX/lib/cmake/leptonica" "${ZOPT[@]}" "${POPT[@]}" \
  -DSW_BUILD=OFF -DBUILD_TRAINING_TOOLS=OFF -DBUILD_TESTS=OFF \
  -DDISABLE_ARCHIVE=ON -DDISABLE_CURL=ON -DDISABLE_TIFF=ON -DGRAPHICS_DISABLED=ON \
  -DOPENMP_BUILD=OFF -DENABLE_NATIVE=OFF -DENABLE_LTO=OFF -DENABLE_CCACHE=OFF
cmake --build "$BUILD/tesseract" -j"$J" --target tesseract
cmake --install "$BUILD/tesseract"

cp "$PREFIX/bin/tesseract" "$OUT"/
# configs (txt, hocr, pdf...) en la tessdata del paquete; los idiomas los descarga Tero
mkdir -p "$OUT/tessdata"
cp -R "$PREFIX/share/tessdata/configs" "$PREFIX/share/tessdata/tessconfigs" "$OUT/tessdata"/ 2>/dev/null || true
cp "$SRC/tesseract/LICENSE" "$OUT"/LICENSE.txt
cp "$SRC/leptonica/leptonica-license.txt" "$OUT"/LICENSE-leptonica.txt 2>/dev/null || true
[ -n "${LIBCXX:-}" ] && cp "$LIBCXX"/lib/libc++.1.dylib "$LIBCXX"/lib/libc++abi.1.dylib "$OUT"/

if [ "$OS" = Darwin ]; then
  strip -x "$OUT/tesseract"
  bash "$(dirname "$0")/check-macos.sh" "$OUT"
else
  strip --strip-unneeded "$OUT/tesseract"
  bash "$(dirname "$0")/check-linux.sh" "$OUT"
fi
ls -la "$OUT"
