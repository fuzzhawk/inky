# Ink Ronin
id: arcade-ronin
subtitle: a turn-based duel: read their intent, swipe to cut
style: plain
mark: ⚔
short: RONIN
order: 307
week: arcade
shelf: Games

An Arcade game for inky. Every game waits for you: nothing needs fast fingers, and you can put inky down in the middle of it. Next and Prev move between the how-to and the game.


## Ink Ronin
id: ronin
source: An Arcade game for inky. Figures from the Crystal Sprite engine (F33d).

### text
title: Ink Ronin

Nobody moves until you do. Swipe a line and the ronin dashes along it, cutting whoever it crosses. Then every enemy takes one step.

Tap to step without cutting. Hold to block: nothing gets through this turn.

Read their intentions before you act. An arrow means a step. A hatched circle and ! mean a strike lands there. ∴ means an archer is aiming, and the dashed line is the arrow's path next turn. A cross means a ninja is about to appear there. Shield-bearers turn a cut from the front; take them from behind.

Three ink drops of health; a cleared wave gives one back. If the brush dries, the wave starts again. ↺ takes back your last move.

### script
src: play/ronin.lua
title: Ink Ronin
