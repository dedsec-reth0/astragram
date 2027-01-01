"""The profile, money, gifts, streaks, looks and the transfer between a person's own devices, on the offline account.

Every scenario starts from the same own values and settings: they are kept aside once and put back before each one."""
import json
import re
import struct
import time
import xml.etree.ElementTree as xml

d = None  # the drive module

SELF, ALICE, MARK, SONYA, LEV, NIKA = 990000100, 990000001, 990000002, 990000003, 990000004, 990000005
CHANNEL = 990000600
NANO = 10 ** 9
OK = '^(ОК|OK)$'
GIFTS = ['o5922558454332916696', 'o5992502615223568003', 'o5956217000635139069', 'o5935895822435615975', 'o5969796561943660080', 'r11', 'r13']


# What the app has stored.

def inside(command, data=None):
    """Runs a command in the app's folder as the app and returns what it says."""
    if d.RELEASE:
        uid = d.shell('stat -c %u /data/data/' + d.APP).strip()
        full = "su %s sh -c 'cd /data/data/%s && %s'" % (uid, d.APP, command)
    else:
        full = "run-as %s sh -c '%s'" % (d.APP, command)
    return d.adb('shell', full, data=data).decode('utf-8', 'replace')


def prefs(name):
    text = inside('cat shared_prefs/%s.xml' % name)
    if '<map' not in text:
        return {}
    result = {}
    for each in xml.fromstring(text[text.index('<map'):].encode('utf-8')):
        result[each.get('name')] = each.text or '' if each.tag == 'string' else each.get('value')
    return result


def stored(name, key):
    text = prefs(name).get(key)
    return json.loads(text) if text else None


def own():
    return stored('astragram_own', 'values%d' % SELF) or {}


def history(kind):
    return stored('astragram_own', '%s%d' % (kind, SELF)) or []


def setting(name, default=None):
    return (stored('astragram', 'settings') or {}).get(name, default)


def gifts():
    return stored('astragram_gifts', str(SELF)) or {}


def streaks():
    return (stored('astragram_streaks', str(SELF)) or {}).get('streaks', {})


def until(check, what, seconds=8):
    """The preferences are written a moment after the change."""
    end = time.time() + seconds
    while True:
        value = check()
        if value:
            return value
        assert time.time() < end, what() if callable(what) else what
        time.sleep(1)


def keep():
    d.fresh()
    d.opened('values', 5)
    d.shell('am force-stop ' + d.APP)
    inside('rm -rf files/astra_keep; mkdir -p files/astra_keep; cp shared_prefs/astra*.xml files/astra_keep/')
    assert 'astragram_own.xml' in inside('ls files/astra_keep'), 'nothing was kept aside'
    d.fresh()


def put_back():
    d.shell('am force-stop ' + d.APP)
    inside('test -f files/astra_keep/astragram_own.xml && rm -f shared_prefs/astra* && cp files/astra_keep/*.xml shared_prefs/')


def clean(*commands):
    put_back()
    d.fresh()
    for each in commands:
        d.opened(each, 2.2)


def ownset(**values):
    return 'ownset:' + json.dumps(values)


# The screen.

def rows(title, value, found):
    """A row is one text with both parts or two texts beside each other."""
    if d.find(r'^(%s)\W*[:\n]\s*(%s)' % (title, value), found):
        return True
    names = [n for n in found if re.search('^(%s)$' % title, n['text'], re.I)]
    values = [n for n in found if re.search(value, n['text'], re.I)]
    return any(abs(a['y'] - b['y']) < 90 and a is not b for a in names for b in values)


def expect_row(title, value, seconds=15):
    end = time.time() + seconds
    while True:
        found = d.nodes()
        if rows(title, value, found):
            return
        assert time.time() < end, 'no row "%s" with "%s": %s' % (title, value, [n['text'] for n in found][:50])
        time.sleep(1)


def expect(pattern, seconds=12):
    n = d.wait(pattern, seconds)
    assert n, 'no "%s": %s' % (pattern, d.texts()[:50])
    return n


def scroll_to(pattern, tries=12):
    """Like the drive's, but knows the end of a page: its last row stays low on the screen."""
    before = None
    for _ in range(tries):
        found = d.nodes()
        n, now = d.find(pattern, found), [(each['text'], each['y']) for each in found]
        if n and (250 < n['y'] < 2200 or now == before and n['y'] < 2340):
            return n
        assert now != before, 'the page has no "%s": %s' % (pattern, d.texts()[:50])
        before = now
        d.shell('input swipe 540 1700 540 900 500')
        time.sleep(0.8)
    raise AssertionError('did not scroll to "%s": %s' % (pattern, d.texts()[:50]))


def tap_row(title, tries=12):
    n = scroll_to('^(%s)($|[:\\n])' % title, tries)
    d.tap(n['x'], n['y'])


def fill(text):
    """Types over what the field of a dialog has."""
    ok = expect(OK, 8)
    time.sleep(0.5)
    d.shell('input keyevent 123 ' + ' '.join(['67'] * 30))
    d.write(text)
    d.tap(ok['x'], ok['y'])  # with a real keyboard connected the dialog does not move


def colourful():
    """The share of the screen's points that are not gray."""
    raw = d.adb('exec-out', 'screencap')
    width, height = struct.unpack('<II', raw[:8])
    start = len(raw) - width * height * 4
    assert start in (12, 16), 'an unknown picture'
    points = range(start, len(raw) - 4, 4 * 97)
    return sum(max(raw[i:i + 3]) - min(raw[i:i + 3]) > 30 for i in points) / len(points)


# The transfer. Finding the file in Saved Messages needs Telegram's server; everything after that is here.

def saved_file():
    inside('rm -f files/transfer-out.json')
    d.opened('transfer:save', 3)
    text = until(lambda: inside('cat files/transfer-out.json 2>/dev/null').strip(), 'no transfer file was written')
    return json.loads(text), text


def offer(file, accept=True):
    """Gives the app a file as if it came from another device, and answers its question."""
    data = json.dumps(file).encode('utf-8')
    inside('mkdir -p files; cat > files/transfer-in.json', data)
    assert inside('wc -c < files/transfer-in.json').strip() == str(len(data)), 'the file did not get into the app'
    d.opened('transfer:offer', 3)
    button = expect('^(Перенести|Transfer)$')
    if accept:
        d.tap(button['x'], button['y'])
        time.sleep(1)


def made_up(settings=None, **account):
    return {'format': 'ayugram-ios-backup', 'version': 1, 'peerIds': 'ios', 'settings': settings or {},
            'transfer': {'device': 'aa' * 12, 'platform': 'ios', 'date': int(time.time()) - 600}, 'account': dict({'id': str(SELF)}, **account)}


def entries(list):
    return [(e['kind'], int(e['amount']), int(e['date']), int(e.get('user') or 0)) for e in list if e.get('state') not in ('failed', 'pending')]


FULL = dict(nanograms=3 * NANO, checkStyle='crown', phonePrice=4100 * NANO, ratingPoints=62711, ratingNext=90000, awards={'premium': 12, 'boost': 5},
            channelId=CHANNEL, channelName='@space_demo', giftPrices={GIFTS[0]: 15 * NANO})


def transfer_round_trip():
    """What one device saves the other gets: values, histories and settings are the same after the way there and back."""
    clean(ownset(**FULL), 'set:showMessageSeconds=true')
    time.sleep(1)
    before, stars, gram = own(), entries(history('starsHistory')), entries(history('gram'))
    assert before.get('checkStyle') == 'crown' and stars and gram, 'the account is not set up: %s' % before
    file, _ = saved_file()
    assert file['format'] == 'ayugram-ios-backup' and file['peerIds'] == 'ios' and file['transfer']['platform'] == 'android', file['transfer']
    assert file['account']['id'] == str(SELF) and file['settings']['showMessageSeconds'] is True
    assert file['account']['own']['channelName'] == 'space_demo', 'the iPhone app draws the @ itself'
    d.opened(ownset(stars=1, rating=7, tag=None, checkStyle=None, phone='+888 1111 1111', awards=None), 2)
    d.opened('set:showMessageSeconds=false', 2)
    until(lambda: own().get('rating') == 7, 'the values did not change')
    file['transfer'].update(device='bb' * 12, platform='ios')
    inside('rm -f files/transfer-in.json')
    offer(file, accept=False)
    expect('iPhone')
    d.shot('transfer_question')
    d.click('^(Не сейчас|Not Now)$')
    time.sleep(1.5)
    assert own().get('rating') == 7, 'refused, and still taken'
    offer(file)
    d.shot('transfer_done')
    until(lambda: own() == before, lambda: 'other values: %s, wanted %s' % (own(), before))
    assert entries(history('starsHistory')) == stars, 'another history of stars'
    assert entries(history('gram')) == gram, 'another history of Gram'
    assert setting('showMessageSeconds') is True, 'the setting did not come'


def transfer_hides():
    """The file stays in a chat: no AI key and nobody hidden is in it."""
    clean('hide:%d' % MARK)
    offer(made_up({'lockedChats': [MARK, LEV], 'ghostExceptions': [MARK]}))
    until(lambda: LEV in setting('lockedChats', []), 'the locked chats did not come')
    file, text = saved_file()
    assert file['settings'].get('aiApiKey') == '', 'the AI key is in the file'
    assert file['settings']['lockedChats'] == [LEV], file['settings']['lockedChats']
    assert str(MARK) not in text, 'the hidden person is in the file'
    assert any(int(e['amount']) == 5500000000 for e in file['account']['gram']['operations']), 'the operation itself is lost'
    d.opened(ownset(channelId=CHANNEL, channelName='@space_demo'), 2)
    d.opened('hide:%d' % -CHANNEL, 2)
    file, text = saved_file()
    assert str(CHANNEL) not in text and 'space_demo' not in text, 'the hidden channel is in the file'
    d.shot('transfer_hidden_chats')


def transfer_bad_values():
    """Of a broken file only what could have been typed here is taken."""
    clean()
    bad = {'stars': -5, 'rating': 1000, 'nanograms': -1, 'wallet': 1500000000, 'phone': '8' * 33, 'tag': 't' * 17, 'checkStyle': 'skull', 'ratingPoints': 90, 'ratingNext': 50,
           'channelId': 5, 'usernames': ['ab', 'ok_name1', '1bad', 'OK_NAME1'], 'freeUsernames': ['other_name'], 'awards': {'boost': 10000, 'premium': 12, 'hacker': 5},
           'giftPrices': {'o1': 100, 'x1': 5, '../a': 3}, 'made_up_key': 1}
    now = int(time.time()) - 60
    stars = [{'kind': 'hack', 'amount': 5, 'date': now}, {'kind': 'topUp', 'amount': 0, 'date': now}, {'kind': 'topUp', 'amount': -4, 'date': now}, {'kind': 'topUp', 'amount': 9, 'date': 0}, 7,
             {'kind': 'topUp', 'amount': 321, 'date': now, 'id': 'good'}]
    offer(made_up(own=bad, stars=stars, gram={'operations': [{'kind': 'sent', 'amount': -1, 'date': now}, {'kind': 'received', 'amount': 700000000, 'date': now}]}))
    wanted = {'wallet': 1500000000, 'usernames': ['ok_name1'], 'awards': {'premium': 12}, 'giftPrices': {'o1': 100}}
    until(lambda: own() == wanted, lambda: 'taken: %s' % own())
    assert [e[:2] for e in entries(history('starsHistory'))] == [('topUp', 321)], history('starsHistory')
    assert [e[:2] for e in entries(history('gram'))] == [('received', 700000000)], history('gram')
    d.opened('own', 4)
    d.shot('transfer_bad_values')


def transfer_wrong_files():
    """A file of another app changes nothing; one of another account brings only settings; one without values leaves them."""
    clean()
    before, stars = own(), history('starsHistory')
    file = made_up({'showMessageSeconds': True}, own={'stars': 5}, stars=[])
    offer(dict(file, format='something-else'))
    d.shot('transfer_wrong_format')
    assert own() == before and not setting('showMessageSeconds', False), 'a file of something else was taken'
    offer(dict(file, account=dict(file['account'], id='990000555')))
    until(lambda: setting('showMessageSeconds') is True, 'the settings did not come')
    assert own() == before and history('starsHistory') == stars, 'the values of another account were taken'
    offer(made_up({'exactNumbers': True}))
    until(lambda: setting('exactNumbers') is True, 'the settings did not come')
    assert own() == before and history('starsHistory') == stars, 'a file without values took them away'


def transfer_keeps_protection():
    """A file cannot switch protection off, connect the server, give an AI address or unlock a chat."""
    clean('set:clipboardLocalOnly=true', 'set:hideOwnPhone=true', 'set:serverConnection=false')
    offer(made_up({'lockedChats': [LEV]}))
    until(lambda: setting('lockedChats') == [LEV], 'the locked chat did not come')
    address = setting('aiEndpoint')
    off = ['warnSuspiciousLinks', 'stripLinkTrackers', 'clipboardLocalOnly', 'hideOwnPhone', 'showOthersVisualMarks']
    file = dict({name: False for name in off}, serverConnection=True, aiEndpoint='https://example.invalid/v1', aiApiKey='made-up', showMessageSeconds=True, lockedChats=[NIKA])
    offer(made_up(file))
    until(lambda: setting('showMessageSeconds') is True, 'the file was not taken')
    left = [name for name in off if setting(name) is not True]
    assert not left, 'switched off by a file: %s' % left
    assert setting('serverConnection') is False, 'a file connected the server'
    assert setting('aiEndpoint') == address and not setting('aiApiKey') and 'aiKeySealed' not in prefs('astragram'), 'the AI address or key came from a file'
    assert sorted(setting('lockedChats')) == [LEV, NIKA], setting('lockedChats')
    d.opened('page:1003', 5)


def transfer_row():
    """The row in the settings puts the file into Saved Messages."""
    clean('page:1033')
    time.sleep(2)
    scroll_to('Забрать с другого устройства|Take from Another|Get from Another')
    d.shot('transfer_rows')
    tap_row('Перенести на другое устройство|Transfer to Another Device', 3)
    time.sleep(1)
    d.shot('transfer_confirm')
    d.click('^(Отправить|Send)$')
    time.sleep(2)
    d.opened('chat:%d' % SELF, 5)
    expect('Настройки и профиль AstraGram с Android|AstraGram settings and profile from Android|AstraGram-transfer')


def reset_keeps_locks():
    """The reset brings the defaults back and leaves the chats locked."""
    clean('set:showMessageSeconds=true')
    offer(made_up({'lockedChats': [LEV]}))
    until(lambda: setting('lockedChats') == [LEV] and setting('showMessageSeconds') is True, 'not set up')
    d.opened('page:88', 4)
    d.shot('settings_reset_question')
    d.click('^(Сбросить|Сброс|Reset)$')
    until(lambda: setting('showMessageSeconds') is False, 'nothing was reset')
    assert setting('lockedChats') == [LEV], 'the reset unlocked a chat'


# Own values.

def own_values():
    clean('own')
    time.sleep(1)
    expect_row('Баланс звёзд|Stars Balance', r'50\s?000')
    d.shot('own_values_page')
    tap_row('Баланс звёзд|Stars Balance')
    fill('123456')
    until(lambda: own().get('stars') == 123456, lambda: 'stars: %s' % own().get('stars'))
    assert any(e['kind'] == 'topUp' and int(e['amount']) == 73456 for e in history('starsHistory')), 'the history does not have the change'
    expect_row('Баланс звёзд|Stars Balance', r'123\s?456')
    tap_row('Прогресс рейтинга|Rating Progress')
    fill('62711/90000')
    until(lambda: own().get('ratingNext') == 90000, 'the progress was not taken')
    tap_row('Прогресс рейтинга|Rating Progress')
    fill('100/100')
    time.sleep(1)
    assert own().get('ratingPoints') == 62711, 'a progress without a next level was taken'
    tap_row('Рейтинг|Rating')
    fill('0')
    d.shot('own_values_refused')
    time.sleep(1)
    assert own().get('rating') == 42, 'the rating 0 was taken'
    tap_row('Подаренный Premium|Gifted Premium')
    fill('12')
    until(lambda: own().get('awards') == {'premium': 12}, lambda: 'awards: %s' % own().get('awards'))
    d.shot('own_values_awards')


def own_values_reset():
    clean('own')
    time.sleep(1)
    tap_row('Вернуть настоящие|Bring Back the Real Ones')
    time.sleep(1)
    d.shot('own_values_reset_question')
    assert own().get('stars') == 50000, 'reset before the answer'
    d.click('^(Вернуть|Bring Back)$')
    until(lambda: not [k for k in ('stars', 'rating', 'phone', 'wallet', 'isChecked', 'usernames') if k in own()], lambda: 'left: %s' % own())


def settings_header():
    """Telegram's settings show the own values, and three taps on the name open their page."""
    clean('set:showOwnVisualMarks=true', 'settings0')
    time.sleep(3)
    found = d.nodes()
    text = ' | '.join(n['text'] for n in found)
    assert re.search(r'\+888 0123 4567', text) and '@astra_demo' in text, text[:900]
    assert '✎' in text, 'the own values have no mark: %s' % text[:900]
    d.shot('settings_own_values')
    name = d.find('^Тест', found)
    assert name, 'no name: %s' % text[:400]
    for _ in range(3):
        d.shell('; '.join(['input tap %d %d' % (name['x'], name['y'])] * 3))
        if d.wait('^(Свои значения|Your Own Values)$', 5):
            break
    else:
        raise AssertionError('three taps opened nothing: %s' % d.texts()[:30])
    d.shot('settings_three_taps')
    d.back()
    scroll_to(r'50[\s,]?000')


def earnings_to_wallet():
    clean(ownset(nanograms=3500000000), 'earnings')
    time.sleep(3)
    assert re.search(r'3[.,]\s?5', ' '.join(d.texts())), 'no balance: %s' % d.texts()[:30]
    d.shot('earnings')
    d.click('^(Вывести|Вывод|Вывести средства|Withdraw)$')
    until(lambda: own().get('wallet') == 29 * NANO, lambda: 'wallet: %s' % own().get('wallet'))
    assert not own().get('nanograms'), 'the income stayed: %s' % own()
    assert any(e.get('withdrawal') and int(e['amount']) == 3500000000 for e in history('gram')), 'the wallet has no record of it'
    d.shot('earnings_withdrawn')
    d.opened('gram', 6)
    d.save_texts('earnings_wallet')
    expect('Вывод дохода|Income Withdrawal|Withdrawal')


def check_style():
    clean(ownset(checkStyle='crown'), 'profile:0')
    time.sleep(2)
    n = scroll_to('Корона|Crown')
    d.shot('own_badge_row')
    d.tap(n['x'], n['y'])
    d.click('^(Изменить|Change)$')
    time.sleep(1)
    d.shot('own_badge_styles')
    d.click('Молния|Bolt')
    until(lambda: own().get('checkStyle') == 'bolt', lambda: 'style: %s' % own().get('checkStyle'))
    scroll_to('Молния|Bolt')


def rating_badge():
    clean(ownset(ratingPoints=62711, ratingNext=90000), 'profile:0')
    n = expect('(Level|Уровень|рейтинг)\\D*42$')
    d.shot('own_rating_badge')
    d.tap(n['x'], n['y'])
    time.sleep(3)
    d.save_texts('own_rating')
    # The bar's bubble with 62.7K / 90K is drawn without a text: it is for the picture.
    expect('(Level|Уровень) 43')


def number_price():
    clean(ownset(phonePrice=4100 * NANO), 'profile:0')
    time.sleep(2)
    n = scroll_to(r'\+888 0123 4567')
    d.shot('own_number_row')
    d.tap(n['x'], n['y'])
    time.sleep(3)
    d.save_texts('own_number_card')
    text = ' '.join(d.texts())
    assert re.search(r'4[\s,.]?100\s?TON', text) and re.search('видите только вы|Only you see', text), text[:600]


def gift_price():
    clean(ownset(giftPrices={each: 4100 * NANO for each in GIFTS}), 'gift:%d:0' % SELF)
    time.sleep(3)
    d.save_texts('own_gift_price')
    expect(r'4[\s,.]?100\s?TON')


# Gifts.

def gift_taken_back():
    """A gift the user gave goes from the friend's profile, and its stars return."""
    clean()
    count = own()['stars']
    for index in range(3):
        d.opened('gift:%d:%d' % (ALICE, index), 5)
        if d.find('С днём рождения'):
            break
        d.back()
    else:
        raise AssertionError('the given gift is not on the profile: %s' % d.texts()[:30])
    dots = [n for n in d.nodes() if n['x'] > 930 and n['y'] > 60 and re.search('Go back|Назад|More|Ещё', n['text'])]
    assert dots, 'no menu: %s' % d.texts()[:30]
    d.tap(dots[-1]['x'], dots[-1]['y'])
    time.sleep(1)
    d.shot('gift_given_menu')
    d.click('^(Забрать подарок|Take the Gift Back)$')
    time.sleep(1)
    d.shot('gift_take_back_question')
    d.click('^(Забрать|Take Back)$')
    until(lambda: not [e for e in gifts().get('received', {}).get(str(ALICE), []) if e['id'] == 12], 'the gift is still on the profile')
    until(lambda: own()['stars'] > count, 'the stars did not return')
    assert any(e['kind'] == 'returned' for e in history('starsHistory')), 'the history has no return'


def gift_anonymous():
    clean()
    before = gifts()
    count = len(before['mine']) + len(before['mineReceived'])
    d.opened('giveaway:1', 5)
    d.click('Алиса|Марк|Соня', 8)
    time.sleep(3)
    d.shot('gift_anonymous_ask')
    d.click('^(Анонимно|Anonymously)$')
    until(lambda: len(gifts()['mine']) + len(gifts()['mineReceived']) == count - 1, 'the gift stayed on the own profile')
    time.sleep(2)


# Looks.

def plus_page():
    clean('page:1019')
    time.sleep(3)
    d.shot('plus_page')
    for title in ('Готовые виды|Presets', 'Рамка аватарки|Avatar Frame', 'Фон профиля|Profile Background'):
        scroll_to('^(%s)' % title)
    d.shot('plus_page_look')
    tap_row('Фон профиля|Profile Background')
    time.sleep(1.5)
    d.shot('plus_backgrounds')
    assert len(d.texts()) >= 6 and d.find('^(Отмена|Cancel)$'), 'no choice of backgrounds: %s' % d.texts()[:30]


def own_plus_look():
    """The own look on the profile and in Telegram's settings."""
    clean()
    d.opened('look:%d:%s' % (SELF, '{"background":"aurora","frame":"fire","name":[16766720,16752640],"badge":"plus"}'), 3)
    assert 'aurora' in json.dumps(prefs('astragram_own')), 'the look was not stored'
    d.opened('profile:0', 6)
    expect('Тест')
    d.shot('own_look_profile')
    d.opened('settings0', 6)
    expect('Тест')


def local_premium():
    """The switch opens what Premium gives, and goes back."""
    clean('page:1010')
    was = bool(setting('localPremium', False))
    tap_row('Локальный Premium|Local Premium')
    until(lambda: setting('localPremium') is (not was), 'the switch did nothing')
    time.sleep(3)
    d.shot('local_premium_welcome')
    if not d.find('^(Локальный Premium|Local Premium)$'):
        d.back()
    tap_row('Локальный Premium|Local Premium')
    until(lambda: setting('localPremium') is was, 'the switch does not go back')


def chat_list_title():
    clean('page:173')
    fill('My chats')
    until(lambda: setting('chatListTitle') == 'My chats', lambda: 'title: %s' % setting('chatListTitle'))
    d.fresh()
    expect('^My chats$')


def monochrome():
    row = 'Монохромное оформление|Monochrome Look'
    clean('page:1010')
    n = scroll_to('^(%s)' % row)
    before = colourful()
    d.shot('monochrome_off')
    d.tap(n['x'], n['y'])
    until(lambda: setting('monochrome') is True, 'the switch did nothing')
    d.opened('page:1010', 3)
    scroll_to('^(%s)' % row)
    after = colourful()
    d.shot('monochrome_settings')
    assert before > 0.001 and after < before / 2, 'colors: %.4f before, %.4f after' % (before, after)
    d.opened('chat:%d' % ALICE, 4)
    return 'colors: %.4f before, %.4f after' % (before, after)


def square_avatars():
    clean('page:1011')
    tap_row('Квадратные аватарки[^:\\n]*|Square Avatars[^:\\n]*')
    until(lambda: setting('squareAvatars') is True, 'the switch did nothing')
    d.fresh()
    d.shot('square_avatars_chats')
    d.opened('chat:-990000500', 4)


def calls_tab_under_news():
    """With News in Telegram's look the switch of the calls says why it has no tab."""
    clean('set:newsTabOptIn=true', 'page:1010')
    scroll_to('на их месте «Новости»|News Has Its Place')
    d.shot('calls_switch_under_news')
    d.opened('set:newsTabOptIn=false', 2)
    d.opened('page:1010', 3)
    scroll_to('Вкладка «Звонки»|Calls Tab')
    assert not d.find('на их месте «Новости»|News Has Its Place'), 'the switch speaks of News that is off'


# Streaks.

def streak_start_stop():
    clean('streakof:%d' % SONYA)
    n = expect('^(Начать огонёк|Start a Streak)($|:)')
    d.shot('streak_none')
    d.tap(n['x'], n['y'])
    n = d.wait('^(Только начать|Just Start)$', 5)  # it asks while the bot can be reached
    if n:
        d.shot('streak_start_question')
        d.tap(n['x'], n['y'])
    until(lambda: str(SONYA) in streaks(), 'no streak has started')
    expect_row('Огонёк|Streak', '[01] (день|дней|day)')
    d.shot('streak_started')
    tap_row('Выключить огонёк|Turn Off Streak')
    d.click('^(Выключить|Turn Off)$')
    until(lambda: str(SONYA) not in streaks(), 'the streak is still there')
    expect('^(Начать огонёк|Start a Streak)($|:)')


def streak_counts():
    clean('streak:%d:12' % NIKA)
    d.opened('streakof:%d' % NIKA, 5)
    expect_row('Огонёк|Streak', '13 (дней|days)')
    expect_row('Осталось восстановлений|Restores Left', '5 (из|of) 5')
    expect_row('Вы|You', '3 (из|of) 3')
    d.shot('streak_13_days')
    d.opened('page:1021', 5)
    expect('^(ГОРЯТ|BURNING)$')
    expect('13 (дней|days)')
    d.shot('streaks_all')
    d.opened('chat:%d' % NIKA, 6)


def streak_restored():
    """Yesterday was missed: a restore brings the count back, takes one of five and tells the friend."""
    clean('streak:%d:6:missed' % LEV)
    d.opened('streakof:%d' % LEV, 5)
    expect_row('Огонёк|Streak', '6 (дней|days)')
    d.shot('streak_missed')
    tap_row('Восстановить вчера|Restore Yesterday')
    time.sleep(1)
    d.shot('streak_restore_question')
    d.click('^(Восстановить|Restore)$')
    until(lambda: len(streaks()[str(LEV)]['restores']) == 1, 'no restore was stored')
    d.opened('streakof:%d' % LEV, 5)
    expect_row('Огонёк|Streak', '7 (дней|days)')
    expect_row('Осталось восстановлений|Restores Left', '4 (из|of) 5')
    d.shot('streak_restored_page')
    d.opened('chat:%d' % LEV, 6)
    d.message('(Восстанавливаю наш огонёк|Restoring our streak)', 16)  # the chat opens at the first unread one, far above


def streak_pet():
    clean('streak:%d:12' % NIKA)
    d.opened('petof:%d' % NIKA, 6)
    expect('подряд|in a row')
    assert d.find('13'), 'no count: %s' % d.texts()[:30]
    d.shot('pet')
    d.click('✎')
    fill('Iskra')
    expect('Iskra')
    d.shot('pet_named')
    scroll_to('^(Гардероб|Wardrobe)$')
    for _ in range(2):
        d.shell('input swipe 540 1700 540 900 500')
        time.sleep(1)
    d.shot('pet_wardrobe')
    assert 'Iskra' in json.dumps(prefs('astragram_pets')), 'the name was not stored'


# The keyboard's page and the letters to the developer.

def keyboard_page_languages():
    clean('page:185')
    time.sleep(1)
    tap_row('Выбранные|Chosen')
    time.sleep(2)
    expect(r'^1\. Русский')
    expect(r'^2\. English')
    d.shot('keyboard_languages_numbered')
    d.back()
    themes = prefs('astra_keyboards')
    tap_row('Добавить по ссылке|Add from Link')
    fill('ftp://example.invalid/a.json')
    d.shot('keyboard_bad_link')
    assert prefs('astra_keyboards') == themes, 'a wrong link changed the themes'


def feedback_page():
    clean('page:1030')
    time.sleep(2)
    field = [n for n in d.nodes() if n['cls'].endswith('EditText')]
    assert field, 'no field: %s' % d.texts()[:30]
    n = expect('^(Идея|Idea)$')
    d.tap(n['x'], n['y'])
    d.shot('feedback_idea')
    d.typed('ab')
    n = d.find('^(Отправить|Send|Готово|Done)$') or {'x': 1000, 'y': 200}  # the button can be a sign without a text
    d.tap(n['x'], n['y'])
    time.sleep(2)
    assert d.find('^ab$'), 'two letters were sent: %s' % d.texts()[:30]


def donation():
    clean('page:1032')
    expect('^1000 ')
    d.shot('donation')
    d.click('^(Другая сумма|Other Amount)$')
    expect('Сколько звёзд|How many stars')


# First what protects the person, then what is seen most.
SCENES = [transfer_round_trip, transfer_hides, transfer_bad_values, transfer_wrong_files, transfer_keeps_protection, transfer_row, reset_keeps_locks,
          own_values, own_values_reset, settings_header, earnings_to_wallet, check_style, rating_badge, number_price, gift_price, gift_taken_back, gift_anonymous,
          own_plus_look, plus_page, streak_counts, streak_restored, streak_start_stop, streak_pet,
          local_premium, monochrome, square_avatars, chat_list_title, calls_tab_under_news, keyboard_page_languages, feedback_page, donation]

LIMIT = 30 * 60  # seconds; what is left after them is reported as not run


def run(drive, only=None):
    global d
    d = drive
    if not d.step(keep):
        return
    end = time.time() + LIMIT
    try:
        for i, each in enumerate(each for each in SCENES if not only or each.__name__ in only):
            if time.time() > end:
                left = [scene.__name__ for scene in SCENES[i:]]

                def not_enough_time():
                    raise AssertionError('not run: ' + ', '.join(left))
                d.step(not_enough_time)
                break
            d.step(each)
    finally:
        put_back()
        inside('rm -rf files/astra_keep files/transfer-in.json files/transfer-out.json')
        d.fresh()
