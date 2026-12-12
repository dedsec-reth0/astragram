#!/usr/bin/env python3
"""Builds knowledge.txt, what the support bot's AI answers from, out of the project's own docs.

Run before every deploy (the Streak Bot workflow does), so the bot knows the latest release:
    python3 astragram/streak-bot/build_knowledge.py

Sources, in order: support-faq.md (answers written by hand, edit it to teach the bot), README.ru.md, the user part of
INSTALL.md and the newest entries of WHATSNEW.md. The total is capped (MAX_CHARS): every character is sent with every
question, and the free Workers AI plan counts them.
"""
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
MAX_CHARS = 30000


def read(path):
    with open(path, encoding='utf-8') as f:
        return f.read()


def clean_markdown(text):
    text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    text = re.sub(r'<(picture|video|source|img|p|div|a|br|sup|sub)[^>]*>|</(picture|video|p|div|a|sup|sub)>', '', text)
    text = re.sub(r'!\[[^\]]*\]\([^)]*\)', '', text)            # images
    text = re.sub(r'\[([^\]]+)\]\((?!https?://)[^)]*\)', r'\1', text)  # relative links: keep the words
    text = re.sub(r'```.*?```', '', text, flags=re.S)           # code blocks (build commands)
    text = re.sub(r'\n{3,}', '\n\n', text)
    return text.strip()


def main():
    parts = []
    faq = os.path.join(HERE, 'support-faq.md')
    if os.path.exists(faq):
        parts.append('# Ответы поддержки\n\n' + clean_markdown(read(faq)))
    parts.append('# README\n\n' + clean_markdown(read(os.path.join(REPO, 'README.ru.md'))))
    install = read(os.path.join(REPO, 'astragram', 'INSTALL.md'))
    start = install.find('## Ограничения установки')
    if start >= 0:
        parts.append('# Установка и настройки\n\n' + clean_markdown(install[start:]))
    body = '\n\n'.join(parts)
    budget = MAX_CHARS - len(body) - 200
    news = read(os.path.join(REPO, 'astragram', 'WHATSNEW.md'))
    if budget > 1000:
        lines, used = [], 0
        for line in news.splitlines():
            if used + len(line) + 1 > budget:
                break
            lines.append(line)
            used += len(line) + 1
        body += '\n\n# Что нового (сверху — самое новое)\n\n' + '\n'.join(lines)
    body = body[:MAX_CHARS]
    with open(os.path.join(HERE, 'knowledge.txt'), 'w', encoding='utf-8') as f:
        f.write(body + '\n')
    print(f'knowledge.txt: {len(body)} characters')


if __name__ == '__main__':
    main()
