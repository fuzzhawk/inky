# Arcade
id: arcade
subtitle: twenty games and art toys made for one refresh a second
style: plain
mark: ⚀
order: 300
week: arcade
shelf: Games
colophon: Every game here waits for you. Nothing needs fast fingers, nothing costs you progress, and you can put inky down in the middle of anything.

Twenty games and toys built for e-paper: each frame is a finished drawing, you plan and then watch, and time only moves when you do. Tap a game's name at the top to come back to its card; Next and Prev move between games.

## Sandglass
id: sandglass
source: An Arcade toy for inky.

### text
title: Sandglass

Drag to pour. The tray at the bottom picks sand, water, stone, seeds, salt, or the eraser.

The world settles a few steps each second. Seeds sprout where water reaches them, and plants climb as they drink. Salt melts into water.

↺ undo · the hourglass turns the world over · ✗ starts empty

Gardens keep growing while you're away.

### script
src: play/sandglass.lua
title: Sandglass

## Long Shot
id: longshot
source: An Arcade game for inky.

### text
title: Long Shot

Drag back from the stone in the slingshot and let go. The whole flight appears at once as a chain of stones, and then the tower comes down over a few frames.

Break every pot (and ring every bell, when there's a gallows) to clear the tower. Shots are unlimited, and your last flight stays as a dotted guide.

The flag shows the wind. ● stone · ○ bouncy ball · ↺ rebuild · ✦ a new tower

### script
src: play/longshot.lua
title: Long Shot

## Orbit Garden
id: orbit
source: An Arcade toy for inky.

### text
title: Orbit Garden

Tap the sky to place a planet; hold for a big one. Tap a planet to take it away.

Drag to flick a moon: it starts where your finger starts and flies the way you drag. Every second adds another lap of line, like an etching building up. Moons that escape drift away; moons that crash leave a mark.

☾ puts the drawing on the sleep screen · ◎ puzzles: send the moon from the pad through the ring · ✗ a clean plate

### script
src: play/orbit.lua
title: Orbit Garden

## Keystone
id: keystone
source: An Arcade game for inky.

### text
title: Keystone

Drag a rock up from the tray and let go. The pile settles and either holds or slumps; a slump leaves the old outlines dotted.

Tap a rock in the tray to turn it. Rocks never vanish, so ruins are foundations.

The mode button switches between free building (△), reaching the bird's nest on the branch (☘), and bridging the gap between two cliffs (≈).

### script
src: play/keystone.lua
title: Keystone

## Marble Plumber
id: marble
source: An Arcade game for inky.

### text
title: Marble Plumber

Drag ramps, bumpers, bells, buckets and seesaws up from the tray. Drag a part to move it, or back into the tray to throw it away. Tap a part to turn it.

Tap the funnel to drop a marble. Its whole route comes back as one ink line, with marks where it rang a bell, hit a bumper or flipped a seesaw.

The puzzles ask you to ring every bell with the parts you're given. ∞ is the sandbox, with endless parts.

### script
src: play/marble.lua
title: Marble Plumber

## Demolition Postcard
id: demolition
source: An Arcade game for inky.

### text
title: Demolition Postcard

Bring the building down with exactly three charges. Tap a block to place a charge, tap it again to lift it, then push the plunger.

The collapse comes back as a five-panel comic strip with a rating: ★ for bringing it down, ★ for a neat pile, ★ for sparing the neighbours.

Tap the strip to try again. ✦ picks the next building: tower, chimney, bridge, lighthouse.

### script
src: play/demolition.lua
title: Demolition Postcard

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

## Plague Lantern
id: lantern
source: An Arcade game for inky. The plague doctor comes from OSSUARY (F33d); figure from the Crystal Sprite engine.

### text
title: Plague Lantern

Draw a path from the doctor (or tap where to go). Its length is your stamina. The turn plays out along it: embers fly at the nearest thing in the light, the horde shuffles closer, and bones and oil are picked up as you pass.

The lantern is your sight. It burns down a little each turn, and oil from the fallen tops it up. Outside the light you only see eyes. Ghouls that touch merge into something bigger.

Clear a wave to choose one of three upgrades: boots, a brighter lamp, faster embers, burning smoke, circling scalpels, an extra heart, or a bone magnet. Falling only restarts the wave; upgrades stay.

### script
src: play/lantern.lua
title: Plague Lantern

## Grapple Weasel
id: weasel
source: An Arcade game for inky.

### text
title: Grapple Weasel

Tap a ring within reach (the dotted circle) and the ermine grapples, swings, lets go and lands. The whole move appears as a ribbon of poses, like Muybridge's photographs.

Swipe up to let go later in the swing, or down to let go sooner; the gauge on the right shows where it's set.

Leave by the right edge to reach the next stretch: snowy forest, caves, rooftops. There's no falling to your death. A short swing lands on a lower ledge, and the ground is always a route. Brush past acorns and feathers to collect them.

### script
src: play/weasel.lua
title: Grapple Weasel

## Harpoon
id: harpoon
source: An Arcade game for inky.

### text
title: Harpoon

Creatures drift past at a steady pace; the dots ahead of each show where it will be over the next three seconds. Tap to throw. The harpoon flies at a set speed, so aim where they're going.

A hooked catch reels itself in; tap to reel faster. Big ones fight.

Swipe down to fish deeper, up to come back: sunlit water, twilight, midnight, and the abyss, where something enormous lives and takes three harpoons. ¶ is your catch journal.

### script
src: play/harpoon.lua
title: Harpoon

## Rooftop Courier
id: courier
source: An Arcade game for inky. Figure from the Crystal Sprite engine (F33d).

### text
title: Rooftop Courier

A parcel has to cross the rooftops. The next three obstacles are in view. Tap three moves in order, then Go:

jump a gap · slide under a pipe · wall-run a wall · vault a barrier · run past

Drones bob. Low ones need a slide, and when they're high you just run under; the faint dots show where each one will be next turn. A wrong move stops you safely in front of that obstacle. The parcel always arrives eventually.

### script
src: play/courier.lua
title: Rooftop Courier

## Ziggurat
id: ziggurat
source: An Arcade game for inky, after the Sumerian Descent of Inanna. Figure from the Crystal Sprite engine (F33d).

### text
title: Ziggurat

Inanna goes down to the underworld through seven gates. At each gate the keeper takes one of her seven ornaments: drag one onto him to pass.

Beyond each gate something waits, and only one ornament can wake it: a dark well, a sealed jar, a clay pit, a lion, reeds in a cold wind, a winged galla, a weeping woman. What it gives you decides how the descent ends. The next room is carved on each gate's lintel, so you can keep what you'll need.

There are no wrong choices, only different descents. Seven endings, and always the way back up: tap ↑ to climb, and each gate gives back what it took.

### script
src: play/ziggurat.lua
title: Ziggurat

## Fog Walker
id: fog
source: An Arcade game for inky.

### text
title: Fog Walker

A new island every night, drawn as an engraved map as you uncover it. Tap where to walk; the fog lifts around you, and coasts, woods, hills and landmarks are inked in.

The row at the top shows the island's landmarks: a lighthouse, a wreck, standing stones, a ruin, a well, a cairn, a hut, an old tree, a cave. Find them all and you've charted it.

The button at the top right zooms out to the whole island and back. Tomorrow there's a new one.

### script
src: play/fog.lua
title: Fog Walker

## One Room Deep
id: rooms
source: An Arcade game for inky. Figure from the Crystal Sprite engine (F33d).

### text
title: One Room Deep

A dungeon of small rooms, each with one trick: a block to push onto a plate, a lever that swings gates and bridges, a key for a locked door, ice that slides you along, spikes that rise and fall, a monster that follows you onto a plate.

Tap a square to walk there, or next to you to step (and push). Swipe to step, and tap yourself to wait a turn.

↺ resets the room, » skips it, and □ is the map: you can go back to any room you've reached. After the handmade rooms the dungeon keeps going with new push-block rooms, each built backwards from its solution, so all of them can be solved.

### script
src: play/rooms.lua
title: One Room Deep

## Night Train
id: train
source: An Arcade toy for inky.

### text
title: Night Train

A slow journey north, seen from a compartment window. The scenery rolls by a panel a second, with telegraph poles keeping time: spruce forest, frozen lakes, open tundra, and the aurora after dark.

At each stop the door lights up. Step off, look around, and tap one thing to take home. It goes on the shelf above the window, and Pocket Creature might like it. Tap the carriage door to get back on. The train always waits.

### script
src: play/train.lua
title: Night Train

## Cave Diver
id: cave
source: An Arcade game for inky, a cousin of Cave Crawler (F33d). Figure from the Crystal Sprite engine.

### text
title: Cave Diver

Dig down a tile at a time: tap a tile next to you, or swipe. Tap anywhere in your tunnels to walk there. ↑ is the rope: it takes you up to the hut, where crystals buy better picks (the dots show how hard a rock is, and how strong your pick is).

Bubbles mean a gas pocket and cracks mean loose rock. Disturb either and you're carried back to the last ledge you stood on, keeping everything you carry. Your tunnels stay.

Deeper down: fossils, an underground lake, geodes, caverns full of crystal.

### script
src: play/cave.lua
title: Cave Diver

## Face in the Static
id: static
source: An Arcade toy for inky, after the CA Face Harvester (F33d).

### text
title: Face in the Static

Cellular automata turn over one generation a second. When you see a face in the static, draw a loop round it to keep it.

Tap to reseed. Swipe sideways to change the rule: Life, HighLife, Day & Night, Anneal, Maze, Coral, Diamoeba, Seeds, Gnarl.

□ opens your gallery of faces (tap one twice to let it go). ☉ turns on a detector that flickers a frame round anything that looks like two eyes over a mouth. There's always another face.

### script
src: play/static.lua
title: Face in the Static

## Moss
id: moss
source: An Arcade toy for inky.

### text
title: Moss

Draw a few lines, and things grow from them: crusts of lichen, curling vines, mushrooms, fern frost. Choose what to plant from the tray.

Growth carries on while inky is put down, so you come back to an overgrown drawing. Seasons change how it looks: autumn leaves fall, winter turns lichen to frost rings.

☾ puts the drawing on the sleep screen. ✗ (twice) starts a fresh page.

### script
src: play/moss.lua
title: Moss

## Ghost Ink
id: ghost
source: An Arcade toy for inky, after Evapora (F33d).

### text
title: Ghost Ink

A painting toy that uses e-paper's ghosting on purpose. Brushes: stipple, hatch, pattern, ink, stamp (tap it again for the next stamp) and eraser. The last button cycles symmetry: none, mirror, four ways, six ways.

Quick refreshes leave faint ghosts of whatever was erased. ≈ washes the page with a full refresh. ∴ is fade mode: old strokes slowly erode, leaving traces behind.

☾ puts your painting on the sleep screen. ✗ (twice) clears it.

### script
src: play/ghost.lua
title: Ghost Ink

## Pocket Creature
id: creature
source: An Arcade toy for inky.

### text
title: Pocket Creature

A small beast lives on your sleep screen. Each time inky sleeps it potters about: tidies its nest, brings something home, grows a little. When you open it again you see what it's done (new finds have a ✦).

Drag a trinket from the shelf at the bottom onto it as a gift. Trinkets come from Night Train, Cave Diver and Grapple Weasel. Tap it to say hello.

It can't die and it doesn't need you, but your visits are scratched into the wall. ☾ gives the sleep screen back or takes it again.

### script
src: play/creature.lua
title: Pocket Creature
