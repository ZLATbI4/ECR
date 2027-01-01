"""Package isolated native checks as a menu agent with its own identity."""
import plistlib
import shutil
import subprocess
from pathlib import Path


def package_agent(folder, executable):
    bundle = Path(folder) / "ECR QA.app"
    contents = bundle / "Contents"
    (contents / "MacOS").mkdir(parents=True)
    binary = contents / "MacOS" / "ECR"
    shutil.copy2(executable, binary)
    shutil.copytree(Path(executable).parent / "Sparkle.framework",
                    contents / "Frameworks" / "Sparkle.framework", symlinks=True)
    info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
    info["CFBundleIdentifier"] += ".QA"
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", bundle], check=True)
    return binary
