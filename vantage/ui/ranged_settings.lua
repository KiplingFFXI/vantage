-- The editor of the Ranged display (settings.ranged), as a display on the panel frame.
local conditions_ui = require('ui.condition_settings');
local frame = require('ui.panel_frame');
local ranged = require('core.ranged');
local rows = require('ui.panel_rows');
local page = {};
local fresh = ranged.make();

local header = {
    frame.line(nil, nil, {
        frame.tick('On', 'enabled', 'Shows the display while you have a ranged weapon or throwing ammo on. Turning it off ends its samples.', {
            tag = '_display', find = 'Show this display', alias = 'Show Ranged display Show this panel display',
            write = function(c, on)
                c.p.enabled = on;
                if not on then c.p.preview = false; end;
            end }),
        rows.samples('A sample longbow shot in the display, to arrange it with no target.', function(c) return c.p.enabled; end, { alias = 'Sample displays' }),
        frame.lock_row,
    }),
};

local function color_of(key) return function() return fresh[key]; end; end;

local COMPACT = 'Compact: only say if I am in the sweet spot';
local function full(c) return not c.p.compact; end;
local function ammo_shown(c) return not c.p.compact and c.p.show_ammo; end;

-- The bar and the line under it always show, unless Compact cuts it to one line. Each tick adds a line, and they all
-- start off but the distance.
local show_rows = {
    frame.tick(COMPACT, 'compact', 'One line, with no bar or title: In the sweet spot in the sweet spot color, or Too close, Too far or Out of range in the squarely or too far color. The distance, the title and the ticks that add lines go away while it is on.'),
    frame.tick('Hide while I have no monster targeted', 'hide_no_target', 'With this off, the display shows with no target and says you have no target.'),
    frame.tick('Show the distance', 'show_distance', 'How far you are from your target in yalms, center to center with height counted, as the game measures it.', { only = full, shown_by = COMPACT }),
    frame.tick('Show what I lose', 'show_loss', 'The ranged attack and accuracy you lose where you stand. Too close costs attack only. Too far costs both, and Sharpshot takes the accuracy part away.', { only = full, shown_by = COMPACT }),
    frame.tick('Show the sweet spot', 'show_window', 'Where your sweet spot starts and ends, with your weapon kind. It counts your size and your target\'s.', { only = full, shown_by = COMPACT }),
    frame.tick('Show my ammo', 'show_ammo', 'How many are left in your ammo slot. A throwing weapon in the ranged slot uses no ammo, so it shows no count.', { only = full, shown_by = COMPACT }),
    frame.number('Low ammo at or below', 'ammo_warn', 0, 99, 'The count takes the too far color at this many or fewer. 0 never does.', { only = ammo_shown, shown_by = 'Show my ammo' }),
    frame.tick('Show my aim', 'show_aim', 'While you aim: the time left and a reminder not to move, which turns to the too far color once you have moved enough to lose the shot. The time goes by your weapon\'s delay, then by your longest aim since you last changed your weapon or ammo, which counts Snapshot.', { only = full, shown_by = COMPACT }),
    frame.tick('Show my last shot', 'show_last', 'Whether it pummeled, hit squarely, hit, was a critical hit, missed, was taken by shadows or was stopped.', { only = full, shown_by = COMPACT }),
    frame.tick('Show the TP a hit gives', 'show_tp', 'By your weapon\'s and ammo\'s delay. Store TP isn\'t counted.', { only = full, shown_by = COMPACT }),
    frame.tick('Warn when I don\'t face it', 'show_facing', 'The line says to turn when your target is 45 degrees or more to either side of where you face, as a shot won\'t start then. It doesn\'t warn while you aim, as turning then doesn\'t stop the shot.'),
    frame.tick('Show Sharpshot', 'show_sharpshot', 'A line while Sharpshot is on, as it takes away the accuracy you lose too far.', { only = full, shown_by = COMPACT }),
    rows.heading('Show the display\'s title.', full, COMPACT),
    frame.color('Sweet spot color', 'good_color', 'The sweet spot on the bar and the line while you are in it.', { fallback = color_of('good_color') }),
    frame.color('Squarely color', 'close_color', 'Either side of the sweet spot, where a hit loses 15 attack or less and hits squarely. Also Aiming while you stand still and a last shot that hit squarely.', { fallback = color_of('close_color') }),
    frame.color('Too far color', 'far_color', 'The rest of the bar, and the line there. Also Out of range, Turn to face it, low ammo, Moved, shot lost, and a last shot that missed, was taken by shadows or was stopped.', { fallback = color_of('far_color') }),
};

local place_rows = rows.box_place(ranged.MIN_WIDTH, 'display', 'what it shows');

frame.register({
    id = 'ranged', name = 'Ranged', fold_page = 'Ranged',
    tabs = { show = show_rows, place = place_rows, when = conditions_ui.rows },
    header = header,
});

return page;
