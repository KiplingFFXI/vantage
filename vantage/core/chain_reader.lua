-- What an action packet says about skillchains, for core/skillchains.lua: a finished skill that can open or close one,
-- a skillchain that formed, a magic burst, and a skill or spell being readied. It reads the 0x028 core/observer.lua
-- decoded and sends nothing. Phoenix tells the client only when a chain forms, as an added effect on the closing hit
-- (src/map/action/action.cpp recordSkillchain :27-42). An opener, a reset and an expiry say nothing, so the tracker
-- works those out from the skills it sees here, by the server's own rule (src/map/utils/battleutils.cpp
-- GetSkillChainEffect :3393-3489).
local reader = {};
-- Set by vantage.lua while a skillchain display is on. core/observer.lua then reads every action for this file, and
-- every start too, for the skill a unit readies.
reader.watching = false;
local client = require('core.client');
local DATA = require('data.skillchains');

-- A chain's added-effect message is 287 plus its kind, or 384 plus its kind when the target absorbed it, kinds 1 to 14
-- (action.cpp :27-42, src/map/enums/action/proc_kind.h :71-90). Each kind as the chain id data/skillchains.lua uses.
-- Phoenix sends a level 4 Light or Darkness as plain Light or Darkness (battleutils.cpp :3290-3291).
local KINDS = { 13, 14, 9, 12, 10, 11, 2, 3, 7, 5, 1, 4, 6, 8 };
local function formed(message)
    if not message then return nil; end
    if message >= 288 and message <= 301 then return KINDS[message - 287], false; end
    if message >= 385 and message <= 398 then return KINDS[message - 384], true; end
end
reader.formed = formed;

-- A result's resolution: 1 Miss and 3 Parry leave the chain as it was (src/map/entities/char_entity.cpp :1769-1777,
-- src/map/entities/battle_entity.cpp :3065-3081). The info bit 1 says the action defeated the target, and a skill that
-- kills leaves it alone too (the same lines check hp > 0). An interrupted skill is a Miss
-- (src/map/action/interrupts.cpp :99).
local MISS, PARRY, DEFEATED = 1, 3, 1;
-- Messages a player's category 3 finish carries when it was a job ability, not a weapon skill: Jump, Steal and the
-- like finish as category 3 too (core/observer.lua guess_kind).
local ABILITY_MESSAGES = { [100] = true, [110] = true, [127] = true, [277] = true, [317] = true, [319] = true, [320] = true };
-- The burst messages: a damage spell 252, an enfeeble 268 or 271 (scripts/globals/spells/enfeebling_spell.lua :520),
-- an avatar's or a wyvern's 379, a pet's breath 747 (scripts/globals/mobskills.lua :1175-1204, :1379-1390,
-- scripts/globals/job_utils/dragoon.lua :696-745).
local BURSTS = { [252] = true, [268] = true, [271] = true, [379] = true, [747] = true };
-- A start's action id is a four letter code whose low half is "sp" when it was stopped (src/map/enums/four_cc.h).
local STOPPED = 0x7073;
-- "readies" for a weapon skill or a monster's move, and for a pet's own skill (src/map/ai/states/weaponskill_state.cpp
-- :70-87, mobskill_state.cpp :112-127, petskill_state.cpp :83-99).
local READIES = { [43] = true, [326] = true };
local AB = DATA.abilities;
local AFFINITY_SECONDS = AB.seconds;

-- Who has Chain Affinity or Azure Lore up, by id: until when, and whether it's Chain Affinity, which the first blue
-- spell that deals damage takes off (char_entity.cpp :1545-1558). At most 32, past that all forgotten.
local affinity, affinity_count = {}, 0;
function reader.reset() affinity, affinity_count = {}, 0; end

local function note_affinity(actor, chain, now)
    if not affinity[actor] then
        if affinity_count >= 32 then affinity, affinity_count = {}, 0; end
        affinity_count = affinity_count + 1;
    end
    affinity[actor] = { until_at = now + AFFINITY_SECONDS, chain = chain };
end
-- Your own Chain Affinity or Azure Lore, from your listing, for one used before the addon saw it.
local function own_affinity(snapshot, actor)
    if actor ~= snapshot.id then return false; end
    for _, row in ipairs(snapshot.self_effects or {}) do
        if row.effect == 164 or row.effect == 163 then return true; end
    end
    return false;
end

-- Whether a unit is a player's pet: one the game made for its owner, or one a player owns now.
local function owned(actor, now)
    return actor >= 0x1000000 and (actor % 0x1000 >= 0x800 or client.pet_owner(actor, now) ~= nil);
end

-- Pet skills by the id a packet carries: the monster skill's for a jug pet's Ready move, the pet skill's own for a
-- blood pact (src/map/entities/pet_entity.cpp :422-432).
local PET_BY_ID = {};
for ident, row in pairs(DATA.pet_skills) do
    PET_BY_ID[row.mob_skill or ident] = row;
end

-- A skill's properties and where they came from, or nil when it has none. source is 'weaponskill', 'pet', 'mob' or
-- 'blue'. A monster's copy of a weapon skill can have other properties than the player's, so a monster's category 3
-- reads the monster table.
local function properties(action, now)
    local category, id, actor = action.category, action.id, action.actor;
    if category == 3 then
        if actor < 0x1000000 then
            if ABILITY_MESSAGES[action.rows[1].message] then return nil; end
            local row = DATA.weaponskills[id];
            return row and row.properties, 'weaponskill';
        end
        return DATA.mob_skills[id], 'mob';
    elseif category == 11 or category == 13 then
        if actor < 0x1000000 then return nil; end
        if owned(actor, now) then
            local row = PET_BY_ID[id];
            if row then return row.properties, 'pet'; end
            -- An automaton's weapon skill goes the monster way (battle_entity.cpp :2997-2999).
            if category == 11 then return DATA.mob_skills[id], 'mob'; end
            return nil;
        end
        return DATA.mob_skills[id], 'mob';
    elseif category == 4 and actor < 0x1000000 then
        local chain = DATA.blue[id];
        return chain, chain and 'blue' or nil;
    end
end
reader.properties = properties;

local function name_of(snapshot, id)
    local entity = snapshot.entities and snapshot.entities[id];
    if entity then return entity.name; end
    local resolved = client.resolve(id);
    return resolved and resolved.name;
end

-- Adds what action says to out, at now. Each entry is a table of its own, as the tracker may keep it.
function reader.read(action, snapshot, now, out)
    local category, actor = action.category, action.actor;
    local first = action.rows[1];
    if not first then return out; end
    -- A skill or a spell readied, or stopped.
    if category == 7 or category == 8 then
        local stopped = action.id % 0x10000 == STOPPED;
        if category == 7 and (READIES[first.message] or stopped) or category == 8 then
            out[#out + 1] = { kind = 'chain_ready', actor = actor, actor_name = name_of(snapshot, actor), target = first.target,
                id = first.param, spell = category == 8, stopped = stopped or nil, pet = actor >= 0x1000000 and owned(actor, now) or nil,
                message = first.message };
        end
        return out;
    end
    -- Chain Affinity or Azure Lore used.
    if category == 6 and actor < 0x1000000 and (action.id == AB.chain_affinity or action.id == AB.azure_lore) then
        note_affinity(actor, action.id == AB.chain_affinity, now);
        return out;
    end
    -- Magic bursts, on any row.
    if category == 4 or category == 11 or category == 13 then
        for _, row in ipairs(action.rows) do
            if BURSTS[row.message] then
                out[#out + 1] = { kind = 'chain_burst', actor = actor, actor_name = name_of(snapshot, actor), target = row.target,
                    id = action.id, category = category, message = row.message, amount = row.param };
            end
        end
    end
    local props, source = properties(action, now);
    local chain, absorbed = formed(first.added);
    if not props and not chain then return out; end
    local landed = first.resolution ~= MISS and first.resolution ~= PARRY and (first.info or 0) % 2 ~= DEFEATED;
    if source == 'blue' then
        -- Blue magic touches a chain only under Chain Affinity or Azure Lore and only when it dealt damage, with no
        -- check of the target's HP (char_entity.cpp :1532-1543).
        local held = affinity[actor];
        if held and held.until_at < now then affinity[actor], affinity_count, held = nil, affinity_count - 1, nil; end
        if not chain and not held and not own_affinity(snapshot, actor) then return out; end
        landed = first.param > 0;
        if held and held.chain and landed then affinity[actor], affinity_count = nil, affinity_count - 1; end
    end
    out[#out + 1] = { kind = 'chain_skill', actor = actor, actor_name = name_of(snapshot, actor), target = first.target,
        target_name = name_of(snapshot, first.target), id = action.id, category = category, source = source,
        properties = props, landed = landed or chain ~= nil, chain = chain, absorbed = absorbed or nil,
        damage = chain and first.added_param or nil, hit = first.param };
    return out;
end

return reader;
