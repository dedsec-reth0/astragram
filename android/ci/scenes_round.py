"""The masks on the face in a round video, recorded from the emulator's camera with the offline account. Uses the helpers of
scenes_chats.py; run(d)."""
import os
import time
import scenes_chats as s
from scenes_chats import LEV, chat, scene

d = None
MASKS = ('Нет', 'Макияж', 'Скрыть', 'Размыть', 'Мем')


def press(name):
    def answers():
        return [line for line in s.log() if line.startswith('press ')]
    before = len(answers())
    d.opened('press:' + name, 1)
    for _ in range(20):
        new = answers()[before:]
        if new:
            time.sleep(1.5)
            assert new[-1] == 'press true', 'nothing to press named "%s"' % name
            return
        time.sleep(0.7)
    raise AssertionError('no answer about "%s"' % name)


def record():
    """The microphone becomes the camera, is held and pulled up to the lock."""
    chat(LEV)
    y = record.y = d.find_field()['y']
    if not record.video:
        d.tap(505, y)
        record.video = True
        time.sleep(1)
    d.shell('input motionevent DOWN 505 %d' % y)
    time.sleep(1.5)
    for step in range(1, 9):
        d.shell('input motionevent MOVE 505 %d' % (y - 30 * step))
    d.shell('input motionevent UP 505 %d' % (y - 240))
    time.sleep(3)


record.video = False


def frames(what):
    """How often the preview got a picture, as the app itself counts it: the emulator draws without a graphics card."""
    log = d.adb('logcat', '-d').decode('utf-8', 'replace').split('\n')
    counts = [line.split('callbackFps=')[1].split(',')[0] for line in log if 'callbackFps=' in line]
    d.results.append((True, 'frames ' + what, ' '.join(counts[-6:])))


def cancel():
    d.back()
    time.sleep(2)
    d.fresh()


def search():
    """The face is found in paintings, by Google's detector or by the system's own."""
    for name in ('mona', 'pearl'):
        path = '/tmp/%s.jpg' % name
        assert os.path.getsize(path) > 10000, 'no painting'
        d.as_app('mkdir -p files; cat > files/%s.jpg' % name, open(path, 'rb').read())
        d.adb('logcat', '-b', 'main', '-c')
        d.opened('faces:/data/data/%s/files/%s.jpg' % (d.APP, name), 8)
        found = [line for line in s.log() if line.startswith('faces ')]
        print(name, found)
        d.results.append((True, 'search ' + name, str(found)))
        assert found and ' 1 eyes' in found[-1], 'no face in %s: %s' % (name, found)


def choose():
    """The button opens the bar, each mask is chosen in it and seen at once."""
    d.opened('mask:0', 2)
    record()
    time.sleep(8)
    d.shot('round_row')
    frames('without a mask')
    press('Маска на лицо')
    d.shot('round_bar')
    for name in MASKS[1:]:
        try:
            press(name)
        except AssertionError:  # the bar closes by itself, and the emulator is slow
            press('Маска на лицо')
            press(name)
        d.shot('round_' + str(MASKS.index(name)))
    time.sleep(5)
    d.shot('round_bar_gone')
    frames('with masks')
    cancel()


def nobody():
    """With no face found, hiding and blurring take all of the picture."""
    d.opened('mask:2:noface', 2)
    record()
    time.sleep(8)
    d.shot('round_nobody_hidden')
    press('Маска на лицо')
    press('Размыть')
    time.sleep(2)
    d.shot('round_nobody_blurred')
    cancel()


def sent():
    """The chosen mask is remembered and is in the recorded file too."""
    d.opened('mask:3', 2)
    record()
    d.shot('round_remembered')
    time.sleep(12)  # the emulator takes seconds to begin, and a short recording is not sent
    before = files()
    d.tap(505, record.y)  # the locked recording's own button, where the microphone was
    time.sleep(8)
    d.shot('round_sent')
    new = [f for f in files() if f not in before] or files()
    print('files', before, new)
    assert new, 'no file'
    lowest = max(s.rows(), key=lambda r: r['y'])
    d.results.append((True, 'the last message', str(lowest)))
    assert 'Document' in lowest['view'], 'no round video in the chat: %s' % lowest
    data = d.adb('exec-out', 'run-as', d.APP, 'cat', new[-1]) if new[-1].startswith('/data') else d.adb('exec-out', 'cat', new[-1])
    with open(d.OUT + '/round.mp4', 'wb') as f:
        f.write(data)
    assert len(data) > 10000, 'an empty file: %d' % len(data)


def files():
    found = d.shell("find /sdcard/Android/data/%s -name '*.mp4' 2>/dev/null; run-as %s find /data/data/%s -name '*.mp4' 2>/dev/null" % ((d.APP,) * 3))
    return [f for f in found.split() if f.endswith('.mp4') and '/v.mp4' not in f and '/t.mp4' not in f]


def run(drive):
    global d
    d = drive
    s.d = drive
    d.shell('svc power stayon true; settings put system screen_off_timeout 1800000')
    # a pull from the bottom of the screen is the system's own gesture otherwise
    d.shell('cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton')
    d.shell('wm size 540x1200; wm density 210')  # a quarter of the pixels to draw
    time.sleep(3)
    for name in ('CAMERA', 'RECORD_AUDIO'):
        d.shell('pm grant %s android.permission.%s' % (d.APP, name))
    for each in (scene(search), scene(choose), scene(nobody), scene(sent)):
        d.step(each)
