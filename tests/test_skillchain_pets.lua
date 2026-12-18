-- Pets in the Skillchain display (core/chain_reader.lua, core/skillchains.lua, ui/skillchain_display.lua). On Phoenix
-- only an avatar's blood pacts and an automaton's weapon skills have skillchain properties: a jug pet's move is picked by
-- Sic from the era jug lists, whose moves have none. Your automaton uses one weapon skill of those its skill has reached,
-- its melee skill or its ranged skill for a Sharpshot frame: with an attachment that holds its TP, the highest one that
-- continues the chain, and without, the one most of your maneuvers match, then the highest, then the higher id. That one
-- is in Your skills when it continues the chain, ready at 1000 pet TP. A party member's pet moves are learned from what
-- the pet is seen to use, shown under the owner's name, and go once the owner is in view without that pet.
local observer, chains = require('core.observer'), require('core.skillchains');
local reader = require('core.chain_reader');
local DATA = require('data.skillchains');
local display = require('ui.skillchain_display');
local defaults = require('ui.defaults');
local recast_icons = require('ui.recast_icons');

local self_id, ally, friend, stranger = 1001, 1002, 1003, 1004;
local mob = 0x1066010;
-- Pets take the zone's dynamic ids: index 0x700 is id 0x1066800 in zone 102 (src/map/zone_entities.cpp :697).
local IFRIT, PUPPET, NEW_PET, STRAY_PET = 0x1066800, 0x1066801, 0x1066802, 0x1066804;
local FAST_BLADE, BURNING_BLADE, FLAT_BLADE, SMASH_AXE, DOUBLE_THRUST = 32, 33, 35, 65, 112;
local BURNING_STRIKE, CHIMERA_RIPPER, STRING_CLIPPER, ARCUBALLISTA, CANNIBAL_BLADE, DAZE = 546, 1940, 1941, 1942, 2065, 2066;
local SLAPSTICK, KNOCKOUT, BACK_HEEL = 1943, 2067, 576;
local HARLEQUIN, VALOREDGE, SHARPSHOT = 0x20, 0x21, 0x22;
local FUSION, FRAGMENTATION, DISTORTION, REVERBERATION, DETONATION = 11, 12, 10, 5, 6;
-- Your maneuvers, as Fire, Thunder and Dark Maneuver, and Inhibitor's attachment byte (item 8451 less 0x2100).
local FIRE, THUNDER, DARK, INHIBITOR = 300, 304, 307, 3;

-- The client's names for the automaton's moves, as monster abilities 256 under their id.
local MOVES = { [CHIMERA_RIPPER] = 'Chimera Ripper', [STRING_CLIPPER] = 'String Clipper', [ARCUBALLISTA] = 'Arcuballista',
    [CANNIBAL_BLADE] = 'Cannibal Blade', [DAZE] = 'Daze', [SLAPSTICK] = 'Slapstick', [KNOCKOUT] = 'Knockout' };
AshitaCore.GetResourceManager = function()
    return { GetString = function(_, kind, id) return kind == 'monsters.abilities' and MOVES[id + 256] or nil; end };
end;
-- The units by index: you at 0x400, Ally at 0x401 with Ifrit, Friend at 0x402 with an automaton and someone outside the
-- party at 0x405 with a pet of their own.
local units = { [0x400] = { id = self_id }, [0x401] = { id = ally, pet = 0x700 }, [0x402] = { id = friend, pet = 0x701 },
    [0x405] = { id = stranger, pet = 0x704 }, [0x700] = { id = IFRIT }, [0x701] = { id = PUPPET }, [0x704] = { id = STRAY_PET } };
local entity = {
    GetServerId = function(_, index) return units[index] and units[index].id or 0; end,
    GetPetTargetIndex = function(_, index) return units[index] and units[index].pet or 0; end,
};
local fake_player = { HasWeaponSkill = function() return false; end, HasSpell = function() return false; end,
    GetMainJob = function() return 18; end, GetMainJobLevel = function() return 75; end,
    GetSubJob = function() return 13; end, GetSubJobLevel = function() return 37; end };
-- Every party member has 300 TP, so their weapon skills are dimmed.
local party_tp = { GetMemberTP = function() return 300; end };
local manager = AshitaCore.GetMemoryManager;
AshitaCore.GetMemoryManager = function(self)
    local memory = manager(self);
    memory.GetEntity = function() return entity; end;
    memory.GetPlayer = function() return fake_player; end;
    memory.GetRecast = function() return nil; end;
    memory.GetParty = function() return party_tp; end;
    return memory;
end;

local snapshot = { valid = true, id = self_id, zone = 102, name = 'Tester', level = 75, job = 18, self_effects = {},
    target = { id = mob }, party = { { id = ally, index = 0x401, name = 'Ally', scope = 'party', zone = 102, slot = 1 },
        { id = friend, index = 0x402, name = 'Friend', scope = 'party', zone = 102, slot = 2 } },
    entities = { [self_id] = { name = 'Tester', kind = 'player' }, [ally] = { name = 'Ally', kind = 'player' },
        [friend] = { name = 'Friend', kind = 'player' }, [mob] = { name = 'Crab', kind = 'monster' },
        [IFRIT] = { name = 'Ifrit', kind = 'pet' }, [PUPPET] = { name = 'Puppet', kind = 'pet' }, [STRAY_PET] = { name = 'Ifrit', kind = 'pet' } } };

-- The data: only avatars' pacts, and each automaton frame's moves at the skill each needs.
for id, row in pairs(DATA.pet_skills) do assert(row.avatar, 'Every pet skill is an avatar\'s blood pact: ' .. id); end
assert(DATA.automaton[VALOREDGE].moves[CANNIBAL_BLADE] == 150 and DATA.automaton[VALOREDGE].moves[CHIMERA_RIPPER] == 0
    and not DATA.automaton[VALOREDGE].ranged and DATA.automaton[SHARPSHOT].ranged and DATA.automaton[SHARPSHOT].moves[DAZE] == 150,
    'Valoredge has Cannibal Blade at 150 melee skill, and Sharpshot Daze at 150 ranged.');

-- What the reader makes of a pet's move.
reader.watching = true;
-- A weapon skill's hit is message 185, a pet's 317.
local function action(actor, category, id)
    local message = category == 3 and 185 or 317;
    return MOCK.packet(0x028, MOCK.action_bytes(actor, category, id, { { id = mob, rows = { { id = mob, message = message, param = 300 } } } }));
end
local function read(t, actor, category, id)
    for _, event in ipairs(observer.read(action(actor, category, id), t, snapshot) or {}) do
        if event.kind == 'chain_skill' then return event; end
    end
end
assert(reader.properties({ category = 11, id = BACK_HEEL, actor = IFRIT, rows = {} }, 1) == nil,
    'A pet\'s monster move with a pact\'s id, Back Heel and Barracuda Dive, isn\'t read as the pact.');
local seen = read(1, PUPPET, 11, CHIMERA_RIPPER);
assert(seen and seen.source == 'automaton' and seen.properties[1] == DETONATION, 'An automaton\'s weapon skill is read as the automaton\'s.');
seen = read(1, mob, 11, CHIMERA_RIPPER);
assert(seen and seen.source == 'mob', 'The same move from a monster is the monster\'s.');
seen = read(1, IFRIT, 13, BURNING_STRIKE);
assert(seen and seen.source == 'pet' and seen.properties[1] == 8, 'A blood pact is read by its own id.');

assert(chains.skill_name('automaton', 9999) == 'Skill 9999 (automaton)', 'A move the client can\'t name is still the automaton\'s.');

local s = defaults.tidy(defaults.make());
s.skillchain.enabled, s.skillchain.show_yours, s.skillchain.show_party = true, true, true;
local function opener(watch, t, id) watch:observe(read(t, ally, 3, id), t, snapshot, s.skillchain); end
local function row_of(rows, source, id)
    for _, row in ipairs(rows) do if row.source == source and row.id == id then return row; end end
end

-- Your automaton: Valoredge at 150 melee skill has Chimera Ripper (Fire, level 0), String Clipper (Thunder, 0) and
-- Cannibal Blade (Dark, 150). After Fast Blade, Chimera Ripper makes Detonation and Cannibal Blade Reverberation.
local own = chains.new();
local function maneuvers(...)
    snapshot.self_effects = {};
    for i, effect in ipairs({ ... }) do snapshot.self_effects[i] = { effect = effect }; end
end
snapshot.pet = { name = 'Puppet', tp = 1000,
    automaton = { name = 'Puppet', frame = VALOREDGE, skills = { { 150, 150 }, { 0, 0 }, { 0, 0 } }, attachments = {} } };
opener(own, 200, FAST_BLADE);
local view = own:refresh(204, s, snapshot);
local cannibal = row_of(view.yours, 'automaton', CANNIBAL_BLADE);
assert(#view.yours == 1 and cannibal and cannibal.result == REVERBERATION, 'With no maneuvers it uses Cannibal Blade, its highest.');
maneuvers(FIRE);
view = own:refresh(204.2, s, snapshot);
local ripper = row_of(view.yours, 'automaton', CHIMERA_RIPPER);
assert(#view.yours == 1 and ripper and ripper.result == DETONATION and ripper.ready and ripper.name == 'Chimera Ripper',
    'With a Fire Maneuver it uses Chimera Ripper, which makes Detonation: ' .. tostring(ripper and ripper.name));
maneuvers(FIRE, THUNDER, THUNDER);
view = own:refresh(204.4, s, snapshot);
assert(#view.yours == 0, 'Two Thunder Maneuvers to one Fire: it uses String Clipper, which doesn\'t chain here.');
maneuvers(FIRE);
snapshot.pet.tp = 900;
view = own:refresh(204.6, s, snapshot);
assert(row_of(view.yours, 'automaton', CHIMERA_RIPPER).ready == false, 'Dimmed under 1000 pet TP.');
snapshot.pet.tp = nil;
view = own:refresh(204.8, s, snapshot);
assert(row_of(view.yours, 'automaton', CHIMERA_RIPPER).ready, 'Ready when the pet\'s TP isn\'t known.');
snapshot.pet.tp = 1000;
-- With Inhibitor it uses the highest one that continues the chain, whatever the maneuvers.
snapshot.pet.automaton.attachments = { 0, INHIBITOR };
view = own:refresh(205, s, snapshot);
assert(#view.yours == 1 and row_of(view.yours, 'automaton', CANNIBAL_BLADE), 'With Inhibitor and a Fire Maneuver, Cannibal Blade.');
maneuvers(DARK);
-- On Transfixion Cannibal Blade chains too, and String Clipper makes Distortion. Cannibal Blade needs 150 melee skill.
snapshot.pet.automaton.attachments = {};
opener(own, 210, DOUBLE_THRUST);
view = own:refresh(214, s, snapshot);
assert(#view.yours == 1 and row_of(view.yours, 'automaton', CANNIBAL_BLADE), 'With a Dark Maneuver at 150, Cannibal Blade.');
snapshot.pet.automaton.skills[1][1] = 149;
view = own:refresh(214.2, s, snapshot);
local clipper = row_of(view.yours, 'automaton', STRING_CLIPPER);
assert(#view.yours == 1 and clipper and clipper.result == DISTORTION,
    'At 149 there\'s no Cannibal Blade, and String Clipper, the higher id of the two left, makes Distortion.');
-- Harlequin on Transfixion: Slapstick (Thunder, 0) makes Reverberation and Knockout (Wind, 145) Distortion.
snapshot.pet.automaton = { name = 'Puppet', frame = HARLEQUIN, skills = { { 150, 150 }, { 0, 0 }, { 0, 0 } }, attachments = {} };
maneuvers(THUNDER);
view = own:refresh(214.4, s, snapshot);
assert(#view.yours == 1 and row_of(view.yours, 'automaton', SLAPSTICK).result == REVERBERATION, 'A Thunder Maneuver: Slapstick.');
snapshot.pet.automaton.attachments = { 0, 0, INHIBITOR };
view = own:refresh(214.6, s, snapshot);
assert(#view.yours == 1 and row_of(view.yours, 'automaton', KNOCKOUT).result == DISTORTION,
    'With Inhibitor, Knockout, the highest that chains, whatever the maneuvers.');
-- On Smash Axe's Induration Knockout makes nothing, so with Inhibitor it uses Slapstick, the highest one that does.
opener(own, 216, SMASH_AXE);
view = own:refresh(219.5, s, snapshot);
assert(#view.yours == 1 and row_of(view.yours, 'automaton', SLAPSTICK).result == FRAGMENTATION, 'With Inhibitor a move that chains comes before a higher one that doesn\'t.');
maneuvers();
-- Sharpshot goes by its ranged skill: Daze's Impaction on Liquefaction makes Fusion.
snapshot.pet.automaton = { name = 'Puppet', frame = SHARPSHOT, skills = { { 150, 150 }, { 0, 0 }, { 0, 0 } }, attachments = {} };
opener(own, 220, BURNING_BLADE);
view = own:refresh(224, s, snapshot);
assert(not row_of(view.yours, 'automaton', DAZE), 'Sharpshot with 150 melee and no ranged skill has no Daze.');
snapshot.pet.automaton = { name = 'Puppet', frame = SHARPSHOT, skills = { { 0, 0 }, { 150, 150 }, { 0, 0 } }, attachments = {} };
view = own:refresh(224.5, s, snapshot);
assert(row_of(view.yours, 'automaton', DAZE) and row_of(view.yours, 'automaton', DAZE).result == FUSION, 'With 150 ranged skill, Daze.');
snapshot.pet = nil;
view = own:refresh(225, s, snapshot);
assert(#view.yours == 0, 'With no automaton out, none.');

-- The party's pets: Ally's Ifrit and Friend's automaton are learned from what they use, a stranger's isn't.
local watch = chains.new();
watch:observe(read(300, IFRIT, 13, BURNING_STRIKE), 300, snapshot, s.skillchain);
watch:observe(read(300.2, PUPPET, 11, CHIMERA_RIPPER), 300.2, snapshot, s.skillchain);
watch:observe(read(300.4, STRAY_PET, 13, BURNING_STRIKE), 300.4, snapshot, s.skillchain);
assert(watch.learned_pets[ally] and watch.learned_pets[friend] and not watch.learned_pets[stranger], 'Only party members\' pets are learned.');
opener(watch, 320, BURNING_BLADE);
view = watch:refresh(324, s, snapshot);
local pact = row_of(view.party, 'pet', BURNING_STRIKE);
assert(pact and pact.who == 'Ally' and pact.result == FUSION and pact.ready and pact.tp == nil and pact.name == 'Burning Strike',
    'Ally\'s Ifrit: Burning Strike on Liquefaction makes Fusion, counted as ready though Ally has 300 TP.');
-- The log names a pact that landed, here with no chain in the packet, with its source and id for its icon.
watch:observe(read(326, IFRIT, 13, BURNING_STRIKE), 326, snapshot, s.skillchain);
local logged = watch.log[1];
assert(logged.source == 'pet' and logged.id == BURNING_STRIKE and logged.skill == 'Burning Strike',
    'The log has Burning Strike as a pact: ' .. tostring(logged.source) .. ' ' .. tostring(logged.skill));
opener(watch, 340, FAST_BLADE);
view = watch:refresh(344, s, snapshot);
local ripped = row_of(view.party, 'automaton', CHIMERA_RIPPER);
assert(ripped and ripped.who == 'Friend' and ripped.result == DETONATION and ripped.name == 'Chimera Ripper',
    'Friend\'s automaton: Chimera Ripper on Scission makes Detonation.');
-- Friend walks out of view and back with the same automaton: its move stays throughout.
local away = units[0x402];
units[0x402] = nil;
assert(row_of(watch:refresh(344.2, s, snapshot).party, 'automaton', CHIMERA_RIPPER), 'Out of view, Friend\'s automaton keeps its move.');
units[0x402] = away;
assert(row_of(watch:refresh(344.4, s, snapshot).party, 'automaton', CHIMERA_RIPPER), 'Back with the same one, it still does.');
-- Ally's own weapon skills stay weapon skills, dimmed under 1000 TP.
local blade = row_of(view.party, 'weaponskill', BURNING_BLADE);
assert(blade and blade.who == 'Ally' and blade.ready == false and blade.tp == 300, 'Ally\'s Burning Blade is a weapon skill row at 300 TP.');
watch:observe(read(346, PUPPET, 11, CHIMERA_RIPPER), 346, snapshot, s.skillchain);
logged = watch.log[1];
assert(logged.source == 'automaton' and logged.id == CHIMERA_RIPPER
    and logged.skill == 'Chimera Ripper (automaton)', 'The log has Chimera Ripper as the automaton\'s: ' .. tostring(logged.skill));
-- Ally calls Leviathan and it uses Barracuda Dive before any refresh: Ifrit's Burning Strike goes with Ifrit.
local BARRACUDA_DIVE = 576;
units[0x401].pet, units[0x700], units[0x702] = 0x702, nil, { id = NEW_PET };
watch:observe(read(360, NEW_PET, 13, BARRACUDA_DIVE), 360, snapshot, s.skillchain);
local fresh = watch.learned_pets[ally];
assert(fresh and fresh.pet == NEW_PET and fresh.moves[BARRACUDA_DIVE] == 'pet' and fresh.moves[BURNING_STRIKE] == nil,
    'A new pet starts over, even before a refresh.');
opener(watch, 360.5, DOUBLE_THRUST);
view = watch:refresh(364.5, s, snapshot);
assert(row_of(view.party, 'pet', BARRACUDA_DIVE) and not row_of(view.party, 'pet', BURNING_STRIKE),
    'Leviathan\'s Barracuda Dive shows on Transfixion, and Ifrit\'s Burning Strike is gone.');
-- Every weapon skill a member was seen to use is listed when it chains: on Liquefaction, Ally's Flat Blade and Fast Blade.
opener(watch, 366, FLAT_BLADE);
opener(watch, 368, BURNING_BLADE);
view = watch:refresh(369, s, snapshot);
assert(row_of(view.party, 'weaponskill', FLAT_BLADE) and row_of(view.party, 'weaponskill', FAST_BLADE), 'Both of Ally\'s that chain show.');
-- Readied moves: a pact by its own id, and an automaton's move as a monster's.
s.skillchain.show_incoming = true;
local function ready(t, actor, message, id)
    local packet = MOCK.packet(0x028, MOCK.action_bytes(actor, 7, 0x6175, { { id = mob, rows = { { id = mob, message = message, param = id } } } }));
    for _, event in ipairs(observer.read(packet, t, snapshot) or {}) do
        if event.kind == 'chain_ready' then watch:observe(event, t, snapshot, s.skillchain); end
    end
end
opener(watch, 370, BURNING_BLADE);
ready(373, NEW_PET, 326, BURNING_STRIKE);
ready(373, PUPPET, 43, CHIMERA_RIPPER);
view = watch:refresh(373.5, s, snapshot);
local readied_pact, readied_move;
for _, row in ipairs(view.incoming) do
    if row.name == 'Burning Strike' then readied_pact = row; elseif row.name == 'Chimera Ripper' then readied_move = row; end
end
assert(readied_pact and readied_pact.result == FUSION, 'A readied Burning Strike would make Fusion.');
assert(readied_move and readied_move.breaks, 'A readied Chimera Ripper is read as the monster move, which starts it over here.');
-- Ally's pet leaves: its moves go.
units[0x401].pet = nil;
view = watch:refresh(374, s, snapshot);
assert(not row_of(view.party, 'pet', BARRACUDA_DIVE) and watch.learned_pets[ally] == nil, 'With the pet gone its moves go.');
assert(watch.learned_pets[friend], 'Friend still has the same automaton.');

-- A zone change: the pets are made anew, where a new one can have the old one's index, so none of their moves stay.
assert(watch.learned_pets[friend], 'Fixture: a pet\'s moves are known.');
watch:forget_all();
assert(next(watch.learned_pets) == nil, 'A zone change forgets the members\' pets.');

-- The display: a pact's icon is its job ability, an automaton's move has none, and your automaton's moves never take
-- the best closer's mark, as the automaton picks its own.
local real_icon_draw, iconed = recast_icons.draw, {};
recast_icons.draw = function(_, row) iconed[#iconed + 1] = row.kind .. ':' .. tostring(row.spell_id or row.ability_id); return true; end;
local callbacks = { changed = function() end };
local moving = { shift = false, over_settings = false, mx = -1, my = -1, down = false, screen_width = 1920, screen_height = 1080, hover = false };
for _, id in ipairs(chains.IDS) do s[id].preview = false; end
s.skillchain.show_icons, s.skillchain.show_float, s.skillchain.show_go_cue = true, false, false;
local chain = chains.samples(13).chain;
local function filled(yours, party, best)
    s.skillchain.show_best = best;
    MOCK.imgui_calls, iconed = {}, {};
    display.draw({ skillchains = { chain = chain, yours = yours, party = party, incoming = {}, spells = {}, on_players = {} } }, s, 13, callbacks, moving);
    local count = 0;
    for _, call in ipairs(MOCK.imgui_calls) do if call[1] == 'draw:AddRectFilled' then count = count + 1; end end
    return count;
end
local weaponskill = { { source = 'weaponskill', id = 42, name = 'Savage Blade', result = 13, level = 3, ready = true } };
local automaton = { { source = 'automaton', id = CHIMERA_RIPPER, name = 'Chimera Ripper (automaton)', result = DETONATION, level = 1, ready = true } };
assert(filled(weaponskill, {}, true) - filled(weaponskill, {}, false) == 1, 'A ready weapon skill takes the mark.');
assert(filled(automaton, {}, true) - filled(automaton, {}, false) == 0, 'A ready automaton move doesn\'t.');
assert(#iconed == 0, 'An automaton\'s move has no icon: ' .. table.concat(iconed, ','));
local both = { automaton[1], weaponskill[1] };
assert(filled(both, {}, true) - filled(both, {}, false) == 1, 'Listed above a ready weapon skill, it leaves the mark to that one.');
filled({}, { { who = 'Ally', source = 'pet', id = BURNING_STRIKE, name = 'Burning Strike', result = FUSION, level = 2, ready = true } }, false);
assert(iconed[1] == 'ability:1058', 'A party pact\'s icon is its job ability: ' .. tostring(iconed[1]));
recast_icons.draw = real_icon_draw;
AshitaCore.GetMemoryManager = manager;
return 'Skillchain lists your automaton\'s weapon skills and the party\'s pet moves';
