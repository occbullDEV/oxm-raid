# Working on OXM Raid

Bug reports, translations and code are welcome, also from people who never wrote an addon. Write in the language you know best. New here? [docs/FIRST-CHANGES.md](docs/FIRST-CHANGES.md) has small tasks. Everyone follows the [code of conduct](CODE_OF_CONDUCT.md).

## Set up

You need Git, [Node 24](https://nodejs.org) and [pnpm](https://pnpm.io). Windows, macOS and Linux all work. You do not need the game or an oxm.gg account.

Fork the repository on GitHub, then clone your fork:

```bash
git clone https://github.com/<your name>/oxm-raid.git
cd oxm-raid
pnpm install
pnpm test:quick
pnpm studio
```

## Change something

1. Find the file in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
2. Change it, run `pnpm studio` and look at it in `OXM-Raid-Lab.html`. Look at more than one player: leader, raider and master looter see different things.
3. Add or change a check in `tests/` for what you fixed. Each file there is a small program that loads the addon, clicks and compares. The table in [AGENTS.md](AGENTS.md#where-to-look) says which one covers what. `tests/ingame.mjs` is a short one to copy from.
4. Run `pnpm test:quick` while you work and `pnpm test` at the end. If you changed the window, also `pnpm test:browser`. Each takes from one to a few minutes.
5. Open a pull request. Write what a raider notices, and what you tried in the real game, if anything.

## Report a bug

Open an [issue](https://github.com/occbullDEV/oxm-raid/issues/new/choose). A security problem goes [here](SECURITY.md) instead. Write the game (Forever or TBC), the addon version from **Settings**, your language, what you did and what happened. Turn on `/console scriptErrors 1` and copy the error. **Take out names of characters and guilds before you post a saved file or a code.**

## Translate

The texts are in `OXMRaid/Locales/`, one file for each language. The English sentence is the key. `node tests/locale.mjs quick` finds missing texts and broken placeholders in a few seconds. [docs/TRANSLATING.md](docs/TRANSLATING.md) has the details.

**Your change needs a new text?** Translate it into the languages you speak and put the English sentence into the other files. Say so in the pull request, and somebody who speaks them can do the rest.

## What fits, what does not

Left out on purpose: GDKP, boss timers, damage meters, a copy of WeakAuras, anything that automates play. Please ask in an issue before you build something big.

By sending a change you agree that it is published under [GPL-3.0](LICENSE).
