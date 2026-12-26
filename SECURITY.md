# Security

The addon never goes online. But it reads codes that people paste and messages that other players send. That is where trouble can come from.

## Please report

- A code, a message or a website file that crashes the addon, freezes the game or fills the saved data
- A player who can do something only the raid leader or the master looter may do: send a plan, open a round, vote twice, award an item
- A message that looks as if it came from someone else
- Private votes, notes or replies that other players can see
- Names, chat or other private things in the item data (`OXMRaid_Data`) that should never be there

A normal Lua error is a [bug report](https://github.com/occbullDEV/oxm-raid/issues/new/choose).

## How

Use GitHub's private report: **Security → Advisories → Report a vulnerability**, or [this link](https://github.com/occbullDEV/oxm-raid/security/advisories/new). Only you and the maintainers can read it. Any language is fine.

Write the game (Forever or TBC), the addon version, and the steps or the code. Take out character and guild names. If you can, show it in the studio or in a small test. Do not try it on a raid that has not agreed.

Please do not post the details in public before there is a fix. If the private form is not available, open an issue that says only that you found a security problem.

## Which versions

Only the newest version gets fixes. This is an alpha and a free-time project, so there is no promised answer time.

## Known limits

- In a private vote the replies and votes go to the master looter by whisper. The addon adds no encryption, and the master looter can see and save them.
- Gear and notes are what the player's own addon says. They are not proof.

How messages are checked: [docs/SYNC.md](docs/SYNC.md).
