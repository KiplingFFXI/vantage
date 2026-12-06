-- Drawing the Skillchain sample makes nothing per frame once running: a formed chain with the skills it came from, and a
-- chain only opened with two properties. Measured as test_element_draw_allocation.lua does, with the collector stopped
-- and the compiler off, on an ImGui whose calls keep nothing.
local bit = require('bit');
local imgui = require('imgui');
local function nothing() end
local function yes() return true; end
local function no() return false; end
local io = { DisplaySize = { x = 1920, y = 1080 } };
local list = { AddImage = nothing, AddRect = nothing, AddRectFilled = nothing, AddText = nothing, AddLine = nothing,
    PushClipRect = nothing, PopClipRect = nothing, AddImageQuad = nothing, AddPolyline = nothing, AddTriangleFilled = nothing,
    AddCircle = nothing, AddCircleFilled = nothing, PathArcTo = nothing, PathStroke = nothing, PathClear = nothing };
for name, fn in pairs({ GetWindowDrawList = function() return list; end, GetForegroundDrawList = function() return list; end,
    col32 = function(a, r, g, b) return bit.bor(bit.lshift(a, 24), bit.lshift(b, 16), bit.lshift(g, 8), r); end,
    CalcTextSize = function(text) return #tostring(text) * 7, 14; end, PushFont = nothing, PopFont = nothing, GetFont = function() return 1; end,
    PushStyleVar = nothing, PopStyleVar = nothing, SetNextWindowPos = nothing, SetNextWindowSize = nothing, Begin = yes, End = nothing,
    SetCursorPos = nothing, InvisibleButton = no, IsItemHovered = no, IsItemActive = no, IsMouseClicked = no, GetIO = function() return io; end,
    GetMousePos = function() return -1, -1; end, IsPopupOpen = no }) do rawset(imgui, name, fn); end
require('ui.icons')._set_loader_for_tests(function(id) return 5000 + id; end);

local defaults, chains = require('ui.defaults'), require('core.skillchains');
local display, alloc = require('ui.skillchain_display'), require('alloc_fixture');
local s = defaults.tidy(defaults.make());
for _, id in ipairs(chains.IDS) do s[id].enabled = false; end
s.skillchain.enabled, s.skillchain.preview, s.skillchain.show_route = true, true, true;
local callbacks = { changed = nothing };
local moving = { shift = false, over_settings = false, mx = -1, my = -1, down = false, screen_width = 1920, screen_height = 1080, hover = false };
local now = 1000;
local function frames(count)
    for _ = 1, count do
        now = now + 1 / 60;
        display.draw(nil, s, now, callbacks, moving);
    end
end
frames(1200);
local route = chains.sample.state.route;
assert(chains.sample.state.tier > 0 and route and #route > 1, 'Fixture: a formed chain with the skills it came from.');
local each = alloc.measure(frames, 600);
assert(each < 0.002, ('Drawing a formed chain with its skills makes %.4f KB a frame; nothing expected'):format(each));
chains.sample.state.tier, chains.sample.state.properties = 0, { 1, 2 };
frames(600);
each = alloc.measure(frames, 600);
assert(chains.sample.state.tier == 0, 'Fixture: the chain stays only opened.');
assert(each < 0.002, ('Drawing a chain only opened makes %.4f KB a frame; nothing expected'):format(each));
return 'Drawing the Skillchain sample makes nothing per frame';
