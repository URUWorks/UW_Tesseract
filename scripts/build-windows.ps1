# Compila Tesseract para Windows como un único tesseract.exe con todo estático
# (zlib, libpng, Leptonica y el runtime de C/C++ con /MT): no hace falta instalar el
# Visual C++ Redistributable ni ninguna DLL.
#  x64:   Windows 7 SP1 en adelante (_WIN32_WINNT=0x0601; check-win7.py lo comprueba).
#  arm64: Windows 10/11 en ARM, con NEON.
# Tesseract detecta en tiempo de ejecución SSE4.1/AVX/AVX2/FMA/AVX-512, así que también va
# en CPUs sin AVX. Sin libarchive, libcurl, libtiff, OpenMP ni ScrollView.
# Se ejecuta en una consola de MSVC (ilammy/msvc-dev-cmd) de la arquitectura destino.
# Uso: build-windows.ps1 -Src <carpeta con las fuentes> -Out <carpeta salida> [-Arch x64|arm64]
param(
  [Parameter(Mandatory)][string]$Src,
  [Parameter(Mandatory)][string]$Out,
  [ValidateSet('x64','arm64')][string]$Arch = 'x64'
)
$ErrorActionPreference = 'Stop'
$Src    = (Resolve-Path $Src).Path
$prefix = Join-Path $Src '_prefix'
$build  = Join-Path $Src "_build-$Arch"

$win = if ($Arch -eq 'x64') { '/D_WIN32_WINNT=0x0601 /DWINVER=0x0601' } else { '' }
$common = @(
  '-G', 'Ninja',
  '-DCMAKE_BUILD_TYPE=Release',
  '-DCMAKE_POLICY_DEFAULT_CMP0091=NEW',
  '-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded',
  '-DBUILD_SHARED_LIBS=OFF',
  "-DCMAKE_INSTALL_PREFIX=$prefix",
  "-DCMAKE_PREFIX_PATH=$prefix",
  "-DCMAKE_C_FLAGS=/DWIN32 /D_WINDOWS $win",
  # sin TIFF, Leptonica no puede crear la fuente de depuración y escribe errores en stderr
  "-DCMAKE_CXX_FLAGS=/DWIN32 /D_WINDOWS /EHsc /GR /utf-8 $win /DTESSERACT_DISABLE_DEBUG_FONTS"
)

function Build($name, $srcDir, $opts, $target = $null) {
  cmake -S $srcDir -B (Join-Path $build $name) @common @opts
  if ($LASTEXITCODE) { throw "cmake configure de $name falló" }
  if ($target) { cmake --build (Join-Path $build $name) --target $target }
  else         { cmake --build (Join-Path $build $name) }
  if ($LASTEXITCODE) { throw "cmake build de $name falló" }
  cmake --install (Join-Path $build $name)
  if ($LASTEXITCODE) { throw "cmake install de $name falló" }
}

Build 'zlib' (Join-Path $Src 'zlib') @('-DZLIB_BUILD_SHARED=OFF', '-DZLIB_BUILD_TESTING=OFF', '-DZLIB_BUILD_EXAMPLES=OFF')
# rutas explícitas: FindZLIB/FindPNG no siempre encuentran los nombres de las estáticas (zs.lib...)
$zlib = (Get-ChildItem "$prefix\lib" -Filter 'z*.lib' | Select-Object -First 1).FullName
$zopt = @("-DZLIB_LIBRARY=$zlib", "-DZLIB_INCLUDE_DIR=$prefix\include")

Build 'libpng' (Join-Path $Src 'libpng') (@('-DPNG_SHARED=OFF', '-DPNG_STATIC=ON', '-DPNG_TESTS=OFF', '-DPNG_TOOLS=OFF') + $zopt)
$png = (Get-ChildItem "$prefix\lib" -Filter 'libpng*_static.lib' | Select-Object -First 1).FullName
$popt = @("-DPNG_LIBRARY=$png", "-DPNG_PNG_INCLUDE_DIR=$prefix\include")

Build 'leptonica' (Join-Path $Src 'leptonica') (@(
  '-DSW_BUILD=OFF', '-DBUILD_PROG=OFF', '-DENABLE_ZLIB=ON', '-DENABLE_PNG=ON',
  '-DENABLE_GIF=OFF', '-DENABLE_JPEG=OFF', '-DENABLE_TIFF=OFF', '-DENABLE_WEBP=OFF',
  '-DENABLE_OPENJPEG=OFF', '-DCMAKE_DISABLE_FIND_PACKAGE_PkgConfig=ON') + $zopt + $popt)

# Tesseract compila dotproduct.cpp con -openmp:experimental en MSVC; eso puede añadir una
# dependencia de vcomp140.dll (OpenMP), que no existe en versión estática. Solo lo usa para
# "#pragma omp simd" en el camino genérico; las versiones SSE/AVX/NEON no lo necesitan.
$cml = Join-Path $Src 'tesseract\CMakeLists.txt'
(Get-Content -Raw $cml).Replace(' -openmp:experimental', '') | Set-Content -NoNewline $cml

# arm64: en MSVC CMAKE_SYSTEM_PROCESSOR es "ARM64" (mayúsculas) y CMakeLists.txt solo reconoce
# "arm64|aarch64", así que no compila los archivos NEON. Pero simddetect.cpp ahora los usa con
# __ARM_ARCH_ISA_A64 (que MSVC sí define) y el enlace falla con intSimdMatrixNEONDotProd y otros
# 7 símbolos sin resolver. Se agrega ARM64 a la expresión y se define __ARM_NEON, que es lo que
# miran dotproductneon/functionsneon/intsimdmatrixneon (si MSVC ya lo define, es solo un aviso).
$neonOpt = @()
if ($Arch -eq 'arm64') {
  # (con [IO.File] en lugar de Set-Content -NoNewline, que en esta forma falla con
  #  "A parameter cannot be found that matches parameter name 'NoNewline'")
  $t = [IO.File]::ReadAllText($cml)
  [IO.File]::WriteAllText($cml, $t.Replace('MATCHES "arm64|aarch64.*|AARCH64.*"', 'MATCHES "arm64|ARM64|aarch64.*|AARCH64.*"'))
  $neonOpt = @("-DCMAKE_CXX_FLAGS=/DWIN32 /D_WINDOWS /EHsc /GR /utf-8 /DTESSERACT_DISABLE_DEBUG_FONTS /D__ARM_NEON=1")

  # En MSVC los tipos NEON son todos __n128/__n64 y no tienen los operadores de GCC/Clang:
  # - reinterpret_cast<uint32x4_t>(vcgeq_f32(...)) no compila (C2440), y sobra: vcgeq/vcltq ya
  #   devuelven uint32x4_t
  # - a + (b - a) * f con vectores no existe: se escribe con vaddq/vsubq/vmulq
  # - int8x8_t x = {127, ...} no inicializa los 8 bytes: se usa vdup_n_s8(127)
  $fn = Join-Path $Src 'tesseract\src\arch\functionsneon.cpp'
  $t = [IO.File]::ReadAllText($fn)
  $t = $t -replace 'reinterpret_cast<uint32x4_t>\((vc[a-z]+q_f32\([^()]*\))\)', '$1'
  $t = $t.Replace('t0_vec + (t1_vec - t0_vec) * fraction', 'vaddq_f32(t0_vec, vmulq_f32(vsubq_f32(t1_vec, t0_vec), fraction))')
  [IO.File]::WriteAllText($fn, $t)
  $im = Join-Path $Src 'tesseract\src\arch\intsimdmatrixneon.cpp'
  $t = [IO.File]::ReadAllText($im)
  [IO.File]::WriteAllText($im, $t.Replace('int8x8_t bias_scale = {127, 127, 127, 127, 127, 127, 127, 127};', 'int8x8_t bias_scale = vdup_n_s8(127);'))
}

Build 'tesseract' (Join-Path $Src 'tesseract') (@(
  "-DLeptonica_DIR=$prefix\lib\cmake\leptonica",
  '-DSW_BUILD=OFF', '-DBUILD_TRAINING_TOOLS=OFF', '-DBUILD_TESTS=OFF',
  '-DDISABLE_ARCHIVE=ON', '-DDISABLE_CURL=ON', '-DDISABLE_TIFF=ON', '-DGRAPHICS_DISABLED=ON',
  '-DOPENMP_BUILD=OFF', '-DENABLE_NATIVE=OFF', '-DENABLE_LTO=OFF', '-DENABLE_CCACHE=OFF',
  '-DENABLE_PRECOMPILED_HEADERS=OFF', '-DCMAKE_DISABLE_FIND_PACKAGE_PkgConfig=ON') + $zopt + $popt + $neonOpt) 'tesseract'

New-Item -ItemType Directory -Force $Out, "$Out\tessdata" | Out-Null
Copy-Item "$prefix\bin\tesseract.exe" $Out
foreach ($d in 'configs', 'tessconfigs') {
  if (Test-Path "$prefix\share\tessdata\$d") { Copy-Item -Recurse "$prefix\share\tessdata\$d" "$Out\tessdata\" }
}
Copy-Item (Join-Path $Src 'tesseract\LICENSE') (Join-Path $Out 'LICENSE.txt')
Copy-Item (Join-Path $Src 'leptonica\leptonica-license.txt') (Join-Path $Out 'LICENSE-leptonica.txt') -ErrorAction SilentlyContinue
Get-ChildItem -Recurse $Out
