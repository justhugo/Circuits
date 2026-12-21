#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -D CHECKS -module-cache-path "$PWD/.build/modules" Sources/Circuits/*.swift Tests/*.swift -o .build/checks
.build/checks "$@"
