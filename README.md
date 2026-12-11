# custom-TI-toolchains

Toolchains for TI calculators, built to run where the usual ones don't: as WebAssembly in a browser, and on
Android. They are the ones [TIde](https://github.com/XSamuraiCoder/TIde) uses.

| Folder | What it builds |
|---|---|
| `clang` | ez80-clang as WebAssembly |
| `binutils` | the assembler, linker and objcopy as WebAssembly |
| `cedev-obj` | CE C Toolchain tools as WebAssembly |
| `cedev` | the CE C Toolchain's libraries and headers (built files only) |
| `convbin` | convbin as WebAssembly |
| `spasm` | spasm-ng, an eZ80 and z80 assembler, as WebAssembly |
| `android` | the whole CE C Toolchain for Android (arm64) |

Each folder's `build.sh` says how to run it at the top; built files are in its `dist/`, with where their
sources came from in `SOURCE.txt` where there is one. The two large builds run from the Actions tab.

## Licenses

The build scripts are GPL-3.0 (see `LICENSE`). What they build keeps its own project's license, such as
Apache-2.0 with LLVM exceptions for clang, GPL-3.0 for binutils and make, and LGPL-3.0 for the CE C
Toolchain.
