"""Compare six or twenty complete host rebuilds in one optimized, isolated process."""
import argparse
import subprocess
import sys
import tempfile

from agent import package_agent
from memory import inspect_allocations


def inspect(binary, long_run):
    args = ["--panels", "--benchmark", "--sweep", "--memory", "--fixed-history", "--endurance", "--cycles"]
    total = 600 if long_run else 180
    if long_run:
        args.append("--long-run")
    with subprocess.Popen([binary, *args], stdout=subprocess.PIPE, text=True) as app:
        count = 0
        releases = []
        try:
            for line in app.stdout:
                if line.startswith(("checkpoint", "footprint", "rebuilt", "batch CPU", "outside registrations")):
                    print(line, end="", flush=True)
                if line.startswith("checkpoint "):
                    count = int(line.split()[1])
                if line.startswith("footprint released "):
                    releases.append(count)
                    if count in (30, 90, 180, 390, 600):
                        inspect_allocations(app.pid, count)
            if app.wait(timeout=10) or releases != list(range(30, total + 1, 30)):
                sys.exit("Incomplete panel release cycles")
        finally:
            if app.poll() is None:
                app.terminate()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("binary")
    parser.add_argument("--long-run", action="store_true")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory() as folder:
        inspect(package_agent(folder, options.binary), options.long_run)
