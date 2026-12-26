# Messages between players

How the addon keeps a raid in step: who may send what, every message type, and what happens when messages get lost. Read this before you change anything that goes over the wire.

The code is in [Sync.lua](../OXMRaid/Sync.lua). Reply sheets are in [Sheets.lua](../OXMRaid/Sheets.lua), own wishes in [Claims.lua](../OXMRaid/Claims.lua), items still to get in [Owed.lua](../OXMRaid/Owed.lua), reload records in [Recovery.lua](../OXMRaid/Recovery.lua).

- [Overview](#overview)
- [All messages](#all-messages)
- [Transport](#transport)
- [Plans](#plans)
- [Loot rounds](#loot-rounds)
- [Reply sheets](#reply-sheets)
- [Own wishes](#own-wishes)
- [Shared awards](#shared-awards)
- [Items still to get](#items-still-to-get)
- [Who has the addon](#who-has-the-addon)
- [When the leader or the host changes](#when-the-leader-or-the-host-changes)
- [After a reload](#after-a-reload)
- [Lines in group chat](#lines-in-group-chat)
- [Versions and languages](#versions-and-languages)
- [Rules for a change](#rules-for-a-change)
- [Tests](#tests)

## Overview

Every message is a World of Warcraft addon message with the prefix `OXMRaid4`. There is no server. Messages go to the group channel (instance, raid or party chat for addons) or as a whisper to one player.

| Role | May send |
| --- | --- |
| Raid leader | The plan, small plan changes, the pin on a boss or phase |
| Loot host: the master looter, or the leader with group loot | The loot round, the voting rules, shared awards, reply sheets |
| Assistants, if the host's rules allow it | Votes |
| Every member | Replies, notes, and requests for something that is missing |

The game reports who sent a message. The addon trusts only that name, never a name inside the message. Every receiver checks the role again.

**The path of a plan**

1. The leader chooses **Send to raid** and confirms. The plan is compressed, cut into parts and sent to the group as `plan`.
2. A receiver collects the parts, asks for missing ones with `need`, checks the whole plan and only then replaces the old one.
3. It answers `ack`. The leader's counter goes up, for example to **3 / 3 synced**.

**The path of a loot round**

1. The host starts a vote. The state of the round goes to the group as `round`.
2. Players send `reply` and `note`, council members send `vote`. In a public round this goes to the group channel, in a private round only to the host.
3. The host checks each one and sends an updated `round`. That update is also the receipt.
4. The host awards the item. Nobody else can. The award stays with the host, unless the host shares awards.

## All messages

A message is text with fields separated by `:`. In the table, "parts" means that the message is cut into numbered parts.

### Plans

| Message | From | Channel | Purpose |
| --- | --- | --- | --- |
| `plan` | Leader | Group | The whole plan, in parts |
| `delta` | Leader | Group | A small change to the plan in one message |
| `edits` | Leader | Group | Several small changes, in up to four parts |
| `seen:plan` | Leader | Group | Reminder of the current plan revision |
| `need:plan` | Member | Group | Asks for missing parts, 32 at most |
| `ack` | Member | Group | This plan revision was accepted |
| `pin` | Leader | Group | The boss or phase the raid should look at. Zeros remove it |
| `review` | Member | Whisper to the leader | "I have read the plan" |
| `reviewed` | Leader | Whisper to the member | Confirms `review` |
| `check` | Leader | Group | After a reload: does somebody still have my plan? |
| `ready` | Member | Group | Yes, with a proof from the earlier transfer |

### Loot rounds

| Message | From | Channel | Purpose |
| --- | --- | --- | --- |
| `round` | Host | Group | The whole state of the round and the voting rules, in parts |
| `seen:round` | Host | Group | Reminder of the current round revision |
| `need:round` | Member | Group | Asks for missing parts |
| `reply` | Member | Group, private round: whisper to the host | MS, OS, BIS or Pass, with worn gear |
| `note` | Member | Group, private round: whisper to the host | A note for the council, 96 bytes at most |
| `vote` | Council member | Group, private round: whisper to the host | A vote, "no vote", or its withdrawal |
| `rcpt` | Host | Whisper | Private round: your note and vote arrived |
| `ownask` | Member | Whisper to the host | Private round: what do you have from me? |
| `own` | Host | Whisper | The answer: own vote, gear and note only |
| `remind` | Host | Group | Asks council members who still have to vote |
| `rulesask` | New host | Group | Asks the old host to confirm the rules |
| `rulesok` | Old host | Group | Confirms them |

### Reply sheets

| Message | From | Channel | Purpose |
| --- | --- | --- | --- |
| `sheet` | Host | Group | The list of items to answer, in parts, or "closed" |
| `sheetseen` | Host | Group | Reminder of the current sheet |
| `sheetremind` | Host | Group | Asks those who have not answered |
| `sheetreply` | Member | Whisper to the host | The answers |
| `sheetnotes` | Member | Whisper to the host | The notes, in parts |
| `sheetok` | Host | Whisper | The answers arrived |
| `sheetneed` | Member | Whisper to the host | Send me the sheet again |
| `sheetrefresh` | Member | Whisper to the host | The same, without my own answers |
| `sheetrecover` | Member | Whisper to the host | Send me my notes again |
| `sheetown` | Host | Whisper | Your answers, after a reload |
| `sheetrestore` | Host | Whisper | Your notes, after a reload, in parts |

### Wishes, awards and the rest

| Message | From | Channel | Purpose |
| --- | --- | --- | --- |
| `askmine` | Member | Whisper to the host | Shows me my own wishes and reserves |
| `mine` | Host | Whisper | One page of them |
| `ledger` | Host | Group | The shared awards, in parts |
| `seen:ledger` | Host | Group | Reminder of the current list. Can carry one new row |
| `need:ledger` | Member | Group | Asks for missing parts |
| `owed` | Player who holds the item | Whisper to the winner | Items you still have to get |
| `owedok` | Winner | Whisper to the holder | The list arrived |
| `audit` | Leader or host | Group | Who has the addon? Also asks for cooldowns |
| `report` | Member | Whisper to the player who asked | Version, plan, a fingerprint of the rules, own cooldowns |
| `hello` | Member | Group | I just logged in, reloaded or typed `/oxr sync`. What did I miss? |

A client ignores a type it does not know.

## Transport

All addon messages go through one queue in `Sync.lua`. No other file calls the game's send function.

**Order.** Replies, votes and notes go first. Receipts and round updates follow, then reply sheets, own wishes, items still to get and reports. Plans come after that, shared awards last. So a vote does not wait for a big plan.

**Pace.** The queue leaves at least 0.16 seconds between two messages and stays below about 800 bytes per second. A message is 255 bytes at most.

**Parts.** Plans, rounds and awards are compressed and cut into parts of 195 bytes, 500 at most. A plan may have 780,000 bytes before compression. A very large plan can take minutes. If a plan is too big, export fewer bosses.

**When the game refuses a message**

| Reason | What happens |
| --- | --- |
| The game blocks addon messages for a while (lockdown) | The queue waits and looks again every second. Nothing is lost |
| Throttled by the game | The same message is tried again after a second, as often as needed |
| The receiver of a whisper is offline | Only whispers to that player wait. Everything else goes on |
| Any other failure | Five attempts, then the message is dropped and the player sees a notice |

**What a receiver checks.** The prefix, the size, the channel, that the sender is in the group now, and that the sender has the right role. The sender's character ID is compared too, so a different character with the same seat does not pass. A broken message changes nothing.

**Missing parts.** A receiver waits about two seconds after the last new part, then asks for up to 32 missing parts. One answer on the group channel can repair many players, and others who wait for the same parts hold back. After four requests without progress it stops. The sender repeats the number of the current revision 4 and 11 seconds after a transfer, so a transfer that got lost completely is noticed too.

**Until a new state is complete and valid, the old one stays on screen.** If all of this fails, use **Sync** or type `/oxr sync`.

**A change of group.** A queued message belongs to one channel and one set of players. If the channel changes or nobody of that group is left, the queue is cleared. A message that has already left the client cannot be taken back.

## Plans

- Only the current raid leader can send a plan. An import by any other player stays on their own screen.
- Importing never sends anything. **Send to raid** has its own confirmation.
- The counter counts the leader and everybody whose addon accepted this revision. It does not prove that a person read it. A player without the addon keeps the counter below the total.

**Plan details.** **Plan > Sync details** lists the group and who is **Waiting**. **Check missing** repeats the reminder. It is not available during a transfer or right after the last check.

**Small changes.** If everybody has the last revision, the group is the same and the plan has ten parts or more, the leader sends only what changed: up to 16 changes in one message as `delta`, or up to 64 changes in four parts as `edits`. The receiver needs exactly the previous revision. It applies the change to a copy, compares size and checksum, runs the full plan check and only then replaces the plan. The leader repeats the change once after a second. Whoever still misses it gets the parts of the full plan. In every other case the whole plan is sent.

**What changed.** Each client compares the new plan with its previous one by itself. The comparison is never sent or saved. A renamed boss shows up as removed and added. The list shows up to 512 changes, your own first.

**Pin.** The leader can pin a boss or phase. A pin only adds a **Go to pin** button. It never changes the page a raider is looking at. A new plan or a new leader removes it. It is not saved.

**Mark reviewed** is optional and says "I have read the whole plan". Only the leader sees the list. It gives no rights and has no effect on loot. The button changes to **Reviewed** after the leader's client has confirmed it. A new plan revision clears all reviews.

## Loot rounds

- Only the current loot host can start, change and close a round and award an item. An assistant can vote, but not award.
- `round` always holds the whole state. A lost update is repaired by the next one.
- Every reply, note and vote has a number that only goes up. A repeated or late message does not count twice and cannot bring back an old answer.
- A client that gets no confirmation sends its action again, four times in total. If many answers arrive at once, clients wait longer, so that 40 players do not all repeat at the same time.
- Right before a message is sent or repeated, the client checks again that the host, the candidate and the own right to vote are still the same.
- Worn gear and notes are what the other client reports. The addon cannot verify them.

**What stays with the host.** Wishlist ranks, reserves of single players, council picks and items not yet handed over. The group sees the plan, the rules, replies, hard-reserve warnings, calls and rolls.

**Public and private votes.** The mode is fixed for a round.

| | Public round | Private round (**Private votes** in Settings) |
| --- | --- | --- |
| Reply (MS, OS, BIS, Pass) | Everybody | Everybody, through the host's update |
| Gear, note, vote | Everybody | Only the host and the player who sent it |
| Way to the host | Group channel | Whisper, never the group channel, also not after a failure |

After a reload or with **Check mine** a player can ask the host for their own vote, gear and note. The host's client answers only the player it belongs to. Whispers are not encrypted by the addon, and the host can save or export the details of a winner. Do not write private things into a note.

**Lost right to vote.** If an assistant loses the role during a round, their vote is removed. An old vote that arrives later does not count, even after a new promotion. The player has to vote again.

**Award checks.** The host's rules for awards travel with the round: six switches, see **Settings > Awards**. Only the host's client enforces them. Other clients show them, or **Unknown** if the host's version does not send them. Seeing them never changes a player's own settings.

**Named voters.** A list of voters can only be changed by the loot host and only between rounds. It never gives rights that the game does not know: a player on the list still has to be leader, assistant or master looter.

**Tied rolls.** The host can call up to eight roll windows for one decision. After a tie only the tied players can roll again, checked by character ID. The first window uses `/roll 1 100`, the second `/roll 101 200`, and so on. The score on screen is always 1 to 100. The group gets the deadline, the number of the window, who may roll and the earlier scores. A roll in chat does not name an item, so an unrelated `/roll` in the same range can count. Look at the names before you award.

**Whisper replies.** Players without the addon can answer with a normal whisper if the host allows it. That is chat, not an addon message. See [SIMULATION.md](SIMULATION.md#answer-by-whisper).

## Reply sheets

The host can ask for answers to all queued items before the first vote. The sheet names the items and nothing else: no wishes, no reserves, no bag contents.

- Answers and notes go to the host as a whisper. The sheet has a revision, so an answer to an old sheet does not count.
- The player's client sends the answers up to three times. **Master looter has it** appears after the host's client has confirmed them.
- After a reload the host's client gives the player back their own answers.
- When a vote starts, the answer for that item is filled in. It is then visible like any other reply. The note follows the rule of the round, public or private.

## Own wishes

A player can ask the host for their own entries on the loot list, if the host has switched on **Allow requests**. The answer is a whisper with one page of the player's own rows. It is shown for 60 seconds and not saved. An unanswered request ends after 24 seconds. If the loot list and the plan belong to different raid groups, the host's client says so and sends no rows.

## Shared awards

Off by default. The host starts it in **History > Shared awards**.

- Only awards to players for main spec, off spec or best in slot are shared, and only if both the decision and the check of the delivery happened while sharing was on. A delivery the host confirmed by hand counts.
- Never shared: bank, disenchant, trades that are still open, votes, voters, notes, gear and wishes.
- The group gets the last 40 rows. A single new row can travel inside `seen:ledger`, so the list is not sent again each time.
- The host repeats the current revision every minute. A client that hears nothing for 150 seconds hides the list.
- Sharing stops when the group, the leader, the host or the loot mode changes, and when the host reloads. Moving players between raid groups does not stop it.
- Shared rows are for reading only. They never enter the reader's own history, counts or exports.
- The host cannot take back what others have already received.

## Items still to get

An item that was assigned later sits in the bags of the player who handled it. That client whispers the winner what is still to come. Nobody else gets these messages.

`owed:revision:count:checksum:rows` is always the full list for this winner. A row is `item.quality.key.end;` with six rows at most, the most urgent first. `count` is the real number. `end` is server time, 0 for no limit, 1 while the game does not show the timer.

- A correction, a handover, a deleted award or the end of the trade time sends a new list. The last one is empty.
- It is sent about half a second after a change. Without `owedok` it is repeated after 6 and 20 seconds. After that the holder waits for the next change or the next `hello` of the winner. Players who are offline get nothing until they are back.
- The winner accepts a list only as a whisper from the current master looter in the group. Someone who no longer is the master looter can still change items the winner already knows from them, or name items from a vote the winner saw them run.
- The checksum includes the winner's character ID, so a list for somebody else fails.
- A client keeps the lists of five holders at most. An item whose time is over is shown for ten more minutes. A list without news is dropped after a day.

## Who has the addon

**Settings > Addon check > Who has the addon** asks the group once. The leader and the loot host can do it.

- Every client answers with a whisper, one after the other. The check ends after eight seconds. Nothing runs in the background.
- A report holds the addon version, the plan revision, the progress of a transfer and a fingerprint of the voting rules. It is a hint for people. It never counts as a plan receipt or as permission to vote.
- No answer can mean: no addon, an old version, offline, or a lost message.
- **Share voting rules** sends the rules to the group between two rounds. Clients that had other rules report again. After twelve seconds without an answer they stay unconfirmed.
- **Ask the raid** on the pages Raid check and Cooldowns uses the same question. A report can then also hold the seconds left on the player's own raid cooldowns.

## When the leader or the host changes

| Change | Result |
| --- | --- |
| New raid leader | The shared plan is cleared for everybody. The new leader has to send one |
| New master looter, same leader | The plan stays. The round of the old host is closed. The new host can start again |
| New host takes over named voters or private votes | The new client asks the old host to confirm the rules. Without an answer votes become private, and the new host has to look at **Who votes** first |
| A player leaves | Their reply, vote and receipt are removed. After coming back only a new answer counts |
| An assistant loses the role | Their vote is removed, see above |

## After a reload

`/reload` keeps saved data. A normal login after a logout is treated as a new start. None of the records below survives it.

**The leader's plan.** The addon continues sharing by itself only if this is clearly the same group: at most 90 seconds, the same channel, exactly the same members, and at least one member who still has the plan and can prove it (`check`, `ready`). Then the leader's client sends the plan again. In every other case the leader has to choose **Send to raid** again. This protects against sending a plan to the wrong group by mistake.

**The voting rules of the host.** Named voters come back within 90 seconds if game version, host, leader, members and roles are the same. Otherwise voting is paused, everybody sees that, and the host has to open **Who votes**.

**An open vote on an item in the bags.** The host can continue it within 90 seconds with **Resume vote**, if the same item is still there, still tradeable, and the group and the rules are the same. A vote on an open loot window is never continued. In a private round only the replies come back, because private votes, notes and gear are never saved. Players then can send theirs again with **Review resend**. If bags or trade timers are still loading, the addon looks again for about ten seconds.

**A member.** The client sends `hello` and gets the round, the plan and the lists again. If nobody answers, it asks once more after four seconds.

A reload never repeats an award, a trade, a roll or a click.

## Lines in group chat

Some things are normal chat, because players without the addon should see them. They do not use the queue above and are not repeated.

- **Post winners in chat** writes one line for each checked delivery, with the name and the item number. It is off by default. It needs a new confirmation after a reload and after any change of group, leader, host, loot mode or channel. At most three lines in six seconds. Never for bank, disenchant or a delivery that was confirmed by hand.
- **Tell the raid** on the page Raid check writes one line per click.
- With whisper answers switched on, `!sr` and `!help` get an automatic whisper. A flood gets no answer.

## Versions and languages

Clients in different languages play together. Messages, saved data and exports always hold the English text or a short code. Each client translates only what it draws. Chat lines for people without the addon are English, unless the sender switches on **Chat in your language**.

Clients with the same prefix can be in one raid even if their versions differ. New fields are optional and unknown messages are ignored. An older client may miss a feature or show **Unknown**. It is still best if the whole raid uses the current version.

## Rules for a change

1. The prefix stays `OXMRaid4`. A version that cannot talk to older ones needs a new prefix, and splits every raid until all have updated.
2. Add a field at the end and make it optional. Never change the meaning of an old one.
3. Check the sender, the role and the channel on receipt, even if the button is hidden for others.
4. Never send a translated text.
5. Never put private details into a group message. If a whisper fails, do not fall back to the group.
6. Use the queue. Give a new message its place in the order.
7. Add the message to the tables above.

## Tests

The tests run one separate copy of the addon per player and pass the messages between them. They lose, repeat, reorder and forge messages. No game, account or network is used.

| Test | Covers |
| --- | --- |
| [sync.mjs](../tests/sync.mjs) | Plans, rounds, authority, reloads, lost parts |
| [sync-stress.mjs](../tests/sync-stress.mjs) | 40 players, changes of leader and host |
| [private.mjs](../tests/private.mjs) | Private rounds, receipts, spoofed and failed whispers |
| [owed.mjs](../tests/owed.mjs) | Items still to get |
| [late-reply.mjs](../tests/late-reply.mjs) | An answer that arrives while the host confirms |
| [locale-raid.mjs](../tests/locale-raid.mjs) | Four languages and an older version in one raid |

```sh
node scripts/check.mjs sync sync-stress private owed late-reply locale-raid
```

They cannot prove how the real servers behave. For that see [INGAME-CHECK.md](INGAME-CHECK.md), steps 15, 16, 23, 24 and 30.
