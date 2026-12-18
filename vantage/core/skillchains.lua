-- The skillchain displays' tracker (settings.skillchain, settings.burst, settings.chain_list, settings.chain_log). It
-- keeps each mob's chain as Phoenix does and works out what each display shows: the chain on your target with its
-- wait and its window, what your weapon skills and the party's would make of it, the skill a unit readies against it,
-- the magic burst window with the spells you can burst with, every mob with a chain, and a log of chains, bursts and
-- resets. It reads what core/chain_reader.lua made of the action packets, data/skillchains.lua and the client's party
-- list; it sends nothing and never acts. ui/skillchain_display.lua and the other skillchain files draw it.
--
-- The server's rule (src/map/utils/battleutils.cpp GetSkillChainEffect :3393-3489): a skill with properties that lands
-- on a target with no chain opens one for 10 seconds. One that lands more than 3 seconds after the last step and
-- combines with it makes a chain, starts the clock again and takes a second off the window. One that lands sooner,
-- or doesn't combine, starts a new chain of its own with a fresh 10 seconds. The step count for damage and bursts
-- stops at 5. A magic burst counts while a chain that formed is still there (scripts/combat/basic/magic_burst.lua
-- :12-41), and its damage is 1.25 plus 0.05 a step (modules/era/lua/combat/magic_burst.lua :8-16).
local chains = {};
local numbers = require('ui.numbers');
local finite = numbers.finite;
local guard = require('core.guard');
local call, field = guard.call, guard.field;
local client = require('core.client');
local DATA = require('data.skillchains');
local TYPES, COMBOS = DATA.types, DATA.combos;

chains.WAIT, chains.OPEN, chains.STEPS = 3, 10, 5;
-- How far Vantage moves the window's edges in, for the time a skill takes to reach the server and the server's tick.
-- A skill you start as Go shows lands after the 3 seconds, and one you start before Go ends lands before the far edge.
chains.EARLY_MARGIN, chains.LATE_MARGIN = 0.2, 0.6;
-- A chain is forgotten this long after its window closes, as the server checks expiry once a tick.
local LINGER = 0.5;
chains.IDS = { 'skillchain', 'burst', 'chain_list', 'chain_log' };
chains.NAMES = { skillchain = 'Skillchain', burst = 'Magic burst', chain_list = 'Chain list', chain_log = 'Chain log' };
chains.MIN_WIDTH = 200;
chains.ELEMENTS = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };
-- The colors of the elements, the game's own: fire red, ice light blue, wind green, earth brown, thunder violet,
-- water blue, light white and dark grey-violet.
chains.ELEMENT_COLORS = {
    { 1, 0.42, 0.34, 1 }, { 0.62, 0.9, 1, 1 }, { 0.45, 0.92, 0.45, 1 }, { 0.82, 0.66, 0.38, 1 },
    { 0.82, 0.55, 1, 1 }, { 0.38, 0.6, 1, 1 }, { 1, 1, 0.92, 1 }, { 0.6, 0.52, 0.78, 1 } };
-- One letter for each element, for the shapes that say the element without its color.
chains.ELEMENT_LETTERS = { 'F', 'I', 'W', 'E', 'T', 'A', 'L', 'D' };
local MAX_LOG, MAX_STATES = 60, 48;
-- A chain's elements as their letters, like 'FL' for Fusion, made once each.
local LETTERS = {};
function chains.letters(chain)
    local text = LETTERS[chain];
    if text then return text; end
    local info = DATA.types[chain];
    local parts = {};
    for _, element in ipairs(info and info.elements or {}) do parts[#parts + 1] = chains.ELEMENT_LETTERS[element]; end
    text = table.concat(parts);
    LETTERS[chain] = text;
    return text;
end

-- Each display's settings. Basic lines are on, the others are ticks to turn on.
local function base(x, y, width)
    return { enabled = true, preview = false, x = x, y = y, width = width, height = 0, locked = true, show_heading = true,
        countdown_bold = false, countdown_shadow = true, countdown_outline = false, countdown_outline_color = { 0, 0, 0, 1 } };
end
function chains.make(id)
    if id == 'skillchain' then
        local value = base(1300, 520, 320);
        value.follow = 'target';
        value.show_timer, value.show_route, value.show_yours, value.show_party, value.show_incoming = true, true, true, true, true;
        value.show_reason, value.show_damage = true, true;
        value.show_multiplier, value.show_on_players, value.show_hold, value.show_badge, value.show_letters = false, false, false, false, false;
        value.show_icons, value.show_symbols, value.show_steps, value.show_glow = true, true, true, true;
        value.show_best, value.show_go_cue, value.show_pill, value.show_float = true, true, true, true;
        value.show_burst, value.show_burst_time, value.show_dividers, value.only_mine = true, true, true, false;
        value.show_others, value.show_log = true, true;
        value.shapes_only, value.name_skill = false, false;
        value.max_yours, value.max_party = 4, 4;
        value.alert_window, value.alert_closing, value.alert_formed, value.alert_burst, value.alert_reset = false, false, false, false, false;
        value.wait_color, value.go_color, value.ending_color = { 1, 0.45, 0.4, 1 }, { 0.45, 0.9, 0.45, 1 }, { 1, 0.8, 0.3, 1 };
        value.dim_color, value.warn_color = { 0.6, 0.6, 0.6, 1 }, { 1, 0.55, 0.35, 1 };
        return value;
    elseif id == 'burst' then
        local value = base(1300, 760, 300);
        value.show_elements, value.show_bonus, value.show_spells, value.show_count = true, true, true, true;
        value.show_fit, value.show_letters, value.show_big = false, false, false;
        value.show_icons, value.show_symbols, value.show_ring = true, true, true;
        value.max_spells, value.big_size = 4, 96;
        value.bar_color, value.dim_color = { 0.55, 0.75, 1, 1 }, { 0.6, 0.6, 0.6, 1 };
        return value;
    elseif id == 'chain_list' then
        local value = base(1640, 520, 260);
        value.enabled = false;
        value.max_rows = 6;
        value.show_letters, value.show_symbols = false, true;
        return value;
    elseif id == 'chain_log' then
        local value = base(1640, 760, 340);
        value.enabled = false;
        value.max_rows = 8;
        value.show_bursts, value.show_resets, value.show_stats = true, true, true;
        value.show_icons, value.show_symbols = true, true;
        value.reset_color, value.burst_color = { 1, 0.55, 0.35, 1 }, { 0.55, 0.75, 1, 1 };
        return value;
    end
end

local table_of, number, rgba = numbers.table_of, numbers.clamp_round, numbers.rgba;
local FOLLOWS = { target = true, battle = true };

-- Keys this doesn't know are kept, as the rest of the settings keep them.
function chains.tidy(id, value)
    value = table_of(value);
    local fresh = chains.make(id);
    for key, default in pairs(fresh) do
        if type(default) == 'boolean' and type(value[key]) ~= 'boolean' then value[key] = default; end
    end
    value.x = number(value.x, 0, 16000, fresh.x);
    value.y = number(value.y, 0, 16000, fresh.y);
    value.width = number(value.width, chains.MIN_WIDTH, 1400, fresh.width);
    value.height = number(value.height, 0, 16000, 0);
    if value.height > 0 then value.height = math.max(60, value.height); end
    for _, key in ipairs({ 'max_yours', 'max_party', 'max_spells', 'max_rows' }) do
        if fresh[key] then value[key] = number(value[key], 1, key == 'max_rows' and 30 or 12, fresh[key]); end
    end
    for key, default in pairs(fresh) do
        if key:match('_color$') then value[key] = rgba(value[key], default, nil, true); end
    end
    if fresh.big_size then value.big_size = number(value.big_size, 40, 300, fresh.big_size); end
    if fresh.follow and not FOLLOWS[value.follow] then value.follow = fresh.follow; end
    -- The samples show in the display, so they are kept only while it is on.
    value.preview = value.preview == true and value.enabled;
    return value;
end

-- What a skill with these properties makes of a chain, as the server works it out (FormSkillchain, battleutils.cpp
-- :3378-3391): each property the chain holds in turn, the opener's in its order, against each of the skill's in its
-- order, the first pair that combines. Nil when none does.
local function combine(resonance, closer)
    for _, held in ipairs(resonance) do
        local row = COMBOS[held];
        if row then
            for _, property in ipairs(closer) do
                local made = row[property];
                if made then return made; end
            end
        end
    end
end
chains.combine = combine;

local HELD = {};
-- The properties a chain holds: an opener's all, in their order, or the one chain that formed.
local function held(state)
    if state.tier == 0 then return state.properties; end
    HELD[1] = state.chain;
    return HELD;
end
chains.held = held;

-- The chain a skill would make now, or nil, and why not: 'early' with the seconds left to wait, 'finished' after a
-- level 4, 'none' when nothing combines.
function chains.predict(state, properties, now)
    if not state or not properties then return nil, 'none'; end
    local made = combine(held(state), properties);
    if not made then return nil, state.tier == 4 and 'finished' or 'none'; end
    local wait = state.start + chains.WAIT - now;
    if wait >= 0 then return made, 'early', wait; end
    return made;
end

local function level(chain) return chain and TYPES[chain] and TYPES[chain].level or 0; end
chains.level = level;
-- A chain's name: a level 4 Light or Darkness says so, as the game calls it Light or Darkness.
function chains.name(chain)
    local info = TYPES[chain];
    if not info then return ''; end
    if chain == 15 then return 'Light (level 4)'; elseif chain == 16 then return 'Darkness (level 4)'; end
    return info.name;
end
-- The burst damage bonus at a step, in whole percent.
function chains.bonus(step) return 25 + 5 * math.max(1, math.min(5, step or 1)); end
-- The chain damage multiplier at a level and step (modules/era/lua/combat/skillchain.lua :10-16).
local MULTIPLIERS = { { 0.5, 0.6, 0.7, 0.8, 0.9 }, { 0.6, 0.75, 1, 1.25, 1.5 }, { 1, 1.5, 1.75, 2, 2.25 }, { 1.5, 1.8, 2.1, 2.4, 2.7 } };
function chains.multiplier(tier, step)
    local row = MULTIPLIERS[tier];
    return row and row[math.max(1, math.min(5, step or 1))];
end

-- Names from the client, kept once read.
local function resources() return call(AshitaCore, 'GetResourceManager'); end
local function memory() return call(AshitaCore, 'GetMemoryManager'); end
local names = {};
local function clean(value)
    if type(value) ~= 'string' then return nil; end
    value = value:gsub('%c', ''):match('^%s*(.-)%s*$');
    if value ~= '' and value ~= '.' then return value:sub(1, 60); end
end
-- A skill's name by where it came from: the client's for a weapon skill, a spell or a monster's move, Phoenix's for a
-- blood pact. An automaton's weapon skill is a monster move, marked as the automaton's in Plan a chain and the log.
function chains.skill_name(source, id)
    local key = source .. id;
    local kept = names[key];
    if kept then return kept; end
    local name;
    if source == 'weaponskill' then
        name = guard.resource_name(call(resources(), 'GetAbilityById', id), 60) or DATA.weaponskills[id] and DATA.weaponskills[id].name;
    elseif source == 'blue' or source == 'spell' then
        name = guard.resource_name(call(resources(), 'GetSpellById', id), 60);
    elseif source == 'mob' or source == 'automaton' then
        name = id >= 256 and clean(call(resources(), 'GetString', 'monsters.abilities', id - 256)) or nil;
        if not name and id < 256 then name = guard.resource_name(call(resources(), 'GetAbilityById', id), 60); end
    elseif source == 'pet' then
        name = DATA.pet_skills[id] and DATA.pet_skills[id].name;
    end
    -- A name the client doesn't have yet is asked for again.
    local known = name ~= nil;
    name = name or 'Skill ' .. tostring(id);
    if source == 'automaton' then name = name .. ' (automaton)'; end
    if known then names[key] = name; end
    return name;
end

local methods = {};
methods.__index = methods;

function chains.new()
    local self = setmetatable({}, methods);
    self:clear();
    return self;
end

-- states: each mob's chain by id. learned: each party or alliance member's weapon skills seen this session, by id.
-- learned_pets: each member's pet, by the member's id, with the pet's id and the moves it was seen to use, each with its
-- source. readying: what each unit is readying. log: the newest entries first. stats: this session's counts.
function methods:clear()
    self.states, self.state_count = {}, 0;
    self.learned = self.learned or {};
    self.learned_pets = self.learned_pets or {};
    self.readying = {};
    self.log = self.log or {};
    self.stats = self.stats or { chains = { 0, 0, 0, 0 }, damage = 0, bursts = 0, windows = 0, resets = 0, best = 0 };
    self.mismatch = nil;
end
-- A zone change forgets the chains; the log, the stats and what members were seen using stay.
-- A zone change. The members' pets are made anew there, where a new one can have the old one's index.
function methods:forget_all() self.states, self.state_count, self.readying, self.learned_pets = {}, 0, {}, {}; end
function methods:forget(id)
    if self.states[id] then self.states[id], self.state_count = nil, self.state_count - 1; end
    self.readying[id] = nil;
end
function methods:reset_stats()
    self.log, self.stats = {}, { chains = { 0, 0, 0, 0 }, damage = 0, bursts = 0, windows = 0, resets = 0, best = 0 };
end

local function add_log(self, entry)
    table.insert(self.log, 1, entry);
    for index = #self.log, MAX_LOG + 1, -1 do self.log[index] = nil; end
end

-- Why a skill that landed made no chain, in words, or nil when there was nothing to make one with.
local REASONS = { early = 'too early', finished = 'the chain was finished', none = 'doesn\'t combine' };
local function reason_of(state, properties, now)
    local made, why, wait = chains.predict(state, properties, now);
    if why == 'early' then return ('too early (%.1f s)'):format(math.max(0, now - state.start)), wait; end
    if made then return 'didn\'t chain, at the edge of the window'; end
    return REASONS[why];
end
chains.reason_of = reason_of;

-- Only a party or alliance member's skills are kept, as only party members' are read: in a busy area every player
-- passing by would be kept until a reload. A pet's blood pact or weapon skill is kept under its owner, and a new pet
-- starts over, as each pet Phoenix makes takes the next free id (src/map/zone_entities.cpp :660-699).
local function learn(self, observation, snapshot, now)
    local actor, source = observation.actor, observation.source;
    local owner = actor;
    if actor >= 0x1000000 then
        if source ~= 'pet' and source ~= 'automaton' then return; end
        owner = client.pet_owner(actor, now);
    elseif source ~= 'weaponskill' then return; end
    if not owner or owner == snapshot.id then return; end
    local member;
    for _, row in ipairs(snapshot.party or {}) do
        if row.id == owner then member = row; break; end
    end
    if not member then return; end
    if owner ~= actor then
        local pet = self.learned_pets[owner];
        if not pet or pet.pet ~= actor then
            pet = { pet = actor, moves = {} };
            self.learned_pets[owner] = pet;
        end
        pet.moves[observation.id] = source;
        return;
    end
    local seen = self.learned[actor];
    if not seen then
        seen = {};
        self.learned[actor] = seen;
    end
    seen[observation.id] = true;
end

-- Whether target is the mob the display follows: your target, or any mob while you target none.
function methods:followed(target, snapshot)
    local current = snapshot and snapshot.target and snapshot.target.id;
    return current == target or not current and target >= 0x1000000;
end

-- One observation from core/chain_reader.lua. alerts is settings.skillchain, for its alert switches; self.announce, set
-- by vantage.lua, raises a notice.
function methods:observe(observation, now, snapshot, alerts)
    self.alerts = alerts;
    local kind = observation.kind;
    if kind == 'chain_ready' then
        if observation.stopped then self.readying[observation.actor] = nil; return; end
        self.readying[observation.actor] = { id = observation.id, spell = observation.spell, pet = observation.pet,
            target = observation.target, at = now, actor_name = observation.actor_name, message = observation.message };
        return;
    end
    if kind == 'chain_burst' then
        local state = self.states[observation.target];
        if state and state.tier > 0 then
            state.bursts = state.bursts + 1;
            self.stats.bursts = self.stats.bursts + 1;
            add_log(self, { at = now, kind = 'burst', actor = observation.actor_name, spell = observation.id,
                category = observation.category, amount = observation.amount, target = state.name, step = state.step });
            if self.alerts and self.alerts.alert_burst and self.announce and self:followed(observation.target, snapshot) then
                self.announce('chain_burst', (observation.actor_name or 'Someone') .. ' burst on ' .. (state.name or 'the mob') .. '.', now);
            end
        end
        return;
    end
    if kind ~= 'chain_skill' then return; end
    self.readying[observation.actor] = nil;
    learn(self, observation, snapshot, now);
    local target, props = observation.target, observation.properties;
    local state = self.states[target];
    if state and now > state.start + state.duration + LINGER then
        self:forget(target);
        state = nil;
    end
    local source = observation.source or 'weaponskill';
    local name = chains.skill_name(source, observation.id);
    -- A skill that missed changes nothing, and the log has no line for it.
    if not observation.landed then return; end
    if observation.chain then
        local made = observation.chain;
        local predicted = state and props and combine(held(state), props);
        -- The game names a level 4 Light or Darkness as level 3, so the chain it came from says which.
        if predicted and (predicted == 15 and made == 13 or predicted == 16 and made == 14) then made = predicted; end
        if predicted and predicted ~= made then
            self.mismatch = { at = now, skill = name, predicted = predicted, made = made };
        end
        if not state then
            if self.state_count >= MAX_STATES then self.states, self.state_count = {}, 0; end
            state = { target = target, name = observation.target_name, duration = chains.OPEN, step = 0, links = 0, bursts = 0,
                route = {}, properties = props };
            self.states[target], self.state_count = state, self.state_count + 1;
        end
        state.chain, state.tier = made, level(made);
        state.links, state.step = state.links + 1, math.min(state.step + 1, chains.STEPS);
        state.duration = math.max(chains.WAIT, state.duration - 1);
        state.start, state.bursts, state.name = now, 0, observation.target_name or state.name;
        state.damage, state.absorbed, state.closer = observation.damage, observation.absorbed, observation.actor_name;
        state.reason = nil;
        state.route[#state.route + 1] = { skill = name, actor = observation.actor_name, chain = made, damage = observation.damage,
            absorbed = observation.absorbed };
        local stats = self.stats;
        stats.chains[state.tier] = stats.chains[state.tier] + 1;
        stats.windows = stats.windows + 1;
        if finite(observation.damage) and not observation.absorbed then
            stats.damage = stats.damage + observation.damage;
            if observation.damage > stats.best then stats.best = observation.damage; end
        end
        add_log(self, { at = now, kind = 'chain', actor = observation.actor_name, skill = name, chain = made, step = state.step,
            damage = observation.damage, absorbed = observation.absorbed, target = state.name, source = source, id = observation.id });
        if self.alerts and self.alerts.alert_formed and self.announce and self:followed(target, snapshot) then
            local elements = {};
            for _, element in ipairs(TYPES[made].elements) do elements[#elements + 1] = chains.ELEMENTS[element]; end
            self.announce('chain_formed', chains.name(made) .. ' on ' .. (state.name or 'the mob') .. '. Burst ' .. table.concat(elements, ', ') .. '.', now);
        end
        return;
    end
    if not props then return; end
    -- No chain: the skill opens one of its own, and says why, when there was one it could have made.
    local reason;
    if state and now <= state.start + state.duration then
        reason = reason_of(state, props, now);
        self.stats.resets = self.stats.resets + 1;
        add_log(self, { at = now, kind = 'reset', actor = observation.actor_name, skill = name, reason = reason, target = state.name,
            had = state.tier > 0 and state.chain or nil, source = source, id = observation.id });
        if self.alerts and self.alerts.alert_reset and self.announce and self:followed(target, snapshot) then
            self.announce('chain_reset', (observation.actor_name or 'Someone') .. '\'s ' .. name .. ' started the chain over, ' .. (reason or 'it doesn\'t combine') .. '.', now);
        end
    end
    if not state then
        if self.state_count >= MAX_STATES then self.states, self.state_count = {}, 0; end
        state = {};
        self.states[target], self.state_count = state, self.state_count + 1;
    end
    state.target, state.name, state.properties = target, observation.target_name or state.name, props;
    state.chain, state.tier, state.step, state.links, state.bursts = nil, 0, 0, 0, 0;
    state.start, state.duration, state.damage, state.absorbed, state.closer = now, chains.OPEN, nil, nil, nil;
    state.reason, state.reason_at = reason, reason and now or nil;
    state.route = { { skill = name, actor = observation.actor_name } };
end

-- An avatar's name as a key that leaves out how the client spells it.
local function avatar_key(name) return type(name) == 'string' and (name:gsub('[%s_]', '')):lower() or ''; end
local SMN = 15;

-- The weapon skills you have, the blue magic you have set, your avatar's blood pacts and your automaton's weapon skills,
-- read again every few seconds or when your job, your pet, your automaton's skill or your blue magic set changes. Blue
-- magic is the set the game sent (core/dispel.lua), or every spell you have learned until it has. An avatar has the
-- pacts up to its level, which is your Summoner level, main or support (src/map/utils/petutils.cpp :781-805), and the
-- game lists only the summoned avatar's (src/map/utils/charutils.cpp :3336-3368). Gear that raises an avatar's level
-- isn't counted. An automaton has its frame's weapon skills up to its skill, which the job extra page gives the same as
-- the server works it out (src/map/packets/s2c/0x044_extended_job_pup.cpp :69-80, src/map/utils/puppetutils.cpp
-- :782-814), and the same page gives its attachments, which can't change while it's out.
local OWN_EVERY = 5;
local function own_skills(self, now, snapshot)
    local blue_set, blue_version = require('core.dispel').blue_set();
    local avatar = avatar_key(snapshot.pet and snapshot.pet.name);
    local automaton = snapshot.pet and snapshot.pet.automaton;
    local frame = automaton and DATA.automaton[automaton.frame];
    local skill = frame and automaton.skills and automaton.skills[frame.ranged and 2 or 1];
    skill = skill and skill[1];
    local holds = false;
    if frame and automaton.attachments then
        for _, attachment in ipairs(automaton.attachments) do
            if DATA.automaton_holds[attachment] then holds = true; end
        end
    end
    local key = tostring(snapshot.job) .. '/' .. tostring(snapshot.sub_job) .. '/' .. tostring(snapshot.level) .. '/' .. avatar
        .. '/' .. tostring(blue_version) .. '/' .. tostring(frame and automaton.frame) .. '/' .. tostring(skill) .. '/' .. tostring(holds);
    if self.own and self.own_key == key and now - self.own_at < OWN_EVERY then return self.own; end
    local player = call(memory(), 'GetPlayer');
    local list = {};
    if player then
        for id, row in pairs(DATA.weaponskills) do
            if call(player, 'HasWeaponSkill', id) == true then list[#list + 1] = { source = 'weaponskill', id = id, properties = row.properties }; end
        end
        for id, props in pairs(DATA.blue) do
            if (not blue_set or blue_set[id - 0x200]) and call(player, 'HasSpell', id) == true then
                list[#list + 1] = { source = 'blue', id = id, properties = props };
            end
        end
        local level = call(player, 'GetMainJob') == SMN and call(player, 'GetMainJobLevel')
            or call(player, 'GetSubJob') == SMN and call(player, 'GetSubJobLevel') or nil;
        if avatar ~= '' and finite(level) then
            for id, row in pairs(DATA.pet_skills) do
                if avatar_key(row.avatar) == avatar and row.level <= level then
                    list[#list + 1] = { source = 'pet', id = id, properties = row.properties, timer = row.timer };
                end
            end
        end
    end
    if finite(skill) then
        for id, needs in pairs(frame.moves) do
            if skill >= needs then
                list[#list + 1] = { source = 'automaton', id = id, properties = DATA.mob_skills[id], needs = needs,
                    maneuver = DATA.automaton_maneuvers[id], holds = holds };
            end
        end
    end
    table.sort(list, function(a, b) return a.id < b.id; end);
    self.own, self.own_key, self.own_at = list, key, now;
    return list;
end
local function own_effect(snapshot, effect)
    for _, row in ipairs(snapshot.self_effects or {}) do
        if row.effect == effect then return true; end
    end
    return false;
end
-- The weapon skill your automaton will use, of those it has (TryTPMove, src/map/ai/controllers/automaton_controller.cpp
-- :1536-1650). With an attachment that makes it wait for a chain, like Inhibitor, it's the highest level one that
-- continues the chain. Without, it's the one that most of your maneuvers match, then the highest level, then the higher
-- id, whether or not it continues the chain. How far the mob is isn't counted.
local function automaton_pick(list, snapshot, state)
    local best, best_count, best_needs;
    for _, entry in ipairs(list) do
        if entry.source == 'automaton' then
            local count = 0;
            if entry.holds then
                count = combine(held(state), entry.properties) and 1 or nil;
            else
                for _, row in ipairs(snapshot.self_effects or {}) do
                    if row.effect == entry.maneuver then count = count + 1; end
                end
            end
            if count and (not best or count > best_count
                or count == best_count and (entry.needs > best_needs or entry.needs == best_needs and entry.id > best)) then
                best, best_count, best_needs = entry.id, count, entry.needs;
            end
        end
    end
    return best;
end
local CHAIN_AFFINITY, BURST_AFFINITY = 164, 165;
-- Whether an ability's recast is done: no slot of the client's recasts holds its timer with time left.
local function recast_done(timer)
    local recast = call(memory(), 'GetRecast');
    if not recast then return true; end
    for slot = 0, 30 do
        if call(recast, 'GetAbilityTimerId', slot) == timer then
            local left = call(recast, 'GetAbilityTimer', slot);
            return not finite(left) or left <= 0;
        end
    end
    return true;
end
local function member_tp(slot)
    local value = call(call(memory(), 'GetParty'), 'GetMemberTP', slot);
    return finite(value) and value or nil;
end

-- The order a continuation list goes in: the highest level first, then by name.
local function by_result(a, b)
    if a.level ~= b.level then return a.level > b.level; end
    return a.name < b.name;
end
-- The chain list's order, the newest first, and the burst spells': damage spells first, then by element, the longest
-- cast first. Made once, as a function that makes a closure can't have its calls recorded by the JIT.
local function newest_first(a, b) return a.open_at > b.open_at; end
-- Row index of one of the view's lists, from that list's pool: each row is a table kept from refresh to refresh and
-- filled again, so a refresh makes none once the lists have been as long.
local function row_of(pool, index)
    local row = pool[index];
    if not row then row = {}; pool[index] = row; end
    return row;
end
local function burst_order(a, b)
    if a.kind == 'damage' ~= (b.kind == 'damage') then return a.kind == 'damage'; end
    if a.element ~= b.element then return a.element < b.element; end
    return a.cast > b.cast;
end

-- What the chain on one mob looks like now, for the displays.
local function shape(self, state, now, out)
    out.target, out.name, out.tier, out.step, out.chain = state.target, state.name, state.tier, state.step, state.chain;
    out.properties, out.route, out.bursts, out.damage, out.absorbed = state.properties, state.route, state.bursts, state.damage, state.absorbed;
    local opens = state.start + chains.WAIT + chains.EARLY_MARGIN;
    local closes = state.start + state.duration - chains.LATE_MARGIN;
    out.wait = opens > now and opens - now or nil;
    out.go = closes > now and closes - now or nil;
    out.window = closes - opens;
    out.open_at, out.close_at, out.ends_at = opens, closes, state.start + state.duration;
    out.over = state.tier == 4 or closes <= opens;
    out.burst = state.tier > 0 and state.start + state.duration > now and state.start + state.duration - now or nil;
    out.reason = state.reason and now - (state.reason_at or 0) < 6 and state.reason or nil;
    return out;
end

local function continuation(state, entry, now, at)
    local made = combine(held(state), entry.properties);
    if not made then return nil; end
    at.result, at.level, at.name = made, level(made), entry.name or '';
    return at;
end

-- The view for the displays: view.chain is the chain on the mob you follow, view.list every chain, view.burst the burst
-- window, view.log the log, view.stats the counts.
function methods:refresh(now, settings, snapshot)
    local view = self.view or {};
    self.view = view;
    for id, state in pairs(self.states) do
        if now > state.start + state.duration + LINGER then self:forget(id); end
    end
    for actor, entry in pairs(self.readying) do
        if now - entry.at > 6 then self.readying[actor] = nil; end
    end
    if not snapshot or not snapshot.valid then view.chain, view.list = nil, nil; return view; end
    local config = settings.skillchain or {};
    -- The mob followed: your target, or with Battle target the mob your party is on when you target none.
    local target = snapshot.target and snapshot.target.id;
    local state = target and self.states[target];
    if not state and config.follow == 'battle' then
        local newest;
        for _, candidate in pairs(self.states) do
            if candidate.target >= 0x1000000 and (not newest or candidate.start > newest.start) then newest = candidate; end
        end
        state = newest;
    end
    view.chain = state and shape(self, state, now, view.chain_shape or {}) or nil;
    if state then view.chain_shape = view.chain; end
    local chain = view.chain;
    -- Your continuations, and the party's from what each was seen to use.
    local pools = self.pools or { yours = {}, party = {}, incoming = {}, on_players = {}, list = {} };
    self.pools = pools;
    view.yours, view.party, view.incoming, view.on_players = view.yours or {}, view.party or {}, view.incoming or {}, view.on_players or {};
    for index = #view.yours, 1, -1 do view.yours[index] = nil; end
    for index = #view.party, 1, -1 do view.party[index] = nil; end
    for index = #view.incoming, 1, -1 do view.incoming[index] = nil; end
    for index = #view.on_players, 1, -1 do view.on_players[index] = nil; end
    if chain and not chain.over and (config.show_yours or config.show_party or config.show_incoming) then
        local tp = member_tp(0);
        if config.show_yours then
            local affinity = own_effect(snapshot, CHAIN_AFFINITY);
            local pet_tp = snapshot.pet and snapshot.pet.tp;
            local own = own_skills(self, now, snapshot);
            local pick = automaton_pick(own, snapshot, state);
            for _, entry in ipairs(own) do
                if (entry.source ~= 'blue' or affinity) and (entry.source ~= 'automaton' or entry.id == pick) then
                    -- An automaton's moves go by their names alone in the display, where there is little room.
                    entry.name = chains.skill_name(entry.source == 'automaton' and 'mob' or entry.source, entry.id);
                    local row = continuation(state, entry, now, row_of(pools.yours, #view.yours + 1));
                    if row then
                        -- A blood pact waits on Blood Pact: Rage's recast, your automaton's weapon skill on its 1000 TP
                        -- and a weapon skill on yours.
                        if entry.source == 'pet' then row.ready = recast_done(entry.timer);
                        elseif entry.source == 'automaton' then row.ready = not finite(pet_tp) or pet_tp >= 1000;
                        else row.ready = entry.source == 'blue' or tp == nil or tp >= 1000; end
                        row.source, row.id = entry.source, entry.id;
                        view.yours[#view.yours + 1] = row;
                    end
                end
            end
            table.sort(view.yours, by_result);
        end
        if config.show_party then
            for _, member in ipairs(snapshot.party or {}) do
                if member.scope == 'party' and member.id ~= snapshot.id and (not member.zone or member.zone == snapshot.zone) then
                    local seen = self.learned[member.id];
                    if seen then
                        local member_points = member_tp(member.slot);
                        for id in pairs(seen) do
                            local row = DATA.weaponskills[id];
                            local result = row and combine(held(state), row.properties);
                            if result then
                                local at = row_of(pools.party, #view.party + 1);
                                at.who, at.id, at.name, at.result, at.level = member.name or 'Member', id, chains.skill_name('weaponskill', id), result, level(result);
                                at.tp, at.ready, at.source = member_points, member_points == nil or member_points >= 1000, 'weaponskill';
                                view.party[#view.party + 1] = at;
                            end
                        end
                    end
                    -- A pet's moves go once the member is in view without that pet. Another player's pet TP and recasts
                    -- aren't sent, so each counts as ready.
                    local pet = self.learned_pets[member.id];
                    if pet and client.pet_left(member.id, member.index, pet.pet) then
                        self.learned_pets[member.id], pet = nil, nil;
                    end
                    if pet then
                        for id, source in pairs(pet.moves) do
                            local row = source == 'pet' and DATA.pet_skills[id];
                            local props = row and row.properties or source == 'automaton' and DATA.mob_skills[id];
                            local result = props and combine(held(state), props);
                            if result then
                                local at = row_of(pools.party, #view.party + 1);
                                at.who, at.id, at.name, at.result, at.level = member.name or 'Member', id,
                                    chains.skill_name(source == 'automaton' and 'mob' or source, id), result, level(result);
                                at.tp, at.ready, at.source = nil, true, source;
                                view.party[#view.party + 1] = at;
                            end
                        end
                    end
                end
            end
            table.sort(view.party, by_result);
        end
    end
    -- What units are readying against the chain you follow: what it would make of it, or that it would start it over.
    if chain and config.show_incoming then
        for actor, entry in pairs(self.readying) do
            if not entry.spell and (entry.target == chain.target or entry.target == actor and actor >= 0x1000000) then
                local props, source = nil, nil;
                if actor < 0x1000000 then
                    local row = DATA.weaponskills[entry.id];
                    props, source = row and row.properties, 'weaponskill';
                elseif entry.pet then
                    local row = DATA.pet_skills[entry.id];
                    props, source = row and row.properties, 'pet';
                else
                    props, source = DATA.mob_skills[entry.id], 'mob';
                end
                if props then
                    local made, why = chains.predict(state, props, now);
                    local breaks = not made or why == 'early';
                    local at = row_of(pools.incoming, #view.incoming + 1);
                    at.who, at.name, at.result = entry.actor_name or 'Someone', chains.skill_name(source, entry.id), not breaks and made or nil;
                    at.breaks, at.why = breaks, breaks and (why == 'early' and 'too early' or REASONS[why]) or nil;
                    view.incoming[#view.incoming + 1] = at;
                end
            end
        end
    end
    -- A party mage casting a spell that would burst on the chain, for Hold your closer.
    view.hold = nil;
    if chain and config.show_hold and chain.burst then
        for actor, entry in pairs(self.readying) do
            local info = entry.spell and DATA.bursts[entry.id];
            if info and actor ~= snapshot.id and TYPES[chain.chain] then
                for _, element in ipairs(TYPES[chain.chain].elements) do
                    if element == info.element then view.hold = { who = entry.actor_name or 'Someone', spell = chains.skill_name('spell', entry.id) }; end
                end
            end
        end
    end
    -- Chains mobs are making on you and your party.
    if config.show_on_players then
        for id, other in pairs(self.states) do
            if id < 0x1000000 then
                local mine = id == snapshot.id;
                for _, member in ipairs(snapshot.party or {}) do if member.id == id then mine = true; break; end end
                if mine then view.on_players[#view.on_players + 1] = shape(self, other, now, row_of(pools.on_players, #view.on_players + 1)); end
            end
        end
    end
    -- Every mob with a chain, the newest first.
    view.list = view.list or {};
    for index = #view.list, 1, -1 do view.list[index] = nil; end
    if settings.chain_list and settings.chain_list.enabled then
        for id, other in pairs(self.states) do
            if id >= 0x1000000 then view.list[#view.list + 1] = shape(self, other, now, row_of(pools.list, #view.list + 1)); end
        end
        table.sort(view.list, newest_first);
    end
    -- The burst window on the chain you follow, and the spells you can burst with. Up to 105 spells are asked about, so
    -- the list is made once for each step of the chain, your job and whether Burst Affinity is on you. Only whether each
    -- fits the time left changes in between.
    local spells = view.spells or {};
    view.spells = spells;
    if chain and chain.burst and settings.burst and settings.burst.enabled and settings.burst.show_spells then
        local blue = own_effect(snapshot, BURST_AFFINITY) and true or false;
        local made = self.burst_spells;
        if not made or made.target ~= chain.target or made.open_at ~= chain.open_at or made.chain ~= chain.chain
            or made.blue ~= blue or made.job ~= snapshot.job then
            for index = #spells, 1, -1 do spells[index] = nil; end
            local player = call(memory(), 'GetPlayer');
            local elements = TYPES[chain.chain] and TYPES[chain.chain].elements or {};
            local on = {};
            for _, element in ipairs(elements) do on[element] = true; end
            if player then
                for id, info in pairs(DATA.bursts) do
                    if on[info.element] and (info.kind ~= 'blue' or blue) and call(player, 'HasSpell', id) == true then
                        spells[#spells + 1] = { id = id, name = chains.skill_name('spell', id), element = info.element, cast = info.cast,
                            kind = info.kind };
                    end
                end
                table.sort(spells, burst_order);
                -- Kept only once the game's spells could be read, so a list made before then is made again.
                made = made or {};
                made.target, made.open_at, made.chain, made.blue, made.job = chain.target, chain.open_at, chain.chain, blue, snapshot.job;
                self.burst_spells = made;
            end
        end
        for _, spell in ipairs(spells) do spell.fits = spell.cast <= chain.burst; end
    else
        for index = #spells, 1, -1 do spells[index] = nil; end
        self.burst_spells = nil;
    end
    view.log, view.stats, view.mismatch = self.log, self.stats, self.mismatch;
    -- The window alerts, once each for each step of the chain followed: the mob it is on and when its window opens.
    if chain and self.announce and config.enabled then
        local told_open = self.told_open_target == chain.target and self.told_open_at == chain.open_at;
        local told_closing = self.told_closing_target == chain.target and self.told_closing_at == chain.open_at;
        if config.alert_window and not chain.over and not chain.wait and chain.go and not told_open then
            self.told_open_target, self.told_open_at = chain.target, chain.open_at;
            self.announce('chain_open', 'Skillchain window open on ' .. (chain.name or 'the mob') .. '.', now);
        end
        if config.alert_closing and not chain.over and chain.go and chain.go <= 2 and not chain.wait and not told_closing then
            self.told_closing_target, self.told_closing_at = chain.target, chain.open_at;
            self.announce('chain_closing', 'Skillchain window closing on ' .. (chain.name or 'the mob') .. '.', now);
        end
    end
    return view;
end

-- The tooltip of the chain on a mob.
function chains.details(chain, now)
    if not chain then return nil; end
    local lines = {};
    if chain.tier > 0 then
        lines[#lines + 1] = chains.name(chain.chain) .. ', level ' .. chain.tier .. ', step ' .. chain.step .. ' on ' .. (chain.name or 'the mob') .. '.';
        local elements = {};
        for _, element in ipairs(TYPES[chain.chain].elements) do elements[#elements + 1] = chains.ELEMENTS[element]; end
        lines[#lines + 1] = 'Bursts: ' .. table.concat(elements, ', ') .. ', ' .. chains.bonus(chain.step) .. '% more damage and 100 more magic accuracy.';
        local multiplier = chains.multiplier(chain.tier, chain.step);
        if multiplier then lines[#lines + 1] = ('Its damage was %d%% of the closing hit, before resistance.'):format(math.floor(multiplier * 100 + 0.5)); end
    else
        local properties = {};
        for _, property in ipairs(chain.properties or {}) do properties[#properties + 1] = TYPES[property].name; end
        lines[#lines + 1] = 'Opened with ' .. table.concat(properties, ', ') .. ' on ' .. (chain.name or 'the mob') .. '.';
    end
    if chain.over then
        lines[#lines + 1] = chain.tier == 4 and 'Nothing chains after a level 4.' or 'The window is gone after this many steps.';
    else
        lines[#lines + 1] = ('The next step counts from %.1f s to %.1f s after the last, a second less for each chain.'):format(chains.WAIT,
            chain.ends_at - chain.open_at + chains.WAIT + chains.EARLY_MARGIN);
    end
    lines[#lines + 1] = 'A skill too early, or one that doesn\'t combine, starts a new chain and ends the burst window.';
    return table.concat(lines, '\n');
end

-- What Sample displays show: Burning Blade then Shoulder Tackle, a Fusion, read from made-up players. Every line
-- follows the rules: Savage Blade closes Fusion into Light, Swift Blade into Gravitation, and Raging Rush doesn't
-- combine with it. It runs over 9 seconds, the window of a first step, and starts again.
function chains.samples(now)
    local sample = chains.sample or {};
    chains.sample = sample;
    local state = sample.state or { target = 0x1000001, name = 'Sample Mob', tier = 2, step = 1, chain = 11, bursts = 1,
        damage = 412, duration = 9, links = 1,
        route = { { skill = 'Burning Blade', actor = 'Aster' }, { skill = 'Shoulder Tackle', actor = 'Cinder', chain = 11, damage = 412 } } };
    sample.state, state.start = state, now - (now % 9);
    sample.chain = shape(nil, state, now, sample.chain or {});
    sample.yours = sample.yours or { { source = 'weaponskill', id = 42, name = 'Savage Blade', result = 13, level = 3, ready = true },
        { source = 'weaponskill', id = 41, name = 'Swift Blade', result = 9, level = 2, ready = false } };
    sample.party = sample.party or { { who = 'Aster', id = 42, name = 'Savage Blade', result = 13, level = 3, ready = true, tp = 1200, source = 'weaponskill' } };
    sample.incoming = sample.incoming or { { who = 'Bramble', name = 'Raging Rush', breaks = true, why = 'doesn\'t combine' } };
    sample.spells = sample.spells or { { id = 146, name = 'Fire III', element = 1, cast = 6, fits = true, kind = 'damage' },
        { id = 29, name = 'Banish II', element = 7, cast = 3.75, fits = true, kind = 'damage' } };
    sample.on_players = sample.on_players or {};
    -- A second mob with a chain of its own, for the list and Skillchain's other mobs.
    local crab = sample.crab or { target = 0x1000002, name = 'Sample Crab', tier = 1, step = 1, chain = 4, bursts = 0, duration = 9, links = 1,
        route = { { skill = 'Fast Blade', actor = 'Aster' }, { skill = 'Vorpal Blade', actor = 'Cinder', chain = 4 } } };
    sample.crab, crab.start = crab, now - ((now + 4) % 9);
    sample.list = sample.list or {};
    sample.list[1] = sample.chain;
    sample.list[2] = shape(nil, crab, now, sample.list[2] or {});
    sample.log = sample.log or { { kind = 'chain', actor = 'Cinder', skill = 'Shoulder Tackle', chain = 11, step = 1, damage = 412, target = 'Sample Mob',
            source = 'weaponskill', id = 2 },
        { kind = 'burst', actor = 'Aster', spell = 146, category = 4, amount = 880, target = 'Sample Mob', step = 1 },
        { kind = 'reset', actor = 'Bramble', skill = 'Raging Rush', reason = 'too early (1.8 s)', target = 'Sample Mob', source = 'weaponskill', id = 86 } };
    sample.log[1].at, sample.log[2].at, sample.log[3].at = now - 2, now - 4, now - 12;
    sample.stats = sample.stats or { chains = { 3, 2, 1, 0 }, damage = 2400, bursts = 4, windows = 6, resets = 1, best = 980 };
    return sample;
end

return chains;
