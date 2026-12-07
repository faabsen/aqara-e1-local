#!/bin/bash
# build_tools.sh - cross-compile the camera helpers (static ARMv7) into ./bin using podman (or docker).
#   motorctl3 : /dev/mi_motor ioctl tool (pan/tilt)
#   aibus     : client for the Lumi local message bus / vidicond unix sockets
set -euo pipefail
cd "$(dirname "$0")"
ENGINE=${ENGINE:-$(command -v podman || command -v docker)}
mkdir -p bin
"$ENGINE" run --rm -v "$PWD":/w:Z -w /w debian:bookworm-slim bash -c '
  apt-get update -qq && apt-get install -y -qq gcc-arm-linux-gnueabihf >/dev/null
  for t in motorctl3 aibus; do
    arm-linux-gnueabihf-gcc -static -O2 -o bin/$t src/$t.c
    arm-linux-gnueabihf-strip bin/$t
  done
  ls -l bin/'
