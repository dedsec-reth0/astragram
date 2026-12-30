"""Records AstraGram for Android in the emulator for a promo clip: the offline made-up account, one mp4 for each scene and the taps' times."""
import json, os, subprocess, sys, time
sys.path.insert(0, 'android/ci')
import drive as d
from drive import shell, opened, fresh, nodes, find, wait, step

OUT = d.OUT
K = 720 / 1080


class Rec:
    def __init__(self, name):
        self.name, self.marks = name, []

    def __enter__(self):
        shell('rm -f /sdcard/r.mp4')
        self.p = subprocess.Popen(['adb', 'shell', 'screenrecord --bit-rate 16000000 --time-limit 60 /sdcard/r.mp4'])
        self.t = time.time()
        time.sleep(1.5)
        return self

    def mark(self, what, x=None, y=None):
        self.marks.append(dict(t=round(time.time() - self.t, 2), what=what, x=x, y=y))

    def tap(self, x, y, what, rest=1.5):
        self.mark(what, x, y)
        shell('input tap %d %d' % (x, y))
        time.sleep(rest)

    def hold(self, x, y, what, rest=1.5):
        self.mark(what, x, y)
        shell('input swipe %d %d %d %d 1100' % (x, y, x, y))
        time.sleep(rest)

    def swipe(self, y1, y2, ms=700, rest=1):
        self.mark('swipe')
        shell('input swipe 360 %d 360 %d %d' % (y1, y2, ms))
        time.sleep(rest)

    def __exit__(self, *_):
        shell('pkill -INT screenrecord')
        self.p.wait(20)
        time.sleep(1)
        subprocess.run(['adb', 'pull', '/sdcard/r.mp4', '%s/%s.mp4' % (OUT, self.name)])
        with open('%s/%s.json' % (OUT, self.name), 'w') as f:
            json.dump(self.marks, f, ensure_ascii=False)


def intro():
    with Rec('intro') as r:
        time.sleep(4)


def ghost():
    fresh(); time.sleep(8)
    n = wait('Режим призрака|Ghost Mode', 15)
    with Rec('ghost') as r:
        time.sleep(1.5)
        r.tap(n['x'], n['y'], 'ghost', 4)


def deleted():
    fresh(); time.sleep(5)
    opened('chat:%d' % d.ALICE, 8)
    with Rec('deleted') as r:
        time.sleep(1.5)
        r.mark('remove')
        opened('remove:%d:110' % d.ALICE, 6)
        r.tap(280, 120, 'reveal', 5)
        r.tap(280, 120, 'reveal-off', 2)


def edited():
    fresh(); time.sleep(5)
    opened('chat:%d' % d.ALICE, 8)
    with Rec('edited') as r:
        time.sleep(1.5)
        r.mark('edit')
        opened("edit:%d:112:Я никуда не пойду" % d.ALICE, 6)


def effect(number):
    def body():
        fresh(); time.sleep(3)
        opened('int:screenEffect=%d' % number, 3)
        with Rec('effect%d' % number) as r:
            opened('chat:%d' % d.ALICE, 9)
        opened('int:screenEffect=0', 3)
    body.__name__ = 'effect%d' % number
    return body


def gift():
    fresh(); time.sleep(4)
    opened('shop:%d' % d.ALICE, 18)
    with Rec('gift') as r:
        time.sleep(1.5)
        r.swipe(1200, 900, 900, 2)
        r.tap(133, 900, 'choose', 5)
        r.tap(360, 1497, 'send', 6)
        opened('chat:%d' % d.ALICE, 8)


def look(name, text):
    def body():
        fresh(); time.sleep(3)
        opened('look:%d:%s' % (d.ALICE, text), 3)
        with Rec('look_' + name) as r:
            opened('profile:%d' % d.ALICE, 8)
            r.swipe(1150, 800, 900, 2)
            r.swipe(800, 1150, 900, 2)
    body.__name__ = 'look_' + name
    return body


def settings():
    fresh(); time.sleep(4)
    opened('settings', 8)
    with Rec('settings') as r:
        time.sleep(1.5)
        r.swipe(1250, 700, 1200, 2)
        r.swipe(1250, 700, 1200, 2)
        r.swipe(700, 1250, 1200, 2)


def ghost_page():
    fresh(); time.sleep(4)
    opened('page:1000', 6)
    n = find('^Режим призрака')
    with Rec('ghost_page') as r:
        time.sleep(1.5)
        r.tap(650, n['y'] if n else 268, 'switch', 4)


def double_bottom():
    fresh(); time.sleep(4)
    opened('plus', 3)
    opened('chat:990000003', 7)
    d.typed('Hello')
    y = d.find_field()['y']
    with Rec('double') as r:
        time.sleep(1.2)
        r.hold(675, y, 'hold', 2.5)
        n = wait('Спрятать другой текст', 8)
        r.tap(n['x'], n['y'], 'hide', 4)


def soundpad():
    fresh(); time.sleep(4)
    with Rec('soundpad') as r:
        opened('page:7010', 7)


def calculator():
    fresh(); time.sleep(4)
    opened('set:inlineCalculator=true', 3)
    opened('chat:990000002', 7)
    f = d.find_field()
    d.tap(f['x'], f['y'])
    time.sleep(2)
    with Rec('calculator') as r:
        time.sleep(1)
        for c in '12*3=':
            r.mark(c)
            shell("input text '%s'" % c)
            time.sleep(0.5)
        time.sleep(3)


PARTS = {
    'a': [ghost, deleted, edited, ghost_page, double_bottom, calculator, soundpad],
    'b': [effect(1), effect(2), gift, look('galaxy', d.LOOKS[0][1]), look('sunset', d.LOOKS[2][1]), look('rose', '{"background":"rose","frame":"fire","name":[16766720,16752640],"badge":"plus"}'), settings],
}
step(d.keys_screen)
if step(d.give_keys):
    step(intro)
    if step(d.studio):
        for s in PARTS[os.environ['PART']]:
            step(s)
print(d.write_results())
