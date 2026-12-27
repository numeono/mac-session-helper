#!/usr/bin/env python3
"""Loopback-only Sparkle checks. Keys, logs and fixture apps are disposable."""
from pathlib import Path
import base64
import functools
import http.server
import os
import plistlib
import shutil
import subprocess
import tempfile
import threading
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]
TEST = ROOT / 'Tests/Updater'


def run(*args, **kwargs):
    return subprocess.run([str(a) for a in args], check=True, **kwargs)


def output(*args, **kwargs):
    return run(*args, stdout=subprocess.PIPE, **kwargs).stdout.strip()


class Handler(http.server.SimpleHTTPRequestHandler):
    requests = []

    def do_GET(self):
        self.requests.append(self.path)
        return super().do_GET()

    def log_message(self, *args):
        pass


def exercise(base, sparkle):
    served = base / 'served'
    served.mkdir()
    handler = functools.partial(Handler, directory=str(served))
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    prefix = f'http://127.0.0.1:{server.server_port}/'
    log = base / 'events.log'
    driver = base / 'driver'
    startup = base / 'startup'
    run('clang', '-fobjc-arc', TEST / 'Driver.m', '-F', sparkle,
        '-framework', 'Cocoa', '-framework', 'Sparkle', '-Wl,-rpath,@executable_path/../Frameworks', '-o', driver)
    run('swiftc', '-D', 'SIGNED_UPDATES', TEST / 'Startup.swift', ROOT / 'Sources/Updates.swift',
        ROOT / 'Sources/UpdatePolicy.swift', '-F', sparkle, '-framework', 'Sparkle',
        '-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks', '-o', startup)
    # A fresh test key exists only in these processes. No production account
    # and no secret on disk, in command arguments or in terminal output.
    seed = base64.b64encode(os.urandom(32))
    public = output('swift', '-e', '''import Foundation
import CryptoKit
let data = FileHandle.standardInput.readDataToEndOfFile()
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(base64Encoded: data)!)
print(key.publicKey.rawRepresentation.base64EncodedString())''', input=seed).decode()
    identifier = 'com.madsfeiring.tests.sessionupdates.' + uuid.uuid4().hex

    def make(name, build, cancel=False, launch=False, automatic=False):
        app = base / name / 'Update Check.app'
        contents = app / 'Contents'
        (contents / 'MacOS').mkdir(parents=True)
        shutil.copy2(startup if launch else driver, contents / 'MacOS/Fixture')
        run('ditto', sparkle / 'Sparkle.framework', contents / 'Frameworks/Sparkle.framework')
        config = base / 'config.plist'
        shutil.copyfile(ROOT / 'Sources/Info.plist', config)
        run('python3', ROOT / 'scripts/configure-updates.py', config, 'numeono/test-release', public)
        info = plistlib.loads(config.read_bytes())
        assert info['SUFeedURL'] == 'https://raw.githubusercontent.com/numeono/test-release/main/appcast.xml'
        assert info['SURequireSignedFeed'] and info['SUVerifyUpdateBeforeExtraction'] and info['SUEnableAutomaticChecks']
        assert not info['SUAllowsAutomaticUpdates'] and not info['SUSendProfileInfo']
        info.update(CFBundleIdentifier=identifier + (name if launch else ''), CFBundleName='Update Check',
                    CFBundleDisplayName='Update Check', CFBundleExecutable='Fixture', CFBundleVersion=str(build),
                    CFBundleShortVersionString=f'0.{build}', TestLog=str(log), TestCancel=cancel,
                    SUFeedURL=prefix + 'appcast.xml', SUEnableAutomaticChecks=automatic,
                    NSAppTransportSecurity={'NSAllowsLocalNetworking': True})
        (contents / 'Info.plist').write_bytes(plistlib.dumps(info))
        run('codesign', '--force', '--sign', '-', app, stderr=subprocess.PIPE)
        return app

    def launch_app(app, event=None, timeout=35):
        log.write_text('')
        Handler.requests.clear()
        p = subprocess.Popen([app / 'Contents/MacOS/Fixture'])
        try:
            p.wait(timeout=timeout)
            assert p.returncode == 0, (p.returncode, log.read_text())
            if event:
                deadline = time.monotonic() + 15
                while (event not in log.read_text() and 'error:' not in log.read_text() and
                       time.monotonic() < deadline):
                    time.sleep(.1)
                assert event in log.read_text(), (event, log.read_text())
        finally:
            if p.poll() is None:
                p.terminate()
                p.wait(timeout=5)
        return log.read_text()

    try:
        new = make('new', 2)
        archive = served / 'Update-Check-0.2.zip'
        run('ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', new, archive)
        output(sparkle / 'bin/generate_appcast', '--ed-key-file', '-', '--download-url-prefix', prefix,
               '--maximum-deltas', '0', served, input=seed)
        # Rehearse the release layout separately from our localhost feed.
        packaged = base / 'packaged'
        packaged.mkdir()
        candidate = packaged / archive.name
        shutil.copy2(archive, candidate)
        output(sparkle / 'bin/generate_appcast', '--ed-key-file', '-', '--download-url-prefix',
               'https://github.com/numeono/test-release/releases/download/v0.2/',
               '--maximum-deltas', '0', packaged, input=seed)
        output(sparkle / 'bin/sign_update', '--ed-key-file', '-', '--verify',
               packaged / 'appcast.xml', input=seed)
        del seed
        run('python3', ROOT / 'scripts/verify-feed.py', packaged / 'appcast.xml', candidate,
            new / 'Contents/Info.plist', 'numeono/test-release')
        feed = served / 'appcast.xml'
        signed = feed.read_bytes()
        assert b'sparkle:edSignature' in signed and b'sparkle-signatures:' in signed, signed[-180:]
        launch_app(make('automatic', 3, launch=True, automatic=True))
        assert Handler.requests == ['/appcast.xml'], Handler.requests
        launch_app(make('disabled', 3, launch=True, automatic=False))
        assert Handler.requests == [], Handler.requests
        print('PASS production startup checks exactly once and respects disabled checks', flush=True)
        launch_app(make('current', 3), 'no-update')
        assert Handler.requests == ['/appcast.xml']
        print('PASS current version reports no update', flush=True)
        cancelled = make('cancel', 1, cancel=True)
        events = launch_app(cancelled, 'cancelled')
        assert 'downloading' not in events and Handler.requests == ['/appcast.xml']
        print('PASS dismissing an offer does not download or install', flush=True)
        old = make('installed', 1)
        feed.write_bytes(signed.replace(b'<title>', b'<title>modified-', 1))
        assert feed.read_bytes() != signed
        events = launch_app(old, 'error:')
        assert 'update-found' not in events and Handler.requests == ['/appcast.xml']
        print('PASS tampered feed rejected before offering an update', flush=True)
        feed.write_bytes(signed)
        original = archive.read_bytes()
        archive.write_bytes(original + b'tampered')
        events = launch_app(old, 'error:')
        assert 'downloading' in events and 'installing' not in events
        assert plistlib.loads((old / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '1'
        print('PASS tampered archive rejected and previous version preserved', flush=True)
        archive.write_bytes(original)
        events = launch_app(old, 'relaunched-version-2')
        assert 'installing' in events
        assert plistlib.loads((old / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '2'
        run('codesign', '--verify', '--deep', '--strict', old)
        print('PASS signed update installs and relaunches the disposable app in place', flush=True)
    finally:
        server.shutdown()
        server.server_close()
        # The host temporary directory does not contain Sparkle's defaults or
        # caches. Remove only the per-run, randomly named test domains.
        for name in (identifier, identifier + 'automatic', identifier + 'disabled'):
            subprocess.run(['/usr/bin/defaults', 'delete', name], stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL)
            cache = Path.home() / 'Library/Caches' / name
            if cache.is_dir() and not cache.is_symlink():
                shutil.rmtree(cache)


if __name__ == '__main__':
    os.umask(0o077)
    fw = Path(output(ROOT / 'scripts/prepare-sparkle.sh').decode())
    with tempfile.TemporaryDirectory(prefix='session-update-test-') as folder:
        exercise(Path(folder), fw)
