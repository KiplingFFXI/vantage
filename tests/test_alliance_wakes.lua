-- What wakes an alliance member Vantage shows asleep. The game lists effects for your own party only, so Vantage follows
-- an alliance member's itself, and Phoenix ends their sleep with no word to anyone but its caster. A heal Phoenix pairs
-- with a wake-up takes it off (target:wakeUp(), as in spells/white/cure.lua :101), Nightmare too, on a mob as well. So
-- does a hit, as on a mob, their own next action, and a damage over time's tick 3 seconds after both are on
-- (status_effect_container.cpp :2042-2058). Benediction takes their ailments off as silently. Your party still goes by
-- its listing. Real 0x028s through observer.read and the tracker.
local observer, tracker = require('core.observer'), require('core.tracker');
local SELF, PARTY, ALLI, ALLI2, MOB, SHEEP, AVATAR, WYVERN = 1001, 1002, 1003, 1004, 0x1000123, 0x1000124, 0x1000802, 0x1000803;
local CRAB, PUPPET = 0x1000804, 0x1000805;
local SLEEP, POISON, PARALYSIS, STONESKIN, DROWN, BIO = 2, 3, 4, 37, 133, 135;
local party = { id = PARTY, name = 'Fennel', scope = 'party', valid = true, zone = 102, hpp = 100, revision = 1, effects = {} };
local snapshot = { valid = true, id = SELF, name = 'Tester', zone = 102, job = 3, level = 75, self_known = true, self_revision = 1,
    self_timer_revision = 1, self_effects = {},
    party = { party, { id = ALLI, name = 'Rowan', scope = 'alliance', zone = 102, hpp = 100 },
        { id = ALLI2, name = 'Ally', scope = 'alliance', zone = 102, hpp = 100 } },
    entities = { [SELF] = { id = SELF, name = 'Tester', kind = 'player' }, [PARTY] = { id = PARTY, name = 'Fennel', kind = 'player' },
        [ALLI] = { id = ALLI, name = 'Rowan', kind = 'player' }, [ALLI2] = { id = ALLI2, name = 'Ally', kind = 'player' },
        [MOB] = { id = MOB, name = 'Goblin', kind = 'monster' }, [SHEEP] = { id = SHEEP, name = 'Sheep', kind = 'monster' },
        [AVATAR] = { id = AVATAR, name = 'Carbuncle', kind = 'pet' }, [WYVERN] = { id = WYVERN, name = 'Wyvern', kind = 'pet' },
        [CRAB] = { id = CRAB, name = 'Crab', kind = 'pet' }, [PUPPET] = { id = PUPPET, name = 'Puppet', kind = 'pet' } } };
-- One action: its actor, category and id, and each target as { id, message, param }, then any added effect's pair.
local function action(actor, category, id, rows)
    local targets = {};
    for i, row in ipairs(rows) do
        targets[i] = { id = row[1], rows = { { message = row[2], param = row[3], added = row[4], added_param = row[5] } } };
    end
    return MOCK.packet(0x028, MOCK.action_bytes(actor, category, id, targets));
end
local settings = { tracking = { max_entities = 64, stale_seconds = 180 } };
local model = tracker.new();
local clock = 0;
model:reconcile(snapshot, clock);
local function at(time)
    clock = time;
    model:reconcile(snapshot, clock);
end
local function feed(e)
    local events = observer.read(e, clock, snapshot);
    model:observe(events, clock, snapshot);
    model:reconcile(snapshot, clock);
    return events;
end
local function shown(unit)
    local out = {};
    for _, row in ipairs(model:view(clock, settings, snapshot).rows) do
        if row.entity_id == unit then out[#out + 1] = row.effect; end
    end
    table.sort(out);
    return table.concat(out, ' ');
end
local function has(unit, effect) return (' ' .. shown(unit) .. ' '):find(' ' .. effect .. ' ', 1, true) ~= nil; end
-- A monster's Sleepga on each, "is asleep".
local function sleepga(...)
    local rows = {};
    for i, unit in ipairs({ ... }) do rows[i] = { unit, 236, SLEEP }; end
    feed(action(MOB, 4, 273, rows));
    for _, unit in ipairs({ ... }) do assert(has(unit, SLEEP), 'Fixture: ' .. unit .. ' is asleep: ' .. shown(unit)); end
end

-- Heals. A Cure from a party member, even one that heals nothing as they were at full HP.
at(10);
sleepga(ALLI);
feed(action(PARTY, 4, 1, { { ALLI, 7, 120 } }));
assert(shown(ALLI) == '', 'A Cure wakes an alliance member: ' .. shown(ALLI));
sleepga(ALLI);
feed(action(PARTY, 4, 1, { { ALLI, 7, 0 } }));
assert(shown(ALLI) == '', 'A Cure for 0 HP wakes them too: ' .. shown(ALLI));
-- Curaga: the first target says 7 and the rest 263 (curaga.lua :43-47).
sleepga(ALLI, ALLI2);
feed(action(SELF, 4, 7, { { SELF, 7, 50 }, { ALLI, 263, 50 }, { ALLI2, 263, 0 } }));
assert(shown(ALLI) == '' and shown(ALLI2) == '', 'Curaga wakes everyone it heals: ' .. shown(ALLI) .. '|' .. shown(ALLI2));
-- Benediction, a job ability: 102, then 263.
sleepga(ALLI);
feed(action(SELF, 6, 18, { { SELF, 102, 500 }, { ALLI, 263, 600 } }));
assert(shown(ALLI) == '', 'Benediction wakes them: ' .. shown(ALLI));
-- Healing Ruby II, a blood pact from another Summoner's Carbuncle: 318 on its first target, 263 on the rest.
sleepga(ALLI);
feed(action(AVATAR, 13, 517, { { ALLI2, 318, 100 }, { ALLI, 263, 100 } }));
assert(shown(ALLI) == '', 'Healing Ruby II wakes them: ' .. shown(ALLI));
-- A wyvern's Healing Breath heals without waking anyone (Phoenix job_utils/dragoon.lua has no wake-up), so it stays.
sleepga(ALLI);
feed(action(WYVERN, 13, 640, { { ALLI, 318, 80 } }));
assert(shown(ALLI) == '2', 'Healing Breath leaves the sleep: ' .. shown(ALLI));
feed(action(PARTY, 4, 1, { { ALLI, 7, 120 } }));
assert(shown(ALLI) == '', 'Fixture: awake again.');
-- On a mob: your Cure does nothing to it (75) and wakes nothing, and another mob's Healing Breeze wakes it.
feed(action(SELF, 4, 253, { { SHEEP, 236, SLEEP } }));
assert(shown(SHEEP) == '2', 'Fixture: the sheep is asleep.');
feed(action(SELF, 4, 1, { { SHEEP, 75, 0 } }));
assert(shown(SHEEP) == '2', 'A Cure that does nothing leaves it asleep: ' .. shown(SHEEP));
feed(action(MOB, 11, 287, { { MOB, 238, 30 }, { SHEEP, 367, 30 } }));
assert(shown(SHEEP) == '', 'A monster\'s Healing Breeze wakes the mob it heals: ' .. shown(SHEEP));
-- Another player's Reward and Repair wake the pet each heals, their jug pet and their automaton. Reward says what it
-- healed, 102 (beastmaster.lua :608). Era Repair heals only by its Regen, so it says it was used, 100
-- (modules/era/lua/globals/job_utils/puppetmaster.lua onAbilityUseRepair). Any other ability's 100 wakes no one.
for _, case in ipairs({ { 'Reward', 78, CRAB, 102, 300 }, { 'Repair', 137, PUPPET, 100, 0 } }) do
    local name, ability, pet, message, param = case[1], case[2], case[3], case[4], case[5];
    feed(action(MOB, 4, 253, { { pet, 236, SLEEP } }));
    feed(action(PARTY, 6, 69, { { pet, 100, 0 } }));
    assert(shown(pet) == '2', 'Fixture: the pet is asleep, and Fight leaves it: ' .. shown(pet));
    feed(action(PARTY, 6, ability, { { pet, message, param } }));
    assert(shown(pet) == '', name .. ' wakes the pet: ' .. shown(pet));
end
-- A monster's Nightmare is the sleep a hit doesn't end, and a damage over time doesn't either, but a heal does. It takes
-- the Bio they had off and puts its own on, whose ticks wake no one.
feed(action(MOB, 4, 230, { { ALLI, 2, 20 } }));
assert(shown(ALLI) == '135', 'Fixture: Bio on the alliance member.');
feed(action(MOB, 11, 558, { { ALLI, 242, SLEEP } }));
assert(shown(ALLI) == '2 135', 'Nightmare and its Bio: ' .. shown(ALLI));
feed(action(MOB, 1, 0, { { ALLI, 1, 40 } }));
feed(action(MOB, 4, 240, { { ALLI, 237, DROWN } }));
at(clock + 10);
assert(shown(ALLI) == '2 133 135', 'A hit and a tick leave Nightmare: ' .. shown(ALLI));
feed(action(PARTY, 4, 1, { { ALLI, 7, 120 } }));
assert(shown(ALLI) == '133 135', 'A Cure ends Nightmare: ' .. shown(ALLI));

-- Your party goes by its listing, which drops the sleep once the server has: the heal changes nothing there itself.
at(100);
feed(action(MOB, 4, 273, { { PARTY, 236, SLEEP } }));
party.effects, party.revision = { { effect = SLEEP, slot = 1 } }, 2;
at(clock + 0.5);
assert(shown(PARTY) == '2', 'Fixture: the party member is asleep.');
local heard = observer.read(action(SELF, 4, 1, { { PARTY, 7, 120 } }), clock, snapshot);
for _, e in ipairs(heard) do assert(not (e.kind == 'healed' and e.entity_id == PARTY), 'A heal on a party member says nothing.'); end
party.effects, party.revision = {}, 3;
at(clock + 0.5);
assert(shown(PARTY) == '', 'and goes with it.');

-- Hits. One for nothing wakes no one; one for damage does, as on a mob.
at(200);
sleepga(ALLI2);
feed(action(MOB, 1, 0, { { ALLI2, 1, 0 } }));
assert(shown(ALLI2) == '2', 'A hit for 0 leaves the sleep: ' .. shown(ALLI2));
feed(action(MOB, 1, 0, { { ALLI2, 1, 40 } }));
assert(shown(ALLI2) == '', 'A hit wakes an alliance member: ' .. shown(ALLI2));
-- Blood Saber drains everyone around the monster: 187 on the first target and 281 on the rest
-- (src/map/utils/messageutils.h :42).
sleepga(ALLI, ALLI2);
feed(action(MOB, 11, 485, { { ALLI, 187, 90 }, { ALLI2, 281, 0 } }));
assert(not has(ALLI, SLEEP) and shown(ALLI2) == '2', 'One it drains nothing from sleeps on: ' .. shown(ALLI) .. '|' .. shown(ALLI2));
feed(action(MOB, 11, 485, { { ALLI, 187, 90 }, { ALLI2, 281, 90 } }));
assert(shown(ALLI2) == '', 'An area drain wakes each one it drains: ' .. shown(ALLI2));
-- A monster's Cold Breath deals its damage without waking anyone, but the damage still says their Stoneskin is gone.
feed(action(ALLI2, 4, 54, { { ALLI2, 230, STONESKIN } }));
sleepga(ALLI2);
feed(action(MOB, 11, 349, { { ALLI2, 185, 120 } }));
assert(shown(ALLI2) == '2', 'Cold Breath leaves the sleep and takes the Stoneskin: ' .. shown(ALLI2));
feed(action(MOB, 11, 257, { { ALLI2, 185, 120 } }));
assert(shown(ALLI2) == '', 'Foot Kick wakes them: ' .. shown(ALLI2));

-- Drain shows what its caster gained, so one at full HP says 0 and still did its damage. Aspir does none. A Stoneskin may
-- have taken all of it, so that stays.
sleepga(ALLI, ALLI2);
feed(action(MOB, 4, 245, { { ALLI, 227, 0 } }));
feed(action(MOB, 4, 247, { { ALLI2, 228, 0 } }));
assert(not has(ALLI, SLEEP) and shown(ALLI2) == '2', 'A Drain for 0 wakes them and an Aspir doesn\'t: ' .. shown(ALLI) .. '|' .. shown(ALLI2));
feed(action(PARTY, 4, 1, { { ALLI2, 7, 120 } }));
feed(action(ALLI2, 4, 54, { { ALLI2, 230, STONESKIN } }));
feed(action(MOB, 4, 245, { { ALLI2, 227, 0 } }));
assert(shown(ALLI2) == '37', 'A Drain for 0 says nothing of a Stoneskin: ' .. shown(ALLI2));
feed(action(MOB, 1, 0, { { ALLI2, 1, 40 } }));

-- Damage over time. Phoenix's tick comes every 3 seconds, so the sleep goes 3 seconds after both are on: a Drown after
-- the sleep, and a sleep after the Drown.
at(300);
sleepga(ALLI2);
at(301);
feed(action(MOB, 4, 240, { { ALLI2, 237, DROWN } }));
at(303.9);
assert(shown(ALLI2) == '2 133', 'Before its tick the sleep shows: ' .. shown(ALLI2));
at(304);
assert(shown(ALLI2) == '133', 'Drown\'s tick woke them: ' .. shown(ALLI2));
at(310);
sleepga(ALLI2);
at(312.9);
assert(shown(ALLI2) == '2 133', 'A new sleep waits for the next tick: ' .. shown(ALLI2));
at(313);
assert(shown(ALLI2) == '133', 'and goes at it: ' .. shown(ALLI2));
-- Stoneskin can take the tick, so beside it the sleep stays.
at(400);
feed(action(ALLI, 4, 54, { { ALLI, 230, STONESKIN } }));
sleepga(ALLI);
feed(action(MOB, 4, 240, { { ALLI, 237, DROWN } }));
at(410);
assert(shown(ALLI) == '2 37 133', 'Beside Stoneskin the sleep stays: ' .. shown(ALLI));
-- A hit for damage gets through their Stoneskin, so it was used up, and the tick wakes the next sleep.
feed(action(MOB, 1, 0, { { ALLI, 1, 40 } }));
assert(shown(ALLI) == '133', 'The hit wakes them and their Stoneskin is gone: ' .. shown(ALLI));
sleepga(ALLI);
at(clock + 3);
assert(shown(ALLI) == '133', 'Drown\'s tick wakes them with no Stoneskin left: ' .. shown(ALLI));

-- Acting. An alliance member who finishes a swing has nothing left that stops them acting. Paralysis stays.
at(500);
sleepga(ALLI2);
feed(action(MOB, 4, 58, { { ALLI2, 236, PARALYSIS } }));
local events = feed(action(ALLI2, 1, 0, { { MOB, 1, 30 } }));
assert(events[1] and events[1].kind == 'acted' and events[1].scope == 'alliance', 'Their swing says they acted.');
assert(not has(ALLI2, SLEEP) and has(ALLI2, PARALYSIS), 'An alliance member who swings isn\'t asleep, and keeps Paralysis: ' .. shown(ALLI2));
-- One who leaves the alliance asleep and swings is forgotten, so back in the alliance a swing says nothing new.
local function acted(list)
    for _, e in ipairs(list) do if e.kind == 'acted' then return true; end end
    return false;
end
sleepga(ALLI2);
local member = table.remove(snapshot.party, 3);
assert(not acted(observer.read(action(ALLI2, 1, 0, { { MOB, 1, 30 } }), clock, snapshot)), 'Outside the alliance no one is told.');
snapshot.party[3] = member;
assert(not acted(observer.read(action(ALLI2, 1, 0, { { MOB, 1, 30 } }), clock, snapshot)),
    'Back in the alliance, their swing says nothing new.');

-- A damage over time counts only inside its time. A monster's Drown is 90 seconds, though its row shows a while after.
at(600);
feed(action(MOB, 4, 240, { { ALLI2, 237, DROWN } }));
at(750);
sleepga(ALLI2);
at(760);
assert(has(ALLI2, SLEEP) and has(ALLI2, DROWN), 'Past Drown\'s time its row shows but wakes no one: ' .. shown(ALLI2));
-- So does a Stoneskin: past its time it no longer takes the ticks.
at(1000);
feed(action(ALLI2, 4, 54, { { ALLI2, 230, STONESKIN } }));
at(1310);
feed(action(MOB, 4, 240, { { ALLI2, 237, DROWN } }));
sleepga(ALLI2);
assert(has(ALLI2, STONESKIN), 'Fixture: the Stoneskin still shows past its time: ' .. shown(ALLI2));
at(1313);
assert(not has(ALLI2, SLEEP), 'A Stoneskin past its time doesn\'t keep the tick off: ' .. shown(ALLI2));
-- A swing's added Poison has no time, so nothing says it's still on and it wakes no one.
at(2000);
feed(action(MOB, 1, 0, { { ALLI2, 1, 20, 160, POISON } }));
assert(shown(ALLI2) == '3', 'Fixture: the added Poison: ' .. shown(ALLI2));
sleepga(ALLI2);
at(2010);
assert(shown(ALLI2) == '2 3', 'A Poison with no time leaves the sleep: ' .. shown(ALLI2));
-- Benediction takes Poison, Paralysis, Slow and Silence off with no word of it, so a sleep after it isn't ticked away. A
-- buff stays.
at(2100);
for _, case in ipairs({ { 220, POISON }, { 58, PARALYSIS }, { 56, 13 }, { 59, 6 } }) do feed(action(MOB, 4, case[1], { { ALLI2, 237, case[2] } })); end
feed(action(PARTY, 4, 43, { { ALLI2, 230, 40 } }));
assert(has(ALLI2, POISON) and has(ALLI2, PARALYSIS) and has(ALLI2, 13) and has(ALLI2, 6) and has(ALLI2, 40), 'Fixture: all five are on: ' .. shown(ALLI2));
feed(action(PARTY, 6, 18, { { PARTY, 102, 500 }, { ALLI2, 263, 600 } }));
assert(shown(ALLI2) == '40', 'Benediction leaves only Protect: ' .. shown(ALLI2));
sleepga(ALLI2);
at(2110);
assert(has(ALLI2, SLEEP), 'With the Poison gone the next sleep stays: ' .. shown(ALLI2));
-- A monster's Nightmare puts its Bio on those its sleep misses too, for 90 seconds whatever the sleep got
-- (mobskills/nightmare.lua :35-46). Your avatar's only goes on with the sleep.
at(2150);
feed(action(PARTY, 4, 7, { { PARTY, 7, 50 }, { ALLI, 263, 50 }, { ALLI2, 263, 50 } }));
feed(action(MOB, 11, 558, { { ALLI, 242, SLEEP }, { ALLI2, 188, 0 } }));
assert(has(ALLI, SLEEP) and has(ALLI, BIO) and not has(ALLI2, SLEEP) and has(ALLI2, BIO), 'The one it missed has the Bio alone: ' .. shown(ALLI) .. '|' .. shown(ALLI2));
for _, row in ipairs(model:view(clock, settings, snapshot).rows) do
    if row.effect == BIO then assert(row.estimated_until == clock + 90, 'for 90 seconds: ' .. tostring(row.estimated_until)); end
end
feed(action(AVATAR, 13, 658, { { SHEEP, 324, 0 } }));
assert(not has(SHEEP, BIO), 'An avatar\'s Nightmare that missed leaves nothing: ' .. shown(SHEEP));
-- Under a monster's Nightmare Bio, a Bio cast later doesn't go on, so a new sleep isn't ticked away.
at(2200);
feed(action(MOB, 11, 1908, { { ALLI, 242, SLEEP } }));
feed(action(MOB, 4, 230, { { ALLI, 2, 0 } }));
feed(action(PARTY, 4, 1, { { ALLI, 7, 120 } }));
sleepga(ALLI);
at(2210);
assert(shown(ALLI) == '2 135', 'Under Nightmare\'s Bio a new sleep isn\'t ticked away: ' .. shown(ALLI));

-- Every heal Phoenix pairs with a wake-up, as data/spells.yaml, sql/abilities.sql and the mob skill scripts name them:
-- Cure to Cure VI and Curaga to Curaga V, the blue magic Pollen 549, Wild Carrot 578, Healing Breeze 581, Magic Fruit 593
-- and Exuviation 645, the pacts Healing Ruby 512 and II 517, Whispering Wind 579 and Spring Water 594, and three monster
-- moves, Wild Carrot 295, Healing Breeze 287 and Magic Fruit 323. Then every message a heal can show.
local heals = { { 13, 512 }, { 13, 517 }, { 13, 579 }, { 13, 594 }, { 11, 287 }, { 11, 295 }, { 11, 323 },
    { 4, 549 }, { 4, 578 }, { 4, 581 }, { 4, 593 }, { 4, 645 } };
for id = 1, 11 do heals[#heals + 1] = { 4, id }; end
local messages = { 7, 24, 102, 103, 238, 263, 318, 357, 367, 539 };
for index = 1, math.max(#heals, #messages) do
    local heal, message = heals[index] or heals[1], messages[(index - 1) % #messages + 1];
    sleepga(ALLI);
    feed(action(AVATAR, heal[1], heal[2], { { ALLI, message, 10 } }));
    assert(not has(ALLI, SLEEP), 'Category ' .. heal[1] .. ' id ' .. heal[2] .. ' with message ' .. message .. ' wakes them.');
end
-- The monster moves whose damage wakes no one, and the spells and weapon skills that only share one's id. A move with an
-- id under 256, as the Fomors' Netherspikes 241 and 249, finishes as category 3 (battle_entity.cpp :2878-2889).
at(2400);
local gentle = { 241, 249, 319, 349, 638, 676, 727, 855, 930, 937, 1235, 1237, 1529, 1533, 1535, 1650, 2055, 2083, 2128, 2153, 2193, 2194 };
for _, id in ipairs(gentle) do
    sleepga(ALLI);
    feed(action(MOB, id < 256 and 3 or 11, id, { { ALLI, 185, 50 } }));
    assert(has(ALLI, SLEEP), 'Move ' .. id .. ' wakes no one.');
end
feed(action(MOB, 4, 638, { { ALLI, 2, 50 } }));
assert(not has(ALLI, SLEEP), 'Feather Storm, blue magic with Blastbomb\'s id, wakes them.');
-- An alliance member's Bind keeps its time through a hit: only a mob's and your pet's hits are read for it.
feed(action(MOB, 4, 258, { { ALLI, 236, 11 } }));
local function row_of(unit, effect)
    for _, row in ipairs(model:view(clock, settings, snapshot).rows) do
        if row.entity_id == unit and row.effect == effect then return row; end
    end
end
assert(row_of(ALLI, 11).deadline, 'Fixture: the Bind has a time.');
feed(action(MOB, 1, 0, { { ALLI, 1, 40 } }));
assert(row_of(ALLI, 11).deadline, 'A hit leaves an alliance member\'s Bind its time.');
feed(action(MOB, 4, 258, { { SHEEP, 236, 11 } }));
feed(action(PARTY, 1, 0, { { SHEEP, 1, 40 } }));
assert(row_of(SHEEP, 11) and not row_of(SHEEP, 11).deadline, 'and takes a mob\'s away.');

-- Each damage over time ticks a sleep away, and each with the time of the first one on. Yours and a mob's don't go by it:
-- a mob's sleep beside one stays until something is seen.
at(3000);
feed(action(PARTY, 6, 18, { { PARTY, 102, 500 }, { ALLI, 263, 600 }, { ALLI2, 263, 600 } }));
assert(shown(ALLI) == '', 'Fixture: clean: ' .. shown(ALLI));
for _, case in ipairs({ { 220, POISON, 237 }, { 235, 128, 237 }, { 236, 129, 237 }, { 237, 130, 237 }, { 238, 131, 237 }, { 239, 132, 237 },
    { 240, DROWN, 237 }, { 23, 134, 2 }, { 230, BIO, 2 }, { 368, 192, 237 } }) do
    at(clock + 20);
    sleepga(ALLI);
    feed(action(MOB, 4, case[1], { { ALLI, case[3], case[3] == 2 and 20 or case[2] } }));
    if case[3] == 2 then sleepga(ALLI); end -- Its damage woke them first.
    assert(has(ALLI, case[2]) and has(ALLI, SLEEP), 'Fixture: ' .. case[2] .. ' beside the sleep: ' .. shown(ALLI));
    at(clock + 3);
    assert(not has(ALLI, SLEEP), 'Effect ' .. case[2] .. ' ticks the sleep away.');
    feed(action(PARTY, 6, 18, { { PARTY, 102, 500 }, { ALLI, 263, 600 } }));
end
at(3400);
feed(action(MOB, 4, 220, { { ALLI, 237, POISON } }));
sleepga(ALLI);
at(3402);
feed(action(MOB, 4, 240, { { ALLI, 237, DROWN } }));
at(3403);
assert(not has(ALLI, SLEEP), 'The first one\'s tick ends it, whatever landed since.');
at(3410);
feed(action(MOB, 4, 240, { { SHEEP, 237, DROWN } }));
feed(action(MOB, 4, 253, { { SHEEP, 236, SLEEP } }));
at(3420);
assert(has(SHEEP, SLEEP) and has(SHEEP, DROWN), 'A mob\'s sleep isn\'t ticked away: ' .. shown(SHEEP));
-- One set to count up has no countdown, and still counts inside the time it would have had.
feed(action(PARTY, 6, 18, { { PARTY, 102, 500 }, { ALLI, 263, 600 } }));
sleepga(ALLI);
local drown = observer.read(action(MOB, 4, 240, { { ALLI, 237, DROWN } }), clock, snapshot);
require('core.durations').prepare(drown, { durations = { overrides = { { enabled = true, kind = 'effect', id = DROWN, mode = 'count_up' } } } }, snapshot);
model:observe(drown, clock, snapshot);
assert(row_of(ALLI, DROWN).count_up and not row_of(ALLI, DROWN).deadline, 'Fixture: the Drown counts up.');
at(clock + 3);
assert(not has(ALLI, SLEEP), 'A Drown that counts up ticks the sleep away too.');

-- Who is asleep is kept for 64 units at most: past that they're all forgotten, and the last ones are read again.
for id = 0x1000200, 0x1000240 do
    snapshot.entities[id] = { id = id, name = 'Bat', kind = 'monster' };
    observer.read(action(PARTY, 4, 253, { { id, 236, SLEEP } }), clock, snapshot);
end
assert(not acted(observer.read(action(0x1000200, 1, 0, { { PARTY, 1, 5 } }), clock, snapshot))
    and acted(observer.read(action(0x1000240, 1, 0, { { PARTY, 1, 5 } }), clock, snapshot)), 'The 65th starts the list over.');

-- Benediction takes off what Phoenix's list names (globals/job_utils/white_mage.lua :9-21), by the catalog's names, and
-- nothing else. Curse II is in it too and has no icon. Your party's own come and go by their listing.
at(3600);
local by_name = {};
for id, row in pairs(require('data.catalog')) do if type(row) == 'table' and row.kind == 'debuff' then by_name[row.name] = id; end end
local function afflict(name)
    local id = assert(by_name[name], 'Fixture: no effect is named ' .. name);
    feed(action(MOB, 11, 4095, { { ALLI, 242, id } }));
    assert(has(ALLI, id), 'Fixture: ' .. name .. ' is on them: ' .. shown(ALLI));
    feed(action(PARTY, 6, 18, { { PARTY, 102, 500 }, { ALLI, 263, 600 } }));
    return has(ALLI, id);
end
for _, name in ipairs({ 'Flash', 'Blindness', 'Max Hp Down', 'Max Mp Down', 'Paralysis', 'Poison', 'Curse I', 'Disease', 'Plague', 'Weight',
    'Bind', 'Bio', 'Dia', 'Burn', 'Frost', 'Choke', 'Rasp', 'Shock', 'Drown', 'Str Down', 'Dex Down', 'Vit Down', 'Agi Down', 'Int Down',
    'Mnd Down', 'Chr Down', 'Slow', 'Accuracy Down', 'Attack Down', 'Evasion Down', 'Defense Down', 'Magic Acc Down', 'Magic Atk Down',
    'Magic Def Down', 'Silence', 'Petrification' }) do
    assert(not afflict(name), 'Benediction takes ' .. name .. ' off.');
end
for _, name in ipairs({ 'Amnesia', 'Stun', 'Terror', 'Doom', 'Elegy' }) do
    assert(afflict(name), 'Benediction leaves ' .. name .. '.');
end
for _, e in ipairs(observer.read(action(SELF, 6, 18, { { SELF, 102, 500 }, { PARTY, 263, 600 } }), clock, snapshot)) do
    assert(e.kind ~= 'cure', 'A party member\'s ailments go by their listing.');
end
return 'Heals, hits, damage over time and their own actions wake an alliance member';
