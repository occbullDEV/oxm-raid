# OXM Raid

A World of Warcraft addon for raid leaders, loot councils and raiders. It is the in-game side of [oxm.gg](https://oxm.gg), for **WoW Forever** and **TBC Anniversary**.

> **Alpha, 0.7.0.** The checks below run the real addon code in simulated raids of up to 40 players. The list of things only the real game can prove ([docs/INGAME-CHECK.md](docs/INGAME-CHECK.md)) is still open, so there is no download for players yet.

## What it does

- **Assignments:** boss plans with maps, your own spot and your jobs, sent from the leader to the raid.
- **Loot:** loot council, soft reserves, wishlists, rolls and +1, with trade timers and a history you can export.
- **Raid setup:** compares the roster with who is here, invites the others, sorts groups, swaps players between bosses.
- **Before the pull:** food, flasks, class buffs and big cooldowns.
- **Ten game languages.** Players with different languages can raid together.

Type `/oxr` in the game.

## Try it without the game

You need [Node 24](https://nodejs.org) and [pnpm](https://pnpm.io).

```bash
pnpm install
pnpm studio
```

`pnpm studio` writes `OXM-Raid-Lab.html` into this folder. Open it in a browser. This is the **studio**: it runs the real addon code for three players side by side, with practice raids and loot. Every player in it is invented. Start with **Practice loot council** on the left.

## Try it in the game

```bash
pnpm package
```

Close the game, then unpack `dist/OXMRaid-<version>.zip` into `Interface/AddOns`. It contains three addons (`pnpm link-addon "<path to AddOns>"` links the folders instead, so your changes are there after `/reload`):

| Folder | What it is |
|---|---|
| `OXMRaid` | The addon |
| `OXMRaid_Site` | Empty holder for raids from oxm.gg. The desktop app OXM Sync fills it. The app is not public yet |
| `OXMRaid_Data` | Notes item, vendor, quest and drop facts. [What it collects, what it never collects, how to turn it off](OXMRaid_Data/README.md) |

The addon itself never goes online: WoW addons cannot. Without the app you paste codes into **Import** and copy results out of **History**.

## Work on it

| Read | For |
|---|---|
| [CONTRIBUTING.md](CONTRIBUTING.md) | Set up, change, check, send a pull request |
| [docs/FIRST-CHANGES.md](docs/FIRST-CHANGES.md) | Small tasks to start with |
| [docs/TRANSLATING.md](docs/TRANSLATING.md) | Correct a text or add a language |
| [docs/GLOSSARY.md](docs/GLOSSARY.md) | Raid words and the names in the code |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Which file does what, how data moves |
| [docs/STYLE.md](docs/STYLE.md) | Look and wording |
| [docs/SYNC.md](docs/SYNC.md) | Messages between players |
| [docs/SIMULATION.md](docs/SIMULATION.md) | Practice runs in the studio, feature by feature |
| [docs/FORKING.md](docs/FORKING.md) | Make your own version |
| [AGENTS.md](AGENTS.md) | The short version for AI coding agents |

## Licence

The code is [GPL-3.0](LICENSE). Game art, the OXM name and logo, fonts and libraries have their own terms: [THIRD-PARTY.md](THIRD-PARTY.md). You may publish your own version under another name: [docs/FORKING.md](docs/FORKING.md) shows how.

World of Warcraft and Blizzard Entertainment are trademarks of Blizzard Entertainment, Inc. This project is not made or approved by Blizzard Entertainment.
