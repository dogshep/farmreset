# Farm Reset

**Your guild's always-on helper for farm groups and instance resets.**

Farming means two chores: getting your main and alt into one group with you as leader, and resetting instances between runs. Farm Reset does both. Park a helper character with the addon running, and guild members can handle both themselves by typing in chat. Nobody has to be at the keyboard.

Made for **WoW: Forever**.

---

## ⟳ Instance resets on demand: `!reset`

Finished a clear? Get in the helper's group and type **`!reset`**.

1. The helper posts a countdown in party chat: 60 seconds, then 10 seconds.
2. Use that time to step outside the instance, or just log out.
3. The helper, as group leader, resets instances and posts the result in party chat, for example "Barrow Deeps has been reset."

No more hunting for someone to invite you and click Reset. Type `!cancel` to stop a reset that's counting down. The wait can be changed with `/fr resetdelay`.

> When the reset happens, nobody in the group can still be inside the instance. Stepping out or logging out both work. If someone is still inside, the game refuses the reset and the helper tells you why.

---

## Main and alt farm groups: `!farm` and `!lead`

1. **On your main**, type `!farm` in guild chat or whisper it to the helper. The helper invites you.
2. **On your alt**, type `!farm` the same way. Your alt is invited to the same group.
3. **Type `!lead`** by whisper, party chat or guild chat. The helper makes you leader and leaves the group.

That's it. You now have a group of just your main and your alt, with you as leader. You can also `!reset` first and `!lead` afterwards.

If the helper is already busy with someone else, you're put in line. The helper whispers you when it's your turn.

---

## Player commands

Type these in **guild chat**, as a **whisper** to the helper, or in **party chat** once you're in the helper's group.

| Command | What it does |
|---|---|
| `!farm` | Ask for an invite. The next `!farm` after yours (normally your alt) joins your group. |
| `!farm <code>` | Use the same code on both characters, for example `!farm 42`. Only characters using that code are grouped together, so nobody else can slip into your group. Codes can be up to 12 characters. |
| `!lead` | Take leader. This only works once both characters are actually in the group, unless someone in the group used `!reset`, in which case it works straight away. After that the helper leaves. |
| `!reset` | Once you're in the helper's group, the helper resets instances 60 seconds later, with a countdown in party chat. Step outside or log out before it happens. The result is posted in party chat. |
| `!cancel` | Leave the line, cancel a pending reset, or end your current group with the helper. |
| `!help` | The helper whispers you a short how-to. |

Commands aren't case sensitive.

---

## Helper commands

These are typed on the helper character. `/farmreset` and `/fr` both work.

| Command | What it does | Default |
|---|---|---|
| `/fr` | Show status and the list of options. | |
| `/fr status` | Show the settings, the current group, the line and any other helpers seen recently. | |
| `/fr on` | Turn the helper on and start serving the line. | on |
| `/fr off` | Turn the helper off. The current group and line are kept. | |
| `/fr clear` | Drop the current group and empty the line. | |
| `/fr guildonly on` or `off` | When on, whispers from players outside the guild are ignored. People already in the helper's group are always heard. | on |
| `/fr size <1-4>` | How many characters go in each group, not counting the helper. `!lead` waits until this many have joined. | 2 |
| `/fr timeout <seconds>` | How long a group can wait for `!lead` before the helper gives up and moves on. Minimum 60. | 300 |
| `/fr invitetimeout <seconds>` | How long someone has to accept an invite. Minimum 30. | 90 |
| `/fr cooldown <seconds>` | Minimum time between commands from the same player. | 5 |
| `/fr spamlimit <number>` | How many commands a player can send in one minute before being ignored. Minimum 2. | 6 |
| `/fr resetdelay <seconds>` | Wait between `!reset` and the reset. Minimum 5. | 60 |
| `/fr mutetime <seconds>` | How long a spamming player is ignored. | 300 |
| `/fr unmute` | Stop ignoring everyone who was muted for spam. | |
| `/fr coordinate on` or `off` | Share guild chat requests with other helpers so only one answers. | on |
| `/fr debug on` or `off` | Show what the helper is doing in its own chat window. Off keeps the helper quiet apart from errors and replies to your own `/fr` commands. | off |
| `/fr check` | Check that the game functions the addon needs are available. | |

Settings are saved between sessions.

---

## Features

- **Guild only by default.** Guild chat and whispers from guild members are answered. Whispers from outside the guild can be allowed with `/fr guildonly off`.
- **Farm codes.** These are optional and keep strangers out of your group when several people ask at once.
- **A fair line.** One group at a time, served in order, with a whisper when it's your turn.
- **Safe hand-off.** Leader is only passed once everyone is in, so the group never falls apart when the helper leaves.
- **Instance resets.** Type `!reset` in the helper's group and the helper resets instances after a countdown. This also works in groups put together by hand, as long as the helper leads.
- **Timeouts.** Unaccepted invites and abandoned groups are cleaned up automatically, and the helper moves on to the next person.
- **Clear replies.** The helper tells players what happened, for example when the invite was sent, when they're already in a group, when an invite was declined or timed out, or when it's their turn.
- **Anti-spam, both ways.**
  - The helper never sends the same whisper to someone twice within a minute, and never sends anyone more than 4 whispers a minute.
  - Players have a short cooldown between commands and are ignored for a while if they keep spamming.
- **Several helpers in one guild.** If more than one guild member runs Farm Reset, the helpers quietly agree over hidden addon messages on who answers each guild chat request, so players only hear from one. The helper already holding a player answers them. Otherwise a helper waiting for that alt goes first, then a free helper, then the one with the shortest line. Every helper needs the current version for this to work.
- **Busy detection.** If the helper's owner is grouped up and playing, the helper won't hijack the group. It tells players to try again later.
- **No invites from inside a dungeon.** While the helper character is in any dungeon or raid, it doesn't invite anyone. New requests are told to try again later, and the line picks up once the helper is outside.

---

## Good to know

- The helper character must be online and in your guild. Farm Reset does nothing to keep a character from going idle or logging out.
- Each player gets an invite to the helper's group. If you're already in another group, leave it first and type `!farm` again.
- Guild chat requests are answered about a second later than whispers. That's the helpers making sure only one of them replies.

---

## Feedback and source

Bug reports and ideas are welcome on GitHub: https://github.com/dogshep/farmreset

Licensed under MIT.
