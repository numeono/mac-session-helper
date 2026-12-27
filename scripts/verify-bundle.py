"""Verify both signed executables without opening the installed helper."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys


def check(ok, message):
    if not ok:
        raise SystemExit('Bundle check failed. ' + message)


def run(*args):
    return subprocess.run([str(a) for a in args], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          check=True, text=True).stdout


def verify(app, expected_id):
    check(app.is_dir() and not app.is_symlink(), 'Missing bundle or unexpected symlink')
    run('codesign', '--verify', '--strict', '--deep', app)
    signing = run('codesign', '-d', '--verbose=4', app)
    check(re.search(r'flags=0x[0-9a-fA-F]+\([^)]*\bruntime\b', signing) and f'Identifier={expected_id}\n' in signing, 'Signature or hardened runtime')
    info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
    check(info['CFBundleIdentifier'] == expected_id and info['LSUIElement'] and
          info['LSMultipleInstancesProhibited'], 'Unexpected launch settings')
    check(not any(key in info for key in ('CFBundleURLTypes', 'CFBundleDocumentTypes', 'NSServices',
                                              'NSAppleEventsUsageDescription', 'DYLD_INSERT_LIBRARIES',
                                              'LSEnvironment')), 'Unexpected input channel or environment')
    check(not (app/'Contents/PlugIns').exists(), 'Unexpected extension included')
    entitlement_data = subprocess.run(['codesign', '-d', '--entitlements', '-', str(app)],
                                    check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout
    check(not entitlement_data or not plistlib.loads(entitlement_data),
          'Unexpected entitlements on the coordinator or AutoFill executable')
    binary = app/'Contents/MacOS'/info['CFBundleExecutable']
    return info, run('otool', '-L', binary), signing


def main(bundle, channel):
    app = Path(bundle)
    main, linked, signing = verify(app, 'local.mads.MacSessionHelper')
    child = app/'Contents/Helpers/Sensitive Fields AutoFill.app'
    inner, embedded, child_signing = verify(child, 'com.madsfeiring.sensitivefields.mac-autofill')
    check('Sparkle.framework' not in embedded and 'ServiceManagement.framework' not in embedded
          and not any(key.startswith('SU') for key in inner), 'AutoFill has unexpected startup or update dependencies')
    check('CFBundleShortVersionString' in main and int(main['CFBundleVersion']) > 7, 'Version must increase')
    if int(main['CFBundleVersion']) >= 10:
        for bundle, info in ((app, main), (child, inner)):
            check(info.get('CFBundleIconFile') == 'AppIcon', 'Missing application icon declaration')
            icon = bundle/'Contents/Resources/AppIcon.icns'
            check(icon.is_file() and not icon.is_symlink() and icon.read_bytes()[:4] == b'icns',
                  'Missing or invalid application icon')
        check((app/'Contents/Resources/AppIcon.icns').read_bytes() ==
              (child/'Contents/Resources/AppIcon.icns').read_bytes(), 'Icons disagree')
    if channel == 'local':
        check('Sparkle.framework' not in linked and not (app/'Contents/Frameworks').exists()
              and not any(key.startswith('SU') for key in main),
              'Local staging must stay disconnected')
    elif channel == 'release':
        check('Sparkle.framework' in linked and main.get('SUEnableAutomaticChecks') and
              main.get('SURequireSignedFeed') and main.get('SUVerifyUpdateBeforeExtraction') and
              main.get('SUAutomaticallyUpdate') is False and main.get('SUAllowsAutomaticUpdates') is False and
              main.get('SUSendProfileInfo') is False and main.get('SUPublicEDKey') and
              re.fullmatch(r'https://raw\.githubusercontent\.com/numeono/[\w.-]+/main/appcast\.xml',
                           main.get('SUFeedURL', '')), 'Release update policy')
        framework = app/'Contents/Frameworks/Sparkle.framework'
        teams = [re.search(r'^TeamIdentifier=([A-Z0-9]{10})$', x, re.M)
                 for x in (signing, child_signing, run('codesign','-d','--verbose=4',framework))]
        check(all(teams) and len({team.group(1) for team in teams}) == 1, 'Signing teams must match')
        check(all('Authority=Developer ID Application:' in value for value in (signing, child_signing)),
              'Distributable archives require Developer ID Application signatures')
    else:
        raise SystemExit('Specify local or release')
    print(f"PASS {channel} Mac Session Helper {main['CFBundleShortVersionString']} / AutoFill "
          f"{inner['CFBundleShortVersionString']}, nested signatures, hardened runtime and separation")


if __name__ == '__main__':
    main(*sys.argv[1:])
