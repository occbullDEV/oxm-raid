# OXM Raid: item data

An optional part of OXM Raid. It writes down facts about items and the game world that your client shows you anyway: tooltips, vendors, quest rewards, recipes and where loot comes from. [oxm.gg](https://oxm.gg) uses them to keep its item data up to date.

**The addon sends nothing.** It saves the records in `SavedVariables/OXMRaid_Data.lua` on `/reload` or logout. The desktop app OXM Sync can upload that file. The app is not public yet. Without it the file stays on your computer.

**You do not need this part.** OXM Raid works the same without the folder `OXMRaid_Data`.

## Switch it off

- In the game: `/oxr`, then **Settings > oxm.gg > Help keep item data up to date**.
- Only the reading of tooltips: `/run OXMRaidData.setScan(false)`
- Everything: `/run OXMRaidData.setCollect(false)`
- Look at the state: `/dump OXMRaidData.status()`
- Or untick **OXM Raid: item data** in the game's AddOns list.

## What is saved

- Item tooltips: items that oxm.gg asks for, and items you see in a loot, vendor or quest window
- Loot from mining, herbs, skinning, pickpocketing, fishing, containers, disenchanting and prospecting. Boss kills and chests belong to the main addon
- What vendors sell, quest rewards, recipes
- Creatures and objects with a rounded place on the map. No place inside instances
- Items the server did not deliver
- With each record: client version, language, your class and level, and your skill for gathering

## What is never saved

Names of players, pets or guilds, realm, chat, mail, gold, bags, worn gear, the ID of your character, the way you walk. The text of a quest is not read either.

## When it works

Tooltips are read only while nothing else happens: outside of instances, 20 seconds after the last fight, alive, no window open and at least 30 frames per second.

| Limit | Value |
| --- | --- |
| Requests to the game | 5 a second, 600 a session, 2,000 a day |
| Size | Stops at 1.5 MB until an upload is confirmed |
| Recipes | Ten a frame, only in your own profession window, never in a fight. Once for each game version, without who knows it |

## For developers

| File | Content |
| --- | --- |
| [Data.lua](Data.lua) | Storage, limits, switches |
| [Collect.lua](Collect.lua) | Loot, vendors, quests, recipes, creatures |
| [Items.lua](Items.lua) | Tooltips |

Records are lines with fields separated by tabs. Inside a field `%`, tab, LF, CR and the character US (31) are written as `%25 %09 %0A %0D %1F`. In the field `lines` of an item each text is escaped by itself first, and then the whole field once more. To read it: decode the field, split it at LF and US, decode each text.

Test, from the main folder: `node scripts/check.mjs facts`
