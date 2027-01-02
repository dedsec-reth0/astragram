"""What came with Telegram 13.5.0, with the offline account: messages without bubbles, the chat with login codes during
a call, the gift market. Uses the helpers of scenes_chats.py; run(d)."""
import time
import scenes_chats as s
from scenes_chats import ALICE, LEV, chat, do, new_id, no, scene

d = None
CODES = 777000


def style_switch():
    """The switch of the appearance screen, touched by hand."""
    d.opened('appearance', 5)
    d.shot('style_theme')
    n = d.find('^(Вид сообщений|Message Style|Messages?.*)$')
    assert n, 'no choice of the style: %s' % d.texts()[:40]
    d.tap(785, n['y'] + 180)  # the two pictures under the heading have no texts of their own
    time.sleep(3)
    d.shot('style_plain')
    assert 'compactMode" value="true' in d.as_text('cat shared_prefs/mainconfig.xml'), 'the choice was not saved'


def plain_chats():
    """Chats without bubbles: AstraGram's own marks stay, by day and by night."""
    do('style:1')
    number = new_id()
    do('new:%d:%d:Первая запись' % (LEV, number))
    d.opened('edit:%d:%d:Вторая запись' % (LEV, number), 3)
    d.fresh()
    for theme in ('day', 'night'):
        d.opened('theme:' + theme, 4)
        for person, name in ((LEV, 'edited'), (ALICE, 'alice'), (-990000500, 'group')):
            d.fresh()
            chat(person)
            d.shot('plain_%s_%s' % (name, theme))
            if person == LEV:
                d.message('Вторая запись')
                d.shot('plain_edited_low_%s' % theme)
                assert d.find('Первая запись'), 'no previous text: %s' % d.texts()[:30]
    d.fresh()
    chat(ALICE)
    n = d.message('адрес')
    d.tap(n['x'], n['y'])
    time.sleep(1)
    d.shot('plain_menu')
    d.click('^AstraGram$', 6)
    time.sleep(1)
    d.shot('plain_astra_menu')


def plain_ios():
    """The iPhone look together with messages without bubbles."""
    do('style:1')
    d.opened('look:ios', 3)
    try:
        d.fresh()
        chat(ALICE)
        d.shot('plain_ios')
        assert d.message('адрес'), 'no messages'
    finally:
        d.opened('look:android', 3)


def codes_list():
    """The list of chats: the code under the chat's name goes away with the start of a call and comes back after it."""
    do('new:%d:%d:Код для входа: 48213. Никому его не говорите.' % (CODES, new_id()))
    d.fresh()
    d.shot('codes_list')
    def preview():
        return [r['text'] for r in s.rows('preview') if r['id'] == CODES]
    do('call:true')
    d.shot('codes_list_call')
    during = preview()
    do('call:false')
    d.shot('codes_list_after')
    after = preview()
    assert during == ['Скрыто во время звонка'], 'the code is in the list during a call: %s' % during
    assert after and after[0].startswith('Код для входа'), 'the code stays hidden after the call: %s' % after


def codes_hidden():
    """During a call the chat with login codes is not opened; without one it is."""
    do('call:true')
    chat(CODES)  # a protected window: no pictures
    assert d.top_name() == 'SecurityCodeChatHiddenActivity', 'the chat is open during a call: %s' % d.top_name()
    d.back()
    chat(ALICE)
    assert d.top_name() == 'ChatActivity', 'another chat is hidden too: %s' % d.top_name()
    d.back()
    do('call:false')
    chat(CODES)
    assert d.top_name() == 'ChatActivity', 'the chat stays hidden after the call: %s' % d.top_name()


def market():
    """The row of the settings and the market's own screen; there is no server, so it stays without gifts."""
    d.opened('settings0', 5)
    n = d.scroll_to('^(Маркет подарков|Рынок подарков|Gift Market|Маркет|Market)')
    d.shot('market_row')
    assert n, 'no row in the settings: %s' % d.texts()[:40]
    d.tap(n['x'], n['y'])
    time.sleep(5)
    d.shot('market')
    assert d.top_name() == 'ResaleGiftsFragment', 'not the market: %s' % d.top_name()


def ghost_voice():
    """With the ghost on Telegram's server is not asked for the text of a voice message: its sender would see it as played.
    The same tap with the ghost off does ask, so the check would notice a request."""
    short, long = new_id(), new_id()

    def tap(number):
        """Whether the server was asked, and whether a toast was shown."""
        tapped, asked = 'tapped transcribe %d true' % number, 'asked transcribeAudio %d' % number

        def count(line):
            return sum(each.strip() == line for each in s.log())
        before, asked_before, toast = count(tapped), count(asked), False
        do('transcribe:%d' % number, seconds=1)
        end = time.time() + 12
        while time.time() < end:  # the emulator may be slow; a toast is gone after a few seconds
            toast = toast or 'Toast' in d.shell('dumpsys window windows')
            time.sleep(0.5)
        d.shot('ghost_voice_%d' % number)
        assert count(tapped) > before, 'no button at the message: %s' % s.log()[-20:]
        return count(asked) > asked_before, toast

    do('json:hideMessageContentsRead=true', 'premium:true', 'voice:%d:%d:5' % (LEV, short), 'voice:%d:%d:6000' % (LEV, long))
    chat(LEV, 10)
    assert not tap(short)[0], 'the server was asked about the short one'
    d.fresh()
    do('premium:true')
    chat(LEV, 10)
    asked, toast = tap(long)
    assert not asked, 'the server was asked about the long one'
    assert toast, 'it does not say why there is no text'
    d.fresh()
    do('json:hideMessageContentsRead=false', 'premium:true')
    chat(LEV, 10)
    assert tap(long)[0], 'no request with the ghost off: the check sees nothing'


def all_scenes():
    return [
        scene(style_switch, 'style:0'),
        scene(plain_chats, 'style:0'),
        scene(plain_ios, 'style:0'),
        scene(codes_list, 'call:false'),
        scene(codes_hidden, 'call:false'),
        scene(market),
        scene(ghost_voice, 'json:hideMessageContentsRead=false'),
    ]


def run(drive):
    global d
    d = drive
    s.d = drive
    d.top_name = lambda: s.top().split('.')[-1]
    d.shell('svc power stayon true; settings put system screen_off_timeout 1800000')
    for each in all_scenes():
        d.step(each)
