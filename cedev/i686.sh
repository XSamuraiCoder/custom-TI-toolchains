#!/bin/bash
# The whole CE C Toolchain as static 32-bit x86 Linux programs, for timeOS in the browser (v86 can't run
# 64-bit ones, so CEdev's own Linux release won't start there). Needs gcc-multilib and g++-multilib.
#   bash cedev/i686.sh dist
set -euo pipefail
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
. "$(cd "$(dirname "$0")" && pwd)/common.sh"
WORK="${WORK:-$HOME/i686-ce}"; JOBS="${JOBS:-$(nproc)}"
mkdir -p "$WORK"; cd "$WORK"
CC="gcc -m32 -static" CXX="g++ -m32 -static"
STAGE="$WORK/stage"; rm -rf "${WORK:?}/stage"
fetch_cedev "$STAGE"
B="$STAGE/CEdev/bin" U="$STAGE/CEdev/binutils/bin"

echo "== the toolchain's tools"
build_tools "$CC" "$B" "" -w -pthread

echo "== make"
rm -rf "${WORK:?}/make-$MAKE_VERSION"
curl -fsSL "https://ftp.gnu.org/gnu/make/make-$MAKE_VERSION.tar.gz" | tar xz
( cd "make-$MAKE_VERSION"
  ./configure --host=i686-linux-gnu --disable-nls --without-guile --disable-load CC="$CC" >/dev/null
  make -j"$JOBS" >/dev/null
  cp make "$B/make" )

echo "== binutils"
fetch_commit binutils-src "$BINUTILS_REPO" "$BINUTILS_COMMIT"
rm -rf "${WORK:?}/binutils-obj"; mkdir -p binutils-obj   # configured afresh: a cached configuration would keep an old mistake
( cd binutils-obj
  [ -f Makefile ] || ../binutils-src/configure --host=i686-linux-gnu --target=z80-none-elf --with-zstd=no --without-zlib \
      --disable-nls --disable-plugins --disable-shared --enable-static --disable-gdb --disable-gdbserver --disable-sim \
      --disable-gprof --disable-gprofng --disable-readline --disable-libdecnumber --without-python --without-guile \
      --disable-werror --without-debuginfod MAKEINFO=true CC="gcc -m32" CXX="g++ -m32" LDFLAGS=-static CC_FOR_BUILD=gcc \
      AR=ar RANLIB=ranlib NM=nm STRIP=strip OBJCOPY=objcopy OBJDUMP=objdump READELF=readelf
  # Configure the parts with the compiler's own -static; only the linking (libtool) takes -all-static.
  make -j"$JOBS" configure-host MAKEINFO=true >/dev/null
  make -j"$JOBS" all-binutils all-gas all-ld MAKEINFO=true LDFLAGS=-all-static >/dev/null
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
cmake -S llvm-src/llvm -B llvm-i686 -GNinja -DCMAKE_BUILD_TYPE=MinSizeRel "${COMMON[@]}" \
  -DLLVM_BUILD_32_BITS=ON -DLLVM_HOST_TRIPLE=i686-linux-gnu -DLLVM_DEFAULT_TARGET_TRIPLE=ez80 -DLLVM_ENABLE_PIC=OFF \
  -DCMAKE_EXE_LINKER_FLAGS=-static -DLLVM_PARALLEL_LINK_JOBS=2 \
  -DLLVM_TABLEGEN="$WORK/llvm-native/bin/llvm-tblgen" -DCLANG_TABLEGEN="$WORK/llvm-native/bin/clang-tblgen" >/dev/null
cmake --build llvm-i686 --target clang llvm-link -j"$JOBS"
cp llvm-i686/bin/clang "$B/ez80-clang"; cp llvm-i686/bin/llvm-link "$B/ez80-link"

echo "== package"
for f in "$B"/* "$U"/*; do
  file -L "$f" | grep -q 'ELF 32-bit.*statically linked' || { echo "$f isn't a static 32-bit program"; file "$f"; exit 1; }
  strip "$f"
done
printf 'CEdev %s for 32-bit x86 Linux, built by custom-TI-toolchains (cedev/i686.sh).\nez80-clang, ez80-link: CE-Programming/llvm-project %s. binutils: CE-Programming/binutils-gdb %s. make: GNU make %s.\nTools, libraries and headers: https://github.com/CE-Programming/toolchain\n' "$CEDEV_TAG" "$LLVM_COMMIT" "$BINUTILS_COMMIT" "$MAKE_VERSION" > "$STAGE/CEdev/SOURCE.txt"
tar czf "$OUT/CEdev-linux-i686.tar.gz" -C "$STAGE" CEdev
ls -la "$OUT"
