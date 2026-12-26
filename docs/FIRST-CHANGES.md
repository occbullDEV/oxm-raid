# Good first changes

Small, real things we found in this code. Each one is a complete pull request. You need the game only for the first one.

Start here: [CONTRIBUTING.md](../CONTRIBUTING.md). Words you do not know: [GLOSSARY.md](GLOSSARY.md). Want to take one? Open an issue so that two people do not do the same. If it is already fixed, please remove it from this list.

## No code

### 1. Try one step in the real game
**File:** `docs/INGAME-CHECK.md`
**Do:** The checks here only imitate the game. Pick any step nobody has reported yet, do it on Forever or TBC Anniversary and write down what you saw. Many steps need only one character.
**Check:** Open an issue with the step number, the game and the result. "Works" helps as much as a bug.

## A few lines of code

### 2. "1 labels hidden"
**Files:** one of these, and the language files:

| Text | Where |
|---|---|
| `{1} labels hidden` | `Map.lua` |
| `{1} differences` | `UI.lua` |
| `{1} pulls saved. ...` and `{1} corpses saved. ...` | `Settings.lua` |
| `{1} items` | `Settings.lua`, item routes |
| `{1} votes needed` | `UI.lua` |

**Do:** With the number 1 the word is wrong. Write both forms, for example `{1} {1|label|labels} hidden`. Change the left side in all files in `Locales/` that have the line, and give each language its forms. How many: [TRANSLATING.md](TRANSLATING.md). Take one text for each pull request.
**Check:** `node tests/locale.mjs quick`, then `node scripts/check.mjs locale`

### 3. A twelfth language breaks a settings page
**File:** `OXMRaid/Settings.lua`, `show.display`, search for `local lines=`.
**Do:** The languages are shown in rows of four, and there are exactly three rows. With one more entry in `Locale.list` the page stops with an error. Make a new row when one is needed.
**Check:** Add a test entry such as `{"plPL","Polski"}` to `Locale.list` in `Locale.lua`. Run `node tests/locale.mjs screens 20506 marked`: it fails before your change and passes after it. Look at the page in the studio, then remove the test entry.

### 4. `/oxr help`
**File:** `OXMRaid/Main.lua`, `slash`
**Do:** There are many commands (`/oxr tonight`, `/oxr check`, `/oxr trades` and more), but no list in the game. An unknown word only opens the window. Print a short list for `/oxr help`. The texts go through `L` and into all language files. Keep plain `/oxr` as it is.
**Check:** Add a line to `tests/run.mjs` that calls `SlashCmdList.OXMRAID("help")`. Then `node scripts/check.mjs run locale`

## Always welcome

Read the texts in your own language in the studio and correct what no raider would say: [TRANSLATING.md](TRANSLATING.md).
