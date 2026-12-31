#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-test}
case "$mode" in
  check|test|layout|panels|memory|benchmark|release|full) ;;
  *) echo "Usage: ./qa.sh [check|test|layout|panels|memory|benchmark|release|full]" >&2; exit 2;;
esac
umask 077
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clangcache"
mkdir -p .build/qa
run=$(mktemp -d "$PWD/.build/qa/$(date -u +%Y%m%dT%H%M%SZ)-$mode.XXXXXX")
echo "Evidence $run"
exec > >(tee "$run/run.log") 2>&1
trap 'result=$?; if (( result )); then echo "Fail (exit $result)" > "$run/result"; else echo Pass > "$run/result"; fi' EXIT
echo "ECR $mode · $(date -u) · macOS $(sw_vers -productVersion) · $(uname -m)"
swift --version
git rev-parse --verify HEAD 2>/dev/null || echo "No commit yet"
git status --short 2>/dev/null || true
find Sources Tests Helper Resources Scripts QA/{Bugs,Closed,Templates,TestCases} .agents/skills docs/images \
  -type f ! -name '*.pyc' ! -name .DS_Store -exec shasum -a 256 {} + > "$run/sources.sha256"
shasum -a 256 .gitignore Package.swift build.sh test.sh qa.sh AGENTS.md README.md PRIVACY.md LICENSE \
  .github/workflows/*.yml QA/*.py QA/README.md .agents/qa-project-context.md docs/requirements.md >> "$run/sources.sha256"
python3 QA/records.py check
if [[ $mode == test || $mode == full ]]; then
  python3 -B QA/test_records.py
  ./test.sh
fi
if [[ $mode == panels || $mode == layout || $mode == memory || $mode == full ]]; then
  swift build --disable-sandbox
  bin=$(swift build --show-bin-path --disable-sandbox)
  for stage in layout panels memory; do
    if [[ $mode == "$stage" || $mode == full ]]; then
      python3 -B "QA/$stage.py" "$bin/ECR"
    fi
  done
fi
if [[ $mode == benchmark ]]; then
  swift build --scratch-path .build/benchmark -c release -Xswiftc -DDEBUG --disable-sandbox
  bin=$(swift build --scratch-path .build/benchmark -c release -Xswiftc -DDEBUG --disable-sandbox --show-bin-path)
  python3 QA/benchmark.py "$bin/ECR"
  python3 QA/benchmark.py "$bin/ECR" --prepared
fi
if [[ $mode == release || $mode == full ]]; then
  ECR_OUTPUT_DIR="$run" ./build.sh
  python3 QA/check_minimum_macos.py "$run/Engine Control Room.app"
fi
echo "Pass · $mode · automated checks only"
