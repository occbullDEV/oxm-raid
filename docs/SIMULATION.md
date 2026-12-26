# Practice runs in the studio

The studio is one offline web page. It runs the real addon code for three players at the same time, in a simulated group. Use these runs to learn a feature, to check a change, or to look up how a feature is meant to behave.

- **Start here:** [Open the studio](#open-the-studio), [Players and controls](#players-and-controls), [How to read a run](#how-to-read-a-run)
- **Plans:** [Send a plan](#send-a-plan), [Find your way in a plan](#find-your-way-in-a-plan), [My duties](#my-duties), [Raid duties](#raid-duties), [Send a small change](#send-a-small-change), [Review an assignment swap](#review-an-assignment-swap), [Pin a boss or phase](#pin-a-boss-or-phase), [Mark a plan reviewed](#mark-a-plan-reviewed), [Maps and position names](#maps-and-position-names), [Take a plan from a file](#take-a-plan-from-a-file), [Answer a drop from the map](#answer-a-drop-from-the-map)
- **Loot council:** [Vote and award](#vote-and-award), [Voters, reminders and No vote](#voters-reminders-and-no-vote), [Vote timer](#vote-timer), [Restart a vote](#restart-a-vote), [Vote before seeing results](#vote-before-seeing-results), [Private votes](#private-votes), [Rules for an award](#rules-for-an-award), [A vote changes while you confirm](#a-vote-changes-while-you-confirm), [Council picks](#council-picks), [A player who is not eligible](#a-player-who-is-not-eligible), [Same item again](#same-item-again), [Queue the next votes](#queue-the-next-votes), [Reply sheet](#reply-sheet), [Loot card](#loot-card), [Answer by whisper](#answer-by-whisper), [40 players](#40-players), [Long loot lists](#long-loot-lists)
- **Rolls:** [Choose who can roll](#choose-who-can-roll), [Tied roll](#tied-roll), [Roll log](#roll-log), [Group loot](#group-loot)
- **Reserves and wishes:** [Soft reserves](#soft-reserves), [Hard reserves](#hard-reserves), [Check names](#check-names), [My wishes](#my-wishes), [Import more than one code](#import-more-than-one-code)
- **Trades:** [Assign later](#assign-later), [Wrong trade partner](#wrong-trade-partner), [Time runs out](#time-runs-out), [An item comes back](#an-item-comes-back), [Vote on items in your bags](#vote-on-items-in-your-bags), [Pickup without confirmation](#pickup-without-confirmation), [Wrong recipient](#wrong-recipient), [Bank and disenchant](#bank-and-disenchant)
- **History:** [Totals](#totals), [Shared awards](#shared-awards), [Copy awards for the website](#copy-awards-for-the-website), [Saved awards](#saved-awards), [Winners in chat](#winners-in-chat)
- **Setup:** [Roster and raid groups](#roster-and-raid-groups), [Players who swap between bosses](#players-who-swap-between-bosses), [Raid check](#raid-check), [Cooldowns](#cooldowns), [Combat log](#combat-log), [Who has the addon](#who-has-the-addon), [Named voters](#named-voters), [Council profiles](#council-profiles), [Skip items in the loot queue](#skip-items-in-the-loot-queue), [Junk loot](#junk-loot), [Import formats](#import-formats)
- **Recovery:** [Lost messages](#lost-messages), [A raider reloads](#a-raider-reloads), [The host reloads during a vote](#the-host-reloads-during-a-vote), [The host reloads with named voters](#the-host-reloads-with-named-voters), [The leader changes](#the-leader-changes), [Drafts stay](#drafts-stay)
- **Behind it:** [Automated checks](#automated-checks), [What the studio cannot show](#what-the-studio-cannot-show)

## Open the studio

```sh
pnpm install
pnpm studio
```

This builds three files in the main folder. They are not part of the repository.

| File | Use |
| --- | --- |
| `OXM-Raid-Lab.html` | The studio. Open it in a browser, no server needed |
| `OXM-Import-Codes.html` | All sample codes on one page, for copying into the game |
| `OXM-Loot-Companion.html` | Reads a saved history file and shows the awards |

## Players and controls

You play three characters. Switch with the buttons at the top or with the keys `1` to `3`.

| Client | Players |
| --- | --- |
| Forever | Mira Vale (raid leader and master looter), Mira Stone (raider), Kato Dawn (assistant) |
| Forever · Bandalar seats | Bram (raid leader), Briar, Ash |
| Forever · 40 players | The three from Forever and 37 simulated ones |
| TBC Anniversary | Mira, Kato, Moon |

| Control | What it does |
| --- | --- |
| **Start over** or `R` | A fresh session. Changing the client does the same |
| **Window**, **Side by side**, **Screens** | One or all players on screen |
| **Test codes** | Sample codes. **Fill import** puts one into the Import page of the current player |
| **Plan file** | Reads a plan from a file |
| Scenarios, search with `/` | Prepares a situation, for example a drop or a trade |
| **Game conditions** | Failures and special cases: lost messages, offline players, reloads |
| **Message log** | Every message between the players |

## How to read a run

- Every run starts with **Start over**, the client **Forever** and the player Mira Vale, unless it says something else.
- `A > B` means: click A, then B.
- "Scenario" means a button in the list of scenarios. "Switch" means a switch under **Game conditions**.
- "Load the code X" means: **Test codes > X > Fill import**, then **Check code > Use it** on the Import page. Close an open **Sync details** panel with **Back** first.
- "Host" is the player who hands out loot: the master looter, or the leader with group loot.

# Plans

## Send a plan

1. Scenario **Load sample plan & priorities**.
2. **Plan > Send to raid > Confirm**.
3. Switch to Mira Stone and open **Plan**.

Expected: the counter goes to **3 / 3 synced**. Each player sees **YOU** at their own positions.

Rules: importing sends nothing. Only the raid leader can send. The old plan stays on screen until the new one is complete. A new plan never changes the page, the boss or the map that somebody is looking at.

## Find your way in a plan

1. Load the code **Assignment swap · Before**. Open **Plan > Jump to**.
2. Switch on **Only mine**. Type `Stone`. Switch **Only mine** off again.
3. Clear the search with Escape, type `Stack` and press Enter.

Expected: **Only mine** leaves Encounter 1. The search for `Stone` finds nothing until **Only mine** is off. Enter opens the map Stack of Encounter 2.

Rules: **YOU** marks a boss where you have a named job. **My marker** marks a phase with your character on the map. The list has pages of 16, change them with the mouse wheel or **More** and **Earlier**. If a new plan arrives while the list is open, choose **Refresh list**.

## My duties

1. Scenario **Load v3 map & groups**. Open **Plan > Jump to > My duties**.
2. Choose **Map** in the row **Spread**.

Expected: three rows for Mira Vale. The map opens at the phase Spread.

Rules: in the game `/oxr duties` opens the same page. A plan without names cannot find you.

## Raid duties

1. Scenario **Load Bandalar example**. Open **Plan > Jump to > Raid duties**.
2. Look at **Assigned**, **No duties** and **Check**.
3. Start over, load **Assignment swap · Before**, open the page again and choose Mira Stone.

Expected in step 2: the example has invented names, so 0 of 3 players are assigned, and the page counts unfilled and unmatched places. Expected in step 3: three rows for Mira Stone.

Rules: this page only checks. It never assigns anybody. **Unfilled** counts empty places. A place in the roster alone does not count as a duty.

## Send a small change

1. Load **Raid sync · Original**. **Send to raid > Confirm**, wait for **3 / 3 synced**.
2. Load **Raid sync · One change** and send it the same way.
3. Look at the **Message log**. Then open **Plan > Jump to > Plan changes** as Mira Stone.
4. Load **Raid sync · 13 changes** and send it.

Expected: step 2 sends one `delta` message and gets two `ack`, not the whole plan. Mira Stone sees **1 change** with the new text "Cover right instead". Step 4 sends two `edits` messages.

How it works: [SYNC.md, Plans](SYNC.md#plans).

## Review an assignment swap

1. Load **Assignment swap · Before** and send it.
2. As the leader and as Mira Stone open Encounter 2, **Route / Stack**, with **Jump to**.
3. As the leader choose the code **Assignment swap · After**, then **Fill import > Check code > What changed**.
4. **Back to result > Use it**, then send the plan again.
5. As Mira Stone open **Jump to > Plan changes**.

Expected: step 3 shows three changes before you accept them. After step 4 both players still see Stack, although it moved in the list. In step 5 all three changes are for Mira Stone. **Marker changed** opens the map.

## Pin a boss or phase

1. Scenario **Load v3 map & groups**, then send the plan.
2. Open **Jump to**, choose Bandalar, **Formation / Spread**. Open **Jump to** again and choose **Pin for raid**.
3. Switch to Mira Stone, open **Plan** and choose **Go to pin**.
4. As the leader open another map, then **Jump to > Move pin here**. Then **Unpin**.

Expected: Mira Stone stays on her page until she chooses **Go to pin**. A new plan or **Unpin** removes the pin.

## Mark a plan reviewed

1. Scenario **Load sample plan & priorities**, send the plan, open **Sync details**. It says **0 / 2 reviewed**.
2. As Mira Stone open **Plan > Mark reviewed**.
3. Go back to Mira Vale. Then send the plan again.

Expected: **1 / 2 reviewed** after step 2. Zero again after step 3. Opening or browsing a plan never counts as a review.

## Maps and position names

1. Choose the client **Forever · Bandalar seats**. As Bram send the plan.
2. As Briar and as Ash open **Plan** and **Groups**.
3. As Bram load **Bandalar template** and send it.

Expected: **YOU** marks the position of each player. After step 3 the named markers are gone, because a template has no names.

Also try **Expand map** and **Split view** with the mouse and with Tab and Enter. Closing a map with Escape puts the focus back on the button that opened it.

## Take a plan from a file

1. Choose **Plan file** at the top, then **Before**, then **Stage in Import**.
2. **Open update**. Check the destination, the first boss and the number of positions. **Use it**.
3. Do the same with **After** and look at **What changed** before you accept it.

Expected: only the leader's own plan changes. The loot list stays. Nothing is sent before **Send to raid**. **Back** cancels.

You can choose your own `.txt` file with one exported plan. With **Watch for changes** the page looks at the file every five seconds. This needs a browser that supports it.

## Answer a drop from the map

1. Load **Raid with section lists** and send the plan. As Mira Stone open **Plan**.
2. As Mira Vale use the scenario **Open two identical drops** and start a vote for slot 1 in **Loot**.
3. As Mira Stone choose **MS** below the plan, then **OS**.

Expected: Mira Stone never leaves the map. Mira Vale sees the last answer.

# Loot council

## Vote and award

1. Scenario **Open two identical drops**. Open **Loot** and choose **Start vote** for slot 1.
2. Choose Mira Stone, then **Vote**.
3. As Mira Stone open **Loot** and answer **OS**.
4. As Kato Dawn open **Loot**, choose Mira Stone, then **Vote**.
5. As Mira Vale choose Mira Stone, then **Award to Mira Stone > Off spec > Confirm**.
6. **Check it > Confirm**. Open **History**, the award and **Vote details**.

Expected: after step 5 History is still empty. After step 6 it has one award. **Vote details** shows 2 votes for the winner. The second copy still needs its own vote.

Rules:

- An assistant can vote. Only the host can award.
- An award counts only after the check that the player really has the item.
- **Vote details** shows numbers and rules as they were at that moment. It never says who voted for whom. It stays on the host's computer.
- The switch **The next award fails** makes the game refuse the item. The vote stays open and nothing is saved.
- **Confirm** is hidden until you choose a reason. **Guild bank** and **Disenchant** are saved, but they are not player awards and are never part of an export.

## Voters, reminders and No vote

1. Scenario **Practice loot council**. A Brutality Blade is a council pick for Mira Stone, and all three have answered.
2. **View voters > Remind**. Look at Kato Dawn.
3. As Kato Dawn choose **Loot > No vote**.
4. As Mira Vale look at **View voters** again.
5. As Kato Dawn choose **Undo no vote > Confirm**.

Expected: Kato Dawn sees the reminder without losing the current page. After step 3 the voter list says **Chose no vote**, and Kato's loot answer is still there. After step 5 the vote is open again.

Rules: a reminder goes only to online council members with the addon who still have to vote, once for each round. It is not a chat message. **No vote** still counts as a voter for "more than half".

## Vote timer

1. Scenario **Practice loot council**. **View voters > Start timer**.
2. Use **Advance 30 seconds** until the time is over.
3. As Kato Dawn vote anyway.

Expected: **Time up** appears. Nothing is decided and no vote is lost. A late vote counts.

Set the default under **Settings > Vote timer**.

## Restart a vote

1. Scenario **Open two identical drops**. Start the vote for slot 1 and vote for Mira Stone.
2. As Mira Stone answer **OS**. As Kato Dawn choose **No vote**.
3. As Mira Vale **View voters > Restart vote**. Read the question, then confirm with **Restart vote**.

Expected: no votes and no **No vote** are left, **0 of 2 voted**. The answer **OS** is still there. Slot 2 is not touched. Only the host can do this, and not for group loot or a running roll.

## Vote before seeing results

1. **Settings > Vote before seeing results** on. Then **Open two identical drops** and start a vote for slot 1.
2. As Mira Vale vote for Mira Stone.
3. As Kato Dawn open **Loot**. Choose **No vote**. Then vote for Mira Stone.

Expected: Kato Dawn sees **Hidden** until there is a real vote. **No vote** does not show the results. Taking the vote back hides them again. Mira Stone is not in the council and sees public totals at once.

The host sets this for the raid. A player who wants it only for the own screen uses **Hide results until I voted**. Older versions may show the results at once.

## Private votes

1. **Settings > Private votes** on. Then **Open two identical drops** and start a vote for slot 1.
2. As Mira Stone answer **OS**, then **My note**, write something, **Send note**.
3. As Kato Dawn choose Mira Stone and vote.
4. As Mira Vale choose Mira Stone.

Expected: everybody sees the answer **OS**. Only Mira Vale sees the note, the gear and all votes. Kato Dawn sees only the own vote and can use **Check mine**. The mode is fixed while a round is open.

## Rules for an award

1. **Settings > Awards**: switch on **Enough votes**, **A clear winner** and **Nothing after a pass**.
2. As Kato Dawn open the same page. Choose **My own rules**, then **The raid's rules**.
3. As Mira Vale **Open two identical drops**, start a vote for slot 1. As Mira Stone answer **MS**, as Kato Dawn vote for Mira Stone.
4. As Mira Vale try to award it to Mira Stone.
5. Vote for yourself and try again. Then move your vote to Mira Stone, and as Mira Stone answer **Pass**.

Expected: Kato Dawn sees the raid's rules but cannot change them. Step 4 is stopped, because only 1 of 2 votes is there. Step 5 is stopped by the tie, and then by the pass.

| Rule | Stops an award when |
| --- | --- |
| **Enough votes** | Not more than half of the council has voted |
| **A clear winner** | Another player has as many votes |
| **More than half for the winner** | The winner does not have the votes of more than half of the council |
| **The player has answered** | The player has not answered. Bank and disenchant are still possible |
| **A note for main spec** | It is a main spec award without a note |
| **Nothing after a pass** | The player passed |

A council member who is offline or chose **No vote** still counts for "more than half". The rules cannot be changed while a vote is open.

## A vote changes while you confirm

1. **Open two identical drops**, start the vote for slot 1, choose Mira Stone, then **Award to Mira Stone > Main spec**. Do not confirm.
2. As Kato Dawn vote for Mira Stone.
3. Go back to Mira Vale.

Expected: "Votes changed. No award was made." **Confirm** is gone. Choose **Back** and look again. The same happens if the answer, the gear or the note of the player changes, or if a roll ends.

## Council picks

A council pick is a winner that was chosen on the website before the raid.

1. Load **Council preassignment**. Then **Open two identical drops** and start the vote for slot 1.
2. As Kato Dawn open **Loot**. The pick is not visible there.
3. As Mira Vale choose Kato Dawn and **Award to Kato Dawn**. Read the warning, **Back**. Award it to Mira Stone and check it.
4. Look at the second copy.
5. Start over and load **Two council winners**. Award the first copy to Mira Stone, do not check it yet, and open slot 2.

Expected: the pick is a hint. It never awards by itself and never skips a check. After an award the loot list is old and has to be loaded again before the pick is used for the next copy. In step 5 the second copy names Kato Dawn, and Mira Stone shows **1 owed**. Two picks have the same rank, there is no order.

## A player who is not eligible

1. Load **Council availability**. Scenario **Open two identical drops**.
2. Switch **Raider ineligible for slot 1** on.
3. **Loot**, slot 1, **Check item**.

Expected: Mira Stone is **Not eligible**. Yara Lake has **No raid match**, because she is not in the group. Switch it off again and Mira Stone is **Eligible**. The addon never chooses somebody else by itself.

## Same item again

1. Load **Council preassignment**. **Open two identical drops**, award the first copy to Mira Stone for main spec and check it.
2. Load the same code again and start the vote for the second copy.
3. Choose Mira Stone and look at **Recent loot**.

Expected: the addon shows that Mira Stone won the same item in the last 7 days. You can still award it, but you have to choose a reason yourself. Bank, disenchant and items that are not handed over yet do not count. Only awards saved on this character are known.

## Queue the next votes

1. Scenario **Queue several votes**. The vote for slot 1 is open. Vote for somebody.
2. **Queue next > Slot 3 > Queue all**.
3. **Back to loot**. Your vote is still there. Choose **Cancel**.
4. **Start next vote**.

Expected: the order is 3, 2, 4, 5. Slot 3 opens without votes. **Clear next** removes only the first item, **Clear queue** all of them.

With council picks: scenario **Plan council picks**, then **Plan votes > Queue picks**. Only slots 1 and 3 get a number.

Rules: only the host sees the order. A queue never picks up or awards anything. Closing the loot window or a new host clears it.

## Reply sheet

Players answer for several items at once, before the first vote.

1. Scenario **Plan council picks**. **Plan votes > Queue all > Request replies**.
2. As Kato Dawn **Loot > Reply sheet**. Choose **BIS** for one item, add a note, then **Pass remaining > Send replies**.
3. As Mira Vale choose **Review replies**.
4. **Back to queue > Start next vote**.

Expected: Kato Dawn sees **Master looter has it**. Mira Vale sees the answers and the note. In step 4 the answer of Kato Dawn is already filled in. No vote and no award was made.

Rules: a draft is private until **Send replies**. An empty answer is no answer, Pass is one. A note has 96 bytes at most. When a vote starts, the answer becomes visible to all. The note follows the rule for the round, public or private. The host can send one reminder for each sheet.

## Loot card

1. Scenario **Answer on the loot card**.
2. As Mira Stone answer on the small card.

Expected: the card shows both items, the time left and the buttons **Main spec**, **Off spec**, **Best in slot**, **Pass** and **Note**. The main window does not open. Switch the card off under **Settings > Notices & display**.

## Answer by whisper

For players without the addon.

1. **Open two identical drops**, start the vote for slot 1. **Whisper replies > Enable replies > Back**.
2. Choose **Simulate whisper reply** under **Game conditions**.
3. Choose Mira Stone, then **Award to Mira Stone > Main spec**. Before you confirm, simulate another whisper.
4. **Back**. As Mira Stone answer **BIS** with the addon. Simulate a whisper once more.

Expected: step 2 shows **MS** with **/w**. In step 3 the answer changes to Pass and the confirmation is gone. In step 4 the answer from the addon wins.

In the game you paste the invitation into group chat yourself. A player whispers for example `OXM 4000 MS`, with the number from the invitation and MS, OS, BIS or PASS. The answer is public, also with private votes. It counts only for a player in the group with the right character ID. Every new invitation has a new number.

## 40 players

1. Choose the client **Forever · 40 players**. **Open two identical drops**, start the vote for slot 1.
2. Wait about ten seconds. Open **All players**, choose **BIS**, then **All**, then **Zora**.

Expected: **31 / 40 replied**, if your three players have not answered. Six of the simulated players never answer. The filter marks players and does not move them. Zora opens in the list, nothing is awarded.

Also try **Compare**: choose a player, **Compare**, then a second one. Both stay open while answers arrive.

The simulated players answer to loot, but have no addon. A plan can never reach **40 / 40 synced** here.

## Long loot lists

1. Choose **Open 24 drops** under **Game conditions**.
2. Scroll to slot 13. Open **History**, then **Loot**.
3. Start the vote for slot 15, then **Cancel**.

Expected: the list is still at slot 13 both times. **Close loot window** and new loot start at slot 1 again.

# Rolls

## Choose who can roll

1. Scenario **Practice loot council**. **Roll setup**.
2. Compare **Can loot it**, **Main spec**, **Soft reserves** and **Pick players**.
3. **Main spec > Start roll**.

Expected: with **Main spec** only Mira Vale (MS) and Mira Stone (BIS) can roll. Kato Dawn has no roll button. A later answer does not add a player. A roll never awards an item by itself.

The time is 30 seconds. Click **30 sec** to change it to 10 or 20.

## Tied roll

1. **Open two identical drops**, start the vote for slot 1, **Call roll**.
2. Scenario **Simulate a top tie**. Mira Vale and Mira Stone have 89, Kato Dawn has 44.
3. **Roll again > Roll**. As Mira Stone **Loot > Roll**.
4. Look at **Copy roll** for a line that you can paste into group chat.

Expected: only the two tied players can roll again, with `/roll 101 200`. Kato Dawn is **Not eligible**. The score on screen stays between 1 and 100. The host still has to award the item.

Rules: a decision has eight roll windows at most, empty ones count too. The first valid roll of a player counts. A roll in chat does not name an item, so check the names. Old commands do not count in the next window.

## Roll log

1. Scenario **Practice soft reserves**. **Roll setup > Soft reserves > Start roll**, then **Simulate a top tie**.
2. **Roll again**, and roll as both players. Use **Advance 30 seconds**.
3. As Mira Vale **History > Rolls > Brutality Blade**. Use **Next round** and **Prev round**.

Expected: round 1 has two times 89 and names the player who was not eligible. Round 2 has the new rolls. The log keeps the last 40 decisions on the host's computer. Other players do not get it.

## Group loot

The game hands out the item, not the master looter.

1. Scenario **Start a group roll**. **Loot > Roll now**.
2. Choose **Need** as Mira Vale, **Greed** as Mira Stone and **Pass** as Kato Dawn, each under **Loot > Roll now**.
3. Scenario **Resolve group roll**.

Expected: the need roll wins. History does not change, because the addon did not decide anything.

With a council:

1. Start over, **Start a group roll**. As the leader **Loot > Roll now > Council**.
2. As Mira Stone answer **MS**. As the leader choose Mira Stone, then **Call winner > Confirm**.
3. As Mira Stone choose **Need**, as the others **Pass**. **Resolve group roll**.

Expected: "Everyone still chooses their own roll." After the roll the leader gets **Check it**. If somebody else wins the roll, no award is saved for Mira Stone.

**Collect later** instead of **Call winner** lets the leader take the item and decide afterwards, as in [Assign later](#assign-later).

# Reserves and wishes

## Soft reserves

1. Scenario **Practice soft reserves**. **Roll setup > Soft reserves**.
2. **Start roll**.

Expected: **2 / 3 can roll**. Kato Dawn has no reserve and no roll button. A player with two reserves for the item still gets one roll. A wish without a reserve is not enough.

Rules: this choice is blocked if the item has a hard reserve or a council pick, or if a name on the list does not match the raid. Check the list first.

## Hard reserves

1. Load **Ranked + two hard copies**. **Open two identical drops**, start the vote for slot 1.
2. Award it to a player and read the question.
3. On the Import page check the code **Council preassignment**, but do not use it.

Expected: the item says **HARD RESERVE x2**. The addon asks if this is a **Reserved copy** or an **Other copy**. In step 3 the page shows that the new code would remove the hard reserve. **Back** keeps everything.

## Check names

1. Load **Check names**. **Priorities > Check names**.
2. Look at **Issues**, **Names**, **Hard reserve** and **Soft reserves**.
3. Choose **Disconnect raider** under **Game conditions** and look at **Offline**.

Expected: Yara Lake has **No raid match**. The wish of Mira Vale for item 2836 collides with a hard reserve. In step 3 the entries of Mira Stone are under **Offline**. "In the group" does not mean that the game allows this player to get the item. That is known only when it drops.

## My wishes

1. Load **Council + wishlist + reserves**. **Priorities > My wishes > Allow requests > Confirm**.
2. As Mira Stone **Priorities > My wishes > Request mine**.
3. As Mira Vale **Stop requests**. As Mira Stone ask again.

Expected: Mira Stone sees only her own rows for 60 seconds. After step 3 she is asked to talk to the master looter. Drafts on other pages stay.

## Import more than one code

1. Load **Council + wishlist + reserves**. It has several lines, one code on each.
2. Load **Council preassignment** alone, but stop after **Check code**.

Expected: step 1 loads everything together. Each new loot code replaces the whole loot list, so step 2 shows what would be lost. To keep several lists, paste all codes at once, one on each line. An error names the line.

A mixed paste with a plan and loot changes both. The plan is still not sent to the raid.

# Trades

## Assign later

1. **Open two identical drops**. **Loot**, start the vote for slot 1, **Assign later > Confirm**. Then **Close loot window**.
2. **Loot > Trades > Open council**. Choose Mira Stone, **Award to Mira Stone > Main spec > Confirm**.
3. Scenario **Open empty trade**. In the game window choose **Add to trade**.
4. Scenario **Complete pending trades**. Then **Check it > Confirm**.

Expected: the right copy goes into the trade. History has the award only after step 4. Identical items look the same in the game, so check bag and slot before you accept. You find a copy with a search like `loot 2` or `bag 0:2`.

Also open **Tonight** as Mira Stone after step 2: the item is there as "still to get".

You can collect several items this way before any vote. The others get no question until you open one.

## Wrong trade partner

Do steps 1 and 2 of [Assign later](#assign-later) first.

1. Scenario **Preview next trade**. Three more scenarios appear. Use **Change partner ID briefly**, then **Cancel trade**.
2. **Preview next trade** again, then **Hide partner ID** and **Complete this trade**.
3. In a new run switch **Trade to the wrong player** on, then **Preview next trade**.

Expected: step 1 shows a warning that stays until the trade is cancelled. In step 2 the addon could not see who got the item and asks you. In step 3 it names the wrong player, and this trade cannot be saved as a delivery to Mira Stone.

The addon warns, but it cannot stop a trade. You accept it in the game.

## Time runs out

1. Collect a copy as in step 1 of [Assign later](#assign-later). Open the Import page and type something.
2. Scenario **Under 1 min left**.
3. Scenario **Expire first trade window**.

Expected: step 2 shows a message, and your page and your text stay. After step 3 the copy says **Bound, no timer**. It can no longer be awarded to somebody else.

The scenario **Trade time runs out** shows a list with four items. The reminder comes at 30, 10 and 1 minutes. Switch it under **Settings > Notices & display > Trade time is running out**.

## An item comes back

1. Do steps 1 and 2 of [Assign later](#assign-later), then **Complete pending trades**. Do not check it yet.
2. Scenario **Return last traded copy**.
3. **Trades > Check return > Cancel this award > Confirm**.

Expected: the page names the first winner and the new place in the bag. After step 3 the copy can be awarded again and History is empty.

## Vote on items in your bags

1. Scenario **Plan bag votes**. Four items are in the bags. **Loot > Plan votes**.
2. **Queue picks**, then **Queue all**.
3. **Back to loot > Start next vote**.

Expected: both Brutality Blades come first, then the Mageblade. The fourth item is **Blocked**, because its trade time is over. Only the host sees the order. It is cleared by a change of the group and by a reload.

## Pickup without confirmation

1. **Open two identical drops**. Switch **Close before pickup confirmation** on.
2. Start the vote for slot 1, then **Assign later > Confirm**.
3. After a second choose **Review pickup**. Choose the copy and confirm, or use **Dismiss**.

Expected: the addon never guesses. A confirmed copy is in the bag list without a vote or an award. The question is open for 90 seconds.

## Wrong recipient

1. **Open two identical drops**. Switch **Wrong loot recipient** on.
2. Start the vote for slot 1 and award it to Mira Stone. Choose **Problem**.

Expected: loot chat named Kato Dawn. The delivery cannot be confirmed, there are only **Back** and **Cancel this award**. Cancelling removes only the entry in the addon. It does not bring the item back.

## Bank and disenchant

1. Scenario **Bank and disenchant**. Start the vote for slot 1, then **Bank / disenchant > Edit bank**.
2. Switch from **Fixed** to **Take turns**, then **Done > Review bank > Confirm**. Then **Check it > Confirm**.
3. Do the same for slot 2.

Expected: Mira Stone gets the first item, Kato Dawn is next. The order moves on only after a checked delivery. Players who are absent, offline or not eligible are skipped and keep their place.

**Item routes** on the same page sends a chosen item always to the bank or the enchanter, 200 items at most. It is only a suggestion. It does nothing if a player wants the item, if it is Legendary, or if the loot list is old.

# History

## Totals

1. Do the run [Vote and award](#vote-and-award). Open **History > Totals**.
2. Change the time, then choose Mira Stone. Look at **No awards**.

Expected: Mira Stone has one off spec award. The page counts checked awards to players that this character handed out. Bank, disenchant, open deliveries and shared awards of other hosts do not count.

## Shared awards

1. **History > Shared awards > Start sharing > Confirm**.
2. Do the run [Vote and award](#vote-and-award).
3. As Kato Dawn **History > Shared awards > Shared totals**.
4. As Mira Vale **Shared awards > Stop sharing > Confirm**.

Expected: Kato Dawn sees the award only after **Check it**. After step 4 the page says **Sharing is off**. Shared rows never enter Kato's own history or exports.

Limits and rules: [SYNC.md, Shared awards](SYNC.md#shared-awards).

## Copy awards for the website

1. Scenario **Try 503 awards**. Open **History > Copy for oxm.gg**.
2. Choose **Next part**. Switch between **RCLootCouncil**, **Gargul** and **Nota**.
3. **Mark as sent > Confirm**. Then **Back to list > Undo mark**.

Expected: 252 awards are not sent, 250 in part 1 and 2 in part 2. Marking changes only the addon's own note. It sends nothing. Bank and disenchant are never in the text. A search in the list limits what is copied only if you choose **Copy matches**.

Never upload practice awards.

## Saved awards

1. Scenario **Try history review**. **History > Saved awards**.
2. Open **Sent, older**. Go back, switch **90 days** to **180 days**, open it again.
3. Open **Needs a look**.

Expected: two older awards at 90 days, one at 180 days. **Needs a look** has a sample with a broken raid group. This page never deletes anything.

Scenario **Review saved loot** opens the companion page with the same history. **Save history JSON** there writes a file with the names of all winners. Keep it private.

## Winners in chat

1. **Settings > Chat > Post winners in chat**, then confirm.
2. Do the run [Vote and award](#vote-and-award).

Expected: after the award nothing is posted. After **Check it** the log shows "Simulated RAID · OXM Raid - Mira Stone received item #18832." In the game this writes to the real chat.

# Setup

## Roster and raid groups

1. Scenario **Set up the raid**. **Invite missing > Invite**.
2. Scenario **Sort the groups**. **Sort groups > Move players**.
3. Start over, scenario **Load roster & bench**. **Plan > Check raid**, then **Bench**.

Expected: step 1 invites one player after the other. One says no, one is offline. Step 2 lists the moves and ends with "The groups are sorted." Step 3 finds Mira Stone in the wrong group and shows the bench with its empty places.

## Players who swap between bosses

1. Scenario **Swap players after a boss**.
2. Choose the message about the next boss.

Expected: the message names the next boss and the number of players who change. **Raid setup** shows those players first. **Bosses** switches between the lineups. The addon removes nobody from the raid.

## Raid check

1. Scenario **Raid check**. Look at the list.
2. **Tell the raid**.

Expected: food, flask or elixir and class buffs of each player. Players who are too far away are **Unknown**, never missing. Step 2 writes one line to raid chat, only after the click.

## Cooldowns

1. Scenario **Cooldowns**. Choose **Ask the raid**.
2. On **TBC Anniversary** use the scenario **Small cooldown list**.

Expected: a player is **Unknown** until somebody sees the spell or the player's addon answers. Clocks run from the cast. The small list exists only on TBC Anniversary.

## Combat log

Scenario **Ask for the combat log**. After a few seconds a small question appears, once for each character: **Turn on** or **Not now**. You can change it under **Settings > oxm.gg**.

## Who has the addon

1. **Settings > Addon check > Who has the addon**.
2. **Share voting rules**.
3. Do it again with **Forever · 40 players**.

Expected: **3 / 3 reported**, then **3 / 3 match**. With 40 players the 37 simulated ones do not answer. A raider cannot start this check.

## Named voters

1. Load **Council permissions**. Read who can vote, then **Use it**. As Kato Dawn open **Settings > Who can vote now**.
2. As Mira Vale open two drops and start a vote. Mira Vale can award, but not vote. Kato Dawn can.
3. Choose **Remove assistant role** under **Game conditions**. Look at **View voters**.
4. Start over. Scenario **Review voter changes > Use it**. **Settings > Who can vote now > Replace voter**. Choose Yara Lake, then Kato Dawn, then **Replace voter**.

Expected: a named voter also needs the role in the game. In step 3 nobody can vote. After step 4 Kato Dawn can vote instead of Yara Lake, who is not in the raid. The change is valid for this group. The list on the website does not change.

## Council profiles

1. **Settings > Council profiles > Save 1**.
2. Paste `OXR-RULES:1:011110101:60` into the field and choose **Compare code**.
3. **Apply profile > Confirm apply**. Then **Compare 1**.

Expected: step 2 shows seven changes before anything is applied. **Compare 1** warns that votes, notes and gear would be visible to all again. **Copy my rules** gives you a code to share. A profile cannot be used while a vote is open or a list of named voters is active.

## Skip items in the loot queue

Only for the host, and only for drops the host hands out.

1. **Settings > Loot queue**: switch on **Skip BoE gear**, **Skip trade goods**, **Skip recipes** and **Skip consumables**.
2. Choose **Open filter test** under **Game conditions**.
3. **Queue once** for one item. Then **Queue skipped**.

Expected: slots 1 to 5 are skipped, each with its reason. A Legendary item, a reserved item or an item somebody wants is never skipped. **Queue once** is valid only for this loot window. Without a current loot list nothing is skipped by kind.

**Items to always skip** has room for 200 items. **Edit as list** accepts many numbers at once, separated by spaces, commas or lines, and shows the changes before you save. Switch **Test late item data** on to see what happens while the game still loads the items.

To see the protection at work, load **Filter override** afterwards: items that now have a pick or a reserve come back.

## Junk loot

1. **Settings > Junk loot > Pick up junk loot** off. Scenario **Test mixed auto-loot**.
2. Switch it on and use the scenario again. Open **Loot > Loot check**.
3. Choose **Skip the next corpse** and use the scenario once more.

Expected: nothing is picked up in steps 1 and 3. In step 2 four items are requested and two are cleared, and every other slot has a reason: reserved, wanted, locked or a quest item. Nothing enters History. The addon does nothing if the game's own auto-loot is on (switch **Game auto-loot enabled**).

## Import formats

The Import page finds the format by itself. The codes are in **Test codes**, the files are in [tests](../tests/).

| Try | Expected |
| --- | --- |
| [paired-CLASSIC_PLUS.txt](../tests/paired-CLASSIC_PLUS.txt), on TBC [paired-TBC.txt](../tests/paired-TBC.txt) | A plan and its names in one paste |
| [paired-roster-CLASSIC_PLUS.txt](../tests/paired-roster-CLASSIC_PLUS.txt), on TBC [paired-roster-TBC.txt](../tests/paired-roster-TBC.txt) | The same with a roster and class colours |
| The same file with the last name removed | An error. The old plan stays |
| [bandalar-paired.txt](../tests/bandalar-paired.txt) | Sections with players and their healers |
| [roster-CLASSIC_PLUS.txt](../tests/roster-CLASSIC_PLUS.txt) and [CLASSIC_PLUS.txt](../tests/CLASSIC_PLUS.txt), one on each line | A roster and a plan together |
| [season.csv](../tests/season.csv) | A wishlist report. **Live priorities** goes back to the real list |
| [v3.txt](../tests/v3.txt) | Maps with several steps and a kick team |
| [loot-batch.txt](../tests/loot-batch.txt) | Three loot codes at once |
| **Duplicate format error** in **Test codes** | An error that names the line |

A very big paste is fine. **Clear text** clears only the field.

# Recovery

## Lost messages

1. Scenario **Load sample plan & priorities**. Switch **Drop the next packet** on. Send the plan.
2. Start over and load the plan again. Switch **Pause plan delivery to seat 2** on, send the plan, open **Sync details** and wait about 20 seconds.
3. Switch it off. Choose **Check missing**.

Expected: step 1 shows a `need` in the log and one part that is sent again, then **3 / 3 synced**. Step 2 stays at **2 / 3 synced**, Mira Stone is **Waiting**. Step 3 repairs it. A half plan is never shown.

## A raider reloads

1. Send a plan. Start a vote and answer as Mira Stone.
2. Choose **Reload raider** under **Game conditions** and confirm.

Expected: the answer and the plan come back from the other players. A page that was not saved, such as an open draft, is lost. The dialog can also simulate a lost connection.

## The host reloads during a vote

Only a vote on an item in the bags can continue.

1. **Open two identical drops**, start the vote for slot 1, **Assign later > Confirm**, **Close loot window**.
2. Open the vote for the copy in the bags. As Mira Stone answer **MS**, as Kato Dawn vote for her.
3. Choose **Simulate host reload** under **Game conditions**. As Mira Vale **Loot > Resume vote > Confirm**.

Expected: the vote closes for everybody after the reload. After step 3 the answer and the public vote are back. No award was made. You have 90 seconds.

With **Private votes** on, only the answer comes back. Mira Stone can send her note and gear again with **Review resend > Confirm**. Nothing is sent again without that click.

The switch **Delay trade tooltip on vote reload** shows the case where the game needs a few seconds to load the item.

## The host reloads with named voters

1. Load **Council permissions**. Choose **Simulate host reload**. Look at the voters in **Settings > Who can vote now**.
2. Choose **Reload with expired rules**. Then **Review rules**.

Expected: after step 1 Kato Dawn is still the voter. After step 2 voting is paused and **Who votes** needs a check. **Back** leaves it paused. Loading the code again brings the list back.

## The leader changes

1. Send a plan and open a drop. Choose **Swap raid leader** under **Game conditions**.
2. Start over. Choose **Swap master looter**. It is refused while loot is open.

Expected: after step 1 the plan is gone for everybody. The new leader has to send one. After step 2 the plan stays, and the new master looter hands out loot. More: [SYNC.md](SYNC.md#when-the-leader-or-the-host-changes).

## Drafts stay

1. As Mira Stone open **Import**, type half a code and choose **Check code**. Leave the error.
2. As Mira Vale open two drops and start a vote.
3. As Mira Stone choose **Loot > My note** and type half a sentence. Open **Import**, then **Loot > Resume note**.

Expected: the vote does not take Mira Stone away from her page. The code, the error and the note are still there. Only **Send note** sends the note. A new drop starts with an empty note.

# Behind it

## Automated checks

The same runs exist as tests. [interaction.mjs](../tests/interaction.mjs) clicks the visible buttons of three players. The scenarios are in [bridge.lua](../lab/bridge.lua), the simulated game is [wow.lua](../tests/wow.lua). A missing button fails the test.

```sh
node scripts/check.mjs                      # all tests without a browser
node scripts/check.mjs interaction style    # only these
node scripts/check.mjs --browser PATH       # the page itself, PATH is a Chrome or Edge program
```

`node tests/interaction.mjs --built` runs the test against the built page and finds an old build.

[canvas.mjs](../tests/canvas.mjs) draws all plan samples. To check a plan of your own, pass the file: `node tests/canvas.mjs my-plan.txt`. Do not add real plans with names to the repository.

## What the studio cannot show

- If the game lets a player have an item, and how long it can be traded.
- If the real game blocks a button, for example during a fight.
- How fast real servers deliver messages.
- What the addon looks like in the real game window.

Equipment, rolls and trades follow fixed rules here. For everything else there is the list in [INGAME-CHECK.md](INGAME-CHECK.md).
