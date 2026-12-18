# Validation

## Phoenix effect audit

This audit was done for 1.0. It judged all 668 status effects in the exporter's pinned `data/status_effects.yaml` against Phoenix `phoenix/live` at `ed41f351f6`, with its era settings. The question for each one was whether it can ever exist on Phoenix.

- 266 can and 375 can't. Of the ones that can't, 136 belong to DNC, SCH, GEO or RUN, 84 have nothing in the code that applies them, and 67 need a level past 75. 35 belong to systems that are off, like Abyssea, Campaign and Monstrosity, and 34 belong to content that's off. 14 exist only in zones with no way in, 3 come from items nothing gives, 1 is the empty slot marker and 1 is GM only.
- 27 needed a decision. 19 stayed: 18 staged ToAU effects and Commitment. 8 went: the six En-II effects, Magic Evasion Down and Flurry II, which only a shop could reach.
- 12 more can't reach a screen, so they went too. The client has no name or icon for them. 11 of them are applied with icon 0, and Full Speed Ahead belongs to a quest from after this era.
- Two more with no name or icon stay, because a player's item puts each on a mob: Hysteria, from a Bottle of Hysteroanima, and Tomahawk, from a Throwing Tomahawk. The game sends no word of either, so each shows as a possible effect (see **Hits on a mob** in the guide), under the name Phoenix gives it and with its item's picture.
- That leaves 273 effects in `vantage/data/catalog.lua` and takes 395 out. The pickers list 270, because Copy Image's icons for 2, 3 and 4 or more shadows are Copy Image itself. By group, that's Buffs 139, Debuffs 58, Rolls 20, Songs 24, Other 12, Protection 7, Travel 6, Recovery 3 and Food 1. Of the 31 rolls, 18 stay.
- An effect nothing names gets no row, so no display can show it. If an effect was left out but the client does name it, it still tracks and draws under that name.
- `vantage/data/dispelable.lua` keeps 126 of its 180. Arrow Shield and Magic Shield are left out. Arrow Shield can't come off a mob, and a Magic Shield makes every removal resist. Only Immortal Shield's Magic Shield lights, and Vantage tells it from the move that put it on.
- Timer durations lists 436 of the 893 spells and 355 of the 616 job abilities. Those are the ones from the base game, RoZ, CoP and ToAU on a job up to PUP at level 75 or under, minus 122 spells no player can cast here. The era SQL moves nothing across 75.

The exporter's pin was `ed41f351f6` too. It has since moved to `197a6cf309`, the live update of December 14, 2026. Between the two, `data/status_effects.yaml` changed which copy wins when Elegy, Requiem or Threnody is cast again, and `modules/init.txt` now loads the RoV and SoA era data and one Mog House script. The era settings are the same. A read of every script and table that changed found nothing that lets an effect in or shuts one out. Line numbers in the code's comments are from the revision each was read at, so a few are some lines off at the new pin. `phoenix/beta` doesn't change any verdict. A recheck read 15 removed and 15 kept effects from the source again, and they all held.

The durations in `vantage/data/effects.lua` are built from `bad97fd681`, the live update before that one. Building them again from `197a6cf309` gave every action in them the same effects and times.

Some things weren't checked. `modules/phoenix_ac` is an empty gitlink (`0d44a6c0e1`), and the live host's settings, database and local patches can't be read from the source. The audit didn't trace items that only code hands out, and it counts GM commands as out of reach. It didn't run a client or a server.

Recheck when Phoenix opens WotG content or changes its era settings. The list is `AUDITED_OUT` in `tools/export_catalog.py`. An id that was left out does no harm if it does turn up. It tracks and draws under the game's own name, and one saved in a list or rule stays there until you take it out.

## Data written by hand

The exporter stops when a rule it depends on changes. It can't do that for what was read from Phoenix by hand, so when its pin moves, compare these files between the old pin and the new one (`git diff <old> <new> -- <path>` in the Phoenix checkout). The comments in each file say which lines were read, at the revision it names.

- `vantage/data/pets.lua` and the rest timer in `vantage/core/pet_lines.lua`: `scripts/globals/job_utils` and `modules/era/lua/globals/job_utils` for BST, PUP, DRG and SMN, `scripts/globals/pets` with its era overrides, `src/map/utils/petutils.cpp`, `sql/pet_list.sql`, `modules/era/data/rov/traits.yaml`, `scripts/effects/healing.lua`, and `TickRegen` and the Healing flags in `src/map/status_effect_container.cpp`.
- `vantage/data/party_cooldowns.lua`: `sql/abilities.sql`, `data/merits.yaml` and the era SQL for both.
- What wakes a sleeper, in `vantage/core/observer.lua`: damage in `src/map/utils/battleutils.cpp` and `takeDamage` in `src/map/lua/lua_base_entity.cpp`, `wakeUp` and `breakBind` in `scripts`, Benediction's list in `scripts/globals/job_utils/white_mage.lua`, and the messages in `data/enums/msg_basic.yaml` and `src/map/utils/messageutils.h`.
- What tells weapon skills, job abilities and monster moves apart, in `vantage/core/chain_reader.lua` and `vantage/core/observer.lua`, as all three can finish as category 3: the messages in `scripts/globals/weaponskills.lua`, `scripts/actions/weaponskills` and `modules/era/lua/actions/weaponskills`, the `actionType` column in `sql/abilities.sql`, `OnWeaponSkillFinished` in `src/map/entities/char_entity.cpp` and `OnMobSkillFinished` in `src/map/entities/battle_entity.cpp`.
- `vantage/data/rolls.lua`, `cleansable.lua`, `dispelable.lua`, `gear.lua`, `zones.lua` and `ability_effects.lua`: the files named at the top of each.

## Skillchain rules

The skillchain displays play Phoenix's rule as its code has it at `197a6cf309` with the era SQL and data applied. Each part was read in the source, not taken from a wiki.

- The window is `GetSkillChainEffect` in `src/map/utils/battleutils.cpp`. An opener holds its properties for 10 seconds. A skill closes only once more than 3 seconds have passed. A chain starts the clock again and takes a second off the window. A skill too early, or one that doesn't combine, starts a new chain with a fresh 10 seconds. The step count stops at 5.
- Which pair combines is `FormSkillchain`: the properties the chain holds in their order, each against the closer's in its order, the first pair that makes something.
- A weapon skill counts only when its first target's result is not a miss or a parry and the mob is still alive (`src/map/entities/char_entity.cpp`). Blue magic counts under Chain Affinity when it dealt damage, with no HP check. Azure Lore doesn't count, as the era module `modules/era/lua/globals/job_utils/blue_mage.lua` takes away what its effect adds. A summoner's list of what continues a chain has the summoned avatar's blood pacts up to its level. The game lists only that avatar's pacts, by ability id (`src/map/utils/charutils.cpp :3336-3368`), and an avatar's level is the summoner's main or support Summoner level (`src/map/utils/petutils.cpp :781-805`). The blue magic listed is the set the game sends in 0x044 (`src/map/packets/s2c/0x044_extended_job_blu.h`).
- The client hears of a chain only as the closing hit's added effect, message 288 to 301, or 385 to 398 when the mob absorbs it (`src/map/action/action.cpp recordSkillchain`). A level 4 Light or Darkness is sent as plain Light or Darkness.
- A burst counts while a chain that formed is there (`scripts/combat/basic/magic_burst.lua`). Its damage is 1.25 plus 0.05 a step (`modules/era/lua/combat/magic_burst.lua`).
- The chain damage multipliers are the era table in `modules/era/lua/combat/skillchain.lua`.

`tools/export_catalog.py` writes `vantage/data/skillchains.lua` from the pinned weapon skill, mob skill, pet skill, spell and blue magic tables, with the era modules' SQL and data applied over them in the order `modules/init.txt` loads them. Each blood pact takes its avatar, level and recast timer from `sql/abilities.sql`, and one tagged for content Phoenix has off is left out. A weapon skill that needs more than 276 skill, past the era cap, is left out. Relic weapon skills stay. `tests/test_skillchains.lua` checks the rules above against made-up packets.

Some things can't be read from the source. A skill's travel time to the server is guessed, so the window's edges are moved in by 0.2 and 0.6 seconds. A burst's cast time is the spell's own on Phoenix, with no Fast Cast or haste. The party's weapon skills are only the ones Vantage saw each member use. A day or weather hint is left out, as Vantage has no reader for the weather yet.

## Job ability effects

**Only effects from job abilities** goes by the action Vantage saw put each effect on. Blood pacts and rolls count as job abilities. When Vantage didn't see the action, because the effect was up before you zoned in or loaded Vantage or it landed out of range, the tick goes by `vantage/data/ability_effects.lua`.

- That list holds the 91 effects era job abilities put on players. They come from every era ability in `sql/abilities.sql` at `ed41f351f6`, the exporter's pin when the list was made, read through its script in `scripts/actions/abilities` (`pets/` for blood pacts), the `job_utils` it calls and their `modules/era` overrides.
- Effects a spell gives too are left out, since a copy Vantage didn't see land could be the spell's. That covers Chakra's Regen, Mantra's Max HP Boost, Hastega's Haste and what Ecliptic Howl gives. Effects only a pet gets, ones that land on the enemy and ones that can't exist on Phoenix are left out as well.
- `tests/test_ability_effects.lua` checks that the catalog names each id and that no spell in `vantage/data/effects.lua` gives one.

The exporter doesn't write this list, so it doesn't change when the catalog is exported again. Recheck it when Phoenix opens WotG content, changes its era settings or changes what an ability's script puts on.
