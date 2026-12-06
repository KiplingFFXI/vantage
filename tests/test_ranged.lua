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
assert(seen.ranged_shot and seen.ranged_shot.message == 577 and seen.ranged_shot.target == mob, 'Your shot is read with its message and the monster it was at.');
assert(not kinds(observer.read(action(12, 0x6163, 0, mob), 5, snapshot)).ranged_start, 'Another\'s aim isn\'t yours.');
observer.ranged = false;

-- The watch: your gear and target from the client, read each frame.
local places = { [5] = { 0, 0, 0, 0 }, [16] = { 9.2, 0, 0, 1.2 }, [17] = { 18, 0, 0, 5 } };
local races, hp, ids, PLAYER = {}, {}, {}, 0x777;
local slots = { [2] = LONGBOW, [3] = ARROW };
local stub = {
    GetInventory = function() return {
        GetEquippedItem = function(_, slot) return slots[slot] and { Index = slot } or { Index = 0 }; end,
        GetContainerItem = function(_, _, index) return { Id = slots[index], Count = index == 3 and 87 or 1 }; end,
    }; end,
    GetEntity = function() return {
        GetLocalPositionX = function(_, i) return places[i][1]; end, GetLocalPositionY = function(_, i) return places[i][2]; end,
        GetLocalPositionZ = function(_, i) return places[i][3]; end, GetLocalPositionYaw = function() return 0; end,
        GetModelHitboxSize = function(_, i) return places[i][4]; end, GetRace = function(_, i) return races[i] or 1; end,
        GetServerId = function(_, i) return ids[i] or i == 16 and mob or i == 17 and PLAYER or self_id; end, GetStatus = function() return 0; end,
        GetHPPercent = function(_, i) return hp[i] or 100; end,
    }; end,
};
local original = AshitaCore.GetMemoryManager;
AshitaCore.GetMemoryManager = function() return stub; end;
-- Item names as your game gives them.
local names = { [ARROW] = 'Wooden Arrow', [SHURIKEN] = 'Shuriken' };
local original_resources = AshitaCore.GetResourceManager;
AshitaCore.GetResourceManager = function() return { GetItemById = function(_, id) return names[id] and { Name = { names[id] } } or nil; end }; end;
snapshot.target = { id = mob, index = 16, kind = 'monster', name = 'Crab' };
local watch = ranged.new();
assert(watch:refresh(10, nil, snapshot) == watch, 'A refresh hands back the watch for the display.');
local frame = watch:read(10);
assert(frame.shown and math.abs(frame.distance - 9.2) < 1e-9 and frame.band == 'pummel', 'In the sweet spot at 9.2 yalms.');
assert(math.abs(frame.start - start) < 1e-9 and frame.ammo == 87 and frame.kind == 'longbow' and frame.facing == true, 'The watch reads gear, ammo and facing.');
assert(frame.ammo_name == 'Wooden Arrow', 'The watch reads the ammo\'s name.');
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
-- Count my hits on this target: what landed and what missed at the monster you have targeted. Shadows aren't counted,
-- and a Barrage counts once.
assert(watch:read(32).shots == nil, 'A shot with no monster read isn\'t counted.');
watch:observe({ kind = 'ranged_shot', message = 352, target = mob }, 33);
watch:observe({ kind = 'ranged_shot', message = 354, target = mob }, 34);
watch:observe({ kind = 'ranged_shot', message = 31, target = mob }, 35);
watch:observe({ kind = 'ranged_shot', message = 157, target = mob }, 36);
frame = watch:read(36);
assert(frame.hits == 2 and frame.shots == 3, ('Two landed of three counted: %s of %s.'):format(tostring(frame.hits), tostring(frame.shots)));
watch:observe({ kind = 'ranged_shot', message = 352, target = mob + 1 }, 37);
assert(watch:read(37).shots == nil, 'A shot at another monster isn\'t this target\'s, so its count goes.');
watch:observe({ kind = 'ranged_shot', message = 354, target = mob }, 38);
frame = watch:read(38);
assert(frame.hits == 0 and frame.shots == 1, 'Back at the first monster, its count starts over.');
-- Its monster dead, the count stays on the corpse. Seen back up with the same id, the count goes.
hp[16] = 0;
watch:refresh(38, nil, snapshot);
frame = watch:read(38);
assert(frame.hits == 0 and frame.shots == 1, 'Its monster dead, the count stays on the corpse: ' .. tostring(frame.shots));
hp[16] = nil;
watch:refresh(39, nil, snapshot);
assert(watch:read(39).shots == nil, 'Its monster seen back up, the count goes.');
watch:observe({ kind = 'ranged_shot', message = 352, target = mob }, 39);
frame = watch:read(39);
assert(frame.hits == 1 and frame.shots == 1, 'One back with the same id starts over: ' .. tostring(frame.shots));
-- The first shot at it after it was seen dead starts over, though it wasn't seen back up.
hp[16] = 0;
watch:refresh(40, nil, snapshot);
hp[16] = nil;
watch:observe({ kind = 'ranged_shot', message = 354, target = mob }, 40);
frame = watch:read(40);
assert(frame.hits == 0 and frame.shots == 1, 'A shot after it was seen dead starts over: ' .. tostring(frame.shots));
-- Out of your spawn list its place is empty, and the count stays. Another in its place ends it.
ids[16] = 0;
watch:refresh(41, nil, snapshot);
ids[16] = nil;
watch:refresh(41, nil, snapshot);
assert(watch:read(41).shots == 1, 'Its place empty for a while, the count stays.');
ids[16] = mob + 0x1000;
watch:refresh(42, nil, snapshot);
ids[16] = nil;
watch:refresh(42, nil, snapshot);
assert(watch:read(42).shots == nil, 'Another monster in its place ends the count, so it goes once its own is back.');
-- A count at a monster you didn't have targeted, as with /ra <bt>, ends with its monster too.
snapshot.target = nil;
watch:refresh(43, nil, snapshot);
watch:observe({ kind = 'ranged_shot', message = 352, target = mob }, 43);
hp[16] = 0;
watch:refresh(44, nil, snapshot);
hp[16] = nil;
watch:refresh(45, nil, snapshot);
snapshot.target = { id = mob, index = 16, kind = 'monster', name = 'Crab' };
watch:refresh(46, nil, snapshot);
assert(watch:read(46).shots == nil, 'A count at a monster you didn\'t have targeted goes once it is seen back up.');
watch:observe({ kind = 'ranged_shot', message = 352, target = mob }, 46);
watch:clear();
assert(watch:read(46).shots == nil, 'A zone change clears the count.');
slots[3] = nil;
watch:refresh(40, nil, snapshot);
assert(not watch:read(40).shown, 'With no ammo the display has nothing to show.');
slots[2] = SHURIKEN;
watch:refresh(40, nil, snapshot);
frame = watch:read(40);
assert(frame.shown and frame.ammo == nil and frame.ammo_name == nil, 'A throwing weapon shoots with no ammo and has no count to show.');
slots[2], slots[3] = nil, SHURIKEN;
watch:refresh(40, nil, snapshot);
assert(watch:read(40).ammo_name == 'Shuriken', 'Throwing ammo has a count, so it gets its name, read again when the ammo changes.');
slots[2] = LONGBOW;
snapshot.target.kind = 'player';
slots[3] = ARROW;
watch:refresh(41, nil, snapshot);
assert(watch:read(41).distance == nil, 'Only a monster target is measured for the bar.');
assert(watch:read(41).near == nil and watch:read(41).cast_out == nil, 'With both ticks off, nothing else is measured.');
-- Show the distance without a ranged weapon and the casting range: any target, with the server's 20 yalms plus both
-- hitboxes. A player's hitbox goes by race, here a Galka's 0.8, not the model's 5.
races[17] = 8;
snapshot.target = { id = PLAYER, index = 17, kind = 'player', name = 'Rowan' };
local near_settings = { ranged = { any_target = true, show_cast = true } };
watch:refresh(42, near_settings, snapshot);
frame = watch:read(42);
assert(frame.distance == nil and math.abs(frame.near - 18) < 1e-9, 'A player is measured with no bar.');
assert(math.abs(frame.cast_out - (18 - 21.2)) < 1e-9, ('A Galka 18 yalms off is 3.2 inside a spell\'s reach: %s.'):format(tostring(frame.cast_out)));
places[17][1] = 22;
assert(math.abs(watch:read(42).cast_out - 0.8) < 1e-9, 'At 22 yalms the Galka is 0.8 out, read each frame.');
slots[2], slots[3] = nil, nil;
watch:refresh(43, near_settings, snapshot);
frame = watch:read(43);
assert(not frame.shown and math.abs(frame.near - 22) < 1e-9, 'With no ranged weapon the target is still measured.');
snapshot.target = { id = mob, index = 16, kind = 'monster', name = 'Crab' };
watch:refresh(44, near_settings, snapshot);
assert(math.abs(watch:read(44).cast_out - (9.2 - 21.6)) < 1e-9, 'A monster\'s hitbox is its model\'s, here 1.2.');
watch:refresh(45, { ranged = { any_target = true } }, snapshot);
frame = watch:read(45);
assert(math.abs(frame.near - 9.2) < 1e-9 and frame.cast_out == nil, 'With the casting range off, only the distance is read.');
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

-- Name my ammo: the name goes before the count while it is on, and only the count shows with it off or with no name.
local function drawn_text()
    said = {};
    require('ui.ranged_display').draw({}, s, 1, {}, { editing = false, screen_width = 1920, screen_height = 1080 });
    return table.concat(said, '|');
end
text = drawn_text();
assert(text:find('87', 1, true) and not text:find('Wooden Arrow', 1, true), 'With Name my ammo off, the line has only the count.');
s.ranged.show_ammo_name = true;
text = drawn_text();
assert(text:find('Wooden Arrow x87', 1, true), 'With Name my ammo on, the name goes before the count: ' .. text);
ranged.sample = function(now) local shot = real_sample(now); shot.ammo_name = nil; return shot; end;
text = drawn_text();
ranged.sample = real_sample;
s.ranged.show_ammo_name = false;
assert(text:find('87', 1, true) and not text:find(' x87', 1, true), 'With no name from the game, the line has only the count.');
assert(ranged.tidy({ show_ammo_name = 'yes' }).show_ammo_name == false, 'Name my ammo starts off.');

-- Count my hits on this target: the line shows the sample's count with the share rounded, and only while it is on.
assert(not drawn_text():find('14 of 16', 1, true), 'With the count off, there is no Hits line.');
s.ranged.show_count = true;
text = drawn_text();
assert(text:find('Hits', 1, true) and text:find('14 of 16 (88%)', 1, true), 'With it on, the Hits line shows: ' .. text);
ranged.sample = function(now) local shot = real_sample(now); shot.hits, shot.shots = nil, nil; return shot; end;
text = drawn_text();
ranged.sample = real_sample;
s.ranged.show_count = false;
assert(not text:find('Hits', 1, true), 'With no shots at this target, there is no Hits line.');
assert(ranged.tidy({ show_count = 'yes' }).show_count == false and ranged.make().show_count == false, 'The count starts off.');
AshitaCore.GetResourceManager = original_resources;
assert(ranged.tidy({ compact = 'yes' }).compact == false and ranged.make().compact == false, 'Compact starts off and tidies to off.');

-- Show if I am in casting range: a line under the bar, In range or how far out.
local function draw_now()
    said, MOCK.imgui_calls = {}, {};
    require('ui.ranged_display').draw({}, s, 1, {}, { editing = false, screen_width = 1920, screen_height = 1080 });
    local bars = 0;
    for _, call in ipairs(MOCK.imgui_calls) do if call[1] == 'draw:AddTriangleFilled' then bars = bars + 1; end end
    return (table.concat(said, '|'):gsub('|?SAMPLE$', '')), bars;
end
s.ranged.show_cast = true;
text = drawn_text();
assert(text:find('Casting range', 1, true) and text:find('In range', 1, true), 'The sample is in casting range: ' .. text);
ranged.sample = function(now) local shot = real_sample(now); shot.cast_out = 2.14; return shot; end;
text = drawn_text();
assert(text:find('2.1 yalms out', 1, true), 'Out of reach says how far: ' .. text);
-- With no ranged weapon: no bar, the distance at the top right and the casting range, but only with any target on.
ranged.sample = function(now)
    local shot = real_sample(now);
    shot.shown, shot.distance, shot.near, shot.cast_out, shot.scavenge = false, nil, 12.4, -5, nil;
    return shot;
end;
local nothing = draw_now();
assert(nothing == '', 'With Show the distance without a ranged weapon off, nothing shows with no weapon: ' .. nothing);
s.ranged.any_target = true;
local plain_line, plain_bars = draw_now();
assert(plain_bars == 0 and plain_line:find('12.4 yalms', 1, true) and plain_line:find('In range', 1, true) and not plain_line:find('87', 1, true),
    'With no weapon there is no bar, and the distance and casting range show: ' .. plain_line);
s.ranged.show_distance = false;
plain_line = draw_now();
s.ranged.show_distance = true;
assert(plain_line:find('12.4 yalms', 1, true), 'With no weapon the distance shows with Show the distance off too: ' .. plain_line);
s.ranged.compact = true;
assert(draw_now() == 'In casting range', 'Compact with no weapon says the casting range.');
s.ranged.show_cast = false;
assert(draw_now() == '12.4 yalms', 'Compact with no weapon and the casting range off says the distance.');
ranged.sample = function(now)
    local shot = real_sample(now);
    shot.shown, shot.distance, shot.near, shot.cast_out, shot.scavenge = false, nil, 25, 3.62, nil;
    return shot;
end;
s.ranged.show_cast = true;
assert(draw_now() == '3.6 yalms out of casting range', 'Compact says how far out.');
ranged.sample = function(now)
    local shot = real_sample(now);
    shot.shown, shot.distance, shot.near, shot.cast_out, shot.scavenge = false, nil, nil, nil, nil;
    return shot;
end;
nothing = draw_now();
assert(nothing == '', 'With no target and Hide while I have no target on, nothing shows: ' .. nothing);
s.ranged.hide_no_target = false;
assert(draw_now() == 'No target', 'With it off, the line says there is no target.');
-- Not compact and with no heading, the top line has no distance to show, so No target goes at the top unless Show the
-- distance keeps that room, as it does with a bow.
local function no_target_y()
    local real_draw, at = fonts.draw, nil;
    fonts.draw = function(list, font, value, x, y, ...)
        if value == 'No target' then at = y; end
        return real_draw(list, font, value, x, y, ...);
    end;
    draw_now();
    fonts.draw = real_draw;
    return at;
end;
s.ranged.compact, s.ranged.show_heading = false, false;
local kept_room = no_target_y();
s.ranged.show_distance = false;
local no_room = no_target_y();
s.ranged.show_distance, s.ranged.compact, s.ranged.show_heading = true, true, true;
assert(kept_room and no_room and no_room < kept_room, ('With Show the distance off, No target goes at the top: %s, %s.'):format(tostring(no_room), tostring(kept_room)));
ranged.sample = real_sample;
s.ranged.hide_no_target = true;
-- A bow at a target the bar can't take says No target, so it has no casting range either.
ranged.sample = function(now)
    local shot = real_sample(now);
    shot.distance, shot.start, shot.finish, shot.near, shot.cast_out, shot.scavenge = nil, nil, nil, 18, -3, nil;
    return shot;
end;
s.ranged.compact, s.ranged.any_target, s.ranged.hide_no_target = false, false, false;
local bow_line = draw_now();
assert(bow_line:find('No target', 1, true) and not bow_line:find('Casting range', 1, true), 'A bow at a player says No target, with no casting range: ' .. bow_line);
-- The Sweet spot line with no target goes by the bow's own window, so another bow of the same kind shows its own.
s.ranged.show_window = true;
assert(draw_now():find('Longbow 6.0 to 9.5 past both sizes', 1, true), 'With no target the longbow window shows: ' .. draw_now());
ranged.sample = function(now)
    local shot = real_sample(now);
    shot.distance, shot.start, shot.finish, shot.near, shot.cast_out, shot.scavenge = nil, nil, nil, nil, nil, nil;
    shot.base_start, shot.base_finish = 7, 11.5;
    return shot;
end;
bow_line = draw_now();
assert(bow_line:find('Longbow 7.0 to 11.5 past both sizes', 1, true), 'Another longbow with its own window shows that one: ' .. bow_line);
s.ranged.show_window, s.ranged.compact, s.ranged.any_target, s.ranged.hide_no_target = false, true, true, true;
ranged.sample = real_sample;
-- Compact with a bow: the casting range goes on the right of the sweet spot line.
line = compact_draw(9.2);
assert(line == 'In the sweet spot|In casting range', 'Compact with a bow adds the casting range on the right: ' .. line);
s.ranged.compact, s.ranged.show_cast, s.ranged.any_target = false, false, false;
assert(ranged.tidy({ any_target = 'yes', show_cast = 'yes' }).any_target == false and ranged.make().show_cast == false, 'Both start off.');
