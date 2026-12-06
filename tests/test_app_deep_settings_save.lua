-- A settings file nested deeper than any save goes can't be read, and a change then isn't saved over it. The line
-- that says so gives the read's own reason, not the one for a file that isn't JSON.
local SNAP = { valid = true, id = 1001, name = 'Tester', zone = 102, job = 1, self_known = true, self_effects = {}, party = {}, entities = {} };
require('app_fixture')(SNAP);
package.loaded['core.native_party_ui'] = { treasure_open = function() return false; end, update = function() end,
    status = function() return { active = false }; end, restore = function() return true; end, suspend = function() return true; end };
local folder = MOCK_INSTALL_PATH .. '/config/addons/vantage/Tester_1001';
MOCK_MKDIR(folder);
local path = folder .. '/settings.json';
local deep = string.rep('{"a":', 200) .. '{}' .. string.rep('}', 200);
local file = assert(io.open(path, 'wb')); file:write(deep); file:close();
local app = dofile(ADDON_DIR .. '/vantage.lua');
local function command(text) local event = { command = text }; MOCK.fire('command', event); assert(event.blocked); end;
MOCK.fire('load'); app.refresh(0);
for _ = 1, 3 do MOCK.frame(.11); end;
assert(app.state.unread == app.state.path, 'Fixture: the file could not be read.');
command('/vg mute');
local line = tostring(app.state.problem);
assert(line:find('could not be read, so changes are not saved over them', 1, true), 'A change isn\'t saved over it: ' .. line);
assert(line:find('nested deeper than Vantage saves them', 1, true) and not line:find('JSON saved as UTF-8', 1, true),
    'The line gives the read\'s reason: ' .. line);
file = assert(io.open(path, 'rb'));
assert(file:read('*a') == deep, 'The file is kept as it was.');
file:close();
MOCK.fire('unload');
return 'A save over a file too deep to read gives the read\'s reason';
