-- The tooltips say what the thing under the mouse is, in the game's words, with its time. How a time was worked out is
-- left to Copy timer details, which still says it.
local hud = require('ui.hud');
local catalog = require('core.catalog');
local panel = { horizon = 300 };

local resources = AshitaCore.GetResourceManager;
local reads = 0;
AshitaCore.GetResourceManager = function()
    return {
        GetSpellById = function(_, id) reads = reads + 1; return id == 144 and { Description = { 'Deals fire damage.' } } or nil; end,
        GetAbilityById = function(_, id) reads = reads + 1; return id == 547 and { Description = { 'Increases attack\nbut lowers defense.' } } or nil; end,
        GetItemById = function(_, id) reads = reads + 1; return id == 15840 and { Description = { 'Enchantment: Teleport.' } } or nil; end,
        GetStatusIconByIndex = function() return nil; end,
    };
end;

-- A spell, an ability and an item recast each say what they are.
local spell = { domain = 'recast', kind = 'spell', name = 'Fire', recast_id = 144, spell_id = 144, deadline = 110, total = 15, status = 'server',
    reason = 'Client spell recast.' };
assert(hud.tooltip(spell, 100, panel) == 'Fire\nDeals fire damage.\nReady in 10s\nFull recast: 15s', hud.tooltip(spell, 100, panel));
local ability = { domain = 'recast', kind = 'ability', name = 'Berserk', ability_id = 547, deadline = 160, status = 'server' };
assert(hud.tooltip(ability, 100, panel) == 'Berserk\nIncreases attack but lowers defense.\nReady in 1m', hud.tooltip(ability, 100, panel));
local item = { domain = 'recast', kind = 'item', name = 'Tavnazian Ring', item_id = 15840, deadline = 400, status = 'server' };
assert(hud.tooltip(item, 100, panel):find('^Tavnazian Ring\nEnchantment: Teleport%.'), hud.tooltip(item, 100, panel));
local before = reads;
hud.tooltip(spell, 100, panel);
assert(reads == before, 'Each is read once.');
-- A shared timer names its actions, and a lock still shows.
local shared = { domain = 'recast', kind = 'ability', name = 'Sharpshot', deadline = 105, status = 'server', locked = true,
    action_icons = { { name = 'Sharpshot' }, { name = 'Barrage' } } };
assert(hud.tooltip(shared, 100, panel) == 'Sharpshot\nShared by Sharpshot, Barrage.\nReady in 5s\nAbilities are locked.', hud.tooltip(shared, 100, panel));
assert(catalog.action_description('spell', 1) == nil and catalog.action_description('odd', 144) == nil, 'One with none says nothing.');

-- An effect: what it does, who it's on and from, the time left marked as an estimate where it is one, and how long it lasts.
local estimated = { effect = 33, name = 'Haste', entity_name = 'Ally', source_name = 'Aster', status = 'estimated', timing = 'learned',
    deadline = 200, total = 180, start = 20, observed_at = 90, reason = 'From your casts.' };
local tip = hud.tooltip(estimated, 100, panel);
assert(tip == 'Haste\nOn Ally\nFrom Aster\nTime left: 1m (estimate)\nLasts 3m', tip);
for _, gone in ipairs({ 'Elapsed', 'Last observed', 'Estimated from', 'From your casts', '#33' }) do
    assert(not tip:find(gone, 1, true), 'No ' .. gone .. ': ' .. tip);
end
estimated.exact = true;
assert(not hud.tooltip(estimated, 100, panel):find('estimate', 1, true), 'A length known exactly is no estimate.');
local server = { effect = 33, name = 'Haste', status = 'server', deadline = 145 };
assert(hud.tooltip(server, 100, panel) == 'Haste\nTime left: 45s', hud.tooltip(server, 100, panel));
local seen = { effect = 33, name = 'Haste', status = 'observed' };
assert(hud.tooltip(seen, 100, panel) == 'Haste', 'One with no countdown is its name: ' .. hud.tooltip(seen, 100, panel));

-- Copy timer details keeps where each time came from.
assert(hud.details(estimated, 100, panel):find('Elapsed', 1, true) and hud.details(seen, 100, panel):find('observed', 1, true),
    'The copied details still say how each time was worked out.');
AshitaCore.GetResourceManager = resources;
return 'Tooltips describe the thing, not how its time was worked out';
