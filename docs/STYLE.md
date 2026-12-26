# OXM Raid look

Dark warm neutrals, one metal (bronze), real game art, plain words. These rules are binding for every change to what players see or read.

The addon and the studio use the same colours: [OXMRaid/Theme.lua](../OXMRaid/Theme.lua), mirrored in [lab/theme.css](../lab/theme.css). [tests/style.mjs](../tests/style.mjs) compares them. In the text below `c` is the list of colours in `Theme.lua` and `W` is [OXMRaid/Widgets.lua](../OXMRaid/Widgets.lua).

## Rules

1. **Bronze is rationed.** One filled button per window (`c.primary`: the next step, e.g. "Award to Mira"), one marker for the current place, one time bar. Everything else is neutral.
2. **No boxes in boxes.** A page has a ground, and at most one level of cards on it. Separate rows with space or a 1px line.
3. **Headings are quiet.** Small, `c.dim`, normal case. Never capitals, never amber.
4. **Real art first.** Items use their game icon (`W.setArt`, bevel cropped) with a quality-coloured edge. Players use the class icon and class colour. Spells, classes and specs use the game's icon too, by file ID, never a picture of it in the addon. No emojis, no drawn emblems.
5. **Plain words.** What a raider says out loud: "Bank / disenchant", "Council pick", "Roll again". Not: handoff, runoff, preassigned, claim, ballot, scope, stage.
6. **Nothing is hidden.** Unavailable actions stay visible and say why in the tooltip.
7. **Nothing jumps.** Live updates never move a row, a button or the focus.
8. Spacing 4 / 8 / 12 / 16 / 24. Row height 31 to 36.

## Texts

The English text in the code is the key. `OXMRaid/Locales/<language>.lua` holds the translations, a text without one stays English.

| Write | For |
| --- | --- |
| `L["Award later"]` | A fixed text on screen. |
| `L("{1} {1\|item\|items} for {2}",n,name)` | A text with values. The number picks the form, Russian has three, Korean and Chinese none. A translation may use the values in any order. |
| `N"Waiting"` | A text the code also compares, saves or sends. It stays English, and `L[...]` goes around it where it is drawn. |
| `L.chat("...")` | A line for whispers and group chat. English unless the player chose otherwise in Settings. |
| `L.date("%a %d %b",at)` | A day or time. |

- Whole sentences, never pieces joined with `..`.
- Look a text up when it is drawn, not while the file loads. The language is only known after the login.
- What is saved, sent or exported is always the English text or a code (MS, OS, BIS, Bank, DE).
- Names of items, bosses, spells and zones come from the game. Never translate them.
- Words the game has itself (Need, Greed, item quality) come from the game, see `own` in [Locale.lua](../OXMRaid/Locale.lua).
- After a change add the text to all files in `Locales/` and run `node scripts/check.mjs locale`. It names every missing, unused or too long text. Spanish for Latin America only lists what differs from Spain.
- A label that is too long gets a smaller font, down to 78 %. If that is not enough, find a shorter word.

## Building blocks

| Call | Use |
| --- | --- |
| `W.card(parent,x,y,w,h,color,shadow)` | Rounded panel with hairline, fill and soft light. `shadow=true` for floating windows. |
| `W.skin(parent,x,y,w,h,name,color,alpha,level)` | Tinted shape: `fill` r4, `card` r8, `pill`, `shadow`, `fade-down`, `fade-right`. |
| `W.button` / `W.bind(b,text,fn,color,tip)` | `c.raised` normal, `c.active` selected, `c.forest` your answer, `c.primary` the one filled action (text turns dark by itself). |
| `W.fadeIn(frame)` | 0.12 s fade for a window or toast. |
| `W.setArt(texture,fileId)` | An icon of the game without the bevel. |
| `W.setPicture(texture,name)` | A file in `Media` by name, or an icon of the game by file ID. |

Clients without texture slicing draw the same rectangles with square corners, so a layout must work without rounding.

New textures: add the shape to `surfaces()` in [lab/media.mjs](../lab/media.mjs) and run `node lab/media.mjs --surfaces`.

## Check your change

```sh
pnpm studio
node scripts/check.mjs style locale fonts layout
```

Then look at it in the studio, on both games and in a long language such as German or Russian.
