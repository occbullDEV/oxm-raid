# Translating

You do not need to know Lua. If you only want to report one bad sentence, open a "Translation problem" issue.

The files are in `OXMRaid/Locales/`, one for each language. Each line has the English text on the left and your language on the right:

```lua
    ["Guild bank"]="Gildenbank",
```

## Correct a sentence

1. Search for the sentence in the file of your language.
2. Change **only the right side**. The left side is how the addon finds the text.
3. Keep the quotes and the comma at the end.
4. Save as UTF-8.

You can do this on the GitHub website with the pencil button and send it from there. The checks then run on the pull request. A new contributor may have to wait until a maintainer starts them.

**Spanish:** `esES.lua` has every text. `esMX.lua` only has the ones that are different in Latin America. If you correct `esES`, look if `esMX` has the same line.

## What good looks like

- Write what raiders in your language say in voice chat. Common English words such as "Loot" may stay if people really use them.
- Short is better. A label that is too long gets a smaller font, down to 78 %. If it still does not fit, the check fails.
- Do not translate names of items, bosses, spells and zones. The game provides them.
- MS, OS, BIS, DE, `/oxr`, oxm.gg and OXM Sync stay as they are.

## Special signs

| You see | It means | Do |
|---|---|---|
| `{1}`, `{2}` | A name or number is put in here | Keep each one. You may change the order. |
| `{1\|item\|items}` | The word that fits the number `{1}` | Write the forms of your language, see below. |
| `\n` | A new line | Keep the same number. |
| `\"` | A quote inside the text | Keep the `\`, or use the quotes of your language. |
| `\|cffaabbcc`, `\|r` | A colour starts, ends | Keep them. |

Number of forms:

| Language | Forms | Example for "3 wishes" |
|---|---|---|
| German, French, Spanish, Portuguese, Italian | 2: one, more | `{1} {1\|Wunsch\|Wünsche}` |
| Russian | 3: 1, 2 to 4, 5 and more | `{1} {1\|желание\|желания\|желаний}` |
| Korean, Chinese | none, just `{1}` | `위시 {1}개` |

## In the code

| Code | Use |
|---|---|
| `L["Guild bank"]` | A fixed text on screen. |
| `L("{1} has {2}.",name,item)` | A text with values. |
| `L.chat("...")` | A line for whispers and group chat. It stays English unless the player turned on **Chat in your language**. |
| `N"Waiting"` | A text the code also saves, sends or compares. It stays English there and is translated when it is shown. |

If you change an English text in the code, change the left side in all language files too. More rules: [STYLE.md](STYLE.md).

## Check your work

You need Node and pnpm, see [CONTRIBUTING.md](../CONTRIBUTING.md).

```bash
node tests/locale.mjs quick              # a few seconds, only the texts
node scripts/check.mjs locale fonts      # everything, a few minutes
```

The quick one is enough while you write. The full one also opens the screens of the addon in every language and measures the texts. `fonts` only checks that the font files are sound. Missing letters are found by `locale`.

What the messages mean:

| Message | What to do |
|---|---|
| `other placeholders` | A `{1}` or `{2}` is missing or too many. |
| `2 forms of {1\|...}` | Your language needs 2 forms here. |
| `has no translation for 1 texts` | The line is missing. The file and line of the English text are shown. |
| `translates texts the addon does not have any more` | The left side was changed, or the text is gone from the code. |
| `odd space` | A space at the start or end, or an unusual space sign. |
| `uses characters Body does not have` | The font has no such letter or sign. Use another one. |
| `lost /oxr` | A command, a colour or a name such as oxm.gg is missing. |
| `'}' expected ... deDE.lua:4` | A comma or quote is missing in line 3 or 4. |
| `texts do not fit` | Find a shorter word. |

The part below the message, with `at file:///...`, is only noise.

To see it: run `pnpm studio`, open `OXM-Raid-Lab.html` and choose your language at the top.

## Add a language

We tried this with Polish. It needs seven steps, and somebody who writes Lua can do the last five for you. An issue is a good place to ask.

1. **Copy** `Locales/deDE.lua` to a new file such as `plPL.lua` and change `"deDE"` in line 2.
2. **Translate** every line on the right. An English text on the right is accepted, so you can work in parts.
3. **`OXMRaid.toc`**: add `Locales\plPL.lua` below the other languages.
4. **`Locale.lua`**: add `{"plPL","Polski"}` to `Locale.list`. If your language does not use "one, more", add its rule to `plurals`. Polish needs three forms, but not the rule of Russian: 21 is a different form.
5. **`tests/locale.mjs`**: add the language and its number of forms to `forms`, here `plPL:3`. **Without this line the check says PASS and never looks at your file.**
6. **`Settings.lua`**, `show.display`: the table `lines` has room for three rows of four languages, and they are full. Add one more `{}`. Without it the page "Notices & display" stops with `bad argument #1 to 'insert'`. The full `locale` check finds this, the quick one does not.
7. **`lab/index.html`**: add an `<option>` to the language list of the studio.

If the game itself has the language, also add a `## Notes-xxXX` line to the three `.toc` files. If not, like Polish, players choose it in Settings.

The fonts we ship have Latin letters with the usual accents, and Cyrillic. Polish letters worked. For other alphabets the game must have a font, see `files` at the end of `Locale.lua`.
