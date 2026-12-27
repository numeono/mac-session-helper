"""Configure a release bundle from public metadata. No tokens or signing keys."""
import base64
from pathlib import Path
import plistlib
import re
import sys


def configure(plist, repo, public_key):
    if not re.fullmatch(r'numeono/[a-zA-Z0-9][a-zA-Z0-9._-]{0,99}', repo):
        raise ValueError('Expected an owner-controlled GitHub release repository name')
    raw = base64.b64decode(public_key, validate=True)
    if len(raw) != 32 or base64.b64encode(raw).decode() != public_key:
        raise ValueError('Invalid Ed25519 public key')
    data = plistlib.loads(plist.read_bytes())
    if data['CFBundleIdentifier'] != 'local.mads.MacSessionHelper':
        raise ValueError('Only the main helper can check for updates')
    data.update(SUFeedURL=f'https://raw.githubusercontent.com/{repo}/main/appcast.xml',
                SUPublicEDKey=public_key, SUEnableAutomaticChecks=True,
                SURequireSignedFeed=True, SUVerifyUpdateBeforeExtraction=True,
                SUAllowsAutomaticUpdates=False, SUAutomaticallyUpdate=False, SUSendProfileInfo=False)
    plist.write_bytes(plistlib.dumps(data))


if __name__ == '__main__':
    configure(Path(sys.argv[1]), sys.argv[2], sys.argv[3])
