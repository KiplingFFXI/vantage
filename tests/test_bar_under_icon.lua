-- Bar shape Full bar under the icon (ui/hud.lua bar_cell): the fill runs from the row's left edge, under the icon,
-- which is drawn over it, and the text starts the same distance after the icon as with Full bar. The icon shrinks to
-- fit inside the row (hud.bounds), so Row height can make the rows slimmer than the icon. Full bar keeps its fill
-- after the icon and its rows at least as tall as the icon, and a save with the new shape keeps it.
local defaults, theme, hud = require('ui.defaults'), require('ui.theme'), require('ui.hud')
local fonts = require('ui.fonts')
require('ui.recast_icons').draw = function(list, _, _, x, y, size)
    list:AddImage('recast-icon', { x, y }, { x + size, y + size }); return true
end
local captions = {}
fonts.measure = function(_, text, size) return #text * size * .5 end
fonts.draw = function(_, _, value, x, y, size) captions[#captions + 1] = { text = value, x = x, y = y, size = size }; return true end
local function fresh()
    local s = defaults.make()
    theme.apply(s, 'Original FFXI')
    s.style.minimal, s.style.text_shadow, s.style.text_outline = true, false, false
    s.recast_display = 'separate'
    for id, p in pairs(s.panels) do p.enabled = id == 'ability_recasts' end
    local p = s.panels.ability_recasts
    p.x, p.y, p.width, p.show_icon, p.show_heading, p.mode, p.show_fill = 20, 20, 300, true, false, 'bars', true
    local row = { key = 'berserk', domain = 'recast', kind = 'ability', group = 'ability_recasts', scope = 'recast', name = 'Berserk',
        effect = 20001, recast_id = 1, entity_id = 1001, status = 'server', present = true, mine = true, instance = 1,
        deadline = 150, remaining = 50, total = 300, start = -150 }
    local view = { valid = true, context = { valid = true, id = 1001 }, rows = { row }, notices = {} }
    return s, p, view
end
-- The draw list's corners are reused, so each call is read from the mock's copy of its values.
local function shape(style, row_height)
    local s, p, view = fresh()
    p.bar_style, p.row_height = style, row_height or 0
    MOCK.imgui_calls, captions = {}, {}
    hud.draw(view, s, 100, {})
    local icon, icon_at, fills = nil, nil, {}
    for index, call in ipairs(MOCK.imgui_calls) do
        if call[1] == 'draw:AddImage' and call[2] == 'recast-icon' then icon, icon_at = MOCK.drawn[call], index end
        if call[1] == 'draw:AddRectFilled' then fills[#fills + 1] = { call = MOCK.drawn[call], at = index } end
    end
    local name
    for _, caption in ipairs(captions) do if caption.text == 'Berserk' then name = caption end end
    assert(icon and name and #fills >= 2, 'Fixture: the row draws its icon, name, track and fill (' .. style .. ').')
    -- The track is the first fill and the bar's own fill the next.
    return { icon_left = icon[3][1], icon_right = icon[4][1], icon_top = icon[3][2], icon_bottom = icon[4][2], icon_at = icon_at,
        track = fills[1].call, fill = fills[2].call, fill_at = fills[2].at, name_x = name.x, scale = s.style.scale,
        icon_size = s.style.icon_size, bar_height = s.style.bar_height }
end
local function tall(drawn) return drawn.track[3][2] - drawn.track[2][2] end
local function size(drawn) return drawn.icon_right - drawn.icon_left end
local full, under = shape('full'), shape('under')
assert(full.track[2][1] > full.icon_right and full.fill[2][1] > full.icon_right, 'Full bar starts after the icon.')
assert(under.track[2][1] == under.icon_left and under.fill[2][1] == under.icon_left, 'Under the icon, the bar starts at the icon.')
assert(under.track[3][1] == full.track[3][1], 'Both end at the row\'s right edge.')
assert(under.icon_at > under.fill_at, 'The icon is drawn over the fill.')
assert(under.name_x - under.icon_right == full.name_x - full.icon_right, 'The name starts as far after the icon as with Full bar.')
-- Full bar keeps the icon at Icon size and the row taller than it. Under the icon, the row keeps the shared Row
-- height and the icon fits inside it, 2 px from the top and bottom.
assert(size(full) == full.icon_size * full.scale and tall(full) == (full.icon_size + 4) * full.scale, 'Full bar keeps the icon size.')
assert(full.bar_height < full.icon_size + 4, 'Fixture: the shared Row height is under the icon.')
assert(tall(under) < tall(full), 'Under the icon, the row is slimmer: ' .. tall(under) .. ' and ' .. tall(full))
assert(size(under) == tall(under) - 4 * under.scale and under.icon_top == under.track[2][2] + 2 * under.scale
    and under.icon_bottom == under.track[3][2] - 2 * under.scale, 'The icon fits inside the row.')
-- A taller Row height brings the icon back to Icon size, never past it.
local roomy = shape('under', 60)
assert(size(roomy) == roomy.icon_size * roomy.scale and tall(roomy) == 60 * roomy.scale, 'A tall row keeps the icon at Icon size.')
-- A third of the recast is left, so the fill is a third of the bar, which is wider under the icon.
local function share(drawn) return (drawn.fill[3][1] - drawn.fill[2][1]) / (drawn.track[3][1] - drawn.track[2][1]) end
assert(math.abs(share(under) - 50 / 300) < 0.01 and math.abs(share(full) - 50 / 300) < 0.01, 'The fill is the part left of the whole bar.')
local s = defaults.make()
s.panels.ability_recasts.bar_style = 'under'
assert(defaults.tidy(s).panels.ability_recasts.bar_style == 'under', 'A save keeps the new shape.')
s.panels.ability_recasts.bar_style = 'sideways'
assert(defaults.tidy(s).panels.ability_recasts.bar_style == 'rail', 'An unknown shape goes back to the recast default.')
return 'Full bar under the icon: the fill runs under the icon, and the icon fits the row'
