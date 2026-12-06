-- The overhead countdown sizes are kept by font size and text, up to 1,024 of them. A countdown in minutes and seconds
-- has a new text each second, so past that the sizes start over and an old text is measured again.
local countdown, draw = require('ui.countdown_text'), require('ui.overhead_icons');
local measure_text, asked = countdown.measure, 0;
countdown.measure = function() asked = asked + 1; return 20, 10; end;
local config = {};
local function size_of(text) return draw._measure('Agave', text, 12, config); end

local width, height = size_of('1:00');
assert(width == 20 and height == 10 and asked == 1, 'The first text is measured.');
size_of('1:00');
assert(asked == 1, 'A kept text is not measured again.');
for second = 1, 1023 do size_of(('%d:%02d'):format(2 + math.floor(second / 60), second % 60)); end
assert(asked == 1024, 'Each new text is measured: ' .. asked);
size_of('1:00');
assert(asked == 1024, 'With 1,024 kept, the first is still kept.');
size_of('59:59');
assert(asked == 1025, 'One more is measured.');
size_of('1:00');
assert(asked == 1026, 'Past 1,024 the sizes start over, so the first text is measured again.');
width, height = size_of('59:59');
assert(asked == 1026 and width == 20 and height == 10, 'What was measured after starting over is kept.');
countdown.measure = measure_text;
return 'Overhead countdown sizes stop at 1,024 kept';
