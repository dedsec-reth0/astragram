#!/usr/bin/env python3
"""Builds knowledge.txt, what the support bot's AI answers from.

Run before every deploy (the Streak Bot workflow does), so the bot knows the latest release:
    python3 astragram/streak-bot/build_knowledge.py

Sources, in order: support-faq.md (the answers written by hand: edit it to teach the bot), every switch of the AstraGram
settings with its exact path and what it does (from the app's own sources, so the bot never invents a path), and the
newest entries of WHATSNEW.md. The README is left out on purpose: the model repeated its slogans instead of answering.
The total is capped (MAX_CHARS): every character is sent with every question, and the free Workers AI plan counts them.
"""
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
# A guard against runaway growth. The model never gets the whole file: worker.js (aiKnowledge) picks the playbook
# entries, at most 15 settings rows and the news that meet the question.
MAX_CHARS = 42000
NEWS_CHARS = 3500
UI = os.path.join(REPO, 'submodules', 'AstraGramUI', 'Sources')


def read(path):
    with open(path, encoding='utf-8') as f:
        # The iPhone app names its own lock in its rows; for the bot it is Face ID.
        return f.read().replace('\\(AstraStrings.biometry)', 'Face ID')


def clean_markdown(text):
    text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    text = re.sub(r'<(picture|video|source|img|p|div|a|br|sup|sub)[^>]*>|</(picture|video|p|div|a|sup|sub)>', '', text)
    text = re.sub(r'!\[[^\]]*\]\([^)]*\)', '', text)            # images
    text = re.sub(r'\[([^\]]+)\]\((?!https?://)[^)]*\)', r'\1', text)  # relative links: keep the words
    text = re.sub(r'```.*?```', '', text, flags=re.S)           # code blocks (build commands)
    text = re.sub(r'\n{3,}', '\n\n', text)
    return text.strip()


def settings_reference():
    """One line per settings row: «title»: what it does, grouped by the page it is on."""
    strings = dict(re.findall(r'public var (\w+): String \{ t\("((?:[^"\\]|\\.)*)"', read(os.path.join(UI, 'AstraStrings.swift'))))
    notes = dict(re.findall(r'case (\d+): return ru \? "((?:[^"\\]|\\.)*)"', read(os.path.join(UI, 'AstraFeatureDescriptions.swift'))))
    controller = read(os.path.join(UI, 'AstraGramSettingsController.swift'))
    page_of = {}
    for cases, page in re.findall(r'case ((?:\.\w+,? ?)+):\s+return \.(\w+)', controller):
        for section in re.findall(r'\.(\w+)', cases):
            page_of.setdefault(section, page)
    pages = {}
    for row, section, title in re.findall(r'\.(?:flag|button)\(id: (\d+), section: \.(\w+), title: strings\.(\w+)', controller):
        page = strings.get('page' + page_of.get(section, '').capitalize())
        if page and title in strings:
            note = notes.get(row, '').replace('\\"', '"')
            pages.setdefault(page, []).append(f'«{strings[title]}»' + (f': {note}' if note else ''))
    if sum(map(len, pages.values())) < 80:
        raise SystemExit('settings_reference: the settings sources changed shape, only %d rows read' % sum(map(len, pages.values())))
    return '\n\n'.join(f'## Настройки → AstraGram → {page}\n' + '\n'.join(rows) for page, rows in pages.items())


# The rows support-faq.md sends people to, besides the pages.
ENGLISH_ROWS = ['showObservedActivity', 'onlineAlerts', 'ghostExceptions', 'ghostSchedule', 'markReadAfterSend', 'sendViaSchedule',
                'deletedMessages', 'editHistory', 'keptMediaLimit', 'keepSelfDestructing', 'removeCopyRestrictions', 'allowScreenshots',
                'lockedChats', 'hiddenChats', 'checkUpdatesNow', 'backgroundNotifications', 'keepAliveInBackground', 'localPremium',
                'onDeviceTranscription', 'bulkSave']


def english_names():
    """The app's own English names, so answers in other languages do not invent a translation."""
    pairs = {key: (ru, en) for key, ru, en in re.findall(
        r'public var (\w+): String \{ t\("((?:[^"\\]|\\.)*)", "((?:[^"\\]|\\.)*)"', read(os.path.join(UI, 'AstraStrings.swift')))}
    keys = [key for key in pairs if key.startswith('page')] + ENGLISH_ROWS
    return 'Настройки = Settings; ' + '; '.join(f'{pairs[key][0]} = {pairs[key][1]}' for key in keys)


def main():
    body = clean_markdown(read(os.path.join(HERE, 'support-faq.md')).split('\n## ', 1)[1])
    body = '# РЕГЛАМЕНТ: вопросы и готовые ответы\n\n## ' + body
    body += '\n\n# ВСЕ НАСТРОЙКИ\n\n' + settings_reference()
    body += '\n\n# SETTINGS NAMES IN ENGLISH\n\n' + english_names()
    body += '\n\n# ЧТО НОВОГО (сверху самое новое)\n'
    budget = min(NEWS_CHARS, MAX_CHARS - len(body))
    for line in read(os.path.join(REPO, 'astragram', 'WHATSNEW.md')).splitlines():
        budget -= len(line) + 1
        if budget < 0:
            break
        body += '\n' + line
    if len(body) > MAX_CHARS:
        raise SystemExit(f'knowledge.txt would be {len(body)} characters, over {MAX_CHARS}: shorten support-faq.md')
    with open(os.path.join(HERE, 'knowledge.txt'), 'w', encoding='utf-8') as f:
        f.write(body + '\n')
    print(f'knowledge.txt: {len(body)} characters')


if __name__ == '__main__':
    main()
