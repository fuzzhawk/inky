# Night Games
id: games
subtitle: puzzles and slow games for one refresh a second
style: plain
mark: ⚀
order: 60
week: issue 1
colophon: Every game here is turn-based or slow by design. The screen only changes when you act, so your eyes can rest between moves.

Games that suit paper more than glass: a lock to pick, a matchstick game from a famous film, lights to put out, tiles to slide, mines, riddles, living patterns, and a house you can walk into.

## The Lock
id: lock
source: game rules traditional ("Bulls and Cows"); Wikipedia, "Mastermind (board game)"

### title
kicker: a code-breaking game
title: The Lock
art: key
subtitle: Four planetary signs, in a hidden order. Eight tries.

### text
title: How to pick it

Tap four signs to make a guess, then tap try. The lock answers with marks:

● means a sign in the right place.

○ means a right sign in the wrong place.

Signs can repeat. The marks don't say which sign they mean; that's the puzzle. A pencil-and-paper version, Bulls and Cows, was played long before the board game Mastermind appeared in 1970.

### script
src: codebreaker
title: The Lock

### script
src: codebreaker
title: The Deeper Lock
args: len=5 signs=7 tries=10

## Marienbad
id: nim
source: Last Year at Marienbad (dir. Alain Resnais, 1961); Charles L. Bouton, "Nim, a game with a complete mathematical theory" (1901)

### title
kicker: a game from a film
title: Marienbad
art: tiles rows=4 seed=1357 fill=0.55 from one row. Whoever takes the last stone loses.

### text
title: The man who always wins

In Alain Resnais's film Last Year at Marienbad (1961), in a vast hotel where nobody is sure what happened last year, one man keeps challenging others to a game with matches laid out in rows of 1, 3, 5 and 7. He never loses.

The game is a form of Nim, which the mathematician Charles Bouton solved completely in 1901, using binary numbers.

### script
src: nim
title: Marienbad
args: rows=1,3,5,7

### reveal
title: The secret
question: How does the man in the film always win?
answer: Write each row's count in binary and add the columns without carrying (the "nim-sum"). Always move to leave a nim-sum of zero. Near the end, when every row but one has a single stone, switch: leave an odd number of single stones, so your opponent takes the last.

### script
src: nim
title: Three rows, normal rules
args: rows=3,4,5 last=wins

## Lights Out
id: lights
source: Lights Out, Tiger Electronics (1995)

### title
kicker: a handheld puzzle from 1995
title: Lights Out
art: tiles rows=5 seed=5
subtitle: Every press flips a light and its neighbours. Make the board dark.

### script
src: lightsout
title: Lights Out
args: size=5

### text
title: A hint

Every board here was made by pressing cells on a dark board, so every board can be solved. Pressing a cell twice undoes it, so the order of presses doesn't matter: only which cells you press.

Try "chasing the lights": work down row by row, pressing the cell below each lit cell, until only the bottom row is lit. Then look for the pattern.

## The Fifteen
id: fifteen
source: Jerry Slocum and Dic Sonneveld, The 15 Puzzle (2006)

### title
kicker: the craze of 1880
title: The Fifteen
art: tiles rows=4 seed=15 fill=0.9 the tiles back into order.

### text
title: A puzzle that swept the world

In 1880 a sliding puzzle of fifteen numbered tiles in a four-by-four box became a sudden worldwide obsession. It had been devised a few years earlier by Noyes Chapman, a postmaster in upstate New York.

The puzzle-maker Sam Loyd later claimed to have invented it, and to have offered a prize for swapping just the 14 and 15. Nobody could collect: half of all arrangements are impossible to reach.

### script
src: slider
title: The Fifteen
args: size=4

### script
src: slider
title: A small one
args: size=3

## The Field
id: mines
source: game rules traditional

### title
kicker: dig carefully
title: The Field
art: tiles rows=8 seed=18 fill=0.25
subtitle: Every number counts the mines around it. Tap to dig, hold to plant a flag.

### script
src: mines
title: The Field
args: mines=18

## Riddles
id: riddles
style: manuscript
source: Judges 14, King James Version; the Exeter Book (10th century), translated for inky; folk riddles

### title
kicker: old questions
title: Riddles
art: eye rays=12
subtitle: Think before you tap.

### reveal
title: The Sphinx
question: What goes on four feet in the morning, two at noon, and three in the evening?
answer: A human being: crawling as a baby, walking upright, and with a stick in old age. Oedipus answered it, and the Sphinx threw herself from her rock.

### reveal
title: Samson's riddle
question: Out of the eater came forth meat, and out of the strong came forth sweetness. (Judges 14:14)
answer: A lion and honey. Samson had killed a lion, and later found a swarm of bees and honey in its carcass. The Philistines could not solve it in three days.

### reveal
title: From the Exeter Book
question: A moth ate words. That seemed to me a strange event, when I heard of the wonder: that a worm should swallow the song of a man, a thief in the dark, the glorious speech and its strong foundation. The thieving guest was no wiser for the words it swallowed. What is it?
answer: A bookworm: an insect larva eating a parchment book. The answer is given in the first words; the riddle is in the last line. The Exeter Book holds nearly a hundred Old English riddles, copied around 970.

### reveal
title: The river
question: What has a mouth but never speaks, a bed but never sleeps, and runs but never walks?
answer: A river.

### reveal
title: The portrait
question: A man points at a portrait and says, "Brothers and sisters I have none, but that man's father is my father's son." Who is in the portrait?
answer: His son. "My father's son", with no brothers, is the speaker himself; so the man in the portrait is the speaker's son.

## Living Patterns
id: automata
source: Martin Gardner, "Mathematical Games", Scientific American, October 1970; Stephen Wolfram, A New Kind of Science (2002)

### title
kicker: simple rules, endless forms
title: Living Patterns
art: tiles rows=10 seed=30 fill=0.35
subtitle: Cells that live or die by counting their neighbours.

### text
title: Life

In 1970 the mathematician John Conway invented a "game" with no players. Square cells on a grid live or die: a live cell with two or three live neighbours survives; a dead cell with exactly three comes alive. Everything else dies.

Martin Gardner described it in Scientific American that October, and readers around the world began running it, first on graph paper, then on any computer they could reach.

### script
src: life
title: Life

### text
title: One line at a time

An even simpler kind of automaton is a single row of cells, where each new row is decided by each cell and its two neighbours. There are only 256 possible rules.

Some draw nothing much. Rule 90 draws Sierpiński triangles. Rule 30, studied by Stephen Wolfram, makes patterns so irregular that it was used for years to generate random numbers. Tap to change the rule.

### script
src: automaton
title: Rule 30
args: rule=30

## The Lantern House
id: lantern
style: gothic
source: written for inky

### title
kicker: a story with turnings
title: The Lantern House
art: door
subtitle: Choose at each turning. There are several ways out, and one way round.

### choice
title: Dusk
You wake on a road at dusk, with no memory of lying down. Ahead stands a house with a lantern burning in every window. Beside the road is an old stone well.
option: Go to the house -> lantern:3
option: Look into the well -> lantern:6

### choice
title: The table
The door is open. Inside, a long table is laid for one: bread, a bowl of soup still steaming, a chair pulled out. A staircase rises into darkness.
option: Sit and eat -> lantern:4
option: Climb the stairs -> lantern:5

### choice
title: The meal
The soup tastes of every meal you have forgotten: a kitchen in winter, a picnic, a birthday. When you look up the lanterns are out and it is morning, and you are in your own bed. On the pillow lies a crumb of bread.
option: Begin again -> lantern:2
option: Leave the house -> next-group

### choice
title: The window
At the top of the stairs is one small room with one window. Through it you can see the road, and someone walking slowly toward the house. It is you.
option: Call out -> lantern:7
option: Blow out the lantern -> lantern:8

### choice
title: The well
Far down, a light moves, as if someone at the bottom is holding up a lantern. A voice, quite close, asks your name.
option: Tell it your name -> lantern:9
option: Give a false name -> lantern:10

### choice
title: Calling out
The figure on the road stops and looks up. It waves, as if it has been expecting you, then turns and walks away. One by one the lanterns go out, until only yours is burning.
option: Begin again -> lantern:2
option: Leave the house -> next-group

### choice
title: Darkness
The flame goes out. When your eyes adjust there is no room and no house. You are standing on a road at dusk. Ahead stands a house with a lantern burning in every window.
option: Go on -> lantern:2

### choice
title: Your name
The light rises slowly up the shaft. It is a lantern on a long rope, and tied to its handle is a note in your own handwriting: Don't go to the house.
option: Go to the house anyway -> lantern:3
option: Walk on past -> lantern:11

### choice
title: A false name
"No," says the voice, kindly. "That's not it." The light below goes out. You try to tell it your real name, and find you cannot remember it either.
option: Begin again -> lantern:2

### choice
title: Morning
You walk on. Behind you the lanterns go out one by one, like a house going to sleep. Ahead, the road turns grey, then silver, then gold.
option: The end -> end
