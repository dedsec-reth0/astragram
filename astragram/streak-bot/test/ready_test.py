#!/usr/bin/env python3
"""Checks which playbook answer (support-faq.md) the bot picks by itself when the AI's daily allowance is spent.

macOS only, no Node needed (JavaScriptCore, as run_sync_test.py). usage: python3 astragram/streak-bot/test/ready_test.py
"""
import json
import os
import re
import subprocess
import tempfile

JSC = '/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc'
BOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# question -> the start of the entry's title; None: it must go to the developer.
CASES = [
    ('можно ли через бот узнать когда человек был в сети', 'Можно ли через бота'), ('бот покажет когда он был онлайн', 'Можно ли через бота'),
    ('как посмотреть когда был в сети если скрыто', 'Как посмотреть, когда'), ('видно ли онлайн если человек скрыл', 'Как посмотреть, когда'),
    ('не приходят уведомления', 'Не приходят'), ('почему пуши не приходят когда закрыто', 'Не приходят'),
    ('айфон пишет что приложение телеграм уже установлено', 'iOS пишет'), ('можно поставить рядом с обычным телеграмом?', 'iOS пишет'),
    ('приложение вылетает', 'Приложение перестало'), ('не открывается астраграм', 'Приложение перестало'),
    ('меня не забанят?', 'Могут ли заблокировать'), ('могут заблокировать аккаунт за это', 'Могут ли заблокировать'),
    ('как включить режим призрака', 'Что такое режим'), ('как увидеть удаленные сообщения', 'Как посмотреть удал'),
    ('где взять api id и hash', 'Что вводить'), ('есть на андроид?', 'Есть ли'), ('перевод фигню пишет', 'Перевод странный'),
    ('огонек пропал', 'Огонёк пропал'), ('как начать огонек', 'Что такое огоньки'), ('как скрыть чат', 'Как скрыть'),
    ('а премиум бесплатный есть?', 'AstraGram даёт'), ('я задонатил звезды и ничего', 'Отправил донат'), ('код не приходит не могу войти', 'Не получается войти'),
    ('где тебя можно скачать', 'Как установить AstraGram?'), ('дай ссылку скачать', 'Как установить AstraGram?'), ('ошибка 20970', 'AltStore или'), ('не получается создать ключи пишет слишком много попыток', 'my.telegram.org не'), ('my.telegram.org error', 'my.telegram.org не'), ('altstore пишет неверный пароль apple id', 'AltStore или'),
    ('есть на винду?', 'Есть ли программа'), ('есть программа для виндовс?', 'Есть ли программа'), ('программа для компьютера чтобы установить', 'Есть ли программа'),
    ('как установить через esign', 'Как установить AstraGram через ESign'),
    ('можно обновить через рустор?', 'Есть ли AstraGram в App Store'), ('есть в app store?', 'Есть ли AstraGram в App Store'), ('можно скачать в rustore', 'Есть ли AstraGram в App Store'),
    ('как установить астраграм', 'Как установить AstraGram?'), ('как обновить приложение', 'Как обновить'), ('как отправить видео кружком', 'Как отправить видео'),
    ('можно делать скриншоты в секретном чате', 'Можно ли копировать'), ('что такое одноразовые фото как сохранить', 'Можно ли сохранить'),
     ('почему', None), ('у меня странная полоска сверху', None), ('кто тебя создал', None), ('какая погода в москве', None),
    ('ты тупой', None), ('сколько времени', None), ('не работает', None), ('фото профиля не меняется', None),
    ('приложение телеграм уже стоит удалять?', 'iOS пишет'), ('уведы не приходят совсем', 'Не приходят'), ('а оно платное?', None),
    ('видно удаленные сообщения но фото не грузится', 'Фото или видео'), ('безопасно ли это', 'Безопасно ли'), ('где настройки', 'Где настройки'),
    ('как отключить огонек', None), ('как удалить аккаунт', None), ('звонок не соединяется', 'Пишет «соединение»'),
]
with open(os.path.join(BOT, 'worker.js'), encoding='utf-8') as f:
    source = f.read()
with open(os.path.join(BOT, 'knowledge.txt'), encoding='utf-8') as f:
    knowledge = f.read()
source = source.replace("import KNOWLEDGE from './knowledge.txt';", 'const KNOWLEDGE = ' + json.dumps(knowledge) + ';', 1)
source = re.sub(r"^import (SITE_\w+) from .*;$", r"const \1 = '';", source, flags=re.M)
source += '''
for (const [q, want] of CASES) {
  const ready = aiReadyAnswer(q), got = ready && ready.title;
  const ok = want === null ? got === null : !!got && got.startsWith(want);
  const top = aiRank(q).slice(0, AI_TOP_ENTRIES).some((r) => r.entry.title.startsWith(want));
  const bad = ready && /Боту:|Слова:|HUMAN/.test(ready.text);
  print(`${ok && !bad ? 'ok  ' : 'FAIL'} ${q} -> ${got}${want && !top ? ' (NOT IN PROMPT)' : ''} [${aiSystemPrompt(true, q).length}] ${aiRank(q).slice(0, 2).map((r) => r.score.toFixed(1)).join('/')}`);
}
for (const [bad, text] of [[true, 'Да, без риска блокировки'], [true, 'аккаунт не забанят'], [true, 'You will not be banned'], [false, 'Можно без джейлбрейка'], [false, 'Чат не заблокирован']]) {
  const changed = aiChecked(text, 'вопрос') !== text;
  print(`${changed === bad ? 'ok  ' : 'FAIL'} promise check: ${text}`);
}
print('full prompt ' + aiSystemPrompt(false, 'x').length + ', entries ' + PLAYBOOK.length);
'''.replace('CASES', json.dumps(CASES))
with tempfile.TemporaryDirectory() as work:
    path = os.path.join(work, 'ready.mjs')
    with open(path, 'w', encoding='utf-8') as f:
        f.write(source)
    out = subprocess.run([JSC, '-m', path], capture_output=True, text=True)
print(out.stdout + out.stderr)
raise SystemExit(1 if 'FAIL' in out.stdout or 'full prompt' not in out.stdout else 0)
