-- Stay put while it's gone keeps a display's last spot over Undo, Redo and a reset of one part, and forgets it when the
-- layout changes as a whole: a reset of everything or of the displays, a profile load, an import or Quick setup.
local SNAP = { valid = true, id = 1001, name = 'Tester', zone = 102, job = 1, self_known = true, self_effects = {}, party = {}, entities = {} };
require('app_fixture')(SNAP);
package.loaded['core.native_party_ui'] = { treasure_open = function() return false; end, update = function() end,
    status = function() return { active = false }; end, restore = function() return true; end, suspend = function() return true; end };
local app = dofile(ADDON_DIR .. '/vantage.lua');
local elements = require('ui.elements');
local function command(text) local event = { command = text }; MOCK.fire('command', event); assert(event.blocked); end;
MOCK.fire('load'); app.refresh(0);
for _ = 1, 3 do MOCK.frame(.11); end;

-- Self debuffs follows Self buffs on its right and stays put while it's gone.
local function follow()
    local anchor = app.state.settings.panels.self_debuffs.anchor;
    anchor.to, anchor.element, anchor.side, anchor.gap, anchor.offset, anchor.stay = 'element', 'self_buffs', 'right', 4, 0, true;
end;
local function place()
    local rect = { x = 900, y = 700, width = 100, height = 40 };
    return elements.place(app.state.settings, 'self_debuffs', rect, 1920, 1080), rect.x, rect.y;
end;
-- Self buffs shows once, then isn't drawn for two Presents.
local function kept_beside()
    elements.frame();
    elements.record('self_buffs', { x = 100, y = 50, width = 200, height = 40 });
    assert(place(), 'Fixture: beside Self buffs.');
    elements.frame(); elements.frame();
    local placed, x, y = place();
    assert(placed and x == 304 and y == 50, 'Fixture: it stays where it last sat: ' .. tostring(x) .. ', ' .. tostring(y));
end;
local function stays(when)
    local placed, x, y = place();
    assert(placed and x == 304 and y == 50, when .. ' keeps its spot: ' .. tostring(x) .. ', ' .. tostring(y));
end;
local function forgot(when)
    follow();
    local placed, x, y = place();
    assert(not placed and x == 900 and y == 700, when .. ' forgets its spot: ' .. tostring(x) .. ', ' .. tostring(y));
end;

follow();
kept_beside();
command('/vg mute');
assert(app.callbacks.undo(), 'Fixture: Undo takes back the mute.');
stays('Undo');
assert(app.callbacks.redo(), 'Fixture: Redo puts it back.');
stays('Redo');
assert(app.callbacks.reset('alerts'), 'Fixture: the alerts reset.');
stays('A reset of the alerts');
assert(app.callbacks.reset('displays'), 'Fixture: the displays reset.');
forgot('A reset of the displays');
kept_beside();
assert(app.callbacks.reset('all'), 'Fixture: everything resets.');
forgot('A reset of everything');
kept_beside();
assert(app.callbacks.profile_save('Fennel'), 'Fixture: a profile saved.');
stays('A profile save');
assert(app.callbacks.profile_load('Fennel'), 'Fixture: the profile loads.');
forgot('A profile load');
MOCK.fire('unload');
return 'Stay put while it\'s gone keeps its spot over Undo, Redo and a part reset';
