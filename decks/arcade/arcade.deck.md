# Arcade library
id: arcade
subtitle: the engine, physics and figures shared by the Arcade games
style: plain
mark: ⚀
order: 399
week: arcade
shelf: Games
hidden: true

This deck holds what the Arcade games share: the engine (play/core.lua), the physics (play/phys.lua) and the figures (play/art/). The games themselves are decks of their own on the Games shelf, and they need this one on the card. The home screen doesn't list it.

## About
id: about

### text
title: The Arcade library

Each Arcade game is its own deck now, on the Games shelf. They all load their engine, physics and figures from this deck's folder, so keep it on the card.

Saved games live in state/arcade/ and in each game deck's card state, so they carry over when a game is updated.
