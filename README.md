# UW_Tesseract

Compilaciones de [Tesseract OCR](https://github.com/tesseract-ocr/tesseract) para Tero Subtitler
pensadas para funcionar en el mayor número de equipos posible, incluidos los antiguos.

Cada paquete es **un único ejecutable** con todo enlazado de forma estática (Leptonica, libpng, zlib
y el runtime de C/C++), sin nada que instalar aparte. Los idiomas (`.traineddata`) no van incluidos:
Tero los descarga desde su ventana de idiomas.

| Paquete | Sistema mínimo | Notas |
|---|---|---|
| `tesseract_win64.zip` | Windows 7 SP1 x64 | runtime estático (`/MT`): no necesita Visual C++ Redistributable |
| `tesseract_winarm64.zip` | Windows 10/11 en ARM | NEON, runtime estático |
| `tesseract_linux.zip` | x86_64, glibc 2.17 (CentOS 7, Ubuntu 14.04, Debian 8) | libstdc++ estática |
| `tesseract_linux_arm64.zip` | aarch64, glibc 2.17 | libstdc++ estática, NEON |
| `tesseract_macos_arm64.zip` | macOS 11.0 (Apple Silicon) | NEON |
| `tesseract_macos_x86_64.zip` | macOS 10.11 (Intel) | incluye su propia libc++ |

Tesseract detecta la CPU al arrancar y usa SSE4.1, AVX, AVX2, FMA o AVX-512 si están, así que el
mismo binario funciona en procesadores sin AVX (probado en una CPU Core 2 emulada) y aprovecha los nuevos.

Contenido de cada zip:

```
tesseract(.exe)
tessdata/configs, tessdata/tessconfigs   (txt, hocr, pdf, tsv...)
LICENSE.txt, LICENSE-leptonica.txt
libc++.1.dylib, libc++abi.1.dylib        (solo macOS Intel)
```

## Uso en Tero

Si Tero no encuentra Tesseract al pulsar OCR en *Importar SUP*, ofrece descargarlo. Lo guarda en la
carpeta de usuario `Tesseract` y los idiomas en `Tesseract/tessdata`, y siempre llama a tesseract con
`--tessdata-dir`, así que no depende de dónde se compiló.

Descarga fija:
`https://github.com/URUWorks/UW_Tesseract/releases/latest/download/tesseract_win64.zip`
(igual con `tesseract_winarm64.zip`, `tesseract_linux.zip`, `tesseract_linux_arm64.zip`,
`tesseract_macos_arm64.zip` y `tesseract_macos_x86_64.zip`).

## Cómo se actualiza

- **Automático:** el día 1 de cada mes el workflow mira la última versión de Tesseract. Si es nueva,
  compila los seis paquetes, los prueba y publica una Release con ese número (p. ej. `5.5.4`) marcada
  como *latest*. Si no hay versión nueva, no hace nada.
- **A mano:** Actions → *Compilar Tesseract* → *Run workflow*. Se puede indicar un tag concreto y
  marcar *force* para recompilar una versión que ya existe.
- Las versiones de zlib, libpng y Leptonica están en `versions.env`.

## Pruebas

`scripts/test.sh` hace lo mismo que Tero: pasa `tests/hello.png` y espera exactamente
`Hello from Tero Subtitler` por la salida, sin ningún otro mensaje (Tero mezcla stderr con el texto).
También comprueba que un idioma que no existe dé `Could not initialize tesseract`, que es lo que Tero
reconoce para avisar al usuario. En Linux se prueba en CentOS 7, Ubuntu 18.04 y Debian 13, y además
en una CPU Core 2 emulada con qemu.

## Detalles

- **Sin extras:** sin libarchive, libcurl, libtiff, OpenMP ni ScrollView, y Leptonica solo con PNG
  (Tero solo le pasa PNG). Se compila con `TESSERACT_DISABLE_DEBUG_FONTS`: sin TIFF, Leptonica no
  puede crear la fuente de las imágenes de depuración y escribiría `Error in pixReadMemTiff` cada vez.
- **Linux:** se compila dentro de `manylinux2014` (glibc 2.17, gcc 10). `scripts/check-linux.sh` falla
  si aparece una dependencia de glibc mayor que 2.17 o alguna librería dinámica que no sea del sistema.
- **Windows x64:** `_WIN32_WINNT=0x0601` y `/MT`. `scripts/check-win7.py` revisa las importaciones y
  falla si aparece algo que Windows 7 no tiene. Se quita `-openmp:experimental` de Tesseract para que no
  dependa de `vcomp140.dll`.
- **macOS Intel:** Tesseract usa `std::filesystem`, que la libc++ del sistema solo trae desde macOS
  10.15. Por eso se compila una libc++ de LLVM con versión mínima 10.11 y se incluye junto al ejecutable
  (igual que en UW_WhisperCPP). `scripts/check-macos.sh` comprueba la versión mínima y que no use la
  libc++ del sistema ni nada de Homebrew.
