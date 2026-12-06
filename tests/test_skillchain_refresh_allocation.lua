-- A skillchain refresh makes nothing once its lists have been as long: the chain list, the party's continuations and
-- the warnings fill the same rows again, and the window alerts know a step they told without making a key for it.
-- Measured as test_element_draw_allocation.lua does, with the collector stopped and the compiler off.
local observer, chains = require('core.observer'), require('core.skillchains');
local reader = require('core.chain_reader');
local defaults, alloc = require('ui.defaults'), require('alloc_fixture');
local self_id, ally, mob, other_mob = 1001, 1002, 0x1000001, 0x1000002;
local snapshot = { valid = true, id = self_id, zone = 102, name = 'Tester', level = 75, job = 1, self_effects = {},
    target = { id = mob }, party = { { id = ally, name = 'Ally', scope = 'party', zone = 102, slot = 1 } },
    entities = { [self_id] = { name = 'Tester', kind = 'player' }, [ally] = { name = 'Ally', kind = 'player' },
        [mob] = { name = 'Crab', kind = 'monster' }, [other_mob] = { name = 'Bee', kind = 'monster' } } };
local BURNING_BLADE, FAST_BLADE, SHOULDER_TACKLE, SAVAGE_BLADE, FUSION = 33, 32, 2, 42, 11;
reader.watching = true;
-- The game's memory manager hands back the same objects each time, as Ashita's does, not the mock's new tables.
local memory = AshitaCore.GetMemoryManager();
AshitaCore.GetMemoryManager = function() return memory; end;
local function skill(t, actor, id, target, added)
    local rows = { { id = target, rows = { { id = target, message = 185, param = 300, added = added } } } };
    for _, event in ipairs(observer.read(MOCK.packet(0x028, MOCK.action_bytes(actor, 3, id, rows)), t, snapshot) or {}) do
        if event.kind == 'chain_skill' then return event; end
    end
end
local watch = chains.new();
local told = 0;
watch.announce = function() told = told + 1; end;
local s = defaults.tidy(defaults.make());
s.chain_list.enabled, s.skillchain.alert_window, s.skillchain.alert_closing = true, true, true;
-- Fusion on the target, a chain opened on another mob, and the ally readying a skill that would start it over.
watch:observe(skill(100, ally, BURNING_BLADE, mob), 100, snapshot, s.skillchain);
watch:observe(skill(103.5, self_id, SHOULDER_TACKLE, mob, 293), 103.5, snapshot, s.skillchain);
watch:observe(skill(103.5, ally, SAVAGE_BLADE, other_mob), 103.5, snapshot, s.skillchain);
watch:observe({ kind = 'chain_ready', actor = ally, actor_name = 'Ally', target = mob, id = FAST_BLADE }, 104, snapshot);
local view = watch:refresh(107, s, snapshot);
assert(view.chain and view.chain.chain == FUSION, 'Fixture: Fusion on the target.');
assert(#view.list == 2 and #view.party > 0 and #view.incoming == 1, ('Fixture: two chains listed, the party\'s continuations and a warning: %d, %d, %d.')
    :format(#view.list, #view.party, #view.incoming));
assert(told == 1, 'Fixture: the window open alert is told once: ' .. told);
local function refreshes(count) for _ = 1, count do watch:refresh(107, s, snapshot); end end
refreshes(50);
local each = alloc.measure(refreshes, 400);
assert(each < 0.002, ('A refresh makes %.4f KB; nothing expected'):format(each));
assert(told == 1, 'The step already told isn\'t told again: ' .. told);
return 'A skillchain refresh makes nothing once its lists have been as long';
