#!/bin/bash
# The whole CE C Toolchain as iOS programs (arm64), built on macOS with Xcode:  bash cedev/ios.sh dist
# iOS only lets jailbroken devices (and the like) run programs from outside an app, so a normal app can't
# use these; there, use the WebAssembly build.
set -euo pipefail
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
. "$(cd "$(dirname "$0")" && pwd)/common.sh"
WORK="${WORK:-$HOME/ios-ce}"; JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"
mkdir -p "$WORK"; cd "$WORK"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
MIN=14.0
CC="$(xcrun --sdk iphoneos -f clang) -isysroot $SDK -arch arm64 -miphoneos-version-min=$MIN"
CXX="$(xcrun --sdk iphoneos -f clang++) -isysroot $SDK -arch arm64 -miphoneos-version-min=$MIN"
STAGE="$WORK/stage"; rm -rf "$STAGE"
fetch_cedev "$STAGE"
B="$STAGE/CEdev/bin" U="$STAGE/CEdev/binutils/bin"

echo "== the toolchain's tools"
build_tools "$CC" "$B" ""

echo "== make"
rm -rf "make-$MAKE_VERSION"
curl -fsSL "https://ftp.gnu.org/gnu/make/make-$MAKE_VERSION.tar.gz" | tar xz
( cd "make-$MAKE_VERSION"
  ./configure --host=aarch64-apple-darwin --disable-nls --without-guile CC="$CC" >/dev/null
  make -j"$JOBS" >/dev/null
  cp make "$B/make" )

echo "== binutils"
fetch_commit binutils-src "$BINUTILS_REPO" "$BINUTILS_COMMIT"
mkdir -p binutils-obj
( cd binutils-obj
  [ -f Makefile ] || ../binutils-src/configure --host=aarch64-apple-darwin --build="$(../binutils-src/config.guess)" --target=z80-none-elf \
      --with-zstd=no --without-zlib --disable-nls --disable-plugins --disable-shared --enable-static --disable-gdb \
      --disable-gdbserver --disable-sim --disable-gprof --disable-gprofng --disable-readline --disable-libdecnumber \
      --without-python --without-guile --disable-werror --without-debuginfod MAKEINFO=true \
      CC="$CC" CXX="$CXX" CFLAGS="-O2" CXXFLAGS="-O2" CC_FOR_BUILD=clang CXX_FOR_BUILD=clang++ >/dev/null
  make -j"$JOBS" all-binutils all-gas all-ld MAKEINFO=true >/dev/null
  for pair in $BINUTILS_TOOLS; do cp "${pair%%:*}" "$U/z80-none-elf-${pair##*:}"; done )

echo "== ez80-clang"
fetch_commit llvm-src "$LLVM_REPO" "$LLVM_COMMIT"
COMMON=(-DLLVM_TARGETS_TO_BUILD= -DLLVM_EXPERIMENTAL_TARGETS_TO_BUILD=Z80 -DLLVM_ENABLE_PROJECTS=clang
  -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_DOCS=OFF
  -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_LIBEDIT=OFF
  -DCLANG_ENABLE_ARCMT=OFF -DCLANG_ENABLE_STATIC_ANALYZER=OFF -DLLVM_TARGET_ARCH=ez80)
if [ ! -x llvm-native/bin/clang-tblgen ]; then
  cmake -S llvm-src/llvm -B llvm-native -GNinja -DCMAKE_BUILD_TYPE=Release "${COMMON[@]}" >/dev/null
  cmake --build llvm-native --target llvm-tblgen clang-tblgen -j"$JOBS"
fi
cmake -S llvm-src/llvm -B llvm-ios -GNinja -DCMAKE_BUILD_TYPE=MinSizeRel "${COMMON[@]}" \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=$MIN \
  -DCMAKE_MACOSX_BUNDLE=OFF -DLLVM_HOST_TRIPLE=arm64-apple-ios -DLLVM_DEFAULT_TARGET_TRIPLE=ez80 -DLLVM_ENABLE_PIC=OFF \
  -DLLVM_TABLEGEN="$WORK/llvm-native/bin/llvm-tblgen" -DCLANG_TABLEGEN="$WORK/llvm-native/bin/clang-tblgen" \
  -DCLANG_ENABLE_CLANGD=OFF -DCLANG_PLUGIN_SUPPORT=OFF >/dev/null
cmake --build llvm-ios --target clang llvm-link -j"$JOBS"
cp llvm-ios/bin/clang "$B/ez80-clang"; cp llvm-ios/bin/llvm-link "$B/ez80-link"

echo "== sign and package"
for f in "$B"/* "$U"/*; do
  file "$f" | grep -q 'arm64' || { echo "$f isn't an arm64 program"; exit 1; }
  xcrun strip "$f" 2>/dev/null || true
  codesign -f -s - "$f"
done
printf 'CEdev %s for iOS arm64, built by custom-TI-toolchains (cedev/ios.sh). Needs a device that can run its own programs (jailbroken).\nez80-clang, ez80-link: CE-Programming/llvm-project %s. binutils: CE-Programming/binutils-gdb %s. make: GNU make %s.\nTools, libraries and headers: https://github.com/CE-Programming/toolchain\n' "$CEDEV_TAG" "$LLVM_COMMIT" "$BINUTILS_COMMIT" "$MAKE_VERSION" > "$STAGE/CEdev/SOURCE.txt"
tar czf "$OUT/CEdev-ios-arm64.tar.gz" -C "$STAGE" CEdev
ls -la "$OUT"
