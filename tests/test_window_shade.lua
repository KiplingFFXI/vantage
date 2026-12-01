-- The Original FFXI window art (ui/client_skin.lua): a white background tint, the skin's own, draws the art in the
-- game's darker shade on every window type but the parchment one (7). Any other color tints it as it is. The settings
-- window's headings are gold on the stock blue (test_main_page.lua checks the caption bands).
local textures = {};
for _, name in ipairs({ 'newtex', 'corner', 'hfr1', 'vfr1' }) do textures[name] = { id = name, width = 32, height = 32 }; end
package.loaded['ui.client_assets'] = { texture = function(_, name) return textures[name]; end };
local skin, theme = require('ui.client_skin'), require('ui.theme');
local defaults, original_skin = require('ui.defaults'), require('original_skin_fixture');
local s = defaults.make();
original_skin(s);
local backs = {};
local list = { AddImage = function(_, id, _, _, _, _, color) if id == 'newtex' then backs[#backs + 1] = color; end end };
local rect = { x = 0, y = 0, width = 64, height = 64 };
local function back(window_type, color)
    backs = {};
    s.style.window_type, s.style.background_color = window_type, color;
    assert(skin.panel(list, rect, s.style, {}), 'Fixture: the panel draws its art.');
    return backs[1];
end
local white, custom = { 1, 1, 1, 1 }, { 0.5, 0.8, 0.3, 1 };
assert(back(1, white) == theme.u32({ 0.62, 0.62, 0.72, 1 }, s.style.opacity), 'The stock white draws the game\'s darker shade.');
assert(back(4, white) == theme.u32({ 0.62, 0.62, 0.72, 1 }, s.style.opacity), 'Every blue window type takes it.');
assert(back(7, white) == theme.u32(white, s.style.opacity), 'The parchment window keeps its art as it is.');
assert(back(1, custom) == theme.u32(custom, s.style.opacity), 'A color of your own tints the art as it is.');
assert(back(1, { 1, 1, 1, 0.5 }) == theme.u32({ 0.62, 0.62, 0.72, 0.5 }, s.style.opacity), 'The shade keeps the color\'s own alpha.');
s.style.background_color = { 1, 1, 1, 1 };
assert(theme.current(s) == 'Original FFXI', 'A save with the stock white still reads as the skin, not Custom.');

-- Gold headings on the stock blue window, and the parchment keeps its dark ones.
s.style.window_type = 1;
local look = theme.window(s);
assert(math.abs(look.headings[1] - 0xf3 / 255) < 1e-9 and math.abs(look.headings[3] - 0x9f / 255) < 1e-9, 'Headings are gold.');
assert(look.text[1] == 1 and look.text[3] == 1, 'The text stays white, so headings stand apart.');
s.style.window_type = 7;
assert(theme.window(s).headings[1] < 0.2, 'The parchment window keeps its dark headings.');
