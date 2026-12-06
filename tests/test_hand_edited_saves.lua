-- Saves changed by hand. The watch list keeps the first 64, as /vg watch and Watch my target stop there. A profile name
-- with spaces around it in the file is listed, so it loads by that name, and beside the same name without spaces each
-- row loads and deletes by its own name. A file nested deeper than any save goes is
-- refused as unreadable and kept, as one that isn't JSON is: it would read, but saving it again would fail every time.
local defaults = require('ui.defaults');
local profiles = require('core.profiles');
local store = require('core.store');
local folder = MOCK_INSTALL_PATH .. '/config/addons/vantage/';
local function content(name)
    local file = io.open(name, 'rb');
    if not file then return nil; end
    local text = file:read('*a'); file:close(); return text;
end
local function put(name, text)
    local file = assert(io.open(name, 'wb')); file:write(text); file:close();
end

-- 70 watched, typed into the file.
local s = defaults.make();
for i = 1, 70 do s.watch_ids[i] = 16781312 + i; end
s = defaults.tidy(s);
assert(#s.watch_ids == 64 and s.watch_ids[1] == 16781313 and s.watch_ids[64] == 16781376, 'The first 64 are kept: ' .. #s.watch_ids);

-- A profile whose name has spaces around it in the file.
local p = profiles.new(folder);
local made = defaults.make();
made.style.font_size = 23;
assert(p:save_new('Padded', made), 'Fixture: Padded is saved.');
local file = store.read(p.path);
file['  Padded  '], file.Padded = file.Padded, nil;
assert(store.write(p.path, file) and store.read(p.path)['  Padded  '], 'Fixture: the name has spaces around it in the file.');
local listed = p:list();
assert(#listed == 1 and listed[1] == '  Padded  ', 'Fixture: the list shows it as the file has it.');
local other = defaults.make();
assert(p:load(listed[1], other) and other.style.font_size == 23, 'It loads by the name the list shows.');
other.style.font_size = 15;
assert(p:load('Padded', other) and other.style.font_size == 23, 'It loads by the name without the spaces.');
-- The same name without the spaces, typed into the file beside it.
file = store.read(p.path);
file.Padded = store.copy(file['  Padded  ']);
file.Padded.style.font_size = 17;
assert(store.write(p.path, file) and #p:list() == 2, 'Fixture: both rows are listed.');
other.style.font_size = 15;
assert(p:load('  Padded  ', other) and other.style.font_size == 23 and other.active_profile == '  Padded  ',
    'The padded row loads by its own name beside the other: ' .. other.style.font_size);
assert(p:load('Padded', other) and other.style.font_size == 17 and other.active_profile == 'Padded', 'And the other by its.');
assert(p:delete('  Padded  '), 'Fixture: the padded row is deleted.');
file = store.read(p.path);
assert(file.Padded and file['  Padded  '] == nil, 'Delete on the padded row removes that row.');

-- The deepest a real save goes, a profiles file around a whole settings table, reads.
local path = folder .. 'deep.json';
put(path, store.encode({ Healer = defaults.make() }));
assert(store.read(path).Healer, 'A profiles file reads.');
-- 100 deep reads. 101 deep, and 5,000, don't.
local function nested(depth) return string.rep('{"a":', depth - 1) .. '{}' .. string.rep('}', depth - 1); end
put(path, nested(100));
assert(store.read(path), 'A file 100 deep reads.');
local refused = 'config/addons/vantage/deep.json contains settings nested deeper than Vantage saves them. It was kept unchanged.';
for _, depth in ipairs({ 101, 5000 }) do
    put(path, nested(depth));
    local value, why = store.read(path);
    assert(value == nil and why == refused, depth .. ' deep is refused: ' .. tostring(why));
    local ok, problem = store.write(path, { round = 1 });
    assert(not ok and problem == refused and content(path) == nested(depth), 'A save over it says so and keeps the file.');
end
os.remove(path);
return 'Saves changed by hand: the watch list keeps 64, a padded profile name loads, a file nested too deep is refused';
