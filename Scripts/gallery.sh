#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clangcache"
swift build --disable-sandbox
bin=$(swift build --show-bin-path --disable-sandbox)
"$bin/ECR" --layout --gallery -AppleLanguages '(en)' -AppleLocale en_US
swift Scripts/Gallery.swift
mkdir -p docs/images
cp .build/gallery-images/{Network,Memory,Sensors,Settings,Fahrenheit,Fans,Desktop,SingleFan,Fanless,Overview,Controls}.png docs/images/
