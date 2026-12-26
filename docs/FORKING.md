# Make your own addon from this

You may copy this addon, change it and publish it. Please do. Two things to respect:

- **The licence.** The code is GPL-3.0. If you give your version to others, they get the same rights: publish your source code under GPL-3.0, keep the `LICENSE` file and the notes about authors, and say that you changed it.
- **The name and logo.** OXM and the ox belong to OXM. Your version needs its own name and logo. Game art, fonts and libraries have their own terms: [THIRD-PARTY.md](../THIRD-PARTY.md).

A change that helps everybody is also welcome here, see [CONTRIBUTING.md](../CONTRIBUTING.md).

## The message prefix comes first

Addons talk to each other with messages that carry a prefix, here `OXMRaid4` (`A.prefix` in `OXMRaid/Sync.lua`). Every player in the raid with this prefix reads your messages.

**If you change what a message looks like or means, change the prefix.** Otherwise your version sends messages that the original misreads, and disturbs raids of people who never installed your addon. With another prefix both ignore each other.

If you change only looks or texts, you can keep the prefix and play together with the original. Then test it: one old and one new version in the same simulated raid.

A prefix has at most 16 letters. Keep it about as short as now, because it uses up space in every message.

## What to rename

We renamed a copy to "Kato Raid" with `/kato`. This is what it took. "All files" means Lua, XML, TOC, JavaScript, HTML, CSS, Python and Markdown, but not `LICENSE`, `THIRD-PARTY.md`, the font licences and `Libs/`.

1. **Replace `OXMRaid` and `OXMRAID` in all files**, upper and lower case as written. About 700 places. This one step covers:

   | What | Where |
   |---|---|
   | Paths to pictures and fonts | `Theme.lua`, `Map.lua`, `IconTexture` in the three `.toc` files |
   | Saved data: `OXMRaidDB`, `OXMRaidSync`, `OXMRaidFacts` | the `.toc` files and the code that uses them |
   | Message prefix `OXMRaid4` | `Sync.lua` and the tests |
   | Slash command name `SLASH_OXMRAID1`, `SlashCmdList.OXMRAID` | `Main.lua`, tests |
   | Key bindings | `Bindings.xml`, `Minimap.lua` |
   | Addon menu functions `OXMRaid_OnMenuClick` and two more | `OXMRaid.toc`, `Minimap.lua` |
   | Names of windows, such as `OXMRaidWindow` | `UI.lua`, `LootCard.lua`, `Toast.lua` and others |
   | Folder names in scripts | `scripts/`, `lab/`, `companion/`, `tests/` |

2. **Rename the folders and their `.toc` files**: `OXMRaid`, `OXMRaid_Site`, `OXMRaid_Data`. Folder and `.toc` must have the same name, or the game does not load the addon.
3. **Replace the command `/oxr`** in all files. It is also inside the texts, on both sides of the language files.
4. **Replace the visible name `OXM Raid`** in all files, and the coloured one: `|cffe8be8fOXM|r Raid` in the `.toc` files, `|cffffad44OXM|r` in `Owed.lua` and `Trades.lua`.
5. **Fix `tests/locale.mjs` by hand.** It has the command and the name inside search patterns, which a simple replace misses: `(oxr|roll)`, `(?:oxr|roll|reload)`, `\/oxr (?!` and `OXM\|r`.
6. **Change the whisper word.** Players without the addon answer with a whisper such as `OXM 4000 MS`. `Whispers.lua` looks for it with `[Oo][Xx][Mm]`. Change the pattern and the texts that explain it together. No check notices if you change only one.
7. **Look for the rest**: search for `OXM`. What is left is
   - `OXM.GG` at the top of the navigation, in `Rail.lua`
   - `OXM  ` in front of chat lines in `UI.lua`, `OXM - ` and `OXM: ` in `Whispers.lua`, `OXM: ` in `RaidCheck.lua`
   - texts such as "For players without OXM"
   - the title and file names of the studio and companion pages (`lab/`, `companion/`, `.gitignore`)
8. **Logo**: replace `OXMRaid/Media/Ox.tga`. It is also used in `Minimap.lua`.
9. **Links and text**: `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `.github/`, `package.json`, and `## Notes` in the `.toc` files.
10. **Version**: start your own in the `.toc` and in `A.version` in `UI.lua`. Both must match.

## What to leave alone

If your addon should still read exports from oxm.gg, keep these. They are formats, not names:

- `OXM:`, `OXME:` and `oxs2:` at the start of codes
- `OXR-RULES:` for voting profiles
- award IDs that start with `oxr-`, and the columns `oxmEpoch` and `oxmOffspec` in exports
- the words "from oxm.gg" where they explain where a code comes from

## The two extra addons

The desktop app OXM Sync works with the original folder names. It does not fill your `_Site` folder and does not read your `_Data` facts. Unless you write your own app, leave both out: remove the folders and their names in `scripts/addons.mjs`. The main addon also runs without them. The checks `site` and `facts` test them, so change or remove those checks too.

## Check it

```bash
pnpm test:quick
node scripts/check.mjs locale
pnpm package
```

In our copy the quick checks passed after every step. **That is not enough:** they said nothing about step 5, only `locale` did, and nothing found step 6.

We did not test the renamed copy in the real game. Do that before you publish: log in, type your command, look for the logo, use the key bindings, type `/reload` and see if your settings are still there. New names for saved data also mean that your addon starts empty. It does not take over history from the original.
