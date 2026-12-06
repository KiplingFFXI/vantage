-- Show my debuffs here too, on Self buffs: your debuffs join your buffs on that panel, after them or before them with
-- Debuffs first, and Self debuffs shows none while it's on. Self buffs lights the debuffs you can remove then, and
-- Replace the game's buff icons needs only Self buffs. Stay put while it's gone keeps a display that follows another
-- display where it last sat while that one isn't on the screen.
local defaults, hud, theme = require('ui.defaults'), require('ui.hud'), require('ui.theme');
local elements, anchors = require('ui.elements'), require('core.anchors');
require('ui.icons').status = function(effect) return 'icon:' .. tostring(effect); end;
-- A White Mage 75 with Poisona learned.
local player = {
    GetMainJob = function() return 3; end, GetMainJobLevel = function() return 75; end,
    GetSubJob = function() return 0; end, GetSubJobLevel = function() return 0; end,
    HasSpell = function(_, id) return id == 14; end,
};
AshitaCore.GetMemoryManager = function() return { GetPlayer = function() return player; end }; end;
local SELF, REFRESH, HASTE, POISON = 1001, 43, 33, 3;
local now = 100;
local function row(effect, kind, left, key)
    return { key = key, instance = 1, effect = effect, name = 'Effect ' .. effect, kind = kind, group = kind, scope = 'self',
        entity_id = SELF, entity_name = 'Tester', status = 'estimated', deadline = now + left, remaining = left, total = 180,
        start = now - 30, observed_at = now - 30, first_seen = now - 30 };
end;
-- Refresh with 90 seconds left, Poison with 60 and Haste with 30, so Longest remaining mixes the debuff in.
local function view()
    return { valid = true, rows = { row(REFRESH, 'buff', 90, 'a'), row(POISON, 'debuff', 60, 'b'), row(HASTE, 'buff', 30, 'c') },
        context = { valid = true, id = SELF, name = 'Tester', job = 3, entities = {} } };
end;
local function settings()
    local s = defaults.tidy(defaults.make());
    s.panels.self_buffs.enabled, s.panels.self_debuffs.enabled = true, true;
    return s;
end;
-- A panel's rows, as their effects in order.
local function order(s, key)
    local out = {};
    for _, shown in ipairs(hud.filter_rows(view(), s.panels[key], key, s)) do out[#out + 1] = shown.effect; end;
    return table.concat(out, ' ');
end;

-- It starts off, and fresh settings and tidy have both ticks on Self buffs only.
local s = settings();
assert(s.panels.self_buffs.with_debuffs == false and s.panels.self_buffs.debuffs_first == false, 'Both start off.');
assert(s.panels.self_debuffs.with_debuffs == nil and s.panels.target.with_debuffs == nil, 'Only Self buffs has them.');
local saved = defaults.make();
saved.panels.self_buffs.with_debuffs, saved.panels.self_buffs.debuffs_first = 'yes', nil;
saved = defaults.tidy(saved);
assert(saved.panels.self_buffs.with_debuffs == false and saved.panels.self_buffs.debuffs_first == false, 'Tidy turns a bad or missing value off.');
assert(order(s, 'self_buffs') == '43 33' and order(s, 'self_debuffs') == '3', 'Off, each panel keeps its own: ' .. order(s, 'self_buffs'));

-- On, the debuff moves to Self buffs, after the buffs, and Self debuffs has nothing.
s.panels.self_buffs.with_debuffs = true;
assert(order(s, 'self_buffs') == '43 33 3', 'On, Poison comes after the buffs: ' .. order(s, 'self_buffs'));
assert(order(s, 'self_debuffs') == '', 'On, Self debuffs shows nothing: ' .. order(s, 'self_debuffs'));
s.panels.self_buffs.debuffs_first = true;
assert(order(s, 'self_buffs') == '3 43 33', 'Debuffs first puts Poison first: ' .. order(s, 'self_buffs'));
-- A pinned row still comes first.
s.panels.self_buffs.pinned = { [HASTE] = true };
assert(order(s, 'self_buffs') == '33 3 43', 'Pinned Haste comes before the debuffs: ' .. order(s, 'self_buffs'));
s.panels.self_buffs.pinned = {};
-- Self buffs' Filters go for the debuff too.
s.panels.self_buffs.exclude = { [POISON] = true };
assert(order(s, 'self_buffs') == '43 33', 'Hide here on Self buffs hides Poison: ' .. order(s, 'self_buffs'));
s.panels.self_buffs.exclude = {};
-- With Self buffs off the tick does nothing, so the debuffs don't go missing.
s.panels.self_buffs.enabled = false;
assert(order(s, 'self_debuffs') == '3', 'Self buffs off: Poison stays on Self debuffs: ' .. order(s, 'self_debuffs'));
s.panels.self_buffs.enabled = true;

-- The light: what each panel's window drew in its light color, filled (glow) and outlined (border).
local function lit(s, key)
    now = now + 1.5;
    MOCK.imgui_calls = {};
    hud.draw(view(), s, now, {});
    local color = s.panels[key].dispel_color;
    local edge = theme.u32(color);
    local edges, inside = 0, false;
    for _, call in ipairs(MOCK.imgui_calls) do
        if call[1] == 'Begin' then inside = call[2] == '##vantage_' .. key;
        elseif call[1] == 'End' then inside = false;
        elseif inside and call[1] == 'draw:AddRect' and MOCK.drawn[call][4] == edge then edges = edges + 1; end;
    end;
    return edges;
end;
s = settings();
s.panels.self_debuffs.dispel_light = true;
assert(lit(s, 'self_debuffs') == 1, 'Fixture: Poison lights on Self debuffs for a WHM with Poisona.');
s.panels.self_buffs.dispel_light = true;
assert(lit(s, 'self_buffs') == 0, 'Self buffs lights nothing while it shows no debuffs.');
s.panels.self_buffs.with_debuffs = true;
assert(lit(s, 'self_buffs') == 1, 'Showing your debuffs, Self buffs lights Poison.');
s.panels.self_buffs.dispel_light = false;
assert(lit(s, 'self_buffs') == 0, 'Its own switch turns the light off.');

-- Replace the game's buff icons needs only Self buffs while it shows your debuffs.
s = settings();
s.replace_game_buffs, s.panels.self_debuffs.enabled = true, false;
assert(defaults.game_buffs_replaced(s) == false, 'Self debuffs off and the tick off: the game draws its own.');
s.panels.self_buffs.with_debuffs = true;
assert(defaults.game_buffs_replaced(s) == true, 'With the tick, Self buffs alone stands in.');
s.panels.self_buffs.enabled = false;
assert(defaults.game_buffs_replaced(s) == false, 'Self buffs off: the game draws its own.');

-- Stay put while it's gone. Self debuffs follows Self buffs on its right.
s = settings();
local anchor = s.panels.self_debuffs.anchor;
anchor.to, anchor.element, anchor.side, anchor.gap = 'element', 'self_buffs', 'right', 4;
assert(anchor.stay == false and anchors.tidy({ stay = 'yes' }).stay == false, 'It starts off, and tidy turns a bad value off.');
local function place()
    local rect = { x = 900, y = 700, width = 100, height = 40 };
    return elements.place(s, 'self_debuffs', rect, 1920, 1080), rect.x, rect.y;
end;
elements.frame();
elements.record('self_buffs', { x = 100, y = 50, width = 200, height = 40 });
local placed, x, y = place();
assert(placed and x == 304 and y == 50, 'Beside Self buffs: ' .. tostring(x) .. ', ' .. tostring(y));
-- Two Presents on, Self buffs isn't drawn any more.
elements.frame(); elements.frame();
placed, x, y = place();
assert(not placed and x == 900 and y == 700, 'Off, it goes to its Across and Down.');
anchor.stay = true;
placed, x, y = place();
assert(placed and x == 304 and y == 50, 'On, it stays where it last sat: ' .. tostring(x) .. ', ' .. tostring(y));
-- A move in Arrange on screen meanwhile writes its gap and offset, and it moves there at once.
anchor.gap, anchor.offset = 154, 30;
placed, x, y = place();
assert(placed and x == 454 and y == 80, 'Moved while kept, it moves at once: ' .. tostring(x) .. ', ' .. tostring(y));
anchor.gap, anchor.offset = 4, 0;
-- A character switch, profile load, import, Quick setup or reset of everything or the displays forgets the kept spots, and Self buffs as the old settings
-- last drew it isn't kept again, though it still counts as drawn for one more Present.
elements.forget();
placed, x, y = place();
assert(not placed and x == 900 and y == 700, 'Forgotten, it waits at its Across and Down.');
elements.frame();
elements.record('self_buffs', { x = 100, y = 50, width = 200, height = 40 });
elements.forget();
assert(place(), 'Fixture: the old Self buffs still counts as drawn in this Present.');
elements.frame();
assert(place(), 'Fixture: and in the next one.');
elements.frame();
placed, x, y = place();
assert(not placed and x == 900 and y == 700, 'It was never kept, so then it waits at its Across and Down: ' .. tostring(x) .. ', ' .. tostring(y));
elements.frame();
elements.record('self_buffs', { x = 100, y = 50, width = 200, height = 40 });
assert(place(), 'Fixture: Self buffs shows once more.');
elements.frame(); elements.frame();
-- Its last spot was beside Self buffs, so following another display it has none.
anchor.element = 'target';
placed = place();
assert(not placed, 'Following another display, it has no last spot there.');
anchor.element = 'self_buffs';
-- Back, it follows Self buffs where it is now.
elements.record('self_buffs', { x = 300, y = 80, width = 120, height = 40 });
placed, x, y = place();
assert(placed and x == 424 and y == 80, 'Self buffs back: it follows again: ' .. tostring(x) .. ', ' .. tostring(y));
return 'Show my debuffs here too, Debuffs first, the light, the game\'s buff icons and Stay put while it\'s gone';
