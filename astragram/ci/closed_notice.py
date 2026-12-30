#!/usr/bin/env python3
"""Tells the people on AstraGram versions without the closing screen (AstraGate) that AstraGram is closed.

Those versions never ask the server whether AstraGram is open, but they read remote-config.json (remote_config.py) and show
its notice once per id. While the admin's switch is on, this puts a notice there with a new id every day; when it is off
again, the file goes back to the copy in the repository. Versions with AstraGate skip these notices (CLOSED_PREFIX). Run
hourly by .github/workflows/closed-notice.yml. An error or an unclear answer changes nothing.

usage: closed_notice.py [--dry-run]
"""
import datetime, json, os, subprocess, sys, tempfile, urllib.request

STATUS = 'https://astragram-streak-bot.dedsec-reth0.workers.dev/api/status'
REPO = 'dedsec-reth0/astragram'
TAG = 'sidestore-source'
LIVE = 'https://github.com/{}/releases/download/{}/remote-config.json'.format(REPO, TAG)
RECORD = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'remote-config.json')
CLOSED_PREFIX = 'closed-'   # known to AstraRemoteConfig on iPhone and Android


def fetch(url):
    request = urllib.request.Request(url, headers={'user-agent': 'astragram-closed-notice'})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def wanted(status, record, live, day):
    """The config to publish, or None to leave the live one alone."""
    if status.get('blocked') is True and status.get('message'):
        notice = {'id': CLOSED_PREFIX + day, 'ru': status['message'], 'en': status.get('messageEn') or status['message'],
                  'title_ru': 'AstraGram закрыт', 'title_en': 'AstraGram is closed'}
        if status.get('url'):
            notice['url'] = status['url']
        config = dict(record, notice=notice)
        return config if config != live else None
    if status.get('blocked') is False and str((live.get('notice') or {}).get('id', '')).startswith(CLOSED_PREFIX):
        return record
    return None


def main():
    with open(RECORD, encoding='utf-8') as f:
        record = json.load(f)
    config = wanted(fetch(STATUS), record, fetch(LIVE), datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d'))
    if config is None:
        print('nothing to change')
        return
    print(json.dumps(config, ensure_ascii=False, indent=2))
    if '--dry-run' in sys.argv:
        return
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, 'remote-config.json')
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(config, f, ensure_ascii=False, indent=2)
            f.write('\n')
        subprocess.run(['gh', 'release', 'upload', TAG, path, '--clobber', '--repo', REPO], check=True)


if __name__ == '__main__':
    main()
