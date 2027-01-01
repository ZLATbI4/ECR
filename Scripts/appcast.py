"""Create the signed Sparkle feed after stapling the versioned image."""
import html
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from xml.etree import ElementTree as ET


def publish(folder, signer, info, key):
    version = info["CFBundleShortVersionString"]
    team = (folder / "team.txt").read_text().strip()
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        sys.exit("Invalid signing team")
    image = folder / f"Engine-Control-Room-{version}-arm64.dmg"
    url = f"https://github.com/ZLATbI4/ECR/releases/download/v{version}/{image.name}"

    def sign(*args):
        return subprocess.check_output([signer, "--ed-key-file", "-", *args], input=key).decode().strip()

    signature = sign("-p", image)
    # Reject a misconfigured production secret before publishing an unusable update.
    subprocess.run(["swift", "Scripts/VerifyUpdate.swift", image, signature, info["SUPublicEDKey"]], check=True)
    feed = folder / "appcast.xml"
    rss = ET.Element("rss", version="2.0", attrib={
        "xmlns:sparkle": "http://www.andymatuschak.org/xml-namespaces/sparkle"})
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Engine Control Room"
    ET.SubElement(channel, "sparkle:bundleIdentifier").text = info["CFBundleIdentifier"]
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = f"Engine Control Room {version}"
    ET.SubElement(item, "sparkle:version").text = info["CFBundleVersion"]
    ET.SubElement(item, "sparkle:shortVersionString").text = version
    ET.SubElement(item, "sparkle:minimumSystemVersion").text = info["LSMinimumSystemVersion"]
    ET.SubElement(item, "ecrTeam").text = team
    notes = (folder / "notes.txt").read_text()
    ET.SubElement(item, "description").text = "<p>" + html.escape(notes).replace("\n", "<br>") + "</p>"
    ET.SubElement(item, "enclosure", {
        "url": url, "length": str(image.stat().st_size), "type": "application/octet-stream",
        "sparkle:edSignature": signature})
    ET.ElementTree(rss).write(feed, encoding="utf-8", xml_declaration=True)
    sign(feed)
    sign("--verify", feed)


if __name__ == "__main__":
    secret = os.environ.pop("SPARKLE_PRIVATE_KEY").strip().encode()
    if not secret:
        sys.exit("Missing Sparkle signing key")
    publish(Path(os.environ["RUNNER_TEMP"]), sys.argv[1],
            plistlib.loads(Path("Resources/Info.plist").read_bytes()), secret)
