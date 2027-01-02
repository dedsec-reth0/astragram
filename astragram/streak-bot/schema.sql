-- AstraGram streak bot. Only numbers are kept: no message texts ever reach the bot.
CREATE TABLE IF NOT EXISTS owners (
  token_hash TEXT PRIMARY KEY,          -- SHA-256 of the token AstraGram keeps in the Keychain
  tg_id INTEGER NOT NULL,               -- the AstraGram user's Telegram ID (from pressing Start)
  name TEXT NOT NULL,                   -- their first name, shown to the other person
  created_at INTEGER NOT NULL,
  last_sync INTEGER NOT NULL DEFAULT 0,
  tz INTEGER NOT NULL DEFAULT 0,        -- seconds from UTC, for the evening reminder
  app TEXT NOT NULL DEFAULT ''          -- the device's AstraGram, for the admin: 'ios 103926', 'android 1.0.141' (appOf)
);
CREATE INDEX IF NOT EXISTS owners_tg ON owners(tg_id);

CREATE TABLE IF NOT EXISTS pairs (
  owner_id INTEGER NOT NULL,
  friend_id INTEGER NOT NULL,
  count INTEGER NOT NULL,
  mine INTEGER NOT NULL,                -- the AstraGram user's messages today
  theirs INTEGER NOT NULL,              -- the other person's messages today
  today_done INTEGER NOT NULL,
  restores_left INTEGER NOT NULL,
  restorable_day INTEGER,
  lost_count INTEGER NOT NULL,
  day INTEGER NOT NULL,
  need INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  reminded_day INTEGER NOT NULL DEFAULT -1,
  PRIMARY KEY (owner_id, friend_id)
);
CREATE INDEX IF NOT EXISTS pairs_friend ON pairs(friend_id);

-- The account's list of streaks, shared by all of its devices (apps from version 2): the day each streak started, or
-- stopped = 1 once a device turned it off (a mark kept for 30 days, so the other devices turn it off too).
CREATE TABLE IF NOT EXISTS streak_list (
  owner_id INTEGER NOT NULL,
  friend_id INTEGER NOT NULL,
  start_day INTEGER NOT NULL,
  stopped INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (owner_id, friend_id)
);

-- Days restored on one of the account's devices (a restore asked for in the bot reaches one device): every device of the
-- account counts them.
CREATE TABLE IF NOT EXISTS streak_restores (
  owner_id INTEGER NOT NULL,
  friend_id INTEGER NOT NULL,
  day INTEGER NOT NULL,
  PRIMARY KEY (owner_id, friend_id, day)
);

CREATE TABLE IF NOT EXISTS friends (
  tg_id INTEGER PRIMARY KEY,
  started_at INTEGER NOT NULL,
  stopped INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS restore_requests (
  owner_id INTEGER NOT NULL,
  friend_id INTEGER NOT NULL,
  day INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (owner_id, friend_id, day)
);
CREATE INDEX IF NOT EXISTS restore_requests_friend ON restore_requests(friend_id);

-- A single row: whether AstraGram is closed (blocked = 1) for everyone but the admin, and what its closed screen says. Set only
-- on the admin's site.
CREATE TABLE IF NOT EXISTS app_state (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  blocked INTEGER NOT NULL DEFAULT 0,
  message TEXT NOT NULL DEFAULT '',
  message_en TEXT NOT NULL DEFAULT '',
  url TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL DEFAULT 0
);

-- Small key/value store for the admin's state (awaiting a post, the pending post reference).
CREATE TABLE IF NOT EXISTS kv (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL DEFAULT 0
);

-- Tech support. A user's message is forwarded to the admin; this maps the forwarded message to the user, so the
-- admin's reply to it is relayed back. One row per forwarded message.
CREATE TABLE IF NOT EXISTS support (
  admin_msg_id INTEGER PRIMARY KEY,
  user_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);

-- What the bot sent to people, for 48 hours: Telegram lets a bot delete its message only that long, and a message sent by
-- mistake is deleted everywhere by these numbers. text: as shown, or '#post<id>' for a broadcast's copy. doomed: 1 while
-- the message waits for the cron to delete it.
CREATE TABLE IF NOT EXISTS bot_sent (
  chat_id INTEGER NOT NULL,
  message_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  text TEXT NOT NULL DEFAULT '',
  doomed INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (chat_id, message_id)
);
CREATE INDEX IF NOT EXISTS bot_sent_created ON bot_sent(created_at);
CREATE INDEX IF NOT EXISTS bot_sent_doomed ON bot_sent(chat_id) WHERE doomed = 1;

-- Broadcast queue: the admin's post is copied to each recipient. Drained in batches (webhook + the cron), so a large
-- broadcast never exceeds a single invocation's limits. tries: how often Telegram did not answer for this person.
CREATE TABLE IF NOT EXISTS broadcast_queue (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  broadcast_id INTEGER NOT NULL DEFAULT 0,
  chat_id INTEGER NOT NULL,
  from_chat INTEGER NOT NULL,
  msg_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  tries INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS broadcast_queue_broadcast ON broadcast_queue(broadcast_id);

-- One row per broadcast, so the admin gets a delivered/failed report once it has drained.
CREATE TABLE IF NOT EXISTS broadcasts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  total INTEGER NOT NULL,
  delivered INTEGER NOT NULL DEFAULT 0,
  failed INTEGER NOT NULL DEFAULT 0,
  done INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);

-- Visual gifts: the Telegram gift IDs an AstraGram user put on their profile in AstraGram's gift shop (for
-- made-up stars, only shown in AstraGram), as a JSON array. Other AstraGram apps get them only for the people in their own chats.
CREATE TABLE IF NOT EXISTS visual_gifts (
  tg_id INTEGER PRIMARY KEY,
  gifts TEXT NOT NULL DEFAULT '[]',
  updated_at INTEGER NOT NULL,
  changed_at INTEGER NOT NULL DEFAULT 0
);

-- Visual gifts one AstraGram user gave another: shown on the recipient's profile in AstraGram, with the sender.
-- From 1.0.89 also the second and further gifts of a kind bought for oneself (to_id = from_id).
-- The recipient can take one off, the giver can take it back while it is not upgraded (both delete the row).
CREATE TABLE IF NOT EXISTS visual_gift_received (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  to_id INTEGER NOT NULL,
  from_id INTEGER NOT NULL,
  gift_id TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS visual_gift_received_to ON visual_gift_received(to_id);
CREATE INDEX IF NOT EXISTS visual_gift_received_from ON visual_gift_received(from_id, created_at);

-- AstraGram users who show the AstraGram badge: other AstraGram users draw it beside their names.
CREATE TABLE IF NOT EXISTS badges (
  tg_id INTEGER PRIMARY KEY,
  updated_at INTEGER NOT NULL
);

-- Bug reports and ideas sent from AstraGram's settings. Forwarded to the admin at once; kept here for the record.
CREATE TABLE IF NOT EXISTS feedback (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,                     -- bug | idea
  text TEXT NOT NULL,
  tg_id INTEGER,                          -- set only when the sender let AstraGram name them
  verified INTEGER NOT NULL DEFAULT 0,    -- 1: the account was proven by its streak-bot token
  ip TEXT NOT NULL DEFAULT '',
  app TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS feedback_ip ON feedback(ip, created_at);
CREATE INDEX IF NOT EXISTS feedback_verified ON feedback(verified, created_at);

-- What a visual gift's owner set on it, beside the gift itself (apps from 1.0.30): `ref` is 'o<gift ID>' for a gift the
-- owner put on from the shop, 'r<row>' for a visual_gift_received row. pinned_at > 0 pins it to the top of the profile
-- (in that order); hidden keeps it for the owner only; unique is the look it was upgraded to ({n, m, p, b}: number,
-- model, pattern, backdrop, as Telegram names them); text and anonymous are what the giver wrote and whether the giver's
-- name is kept from everyone but the recipient.
CREATE TABLE IF NOT EXISTS visual_gift_meta (
  tg_id INTEGER NOT NULL,
  ref TEXT NOT NULL,
  pinned_at INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0,
  unique_look TEXT NOT NULL DEFAULT '',
  text TEXT NOT NULL DEFAULT '',
  anonymous INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (tg_id, ref)
);

-- The next number of each gift upgraded in AstraGram (its own count, apart from Telegram's).
CREATE TABLE IF NOT EXISTS visual_gift_numbers (
  gift_id TEXT PRIMARY KEY,
  next INTEGER NOT NULL
);

-- The visual gift each AstraGram user wears as their status (AstraGram shows it beside their name; everyone else sees
-- the user's own Telegram status).
CREATE TABLE IF NOT EXISTS visual_gift_worn (
  tg_id INTEGER PRIMARY KEY,
  ref TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);

-- The Premium look of an AstraGram user with Local Premium (emoji status, name and profile colours, as JSON): other
-- AstraGram apps show it on that user; everyone else sees the user as Telegram does.
CREATE TABLE IF NOT EXISTS premium_look (
  tg_id INTEGER PRIMARY KEY,
  look TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);

-- The rating level an AstraGram user set for themselves: other AstraGram apps show it on their profile, marked as such.
CREATE TABLE IF NOT EXISTS custom_rating (
  tg_id INTEGER PRIMARY KEY,
  level INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

-- What else an AstraGram user drew on their own profile (JSON: wallet, check, style, names): other AstraGram apps show it as
-- visual, never as Telegram's.
CREATE TABLE IF NOT EXISTS custom_profile (
  tg_id INTEGER PRIMARY KEY,
  data TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);

-- Every visual gift an account gave or passed on, for the daily limit (GIFTS_PER_DAY). Apart from
-- visual_gift_received, so a recipient hiding gifts (or a trim) does not give the sender new ones. Kept a day.
CREATE TABLE IF NOT EXISTS visual_gift_sends (
  from_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS visual_gift_sends_from ON visual_gift_sends(from_id, created_at);

-- AstraGram's play Gram one user sent another (no money: only the balance their apps draw). amount is in nanograms, as
-- a decimal string (it passes 2^53). The recipient's app draws a transfer's card only when it is here. Kept a year.
-- client_key: the sender's app's own ID of the transfer, so a repeated request makes no second one (empty: an older app).
CREATE TABLE IF NOT EXISTS gram_transfers (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  to_id INTEGER NOT NULL,
  from_id INTEGER NOT NULL,
  amount TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  client_key TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS gram_transfers_to ON gram_transfers(to_id, id);
CREATE INDEX IF NOT EXISTS gram_transfers_from ON gram_transfers(from_id, created_at);

-- The newest transfer to an account that its app has put on the balance: a new installation counts from there. Goes with the
-- account's last transfer.
CREATE TABLE IF NOT EXISTS gram_seen (
  tg_id INTEGER PRIMARY KEY,
  last_id INTEGER NOT NULL
);

-- Gifts their givers took back (the visual_gift_received row that is gone), for an app that got no answer and asks again.
-- Kept 30 days.
CREATE TABLE IF NOT EXISTS visual_gift_taken (
  gift_row INTEGER PRIMARY KEY,
  from_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS visual_gift_taken_from ON visual_gift_taken(from_id);

-- How many IDs each account asked about this hour in the badge's and the visual gifts' `check` (CHECK_IDS_PER_HOUR),
-- so nobody can sweep ID ranges to collect every AstraGram user. period is the hour (unix time / 3600).
CREATE TABLE IF NOT EXISTS check_budget (
  tg_id INTEGER PRIMARY KEY,
  period INTEGER NOT NULL,
  used INTEGER NOT NULL DEFAULT 0
);

-- A friend who said a streak's owner is not someone they know (the "🔕" button under the bot's first message about
-- it): the bot never names that owner to them again, reminds them of nothing from them and lists none of their numbers.
CREATE TABLE IF NOT EXISTS muted (
  friend_id INTEGER NOT NULL,
  owner_id INTEGER NOT NULL,
  PRIMARY KEY (friend_id, owner_id)
);

-- When the bot told someone about a new streak, per owner (NOTIFY_PER_DAY a day).
CREATE TABLE IF NOT EXISTS notify_log (
  owner_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS notify_log_owner ON notify_log(owner_id, created_at);

-- Who an AstraGram account is, for the admin panel only: names as Telegram reports them when the user writes to the bot
-- or links the app. Shown to nobody else.
CREATE TABLE IF NOT EXISTS profiles (
  tg_id INTEGER PRIMARY KEY,
  first_name TEXT NOT NULL DEFAULT '',
  last_name TEXT NOT NULL DEFAULT '',
  username TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL
);

-- The support AI's conversations, so the admin can read what it told whom (/dialogs, /dialog <id>). One row per
-- support message: the user's text and the AI's answer, or an empty answer when it passed the message to the admin
-- (handed_off = 1) or the user asked for a human (handed_off = 2); 7 is Claude's answer to a waiting client
-- (/api/agent). Kept 30 days; deleted with the user's data.
CREATE TABLE IF NOT EXISTS ai_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  question TEXT NOT NULL DEFAULT '',
  answer TEXT NOT NULL DEFAULT '',
  handed_off INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS ai_log_user ON ai_log(user_id, created_at);

-- People the admin restricted in the bot: kind 'ban' (the bot ignores them: no support, no AI, no menu, no news, no
-- reminders) or 'mute' (they cannot write to support or the AI until `until`; streaks and the menu still work).
-- until = 0: until lifted by hand (/unban, /unmute). Expired rows are removed by the hourly cleanup.
CREATE TABLE IF NOT EXISTS bot_bans (
  tg_id INTEGER PRIMARY KEY,
  kind TEXT NOT NULL,
  until INTEGER NOT NULL DEFAULT 0,
  reason TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL
);

-- The devices of accounts whose data was deleted: only the hash of the token, so that such a device does not link again
-- by itself. Kept a year.
CREATE TABLE IF NOT EXISTS revoked_tokens (
  token_hash TEXT PRIMARY KEY,
  created_at INTEGER NOT NULL
);

-- When an account whose links have all expired was last active: its gifts go 90 days after that.
CREATE TABLE IF NOT EXISTS account_left (
  tg_id INTEGER PRIMARY KEY,
  left_at INTEGER NOT NULL
);

-- 'ru' or 'en', by the person's Telegram, for what the bot sends by itself.
CREATE TABLE IF NOT EXISTS friend_lang (
  tg_id INTEGER PRIMARY KEY,
  lang TEXT NOT NULL
);

-- Who was already told about a streak with them, and who the daily limit left for a later sync.
CREATE TABLE IF NOT EXISTS notified (
  owner_id INTEGER NOT NULL,
  friend_id INTEGER NOT NULL,
  PRIMARY KEY (owner_id, friend_id)
);
CREATE TABLE IF NOT EXISTS notify_pending (
  owner_id INTEGER NOT NULL,
  friend_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (owner_id, friend_id)
);

-- AstraGram Plus: what an account may use. Worked out from plus_payments (recomputePlus), never written by hand. `look`
-- is what the owner chose (JSON; empty: shown to nobody), `number` the AstraGram number, one owner each.
CREATE TABLE IF NOT EXISTS plus (
  tg_id INTEGER PRIMARY KEY,
  forever INTEGER NOT NULL DEFAULT 0,
  until INTEGER NOT NULL DEFAULT 0,
  number INTEGER UNIQUE,
  look TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL
);

-- The photo or clip behind a Plus profile: one per account. Telegram keeps the file (`file_id`); `id` is what `plus.look`
-- names it by, empty once it was taken off. `uploads` counts the ones sent on `day`. `chat_id`, `message_id`: the admin's post
-- with the button that takes it off (0: posted before these were kept).
CREATE TABLE IF NOT EXISTS plus_media (
  tg_id INTEGER PRIMARY KEY,
  id TEXT UNIQUE,
  kind TEXT NOT NULL DEFAULT 'photo',
  file_id TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL DEFAULT 0,
  day INTEGER NOT NULL DEFAULT 0,
  uploads INTEGER NOT NULL DEFAULT 0,
  chat_id INTEGER NOT NULL DEFAULT 0,
  message_id INTEGER NOT NULL DEFAULT 0
);

-- What was paid for Plus with Telegram Stars, one row per charge. kind: month | year | forever | gift_month | gift_year
-- (bought for someone else) | gift (given by the admin or
-- for an earlier donation, 0 stars). Outlives "delete my data": a refund and restoring a purchase need the charge ID.
CREATE TABLE IF NOT EXISTS plus_payments (
  charge_id TEXT PRIMARY KEY,
  tg_id INTEGER NOT NULL,
  kind TEXT NOT NULL,
  stars INTEGER NOT NULL,
  first INTEGER NOT NULL DEFAULT 1,       -- 1: a purchase, 0: Telegram's automatic renewal
  expires_at INTEGER NOT NULL DEFAULT 0,  -- the end of a month or a year alone; recomputePlus adds them up
  created_at INTEGER NOT NULL,
  from_id INTEGER NOT NULL DEFAULT 0,     -- who paid for a gift (tg_id got it); 0: the account itself
  refunded INTEGER NOT NULL DEFAULT 0,    -- 1: refunded by us or by Telegram, 2: by the buyer's own request
  canceled INTEGER NOT NULL DEFAULT 0,    -- 1: we turned this subscription's renewal off
  stop_wanted INTEGER NOT NULL DEFAULT 0  -- 1: it must be turned off and Telegram has not done it yet; the cron goes on asking
);
CREATE INDEX IF NOT EXISTS plus_payments_user ON plus_payments(tg_id);
-- Who paid, as PLUS_PAYER in worker.js writes it.
CREATE INDEX IF NOT EXISTS plus_payments_payer ON plus_payments(CASE from_id WHEN 0 THEN tg_id ELSE from_id END);

-- Accounts connected before Plus went on sale: they get the "one of the first" badge. Filled once, by /plus on.
CREATE TABLE IF NOT EXISTS plus_first (
  tg_id INTEGER PRIMARY KEY
);
