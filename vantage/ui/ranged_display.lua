-- The Ranged display (settings.ranged): a bar from 0 to 25 yalms with your sweet spot in the sweet spot color, the
-- squarely bands either side in the squarely color and the rest in the too far color, a marker where you stand, and a
-- line that says where you are against your sweet spot, with what it costs when Show what I lose is on. The ticks
-- add their lines under it. Where you stand is read every frame (core/ranged.lua read), so it follows you as you move.
-- With a Scavenge tick on and Scavenge yours, its lines show too, even with no ranged weapon or target, and then
-- alone under the heading. With Show the distance without a ranged weapon on, any target is measured with no bar, and
-- Show if I am in casting range adds whether a 20 yalm spell reaches it.
-- It moves and resizes like the Phantom Roll display (ui/element_box.lua) and takes no clicks otherwise.
local display = {};
local theme = require('ui.theme');
local fonts = require('ui.fonts');
local metrics = require('ui.text_metrics');
local ranged = require('core.ranged');
local box = require('ui.element_box');
local conditions = require('core.conditions');
local floor, max, min = math.floor, math.max, math.min;
local LABEL = 'Ranged';
local SAMPLE_LABEL = LABEL .. '  /  Sample';
local frame = box.new(LABEL, '##vantage_ranged', 'Ranged layout', 'ranged');
local look = { font = 'Agave' };
local corner, far, a, b, c = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
local edges = {};
-- The bands' edges on the bar, filled from edges each frame, and each band's color.
local bands = { 0, 0, 0, 0, 0, 0 };
local BAND_KEYS = { 'far_color', 'close_color', 'good_color', 'close_color', 'far_color' };
local BAR_BACK = { 0.05, 0.05, 0.1, 0.9 };
local TICKS = { '0', '5', '10', '15', '20', '25' };

function display.cancel_gesture() frame:cancel(); end

-- Text made once for each tenth of a yalm and kept, so a frame makes nothing: '9.2 yalms', '1.8 yalms too close'.
local made = { yalms = {}, close = {}, far = {}, castout = {}, castfar = {}, aim = {}, aiming = {}, moved = {}, counts = {}, hits = {}, loss = {}, named = {}, scavenge = {}, percent = {} };
local function tenths(kind, value, pattern)
    local key = floor(value * 10 + 0.5);
    local text = made[kind][key];
    if not text then
        text = pattern:format(key / 10);
        made[kind][key] = text;
    end
    return text;
end
local function count_text(value)
    local text = made.counts[value];
    if not text then text = tostring(value); made.counts[value] = text; end
    return text;
end
-- The ammo's name and count, as 'Iron Arrow x87'.
local function named_count(name, value)
    local by_name = made.named[name];
    if not by_name then by_name = {}; made.named[name] = by_name; end
    local text = by_name[value];
    if not text then text = ('%s x%d'):format(name, value); by_name[value] = text; end
    return text;
end
-- Your hits of your shots, with the share rounded: '14 of 16 (88%)'.
local function hits_text(hits, shots)
    local key = shots * 10000 + hits;
    local text = made.hits[key];
    if not text then
        text = ('%d of %d (%d%%)'):format(hits, shots, floor(hits * 100 / shots + 0.5));
        made.hits[key] = text;
    end
    return text;
end
-- A share as a percent, whole when it is one: '20%', '6.7%'.
local function percent_text(value)
    local key = floor(value * 10 + 0.5);
    local text = made.percent[key];
    if not text then
        text = key % 10 == 0 and ('%d%%'):format(key / 10) or ('%.1f%%'):format(key / 10);
        made.percent[key] = text;
    end
    return text;
end
local function loss_text(attack, accuracy)
    local key = attack * 1000 + accuracy;
    local text = made.loss[key];
    if not text then
        text = accuracy > 0 and ('-%d attack, -%d accuracy'):format(attack, accuracy) or ('-%d attack'):format(attack);
        made.loss[key] = text;
    end
    return text;
end
local windows = {};
local function window_text(view)
    local key = view.start and floor(view.start * 10 + 0.5) * 10000 + floor(view.finish * 10 + 0.5)
        or -1 - floor(view.base_start * 10 + 0.5) * 10000 - floor(view.base_finish * 10 + 0.5);
    local by_kind = windows[view.kind] or {};
    windows[view.kind] = by_kind;
    local text = by_kind[key];
    if not text then
        if view.start then text = ('%.1f to %.1f (%s)'):format(view.start, view.finish, ranged.NAMES[view.kind]);
        else text = ('%s %.1f to %.1f past both sizes'):format(ranged.NAMES[view.kind], view.base_start, view.base_finish); end
        by_kind[key] = text;
    end
    return text;
end

-- The line under the bar and its color key: where you are against the sweet spot. Compact says only which side.
local function status(view, config)
    if not view.distance then return 'No target', nil; end
    if view.band == 'out' then return 'Out of range', 'far_color'; end
    -- Facing counts only as a shot starts, so an aim under way isn't warned.
    if config.show_facing and view.facing == false and not view.aiming then return 'Turn to face it', 'far_color'; end
    if view.band == 'pummel' then return 'In the sweet spot', 'good_color'; end
    local key = view.band == 'squarely' and 'close_color' or 'far_color';
    if config.compact then return view.distance < view.start and 'Too close' or 'Too far', key; end
    if view.distance < view.start then return tenths('close', view.start - view.distance, '%.1f yalms too close'), key; end
    return tenths('far', view.distance - view.finish, '%.1f yalms too far'), key;
end

-- The extra lines' labels and values, in order, into kept tables. Each returns its color key, or nil for the text color.
local lines = { labels = {}, values = {}, keys = {}, count = 0 };
local function add(label, value, key)
    local n = lines.count + 1;
    lines.labels[n], lines.values[n], lines.keys[n], lines.count = label, value, key or false, n;
end
local RESULT_KEYS = { Pummels = 'good_color', Squarely = 'close_color', Miss = 'far_color', Stopped = 'far_color', ['Shadows took it'] = 'far_color' };
-- The Scavenge lines: whether to move first, your chance, what this zone gives and a full inventory.
local function scavenge_lines(view, config)
    if not view.finds then
        if config.scavenge_move or config.scavenge_chance or config.scavenge_finds then add('Scavenge', 'Nothing to find here'); end
    else
        if config.scavenge_move then
            if view.scavenge_left then add('Scavenge', tenths('scavenge', view.scavenge_left, 'Move about %.1f yalms'), 'close_color');
            else add('Scavenge', 'Ready here', 'good_color'); end
        end
        if config.scavenge_chance then add('Scavenge chance', percent_text(view.scavenge_chance)); end
        if config.scavenge_finds then
            add('Scavenge finds', 'Share');
            for _, item in ipairs(view.finds) do add(item.name, percent_text(item.share * 100)); end
        end
    end
    if config.scavenge_full and view.bag_full then add('Inventory', 'Full, no Scavenge', 'far_color'); end
end
-- Whether a 20 yalm spell reaches the target, while Show if I am in casting range is on.
local function cast_line(view, config)
    if not (config.show_cast and view.cast_out) then return; end
    if view.cast_out <= 0 then add('Casting range', 'In range', 'good_color');
    else add('Casting range', tenths('castout', max(0.1, view.cast_out), '%.1f yalms out'), 'far_color'); end
end
-- Compact's one line with no ranged weapon: the casting range, else the distance.
local function plain_status(view, config)
    if not view.near then return 'No target', nil; end
    if config.show_cast and view.cast_out then
        if view.cast_out <= 0 then return 'In casting range', 'good_color'; end
        return tenths('castfar', max(0.1, view.cast_out), '%.1f yalms out of casting range'), 'far_color';
    end
    return tenths('yalms', view.near, '%.1f yalms'), nil;
end
local function fill_lines(view, config, bow, plain)
    lines.count = 0;
    if not bow then
        if plain then
            if view.near then cast_line(view, config); else add('No target', ''); end
        end
        if view.scavenge then scavenge_lines(view, config); end
        return;
    end
    if view.distance then cast_line(view, config); end
    if config.show_window then add('Sweet spot', window_text(view)); end
    if config.show_ammo and view.ammo then
        local value = config.show_ammo_name and view.ammo_name and named_count(view.ammo_name, view.ammo) or count_text(view.ammo);
        add('Ammo', value, config.ammo_warn > 0 and view.ammo <= config.ammo_warn and 'far_color' or nil);
    end
    if config.show_aim then
        if view.aiming then
            add('Aiming', view.moved and tenths('moved', view.aim_left, '%.1fs  Moved, shot lost') or tenths('aiming', view.aim_left, '%.1fs  Don\'t move'),
                view.moved and 'far_color' or 'close_color');
        else add('Aim', tenths('aim', view.aim_time, '%.1fs')); end
    end
    if config.show_last and view.last then add('Last shot', view.last, RESULT_KEYS[view.last]); end
    if config.show_count and view.shots then add('Hits', hits_text(view.hits, view.shots)); end
    if config.show_tp then add('TP per hit', count_text(view.tp)); end
    if config.show_sharpshot and view.sharpshot then add('Sharpshot', 'On, no accuracy loss'); end
    if view.scavenge then scavenge_lines(view, config); end
end

-- Where a distance sits along the bar bar() draws, from its left edge and width.
local bar_x, bar_width = 0, 0;
local function at(value) return bar_x + bar_width * min(max(value, 0), ranged.RANGE) / ranged.RANGE; end

-- The bar: each band in its color from 0 to 25 yalms, ticks every 5 with their numbers, and a marker where you stand.
local function bar(list, x, y, width, height, view, config, s, scale, text_size)
    local range = ranged.RANGE;
    bar_x, bar_width = x, width;
    corner[1], corner[2], far[1], far[2] = x - 1, y - 1, x + width + 1, y + height + 1;
    list:AddRectFilled(corner, far, theme.u32(BAR_BACK), 2);
    if view.start then
        ranged.edges(view.start, view.finish, view.level, edges);
        bands[2], bands[3], bands[4], bands[5], bands[6] = edges.near_square, edges.near, edges.far, edges.far_square, range;
        for index = 1, 5 do
            local color = config[BAND_KEYS[index]];
            corner[1], corner[2], far[1], far[2] = at(bands[index]), y, at(bands[index + 1]), y + height;
            if far[1] > corner[1] then list:AddRectFilled(corner, far, theme.u32(color, 0.8), 0); end
        end
    end
    local tick_ink = theme.u32(s.detail_color or s.text_color);
    for index, text in ipairs(TICKS) do
        local tx = at((index - 1) * 5);
        a[1], a[2], b[1], b[2] = tx, y + height, tx, y + height + 3 * scale;
        list:AddLine(a, b, tick_ink, 1);
        local half = metrics.width(look.font, text, text_size, text_size) / 2;
        box.text(list, look, text, min(max(tx - half, x - 2 * scale), x + width - half * 2 + 2 * scale), y + height + 3 * scale, text_size, tick_ink, half * 2 + 2);
    end
    if view.distance then
        local mx = at(view.distance);
        local white = theme.u32(s.title_color);
        corner[1], corner[2], far[1], far[2] = mx - 1.5 * scale, y - 3 * scale, mx + 1.5 * scale, y + height + 2 * scale;
        list:AddRectFilled(corner, far, white, 0);
        a[1], a[2], b[1], b[2], c[1], c[2] = mx - 5 * scale, y - 9 * scale, mx + 5 * scale, y - 9 * scale, mx, y - 3 * scale;
        list:AddTriangleFilled(a, b, c, white);
    end
end

-- Draws the display. moving holds what hud.draw worked out. It gives no tooltip.
function display.draw(view, settings, now, callbacks, moving)
    local config = settings.ranged;
    if type(config) ~= 'table' or not config.enabled then frame:cancel(); return nil; end
    if not config.preview and not moving.editing and not conditions.shown('ranged') then frame:cancel(); return nil; end
    local shot;
    if config.preview then shot = ranged.sample(now);
    elseif view and view.ranged then shot = view.ranged:read(now); end
    -- With any target measured, a target the bar can't take shows without the bar.
    local near = shot ~= nil and config.any_target and shot.near ~= nil;
    local bow = shot ~= nil and shot.shown and (shot.distance ~= nil or not config.hide_no_target and not near);
    local plain = not bow and shot ~= nil and config.any_target and (shot.near ~= nil or not config.hide_no_target);
    local compact = config.compact;
    -- Scavenge lines show without a bow or target too, but Compact keeps to its one line.
    local shown = bow or plain or shot ~= nil and shot.scavenge and not compact;
    local s = settings.style;
    local scale = s.scale;
    local font_size = s.font_size * scale;
    local small = floor(font_size * 0.8 + 0.5);
    local line = font_size + 6 * scale;
    local title = config.show_heading and not s.minimal and not compact;
    -- The top line has room for the heading or the distance. With no weapon the distance shows only with a target.
    local top_line = (title or config.show_distance or plain and shot.near ~= nil) and ((title and s.title_size > 0 and s.title_size or s.font_size) + 10) * scale or 4 * scale;
    local bar_height = max(6, floor(font_size * 0.6 + 0.5));
    local bar_block = 12 * scale + bar_height + small + 6 * scale;
    if shown and not compact then fill_lines(shot, config, bow, plain); else lines.count = 0; end
    local wanted = compact and line + 8 * scale or top_line + (bow and bar_block + line or 0) + lines.count * line + 6 * scale;
    local rect, movable = frame:place(config, settings, callbacks, moving, wanted, shown, ranged.MIN_WIDTH);
    if not rect then return nil; end
    look.font = s.font;
    fonts.push(look.font, font_size);
    local list = frame:open(rect, movable, s, config.preview);
    if list and shown and compact then
        local said, key;
        if bow then said, key = status(shot, config); else said, key = plain_status(shot, config); end
        local text_y = rect.y + max(2 * scale, (rect.height - font_size) / 2);
        box.text(list, look, said, rect.x + 8 * scale, text_y, font_size, key and theme.u32(config[key])
            or theme.u32(s.detail_color or s.text_color), rect.width - 16 * scale);
        -- With the bar's line on the left, the casting range goes on the right when it fits.
        if bow and config.show_cast and shot.distance and shot.cast_out then
            local cast = shot.cast_out <= 0 and 'In casting range' or 'Out of casting range';
            local cast_width = metrics.width(look.font, cast, font_size, font_size);
            local said_width = metrics.width(look.font, said, font_size, font_size);
            local right = rect.x + rect.width - 8 * scale;
            if rect.x + 8 * scale + said_width + 12 * scale + cast_width <= right then
                box.text(list, look, cast, right - cast_width, text_y, font_size, theme.u32(config[shot.cast_out <= 0 and 'good_color' or 'far_color']), cast_width + 2);
            end
        end
    elseif list and shown then
        local x, y, width = rect.x, rect.y, rect.width;
        local bottom = y + rect.height + 0.001;
        local left, right = x + 8 * scale, x + width - 8 * scale;
        local text_ink, detail_ink, value_ink = theme.u32(s.label_color or s.text_color), theme.u32(s.detail_color or s.text_color),
            theme.u32(s.value_color or s.text_color);
        if title then
            local size = (s.title_size > 0 and s.title_size or s.font_size) * scale;
            box.text(list, look, config.preview and SAMPLE_LABEL or LABEL, left, y + 4 * scale, size, theme.u32(s.title_color), width - 16 * scale);
        end
        -- With no ranged weapon the distance is what it's there for, so it shows with Show the distance off too.
        local distance = bow and config.show_distance and shot.distance or plain and shot.near;
        if distance then
            local text = tenths('yalms', distance, '%.1f yalms');
            local text_width = metrics.width(look.font, text, font_size, font_size);
            box.text(list, look, text, right - text_width, y + 4 * scale, font_size, value_ink, text_width + 2);
        end
        local top = y + top_line;
        if bow then
            top = top + 10 * scale;
            bar(list, left, top, right - left, bar_height, shot, config, s, scale, small);
            top = top + bar_height + small + 8 * scale;
            local said, key = status(shot, config);
            local ink = key and theme.u32(config[key]) or detail_ink;
            box.text(list, look, said, left, top, font_size, ink, right - left);
            if config.show_loss and shot.attack and shot.attack > 0 and shot.band ~= 'out' then
                local loss = loss_text(shot.attack, shot.accuracy);
                local loss_width = metrics.width(look.font, loss, font_size, font_size);
                local said_width = metrics.width(look.font, said, font_size, font_size);
                if left + said_width + 12 * scale + loss_width <= right then
                    box.text(list, look, loss, right - loss_width, top, font_size, ink, loss_width + 2);
                end
            end
            top = top + line;
        end
        for index = 1, lines.count do
            if top + font_size > bottom then break; end
            local value = lines.values[index];
            local value_width = value ~= '' and metrics.width(look.font, value, font_size, font_size) or 0;
            local label_room = max(0, right - left - value_width - 8 * scale);
            box.text(list, look, lines.labels[index], left, top, font_size, detail_ink, label_room);
            local key_name = lines.keys[index];
            if value ~= '' then
                box.text(list, look, value, max(left, right - value_width), top, font_size, key_name and theme.u32(config[key_name]) or text_ink,
                    min(value_width + 2, right - left));
            end
            top = top + line;
        end
    end
    frame:close(list, rect, movable, s, config.preview, config);
    fonts.pop();
    return nil;
end

return display;
