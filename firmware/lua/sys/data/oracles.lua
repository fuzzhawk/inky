-- reference tables for the oracle card. Names follow the traditional (public domain) English renderings.
local O = {}

O.iching = {
  names = {"The Creative", "The Receptive", "Difficulty at the Beginning", "Youthful Folly", "Waiting", "Conflict", "The Army",
    "Holding Together", "Small Taming", "Treading", "Peace", "Standstill", "Fellowship", "Great Possession", "Modesty",
    "Enthusiasm", "Following", "Work on What Has Been Spoiled", "Approach", "Contemplation", "Biting Through", "Grace",
    "Splitting Apart", "Return", "Innocence", "The Taming Power of the Great", "Nourishment", "Preponderance of the Great",
    "The Abysmal (Water)", "The Clinging (Fire)", "Influence", "Duration", "Retreat", "The Power of the Great", "Progress",
    "Darkening of the Light", "The Family", "Opposition", "Obstruction", "Deliverance", "Decrease", "Increase",
    "Breakthrough", "Coming to Meet", "Gathering Together", "Pushing Upward", "Oppression", "The Well", "Revolution",
    "The Cauldron", "The Arousing (Thunder)", "Keeping Still (Mountain)", "Development", "The Marrying Maiden", "Abundance",
    "The Wanderer", "The Gentle (Wind)", "The Joyous (Lake)", "Dispersion", "Limitation", "Inner Truth",
    "Preponderance of the Small", "After Completion", "Before Completion"},
  -- trigrams, lines from the bottom (1 = unbroken): Qian, Zhen, Kan, Gen, Kun, Xun, Li, Dui
  trigrams = {
    {name = "Heaven", lines = {1, 1, 1}}, {name = "Thunder", lines = {1, 0, 0}}, {name = "Water", lines = {0, 1, 0}},
    {name = "Mountain", lines = {0, 0, 1}}, {name = "Earth", lines = {0, 0, 0}}, {name = "Wind", lines = {0, 1, 1}},
    {name = "Fire", lines = {1, 0, 1}}, {name = "Lake", lines = {1, 1, 0}}},
  -- King Wen number: kw[lower][upper], same trigram order
  kw = {
    {1, 34, 5, 26, 11, 9, 14, 43}, {25, 51, 3, 27, 24, 42, 21, 17}, {6, 40, 29, 4, 7, 59, 64, 47}, {33, 62, 39, 52, 15, 53, 56, 31},
    {12, 16, 8, 23, 2, 20, 35, 45}, {44, 32, 48, 18, 46, 57, 50, 28}, {13, 55, 63, 22, 36, 37, 30, 49}, {10, 54, 60, 41, 19, 61, 38, 58}},
}
function O.iching.trigramOf(a, b, c)
  for i, t in ipairs(O.iching.trigrams) do if t.lines[1] == a and t.lines[2] == b and t.lines[3] == c then return i end end
end
function O.iching.hexagram(lines)   -- lines[1..6] from the bottom, 1 = yang
  local lo = O.iching.trigramOf(lines[1], lines[2], lines[3]); local up = O.iching.trigramOf(lines[4], lines[5], lines[6])
  local n = O.iching.kw[lo][up]
  return n, O.iching.names[n], O.iching.trigrams[up].name .. " over " .. O.iching.trigrams[lo].name
end

O.tarot = {
  {"The Fool", "beginnings, the leap, innocence", "recklessness, hesitation", "sun"},
  {"The Magician", "will, skill, the work at hand", "trickery, scattered power", "wheel"},
  {"The High Priestess", "the hidden, intuition, stillness", "secrets kept from yourself", "moon"},
  {"The Empress", "abundance, the body, making", "smothering, creative block", "tree"},
  {"The Emperor", "order, structure, authority", "rigidity, control", "tower"},
  {"The Hierophant", "tradition, teaching, ritual", "dogma, rebellion", "key"},
  {"The Lovers", "union, choice, alignment", "disharmony, a choice avoided", "sun"},
  {"The Chariot", "direction, momentum, victory", "drift, opposing forces", "wheel"},
  {"Strength", "patience, courage, gentleness", "self-doubt, force", "sun"},
  {"The Hermit", "solitude, the inner lamp", "isolation, withdrawal", "candle"},
  {"Wheel of Fortune", "turning, chance, cycles", "resistance to change", "wheel"},
  {"Justice", "balance, truth, consequence", "unfairness, evasion", "key"},
  {"The Hanged Man", "surrender, a new angle", "stalling, martyrdom", "tree"},
  {"Death", "endings, clearing, transformation", "clinging, stagnation", "door"},
  {"Temperance", "blending, moderation, patience", "excess, imbalance", "waves"},
  {"The Devil", "bondage, appetite, shadow", "release, reclaiming power", "eye"},
  {"The Tower", "sudden upheaval, revelation", "averted disaster, fear of change", "tower"},
  {"The Star", "hope, renewal, guidance", "despair, disconnection", "stars"},
  {"The Moon", "dreams, illusion, the uncanny", "confusion lifting", "moon"},
  {"The Sun", "clarity, warmth, success", "clouded joy", "sun"},
  {"Judgement", "awakening, a calling", "self-doubt, refusal", "radio"},
  {"The World", "completion, wholeness, the dance", "loose ends", "wheel"},
}
O.roman = {"0", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII", "XVIII", "XIX", "XX", "XXI"}

-- geomantic figures: rows top to bottom, 1 = one point, 2 = two points
O.geomancy = {
  {"Via", "the way, journey, change", {1, 1, 1, 1}}, {"Populus", "the people, gathering, passivity", {2, 2, 2, 2}},
  {"Conjunctio", "conjunction, meeting, joining", {2, 1, 1, 2}}, {"Carcer", "the prison, restriction, delay", {1, 2, 2, 1}},
  {"Fortuna Major", "great fortune, inner strength", {2, 2, 1, 1}}, {"Fortuna Minor", "lesser fortune, outside help, haste", {1, 1, 2, 2}},
  {"Acquisitio", "gain, acquisition", {2, 1, 2, 1}}, {"Amissio", "loss, letting go", {1, 2, 1, 2}},
  {"Laetitia", "joy, laughter, rising", {1, 2, 2, 2}}, {"Tristitia", "sorrow, depth, falling", {2, 2, 2, 1}},
  {"Puella", "the girl, harmony, grace", {1, 2, 1, 1}}, {"Puer", "the boy, impulse, force", {1, 1, 2, 1}},
  {"Albus", "white, peace, wisdom", {2, 2, 1, 2}}, {"Rubeus", "red, passion, disruption", {2, 1, 2, 2}},
  {"Caput Draconis", "the dragon's head, a threshold, beginnings", {2, 1, 1, 1}}, {"Cauda Draconis", "the dragon's tail, an exit, endings", {1, 1, 1, 2}},
}
return O
