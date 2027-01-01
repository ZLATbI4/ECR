#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clangcache"
python3 -B QA/test_fan_service.py
swift test --disable-sandbox
clang -Wno-multichar -fobjc-arc -I Sources/MacStats/include -framework Foundation -framework IOKit Scripts/FanTests.m -o .build/fan-tests
.build/fan-tests
