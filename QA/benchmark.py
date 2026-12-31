"""Measure aggregate memory and internal panel timings using generated history."""
import re
import statistics
import subprocess
import sys

prepared = "--prepared" in sys.argv[2:]
print("Pre-layout before the first action" if prepared else "Direct dispatch without pointer entry")
args = [sys.argv[1], "--panels", "--benchmark"]
if prepared:
    args.append("--prepared")
result = subprocess.run(args, capture_output=True, text=True, timeout=90)
if result.returncode:
    print([s for s in result.stdout.splitlines() if s.startswith(("failure", "timing", "footprint"))][-6:])
    result.check_returncode()
for line in result.stdout.splitlines():
    if line.startswith(("footprint", "fill", "buckets", "prepare")):
        print(line)
if "buckets 601 1441 720" not in result.stdout or "footprint trimmed" not in result.stdout:
    sys.exit("Incomplete history or footprint samples")
for module in ("network", "memory", "sensors", "chart", "next"):
    pattern = rf"^timing \d+ {module} ([\d.e+-]+) seconds"
    ms = [float(s)*1000 for s in re.findall(pattern, result.stdout, re.M)]
    if len(ms) != (60 if module in ("chart", "next") else 20):
        sys.exit(f"Missing {module} samples")
    p95 = statistics.quantiles(ms[1:], n=20, method="inclusive")[18]
    print(f"{module} first {ms[0]:.2f} ms, repeated p50 {statistics.median(ms[1:]):.2f} ms p95 {p95:.2f} ms")
if not prepared:
    sweep = subprocess.run(args + ["--sweep"], capture_output=True, text=True, timeout=90)
    for line in sweep.stdout.splitlines():
        if line.startswith(("failure", "ticks", "sweep")):
            print(line)
    sweep.check_returncode()
    if "sweep complete" not in sweep.stdout:
        sys.exit("Incomplete sensor sweep")
