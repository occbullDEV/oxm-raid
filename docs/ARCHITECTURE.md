# How OXM Raid is built

Plain Lua 5.1, no Ace, no XML windows. The game loads the files in the order of `OXMRaid/OXMRaid.toc`, there is no build step. Every file takes the shared table `A` (`local _,A=...`) and adds functions to it.

## Load order

**While a file loads, it may only use what an earlier file has set.** Inside functions the order does not matter. Not known yet while the files load:

| Name | Set |
|---|---|
| `A.db` | at `PLAYER_LOGIN`, in `Main.lua` |
| The language | at `PLAYER_LOGIN`. So never call `L` at load time. Mark the text with `N"..."` and translate it when you draw |
| `A.forever` | in `Main.lua`, the last file |

`A.safe` and `A.N` come from the first file, `A.L` from the second, `A.W` (widgets) and `A.theme` from the middle of the list.

## Data

```
code from oxm.gg ── paste ──> Import ──> A.db.plan / A.db.loot
OXMRaid_Site/Data.lua ──────> Site ─────┘        │
                                                 ├─> the window (UI.lua and the pages)
leader's plan, host's loot round ── Sync ──> other players in the group
awards ──> A.db.history ──> History export
```

| Name | What it is |
|---|---|
| `A.db` | This character's saved data (`OXMRaidDB`): own plan, loot list, history, held items, settings. In practice mode it is a throw-away table |
| `OXMRaidSync` | Saved for the whole account: pulls and corpses with their loot (`Recorder.lua`), the chosen language (`Locale.lua`) |
| `OXMRaidFacts` | Saved by the separate addon `OXMRaid_Data`: item facts |
| `A.received` | The plan the raid leader sent. In memory only, never mixed with the own plan in `A.db.plan`. Pages show `A.received or A.db.plan` |
| `A.shared`, `A.acks` | On the leader: the plan as it was sent, and who has it |
| `A.active` | The loot round that is open, on every client |
| `A.drop` | On the loot host: the physical item behind `A.active` |
| `A.drops`, `A.rolls` | Items in the open loot window by slot, group loot rolls by roll ID |
| `A.pending` | The host gave out an item and waits for the game to confirm |
| `A.db.held` | Items that left the loot window but are not in the history yet |
| `A.units` | Name to unit (`"raid7"`) for everyone in the group |
| `A.leader`, `A.controller` | Who may send plans, and who runs the loot (the "host"). They can be two people |
| `A.forever` | True on WoW Forever, false on TBC |

`A.host()` compares names. `A.liveHost()`, `A.liveMember(name)` and `A.liveController(name)` ask the game again, character ID included. Use a live one before anything that sends, votes or awards.

## Files in `OXMRaid/`

| Job | Files |
|---|---|
| Start, events, `/oxr` | `Main.lua` |
| Reading the game safely | `Safe.lua` |
| Texts | `Locale.lua`, `Locales/` |
| Codes from oxm.gg | `Import.lua` (also `A.name`, `A.key`, `A.shown`), `Roster.lua`, `RosterText.lua` (roster tables and name lists), `Template.lua` (puts pasted names into a plan template), `Site.lua` (data of the OXM Sync app), `Inbox.lua` (plan from the optional addon `OXMRaidInbox`) |
| Messages between players | `Sync.lua` (queue, sending, receiving, checks), `PlanDelta.lua` (small plan changes) |
| Plans | `PlanIndex.lua` (search, compare), `PlanStatus.lua` (who has it), `Duties.lua`, `Teams.lua` (group cards), `Map.lua` (checks and converts maps, draws simple ones), `Canvas.lua` (draws maps with artwork) |
| Loot rounds and awards | `Game.lua` (roster, loot window, giving out), `Council.lua` (rounds, votes, history, export), `Responses.lua` (rolls), `Sheets.lua` (one reply sheet for several drops), `Claims.lua` (own wishes, asked from the host), `Group.lua` (group loot), `Whispers.lua`, `PlusOne.lua`, `Players.lua`, `Inspector.lua` |
| Held items and trades | `Trades.lua`, `Owed.lua` |
| After `/reload` | `Recovery.lua` (council, open vote), `A.saveSync` and `A.resumeSync` in `Sync.lua` (shared plan), `A.restorePickup` in `Game.lua` |
| Raid setup | `Invites.lua`, `Swaps.lua` |
| Before the pull | `RaidCheck.lua`, `Cooldowns.lua`, `CooldownList.lua`, `RaidBuffs.lua` and `RaidCooldowns.lua` (spell lists by ID) |
| What happened tonight | `Recorder.lua`, `Tonight.lua`, `LogCard.lua` |
| Window and pages | `UI.lua`, `Settings.lua`, `Rail.lua` (navigation), `Search.lua` |
| Small surfaces | `LootCard.lua`, `Toast.lua`, `Tooltip.lua`, `Minimap.lua`, `Bindings.xml` (keys) |
| Look | `Theme.lua` (colours and sizes), `Widgets.lua`, `Art.lua`, `Specs.lua` (which pictures exist) |
| Practice mode | `Practice.lua`, `A.toggleDemo` in `Main.lua` |

`Encounters.lua` and the names in `SpellArt.lua` come from the oxm.gg website code, which is not public. Change them by hand if you must, and say so in the pull request, so the next export does not undo it.

Icons of spells, classes and specs are the game's own, by file ID: `SpellArt.lua` and `Specs.lua`. `SpellArt.lua` also names a stand-in for each icon TBC Anniversary does not have. A client draws a green square for an icon it lacks, so a new one first goes into `tests/client-icons.txt`, after you looked it up in the `ManifestInterfaceData` table of both games, and its picture into `lab/icons/` for the studio. `tests/icons.mjs` compares all three.

`OXMRaid_Data/` is an addon of its own with its own table. `OXMRaid_Site/` only holds two strings, empty as shipped.

## WoW Forever hides values

During a fight the Forever client can give an addon a **secret** value: a name, a character ID or a chat text that raises an error as soon as you compare, join or use it as a key. So:

- Read names and IDs with `A.safe`. The files do that with a line at the top such as `local UnitGUID=A.safe.UnitGUID`. A bare `UnitGUID(` further down is fine only with that line.
- `Main.lua` drops an event with a hidden value before the handlers see it. A frame with its own events has to check with `A.safe.secret(v)` or `A.safe.any(...)` first.
- "Not known" is a result of its own. Never show it as "missing" or "no".

Forever characters also have a **first and last name**. On TBC a name can carry a realm (`Kato-Home`). Never cut either off. `A.same(a,b)` compares names, `A.key(name)` is the key for a table, `A.shown(name)` is for the screen.

## Life of a loot round

Master loot, all in the host's client unless noted:

1. `LOOT_OPENED` calls `A.lootOpened`. It scans the window into `A.sweep` and puts items for the council into `A.drops`. The loot queue setting can also ask first, or be off.
2. The host clicks **Start vote**. `A.open(drop)` creates `A.active` with a new ID and calls `A.publish()`, which gathers changes for 0.35 seconds and sends a snapshot of the round.
3. **On every other client** `transfer` in `Sync.lua` puts the parts together, `checkRound` checks every field, and only then `A.active` is replaced. The loot card or the page appears.
4. **A raider answers** with `A.respond("reply","MS")`, also `"vote"` and `"note"`. The message carries the round ID and a rising number. It is repeated until the host's next snapshot or receipt confirms it.
5. The host checks the sender and calls `A.action`, which changes `A.active` and publishes again.
6. The host confirms the award. `A.give` builds it with `A.awardInfo`, where the award rules are checked, and calls `GiveMasterLoot`. `A.pending` waits for the game.
7. `LOOT_SLOT_CLEARED` calls `A.cleared`. The item moves to `A.db.held` and the round closes. Loot chat (`A.lootReceipt`) can name who got it. **This is not in the history yet.**
8. The host clicks **Check it**. `A.verify` compares award, loot chat, bags and trade. Only then `A.record` writes `A.db.history` and removes the held item.

Variations: **Assign later** gives the item to the host. `A.checkBags` finds the new copy in the bags, and it can be voted on or awarded from there. `Trades.lua` follows the trade, then step 8. Group loot starts with `START_LOOT_ROLL` in `A.rollStart` and ends with a call for the winner in `Group.lua`, never with an automatic roll.

Opening a copy again creates a new ID, so an old answer can never count for a new round.

## Life of a plan

1. The Import page gives the text to `A.readPaste`. That returns a preview or an error and changes nothing.
2. The click runs `preview.apply()`. It stops if plan, loot list or roles changed since the preview. `A.adoptPlan` stores the plan in `A.db.plan`.
3. The leader clicks **Send to raid** and confirms. `A.push` turns the plan into JSON, compresses it and cuts it into parts of 195 characters. More than 780,000 bytes of JSON or 500 parts are refused.
4. The queue in `Sync.lua` sends one part at a time, at least 0.16 seconds apart. Replies, votes and rounds go first.
5. Each client collects the parts in any order, asks for missing ones, and runs `checkPlan`. If all is well the plan becomes `A.received`, `A.planIndex.revision` finds what changed for this player, and an `ack` goes back.
6. The leader counts the acks in `A.acks`. 4 and 11 seconds after sending, a short reminder names the revision, so a client that got nothing asks for all of it.
7. Later changes to a plan of ten parts or more go out as a small `delta` or `edits` message, if everybody had the version before and the group is the same. Whoever cannot use it asks for the full plan.

A player who joins or reloads sends `hello` and gets the plan again. After a `/reload` of the leader within 90 seconds, another client has to confirm the same group before the plan is sent by itself. A new leader ends the old plan on every client.

## The window

`UI.lua` creates the window on the first `A.show`. One page is open at a time. Its key is an English word such as `"Loot"`, and `render[key]` draws it.

| Call | What it does |
|---|---|
| `A.show(key)` | Changes the page: leaves the old one, keeps its scroll position, opens the window, then `A.refresh()`. Without a key it goes on where the player was |
| `A.refresh()` | Resets the shared parts, runs `render[tab]()`, hides what the page did not use, paints the visible rows. Does nothing while the window is closed |
| `A.invalidate()` | `A.refresh()` in 0.05 seconds, once for many calls. For everything that comes from events and messages |
| `A.syncChanged(kind)` | After a message. Redraws only pages that show this kind of data (`plan`, `round`, `ledger`), so an editor or a map stays untouched |
| `A.rail.tab` | The page that is open, for code outside `UI.lua` |

Widgets are created once and used again. `W.bind(button,text,fn,color,tip)` marks a button as used, and `A.refresh` hides the shared buttons no page has bound. So a page draws its full state each time and never cleans up shared parts. A page with frames of its own needs a `hide` function that `A.refresh` calls before `render`, see `A.tonight.hide`.

Pages in their own file get `f` (the content frame) and `ui`, the helpers of `UI.lua`:

| Helper | Draws |
|---|---|
| `ui.header(title,description,badge)` | The top of the page |
| `ui.columns(a,b,c,d)` and `ui.line(name,second,third,fourth,fn,tip)` | Column titles and one row. Scrolling comes with it |
| `ui.action(i,label,fn,glyph,color,tip)` | Button 1 to 5 in the bottom row. Without `fn` it is grey, so put the reason into `tip` |
| `ui.blank(glyph,title,note)` | The empty page |
| `ui.ask(question,fn)` | A question with Confirm and Back |

## Settings

A setting is a field of `A.db`, so the game saves it for this character. There is no list of defaults. A missing field is the default:

- off by default: `db.x=not db.x or nil`, read with `if A.db.x`
- on by default: store `false`, read with `A.db.x~=false`

Read `A.db` when you need it, never keep it in a local at the top of a file: practice mode swaps the table. At login `Main.lua` checks only `history`, `held`, `plan` and `loot`, so check the type of anything else that is more than a switch. The recorder's switches are in `A.db.recorder`. The language is for the whole account, in `OXMRaidSync.language`.

Rules for the whole raid (`private`, `noSelf` and so on) also travel in the round. They can change only between two votes, see `ruleToggle` in `Settings.lua`.

## Trust

Everything from other players, from a paste and from `OXMRaid_Site` is checked before it replaces anything. The sender is who the game says it is, never what the message says. Only the leader sends plans, only the loot host sends rounds. Details: `SYNC.md`.

## Recipes

### Add a page

1. Write `OXMRaid/Members.lua` with `A.members={}` and `function A.members.draw(f,ui)`. Use the helpers above.
2. Add it to `OXMRaid.toc`, after `Widgets.lua` and before `Main.lua`. `ingame` fails if a file is missing there.
3. In `UI.lua`, next to `render.Tonight`: `render.Members=function() A.members.draw(f,ui) end`.
4. In `Rail.lua`, `Rail.paint`: add `Members="Tonight"` to the table `view`, so the right entry of the navigation is marked. For an entry of its own, add a row to `links` and `L` its name.
5. Open it: `A.show("Members")` from a button, and a word in the table `pages` in `Main.lua` for `/oxr members`.
6. Put it into `screenGroups` in `lab/studio.js`. Then the studio lists it, and `locale` opens it in every language and presses its buttons.
7. Add the texts, run `ingame locale`, then look at it in the studio.

### Add a setting

1. In `Settings.lua` add a row to the section it belongs to, for example in `show.display`:

   ```lua
   S.row(p,{key="onlyLate",title=L["Only show who is late"],help=L["In Who is here"],on=db.onlyLate==true,fn=function()
       db.onlyLate=not db.onlyLate or nil
       A.refresh()
   end})
   ```

   `on` makes a switch, `choices` with `pick` and `choose` a row of buttons, `value` plain text. `key` has to be unique. Without `fn` the row is locked, so say why in `tip`.
2. Read `A.db.onlyLate` where it counts.
3. Add the texts and run `locale`. A new section also needs an entry in `sections` and a function in `show`.

### Add a message between players

Example: a raider whispers the leader `late:<revision>:<minutes>`.

1. **Send** with `A.wire.send(key,job)`:

   ```lua
   A.wire.send("late",{target=to,msg=("late:%.0f:%d"):format(A.wire.revision(),minutes),valid=function()
       return A.leader==to and A.liveMember(to) and UnitGUID(A.units[to])==guid
   end})
   ```

   Leave out `target` for the whole group. `valid` is asked again right before sending, because the queue can wait. **A whisper without `valid` is dropped without an error** unless a private vote is open.
2. **Give the key a place** in the list `order` at the top of `Sync.lua`. Earlier goes first. A key that is not in the list is never sent, also without an error. One key holds one waiting message, a newer one replaces it. To whisper many players at once, use one key for each, as `owed1` to `owed40`.
3. **Receive** in the function `receive` in `Sync.lua`, before the general patterns at its end: `if whisper and msg:sub(1,5)=="late:" then A.members.receive(sender,msg) return end`. `A.receive` has already checked that `sender` is a group member. Match the whole text with a strict pattern, check that this sender may say it, and limit numbers and lengths.
4. Text and prefix fit into 255 bytes together. Sending once can fail: repeat a few times until an answer comes, as `Owed.lua` does, or let the next message replace the lost one.
5. Send codes and numbers, never a translated text.
6. Versions without your message ignore it. So the feature has to work when no answer comes.
7. Write a check with one Lua state for each player, `tests/owed.mjs` is a good model. Describe the message in `SYNC.md`.

## Codes

The Import page uses `A.readPaste(text)`, which finds out what the text is. `A.import(text)` takes one code, `A.import(text,true)` several, one per line.

| Code | Content |
|---|---|
| `OXM:` + Base64 of JSON with `assignments[]`, `version` 1 to 3 | Plan: each entry has `bossName`, `sections[]` and maps |
| `OXM:` with `type: "roster"`, `"council"` or `"reserves"` | Roster, council rules, soft reserves |
| Base64 of zlib-packed JSON | Loot lists in Gargul's shape: `wishlists`, `softreserves`, `hardreserves` |
| Any of these as plain JSON | The same |
| A table with `Group,Slot,Name,` or `Character,Class,Group,Admission,` on top, or a list of names | Roster, season report, or names for a template (`RosterText.lua`, `Template.lua`) |
| `OXME:` | Encrypted for the website. Always refused |

Limits: 1,050,000 characters for a paste, 790,000 bytes for the JSON inside.

Examples: `tests/*.txt` and `lab/sample-loot.json`. To read one:

```bash
node -e "console.log(Buffer.from(require('fs').readFileSync('tests/v3.txt','utf8').slice(4),'base64').toString())"
```

`OXMRaid_Site/Data.lua` sets one string, `oxs2:` + Base64 of JSON with `v: 2`. `Site.lua` lists every field it accepts, `tests/site.mjs` builds valid and broken ones.

## Studio and tests

| File | Job |
|---|---|
| `tests/wow.lua` | A small imitation of the WoW API. An unknown frame method raises an error on purpose |
| `tests/world.lua` | Adds a raid with bosses, corpses and hidden values. For checks only |
| `lab/bridge.lua` | Adds what the studio needs to draw and click. Some checks use it too |
| `tests/facts.lua` | A separate imitation for `OXMRaid_Data` |

The studio and most checks load the real addon files in the order of the TOC into Lua 5.1 compiled to WebAssembly. Each player gets a separate Lua state, and the test or the studio carries the addon messages between them.

`lab/build.mjs` packs all of it into one offline page. `companion/` is the small page for reading saved loot that the studio embeds.

An API function that these files do not know is missing in the checks too. If you use a new one, add it with the behaviour of the real client, for both games if they differ. If only your check needs it, define it there.

A new file `tests/<name>.mjs` runs by itself with `pnpm test`, and with `--browser` if the name ends in `-browser`. `tests/voters.mjs` is the shortest model for one client.
