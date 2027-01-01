"""The screens and texts of AstraGram's settings: what the UI audit found (AU, IU) stays repaired. On the offline account.
The pictures of switch tracks, icons, corners and gaps are for the eyes: such scenes say so and only check that the screen is there."""
import json
import re
import time

d = None  # the drive module
ALICE = 990000001
CANCEL, OK = '^(Отмена|Cancel)$', '^(ОК|OK)$'


def expect(pattern, seconds=12):
    n = d.wait(pattern, seconds)
    assert n, 'no "%s": %s' % (pattern, d.texts()[:40])
    return n


def no(pattern):
    n = d.find(pattern)
    assert not n, 'there is "%s"' % n['text'][:80]


def do(*commands):
    for each in commands:
        d.opened(each, 2)


def setting(name):
    text = d.as_text('cat shared_prefs/astragram.xml')
    found = re.search(r'name="settings">(.*?)</string>', text, re.S)
    assert found, 'no settings: %s' % text[:200]
    return json.loads(found.group(1).replace('&quot;', '"').replace('&lt;', '<').replace('&gt;', '>').replace('&amp;', '&')).get(name)


def scene(function, *undo):
    """From a fresh start, and what it turned on is taken back whatever happens."""
    def body():
        d.fresh()
        try:
            return function()
        finally:
            if undo:
                do(*undo)
                d.fresh()
    body.__name__ = function.__name__
    return body


def iphone():
    do('look:ios')
    d.fresh()


def search_finds_setting():
    """Telegram's own settings search finds a row of AstraGram and opens its page at the row."""
    d.click('^(Настройки|Settings)$')
    time.sleep(2)
    d.click('^(Поиск.*|Search.*)$')
    time.sleep(1)
    fields = [n for n in d.nodes() if n['cls'].endswith('EditText')]
    assert fields, 'no search field'
    d.write('AstraGram')
    expect('AstraGram')
    d.shot('search_results')
    row = [n for n in d.nodes() if re.search('AstraGram', n['text']) and not n['cls'].endswith('EditText')][-1]
    d.tap(row['x'], row['y'])
    time.sleep(0.4)
    d.shot('search_opened')
    assert not [n for n in d.nodes() if n['cls'].endswith('EditText')], 'the search is still there'


def soundpad_outside_call():
    """Outside a call only the person hears the sounds, and the sheet says so; no white strip under it (for the eyes)."""
    d.opened('page:7010', 4)
    expect('слышите только вы|Only you hear')


def deleted_nothing_found():
    number = int(time.time()) % 100000 + 900000
    do('do:new:990000002:%d:Возьми зонтик' % number)
    d.opened('remove:990000002:%d' % number, 3)
    d.opened('page:30', 4)
    d.click('^(Все чаты|All Chats)')
    d.click('^(Поиск|Search)$')
    d.write('zzqq')
    time.sleep(1.5)
    expect('Ничего не найдено|Нет результатов|No results')


def iphone_hides_compose():
    """Hide "New Message" works in the iPhone look too."""
    iphone()
    expect('Новое сообщение|New Message')
    do('set:hideComposeButton=true')
    d.fresh()
    no('Новое сообщение|New Message')


def look_cancel():
    """Cancel of the restart leaves the look and its switch as they were."""
    d.opened('page:1010', 4)
    d.click('^(Оформление как на iPhone|iPhone Look)')
    expect('запустится заново|app starts again')
    d.click(CANCEL)
    time.sleep(1.5)
    assert not setting('iosLook'), 'the switch stayed on'


def iphone_dark_tabs():
    """For the eyes: in a dark theme only the chosen tab is filled, the menu has round corners."""
    iphone()
    do('theme:night')
    d.opened('settings', 3)
    d.back()
    time.sleep(1.5)
    d.shot('dark_tabs')
    more = d.find('Ещё|Другие|More options')
    if more:
        d.tap(more['x'], more['y'])
        d.shot('dark_menu')


def iphone_typing():
    """For the eyes: what stands beside the message field while one types in the iPhone look."""
    iphone()
    d.opened('chat:%d' % ALICE)
    d.typed('Hello')
    assert d.find('^Hello'), 'no text in the field'


def donation_out_of_range():
    d.opened('page:1032', 4)
    d.click('^(Другая сумма|Other Amount)$')
    time.sleep(1)
    d.write('20000')
    d.click(OK)
    d.shot('donation_says_why')  # for the eyes: the note leaves before its text can be read
    assert not d.find('my.telegram|звёзд за|Stars for'), 'a payment opened'


def reset_keeps_ai_address():
    address = 'https://example.org/v1'
    do('do:json:aiEndpoint="%s"' % address)
    d.opened('page:1033', 4)
    for _ in range(3):  # the last rows of the page
        d.shell('input swipe 540 1700 540 700 400')
        time.sleep(0.8)
    d.click('^(Сбросить настройки|Reset AstraGram)')
    expect('Шаблоны, фильтры|Templates, filters')
    yes = [n for n in d.nodes() if re.search('^(Сбросить|Сброс|Reset|ОК|OK)$', n['text'])]
    assert yes, 'no button: %s' % d.texts()[:30]
    d.tap(yes[-1]['x'], yes[-1]['y'])
    time.sleep(2)
    assert setting('aiEndpoint') == address, 'the address is gone: %s' % setting('aiEndpoint')


def gift_pictures():
    """For the eyes: the gifts' pictures stand in the tab "Gifts" also where the phone draws emoji without motion."""
    d.opened('profile:0', 5)
    for _ in range(2):
        d.shell('input swipe 540 1700 540 900 500')
    expect('^(Подарки|Gifts)')
    time.sleep(2)


def all_scenes():
    android = ('set:hideComposeButton=false', 'look:android')
    return [scene(search_finds_setting), scene(look_cancel, 'look:android'), scene(iphone_hides_compose, *android), scene(iphone_typing, *android),
            scene(iphone_dark_tabs, 'theme:day', *android), scene(soundpad_outside_call), scene(deleted_nothing_found), scene(donation_out_of_range),
            scene(reset_keeps_ai_address, 'do:json:aiEndpoint=""'), scene(gift_pictures)]


def run(drive):
    global d
    d = drive
    for each in all_scenes():
        d.step(each)
