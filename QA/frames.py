"""Opt-in only. Move the system pointer over synthetic ECR windows, never post system clicks."""
import subprocess
import sys
import tempfile

from agent import package_agent

if len(sys.argv) != 3 or sys.argv[2] not in ("--openings", "--move-pointer", "--direct-frames"):
    sys.exit("Usage: python3 -B QA/frames.py executable --openings|--move-pointer|--direct-frames")
opening = sys.argv[2] == "--openings"
with tempfile.TemporaryDirectory() as folder:
    binary = package_agent(folder, sys.argv[1])
    args = [binary, "--panels", "--benchmark", "--sweep", "--pointer-frames"]
    if opening:
        args.append("--opening-frames")
    direct = sys.argv[2] == "--direct-frames"
    if direct:
        args.append("--direct-frames")
    result = subprocess.run(args, stdout=subprocess.PIPE, text=True, timeout=120)
    for line in result.stdout.splitlines():
        if line.startswith("frames "):
            print(line)
    result.check_returncode()
    if opening:
        if any(f"frames reopened {module} 10 " not in result.stdout
               or f"frames trimmed {module} " not in result.stdout for module in ("sensors", "memory")):
            sys.exit("Incomplete menu presentation samples")
    else:
        screens = result.stdout.count("frames screen ")
        required = ["frames handoff passed", "frames hide and restore passed", "frames diagonal and escape passed"]
        if direct:
            required = ["frames direct callbacks passed"]
        required.extend(f"frames {ms} visits 36 " for ms in (125, 16, 42))
        if not screens or "frames complete" not in result.stdout or any(
                result.stdout.count(marker) != screens for marker in required):
            sys.exit("Incomplete pointer sweep. Check existing permissions and interference.")
