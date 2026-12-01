-- The Ranged display (core/ranged.lua, ui/ranged_display.lua): the gear rules, the distance cost and the bands it
-- draws by Phoenix's ranged_utilities.lua, the watch reading your gear, your target and both places, your aim and
-- shots read from 0x028 only while the display is on, the settings tidy, and the display drawing its bands and line.
local ranged = require('core.ranged');
local DATA = require('data.ranged');
local observer = require('core.observer');
local LONGBOW, ARROW, SHURIKEN, SHORTBOW = 17160, 17318, 17279, nil;
for id, row in pairs(DATA.weapons) do if row[1] == 25 and row[2] == 0 and row[4] > 0 and not SHORTBOW then SHORTBOW = id; end end

-- Gear: a bow needs its ammo, throwing ammo goes alone, and the weapon kind picks the window.
local gear = ranged.gear(LONGBOW, ARROW);
assert(gear and gear.kind == 'longbow' and gear.start == 6 and gear.finish == 9.5, 'A longbow has the longbow window.');
assert(gear.aim_delay == 540 and gear.tp_delay == 540 + 120 and gear.uses_ammo, 'A bow aims by its delay, gives TP by both and uses ammo.');
assert(ranged.gear(LONGBOW, nil) == nil, 'A bow with no ammo can\'t shoot.');
assert(ranged.gear(nil, ARROW) == nil, 'Arrows alone can\'t be thrown.');
assert(ranged.gear(nil, nil) == nil and ranged.gear(12345, ARROW) == nil, 'An empty or non-ranged slot can\'t shoot.');
local thrown = ranged.gear(nil, SHURIKEN);
assert(thrown and thrown.kind == 'throwing' and thrown.uses_ammo and thrown.aim_delay == 294 and thrown.tp_delay == 294,
    'Throwing ammo alone throws, by its own delay.');
assert(ranged.gear(SHORTBOW, ARROW).kind == 'shortbow', 'Sub skill 0 archery is a shortbow.');
local boomerang = ranged.gear(SHURIKEN, nil);
assert(boomerang and boomerang.kind == 'throwing' and not boomerang.uses_ammo, 'A throwing weapon in the ranged slot uses no ammo.');
local yoichi;
for id in pairs(DATA.items) do yoichi = id; break; end
if DATA.weapons[yoichi] then
    local own = ranged.gear(yoichi, ARROW);
    assert(own.start == DATA.items[yoichi][1] and own.finish == DATA.items[yoichi][2], 'Yoichinoyumi has its own window.');
end

-- TP by the era formula: 660 delay gives 154.
assert(ranged.tp(660) == 154 and ranged.tp(294) == 77 and ranged.tp(180) == 50, 'TP per hit follows the era formula.');

-- A level 75 Hume (0.4) with a longbow at a mob of 1.2: sweet spot 7.6 to 11.1.
local start, finish = 6 + 0.4 + 1.2, 9.5 + 0.4 + 1.2;
local attack, accuracy = ranged.loss(9.2, start, finish, 75, false);
assert(attack == 0 and accuracy == 0, 'Nothing is lost in the sweet spot.');
attack, accuracy = ranged.loss(25, start, finish, 75, false);
assert(attack == 45 and accuracy == 37, 'At 25 yalms a level 75 loses 20% of 225 attack and half its level in accuracy.');
attack, accuracy = ranged.loss(25, start, finish, 75, true);
assert(attack == 45 and accuracy == 0, 'Sharpshot takes the accuracy loss away.');
attack, accuracy = ranged.loss(0.5, start, finish, 75, false);
assert(attack > 45 and attack <= 57 and accuracy == 0, 'Too close costs attack only, up to 25% of the cap.');

-- The bands the bar draws match the loss everywhere along it.
local edges = ranged.edges(start, finish, 75);
assert(math.abs(edges.near_square - 5.44) < 0.01 and math.abs(edges.far_square - 15.73) < 0.01, 'The squarely edges sit where the loss crosses 15.');
for step = 1, 2500 do
    local d = step / 100;
    local cost = ranged.loss(d, start, finish, 75, false);
    local band = cost == 0 and 'pummel' or cost <= ranged.SQUARELY and 'squarely' or 'plain';
    local drawn = (d >= edges.near and d <= edges.far) and 'pummel'
        or (d >= edges.near_square and d <= edges.far_square) and 'squarely' or 'plain';
    local near_edge = math.abs(d - edges.near_square) < 0.011 or math.abs(d - edges.near) < 0.011
        or math.abs(d - edges.far) < 0.011 or math.abs(d - edges.far_square) < 0.011;
    assert(band == drawn or near_edge, ('At %.2f yalms the bar says %s but the shot %s.'):format(d, drawn, band));
end

-- Observer: your own aim start (12) and its stop, and your shot (2), only while the display is on.
local self_id, mob = 1001, 0x1000010;
local snapshot = { valid = true, id = self_id, zone = 102, name = 'Tester', level = 75, self_effects = {}, party = {},
    entities = { [self_id] = { name = 'Tester', index = 5 }, [mob] = { name = 'Crab', index = 16 } } };
local function action(category, id, message, actor)
    return MOCK.packet(0x028, MOCK.action_bytes(actor or self_id, category, id, { { id = mob, rows = { { message = message } } } }));
end
local function kinds(events)
    local out = {};
    for _, event in ipairs(events) do out[event.kind] = event; end
    return out;
end
observer.ranged = false;
assert(not kinds(observer.read(action(12, 0x6163, 0), 1, snapshot)).ranged_start, 'An aim is read only while the display is on.');
assert(not kinds(observer.read(action(2, 0, 577), 1, snapshot)).ranged_shot, 'A shot is read only while the display is on.');
observer.ranged = true;
local seen = kinds(observer.read(action(12, 0x6163, 0), 2, snapshot));
assert(seen.ranged_start and not seen.ranged_start.stopped, 'Your aim start is read.');
seen = kinds(observer.read(action(12, 0x7073, 0), 3, snapshot));
assert(seen.ranged_start and seen.ranged_start.stopped, 'Your stopped aim is read.');
seen = kinds(observer.read(action(2, 0, 577), 4, snapshot));
assert(seen.ranged_shot and seen.ranged_shot.message == 577, 'Your shot is read with its message.');
assert(not kinds(observer.read(action(12, 0x6163, 0, mob), 5, snapshot)).ranged_start, 'Another\'s aim isn\'t yours.');
observer.ranged = false;

-- The watch: your gear and target from the client, read each frame.
local places = { [5] = { 0, 0, 0, 0 }, [16] = { 9.2, 0, 0, 1.2 } };
local slots = { [2] = LONGBOW, [3] = ARROW };
local stub = {
    GetInventory = function() return {
        GetEquippedItem = function(_, slot) return slots[slot] and { Index = slot } or { Index = 0 }; end,
        GetContainerItem = function(_, _, index) return { Id = slots[index], Count = index == 3 and 87 or 1 }; end,
    }; end,
    GetEntity = function() return {
        GetLocalPositionX = function(_, i) return places[i][1]; end, GetLocalPositionY = function(_, i) return places[i][2]; end,
        GetLocalPositionZ = function(_, i) return places[i][3]; end, GetLocalPositionYaw = function() return 0; end,
        GetModelHitboxSize = function(_, i) return places[i][4]; end, GetRace = function() return 1; end,
        GetServerId = function(_, i) return i == 16 and mob or self_id; end, GetStatus = function() return 0; end,
    }; end,
};
local original = AshitaCore.GetMemoryManager;
AshitaCore.GetMemoryManager = function() return stub; end;
snapshot.target = { id = mob, index = 16, kind = 'monster', name = 'Crab' };
local watch = ranged.new();
assert(watch:refresh(10, nil, snapshot) == watch, 'A refresh hands back the watch for the display.');
local frame = watch:read(10);
assert(frame.shown and math.abs(frame.distance - 9.2) < 1e-9 and frame.band == 'pummel', 'In the sweet spot at 9.2 yalms.');
assert(math.abs(frame.start - start) < 1e-9 and frame.ammo == 87 and frame.kind == 'longbow' and frame.facing == true, 'The watch reads gear, ammo and facing.');
places[16][1] = 14;
assert(watch:read(10).band == 'squarely', 'It follows you each frame, with no refresh.');
places[16][2] = 14;
assert(watch:read(10).facing == false, 'A target 45 degrees off isn\'t faced.');
places[16][1], places[16][2] = 30, 0;
assert(watch:read(10).band == 'out', 'Past 25 yalms is out of range.');
places[16][1] = 9.2;
watch:observe({ kind = 'ranged_start' }, 20);
frame = watch:read(21);
assert(frame.aiming and math.abs(frame.aim_left - 3.5) < 1e-9 and not frame.moved, 'An aim counts down from the weapon\'s delay.');
places[5][1] = 0.5;
assert(watch:read(21).moved, 'Moving over 0.3 yalms during an aim loses the shot.');
places[5][1] = 0;
watch:observe({ kind = 'ranged_shot', message = 577 }, 23);
frame = watch:read(23);
assert(not frame.aiming and frame.last == 'Pummels' and math.abs(frame.aim_time - 3) < 1e-9, 'A shot lands, and its aim is the next estimate.');
watch:observe({ kind = 'ranged_start' }, 30);
watch:observe({ kind = 'ranged_start', stopped = true }, 31);
assert(watch:read(31).last == 'Stopped', 'A stopped aim says so.');
watch:observe({ kind = 'ranged_shot', message = 157 }, 32);
assert(watch:read(32).last == 'Barrage hit', 'A Barrage hit says so, as it carries no pummel or squarely word.');
slots[3] = nil;
watch:refresh(40, nil, snapshot);
assert(not watch:read(40).shown, 'With no ammo the display has nothing to show.');
slots[2] = SHURIKEN;
watch:refresh(40, nil, snapshot);
frame = watch:read(40);
assert(frame.shown and frame.ammo == nil, 'A throwing weapon shoots with no ammo and has no count to show.');
slots[2] = LONGBOW;
snapshot.target.kind = 'player';
slots[3] = ARROW;
watch:refresh(41, nil, snapshot);
assert(watch:read(41).distance == nil, 'Only a monster target is measured.');
AshitaCore.GetMemoryManager = original;

-- Tidy: bad values go back, unknown keys stay, samples go with the display off.
local tidy = ranged.tidy({ enabled = 'yes', preview = true, width = 5, ammo_warn = 500, good_color = 'red', extra = 1 });
assert(tidy.enabled == false and tidy.preview == false and tidy.width == ranged.MIN_WIDTH and tidy.ammo_warn == 99, 'Tidy fixes bad values.');
assert(tidy.extra == 1 and type(tidy.good_color) == 'table' and tidy.show_distance == true, 'Tidy keeps unknown keys and fills defaults.');

-- The display: the sample draws five bands and the line under the bar.
local defaults, theme = require('ui.defaults'), require('ui.theme');
local fonts = require('ui.fonts');
local said = {};
fonts.measure = function(_, text, size) return #text * size * .5 end
fonts.draw = function(_, _, value) said[#said + 1] = value; return true end
local s = defaults.make();
theme.apply(s, 'Phoenix');
s.style.text_shadow, s.style.text_outline = false, false;
assert(s.ranged and s.ranged.enabled == false, 'The display starts off.');
s.ranged.enabled, s.ranged.preview, s.ranged.show_ammo, s.ranged.show_tp = true, true, true, true;
-- The sample is a bow, so it has an ammo count.
MOCK.imgui_calls = {};
require('ui.ranged_display').draw({}, s, 1, {}, { editing = false, screen_width = 1920, screen_height = 1080 });
local fills = 0;
for _, call in ipairs(MOCK.imgui_calls) do if call[1] == 'draw:AddRectFilled' then fills = fills + 1; end end
local text = table.concat(said, '|');
assert(fills >= 6, 'The bar draws its back and five bands.');
assert(text:find('In the sweet spot', 1, true) and text:find('87', 1, true) and text:find('154', 1, true), 'The line, the ammo and the TP show.');

-- Compact: one line and no bar, saying only whether you are in the sweet spot, or which side you are on.
local function compact_draw(distance)
    local real = ranged.sample;
    ranged.sample = function(now)
        local shot = real(now);
        shot.distance = distance;
        shot.attack, shot.accuracy = ranged.loss(distance, shot.start, shot.finish, 75, false);
        shot.band = distance > ranged.RANGE and 'out' or shot.attack == 0 and 'pummel' or shot.attack <= ranged.SQUARELY and 'squarely' or 'plain';
        return shot;
    end;
    said, MOCK.imgui_calls = {}, {};
    require('ui.ranged_display').draw({}, s, 1, {}, { editing = false, screen_width = 1920, screen_height = 1080 });
    ranged.sample = real;
    local bars = 0;
    for _, call in ipairs(MOCK.imgui_calls) do if call[1] == 'draw:AddTriangleFilled' then bars = bars + 1; end end
    -- The sample's SAMPLE tag is the box's, not the display's line.
    return (table.concat(said, '|'):gsub('|?SAMPLE$', '')), bars;
end
s.ranged.compact = true;
local line, marker = compact_draw(9.2);
assert(line == 'In the sweet spot' and marker == 0, 'Compact in the sweet spot is one line with no bar: ' .. line);
assert(compact_draw(6.5) == 'Too close' and compact_draw(13) == 'Too far' and compact_draw(30) == 'Out of range', 'Compact says only which side.');
-- Facing counts only as a shot starts, so an aim under way isn't warned.
s.ranged.show_facing = true;
local real_sample = ranged.sample;
ranged.sample = function(now) local shot = real_sample(now); shot.facing, shot.aiming = false, false; return shot; end;
said, MOCK.imgui_calls = {}, {};
require('ui.ranged_display').draw({}, s, 1, {}, { editing = false, screen_width = 1920, screen_height = 1080 });
assert(table.concat(said, '|'):find('Turn to face it', 1, true), 'Not facing before a shot warns.');
ranged.sample = function(now) local shot = real_sample(now); shot.facing, shot.aiming = false, true; return shot; end;
said = {};
require('ui.ranged_display').draw({}, s, 1, {}, { editing = false, screen_width = 1920, screen_height = 1080 });
ranged.sample = real_sample;
s.ranged.show_facing = false;
assert(not table.concat(said, '|'):find('Turn to face it', 1, true), 'Turning while you aim isn\'t warned.');
s.ranged.compact = false;
line, marker = compact_draw(9.2);
assert(marker == 1 and line:find('Ranged', 1, true), 'Without Compact the title and bar come back.');
assert(ranged.tidy({ compact = 'yes' }).compact == false and ranged.make().compact == false, 'Compact starts off and tidies to off.');
