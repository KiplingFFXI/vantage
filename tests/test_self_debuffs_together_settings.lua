-- The settings window side of Show my debuffs here too and Stay put while it's gone: each tick shows only where it
-- does something, a click writes its key as one Undo step, and Self debuffs says why it is empty.
local h = require('panel_fixture')();
local function ticked(label) return h.called('Checkbox', label .. '##frame'); end;
local TOGETHER, FIRST, LIGHT = 'Show my debuffs here too', 'Debuffs first', 'Light up debuffs you can remove';
local EMPTY = 'Your debuffs show on Self buffs now';

h.fresh();
h.on('self_buffs', 'show');
assert(ticked(TOGETHER), 'Self buffs\' Show tab has the tick.');
assert(not ticked(FIRST) and not ticked(LIGHT), 'Off, Debuffs first and the light are hidden.');
h.draw(TOGETHER .. '##frame');
assert(h.s.panels.self_buffs.with_debuffs == true and #h.app.state.history == 1, 'A click turns it on as one step.');
h.draw();
assert(ticked(FIRST) and ticked(LIGHT), 'On, Debuffs first and the light show.');
h.draw(FIRST .. '##frame');
assert(h.s.panels.self_buffs.debuffs_first == true, 'Debuffs first turns on.');
h.draw(LIGHT .. '##frame');
assert(h.s.panels.self_buffs.dispel_light == true, 'The light turns on for Self buffs.');

-- Self debuffs says why it is empty, and the other panels have neither tick.
h.on('self_debuffs', 'show');
assert(h.says(EMPTY) and not ticked(TOGETHER), 'Self debuffs says its debuffs are on Self buffs.');
h.on('target', 'show');
assert(not ticked(TOGETHER) and not h.says(EMPTY), 'Target timers has neither.');
h.fresh();
h.on('self_debuffs', 'show');
assert(not h.says(EMPTY), 'Off, Self debuffs says nothing about it.');

-- Stay put while it's gone shows only while the display follows another display.
local STAY = 'Stay put while it\'s gone';
h.fresh();
h.on('self_debuffs', 'place');
assert(not ticked(STAY), 'Following nothing, it isn\'t there.');
h.fresh(function(s) s.panels.self_debuffs.anchor.to = 'chat'; end);
h.on('self_debuffs', 'place');
assert(not ticked(STAY), 'Following the chat log, it isn\'t there.');
h.fresh(function(s)
    local anchor = s.panels.self_debuffs.anchor;
    anchor.to, anchor.element = 'element', 'self_buffs';
end);
h.on('self_debuffs', 'place');
assert(ticked(STAY), 'Following Self buffs, it is there.');
h.draw(STAY .. '##frame');
assert(h.s.panels.self_debuffs.anchor.stay == true and #h.app.state.history == 1, 'A click turns it on as one step.');
return 'Show my debuffs here too and Stay put while it\'s gone in the settings window';
