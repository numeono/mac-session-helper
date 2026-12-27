#!/usr/bin/env python3
"""Exercise the same signed parent/child launch and shutdown boundary as the app."""
from pathlib import Path
import os
import plistlib
import shutil
import subprocess
import tempfile
import uuid

root = Path(__file__).resolve().parents[2]
os.umask(0o077)
with tempfile.TemporaryDirectory(prefix='pair-', dir=root/'build') as tmp:
    parent = Path(tmp) / 'Pair Test.app'
    child = parent / 'Contents/Helpers/Sensitive Fields AutoFill.app'
    ident = 'com.madsfeiring.tests.pair.'+uuid.uuid4().hex
    binary = Path(tmp) / 'mock'
    presentation = ['Companion', 'SessionMark', 'HelperPanel', 'HelperDialog', 'SecureEntry']
    subprocess.run(['swiftc', *(root/'Shared'/(file+'.swift') for file in presentation),root/'Sources/AutoFillController.swift',
                    root/'Tests/Companion/Launch.swift','-o',binary],check=True)
    for app, identifier in ((child, ident+'.child'),(parent,ident)):
        contents = app / 'Contents'
        (contents/'MacOS').mkdir(parents=True, exist_ok=True)
        shutil.copy2(binary, contents/'MacOS/Mock')
        info = dict(CFBundleIdentifier=identifier,CFBundleExecutable='Mock',CFBundlePackageType='APPL',
                    CFBundleVersion='1', CFBundleName='Pair Test', LSUIElement=True, LSMultipleInstancesProhibited=True,
                    TestBundleRoot=str(parent), TestParentID=ident, TestChildID=ident+'.child',
                    TestForeground=os.environ.get('TEST_FOREGROUND') == '1')
        (contents/'Info.plist').write_bytes(plistlib.dumps(info))
        subprocess.run(['codesign','--force','--sign','-','--options','runtime',app],check=True, stderr=subprocess.PIPE)
    subprocess.run(['codesign','--verify','--deep','--strict',parent],check=True)
    subprocess.run([parent/'Contents/MacOS/Mock'],check=True,timeout=20)
    if os.environ.get('TEST_FOREGROUND') != '1':
        # Keep the old mock alive through the second coordinator's launch.
        # It must not be adopted or treated as a successful new launch.
        marker = Path(tmp)/'started'
        marker.unlink()
        marker.with_suffix('.hold').touch()
        subprocess.run([parent/'Contents/MacOS/Mock','--depart'],check=True,timeout=20)
        marker.with_suffix('.hold').unlink()
        marker.unlink()
        subprocess.run([parent/'Contents/MacOS/Mock','--restarted'],check=True,timeout=20)
    # A modified embedded app cannot be started by the coordinator.
    (child/'Contents/Info.plist').write_bytes((child/'Contents/Info.plist').read_bytes()+b'\n')
    (Path(tmp)/'started').unlink()
    p = subprocess.run([parent/'Contents/MacOS/Mock'],timeout=20)
    assert p.returncode == 11 and not (Path(tmp)/'started').exists(), p.returncode
    print('PASS coordinator refuses a tampered nested app before launch')
    # A valid signature on a child with the wrong code identifier or no
    # hardened runtime is also insufficient, even if the outer seal is valid.
    for options in (['--options', 'runtime', '--identifier', ident+'.other'], []):
        subprocess.run(['codesign', '--force', '--sign', '-', *options, child],
                       check=True, stderr=subprocess.PIPE)
        subprocess.run(['codesign', '--force', '--sign', '-', '--options', 'runtime', parent],
                       check=True, stderr=subprocess.PIPE)
        subprocess.run(['codesign', '--verify', '--strict', '--deep', parent], check=True)
        p = subprocess.run([parent/'Contents/MacOS/Mock'], timeout=20)
        assert p.returncode == 11 and not (Path(tmp)/'started').exists(), p.returncode
    print('PASS coordinator verifies signed identifier and hardened runtime on both components')
