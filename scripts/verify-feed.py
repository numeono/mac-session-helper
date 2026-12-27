"""Check the generated GitHub feed against the exact bundle and ZIP."""
import base64
from pathlib import Path
import plistlib
import subprocess
import sys
import xml.etree.ElementTree as ET

feed, archive, plist = map(Path,sys.argv[1:4])
repo = sys.argv[4]
info = plistlib.loads(plist.read_bytes())
ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
url = f"https://github.com/{repo}/releases/download/v{info['CFBundleShortVersionString']}/{archive.name}"
items = ET.parse(feed).findall('channel/item')
if len(items) != 1 or b'<!-- sparkle-signatures:' not in feed.read_bytes():
    raise SystemExit('Require exactly one release and a signed feed')
item = items[0]
enclosure = item.find('enclosure')
if (enclosure is None or enclosure.get('url') != url or
        int(enclosure.get('length', '-1')) != archive.stat().st_size or
        item.findtext(ns+'version') != info['CFBundleVersion'] or
        item.findtext(ns+'shortVersionString') != info['CFBundleShortVersionString']):
    raise SystemExit('Incorrect release URL, size or version')
sig = enclosure.get(ns+'edSignature', '')
if len(base64.b64decode(sig, validate=True)) != 64:
    raise SystemExit('Missing archive signature')
subprocess.run(['swift', '-e', '''import CryptoKit
import Foundation
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: CommandLine.arguments[1])!)
let archive = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
guard key.isValidSignature(Data(base64Encoded: CommandLine.arguments[3])!, for: archive) else { exit(1) }
''', info['SUPublicEDKey'], str(archive), sig], check=True)
print('PASS GitHub release URL, build and archive signature match the bundle')
