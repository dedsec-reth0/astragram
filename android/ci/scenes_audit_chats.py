"""Chats and protection, the fixes of this round, with the offline account. Uses the helpers of scenes_chats.py; run(d)."""
import time
import scenes_chats as s
from scenes_chats import ALICE, MARK, LEV, chat, do, names, chats, new_id, no, scene, settings

d = None


def message_shot():
    """A picture of a message goes to Android's list of apps to share with."""
    chat(ALICE)
    n = d.message('адрес')
    d.tap(n['x'], n['y'])
    time.sleep(1)
    d.click('^AstraGram$', 6)
    time.sleep(1)
    d.click('^(Скриншот сообщения|Message Shot)$', 6)
    time.sleep(3)
    d.shot('message_shot')
    shown = d.shell('dumpsys activity activities | grep -i "ResumedActivity"')
    assert 'chooser' in shown.lower() or 'resolver' in shown.lower(), 'no list of apps: %s' % shown[:300]
    d.back()


def hidden_pickers():
    """A hidden chat is in neither New Message, New Group nor Gift, not even after a message to it."""
    do('hidden:%d' % ALICE)
    d.fresh()
    chat(ALICE)
    d.typed('tayna')
    d.send()
    for screen in ('ContactsActivity', 'GroupCreateActivity'):
        d.fresh()
        d.opened('fragment:org.telegram.ui.' + screen, 5)
        d.shot('hidden_' + screen)
        assert d.wait('Марк', 8) or MARK in chats(), 'nobody is listed in %s: %s' % (screen, d.texts()[:30])
        no('Алиса', 'in ' + screen)
        assert ALICE not in chats(), 'in %s: %s' % (screen, names(chats()))
    d.fresh()
    d.click('^(Поиск|Search)', 6)
    time.sleep(2)
    d.shot('hidden_hints')
    no('Алиса', 'among the people of the search')


def ghost_schedule_backup():
    """The switches the schedule turned on are off again once it is turned off."""
    do('json:hideTyping=false')  # there are no settings before the first change
    before = {k: settings().get(k) for k in ('hideTyping', 'hideOnlineStatus')}
    do('json:ghostScheduleStart=0', 'json:ghostScheduleEnd=1439', 'json:ghostScheduleEnabled=true')
    d.fresh()
    now = settings()
    assert now['hideTyping'] and now['hideOnlineStatus'], 'the schedule turned nothing on'
    do('json:ghostScheduleEnabled=false')
    d.fresh()
    now = settings()
    assert {k: now.get(k) for k in before} == before, 'the switches are not as before: %s' % now


def update_ready():
    """A downloaded update is offered again after the app was closed on the way to "Install"."""
    d.shell('appops set %s REQUEST_INSTALL_PACKAGES allow' % d.APP)
    d.shell('am force-stop ' + d.APP)
    d.as_app('mkdir -p cache/updates && cat > cache/updates/AstraGram-99999999.apk', b'not a real one')
    text = d.as_text('cat shared_prefs/astragram.xml')
    text = text[text.index('<'):text.rindex('</map>')] + '<int name="updateReady" value="99999999" /></map>'
    d.as_app('cat > shared_prefs/astragram.xml', text.encode())
    try:
        d.fresh()
        found = d.wait('Обновление загружено|The update is downloaded', 20)
        d.shot('update_ready')
        assert found, 'no offer to install: %s' % d.texts()[:30]
        d.back()
        d.fresh()
        assert not d.wait('Обновление загружено|The update is downloaded', 8), 'it is offered a second time'
    finally:
        d.as_app('rm -rf cache/updates', b'')


def deleted_here_history():
    """Deleted here, an edited message is gone from the chat with its earlier text."""
    number = new_id()
    do('new:%d:%d:Первая запись' % (LEV, number))
    d.opened('edit:%d:%d:Вторая запись' % (LEV, number), 3)
    chat(LEV)
    n = d.message('Вторая запись')
    assert d.find('Первая запись'), 'no previous text: %s' % d.texts()[:30]
    d.tap(n['x'], n['y'])
    d.click('^(Удалить|Delete)$', 6)
    time.sleep(1)
    buttons = [n for n in d.nodes() if n['text'] in ('Удалить', 'Delete')]
    if buttons:
        d.tap(buttons[-1]['x'], buttons[-1]['y'])
    time.sleep(2)
    d.fresh()
    chat(LEV)
    no('Первая запись|Вторая запись', 'after it was deleted here')


def all_scenes():
    return [
        scene(message_shot),
        scene(hidden_pickers, 'hidden:'),
        scene(ghost_schedule_backup, 'json:ghostScheduleEnabled=false'),
        scene(update_ready),
        scene(deleted_here_history),
    ]


def run(drive):
    global d
    d = drive
    s.d = drive
    d.shell('svc power stayon true; settings put system screen_off_timeout 1800000')
    for each in all_scenes():
        d.step(each)
