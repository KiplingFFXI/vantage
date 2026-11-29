-- The skillchain displays share one settings page: Skillchain's rows, then a fold each for Magic burst, Chain list and
-- Chain log, every row writing its own display's settings. Editing shows while one of the three has a display of its
-- own, and picks what the header and the Size and place and When to show tabs change.
local h = require('panel_fixture')();
local function seen(text)
    for _, call in ipairs(MOCK.imgui_calls) do
        for index = 2, #call do
            if type(call[index]) == 'string' and call[index]:find(text, 1, true) then return true; end;
        end;
    end;
    return false;
end;

h.fresh(function(s)
    s.window.sections['Skillchain/burst'], s.window.sections['Skillchain/chain_list'], s.window.sections['Skillchain/chain_log'] = true, true, true;
end);
for _, id in ipairs({ 'skillchain', 'burst', 'chain_list', 'chain_log' }) do
    h.on(id, 'show');
    assert(h.panels.context() == 'skillchain/show', 'Opening ' .. id .. ' opens the one page: ' .. h.panels.context());
end;
assert(h.called('Checkbox', 'Show the burst bonus##frame_burst') and h.called('Checkbox', 'Show bursts##frame_chain_log'),
    'The folds hold their rows, tagged by display.');
h.draw('Show the burst bonus##frame_burst');
assert(h.s.burst.show_bonus == false and h.s.skillchain.show_bonus == nil, 'A row in the Magic burst fold writes Magic burst.');
h.draw('Show element shapes##frame_chain_log');
assert(h.s.chain_log.show_symbols == false and h.s.skillchain.show_symbols == true and h.s.chain_list.show_symbols == true,
    'Rows of one name write only their own display.');
h.draw('Show element shapes##frame_skillchain');
assert(h.s.skillchain.show_symbols == false, 'And Skillchain\'s rows write Skillchain.');
h.draw('On##frame_chain_list');
assert(h.s.chain_list.enabled == true, 'Each fold has its own On.');
assert(not seen('##frame_Editing'), 'With every one shown in Skillchain, there is nothing to pick.');

-- Chain list on with Show other mobs here off has a display of its own, so Editing lists it.
h.s.skillchain.show_others = false;
h.bump();
h.on('chain_list', 'place');
assert(seen('Skillchains: Chain list'), 'Opening Chain list edits its own display.');
h.on('burst', 'place');
assert(seen('Skillchains') and not seen('Skillchains: Magic burst'), 'Magic burst shows in Skillchain, so the page edits Skillchain.');
return 'The skillchain displays: one settings page';
