#!/usr/bin/env python3
"""Rehearse the bundle changes using verified copies. Never launch either app."""
import hashlib
import os
from pathlib import Path
import platform
import plistlib
import subprocess
import sys
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
HOME = Path.home()
MAIN = 'Mac Session Helper.app'
AUTOFILL = 'Sensitive Fields AutoFill.app'
AGENT = 'local.mads.MacSessionHelper.plist'


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def unpack(archive, target):
    with zipfile.ZipFile(archive) as z:
        for member in z.infolist():
            path = Path(member.filename)
            require(not path.is_absolute() and '..' not in path.parts and
                    (member.external_attr >> 16) & 0o170000 != 0o120000,
                    'Unexpected path or symlink in a local bundle archive')
    subprocess.run(['/usr/bin/ditto', '-x', '-k', archive, target], check=True)


def verify_files(directory, manifest, expected):
    found = set()
    for line in manifest.read_text().splitlines():
        digest, name = line.split('  ', 1)
        require(name in expected and name not in found, 'Unexpected checksum entry')
        file = directory / name
        require(file.is_file() and not file.is_symlink() and
                hashlib.sha256(file.read_bytes()).hexdigest() == digest,
                f'Checksum failed for {name}')
        found.add(name)
    require(found == expected, 'Incomplete checksum list')


def check_originals(copies, originals):
    for app in originals:
        subprocess.run(['/usr/bin/codesign', '--verify', '--strict', '--deep', copies / app], check=True)
        subprocess.run(['/usr/bin/diff', '-qr', HOME / 'Applications' / app, copies / app], check=True)


def rehearse(backup):
    require(backup.is_dir() and backup.stat().st_uid == os.getuid() and
            not backup.stat().st_mode & 0o077, 'Expected a private local backup directory')
    installed = HOME / 'Applications'
    bundled = (installed / MAIN / 'Contents/Helpers' / AUTOFILL).is_dir()
    require(not bundled or not os.path.lexists(installed / AUTOFILL),
            'Unexpected separate AutoFill installation alongside the combined helper')
    originals = (MAIN,) if bundled else (MAIN, AUTOFILL)
    verify_files(backup, backup / 'SHA256SUMS', {app + '.zip' for app in originals} | {'mac-session', AGENT})
    version = plistlib.loads((ROOT / 'Sources/Info.plist').read_bytes())['CFBundleShortVersionString']
    staged = ROOT / 'build/staged'
    archive = f'Mac-Session-Helper-{version}-local-{platform.machine()}.zip'
    verify_files(staged, staged / (archive + '.sha256'), {archive})
    agent = plistlib.loads((backup / AGENT).read_bytes())
    require(agent['Label'] == AGENT.removesuffix('.plist') and
            agent['ProgramArguments'] == [str(HOME / 'Applications' / MAIN / 'Contents/MacOS/MacSessionHelper')]
            and agent['RunAtLoad'] and agent['LimitLoadToSessionType'] == 'Aqua',
            'The original login service cannot launch the new app directly')
    require((HOME / 'Library/LaunchAgents' / AGENT).read_bytes() == (backup / AGENT).read_bytes() and
            (HOME / '.local/bin/mac-session').read_bytes() == (backup / 'mac-session').read_bytes()
            == (ROOT / 'mac-session').read_bytes(), 'The client or login service changed after backup')
    print('PASS archive checksums, unchanged client and launch path', flush=True)

    with tempfile.TemporaryDirectory(dir=backup, prefix='.rehearsal-') as scratch:
        root = Path(scratch)
        apps = root / 'Applications'
        candidate = root / 'candidate'
        prior = root / 'prior'
        prior.mkdir()
        for app in originals:
            unpack(backup / (app + '.zip'), apps)
        check_originals(apps, originals)
        if bundled:
            subprocess.run([sys.executable, ROOT / 'scripts/verify-bundle.py', apps / MAIN, 'local'], check=True)
        unpack(staged / archive, candidate)
        for app in originals:
            (apps / app).rename(prior / app)
        (candidate / MAIN).rename(apps / MAIN)
        subprocess.run([sys.executable, ROOT / 'scripts/verify-bundle.py', apps / MAIN, 'local'], check=True)
        info = plistlib.loads((apps / MAIN / 'Contents/Info.plist').read_bytes())
        old = plistlib.loads((prior / MAIN / 'Contents/Info.plist').read_bytes())
        require(info['CFBundleShortVersionString'] == version and
                int(info['CFBundleVersion']) > int(old['CFBundleVersion']) and
                info['CFBundleExecutable'] == 'MacSessionHelper' and not (apps / AUTOFILL).exists(),
                'Unexpected replacement layout')
        print('PASS one app with embedded AutoFill at the original launch path', flush=True)
        (apps / MAIN).rename(candidate / MAIN)
        for app in originals:
            (prior / app).rename(apps / app)
        check_originals(apps, originals)
        print('PASS original installation restored exactly in a temporary folder')


if __name__ == '__main__':
    os.umask(0o077)
    require(len(sys.argv) == 2, 'Usage: python3 scripts/rehearse-migration.py BACKUP_DIRECTORY')
    rehearse(Path(sys.argv[1]).resolve())
