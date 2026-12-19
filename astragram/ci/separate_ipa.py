#!/usr/bin/env python3
"""Make the AstraGram IPA that installs next to the official Telegram.

usage: separate_ipa.py SOURCE.ipa TARGET.ipa   (macOS: needs codesign)

The normal IPA keeps Telegram's bundle ID, so iOS will not install it while the official Telegram is on the phone. It
has to stay that way: the people who already use AstraGram get their updates, login and saved messages under that ID.
This is the same build under AstraGram's own ID. The app reads its ID at runtime (app group, keychain, background
tasks), so only the Info.plists and the entitlements change. `AstraSeparateID` in the Info.plist tells the updater
which of the two files to offer; it survives a signer that changes the bundle ID again.
"""
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile

OLD_ID = 'ph.telegra.Telegraph'
NEW_ID = 'com.astragram.ios'
MARKER = 'AstraSeparateID'
# Belong to Telegram's own App ID; no one else's certificate can have them.
DROPPED_ENTITLEMENTS = ['com.apple.developer.in-app-payments', 'com.apple.developer.associated-domains']


def renamed(value):
    if isinstance(value, str):
        return value.replace(OLD_ID, NEW_ID)
    if isinstance(value, list):
        return [renamed(item) for item in value]
    if isinstance(value, dict):
        return {key: renamed(item) for key, item in value.items()}
    return value


def patch_bundle(path, main):
    info_path = os.path.join(path, 'Info.plist')
    with open(info_path, 'rb') as f:
        info = renamed(plistlib.load(f))
    if main:
        info[MARKER] = True
    with open(info_path, 'wb') as f:
        plistlib.dump(info, f, fmt=plistlib.FMT_BINARY)
    # Issued for the old ID; every signer puts its own here.
    profile = os.path.join(path, 'embedded.mobileprovision')
    if os.path.exists(profile):
        os.remove(profile)
    data = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', path], capture_output=True, check=True).stdout
    entitlements = renamed(plistlib.loads(data)) if data.strip() else {}
    for key in DROPPED_ENTITLEMENTS:
        entitlements.pop(key, None)
    with tempfile.NamedTemporaryFile(suffix='.plist') as f:
        plistlib.dump(entitlements, f)
        f.flush()
        subprocess.run(['codesign', '-f', '-s', '-', '--entitlements', f.name, '--generate-entitlement-der', path], check=True, capture_output=True)


def make_separate(source, target):
    workdir = tempfile.mkdtemp()
    try:
        subprocess.run(['unzip', '-q', source, '-d', workdir], check=True)
        payload = os.path.join(workdir, 'Payload')
        app = os.path.join(payload, next(n for n in os.listdir(payload) if n.endswith('.app')))
        plugins = os.path.join(app, 'PlugIns')
        for name in sorted(os.listdir(plugins)) if os.path.isdir(plugins) else []:
            patch_bundle(os.path.join(plugins, name), False)
        patch_bundle(app, True)
        with open(os.path.join(app, 'Info.plist'), 'rb') as f:
            if plistlib.load(f)['CFBundleIdentifier'] != NEW_ID:
                raise SystemExit('the bundle ID did not change')
        target = os.path.abspath(target)
        if os.path.exists(target):
            os.remove(target)
        subprocess.run(['zip', '-qry', '-X', target, '.'], cwd=workdir, check=True)
    finally:
        shutil.rmtree(workdir, ignore_errors=True)


if __name__ == '__main__':
    make_separate(sys.argv[1], sys.argv[2])
