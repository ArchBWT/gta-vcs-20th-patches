#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"

# Generate minimal Win64 import libraries
llvm-dlltool -m i386:x86-64 -d kernel32.def -l kernel32.lib
llvm-dlltool -m i386:x86-64 -d user32.def -l user32.lib

CFLAGS=(
    --target=x86_64-pc-windows-msvc
    -O2
    -Wall -Wextra
    -ffreestanding
    -fno-builtin
    -mno-stack-arg-probe
    -fno-stack-protector
    -c
)

# Compile and link sensfix.asi
clang "${CFLAGS[@]}" sensfix.c -o sensfix.obj
lld-link /dll /machine:x64 /nodefaultlib /entry:DllMain \
    /subsystem:windows /out:sensfix.asi \
    sensfix.obj kernel32.lib user32.lib

# Compile and link dinput8.dll ASI loader
clang "${CFLAGS[@]}" dinput8_loader.c -o dinput8_loader.obj
lld-link /dll /machine:x64 /nodefaultlib /entry:DllMain \
    /subsystem:windows /def:dinput8.def /out:dinput8.dll \
    dinput8_loader.obj kernel32.lib

# Clean intermediate build artifacts
rm -f sensfix.obj dinput8_loader.obj kernel32.lib user32.lib sensfix.exp sensfix.lib dinput8.exp dinput8.lib

echo "Built:"
ls -lh sensfix.asi dinput8.dll
