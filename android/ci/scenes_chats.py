"""Chats, protection and saved messages with the offline account: what each function promises is checked on the screen, in the
log (AstraStudioChats writes there the rows whose texts are drawn) or in the app's settings. run(d) gets the drive module."""
import base64, json, re, struct, time
import xml.etree.ElementTree as ET

d = None
ALICE, MARK, SONYA, LEV, NIKA, SELF = 990000001, 990000002, 990000003, 990000004, 990000005, 990000100
PIN = '1111'
last_id = [5000]


def new_id(count=1):
    """Numbers of messages must grow: an older one would come as read already."""
    last_id[0] += count
    return last_id[0] - count


def do(*commands, seconds=3):
    d.opened('do:' + '|'.join(commands), seconds)


def chat(person, seconds=4):
    d.opened('chat:%d' % person, seconds)


def log():
    return d.adb('logcat', '-d', '-v', 'raw', '-s', 'AstraGram:I').decode('utf-8', 'replace').split('\n')


def blocks(lines):
    """Every look at the screen: its rows (kind, id, x, y, state, view, text) and the name of the screen."""
    found, rows = [], []
    for line in lines:
        parts = line.rstrip('\r').split('\t')
        if parts[0] == 'row' and len(parts) >= 8:
            rows.append(dict(kind=parts[1], id=int(parts[2]), x=int(parts[3]), y=int(parts[4]), state=parts[5], view=parts[6], text='\t'.join(parts[7:])))
        elif parts[0] == 'rows end':
            found.append((rows, parts[1] if len(parts) > 1 else ''))
            rows = []
    return found


def look():
    before = len(blocks(log()))
    d.intent('--es', 'astraOpen', 'rows')
    for _ in range(10):
        time.sleep(1.5)
        found = blocks(log())
        if len(found) > before:
            return found[-1]
    raise AssertionError('the app did not tell its rows')


def rows(kind='message'):
    return [r for r in look()[0] if r['kind'] == kind]


def chats():
    return {r['id']: r for r in rows('chat')}


def top():
    return look()[1]


def names(found):
    return ', '.join(r['text'] for r in found.values())


def settings():
    for _ in range(3):
        text = d.as_text('cat shared_prefs/astragram.xml')
        try:
            for node in ET.fromstring(text[text.index('<'):text.rindex('>') + 1]).iter('string'):
                if node.get('name') == 'settings':
                    return json.loads(node.text)
        except Exception:
            time.sleep(1)
    raise AssertionError('no settings: %s' % text[:200])


def no(pattern, where=None):
    n = d.find(pattern)
    assert not n, 'there is "%s"%s' % (n['text'][:80], ' ' + where if where else '')


def digits(code):
    """The app's own passcode screen."""
    assert d.wait('^1$', 12), 'no passcode screen: %s' % d.texts()[:30]
    found = d.nodes()
    for digit in code:
        n = d.find('^%s$' % digit, found)
        d.shell('input tap %d %d' % (n['x'], n['y']))
        time.sleep(0.4)
    time.sleep(3)


# The lock of the phone

def asked(seconds=8):
    end = time.time() + seconds
    while time.time() < end:
        if 'BiometricPrompt' in d.shell('dumpsys window windows'):
            time.sleep(1)
            return True
        time.sleep(1)
    return False


def owner():
    assert asked(), 'the owner is not asked: %s' % d.texts()[:30]
    d.shell('input text %s; input keyevent 66' % PIN)
    time.sleep(4)


def stranger():
    assert asked(), 'the owner is not asked: %s' % d.texts()[:30]
    for _ in range(3):
        d.back()  # the first may close the keyboard only
        for _ in range(4):
            time.sleep(1)
            if 'BiometricPrompt' not in d.shell('dumpsys window windows'):
                time.sleep(1)
                return
    raise AssertionError('the question to the owner does not go away')


def scene(function, *undo, pin=False):
    """Runs one check from a fresh start and takes back what it turned on, whatever happens."""
    def body():
        if pin:
            d.shell('locksettings set-pin ' + PIN)
        try:
            d.fresh()
            return function()
        except Exception:
            try:
                d.shot(function.__name__ + '_where')
            except Exception:
                pass  # a protected window gives no picture
            raise
        finally:
            if pin:
                for _ in range(2):
                    if asked(1):
                        d.back()
                d.shell('locksettings clear --old ' + PIN)
            if undo:
                do(*undo)
    body.__name__ = function.__name__
    return body


# Protection

def locked_chat():
    """A locked chat opens for the owner only, and is covered when the app comes back."""
    do('json:lockedChats=[%d]' % ALICE)
    chat(ALICE)
    stranger()
    no('Привет! Как дела|Доброе утро|улица Мира', 'without the owner')
    assert top() != 'ChatActivity', 'the chat is open without the owner'
    d.shot('locked_refused')
    chat(ALICE)
    owner()
    assert d.wait('Привет! Как дела|Доброе|улица Мира', 10), 'the owner sees no messages: %s' % d.texts()[:30]
    d.shot('locked_open')
    d.shell('input keyevent 3')
    time.sleep(3)
    d.intent()
    stranger()
    assert d.wait('экран закрыт|Locked$', 8), 'no cover: %s' % d.texts()[:30]
    no('Привет! Как дела|Доброе утро|улица Мира', 'on the cover')
    d.shot('locked_cover')
    raw = d.adb('exec-out', 'screencap')
    width, height = struct.unpack('<II', raw[:8])
    pixels = raw[-width * height * 4:]

    def line(y):  # without the middle, where Android's own bar is
        return {pixels[(y * width + x) * 4:(y * width + x) * 4 + 3] for x in list(range(10, width // 3, 7)) + list(range(width * 2 // 3, width - 10, 7))}

    assert len(line(height - 25)) <= len(line(height - 120)) + 3, 'the chat is seen under the cover, at the bottom'
    d.click('К списку чатов|To the Chat List', 5)
    if asked(2):
        d.back()
    assert MARK in chats(), 'no list of chats after the cover'


def hidden_chat():
    """A hidden chat is in no list, search or picker, and opens from Hidden Chats for the owner, who is asked once."""
    do('hidden:%d' % ALICE)
    d.fresh()
    found = chats()
    assert MARK in found and ALICE not in found, 'the list: ' + names(found)
    d.shot('hidden_list')
    d.click('^(Поиск|Search)', 6)
    d.write('mark')
    time.sleep(2)
    assert MARK in chats(), 'the search finds nobody'
    d.shell('input keyevent 67 67 67 67')
    d.write('alisa')
    time.sleep(2)
    assert ALICE not in chats(), 'the search finds the hidden chat'
    d.shot('hidden_search')
    d.fresh()
    chat(MARK)
    n = d.message('Уже еду')
    d.tap(n['x'], n['y'])
    d.click('^(Переслать|Forward)$', 6)
    time.sleep(2)
    found = chats()
    assert SONYA in found and ALICE not in found, 'the picker: ' + names(found)
    d.shot('hidden_picker')
    d.fresh()
    d.opened('page:195')
    stranger()
    no('Алиса', 'without the owner')
    d.fresh()
    d.opened('page:195')
    owner()
    d.shot('hidden_page')
    d.click('Алиса', 8)
    assert not asked(2), 'the owner is asked for the second time'
    assert d.wait('Привет! Как дела|Доброе|улица Мира', 8), 'the hidden chat does not open'
    d.shot('hidden_open')


def second_passcode():
    """The second passcode hides its chats without a word, the ordinary one brings them back."""
    do('passcode:%s:2222:%d' % (PIN, MARK), seconds=7)  # the second one is made slowly on purpose
    d.fresh()
    d.shot('passcode_screen')
    digits('2222')
    found = chats()
    assert ALICE in found and MARK not in found, 'with the second one: ' + names(found)
    d.shot('second_list')
    d.opened('page:1003', 5)
    d.save_texts('second_security')
    d.shot('second_security')
    no('Второй код-пароль|Second Passcode', 'while it is in use')
    do('relock')
    d.fresh()
    digits(PIN)
    found = chats()
    assert MARK in found, 'with the ordinary one: ' + names(found)


def wrong_codes():
    """After several wrong codes the right one is refused for a while, then taken. The count starts high, so the wait is half a minute:
    five seconds, the first wait, pass too quickly for a slow emulator."""
    do('passcode:' + PIN)
    d.shell('am force-stop ' + d.APP)
    time.sleep(1)
    text = d.as_text('cat shared_prefs/userconfing.xml')
    text = re.sub(r'\s*<int name="badPasscodeTries"[^>]*/>', '', text[text.index('<'):text.rindex('</map>')])
    d.as_app('cat > shared_prefs/userconfing.xml', (text + '<int name="badPasscodeTries" value="7" /></map>').encode())
    d.launch()
    d.opened('page:1003', 5)
    row = d.scroll_to('^(Второй код-пароль|Second Passcode)')

    def answer(code):
        d.tap(row['x'], row['y'])
        time.sleep(1.5)  # a code typed before the field is there would not count as a try
        d.write(code)
        d.shell('input keyevent 66')

    answer('9999')
    began = time.time()
    time.sleep(0.6)
    d.shot('wrong_code')
    answer(PIN)
    time.sleep(0.6)
    d.shot('must_wait')
    assert time.time() - began < 25, 'the emulator is too slow for this'
    assert top() != 'SecondPasscode', 'the right code is taken during the wait'
    time.sleep(max(1, began + 34 - time.time()))
    answer(PIN)
    time.sleep(2)
    assert top() == 'SecondPasscode', 'the right code is refused after the wait: %s' % d.texts()[:30]


def locked_unknown():
    """Editing Locked Chats keeps the lock of a chat this account does not know."""
    do('json:lockedChats=[%d,777000111]' % ALICE)
    d.opened('page:134', 6)
    found = chats()
    assert MARK in found, 'the picker: ' + names(found)
    d.tap(found[MARK]['x'], found[MARK]['y'])
    d.shot('locked_picker')
    d.click('^(Далее|Next|Готово|Done)$', 6)
    time.sleep(2)
    ids = settings()['lockedChats']
    assert sorted(ids) == sorted([ALICE, MARK, 777000111]), 'locked now: %s' % ids


def settings_lock():
    """AstraGram's settings behind the owner's check."""
    do('json:biometricForAstraGram=true')
    d.opened('settings')
    stranger()
    assert 'Astra' not in top(), 'the settings are open'
    d.opened('settings')
    owner()
    assert d.wait('^(Конфиденциальность|Privacy)$', 8), 'the owner sees no settings: %s' % d.texts()[:30]


def dark():
    raw = d.adb('exec-out', 'screencap')
    if len(raw) < 1000000:
        return True  # Android refuses the picture
    width, height = struct.unpack('<II', raw[:8])
    pixels = raw[-width * height * 4:]
    points = [max(pixels[(y * width + x) * 4:(y * width + x) * 4 + 3]) for y in range(300, height - 300, 60) for x in range(20, width, 60)]
    return sum(p > 20 for p in points) < len(points) / 20


def streamer():
    """In streamer mode a picture of the screen shows nothing, with it off everything."""
    do('json:streamerMode=true')
    d.fresh()
    chat(ALICE)
    assert dark(), 'the chat is on the picture'
    assert re.search('SECURE', d.shell('dumpsys window windows')), 'the window is not protected'
    do('json:streamerMode=false')
    d.fresh()
    chat(ALICE)
    assert not dark(), 'the picture is still black'


def quiet_notifications():
    """A locked chat's notification tells neither name nor text, a hidden chat has none."""
    chat(-990000500)  # an ordinary group where both have written: read, so that their names come from nowhere else
    for _ in range(2):
        d.shell('input swipe 540 1600 540 900 400')
        time.sleep(1)
    do('hidden:%d' % SONYA, 'json:lockedChats=[%d]' % ALICE)
    d.fresh()  # what stood in the shade before is gone
    d.intent('--es', 'astraOpen', "'late:do:new:%d:%d:Билеты куплены|new:%d:%d:Тайна Алисы|new:%d:%d:Секрет Сони'" % (MARK, new_id(), ALICE, new_id(), SONYA, new_id()))
    time.sleep(3)
    d.shell('input keyevent 3')
    time.sleep(8)
    shown = d.shell('dumpsys notification --noredact').split('mArchive')[0]
    with open(d.OUT + '/notifications.txt', 'w') as f:
        f.write(shown)
    d.shell('cmd statusbar expand-notifications')
    time.sleep(2)
    d.shot('notifications')
    d.shell('cmd statusbar collapse')
    assert 'Билеты куплены' in shown, 'no notification of an ordinary chat'
    for secret in ('Тайна Алисы', 'Алиса Орлова', 'Секрет Сони', 'Соня Ким'):
        lines = [line.strip()[:200] for line in shown.split('\n') if secret in line]
        assert not lines, 'the notifications tell "%s": %s' % (secret, lines[:4])
    assert not re.search(r'title=\S*\s*\(?Telegram\b', shown), 'a notification is signed "Telegram"'


def clipboard():
    """What was copied is gone from the clipboard after a minute."""
    do('json:clipboardExpire=true')
    chat(MARK)
    n = d.message('Код от подъезда')
    d.tap(n['x'], n['y'])
    d.click('^(Копировать|Copy)$', 6)
    copied = time.time()

    time.sleep(7)  # Android's own window with the copied text lies over the field

    def pasted():
        d.tap(650, d.find_field()['y'])
        d.shell('input keyevent 279')
        time.sleep(1.5)
        return '4821' in d.find_field()['text']

    assert pasted(), 'nothing was copied'
    d.shot('clipboard_pasted')
    d.shell('input keyevent 123 ' + ' '.join(['67'] * 30))
    time.sleep(max(0, 66 - (time.time() - copied)))
    assert not pasted(), 'it is still in the clipboard'


def ai_key():
    """The AI key is not readable in the app's files, and the page shows its end only."""
    do('json:aiApiKey="sk-demo-key-1234"')
    d.fresh()
    d.opened('page:101')
    assert d.wait('••••1234', 6), 'the key is lost: %s' % d.texts()[:30]
    no('sk-demo-key', 'on the page')
    assert 'sk-demo' not in d.as_text('cat shared_prefs/*.xml'), 'the key is in the files as it is'


# Deleted and edited messages

def deleted_stays():
    """A message the other side deletes stays after a restart; deleted here, it goes for good."""
    d.opened('remove:%d:110' % ALICE, 2)
    d.fresh()
    chat(ALICE)
    n = d.message('Встречаемся 14')
    d.shot('deleted_kept')
    assert any(r['id'] == 110 and r['state'] == 'deleted' for r in rows()), 'it is not marked as deleted'
    d.tap(n['x'], n['y'])
    time.sleep(1)
    d.save_texts('deleted_menu')
    d.shot('deleted_menu')
    no('^(Ответить|Reply)$', 'in the menu of a deleted message')
    d.click('^(Удалить|Delete)$', 5)
    time.sleep(1)
    buttons = [n for n in d.nodes() if re.search('^(Удалить|Delete)$', n['text'])]
    if buttons:
        d.tap(buttons[-1]['x'], buttons[-1]['y'])
    d.fresh()
    chat(ALICE)
    d.message('Мой адрес')
    no('Встречаемся 14', 'after it was deleted here')


def deleted_album():
    first = new_id(3)
    photos = {first, first + 1, first + 2}
    do('album:%d:%d' % (SONYA, first), seconds=4)
    d.opened('remove:%d:%s' % (SONYA, ','.join(map(str, photos))), 4)
    d.fresh()
    chat(SONYA)
    for _ in range(2):
        d.shell('input swipe 540 1700 540 700 400')
        time.sleep(1)
    kept = {r['id'] for r in rows() if r['state'] == 'deleted'}
    assert photos <= kept, 'kept of the album: %s' % sorted(kept)


def edited():
    """The previous text stands over the new one, every version is in the history."""
    d.opened('edit:%d:112:Новый адрес: площадь Победы, 1' % ALICE, 2)
    d.fresh()
    chat(ALICE)
    n = d.message('площадь Победы')
    assert d.find('улица Мира'), 'no previous text: %s' % d.texts()[:30]
    d.shot('edited_was')
    d.tap(n['x'], n['y'])
    d.click('^(История правок|Edit History)$', 6)
    time.sleep(2)
    found = ' '.join(d.save_texts('edit_history'))
    assert re.search('Исходная версия|Original', found) and 'улица Мира' in found and 'площадь Победы' in found, found[:300]


def deleted_pages():
    """Deleted Messages lists the chat and its message, but not of a locked chat; clearing the history leaves the chat alone."""
    umbrella, private = new_id(), new_id()
    do('new:%d:%d:Возьми зонтик' % (MARK, umbrella), 'new:%d:%d:Личное для Льва' % (LEV, private))
    d.opened('remove:%d:%d' % (MARK, umbrella), 3)
    d.opened('remove:%d:%d' % (LEV, private), 3)
    d.opened('page:30')
    assert d.wait('Марк Белов', 8) and d.find('Лев Громов'), 'no chats: %s' % d.texts()[:30]
    d.shot('deleted_chats')
    d.click('^(Все чаты|All Chats)', 5)
    time.sleep(2)
    assert any('зонтик' in t for t in d.texts() + [r['text'] for r in rows()]), 'no message: %s' % d.texts()[:30]
    d.shot('deleted_all')
    d.shell('locksettings set-pin ' + PIN)
    try:
        do('json:lockedChats=[%d]' % LEV)
        d.fresh()
        d.opened('page:30')
        no('Лев Громов', 'though the chat is locked')
        d.click('^(Все чаты|All Chats)', 5)
        time.sleep(2)
        assert not any('Личное' in t for t in d.texts() + [r['text'] for r in rows()]), "a locked chat's message is shown"
    finally:
        d.shell('locksettings clear --old ' + PIN)
    do('json:lockedChats=[]')
    d.fresh()
    d.opened('page:32')
    d.click('^(Очистить|Clear)$', 6)
    time.sleep(3)
    d.fresh()
    d.opened('page:30')
    assert d.wait('Здесь появятся|will appear here', 6), 'not cleared: %s' % d.texts()[:30]
    d.shot('deleted_cleared')
    chat(MARK)
    d.message('Возьми зонтик')


def long_unread():
    """130 unread messages, two recent ones deleted and kept: scrolled to the end, the numbers go on without a gap."""
    do('many:%d:130' % NIKA)
    do('whole:%d' % NIKA)
    d.fresh()
    d.opened('remove:%d:4110,4118' % NIKA, 3)
    d.fresh()
    unread = chats()[NIKA]['state']
    d.shot('long_list')
    assert int(unread) >= 130, 'unread: %s' % unread
    chat(NIKA)
    d.shot('long_opened')
    start = len(log()) - 1
    d.opened('watch:50', 2)
    for i in range(22):
        d.shell('input swipe 540 1700 540 700 700')
        time.sleep(0.8)
    d.shot('long_end')
    looks = blocks(log()[start:])
    seen, kept, gaps = set(), set(), set()
    for found, _ in looks:
        numbers = [(r['y'], r['id']) for r in found if r['kind'] == 'message' and 4000 <= r['id'] < 4130]
        ids = [number for _, number in sorted(numbers)]
        gaps |= {(a, b) for a, b in zip(ids, ids[1:]) if b != a + 1}
        seen |= set(ids)
        kept |= {r['id'] for r in found if r['state'] == 'deleted'}
    assert not gaps, 'next to each other: %s' % sorted(gaps)[:10]
    missing = sorted(set(range(4000, 4130)) - seen)
    assert not missing, 'never shown: %s' % missing[:20]
    assert {4110, 4118} <= kept, 'kept: %s' % kept
    return '%d looks' % len(looks)


# Chats

def filters():
    """Filters hide their messages, and one that would take ages does not stop the app."""
    do('json:messageFiltersEnabled=true', 'json:messageFilters=["казино","/(a+)+$/"]')
    casino, lunch = new_id(2), new_id()
    do('new:%d:%d:Лучшее казино города' % (LEV, casino), 'new:%d:%d:%s!' % (LEV, casino + 1, 'a' * 40), 'new:%d:%d:Обед в час' % (LEV, lunch))
    chat(LEV, 6)
    d.message('Обед в час')
    d.shot('filtered')
    ids = {r['id'] for r in rows()}
    assert lunch in ids and casino not in ids, 'on the screen: %s' % sorted(ids)
    do('json:messageFiltersEnabled=false')
    d.fresh()
    chat(LEV)
    d.message('Лучшее казино')


def protected_as_text():
    """A protected emoji and a protected link go on as texts, together with an ordinary message and in the same order."""
    first = new_id(4)
    texts = {first: '👍', first + 1: 'Афиша: https://example.com/afisha', first + 2: 'Обычное сообщение', first + 3: 'Последнее закрытое'}
    do('protected:%d:%d' % (SONYA, first))
    d.fresh()
    chat(SONYA)
    for _ in range(3):
        d.shell('input swipe 540 1700 540 700 400')
        time.sleep(1)
    places = {r['id']: r for r in rows()}
    assert set(texts) <= set(places), 'messages: %s' % sorted(places)
    d.shot('protected_chat')
    d.hold(places[first + 3]['x'], places[first + 3]['y'])
    for i in (first + 2, first + 1, first):  # beside the text, where nothing opens
        d.tap(1000, places[i]['y'])
    d.shot('protected_chosen')
    d.click('^(Переслать|Forward)', 6)
    time.sleep(3)
    saved = chats().get(SELF)
    assert saved, 'no Saved Messages in the picker'
    d.tap(saved['x'], saved['y'])
    time.sleep(6)
    chat(SELF, 5)
    d.shot('protected_sent')
    sent = sorted((r for r in rows() if r['text'] in texts.values()), key=lambda r: r['y'])
    assert [r['text'] for r in sent] == list(texts.values()), 'sent: %s' % [r['text'] for r in sent]
    assert not any('Document' in r['view'] or 'Photo' in r['view'] for r in sent), 'sent as files: %s' % [r['view'] for r in sent]


def ghost_read():
    """With the ghost on a chat that was read stays read after a restart."""
    do('json:hideReadReceipts=true', 'new:%d:%d:Ты скоро приедешь?' % (MARK, new_id()))
    d.fresh()
    before = chats()[MARK]['state']
    chat(MARK, 5)
    d.message('Ты скоро')
    for _ in range(2):
        d.shell('input swipe 540 1600 540 900 400')
        time.sleep(1)
    d.fresh()
    after = chats()[MARK]['state']
    assert int(before) > 0 and after == '0', 'unread: %s, then %s' % (before, after)


def ghost_exceptions():
    """Exceptions of the ghost are people and groups: no channels, not oneself."""
    d.opened('page:187', 6)
    found = chats()
    assert ALICE in found, 'the picker: ' + names(found)
    assert SELF not in found and not any(-990000700 < i <= -990000600 for i in found), 'the picker: ' + names(found)


def button_data():
    do('kinds:%d:%d' % (LEV, new_id(2)))
    d.fresh()
    chat(LEV)
    d.message('Выберите билет')
    n = d.last_text('^Билет 42')
    d.hold(n['x'], n['y'])
    assert d.wait('ticket_42', 6), 'no data of the button: %s' % d.texts()[:30]


def export_chat():
    do('whole:%d' % MARK)
    chat(MARK)
    n = d.message('Уже еду')
    d.tap(n['x'], n['y'])
    d.click('^AstraGram$', 6)
    time.sleep(1)
    d.shot('export_menu')
    d.click('Экспорт чата|Export Chat', 5)
    assert d.wait('Статистика чата|Chat Statistics', 25), str(d.texts()[:30])
    time.sleep(3)
    assert len(' '.join(d.save_texts('export'))) > 60, 'no numbers: %s' % d.texts()[:30]


def video_note():
    """A video is looked at before it goes as a round one, and then it is in the chat."""
    path = d.push_video()
    chat(LEV)
    before = {r['id'] for r in rows()}
    d.opened('note:' + path, 4)
    assert d.wait('Видеосообщение|Video Message|Смотреть|Watch', 20), 'no preview: %s' % d.texts()[:30]
    time.sleep(2)
    d.shot('note_preview')
    d.click('^(Отправить|Send)$', 6)
    for _ in range(12):
        time.sleep(4)
        new = [r for r in rows() if r['id'] not in before and 'Document' in r['view']]
        if new:
            return
    raise AssertionError('no round video in the chat')


def quick_reply():
    """A quick reply made with Local Premium is there after a restart."""
    do('json:localPremium=true')
    d.fresh()
    d.opened('fragment:org.telegram.ui.Business.QuickRepliesActivity', 5)
    d.shot('replies')
    d.click('^(Добавить|Add Quick Reply|Новый|Создать)', 6)
    time.sleep(1)
    d.write('demo')
    d.click('^(Готово|Done)$', 5)
    time.sleep(3)
    d.typed('Hello from AstraGram')
    d.send()
    time.sleep(4)
    d.shot('reply_made')
    d.fresh()
    kept = re.findall('_replies">([^<]*)<', d.as_text('cat shared_prefs/astragram_premium.xml'))
    data = b''.join(base64.b64decode(re.sub(r'\s', '', k)) for k in kept)
    assert b'demo' in data and b'Hello from' in data, 'the reply is not kept: %d bytes' % len(data)
    d.opened('fragment:org.telegram.ui.Business.QuickRepliesActivity', 5)
    d.shot('replies_kept')
    assert d.wait('demo', 5), 'the list has no reply: %s' % d.texts()[:30]


def chat_link():
    """A link to the chat is made of the username: without one it says so. The last one: the account stays without its username."""
    do('json:localPremium=true', 'nousername')
    d.opened('fragment:org.telegram.ui.Business.BusinessLinksActivity', 5)
    d.shot('links')
    d.click('Создать ссылку|Create a Link', 6)
    time.sleep(3)
    found = d.save_texts('link')
    d.shot('link_new')
    assert any(re.search('выберите имя пользователя|choose a username', t, re.I) for t in found), 'it does not say why: %s' % found[:20]


def all_scenes():
    unlocked = 'json:lockedChats=[]'
    return [
        scene(locked_chat, unlocked, pin=True),
        scene(hidden_chat, 'hidden:', pin=True),
        scene(second_passcode, 'passcode:'),
        scene(wrong_codes, 'passcode:'),
        scene(locked_unknown, unlocked),
        scene(settings_lock, 'json:biometricForAstraGram=false', pin=True),
        scene(long_unread),
        scene(deleted_stays),
        scene(edited),
        scene(deleted_album),
        scene(deleted_pages, unlocked),
        scene(protected_as_text),
        scene(quiet_notifications, unlocked, 'hidden:', pin=True),
        scene(streamer, 'json:streamerMode=false'),
        scene(ai_key, 'json:aiApiKey=""'),
        scene(ghost_read, 'json:hideReadReceipts=false'),
        scene(ghost_exceptions),
        scene(filters, 'json:messageFiltersEnabled=false', 'json:messageFilters=[]'),
        scene(button_data),
        scene(video_note),
        scene(export_chat),
        scene(clipboard, 'json:clipboardExpire=false'),
        scene(quick_reply, 'json:localPremium=false'),
        scene(chat_link, 'json:localPremium=false'),
    ]


def run(drive):
    global d
    d = drive
    # The screen must not go off: the phone's lock would stand before everything then.
    d.shell('svc power stayon true; settings put system screen_off_timeout 1800000')
    for each in all_scenes():
        d.step(each)
