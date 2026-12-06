-- Replace the game's buff icons with Show my debuffs here too, while When to show hides Self buffs. Your debuffs go back
-- to Self debuffs then, and the game's icons stay hidden only while Self debuffs is on to show them. With it off, nothing
-- of Vantage's shows your effects, so the game draws its own. The game side is a stand-in that keeps what it was asked.
local asked;
package.loaded['core.game_buffs'] = {
    update = function(want) asked = want; return nil; end,
    release = function() return true; end,
    status = function() return { on = asked == true, moved = 0, returned = 0 }; end,
    problem = function() return nil; end,
};
local conditions = require('core.conditions');
local h = require('self_panel_fixture')();
local s = h.settings;
h.both({ 40, 41, 3 });
s.replace_game_buffs, s.panels.self_buffs.with_debuffs = true, true;
local record = h.run(12);
assert(asked == true, 'Fixture: Self buffs with the tick stands in for the game\'s icons.');
assert(record.icons[3] == 1, 'Fixture: Poison shows with the buffs.');

-- When to show: only for a Corsair, which the player isn't.
s.panels.self_buffs.conditions = conditions.tidy({ main_jobs = { 17 } });
record = h.run(12);
assert(not conditions.shown('self_buffs') and conditions.shown('self_debuffs'), 'Fixture: Self buffs is hidden here.');
assert(record.icons[3] == 1 and not record.icons[40], 'Poison goes back to Self debuffs: ' .. h.describe(record.icons));
assert(asked == true, 'Self debuffs shows your debuffs, so it still stands in.');

s.panels.self_debuffs.enabled = false;
record = h.run(12);
assert(h.count(record.icons) == 0, 'Fixture: no display shows your effects: ' .. h.describe(record.icons));
assert(asked == false, 'With Self debuffs off as well, the game draws its own icons.');
-- Arrange on screen shows Self buffs whatever When to show says, so it shows your debuffs too while the game's icons
-- stay hidden.
local edit_mode = require('ui.edit_mode');
edit_mode.start();
record = h.run(12);
edit_mode.stop();
assert(asked == true and record.icons[3] == 1 and record.icons[40] == 1, 'In Arrange on screen, Self buffs has them all: ' .. h.describe(record.icons));

-- Shown again, Self buffs takes the debuffs back and stands in.
s.panels.self_buffs.conditions = conditions.tidy({});
record = h.run(12);
assert(asked == true and record.icons[3] == 1 and record.icons[40] == 1, 'Shown again, Self buffs has them all: ' .. h.describe(record.icons));
MOCK.fire('unload');
return 'Replace the game\'s buff icons follows where your debuffs show';
