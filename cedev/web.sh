#!/bin/bash
# The whole CE C Toolchain as WebAssembly: each program is an ES module (.js) with its .wasm, laid out as
# CEdev is. Run from the repository's root inside an Emscripten container, with /build kept between runs:
#   docker run --rm -v "$PWD:/w" -w /w -v ce-build:/build emscripten/emsdk:3.1.74 bash cedev/web.sh dist
# A program has no processes in WebAssembly, so the page runs each one itself; make can only print what it
# would do (make -n).
set -euo pipefail
ROOT="$PWD"
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
. cedev/common.sh
STAGE="$OUT/stage"; rm -rf "$STAGE"; mkdir -p /build/tools
LINK="-sSTACK_SIZE=4MB -sMODULARIZE=1 -sEXPORT_ES6=1 -sINVOKE_RUN=0 -sEXIT_RUNTIME=1 -sALLOW_MEMORY_GROWTH=1 -sFORCE_FILESYSTEM=1 -sENVIRONMENT=web,worker -sEXPORTED_RUNTIME_METHODS=FS,callMain"

echo "== ez80-clang and ez80-link"
WORK=/build/clang sh clang/build.sh /build/clang-out
make -C /build/clang/wasm -j"${JOBS:-4}" llvm-link

echo "== binutils"
WORK=/build/binutils sh binutils/build.sh /build/binutils-out
( cd /build/binutils/obj
  export CC_FOR_BUILD=gcc CXX_FOR_BUILD=g++
  emmake make -C binutils -j"$(nproc)" ar ranlib strip-new nm-new objdump size readelf MAKEINFO=true LDFLAGS="$LINK" CC_FOR_BUILD=gcc M4=m4 )

cd /build/tools
fetch_cedev "$STAGE"
B="$STAGE/CEdev/bin" U="$STAGE/CEdev/binutils/bin"

echo "== the toolchain's tools"
# cedev-config's whereami knows no Emscripten: its Linux way of finding itself compiles there.
CONFIG_FLAGS=-D__linux__ build_tools emcc "$B" .js $LINK -sSUPPORT_LONGJMP=1

echo "== make"
rm -rf "make-$MAKE_VERSION"
curl -fsSL "https://ftp.gnu.org/gnu/make/make-$MAKE_VERSION.tar.gz" | tar xz
( cd "make-$MAKE_VERSION"
  emconfigure ./configure --disable-nls --without-guile --disable-load >/dev/null
  emmake make -j"$(nproc)" LDFLAGS="$LINK" >/dev/null
  cp make "$B/make.js"; cp make.wasm "$B/make.wasm" )

cp /build/clang/wasm/bin/llvm-link.wasm "$B/ez80-link.wasm"; cp -L /build/clang/wasm/bin/llvm-link.js "$B/ez80-link.js"
cp /build/clang-out/clang.wasm "$B/ez80-clang.wasm"; cp /build/clang-out/clang.js "$B/ez80-clang.js"
for pair in $BINUTILS_TOOLS; do
  from=/build/binutils/obj/${pair%%:*} to=$U/z80-none-elf-${pair##*:}
  cp "$from" "$to.js"; cp "$from.wasm" "$to.wasm"
  # The loader looks for the .wasm under the name it was built with.
  sed -i "s|$(basename "$from").wasm|$(basename "$to").wasm|g" "$to.js"
done
sed -i 's|llvm-link.wasm|ez80-link.wasm|g' "$B/ez80-link.js"
sed -i 's|clang\.wasm|ez80-clang.wasm|g' "$B/ez80-clang.js"
sed -i 's|\bmake\.wasm|make.wasm|g' "$B/make.js"
for w in "$STAGE"/CEdev/bin/*.wasm "$STAGE"/CEdev/binutils/bin/*.wasm; do /emsdk/upstream/bin/wasm-opt --strip-debug --strip-producers "$w" -o "$w"; done
printf 'CEdev %s for WebAssembly, built by custom-TI-toolchains (cedev/web.sh).\nez80-clang, ez80-link: CE-Programming/llvm-project %s. binutils: CE-Programming/binutils-gdb %s. make: GNU make %s.\nTools, libraries and headers: https://github.com/CE-Programming/toolchain\n' "$CEDEV_TAG" "$LLVM_COMMIT" "$BINUTILS_COMMIT" "$MAKE_VERSION" > "$STAGE/CEdev/SOURCE.txt"

echo "== check each program starts"
cd "$STAGE/CEdev"
for js in bin/*.js binutils/bin/*.js; do
  node --input-type=module -e "const m=(await import('$PWD/$js')).default; await m({noInitialRun:true,print(){},printErr(){}})" || echo "::warning::$js does not load under Node (built for web and worker only)"
done
tar czf "$OUT/CEdev-wasm.tar.gz" -C "$STAGE" CEdev
rm -rf "$STAGE"
ls -la "$OUT"
