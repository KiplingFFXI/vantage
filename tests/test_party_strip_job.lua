-- Show each member's job on Party list (ui/native_party_hud.lua). It starts off, and off nothing moves. On, every row
-- beside the game's list gets a column of its own nearest the list, before the distance's, with the main job's
-- artifact head icon from the game as big as the other icons, or the job's letters in the countdowns' color where
-- the game has no picture. Pointing at it gives the main and support jobs. A panel of its own shows none.
local overlay = require('ui.native_party_hud');
local imgui = require('imgui');
local countdown = require('ui.countdown_text');
local theme = require('ui.party_theme');
local items = require('ui.item_icons');
local p = require('ui.party_defaults').make();
assert(p.show_job == false, 'Show each member\'s job starts off.');
assert(require('ui.party_defaults').tidy({ show_job = 'yes' }).show_job == false, 'A save with a word for it tidies to off.');
local r, subjects = require('ui.party_hud').sample(18, 100);
local geometry = { available = true, groups = {} };
for group = 1, 3 do
    local frame = { x = 900, y = 40 + (group - 1) * 160, width = 116, height = 132, rows = {} };
    for _, member in ipairs(r.members) do if member.group == group then
        frame.rows[member.slot] = { x = frame.x, y = frame.y + member.slot % 6 * 22, width = 116, height = 22, slot = member.slot };
    end end
    geometry.groups[group] = frame;
end
p.enabled, p.locked = true, true;
local function plan() return overlay.plan(r, subjects, p, geometry, 1280, 720); end
local function by_slot(plans, group)
    local out = {};
    for _, row in ipairs(plans[group].rows) do out[row.member.slot] = row; end
    return out;
end

-- Off, no column.
local off = plan();
local off_width, off_area = off[1].width, off[1].rows[2].area.width;
assert(off[1].rows[1].job_cell == nil and off[1].x + off_width == 874, 'Off, no column.');

-- On, each row's column sits against the list, as wide as a 22 px icon or the widest job's letters at 13 px, plus 4 px.
-- The strip grows by it and the icons keep their room.
p.show_job = true;
local plans = plan();
local options = plans[1].rows[1].options;
local widest = 22;
for _, letters in ipairs(require('data.shared_ids').jobs) do widest = math.max(widest, (countdown.measure('Ashita', letters, 13, options, true))); end
local column = math.ceil(widest) + 4;
assert(plans[1].x + plans[1].width == 874 and plans[1].width == off_width + column, 'The strip grows by the column: ' .. plans[1].width);
for _, row in ipairs(plans[1].rows) do
    local cell, area = row.job_cell, row.area;
    assert(cell and cell.width == column and cell.square == 22 and cell.size == 13 and cell.x + cell.width == 874, 'Each row has the column by the list.');
    assert(area.x + area.width == cell.x and area.width == off_area and cell.y == area.y and cell.height == area.height,
        'The icons end where the column starts, with their room, and the column is the row\'s height.');
end
-- With the distance on too, the job is nearest the list and the distance comes next.
p.distance = true;
local both = by_slot(plan(), 1)[1];
assert(both.job_cell.x + both.job_cell.width == 874 and both.distance_cell.x + both.distance_cell.width == both.job_cell.x
    and both.area.x + both.area.width == both.distance_cell.x, 'Job, then distance, then the icons.');
-- Both columns are measured once, not each frame: again only when the pick, the room or the row's options change.
local sized = { ['0123456789'] = true, ['00.0'] = true, ['88.8'] = true };
for _, letters in ipairs(require('data.shared_ids').jobs) do sized[letters] = true; end
local measure, measured = countdown.measure, 0;
countdown.measure = function(font, text, ...) if sized[text] then measured = measured + 1; end; return measure(font, text, ...); end;
-- As the draw plans, with what it keeps from frame to frame.
local function kept_plan() return overlay.plan(r, subjects, p, geometry, 1280, 720, nil, nil, overlay._kept); end
local function measures() measured = 0; kept_plan(); return measured; end
p.distance_size = 'large';
assert(measures() > 0, 'A new pick is measured.');
local again = by_slot(kept_plan(), 1)[1];
assert(measures() == 0, 'The next frames measure neither column.');
assert(again.job_cell.width == both.job_cell.width and again.job_cell.x == both.job_cell.x, 'And the job column is as it was.');
p.distance_size = 'small';
assert(measures() > 0 and measures() == 0, 'Back to Small is measured once.');
local last = by_slot(kept_plan(), 1)[1];
assert(last.distance_cell.width == both.distance_cell.width and last.distance_cell.x == both.distance_cell.x, 'Small has its column as before.');
countdown.measure = measure;
p.distance = false;

-- The paint: texts and images as they're drawn, and the tooltip.
local texts, images = {}, {};
local list = setmetatable({}, { __index = function(_, name)
    if name == 'AddText' then return function(_, _, at, point, ink, text) texts[text] = { x = point[1], y = point[2], ink = ink, size = at }; end; end;
    if name == 'AddImage' then return function(_, texture, a, b) images[#images + 1] = { texture = texture, x = a[1], y = a[2], side = b[1] - a[1] }; end; end;
    return function() end;
end });
local tips = {};
local mx, my = -1, -1;
rawset(imgui, 'GetWindowDrawList', function() return list; end);
rawset(imgui, 'GetMousePos', function() return mx, my; end);
rawset(imgui, 'IsWindowHovered', function() return false; end);
rawset(imgui, 'IsMouseDown', function() return false; end);
rawset(imgui, 'TextUnformatted', function(text) tips[#tips + 1] = text; end);
local callbacks = { native_geometry = geometry };
local function draw()
    for key in pairs(texts) do texts[key] = nil; end
    for index = #images, 1, -1 do images[index] = nil; end
    for index = #tips, 1, -1 do tips[index] = nil; end
    overlay.draw(r, subjects, p, 100, callbacks);
end
local look = theme.party(p, nil);
local plain_ink = theme.u32(look.gauge_text_color, look.opacity);

-- With no picture from the game, each member's letters, in the countdowns' color, against the list.
items.clear();
items._set_loader_for_tests(function() return nil; end);
draw();
local rows = by_slot(plan(), 1);
for slot, letters in pairs({ [0] = 'WAR', [1] = 'MNK', [2] = 'WHM' }) do
    local cell = rows[slot].job_cell;
    local width = countdown.measure(look.font, letters, 13, rows[slot].options, true);
    local left = countdown.padding(rows[slot].options);
    assert(texts[letters] and texts[letters].ink == plain_ink and texts[letters].size == 13, 'The letters, in the countdowns\' color: ' .. letters);
    assert(texts[letters].x == math.floor(cell.x + cell.width - width + 0.5) + left, 'Against the list: ' .. letters);
end
assert(#images == 0, 'No picture, no image.');
-- The game's picture of each artifact head, by the job's item: Fighter's Mask, Temple Crown, Healer's Cap.
items.clear();
local asked = {};
items._set_loader_for_tests(function(item) asked[item] = true; return 1000 + item; end);
draw();
assert(asked[12511] and asked[12512] and asked[13855], 'It asks for the artifact heads.');
local drawn = {};
for _, image in ipairs(images) do drawn[image.texture] = image; end
local war = drawn[1000 + 12511];
assert(war and war.side == 22 and war.x + war.side == rows[0].job_cell.x + rows[0].job_cell.width and not texts['WAR'],
    'The icon, as big as the others, against the list, and no letters.');
-- The tooltip: main job and support job.
local cell = rows[1].job_cell;
mx, my = cell.x + cell.width - 2, cell.y + 2;
draw();
assert(#tips == 1 and tips[1] == 'MNK/WAR', 'The tooltip gives both jobs: ' .. tostring(tips[1]));
mx, my = -1, -1;
items._set_loader_for_tests(nil);
items.clear();

-- A panel of its own shows none.
local own = p.groups[1];
own.native_detached, own.detached_x, own.detached_y, own.detached_width, own.detached_height = true, 300, 200, 260, 500;
local panel = plan()[1];
assert(panel.detached and panel.rows[1].job_cell == nil, 'A panel of its own has no job column.');
own.native_detached = false;
p.show_job = false;
return 'Show each member\'s job: off by default, its column, icon or letters, and tooltip';
