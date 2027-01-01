"""Generate the daemon registration from the helper's actual signing identity."""
import plistlib
import re
import sys
from pathlib import Path


def configure(contents, signature):
    team = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", signature, re.M)
    if not team:
        raise ValueError("Missing fan service signing team")
    if "Authority=Developer ID Application:" in signature:
        channel = "distribution"
    elif "Authority=Apple Development:" in signature:
        channel = "development"
    else:
        raise ValueError("Unsupported fan service signing identity")

    # A registered job retains its launch constraint even across reinstall.
    # Keep the identity stable through certificate renewals and app updates.
    base = "local.zlatych.ECR.fans"
    name = f"{base}.{team[1]}.{channel}"
    directory = contents / "Library/LaunchDaemons"
    template = Path(__file__).resolve().parents[1] / "Resources" / (base + ".plist")
    daemon = plistlib.loads(template.read_bytes())
    daemon.update(Label=name, MachServices={name: True})
    # A build can reuse its output directory. Never ship a previous registration.
    previous = re.compile(re.escape(base) + r"(?:\.[A-Z0-9]{10}\.(?:development|distribution))?\.plist")
    for old in directory.iterdir():
        if previous.fullmatch(old.name):
            old.unlink()
    (directory / (name + ".plist")).write_bytes(plistlib.dumps(daemon))
    info = contents / "Info.plist"
    metadata = plistlib.loads(info.read_bytes())
    metadata.update(ECRSigningTeam=team[1], ECRFanService=name)
    info.write_bytes(plistlib.dumps(metadata))
    return name


if __name__ == "__main__":
    print(configure(Path(sys.argv[1]), sys.stdin.read()))
