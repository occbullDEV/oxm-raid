# Licences

Copyright (C) 2026 OXM and contributors.

The code and texts of OXM Raid are under the GNU General Public License, version 3 only. The full text is in `LICENSE`. The files below are **not** under that licence. They have their own terms.

## Game art and pictures

World of Warcraft and its art belong to Blizzard Entertainment, Inc. These pictures show or are based on it:

| Files | What they are |
|---|---|
| `OXMRaid/Arenas/` | Pictures of raid rooms in the game |
| `OXMRaid/Media/boss-*`, `add-*` | Portraits of bosses and their helpers, rendered by OXM from the game's own models. For some old models the textures were enlarged with an AI upscaler |
| `lab/icons/` | Blizzard's original icons of spells, classes, specs and items, read from the game. Only for the studio and the checks. The addon draws them from the player's own game, so its zip has none of them |
| `OXMRaid/Media/mark-*` | The game's raid markers, redrawn |
| `lab/vault.webp` | Background of the studio |

They are here so the addon works. This project cannot give you a licence for them. Do not reuse them elsewhere.

Names of bosses, spells and items are also Blizzard's. This project is not made or approved by Blizzard Entertainment.

## OXM brand

The name OXM and the logo `OXMRaid/Media/Ox.tga` belong to OXM. If you publish a changed version, give it another name and logo. [docs/FORKING.md](docs/FORKING.md) shows where they are.

## Fonts

All are under the SIL Open Font License 1.1 and are unchanged copies. "Liberation" is a reserved name: a changed version of that font needs another name.

| Files in `OXMRaid/Fonts/` | Version | Licence text |
|---|---|---|
| `Inter_400Regular.ttf`, `Inter_600SemiBold.ttf` | 4.001 | `Inter-OFL.txt` |
| `JetBrainsMonoNL-Regular.ttf` | 2.304 | `JetBrainsMono-OFL.txt` |
| `LiberationSans-Bold.ttf` | 2.1.5 | `Liberation-OFL.txt` |
| `Manrope-Medium.ttf`, `Manrope-SemiBold.ttf` | 4.505 | `Manrope-OFL.txt` |

## Code and icons

| What | Licence | Licence text |
|---|---|---|
| `OXMRaid/Libs/LibDeflate.lua`: [LibDeflate](https://github.com/SafeteeWoW/LibDeflate) 1.0.2 by Haoqian He, **changed** | zlib | In the file |
| `OXMRaid/Libs/json.lua`: [json.lua](https://github.com/rxi/json.lua) 0.1.2 by rxi, **changed** | MIT | In the file |
| `map.tga`, `history.tga`, `play.tga` in `OXMRaid/Media/` and their paths in `lab/symbols.mjs`: from [Lucide](https://lucide.dev), **changed** | ISC | `OXMRaid/Media/Lucide-LICENSE.txt` |

The other line icons in `lab/symbols.mjs` were drawn for this addon.

## Only in the studio page

`pnpm studio` builds `OXM-Raid-Lab.html`. The page contains the addon, the fonts and pictures above, and these parts. All licence texts are inside the page.

| What | Licence | Licence text |
|---|---|---|
| [wasmoon-lua5.1](https://github.com/JX3BOX/wasmoon-lua5.1), **changed** by the build: lodash is replaced by two lines of our own | MIT | `LICENSE` in the npm package |
| Lua 5.1 | MIT | `lab/LUA-LICENSE.txt` |
| Emscripten and musl, inside the Lua WebAssembly file | MIT | `lab/EMSCRIPTEN-LICENSE.txt` |

The other npm packages in `package.json` are only tools. They are not in this repository, the addon or the page.
