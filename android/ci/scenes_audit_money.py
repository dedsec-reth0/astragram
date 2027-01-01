"""Own values, gifts and the transfer file, the fixes of this round, with the offline account. Uses the helpers of scenes_profile.py; run(d)."""
import time
import scenes_profile as s
from scenes_profile import GIFTS, SELF, clean, expect_row, gifts, history, inside, made_up, offer, own, ownset, prefs, saved_file, scroll_to, tap_row, until

d = None


def card_places():
    names = [n for n in inside('ls shared_prefs').split() if n.startswith('wallet_card_stickers_') and n.endswith('_astra_%d.xml' % SELF)]
    return prefs(names[0][:-4]) if names else {}


def transfer_card_collections():
    """The gifts on the balance's card and in collections come with the file; broken ones do not."""
    clean()
    card = [{'ref': GIFTS[0], 'x': 0.25, 'y': 0.5, 'angle': 0.1, 'scale': 0.8, 'color': True}, {'ref': GIFTS[0], 'x': 0.5, 'y': 0.5, 'angle': 0, 'scale': 0.8},
            {'ref': 'x1', 'x': 0.5, 'y': 0.5, 'angle': 0, 'scale': 0.8}, {'ref': GIFTS[1], 'x': 7, 'y': 0.5, 'angle': 0, 'scale': 0.8}]
    try:
        offer(made_up(card=card, collections={'5': [GIFTS[1], GIFTS[0], GIFTS[1], '../a'], 'no': [GIFTS[0]], '6': []}))
        until(lambda: gifts().get('collections') == {'5': [GIFTS[1], GIFTS[0]]}, lambda: 'collections: %s' % gifts().get('collections'))
        places = until(card_places, 'no card was stored')
        assert places.get('style') == GIFTS[0] and [k for k in places if k[0] in 'or'] == [GIFTS[0]], 'the card: %s' % places
        file, _ = saved_file()
        assert file['account']['collections'] == {'5': [GIFTS[1], GIFTS[0]]}, file['account'].get('collections')
        assert 'card' in file['account'], 'the file has no card'
        d.opened('gram', 5)
        d.shot('transfer_card')
    finally:
        d.shell('am force-stop ' + d.APP)
        inside('rm -f shared_prefs/wallet_card_stickers_*_astra_%d.xml' % SELF)
        d.launch()


def transfer_waits_for_gram():
    """No file is made while Gram is on its way: the other device would never get back what did not arrive."""
    clean('pending', 'page:1033')
    time.sleep(2)
    scroll_to('Забрать с другого устройства|Take from Another|Get from Another')
    tap_row('Перенести на другое устройство|Transfer to Another Device', 3)
    time.sleep(1)
    d.click('^(Отправить|Send)$')
    found = d.wait('Gram ещё отправляются|Gram is still being sent', 4)
    d.shot('transfer_gram_pending')
    assert found, 'the file was made: %s' % d.texts()[:30]


def gram_pending_key():
    """A transfer has the key it is repeated with; the one on its way is off the balance."""
    clean('pending')
    found = until(lambda: [e for e in history('gram') if e.get('state') == 'pending'], 'nothing is pending')
    assert len(found[-1].get('key', '')) == 36, 'no key: %s' % found
    d.shot('gram_pending')


def rating_cleared():
    """Without a rating there is no progress of one."""
    clean(ownset(ratingPoints=62711, ratingNext=90000), 'own')
    expect_row('Прогресс рейтинга|Rating Progress', '62711/90000')
    tap_row('Рейтинг|Rating')
    ok = d.wait(s.OK, 8)
    time.sleep(0.5)
    d.shell('input keyevent 123 67 67 67 67')
    d.tap(ok['x'], ok['y'])
    until(lambda: 'rating' not in own(), 'the rating is still there')
    assert 'ratingPoints' not in own() and 'ratingNext' not in own(), 'the progress is left: %s' % own()
    time.sleep(1)
    d.shot('rating_cleared')
    assert not d.find('^(Прогресс рейтинга|Rating Progress)'), 'the row of the progress is left'


def taken_back_once():
    """Taking a gift back pays its Stars once."""
    s.gift_taken_back()
    time.sleep(2)
    returned = [e for e in history('starsHistory') if e['kind'] == 'returned']
    assert len(returned) == 1, 'paid %d times' % len(returned)
    assert not gifts().get('lost'), 'it is still waited for: %s' % gifts().get('lost')


SCENES = [transfer_card_collections, transfer_waits_for_gram, gram_pending_key, rating_cleared, taken_back_once]


def run(drive):
    global d
    d = drive
    s.d = drive
    if not d.step(s.keep):
        return
    try:
        for each in SCENES:
            d.step(each)
    finally:
        s.put_back()
        inside('rm -rf files/astra_keep files/transfer-in.json files/transfer-out.json')
        d.fresh()
