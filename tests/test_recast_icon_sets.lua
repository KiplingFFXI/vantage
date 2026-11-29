-- Recast pictures in your own icon sets (ui/icon_packs.lua, ui/recast_icons.lua): a set's recasts folder holds a picture
-- per spell, job ability or weapon skill, named s, a or w and its number. A set with any is a Recast icons choice, and a
-- recast it has no picture for draws as with Original FFXI.
local actions_drawn = {};
package.loaded['ui.action_icons'] = {
    prepare = function() end, clear = function() end, warmup_steps = function() return {}; end,
    draw = function(_, artwork, hq, nq, x, y, size)
        actions_drawn[#actions_drawn + 1] = { artwork = artwork, hq = hq, nq = nq, size = size };
        return true;
    end,
};
local assets, packs, icons = require('ui.client_assets'), require('ui.icon_packs'), require('ui.icons');
local recast_icons, defaults = require('ui.recast_icons'), require('ui.defaults');

local function be16(value) return string.char(math.floor(value / 256) % 256, value % 256); end;
local function be32(value) return be16(math.floor(value / 65536)) .. be16(value % 65536); end;
local function png(side) return '\137PNG\r\n\26\n' .. be32(13) .. 'IHDR' .. be32(side) .. be32(side) .. '\8\6\0\0\0'; end;

local ROOT = 'C:/Sets';
local function file(name, size) return { name = name, folder = false, size = size or 100 }; end;
local function folder(name) return { name = name, folder = true, size = 0 }; end;
local tree = {
    [ROOT] = { folder('Mixed'), folder('Actions'), folder('Wrapped') },
    [ROOT .. '/Mixed'] = { file('33.png'), folder('Recasts') },
    [ROOT .. '/Mixed/Recasts'] = { file('s144.png'), file('a35 Provoke.png'), file('w42.png'), file('A35.png'), file('Fire.png'),
        file('s145.png', 2 * 1024 * 1024), file('notes.txt') },
    [ROOT .. '/Actions'] = { folder('recasts') },
    [ROOT .. '/Actions/recasts'] = { file('a33.png'), file('a34.png') },
    [ROOT .. '/Wrapped'] = { folder('Wrapped') },
    [ROOT .. '/Wrapped/Wrapped'] = { folder('recasts') },
    [ROOT .. '/Wrapped/Wrapped/recasts'] = { file('s1.png') },
};
local pictures = {};
for _, path in ipairs({ 'Mixed/33.png', 'Mixed/Recasts/s144.png', 'Mixed/Recasts/a35 Provoke.png', 'Mixed/Recasts/w42.png',
    'Actions/recasts/a33.png', 'Actions/recasts/a34.png', 'Wrapped/Wrapped/recasts/s1.png' }) do
    pictures[ROOT .. '/' .. path] = png(32);
end;
local uploads, next_id = {}, 100;
assets._set_platform_for_tests({
    list = function(path)
        local entries = tree[path];
        if not entries then return nil, 'Fixture folder missing.'; end;
        local out = {};
        for index, entry in ipairs(entries) do out[index] = { name = entry.name, folder = entry.folder, size = entry.size }; end;
        return out;
    end,
    read = function(path) return pictures[path], 'Fixture file missing.'; end,
    upload_picture = function(bytes)
        next_id = next_id + 1;
        uploads[#uploads + 1] = { id = next_id, bytes = bytes };
        local id = next_id;
        return { id = id, release = function() end };
    end,
});
packs._set_folder_for_tests(ROOT);
local function next_present() assets.icon_frame(); packs.frame(); end;

do -- Section: the recasts folder is read into its set.
    assert(table.concat(packs.names(), ',') == 'Mixed', 'Icons lists only the sets with effect pictures.');
    assert(table.concat(packs.names('recasts'), ',') == 'Actions,Mixed,Wrapped', 'Recast icons lists the sets with recast pictures.');
    assert(packs.has('Mixed', 's144') and packs.has('Mixed', 'a35') and packs.has('Mixed', 'w42') and packs.has('Mixed', 33),
        'Recast pictures sit beside the effect ones, by key.');
    assert(not packs.has('Mixed', 's145'), 'A picture over 1 MB is left out.');
    local report = packs.report();
    local mixed, wrapped;
    for _, set in ipairs(report.sets) do
        if set.name == 'Mixed' then mixed = set; elseif set.name == 'Wrapped' then wrapped = set; end;
    end;
    assert(mixed.pictures == 1 and mixed.recast_pictures == 3, 'The report counts both kinds.');
    local reasons = {};
    for _, left in ipairs(mixed.left_out) do reasons[left.file] = left.reason; end;
    assert(reasons['Recasts/A35.png'] == 'Another picture in this set is already for job ability 35.', 'A second picture for one ability.');
    assert(reasons['Recasts/Fire.png'] == 'Its name doesn\'t start with s, a or w and a number, as in s144.png.', 'A picture named otherwise.');
    assert(reasons['Recasts/s145.png'] == 'It is over 1 MB.' and reasons['Recasts/notes.txt'] == nil, 'Too big, and a text file is no problem.');
    assert(wrapped.inner_folder == 'Wrapped' and wrapped.recast_pictures == 1, 'A set one folder down is read from there.');
end; -- end of section

do -- Section: the Recast icons choices and the line under them.
    local list, names = icons.choices('Original FFXI', 'recasts');
    assert(table.concat(list, ',') == 'Original FFXI,XI View,Actions,Mixed,Wrapped', 'Built-in first, then the sets with recast pictures.');
    assert(icons.choices('Original FFXI', 'recasts') == list and icons.choices('Original FFXI') ~= list, 'Each kind has its own list, kept.');
    local _, gone = icons.choices('Gone', 'recasts');
    assert(gone.Gone == 'Gone (not in the icons folder)', 'A set that is away says so.');
    assert(icons.recast_reason('Original FFXI') == nil and icons.recast_reason('Mixed') ~= nil, 'Mixed has pictures left out, so its line says so.');
    assert(icons.recast_reason('Actions') == nil, 'A set with every picture used has no line.');
    assert(icons.recast_reason('Gone'):find('isn\'t in the icons folder', 1, true), 'One that is away says so.');
    tree[ROOT] = { folder('Mixed'), folder('Actions'), folder('Wrapped'), folder('Plain') };
    tree[ROOT .. '/Plain'] = { file('40.png') };
    pictures[ROOT .. '/Plain/40.png'] = png(32);
    packs.reload();
    local plain_list, plain = icons.choices('Plain', 'recasts');
    assert(plain.Plain == 'Plain (no recast pictures)' and plain_list[#plain_list] == 'Plain', 'A set with no recast pictures says so.');
    assert(icons.recast_reason('Plain'):find('has no recasts folder', 1, true), 'And its line says why.');
    local settings = defaults.tidy({ style = { recast_icon_art = 'Mixed' } });
    assert(settings.style.recast_icon_art == 'Mixed', 'A set is kept as the Recast icons choice.');
end; -- end of section

do -- Section: a recast draws its set picture, and as Original FFXI without one.
    local images = {};
    local list = { AddImage = function(_, texture) images[#images + 1] = texture; end };
    local function draw(row)
        images, actions_drawn = {}, {};
        next_present();
        local drawn = recast_icons.draw(list, row, 'Mixed', 0, 0, 32, 1);
        return drawn;
    end;
    assert(draw({ kind = 'spell', spell_id = 144, recast_id = 144 }) and #images == 1 and #actions_drawn == 0, 'Fire draws s144.png.');
    assert(uploads[#uploads].bytes == pictures[ROOT .. '/Mixed/Recasts/s144.png'], 'From its own file.');
    assert(draw({ kind = 'spell', spell_id = 146, recast_id = 146, list_icon_hq = 5, list_icon_nq = 6 }) and #images == 0
        and actions_drawn[1].artwork == 'Original FFXI' and actions_drawn[1].hq == 5, 'A spell with no picture draws as Original FFXI.');
    assert(draw({ kind = 'ability', ability_id = 512 + 35, list_icon_id = 7 }) and #images == 1 and #actions_drawn == 0,
        'A job ability is 512 plus its number: Provoke draws a35.');
    assert(draw({ kind = 'ability', ability_id = 42, list_icon_id = 8 }) and #images == 1, 'A weapon skill draws w42.');
    assert(draw({ kind = 'ability', ability_id = 512 + 36, list_icon_id = 9 }) and #images == 0 and actions_drawn[1].hq == 9,
        'An ability with no picture draws as Original FFXI.');
    -- A shared timer: a cell for each ability, the set's picture where it has one.
    local shared = { kind = 'ability', action_icons = { { ability_id = 512 + 35, list_icon_id = 10 }, { ability_id = 512 + 40, list_icon_id = 11 },
        { ability_id = 512 + 35, list_icon_id = 10 } } };
    assert(draw(shared) and #images == 1 and #actions_drawn == 1 and actions_drawn[1].hq == 11 and actions_drawn[1].size == 15,
        'Each ability once, in cells: Provoke from the set, the other as Original FFXI.');
    local none = { kind = 'ability', action_icons = { { ability_id = 512 + 40, list_icon_id = 11 }, { ability_id = 512 + 41, list_icon_id = 12 } } };
    draw(none);
    assert(#images == 0 and #actions_drawn == 2 and actions_drawn[1].artwork == 'Original FFXI', 'With none in the set, as before.');
    images, actions_drawn = {}, {};
    recast_icons.draw(list, { kind = 'spell', spell_id = 144, list_icon_hq = 5 }, 'XI View', 0, 0, 32, 1);
    assert(#images == 0 and actions_drawn[1].artwork == 'XI View', 'Built-in artwork draws as before.');
    images, actions_drawn = {}, {};
    recast_icons.draw(list, { kind = 'spell', spell_id = 144, list_icon_hq = 5 }, 'Gone', 0, 0, 32, 1);
    assert(#images == 0 and actions_drawn[1].artwork == 'Original FFXI', 'A set that is away draws as Original FFXI.');
end; -- end of section

return 'Recast pictures in your own icon sets';
