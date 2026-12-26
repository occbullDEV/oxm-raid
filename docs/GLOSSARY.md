# Words in this project

Short meanings for code and docs. `code` is the name to search for.

## The game

| Word | Meaning |
|---|---|
| **Forever** | WoW Forever, one of the two games the addon supports (interface 16001). Characters have a first and a last name, and the game can hide values from addons. `A.forever` is true. |
| **TBC Anniversary** | The other game, The Burning Crusade (interface 20505 and 20506). A name can carry a realm, like `Kato-Home`. `A.forever` is false. |
| **Raid leader** | The player with the crown in the game. Only this player sends plans. `A.leader` |
| **Master looter** | The player the game lets hand out loot. `A.master` is only true or false: is master loot on? The player's name is in `A.controller`. |
| **Assistant, officer** | A player the raid leader promoted. `A.officers` also contains the raid leader and the master looter. |

## Loot

| Word | Meaning |
|---|---|
| **Host, controller** | The player who runs the loot in the addon: the master looter, or the raid leader when master loot is off. `A.controller` is the name, `A.host()` asks "is it me?". On screen we say "master looter". |
| **MS** | Main spec: the player needs the item for their main role. |
| **OS** | Off spec: the item is for a second role. |
| **BIS** | Best in slot: the best item for this place on the body. |
| **DE** | Disenchant: nobody needs the item, so it becomes crafting material. |
| **Bank** | The item goes to the guild bank. `Bank` and the four codes above are saved and sent as they are, never translated. |
| **Soft reserve** | A player says before the raid which item they want. If it drops, those who reserved it come first. In the code: a claim with `origin="SR"`. |
| **Hard reserve** | The item is taken out of normal loot before the raid. In the code: `loot.hard`, with the number of copies in `loot.quantities`. |
| **Loot council** | A few players who vote on who gets an item. `Council.lua` |
| **Council pick, LC** | A winner the council chose on oxm.gg before the raid. A claim with `origin="LC"`. |
| **Claim** | One line in the loaded loot list: this player wants or reserved this item. `loot.items`, `Claims.lua` |
| **Round** | One decision about one item: replies, notes, votes and rolls, until it is closed. The open one is `A.active`. |
| **Slot** | Mostly the number of a drop in the loot window (`drop.slot`). In a plan it is a numbered place in a group (`row.slot`). |
| **Copy** | One real item. Two identical swords are two copies. The game's item GUID tells them apart. |
| **Held item** | A copy that sits in the bags of the player who ran the loot and still has to be given away. `A.db.held` |
| **Owed** | A held item that already has a winner. The winner sees it as "still to get". `A.owed`, `Owed.lua` |
| **+1** | How many main spec items a player already won tonight. `A.plus`, `PlusOne.lua` |

## Plans

| Word | Meaning |
|---|---|
| **Plan** | All assignments for one raid. Your own is `A.db.plan`, the one from the raid leader is `A.received`. |
| **Page** | One part of a plan, usually one boss. `plan.pages`, the open one is number `A.page`. |
| **Step** | One map of a page. A boss with three phases can have three. `page.maps`, the open one is number `A.step`. |
| **Seat** | A place in the raid or in a plan that a player fills. In the studio and in the tests a seat is one simulated player. |
| **Duty** | A job in the plan with a player's name on it, such as "Tank 2" or "Interrupt". `A.duties`, `Duties.lua` |
| **Split** | A guild that is too big for one raid makes two or more. Each is a split. On screen we say "raid group". |
| **Split tag** | 64 letters and digits that say which split a plan belongs to, so loot lists do not end up in the wrong raid. `splitScope`, read with `A.splitScope()`. |

## The addon

| Word | Meaning |
|---|---|
| **Secret value** | A name, ID or text that Forever hides from addons in a fight. Comparing or joining it raises an error. Read names with `A.safe`, test other values with `A.safe.secret(v)`. |
| **Studio** | `OXM-Raid-Lab.html`, built by `pnpm studio` from `lab/`. It runs the real addon in a browser, without the game. |
| **Companion** | A small page that reads a saved loot history. The studio contains it. `companion/` |
| **OXM Sync** | A desktop app that moves data between the game folder and oxm.gg. It is not in this repository and not public yet. |
| **Facts** | What the game shows about items, vendors, quests and loot sources. Never names or chat. Saved in `OXMRaidFacts` by the addon `OXMRaid_Data`. |
| **Tonight** | The page to open between two pulls: bosses, your next job, your loot. `A.tonight`, `Tonight.lua` |
| **Prefix** | The label on every message between players, `OXMRaid4`. The game hands us only messages with this label. `A.prefix` |

Something missing? Please open an issue. If you had to ask, others will too.
