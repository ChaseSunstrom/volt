---
title: Install
description: Build the Volt compiler and bolt from source on Linux, macOS and Windows; fix what goes wrong, upgrade and uninstall.
sidebar:
  order: 1
---

Volt is built from source, on Linux, macOS and Windows, x86-64 and arm64. There are two steps:
Cargo builds `voltc-bootstrap`, a first compiler written in Rust, and `bolt`, the build tool; bolt
then uses that compiler to build `voltc`, the real one, which is written in Volt.

You need three things, and the section for your system says how to get them:

- **Rust**, a recent stable one (1.89 or newer), from [rustup](https://rustup.rs) or your system's
  packages.
- **A C compiler**: `cc`, or the one `$CC` names (`gcc`, `clang`, even `ccache gcc`).
- **LLVM 23 and libclang**, with their C headers. voltc links libLLVM for its LLVM backend and
  libclang to read C and C++ headers. Another major version doesn't work.

## Linux

### Arch

```sh
sudo pacman -S --needed base-devel git rustup llvm clang lld
rustup default stable
```

### Debian and Ubuntu

The distribution's Rust and LLVM are usually too old, so take them from rustup and from
[LLVM's own apt repository](https://apt.llvm.org), which its script adds:

```sh
sudo apt install build-essential git curl wget lsb-release software-properties-common gnupg
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
. ~/.cargo/env
wget https://apt.llvm.org/llvm.sh && sudo bash llvm.sh 23
sudo apt install llvm-23-dev libclang-23-dev
```

On Debian 13 and later, leave out `software-properties-common`: the package is gone and the script
doesn't need it. LLVM goes in `/usr/lib/llvm-23`, beside any other version you have, and the build
finds it by itself.

### Fedora

Fedora 45 is the first with LLVM 23:

```sh
sudo dnf install git gcc cargo llvm-devel clang-devel lld
```

## macOS

You need Apple's command line tools, for `cc` and the system's headers, and
[Homebrew](https://brew.sh). On Apple silicon:

```sh
xcode-select --install                                     # once, if you don't have them
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
. ~/.cargo/env
brew install llvm lld
export LLVM_CONFIG="$(brew --prefix llvm)/bin/llvm-config"  # for this shell; only the build reads it
```

Homebrew keeps its `llvm` off your `PATH`, so that `cc` and `clang` stay Apple's: `LLVM_CONFIG` tells
the build where it is.

### Intel Macs

Homebrew has no ready-made `llvm` for Intel, so build LLVM, clang and lld yourself. It takes an hour
or more, once:

```sh
brew install cmake ninja
curl -sSfL https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.3/llvm-project-23.1.3.src.tar.xz | tar -xJ
cmake -S llvm-project-23.1.3.src/llvm -B llvm-build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$HOME/llvm" -DLLVM_ENABLE_PROJECTS="clang;lld" \
  -DLLVM_TARGETS_TO_BUILD="X86;AArch64;ARM;RISCV;WebAssembly" \
  -DLLVM_BUILD_LLVM_DYLIB=ON -DLLVM_LINK_LLVM_DYLIB=ON \
  -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_INCLUDE_TESTS=OFF
ninja -C llvm-build install
export LLVM_CONFIG="$HOME/llvm/bin/llvm-config"
```

## Windows

Install [Git for Windows](https://gitforwindows.org) and [rustup](https://rustup.rs), which offers to
install Visual Studio's C++ build tools too: accept, Rust links with them. Volt's own C compiler is
clang from [llvm-mingw](https://github.com/mstorsjo/llvm-mingw), and LLVM comes from its release page.
In **Git Bash** (every command on this page is for it, not for PowerShell):

```sh
arch=x86_64          # aarch64 on an Arm PC
curl -fLO https://github.com/mstorsjo/llvm-mingw/releases/download/20260922/llvm-mingw-20260922-ucrt-$arch.zip
/c/Windows/System32/tar.exe -xf llvm-mingw-20260922-ucrt-$arch.zip -C C:/
curl -fLO https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.3/clang+llvm-23.1.3-$arch-pc-windows-msvc.tar.xz
mkdir -p /c/llvm && tar -xf clang+llvm-23.1.3-$arch-pc-windows-msvc.tar.xz -C /c/llvm --strip-components=1

cat >> ~/.bashrc <<END
export CC=$arch-w64-mingw32-clang CXX=$arch-w64-mingw32-clang++
export LLVM_CONFIG=C:/llvm/bin/llvm-config.exe
export PATH="/c/llvm-mingw-20260922-ucrt-$arch/bin:/c/llvm/bin:\$PATH"
END
source ~/.bashrc
```

All of these stay needed after the build: `voltc run` and `voltc build` call `$CC` to link each
program and to compile C imports, and `voltc.exe` loads `LLVM-C.dll` and `libclang.dll` from `C:/llvm/bin`. llvm-mingw
comes first on `PATH` because Git Bash has DLLs of the same names, from another version. To use
voltc from PowerShell or an editor, set the same variables under *Edit environment variables for your
account*, with the paths written `C:\llvm\bin`.

## Build

The same everywhere, a few minutes in all:

```sh
git clone https://github.com/ChaseSunstrom/volt
cd volt
cargo build --release                        # target/release/voltc-bootstrap and bolt
cd voltc && ../target/release/bolt build --release && cd ..   # voltc/target/release/voltc
```

Then put both directories on your `PATH`. Run this once, in the repository, so that `$PWD` writes its
full path into the file (zsh, macOS's shell, reads `~/.zshrc` instead of `~/.bashrc`):

```sh
echo "export PATH=\"$PWD/voltc/target/release:$PWD/target/release:\$PATH\"" >> ~/.bashrc
source ~/.bashrc
```

Keep the clone: voltc and bolt run from it, and voltc uses its `std/`.

## Check it

```sh
voltc run examples/tour.volt      # the language tour: it prints what each part does
bolt new hello && cd hello && bolt run
```

Next, [write a first program](/volt/start/hello/).

## When something goes wrong

**``$LLVM_CONFIG (...) didn't answer --includedir, --libdir and --libs``**: the variable names a file
that isn't there. Find the real one (`ls /usr/lib/llvm-*/bin/llvm-config`, `brew --prefix llvm`), or
unset it.

**`llvm-c/Core.h` or `clang-c/Index.h` not found, or `cannot find -lLLVM` or `-lclang`**: LLVM isn't
installed, or only its programs are, without the development packages (`llvm-23-dev` and
`libclang-23-dev`; `llvm-devel` and `clang-devel` on Fedora), or no `llvm-config` is on your `PATH` and
LLVM isn't in the default directories. The build asks `$LLVM_CONFIG` where LLVM is, else
`llvm-config-23`, else `llvm-config`; set the first to your LLVM's.

**`unknown name 'LLVM...'`** in voltc's `lgen.volt` or `vm.volt`: the build found an LLVM older than 23,
whose headers lack that function. Install LLVM 23 and set `$LLVM_CONFIG` to its `llvm-config`;
`llvm-config --version` says which one a plain `llvm-config` is.

**`voltc: can't find the std package`**: voltc was copied away from the repository. Run it from there
(put its directory on `PATH`), or set `$VOLT_STD` to the repository's `std/`. `$VOLT_STD is ..., which
isn't a directory` means the variable is set to a place that's gone.

**`voltc: can't run cc`** (or cargo's ``linker `cc` not found``): install a C compiler, or set `$CC`
to yours. On Windows it means that Git Bash didn't read `~/.bashrc`: open a new one.

**`error while loading shared libraries: libLLVM.so...`** (macOS: `Library not loaded`): LLVM was
removed or upgraded since voltc was built, which links the one it found then. Install LLVM 23 again if
it's gone, and [build voltc again](#upgrade). On Windows, `voltc.exe` stopping at once with a message
about a missing DLL, or with exit code -1073741515 and no message, means `C:\llvm\bin` isn't on `PATH`.

**`voltc: command not found`**: the `PATH` line isn't in the file your shell reads, or this terminal is
older than it. `ls voltc/target/release/voltc` in the repository says whether the build finished.

**`couldn't run ld.lld` or `couldn't run wasm-ld`**: only [bare metal](/volt/voltc/bare-metal/) and
WebAssembly builds need lld. On Debian and Ubuntu it's in `/usr/lib/llvm-23/bin`, which isn't on your
`PATH`.

## Upgrade

Pull, and build both again:

```sh
cd volt && git pull
cargo build --release
cd voltc && VOLTC=../target/release/voltc-bootstrap ../target/release/bolt build --release && cd ..
```

`VOLTC` makes bolt use the new bootstrap compiler. Without it, bolt would take the `voltc` on your
`PATH`, the old one, which may not know what the new sources use (and which Windows doesn't let a build
replace while it runs).

## Uninstall

Delete the repository and the line you added to `~/.bashrc` (or `~/.zshrc`). Two caches are left:
`~/.cache/bolt`, with git dependencies, and `~/.cache/volt` (`%LOCALAPPDATA%\volt` on Windows), with
what imports of other languages built.

## How the tools find each other

voltc finds the standard library by itself: a `std/` directory next to it or up to three levels above
(the repository's, from `voltc/target/release/`), or `../lib/volt/std`, for a voltc installed in a
`bin` directory. `$VOLT_STD` or `--std DIR` picks another. bolt runs `$VOLTC` when it's set, then a
`voltc` next to itself or on your `PATH`, then `voltc-bootstrap`.

## Running the tests

`cargo test` runs the whole suite, which takes a while: the golden programs, bolt, interop, the
website's code. The interop tests use the other languages' own tools, and skip those that are missing:
`zig`, `go`, `node`, a JDK 22 or later, `dotnet`, `lua` 5.4, `dart`, `swiftc`, `kotlinc-native` and
`ruby`. Three aren't optional: `c++` (g++ 14 or newer, or clang++; or set `$CXX`), `rustc` and
`python3`. [Testing](/volt/internals/testing/) has more.
