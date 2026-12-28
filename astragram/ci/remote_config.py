#!/usr/bin/env python3
"""AstraGram remote settings: change what every installed build does, without a release.

The app downloads remote-config.json from the `sidestore-source` pre-release (next to the AltStore source) at launch and
when it returns to the foreground, at most once an hour; a feature switched off applies from the next launch, texts and
notices right away. The file here is the copy of record; every change is uploaded at once.

usage:
  remote_config.py show
  remote_config.py off <feature> [--min-build N] [--max-build N]   turn a feature off (for some builds)
  remote_config.py on <feature>                                     turn it back on
  remote_config.py text <key> <ru> <en>                             replace a text
  remote_config.py untext <key>                                     back to the built-in text
  remote_config.py notice <id> <ru> <en> [--title-ru T] [--title-en T] [--url U] [--min-build N] [--max-build N]
                                                                    a message shown once per id
  remote_config.py clear-notice
  remote_config.py upload                                           upload the file as it is

Features (AstraRemoteConfig.swift; only these, and only OFF — nothing that protects privacy can be switched):
  settings flags: newsTabOptIn galleryVideoNoteButton quietMentionsAndPins backgroundNotifications keepAliveInBackground
                  liquidGlassBeta musicCapsule foldersAtBottom onDeviceTranscription showObservedActivity
                  inlineCalculator springPresses wideMessages channelBadge showAstraGiftRibbon showAppStoreRestricted
  other:          bulkSave slangTranslation paidPreview
Texts: lostMedia.photo.title lostMedia.video.title lostMedia.text lostMedia.once.text bulkSave.off.title bulkSave.off.text
"""
import json, os, subprocess, sys

REPO = 'dedsec-reth0/astragram'
TAG = 'sidestore-source'
PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'remote-config.json')
FEATURES = {
    'newsTabOptIn', 'galleryVideoNoteButton', 'quietMentionsAndPins', 'backgroundNotifications', 'keepAliveInBackground',
    'liquidGlassBeta', 'musicCapsule', 'foldersAtBottom', 'onDeviceTranscription', 'showObservedActivity',
    'inlineCalculator', 'springPresses', 'wideMessages', 'channelBadge', 'showAstraGiftRibbon', 'showAppStoreRestricted',
    'bulkSave', 'slangTranslation', 'paidPreview',
}


def load():
    try:
        with open(PATH, encoding='utf-8') as f:
            return json.load(f)
    except OSError:
        return {'version': 1, 'off': {}, 'texts': {}}


def options(args):
    """--min-build/--max-build and the other --name value pairs; the rest stays positional."""
    found, rest, i = {}, [], 0
    while i < len(args):
        if args[i].startswith('--') and i + 1 < len(args):
            found[args[i][2:].replace('-', '_')] = args[i + 1]
            i += 2
        else:
            rest.append(args[i])
            i += 1
    return found, rest


def builds(found):
    out = {}
    if 'min_build' in found:
        out['minBuild'] = int(found['min_build'])
    if 'max_build' in found:
        out['maxBuild'] = int(found['max_build'])
    return out


def save_and_upload(config):
    with open(PATH, 'w', encoding='utf-8') as f:
        json.dump(config, f, ensure_ascii=False, indent=2)
        f.write('\n')
    upload()


def upload():
    gh = os.path.expanduser('~/.local/bin/gh')
    gh = gh if os.path.exists(gh) else 'gh'
    for attempt in range(3):
        if subprocess.run([gh, 'release', 'upload', TAG, PATH, '--clobber', '--repo', REPO]).returncode == 0:
            print('uploaded: https://github.com/{}/releases/download/{}/remote-config.json'.format(REPO, TAG))
            return
    sys.exit('upload failed')


def main(argv):
    if not argv or argv[0] in ('-h', '--help'):
        print(__doc__)
        return
    command, (found, rest) = argv[0], options(argv[1:])
    config = load()
    config.setdefault('off', {})
    config.setdefault('texts', {})
    if command == 'show':
        print(json.dumps(config, ensure_ascii=False, indent=2))
    elif command == 'off' and len(rest) == 1:
        if rest[0] not in FEATURES:
            sys.exit('unknown feature {} (see --help); the app ignores anything else'.format(rest[0]))
        config['off'][rest[0]] = builds(found)
        save_and_upload(config)
    elif command == 'on' and len(rest) == 1:
        config['off'].pop(rest[0], None)
        save_and_upload(config)
    elif command == 'text' and len(rest) == 3:
        config['texts'][rest[0]] = {'ru': rest[1], 'en': rest[2]}
        save_and_upload(config)
    elif command == 'untext' and len(rest) == 1:
        config['texts'].pop(rest[0], None)
        save_and_upload(config)
    elif command == 'notice' and len(rest) == 3:
        notice = {'id': rest[0], 'ru': rest[1], 'en': rest[2]}
        for key in ('title_ru', 'title_en', 'url'):
            if key in found:
                notice[key] = found[key]
        notice.update(builds(found))
        config['notice'] = notice
        save_and_upload(config)
    elif command == 'clear-notice':
        config.pop('notice', None)
        save_and_upload(config)
    elif command == 'upload':
        upload()
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main(sys.argv[1:])
