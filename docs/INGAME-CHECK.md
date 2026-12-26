# In-game check

The tests and the studio use a simulated game. This list has the 37 things that only the real game can prove. Nobody has to do all of them. One step with a clear result already helps.

## Before you start

1. Install the addon as described in the [README](../README.md).
2. Type `/console scriptErrors 1`, so that the game shows Lua errors.
3. Note the game version, the addon version (in **Settings**) and the language of the game.
4. Do not test for the first time during a real raid. `/oxr demo` starts a practice mode without messages to others.

Steps 1 to 12 are useful on both games, WoW Forever and TBC Anniversary.

## What you need

| Mark | Meaning |
| --- | --- |
| Alone | One character, nothing else |
| Group | Other players. For most steps at least one of them needs the addon |
| Code | A code from oxm.gg. Without an account use the sample codes in `OXM-Import-Codes.html`, built by `pnpm studio`. They have invented names, so only the look can be checked |
| App | The desktop app OXM Sync. It is not public yet. **Skip these steps** or do the part that is named |

## Alone

| Step | Needs | Do | Expected |
| --- | --- | --- | --- |
| 1 | Alone | Log in with `OXMRaid` and `OXMRaid_Data` enabled. | Both load without "out of date". No Lua error. |
| 2 | Alone | Type `/oxr`. | The window opens with sharp text and rounded corners. No green squares anywhere. |
| 3 | Alone | Look at the button on the minimap and, on Forever, at the addon menu next to it. | Both show the ox and open the window. |
| 4 | Alone | Open Key Bindings, AddOns. | Three OXM Raid entries with readable names. Each key works. |
| 5 | Alone | Press Escape with the window open. Do it again during a fight. | It closes both times without a "blocked action" message. |
| 6 | Alone | Set the UI scale of the game to its smallest and its largest value. Type `/reload` each time. | The window stays on screen. No text is cut off. |
| 7 | Alone, an older version | Update the addon on a character that already used an older version. | History, held items and settings are still there. Trades shows Reminders on. |
| 8 | Code | Paste a very large code (300 KB or more) with Ctrl+V into Import. | The game pauses for a second or two at most. The code is accepted. Without such a code use the largest sample and note its size. |
| 9 | Code | Open a plan with a map and choose **Expand map**. | The arena picture shows. Circles are round. Spells, classes and specs show the game's icon without its grey border, also next to names. A boss arrow still points the right way after you change the step a few times. |
| 10 | Code | Hover an item from the loot list in your bags, in chat and in the loot window. | The OXM lines appear once, not twice. |
| 11 | Alone | Open a vendor, a quest and a profession window, then type `/reload`. Compare `/dump OXMRaidData.status()` before and after. | No error. The number of records is higher. |
| 12 | Alone | Enter a raid for the first time on this character. | The question about the combat log appears once. **Turn on** really starts `Logs/WoWCombatLog.txt`. |

## In a group

| Step | Needs | Do | Expected |
| --- | --- | --- | --- |
| 13 | Group, code | As leader choose **Invite missing** in Raid setup. | Invites go out one after the other. The group turns into a raid at the sixth player. |
| 14 | Group, code | Choose **Sort groups**, then start a fight halfway. | Moving stops. No error. It can go on after the fight. |
| 15 | Group, code | Send a full plan to a raid with 20 or more players who have the addon. | All get the map within about two minutes. Nobody sees "Addon messages unavailable". |
| 16 | Group, code | Start a vote during that transfer and answer it. | The answer arrives within a few seconds, before the rest of the plan. |
| 17 | Group | On Forever kill a boss with the window open, while the game hides names. | No error. The group list is right after the fight. |
| 18 | Group | As master looter open a corpse with five drops. | All five are in Loot. Green and grey ones follow your setting for junk loot. |
| 19 | Group | Award one drop to another player, then choose **Check it** and confirm. | The game hands it over. The row changes to **Check it** by itself. The award is in History after you confirm. |
| 20 | Group | Let two players tie and choose **Roll again**. | Only their `/roll` counts. Other rolls are ignored. |
| 21 | Group | Choose **Assign later**, award the copy and trade it. | **Add to trade** puts in the right copy. After the trade, Loot shows **Check it**. |
| 22 | Group | Hold a tradeable item until 30 minutes are left. | A reminder outside of combat with the same time as the item tooltip. |
| 23 | Group | Assign a held item to a raider with the addon. In Tonight the raider clicks on it, once next to the holder and once far away. Then both type `/reload`. | Only this raider gets a message with the holder and the time left. The click opens a trade when close and a whisper when far. After the reload the item is still there. |
| 24 | Group | The master looter disconnects during a vote. Give master loot to someone else. | The vote closes for all. The new master looter can start it again. |
| 25 | Alone. The upload: app | Log out right after the raid and open `WTF/Account/<account>/<realm>/<character>/SavedVariables/OXMRaid.lua`. | It holds the awards of the evening. With the app: it uploads them. |
| 26 | Group | Watch the memory of the addon and the frame rate in a fight with 40 players, window closed. | No steady growth. No stutter each second. |

## Languages

| Step | Needs | Do | Expected |
| --- | --- | --- | --- |
| 27 | Alone | Start the game in another language: German, Russian, and Korean or Chinese if you can. | `/oxr` and Settings are in that language. Every letter shows. Nothing is cut off. |
| 28 | Alone | In that client open **Settings > Notices & display > Language**, choose English, then **Reload now**. Later choose **Game** again. | The addon is English, the game is not. Then both have the same language again. |
| 29 | Group | In that client loot an item in a group, roll with `/roll`, join by whisper (`inv`) and trade an award. | Loot, rolls, invites and the time left to trade work as in English. |
| 30 | Group. The upload: app | Raid with a German and an English client. | Replies, notes, awards and Tonight look right on both. With the app: both upload the same awards. |
| 31 | Group | Switch **Settings > Chat > Chat in your language** off and on. | Off: whispers and raid messages are English. On: they are in your language. |

## Raid tools

| Step | Needs | Do | Expected |
| --- | --- | --- | --- |
| 32 | Group | As leader open Tonight, Raid check in a raid of 20 or more. Compare three players with their real buffs: food, flask or elixir, class buffs. Stand far away from one player, start a ready check, then a fight. On Forever also try **Tell the raid** inside the raid. | Players who are far away are Unknown, never missing. No error. The check goes on after the fight. **Tell the raid** writes one line, or says that the game does not allow it. |
| 33 | App | With the game closed open OXM Sync, Settings, Show copies and use an older copy. Start the game, then type `/reload`. | History and settings are the older ones. No error. Nothing on oxm.gg was changed, doubled or removed. |
| 34 | Group | TBC, raid of 10 or more: `/oxr cooldowns`. Choose **Ask the raid** and compare two players with their real cooldowns. Turn on the small list. Use Rebirth, Innervate and Bloodlust in a boss fight. Move the list, lock it, click through it, type `/reload` in the fight. After a wipe look at the Bloodlust of the shaman. | Nobody is ready before you ask or see it. Clocks start with the cast. Nothing stutters. Place, lock and clocks survive the reload. After the wipe the addon says Unknown until the shaman answers or casts again. **Please note if Bloodlust was really ready.** It is only known for kills that the game gives it back. |
| 35 | Group | Forever, the same page. Choose **Ask the raid** before the pull, then fight. | Before the pull: the cooldowns of all who have the addon. In the fight nobody else stays ready, only running clocks go on. No error. The small list is off and says why. **Please note if casts of others outside a fight start a clock.** |
| 36 | Group, a real plan from oxm.gg | Raid of 10 or more. For the second boss one player sits out, one comes in and one changes spec. Send the plan and kill the first boss. Try a wipe too. On Forever also try it with names hidden in the fight. | After the fight the leader and assistants see "Next: ..." with the number of players. Only the three players get a message about themselves. A wipe says nothing. With hidden names the messages come after the fight, without an error. |
| 37 | Step 36 | Click the message of the leader. Use **Invite missing**, **Sort groups** and **Bosses**. Kill the second boss. | Raid setup shows the second boss with those three on top. Only the player who comes in is invited. All go into the groups of that boss. Nobody is removed from the raid. After the second kill the message leads back to the raid roster. **Bosses** switches between the two at any time. |

## Report a result

Open an [issue](https://github.com/occbullDEV/oxm-raid/issues). A step that works is worth a report too. Several steps can go into one issue. Copy this:

```text
Step: 14
Result: works / does not work / not sure
Game: WoW Forever or TBC Anniversary, version and build (type /dump GetBuildInfo())
Addon version:
Language of the game:
Players in the group, players with the addon:
What I did:
What happened:
Lua error, if there was one:
```

- Remove names of players and guilds from texts and pictures.
- Do not attach your whole SavedVariables file. It has the names of your raid.
- For a bug see also "Report a bug" in [CONTRIBUTING.md](../CONTRIBUTING.md).
