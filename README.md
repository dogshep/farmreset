# Farm Reset

A WoW: Forever addon for a helper character. A guild member types `!farm` (in guild chat or a whisper) and the helper invites them. They type `!farm` from their alt and the alt is invited to the same group. Then `!lead` makes them leader and the helper leaves.

**Status:** step 1 test build. It only proves the game allows invite, promote and leave from a chat message.

## Testing the step 1 build

1. Copy this folder into `World of Warcraft/_forever_/Interface/AddOns/FarmReset/` (the folder must be named `FarmReset`).
2. Log in on the helper character and type `/farmreset check`. All three functions should say "found".
3. From another character in your guild, whisper the helper `!farm`. Accept the invite.
4. From that character, whisper `!lead`.
5. The helper's chat shows `ok` or `FAILED (...)` for each step. Report what it says.

## Licence

MIT
