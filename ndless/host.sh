#!/bin/bash
# Builds the Ndless SDK's programs for another platform and puts them in the Linux SDK in place of its own:
#   bash ndless/host.sh macos|windows|android|ios|web ndless-sdk-linux-x86_64.tar.gz dist [macos-sdk.tar.gz]
# The calculator's libraries are taken from the Linux SDK. GCC's C and C++ compilers and binutils are built
# here, with genzehn and luna. GDB is left out. "web" makes WebAssembly modules for a page to run itself.
set -euo pipefail
HOST_NAME=$1
SDK_TAR="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
OUT="$(mkdir -p "$3" && cd "$3" && pwd)"
BUILD_SDK_TAR="${4:+$(cd "$(dirname "$4")" && pwd)/$(basename "$4")}"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/common.sh"
WORK="${WORK:-$HOME/ndless-$HOST_NAME}"; mkdir -p "$WORK"; cd "$WORK"
JOBS="${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu)}"
fetch_ndless
SDKSRC="$WORK/Ndless/ndless-sdk"

( cd "$SDKSRC/toolchain" && sh build_toolchain.sh --download-only )
version() { sed -n "s/^$1=\([^ ]*\).*/\1/p" "$SDKSRC/toolchain/build_toolchain.sh"; }
BINUTILS_SRC="$SDKSRC/toolchain/download/$(version BINUTILS)"
GCC_SRC="$SDKSRC/toolchain/download/$(version GCC)"
[ -d "$GCC_SRC/gmp" ] || ( cd "$GCC_SRC" && ./contrib/download_prerequisites )

# The Linux SDK, and (to build for a machine that can't run this one) arm-none-eabi tools that run here.
rm -rf "${WORK:?}/stage" "${WORK:?}/buildsdk" "${WORK:?}/buildtools"; mkdir stage; tar xzf "$SDK_TAR" -C stage
STAGE="$WORK/stage/ndless-sdk"
if [ -n "$BUILD_SDK_TAR" ]; then
  mkdir buildsdk; tar xzf "$BUILD_SDK_TAR" -C buildsdk
  export PATH="$WORK/buildsdk/ndless-sdk/toolchain/install/bin:$PATH"
elif [ "$HOST_NAME" = android ] || [ "$HOST_NAME" = web ]; then
  cp -a "$STAGE/toolchain/install" buildtools
  export PATH="$WORK/buildtools/bin:$PATH"
fi

BUILD="$("$GCC_SRC/config.guess")"
CONF=(); LD=""; EXT=""; CONFIGURE=""; MAKE="make"
case $HOST_NAME in
  macos) HOST=$BUILD; CC_H=clang CXX_H=clang++ ;;
  windows) HOST=x86_64-w64-mingw32; BUILD=$HOST; CC_H=gcc CXX_H=g++; LD="-static"; EXT=.exe; CONF=(--disable-plugin) ;;
  android)
    HOST=aarch64-linux-android; TC="$NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64"
    CC_H="$TC/bin/${HOST}28-clang" CXX_H="$TC/bin/${HOST}28-clang++"; LD="-static"; CONF=(--disable-plugin)
    mkdir -p hosttools; for t in ar ranlib nm strip objdump objcopy readelf; do ln -sf "$TC/bin/llvm-$t" "hosttools/$HOST-$t"; done
    export PATH="$WORK/hosttools:$PATH" ;;
  ios)
    HOST=aarch64-apple-ios; SYS="$(xcrun --sdk iphoneos --show-sdk-path)"
    FLAGS="-isysroot $SYS -arch arm64 -miphoneos-version-min=14.0"
    CC_H="$(xcrun --sdk iphoneos -f clang) $FLAGS" CXX_H="$(xcrun --sdk iphoneos -f clang++) $FLAGS"; CONF=(--disable-plugin) ;;
  web)
    HOST=wasm32-unknown-emscripten; CC_H=emcc CXX_H=em++; CONFIGURE=emconfigure; MAKE="emmake make"
    LD="-sSTACK_SIZE=8MB -sMODULARIZE=1 -sEXPORT_ES6=1 -sINVOKE_RUN=0 -sEXIT_RUNTIME=1 -sALLOW_MEMORY_GROWTH=1 -sFORCE_FILESYSTEM=1 -sENVIRONMENT=web,worker -sEXPORTED_RUNTIME_METHODS=FS,callMain"
    CONF=(--disable-plugin --disable-lto --disable-assembly) ;;
  *) echo "unknown platform $HOST_NAME"; exit 1 ;;
esac
export CC_FOR_BUILD=gcc CXX_FOR_BUILD=g++
[ "$HOST_NAME" = ios ] && export CC_FOR_BUILD=clang CXX_FOR_BUILD=clang++
PREFIX="$WORK/host-install"
COMMON=(--build="$BUILD" --host="$HOST" --target=arm-none-eabi --prefix="$PREFIX" --enable-interwork --enable-multilib
  --with-gnu-as --with-gnu-ld --disable-nls --with-float=soft --disable-werror MAKEINFO=true)
# GCC's own zlib doesn't compile against Apple's headers; their SDKs have one.
case $HOST_NAME in macos|ios) COMMON+=(--with-system-zlib) ;; *) COMMON+=(--without-system-zlib) ;; esac
# As in binutils/build.sh: Emscripten has psignal, and its getrusage writes past the struct it's given.
[ "$HOST_NAME" = web ] && export ac_cv_func_psignal=yes ac_cv_func_getrusage=no
tools_env=(CC="$CC_H" CXX="$CXX_H")
[ "$HOST_NAME" = web ] && tools_env=(LC_ALL=C)   # emconfigure sets the compilers
[ "$HOST_NAME" = android ] && tools_env+=(AR="$TC/bin/llvm-ar" RANLIB="$TC/bin/llvm-ranlib")

echo "== binutils"
mkdir -p binutils-obj
( cd binutils-obj
  [ -f Makefile ] || env "${tools_env[@]}" $CONFIGURE "$BINUTILS_SRC/configure" "${COMMON[@]}" ${CONF[@]+"${CONF[@]}"} \
      --enable-warn-rwx-segments=no --disable-gdb --disable-gdbserver --disable-sim --disable-gprof --disable-gprofng
  $MAKE -j"$JOBS" MAKEINFO=true ${LD:+LDFLAGS="$LD"}
  [ "$HOST_NAME" = web ] || $MAKE install MAKEINFO=true )

echo "== gcc"
mkdir -p gcc-obj
( cd gcc-obj
  [ -f Makefile ] || env "${tools_env[@]}" $CONFIGURE "$GCC_SRC/configure" "${COMMON[@]}" ${CONF[@]+"${CONF[@]}"} --enable-languages=c,c++ \
      --with-newlib --disable-threads --disable-tls --disable-shared --disable-libstdcxx-verbose
  $MAKE -j"$JOBS" all-gcc MAKEINFO=true ${LD:+LDFLAGS="$LD"}
  [ "$HOST_NAME" = web ] || $MAKE install-gcc MAKEINFO=true )

echo "== genzehn and luna"
mkdir -p extra
G="$SDKSRC/tools/genzehn" L="$SDKSRC/tools/luna"
case $HOST_NAME in
  macos) B="$(brew --prefix boost)"; BOOST_INC="$B/include"; BOOST_LIB=("$B/lib/libboost_program_options.a") ;;
  windows) BOOST_INC=/mingw64/include; BOOST_LIB=(-lboost_program_options-mt) ;;
  *)
    d="boost_${BOOST_VERSION//./_}"
    [ -d "$d" ] || curl -fsSL "https://archives.boost.io/release/$BOOST_VERSION/source/$d.tar.bz2" | tar xj "$d/boost" "$d/libs/program_options/src"
    BOOST_INC="$WORK/$d"; BOOST_LIB=("$WORK/$d"/libs/program_options/src/*.cpp) ;;
esac
WASM_Z=""; [ "$HOST_NAME" = web ] && WASM_Z="-sUSE_ZLIB=1"
$CXX_H -O2 -std=c++11 -I "$G/elfio-3.2" -I "$BOOST_INC" "$G/genzehn.cpp" "${BOOST_LIB[@]}" -lz $WASM_Z $LD -o "extra/genzehn$EXT"
$CC_H -O2 -DNOCRYPT -DUSE_FILE32API -I "$L" -I "$L/minizip-1.1" "$L/luna.c" "$L/minizip-1.1/zip.c" "$L/minizip-1.1/ioapi.c" "$L/DES.c" -lz $WASM_Z $LD -o "extra/luna$EXT"

echo "== package"
I="$STAGE/toolchain/install"
# Linux's own programs go.
find "${STAGE:?}" -type f ! -name '*.o' ! -name '*.a' -exec sh -c 'for f; do case "$(file -b "$f")" in ELF*x86-64*) rm -- "$f" ;; esac; done' _ {} +
rm -rf "${I:?}/bin" "${I:?}/libexec" "${I:?}/arm-none-eabi/bin"
if [ "$HOST_NAME" = web ]; then
  mkdir -p "$STAGE/wasm"
  for pair in gcc-obj/gcc/cc1:cc1 gcc-obj/gcc/cc1plus:cc1plus binutils-obj/gas/as-new:as binutils-obj/ld/ld-new:ld \
              binutils-obj/binutils/objcopy:objcopy binutils-obj/binutils/ar:ar extra/genzehn:genzehn extra/luna:luna; do
    from=${pair%%:*} to=$STAGE/wasm/${pair##*:}
    cp "$from" "$to.js"; cp "$from.wasm" "$to.wasm"
    sed -i "s|$(basename "$from")\.wasm|$(basename "$to").wasm|g" "$to.js"
  done
  rm -f "${STAGE:?}"/bin/nspire-* "${STAGE:?}"/bin/arm-*-ld.gold "${STAGE:?}"/bin/make-prg
else
  cp -R "$PREFIX/bin" "$PREFIX/libexec" "$I/"
  mkdir -p "$I/arm-none-eabi"; cp -R "$PREFIX/arm-none-eabi/bin" "$I/arm-none-eabi/"
  rm -f "${STAGE:?}/bin/genzehn"
  cp "extra/genzehn$EXT" "extra/luna$EXT" "$STAGE/bin/"
  case $HOST_NAME in
    windows|android|ios)
      $CC_H -O2 -Wall "$HERE/launcher.c" $LD -o "extra/launcher$EXT"
      for n in nspire-gcc nspire-g++ nspire-as nspire-ld nspire-tools make-prg arm-none-eabi-ld.gold; do
        rm -f "${STAGE:?}/bin/$n"; cp "extra/launcher$EXT" "$STAGE/bin/$n$EXT"
      done
      rm -f "${STAGE:?}"/bin/arm-elf-ld.gold "${STAGE:?}"/bin/arm-linux-gnueabi-ld.gold "${STAGE:?}"/bin/sdl-config ;;
  esac
  [ "$HOST_NAME" = windows ] && cp /mingw64/bin/mingw32-make.exe "$STAGE/bin/make.exe"
  [ "$HOST_NAME" = ios ] && find "$STAGE" -type f -exec sh -c 'for f; do file "$f" | grep -q "Mach-O.*executable" && codesign -f -s - "$f"; done; true' _ {} +
fi
printf 'Ndless SDK for %s, built by custom-TI-toolchains (ndless/host.sh) from https://github.com/ndless-nspire/Ndless/tree/%s\n' "$HOST_NAME" "$NDLESS_COMMIT" > "$STAGE/SOURCE.txt"
case $HOST_NAME in web) ARCH=wasm ;; android|ios) ARCH=arm64 ;; windows) ARCH=x86_64 ;; *) ARCH=$(uname -m) ;; esac

# Where the machine building can run what it built, check that a program compiles and packages.
if [ "$HOST_NAME" = macos ] || [ "$HOST_NAME" = windows ]; then
  export PATH="$STAGE/bin:$I/bin:$PATH"
  printf 'int main(void) { return 0; }\n' > t.c
  "$STAGE/bin/nspire-gcc$EXT" -Wall t.c -o t.elf
  "$STAGE/bin/genzehn$EXT" --input t.elf --output t.tns
  echo "a program compiles and packages"
fi
tar czf "$OUT/ndless-sdk-$HOST_NAME-$ARCH.tar.gz" -C "$WORK/stage" ndless-sdk
ls -la "$OUT"
