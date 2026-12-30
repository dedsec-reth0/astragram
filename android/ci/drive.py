#!/usr/bin/env python3
"""Drives AstraGram in the emulator with an account of Telegram's test servers (core.telegram.org/api/auth#test-accounts:
the number is 99966XYYYY and the code is the digit X five times). Every step is a function; a failed one is reported and
the next goes on, so that one run shows as much as possible."""
import os, random, re, subprocess, sys, time, traceback
import xml.etree.ElementTree as ET

APP = 'org.astragram.messenger'
OUT = '/tmp/shots'
results = []
counter = [0]


def adb(*args, data=None, timeout=60):
    return subprocess.run(['adb', *args], input=data, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout).stdout


def shell(command, timeout=60):
    return adb('shell', command, timeout=timeout).decode('utf-8', 'replace')


def shot(name):
    counter[0] += 1
    png = subprocess.run(['adb', 'exec-out', 'screencap', '-p'], stdout=subprocess.PIPE, timeout=60).stdout
    with open('%s/%02d-%s.png' % (OUT, counter[0], name), 'wb') as f:
        f.write(png)


def nodes():
    for _ in range(4):
        shell('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml')
        text = adb('exec-out', 'cat', '/sdcard/u.xml').decode('utf-8', 'replace')
        try:
            root = ET.fromstring(text[text.index('<?xml'):])
        except Exception:
            time.sleep(1)
            continue
        found = []
        for n in root.iter('node'):
            label = n.get('text') or n.get('content-desc') or ''
            x1, y1, x2, y2 = map(int, re.findall(r'\d+', n.get('bounds')))
            found.append(dict(text=label, desc=n.get('content-desc') or '', cls=n.get('class'), x=(x1 + x2) // 2, y=(y1 + y2) // 2,
                              box=(x1, y1, x2, y2), checked=n.get('checked') == 'true'))
        return found
    return []


def texts():
    return [n['text'] for n in nodes() if n['text']]


def find(pattern, found=None):
    for n in found if found is not None else nodes():
        if re.search(pattern, n['text'], re.I | re.S):
            return n
    return None


def wait(pattern, seconds=20):
    end = time.time() + seconds
    while True:
        n = find(pattern)
        if n or time.time() > end:
            return n
        time.sleep(1)


def tap(x, y):
    shell('input tap %d %d' % (x, y))
    time.sleep(1.2)


def hold(x, y, ms=900):
    shell('input swipe %d %d %d %d %d' % (x, y, x, y, ms))
    time.sleep(1.2)


def click(pattern, seconds=15):
    n = wait(pattern, seconds)
    if not n:
        raise AssertionError('no "%s" on the screen: %s' % (pattern, texts()[:40]))
    tap(n['x'], n['y'])
    return n


def scroll_to(pattern, tries=12):
    for _ in range(tries):
        n = find(pattern)
        if n and 250 < n['y'] < 2200:
            return n
        shell('input swipe 540 1700 540 900 500')
        time.sleep(0.8)
    raise AssertionError('did not scroll to "%s": %s' % (pattern, texts()[:40]))


def back(times=1):
    for _ in range(times):
        shell('input keyevent 4')
        time.sleep(1)


def write(text):
    shell("input text '%s'" % text.replace(' ', '%s'))
    time.sleep(0.6)


def launch(wait_seconds=6):
    shell('monkey -p %s -c android.intent.category.LAUNCHER 1' % APP)
    time.sleep(wait_seconds)


def alive():
    return bool(shell('pidof %s' % APP).strip())


def step(function):
    name = function.__name__
    try:
        note = function() or ''
        ok = True
    except Exception as e:
        ok, note = False, '%s: %s' % (type(e).__name__, str(e)[:700])
        traceback.print_exc()
    try:
        shot(name + ('' if ok else '-FAILED'))
    except Exception:
        pass
    if not alive():
        ok, note = False, note + ' APP IS NOT RUNNING'
        launch()
    results.append((ok, name, note))
    print('%s %s %s' % ('PASS' if ok else 'FAIL', name, note), flush=True)
    return ok


def keys_screen():
    launch(12)
    if not wait('API ID \\(', 20):
        raise AssertionError(str(texts()))
    shot('keys')
    click('Сохранить|Save')
    assert wait('это число|is a number', 5), 'no error for an empty API ID'


def give_keys():
    api_id, api_hash = os.environ.get('TELEGRAM_API_ID', ''), os.environ.get('TELEGRAM_API_HASH', '')
    assert api_id and api_hash, 'no keys in the environment'
    shell('am force-stop ' + APP)
    xml = '<?xml version="1.0" encoding="utf-8" standalone="yes" ?>\n<map><int name="id" value="%s" /><string name="hash">%s</string></map>' % (api_id, api_hash.lower())
    subprocess.run(['adb', 'shell', 'run-as %s sh -c "mkdir -p shared_prefs; cat > shared_prefs/astragram_api.xml"' % APP], input=xml.encode(), timeout=30)
    launch(12)
    assert wait('Начать|Start Messaging|Начните', 30), str(texts())


def login():
    click('Начать|Start Messaging|Начните')
    time.sleep(3)
    shot('phone')
    box = find('Test Backend|тестов')
    assert box, 'no test server switch: %s' % texts()
    if not box['checked']:
        tap(box['x'], box['y'])
    dc = random.choice('123')
    number = '99966%s%04d' % (dc, random.randint(1000, 9999))
    fields = [n for n in nodes() if n['cls'].endswith('EditText')]
    assert fields, 'no fields'
    # The country code's field comes first; "999" is the test servers' code.
    tap(fields[0]['x'], fields[0]['y'])
    shell('input keyevent --longpress ' + ' '.join(['67'] * 5))
    write(number)
    shot('number')
    shell('input keyevent 66')
    time.sleep(3)
    yes = find('^(Да|Yes|Готово|Continue|Продолжить|Done)$')
    if yes:
        tap(yes['x'], yes['y'])
    time.sleep(8)
    shot('code')
    write(dc * 5)
    time.sleep(8)
    shot('after-code')
    if find('Имя|First name'):
        write('Test')
        shell('input keyevent 66')
        time.sleep(2)
        done = find('Готово|Done')
        if done:
            tap(done['x'], done['y'])
        time.sleep(3)
        accept = find('Принять|Accept')
        if accept:
            tap(accept['x'], accept['y'])
        time.sleep(8)
    for _ in range(3):
        n = find('^(Не сейчас|Not now|Позже|Later|Отмена|Cancel|Пропустить|Skip)$')
        if n:
            tap(n['x'], n['y'])
    assert wait('Чаты|Chats', 20), str(texts())


def run():
    step(keys_screen)
    if step(give_keys):
        step(login)
    print('\n'.join('%s %s %s' % ('PASS' if ok else 'FAIL', name, note) for ok, name, note in results))
    with open(OUT + '/results.txt', 'w') as f:
        f.write('\n'.join('%s %s %s' % ('PASS' if ok else 'FAIL', name, note) for ok, name, note in results))


if __name__ == '__main__':
    run()
