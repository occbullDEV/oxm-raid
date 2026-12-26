# For AI coding agents

OXM Raid is a World of Warcraft addon (Lua 5.1) for two games: **WoW Forever** (interface 16001) and **TBC Anniversary** (20505, 20506). You cannot start the game, but you can run the real addon code in simulated raids.

## Commands

```bash
pnpm install
pnpm test:quick                          # after each change, about a minute
pnpm test                                # before you finish, a few minutes
node scripts/check.mjs owed site         # only tests/owed.mjs and tests/site.mjs
node tests/locale.mjs quick              # only the texts, a few seconds
pnpm test:browser                        # the studio in headless Chrome, after a change to the window
pnpm studio                              # builds OXM-Raid-Lab.html
pnpm package                             # the zip for the game
```

`pnpm test:quick` leaves out `sync`, `delivery`, `raid-matrix` and the slow part of `locale` (do the texts fit). After a change to texts, messages, loot or trades, name them yourself.

## Where to look

Read `docs/ARCHITECTURE.md` first. It lists every file by job, follows a loot round and a plan through the code, and has recipes for a page, a setting and a message. `UI.lua` has 6,300 lines, so do not read it from the top.

- a change to what players see or read: `docs/STYLE.md`, binding
- a change to messages between players: `docs/SYNC.md`
- how a feature is meant to behave: its section in `docs/SIMULATION.md`
- a word you do not know: `docs/GLOSSARY.md`

| You change | Checks that matter most |
|---|---|
| Any text | `locale`, `style` (does it fit) |
| Rounds, votes, awards, group loot | `raid-matrix`, `run`, `late-reply`, `private`, `lootcard` |
| Held items, trades, what is still owed | `delivery`, `owed` |
| Messages, reload, leader change | `sync`, `sync-stress` (40 players), `private`, `bench` (how much is sent) |
| What is sent or saved as text | `locale-raid` (players with different languages) |
| Codes from oxm.gg, pasted rosters and names | `raid-matrix`, `run`, `reserves`, `voters`, `plan-file` (only the studio), `site` (`OXMRaid_Site`) |
| Plans and maps | `raid-matrix`, `run`, `canvas`, `layout`, `swaps` |
| Spell, class and spec icons, portraits | `icons`, `portraits` |
| Raid setup, buffs, cooldowns | `invites`, `swaps`, `raidcheck`, `cooldowns` |
| Recorder and Tonight page | `recorder`, `tonight` |
| Anything that reads names, IDs or chat | `secret` |
| `OXMRaid_Data` | `facts` |
| Saved data, file list, key bindings, pictures | `ingame` |

`raid-matrix` is slow but catches the most: it runs `interaction`, which clicks through the studio with several players, once for each interface version. `fonts`, `glyphs`, `lua` and `tour` are mostly helpers for other checks. A green result there says little.

## Rules that are easy to break

1. **New file:** add it to `OXMRaid/OXMRaid.toc`, after everything it uses while loading.
2. **Lua 5.1 only.** No `goto`, no `//`, no bit operators. At most 200 locals in a function and 60 upvalues. The top level of `UI.lua` has room for fewer than 20 more locals, so put new code into its own file.
3. **Never touch a possibly secret value.** Names, character IDs and chat can be hidden on Forever in a fight. Use `A.safe` for names and IDs, and `A.safe.secret(v)` before any comparison. Most checks hide nothing, so a plain `UnitName` can pass them all.
4. **Unknown is not "no".** If the game hides something or a player is out of range, say Unknown.
5. **Names stay whole.** Forever has last names, TBC has realms. `A.same` to compare, `A.key` as a table key, `A.shown` to display.
6. **Every text on screen goes through `L`.** Whole sentences, no joining with `..`. Add it to the files in `Locales/`; for a language you cannot write well, use the English sentence and say so ([docs/TRANSLATING.md](docs/TRANSLATING.md)). `esMX.lua` only holds what differs from `esES.lua`. Saved, sent and exported values stay English or a code. Never call `L` while a file loads.
7. **Old and new versions raid together.** Never change the meaning or the range of a message field that exists. Add a new one that older versions ignore. No check runs an older version, unless the clone has the old commit that `tests/locale-raid.mjs` names.
8. **Nothing decides about loot by itself.** An award or a trade needs a click by the player who is allowed to do it. Anything the whole raid reads in chat needs a click or a setting that player switched on.
9. **Do nothing to the group in a fight.** Invites, group moves, trades and pop-ups wait or stop. See `combat` in `Invites.lua` and `PLAYER_REGEN_ENABLED` in `Main.lua`.
10. **Colours and sizes come from `Theme.lua`.** `lab/theme.css` repeats some of the colours, and `style` compares them.
11. **The version** is in the three `.toc` files, in `A.version` in `UI.lua` and in `package.json`. The check `load` compares them, without an ending such as `-alpha`.

## Honest limits

- `tests/wow.lua` imitates the game. A green run does not prove a claim about the real client. Say which steps of `docs/INGAME-CHECK.md` a person has to do.
- Do not guess how an API behaves on Forever. Look it up at https://warcraft.wiki.gg, or write down that it is unproven.
- Never weaken a check to make it pass. If behaviour changes on purpose, change the check in the same commit and explain it.
- Use only invented players in tests and samples: Mira Stone, Mira Vale, Kato Dawn. No real characters, guilds or saved files.
