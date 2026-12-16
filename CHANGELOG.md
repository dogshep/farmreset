# Changelog

## 1.1.5
- Fixed: `!lead` typed with `/p` sometimes went unanswered. If the group had turned into a raid, or the game treated it as an instance group, the message arrived as raid or instance chat, which the helper didn't listen to. It now hears all three, and finds the player in raid groups too.
- When `!lead` is typed in party chat, the helper now answers in party chat instead of by whisper, so everyone sees what happened ("Not yet: 1 of 2 characters…", "You're leader now…").
- `/fr debug on` now says why a party command was ignored (the helper doesn't lead the group, or chat is hidden from addons, for example while the helper is inside an instance).

## 1.1.4
- The helper no longer invites anyone while its character is inside a dungeon or raid. This works for any dungeon, checked by instance type with a list of dungeon IDs as a backup.
- A `!farm` sent while the helper is inside gets a whisper to try again in a little while. Anyone already in line keeps their place and is invited once the helper is back outside.
- With several helpers in the guild, one that's inside a dungeon only answers a guild `!farm` when no other helper can.
- `/fr status` shows when the helper is inside a dungeon and not inviting.

## 1.1.3
- After someone in the group uses `!reset`, `!lead` works straight away. There's no need to wait for a second character to join.
- In a normal `!farm` group without a reset, `!lead` still waits until both characters are in.

## 1.1.2
- The `!reset` countdown now says "Step outside the instance or log out", since logging out works just as well as leaving.

## 1.1.1
- Fixed: in a group put together by hand, `!reset`, `!lead` and other commands typed in party chat were ignored. They now work whenever the helper leads the group.
- `/fr status` now shows a hand-made group and whether you lead it, instead of "no active group".

## 1.1.0
- New `!reset` command. Once you're in the helper's group, type `!reset` and the helper resets instances 60 seconds later. It counts down in party chat (at the start and with 10 seconds left) and posts the result.
- Everyone in the group must be outside the instance and online when the reset happens, or the game refuses it.
- `!cancel` also cancels a pending reset.
- New setting `/fr resetdelay <seconds>` (default 60).
- `!help` now mentions `!reset`.

## 1.0.4
- The helper is now quiet by default. Activity messages (combat note, "Got !farm by guild…", invite and leader reports, login line) only show with `/fr debug on`.
- Added `/fr debug on|off`. `/fr verbose` still works as another name for it.
- Errors and replies to your own `/fr` commands still always show.

## 1.0.3
- Fixed: the addon answered commands typed by its own character when that character has a two-part name. It now recognises itself by character ID.
- When the character is in a group it didn't set up and isn't leader, it stays silent instead of whispering "I'm not the group leader".

## 1.0.2
- Fixed: errors every time guild chat arrived during combat. The game hides chat from addons in combat, so those messages are now skipped quietly. Players can type the command again after combat.

## 1.0.1
- Fixed: whispering `!lead` didn't always make that player leader.
- Leader is now passed by group slot, and the helper only leaves once the game confirms the new leader (it retries up to twice).
- Anyone in the helper's group can take lead, including players invited by hand.
- Battle.net whispers now work for commands.

## 1.0.0
- Initial release.
- `!farm`, `!farm <code>`, `!lead`, `!cancel` and `!help` by guild chat, whisper or party chat.
- Guild members only by default, with a line when the helper is busy.
- Leader is only passed once both characters are in the group.
- Invite and session timeouts.
- Anti-spam limits on incoming commands and outgoing whispers.
- Several helpers in one guild coordinate so only one answers each guild request.
- `/farmreset` (or `/fr`) settings.
