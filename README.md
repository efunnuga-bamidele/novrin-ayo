# Novrin Ayo

The West African seed game for the Mac: against the computer, or two of you at one Mac.

- **Two ways to play:** *Twos and Threes*, the well-known rules of Oware, and *Relay*, one published way of playing Ayò Ọlọ́pọ́n. The app explains both, and every rule on which players differ can be chosen.
- **See every seed:** seeds are sown one by one, as slowly or quickly as you like, with a count. Before you play, you can see where a move ends and what it takes.
- **Eight levels** that differ in how far they look, from one that sees only its own move to one that is very hard to beat.
- **Hints that say why**, take back, and a look back at each game: a curve, the move where it turned, and the better one.
- **180 puzzles and one more every day:** take the most, leave nothing, win in two, win in three. Each has exactly one right first move; the 180 were checked by two separate programs.
- **Eight short lessons** that you play: sowing, taking, giving seeds, defending, building a large house, the end of the game, relay.
- **Three woods, three kinds of seeds**, light and dark, and quiet sounds, all made for this app.
- **For everybody:** mouse, trackpad or keys. VoiceOver reads every house, its seeds, and where its move ends.

No advertising, no purchases, no account.

## About the rules

The game is played in many places and in more than one way. This app does not call any of them the only right one. The relay way follows one short description and not a player’s own teaching: if you grew up with the game
and know it differently, please tell us. What is sure and what is a choice stands in [docs/design.md](docs/design.md).

## Your game is safe

- It is saved after every move and is there again when you come back. A new game never replaces a running one; both are under Games.
- Taking back a move of a finished game starts a new one. The finished game stays.
- A damaged file, or one from a newer version, is never overwritten. The app says so and goes on.
- Deleted games go to the Trash, and their results still count.

## Keys

| Key | Does |
|---|---|
| 1 to 6 | plays that house of the side whose turn it is, counted from that player’s left |
| Arrow keys, Return or Space | go along the houses, play |
| Click, Return, Space or Esc while seeds move | finishes the move at once |
| Esc | let go |
| ⌘N | new game |
| ⌘Z and ⇧⌘Z | take back, bring back |
| ⌘I | hint |
| ⌘. | the computer moves now |
| ⌘P | pause |
| ⌘R | turn the board while looking back |
| ⌘← and ⌘→ | look one move back, one on |
| ⌘C and ⌘V | copy the game as text; paste games |
| ⌘O | open a text file with games |
| ⌘1 to ⌘5, and ⌘, | Play, Puzzles, Games, Lessons, Rules, Settings |
| ⌃⌘F | full screen |

To reach all buttons with Tab, switch on Keyboard navigation in System Settings, Keyboard.

## Limits

- The levels are measured against each other only, not against people.
- The reason for a hint is only given when the rules really show it.
- It has been tried on one Mac with Apple silicon. It has not been tried on Intel or on other Macs yet, and the download is for Apple silicon only.

## Privacy

It never uses the internet. Games, progress and settings stay in `~/Library/Application Support/Novrin Ayo`.

## Install

Needs macOS 14 or later and Apple silicon. The app is not signed with a paid Apple account, so macOS blocks it the first time. Try to open it once, then choose **Open Anyway** in System Settings, Privacy & Security.

## Build

- `macos/Sources/AyoCore`: rules, games, computer, levels, review, puzzles, lessons, files and sounds, without the window.
- `macos/Sources/PlainAyo`: the rules a second time, simple and slow, written apart. Tests compare both.
- `macos/Sources/AyoLab`: a tool that lets levels play each other and looks for puzzles. It is not part of the app.
- `macos/Sources/NovrinAyo`: the app. It uses `novrin-kit`, which must be in the folder next to this one.

```bash
cd macos && swift test
```

```bash
macos/package.sh
```

The app and the disk image are then in `macos/dist`.

For trying things out, in a debug build only:

| Setting | Does |
|---|---|
| `NOVRIN_DATA=<folder>` | keeps games, progress and settings there; no sound |
| `NOVRIN_DEMO=1` | keeps everything in a temporary folder of its own; no sound |
| `NOVRIN_SNAPSHOT=<folder>` | draws the window into files there and quits; `NOVRIN_SCENE` is a list such as `game:ebony:red:light,review` (all names are in `Demo.swift`), `NOVRIN_SIZE` is `1200x740` |
| `NOVRIN_SELFTEST=<empty folder>` | plays through the app’s own buttons, keys, menu and houses, without sound, and ends with code 0 when all was right; `NOVRIN_PART` is 1 or 2 for one half of it |
| `NOVRIN_MEASURE=<seconds>` | with `NOVRIN_DEMO=1`: how much processor time the app needs while you think; `NOVRIN_SCENE` is `start`, `board` or `clock` |
