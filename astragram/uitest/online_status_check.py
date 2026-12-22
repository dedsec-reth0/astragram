#!/usr/bin/env python3
"""Which requests change the "last seen" another person sees. Two throwaway accounts on Telegram's test servers.

usage: online_status_check.py   (TELEGRAM_API_ID and TELEGRAM_API_HASH in the environment)
"""
import asyncio
import datetime
import os
import random
import time

os.makedirs('uitest-out', exist_ok=True)
from telethon import functions, types  # noqa: E402

import peer_controller as pc  # noqa: E402


def name(status, now):
    if isinstance(status, types.UserStatusOnline):
        return 'ONLINE', now
    if isinstance(status, types.UserStatusOffline):
        return 'offline', status.was_online.timestamp()
    return type(status).__name__, 0


async def account(first_name):
    for _ in range(15):
        phone = pc.random_test_phone()
        client = await pc.login(phone, first_name)
        if client is not None:
            return client, phone
    raise SystemExit('no test account')


async def main():
    a, a_phone = await account('AstraA')
    b, b_phone = await account('AstraB')
    await a(functions.account.SetPrivacyRequest(key=types.InputPrivacyKeyStatusTimestamp(), rules=[types.InputPrivacyValueAllowAll()]))
    result = await b(functions.contacts.ImportContactsRequest([types.InputPhoneContact(1, a_phone, 'A', '')]))
    a_for_b = await b.get_input_entity(result.users[0])
    result = await a(functions.contacts.ImportContactsRequest([types.InputPhoneContact(1, b_phone, 'B', '')]))
    b_for_a = await a.get_input_entity(result.users[0])
    offset = (await b(functions.help.GetConfigRequest())).date.timestamp() - time.time()

    async def seen():
        users = await b(functions.users.GetUsersRequest([a_for_b]))
        now = time.time() + offset
        kind, when = name(users[0].status, now)
        return kind, when, now

    async def offline():
        await a(functions.account.UpdateStatusRequest(offline=True))

    async def schedule():
        await a(functions.messages.SendMessageRequest(peer=b_for_a, message='scheduled', schedule_date=datetime.datetime.fromtimestamp(time.time() + offset + 12, datetime.timezone.utc)))

    async def schedule_wait():
        await schedule()
        await asyncio.sleep(16)

    async def schedule_wait_offline():
        await schedule()
        await offline()
        await asyncio.sleep(3)
        await offline()
        await asyncio.sleep(14)

    async def send():
        await a(functions.messages.SendMessageRequest(peer=b_for_a, message='plain'))

    async def send_offline():
        await send()
        await offline()

    async def offline_first_send():
        await offline()
        await send()

    async def read():
        m = await b.send_message(a_for_b, 'read me')
        await a(functions.messages.ReadHistoryRequest(peer=b_for_a, max_id=0))
        return m

    async def nothing():
        pass

    async def draft():
        await a(functions.messages.SaveDraftRequest(peer=b_for_a, message='draft {}'.format(random.random())))

    async def draft_offline():
        await draft()
        await offline()

    async def typing():
        await a(functions.messages.SetTypingRequest(peer=b_for_a, action=types.SendMessageTypingAction()))

    async def history():
        await a(functions.messages.GetHistoryRequest(peer=b_for_a, offset_id=0, offset_date=None, add_offset=0, limit=10, max_id=0, min_id=0, hash=0))

    async def reconnect():
        await a.disconnect()
        await a.connect()
        await a(functions.updates.GetStateRequest())

    async def scheduled_history():
        await a(functions.messages.GetScheduledHistoryRequest(peer=b_for_a, hash=0))

    async def peer_settings():
        await a(functions.account.GetNotifySettingsRequest(peer=types.InputNotifyPeer(b_for_a)))

    async def online_offline():
        await a(functions.account.UpdateStatusRequest(offline=False))
        await offline()

    steps = [nothing, offline, schedule_wait, schedule_wait_offline, schedule_wait, draft, draft_offline, typing, history, scheduled_history,
             peer_settings, reconnect, read, send, send_offline, offline_first_send, online_offline, offline, offline]
    await offline()
    print('{:<24}{:<9}{:>14}   {:<9}{:>14}   {}'.format('step', 'before', 'seen, s ago', 'after', 'seen, s ago', 'last seen changed'), flush=True)
    for step in steps:
        # The earlier "last seen" must be clearly older than the step.
        await asyncio.sleep(25)
        kind0, when0, now0 = await seen()
        if kind0 == 'ONLINE':
            await offline()
            await asyncio.sleep(25)
            kind0, when0, now0 = await seen()
        try:
            await step()
        except Exception as e:  # noqa: BLE001
            print('{:<24}{!r}'.format(step.__name__, e), flush=True)
            continue
        await asyncio.sleep(3)
        kind1, when1, now1 = await seen()
        changed = kind1 == 'ONLINE' or when1 > when0 + 2
        print('{:<24}{:<9}{:>14.0f}   {:<9}{:>14.0f}   {}'.format(step.__name__, kind0, now0 - when0, kind1, now1 - when1, 'YES' if changed else 'no'), flush=True)
    await a.disconnect()
    await b.disconnect()

asyncio.run(main())
