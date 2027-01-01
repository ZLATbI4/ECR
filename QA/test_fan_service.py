"""Exercise a signing change without registering a daemon or touching the fans."""
import plistlib
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Scripts"))
from fan_service import configure

with TemporaryDirectory() as tmp:
    contents = Path(tmp)
    directory = contents / "Library/LaunchDaemons"
    directory.mkdir(parents=True)
    base = "local.zlatych.ECR.fans"
    (directory / (base + ".plist")).touch()
    info = contents / "Info.plist"
    info.write_bytes(plistlib.dumps({"CFBundleIdentifier": "local.zlatych.ECR"}))

    def package(team, authority):
        name = configure(contents, f"Authority={authority}: Fixture\nTeamIdentifier={team}\n")
        assert name != base
        assert list(directory.iterdir()) == [directory / (name + ".plist")]
        daemon = plistlib.loads((directory / (name + ".plist")).read_bytes())
        assert daemon["MachServices"] == {name: True}
        assert daemon["Label"] == name
        metadata = plistlib.loads(info.read_bytes())
        assert metadata["ECRFanService"] == name
        assert metadata["ECRSigningTeam"] == team
        assert metadata["CFBundleIdentifier"] == "local.zlatych.ECR"
        return name

    dev = package("AAAAAAAAAA", "Apple Development")
    other = package("BBBBBBBBBB", "Apple Development")
    release = package("BBBBBBBBBB", "Developer ID Application")
    assert len({dev, other, release}) == 3
    assert package("BBBBBBBBBB", "Developer ID Application") == release
    for malformed in ("Signature=adhoc", "TeamIdentifier=AAAAAAAAAA", "TeamIdentifier=../"):
        try:
            configure(contents, malformed)
        except ValueError:
            continue
        raise AssertionError("Invalid signing identity accepted")
print("Fan registration upgrade checks passed")
