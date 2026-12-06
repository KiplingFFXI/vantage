-- The Ranged display (settings.ranged). While you have a ranged weapon or throwing ammo on and a monster targeted, it
-- shows how far you are from it, on a bar marked with your sweet spot, and what being too close or too far costs. It
-- can add the sweet spot's numbers, your ammo, your aim, how your last shot landed, how many of your shots at the target
-- landed, the TP a hit gives, whether you face the target and Sharpshot. With its ticks on, it also measures any target
-- with no ranged weapon needed, and says whether a 20 yalm spell reaches it. It reads your gear, your race and level, the target's size and both places from the
-- client, and your aim and shots from what the game sent (core/observer.lua); it sends nothing. ui/ranged_display.lua
-- draws it, and reads where you stand every frame (read), so the bar moves as you do.
--
-- Phoenix at revision 9785020970 (data/ranged.lua holds what it exports):
-- - A shot reaches 25 yalms, measured from center to center with height counted (src/map/entities/battle_entity.cpp
--   :583-586, src/map/ai/states/range_state.cpp :66 and :187, src/common/utils.h :90-101).
-- - The sweet spot is the weapon's own window plus your hitbox and the target's (scripts/combat/ranged_utilities.lua
--   :13-63). The window goes by the ranged slot's skill and sub skill, or by the weapon itself for Yoichinoyumi, and a
--   throwing weapon or ammo alone has the throwing one. A player's hitbox is 0.3 for a Tarutaru, 0.8 for a Galka and
--   0.4 for anyone else (src/map/utils/charutils.cpp :1247-1262).
-- - Closer than the sweet spot takes up to 25% of the rank C skill cap at your level off your ranged attack, and past it
--   up to 20% at 25 yalms, rounded up (ranged_utilities.lua :65-93). Past it also takes up to half your level off your
--   accuracy, rounded down, unless Sharpshot is on (:95-119). A hit with no attack loss pummels, one that loses 15
--   or less hits squarely, and the rest hit plainly. A critical hit says so whatever it lost
--   (battle_entity.cpp :3336-3363). A Barrage or Sange hit says so in their place (:3466-3471). A shot with more than
--   one arrow tries each in turn and stops at the first miss, and it reads as landed when any arrow did, so its message
--   tells only how its first arrow went (:3251-3300 and :3342-3370).
-- - The aim is the ranged weapon's delay, or the throwing ammo's with none, times 1000 / 120 ms, less Snapshot and the
--   like (battle_entity.cpp :588-617, range_state.cpp :75-123). Standing more than 0.3 yalms along the ground from where
--   the aim began when it ends stops the shot (range_state.cpp :160-165 and :315-325).
-- - You must face the target to within 45 degrees each way when you start a shot (range_state.cpp :61-64 and
--   :275-279, src/common/utils.cpp :131-146). Turning away while you aim doesn't stop it (range_state.cpp :160 and :175).
-- - A throwing weapon in the ranged slot uses no ammo (battle_entity.cpp :3202-3205).
-- - A hit gives TP by the weapon's and ammo's delay together, or the throwing weapon's or ammo's alone
--   (src/map/utils/battleutils.cpp :1810-1838), by the era formula (modules/era/lua/combat/basic/tp.lua :11-27). That
--   module runs while the content restriction is on and Seekers of Adoulin is off, as Phoenix's live settings have it.
--   Store TP isn't counted.
-- - Scavenge, as Phoenix's era module runs it (modules/era/lua/globals/job_utils/ranger.lua :67-143): in a zone with no
--   list it finds nothing and keeps no spot. Otherwise it keeps where you stand, X and Z floored to whole yalms, until
--   you zone, and finds nothing when the last spot is 2 yalms or less from this one along the ground. That check is
--   skipped when the last spot's X is 0 or less. It never refuses when the last spot's Z is below 0 either: the spot is
--   kept in local variables, which hold a whole number from 0 up (src/map/lua/lua_base_entity.h :98-99), so a Z below 0
--   wraps to a huge one that no spot is near. Then it finds something at 25% plus your gear's Scavenge bonus, one
--   pick from the zone's four items and one of its supplies. A full inventory stops it being used
--   (scripts/globals/job_utils/ranger.lua :72-78). It is Ranger's at level 10 (sql/abilities.sql).
-- - A spell reaches its range plus the target's hitbox and the caster's, center to center with height counted
--   (src/map/ai/states/magic_state.cpp :425 and :435). Cure, Raise and most other spells have a range of 20
--   (sql/spell_list.sql :170 and :181, spell_range 200 read in tenths at src/map/spell.cpp :536). Ninjutsu has 16
--   (:489) and some blue magic less, which the casting range doesn't fit. A player's hitbox goes by race, as above, and
--   anything else's is its model's.
local ranged = {};
local DATA = require('data.ranged');
local numbers = require('ui.numbers');
local call, resource_name = require('core.guard').call, require('core.guard').resource_name;
local bit = require('bit');
local finite = numbers.finite;
local floor, ceil, abs, sqrt, atan2, pi, max, min = math.floor, math.ceil, math.abs, math.sqrt, math.atan2, math.pi, math.max, math.min;

ranged.RANGE = DATA.range;
-- The attack loss a squarely hit stays within, and how far a shot may move along the ground while aiming.
ranged.SQUARELY = 15;
local MOVE = 0.3;
-- Each race's hitbox, by race id: 5 and 6 are Tarutaru, 8 Galka.
local SIZES = { [5] = 0.3, [6] = 0.3, [8] = 0.8 };
local SIZE = 0.4;
local CAST = 20;
local SHARPSHOT = 72;
local ARCHERY, MARKSMANSHIP, THROWING = 25, 26, 27;
local RANGED_SLOT, AMMO_SLOT = 2, 3;
local SCAVENGE, RANGER, SCAVENGE_LEVEL = DATA.scavenge, 11, 10;
ranged.SCAVENGE_TICKS = { 'scavenge_move', 'scavenge_chance', 'scavenge_finds', 'scavenge_full' };
-- The display's least width, for its tidy, its Width row and its drag.
ranged.MIN_WIDTH = 220;

function ranged.make()
    return { enabled = false, preview = false, x = 760, y = 560, width = 340, height = 0, locked = true, show_heading = true,
        show_distance = true, show_loss = false, show_window = false, show_ammo = false, show_ammo_name = false, ammo_warn = 12, show_aim = false,
        show_last = false, show_count = false, show_tp = false, show_facing = false, show_sharpshot = false, hide_no_target = true, compact = false,
        any_target = false, show_cast = false, scavenge_move = false, scavenge_chance = false, scavenge_finds = false, scavenge_full = false,
        good_color = { 0.42, 0.86, 0.48, 1 }, close_color = { 0.95, 0.82, 0.35, 1 }, far_color = { 0.9, 0.38, 0.36, 1 } };
end

local table_of, number, rgba = numbers.table_of, numbers.clamp_round, numbers.rgba;
local SWITCHES = { 'enabled', 'locked', 'show_heading', 'show_distance', 'show_loss', 'show_window', 'show_ammo', 'show_ammo_name', 'show_aim',
    'show_last', 'show_count', 'show_tp', 'show_facing', 'show_sharpshot', 'hide_no_target', 'compact', 'any_target', 'show_cast',
    'scavenge_move', 'scavenge_chance', 'scavenge_finds', 'scavenge_full' };
ranged.COLORS = { 'good_color', 'close_color', 'far_color' };

-- Keys this doesn't know are kept, as the rest of the settings keep them.
function ranged.tidy(value)
    value = table_of(value);
    local fresh = ranged.make();
    for _, key in ipairs(SWITCHES) do
        if type(value[key]) ~= 'boolean' then value[key] = fresh[key]; end
    end
    value.x = number(value.x, 0, 16000, fresh.x);
    value.y = number(value.y, 0, 16000, fresh.y);
    value.width = number(value.width, ranged.MIN_WIDTH, 1400, fresh.width);
    value.height = number(value.height, 0, 16000, 0);
    if value.height > 0 then value.height = max(60, value.height); end
    value.ammo_warn = number(value.ammo_warn, 0, 99, fresh.ammo_warn);
    for _, key in ipairs(ranged.COLORS) do value[key] = rgba(value[key], fresh[key], nil, true); end
    -- The samples show in the display, so they are kept only while it is on.
    value.preview = value.preview == true and value.enabled;
    return value;
end

-- The weapon kind's name, by skill and sub skill, as ranged_utilities.lua picks its window.
local KINDS = { [ARCHERY] = { [4] = 'longbow', [0] = 'shortbow' }, [MARKSMANSHIP] = { [0] = 'crossbow', [1] = 'gun', [2] = 'cannon' } };
ranged.NAMES = { longbow = 'Longbow', shortbow = 'Shortbow', crossbow = 'Crossbow', gun = 'Gun', cannon = 'Cannon', throwing = 'Throwing' };

-- What a ranged slot item and an ammo slot item, by id (nil for an empty slot), let you shoot: nil when they can't, or
-- the weapon kind, the window's start and end, the aim's delay, the delay a hit's TP goes by and whether it uses
-- ammo.
-- A bow or gun needs ammo in the ammo slot; an empty ranged slot needs throwing ammo (range_state.cpp :232-272).
function ranged.gear(ranged_id, ammo_id, out)
    local weapon, ammo = ranged_id and DATA.weapons[ranged_id], ammo_id and DATA.weapons[ammo_id];
    if ranged_id and not weapon then return nil; end
    local skill = weapon and weapon[1] or ammo and ammo[1];
    if skill == ARCHERY or skill == MARKSMANSHIP then
        if not weapon or not ammo then return nil; end
    elseif skill ~= THROWING then
        return nil;
    end
    local kind = weapon and KINDS[weapon[1]] and KINDS[weapon[1]][weapon[2]] or 'throwing';
    local window = ranged_id and DATA.items[ranged_id] or DATA.windows[kind];
    out = out or {};
    out.kind, out.start, out.finish, out.uses_ammo = kind, window[1], window[2], not (weapon and weapon[1] == THROWING);
    -- The aim goes by the ranged slot's delay when it has damage, else the ammo's (battle_entity.cpp :588-606).
    out.aim_delay = weapon and weapon[4] ~= 0 and weapon[3] or ammo and ammo[4] ~= 0 and ammo[3] or 0;
    -- A hit's TP: a throwing weapon alone, a bow or gun with its ammo, or the throwing ammo alone.
    if weapon and weapon[1] == THROWING then out.tp_delay = weapon[3];
    elseif weapon then out.tp_delay = weapon[3] + ammo[3];
    else out.tp_delay = ammo[3]; end
    return out;
end

-- The TP a hit gives by delay, in the game's 0 to 3000 scale (modules/era/lua/combat/basic/tp.lua :11-27).
function ranged.tp(delay)
    local value;
    if delay > 530 then value = 145 + (delay - 530) * 35 / 470;
    elseif delay > 480 then value = 130 + (delay - 480) * 15 / 50;
    elseif delay > 450 then value = 115 + (delay - 450) * 15 / 30;
    elseif delay > 180 then value = 50 + (delay - 180) * 65 / 270;
    else value = 50 + (delay - 180) * 15 / 180; end
    return floor(value);
end

local function cap(level)
    level = finite(level) and floor(level) or 1;
    return DATA.caps[max(1, min(level, 99))] or DATA.caps[75];
end

-- What a distance costs: the ranged attack and the accuracy lost, between a sweet spot of start to finish yalms (both
-- hitboxes in), at your level, with Sharpshot on or not.
function ranged.loss(distance, start, finish, level, sharpshot)
    local percent;
    if distance < start then percent = -DATA.inner + DATA.inner * (distance / start);
    elseif distance <= finish then percent = 0;
    else percent = DATA.outer * (distance - finish) / (ranged.RANGE - finish); end
    local attack = abs(ceil(percent / 100 * cap(level)));
    local accuracy = 0;
    if distance > finish and not sharpshot then
        accuracy = abs(floor((distance - finish) / (ranged.RANGE - finish) * ((finite(level) and level or 1) / 2)));
    end
    return attack, accuracy;
end

-- The edges of the bands on the bar, for a sweet spot of start to finish yalms at a level: where a hit starts to hit
-- squarely, where it pummels from and to, and where it stops hitting squarely. The loss is rounded, so the pummel band
-- reaches a little closer than start. Solved from ranged.loss.
function ranged.edges(start, finish, level, out)
    local whole = DATA.inner * cap(level) / 100;
    out = out or {};
    out.near_square = max(0, start * (1 - (ranged.SQUARELY + 1) / whole));
    out.near = max(0, start * (1 - 1 / whole));
    out.far = finish;
    out.far_square = min(ranged.RANGE, finish + ranged.SQUARELY * 100 * (ranged.RANGE - finish) / (DATA.outer * cap(level)));
    return out;
end

-- How a shot's message reads, for Last shot.
local RESULTS = { [577] = 'Pummels', [576] = 'Squarely', [352] = 'Hit', [353] = 'Critical hit', [354] = 'Miss', [31] = 'Shadows took it',
    [157] = 'Barrage hit', [77] = 'Sange hit', [382] = 'Absorbed' };
-- The messages a shot's count takes: every one that landed, and a miss. Shadows and a stopped aim aren't counted.
local LANDED = { [577] = true, [576] = true, [352] = true, [353] = true, [157] = true, [77] = true, [382] = true };
local MISS = 354;

local methods = {};
methods.__index = methods;

function ranged.new()
    return setmetatable({ state = { gear = {} }, frame = {}, aim = nil, last = nil, longest = nil, count = nil }, methods);
end

function methods:clear()
    self.aim, self.last, self.longest, self.aim_gear, self.spot, self.count = nil, nil, nil, nil, nil, nil;
end

local function position(entities, index)
    local x, y, z = call(entities, 'GetLocalPositionX', index), call(entities, 'GetLocalPositionY', index),
        call(entities, 'GetLocalPositionZ', index);
    if finite(x) and finite(y) and finite(z) then return x, y, z; end
end

local function entity_index(value) return finite(value) and value > 0 and value <= 0x8FF; end

-- Your aim beginning or stopped, or your shot going off. A finished aim's length is kept, the longest since you last
-- changed your ranged weapon or ammo, so the next aim's countdown goes by what Snapshot and the like left of it. Rapid
-- Shot only makes one shorter, so the longest isn't one it cut. snapshot is the game's state now, for a Scavenge seen
-- while the display is off and its own state isn't refreshed.
function methods:observe(observation, now, snapshot)
    if observation.kind == 'ranged_start' then
        if observation.stopped then
            if self.aim then self.last = 'Stopped'; end
            self.aim = nil;
        else
            self.aim = { started = now };
        end
    elseif observation.kind == 'ranged_shot' then
        local aim = self.aim;
        if aim and now - aim.started < 30 then
            local took = now - aim.started;
            if self.aim_gear == self.state.gear_key then self.longest = max(self.longest or 0, took);
            else self.longest, self.aim_gear = took, self.state.gear_key; end
        end
        self.aim = nil;
        self.last = RESULTS[observation.message] or 'Hit';
        -- The count on the monster this shot was at, started over when it was at another, or at this one after it was
        -- seen dead or gone.
        local message, target = observation.message, observation.target;
        if (LANDED[message] or message == MISS) and target then
            local count = self.count;
            if not count or count.target ~= target or count.ended then
                count = { target = target, hits = 0, shots = 0 };
                self.count = count;
            end
            count.shots = count.shots + 1;
            if message ~= MISS then count.hits = count.hits + 1; end
        end
    elseif observation.kind == 'scavenge' then
        -- The spot the server keeps: X and Y here run along the ground, as its X and Z. It is kept with the display and
        -- the Scavenge ticks off too, so one turned on after a Scavenge knows it.
        local state = self.state;
        local zone, own = state.zone, state.own_index;
        if snapshot then
            local entity = snapshot.entities and snapshot.entities[snapshot.id];
            zone, own = snapshot.zone, entity and entity.index;
        end
        local x, y;
        if SCAVENGE.zones[zone or 0] and entity_index(own) then
            x, y = position(call(call(AshitaCore, 'GetMemoryManager'), 'GetEntity'), own);
        end
        self.spot = x and { x = floor(x), y = floor(y), zone = zone } or nil;
    end
end

-- An item's name from your game, or nil.
local function item_name(id)
    return id and resource_name(call(call(AshitaCore, 'GetResourceManager'), 'GetItemById', id), 60) or nil;
end

local function item_in(inventory, slot)
    local equipped = call(inventory, 'GetEquippedItem', slot);
    local index = equipped and equipped.Index;
    if not finite(index) or index == 0 then return nil, 0; end
    local item = call(inventory, 'GetContainerItem', bit.rshift(index, 8), bit.band(index, 0xFF));
    local id, count = item and item.Id, item and item.Count;
    if not finite(id) or id <= 0 then return nil, 0; end
    return id, finite(count) and count or 0;
end

-- At each refresh: your gear, level, race and Sharpshot, your target if it's a monster, and any target while a tick
-- measures it. The state is kept and refilled, and read reads it each frame. Returns the watch, for the display to read.
function methods:refresh(now, settings, snapshot)
    local state = self.state;
    local inventory = call(call(AshitaCore, 'GetMemoryManager'), 'GetInventory');
    local ranged_id = item_in(inventory, RANGED_SLOT);
    local ammo_id, count = item_in(inventory, AMMO_SLOT);
    state.ammo = count;
    -- The ammo's name is looked up again only when the ammo changes, or when the game had none for it.
    if ammo_id ~= state.ammo_id or not state.ammo_name then state.ammo_id, state.ammo_name = ammo_id, item_name(ammo_id); end
    state.can = ranged.gear(ranged_id, ammo_id, state.gear) ~= nil;
    state.gear_key = (ranged_id or 0) * 65536 + (ammo_id or 0);
    if self.aim_gear and self.aim_gear ~= state.gear_key then self.longest, self.aim_gear = nil, nil; end
    state.level = snapshot and finite(snapshot.level) and snapshot.level or 1;
    state.sharpshot = false;
    for _, row in ipairs(snapshot and snapshot.self_effects or {}) do
        if row.effect == SHARPSHOT then state.sharpshot = true; break; end
    end
    local own = snapshot and snapshot.entities and snapshot.entities[snapshot.id];
    local target = snapshot and snapshot.target;
    state.own_index = own and own.index or nil;
    state.target_id = target and target.kind == 'monster' and target.id or nil;
    state.target_index = state.target_id and target.index or nil;
    local config = settings and settings.ranged;
    state.any = type(config) == 'table' and config.any_target == true;
    state.cast = type(config) == 'table' and config.show_cast == true;
    state.near_id = (state.any or state.cast) and target and target.id or nil;
    state.near_index = state.near_id and target.index or nil;
    -- The hit count stays on its monster's corpse and ends with it: the next shot at it starts over, and the count goes
    -- once the monster is seen back up. Another in its place ends it too, and one out of your spawn list leaves its
    -- place empty and keeps it. A monster's place in the entity list is its id's low 12 bits, so this works for one
    -- you shot at without targeting it.
    local counted = self.count;
    local index = counted and counted.target >= 0x1000000 and counted.target % 0x1000;
    local entities = index and entity_index(index) and call(call(AshitaCore, 'GetMemoryManager'), 'GetEntity');
    if entities then
        local id = call(entities, 'GetServerId', index);
        if id == counted.target then
            if call(entities, 'GetHPPercent', index) == 0 then counted.ended = true;
            elseif counted.ended then self.count = nil; end
        elseif finite(id) and id ~= 0 then
            counted.ended = true;
        end
    end
    self:scavenge(settings and settings.ranged, snapshot, inventory);
    return self;
end

-- The zone's Scavenge items into list, each with its share of what a find gives. Returns whether the game had no name
-- for one.
local function fill_finds(list, zone)
    local missing, at = false, 0;
    local item_share = 1 / (#zone.items + 1);
    for group = 1, 2 do
        local ids = group == 1 and zone.items or zone.supplies;
        local share = group == 1 and item_share or item_share / #ids;
        for _, id in ipairs(ids) do
            at = at + 1;
            local name = item_name(id);
            missing = missing or name == nil;
            list[at] = list[at] or {};
            list[at].name, list[at].share = name or ('Item ' .. id), share;
        end
    end
    for index = at + 1, #list do list[index] = nil; end
    return missing;
end

-- Whether you have Scavenge, and with a Scavenge tick on: your chance, whether your inventory is full and what this
-- zone gives. A zone change drops the spot the server kept.
function methods:scavenge(config, snapshot, inventory)
    local state = self.state;
    local sub_level = snapshot and snapshot.sub_level;
    state.zone = snapshot and snapshot.zone or nil;
    if self.spot and self.spot.zone ~= state.zone then self.spot = nil; end
    local has = snapshot and (snapshot.job == RANGER and state.level >= SCAVENGE_LEVEL
        or snapshot.sub_job == RANGER and finite(sub_level) and sub_level >= SCAVENGE_LEVEL);
    local wanted = false;
    if has and type(config) == 'table' then
        for _, key in ipairs(ranged.SCAVENGE_TICKS) do wanted = wanted or config[key] == true; end
    end
    state.scavenge = wanted;
    if not wanted then return; end
    local bonus = 0;
    for slot = 0, 15 do
        local id = item_in(inventory, slot);
        bonus = bonus + (id and SCAVENGE.gear[id] or 0);
    end
    state.scavenge_chance = min(100, SCAVENGE.chance + bonus);
    local count, most = call(inventory, 'GetContainerCount', 0), call(inventory, 'GetContainerCountMax', 0);
    state.bag_full = finite(count) and finite(most) and most > 0 and count >= most;
    -- The zone's names are looked up once a zone, and again while the game had none for one.
    if state.finds_zone ~= state.zone or state.finds_missing then
        local zone = SCAVENGE.zones[state.zone or 0];
        state.finds_zone, state.finds_missing = state.zone, false;
        state.finds_list = state.finds_list or {};
        state.finds = zone and state.finds_list or false;
        if zone then state.finds_missing = fill_finds(state.finds_list, zone); end
    end
end

-- Any target's distance this frame, with Show the distance without a ranged weapon or the casting range on:
-- frame.near (nil with no target in view) and frame.cast_out (yalms past a 20 yalm spell's reach, 0 or less in it, nil
-- with the casting range off).
function methods:read_near(frame)
    local state = self.state;
    frame.near, frame.cast_out = nil, nil;
    local own, at = state.own_index, state.near_index;
    if not (state.near_id and entity_index(own) and entity_index(at)) then return; end
    local entities = call(call(AshitaCore, 'GetMemoryManager'), 'GetEntity');
    if call(entities, 'GetServerId', at) ~= state.near_id then return; end
    local x, y, z = position(entities, own);
    local tx, ty, tz = position(entities, at);
    if not (x and tx) then return; end
    local dx, dy, dz = tx - x, ty - y, tz - z;
    frame.near = sqrt(dx * dx + dy * dy + dz * dz);
    if not state.cast then return; end
    local size;
    if state.near_id < 0x1000000 then size = SIZES[call(entities, 'GetRace', at) or 0] or SIZE;
    else
        size = call(entities, 'GetModelHitboxSize', at);
        size = finite(size) and size >= 0 and size or 0;
    end
    frame.cast_out = frame.near - (CAST + (SIZES[call(entities, 'GetRace', own) or 0] or SIZE) + size);
end

-- Where you stand against your target this frame, from the state a refresh made: frame.shown says you can shoot,
-- frame.distance (nil with no target in view), frame.start and frame.finish (the sweet spot, hitboxes in), frame.attack and frame.accuracy (what the distance costs), frame.band ('pummel', 'squarely', 'plain' or 'out'),
-- frame.facing, the aim and frame.ammo (nil for a throwing weapon, which uses none). The frame table is the watch's own, refilled each time.
function methods:read(now)
    local state, frame = self.state, self.frame;
    frame.shown, frame.distance, frame.facing, frame.moved = state.can, nil, nil, nil;
    frame.attack, frame.accuracy, frame.band = nil, nil, nil;
    self:read_scavenge(frame);
    self:read_near(frame);
    if not state.can then return frame; end
    local gear = state.gear;
    -- A throwing weapon in the ranged slot has no ammo count to show.
    frame.kind, frame.ammo, frame.level, frame.sharpshot = gear.kind, gear.uses_ammo and state.ammo or nil, state.level, state.sharpshot;
    frame.ammo_name = gear.uses_ammo and state.ammo_name or nil;
    frame.tp = ranged.tp(gear.tp_delay);
    -- An aim that never ended, as one the game cut with no word, is dropped once it's well past its time.
    local estimate = self.longest or gear.aim_delay / 120;
    if self.aim and now - self.aim.started > estimate + 5 then self.aim = nil; end
    frame.aim_time, frame.aiming = estimate, self.aim ~= nil;
    frame.aim_left = self.aim and max(0, estimate - (now - self.aim.started)) or nil;
    frame.last = self.last;
    local count = self.count;
    if count and count.target == state.target_id then frame.hits, frame.shots = count.hits, count.shots;
    else frame.hits, frame.shots = nil, nil; end
    local entities = call(call(AshitaCore, 'GetMemoryManager'), 'GetEntity');
    local own, at = state.own_index, state.target_index;
    local own_size = SIZES[entity_index(own) and call(entities, 'GetRace', own) or 0] or SIZE;
    local x, y, z;
    if entity_index(own) then x, y, z = position(entities, own); end
    -- Where you stood as the aim began, to tell how far you've moved since.
    if self.aim and x then
        if not self.aim.x then self.aim.x, self.aim.y = x, y; end
        local dx, dy = x - self.aim.x, y - self.aim.y;
        frame.moved = sqrt(dx * dx + dy * dy) > MOVE;
    end
    frame.start, frame.finish, frame.base_start, frame.base_finish = nil, nil, gear.start, gear.finish;
    if not (x and entity_index(at) and call(entities, 'GetServerId', at) == state.target_id) then return frame; end
    local tx, ty, tz = position(entities, at);
    if not tx then return frame; end
    local size = call(entities, 'GetModelHitboxSize', at);
    size = finite(size) and size >= 0 and size or 0;
    frame.start, frame.finish = gear.start + own_size + size, gear.finish + own_size + size;
    -- X and Y run along the ground and Z is the height (core/overhead.lua world_point).
    local dx, dy, dz = tx - x, ty - y, tz - z;
    local distance = sqrt(dx * dx + dy * dy + dz * dz);
    frame.distance = distance;
    frame.attack, frame.accuracy = ranged.loss(distance, frame.start, frame.finish, state.level, state.sharpshot);
    if distance > ranged.RANGE then frame.band = 'out';
    elseif frame.attack == 0 then frame.band = 'pummel';
    elseif frame.attack <= ranged.SQUARELY then frame.band = 'squarely';
    else frame.band = 'plain'; end
    -- The way you face, 0 east and turning clockwise as the server's rotation, against the way to the target.
    local yaw = call(entities, 'GetLocalPositionYaw', own);
    if finite(yaw) and (dx ~= 0 or dy ~= 0) then
        local off = (-atan2(dy, dx) - yaw) % (2 * pi);
        frame.facing = min(off, 2 * pi - off) < pi / 4;
    end
    return frame;
end

-- Scavenge this frame, with a Scavenge tick on and the ability yours: frame.scavenge, frame.finds (the zone's items, each
-- with its share of what a find gives, or false with none here), frame.scavenge_chance, frame.bag_full and
-- frame.scavenge_left (nil when this spot is far enough from the last one, else about how far is left to move).
function methods:read_scavenge(frame)
    local state = self.state;
    frame.scavenge, frame.scavenge_left = state.scavenge, nil;
    if not state.scavenge then return; end
    frame.finds, frame.scavenge_chance, frame.bag_full = state.finds, state.scavenge_chance, state.bag_full;
    local spot = self.spot;
    if not (state.finds and spot and spot.x > 0 and spot.y >= 0 and entity_index(state.own_index)) then return; end
    local x, y = position(call(call(AshitaCore, 'GetMemoryManager'), 'GetEntity'), state.own_index);
    if not x then return; end
    local dx, dy = floor(x) - spot.x, floor(y) - spot.y;
    if dx * dx + dy * dy > SCAVENGE.move * SCAVENGE.move then return; end
    -- To the far edge of the yalm past the limit, from the middle of the last spot's yalm.
    dx, dy = x - spot.x - 0.5, y - spot.y - 0.5;
    frame.scavenge_left = max(0.1, SCAVENGE.move + 0.5 - sqrt(dx * dx + dy * dy));
end

-- What Sample displays shows: a level 75 Hume with a longbow and arrows, 9.2 yalms from a monster with a hitbox of 1.2,
-- aiming.
local sample = {};
function ranged.sample(now)
    local gear = ranged.gear(17160, 17318, sample.gear or {});
    sample.gear = gear;
    sample.shown, sample.kind, sample.ammo, sample.level, sample.sharpshot = true, gear.kind, 87, 75, false;
    -- Looked up once a name is found, as a draw makes nothing.
    sample.ammo_name = sample.ammo_name or item_name(17318);
    sample.start, sample.finish = gear.start + SIZE + 1.2, gear.finish + SIZE + 1.2;
    sample.base_start, sample.base_finish = gear.start, gear.finish;
    sample.distance = 9.2 + 0.6 * math.sin(now / 2);
    sample.attack, sample.accuracy = ranged.loss(sample.distance, sample.start, sample.finish, 75, false);
    sample.band = sample.attack == 0 and 'pummel' or sample.attack <= ranged.SQUARELY and 'squarely' or 'plain';
    sample.facing, sample.moved, sample.tp = true, false, ranged.tp(gear.tp_delay);
    local cycle = now % 6;
    sample.aim_time, sample.aiming, sample.aim_left = 4.5, cycle < 4.5, cycle < 4.5 and 4.5 - cycle or nil;
    sample.last = 'Pummels';
    sample.hits, sample.shots = 14, 16;
    sample.near, sample.cast_out = sample.distance, sample.distance - (CAST + SIZE + 1.2);
    -- Scavenge as a Ranger with Hunter's Socks in West Ronfaure, 1.4 yalms short of the next spot, inventory full.
    sample.scavenge, sample.scavenge_chance, sample.bag_full, sample.scavenge_left = true, SCAVENGE.chance + SCAVENGE.gear[14099], true, 1.4;
    if not sample.finds or sample.finds_missing then
        sample.finds = sample.finds or {};
        sample.finds_missing = fill_finds(sample.finds, SCAVENGE.zones[100]);
    end
    return sample;
end

return ranged;
