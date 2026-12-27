"""Synthetic enrollment and rollback under different ad hoc builds at the same path."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import uuid

root = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as scratch:
    folder = Path(scratch)
    ref = str(uuid.uuid4())
    for name, flags in [('original', []), ('changed', ['-D', 'SECOND_BUILD'])]:
        binary = folder / name
        subprocess.run(['swiftc', '-suppress-warnings', *flags, root / 'Shared/Vault.swift',
                        root / 'Tests/Vault/Enrollment.swift', '-o', binary], check=True)
        subprocess.run(['codesign', '--force', '--sign', '-', '--options', 'runtime',
                        '--identifier', 'org.example.session-helper.enrollment', binary],
                       check=True, stderr=subprocess.PIPE)

    def exercise(name, action):
        # New inode on each replacement so signature caches see the new build.
        temporary = folder / 'new'
        shutil.copy2(folder / name, temporary)
        os.replace(temporary, folder / 'fixture')
        subprocess.run([folder / 'fixture', action, ref], timeout=15, check=True)

    try:
        exercise('original', 'create')
        exercise('changed', 'check')
        exercise('original', 'restore')
    finally:
        exercise('original', 'clean')
