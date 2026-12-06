-- LuaJIT refuses a file whose main chunk has more than 200 locals, and Vantage then doesn't load. Every file keeps room
-- for 3 more, so a file near the limit is caught here first: move some of its locals into a do block.
local ROOM = 3;
local listing = io.popen('dir /b /s "' .. ADDON_DIR:gsub('/', '\\') .. '\\*.lua" 2>nul');
local files = {};
if listing then
    for line in listing:lines() do files[#files + 1] = line:gsub('\\', '/'):gsub('\r', ''); end;
    listing:close();
end;
assert(#files > 50, 'Fixture: the scan finds the addon files: ' .. #files);
local extra = {};
for k = 1, ROOM do extra[k] = 'local room_probe_' .. k .. ' = ' .. k; end;
extra = table.concat(extra, '\n');
for _, path in ipairs(files) do
    local name = path:sub(#ADDON_DIR + 2);
    local file = assert(io.open(path, 'rb'));
    local text = file:read('*a');
    file:close();
    assert(loadstring(text, '=' .. name), 'Fixture: ' .. name .. ' compiles as it is.');
    -- The probes go before the last line that returns from the main chunk, or at the end of a file with none.
    local at;
    for start in text:gmatch('()\nreturn[ %w_]') do at = start; end;
    local probed = at and text:sub(1, at) .. extra .. text:sub(at) or text .. '\n' .. extra;
    local chunk, why = loadstring(probed, '=' .. name);
    assert(chunk, name .. ' has room for fewer than ' .. ROOM .. ' more top-level locals: ' .. tostring(why));
end;
return 'Every file has room for more top-level locals';
