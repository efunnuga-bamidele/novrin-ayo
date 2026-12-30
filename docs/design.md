# Novrin Ayo: design

The West African seed game for one or two people at one Mac: play the computer, learn by playing, solve puzzles, look back at your games.
Native Swift, Mac first. No account, no internet, no advertising, no purchases.

## The rules, and how sure we are of them

Ayò is played in many places and in more than one way. The app says so, names each rule, and lets the players choose. It never calls one way the only right one.

### The same in every game here

- Two rows of six houses, four seeds in each: 48 seeds. A store for each player.
- The row nearest to a player is their own. The players are called **South** (below) and **North** (above). Each counts their own houses 1 to 6 from their left.
- A move takes all seeds of one of your own houses and sows them one by one, counter-clockwise: along your own row to the right, then along the other row.
- Who has **25 or more** seeds has won, and the game ends there. 24 each is a draw.
- When the player to move has **no move**, the game ends, and each player keeps the seeds in their own row.

### Two ways to sow and take

**Twos and threes** (sowing once). These are the well documented rules of *Oware Abapa*. Some descriptions of Ayò from Nigeria take in the same way.

1. The house that was emptied stays empty: with 12 seeds or more it is passed over.
2. When the last seed makes **two or three** in a house of the other row, those seeds are taken.
3. *Choice:* houses directly before it that also hold two or three, without a gap and only in the other row, are taken too (usual), or only the last house.

**Relay** (sowing on). One published way of playing *Ayò Ọlọ́pọ́n*.

1. When the last seed falls into a house that is not empty, in either row, all seeds of that house are picked up and sown on.
2. The house that was just emptied is passed over, in each round.
3. The sowing ends in an empty house. In the other row nothing happens. In your own row you take the seeds of the house **opposite**, when there are any.
4. *Choice:* your own last seed stays (usual here), or is taken too, when something is taken. The source does not say which.
5. A few sowings would never end (about one move in 5,000 in games by chance). **Rule of this app:** after 40 rounds the sowing stops where it is, and nothing is taken.

### Choices for both

| Choice | Usual | Others |
|---|---|---|
| The other row is **empty** before your move | You must play a move after which there are seeds in it. When no move does that, the game ends and each keeps their own row | You may play what you like |
| A move would **take everything** the other row holds | *Twos and threes:* it may be played but takes nothing. *Relay:* it takes everything | takes nothing; is not allowed (when only such moves are left, they are allowed and take nothing); takes everything |
| A game **without an end** | Each keeps the seeds in their own row | The seeds on the board are shared equally; an odd one counts for nobody |

A game is without an end when the same position, with the same player to move, comes for the third time, or when 100 moves in a row (50 each) took nothing. At a table the players agree on this; the app must decide,
and these numbers are its own.

The order: first the duty to give seeds chooses the moves, then the ban on taking everything. "Everything" is counted after sowing and before taking.

### Sure, and not sure

- **Sure:** board, seeds, direction, sowing once, twos and threes with the houses before, giving seeds, 25 to win. Taking nothing with a move that would take everything is common in tournaments, other ways exist.
- **From one short description, not from a player:** the whole relay way. Its text is unclear in places. Whether the last seed is taken, whether one sows on from the other row too, and what happens when everything is taken
  should be checked by somebody who grew up with the game.
- **The app's own:** the third repetition, 100 moves, 40 rounds, the order above.
- **Yoruba words used:** *ayò* (the game), *Ayò Ọlọ́pọ́n* (its longer name), *ọpọ́n ayò* (the board), *ọmọ ayò* (the seeds). No others, and no stories about the past.

## Core

`Position` holds twelve houses and two stores in sixteen bytes, and who moves. `Rules` holds the choices. A move is a house, 1 to 6. Playing copies the position, so going back is only an earlier copy.
`trace` gives the same move as single steps (pick up, sow, take, not taken), for the eye; the tests hold both together.

A position is **accepted** when it has exactly 48 seeds, stores included. The parts of a game are played through again when it is read, so what comes out of a file always follows the rules.
A game always ends: at most 47 seeds can be taken, and at most 100 moves lie between two takings.

### A game as text

```
Novrin Ayo 1
Rules: sow=once take=row empty=feed all=nothing endless=own
South: You
North: Level 3, Relaxed
Date: 2026-12-29
Moves: 3 5 2 6
Result: 27-19
```

`Start:` with twelve houses, two stores and `S` or `N` stands there when the game began elsewhere. `End:` says when it ended by giving up, time or agreement. Reading takes text up to 1 MB, up to 1,000 games in it, up to
5,000 moves each, names up to 80 characters. Unknown lines are skipped. A game with an impossible move is refused with the number of that move; the others are read. `Result:` is only for people: the app counts itself.

## The computer

Own work, one thread. Deeper step by step, alpha-beta, a table of known positions (16 MB), takings followed to the end, order by table move and by what a move takes.
The value of a position is the difference of the seeds taken, and a little for seeds in the own row, moves to choose from and houses in danger. A won game counts more than any seeds, a quick win more than a late one.
Repetition and games without end count as the rules say. It always ends: limits on nodes, time and depth, and a stop flag.

**Quiet Mac.** It thinks only when it is its turn, or when a hint or a review was asked for; never while the user thinks, and not when the window cannot be seen.

**Levels.** Eight, and they differ in **how far they look**: level 1 sees what its own move takes, level 2 also the answer, and so on; levels 7 and 8 look at a number of positions instead. No level plays moves by chance. The low ones
are unsure about small differences (less than a seed or two), which gives variety; what they are unsure about comes from the position and a number of the game, so tests can repeat it. They are measured against each other, not against people.

**Hints** give a move at full strength and a reason. A reason is said only when the rules show it: it wins by force in so many moves; it takes so many seeds; it saves seeds that could be taken now; it prepares a taking; it must give seeds; it is
the only move. Otherwise the app only says how far it looked.

## Review

Every position of a finished game is looked at with the same number of nodes. A curve shows the chance to win. The biggest drops are listed, the biggest one as **the turning point**, with the better move and its reason. It can be stopped and goes on later. It is saved with the game.

## Puzzles

Made by a program from positions of games it played itself, and checked in two ways: by the app's own rules and by a second, plain implementation in the tests.

- **Take the most:** exactly one move takes the most seeds, at least two more than any other.
- **Leave nothing:** the other side could take something now; exactly one move leaves them nothing to take.
- **Win in two, win in three:** reach 25 with that many own moves, whatever the other side does. Exactly one first move does it. After that every move that still wins in time is right.
  The program answers with what holds out longest.

There is a fixed list, and **one for each day**, worked out from the date alone: the same on every Mac, no internet. A wrong move is not played; a word says why it is not the one. A hint names the house.

## Lessons

Played on the board, one small step at a time: sowing, taking, taking several, giving seeds, defending, building a large house, the end of the game, relay sowing. Each step is checked by the rules, and every move that does what is asked is right. Another move is not played; a word says what it would do.

## Looking before moving

- The pointer over a house, or the arrow keys, show where its seeds would go, where the last one falls, and what is taken. This can be switched off.
- Seeds are sown one by one, with a count over the hand. Five speeds, or at once. A click, Space or Esc while they move finishes the sowing at once.
- With *Ask before each move*, the first click only looks, the second plays.

## A game cannot be lost

- Each game is a file of its own, saved after each move, on going back, on pausing and on leaving. A finished game is the same file with a result, so there is no step between in which a win could disappear.
- A new game never replaces a running one. Going back from a finished game begins another one; the finished one stays.
- Results by level are counted from the games. When a game is deleted, its result is first written into `progress.json`, under the game's own number, so it is never lost and never counted twice.
- Clocks and computer rest when the board cannot be seen, on other pages, and on pause.

`~/Library/Application Support/Novrin Ayo/`, JSON, readable by the user only: `games/<number>.json`, `progress.json` (puzzles, days, lessons, the game on the board, results of deleted games), `settings.json`.

- Saving writes beside the old file, brings it to the disk, and swaps. Progress and settings keep three older copies; each game keeps one, at most five minutes older when the game goes on.
- **Damaged:** renamed, never deleted or overwritten; the older copy is used when there is one, and the app says so.
- **Newer version:** not touched. Progress and settings of this version then lie beside it.
- **Cannot be saved:** said once; play goes on and every later save tries again. Quitting asks first.
- A second copy of the app on the same data brings the first to the front and ends.

## Look

The family's window; on it a woven mat, and on that a carved board, seen from above, with light from the upper left.

- **Wood:** *Iroko* (golden), *Mahogany* (red-brown), *Ebony* (nearly black). **Seeds:** *Grey* (like nicker nuts), *Red*, *Cream*. Light and dark, after the Mac or by choice. All drawn in code.
- Each seed is a layer with a finished picture; nothing is drawn while nothing changes. The mouse over a house never changes the seeds.
- Marks are never told by colour alone: a ring for the chosen house, "+1" where seeds go, a ring with a cross for the last seed, "+3" at the store for what is taken; "Hint", "Better" and "Played" are written beside theirs.
- **Reduce motion:** seeds do not fly; houses change one after the other with a short fade.
- **Sounds** worked out in code: a seed in wood, a handful, a taking, the end. Quiet, with volume and off switch.

## For everybody

- Mouse: click a house. Keys: 1 to 6 play a house of the player whose turn it is; arrows go along the houses, Return plays; Esc lets go. Menu commands with ⌘.
- VoiceOver: each house is a button: "Your third house, four seeds. Ends in the other side's first house and takes two." Moves are spoken.

## Files from others

Text comes in through Open, by dropping, or by pasting. The app declares no file types.

## Parts

`AyoCore` (rules, games, text, computer, levels, puzzles, lessons, files, sounds; no window), `NovrinAyo` (the app), `AyoLab` (matches and puzzle making, not in the app), `PlainAyo` (the rules again, plain and slow, for tests and puzzle making), tests.

## Measured

On an M1 Max, on 29 December 2026, with other programs running.

- **Search:** about 6 million positions a second with Twos and Threes (17 moves deep from the start in 3 seconds), 5 million with Relay (21 deep), on one core.
- **Levels:** points of the higher level, both sides played from the same openings. 200 games for each pair, 40 for 7 against 6, 20 for 8 against 7 (there with 4 million positions for each move instead of four seconds).

| | 2:1 | 3:2 | 4:3 | 5:4 | 6:5 | 7:6 | 8:7 |
|---|---|---|---|---|---|---|---|
| Twos and Threes | 96 % | 88 % | 86 % | 81 % | 88 % | 95 % | 85 % |
| Relay | 82 % | 74 % | 76 % | 64 % | 66 % | 66 % | 62 % |

  Relay sowings change so much that looking further helps less.
- **What a position is worth:** the numbers for Twos and Threes were tried in matches of 400 games. Counting moves to choose from helped most. Three other sets for Relay were no better.
- **At rest:** 0.1 % of one core with a game on the board, 0.25 % with a running clock, 0.01 % on the first page.
- **A move** on a window of 2200 × 1300 needs about 13 ms on the main thread; a new wood 0.24 s.

## Later

Other systems, more ways to play that a player of them describes, playing over home Wi-Fi.
