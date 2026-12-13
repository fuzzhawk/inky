# Test Deck
id: test
subtitle: every card, every refresh
style: classic
mark: ⚙
order: 90
colophon: If you reached this page by pressing Next, every group rendered. Check Settings › Log for anything marked ✗.

A tour of everything the platform can show. Use it after flashing new firmware or changing system scripts.

## Welcome
id: welcome

### title
kicker: inky · test deck
title: Read me first
art: sigil
subtitle: A deck is a stack of groups. A group is a few cards that belong together.

### text
title: Moving around

**Next** and **Previous** (the side buttons) turn pages, then cards, then groups. Swiping left and right does the same, and so does tapping the outer edges of the screen.

**Tap** anything that looks like a button. **Long-press** for the contents of the deck, or tap the strip at the top.

**Home** (the touch key below the screen) goes back. **Power** puts inky to sleep; the screen keeps the last picture.

The dots at the bottom show where you are in the group.

### list
title: What this deck checks
numbered: true
item: text that flows over several pages
item: all seven house styles
item: 1-bit and gray pictures
item: comic layouts, captions and balloons
item: questions, choices and oracles
item: games and slow animations
item: refresh timing and fonts
item: error handling (the system must survive every card in Fault injection)

## Text and pages
id: text

### text
title: A long passage
source: Edgar Allan Poe, "The Philosophy of Composition" (1846), public domain

Nothing is more clear than that every plot, worth the name, must be elaborated to its dénouement before any thing be attempted with the pen. It is only with the dénouement constantly in view that we can give a plot its indispensable air of consequence, or causation, by making the incidents, and especially the tone at all points, tend to the development of the intention.

There is a radical error, I think, in the usual mode of constructing a story. Either history affords a thesis — or one is suggested by an incident of the day — or, at best, the author sets himself to work in the combination of striking events to form merely the basis of his narrative — designing, generally, to fill in with description, dialogue, or autorial comment, whatever crevices of fact, or action, may, from page to page, render themselves apparent.

> I prefer commencing with the consideration of an effect.

Keeping originality always in view — for he is false to himself who ventures to dispense with so obvious and so easily attainable a source of interest — I say to myself, in the first place, "Of the innumerable effects, or impressions, of which the heart, the intellect, or (more generally) the soul is susceptible, what one shall I, on the present occasion, select?" Having chosen a novel, first, and secondly a vivid effect, I consider whether it can be best wrought by incident or tone — whether by ordinary incidents and peculiar tone, or the converse, or by peculiarity both of incident and tone — afterward looking about me (or rather within) for such combinations of event, or tone, as shall best aid me in the construction of the effect.

---

This text is long on purpose: the card should split into pages by itself, keep the quotation indented, draw the rule, and show the source on the last page.

### quote
by: Edgar Allan Poe
source: "A Dream Within a Dream"

All that we see or seem is but a dream within a dream.

### poem
title: The Raven (opening)
author: Edgar Allan Poe, 1845

Once upon a midnight dreary, while I pondered, weak and weary,
Over many a quaint and curious volume of forgotten lore—
While I nodded, nearly napping, suddenly there came a tapping,
As of some one gently rapping, rapping at my chamber door.
"'Tis some visitor," I muttered, "tapping at my chamber door—
Only this and nothing more."

Ah, distinctly I remember it was in the bleak December;
And each separate dying ember wrought its ghost upon the floor.
Eagerly I wished the morrow;—vainly I had sought to borrow
From my books surcease of sorrow—sorrow for the lost Lenore—
For the rare and radiant maiden whom the angels name Lenore—
Nameless here for evermore.

## Styles
id: styles

### text
style: manuscript
title: Manuscript
Fell types, an ornate frame and fleurons. For grimoires, herbals and old natural history.

### text
style: gothic
title: Gothic
Blackletter headings over Garamond. For legends, chronicles and the uncanny.

### text
style: terminal
title: TERMINAL
VT323 on a plain frame. For signals, numbers stations, transcripts and machines.

### text
style: cabinet
title: Cabinet
Typewriter labels on index cards. For specimens, case files and archives.

### text
style: inscription
title: Inscription
Roman capitals. For myths, oracles and the ancient world.

### text
style: classic
title: Classic
Garamond, quietly. The default for long reading.

### text
style: plain
title: Plain
The system sans. For instructions and settings.

## Pictures
id: pictures
source: Gustave Doré, The Raven (1884), public domain

### image
title: 1-bit engraving
image: https://www.gutenberg.org/cache/epub/17192/images/i001.jpg
caption: Dithered to black and white. Engravings survive this well.

### image
title: The same plate in gray
image: https://www.gutenberg.org/cache/epub/17192/images/i001.jpg
gray: true
caption: Four levels with the gray refresh (experimental: Settings › Gray images).

### image
image: https://www.gutenberg.org/cache/epub/17192/images/i005.jpg
bleed: true
caption: Full bleed: no header or footer.

### script
src: play/ramp.lua

### script
src: play/ramp.lua
args: mode=partial

### text
title: Text with a picture
image: https://www.gutenberg.org/cache/epub/17192/images/i026.jpg
The picture sits above the text and the text flows on below it, onto further pages if it needs to.

## Comics
id: comics

### comic
title: The Visitor
layout: 3
panel:
  bg: night
  art: tower
  caption: December. Past midnight.
panel:
  art: candle
  say: tr | Who's there?
panel:
  bg: dark
  art: door
  say: bl thought | Only the wind.

### comic
layout: 4
panel:
  art: radio
  caption: 4625 kHz
  say: br | ...buzz...
panel:
  bg: black
  art: grid seed=7
panel:
  art: eye
  say: tl shout | IT'S LISTENING
panel:
  bg: dusk
  art: figure facing=left lantern
  say: tr whisper right | Keep walking.

### comic
title: Six panels, plates and balloons
layout: 6
panel:
  image: https://www.gutenberg.org/cache/epub/17192/images/i012.jpg
panel:
  art: moon phase=0.3
  caption: The moon, waxing.
panel:
  bg: hatch
  art: key
panel:
  art: spiral
  say: tc box | A box in a balloon slot.
panel:
  art: mountains seed=4
  caption_at: bottom
  caption: A caption at the bottom.
panel:
  bg: night
  sfx: KRRRSHH

## Questions and oracles
id: oracles

### reveal
title: A riddle
question: What has roots as nobody sees, is taller than trees, up, up it goes, and yet never grows?
answer: A mountain.

### choice
title: Choose a door
Two doors. One leads to the games, the other to the display lab.
option: The left door -> games
option: The right door -> lab
option: Stay here -> +1

### oracle
kind: iching
prompt: Cast six lines with three coins each. Lines appear one per second.

### oracle
kind: tarot
spread: 3
prompt: Past, present, future: three of the major arcana.

### oracle
kind: geomancy

### oracle
kind: sigil
intent: I will remember my dreams
prompt: A sigil made the old way: vowels and repeated letters struck out, the rest joined in order.

### oracle
kind: dice

## Games
id: games

### script
src: lightsout
title: Lights Out

### script
src: slider
args: size=3

### script
src: mines

### script
src: life

### script
src: automaton

### script
src: breath
args: minutes=1

## Display lab
id: lab

### script
src: play/lab.lua

### script
src: play/fonts.lua

## Fault injection
id: faults
intro: Each card breaks something on purpose. inky must keep running.

### script
src: play/fault.lua
args: kind=error

### script
src: play/fault.lua
args: kind=loop

### script
src: play/fault.lua
args: kind=memory

### script
src: play/fault.lua
args: kind=recursion

### script
src: play/fault.lua
args: kind=tickerror

### script
src: play/fault.lua
args: kind=image

### script
src: play/fault.lua
args: kind=json

### script
src: play/does-not-exist.lua
