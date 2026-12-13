# Shared by cedev/web.sh and cedev/ios.sh: the versions (CE C Toolchain v15.0's) and the toolchain's own tools.
LLVM_REPO=https://github.com/CE-Programming/llvm-project.git
LLVM_COMMIT=ef28e9c54cd1333a6091ab2ffbd315b465fc5090
BINUTILS_REPO=https://github.com/CE-Programming/binutils-gdb.git
BINUTILS_COMMIT=f2b9549659daf5801b89bc641f9ec22227558319
CEDEV_TAG=v15.0
MAKE_VERSION=4.4.1
BINUTILS_TOOLS="gas/as-new:as ld/ld-new:ld binutils/objcopy:objcopy binutils/ar:ar binutils/ranlib:ranlib binutils/strip-new:strip binutils/nm-new:nm binutils/objdump:objdump binutils/size:size binutils/readelf:readelf"

fetch_commit() { # dir repo commit
  if [ "$(cat "$1.commit" 2>/dev/null)" != "$3" ]; then
    rm -rf "$1"; git init -q "$1"
    git -C "$1" fetch -q --depth 1 "$2" "$3"
    git -C "$1" checkout -q FETCH_HEAD
    echo "$3" > "$1.commit"
  fi
}

# The toolchain's sources, and its headers, libraries, examples and licence from the Linux release (none of
# which is machine code), into $1/CEdev.
fetch_cedev() { # stage
  [ -d ce-src ] || git clone -q --depth 1 -b "$CEDEV_TAG" --recurse-submodules --shallow-submodules https://github.com/CE-Programming/toolchain.git ce-src
  [ -f CEdev-Linux.tar.gz ] || curl -fsSL -o CEdev-Linux.tar.gz "https://github.com/CE-Programming/toolchain/releases/download/$CEDEV_TAG/CEdev-Linux.tar.gz"
  mkdir -p "$1/CEdev/bin" "$1/CEdev/binutils/bin"
  tar xzf CEdev-Linux.tar.gz -C "$1" CEdev/include CEdev/lib CEdev/meta
  cp -R ce-src/examples ce-src/license "$1/CEdev/" 2>/dev/null || true
}

# The five tools in the toolchain's tools/, compiled straight from their sources: their makefiles assume a
# desktop. $1 compiler, $2 output folder, $3 suffix of the output files, the rest are compiler options.
build_tools() {
  cc=$1 out=$2 ext=$3; shift 3
  t=ce-src/tools
  # One thread: WebAssembly has none to start, and the result is the same.
  sed -i.bak 's/options->threads = 4;/options->threads = 1;/' $t/convimg/src/options.c
  # The versions are C strings: the single quotes keep their double quotes through eval.
  v="-DCEDEV_VERSION='\"$CEDEV_TAG\"' -DVERSION_STRING='\"$CEDEV_TAG\"'"
  eval "$cc -O2 -std=c99 -DNDEBUG -D_DEFAULT_SOURCE -D_DARWIN_C_SOURCE ${CONFIG_FLAGS:-} $v -I$t/cedev-config/src $t/cedev-config/src/*.c \"\$@\" -o $out/cedev-config$ext"
  eval "$cc -O2 -std=c99 -DNDEBUG -D_XOPEN_SOURCE=500 -D_DARWIN_C_SOURCE $v -I$t/cedev-obj/src $t/cedev-obj/src/main.c $t/cedev-obj/src/elf_inspect.c \"\$@\" -o $out/cedev-obj$ext"
  c=$t/convbin/src
  eval "$cc -O2 -std=c89 -DNDEBUG -DLOG_BUILD_LEVEL=3 -D_LARGEFILE64_SOURCE=1 -DPRGM_NAME='\"convbin\"' $v \
    $c/main.c $c/convert.c $c/input.c $c/output.c $c/compress.c $c/extract.c $c/options.c $c/ti8x.c $c/elf.c $c/log.c \
    $c/asm/zx7_decompressor.c $c/asm/zx0_decompressor.c $c/asm/extractor.c $c/deps/miniz/miniz.c \
    $c/deps/zx/zx7/compress.c $c/deps/zx/zx7/optimize.c $c/deps/zx/zx0/compress.c $c/deps/zx/zx0/optimize.c \"\$@\" -o $out/convbin$ext"
  i=$t/convimg/src d=$t/convimg/src/deps
  srcs=$(sed -n '/^SOURCES = /,/^$/p' $t/convimg/Makefile | grep -o '\$([A-Z]*DIR)/[^ \\]*\.c' | sed "s|\$(SRCDIR)|$i|;s|\$(DEPDIR)|$d|" | tr '\n' ' ')
  srcs="$srcs $d/libyaml/src/emitter.c $d/libyaml/src/writer.c"   # the makefile leaves these to link-time optimisation to drop
  eval "$cc -O2 -std=gnu11 -DNDEBUG -DLOG_BUILD_LEVEL=3 -DPRGM_NAME='\"convimg\"' $v -DYAML_VERSION_MAJOR=1 -DYAML_VERSION_MINOR=0 \
    -DYAML_VERSION_PATCH=0 -DYAML_VERSION_STRING='\"1.0.0\"' -Wno-unknown-pragmas -I$d/libyaml/include -I$d/tinycthread/source $srcs \"\$@\" -lm -o $out/convimg$ext"
  f=$t/convfont
  eval "$cc -O2 -D_DEFAULT_SOURCE -I$f $f/convfont.c $f/parse_fnt.c $f/parse_text.c $f/serialize_font.c \"\$@\" -o $out/convfont$ext"
}
