#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"

as -I include -I .asmr/include tests/test_rejit.s -o build/test_rejit.o
ld build/test_rejit.o build/librejit.a .asmr/lib/libasmr-reuse.a -o build/test_rejit
./build/test_rejit
echo "rejit tests passed! (13/13 native JIT regex cases)"
