-- When Stay heals your pet next (Show when Stay heals next, core/pet_lines.lua), from the packets through to the pet
-- display, then against a stand-in for how Phoenix heals a resting pet, at every tick length a BST can have.
local fx = require('pet_fixture')();
local game, settings = fx.game, fx.settings;
-- The client's names for Sleep II, Curse II and Lullaby, which the catalog leaves out.
local NAMES = { [19] = 'sleep', [20] = 'curse', [193] = 'Lullaby' };
AshitaCore.GetResourceManager = function()
    return { GetString = function(_, kind, id) return kind == 'buffs.names' and NAMES[id] or nil; end };
end;
local config = settings.pet;
local ME, PET, INDEX, MOB = game.id, 0x1000700, 0x700, 0x1000301;
local FIGHT, HEEL, STAY, REWARD = 69, 70, 73, 78;
local function shown() return fx.app.state.view.pet; end
local function line()
    local view = shown();
    for index = 1, view and view.line_count or 0 do
        if view.lines[index].name:find('^Next heal') then return view.lines[index]; end
    end
end
local function use(ability, message, amount) fx.action(ME, 6, ability, { { ability == REWARD and PET or ME, message or 100, amount or 0 } }); end
-- Time passing with a refresh every second, as in the game.
local function pass(seconds)
    while seconds > 0 do fx.step(math.min(1, seconds)); seconds = seconds - 1; end
end
local function close(value, wanted, by) return value and math.abs(value - wanted) <= (by or 0.11); end
-- A 0x068 with what your pet attacks.
local function attacks(target)
    local bytes = MOCK.bytes(0x2C);
    MOCK.put(bytes, 8, 4, ME); MOCK.put(bytes, 0x0C, 2, INDEX); MOCK.put(bytes, 0x0E, 1, game.pet.hpp); MOCK.put(bytes, 0x14, 4, target or 0);
    MOCK.fire('packet_in', MOCK.packet(0x068, bytes));
end
local function new_pet(hpp)
    game.pet = nil;
    fx.step(5);
    game.pet = { index = INDEX, id = PET, name = 'SheepFamiliar', flags = 0x02, hpp = hpp or 50 };
    fx.step(5);
end
-- A pet that starts to rest now. Returns when that was.
local function stay(hpp)
    new_pet(hpp);
    use(STAY);
    local at = MOCK.now;
    fx.step();
    return at;
end

game.job, game.level, game.sub, game.sub_level = 9, 75, 1, 37;
stay();
assert(shown() and not line(), 'With the tick off there is no line.');
config.show_rest = true;
new_pet();
assert(not line(), 'A pet that isn\'t resting has none.');

-- At 75 a tick is 6 seconds. The second heals 10 HP and each after it 1 more. The server looks every 3 seconds, and
-- until the HP moves that is taken as half way between two looks.
local at = stay();
assert(line().name == 'Next heal +10' and close(line().deadline, at + 13.5) and line().total == 12 and not line().warn, 'The first heal is after two ticks: '
    .. line().name .. ' in ' .. (line().deadline - at));
assert(fx.draw():find('|Next heal +10|', 1, true) and fx.draw():find('|14s|', 1, true), 'The display draws it with its time: ' .. fx.draw());
pass(14);
assert(line().name == 'Next heal +11' and close(line().deadline, at + 19.5) and line().total == 6, 'The next one is a tick later, for 1 more.');
pass(60);
assert(line().name == 'Next heal +21', 'It counts every heal on the way: ' .. line().name);
-- Its HP going up is the server's look, so the heals after it are a whole number of looks from there.
at = stay();
pass(13.8);
game.pet.hpp = 51;
fx.step();
local look = MOCK.now;
assert(close(line().deadline, look + 6) and line().name == 'Next heal +11', 'The time follows the HP: ' .. (line().deadline - look));
-- A second Stay starts it over, and the zone's looks stay known.
fx.step(1);
use(STAY);
at = MOCK.now;
fx.step();
assert(line().name == 'Next heal +10' and close((line().deadline - look) % 3, 0, 0.01) and line().deadline >= at + 12 and line().deadline < at + 15,
    'A second Stay starts over: ' .. (line().deadline - at));
-- Reward's own heal is no look of the server's.
use(REWARD, 102, 300);
fx.step();
game.pet.hpp = 70;
fx.step();
assert(close((line().deadline - look) % 3, 0, 0.01), 'Reward\'s heal doesn\'t move the looks: ' .. (line().deadline - look));

-- What ends it: Heel, a hit on the pet, the pet's own hit, its spell, a fight and HP that goes down for another reason.
local ends = {
    { 'Heel', function() use(HEEL); end },
    { 'a hit on it', function() fx.action(MOB, 1, 0, { { PET, 1, 40 } }); end },
    { 'its own hit', function() fx.action(PET, 1, 0, { { MOB, 1, 40 } }); end },
    { 'its own miss', function() fx.action(PET, 1, 0, { { MOB, 15, 0 } }); end },
    { 'its spell', function() fx.action(PET, 4, 1, { { PET, 7, 20 } }); end },
    { 'a fight', function() attacks(MOB); end },
    { 'HP going down', function() game.pet.hpp = game.pet.hpp - 1; end },
    { 'the pet going', function() game.pet = nil; end },
    { 'a zone change', function() fx.zone(116); end },
};
for _, case in ipairs(ends) do
    stay();
    fx.step(4);
    assert(line(), 'Fixture: resting before ' .. case[1] .. '.');
    case[2]();
    fx.step();
    assert(not line(), case[1] .. ' ends the rest.');
    if game.pet then attacks(nil); end
    pass(10);
    assert(not line(), 'It stays ended after ' .. case[1] .. '.');
end
-- Another zone looks on its own clock, so it isn't known there.
at = stay();
assert(close(line().deadline, at + 13.5), 'The looks start over in a new zone: ' .. (line().deadline - at));

-- What doesn't: a miss, a hit on someone else, a weapon skill with Heel's id, and what is left of the fight before it.
for _, case in ipairs({
    { 'a miss', function() fx.action(MOB, 1, 0, { { PET, 15, 0 } }); end },
    { 'a hit on you', function() fx.action(MOB, 1, 0, { { ME, 1, 40 } }); end },
    { 'a hit on a mob', function() fx.action(ME, 1, 0, { { MOB, 1, 40 } }); end },
    { 'Calamity, the weapon skill with Heel\'s id', function() fx.action(ME, 3, HEEL, { { MOB, 185, 300 } }); end },
}) do
    stay();
    fx.step(4);
    case[2]();
    fx.step();
    assert(line(), case[1] .. ' doesn\'t end it.');
end
new_pet();
attacks(MOB);
fx.step();
use(STAY);
fx.step();
game.pet.hpp = 48;
fx.step();
assert(line(), 'The target and the HP from before the Stay can still come in after it.');
attacks(nil);
fx.step(4);
assert(line(), 'And the rest goes on.');
new_pet();
attacks(MOB);
fx.step();
use(STAY);
fx.step(4);
assert(not line(), 'A pet still fighting by then isn\'t resting.');
attacks(nil);

-- A pet at full HP, one that nothing can heal, and one that can't rest.
stay(99);
game.pet.hpp = 100;
fx.step(4);
assert(line().name == 'Next heal' and line().value == 'HP full' and not line().deadline, 'At full HP it says so.');
for _, effect in ipairs({ 8, 20, 31 }) do
    new_pet();
    fx.action(MOB, 4, 1, { { PET, 236, effect } });
    use(STAY);
    fx.step();
    assert(line().value == 'Stopped' and line().warn and not line().deadline, 'Nothing heals it under effect ' .. effect .. '.');
    fx.message(MOB, PET, effect, 206);
    game.pet = nil;
    fx.step();
end
for _, effect in ipairs({ 2, 7, 10, 19, 28, 193 }) do
    new_pet();
    fx.action(MOB, 4, 1, { { PET, 236, effect } });
    fx.step();
    use(STAY);
    fx.step();
    assert(not line(), 'A pet under effect ' .. effect .. ' doesn\'t rest.');
end

-- A monster's move takes the pet's HP and leaves it resting (src/map/lua/lua_base_entity.cpp takeDamage). Its HP going
-- down after that is another matter.
-- One with an id under 256, as a Fomor's Barbed Crescent 253, finishes as category 3.
for _, move in ipairs({ { 11, 257 }, { 3, 253 } }) do
    stay(60);
    fx.step(4);
    fx.action(MOB, move[1], move[2], { { PET, 185, 120 } });
    game.pet.hpp = 50;
    fx.step();
    assert(line(), 'A monster\'s move doesn\'t end a rest: ' .. move[2] .. '.');
    fx.step(3);
    assert(line(), 'and it goes on.');
    game.pet.hpp = 49;
    fx.step();
    assert(not line(), 'HP that goes down later does.');
end
-- With the tick off for a while, anything could have ended the rest, so turning it back on shows none. The next Stay does.
stay();
config.show_rest = false;
pass(6);
config.show_rest = true;
fx.step();
assert(not line(), 'A rest nothing followed isn\'t guessed at.');
stay();
config.show_rest, config.show_target = false, true;
fx.step();
assert(shown().line_count == 0, 'A resting pet has no line with the tick off, whatever else is on.');
config.show_rest, config.show_target = true, false;
new_pet();
use(STAY);
fx.step();
assert(line(), 'The next Stay shows.');
-- A pet put to sleep while it rests goes on resting, even just after the Stay, and a second Stay on it changes nothing.
stay();
fx.step(1);
fx.action(MOB, 4, 273, { { PET, 236, 2 } });
fx.step(0.5);
assert(line(), 'A sleep right after the Stay leaves the rest.');
at = stay();
fx.step(4);
fx.action(MOB, 4, 273, { { PET, 236, 2 } });
fx.step();
local due = line().deadline;
use(STAY);
fx.step();
assert(line() and line().deadline == due, 'A Stay on a sleeping pet leaves the rest it was on.');
-- Fight within 25 yalms ends the rest of a pet that can't go, too. The client gives the distance squared.
local entity = AshitaCore:GetMemoryManager():GetEntity();
for _, case in ipairs({ { 26, true }, { 24, false } }) do
    stay();
    fx.step(4);
    entity.GetDistance = function() return case[1] ^ 2; end;
    use(FIGHT);
    fx.step();
    assert((line() ~= nil) == case[2], 'Fight at ' .. case[1] .. ' yalms.');
end
-- Onslaught has Stay's id, and starts no rest.
new_pet();
fx.action(ME, 3, STAY, { { MOB, 185, 300 } });
fx.step();
assert(not line(), 'Onslaught isn\'t a Stay.');

-- A damage over time ends the rest at the server's next look, however little it does and whatever a Regen gives back,
-- whether it was on before the Stay or comes after it (status_effect_container.cpp TickRegen :2040-2050).
local POISON, DROWN, STONESKIN = 3, 133, 37;
local function drown() fx.action(MOB, 4, 240, { { PET, 237, DROWN } }); end
local function poisoned() fx.action(MOB, 1, 0, { { PET, 15, 0, 160, POISON } }); end
for _, case in ipairs({ { 'Drown', drown }, { 'a Poison with no time', poisoned } }) do
    stay();
    fx.step(4);
    case[2]();
    fx.step();
    assert(not line(), case[1] .. ' ends a rest.');
end
new_pet();
drown();
use(STAY);
fx.step(4);
assert(not line(), 'A pet with Drown on it can\'t rest.');
-- Past its time Drown's row shows a while, and no longer counts.
new_pet();
drown();
fx.step();
fx.step(95);
use(STAY);
fx.step(4);
assert(line(), 'A Drown whose time is up doesn\'t end a rest.');
-- A Poison with no time that was on before the Stay may be long gone, so its HP is what tells.
new_pet();
poisoned();
fx.step();
assert(shown().effects[1] and not shown().effects[1].deadline, 'Fixture: a Poison with no time.');
fx.step(1);
use(STAY);
fx.step(4);
assert(line(), 'A Poison with no time from before the Stay says nothing.');
-- Stoneskin takes the tick, so the rest goes on.
new_pet();
fx.action(PET, 11, 2181, { { PET, 101, STONESKIN } });
drown();
use(STAY);
fx.step(4);
assert(#shown().effects == 2, 'Fixture: the pet has Stoneskin and Drown: ' .. #shown().effects);
assert(line(), 'Behind a Stoneskin a Drown doesn\'t end it.');
-- Neither does the Bio a monster's Nightmare leaves, whose ticks go another way.
stay();
fx.step(4);
fx.action(MOB, 11, 558, { { PET, 188, 0 } });
fx.step();
assert(shown().effects[1] and shown().effects[1].effect == 135 and line(), 'Nightmare\'s Bio doesn\'t end it.');

-- BST as your support job rests it by that level, here in a zone whose looks aren't known yet. With no BST there is no
-- such rest.
fx.zone(117);
game.job, game.sub, game.sub_level = 1, 9, 37;
at = stay();
assert(line().name == 'Next heal +10' and close(line().deadline, at + 17.5) and line().total == 16, '/BST at 37 has ticks of 8 seconds: ' .. (line().deadline - at));
game.job, game.sub = 1, 2;
stay();
assert(not line(), 'Another job has no line.');
game.job, game.sub, game.sub_level = 9, 1, 37;
game.pet = nil;
fx.step();

-- Against the server's own rules: every 3 seconds it looks, a tick that is up counts once at each look, and from the
-- second on it heals 10 HP and then 1 more each time (src/map/zone_entities.cpp :1878-1882, :2219-2221,
-- status_effect_container.cpp :1986-1999, scripts/effects/healing.lua :34-38, :82). phase is how long after the Stay the
-- first look is.
local lines = require('core.pet_lines');
local fresh = require('core.pet').make();
fresh.show_rest = true;
local worst_before, worst_after, checked = 0, 0, 0;
for _, level in ipairs({ 15, 20, 21, 37, 40, 41, 50, 60, 61, 75 }) do
    for _, phase in ipairs({ 0.6, 1.4, 2.2 }) do
        local tick = level <= 20 and 9 or level <= 40 and 8 or level <= 60 and 7 or 6;
        local watch = lines.new();
        local state = { valid = true, id = ME, job = 9, level = level, pet = { id = PET, index = INDEX, name = 'SheepFamiliar' }, entities = {}, self_effects = {} };
        local view = { name = 'SheepFamiliar', effects = {} };
        local hp, most, count, heals, seen = 200, 700, 0, 0, false;
        -- said: when the line last said each heal would land, by its name.
        local said = {};
        watch:track(0, state);
        watch:used(STAY, 0, state);
        for step = 1, 1200 do
            local now = step / 10;
            if (step - phase * 10) % 30 < 0.5 and count < math.floor(now / tick) then
                count = count + 1;
                if count > 1 then
                    local off = math.abs(assert(said['Next heal +' .. 10 + heals], 'Level ' .. level .. ': the line named heal ' .. heals + 1 .. '.') - now);
                    if seen then worst_after = math.max(worst_after, off); else worst_before = math.max(worst_before, off); end
                    local before = math.floor(hp * 100 / most);
                    hp, heals, checked = math.min(most, hp + 10 + heals), heals + 1, checked + 1;
                    seen = seen or math.floor(hp * 100 / most) > before;
                end
            end
            if hp == most then break; end
            view.hpp = math.floor(hp * 100 / most);
            watch:fill(view, now, fresh, state);
            said[view.lines[1].name] = view.lines[1].deadline;
        end
    end
end
assert(checked > 300 and worst_before <= 1.6, 'Before the HP moves a heal is at most a second and a half out: ' .. worst_before);
assert(worst_after <= 0.2, 'Once it has, every heal lands when it said: ' .. worst_after .. ' over ' .. checked .. ' heals.');
