-- The skillchain displays (core/chain_reader.lua, core/skillchains.lua, ui/skillchain_display.lua). What an action
-- packet says about a chain, and the chain kept by Phoenix's rule (battleutils.cpp GetSkillChainEffect): an opener
-- holds its properties for 10 seconds, a skill more than 3 seconds later that combines makes a chain and takes a
-- second off the window, and one too early or one that doesn't combine starts a new chain. The step count stops at 5,
-- a burst counts only on a chain that formed, and a miss, a parry or a kill leaves the chain alone.
local observer, chains = require('core.observer'), require('core.skillchains');
local reader = require('core.chain_reader');
local DATA = require('data.skillchains');
local display = require('ui.skillchain_display');
local defaults = require('ui.defaults');
local self_id, ally, mob, other_mob = 1001, 1002, 0x1000001, 0x1000002;
local snapshot = { valid = true, id = self_id, zone = 102, name = 'Tester', level = 75, job = 1, self_effects = {},
    target = { id = mob }, party = { { id = ally, name = 'Ally', scope = 'party', zone = 102, slot = 1 } },
    entities = { [self_id] = { name = 'Tester', kind = 'player' }, [ally] = { name = 'Ally', kind = 'player' },
        [mob] = { name = 'Crab', kind = 'monster' }, [other_mob] = { name = 'Bee', kind = 'monster' } } };
local FAST_BLADE, BURNING_BLADE, SHOULDER_TACKLE, SAVAGE_BLADE, SWIFT_BLADE, MERCY_STROKE, TORNADO_KICK = 32, 33, 2, 42, 41, 26, 13;
local FUSION, LIGHT, LIGHT_II, GRAVITATION, SCISSION, LIQUEFACTION, IMPACTION = 11, 13, 15, 9, 4, 3, 8;

-- The data: every chain, and the combinations as Phoenix has them.
local count = 0;
for _, row in pairs(DATA.combos) do for _ in pairs(row) do count = count + 1; end end
assert(count == 29, 'Twenty-nine combinations: ' .. count);
assert(DATA.combos[LIGHT][LIGHT] == LIGHT_II and DATA.combos[14][14] == 16, 'Light and Light make the level 4 Light.');
assert(DATA.weaponskills[TORNADO_KICK] == nil, 'Tornado Kick needs 300 skill, past the 276 of era, so it is left out.');
local RELIC = { [10] = true, [26] = true, [43] = true, [57] = true, [73] = true, [89] = true, [105] = true, [121] = true, [137] = true,
    [153] = true, [170] = true, [185] = true, [200] = true, [216] = true };
local kept = 0;
for id, row in pairs(DATA.weaponskills) do
    kept = kept + 1;
    assert(RELIC[id] or row.level and row.level <= 276, row.name .. ' needs more skill than era allows.');
end
assert(kept == 134, 'The 134 weapon skills Phoenix has: ' .. kept);
assert(table.concat(DATA.weaponskills[MERCY_STROKE].properties, ',') == '14,9', 'Mercy Stroke has its era properties.');
assert(chains.combine({ LIQUEFACTION }, DATA.weaponskills[SHOULDER_TACKLE].properties) == FUSION, 'Liquefaction and Impaction make Fusion.');
assert(chains.combine({ FUSION }, DATA.weaponskills[SAVAGE_BLADE].properties) == LIGHT, 'Fusion and Fragmentation make Light.');
assert(chains.combine({ FUSION }, DATA.weaponskills[FAST_BLADE].properties) == nil, 'Fusion and Scission make nothing.');
-- The opener's properties go first, each against the closer's in turn: Red Lotus Blade (Liquefaction, Detonation)
-- then Spinning Axe (Liquefaction, Scission, Impaction) is Liquefaction and Scission before Impaction: Scission.
assert(chains.combine({ 3, 6 }, { 3, 4, 8 }) == SCISSION, 'The first pair that combines, the opener\'s order first.');
assert(chains.bonus(1) == 30 and chains.bonus(5) == 50 and chains.bonus(9) == 50, 'Bursts are 30 to 50 percent more.');
assert(chains.multiplier(2, 1) == 0.6 and chains.multiplier(4, 5) == 2.7, 'The era chain damage table.');

-- What the reader makes of a packet.
reader.watching = true;
local function action(actor, category, id, targets)
    local rows = {};
    for i, target in ipairs(targets) do rows[i] = { id = target.id, rows = { target } }; end
    return MOCK.packet(0x028, MOCK.action_bytes(actor, category, id, rows));
end
local function chain_rows(events, kind)
    local found = {};
    for _, event in ipairs(events or {}) do if event.kind == kind then found[#found + 1] = event; end end
    return found;
end
local function skill(t, actor, id, row)
    row.id = row.id or mob;
    row.message = row.message or 185;
    row.param = row.param or 300;
    return chain_rows(observer.read(action(actor, 3, id, { row }), t, snapshot), 'chain_skill')[1];
end
local seen = skill(1, self_id, FAST_BLADE, {});
assert(seen and seen.source == 'weaponskill' and seen.landed and seen.target == mob and seen.properties[1] == SCISSION and not seen.chain,
    'A weapon skill that lands is a skill with its properties.');
assert(not skill(1, self_id, FAST_BLADE, { resolution = 1, message = 188, param = 0 }).landed, 'A miss doesn\'t touch the chain.');
assert(not skill(1, self_id, FAST_BLADE, { resolution = 3 }).landed, 'Nor does a parry.');
assert(not skill(1, self_id, FAST_BLADE, { info = 1 }).landed, 'Nor a skill that defeats the mob.');
assert(skill(1, self_id, FAST_BLADE, { param = 0 }).landed, 'A hit of 0 still counts.');
seen = skill(1, self_id, SHOULDER_TACKLE, { added = 293, added_param = 412 });
assert(seen.chain == FUSION and seen.damage == 412 and not seen.absorbed, 'Message 293 is Fusion, with its damage.');
seen = skill(1, self_id, SHOULDER_TACKLE, { added = 390, added_param = 50 });
assert(seen.chain == FUSION and seen.absorbed, '390 is Fusion the mob absorbed.');
assert(skill(1, self_id, SAVAGE_BLADE, { added = 288 }).chain == LIGHT, '288 is Light.');
seen = skill(1, mob, 300, { id = self_id });
assert(seen == nil or seen.source == 'mob', 'A mob\'s skill reads the monster table.');
-- A job ability can finish as category 3 with an id some weapon skill has, Steal's 41 being Swift Blade's. Each of these
-- goes by its message, hit or miss.
local ABILITIES = {
    { 'Steal', SWIFT_BLADE, { 125, 153 } }, { 'Eagle Eye Shot', MERCY_STROKE, { 110, 324 } }, { 'Shadowbind', 57, { 277, 158 } },
    { 'Jump', 66, { 317, 324 } }, { 'High Jump', 67, { 317, 324 } }, { 'Super Jump', 68, { 100 } },
    { 'Tomahawk', 150, { 100 } }, { 'Blade Bash', 168, { 110 } }, { 'Angon', 170, { 127, 75 } } };
for _, row in ipairs(ABILITIES) do
    assert(DATA.weaponskills[row[2]], row[1] .. ' shares its id with a weapon skill.');
    for _, message in ipairs(row[3]) do
        assert(not skill(1, self_id, row[2], { message = message }), row[1] .. ' isn\'t a weapon skill, message ' .. message .. '.');
    end
end
-- And everything Phoenix has a weapon skill say is one.
for _, message in ipairs({ 31, 185, 188, 189, 224, 225, 238, 242, 791 }) do
    seen = skill(1, self_id, SWIFT_BLADE, { message = message });
    assert(seen and seen.source == 'weaponskill', 'Message ' .. message .. ' is a weapon skill\'s.');
end
local burst = chain_rows(observer.read(action(self_id, 4, 146, { { id = mob, message = 252, param = 880 } }), 1, snapshot), 'chain_burst')[1];
assert(burst and burst.id == 146 and burst.amount == 880 and burst.target == mob, 'Message 252 is a burst.');
-- Drain's burst is 274 and Aspir's 275. Every one the list shows is a spell some job has.
for message, spell in pairs({ [274] = 245, [275] = 247 }) do
    burst = chain_rows(observer.read(action(self_id, 4, spell, { { id = mob, message = message, param = 90 } }), 1, snapshot), 'chain_burst')[1];
    assert(burst and burst.id == spell and burst.amount == 90, 'Message ' .. message .. ' is a burst too.');
    assert(DATA.bursts[spell].element == 8 and DATA.bursts[spell].kind == 'damage', 'And the spell can burst on a dark chain.');
end
-- An enfeeble's, 268 or 271, has the effect it put on where those have an amount.
for _, message in ipairs({ 268, 271 }) do
    burst = chain_rows(observer.read(action(self_id, 4, 56, { { id = mob, message = message, param = 13 } }), 1, snapshot), 'chain_burst')[1];
    assert(burst and burst.id == 56 and burst.amount == nil, 'Message ' .. message .. ' is a burst with no amount.');
end
assert(DATA.bursts[246] and not DATA.bursts[248] and not DATA.bursts[266] and not DATA.bursts[865], 'Drain II too, not Aspir II, the Absorb spells or Fira III.');
local ready = chain_rows(observer.read(action(mob, 7, 0x65746163, { { id = self_id, message = 43, param = 300 } }), 1, snapshot), 'chain_ready')[1];
assert(ready and ready.id == 300 and ready.actor == mob and not ready.spell, 'A mob readying a move.');
ready = chain_rows(observer.read(action(mob, 7, 0x65747073, { { id = mob, message = 0, param = 0 } }), 1, snapshot), 'chain_ready')[1];
assert(ready and ready.stopped, 'And one stopped.');

-- The tracker, step by step.
local watch = chains.new();
local s = defaults.tidy(defaults.make());
assert(s.skillchain.enabled and s.burst.enabled and not s.chain_list.enabled and not s.chain_log.enabled, 'Skillchain and Magic burst start on, the rest off.');
assert(s.skillchain.show_party and s.skillchain.show_incoming and not s.skillchain.show_badge and not s.skillchain.alert_formed,
    'Party continuations and the ready warning start on, the extras and the alerts off.');
s.chain_list.enabled, s.chain_log.enabled = true, true;
local function land(t, actor, id, chain, damage)
    local observation = skill(t, actor, id, { added = chain and chain or nil, added_param = damage });
    watch:observe(observation, t, snapshot, s.skillchain);
    return watch:refresh(t, s, snapshot);
end
local view = land(100, ally, BURNING_BLADE);
assert(view.chain and view.chain.tier == 0 and view.chain.properties[1] == LIQUEFACTION, 'Burning Blade opens with Liquefaction.');
assert(view.chain.wait and math.abs(view.chain.wait - 3.2) < 0.01 and not view.chain.burst, 'It waits 3 seconds, and nothing bursts on an opener.');
view = watch:refresh(103.5, s, snapshot);
assert(not view.chain.wait and math.abs(view.chain.go - (10 - 3.5 - 0.6)) < 0.01, 'Then Go, with the time left to the window\'s end.');
-- Too early: a new chain of its own, and why.
view = land(101, self_id, SHOULDER_TACKLE);
assert(view.chain.tier == 0 and view.chain.properties[1] == 5 and view.chain.reason and view.chain.reason:find('too early'),
    'Shoulder Tackle a second in starts it over, too early.');
-- Then a chain in time.
view = land(102, ally, BURNING_BLADE);
view = land(105.5, self_id, SHOULDER_TACKLE, 293, 412);
assert(view.chain.tier == 2 and view.chain.chain == FUSION and view.chain.step == 1 and view.chain.damage == 412, 'Fusion, step 1.');
assert(math.abs(view.chain.ends_at - (105.5 + 9)) < 0.01 and view.chain.burst and math.abs(view.chain.burst - 9) < 0.01,
    'A step takes a second off the window, and the burst window is open.');
assert(#view.chain.route == 2 and view.chain.route[1].skill == 'Burning Blade', 'The skills it came from.');
-- The party's continuations from what they were seen using.
assert(watch.learned[ally] and watch.learned[ally][BURNING_BLADE], 'A member\'s weapon skill is learned.');
-- Bursts count while the chain is there.
watch:observe(burst, 106, snapshot, s.skillchain);
view = watch:refresh(106, s, snapshot);
assert(view.chain.bursts == 1 and view.stats.bursts == 1, 'The burst is counted.');
-- A skill that missed changes nothing and takes no line in the log, which shows none.
local logged = #view.log;
watch:observe(skill(106.5, ally, FAST_BLADE, { resolution = 1, message = 188, param = 0 }), 106.5, snapshot, s.skillchain);
view = watch:refresh(106.5, s, snapshot);
assert(#view.log == logged and view.log[1].kind ~= 'missed' and view.chain.step == 1, 'A miss takes no line in the log: ' .. #view.log);
-- Nor does a member's Steal or missed Jump, and neither teaches a weapon skill.
for _, event in ipairs({ observer.read(action(ally, 3, 41, { { id = mob, message = 125, param = 4509 } }), 106.5, snapshot),
    observer.read(action(ally, 3, 66, { { id = mob, message = 324, resolution = 1 } }), 106.5, snapshot) }) do
    for _, observation in ipairs(event) do watch:observe(observation, 106.5, snapshot, s.skillchain); end
end
view = watch:refresh(106.5, s, snapshot);
assert(#view.log == logged and view.chain.step == 1 and view.chain.chain == FUSION, 'Steal leaves the chain alone.');
assert(not watch.learned[ally][41] and not watch.learned[ally][66], 'Nor is a member taken to have Swift Blade or Gale Axe.');
-- A party member readying a weapon skill on the mob that doesn't combine is a warning. A mob's own move lands on a
-- player, so it touches that player's chain, not its own.
watch:observe({ kind = 'chain_ready', actor = mob, actor_name = 'Crab', target = self_id, id = 300 }, 107, snapshot);
watch:observe({ kind = 'chain_ready', actor = ally, actor_name = 'Ally', target = mob, id = FAST_BLADE }, 107, snapshot);
view = watch:refresh(107, s, snapshot);
assert(#view.incoming == 1 and view.incoming[1].breaks and view.incoming[1].who == 'Ally', 'A skill that would start it over is a warning.');
watch.readying[ally] = nil;
-- Knights of Round's Light on Light is the level 4 Light, though the game names it Light.
view = land(110, self_id, SAVAGE_BLADE, 288, 900);
assert(view.chain.chain == LIGHT and view.chain.step == 2, 'Savage Blade makes Light.');
view = land(114, ally, 43, 288, 1200);
assert(view.chain.chain == LIGHT_II and view.chain.tier == 4 and view.chain.over and chains.name(LIGHT_II) == 'Light (level 4)',
    'Light on Light is the level 4 Light, and nothing chains after it.');
assert(view.stats.windows == 3 and view.stats.chains[2] == 1 and view.stats.chains[3] == 1 and view.stats.chains[4] == 1, 'Each level counted.');
-- It's forgotten once its window ends.
view = watch:refresh(114 + 7 + 1, s, snapshot);
assert(view.chain == nil, 'The chain is gone after its window.');
-- The step count stops at 5 and the window at 3 seconds of wait plus what is left.
local state = { start = 0, duration = 10, tier = 0, properties = { LIQUEFACTION } };
assert(select(2, chains.predict(state, { IMPACTION }, 1)) == 'early' and chains.predict(state, { IMPACTION }, 4) == FUSION, 'predict follows the wait.');
-- The log, newest first.
assert(view.log[1].kind == 'chain' and view.log[1].chain == LIGHT_II, 'The newest chain is first in the log.');
local resets = 0;
for _, entry in ipairs(view.log) do if entry.kind == 'reset' then resets = resets + 1; end end
assert(resets >= 1 and view.stats.resets == resets, 'Resets are logged.');
-- A zone change forgets the chains but keeps the log.
land(130, self_id, FAST_BLADE);
watch:forget_all();
view = watch:refresh(130, s, snapshot);
assert(view.chain == nil and #view.log > 0, 'A zone change forgets the chains, not the log.');

-- Alerts, when on.
local said = {};
watch.announce = function(key, message) said[#said + 1] = key .. ': ' .. message; end;
s.skillchain.alert_formed, s.skillchain.alert_window = true, true;
land(140, ally, BURNING_BLADE);
land(143.5, self_id, SHOULDER_TACKLE, 293, 100);
watch:refresh(147, s, snapshot);
assert(said[1] and said[1]:find('chain_formed: Fusion on Crab', 1, true) and said[1]:find('Fire, Light', 1, true), 'A chain formed says so: ' .. tostring(said[1]));
assert(said[2] and said[2]:find('chain_open', 1, true), 'And its window opening.');

-- The displays draw, live and with samples, and the details read.
local callbacks = { changed = function() end };
local moving = { shift = false, over_settings = false, mx = -1, my = -1, down = false, screen_width = 1920, screen_height = 1080, hover = false };
s.skillchain.show_multiplier, s.skillchain.show_on_players, s.skillchain.show_hold, s.skillchain.show_badge, s.skillchain.show_letters = true, true, true, true, true;
s.burst.show_fit, s.burst.show_letters, s.burst.show_big = true, true, true;
for t = 147, 152, 0.5 do display.draw({ skillchains = watch:refresh(t, s, snapshot) }, s, t, callbacks, moving); end
for _, id in ipairs(chains.IDS) do s[id].preview = true; end
for t = 0, 20, 0.25 do display.draw({}, s, t, callbacks, moving); end
local sample = chains.samples(3);
assert(chains.combine({ LIQUEFACTION }, DATA.weaponskills[SHOULDER_TACKLE].properties) == sample.chain.chain, 'The sample chain follows the rules.');
for _, row in ipairs(sample.yours) do
    local made;
    for _, ws in pairs(DATA.weaponskills) do if ws.name == row.name then made = chains.combine({ sample.chain.chain }, ws.properties); end end
    assert(made == row.result, 'Each sample continuation follows the rules: ' .. row.name);
end
assert(chains.details(sample.chain, 3):find('Fusion, level 2', 1, true), 'The details name the chain.');
-- The tidy keeps what it knows and puts back what it doesn't.
local tidied = chains.tidy('skillchain', { enabled = 'yes', max_yours = 99, wait_color = { 2, 0 }, follow = 'nowhere', extra = 1 });
assert(tidied.enabled == true and tidied.max_yours == 12 and tidied.wait_color[1] == 1 and tidied.follow == 'target' and tidied.extra == 1,
    'The tidy clamps and keeps keys it doesn\'t know.');
local burst_tidied = chains.tidy('burst', { show_big = 'yes', big_size = 900 });
assert(burst_tidied.show_big == false and burst_tidied.big_size == 300, 'The big badge starts off and its size stays in range.');
local art_tidied = chains.tidy('skillchain', { show_icons = 'no', show_glow = 1 });
assert(art_tidied.show_icons and art_tidied.show_symbols and art_tidied.show_steps and art_tidied.show_glow
    and chains.tidy('burst', {}).show_icons and chains.tidy('burst', {}).show_symbols, 'The icons, shapes, dots and border start on.');

-- The art: the game's icon for each skill and spell, the element shapes, the step dots and the border.
local recast_icons = require('ui.recast_icons');
local real_icon_draw, iconed = recast_icons.draw, {};
recast_icons.draw = function(list, row) iconed[#iconed + 1] = row.kind .. ':' .. tostring(row.spell_id or row.ability_id); return true; end;
local function drawn_calls(t)
    MOCK.imgui_calls, iconed = {}, {};
    display.draw({}, s, t, callbacks, moving);
    local calls = {};
    for _, call in ipairs(MOCK.imgui_calls) do calls[call[1]] = (calls[call[1]] or 0) + 1; end
    return calls;
end
s.skillchain.show_badge, s.skillchain.show_letters, s.burst.show_letters, s.burst.show_big = false, false, false, false;
s.chain_list.preview, s.chain_log.preview = false, false;
-- These check Magic burst, Chain list and Chain log in their own displays; the combined ones are checked after.
s.skillchain.show_burst, s.skillchain.show_others, s.skillchain.show_log = false, false, false;
-- At 13 the sample Fusion formed 4 seconds ago, so there is no flash.
local all_on = drawn_calls(13);
local icon_list = table.concat(iconed, ',');
assert(icon_list == 'ability:42,ability:41,ability:42,spell:146,spell:29', 'Your weapon skills, the party\'s and your spells have icons: ' .. icon_list);
assert((all_on['draw:AddTriangleFilled'] or 0) >= 2, 'Fusion\'s fire is a flame, on the chain and in front of Fire III.');
for _, key in ipairs({ 'show_icons', 'show_symbols', 'show_steps', 'show_glow' }) do s.skillchain[key] = false; end
s.burst.show_icons, s.burst.show_symbols = false, false;
local all_off = drawn_calls(13);
assert(#iconed == 0 and (all_off['draw:AddTriangleFilled'] or 0) == 0 and (all_off['draw:AddLine'] or 0) == 0, 'Turned off, none of it draws.');
s.skillchain.show_steps = true;
local dots = drawn_calls(13);
assert((dots['draw:AddRectFilled'] or 0) - (all_off['draw:AddRectFilled'] or 0) == 1 and (dots['draw:AddRect'] or 0) - (all_off['draw:AddRect'] or 0) == 4,
    'Step 1 of 5: one dot filled, four hollow.');
s.skillchain.show_steps, s.skillchain.show_glow = false, true;
local border = drawn_calls(13);
assert((border['draw:AddRect'] or 0) - (all_off['draw:AddRect'] or 0) == 1, 'A level 2 chain has a border.');
local flash = drawn_calls(9.2);
assert((flash['draw:AddRect'] or 0) - (all_off['draw:AddRect'] or 0) == 2,
    'And a flash out from the box just after the step forms.');
s.skillchain.show_glow = false;
assert((drawn_calls(9.2)['draw:AddRect'] or 0) == (all_off['draw:AddRect'] or 0), 'Turned off, no border and no flash.');
-- A blood pact's icon is the job ability resource, 512 past its id.
for _, key in ipairs({ 'show_icons', 'show_symbols', 'show_steps', 'show_glow' }) do s.skillchain[key] = true; end
s.burst.show_icons, s.burst.show_symbols = true, true;
for _, id in ipairs(chains.IDS) do s[id].preview = false; end
MOCK.imgui_calls, iconed = {}, {};
display.draw({ skillchains = { chain = sample.chain, yours = { { source = 'pet', id = 546, name = 'Burning Strike', result = 11, ready = true } },
    party = {}, incoming = {}, spells = {}, on_players = {} } }, s, 13, callbacks, moving);
assert(iconed[1] == 'ability:1058', 'Burning Strike\'s icon is ability 1058: ' .. tostring(iconed[1]));

-- The second round: the best closer's mark, the flash as the window opens, the level's tag, the damage floating up,
-- the ring on the big badge, the badge over the mob and the log's and list's icons and shapes.
local fresh_art = chains.tidy('skillchain', {});
assert(fresh_art.show_best and fresh_art.show_go_cue and fresh_art.show_pill and fresh_art.show_float and chains.tidy('burst', {}).show_ring
    and chains.tidy('chain_list', {}).show_symbols and chains.tidy('chain_log', {}).show_icons and chains.tidy('chain_log', {}).show_symbols,
    'They start on.');
local box = require('ui.element_box');
local real_text, texts = box.text, {};
box.text = function(list, look, value, ...) texts[#texts + 1] = value; return real_text(list, look, value, ...); end;
local function wrote(value) for _, text in ipairs(texts) do if text == value then return true; end end return false; end
local function counted(t, key, on)
    s.skillchain[key] = on;
    texts = {};
    local calls = drawn_calls(t);
    return calls;
end
for _, id in ipairs({ 'skillchain', 'burst' }) do s[id].preview = true; end
s.skillchain.show_float, s.skillchain.show_go_cue = false, false;
-- The best closer: Savage Blade is ready and first, so it gets the gold mark.
local with_best, without_best = counted(13, 'show_best', true), counted(13, 'show_best', false);
assert(with_best['draw:AddRectFilled'] - without_best['draw:AddRectFilled'] == 1 and with_best['draw:AddRect'] - without_best['draw:AddRect'] == 1,
    'The first ready closer is marked.');
-- The tag takes the words' place.
local tagged = counted(13, 'show_pill', true);
assert(wrote('Lv 2') and not wrote('Sample Mob: Fusion, level 2'), 'Fusion shows Lv 2 on its tag, without the words.');
counted(13, 'show_pill', false);
assert(wrote('Sample Mob: Fusion, level 2') and not wrote('Lv 2'), 'With the tag off the words come back.');
s.skillchain.show_pill = true;
-- The flash: just after the wait ends, the first line and the bar.
local open_at = chains.samples(9).chain.open_at;
local cue_on, cue_off = counted(open_at + 0.1, 'show_go_cue', true), counted(open_at + 0.1, 'show_go_cue', false);
assert(cue_on['draw:AddRectFilled'] - cue_off['draw:AddRectFilled'] == 2, 'The first line and the bar flash as the window opens.');
local cue_late = counted(open_at + 2, 'show_go_cue', true);
assert(cue_late['draw:AddRectFilled'] == counted(open_at + 2, 'show_go_cue', false)['draw:AddRectFilled'], 'And not after.');
-- The damage floats for a moment after the chain forms.
counted(9.3, 'show_float', true);
assert(wrote('412'), 'Fusion\'s 412 floats up as it forms.');
counted(13, 'show_float', true);
assert(not wrote('412'), 'Then it\'s gone.');
counted(9.3, 'show_float', false);
assert(not wrote('412'), 'Turned off, it doesn\'t float.');
-- The ring on the big badge.
s.burst.show_big, s.burst.show_ring = true, true;
local ring_on = drawn_calls(13);
s.burst.show_ring = false;
local ring_off = drawn_calls(13);
assert((ring_on['draw:AddLine'] or 0) - (ring_off['draw:AddLine'] or 0) >= 10, 'The ring is drawn round the badge.');
s.burst.show_big, s.burst.show_ring = false, true;
-- The log's icons: Shoulder Tackle's, Fire III's and Raging Rush's.
for _, id in ipairs(chains.IDS) do s[id].preview = id == 'chain_log'; end
drawn_calls(13);
assert(table.concat(iconed, ',') == 'ability:2,spell:146,ability:86', 'The log has each line\'s icon: ' .. table.concat(iconed, ','));
s.chain_log.show_icons = false;
drawn_calls(13);
assert(#iconed == 0, 'Turned off, it has none.');
s.chain_log.show_icons = true;
-- The list's dot: one filled dot for the sample chain, gone with its shapes off.
s.chain_log.preview, s.chain_list.preview = false, true;
local list_on = drawn_calls(13);
s.chain_list.show_symbols = false;
local list_off = drawn_calls(13);
assert(list_on['draw:AddRectFilled'] - list_off['draw:AddRectFilled'] >= 1 and (list_on['draw:AddTriangleFilled'] or 0) > 0
    and (list_off['draw:AddTriangleFilled'] or 0) == 0, 'The chain list has the dot and Fusion\'s shapes.');
s.chain_list.show_symbols, s.chain_list.preview = true, false;
-- The badge over the mob: its shapes after the name and its dots under it.
local imgui, overhead = require('imgui'), require('core.overhead');
local real_background, real_plan = imgui.GetBackgroundDrawList, overhead.plan;
imgui.GetBackgroundDrawList = function() return imgui.GetWindowDrawList(); end;
local live = chains.samples(13).chain;
overhead.plan = { valid = true, count = 1, units = { { id = live.target, x = 400, y = 300 } } };
s.skillchain.show_badge, s.skillchain.enabled = true, true;
for _, id in ipairs(chains.IDS) do s[id].preview = false; end
MOCK.imgui_calls = {};
display.draw({ skillchains = { chain = live, yours = {}, party = {}, incoming = {}, spells = {}, on_players = {}, list = {}, log = {} } }, s, 13, callbacks, moving);
local badge_calls = {};
for _, call in ipairs(MOCK.imgui_calls) do badge_calls[call[1]] = (badge_calls[call[1]] or 0) + 1; end
assert((badge_calls['draw:AddTriangleFilled'] or 0) >= 2, 'The badge and the display both have Fusion\'s flame.');

-- Magic burst in the Skillchain display: on by default, one line, the time on the dots' row, the lines between parts,
-- and Only show mine.
local merged = chains.tidy('skillchain', {});
assert(merged.show_burst and merged.show_burst_time and merged.show_dividers and merged.only_mine == false,
    'Magic burst shows in Skillchain, with its time and the lines between parts; Only show mine starts off.');
s.skillchain.show_badge, s.skillchain.show_burst, s.skillchain.only_mine = false, true, false;
s.skillchain.show_steps, s.skillchain.show_burst_time, s.skillchain.show_dividers = true, true, true;
s.burst.show_big, s.burst.show_icons, s.burst.show_letters, s.burst.show_fit = false, true, false, false;
s.burst.enabled, s.skillchain.preview, s.burst.preview = true, true, true;
local function merged_draw(t) texts = {}; return drawn_calls(t); end
local countdown_text = require('ui.countdown_text');
local real_countdown = countdown_text.draw;
countdown_text.draw = function(list, font, value, ...) texts[#texts + 1] = value; return real_countdown(list, font, value, ...); end;
local function wrote_start(prefix) for _, text in ipairs(texts) do if text:sub(1, #prefix) == prefix then return true; end end return false; end
local burst_words = 'Burst +' .. tostring(chains.bonus(1)) .. '%, step 1, 1 so far';
local with_rules = merged_draw(13);
assert(wrote(burst_words), 'The burst is one line in Skillchain: ' .. burst_words);
assert(not wrote('Fusion'), 'And the Magic burst display is hidden.');
assert(table.concat(iconed, ',') == 'ability:42,ability:41,ability:42,spell:146,spell:29', 'Your spells are icons on the burst line: ' .. table.concat(iconed, ','));
assert(wrote_start('Burst ends '), 'The time left to burst is on the dots\' row.');
s.skillchain.show_dividers = false;
local without_rules = merged_draw(13);
assert(with_rules['draw:AddRectFilled'] - without_rules['draw:AddRectFilled'] == 2, 'A line before the closers and one before the burst.');
s.skillchain.show_dividers, s.skillchain.show_burst_time = true, false;
merged_draw(13);
assert(not wrote_start('Burst ends ') and wrote(burst_words), 'With its time off, the burst line stays and the time goes.');
s.skillchain.show_burst_time, s.skillchain.show_steps = true, false;
merged_draw(13);
local bare_time = false;
for _, text in ipairs(texts) do if text:match('^%d+%.%d$') then bare_time = true; end end
assert(not wrote_start('Burst ends ') and bare_time, 'With the dots off, the time goes on the burst line instead.');
s.skillchain.show_steps, s.burst.show_icons = true, false;
merged_draw(13);
assert(wrote('Fire III'), 'With spell icons off, the burst line names the spells, as room allows.');
s.burst.show_icons, s.burst.show_bonus, s.burst.show_count = true, false, false;
merged_draw(13);
assert(wrote('Burst') and not wrote(burst_words), 'Magic burst\'s own ticks pick what the line shows.');
s.burst.show_bonus, s.burst.show_count = true, true;
s.burst.show_big, s.burst.show_ring = true, true;
local merged_ring = merged_draw(13);
s.burst.show_big = false;
assert((merged_ring['draw:AddLine'] or 0) - (merged_draw(13)['draw:AddLine'] or 0) >= 10, 'The big badge and its ring go at the top of Skillchain.');
s.skillchain.only_mine = true;
merged_draw(13);
assert(table.concat(iconed, ',') == 'ability:42,ability:41,spell:146,spell:29' and not wrote_start('Bramble readies'),
    'Only show mine leaves out the party\'s closers and the skills others ready: ' .. table.concat(iconed, ','));
s.skillchain.only_mine = false;
s.burst.enabled = false;
merged_draw(13);
assert(not wrote(burst_words) and not wrote('Fusion'), 'With Magic burst off, neither shows it.');
s.burst.enabled, s.skillchain.show_burst = true, false;
merged_draw(13);
assert(wrote('Fusion') and not wrote(burst_words), 'Unticked, Magic burst has its own display again.');
-- Chain list's other mobs: one line each at the foot of Skillchain, the followed mob left out, and Chain list hidden.
s.skillchain.show_burst, s.skillchain.show_others = true, true;
local crab_line = 'Sample Crab: Scission, level 1';
s.chain_list.enabled, s.chain_list.preview, s.chain_list.show_letters = true, true, false;
merged_draw(13);
assert(chains.tidy('skillchain', {}).show_others, 'Other mobs show in Skillchain by default.');
assert(wrote(crab_line), 'The other mob is a line in Skillchain.');
local followed_lines = 0;
for _, text in ipairs(texts) do if text:sub(1, 11) == 'Sample Mob:' then followed_lines = followed_lines + 1; end end
assert(not wrote('Chains  /  Sample') and followed_lines == 1, 'The followed mob is not listed again, and Chain list is hidden.');
s.skillchain.only_mine = true;
merged_draw(13);
assert(not wrote(crab_line), 'Only show mine leaves out other mobs.');
s.skillchain.only_mine = false;
s.chain_list.enabled = false;
merged_draw(13);
assert(not wrote(crab_line), 'With Chain list off, no other mobs show.');
s.chain_list.enabled, s.skillchain.show_others = true, false;
merged_draw(13);
assert(wrote('Chains  /  Sample') or wrote(crab_line), 'Unticked, Chain list has its own display again.');
s.chain_list.preview, s.chain_list.enabled, s.skillchain.show_others = false, false, true;
-- Chain log's lines at the foot of Skillchain, by its own ticks, and Chain log hidden.
s.skillchain.show_log, s.chain_log.enabled, s.chain_log.preview, s.chain_log.show_icons = true, true, true, true;
merged_draw(13);
assert(chains.tidy('skillchain', {}).show_log, 'The log shows in Skillchain by default.');
assert(wrote_start('Aster bursts ') and wrote_start('Bramble: Raging Rush started it over') and not wrote('Chain log  /  Sample'),
    'The log is in Skillchain, and Chain log is hidden.');
assert(table.concat(iconed, ','):find('ability:2,spell:146,ability:86', 1, true), 'Its lines keep their icons: ' .. table.concat(iconed, ','));
s.chain_log.show_resets = false;
merged_draw(13);
assert(not wrote_start('Bramble: Raging Rush started it over'), 'The ticks of Chain log pick its lines.');
s.chain_log.show_resets = true;
s.skillchain.show_log = false;
merged_draw(13);
assert(wrote('Chain log  /  Sample'), 'Unticked, Chain log has its own display again.');
s.chain_log.enabled = false;
s.skillchain.show_log = true;
merged_draw(13);
assert(not wrote_start('Aster bursts ') and not wrote('Chain log  /  Sample'), 'With Chain log off, neither shows it.');
s.chain_log.preview = false;
-- An opened chain shows its properties' shapes: Scission's earth block.
do
    local opened = {};
    for key, value in pairs(chains.samples(13).chain) do opened[key] = value; end
    opened.tier, opened.chain, opened.properties, opened.step = 0, nil, { 4 }, 0;
    local opened_view = { chain = opened, yours = {}, party = {}, incoming = {}, spells = {}, on_players = {}, list = {}, log = {} };
    for _, id in ipairs(chains.IDS) do s[id].preview = false; end
    s.skillchain.show_symbols, s.skillchain.show_steps, s.skillchain.show_timer = true, false, false;
    local function opened_calls()
        texts, MOCK.imgui_calls = {}, {};
        display.draw({ skillchains = opened_view }, s, 13, callbacks, moving);
        local calls = {};
        for _, call in ipairs(MOCK.imgui_calls) do calls[call[1]] = (calls[call[1]] or 0) + 1; end
        return calls;
    end
    local with_shapes = opened_calls();
    assert(wrote('Sample Mob: Opened: Scission'), 'The opened chain is named.');
    s.skillchain.show_symbols = false;
    local without_shapes = opened_calls();
    assert((with_shapes['draw:AddRectFilled'] or 0) - (without_shapes['draw:AddRectFilled'] or 0) == 1, 'Scission shows its earth block.');
    s.skillchain.show_symbols, s.skillchain.show_steps, s.skillchain.show_timer = true, true, true;
end
-- In the log, a burst that did damage ends in the damage, and an enfeeble's ends at its spell.
do
    local bursting = chains.new();
    bursting:observe(skill(100, self_id, BURNING_BLADE, {}), 100, snapshot, s.skillchain);
    bursting:observe(skill(105.5, self_id, SHOULDER_TACKLE, { added = 293, added_param = 412 }), 105.5, snapshot, s.skillchain);
    for _, cast in ipairs({ { 146, 252, 880 }, { 56, 268, 13 } }) do
        local packet = action(self_id, 4, cast[1], { { id = mob, message = cast[2], param = cast[3] } });
        bursting:observe(chain_rows(observer.read(packet, 107, snapshot), 'chain_burst')[1], 107, snapshot, s.skillchain);
    end
    s.skillchain.show_log, s.chain_log.enabled, s.chain_log.show_bursts = false, true, true;
    texts = {};
    display.draw({ skillchains = bursting:refresh(107, s, snapshot) }, s, 107, callbacks, moving);
    -- A name the client doesn't have yet isn't kept as a number.
    local resources = AshitaCore.GetResourceManager;
    AshitaCore.GetResourceManager = function() return {}; end;
    assert(chains.skill_name('spell', 999) == 'Skill 999', 'With no name it goes by its number.');
    AshitaCore.GetResourceManager = function() return { GetSpellById = function(_, id) return id == 999 and { Name = { 'Late Spell' } } or nil; end }; end;
    assert(chains.skill_name('spell', 999) == 'Late Spell', 'Once the client has the name, that shows: ' .. chains.skill_name('spell', 999));
    AshitaCore.GetResourceManager = resources;
    local fire, slow = chains.skill_name('spell', 146), chains.skill_name('spell', 56);
    assert(wrote('Tester bursts ' .. fire .. ' 880'), 'Fire III has its damage: ' .. table.concat(texts, ' | '));
    assert(wrote('Tester bursts ' .. slow), 'Slow has no number: ' .. table.concat(texts, ' | '));
    s.skillchain.show_log, s.chain_log.enabled = true, false;
end
-- A plain line too long for the box wraps at spaces onto rows that each fit, and the box grows a row for each.
do
    local elements, metrics = require('ui.elements'), require('ui.text_metrics');
    local long = {};
    for key, value in pairs(chains.samples(13).chain) do long[key] = value; end
    local long_view = { chain = long, yours = {}, party = {}, incoming = {}, spells = {}, on_players = {}, list = {}, log = {} };
    for _, id in ipairs(chains.IDS) do s[id].preview = false; end
    local width, height, reason = s.skillchain.width, s.skillchain.height, s.skillchain.show_reason;
    s.skillchain.width, s.skillchain.height, s.skillchain.show_reason = 200, 0, true;
    local function tall(why)
        long.reason = why;
        texts = {};
        display.draw({ skillchains = long_view }, s, 13, callbacks, moving);
        return assert(elements.drawn('skillchain'), 'Fixture: the display draws.').height;
    end
    local short = tall('no');
    local full = 'Started over: Savage Blade has no property that combines with Fusion, so the chain is gone';
    local grown = tall(full:sub(15));
    local first;
    for index, value in ipairs(texts) do if value:sub(1, 13) == 'Started over:' then first = index; break; end end
    assert(first and not wrote(full), 'The long line is not drawn as one.');
    local rows, joined = {}, '';
    for index = first, #texts do
        rows[#rows + 1] = texts[index];
        joined = table.concat(rows, ' ');
        if #joined >= #full then break; end
    end
    local size = s.style.font_size * s.style.scale;
    for _, row in ipairs(rows) do
        assert(metrics.width(s.style.font, row, size, size) <= 200 - 16 * s.style.scale, 'Each row fits: ' .. row);
    end
    assert(joined == full and #rows >= 2, 'Its rows, joined at spaces, are the whole line: ' .. joined);
    local line = size + 4 * s.style.scale;
    assert(math.abs(grown - short - (#rows - 1) * line) < 0.01, 'The box grows a row for each extra row: ' .. short .. ' to ' .. grown);
    long.reason = nil;
    s.skillchain.width, s.skillchain.height, s.skillchain.show_reason = width, height, reason;
end
-- The skill lines get the shapes of the chain each makes. Shapes in place of chain names leaves the chain to its
-- shapes, and Name the skill in place of the mob starts with the last skill that landed. Both new ticks start off.
do
    local fresh = chains.tidy('skillchain', {});
    assert(fresh.shapes_only == false and fresh.name_skill == false, 'Both new ticks start off.');
    for _, id in ipairs(chains.IDS) do s[id].preview = false; end
    local sample = chains.samples(13);
    local plain = { chain = sample.chain, yours = {}, party = {}, incoming = {}, spells = {}, on_players = {}, list = {}, log = {} };
    local skills = { chain = sample.chain, yours = sample.yours, party = sample.party, incoming = {}, spells = {}, on_players = {}, list = {}, log = {} };
    local config = s.skillchain;
    local kept = { config.show_symbols, config.show_icons, config.show_pill, config.show_burst, config.show_others, config.show_log };
    config.show_icons, config.show_burst, config.show_others, config.show_log = false, false, false, false;
    local function shapes(view)
        texts, MOCK.imgui_calls = {}, {};
        config.show_symbols = true;
        display.draw({ skillchains = view }, s, 13, callbacks, moving);
        local on = #MOCK.imgui_calls;
        MOCK.imgui_calls = {};
        config.show_symbols = false;
        display.draw({ skillchains = view }, s, 13, callbacks, moving);
        local off = #MOCK.imgui_calls;
        config.show_symbols = true;
        return on - off;
    end
    -- Light (fire, wind, thunder, light) for Savage Blade, yours and the party's, Gravitation (earth, dark) for Swift
    -- Blade, against the same lines making a chain with no elements.
    local function blank(rows)
        local out = {};
        for index, row in ipairs(rows) do
            out[index] = {};
            for key, value in pairs(row) do out[index][key] = value; end
            out[index].result = 99;
        end
        return out;
    end
    local nameless = { chain = sample.chain, yours = blank(sample.yours), party = blank(sample.party), incoming = {}, spells = {}, on_players = {}, list = {}, log = {} };
    local with, without = shapes(skills), shapes(nameless);
    assert(with > without, 'The skill lines draw shapes too: ' .. with .. ' against ' .. without);
    texts = {};
    display.draw({ skillchains = skills }, s, 13, callbacks, moving);
    assert(wrote('Savage Blade > Light') and wrote('Aster: Savage Blade > Light'), 'Off, the chain keeps its name.');
    config.shapes_only = true;
    texts = {};
    display.draw({ skillchains = skills }, s, 13, callbacks, moving);
    assert(wrote('Savage Blade >') and wrote('Aster: Savage Blade >') and not wrote('Savage Blade > Light'), 'On, the shapes stand for the name.');
    config.show_symbols = false;
    texts = {};
    display.draw({ skillchains = skills }, s, 13, callbacks, moving);
    assert(wrote('Savage Blade > Light'), 'With no shapes, the name stays.');
    config.show_symbols, config.shapes_only = true, false;
    -- The first line: the last skill that landed in place of the mob, with no Opened.
    config.show_pill = false;
    texts = {};
    display.draw({ skillchains = plain }, s, 13, callbacks, moving);
    assert(wrote('Sample Mob: Fusion, level 2'), 'Off, the chain alone.');
    config.name_skill = true;
    texts = {};
    display.draw({ skillchains = plain }, s, 13, callbacks, moving);
    assert(wrote('Shoulder Tackle: Fusion, level 2') and not wrote('Sample Mob: Fusion, level 2'), 'On, the last skill in place of the mob.');
    local opened = {};
    for key, value in pairs(sample.chain) do opened[key] = value; end
    opened.tier, opened.chain, opened.properties, opened.step, opened.route = 0, nil, { 4 }, 0, { { skill = 'Fast Blade', actor = 'Aster' } };
    plain.chain = opened;
    texts = {};
    display.draw({ skillchains = plain }, s, 13, callbacks, moving);
    assert(wrote('Fast Blade: Scission') and not wrote('Sample Mob: Opened: Scission'), 'An opened chain starts with its opener, with no Opened.');
    opened.route = {};
    texts = {};
    display.draw({ skillchains = plain }, s, 13, callbacks, moving);
    assert(wrote('Sample Mob: Opened: Scission'), 'With no skill known, Opened stays.');
    config.name_skill = false;
    config.show_symbols, config.show_icons, config.show_pill, config.show_burst, config.show_others, config.show_log = kept[1], kept[2], kept[3], kept[4], kept[5], kept[6];
end
s.skillchain.show_burst, s.skillchain.preview, s.burst.preview = true, false, false;
countdown_text.draw = real_countdown;
imgui.GetBackgroundDrawList, overhead.plan = real_background, real_plan;
box.text = real_text;
recast_icons.draw = real_icon_draw;
s.skillchain.show_badge, s.skillchain.show_letters, s.burst.show_letters, s.burst.show_big = true, true, true, true;

-- Your own closers: your avatar's blood pacts up to its level, and the blue magic you have set.
local BURNING_STRIKE, DOUBLE_PUNCH, ROCK_THROW, RAGE_TIMER = 546, 547, 560, 173;
assert(DATA.pet_skills[BURNING_STRIKE].avatar == 'Ifrit' and DATA.pet_skills[BURNING_STRIKE].level == 23
    and DATA.pet_skills[BURNING_STRIKE].timer == RAGE_TIMER, 'Burning Strike is Ifrit\'s, from level 23, on the Rage timer.');
assert(DATA.pet_skills[ROCK_THROW].avatar == 'Titan', 'Rock Throw is Titan\'s.');
assert(DATA.pet_skills[521] == nil, 'Cait Sith\'s pacts are past the era.');
local saved_memory = AshitaCore.GetMemoryManager;
local smn_level, rage_left, learned = 30, 0, {};
local fake_player = { HasWeaponSkill = function() return false; end, HasSpell = function(_, id) return learned[id] == true; end,
    GetMainJob = function() return 15; end, GetMainJobLevel = function() return smn_level; end,
    GetSubJob = function() return 16; end, GetSubJobLevel = function() return 37; end };
local fake_recast = { GetAbilityTimerId = function(_, slot) return slot == 3 and RAGE_TIMER or 0; end,
    GetAbilityTimer = function(_, slot) return slot == 3 and rage_left or 0; end };
AshitaCore.GetMemoryManager = function()
    return { GetPlayer = function() return fake_player; end, GetRecast = function() return fake_recast; end };
end;
local function yours_named(rows, name)
    for _, row in ipairs(rows) do if row.name == name then return row; end end
end
local own = chains.new();
snapshot.pet = { name = 'Ifrit' };
own:observe(skill(200, ally, BURNING_BLADE, {}), 200, snapshot, s.skillchain);
view = own:refresh(204, s, snapshot);
local pact = yours_named(view.yours, 'Burning Strike');
assert(pact and pact.result == FUSION and pact.source == 'pet' and pact.ready, 'Ifrit out at 30: Burning Strike on Liquefaction makes Fusion.');
assert(not yours_named(view.yours, 'Rock Throw') and not yours_named(view.yours, 'Double Punch'),
    'Another avatar\'s pacts aren\'t listed, nor one that doesn\'t combine.');
rage_left = 1800;
view = own:refresh(204.5, s, snapshot);
assert(yours_named(view.yours, 'Burning Strike').ready == false, 'Dimmed while Blood Pact: Rage is on its recast.');
rage_left, smn_level = 0, 20;
view = own:refresh(210, s, snapshot);
assert(not yours_named(view.yours, 'Burning Strike'), 'Under level 23 Ifrit doesn\'t have Burning Strike.');
snapshot.pet = nil;
view = own:refresh(216, s, snapshot);
assert(#view.yours == 0, 'With no avatar out, no pacts.');
own:forget_all();
-- The spells you can burst with are asked about once for each step of the chain, not on each refresh. Only whether each
-- fits the time left changes in between. Fire is 2.25 seconds to cast on Phoenix, Fire III 6. Blue magic is asked about
-- for your closers every 5 seconds apart from this, so it isn't counted.
local asked, has_spell = 0, fake_player.HasSpell;
fake_player.HasSpell = function(player, id) if not DATA.blue[id] then asked = asked + 1; end return has_spell(player, id); end;
local bursting, spells_shown = chains.new(), s.burst.show_spells;
learned[144], learned[146], s.burst.show_spells = true, true, true;
bursting:observe(skill(300, ally, BURNING_BLADE, {}), 300, snapshot, s.skillchain);
bursting:observe(skill(303.5, self_id, SHOULDER_TACKLE, { added = 293, added_param = 412 }), 303.5, snapshot, s.skillchain);
view = bursting:refresh(303.5, s, snapshot);
local first = asked;
local function spell_named(id) for _, spell in ipairs(view.spells) do if spell.id == id then return spell; end end end
assert(first > 0 and spell_named(144) and spell_named(146) and spell_named(146).fits, 'Fusion: Fire and Fire III, and Fire III fits.');
view = bursting:refresh(304, s, snapshot);
view = bursting:refresh(305, s, snapshot);
assert(asked == first and spell_named(144) and #view.spells == 2, 'The same step asks nothing again: ' .. (asked - first));
local left = view.chain.burst;
view = bursting:refresh(305 + left - 3, s, snapshot);
assert(asked == first and spell_named(144).fits and not spell_named(146).fits, 'With 3 seconds left Fire still fits and Fire III doesn\'t.');
bursting:observe(skill(306, ally, BURNING_BLADE, { added = 288, added_param = 500 }), 306, snapshot, s.skillchain);
view = bursting:refresh(306, s, snapshot);
assert(asked > first, 'The next step asks again.');
fake_player.HasSpell, learned[144], learned[146], s.burst.show_spells = has_spell, nil, nil, spells_shown;
-- Blue magic that would close Liquefaction, under Chain Affinity: every learned one until the game sends the set, then
-- the set ones alone.
local closers = {};
for id, props in pairs(DATA.blue) do
    if chains.combine({ LIQUEFACTION }, props) then closers[#closers + 1] = id; end
end
table.sort(closers);
assert(#closers >= 2, 'At least two blue spells close Liquefaction.');
learned[closers[1]], learned[closers[2]] = true, true;
snapshot.self_effects = { { effect = 164 } };
local function count_blue(rows)
    local found = 0;
    for _, row in ipairs(rows) do if row.source == 'blue' then found = found + 1; end end
    return found;
end
own:observe(skill(220, ally, BURNING_BLADE, {}), 220, snapshot, s.skillchain);
view = own:refresh(224, s, snapshot);
assert(count_blue(view.yours) == 2, 'Before the set is known, every learned one.');
local bytes = MOCK.bytes(0x9C);
bytes[0x04], bytes[0x05], bytes[0x08] = 16, 0, closers[1] - 0x200;
require('core.dispel').packet(MOCK.packet(0x044, bytes));
view = own:refresh(224.5, s, snapshot);
assert(count_blue(view.yours) == 1, 'Once the game sends the set, the set one alone.');
-- Azure Lore neither lets blue magic close a chain nor burst on Phoenix.
snapshot.self_effects = { { effect = 163 } };
view = own:refresh(224.6, s, snapshot);
assert(count_blue(view.yours) == 0, 'Under Azure Lore alone, none.');
local blue_burst;
for id, info in pairs(DATA.bursts) do if info.kind == 'blue' and info.element == 1 and (not blue_burst or id < blue_burst) then blue_burst = id; end end
learned[blue_burst], s.burst.show_spells = true, true;
own:observe(skill(225, self_id, SHOULDER_TACKLE, { added = 293, added_param = 412 }), 225, snapshot, s.skillchain);
view = own:refresh(225.1, s, snapshot);
assert(view.chain.burst and not spell_named(blue_burst), 'Nor can one burst under it.');
snapshot.self_effects = { { effect = 165 } };
view = own:refresh(225.2, s, snapshot);
assert(spell_named(blue_burst), 'Under Burst Affinity it can.');
learned[blue_burst], s.burst.show_spells = nil, spells_shown;
-- Another player's blue magic is read the same way: Azure Lore (93) lets nothing through, Chain Affinity (94) one spell.
local function blue_cast(t) return chain_rows(observer.read(action(ally, 4, closers[1], { { id = mob, message = 2, param = 200 } }), t, snapshot), 'chain_skill')[1]; end
observer.read(action(ally, 6, 93, { { id = ally, message = 100, param = 163 } }), 226, snapshot);
assert(blue_cast(227) == nil, 'A member\'s blue magic under Azure Lore touches no chain.');
observer.read(action(ally, 6, 94, { { id = ally, message = 100, param = 164 } }), 228, snapshot);
assert(blue_cast(229) and blue_cast(230) == nil, 'Under Chain Affinity the first one does, and takes it off.');
-- Yours goes by your listing, and Azure Lore there lets nothing through either.
local function own_cast(t) return chain_rows(observer.read(action(self_id, 4, closers[1], { { id = mob, message = 2, param = 200 } }), t, snapshot), 'chain_skill')[1]; end
snapshot.self_effects = { { effect = 163 } };
assert(own_cast(231) == nil, 'Your blue magic under Azure Lore touches no chain.');
snapshot.self_effects = { { effect = 164 } };
assert(own_cast(232), 'Under Chain Affinity it does.');
snapshot.self_effects = {};
-- It lasts 30 seconds, and one that did no damage touches no chain and leaves it on.
observer.read(action(ally, 6, 94, { { id = ally, message = 100, param = 164 } }), 240, snapshot);
assert(blue_cast(272) == nil, 'Chain Affinity runs out.');
observer.read(action(ally, 6, 94, { { id = ally, message = 100, param = 164 } }), 280, snapshot);
local missed = chain_rows(observer.read(action(ally, 4, closers[1], { { id = mob, message = 2, param = 0 } }), 281, snapshot), 'chain_skill')[1];
assert(missed and not missed.landed and blue_cast(282).landed, 'Blue magic for 0 touches no chain, and the next one still counts.');
-- It's kept for 32 players at most: past that they're all forgotten, so a crowd's never piles up.
for id = 2001, 2033 do observer.read(action(id, 6, 94, { { id = id, message = 100, param = 164 } }), 290, snapshot); end
local function crowd_cast(id) return chain_rows(observer.read(action(id, 4, closers[1], { { id = mob, message = 2, param = 200 } }), 291, snapshot), 'chain_skill')[1]; end
assert(not crowd_cast(2001) and crowd_cast(2033), 'The 33rd starts the list over.');
-- Only party and alliance members' weapon skills are kept: a player passing by isn't.
local passing, stranger, member = chains.new(), 1003, 1004;
snapshot.party[2] = { id = member, name = 'Rowan', scope = 'alliance', zone = 102, slot = 6 };
passing:observe(skill(230, stranger, SAVAGE_BLADE, { id = other_mob }), 230, snapshot, s.skillchain);
passing:observe(skill(231, member, SAVAGE_BLADE, { id = other_mob }), 231, snapshot, s.skillchain);
passing:observe(skill(232, ally, FAST_BLADE, { id = other_mob }), 232, snapshot, s.skillchain);
assert(passing.learned[stranger] == nil, 'A player outside the party and alliance isn\'t kept.');
assert(passing.learned[member] and passing.learned[member][SAVAGE_BLADE] and passing.learned[ally] and passing.learned[ally][FAST_BLADE],
    'An alliance member and a party member are.');
snapshot.party[2] = nil;
snapshot.self_effects = {};
AshitaCore.GetMemoryManager = saved_memory;
reader.watching = false;
