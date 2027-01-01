"""Probe a signed, synthetic release over loopback. Run after swift build."""
import functools
import http.server
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import threading

sys.path.insert(0, "Scripts")
import appcast

with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    private, public = subprocess.check_output(["swift", "-e", """
        import CryptoKit
        import Foundation
        let key = Curve25519.Signing.PrivateKey()
        print(key.rawRepresentation.base64EncodedString(), key.publicKey.rawRepresentation.base64EncodedString())
    """]).split()
    info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
    info.update(SUPublicEDKey=public.decode(), CFBundleIdentifier="local.test.ECRCheck")
    (root / "team.txt").write_text("TEST123456")
    (root / "notes.txt").write_text("Fixes & <demo>")
    image = root / f"Engine-Control-Room-{info['CFBundleShortVersionString']}-arm64.dmg"
    image.write_bytes(b"dummy")
    signer = next(Path(".build/artifacts").glob("*/Sparkle/bin/sign_update"))
    appcast.publish(root, signer, info, private)
    feed = root / "appcast.xml"
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=folder)
    with http.server.HTTPServer(("127.0.0.1", 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        info.update(CFBundleVersion="1", CFBundleShortVersionString="0.0.1", CFBundleExecutable="Probe",
                    SUFeedURL=f"http://127.0.0.1:{server.server_port}/appcast.xml")
        app = root / "Probe.app/Contents"
        probe = app / "MacOS/Probe"
        probe.parent.mkdir(parents=True)
        (app / "Info.plist").write_bytes(plistlib.dumps(info))
        subprocess.run(["swiftc", "-parse-as-library", "QA/UpdateProbe.swift", "-F", ".build/debug",
                        "-Xlinker", "-rpath", "-Xlinker", str(Path(".build/debug").resolve()),
                        "-o", probe], check=True)
        subprocess.run(["codesign", "-fs", "-", app.parent], check=True)
        subprocess.run([probe], check=True, timeout=15)
        feed.write_bytes(feed.read_bytes().replace(b"TEST123456", b"TEST123457"))
        if subprocess.run([probe], timeout=15, capture_output=True).returncode != 3:
            sys.exit("Sparkle did not reject the altered feed")
        server.shutdown()
    print("Signed update discovered and altered feed rejected")
