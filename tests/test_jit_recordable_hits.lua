-- Functions that run every frame, or find kept work every frame, make no closure. LuaJIT closes a closure's upvalues
-- before every return of a function that makes one, which it can't record, so each call to such a function runs in
-- the interpreter, a found cache included. Each one here is found by its definition in the file and checked for a
-- function inside it.
local util = require('jit.util');
local CHECKED = {
    ['ui/client_fonts.lua'] = { 'function compact_bounds(', 'function client_fonts.countdown_renderer(' },
    ['ui/hud.lua'] = { 'function place_runs(', 'function build_places(', 'function set.measure(', 'local function icon_lines(',
        'local function text_lines(' },
    ['ui/party_layout.lua'] = { 'local function effect_order(' },
    ['core/skillchains.lua'] = { 'function methods:refresh(' },
};
-- Every function prototype in the file, by the line it starts on.
local function prototypes(chunk)
    local by_line, list = {}, { chunk };
    while #list > 0 do
        local proto = table.remove(list);
        local info = util.funcinfo(proto);
        by_line[info.linedefined] = proto;
        for index = 1, info.gcconsts or 0 do
            local constant = util.funck(proto, -index);
            if type(constant) == 'proto' then list[#list + 1] = constant; end
        end
    end
    return by_line;
end
local checked, made = 0, {};
for name, definitions in pairs(CHECKED) do
    local file = assert(io.open(ADDON_DIR .. '/' .. name, 'rb'));
    local text = file:read('*a');
    file:close();
    local by_line = prototypes(assert(loadstring(text, '=' .. name)));
    for _, definition in ipairs(definitions) do
        local at = text:find(definition, 1, true);
        assert(at and not text:find(definition, at + 1, true), 'Fixture: ' .. name .. ' defines ' .. definition .. ' once.');
        local line = select(2, text:sub(1, at):gsub('\n', '')) + 1;
        local proto = assert(by_line[line], 'Fixture: ' .. name .. ' has a function at line ' .. line);
        if util.funcinfo(proto).children ~= false then made[#made + 1] = name .. ':' .. line .. ' ' .. definition .. ')'; end
        checked = checked + 1;
    end
end
assert(checked == 9, 'Fixture: every function was checked: ' .. checked);
assert(#made == 0, 'These make a closure: ' .. table.concat(made, ', '));
return 'The functions that run every frame make no closure';
