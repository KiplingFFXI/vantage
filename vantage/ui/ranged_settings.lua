-- The editor of the Ranged display (settings.ranged), as a display on the panel frame.
local conditions_ui = require('ui.condition_settings');
local frame = require('ui.panel_frame');
local ranged = require('core.ranged');
local rows = require('ui.panel_rows');
local page = {};
local fresh = ranged.make();

local header = {
    frame.line(nil, nil, {
        frame.tick('On', 'enabled', 'Shows the display while you have a ranged weapon or throwing ammo on, while Show the distance without a ranged weapon is on, or while a Scavenge tick is on and Scavenge is yours. Turning it off ends its samples.', {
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
    frame.tick(COMPACT, 'compact', 'One line, with no bar or title: In the sweet spot in the sweet spot color, or Too close, Too far or Out of range in the squarely or too far color. With the casting range on, In casting range or Out of casting range goes on the right when it fits. With no ranged weapon, the line says the casting range, or the distance with the casting range off. The distance, the title and the ticks that add lines go away while it is on.'),
    frame.tick('Hide while I have no target', 'hide_no_target', 'With this off, the display shows with no target and says you have no target. A player or NPC target counts as none for the bar, and counts while Show the distance without a ranged weapon is on.'),
    frame.tick('Show the distance without a ranged weapon', 'any_target', 'Measures any target, a monster, a player or an NPC, with no ranged weapon needed. With no weapon to shoot, or a target you can\'t shoot, it shows the distance with no bar, with Show the distance off too.'),
    frame.tick('Show if I am in casting range', 'show_cast', 'Says whether a 20 yalm spell, like Cure, Raise or most others, reaches your target: In range, or how many yalms out. It counts your size and your target\'s, center to center with height counted, as the server does. Ninjutsu reaches 16 yalms and some blue magic less, which this doesn\'t fit. It doesn\'t know about walls.'),
    frame.tick('Show the distance', 'show_distance', 'How far you are from your target in yalms, center to center with height counted, as the game measures it.', { only = full, shown_by = COMPACT }),
    frame.tick('Show what I lose', 'show_loss', 'The ranged attack and accuracy you lose where you stand. Too close costs attack only. Too far costs both, and Sharpshot takes the accuracy part away.', { only = full, shown_by = COMPACT }),
    frame.tick('Show the sweet spot', 'show_window', 'Where your sweet spot starts and ends, with your weapon kind. It counts your size and your target\'s.', { only = full, shown_by = COMPACT }),
    frame.tick('Show my ammo', 'show_ammo', 'How many are left in your ammo slot. A throwing weapon in the ranged slot uses no ammo, so it shows no count.', { only = full, shown_by = COMPACT }),
    frame.tick('Name my ammo', 'show_ammo_name', 'Puts the name of what is in your ammo slot before the count, as your game names it, so you can tell which arrows, bolts or bullets you have on.', { only = ammo_shown, shown_by = 'Show my ammo' }),
    frame.number('Low ammo at or below', 'ammo_warn', 0, 99, 'The count takes the too far color at this many or fewer. 0 never does.', { only = ammo_shown, shown_by = 'Show my ammo' }),
    frame.tick('Show my aim', 'show_aim', 'While you aim: the time left and a reminder not to move, which turns to the too far color once you have moved enough to lose the shot. The time goes by your weapon\'s delay, then by your longest aim since you last changed your weapon or ammo, which counts Snapshot.', { only = full, shown_by = COMPACT }),
    frame.tick('Show my last shot', 'show_last', 'Whether it pummeled, hit squarely, hit, was a critical hit, missed, was taken by shadows or was stopped.', { only = full, shown_by = COMPACT }),
    frame.tick('Count my hits on this target', 'show_count', 'How many of your shots at the monster you have targeted landed, out of how many you took at it, with the share. It stays after the monster dies, and starts over when you shoot at another monster, when that one comes back, and when you zone. Shadows and a stopped aim aren\'t counted. A shot with more than one arrow, like Barrage, counts once, by its first arrow, as the rest are only tried while they keep landing. Your game is never told your hit chance, so this is what you saw, not the chance itself.', { only = full, shown_by = COMPACT }),
    frame.tick('Show the TP a hit gives', 'show_tp', 'By your weapon\'s and ammo\'s delay. Store TP isn\'t counted.', { only = full, shown_by = COMPACT }),
    frame.tick('Warn when I don\'t face it', 'show_facing', 'The line says to turn when your target is 45 degrees or more to either side of where you face, as a shot won\'t start then. It doesn\'t warn while you aim, as turning then doesn\'t stop the shot.'),
    frame.tick('Show Sharpshot', 'show_sharpshot', 'A line while Sharpshot is on, as it takes away the accuracy you lose too far.', { only = full, shown_by = COMPACT }),
    frame.tick('Scavenge: tell me when to move', 'scavenge_move', 'Scavenge finds nothing within 2 yalms of where you last used it in this zone, counting whole yalms along the ground. This says about how far is left to move, then Ready here. A zone with nothing to find says so. The Scavenge lines show while Scavenge is yours, as a Ranger from level 10 or with a Ranger support job at 10, even with no ranged weapon or target.', { only = full, shown_by = COMPACT }),
    frame.tick('Scavenge: show my chance', 'scavenge_chance', 'The chance Scavenge finds something once you have moved far enough: 25% plus your gear\'s Scavenge bonus, like Hunter\'s Socks.', { only = full, shown_by = COMPACT }),
    frame.tick('Scavenge: show what this zone gives', 'scavenge_finds', 'The zone\'s four Scavenge items and its supplies, as your game names them, with each one\'s share of what a find gives. The four items have one share each, and the supplies split the fifth.', { only = full, shown_by = COMPACT }),
    frame.tick('Scavenge: warn when my inventory is full', 'scavenge_full', 'A line in the too far color while your inventory has no free slot, as Scavenge can\'t be used then.', { only = full, shown_by = COMPACT }),
    rows.heading('Show the display\'s title.', full, COMPACT),
    frame.color('Sweet spot color', 'good_color', 'The sweet spot on the bar and the line while you are in it. Also Scavenge Ready here and In casting range.', { fallback = color_of('good_color') }),
    frame.color('Squarely color', 'close_color', 'Either side of the sweet spot, where a hit loses 15 attack or less and hits squarely. Also Aiming while you stand still, a last shot that hit squarely and how far to move for Scavenge.', { fallback = color_of('close_color') }),
    frame.color('Too far color', 'far_color', 'The rest of the bar, and the line there. Also Out of range, Turn to face it, low ammo, Moved, shot lost, a last shot that missed, was taken by shadows or was stopped, a full inventory and out of casting range.', { fallback = color_of('far_color') }),
};

local place_rows = rows.box_place(ranged.MIN_WIDTH, 'display', 'what it shows');

frame.register({
    id = 'ranged', name = 'Ranged', fold_page = 'Ranged',
    tabs = { show = show_rows, place = place_rows, when = conditions_ui.rows },
    header = header,
});

return page;
