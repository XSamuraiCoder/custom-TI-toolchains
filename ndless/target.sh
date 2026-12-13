#!/bin/bash
# Builds the whole Ndless SDK on Linux, which includes everything that runs on the calculator (newlib,
# libgcc, libstdc++, libndls, libsyscalls, zlib, freetype, nspire-io). ndless/host.sh reuses those for the
# other platforms. GDB is left out.   bash ndless/target.sh dist
set -euo pipefail
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
. "$(cd "$(dirname "$0")" && pwd)/common.sh"
WORK="${WORK:-$HOME/ndless-target}"; mkdir -p "$WORK"; cd "$WORK"
fetch_ndless
SDK="$WORK/Ndless/ndless-sdk"
( cd "$SDK/toolchain"
  sed -i '/^# Section 5: GDB\./,/^echo "Cleaning up\.\.\."/{/^echo "Cleaning up/!d}' build_toolchain.sh
  PYTHON= PARALLEL="-j$(nproc)" sh build_toolchain.sh )
export PATH="$SDK/bin:$SDK/toolchain/install/bin:$PATH"
make -C "$SDK" build-libsyscalls
make -C "$SDK" build-libndls build-thirdparty build-tools build-system
printf 'int main(void) { return 0; }\n' > t.c
nspire-gcc -Wall t.c -o t.elf
genzehn --input t.elf --output t.tns
echo "a program compiles and packages"
find "${SDK:?}/toolchain/install" -type f -perm -u+x -exec sh -c 'file "$1" | grep -q "ELF 64" && strip "$1"; true' _ {} \;
rm -rf "${SDK:?}/toolchain/download" "${SDK:?}"/toolchain/build "${SDK:?}"/toolchain/build-gcc
cp "$WORK/Ndless/Mozilla-Public-License-v1.1.html" "$SDK/"
printf 'Ndless SDK for Linux x86_64, built by custom-TI-toolchains (ndless/target.sh) from https://github.com/ndless-nspire/Ndless/tree/%s\n' "$NDLESS_COMMIT" > "$SDK/SOURCE.txt"
# Windows can't unpack links to files it hasn't unpacked yet: store what they point at. The Docker wrappers go.
rm -rf "${SDK:?}/bin-docker"
tar czhf "$OUT/ndless-sdk-linux-x86_64.tar.gz" -C "$WORK/Ndless" ndless-sdk
ls -la "$OUT"
