#!/usr/bin/env python3
"""Publish a built IPA as a GitHub release and add it to the AltStore source.

usage: publish_release.py IPA VERSION BUILD_NUMBER
       publish_release.py --refresh-source [--notes BUILD_NUMBER FILE]
       publish_release.py --set-notes BUILD_NUMBER FILE   (the release text and the source's text of that build)
(GH_TOKEN and GITHUB_REPOSITORY in the environment)

The IPA has no API credentials in it (every user enters their own in the app), so it can be public.

* The release `v<VERSION>-<BUILD_NUMBER>` gets the IPA; it becomes the latest release, which the app checks for updates.
* The AltStore/SideStore source (source.json) lives as an asset of the pre-release `sidestore-source`, so its URL never
  changes: https://github.com/<repo>/releases/download/sidestore-source/source.json
  AltStore shows "Update" when the source lists a newer build than the installed one.
* The PlayCover source (Mac, Apple Silicon) is written next to it every time: playcover.json (the newest build) and
  playcover-itunes.json (icon and description, shaped like an iTunes lookup answer).
* What a build brings is written in astragram/WHATSNEW.md; the release and the source show only its lines that the
  latest release does not have yet, so an update never repeats what came before.
* The source lists every released build, newest first, so AltStore can offer any of them. The list is read from
  the releases themselves each time, so it cannot lose a build.
* `--refresh-source` writes the source again (after its look or texts change), and `--notes` puts the text of
  FILE on one of its versions.
"""
import datetime
import json
import os
import shutil
import subprocess
import sys
import re
import tempfile
import zipfile

import separate_ipa

SOURCE_TAG = 'sidestore-source'
# The same builds under AstraGram's own bundle ID, which install next to the official Telegram (separate_ipa.py). They
# are assets of one pre-release of their own and never of a build's release: installed apps up to 1.0.70 take any .ipa
# there that does not end in -full.ipa as their update, and this one would open as a second, empty app.
SEPARATE_TAG = 'separate'
SOURCE_IDENTIFIER = 'com.github.dedsec-reth0.ayugram'
# The PlayCover source (Mac with Apple Silicon) is a sibling asset of the same pre-release, so its URL never changes
# either: https://github.com/<repo>/releases/download/sidestore-source/playcover.json
# PlayCover 3.1.0 decodes {name, data}; its development branch also requires `id`, a fixed UUID: unknown keys are
# ignored by both, so the file carries all three.
PLAYCOVER_FILE = 'playcover.json'
PLAYCOVER_ITUNES_FILE = 'playcover-itunes.json'
PLAYCOVER_SOURCE_ID = 'F7972324-9142-4336-8928-EAAFB7FB04EE'
BUNDLE_ID = 'ph.telegra.Telegraph'
MAX_NEWS = 5
# The version people see: 1.0.1, 1.0.2, ... one step per build after MARKETING_BASE, shown via `marketingVersion`.
# Classic AltStore/AltServer decides "update available" by the `version` string, so every build must ship a distinct
# one: CFBundleShortVersionString and the source's `version` are both "13.2.<build>" (see Telegram/BUILD VersionInfoPlist
# and release_versions below). A constant "13.2" made every build look identical and no update was ever offered. The
# same marketing base is in AstraGramSettingsController.swift.
MARKETING_PREFIX = '1.0'
MARKETING_BASE = 103783


def marketing_version(build):
    number = int(build) - MARKETING_BASE
    if number <= 0:
        return '{}.0 ({})'.format(MARKETING_PREFIX, build)
    return '{}.{}'.format(MARKETING_PREFIX, number)
TINT_COLOR = '#7C4DFF'
WHATSNEW_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'WHATSNEW.md')
# What older builds brought, by build number: the text AltStore shows for a build in the list of versions.
VERSION_NOTES_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'version_notes.json')

APP_SUBTITLE = 'Telegram с режимом призрака и удалёнными сообщениями'
APP_DESCRIPTION = '''Telegram для iPhone с режимом призрака и сохранением удалённых сообщений. Всё включается отдельно в Настройки → AstraGram.

РЕЖИМ ПРИЗРАКА
Не отправлять «в сети», прочтение и «печатает», не отмечать просмотр историй и прослушивание голосовых.

ИСТОРИЯ СООБЩЕНИЙ
Удалённые сообщения остаются в чате с меткой, у изменённых есть история правок, одноразовые медиа не сгорают.

ЧАТЫ
Фильтры по словам, закладки, шаблоны, уведомления по словам, без рекламы в каналах и историй над чатами.

AI И ПЛАГИНЫ
AI через любой OpenAI-совместимый API со своим ключом и плагины на JavaScript.

ВИД
Материал стекла, пружинящие нажатия, монохромное оформление, вкладки по выбору.

ПЕРВЫЙ ЗАПУСК
Введите свои API ID и API Hash с my.telegram.org: в сборке ключей нет.

Неофициальный клиент. Push-уведомления при закрытом приложении не приходят.'''
SEPARATE_NAME = 'AstraGram рядом с Telegram'
SEPARATE_SUBTITLE = 'Ставится, не удаляя обычный Telegram'
SEPARATE_DESCRIPTION = '''Та же сборка AstraGram, но со своим ID приложения: обычный Telegram удалять не нужно.

Уже пользуетесь AstraGram? Обновляйте запись «AstraGram»: эта версия ставится отдельным приложением, в неё нужно войти заново, а сохранённые сообщения и настройки остаются в прежней.

''' + APP_DESCRIPTION
SEPARATE_NOTES = '''AstraGram со своим ID приложения: ставится рядом с обычным Telegram, удалять его не нужно. Берите файл с самым большим номером сборки.

- `…-separate.ipa` — бесплатный Apple ID, без расширений, нужен 1 App ID
- `…-separate-full.ipa` — платный аккаунт разработчика, все расширения, нужно 7 App ID

Если AstraGram у вас уже стоит, это будет второе приложение: в него нужно войти заново. Чтобы просто обновиться, берите файл из [последнего релиза](https://github.com/dedsec-reth0/astragram/releases/latest).'''
SOURCE_DESCRIPTION = '''Сборки AstraGram для iOS: Telegram с режимом призрака, сохранением удалённых сообщений и плагинами.

Каждая сборка выходит здесь сразу после GitHub Actions. В ней нет ключей Telegram API: при первом запуске введите свои с my.telegram.org.'''


def gh(*args, check=True):
    result = subprocess.run(['gh'] + list(args), capture_output=True, text=True, encoding='utf-8', errors='replace')
    if check and result.returncode != 0:
        # The output is captured, so a failure would otherwise not say why.
        sys.stderr.write(result.stderr)
        result.check_returncode()
    return result


def strip_extensions(source_path, target_path):
    """Copy the IPA without its app extensions (PlugIns, Watch).

    A free Apple ID may register 10 App IDs a week, and every extension takes one: the full IPA needs 7, so AltStore
    often fails with "no App IDs available". Without extensions the app needs one App ID, and signing is much faster.
    AltStore signs the app again anyway, so the stale code signature does not matter.
    """
    pattern = re.compile(r'^Payload/[^/]+\.app/(PlugIns|Watch)/')
    with zipfile.ZipFile(source_path) as source, zipfile.ZipFile(target_path, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as target:
        for info in source.infolist():
            if pattern.match(info.filename):
                continue
            target.writestr(info, source.read(info.filename), compress_type=info.compress_type, compresslevel=9)


def read_notes(path, fallback):
    """What the build brings: the text of WHATSNEW.md, or the commit title when there is none."""
    try:
        with open(path, encoding='utf-8') as f:
            text = f.read().strip()
    except OSError:
        text = ''
    return text or fallback


def only_new(notes, repo):
    """The lines of `notes` that no recent published release has yet: WHATSNEW.md keeps growing, and an
    update shows only what this build adds. Empty when every line is already published."""
    # Every recent release, not only the latest: a release whose notes were cut down must not bring old lines back.
    result = gh('api', 'repos/{}/releases?per_page=30'.format(repo), '--jq', '.[].body', check=False)
    if result.returncode != 0:
        return notes
    published = {line.strip() for line in result.stdout.replace('\r\n', '\n').split('\n') if line.strip()}
    lines = [line for line in notes.split('\n') if line.strip() and line.strip() not in published]
    return '\n'.join(lines).strip()


def load_source(repo, workdir):
    """The versions and the news of the published source, if there is one."""
    if gh('release', 'download', SOURCE_TAG, '--repo', repo, '--pattern', 'source.json', '--dir', workdir, check=False).returncode != 0:
        return [], []
    path = os.path.join(workdir, 'source.json')
    try:
        with open(path, encoding='utf-8') as f:
            source = json.load(f)
        versions = source['apps'][0]['versions']
        news = source.get('news') or []
    except (OSError, ValueError, KeyError, IndexError):
        versions, news = [], []
    os.remove(path)
    return versions, news


def release_versions(repo, known):
    """Every released build, newest first: what the releases hold, with the texts the source already has."""
    result = gh('api', 'repos/{}/releases?per_page=100'.format(repo), '--paginate', '--jq', '.[] | tojson')
    releases = [json.loads(line) for line in result.stdout.splitlines() if line.strip()]
    texts = {v.get('buildVersion'): v for v in known}
    try:
        with open(VERSION_NOTES_PATH, encoding='utf-8') as f:
            notes = json.load(f)
    except (OSError, ValueError):
        notes = {}
    versions = []
    for release in releases:
        match = re.match(r'^v(.+)-(\d+)$', release.get('tag_name') or '')
        if not match or release.get('draft'):
            continue
        version, build = match.group(1), match.group(2)
        ipas = [a for a in release.get('assets') or [] if a['name'].endswith('.ipa')]
        light = [a for a in ipas if not a['name'].endswith('-full.ipa')]
        if not light:
            continue
        asset = light[0]
        previous = texts.get(build) or {}
        description = notes.get(build) or previous.get('localizedDescription')
        if not description:
            # The first paragraph of the release text is what the build brought.
            description = (release.get('body') or '').replace('\r\n', '\n').split('\n\n')[0].strip()
            if len(ipas) == 1:
                description += '\n\nЭта сборка с расширениями приложения: ей нужно 7 App ID.'
        versions.append({
            # Must equal the IPA's CFBundleShortVersionString (version.build, e.g. 13.2.103825). Classic AltStore
            # compares this string to the installed app's to decide whether an update is available; a constant "13.2"
            # for every build is why no update was ever shown. See Telegram/BUILD VersionInfoPlist.
            'version': '{}.{}'.format(version, build),
            'buildVersion': build,
            'marketingVersion': marketing_version(build),
            'date': previous.get('date') or release.get('published_at'),
            'localizedDescription': description,
            'downloadURL': asset['browser_download_url'],
            'size': asset['size'],
            'minOSVersion': '15.0',
        })
    versions.sort(key=lambda v: int(v['buildVersion']), reverse=True)
    return versions


def separate_name(version, build, full=False):
    # AstraUpdateChecker.swift builds the same name.
    return 'AstraGram-{}-{}-separate{}.ipa'.format(version, build, '-full' if full else '')


def separate_versions(repo, versions):
    """The builds of `versions` that have an IPA with AstraGram's own bundle ID, pointing at it."""
    result = gh('api', 'repos/{}/releases/tags/{}'.format(repo, SEPARATE_TAG), check=False)
    if result.returncode != 0:
        return []
    assets = {a['name']: a for a in json.loads(result.stdout).get('assets') or []}
    found = []
    for version in versions:
        build = version['buildVersion']
        asset = next((a for name, a in assets.items() if name.endswith('-{}-separate.ipa'.format(build))), None)
        if asset:
            found.append(dict(version, downloadURL=asset['browser_download_url'], size=asset['size']))
    return found


def publish_separate(repo, ipa, version, build):
    """Uploads the build's IPAs with AstraGram's own bundle ID. Before the release, so no update offer comes first."""
    workdir = tempfile.mkdtemp()
    full = os.path.join(workdir, separate_name(version, build, full=True))
    light = os.path.join(workdir, separate_name(version, build))
    separate_ipa.make_separate(ipa, full)
    strip_extensions(full, light)
    if gh('release', 'view', SEPARATE_TAG, '--repo', repo, check=False).returncode != 0:
        gh('release', 'create', SEPARATE_TAG, '--repo', repo, '--title', 'AstraGram рядом с Telegram', '--prerelease', '--notes', SEPARATE_NOTES)
    gh('release', 'upload', SEPARATE_TAG, light, full, '--repo', repo, '--clobber')
    print('separate IPAs uploaded')


def write_source(repo, workdir, versions, news):
    raw = 'https://raw.githubusercontent.com/{}/master'.format(repo)
    source_url = 'https://github.com/{}/releases/download/{}/source.json'.format(repo, SOURCE_TAG)
    icon_url = raw + '/astragram/assets/icon.png'
    art_url = raw + '/astragram/assets/altstore'
    header_url = art_url + '/header.png'
    news_image_url = art_url + '/news.png'
    # The feature cards of the app page, 9:19.5 like an iPhone screenshot.
    screenshots = ['{}/card-{}.jpg'.format(art_url, n) for n in range(1, 6)]

    # The news shows the latest build.
    if versions:
        latest = versions[0]
        identifier = 'build-{}'.format(latest['buildVersion'])
        news = [item for item in news if item.get('identifier') not in (identifier, 'welcome')]
        # A caption is one sentence: the first line of what the build brought.
        caption = (latest.get('localizedDescription') or '').split(chr(10))[0].lstrip('• ').strip()
        news.insert(0, {
            'title': 'AstraGram {} Alpha'.format(marketing_version(latest['buildVersion'])),
            'identifier': identifier,
            'caption': caption,
            'date': latest['date'],
            'tintColor': '#4C1D95',
            'notify': False,
            'appID': BUNDLE_ID,
        })
        news = news[:MAX_NEWS - 1]
        # An older build's item follows that build's text, which --set-notes may have replaced.
        descriptions = {'build-{}'.format(v['buildVersion']): v.get('localizedDescription') or '' for v in versions}
        for item in news:
            item.pop('imageURL', None)
            item['tintColor'] = '#4C1D95'
            text = descriptions.get(item.get('identifier'))
            if text:
                item['caption'] = text.split(chr(10))[0].lstrip('• ').strip()
        # The oldest item: what the app is and what the first launch asks for.
        news.append({
            'title': 'Добро пожаловать в AstraGram',
            'identifier': 'welcome',
            'caption': 'При первом запуске введите свои API ID и API Hash с my.telegram.org.',
            'date': versions[-1]['date'],
            'tintColor': '#1E1B4B',
            'imageURL': news_image_url,
            'notify': False,
            'appID': BUNDLE_ID,
        })

    source = {
        'name': 'AstraGram для iOS',
        # The identifier a source was first published under; AltStore knows the source by it.
        'identifier': SOURCE_IDENTIFIER,
        'subtitle': 'Режим призрака, удалённые сообщения, плагины',
        'description': SOURCE_DESCRIPTION,
        'iconURL': icon_url,
        'headerURL': header_url,
        'website': 'https://github.com/{}'.format(repo),
        'sourceURL': source_url,
        'tintColor': TINT_COLOR,
        'featuredApps': [BUNDLE_ID],
        'apps': [{
            'name': 'AstraGram',
            'bundleIdentifier': BUNDLE_ID,
            'developerName': 'AstraGram для iOS',
            'subtitle': APP_SUBTITLE,
            'localizedDescription': APP_DESCRIPTION,
            'iconURL': icon_url,
            'tintColor': TINT_COLOR,
            'category': 'social',
            'screenshots': screenshots,
            'versions': versions,
            'appPermissions': {'entitlements': [], 'privacy': {}},
        }],
        'news': news,
    }
    separate = separate_versions(repo, versions)
    if separate:
        # Second, so that apps[0] stays the app whose versions and texts load_source reads back.
        source['apps'].append(dict(source['apps'][0], name=SEPARATE_NAME, bundleIdentifier=separate_ipa.NEW_ID, subtitle=SEPARATE_SUBTITLE, localizedDescription=SEPARATE_DESCRIPTION, versions=separate))
        source['featuredApps'].append(separate_ipa.NEW_ID)
    path = os.path.join(workdir, 'source.json')
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(source, f, ensure_ascii=False, indent=2)
    gh('release', 'upload', SOURCE_TAG, path, '--repo', repo, '--clobber')
    print('source updated:', source_url)
    playcover_url = write_playcover_source(repo, workdir, versions)
    notes = 'Источник AstraGram для AltStore и SideStore. Добавьте этот адрес в **Browse → Sources → +**:\n\n```\n{}\n```\n'.format(source_url)
    if playcover_url:
        notes += '\nНа Mac с Apple Silicon — источник для [PlayCover](https://playcover.io): **Settings → IPA Sources → +** (или **IPA Library → Add Source**):\n\n```\n{}\n```\n'.format(playcover_url)
    notes += '\nФайлы обновляются сами после каждой сборки.'
    gh('release', 'edit', SOURCE_TAG, '--repo', repo, '--title', 'Источники AltStore и PlayCover', '--notes', notes, check=False)


def release_asset(repo, download_url):
    """The asset named by a release download URL: {url, size, sha256}, or None. PlayCover checks the download
    against the SHA-256 (GitHub keeps it as the asset's `digest`)."""
    match = re.match(r'^https://github\.com/[^/]+/[^/]+/releases/download/([^/]+)/([^/]+)$', download_url or '')
    if not match:
        return None
    result = gh('api', 'repos/{}/releases/tags/{}'.format(repo, match.group(1)), check=False)
    if result.returncode != 0:
        return None
    try:
        assets = json.loads(result.stdout).get('assets') or []
    except ValueError:
        return None
    for asset in assets:
        if asset.get('name') == match.group(2):
            digest = asset.get('digest') or ''
            return {
                'url': asset.get('browser_download_url') or download_url,
                'size': asset.get('size') or 0,
                'sha256': digest[len('sha256:'):] if digest.startswith('sha256:') else None,
            }
    return None


def write_playcover_source(repo, workdir, versions):
    """The PlayCover source: the newest build only, since PlayCover lists a source's apps by bundle id.

    PlayCover compares `version` with the installed app's CFBundleShortVersionString (13.2.<build>), so it marks the
    newest build as an update. `itunesLookup` is where PlayCover reads the icon and the description; the app is not on
    the App Store, so it points at a file shaped like an iTunes lookup answer, published next to the source.

    PlayCover gets the FULL IPA (the `-full.ipa`, with the app extensions), not the extension-stripped IPA AltStore
    gets: PlayCover re-signs the app itself and has no free-Apple-ID App-ID limit, so it wants the complete app.
    Returns the source URL, or None when there is no build to list.
    """
    if not versions:
        return None
    latest = versions[0]
    build = latest['buildVersion']
    version = latest.get('version') or ''
    if not version.endswith('.' + build):
        version = '{}.{}'.format(version or '13.2', build)
    base = 'https://github.com/{}/releases/download/{}'.format(repo, SOURCE_TAG)
    playcover_url = '{}/{}'.format(base, PLAYCOVER_FILE)
    lookup_url = '{}/{}'.format(base, PLAYCOVER_ITUNES_FILE)
    raw = 'https://raw.githubusercontent.com/{}/master'.format(repo)
    icon_url = raw + '/astragram/assets/icon.png'
    site_url = 'https://dedsec-reth0.github.io/astragram/'

    # The full IPA sits next to the stripped one: AstraGram-<v>-<build>.ipa -> AstraGram-<v>-<build>-full.ipa.
    full_url = re.sub(r'\.ipa$', '-full.ipa', latest['downloadURL'])
    asset = release_asset(repo, full_url)
    if not asset:
        # No full IPA on this release (older builds shipped only the stripped one): fall back to the stripped IPA.
        asset = release_asset(repo, latest['downloadURL']) or {'url': latest['downloadURL'], 'size': latest.get('size') or 0, 'sha256': None}
    link = asset['url']
    checksum = asset.get('sha256')
    file_size = asset.get('size') or latest.get('size') or 0

    app = {
        'bundleID': BUNDLE_ID,
        'name': 'AstraGram',
        'version': version,
        'itunesLookup': lookup_url,
        'link': link,
    }
    if checksum:
        app['checksum'] = checksum
    source = {'name': 'AstraGram', 'id': PLAYCOVER_SOURCE_ID, 'data': [app]}

    # Every field PlayCover's ITunesResult decodes without `?` must be present, or the whole answer is dropped.
    date = latest.get('date') or datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
    itunes = {
        'resultCount': 1,
        'results': [{
            'isGameCenterEnabled': False,
            'features': [],
            'advisories': [],
            'supportedDevices': ['iPhone', 'iPad', 'Mac'],
            'screenshotUrls': ['{}/astragram/assets/altstore/card-{}.jpg'.format(raw, n) for n in range(1, 6)],
            'ipadScreenshotUrls': [],
            'appletvScreenshotUrls': [],
            'artworkUrl60': icon_url,
            'artworkUrl512': icon_url,
            'artworkUrl100': icon_url,
            'artistViewUrl': 'https://github.com/{}'.format(repo),
            'kind': 'software',
            'artistId': 0,
            'artistName': 'AstraGram',
            'genres': ['Social Networking'],
            'price': 0,
            'releaseNotes': latest.get('localizedDescription') or '',
            'description': APP_DESCRIPTION,
            'isVppDeviceBasedLicensingEnabled': False,
            'primaryGenreName': 'Social Networking',
            'primaryGenreId': 6005,
            'bundleId': BUNDLE_ID,
            'genreIds': ['6005'],
            'currency': 'USD',
            'releaseDate': date,
            'sellerName': 'AstraGram',
            'trackId': 0,
            'trackName': 'AstraGram',
            'currentVersionReleaseDate': date,
            'averageUserRating': 0,
            'averageUserRatingForCurrentVersion': 0,
            'trackViewUrl': site_url,
            'trackContentRating': '17+',
            'minimumOsVersion': latest.get('minOSVersion') or '15.0',
            'trackCensoredName': 'AstraGram',
            'languageCodesISO2A': ['RU', 'EN'],
            'fileSizeBytes': str(file_size),
            'sellerUrl': site_url,
            'formattedPrice': 'Free',
            'contentAdvisoryRating': '17+',
            'userRatingCountForCurrentVersion': 0,
            'version': version,
            'wrapperType': 'software',
            'userRatingCount': 0,
        }],
    }
    paths = []
    for name, payload in ((PLAYCOVER_FILE, source), (PLAYCOVER_ITUNES_FILE, itunes)):
        path = os.path.join(workdir, name)
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(payload, f, ensure_ascii=False, indent=2)
        paths.append(path)
    gh('release', 'upload', SOURCE_TAG, *paths, '--repo', repo, '--clobber')
    print('playcover source updated:', playcover_url)
    return playcover_url


def refresh_source(arguments):
    repo = os.environ['GITHUB_REPOSITORY']
    workdir = tempfile.mkdtemp()
    known, news = load_source(repo, workdir)
    versions = release_versions(repo, known)
    if not versions:
        sys.exit('no released builds: nothing to refresh')
    if arguments[:1] == ['--notes']:
        build, notes = arguments[1], read_notes(arguments[2], '')
        matched = [v for v in versions if v.get('buildVersion') == build]
        if not matched or not notes:
            sys.exit('no version {} in the source, or no notes'.format(build))
        matched[0]['localizedDescription'] = notes
    write_source(repo, workdir, versions, news)


def set_notes(build, path):
    """Replaces what a released build says it brings: the top of its release text (before the install part) and its
    text in the source."""
    repo = os.environ['GITHUB_REPOSITORY']
    notes = read_notes(path, '')
    if not re.fullmatch(r'[0-9]{1,9}', build) or not notes:
        sys.exit('bad build number, or no notes')
    tag = 'v13.2-{}'.format(build)
    release = json.loads(gh('api', 'repos/{}/releases/tags/{}'.format(repo, tag)).stdout)
    body = release.get('body') or ''
    marker = '\n## Установка'
    rest = body[body.index(marker):] if marker in body else ''
    gh('release', 'edit', tag, '--repo', repo, '--notes', notes + '\n' + rest)
    print('release notes replaced', tag)
    refresh_source(['--notes', build, path])
    print('source refreshed')


def main():
    if sys.argv[1:2] == ['--refresh-source']:
        refresh_source(sys.argv[2:])
        return
    if sys.argv[1:2] == ['--set-notes']:
        set_notes(sys.argv[2], sys.argv[3])
        return
    ipa, version, build = sys.argv[1], sys.argv[2], sys.argv[3]
    repo = os.environ['GITHUB_REPOSITORY']
    tag = 'v{}-{}'.format(version, build)
    asset_name = 'AstraGram-{}-{}.ipa'.format(version, build)
    full_name = 'AstraGram-{}-{}-full.ipa'.format(version, build)
    download_url = 'https://github.com/{}/releases/download/{}/{}'.format(repo, tag, asset_name)
    source_url = 'https://github.com/{}/releases/download/{}/source.json'.format(repo, SOURCE_TAG)
    playcover_url = 'https://github.com/{}/releases/download/{}/{}'.format(repo, SOURCE_TAG, PLAYCOVER_FILE)
    separate_base = 'https://github.com/{}/releases/download/{}/'.format(repo, SEPARATE_TAG)
    commit_title = subprocess.run(['git', 'log', '-1', '--pretty=%s'], capture_output=True, text=True).stdout.strip()
    # Only what is new since the latest release; the commit title when nothing in WHATSNEW.md is.
    whats_new = only_new(read_notes(WHATSNEW_PATH, ''), repo) or commit_title

    # The app's update alert shows the first line of the release text, so what is new comes first.
    notes = '''{whats_new}

## Установка

В AltStore: **Browse → Sources → +**, адрес источника:

```
{source_url}
```

Или скачайте файл ниже и откройте его в AltStore: **My Apps → +**.

На Mac с Apple Silicon — в [PlayCover](https://playcover.io): **Settings → IPA Sources → +**, адрес источника:

```
{playcover_url}
```

| Файл | Для кого |
| --- | --- |
| [{separate}]({separate_url}) | **Ставите впервые:** рядом с обычным Telegram, удалять его не нужно |
| `{asset_name}` | **Уже пользуетесь AstraGram:** обновление, вход и данные сохраняются. Встаёт на место обычного Telegram |

Это файлы для бесплатного Apple ID: без расширений, нужен 1 App ID. Для платного аккаунта разработчика, со всеми расширениями и 7 App ID: [{separate_full}]({separate_full_url}) и `{full_name}`.

При первом запуске введите свои API ID и API Hash с [my.telegram.org](https://my.telegram.org).

<sub>Коммит: {commit_title}</sub>
'''.format(separate=separate_name(version, build), separate_url=separate_base + separate_name(version, build), separate_full=separate_name(version, build, full=True), separate_full_url=separate_base + separate_name(version, build, full=True), whats_new=whats_new, source_url=source_url, playcover_url=playcover_url, asset_name=asset_name, full_name=full_name, commit_title=commit_title)
    # The uploaded file keeps its own name (a `#label` only changes the label), so it is copied under the asset name.
    upload_dir = tempfile.mkdtemp()
    upload_path = os.path.join(upload_dir, asset_name)
    strip_extensions(ipa, upload_path)
    # The untouched build, with the share extension, widgets and the rest, for those with a paid developer account.
    full_path = os.path.join(upload_dir, full_name)
    shutil.copyfile(ipa, full_path)
    publish_separate(repo, ipa, version, build)
    target = ['--target', os.environ['GITHUB_SHA']] if os.environ.get('GITHUB_SHA') else []
    gh('release', 'create', tag, upload_path, full_path, '--repo', repo, *target, '--title', 'AstraGram {} Alpha ({})'.format(marketing_version(build), build), '--notes', notes, '--latest')
    print('released', tag)

    # The current source, if there is one.
    if gh('release', 'view', SOURCE_TAG, '--repo', repo, check=False).returncode != 0:
        gh('release', 'create', SOURCE_TAG, '--repo', repo, '--title', 'Источник AltStore', '--prerelease', '--notes', 'AltStore / SideStore source: {}'.format(source_url))
    workdir = tempfile.mkdtemp()
    versions, news = load_source(repo, workdir)

    known = [v for v in versions if v.get('buildVersion') != build]
    known.insert(0, {
        'version': version,
        'buildVersion': build,
        'marketingVersion': marketing_version(build),
        'date': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        'localizedDescription': whats_new,
        'downloadURL': download_url,
        'size': os.path.getsize(upload_path),
        'minOSVersion': '15.0',
    })
    # Every released build, the new one included; if the releases cannot be read, what the source had.
    try:
        versions = release_versions(repo, known)
    except (subprocess.CalledProcessError, ValueError, KeyError):
        versions = []
    if not versions or versions[0]['buildVersion'] != build:
        versions = known
    write_source(repo, workdir, versions, news)


if __name__ == '__main__':
    main()
