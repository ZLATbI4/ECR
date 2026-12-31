"""Check teardown over 120 actions, then inspect the isolated process with leaks."""
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from agent import package_agent

def scan(pid):
    result = subprocess.run(["/usr/bin/leaks", "--groupByType", "--noContent", str(pid)],
                            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=11)
    report = result.stdout
    counts = re.search(r"(\d+) leaks for (\d+) total leaked bytes", report)
    if not counts or result.returncode not in (0, 1):
        sys.exit("Leak scan unavailable. " + report[:450])
    print(counts[0], flush=True)
    if int(counts[1]) == 0 and result.returncode == 0:
        return (0, 0, 0)
    # Compare only a precisely identified OS startup stack against this same process.
    # Any other root, extra stack, missing attribution or growing baseline fails the run.
    stacks = re.split(r"(?m)^STACK OF ", report)[1:]
    cycles = 0
    for block in stacks:
        trace = block.partition("====")[0]
        system = re.match(r"(\d+) INSTANCES? OF 'ROOT CYCLE: NSXPCConnection':", trace)
        if (not system or re.search(r"^\d+\s+(?:ECR|local\.zlatych\.ECR\.QA)\s+", trace, re.M)
                or not re.search(r"com\.apple\.AppIntents .*LNProcessInstanceRegistryClient makeXPCConnection", trace)):
            print(trace[:2200], flush=True)
            sys.exit("Review unaccounted leaks. Reproduce with allocation stacks.")
        cycles += int(system[1])
    if not cycles:
        sys.exit("Missing leak stack attribution")
    print("AppIntents startup cycles", cycles, flush=True)
    return (cycles, int(counts[1]), int(counts[2]))


def inspect_allocations(pid, count):
    heap = subprocess.check_output(["/usr/bin/heap", "-sortBySize", str(pid)],
                                   text=True, timeout=10)
    total = re.search(r"All zones: (\d+) nodes \((\d+) bytes\)", heap)
    if total:
        print(count, "heap nodes and bytes", *total.groups(), flush=True)
    for kind in ("NSKeyValueDependency", "NSKeyValueDependencyContext", "dispatch_source_t",
                 "std::__shared_ptr_pointer<CGSBacktrace"):
        match = re.search(rf"^\s*(\d+)\s+\d+\s+[\d.]+\s+{re.escape(kind)}(?:\s|\*)", heap, re.M)
        print(count, kind, match[1] if match else "unavailable", flush=True)


def check():
    endurance = "--endurance" in sys.argv[2:]
    footprint_only = "--footprint-only" in sys.argv[2:]
    if footprint_only and not endurance:
        sys.exit("Use --footprint-only with --endurance")
    environment = os.environ.copy()
    if footprint_only:
        environment.pop("MallocStackLogging", None)
        print("Footprint control without allocation stacks or leak scans")
    else:
        environment["MallocStackLogging"] = "1"
    args = ["--panels", "--memory"]
    actions = 600 if endurance else 120
    for flag in ("--long-run", "--charts-only"):
        if flag in sys.argv[2:]:
            if not endurance or "--fixed-history" not in sys.argv[2:]:
                sys.exit(f"Use {flag} with --endurance --fixed-history")
            args.append(flag)
    if "--long-run" in args:
        actions = 2400
    inspect_heap = "--inspect-heap" in sys.argv[2:]
    if inspect_heap:
        if not footprint_only:
            sys.exit("Use --inspect-heap with --endurance --footprint-only")
        args.append("--inspect-heap")
    if endurance:
        args.append("--endurance")
    if "--fixed-history" in sys.argv[2:]:
        if not endurance:
            sys.exit("Use --fixed-history with --endurance")
        args.extend(["--benchmark", "--sweep", "--fixed-history"])
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder)/"stress.log"
        binary = package_agent(folder, sys.argv[1])
        with path.open("w") as log:
            app = subprocess.Popen([binary, *args], stdout=log,
                                   env=environment, stderr=subprocess.STDOUT)
        try:
            def diagnostics():
                lines = path.read_text(errors="replace").splitlines()
                for line in lines:
                    if line.startswith(("footprint", "batch CPU ms", "expiry", "outside registrations")):
                        print(line)

            samples = []
            end = time.monotonic() + (actions * .3 + 180)
            while "memory baseline" not in path.read_text(errors="replace"):
                if app.poll() is not None or time.monotonic() > end:
                    sys.exit("Missing memory baseline")
                time.sleep(.05)
            initial = None if footprint_only else scan(app.pid)
            for count in range(30, actions + 1, 30):
                while f"checkpoint {count} hosts 3" not in path.read_text(errors="replace"):
                    if app.poll() is not None or time.monotonic() > end:
                        diagnostics()
                        print(path.read_text(errors="replace")[-1500:])
                        sys.exit(f"Missing checkpoint {count}")
                    time.sleep(.05)
                rss = int(subprocess.check_output(["/bin/ps", "-o", "rss=", "-p", str(app.pid)]))
                samples.append(rss / 1024)
                print(f"{count} actions, 3 cached hosts, RSS {samples[-1]:.2f} MiB", flush=True)
                if inspect_heap and count in (120, 360, 600, 1200, 1800, 2400):
                    inspect_allocations(app.pid, count)
            if endurance:
                while "idle hosts released" not in path.read_text(errors="replace"):
                    if app.poll() is not None or time.monotonic() > end:
                        diagnostics()
                        print(path.read_text(errors="replace")[-1500:])
                        sys.exit("Idle host release failed")
                    time.sleep(.1)
                diagnostics()
                rss = int(subprocess.check_output(["/bin/ps", "-o", "rss=", "-p", str(app.pid)]))
                print(f"After expiry RSS {rss/1024:.2f} MiB")
                if inspect_heap:
                    inspect_allocations(app.pid, "expired")
                print("Settings, detail and all three primary hosts released")
            if initial is not None:
                final = scan(app.pid)
                if any(a > b for a, b in zip(final, initial)):
                    sys.exit("Leak totals increased during exercise")
                print("No new leak roots or growth over the startup scan")
            if app.wait(timeout=15):
                sys.exit("Unexpected stress process exit")
            if endurance:
                print(f"RSS change since 120 actions {samples[-1]-samples[3]:+.2f} MiB")
            print(f"RSS change since first checkpoint {samples[-1]-samples[0]:+.2f} MiB")
        finally:
            if app.poll() is None:
                app.terminate()
                app.wait(timeout=5)

if __name__ == "__main__":
    check()
