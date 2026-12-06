-- The settings search lists only the results in view, a row either side to spare, with the room of the rest kept, so a
-- search that finds hundreds of settings draws 11 a frame. Scrolled, the list draws the rows then in view, and one of
-- them opens as any result does.
local h = require('panel_fixture')();
h.fresh();
h.draw();
local query = 'e';
local found = h.window.search(query);
assert(#found > 60, 'Fixture: a search with many results: ' .. #found);

-- The binding copies a size when it is called, so the list fills one table for both gaps: each is kept as drawn.
local imgui = require('imgui');
rawset(imgui, 'Dummy', function(size) MOCK.imgui_calls[#MOCK.imgui_calls + 1] = { 'Dummy', { size[1], size[2] } }; end);
local function listed()
    local rows, gaps, inside = {}, {}, false;
    for _, call in ipairs(MOCK.imgui_calls) do
        if call[1] == 'BeginChild' then inside = call[2] == '##search_results'; end;
        if call[1] == 'EndChild' then inside = false; end;
        if inside and call[1] == 'Selectable' then rows[#rows + 1] = call[2]; end;
        if inside and call[1] == 'Dummy' then gaps[#gaps + 1] = call[2][2]; end;
    end;
    return rows, gaps;
end;
-- Whether a drawn row is that result's: its label, then where it is.
local function shows(row, result) return row ~= nil and row:sub(1, #result.label + 5) == result.label .. '  /  '; end;

h.typed['##find_settings'] = query;
h.draw();
local rows, gaps = listed();
-- The settings window's text is 17 px here, and the mock steps a row 4 px more, as ImGui's spacing does.
local step, height = 21, 17;
assert(#rows == 11 and shows(rows[1], found[1]) and shows(rows[11], found[11]), 'At the top, the first 11 are drawn: ' .. #rows);
assert(#gaps == 1 and gaps[1] == (#found - 12) * step + height, 'The room of the rest is kept below them.');

-- Scrolled 30 rows down, rows 30 to 40 are drawn, with the room of the 29 above and the rest below kept.
MOCK.scroll_y = 30 * step;
h.draw();
rows, gaps = listed();
assert(#rows == 11 and shows(rows[1], found[30]) and shows(rows[11], found[40]), 'Scrolled, the rows in view are drawn: ' .. #rows);
assert(#gaps == 2 and gaps[1] == 28 * step + height and gaps[2] == (#found - 41) * step + height,
    'The room above and below is kept, so each row stays where it was.');
-- ImGui puts its row spacing after the room above, so the first row drawn starts where the 30th row did.
assert(gaps[1] + (step - height) == 29 * step, 'The first row drawn starts where the 30th did.');

-- At the bottom, the last results are drawn and no room is kept under them.
MOCK.scroll_y = #found * step;
h.draw();
rows, gaps = listed();
assert(shows(rows[#rows], found[#found]) and #gaps == 1, 'At the bottom, the last result is drawn.');

-- Typing more there finds fewer, and the list draws its last rows at once, though ImGui pulls the scroll back up only
-- over the frames after.
local narrow = 'alert';
local fewer = h.window.search(narrow);
assert(#fewer > 11 and #fewer < #found - 11, 'Fixture: a search with fewer results: ' .. #fewer);
h.typed['##find_settings'] = narrow;
h.draw();
rows, gaps = listed();
assert(#rows == 11 and shows(rows[1], fewer[#fewer - 10]) and shows(rows[11], fewer[#fewer]),
    'Cut short while scrolled down, its last rows are drawn: ' .. #rows);
assert(#gaps == 1 and gaps[1] == (#fewer - 12) * step + height, 'The room of the rows above them is kept.');
h.typed['##find_settings'] = query;

-- A result in view opens, as any result does.
MOCK.scroll_y = 30 * step;
h.draw();
rows = listed();
local open, opened = h.window.open_result, nil;
h.window.open_result = function(result) opened = result; return open(result); end;
h.draw(rows[6]);
h.window.open_result, MOCK.scroll_y = open, nil;
assert(opened and opened.label == found[35].label and opened.tab == found[35].tab and opened.topic == found[35].topic,
    'The result clicked opens: ' .. tostring(opened and opened.label));
rawset(imgui, 'Dummy', nil);
MOCK.fire('unload');
return 'The settings search lists only the results in view';
