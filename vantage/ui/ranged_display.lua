-- The Ranged display (settings.ranged): a bar from 0 to 25 yalms with your sweet spot in the sweet spot color, the
-- squarely bands either side in the squarely color and the rest in the too far color, a marker where you stand, and a
-- line that says where you are against your sweet spot, with what it costs when Show what I lose is on. The ticks
-- add their lines under it. Where you stand is read every frame (core/ranged.lua read), so it follows you as you move.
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
local made = { yalms = {}, close = {}, far = {}, aim = {}, aiming = {}, moved = {}, counts = {}, loss = {} };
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
    local key = view.start and floor(view.start * 10 + 0.5) * 10000 + floor(view.finish * 10 + 0.5) or -1;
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
local function fill_lines(view, config)
    lines.count = 0;
    if config.show_window then add('Sweet spot', window_text(view)); end
    if config.show_ammo and view.ammo then
        add('Ammo', count_text(view.ammo), config.ammo_warn > 0 and view.ammo <= config.ammo_warn and 'far_color' or nil);
    end
    if config.show_aim then
        if view.aiming then
            add('Aiming', view.moved and tenths('moved', view.aim_left, '%.1fs  Moved, shot lost') or tenths('aiming', view.aim_left, '%.1fs  Don\'t move'),
                view.moved and 'far_color' or 'close_color');
        else add('Aim', tenths('aim', view.aim_time, '%.1fs')); end
    end
    if config.show_last and view.last then add('Last shot', view.last, RESULT_KEYS[view.last]); end
    if config.show_tp then add('TP per hit', count_text(view.tp)); end
    if config.show_sharpshot and view.sharpshot then add('Sharpshot', 'On, no accuracy loss'); end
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
    local shown = shot ~= nil and shot.shown and (shot.distance ~= nil or not config.hide_no_target);
    local s = settings.style;
    local scale = s.scale;
    local font_size = s.font_size * scale;
    local small = floor(font_size * 0.8 + 0.5);
    local line = font_size + 6 * scale;
    local compact = config.compact;
    local title = config.show_heading and not s.minimal and not compact;
    local top_line = (title or config.show_distance) and ((title and s.title_size > 0 and s.title_size or s.font_size) + 10) * scale or 4 * scale;
    local bar_height = max(6, floor(font_size * 0.6 + 0.5));
    local bar_block = 12 * scale + bar_height + small + 6 * scale;
    if shown and not compact then fill_lines(shot, config); else lines.count = 0; end
    local wanted = compact and line + 8 * scale or top_line + bar_block + line + lines.count * line + 6 * scale;
    local rect, movable = frame:place(config, settings, callbacks, moving, wanted, shown, ranged.MIN_WIDTH);
    if not rect then return nil; end
    look.font = s.font;
    fonts.push(look.font, font_size);
    local list = frame:open(rect, movable, s, config.preview);
    if list and shown and compact then
        local said, key = status(shot, config);
        box.text(list, look, said, rect.x + 8 * scale, rect.y + max(2 * scale, (rect.height - font_size) / 2), font_size, key and theme.u32(config[key])
            or theme.u32(s.detail_color or s.text_color), rect.width - 16 * scale);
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
        if config.show_distance and shot.distance then
            local text = tenths('yalms', shot.distance, '%.1f yalms');
            local text_width = metrics.width(look.font, text, font_size, font_size);
            box.text(list, look, text, right - text_width, y + 4 * scale, font_size, value_ink, text_width + 2);
        end
        local top = y + top_line + 10 * scale;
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
        for index = 1, lines.count do
            if top + font_size > bottom then break; end
            local value = lines.values[index];
            local value_width = metrics.width(look.font, value, font_size, font_size);
            local label_room = max(0, right - left - value_width - 8 * scale);
            box.text(list, look, lines.labels[index], left, top, font_size, detail_ink, label_room);
            local key_name = lines.keys[index];
            box.text(list, look, value, max(left, right - value_width), top, font_size, key_name and theme.u32(config[key_name]) or text_ink,
                min(value_width + 2, right - left));
            top = top + line;
        end
    end
    frame:close(list, rect, movable, s, config.preview, config);
    fonts.pop();
    return nil;
end

return display;
