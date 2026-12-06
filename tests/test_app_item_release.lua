-- An item picture let go of while drawing is released at the next Present, before anything draws, as it may still be
-- in the last Present's draw list (ui/item_icons.lua). The cache holds 64, so the 65th lets go of the one used longest
-- ago.
local snapshot = { valid = true, id = 1001, name = 'Tester', zone = 102, job = 1, self_known = true, self_effects = {},
    party = {}, entities = {} };
require('app_fixture')(snapshot);
package.loaded['core.native_party_ui'] = { treasure_open = function() return false; end, update = function() end,
    status = function() return { active = false }; end, restore = function() return true; end, suspend = function() return true; end };
local app = dofile(ADDON_DIR .. '/vantage.lua');
MOCK.fire('load'); app.refresh(0); MOCK.frame(.11);
local items = require('ui.item_icons');
local released = {};
items._set_loader_for_tests(function(item) return 7000 + item, function() released[item] = (released[item] or 0) + 1; end; end);
-- Eight new pictures are made a Present, so 64 take eight. The 65th is made at the start of the next one.
for item = 1, 64 do
    local tries = 0;
    while not items.texture(item) do
        tries = tries + 1;
        assert(tries < 3, 'Fixture: picture ' .. item .. ' is made.');
        MOCK.frame(.11);
    end
end
MOCK.frame(.11);
assert(items.texture(65) == 7065, 'Fixture: the 65th is made in this Present.');
assert(released[1] == nil, 'The picture let go of while drawing isn\'t released in that Present.');
MOCK.frame(.11);
assert(released[1] == 1 and released[2] == nil, 'The next Present releases it, once: ' .. tostring(released[1]));
MOCK.frame(.11);
assert(released[1] == 1, 'And not again.');
MOCK.fire('unload');
items._set_loader_for_tests(nil);
return 'An item picture let go of while drawing is released at the next Present';
