#!/usr/bin/env python3
"""Drives AstraGram in the emulator with an account of Telegram's test servers (core.telegram.org/api/auth#test-accounts:
the number is 99966XYYYY and the code is the digit X five times). Every step is a function; a failed one is reported and
the next goes on, so that one run shows as much as possible."""
import os, random, re, subprocess, sys, time, traceback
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
    shell("input text '%s'" % text.replace(' ', '%s'))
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
    assert find('plugins|Плагины'), str(texts()[:40])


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
    return [n for n in nodes() if n['cls'].endswith('EditText')][-1]


def attach_menu():
    opened('chat:990000003')
    n = find('Прикрепить|Attach')
    tap(n['x'], n['y']) if n else tap(900, 2250)
    time.sleep(3)
    save_texts('attach')
    assert find('Кружок|Video Note'), str(texts()[:60])


def video_note():
    """A video becomes a round one: the converted file and the message are on the device although nothing is sent."""
    shell('screenrecord --time-limit 4 /sdcard/Download/t.mp4', 30)
    as_app('mkdir -p files; cat > files/t.mp4', adb('exec-out', 'cat', '/sdcard/Download/t.mp4'))
    opened('chat:990000004')
    opened('note:/data/data/%s/files/t.mp4' % APP, 12)
    shot('note')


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
    screen('profile:%d' % ALICE, 'alice_rating', None, 0, 5, ('^(Уровень|Level) 17',)), screen('profile:%d' % ALICE, 'alice_username', None, 0, 5, ('^@alisa[^_]*$',)),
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
    click('^(Подарки|Gifts).*', 6)
    time.sleep(3)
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


def fresh():
    shell('am force-stop ' + APP)
    shell('cmd locale set-app-locales %s --user 0 --locales ru-RU' % APP)
    intent('--ez', 'astraStudio', 'true')
    time.sleep(6)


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
