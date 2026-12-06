-- Scavenge on the Ranged display (core/ranged.lua, ui/ranged_display.lua): your Scavenge read from 0x028, with the
-- display off too, the spot the server keeps and how far to move from it, your chance with gear, what the zone gives,
-- a full inventory, who has Scavenge, and the lines drawn with and without a ranged weapon.
local ranged = require('core.ranged');
local DATA = require('data.ranged');
local observer = require('core.observer');
local SOCKS, WEST_RONFAURE, EAST_RONFAURE, SOUTHERN_SANDORIA = 14099, 100, 101, 230;
assert(DATA.scavenge.zones[WEST_RONFAURE] and not DATA.scavenge.zones[SOUTHERN_SANDORIA], 'West Ronfaure has a list and the city has none.');
assert(DATA.scavenge.gear[SOCKS] == 5 and DATA.scavenge.chance == 25 and DATA.scavenge.move == 2, 'The exported numbers are the era module\'s.');

-- Observer: your Scavenge going off, with the display off too, and only with a found or found-nothing message.
local self_id, mob = 1001, 0x1000010;
local snapshot = { valid = true, id = self_id, zone = WEST_RONFAURE, name = 'Tester', level = 75, job = 11, sub_job = 1, sub_level = 37,
    self_effects = {}, party = {}, entities = { [self_id] = { name = 'Tester', index = 5 } } };
local function scavenge(message, actor, id)
    local packet = MOCK.packet(0x028, MOCK.action_bytes(actor or self_id, 6, id or 56, { { id = self_id, rows = { { message = message } } } }));
    for _, event in ipairs(observer.read(packet, 1, snapshot)) do
        if event.kind == 'scavenge' then return true; end
    end
    return false;
end
observer.ranged = false;
assert(scavenge(140), 'Scavenge is read with the display off, so the display knows the spot when it is turned on.');
observer.ranged = true;
assert(scavenge(139) and scavenge(140) and scavenge(674), 'Found nothing and found an item are both your Scavenge.');
assert(not scavenge(0), 'A Scavenge with neither message keeps no spot.');
assert(not scavenge(140, mob), 'Another\'s Scavenge isn\'t yours.');
assert(not scavenge(140, nil, 57), 'Another ability isn\'t Scavenge.');
observer.ranged = false;

-- The watch: no ranged weapon, a standing spot, gear in the feet slot and an inventory.
local here = { 10.7, 20.3, 0 };
local equipped = { [8] = SOCKS };
local bag = { count = 40, most = 81 };
local stub = {
    GetInventory = function() return {
        GetEquippedItem = function(_, slot) return equipped[slot] and { Index = slot + 1 } or { Index = 0 }; end,
        GetContainerItem = function(_, _, index) return { Id = equipped[index - 1], Count = 1 }; end,
        GetContainerCount = function(_, container) return container == 0 and bag.count or 0; end,
        GetContainerCountMax = function(_, container) return container == 0 and bag.most or 0; end,
    }; end,
    GetEntity = function() return {
        GetLocalPositionX = function() return here[1]; end, GetLocalPositionY = function() return here[2]; end,
        GetLocalPositionZ = function() return here[3]; end,
    }; end,
};
local original, original_resources = AshitaCore.GetMemoryManager, AshitaCore.GetResourceManager;
AshitaCore.GetMemoryManager = function() return stub; end;
AshitaCore.GetResourceManager = function() return { GetItemById = function(_, id) return { Name = { 'Item' .. id } }; end }; end;
local config = ranged.make();
config.scavenge_move, config.scavenge_chance, config.scavenge_finds, config.scavenge_full = true, true, true, true;
local settings = { ranged = config };
local watch = ranged.new();
local function read()
    watch:refresh(1, settings, snapshot);
    return watch:read(1);
end

local frame = read();
assert(frame.scavenge and not frame.shown, 'A Ranger has Scavenge lines with no ranged weapon on.');
assert(frame.scavenge_chance == 30, 'Hunter\'s Socks add 5 to the 25% chance.');
equipped[8] = nil;
assert(read().scavenge_chance == 25, 'With no gear the chance is 25%.');
equipped[8] = SOCKS;
frame = read();
assert(#frame.finds == 7, 'The zone gives its four items and three supplies.');
assert(frame.finds[1].name == 'Item1214' and math.abs(frame.finds[1].share - 0.2) < 1e-9, 'Each of the four items is a fifth of what a find gives.');
assert(math.abs(frame.finds[7].share - 1 / 15) < 1e-9, 'The supplies split the fifth pick.');
assert(frame.scavenge_left == nil, 'With no spot kept you are ready.');

-- The spot: X and Z floored, and nothing within 2 yalms of it along the ground.
watch:observe({ kind = 'scavenge' }, 2);
frame = read();
assert(frame.scavenge_left and math.abs(frame.scavenge_left - (2.5 - math.sqrt(0.2 ^ 2 + 0.2 ^ 2))) < 1e-9, 'Right after a use you have about 2.2 yalms to go.');
here[1] = 12.9;
assert(read().scavenge_left == 0.1, 'Still the same whole yalms 2 away is too close.');
here[1] = 13.0;
assert(read().scavenge_left == nil, 'Three whole yalms away is far enough.');
here[1], here[2] = 11.9, 21.9;
assert(read().scavenge_left, 'One whole yalm each way is too close.');
here[1], here[2] = 12.0, 21.0;
assert(read().scavenge_left == nil, 'Two and one whole yalms is past 2 along the ground.');
here[1], here[2] = -4.5, 20.3;
watch:observe({ kind = 'scavenge' }, 3);
assert(read().scavenge_left == nil, 'A spot whose X is 0 or less is never checked, as the server skips it.');
here[1] = 0.5;
watch:observe({ kind = 'scavenge' }, 4);
assert(read().scavenge_left == nil, 'A spot at X 0 isn\'t checked either.');
here[1] = 10.7;
watch:observe({ kind = 'scavenge' }, 5);
assert(read().scavenge_left, 'A spot past X 0 is checked.');
here[2] = -20.7;
watch:observe({ kind = 'scavenge' }, 5);
assert(read().scavenge_left == nil, 'A spot whose Z is below 0 is never refused, as the server keeps it as a number from 0 up.');
here[2] = 0.3;
watch:observe({ kind = 'scavenge' }, 5);
assert(read().scavenge_left, 'A spot at Z 0 is checked.');
here[2] = 20.3;
snapshot.zone = EAST_RONFAURE;
assert(read().scavenge_left == nil, 'Zoning drops the spot.');
snapshot.zone = SOUTHERN_SANDORIA;
frame = read();
assert(frame.finds == false, 'A zone with no list has nothing to find.');
watch:observe({ kind = 'scavenge' }, 6);
snapshot.zone = WEST_RONFAURE;
assert(watch.spot == nil and read().scavenge_left == nil, 'A use where there is nothing to find keeps no spot.');

-- A full inventory.
assert(not read().bag_full, 'An inventory with room isn\'t full.');
bag.count = 81;
assert(read().bag_full, 'An inventory with no free slot is full.');
bag.count = 40;

-- Who has Scavenge: a Ranger from level 10, or a Ranger support job at level 10, which a level 20 main gives.
snapshot.job, snapshot.level = 1, 75;
assert(not read().scavenge, 'A Warrior with no Ranger support has no Scavenge.');
snapshot.sub_job, snapshot.sub_level = 11, 9;
assert(not read().scavenge, 'A Ranger support job under 10 has no Scavenge.');
snapshot.sub_level = 10;
assert(read().scavenge, 'A Ranger support job at 10 has Scavenge.');
snapshot.job, snapshot.level, snapshot.sub_job = 11, 9, 1;
assert(not read().scavenge, 'A Ranger under 10 has no Scavenge.');
snapshot.level = 75;
config.scavenge_move, config.scavenge_chance, config.scavenge_finds, config.scavenge_full = false, false, false, false;
assert(not read().scavenge, 'With every Scavenge tick off there are no lines.');
-- The spot is kept with every tick off too, so a tick turned on after a Scavenge knows it.
local off = ranged.new();
off:refresh(1, settings, snapshot);
off:observe({ kind = 'scavenge' }, 7);
config.scavenge_move = true;
off:refresh(1, settings, snapshot);
assert(off.spot and off:read(1).scavenge_left, 'Turned on right after a Scavenge, it says to move.');
-- With the display off the watch isn't refreshed, so a Scavenge then takes the zone and your place from the game.
local unseen = ranged.new();
unseen:observe({ kind = 'scavenge' }, 8, snapshot);
config.scavenge_move = true;
unseen:refresh(8, settings, snapshot);
assert(unseen.spot and unseen.spot.zone == WEST_RONFAURE and unseen:read(8).scavenge_left, 'A Scavenge with the display off is known when it is turned on.');
config.scavenge_move = false;
AshitaCore.GetMemoryManager = original;

-- The display: the sample's Scavenge lines, alone with no bow, and none in Compact.
local defaults, theme = require('ui.defaults'), require('ui.theme');
local fonts = require('ui.fonts');
local said = {};
fonts.measure = function(_, text, size) return #text * size * .5 end
fonts.draw = function(_, _, value) said[#said + 1] = value; return true end
local s = defaults.make();
theme.apply(s, 'Phoenix');
s.style.text_shadow, s.style.text_outline = false, false;
s.ranged.enabled, s.ranged.preview = true, true;
local function drawn()
    said, MOCK.imgui_calls = {}, {};
    require('ui.ranged_display').draw({}, s, 1, {}, { editing = false, screen_width = 1920, screen_height = 1080 });
    local marker = 0;
    for _, call in ipairs(MOCK.imgui_calls) do if call[1] == 'draw:AddTriangleFilled' then marker = marker + 1; end end
    return table.concat(said, '|'), marker;
end
local text = drawn();
assert(not text:find('Scavenge', 1, true), 'With the Scavenge ticks off, no Scavenge lines show.');
s.ranged.scavenge_move, s.ranged.scavenge_chance, s.ranged.scavenge_finds, s.ranged.scavenge_full = true, true, true, true;
local marker;
text, marker = drawn();
for _, part in ipairs({ 'Move about 1.4 yalms', 'Scavenge chance', '30%', 'Scavenge finds', 'Item1214', '20%', '6.7%', 'Full, no Scavenge' }) do
    assert(text:find(part, 1, true), 'The sample shows ' .. part .. ': ' .. text);
end
assert(marker == 1 and text:find('In the sweet spot', 1, true), 'The bar and its line still show above them.');
local real_sample = ranged.sample;
ranged.sample = function(now) local shot = real_sample(now); shot.shown = false; return shot; end;
text, marker = drawn();
assert(marker == 0 and not text:find('In the sweet spot', 1, true) and text:find('Move about 1.4 yalms', 1, true),
    'With no ranged weapon only the Scavenge lines show: ' .. text);
ranged.sample = function(now) local shot = real_sample(now); shot.finds = false; return shot; end;
text = drawn();
assert(text:find('Nothing to find here', 1, true) and not text:find('Scavenge chance', 1, true), 'A zone with no list says so: ' .. text);
ranged.sample = function(now) local shot = real_sample(now); shot.shown = false; return shot; end;
s.ranged.compact = true;
text = drawn();
assert(not text:find('Move about', 1, true), 'Compact keeps to its one line, so Scavenge alone shows nothing.');
ranged.sample = real_sample;
AshitaCore.GetResourceManager = original_resources;
local tidy = ranged.tidy({ scavenge_move = 'yes' });
assert(tidy.scavenge_move == false and not tidy.scavenge_chance and not tidy.scavenge_finds and not tidy.scavenge_full, 'The Scavenge ticks start off.');
