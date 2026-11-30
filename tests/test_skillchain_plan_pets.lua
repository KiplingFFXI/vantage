-- Plan a chain (ui/skillchain_settings.lua) lists the avatars' blood pacts and the automaton's weapon skills beside the
-- weapon skills. With Only skills I have on, a pact shows while you have its avatar and the Summoner level for it, main
-- or support, and the automaton's skills show while Puppetmaster is your main or support job. Only the seven automaton
-- skills there by 2007-11-19 are listed: Bone Crusher, Armor Piercer and Magic Mortar came later.
local h = require('panel_fixture')();
local imgui = require('imgui');
local DATA = require('data.skillchains');
local player = AshitaCore:GetMemoryManager():GetPlayer();
local spells = { [288] = true };
player.HasWeaponSkill = function() return false; end;
player.HasSpell = function(_, id) return spells[id] == true; end;
rawset(imgui, 'BeginCombo', function(label) return label == '##chain_plan_1'; end);
local function listed()
    local out = {};
    for _, call in ipairs(MOCK.imgui_calls) do
        if call[1] == 'Selectable' then
            local name = call[2]:match('^(.-)##chain_plan_1_');
            if name then out[name] = true; end;
        end;
    end;
    return out;
end;
local function count(names, suffix)
    local found = 0;
    for name in pairs(names) do if name:sub(-#suffix) == suffix then found = found + 1; end; end;
    return found;
end;
h.fresh(function(s) s.window.sections['Skillchain/plan'] = true; end);
-- Summoner 30 with only Ifrit, Puppetmaster support.
MOCK.player.main_job, MOCK.player.main_level, MOCK.player.sub_job, MOCK.player.sub_level = 15, 30, 18, 15;
h.on('skillchain', 'show');
h.draw();
local names = listed();
assert(h.called('Checkbox', 'Only skills I have##chain_plan_mine'), 'The tick says skills now.');
assert(names['Punch (Ifrit)'] and names['Burning Strike (Ifrit)'] and names['Double Punch (Ifrit)'], 'Ifrit\'s pacts up to 30.');
assert(count(names, ' (Ifrit)') == 3 and count(names, ' (Titan)') == 0, 'No pact past the level, and none of an avatar you lack.');
assert(count(names, ' (automaton)') == 7, 'The seven era automaton skills with Puppetmaster support: ' .. count(names, ' (automaton)'));
-- Warrior support: no automaton skills. Summoner 20: Burning Strike (23) goes.
MOCK.player.sub_job, MOCK.player.main_level = 1, 20;
h.draw();
names = listed();
assert(count(names, ' (automaton)') == 0 and names['Punch (Ifrit)'] and not names['Burning Strike (Ifrit)'], 'Without Puppetmaster, none; pacts by level.');
-- Every skill: all sixteen era pacts and the seven automaton skills, and never the three later ones.
h.draw('Only skills I have##chain_plan_mine');
h.draw();
names = listed();
local pacts = 0;
for _, row in pairs(DATA.pet_skills) do if row.avatar then pacts = pacts + 1; end; end;
local avatars = 0;
for name in pairs(names) do if name:match(' %((%a+)%)$') and not name:find('(automaton)', 1, true) then avatars = avatars + 1; end; end;
assert(pacts == 16 and avatars == 16, 'Every era pact: ' .. avatars);
assert(count(names, ' (automaton)') == 7, 'The seven automaton skills.');
for _, id in ipairs({ 2299, 2300, 2301 }) do
    for name in pairs(names) do assert(not name:find('Skill ' .. id, 1, true), 'No later automaton skill: ' .. id); end;
end;
h.draw('Only skills I have##chain_plan_mine');
return 'Plan a chain lists blood pacts and the era automaton weapon skills';
