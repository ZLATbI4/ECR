"""Compare rendered panel heights against their real AppKit scroll viewports."""
import re
import subprocess
import sys

result = subprocess.run([sys.argv[1], "--layout"], text=True, stdout=subprocess.PIPE,
                        stderr=subprocess.STDOUT, timeout=40)
print(result.stdout, end="")
result.check_returncode()
rows = re.findall(r"^layout (.+?) ([0-9.]+) ([0-9.]+)$", result.stdout, re.M)
if {row[0] for row in rows} != {"Network","Memory","Sensors","Settings","Fahrenheit","Fans","FanSetup","FanHigh","FanRules","CacheStatus","Short","ShortFans","Desktop","SingleFan","SingleSetup","Fanless"}:
    sys.exit("Missing rendered fixtures")
if set(re.findall(r"^scroll round trip (.+)$", result.stdout, re.M)) != {"ShortFans", "Short"}:
    sys.exit("Missing short-screen scroll round trip")
for name, content, viewport in rows:
    if float(viewport) <= 0 or float(content) <= 0 or (float(content) > float(viewport)) != (name in ("Short", "ShortFans")):
        sys.exit(f"Unexpected overflow state for {name}")
print("Panel heights verified, including short-screen overflow")
