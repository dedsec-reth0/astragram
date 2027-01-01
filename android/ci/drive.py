#!/usr/bin/env python3
"""Drives AstraGram in the emulator with an account of Telegram's test servers (core.telegram.org/api/auth#test-accounts:
the number is 99966XYYYY and the code is the digit X five times). Every step is a function; a failed one is reported and
the next goes on, so that one run shows as much as possible."""
import importlib, os, random, re, struct, subprocess, sys, time, traceback
import xml.etree.ElementTree as ET

APP = 'org.astragram.messenger'
OUT = '/tmp/shots'
RELEASE = os.environ.get('RELEASE') == '1'
results = []
counter = [0]
hung = 0


def adb(*args, data=None, timeout=60):
    global hung
    try:
        out = subprocess.run(['adb', *args], input=data, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout).stdout
        hung = 0
        return out
    except subprocess.TimeoutExpired:
        # The emulator itself hangs at times: no use in the rest of the steps then.
        hung += 1
        if hung >= 3:
            write_results()
            print('THE EMULATOR HANGS')
            os._exit(3)
        raise


def write_results():
    lines = '\n'.join('%s %s %s' % ('PASS' if ok else 'FAIL', name, note) for ok, name, note in results)
    with open(OUT + '/results.txt', 'w') as f:
        f.write(lines)
    return lines


def shell(command, timeout=60):
    return adb('shell', command, timeout=timeout).decode('utf-8', 'replace')


def as_app(command, data):
    """Runs a command in the app's folder as the app: with run-as in the debug build, with root in the release one."""
    if RELEASE:
        uid = shell('stat -c %u /data/data/' + APP).strip()
        full = "su %s sh -c 'cd /data/data/%s && %s'" % (uid, APP, command)
    else:
        full = "run-as %s sh -c '%s'" % (APP, command)
    print(adb('shell', full, data=data).decode('utf-8', 'replace')[:300])


def shot(name):
    counter[0] += 1
    png = adb('exec-out', 'screencap', '-p')
    if not png.startswith(b'\x89PNG'):
        raise AssertionError('no screenshot: %s' % png[:80])
    with open('%s/%02d-%s.png' % (OUT, counter[0], name), 'wb') as f:
        f.write(png)


def nodes():
    for _ in range(6):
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
        # The emulator's own apps hang while it warms up.
        if any(n['text'] == 'Wait' for n in found) and any("isn't responding" in n['text'] for n in found):
            wait_button = [n for n in found if n['text'] == 'Wait'][0]
            shell('input tap %d %d' % (wait_button['x'], wait_button['y']))
            time.sleep(2)
            continue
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
    shell("input text '%s'" % text.replace(' ', '%s'), 300)
    time.sleep(0.6)


def launch(wait_seconds=6):
    shell('monkey -p %s -c android.intent.category.LAUNCHER 1' % APP)
    time.sleep(wait_seconds)


def alive():
    return bool(shell('pidof %s' % APP).strip())


def revive():
    """The emulator's own process dies on some drawing: a new one goes on with the same app and data."""
    if adb('get-state', timeout=20).strip() == b'device':
        return False
    log = open(OUT + '/emulator-%d.txt' % counter[0], 'w')
    subprocess.Popen([os.environ.get('ANDROID_HOME', '/usr/local/lib/android/sdk') + '/emulator/emulator', '-port', '5554', '-avd', 'test', '-no-window', '-gpu', os.environ.get('GPU', 'swangle_indirect'),
                      '-no-snapshot', '-noaudio', '-no-boot-anim'], stdout=log, stderr=log, start_new_session=True)
    for _ in range(60):
        time.sleep(5)
        if shell('getprop sys.boot_completed', 20).strip() == '1':
            break
    time.sleep(15)
    shell('settings put global hide_error_dialogs 1')
    launch()
    return True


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
    try:
        if revive():
            ok, note = False, note + ' THE EMULATOR DIED'
        elif not alive():
            ok, note = False, note + ' APP IS NOT RUNNING'
            launch()
    except Exception as e:
        ok, note = False, note + ' ' + str(e)[:200]
    results.append((ok, name, note))
    write_results()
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
    as_app('mkdir -p shared_prefs; cat > shared_prefs/astragram_api.xml', xml.encode())
    launch(12)
    assert wait('Начать|Start Messaging|Начните', 30), str(texts())


def login():
    click('Начать|Start Messaging|Начните')
    time.sleep(3)
    ask = find('^(Продолжить|Continue)$')
    if ask:
        tap(ask['x'], ask['y'])
        for _ in range(4):
            allow = find("^(Allow|Разрешить)$")
            if not allow:
                break
            tap(allow['x'], allow['y'])
        time.sleep(1)
    shot('phone')
    box = find('Test Backend|тестов|Тестировать backend')
    if not box:
        # Telegram's release build has no switch to the test servers: only the way to the number can be checked.
        assert find('Номер телефона|Phone number'), 'no number screen: %s' % texts()
        return 'up to the number, a release build has no test servers'
    if not box['checked']:
        tap(box['x'], box['y'])
    shell('logcat -c')
    # A server may refuse a number or its code: another number of another data centre is tried then.
    for attempt in range(3):
        dc = '213'[attempt % 3]
        number = '99966%s%04d' % (dc, random.randint(1000, 9999))
        fields = [n for n in nodes() if n['cls'].endswith('EditText')]
        assert fields, 'no fields'
        # The country code's field comes first; "999" is the test servers' code.
        for field in reversed(fields[:2]):
            tap(field['x'], field['y'])
            shell('input keyevent 123 ' + ' '.join(['67'] * 24))
        write(number)
        shot('number')
        shell('input keyevent 66')
        time.sleep(3)
        yes = find('^(Да|Yes|Готово|Continue|Продолжить|Done)$')
        if yes:
            tap(yes['x'], yes['y'])
        if not wait('Введите код|Enter code', 20):
            shot('no-code')
            click('^OK$', 3) if find('^OK$') else None
            continue
        time.sleep(3)
        shot('code')
        for _ in range(4):
            shell('input keyevent %d' % (7 + int(dc)))
            time.sleep(0.5)
        shot('code-typed')
        shell('input keyevent %d' % (7 + int(dc)))
        time.sleep(10)
        if not find('Введите код|Enter code'):
            break
        shot('code-refused')
        # Telegram closed its test accounts (tdlib/td#3083): it answers every code of theirs so. This is as far as a
        # check without a real person's number gets: the connection, the keys, the number, the code's screen and answer.
        if 'PHONE_CODE_INVALID' in shell('logcat -d', 60):
            return 'up to the code, which the server refuses for test numbers'
        back()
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
    shot('logged-in')
    # The account must outlive a restart of the app.
    shell('am force-stop ' + APP)
    launch(10)
    assert wait('Чаты|Chats', 20), 'after a restart: %s' % texts()


def intent(*extras):
    shell('am start -n %s/org.telegram.ui.LaunchActivity %s' % (APP, ' '.join(extras)))


def studio():
    """The offline account with made-up chats (AstraStudio): every screen can be looked at without a server."""
    shell('am force-stop ' + APP)
    intent('--ez', 'astraStudio', 'true')
    time.sleep(14)
    for _ in range(3):
        n = find('^(Не сейчас|Not now|Позже|Later|Отмена|Cancel|Пропустить|Skip)$')
        if n:
            tap(n['x'], n['y'])
    # The rows of chats are drawn without texts, so only the screen around them can be read.
    if not wait('Новое сообщение|New Message', 20):
        # The emulator's own system may have died and started again: the app is opened once more.
        shell('am force-stop ' + APP)
        intent('--ez', 'astraStudio', 'true')
        time.sleep(14)
        assert wait('Новое сообщение|New Message', 20), str(texts())
    # Telegram's own Russian texts come from its server, and not always with the first start.
    for _ in range(3):
        if wait('Новое сообщение', 6):
            break
        if os.path.exists('/tmp/ru.xml') and b'<resources' in open('/tmp/ru.xml', 'rb').read(2000):
            as_app('cat > files/astra_ru.xml', open('/tmp/ru.xml', 'rb').read())
        intent('--es', 'astraOpen', 'russian')
        wait('Новое сообщение', 40)
    intent('--es', 'astraOpen', 'values')
    time.sleep(3)


def show(what, name, expect=None, scrolls=0, seconds=7, restart=True):
    """Opens a screen of the offline account, takes its screenshots and goes back to the chats."""
    def body():
        intent('--es', 'astraOpen', what)
        time.sleep(seconds)
        found = texts()
        with open('%s/%s.txt' % (OUT, name), 'w') as f:
            f.write('\n'.join(found))
        assert not (what.startswith('page:') and 'Режим призрака' in found and 'Конфиденциальность' in found), 'the page did not open'
        if expect:
            # a moving screen sometimes gives no text at all the first time
            assert wait(expect, 45), 'no "%s": %s' % (expect, found[:40])
        for i in range(scrolls):
            shot(name)
            shell('input swipe 540 1900 540 500 400')
            time.sleep(1)
    body.__name__ = name
    ok = step(body)
    if not restart:
        back()
        return ok
    shell('am force-stop ' + APP)
    intent('--ez', 'astraStudio', 'true')
    time.sleep(5)
    return ok


ALICE = 990000001
PAGES = [
    ('settings', 'astragram', 'Призрак', 1), ('page:1000', 'ghost', None, 1), ('page:1001', 'history', None, 1), ('page:1002', 'privacy', None, 1),
    ('page:1003', 'security', None, 1), ('page:1010', 'appearance', None, 3), ('page:1011', 'chats', None, 3), ('page:1012', 'notifications', None, 1),
    ('page:1023', 'tools', None, 2), ('page:1033', 'about', None, 0), ('page:1021', 'streaks', None, 0), ('page:1022', 'shop', None, 0),
    ('page:1025', 'money', 'Gram', 1), ('page:1024', 'plugins', None, 0), ('page:1030', 'feedback', None, 0), ('page:1034', 'data', None, 0),
    ('page:1019', 'plus', 'Расположение|Оформление', 4), ('page:1020', 'ask', None, 0), ('page:194', 'bulk_save', None, 0), ('page:101', 'ai', None, 0), ('page:7010', 'soundpad', None, 0), ('page:30', 'deleted', None, 0), ('page:195', 'hidden', None, 0), ('page:79', 'hidden_menus', None, 1), ('page:184', 'effects', None, 1), ('page:212', 'pins', None, 0),
    ('chat:%d' % ALICE, 'chat', None, 0), ('chat:-990000500', 'group', None, 0), ('profile:%d' % ALICE, 'profile', None, 0), ('profile:990000100', 'own_profile', None, 0),
]


def message_menu():
    opened('chat:%d' % ALICE)
    n = wait('адрес', 5)
    tap(n['x'], n['y']) if n else tap(300, 1750)
    time.sleep(2)
    save_texts('message_menu')


def save_texts(name):
    found = texts()
    with open('%s/%s.txt' % (OUT, name), 'w') as f:
        f.write('\n'.join(found))
    return found


def opened(what, seconds=4):
    intent('--es', 'astraOpen', "'%s'" % what)
    time.sleep(seconds)


def typed(text):
    """Types into the open chat's field."""
    field = [n for n in nodes() if n['cls'].endswith('EditText')]
    assert field, 'no field: %s' % texts()[:30]
    tap(field[-1]['x'], field[-1]['y'])
    write(text)
    time.sleep(1.5)


def ghost_button():
    n = wait('Режим призрака|Ghost Mode', 10)
    assert n, 'no ghost in the header: %s' % texts()[:30]
    shot('ghost_off')
    tap(n['x'], n['y'])
    time.sleep(0.5)
    shot('ghost_on')


def deleted_and_edited():
    """The other side deletes one message and edits another: both must stay."""
    opened('remove:%d:110' % ALICE, 2)
    opened('edit:%d:112:Новый адрес: площадь Победы, 1' % ALICE, 3)
    opened('chat:%d' % ALICE)
    save_texts('kept')


def reveal():
    """A tap on the name in the header shows what the chat hides."""
    tap(420, 180)
    time.sleep(3)
    save_texts('reveal')
    shot('reveal')
    back()


def dot_commands():
    opened('chat:990000002')
    typed('.')
    save_texts('dot')
    assert wait('plugin|плагин', 10), str(texts()[-20:])


def calculator():
    opened('set:inlineCalculator=true', 2)
    opened('chat:990000002')
    typed('12*3=')
    assert find('36'), str(texts()[:40])


def double_bottom():
    opened('plus', 2)
    opened('chat:990000003')
    typed('Hello')
    hold(1010, find_field()['y'], 1200)
    time.sleep(1.5)
    shot('send_menu')
    click('Спрятать другой текст|Hide Another Text', 5)
    time.sleep(1.5)


def find_field():
    """The message field: the highest one, as the emoji under it have a field of their own."""
    fields = [n for n in nodes() if n['cls'].endswith('EditText')]
    assert fields, 'no field: %s' % texts()[:30]
    return min(fields, key=lambda n: n['y'])


def send():
    # The button's view is much wider than the round button at its right end.
    tap(1010, find_field()['y'])


def message(pattern, tries=8):
    """A message of the open chat, scrolled to where it can be tapped: a chat opens at the first unread one, and the last ones
    are under the field then. A message's text goes on with its time on a new line, unlike the field's or a reply's."""
    row = pattern + r'[^\n]*\n'
    before = None
    for _ in range(tries):
        found = nodes()
        low = min([n['box'][1] for n in found if n['cls'].endswith('EditText') and n['y'] > 1000] or [2150])
        rows = [n for n in found if re.search(row, n['text'], re.I)]
        if rows and 300 < rows[-1]['y'] < low - 40 and (rows[-1]['box'][3] <= low or rows[-1]['y'] == before):
            return rows[-1]
        before = rows[-1]['y'] if rows else None
        if rows and rows[-1]['y'] <= 300:
            shell('input swipe 540 900 540 1500 500')
        else:
            shell('input swipe 540 1600 540 900 500')
        time.sleep(1.5)
    raise AssertionError('no message "%s": %s' % (pattern, texts()[:40]))


def attach_menu():
    opened('chat:990000003')
    n = find('Прикрепить|Attach')
    tap(n['x'], n['y']) if n else tap(900, 2250)
    time.sleep(3)
    save_texts('attach')
    assert find('Кружок|Video Note'), str(texts()[:60])


def video_note():
    """A video becomes a round one: the converted file and the message are on the device although nothing is sent."""
    film = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'film.mp4'), 'rb').read()
    as_app('mkdir -p files; cat > files/t.mp4', film)
    opened('chat:990000004')
    opened('note:/data/data/%s/files/t.mp4' % APP, 12)
    shot('note')
    assert wait('^(Отправить|Send)$', 10) and not find('Не удалось|Couldn'), 'no video note: %s' % texts()[:20]


def confirm_voice():
    opened('set:confirmVoiceSend=true', 2)
    opened('chat:990000005')
    hold(1010, 2270, 3000)
    time.sleep(2)
    save_texts('confirm_voice')


def effects():
    for number in (1, 2, 3, 5):
        opened('int:screenEffect=%d' % number, 2)
        opened('chat:%d' % ALICE, 6)
        shot('effect-%d' % number)
    opened('int:screenEffect=0', 2)


def soundpad():
    opened('page:7010', 4)
    save_texts('soundpad_list')


def settings_rows():
    opened('settings', 7)
    for row in ('^Конфиденциальность$', '^Безопасность$', '^Чаты и медиа$'):
        click(row)
        time.sleep(4)
        assert not find('^Режим призрака$'), 'a tap did not open ' + row
        back()
        time.sleep(3)


FEATURES = [settings_rows, ghost_button, deleted_and_edited, reveal, message_menu, dot_commands, calculator, double_bottom, attach_menu, video_note, confirm_voice, soundpad]

def screen(what, name, expect=None, swipes=0, seconds=5, taps=()):
    """A screen of the money and the gifts: its screenshots, then after swipes, then after taps on what is written."""
    def body():
        fresh()
        opened(what, seconds)
        found = save_texts(name)
        if expect and not any(re.search(expect, t, re.I) for t in found):
            # A moving screen sometimes gives no text at all the first time.
            wait(expect, 30)
            found = save_texts(name)
        shot(name)
        for i in range(swipes):
            shell('input swipe 540 1700 540 800 400')
            time.sleep(1.5)
            shot('%s_%d' % (name, i + 2))
        for i, pattern in enumerate(taps):
            tap(*pattern) if isinstance(pattern, tuple) else click(pattern, 6)
            time.sleep(6)
            save_texts('%s_tap%d' % (name, i + 1))
            shot('%s_tap%d' % (name, i + 1))
        if expect:
            assert any(re.search(expect, t, re.I) for t in found), 'no "%s": %s' % (expect, found[:40])
    body.__name__ = name
    return body


MONEY = [
    screen('stars', 'stars', '50.?000', 1), screen('ostars', 'stars_telegram'),
    screen('stars', 'stars_buy', None, 0, 5, ('Купить|Buy|Пополнить|Top Up',)),
    screen('gram', 'gram', '25', 1), screen('ogram', 'gram_telegram'),
    screen('send:%d' % ALICE, 'gram_send'),
    screen('shop:%d' % ALICE, 'shop', None, 1, 15), screen('oshop:%d' % ALICE, 'shop_telegram', None, 1), screen('shop:0', 'shop_self', None, 0, 15),
    screen('osend:%d' % ALICE, 'gift_buy_telegram', None, 0, 9),
    screen('gift:990000100:0', 'gift_unique', None, 1), screen('ogift:990000100:0', 'gift_unique_telegram', None, 1),
    screen('gift:990000100:1', 'gift_plain'), screen('ogift:990000100:1', 'gift_plain_telegram'),
    screen('gift:990000100:2', 'gift_upgrade', None, 0, 5, ((540, 2245), (540, 2245), (540, 2245))),
    screen('gift:%d:0' % ALICE, 'gift_alice', None, 1), screen('gift:%d:2' % ALICE, 'gift_alice_unique'),
    screen('profile:%d' % ALICE, 'profile_card', None, 1), screen('profile:0', 'own_profile_card', None, 1), screen('profile:0', 'own_gifts', None, 0, 5, ('^(Подарки|Gifts).*',)),
    screen('profile:0', 'own_username', None, 0, 5, ('@astra_star',)), screen('profile:0', 'own_number', None, 0, 5, ('888 0123',)),
    screen('profile:%d' % ALICE, 'alice_rating', None, 0, 5, ('(Уровень|Level) 17|Rating Level 17|(рейтинга|рейтинг).* 17',)), screen('profile:%d' % ALICE, 'alice_username', None, 0, 5, ('^@alisa[^_]*$',)),
]


def gift_buying():
    """A gift bought in Telegram's screens with the own stars must be on the profile."""
    fresh()
    opened('shop:%d' % ALICE)
    tap(200, 1500)
    time.sleep(3)
    save_texts('gift_buy')
    shot('gift_buy')
    tap(540, 2245)
    time.sleep(5)
    shot('gift_bought')
    opened('chat:%d' % ALICE, 4)


def profile_wallet():
    fresh()
    opened('profile:%d' % ALICE, 5)
    click('12[.,]3|GRAM', 6)
    time.sleep(3)
    save_texts('profile_wallet')


def chat_cards():
    fresh()
    opened('cards', 3)
    opened('chat:%d' % ALICE, 6)
    tap(1000, 2110)
    time.sleep(3)
    save_texts('chat_cards')
    shot('chat_cards')
    shell('input swipe 540 900 540 1700 400')
    time.sleep(2)
    shot('chat_cards_up')
    opened('chat:%d' % ALICE, 6)
    n = find('За кофе|Перевод')
    tap(n['x'], n['y']) if n else tap(540, 1300)
    # The sheet opens late on a slow emulator, and its gift is drawn after it.
    assert wait('^Владелец$|^Комментарий$|^Стоимость$|^Сервис$|^Owner$|^Value$|^Comment$', 45), 'the card in the chat opened nothing'
    time.sleep(6)
    save_texts('card_receipt')
    shot('card_receipt')


# What the audit of Telegram's screens asked for.
AUDIT = [
    screen('qr', 'qr', None, 0, 9), screen('stats', 'stars_statistics', 'Получено|Received', 1, 7), screen('pending', 'gram_pending', None, 0, 6),
    screen('unpin:', 'unpin_sheet', None), screen('themeof:', 'theme_whose', None, 0, 22), screen('theme:%d' % ALICE, 'chat_theme', None, 0, 25),
    screen('settings0', 'settings', None),
]


def craft(count, name, seconds):
    def body():
        fresh()
        opened('craft:%d' % count, 22)
        save_texts(name)
        shot(name)
        tap(540, 2245)
        time.sleep(2)
        shot(name + '_going')
        for i in range(seconds // 20):
            time.sleep(20)
            shot('%s_%d' % (name, i))
        save_texts(name + '_end')
    body.__name__ = name
    return body


def craft_picker():
    """The empty place of the craft opens Telegram's sheet of the gifts that can be added."""
    fresh()
    opened('craft:1', 22)
    save_texts('craft_open')
    shot('craft_open')
    n = find('^(Добавить|Выбрать|Add).*')
    tap(n['x'], n['y']) if n else tap(835, 1240)
    time.sleep(4)
    save_texts('craft_picker')


def give_away():
    """An ordinary gift passed on to a friend, as Telegram asks and shows it."""
    fresh()
    opened('giveaway:1', 5)
    save_texts('give_away')
    shot('give_away_whom')
    n = wait('Алиса|Марк|Соня', 5)
    tap(n['x'], n['y']) if n else tap(540, 1250)
    time.sleep(3)
    save_texts('give_away_ask')
    shot('give_away_ask')
    click('^(Передать|Transfer)$', 8)
    time.sleep(4)
    shot('give_away_done')


def own_gifts_up():
    fresh()
    opened('profile:0', 5)
    for _ in range(4):
        click('^(Подарки|Gifts).*', 6)
        if wait('^(Все подарки|All Gifts)$', 6):  # the first tap may come before the tabs are ready
            break
    shell('input swipe 540 1800 540 900 700')
    time.sleep(3)
    save_texts('own_gifts_up')
    shot('own_gifts_up')


def gift_menu():
    """The menu of a held gift on the own profile."""
    own_gifts_up()
    hold(200, 1780)
    time.sleep(3)
    save_texts('gift_menu')
    shot('gift_menu')
    n = find('Выбрать номер|Pick a Number|Закрепить|Pin')
    assert n, 'no menu: %s' % texts()[:40]


def gift_collections():
    own_gifts_up()
    # The names of the collections are drawn without texts: the second one is tapped by its place.
    tap(450, 1307)
    time.sleep(3)
    shot('gift_collection')
    hold(200, 1500)
    time.sleep(2)
    save_texts('gift_collections')


def gram_by_link():
    """A person found by a link in Telegram's screen of a transfer, and the sending itself."""
    fresh()
    opened('find', 5)
    shot('gram_whom')
    typed('https://t.me/alisa_demo')
    # Slow emulators get the letters one by one, long after the command has returned.
    wait('Алиса', 150)
    time.sleep(1)
    save_texts('gram_by_link')
    shot('gram_by_link')
    n = find('Алиса')
    assert n, 'the link found nobody: %s' % texts()[:30]
    tap(n['x'], n['y'])
    time.sleep(5)
    fields = [each for each in nodes() if each['cls'].endswith('EditText')]
    if fields:
        tap(fields[0]['x'], fields[0]['y'])
    write('3')
    time.sleep(1)
    shot('gram_amount')
    save_texts('gram_amount')
    click('(Отправить|Send) 3', 6)
    time.sleep(1.5)
    shot('gram_sending')
    time.sleep(5)
    save_texts('gram_sent')
    shot('gram_sent')


def stars_receipt():
    fresh()
    opened('stars', 5)
    shell('input swipe 540 1900 540 900 400')
    time.sleep(2)
    save_texts('stars_history')
    click("New Year's Bear|Подарок|Gift", 6)
    time.sleep(5)
    save_texts('stars_receipt')


def worn_gift():
    fresh()
    opened('wears:%d' % ALICE, 6)
    save_texts('worn_gift')
    shot('worn_in_chat')
    opened('worn:%d' % ALICE, 6)


def hidden_number():
    fresh()
    opened('nophone', 2)
    opened('settings0', 5)
    found = save_texts('hidden_number')
    assert not any('99966' in t.replace(' ', '') for t in found), 'the hidden number is shown: %s' % found[:20]


class Gate:
    """The server of the closing, on this computer: the emulator reaches it at 10.0.2.2."""
    def __init__(self):
        import http.server
        import threading
        gate = self
        gate.code, gate.body, gate.asked = 200, '{"blocked":false}', []

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                gate.asked.append((self.path, dict(self.headers)))
                body = gate.body.encode()
                self.send_response(gate.code)
                self.send_header('Content-Type', 'application/json')
                self.send_header('Content-Length', str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass
        self.server = http.server.ThreadingHTTPServer(('0.0.0.0', 0), Handler)
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self, *allowed):
        import hashlib
        hashes = [hashlib.sha256(('astragram-gate:%d' % each).encode()).hexdigest() for each in allowed or (1,)]
        self.code, self.body = 200, json_text({'blocked': True, 'message': 'Проект закрыт. Спасибо, что были с нами!', 'messageEn': 'The project is closed.', 'url': 'https://t.me/astragram_news', 'allow': hashes})


def json_text(value):
    import json
    return json.dumps(value)


CLOSED = 'AstraGram закрыт|AstraGram Is Closed'
GATE = []


def gate_restart(seconds=8):
    shell('am force-stop ' + APP)
    intent('--ez', 'astraStudio', 'true')
    time.sleep(seconds)


def gate_start():
    GATE.append(Gate())
    fresh()
    opened('gate:http://10.0.2.2:%d/api/status' % GATE[0].port, 14)
    # The app asks once in half a minute, and always when it starts.
    gate_restart()
    for _ in range(12):
        if GATE[0].asked:
            break
        time.sleep(4)
    if not GATE[0].asked:
        seen = shell('logcat -d -s AstraGram:*')[-600:]
        there = shell('echo | toybox nc -w 5 10.0.2.2 %d; echo $?' % GATE[0].port)
        raise AssertionError('the app asked nothing: %s / %s' % (seen, there))
    names = ' '.join(k.lower() for k in GATE[0].asked[0][1])
    assert 'authorization' not in names and 'cookie' not in names, names
    assert not find(CLOSED), 'closed by an open answer'


def gate_closed():
    GATE[0].close()
    gate_restart()
    assert wait(CLOSED, 15), 'not closed: %s' % texts()[:30]
    save_texts('gate_closed')


def gate_back_and_turn():
    back()
    time.sleep(1.5)
    if not find(CLOSED):
        # Back may leave the app; it must be closed when it is opened again.
        intent()
        time.sleep(3)
    assert find(CLOSED), 'Back closed the screen'
    shell('settings put system accelerometer_rotation 0; settings put system user_rotation 1')
    time.sleep(4)
    found = find(CLOSED)
    shot('gate_landscape')
    shell('settings put system user_rotation 0')
    time.sleep(4)
    assert found and wait(CLOSED, 6), 'a turn of the screen opened the app'


def gate_error_keeps():
    """An error or no network leaves the app closed, an open answer opens it."""
    GATE[0].code, GATE[0].body = 500, 'error'
    gate_restart()
    assert wait(CLOSED, 10), 'an error opened the app'
    shell('svc wifi disable; svc data disable')
    time.sleep(2)
    gate_restart()
    closed = wait(CLOSED, 10)
    shell('svc wifi enable; svc data enable')
    time.sleep(8)
    assert closed, 'no network opened the app'


def gate_opens():
    GATE[0].code, GATE[0].body = 200, '{"blocked":false}'
    gate_restart(10)
    assert not find(CLOSED), 'still closed'
    GATE[0].code, GATE[0].body = 500, 'error'
    gate_restart()
    assert not find(CLOSED), 'an error closed the app'
    GATE[0].code, GATE[0].body = 200, '{"blocked":true}'
    gate_restart()
    assert not find(CLOSED), 'closed with no list of the allowed'


def gate_owner():
    GATE[0].close(990000100)
    gate_restart(10)
    assert not find(CLOSED), 'closed for the allowed account'


def gate_nobody():
    """With no account the way to the login stays open, or the owner could not get in."""
    GATE[0].close()
    gate_restart()
    assert wait(CLOSED, 10), 'not closed'
    prefs = as_text('ls shared_prefs')
    for name in prefs.split():
        if name.startswith('userconfig'):
            as_app('rm shared_prefs/' + name, b'')
    shell('am force-stop ' + APP)
    launch(10)
    assert not find(CLOSED), 'closed with no account'


def as_text(command):
    return shell('run-as %s sh -c "%s"' % (APP, command))


GATES = [gate_start, gate_closed, gate_back_and_turn, gate_error_keeps, gate_opens, gate_owner, gate_nobody]


ONLINE = [('page:1022', 'shop_online', None, 1, 15), ('page:1021', 'streaks_online', None, 0), ('page:1023', 'tools_online', None, 0), ('page:7010', 'soundpad_online', None, 0),
          ('page:1025', 'money_online', None, 0), ('profile:0', 'own_profile_online', None, 1)]

LOOKS = [
    ('frame', '{"frame":"galaxy","background":"night","effect":"snow","name":[16766720,16752640],"badge":"plus"}'),
    ('only_name', '{"background":"ocean","layout":{"avatar":"none","gifts":"none","entrance":"type"}}'),
    ('left', '{"background":"sunset","frame":"neon","layout":{"avatar":"left","gifts":"row"}}'),
    ('right', '{"background":"aurora","frame":"fire","layout":{"avatar":"right","gifts":"row"}}'),
    ('showcase', '{"background":"rose","layout":{"avatar":"none","gifts":"one","font":"book","entrance":"up"}}'),
    ('poster', '{"tint":3381759,"layout":{"avatar":"none","gifts":"none","name":"left","font":"poster","entrance":"drop"}}'),
]


def look(name, json):
    def body():
        opened('look:%d:%s' % (ALICE, json), 2)
        opened('profile:%d' % ALICE, 3)
        shot('look_' + name)
        time.sleep(2)
        shell('input swipe 540 1700 540 1200 400')
        time.sleep(1)
        shot('look_%s_scrolled' % name)
        back()
        opened('chat:%d' % ALICE, 3)
    body.__name__ = 'look_' + name
    return body


def ios_look():
    """The iPhone look is off until it is chosen: here it is chosen past the settings."""
    opened('look:ios', 4)


def ios_switch():
    """The same through the settings: the switch, the question, the app's own restart."""
    fresh()
    wait('Новое сообщение|New Message', 20)
    time.sleep(2)
    shot('look_android')
    opened('page:1010', 5)
    n = scroll_to('Оформление как на iPhone|iPhone Look')
    assert n, 'no switch: %s' % texts()[:40]
    shot('look_switch')
    tap(n['x'], n['y'])
    time.sleep(2)
    shot('look_question')
    click('^(ОК|OK)$', 6)
    time.sleep(8)
    fresh()
    shot('look_ios')


def ios_tour(theme):
    """The main screens one after another in one theme."""
    def go(name, action, seconds=2):
        def body():
            action()
            time.sleep(seconds)
            save_texts('%s_%s' % (theme, name))
            shot('%s_%s' % (theme, name))
        body.__name__ = '%s_%s' % (theme, name)
        return step(body)

    fresh()
    go('chats_changed', lambda: opened('theme:' + theme, 4))
    fresh()
    go('chats', lambda: None)
    go('chats_menu', lambda: click('Ещё|Дополнительн|More options', 5))
    back()
    go('search', lambda: click('^(Поиск|Search)$', 5), 3)
    fresh()
    go('contacts', lambda: click('^(Контакты|Contacts)$', 5), 3)
    go('settings', lambda: click('^(Настройки|Settings)$', 5), 3)
    go('settings_down', lambda: shell('input swipe 540 1700 540 700 400'))
    go('chat', lambda: opened('chat:%d' % ALICE))
    go('chat_typed', lambda: typed('hello'))
    back()
    back()
    opened('chat:%d' % ALICE)
    go('chat_more', lambda: click('Ещё|Дополнительн|More options', 5))
    go('alert', lambda: click('^(Очистить историю|Clear History|Удалить чат|Delete chat)$', 5))
    fresh()
    go('message_menu', message_menu)
    fresh()
    go('attach', attach_menu)
    fresh()
    go('group', lambda: opened('chat:-990000500'))
    go('profile', lambda: opened('profile:%d' % ALICE))
    fresh()
    opened('chat:%d' % ALICE)
    go('profile_from_chat', lambda: tap(540, 200), 4)
    fresh()
    go('own_profile', lambda: opened('profile:0'))
    go('page', lambda: opened('page:1010'))
    fresh()
    go('chat_hold', lambda: hold(540, 700), 2)


# What the iPhone app had and Android did not: every function by what it does, not only by its screen.

SONYA = 990000003


def message_texts():
    return ' | '.join(texts())


def last_text(pattern, seconds=12):
    n = wait(pattern, seconds)
    assert n, 'no "%s": %s' % (pattern, texts()[:40])
    return n


def double_tap(n):
    shell('input tap %d %d; input tap %d %d' % (n['x'], n['y'], n['x'], n['y']))
    time.sleep(3)


def own_star_reaction():
    """A paid reaction from the own Stars stays on the post after the app has started again, and the balance is lower."""
    fresh()
    opened('chat:-990000600', 6)
    if not wait(r'завтрак на орбите[^\n]*\n', 20):  # opened before the made-up posts were there
        fresh()
        opened('chat:-990000600', 10)
    box = message('завтрак на орбите')['box']  # the newest post has the paid reaction
    save_texts('paid_reaction')
    shot('paid_reaction_before')
    tap(130, box[3] - 95)
    time.sleep(1)
    shot('paid_reaction_tapped')
    time.sleep(8)
    fresh()
    opened('chat:-990000600', 6)
    message('завтрак на орбите')
    shot('paid_reaction_kept')
    opened('stars', 6)
    found = save_texts('paid_reaction_stars')
    assert any(re.search('49.?999|Платная реакция', t) for t in found), 'the balance is the same: %s' % found[:20]


def push_video(seconds=45):
    path = '/data/data/%s/files/v.mp4' % APP
    if not getattr(push_video, 'done', False):
        # A plain film with the seconds counted on it.
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'film.mp4'), 'rb') as f:
            as_app('mkdir -p files; cat > files/v.mp4', f.read())
        push_video.done = True
    return path


def special_chat():
    path = push_video()
    opened('special:' + path, 4)
    opened('chat:%d' % SONYA, 5)


def protected_copy():
    """A protected message can be copied and forwarded with the switch on, and not with it off."""
    seen = {}
    for on in (True, False):
        fresh()
        opened('set:removeCopyRestrictions=%s' % str(on).lower(), 2)
        special_chat()
        n = message('нельзя копировать')
        tap(n['x'], n['y'])
        time.sleep(2)
        found = save_texts('protected_%s' % ('on' if on else 'off'))
        shot('protected_%s' % ('on' if on else 'off'))
        seen[on] = (any(re.search('^(Копировать|Copy)', t) for t in found), any(re.search('^(Переслать|Forward)', t) for t in found))
    fresh()
    opened('set:removeCopyRestrictions=true', 2)
    assert seen[True] == (True, True), 'on: copy, forward = %s' % (seen[True],)
    assert not any(seen[False]), 'off: copy, forward = %s' % (seen[False],)


def protected_forward():
    """The copy of a protected message really comes to another chat."""
    fresh()
    special_chat()
    n = message('нельзя копировать')
    tap(n['x'], n['y'])
    time.sleep(2)
    click('^(Переслать|Forward)$', 6)
    time.sleep(3)
    shot('forward_whom')
    n = find('Избранное|Saved Messages') or dict(x=540, y=500)
    tap(n['x'], n['y'])
    time.sleep(5)
    opened('chat:990000100', 5)
    last_text('нельзя копировать')


def double_taps():
    """A note at the bottom is gone before the screen can be read: what was copied is pasted, what was saved is looked for."""
    wrong = []

    def tapped(action, pattern):
        fresh()
        opened('int:doubleTapAction=%d' % action, 2)
        opened('chat:%d' % ALICE, 5)
        n = message(pattern)
        shell('input tap %d %d; input tap %d %d' % (n['x'], n['y'], n['x'], n['y']))
        time.sleep(1.2)
        shot('double_tap_%d' % action)
        time.sleep(1)
        return save_texts('double_tap_%d' % action)

    found = tapped(1, 'адрес')
    if not any(re.search('^(Ответ|Reply to)', t) for t in found):
        wrong.append('ответ: %s' % found[-14:])
    n = find('Отменить ответ|Cancel reply')
    if n:
        tap(n['x'], n['y'])  # or it stays as a draft

    tapped(2, 'адрес')
    time.sleep(8)  # the system's own preview of what was copied is over the field
    field = find_field()
    tap(field['x'], field['y'])
    shell('input keyevent 279')
    time.sleep(1)
    text = find_field()['text']
    shot('double_tap_2_pasted')
    if 'улица Мира' not in text:
        wrong.append('копия: %r' % text)
    shell('input keyevent 123 ' + ' '.join(['67'] * 60))
    time.sleep(1)

    found = tapped(3, 'адрес')
    if not any(re.search('Переслать|Forward|Поделит|Выберите|Кому', t) for t in found):
        wrong.append('пересылка: %s' % found[-14:])

    tapped(4, 'адрес')
    opened('chat:990000100', 5)
    shot('double_tap_4_saved')
    if not wait('адрес', 8):
        wrong.append('избранное: %s' % texts()[:14])

    # Only a message of the last two days can be edited, an older one is replied to.
    found = tapped(5, 'Спасибо, записал')
    text = find_field()['text']
    if not any(re.search('Редактирован|Изменен|Edit', t) for t in found) or 'Спасибо, записал' not in text:
        wrong.append('изменение: %r %s' % (text, found[-14:]))
    fresh()
    opened('int:doubleTapAction=0', 2)
    assert not wrong, ' ; '.join(wrong)


def lost_media():
    fresh()
    special_chat()
    shot('special')
    n = message('^(Self-Destructing Photo|Самоуничтожающееся фото)')
    tap(300, n['y'])
    time.sleep(2)
    assert wait('не сохранил|Wasn.t Saved', 6), 'no answer to a tap on the lost photo: %s' % texts()[:30]


def paid_preview():
    fresh()
    special_chat()
    n = message('Платное фото')
    # Beside the price, which is in the middle: a tap on that one pays.
    tap(150, n['box'][1] + (n['box'][3] - n['box'][1]) // 4)
    time.sleep(3)
    shot('paid_preview_open')
    assert wait('Превью фото|Photo preview', 8), str(texts()[:30])


def assert_film():
    """The coloured film is in the middle of the screen, not the black of a player that waits."""
    raw = adb('exec-out', 'screencap')
    width, height = struct.unpack('<II', raw[:8])
    pixels = raw[-width * height * 4:]
    seen = [max(pixels[(y * width + x) * 4:(y * width + x) * 4 + 3]) > 60 for y in range(int(height * .42), int(height * .58), 20) for x in range(0, width, 20)]
    assert sum(seen) > len(seen) / 2, 'no film: %d of %d points are not black' % (sum(seen), len(seen))


def video_seek():
    fresh()
    opened('int:videoSeekSeconds=30', 2)
    special_chat()
    n = message('^(Video|Видео)')
    shot('video_chat')
    tap(667, n['y'])
    time.sleep(5)
    shot('video_open')
    assert_film()
    tap(540, 1200)
    time.sleep(1)
    shell('input tap 980 1200; input tap 980 1200')
    time.sleep(2)
    shot('video_seek_right')  # the film has its seconds on it; a playing one gives no texts
    assert_film()
    back()


def round_buttons():
    fresh()
    opened('set:roundProfileButtons=true', 2)
    opened('profile:%d' % ALICE, 6)
    shot('round_buttons')
    fresh()
    opened('set:roundProfileButtons=false', 2)
    opened('profile:%d' % ALICE, 6)
    shot('plain_buttons')


def springs():
    fresh()
    opened('set:springPresses=true', 2)
    opened('settings', 6)
    n = last_text('^Конфиденциальность$')
    process = subprocess.Popen(['adb', 'shell', 'input swipe %d %d %d %d 2500' % (n['x'], n['y'], n['x'], n['y'])])
    time.sleep(1.2)
    shot('spring_pressed')
    process.wait(20)
    time.sleep(3)
    fresh()
    opened('set:springPresses=false', 2)


def translate_out():
    """The own message goes out translated."""
    fresh()
    opened('mine:%d:en' % ALICE, 2)
    opened('chat:%d' % ALICE, 5)
    typed('dobryj vecher druzja')
    shot('translate_typed')
    send()
    time.sleep(0.7)
    shot('translate_going')
    time.sleep(4)
    save_texts('translate_out')
    last_text(r'\[en[^\n]*dobryj[^\n]*\n')


def translate_in():
    """What the other side writes is shown translated."""
    fresh()
    opened('theirs:%d:en' % ALICE, 2)
    opened('chat:%d' % ALICE, 8)
    save_texts('translate_in')
    last_text(r'\[en\][^\n]*\n')


def translate_page():
    fresh()
    opened('chat:%d' % ALICE, 5)
    n = find('Прикрепить|Attach')
    tap(n['x'], n['y']) if n else tap(900, 2250)
    time.sleep(3)
    for _ in range(4):
        if find('^(Перевод|Translate)$'):
            break
        shell('input swipe 900 2240 300 2240 300')
        time.sleep(1.5)
    shot('attach_translate')
    click('^(Перевод|Translate)$', 5)
    time.sleep(3)
    last_text('Мои сообщения|My Messages')
    save_texts('translate_page')


def card_gifts():
    fresh()
    opened('placed', 2)
    opened('profile:%d' % ALICE, 6)
    click('12[.,]3|GRAM', 6)
    time.sleep(6)
    shot('card_theirs')
    fresh()
    opened('gram', 7)
    shot('card_own')


def bubbles():
    """A gift near the avatar is pulled and let go."""
    fresh()
    opened('profile:%d' % ALICE, 7)
    shot('bubbles')
    for name, x, y in (('left', 330, 330), ('right', 760, 330)):
        shell('input motionevent DOWN %d %d' % (x, y))
        for i in range(1, 9):
            shell('input motionevent MOVE %d %d' % (x + (-1 if name == 'left' else 1) * i * 12, y + i * 18))
        shot('bubble_pull_' + name)
        shell('input motionevent UP %d %d' % (x + (-96 if name == 'left' else 96), y + 144))
        time.sleep(0.15)
        shot('bubble_back_' + name)
        time.sleep(2)


def news_list():
    fresh()
    opened('set:newsTabOptIn=true', 3)
    shot('news_tab')
    click('^(Новости|News)$', 10)
    time.sleep(6)
    save_texts('news_list')
    last_text('Космос каждый день|Город и люди|Телескоп|парк', 20)


def news_older():
    for i in range(6):
        shell('input swipe 540 1800 540 500 250')
        time.sleep(1)
    time.sleep(2)
    save_texts('news_older')
    last_text(r'Выпуск №[1-9]\.')


def news_search():
    n = None
    for _ in range(20):
        n = find('^(Поиск|Search)$')
        if n:
            break
        shell('input swipe 540 700 540 1900 300')
        time.sleep(1)
    assert n, 'no search: %s' % texts()[:40]
    shell('input swipe 540 700 540 1900 300')  # it was under the header by a half still
    time.sleep(1)
    n = find('^(Поиск|Search)$') or n
    tap(n['x'], n['y'])
    time.sleep(2)
    write('18:30')  # adb types only Latin letters and digits
    time.sleep(3)
    shot('news_search_typed')
    found = save_texts('news_search')
    assert any('Фонари' in t for t in found), 'the post was not found: %s' % found[:30]
    assert not any('туманность' in t for t in found), 'the search does not filter: %s' % found[:30]


def news_hidden():
    """The posts of a hidden channel are not in the list."""
    fresh()
    opened('hide:-990000600', 2)
    fresh()
    click('^(Новости|News)$', 10)
    time.sleep(6)
    found = save_texts('news_hidden')
    assert any('Город' in t or 'парк' in t for t in found), 'no other channel: %s' % found[:30]
    assert not any('Космос' in t or 'Телескоп' in t for t in found), 'a hidden channel is shown'


def news_settings():
    fresh()
    opened('set:newsTabOptIn=true', 3)
    click('^(Новости|News)$', 10)
    time.sleep(4)
    click('News Settings|Настройки новостей', 5)
    time.sleep(3)
    save_texts('news_settings')
    shot('news_settings_menu')
    last_text('archived channels|архив', 5)
    fresh()
    opened('set:newsTabOptIn=false', 3)
    assert not find('^(Новости|News)$'), 'the tab stays'


# The keyboard draws its keys itself: the app tells where they are.

def keys():
    for _ in range(3):
        shell('logcat -c')
        opened('keys', 2.2)
        lines = [l for l in shell('logcat -d -s AstraGram:I').splitlines() if 'keys\t' in l]
        if lines:
            parts = lines[-1].split('keys\t', 1)[1].rstrip().split('\t')
            return parts[0], {each.rsplit('=', 1)[0]: tuple(map(int, each.rsplit('=', 1)[1].split(','))) for each in parts[1:]}
    raise AssertionError('no answer about the keys')


def press(places, *names):
    for name in names:
        x, y = places[name]
        shell('input tap %d %d' % (x, y))
        time.sleep(0.15)
    time.sleep(0.5)


def field_text():
    return find_field()['text']


def expect_text(text):
    found = field_text()
    assert found == text, 'the field has %r, not %r' % (found, text)


def on_screen_keyboards():
    """The emulator has a keyboard of a computer, and neither the app nor the system shows its own keyboard then."""
    shell('settings put secure show_ime_with_hard_keyboard 1')
    opened('touch', 2)


def keyboard_chat():
    fresh()
    on_screen_keyboards()
    opened('set:customKeyboard=true', 2)
    opened('chat:990000002', 5)
    field = find_field()
    tap(field['x'], field['y'])
    time.sleep(2)
    return keys()


def letters(places, text):
    for c in text:
        press(places, 'SPACE' if c == ' ' else c.upper() if c.upper() in places and c not in places else c)
        if c != ' ' and c.upper() in places:
            places.update({k.lower(): v for k, v in places.items() if len(k) == 1})


def keyboard_opens():
    language, places = keyboard_chat()
    shot('keyboard')
    assert language.startswith('ru shift'), 'the state is %s' % language
    assert 'mInputShown=true' not in shell('dumpsys input_method | grep mInputShown'), 'the system keyboard is there too'
    letters(places, 'привет')
    shot('keyboard_typed')
    expect_text('Привет')


def keyboard_suggestions():
    # A whole word has nothing to go on with, a part of it has.
    language, places = keys()
    press(places, 'DELETE', 'DELETE')
    language, places = keys()
    slots = sorted(k for k in places if k.startswith('slot'))
    shot('keyboard_slots')
    assert len(slots) >= 2, 'no suggestions: %s' % slots
    word = slots[1].split(':', 1)[1]
    press(places, slots[1])
    expect_text(word + ' ')
    language, places = keys()
    press(places, 'NUMBERS')
    language, places = keys()
    press(places, '!')
    expect_text(word + '!')
    press(places, 'SPACE')
    language, places = keys()
    assert 'shift' in language, 'no capital after a sentence: ' + language


def keyboard_double_space():
    language, places = keys()
    letters(places, 'да')
    x, y = places['SPACE']
    shell('input tap %d %d; input tap %d %d' % (x, y, x, y))
    time.sleep(1)
    assert field_text().endswith('Да. '), repr(field_text())


def keyboard_hold():
    """A held letter gives the letter behind it, held delete clears the field."""
    language, places = keys()
    places.update({k.lower(): v for k, v in places.items() if len(k) == 1})
    x, y = places['е']
    process = subprocess.Popen(['adb', 'shell', 'input swipe %d %d %d %d 1500' % (x, y, x, y)])
    time.sleep(1.0)
    shot('keyboard_hold')
    process.wait(20)
    time.sleep(1)
    assert field_text().lower().endswith('ё'), repr(field_text())
    x, y = places['DELETE']
    shell('input swipe %d %d %d %d 12000' % (x, y, x, y), timeout=60)
    time.sleep(1)
    left = field_text()
    assert not left or left in ('Сообщение', 'Message'), 'left: %r' % left


def keyboard_language():
    language, places = keys()
    press(places, 'LANGUAGE')
    language, places = keys()
    shot('keyboard_english')
    assert language.startswith('en'), language
    letters(places, 'hello')
    expect_text('Hello')
    press(places, 'NUMBERS')
    language, places = keys()
    shot('keyboard_numbers')
    press(places, '1', 'SYMBOLS')
    language, places = keys()
    shot('keyboard_symbols')
    press(places, '€', 'LETTERS')
    expect_text('Hello1€')


def keyboard_emoji():
    language, places = keys()
    press(places, 'EMOJI')
    time.sleep(2)
    shot('keyboard_emoji')
    language, _ = keys_or_none()
    assert language == 'none', 'the keyboard stays over the emoji'
    field = find_field()
    tap(field['x'], field['y'])
    time.sleep(2)
    language, _ = keys()
    assert language != 'none', 'the keyboard did not come back from the emoji'


def keys_or_none():
    return keys()


def keyboard_send():
    send()
    time.sleep(3)
    shot('keyboard_sent')
    last_text(r'Hello1€[^\n]*\n')
    language, places = keys()
    assert language != 'none', 'the keyboard closed after sending'


def keyboard_back():
    back()
    time.sleep(1)
    language, _ = keys()
    shot('keyboard_closed')
    assert language == 'none', 'Back did not close it'
    assert find_field(), 'Back left the chat'


def keyboard_system():
    language, places = keyboard_chat()
    x, y = places.get('LANGUAGE') or places['SYSTEM']
    shell('input swipe %d %d %d %d 1200' % (x, y, x, y))
    time.sleep(3)
    shot('keyboard_system')
    language, _ = keys()
    assert language == 'none', 'the own keyboard stays'
    assert 'mInputShown=true' in shell('dumpsys input_method | grep mInputShown'), 'no system keyboard'


def keyboard_turned():
    keyboard_chat()
    shell('settings put system accelerometer_rotation 0; settings put system user_rotation 1')
    time.sleep(4)
    try:
        field = find_field()
        tap(field['x'], field['y'])
        time.sleep(2)
        language, places = keys()
        shot('keyboard_landscape')
        assert language != 'none', 'no keyboard on its side'
    finally:
        shell('settings put system user_rotation 0')
        time.sleep(4)


def keyboard_page():
    fresh()
    opened('page:185', 5)
    save_texts('keyboard_page')
    shot('keyboard_page')
    last_text('Подсказки')
    for i in range(3):
        shell('input swipe 540 1900 540 600 500')
        time.sleep(1.5)
        shot('keyboard_themes_%d' % (i + 1))
    # The first one can be under the header.
    themes = [n for n in nodes() if re.search('^(Выбрать|Use)$', n['text']) and 400 < n['y'] < 2100]
    assert themes, 'no themes: %s' % texts()[:40]
    tap(themes[0]['x'], themes[0]['y'])
    time.sleep(1)
    shot('keyboard_theme_chosen')
    assert any(re.search('^(Выбрана|In Use)$', n['text']) and abs(n['y'] - themes[0]['y']) < 40 for n in nodes()), 'not chosen: %s' % texts()[:40]
    on_screen_keyboards()
    opened('chat:990000002', 5)
    field = find_field()
    tap(field['x'], field['y'])
    time.sleep(2)
    shot('keyboard_other_theme')
    assert keys()[0] != 'none', 'no keyboard with the other theme'


def keyboard_languages():
    fresh()
    opened('page:185', 5)
    click('^(Выбранные|Chosen)$', 6)
    time.sleep(2)
    shot('keyboard_languages')
    n = scroll_to('Қазақ')
    tap(n['x'], n['y'])
    back(2)
    language, places = keyboard_chat()
    for _ in range(3):  # it opens in the language used last
        if language.startswith('kk'):
            break
        press(places, 'LANGUAGE')
        language, places = keys()
    shot('keyboard_kazakh')
    assert language.startswith('kk'), language


KEYBOARD = [keyboard_opens, keyboard_suggestions, keyboard_double_space, keyboard_hold, keyboard_language, keyboard_emoji, keyboard_send, keyboard_back, keyboard_system, keyboard_turned, keyboard_page, keyboard_languages]
PARITY = [own_star_reaction, protected_copy, protected_forward, double_taps, lost_media, paid_preview, video_seek, round_buttons, springs, translate_out, translate_in, translate_page]
PARITY2 = [card_gifts, bubbles, news_list, news_older, news_search, news_hidden, news_settings]


def fresh():
    shell('am force-stop ' + APP)
    shell('cmd locale set-app-locales %s --user 0 --locales ru-RU' % APP)
    intent('--ez', 'astraStudio', 'true')
    time.sleep(6)


AGAIN = [own_star_reaction, gift_menu] + [each for each in MONEY if 'alice_rating' in getattr(each, '__name__', '')]


def run(part):
    step(keys_screen)
    if step(give_keys):
        if part == 'login':
            shell('pm grant %s android.permission.POST_NOTIFICATIONS' % APP)
            if step(login) and find('Чаты|Chats'):
                for page in ONLINE:
                    show(*page, restart=False)
        elif step(studio):
            if part.startswith('ios-'):
                theme = part[4:]
                if step(ios_switch if theme == 'day' else ios_look):
                    ios_tour(theme)
            elif part == 'screens':
                for page in PAGES:
                    show(*page)
            elif part == 'features':
                fresh()
                for feature in FEATURES:
                    step(feature)
                    if feature is not deleted_and_edited:
                        fresh()
            elif part.startswith('money'):
                for each in MONEY + [gift_buying, profile_wallet, chat_cards]:
                    step(each)
            elif part == 'audit':
                for each in AUDIT + [gift_menu, gift_collections, give_away, gram_by_link, stars_receipt, worn_gift, craft_picker, craft(3, 'craft_failed', 160), craft(4, 'craft_made', 200), hidden_number]:
                    step(each)
            elif part in ('parity', 'news', 'keyboard'):
                for each in dict(parity=PARITY, news=PARITY2, keyboard=KEYBOARD)[part]:
                    step(each)
            elif part.startswith('scenes-'):
                importlib.import_module(part.replace('-', '_')).run(sys.modules[__name__])
            elif part == 'again':  # what failed in the last run
                for each in AGAIN:
                    step(each)
                importlib.import_module('scenes_profile').run(sys.modules[__name__], ('reset_keeps_locks', 'settings_header'))
            elif part == 'gate':
                for each in GATES:
                    if not step(each) and each is gate_start:
                        break
            elif part == 'looks':
                step(effects)
                for name, json in LOOKS:
                    fresh()
                    step(look(name, json))
    print(write_results())


if __name__ == '__main__':
    run(os.environ.get('PART', 'screens'))
