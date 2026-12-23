# Writing decks for inky

This is the complete guide to inky's deck format. It is written so it can be pasted, whole, into a conversation
with Claude (or read by a person) and produce a deck that compiles and reads well on the first try.

> **To make a deck with Claude:** paste this whole file, then ask for a deck, for example
> *"Write a deck of 8 groups about the Voynich manuscript, the Taos Hum and other unexplained documents, in the
> cabinet style, with one comic per group."* Save the answer as `decks/<id>/<id>.deck.md` in the inky repository
> and push. The next build compiles it and the phone app's **Sync decks** sends it to the device.

---

## 1. What a deck is

inky is a 4.3" black-and-white e-paper reader (480 × 800 pixels, portrait). It is used at night, in place of a
phone. It refreshes about once a second, so nothing scrolls: content is a sequence of **cards**, one screen each.

- A **deck** is a themed collection, like a magazine issue (a week of *Mysteries & signals*).
- A deck has **groups** (`##`). A group is one story or topic told over **3–10 cards**: a title card, a few
  cards of text or pictures, perhaps a comic page, a question, a quote to end on.
- A **card** (`###`) is one screen. Long text on a card flows onto further pages automatically.

The reader moves with the side buttons (Next/Previous), by swiping, or by tapping the screen edges. Long-press
opens the deck's contents. Home goes back to the title page, which lists the decks with an unread count.

## 2. The voice: esoteric, intriguing, mysterious — never slop

These decks replace doomscrolling, late at night. They should feel like a cabinet of curiosities, an old field
guide to the unexplained, a radio picking up something strange. The test for every card: *would someone want
to turn to the next one?*

**Do**
- Lead with the strangest true thing. Open on an image, a date, a place, a sound: "On 9 January 1982 the
  mooring lines of the *Mary Celeste*…" beats "Ships have long been a source of mystery."
- Be specific: names, dates, places, numbers, quotations from primary sources. Specifics are what make the
  uncanny land.
- Keep the facts straight and say what is known and what is not. Mystery comes from real open questions, not
  from inventing them. When accounts disagree, say so.
- Let each group build: hook → what happened → the strange detail → competing explanations → what remains open.
- End groups on a resonant line, a question, or a quotation, not a summary.
- Use quotations from **public-domain** sources (before 1930, or government works) freely, credited. For modern
  writers, paraphrase and credit; quote at most a short line.
- Credit sources on the group (`source:`) and on pictures.

**Don't**
- No filler openings ("Throughout history…", "Have you ever wondered…", "In today's world…").
- No lists of adjectives, no "delve", "tapestry", "testament to", "rich history", "it's worth noting".
- No moralising wrap-ups, no "ultimately, it's up to you to decide".
- No made-up facts, quotes, people or sources. Fiction is fine when the deck says it is fiction (a ritual, a
  story, an invented product), never passed off as history.
- No more than ~120 words on a text card's first page. Short paragraphs. The screen is small.

## 3. File layout

```
decks/<id>/<id>.deck.md      the deck (this format)
decks/<id>/img/...           optional local pictures (PNG/JPG; converted for e-paper at build time)
decks/<id>/play/*.lua        optional card scripts (games, animations) used by script cards
```

`<id>` is short, lowercase, letters/digits/hyphens: `signals`, `oracle`, `underground-w51`.

Build locally (needs Python 3 and Pillow) or let GitHub Actions do it:

```bash
python3 tools/deckc.py decks/signals/signals.deck.md --out firmware/lua/decks
```

`--check` parses and reports problems without converting images.

## 4. Syntax

A deck file is plain text in three levels of heading. Under each heading come **fields** (`key: value`, one
per line), then a blank line, then the **body** text.

```markdown
# Mysteries & Signals
id: signals
subtitle: transmissions, lights and unexplained events
style: terminal
mark: ⌁
order: 10
week: 2026-W51

A deck about things heard, seen and recorded that nobody has explained.

## The Buzzer
id: buzzer
source: Wikipedia, "UVB-76"

### title
kicker: 4625 kHz
title: The Buzzer
art: radio seed=4
subtitle: A shortwave station that has buzzed since 1982

### text
title: A tone, twenty-five times a minute

Since at least 1982 a station on 4625 kHz has broadcast a short, harsh buzz, about 25 times a minute, day and night.

Every few weeks the buzzing stops and a voice reads out names and numbers in Russian…
```

Rules:
- `# Title` once, at the top. Then deck fields, a blank line, and an optional description.
- `## Group title` starts a group. Fields under it apply to the group. Text under a group heading, before its
  first card, becomes an opening text card.
- `### type` starts a card of that type (section 6). Fields, then a blank line, then the body.
- The body may start right after the fields without a blank line if its first line doesn't look like
  `key: value`. When in doubt, leave the blank line.
- `\n` inside a field value is a line break.
- `<!-- comment -->` on its own line is ignored.
- Markdown bold/italic markers are removed (the e-paper fonts have no inline bold). Use a `> ` quote, a `# `
  heading or a new card for emphasis instead.

## 5. Deck and group fields

**Deck** (after `# Title`)

| field | meaning |
|---|---|
| `id` | folder name on the device. Defaults to the file name. |
| `subtitle` | one line under the title on the home page. |
| `style` | house style for every card (section 8). |
| `mark` | one symbol shown before the deck name, from the device's symbol set (☾ ☼ ⌁ ❦ ☉ ♄ ☿ ✠ ✵ ☸ ☘ ⚙ …; the full list is `SYMBOLS` in `tools/mkfont.py`). Anything else shows as `?`. |
| `order` | sorting on the home page; lower comes first (default 50). |
| `week` | e.g. `2026-W51`, shown with the deck. |
| `short` | a short name (up to 9 letters) for tight spaces, such as the cyberdeck home's PROGRAMS grid. |
| `hidden` | `true` for a library deck that other decks load scripts or pictures from: it syncs, but no screen lists it. |
| `shelf` | which shelf of the deck browser the deck goes on (a name from `firmware/lua/sys/data/shelves.json`, e.g. `Mythology`). Without it, the shelf is chosen from the start of `week` (`mythology…`, `after dark`, `grimoire`, `issue…`); anything else goes on *More*. |
| `colophon` | a line shown on the deck's final page. |

**Group** (after `## Title`)

| field | meaning |
|---|---|
| `id` | short id for jumps (`go: buzzer`). Defaults to the title in lowercase with hyphens. |
| `source` | credit line shown at the foot of the group's last page. |
| `style` | house style for every card in the group (overrides the deck style; a card can still override it). |

## 6. Card types

Every card accepts `style:` (to override the deck style for one card), `refresh:` (section 9) and
`chrome: false` (no header strip or footer dots; the card gets the whole screen).

### `title` — the opening of a group
```markdown
### title
kicker: Ohio, 1897
title: The Airship Wave
subtitle: Hundreds of people saw lights in the sky. Nobody had built an airship.
art: tower seed=7
```
Fields: `kicker` (small line above), `title`, `subtitle`, `body` (optional text below), and either
`art: <kind> …` (procedural drawing, section 7) or `image: <file or URL>`.

### `text` — paragraphs (the workhorse)
```markdown
### text
title: What the operators heard
image: img/receiver.jpg

First paragraph. Keep paragraphs short.

> A quoted passage is set in italics and indented.

# A small heading

---

After a rule.
```
Fields: `kicker`, `title`, `image` (shown above the text, about a third of the screen), `source`, `by`.
Long text continues on extra pages automatically. Body syntax: blank line = new paragraph, `> ` quote,
`# ` heading, `---` rule.

### `quote` — one quotation, set large
```markdown
### quote
by: Heraclitus
source: Fragment 123

Nature loves to hide.
```
The body is the quotation. Keep it under ~60 words.

### `poem` — verse with its line breaks kept
```markdown
### poem
title: A Dream Within a Dream
author: Edgar Allan Poe
source: 1849

Take this kiss upon the brow!
And, in parting from you now,
…
```
A blank line starts a new stanza; long poems page by stanza. Only public-domain poems in full.

### `image` — a picture with a caption
```markdown
### image
image: https://upload.wikimedia.org/wikipedia/commons/…/Flammarion.jpg
title: The Flammarion engraving
caption: A traveller reaches the edge of the sky. Paris, 1888.
gray: true
```
Fields: `image`, `title`, `caption`, `bleed: true` (fill the whole screen, no caption, no chrome), `gray: true`
(four-level gray refresh: smoother photographs, slower and flashier), `fit: contain|cover`.
Engravings, woodcuts and line art look best; photographs work with `gray: true`.

### `list`
```markdown
### list
title: Seven ways to hear a numbers station
numbered: true
item: A shortwave radio and a long wire…
item: An online SDR receiver…
```

### `reveal` — a question with a hidden answer (tap to show)
```markdown
### reveal
title: A riddle from the Exeter Book
question: I am a wondrous creature… what am I?
answer: A bookworm (a moth larva that eats parchment).
```

### `choice` — branching
```markdown
### choice
title: The fork in the path
Left is the old road, right is the river.
option: Take the road -> road
option: Follow the river -> river:2
option: Turn back -> -1
```
Targets: a group id, `group:N` (Nth card of that group), `+1` / `-1` (next/previous card), `next-group`, `end`.

### `comic` — a page of panels
```markdown
### comic
title: The Lantern Men
layout: 3
panel:
  bg: night
  art: candle
  caption: The fens, 1810. A light where no one lives.
  say: br speech right | Don't follow it.
panel:
  image: img/marsh.jpg
  caption: It moved when we moved.
panel:
  bg: fog
  art: figure lantern
  sfx: tk… tk… tk…
```
- `layout`: `1` `2` `2h` (two side by side) `3` (one over two) `3r` (two over one) `3v` (three stacked) `4`
  `2x2` `5` `6` `3l` `4l`. Or `rows: [[1,1],[2,1]]` (relative widths per row) and `heights: [1,2]`.
- Each `panel:` line starts a panel; its fields are indented under it (or written on one line separated by `;`).
- Panel fields: `bg` (`white` `black` `light` `dark` `night` `hatch` `cross` `dots` `fog` `dusk`), `image`,
  `art` (section 7), `caption` (a box at the top; `caption_at: bottom` moves it), `say` (balloons, any number),
  `sfx` (big lettering), `border: false`, `gray: true`.
- Balloons: `say: <position> <kind> <tail> | text`. Position `tl tc tr ml mc mr bl bc br`; kind `speech`
  `thought` `shout` `whisper` `box`; tail `left` `right` `none`. All three are optional:
  `say: Who's there?` works.
- Keep balloon text short (under ~12 words). A comic story is 3–10 comic cards, or comics mixed with text cards.
- Pictures: crop public-domain engravings and paintings into panels; procedural `art` fills the gaps.

### `oracle` — tap to cast
```markdown
### oracle
kind: tarot
spread: 3
title: Three cards
prompt: Past, present, future.
```
Kinds: `iching` (six lines appear one per second, then the hexagram), `tarot` (`spread: 1` or `3`, major
arcana), `geomancy`, `sigil` (`intent: I will remember my dreams` → the classic chaos-magic sigil),
`coin`, `dice`. Long-press casts again.

### `script` — a game, toy or animation
```markdown
### script
src: lightsout
args: size=5
```
Built-in scripts: `lightsout` (size), `slider` (size), `mines` (mines), `life`, `automaton` (rule), `breath`
(minutes, dim). A deck can ship its own in `play/<name>.lua` (`src: play/<name>.lua`); see `docs/LUA_API.md`.
Design for one refresh a second: turn-based puzzles, slow cellular automata, a step per tap.

**The Arcade** (on the Games shelf) is the worked example of games decks: twenty games and toys, each a deck of
its own (`decks/arcade-<game>/`) with one group: a how-to card and a `script` card running `play/<game>.lua`.
What they share lives in the hidden library deck `decks/arcade` (`hidden: true`, so no screen lists it, but it
syncs like any deck). Every game loads it with `dofile("decks/arcade/play/core.lua")`:

- `play/core.lua`: the engine. `K.game{...}` turns a table of callbacks (`enter`, `draw`, `input`, `live`,
  `tick`, `icons`, `onIcon`, `sleepDraw`) into a full-screen script card with a title bar and icons. It also
  has gesture capture (tap, long press, drag paths with release velocity), dithered tones, seeded noise,
  sprites, saving under `state/arcade/`, and the trinket shelf the games share (`K.addTrinket`, `K.trinkets`,
  `K.drawTrinket`).
- `play/phys.lua`: rigid-body physics for convex polygons and circles, with friction, restitution, pins
  and sleeping, used by Long Shot, Keystone, Marble Plumber and Demolition Postcard.
- `play/art/*.ib`: character sprites baked from the Crystal Sprite engine (F33d) by
  `tools/arcade_sprites.py ENGINE.js OUTDIR`. They are 1x grey strips, posterised to three tones, facing
  east only; the engine mirrors and scales them on the device.

**Sleep screen.** A game can leave a picture on the sleep screen: `K.setSleep("moss", data)` writes
`state/arcade/sleep.json`, and when inky goes to sleep `sys/sleep.lua` runs `decks/arcade-moss/play/moss.lua`'s
`sleepDraw(data)` (6-second budget; any error falls back to the normal sleep screen). `K.setSleep(nil)`
gives the screen back. Orbit Garden, Moss, Ghost Ink and Pocket Creature use it. Pocket Creature also uses
each sleep as a turn of its life.

## 7. Procedural art

`art: <kind> key=value flag …` draws a figure in code: crisp at any size, and every `seed` differs.

| kind | draws | options |
|---|---|---|
| `sigil` | a sigil wheel | `seed` |
| `moon` | the moon | `phase=0..1` (0 new, 0.5 full) |
| `stars` | a star field | `seed`, `count` |
| `waves` | sea waves | `rows`, `amp` |
| `eye` | an eye with rays | `rays` |
| `tower` | a radio/lighthouse tower | `lightning` |
| `door` | a doorway | `open` |
| `spiral` | a spiral | `depth` |
| `radio` | a radio set with waves | |
| `mountains` | ridges | `seed` |
| `sun` | a sun with a face | `face`, `rays` |
| `figure` | a hooded figure | `lantern`, `facing=left` |
| `grid` / `numbers` | columns of five-figure groups (a numbers-station message) | `seed`, `groups` |
| `tiles` | a game board of squares, some filled | `rows`, `seed`, `fill=0.4` |
| `roll` | a strip of punched piano roll | `rows` (tracks), `seed` |
| `tape` | a reel-to-reel tape machine | |
| `wheel` | a wheel of signs | `groups` |
| `candle` | a candle | |
| `tree` | a bare tree | `seed` |
| `key` | a key | |
| `hand` | an open hand | |
| `ship` | a two-masted sailing ship | `sails=false` (bare masts), `facing=left` |

## 8. House styles

| style | fonts | suits |
|---|---|---|
| `manuscript` | IM Fell (old-style printing) | occult, alchemy, grimoires, folklore |
| `gothic` | blackletter titles, Fell text | horror, the medieval, ghost stories |
| `terminal` | VT323 (screen type) | signals, numbers stations, computers, transcripts |
| `cabinet` | Special Elite (typewriter) | case files, specimens, archives, the CIA |
| `inscription` | Cinzel (Roman capitals) | myth, oracles, the ancient world |
| `classic` | EB Garamond | long reading, essays, the default |
| `plain` | DejaVu Sans | games, utilities |

Mixing is welcome: a `manuscript` deck can switch one card to `terminal` for a transcript.

## 9. Pictures and refresh

- Pictures are converted at build time to 1-bit (black/white, Floyd–Steinberg dithering) or, with `gray: true`,
  four gray levels. Engravings, woodcuts, ink drawings, maps, diagrams and old photographs with strong contrast
  work best. Avoid busy colour photographs.
- Use public-domain or openly licensed images: Wikimedia Commons, Project Gutenberg illustrations, the Internet
  Archive, the Library of Congress, the British Library Flickr set, NASA. Put the credit in `caption` or the
  group's `source`. Give direct file URLs (`https://upload.wikimedia.org/…`), not page URLs, or simply name a
  Commons file: `image: commons:Rubens saturn.jpg` (the build looks up a suitable thumbnail). Options after `#`
  (`crop`, `focus`, `contrast`, `levels`, `gamma`) work with both: `levels=1` stretches the tones (clipping 1 % at
  each end) and `gamma=0.7` lightens the mid-tones, which rescues dark paintings that would dither to mud.
- Finding pictures (needs Python 3; or ask Claude in a session that has these tools):
  - `python3 tools/pdimg.py list "Article title" …` lists the free-licensed pictures used in English Wikipedia
    articles, with artist, date, licence and a ready-to-use URL; `pdimg.py sheet out.png "Article" …` makes a
    numbered contact sheet; `pdimg.py info "File:Name.jpg"` describes one file.
  - `python3 tools/gutimg.py list BOOK_ID` lists the plates in an illustrated Project Gutenberg book with their
    captions and artists (`gutimg.py search words` finds books). Gutenberg URLs are the most reliable to fetch.
  - Wikimedia rate-limits bots. deckc asks for its standard 960 px and 500 px thumbnails before an original,
    waits a second between downloads and backs off on 429. A picture that still can't be fetched is left out of
    its card with a warning; the deck builds anyway. CI caches downloaded pictures between runs.
- `refresh:` on a card: `auto` (default: fast partial refresh, with a full refresh every 12 pages), `full`
  (clean, with a black flash), `partial`, `fast` (quickest, ghosts more), `gray`. The first card of each group is
  shown with a full refresh automatically.

## 10. Sizes that read well

| thing | good length |
|---|---|
| group | 3–10 cards for a feature; a story or myth 20–80 (warning above 120: split it into chapters) |
| deck | 6–15 groups; a weekly deck around 60–120 cards; a mythology cycle can run to several hundred |
| text card, first page | 60–120 words |
| title | under 40 characters |
| subtitle | under 100 characters |
| comic caption | under 15 words |
| balloon | under 12 words |
| quote | under 60 words |

A minute per card is a fair guess, so a 100-card deck is an evening or two. Several decks a week, plus the
library, make the "hours of content" target.

## 11. A complete small deck

```markdown
# Lights at Night
id: lights
subtitle: will-o'-the-wisps, ghost lights and earthquake glows
style: manuscript
mark: ✵

Lights seen where no one should be.

## The Lantern Men
source: Wikipedia, "Will-o'-the-wisp"; Enid Porter, Cambridgeshire Customs and Folklore (1969)

### title
kicker: East Anglia
title: The Lantern Men
art: figure lantern
subtitle: In the fens, a light that follows you is not your friend.

### text
title: Jack-o'-lantern, hob-lantern, joan-the-wad

Across the marshes of Norfolk and Cambridgeshire, travellers told of lights that drifted above the reeds and
led walkers into deep water. In the fens they were called Lantern Men.

The advice was always the same: if a Lantern Man comes towards you, lie face down and hold your breath until
it passes.

### comic
layout: 3
panel:
  bg: night
  art: candle
  caption: Wicken Fen, 1811.
panel:
  bg: fog
  art: figure lantern facing=left
  say: tr whisper right | Lie down. Don't breathe.
panel:
  bg: night
  art: stars seed=4
  caption: The light passed over, and went on towards the river.

### text
title: What they might be

Marsh gas is the usual answer: methane and phosphine from rotting plants, igniting as they meet the air. Nobody
has captured a will-o'-the-wisp in the act, and attempts to make one in the laboratory have produced flames that
do not drift, do not glow cold, and do not follow anyone.

### quote
by: John Milton, Paradise Lost (1667)

A wandering fire, / Compact of unctuous vapour, which the night / Condenses, and the cold environs round.
```

## 12. Checklist before saving

- Every group opens with a `title` card (or a striking image). A feature group has 3–10 cards; a story or myth
  told in full can run 20–80 (see `decks/norse` for a whole cycle: 19 stories, each leading into the next).
- Quoted lines are exact: copy them from the public-domain translation (Gutenberg text) and name the translator.
  Retold passages are in your own words and are not in quotation marks.
- Facts, dates and names are real and checkable; sources are credited.
- No filler phrases; every card earns the next one.
- Images are direct URLs to public-domain or openly licensed files.
- Option targets (`-> id`) name groups that exist.
- `python3 tools/deckc.py decks/<id>/<id>.deck.md --check` prints no errors.
