"""Check the deployment target and identity of an isolated release bundle."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys

app = Path(sys.argv[1])
contents = app / "Contents"
with (contents / "Info.plist").open("rb") as f:
    info = plistlib.load(f)
for key, expected in {"LSMinimumSystemVersion":"26.0", "CFBundleExecutable":"ECR",
                      "CFBundleIdentifier":"local.zlatych.ECR", "LSUIElement":True,
                      "CFBundleDisplayName":"Engine Control Room"}.items():
    if info.get(key) != expected:
        sys.exit(f"{key} expected {expected}, got {info.get(key)}")
service = "local.zlatych.ECR.fans"
with (contents / "Library/LaunchDaemons" / (service + ".plist")).open("rb") as f:
    daemon = plistlib.load(f)
if (daemon.get("Label") != service or daemon.get("MachServices") != {service: True}
        or daemon.get("BundleProgram") != "Contents/MacOS/ECRBoost"):
    sys.exit("Invalid fan service configuration")
for binary in ("ECR", "ECRBoost"):
    identifier = service if binary == "ECRBoost" else info["CFBundleIdentifier"]
    requirement = f'anchor apple generic and identifier "{identifier}" and certificate leaf[subject.OU] = "{info["ECRSigningTeam"]}"'
    target = contents / "MacOS" / binary if binary == "ECRBoost" else app
    subprocess.run(["codesign", "--verify", "--strict", "-R=" + requirement, str(target)], check=True)
    path = contents / "MacOS" / binary
    output = subprocess.check_output(["xcrun", "vtool", "-show-build", str(path)], text=True)
    targets = re.findall(r"\bminos\s+(\S+)", output)
    if not targets or any(target != "26.0" for target in targets):
        sys.exit(f"{binary} unexpected deployment target {targets}")
    print(f"{binary} macOS 26.0")
subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
print("Local signature and bundle metadata verified")
