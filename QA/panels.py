"""Run the internal AppKit actions without simulating pointer input."""
import re
import subprocess
import sys
import tempfile

from agent import package_agent

with tempfile.TemporaryDirectory() as folder:
    binary = package_agent(folder, sys.argv[1])
    run = subprocess.run([binary, "--panels"], text=True, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, timeout=60)
print(run.stdout, end="")
run.check_returncode()
events = re.findall(r"^action (\d+) (\w+) time ([\d.e+-]+) seconds", run.stdout, re.M)
expected = [(str(i), m) for i in range(1, 4) for m in ("network", "memory", "sensors")]
if ([(i,m) for i,m,_ in events] != expected or run.stdout.count("after toggle false nil") != 3
        or "closed true" not in run.stdout):
    sys.exit("Incomplete panel run. Inspect the action log.")
for m in ("network","memory","sensors"):
    first, *repeat = [float(t)*1000 for _,module,t in events if module == m]
    print(f"{m} first {first:.2f} ms, repeats {min(repeat):.2f}–{max(repeat):.2f} ms")
clicks = re.findall(r"^mouse event (\w+) (open|close) (true|false)$", run.stdout, re.M)
sequence = ["network","memory","sensors","sensors","memory","network"]
if clicks != [(module, "close" if i == 3 else "open", "true") for i, module in enumerate(sequence)]:
    sys.exit("AppKit mouse event routing failed. Check the visible item and toggle sequence.")
print("Six in-process mouse events selected or dismissed the expected module")
keys = re.findall(r"^shortcut (\d) (\w+) (true|false)$", run.stdout, re.M)
modules = ["network", "memory", "sensors"]
if keys != [(str(i), name, "true") for i, name in enumerate(modules,1)] or "trimmed true" not in run.stdout:
    sys.exit("Keyboard routing, visible content or cache eviction failed.")
details = re.findall(r"^sensor detail (\w+)$", run.stdout, re.M)
if details != ["battery", "batteryMaximum", "batteryCycles", "tbattery", "fans"]:
    sys.exit("Battery chart and fan handoff failed.")
print("Battery charge, capacity, cycles, temperature and fan detail selection verified")
print("Three local shortcuts, one visible module per shortcut, idle cache eviction verified")

if run.stdout.count("system retained true") != 2:
    sys.exit("System should keep both panels visible after reset")
if "quit restored fan session" not in run.stdout:
    sys.exit("Quit skipped the simulated active fan session")
if "fan row edges and delayed dismissal passed" not in run.stdout:
    sys.exit("Fan row edges and pending dismissal were not checked")
if "preparation cancellation and active host retention passed" not in run.stdout:
    sys.exit("Superseded preparation and active retention were not checked")
