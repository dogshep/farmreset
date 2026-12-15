<img src="media/logo-400.png" width="160" alt="Farm Reset logo">

# Farm Reset

A WoW: Forever addon for a helper character that sets up farming groups for guild members.

1. A guild member types `!farm` in guild chat or whispers it to the helper. The helper invites them.
2. They type `!farm` from their alt. The alt joins the same group.
3. They type `!lead` (whisper, guild or party chat). The helper makes them leader and leaves.

If the helper is already busy, later requests wait in line and get a whisper when it's their turn.

While the helper character is inside any dungeon or raid, it sends no invites. New `!farm` requests get a whisper to try again later, and the line waits until the helper is back outside.

## Player commands

| Command | What it does |
|---|---|
| `!farm` | Ask for an invite. The next `!farm` after yours joins your group. |
| `!farm <code>` | Use the same code on both characters (for example `!farm 42`) so only your own alt joins. |
| `!lead` | Take leader (whisper, party or guild chat). Only works once both characters are in the group, or straight away after a `!reset`. The helper then leaves. |
| `!reset` | Once you're in the helper's group, the helper resets instances 60 seconds later. It counts down in party chat. Step outside the instance or log out by then. |
| `!cancel` | Leave the line, or end your session. |
| `!help` | Get a short how-to by whisper. |

## Helper settings

`/farmreset` (or `/fr`) shows the status and options:

- `on` / `off`: turn the helper on or off
- `status`: current group and line
- `clear`: drop the current group and the line
- `guildonly on|off`: whether whispers from players outside the guild are accepted (default on)
- `size 1-4`: characters per group, helper not counted (default 2)
- `timeout <seconds>`: time from the first invite until `!lead` (default 300)
- `invitetimeout <seconds>`: time to accept an invite (default 90)
- `cooldown <seconds>`: minimum time between commands from one player (default 5)
- `spamlimit <n>`: commands a minute before a player is ignored (default 6)
- `resetdelay <seconds>`: wait between `!reset` and the reset (default 60)
- `mutetime <seconds>`: how long a spamming player is ignored (default 300)
- `unmute`: stop ignoring everyone
- `coordinate on|off`: share guild chat requests with other helpers so only one answers (default on)
- `debug on|off`: show what the helper is doing in its own chat (default off, so the helper stays quiet)
- `check`: confirm the game functions the addon needs are available

## Several helpers in one guild

If more than one guild member runs Farm Reset, the helpers quietly agree over hidden guild addon messages on who answers each guild chat request. Only one of them invites or whispers. The helper already holding a player answers that player. Otherwise a helper waiting for an alt goes first, then a free helper, then the one with the shortest line. Whispers go only to the helper you whispered. Every helper needs this version for it to work.

## Anti-spam

The helper never sends the same whisper to someone twice within a minute, and sends nobody more than 4 whispers a minute. Players get a short cooldown between commands and are ignored for a while if they keep spamming.

## Install

Copy this folder to `World of Warcraft/_forever_/Interface/AddOns/FarmReset/`.

## Licence

MIT
