"""Rebuild pinned status metadata and the previously audited duration tables.

Reads Git objects, never the mutable source checkouts. The duration tables are
the author's own committed work and record the Phoenix revision they were built from.
Updating any pin requires a new source review. This tool will not follow a moving
branch. It needs PyYAML.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

import yaml

PHOENIX = '197a6cf3092fa21bb08c41b8a24c1358b875bed0'
DURATION_REV = 'e9725a7fd11792fe8bfc449c85db47b545754306'
# The Phoenix revision the duration tables were built from. The same tables built at PHOENIX give every action here the
# same effects and times (docs/VALIDATION.md).
DURATION_PHOENIX = 'bad97fd681'
ROOT = Path(__file__).resolve().parents[1]
# The effects that can't exist on Phoenix, by why, from an audit of all 668 judged at phoenix/live ed41f351f6 with its
# era settings (docs/VALIDATION.md). The pin above doesn't move this list: recheck it when Phoenix opens WotG content
# or changes those settings.
AUDITED_OUT = {
    # DNC, SCH, GEO or RUN only.
    'job_off': '23, 178-188, 228, 358-370, 375-402, 407, 410-416, 442-443, 448-452, 468-470, 472, 507-508, 513, '
               '517-519, 522-571, 580, 582, 584, 588, 612, 796, 798',
    # Nothing in the code applies them.
    'no_apply_site': '0, 17-18, 53, 158-161, 193, 204, 208, 211-213, 232-234, 244-248, 257, 264, 267, 284, 291-292, '
                     '458-459, 473, 475-476, 481, 486-489, 506, 509-511, 515-516, 572-573, 578, 585, 587, 589-597, '
                     '602, 604-610, 613-618, 620, 622, 624, 627-635',
    # They need a level past 75.
    'level_cap': '222-223, 227, 229-231, 286, 288-290, 298, 330-338, 433, 435-441, 453-457, 460-467, 471, 477, '
                 '479-480, 482-483, 485, 490-494, 496-505, 576, 586, 598, 601',
    # The Abyssea, Campaign, Monstrosity and Trust systems.
    'system_off': '268, 285, 287, 474, 575, 626, 768-788, 790, 807-813',
    # Content Phoenix has switched off.
    'content_tag_off': '275, 328-329, 339, 371, 403, 405-406, 408-409, 417-431, 495, 577, 583, 599-600, 611, 619, '
                       '621, 625',
    # Only in zones with no way in.
    'closed_zone_only': '19-21, 177, 189, 293-297, 432, 434, 447, 512',
    # Items nothing gives, the empty slot marker and a GM-only effect.
    'item_no_source': '270-272',
    'sentinel': '255',
    'gm_only': '603',
    # Only reachable through a shop.
    'shop_only': '277-282, 404, 581',
    # The client has no name or icon for them, so nothing can show them: applied with icon 0, only ever on a mob, or
    # part of a quest from after this era.
    'never_shown': '791-795, 797, 799-803, 806',
}
# Two effects the client has no name or icon for sit only on a monster, each put there by a player's item: Hysteria by
# a Bottle of Hysteroanima and Tomahawk by a Throwing Tomahawk (scripts/items/bottle_of_hysteroanima.lua,
# scripts/globals/job_utils/warrior.lua useTomahawk). The game says nothing of either, so each shows as a possible
# effect, under the name Phoenix gives it and with its item's picture. By effect: the item's name in
# scripts/enum/item.lua and its id.
ITEM_ART = {804: ('BOTTLE_OF_HYSTEROANIMA', 5262), 805: ('THROWING_TOMAHAWK', 18258)}
# The game has no description of either, so the catalog gives what Phoenix does. Hysteria cuts off each of a monster's
# TP moves as it would go off (src/map/ai/states/mobskill_state.cpp :199-205), and the TP spent at its start isn't given
# back, as it is only for an effect that stops the monster acting (:177-181, :340). Spells don't check it. Tomahawk
# takes a quarter off each physical and elemental damage taken mod (scripts/effects/tomahawk.lua), and those count
# from 0, so it weakens a weakness as well as a resistance (src/map/utils/battleutils.cpp :2062-2072,
# scripts/combat/basic/damage_multipliers.lua :28-38).
# Two more get Phoenix's words because the game's say something else. The game's Fast Cast speeds casting up, but
# Phoenix has no Rune Fencer, so its only Fast Cast is a Nyzul Isle affliction at -30 (scripts/globals/nyzul/pathos.lua
# :29, scripts/effects/fast_cast.lua), and Nyzul Isle is closed for now (modules/phoenix/lua/zones/npc_visibility.lua
# :21). The -30 sums with any Fast Cast you have, so a spell's cast time grows by 30% of its base and its recast by half
# that (src/map/utils/battleutils.cpp :5652-5662, :5790-5793). The game's Sange is about Daken, but the era module puts
# the older one back: the next ranged attack throws one more for each Utsusemi shadow until one misses, and the shadows
# go (modules/era/lua/globals/job_utils/ninja.lua :32-37, src/map/entities/battle_entity.cpp :3215, :3222-3233,
# :3243-3244, :3286-3290, :3480-3483).
DESCRIPTIONS = {
    352: ('Your next ranged attack throws an extra shuriken for each Utsusemi shadow you have, until one misses, and the '
          'shadows are lost.'),
    574: 'Spells take longer to cast and recast, by 30% of their base cast time and 15% of their base recast.',
    804: "The monster's TP moves are cut off before they go off, and the TP is lost anyway. Its spells aren't stopped.",
    805: "The monster's resistances and weaknesses to physical and elemental damage are a quarter weaker.",
}
# What players can have: spells and abilities of these content tags (NULL is the base game), on a job up to 18 at level
# 75 or under. Phoenix's era data moves nothing across 75 (Reraise I to III, Banishga and Sekkanoki only). Two spells with
# no tag can't be had: Chocobo Hum has no script, and the era shops sell no scroll of Inundation
# (modules/era/lua/zones/lower_jeuno/npcs/lower_jeuno_vendors.lua).
OPEN_CONTENT = {'NULL', 'ROTZ', 'COP', 'TOAU'}
LATER_JOBS = {'dnc', 'sch', 'geo', 'run'}
NO_SOURCE = {'chocobo_hum', 'inundation'}


def blob(repo, ref, path):
    return subprocess.check_output(['git', '-C', str(repo), 'show', ref + ':' + path])


def tree(repo, ref, path):
    out = subprocess.check_output(['git', '-C', str(repo), 'ls-tree', '--name-only', ref + ':' + path]).decode()
    return sorted(line for line in out.splitlines() if line)


# The files under path that hold pattern (a git grep basic regular expression), at ref.
def grep_paths(repo, ref, pattern, path):
    found = subprocess.run(['git', '-C', str(repo), 'grep', '-l', '-e', pattern, ref, '--', path], capture_output=True)
    if found.returncode not in (0, 1):
        raise RuntimeError('git grep failed: ' + found.stderr.decode())
    return sorted(line.split(':', 1)[1] for line in found.stdout.decode().splitlines() if line)


def merge(base, patch):
    """Lays a module's patch over a dataset as the server does: a null takes a key out, a map merges, the rest replaces."""
    for key, value in patch.items():
        if value is None:
            base.pop(key, None)
        elif isinstance(value, dict) and isinstance(base.get(key), dict):
            merge(base[key], value)
        else:
            base[key] = value


def dataset(read, repo, name):
    """data/<name>.yaml with every loaded module's patch over it, in modules/init.txt's order. A line with a data folder in
    it loads that folder alone, and any other line its first folder's data (src/map/data/yaml/merge.cpp :116-163)."""
    rows = yaml.safe_load(read('data/' + name + '.yaml'))[name]
    roots = []
    for line in read('modules/init.txt').split('\n'):
        parts = [part for part in line.strip().split('/') if part]
        if parts and not parts[0].startswith('#'):
            roots.append('/'.join(parts if 'data' in parts else [parts[0], 'data']))
    for root in dict.fromkeys(roots):
        path = 'modules/' + root + '/' + name + '.yaml'
        if subprocess.run(['git', '-C', str(repo), 'cat-file', '-e', PHOENIX + ':' + path], capture_output=True).returncode == 0:
            merge(rows, yaml.safe_load(read(path))[name])
    return rows


# The Lua folders init.txt loads SQL from, in its order (modules/init.txt). dbtool runs them on the live database after
# the base tables, so what they change about a skill's properties is what the server has.
SQL_MODULES = ['phoenix/sql', 'era/sql/rov', 'era/sql/abyssea', 'era/sql/soa', 'era/sql/wotg']
# The table whose rows give a pet's skills their properties, and the columns that hold them.
SKILL_TABLES = {
    'pet_skills': ['pet_skill_id', 'mob_skill_id', 'pet_anim_id', 'pet_skill_name', 'pet_skill_aoe', 'pet_skill_radius',
                   'pet_skill_distance', 'pet_anim_time', 'pet_prepare_time', 'pet_valid_targets', 'pet_message', 'pet_skill_flag',
                   'pet_skill_param', 'pet_skill_finish_category', 'knockback', 'primary_sc', 'secondary_sc', 'tertiary_sc'],
}
# The weapon skills a level 75 player can reach: a skill level of 276 or under (the A+ cap at 75), or a relic weapon's,
# which needs the weapon and no skill. Only these are exported: no one on Phoenix can use any other.
ERA_SKILL_LEVEL = 276
RELIC_WEAPONSKILLS = {10, 26, 43, 57, 73, 89, 105, 121, 137, 153, 170, 185, 200, 216}
# Which spell scripts can magic burst, by the helper they call (scripts/combat/basic/magic_burst.lua is asked by these
# alone). The Absorb spells never ask, so they can't. Blue magic asks only under Burst Affinity, as the era module leaves
# Azure Lore out (scripts/globals/bluemagic.lua :881, :955, :1052, :1265,
# modules/era/lua/globals/job_utils/blue_mage.lua).
BURST_HELPERS = {'xi.spells.damage.useDamageSpell(': 'damage', 'xi.spells.enfeebling.useEnfeeblingSpell(': 'enfeeble',
                 'xi.spells.absorb.doDrainingSpell(': 'damage', 'xi.spells.enfeebling.useEnfeeblingSong(': 'song', 'xi.spells.blue.useMagicalSpell(': 'blue',
                 'xi.spells.blue.useDrainSpell(': 'blue', 'xi.spells.blue.useBreathSpell(': 'blue',
                 'xi.spells.blue.useEnfeeblingSpell(': 'blue'}
SPELL_FOLDERS = ['black', 'white', 'ninjutsu', 'songs', 'blue']


def sql_values(text):
    """The SET @NAME = value lines of a SQL file, so a row's @SC_FUSION reads as its number."""
    return {name: int(value) for name, value in re.findall(r'^SET @(\w+)\s*=\s*(-?\d+);', text, re.M)}


def sql_field(text, values):
    text = text.strip()
    if not text.startswith("'") and ('+' in text or '|' in text):
        total = 0
        for part in re.split(r'[+|]', text):
            total |= sql_field(part, values)
        return total
    if text.startswith('@'):
        return values[text[1:]]
    if text.startswith("'"):
        return text.strip("'")
    if text == 'NULL':
        return None
    return float(text) if '.' in text else int(text)


def sql_rows(text, table, values):
    rows = {}
    for row in re.findall(r'^INSERT INTO `' + table + r'` VALUES \((.*)\);', text, re.M):
        fields = [sql_field(field, values) for field in re.findall(r"'[^']*'|[^,]+", row)]
        rows[fields[0]] = dict(zip(SKILL_TABLES[table], fields))
    return rows


def apply_module_sql(text, tables, values):
    """What a module's SQL does to the skill tables: its UPDATEs by name or id, DELETEs and INSERTs, in file order."""
    for statement in re.split(r';\s*\n', re.sub(r'--[^\n]*', '', text)):
        statement = ' '.join(statement.split())
        update = re.match(r'UPDATE `?(\w+)`? SET (.+?) WHERE `?(\w+)`? (=|IN) \(?(.+?)\)?$', statement, re.I)
        if update and update[1] in tables:
            rows, key = tables[update[1]], update[3]
            wanted = {sql_field(value, values) for value in re.findall(r"'[^']*'|[^,\s]+", update[5])}
            for column, value in re.findall(r'`?(\w+)`?\s*=\s*(-?[\w@.]+)', update[2]):
                for row in rows.values():
                    if row.get(key) in wanted and column in row:
                        row[column] = sql_field(value, values)
            continue
        delete = re.match(r'DELETE FROM `?(\w+)`? WHERE `?(\w+)`? = (\d+)$', statement, re.I)
        if delete and delete[1] in tables:
            tables[delete[1]].pop(int(delete[3]), None)
            continue
        insert = re.match(r'INSERT INTO `(\w+)` VALUES \((.*)\)$', statement, re.I)
        if insert and insert[1] in tables:
            tables[insert[1]].update(sql_rows('INSERT INTO `' + insert[1] + '` VALUES (' + insert[2] + ');', insert[1], values))


def properties(row):
    return [value for value in (row['primary_sc'], row['secondary_sc'], row['tertiary_sc']) if value]


def title(name):
    return ' '.join(part.capitalize() for part in name.split('_'))


def skillchain_data(read, repo):
    """Everything data/skillchains.lua holds, read from the pinned Phoenix tree with its era SQL applied."""
    kinds = read('data/enums/skillchain_type.yaml')
    names = {}
    types = {}
    for name, ident, level in re.findall(r'^  (\w+):\s+(\d+) # Lv(\d)', kinds, re.M):
        if int(ident) > 0:
            names[name] = int(ident)
            types[int(ident)] = {'name': title(name).replace(' Ii', ' II'), 'level': int(level)}
    if len(types) != 16:
        raise RuntimeError('Pinned skillchain types changed unexpectedly.')
    camel = {title(name).replace(' ', ''): ident for name, ident in names.items()}
    combos = {}
    battle = read('src/map/utils/battleutils.cpp')
    table = battle.split('skillchain_map = {', 1)[1].split('};', 1)[0]
    for closer, resonance, result in re.findall(r'\{ \{ xi::SkillchainType::(\w+), xi::SkillchainType::(\w+) \}, xi::SkillchainType::(\w+) \}', table):
        combos.setdefault(camel[resonance], {})[camel[closer]] = camel[result]
    if sum(len(row) for row in combos.values()) != 29:
        raise RuntimeError('Pinned skillchain table changed unexpectedly.')
    elements = read('scripts/data/element_tables.lua').split('skillchainElementTable =', 1)[1].split('}\n', 1)[0]
    element_ids = {'FIRE': 1, 'ICE': 2, 'WIND': 3, 'EARTH': 4, 'THUNDER': 5, 'WATER': 6, 'LIGHT': 7, 'DARK': 8}
    for element, row in re.findall(r'\[xi.element.(\w+)\s*\] = \{([^}]*)\}', elements):
        for ident, on in enumerate(row.split(','), 1):
            if on.strip() == '1':
                types[ident].setdefault('elements', []).append(element_ids[element])
    weaponskills = {}
    for name, entry in dataset(read, repo, 'weapon_skills').items():
        level = entry.get('level')
        row = {'name': title(name), 'skill': entry['skill'], 'properties': [names[part] for part in entry.get('skillchain', [])]}
        if level:
            row['level'] = level
        if row['properties'] and ((level and level <= ERA_SKILL_LEVEL) or entry['id'] in RELIC_WEAPONSKILLS):
            weaponskills[entry['id']] = row
    text = read('sql/pet_skills.sql')
    tables = {'pet_skills': sql_rows(text, 'pet_skills', sql_values(text))}
    # Any line of init.txt that isn't for data, Lua or C++ loads SQL. phoenix_ac isn't in the public repository.
    loads = [line for line in map(str.strip, read('modules/init.txt').split('\n')) if line and not line.startswith('#')
             and not re.search(r'(^|/)(data|lua|cpp)(/|$)|\.(cpp|lua)$', line)]
    if loads != SQL_MODULES + ['phoenix_ac/sql']:
        raise RuntimeError('modules/init.txt loads other SQL.')
    module_sql = []
    for folder in SQL_MODULES:
        for file in tree(repo, PHOENIX, 'modules/' + folder):
            if file.endswith('.sql'):
                text = read('modules/' + folder + '/' + file)
                apply_module_sql(text, tables, sql_values(text))
                module_sql.append(text)
    moves = {entry['id']: dict(entry, name=entry.get('name', name)) for name, entry in dataset(read, repo, 'mob_skills').items()}
    mob_skills = {ident: [names[part] for part in entry['skillchain']] for ident, entry in moves.items() if entry.get('skillchain')}
    # Each automaton frame's weapon skills. The automaton is its frame's pet_list row (src/map/utils/petutils.cpp :1767),
    # whose pool names its skill list, and it uses a skill once its own skill reaches the skill's level, its ranged skill
    # on Sharpshot and its melee skill on the others (src/map/ai/controllers/automaton_controller.cpp :1545-1556).
    controller = read('src/map/ai/controllers/automaton_controller.cpp')
    if ('skilltype = xi::SkillType::AutomatonRanged' not in controller
            or 'PAutomaton->GetSkill(skilltype) >= PSkill->getParam()' not in controller):
        raise RuntimeError('Pinned automaton weapon skill rule changed unexpectedly.')
    frames = re.findall(r'^  (\w+):\s*(0x[\da-fA-F]+)', read('data/enums/automaton_frame.yaml'), re.M)
    pet_pools = dict(re.findall(r"^INSERT INTO `pet_list` VALUES \(\d+,'(\w+)',(\d+),", read('sql/pet_list.sql'), re.M))
    pool_text = read('sql/mob_pools.sql')
    columns = re.findall(r'^\s*`(\w+)`', re.search(r'CREATE TABLE `mob_pools` \((.*?)\) ENGINE', pool_text, re.S)[1], re.M)
    pools = {}
    for row in re.findall(r'^INSERT INTO `mob_pools` VALUES \((.*)\);', pool_text, re.M):
        fields = re.findall(r"'[^']*'|[^,]+", row)
        pools[int(fields[0])] = int(fields[columns.index('skill_list_id')])
    skill_lists = {}
    for list_id, skill in re.findall(r"^INSERT INTO `mob_skill_lists` VALUES \('[^']*',(\d+),(\d+)\);",
                                     read('sql/mob_skill_lists.sql'), re.M):
        skill_lists.setdefault(int(list_id), []).append(int(skill))
    automaton = {}
    for name, value in frames:
        list_id = pools[int(pet_pools[name.capitalize() + 'Frame'])]
        if any(re.search(r'mob_skill_lists[^;]*(Automaton|\b' + str(list_id) + r'\b)', text) for text in module_sql):
            raise RuntimeError('Module SQL changes an automaton skill list.')
        # The pick below weighs every move the automaton can use, so each must be listed here.
        if any(skill not in mob_skills for skill in skill_lists[list_id]):
            raise RuntimeError('An automaton move has no skillchain properties.')
        automaton[int(value, 16)] = {'moves': {skill: moves[skill].get('param', 0) for skill in sorted(skill_lists[list_id])},
                                     'ranged': name == 'sharpshot'}
    if len(automaton) != 4:
        raise RuntimeError('Pinned automaton frames changed unexpectedly.')
    # Which move the automaton uses (TryTPMove :1536-1650). With an attachment that sets AUTO_TP_EFFICIENCY it takes the
    # highest level move that continues the chain on its target. Without, it takes the move most of its master's
    # maneuvers match, as each move's onAutomatonAbilityCheck counts one maneuver, then the highest level, then the
    # higher id. The game gives an attachment as its item id less 0x2100 (src/map/utils/puppetutils.cpp setAttachment).
    for rule in ('bool attemptChain = (PAutomaton->getMod(xi::Mod::AUTO_TP_EFFICIENCY) != 0);',
                 'int8 maneuvers = luautils::OnAutomatonAbilityCheck(PTarget, PAutomaton, PSkill);',
                 'return newManeuvers > currentManeuvers;', 'return PNewSkill->getParam() > currentSkill;',
                 'return PWSkill && PNewSkill->getID() > PWSkill->getID();',
                 'if (attemptChain && PSCEffect && PSCEffect->GetStartTime() + 3s >= timer::now())'):
        if rule not in controller:
            raise RuntimeError('Pinned automaton weapon skill pick changed unexpectedly.')
    if 'lookup<CItemPuppet>(0x2100 + attachment)' not in read('src/map/utils/puppetutils.cpp'):
        raise RuntimeError('Pinned automaton attachment ids changed unexpectedly.')
    if grep_paths(repo, PHOENIX, 'AUTO_TP_EFFICIENCY', 'modules'):
        raise RuntimeError('A module changes which attachments make the automaton wait for a chain.')
    maneuver_ids = {name: int(ident) for name, ident in
                    re.findall(r'^  (\w+_maneuver):\n    id: (\d+)$', read('data/status_effects.yaml'), re.M)}
    automaton_maneuvers = {}
    for move in sorted({move for frame in automaton.values() for move in frame['moves']}):
        name = moves[move]['name']
        if grep_paths(repo, PHOENIX, 'automaton\\.' + name + '\\.onAutomatonAbilityCheck', 'modules'):
            raise RuntimeError('A module changes the maneuver an automaton move counts.')
        script = read('scripts/actions/abilities/pets/automaton/' + name + '.lua')
        found = re.findall(r'countEffect\(xi\.effect\.(\w+_MANEUVER)\)', script)
        if len(found) != 1 or found[0].lower() not in maneuver_ids:
            raise RuntimeError('An automaton move counts something other than one maneuver.')
        automaton_maneuvers[move] = maneuver_ids[found[0].lower()]
    puppets = dict(re.findall(r"^INSERT INTO `item_basic` VALUES \((\d+),\d+,'(\w+)',.*@PUPPET_TYPE", read('sql/item_basic.sql'), re.M))
    puppets = {name: int(ident) for ident, name in puppets.items()}
    automaton_holds = {}
    for path in grep_paths(repo, PHOENIX, 'AUTO_TP_EFFICIENCY', 'scripts/actions/abilities/pets/attachments'):
        if 'pet:setMod(xi.mod.AUTO_TP_EFFICIENCY, 900)' not in read(path):
            raise RuntimeError('An attachment sets AUTO_TP_EFFICIENCY another way.')
        automaton_holds[puppets[path.rsplit('/', 1)[1][:-4]] - 0x2100] = True
    if not automaton_holds:
        raise RuntimeError('Pinned automaton attachments changed unexpectedly.')
    blue_text = read('sql/blue_spell_list.sql')
    blue = {}
    for row in re.findall(r'^INSERT INTO `blue_spell_list` VALUES \((.*)\);', blue_text, re.M):
        fields = row.split(',')
        # Blue magic chains on its first two properties only (src/map/entities/char_entity.cpp :1539).
        chain = [int(value) for value in fields[5:7] if int(value)]
        if chain:
            blue[int(fields[0])] = chain
    spells = open_spells(dataset(read, repo, 'spells'))
    bursts = {}
    for folder in SPELL_FOLDERS:
        for file in tree(repo, PHOENIX, 'scripts/actions/spells/' + folder):
            name = file[:-4]
            if not file.endswith('.lua') or name not in spells:
                continue
            entry = spells[name]
            element = element_ids.get(entry.get('element', 'none').upper())
            script = read('scripts/actions/spells/' + folder + '/' + file)
            kind = next((kind for helper, kind in BURST_HELPERS.items() if helper in script), None)
            if kind and element:
                bursts[entry['id']] = {'element': element, 'kind': kind, 'cast': float(entry.get('cast_time', 0))}
    if 'xi.combat.magicBurst.getMagicBurstTier(target, xi.element.DARK)' not in read('scripts/globals/spells/absorb_spell.lua'):
        raise RuntimeError('Drain and Aspir may no longer burst.')
    ability_text = read('sql/abilities.sql')
    abilities = {name: int(ident) for ident, name in re.findall(r"^INSERT INTO `abilities` VALUES \((\d+),'(\w+)'", ability_text, re.M)}
    # Each avatar's blood pacts, by the pact's ability id: Carbuncle's from 512 to 520, sixteen each from Fenrir's at 528
    # to Ramuh's, and Diabolos's from 656 to 667. The game lists one as a pet command once the avatar's level reaches the
    # pact's (src/map/utils/charutils.cpp :3336-3368, src/map/utils/petutils.h :44-52). Only those are kept. A jug pet's
    # Ready move is listed only for a BST without Sic (:3388-3395), and Ready isn't loaded in era (sql/abilities.sql :269),
    # so Sic picks its move from the era jug skill lists (modules/era/sql/wotg/job_adjustments.sql), whose monster moves
    # have no properties.
    avatars = [('Carbuncle', 512, 520), ('Diabolos', 656, 667)]
    for offset, name in enumerate(['Fenrir', 'Ifrit', 'Titan', 'Leviathan', 'Garuda', 'Shiva', 'Ramuh']):
        avatars.append((name, 528 + offset * 16, 543 + offset * 16))
    pet_skills = {}
    for row in re.findall(r'^INSERT INTO `abilities` VALUES \((.*)\);', ability_text, re.M):
        fields = row.split(',')
        ident = int(fields[0])
        avatar = next((name for name, low, high in avatars if low <= ident <= high), None)
        pact = tables['pet_skills'].get(ident)
        if (avatar and pact and properties(pact) and pact['pet_skill_finish_category'] == 13
                and fields[20].strip("'") in OPEN_CONTENT):
            # A packet carries a pact by its own id while it has no monster skill (src/map/entities/pet_entity.cpp
            # :422-432), and core/chain_reader.lua looks it up by that id.
            if pact['mob_skill_id'] != 0:
                raise RuntimeError('A blood pact has a monster skill id.')
            pet_skills[ident] = {'name': title(pact['pet_skill_name']), 'properties': properties(pact), 'avatar': avatar,
                                 'level': int(fields[3]), 'timer': int(fields[6])}
    blue_mage = read('scripts/globals/job_utils/blue_mage.lua')
    seconds = {effect: int(value) for effect, value in re.findall(r'xi.effect.(\w+), \{ duration = (\d+)', blue_mage)}
    if not (seconds.get('CHAIN_AFFINITY') == seconds.get('BURST_AFFINITY') == 30):
        raise RuntimeError('Pinned blue mage durations changed unexpectedly.')
    # Blue magic chains and bursts under Azure Lore only by a mod its effect adds, and the era module empties that.
    if "m:addOverride('xi.effects.azure_lore.onEffectGain', function(target, effect)\nend)" not in \
            read('modules/era/lua/globals/job_utils/blue_mage.lua'):
        raise RuntimeError('Azure Lore may let blue magic skillchain and burst again.')
    return {
        'types': types, 'combos': combos, 'weaponskills': weaponskills, 'mob_skills': mob_skills, 'pet_skills': pet_skills,
        'automaton': automaton, 'automaton_maneuvers': automaton_maneuvers, 'automaton_holds': automaton_holds,
        'blue': blue, 'bursts': bursts,
        'abilities': {'chain_affinity': abilities['chain_affinity'], 'burst_affinity': abilities['burst_affinity'],
                      'meikyo_shisui': abilities['meikyo_shisui'], 'seconds': 30},
    }


def skillchain_lua(data):
    def rows(table):
        return ''.join(f'        [{key}] = {lua(value)},\n' for key, value in sorted(table.items()))
    out = ['-- Generated by tools/export_catalog.py. Skillchain properties and rules from phoenix/live ' + PHOENIX[:10] + '.',
           '-- types: each chain by its id, with its level and the elements that burst on it. combos: resonance, then closer,',
           '-- then the chain they make. A skill lists its properties highest priority first. pet_skills: the avatars\' blood',
           '-- pacts the game lists. automaton: each frame\'s weapon skills by the byte the game gives for the frame, with the',
           '-- skill level each needs, and whether the automaton\'s ranged skill is the one that counts. automaton_maneuvers: the',
           '-- maneuver each move counts. automaton_holds: the attachments, by the byte the game gives, that make the automaton',
           '-- wait to continue a chain.', 'return {']
    for key in ('types', 'combos', 'weaponskills', 'mob_skills', 'pet_skills', 'automaton', 'automaton_maneuvers',
                'automaton_holds', 'blue', 'bursts'):
        out.append(f'    {key} = {{\n{rows(data[key])}    }},')
    out.append(f"    abilities = {lua(data['abilities'])},")
    return '\n'.join(out) + '\n}\n'


def ranged_data(read):
    """Everything data/ranged.lua holds: each ranged weapon's and ammo's skill, sub skill and delay, the sweet spots, the
    distance penalty rule's numbers and the rank C skill caps it scales by, from the pinned Phoenix tree."""
    weapons = {}
    for row in re.findall(r"^INSERT INTO `item_weapon` VALUES \((\d+),'[^']*',(\d+),(-?\d+),(?:-?\d+,){5}(-?\d+),(\d+),",
                          read('sql/item_weapon.sql'), re.M):
        item, skill, subskill, delay, damage = (int(value) for value in row)
        if skill in (25, 26, 27):
            weapons[item] = [skill, subskill, delay, damage]
    if len(weapons) < 600:
        raise RuntimeError('Ranged weapon rows changed unexpectedly.')
    script = read('scripts/combat/ranged_utilities.lua')
    numbers = {name: int(value) for name, value in re.findall(r'^xi\.combat\.ranged\.(max\w+Penalty) = (\d+)$', script, re.M)}
    defaults = re.search(r'sweetSpotDefaults = \{(.*?)\n\}', script, re.S)[1]
    windows = {name: [float(a), float(b)] for name, a, b in re.findall(r"\['(\w+)'\s*\] = \{ ([\d.]+), ([\d.]+) \}", defaults)}
    if sorted(windows) != ['cannon', 'crossbow', 'gun', 'longbow', 'shortbow', 'throwing'] \
            or sorted(numbers) != ['maxInnerPenalty', 'maxOuterPenalty']:
        raise RuntimeError('Sweet spot rules changed unexpectedly.')
    item_ids = {name: int(value) for name, value in re.findall(r'^\s*(\w+)\s*=\s*(\d+),', read('scripts/enum/item.lua'), re.M)}
    special = re.search(r'sweetSpots = \{(.*?)\n\}', script, re.S)[1]
    by_item = {item_ids[name]: [float(a), float(b)]
               for name, a, b in re.findall(r'\[xi\.item\.(\w+)\s*\] = \{ ([\d.]+), ([\d.]+) \}', special)}
    if not by_item:
        raise RuntimeError('Weapon sweet spots changed unexpectedly.')
    if 'return 25.0f;' not in read('src/map/entities/battle_entity.cpp'):
        raise RuntimeError('Ranged attack range changed unexpectedly.')
    # The penalty scales by the cap of Warrior's evasion rank (ranged_utilities.lua), so the rank is read, not assumed.
    skills = read('data/skills.yaml')
    if 'getMaxSkillLevel(attacker:getMainLvl(), xi.job.WAR, xi.skill.EVASION)' not in script:
        raise RuntimeError('The distance penalty no longer scales by Warrior evasion.')
    rank = re.search(r'^    evasion:\s+\{war: (\w+),', skills, re.M)[1]
    caps = {int(level): int(cap) for level, cap in
            re.findall(r'^    (\d+):\s+\{.*?\b' + re.escape(rank) + r':\s+(\d+)[,}]', skills, re.M)}
    if caps.get(75) != 225 or len(caps) < 99:
        raise RuntimeError('Warrior evasion skill caps changed unexpectedly.')
    return {'weapons': weapons, 'windows': windows, 'items': by_item, 'range': 25, 'inner': numbers['maxInnerPenalty'],
            'outer': numbers['maxOuterPenalty'], 'caps': caps, 'scavenge': scavenge_data(read, item_ids)}


def scavenge_data(read, item_ids):
    """Scavenge as Phoenix's era module runs it: each zone's four items and the supplies one more pick comes from, and
    the gear that adds to the chance (mod scavenge_effect)."""
    rule = read('modules/era/lua/globals/job_utils/ranger.lua')
    for needed in ("m:addOverrideByEra('xi.job_utils.ranger.useScavenge'", 'if not zoneData then',
                   "player:setLocalVar('[Scavenge]LastX', curX)", 'if lastX > 0 then',
                   'utils.distanceWithin(lastPos, curPos, 2, true)',
                   'math.randomInt(1, 100) > 25 + player:getMod(xi.mod.SCAVENGE_EFFECT)',
                   'itemPool[#itemPool + 1] = supplies[math.randomInt(1, #supplies)]',
                   'local selectedItem = itemPool[math.randomInt(1, #itemPool)]'):
        if needed not in rule:
            raise RuntimeError('Scavenge rules changed unexpectedly.')
    if 'getFreeSlotsCount() == 0' not in read('scripts/globals/job_utils/ranger.lua'):
        raise RuntimeError('Scavenge inventory check changed unexpectedly.')
    data = read('modules/era/lua/data/scavenge_data.lua')
    common = [item_ids[name] for name in re.findall(r'xi\.item\.(\w+)', re.search(r'commonItems =\s*\{(.*?)\}', data, re.S)[1])]
    ammo = {name: [item_ids[i] for i in re.findall(r'xi\.item\.(\w+)', body)]
            for name, body in re.findall(r'^\s*(TIER_\d+)\s*=\s*\{(.*?)\}', data, re.M)}
    pools = {name: [item_ids[i] for i in re.findall(r'xi\.item\.(\w+)', body)]
             for name, body in re.findall(r'^\s*([A-Z0-9_]+)\s*=\s*\{(\s*xi\.item\.HANDFUL.*?)\}', data, re.M)}
    zones_text = read('data/enums/zone.yaml')
    zone_ids = {name.upper(): int(value) for name, value in re.findall(r'^  (\w+):\s+(\d+)', zones_text, re.M)}
    zones = {}
    for zone, pool, tier in re.findall(r'\[xi\.zone\.(\w+)\s*\] = zonePool\(scavengePools\.(\w+),\s*ammoPools\.(\w+)\)', data):
        zones[zone_ids[zone]] = [pools[pool], common + ammo[tier]]
    if len(zones) < 100 or any(len(items) != 4 for items, _ in zones.values()) or not common:
        raise RuntimeError('Scavenge zone pools changed unexpectedly.')
    mods = {int(value) for value in re.findall(r'^  scavenge_effect:\s+(\d+)', read('data/enums/mod.yaml'), re.M)}
    if mods != {312}:
        raise RuntimeError('The Scavenge mod changed unexpectedly.')
    gear = {int(item): int(value) for item, value in
            re.findall(r'INSERT INTO `item_mods` VALUES \((\d+),312,(-?\d+)\)', read('sql/item_mods.sql'))}
    return {'zones': zones, 'gear': gear, 'chance': 25, 'move': 2}


def ranged_lua(data):
    out = ['-- Generated by tools/export_catalog.py from phoenix/live ' + PHOENIX[:10] + '. weapons: each ranged weapon and ammo',
           '-- by item id, as its skill, sub skill, delay and damage (sql/item_weapon.sql). windows: the sweet spot of each',
           '-- weapon kind, and items: the weapons with their own (scripts/combat/ranged_utilities.lua). caps: the rank C skill',
           '-- cap by level (data/skills.yaml), which the distance penalty scales by. scavenge: each zone\'s four Scavenge',
           '-- items and the supplies one more pick comes from, and the gear that adds to its chance, by item id',
           '-- (modules/era/lua/data/scavenge_data.lua, sql/item_mods.sql mod 312).', 'return {']
    out.append('    weapons = {\n' + ''.join(f'        [{key}] = {lua(value)},\n' for key, value in sorted(data['weapons'].items())) + '    },')
    for key in ('windows', 'items', 'caps'):
        out.append(f'    {key} = {lua(dict(sorted(data[key].items())))},')
    out.append(f"    range = {data['range']}, inner = {data['inner']}, outer = {data['outer']},")
    scavenge = data['scavenge']
    out.append('    scavenge = {\n        zones = {\n' + ''.join(
        f'            [{zone}] = {{ items = {lua(items)}, supplies = {lua(supplies)} }},\n'
        for zone, (items, supplies) in sorted(scavenge['zones'].items())) + '        },')
    out.append(f"        gear = {lua(dict(sorted(scavenge['gear'].items())))},")
    out.append(f"        chance = {scavenge['chance']}, move = {scavenge['move']},\n    }},")
    return '\n'.join(out) + '\n}\n'


def lua(value):
    if isinstance(value, bool):
        return 'true' if value else 'false'
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, str):
        return "'" + value.replace('\\', '\\\\').replace("'", "\\'") + "'"
    if isinstance(value, list):
        return '{ ' + ', '.join(lua(v) for v in value) + ' }'
    return '{ ' + ', '.join(f'[{lua(k)}] = {lua(v)}' for k, v in value.items()) + ' }'


def id_list(text):
    ids = set()
    for part in text.split(', '):
        first, _, last = part.partition('-')
        ids.update(range(int(first), int(last or first) + 1))
    return ids


def phoenix_statuses(rows):
    out = set().union(*(id_list(text) for text in AUDITED_OUT.values()))
    result = {ident: row for ident, row in rows.items() if ident not in out}
    if len(result) != 273:
        raise RuntimeError('Audited status catalog changed unexpectedly.')
    return result


def item_art(rows, item_text):
    # Each of the two takes its item's id, which must be the one Phoenix has under that name.
    for ident, (name, item) in ITEM_ART.items():
        if not re.search(r'^\s*%s\s*=\s*%d,' % (name, item), item_text, re.M):
            raise RuntimeError('Item %s is no longer %d.' % (name, item))
        rows[ident]['item'] = item


def open_spells(rows):
    """The spells of content Phoenix has open, by name, less the ones no job has and the Trust spells, which nobody can
    cast there."""
    return {name: entry for name, entry in rows.items()
            if entry.get('jobs') and entry['group'] != 'trust' and name not in NO_SOURCE
            and entry.get('content', 'null').upper() in OPEN_CONTENT}


def player_actions(spell_rows, ability_text):
    abilities = []
    spells = [entry['id'] for entry in open_spells(spell_rows).values()
              if any(level <= 75 for job, level in entry.get('jobs', {}).items() if job not in LATER_JOBS)]
    for row in re.findall(r'^INSERT INTO `abilities` VALUES \((.*)\);', ability_text, re.M):
        fields = row.split(',')
        if fields[20].strip("'") in OPEN_CONTENT and 1 <= int(fields[2]) <= 18 and int(fields[3]) <= 75:
            abilities.append(int(fields[0]))
    if (len(spells), len(abilities)) != (436, 355):
        raise RuntimeError('Pinned spell and ability lists changed unexpectedly.')
    return sorted(spells), sorted(abilities)


def statuses(text):
    result = {}
    for match in re.finditer(r'^  ([a-z][a-z0-9_]*):\n(.*?)(?=^  [a-z][a-z0-9_]*:|\Z)', text, re.M | re.S):
        key, body = match.groups()
        ident = re.search(r'^    id:\s*(\d+)', body, re.M)
        if not ident:
            continue
        ident = int(ident[1])
        flags = re.findall(r'^      - (\w+)', body, re.M)
        harmful = (1 <= ident <= 31 or 128 <= ident <= 135 or 146 <= ident <= 149 or 155 <= ident <= 156
                   or ident in {143, 157, 159, 167, 168, 174, 175, 186, 192, 193, 194, 217, 223, 264, 299, 309, 404, 463, 464, 465, 466, 473, 540, 565, 566, 567, 597, 630, 631, 793})
        harmful = harmful or 'erasable' in flags or 'waltzable' in flags or ident in ITEM_ART
        harmful = harmful or any(s in key for s in ('_down', '_daze', 'encumbrance', 'obliviscence', 'impairment', 'omerta', 'debilitation'))
        helpful = ('dispelable' in flags or 'song' in flags or 'roll' in flags
                   or 32 <= ident <= 126 or 161 <= ident <= 166 or 169 <= ident <= 172
                   or 178 <= ident <= 185 or 227 <= ident <= 243 or 300 <= ident <= 308
                   or 340 <= ident <= 377 or 379 <= ident <= 385 or 401 <= ident <= 403
                   or 405 <= ident <= 417 or 419 <= ident <= 423 or 461 <= ident <= 473
                   or 424 <= ident <= 447 or 453 <= ident <= 460
                   or ident in {176, 187, 188, 249, 251, 253, 254, 256, 268, 270, 271, 272, 273, 275, 283, 287, 289, 290, 469, 623})
        kind = 'debuff' if harmful else 'buff' if helpful else 'other'
        group = ('Songs' if 'song' in flags or 192 <= ident <= 222 else
                 'Rolls' if 'roll' in flags or ident in {308, 309} else
                 'Food' if ident == 251 else 'Travel' if ident in {69, 70, 71, 253, 254, 256} else
                 'Protection' if ident in {36, 37, 39, 40, 41, 66, 116} else
                 'Recovery' if ident in {42, 43, 249} else 'Debuffs' if harmful else
                 'Buffs' if helpful else 'Other')
        result[ident] = dict(id=ident, name=key.replace('_', ' ').title(), kind=kind, group=group,
                             priority=100 if ident == 15 else 80 if ident in {2, 6, 7, 10, 14, 16, 19, 28, 193} else 0)
    if len(result) != 668:
        raise RuntimeError('Pinned status catalog changed unexpectedly.')
    return result


def changed(what):
    raise RuntimeError('Duration artifact changed: ' + what)


STRING = r"'(?:[^'\\]|\\.)*'"


def code(line):
    # A line without its strings and the comment that ends it.
    return re.sub(STRING, "''", line).split('--', 1)[0]


def entries(lines, indent):
    # The entries at this indent by key, each with the comment lines above it, in the source's order.
    found, comments, depth, key = {}, [], 0, None
    for line in lines:
        if depth == 0 and line.startswith(indent + '--'):
            comments.append(line)
            continue
        if depth == 0:
            match = re.match(re.escape(indent) + r'(?:\[(\d+)\]|(\w+))\s*=', line)
            if not match:
                changed(line)
            key = int(match[1]) if match[1] else match[2]
            found[key], comments = comments + [line], []
        else:
            found[key].append(line)
        depth += code(line).count('{') - code(line).count('}')
    if comments or depth:
        changed('unbalanced entries')
    return found


def keys(lines):
    # The named keys in an entry's value, without its own name.
    text = ' '.join(code(line) for line in lines if not line.lstrip().startswith('--'))
    return set(re.findall(r'\b([a-z_]+) =', text.split('=', 1)[1]))


VALUE = r"(?:%s|\{[^{}]*\}|[\w.-]+)" % STRING


def strip(lines, unread):
    names = '|'.join(unread)
    out = []
    for line in lines:
        if not re.fullmatch(r' +(?:%s) = %s,' % (names, VALUE), line):
            line = re.sub(r', (?:%s) = %s(?= \}|,)' % (names, VALUE), '', line)
            out.append(re.sub(r'\{ (?:%s) = %s, ' % (names, VALUE), '{ ', line))
    return out


def body(lines):
    # An entry's value alone, to compare two rows whatever their layout.
    text = ' '.join(code(line) for line in lines).split('=', 1)[1]
    return ' '.join(re.sub(r',\s*\}', ' }', text).split())


def section(lines):
    # A section's rows, between its opening and closing lines.
    if not lines[-1] == '    },':
        changed(lines[-1])
    return entries(lines[lines.index(next(line for line in lines if not line.startswith('    --'))) + 1:-1], ' ' * 8)


# The source's sections in order, and the ones the addon reads (core/catalog.lua).
SOURCE = ['built', 'content', 'effects', 'spells', 'abilities', 'weaponskills', 'skills', 'automatons', 'pacts', 'pet_moves',
          'charmed_skills', 'items', 'reactive', 'spikes', 'procs', 'proc_effects', 'proc_usual', 'gear', 'merits',
          'pictured', 'troubadour']
ACTIONS = ('spells', 'abilities', 'skills', 'pacts')
# The tables that hold only possible effects: what a player's weapon skill, an automaton's, a jug pet's or a charmed
# monster's move and a used item may put on a monster, by what the action's result says (infer).
GUESSED = ('weaponskills', 'automatons', 'pet_moves', 'charmed_skills', 'items')
KEPT = ('effects', 'spells', 'abilities', 'weaponskills', 'skills', 'automatons', 'pacts', 'pet_moves', 'charmed_skills', 'items',
        'reactive', 'spikes', 'procs', 'proc_effects', 'gear', 'merits', 'troubadour')
# What marks a row as a possible effect, and what it needs before it counts.
GUESS = ('infer', 'success_messages', 'requires_effect', 'requires_merit', 'requires_owner_effect')
# What each kept section's rows may have that the addon reads, and what it never reads.
READ = {'effects': {'drops'},
        'actions': {'effect', 'seconds', 'top', 'tier', 'merit', 'song', 'gear', 'deep', 'by_effect'} | set(GUESS),
        'reactive': {'effect', 'seconds', 'arm_seconds', 'arm_ability', 'arm_messages', 'infer', 'consume'},
        'spikes': {'effect', 'seconds', 'infer'},
        'procs': set(), 'proc_effects': set(), 'gear': set(), 'merits': {'id', 'base', 'per_rank', 'most'}}
UNREAD = {'effects': ('debuff', 'usual', 'name', 'description', 'icon'),
          'actions': ('condition', 'default_tp'), 'reactive': ('condition',), 'spikes': ('condition',),
          'procs': (), 'proc_effects': (), 'gear': (), 'merits': ('job', 'level')}


def what_is_read(effects):
    head, _, rest = effects.partition('return {\n')
    if not rest.endswith('\n}\n'):
        changed('the end')
    infer = '-- infer marks a possible effect, not a confirmed application. default_tp is an assumed TP value.\n'
    if head.count(infer) != 1:
        changed('the header')
    # default_tp isn't kept: the packet carries no TP, so a weapon skill's time is its row's seconds.
    head = head.replace(infer, '-- infer marks a possible effect, not a confirmed application.\n')
    top = entries(rest[:-3].split('\n'), ' ' * 4)
    if list(top) != SOURCE:
        changed('sections ' + ', '.join(top))
    rows = {name: section(top[name]) for name in KEPT[:-1]}
    for name, table in rows.items():
        kind = 'actions' if name in ACTIONS + GUESSED else name
        for key, lines in table.items():
            table[key] = strip(lines, UNREAD[kind])
            if not keys(table[key]) <= READ[kind]:
                changed('%s %s has %s' % (name, key, ', '.join(sorted(keys(table[key]) - READ[kind]))))
    # The addon reads an effect's row only for what it drops, so a row with nothing to drop is the same as no row.
    rows['effects'] = {key: lines for key, lines in rows['effects'].items()
                       if not re.search(r'drops = \{\s*\}', ' '.join(lines))}
    if len(rows['effects']) != 126:
        changed('effects that drop others')
    # A jug pet's move comes with its monster skill's id, which the source keeps apart from the monsters' own. Each one
    # with an effect is the same as the monsters', but Frenzied Rage, which no monster uses as a jug pet does.
    added = 0
    for key, lines in section(top['pet_moves']).items():
        # Among the monsters' own, a pet's move is a row like theirs, with nothing that marks it as possible.
        lines = strip(lines, UNREAD['actions'] + GUESS)
        if 'effect' not in keys(lines):
            continue
        if key not in rows['skills']:
            rows['skills'][key], added = lines, added + 1
        elif body(rows['skills'][key]) != body(lines):
            changed('pet move %d' % key)
    if added != 1:
        changed('pet moves')
    # The client names no effect at 640 or over and core/tracker.lua gives one no row, so a move that gives one shows
    # nothing. The two the catalog names itself (ITEM_ART) stay.
    dropped = 0
    for name in ACTIONS + GUESSED:
        table = rows[name]
        if name in GUESSED:
            # A row that names no effect has nothing to show.
            for key in [key for key, lines in table.items() if 'effect' not in keys(lines)]:
                del table[key]
        for key in [key for key, lines in table.items() if int(re.search(r'\beffect = (\d+)', ' '.join(lines))[1]) >= 640]:
            if int(re.search(r'\beffect = (\d+)', ' '.join(table[key]))[1]) in ITEM_ART:
                continue
            del table[key]
            dropped += 1
        rows[name] = dict(sorted(table.items()))
    if dropped != 36:
        changed('effects with no name: %d' % dropped)
    out = [head + 'return {']
    for name in KEPT:
        lines = top[name]
        if name == 'effects':
            if lines[0] != '    -- What an effect removes, and its usual duration.':
                changed(lines[0])
            lines = ['    -- What an effect removes.'] + lines[1:]
        if name in rows:
            opening = lines.index(next(line for line in lines if not line.startswith('    --'))) + 1
            lines = lines[:opening] + [line for row in rows[name].values() for line in row] + lines[-1:]
        out += lines
    return '\n'.join(out) + '\n}\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--phoenix', type=Path, default=ROOT.parent / 'Phoenix')
    parser.add_argument('--duration-source', type=Path, required=True)
    parser.add_argument('--duration-path', required=True)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    manifest = {'phoenix_revision': PHOENIX, 'duration_revision': DURATION_REV,
                'assumptions': 'RESTRICT_CONTENT enabled; ROTZ/COP/TOAU enabled; later expansions disabled', 'sources': {}}

    def read(repo, revision, path, listed=None):
        raw = blob(repo, revision, path)
        manifest['sources'][listed or path] = {'revision': revision, 'sha256': hashlib.sha256(raw).hexdigest()}
        return raw.decode('utf-8-sig').replace('\r\n', '\n')

    status_text = read(args.phoenix, PHOENIX, 'data/status_effects.yaml')
    duration = read(args.duration_source, DURATION_REV, args.duration_path, 'duration tables')
    if 'phoenix/live ' + DURATION_PHOENIX not in duration:
        raise RuntimeError('Duration artifact does not match the reviewed Phoenix revision.')
    # The source's header names the tool that built it; here it names this one.
    header = '-- Built by tools\\export_data.py from phoenix/live ' + DURATION_PHOENIX + '.\n'
    if duration.count(header) != 1:
        raise RuntimeError('Duration artifact header changed.')
    effects = what_is_read(duration.replace(header, '-- Built from phoenix/live ' + DURATION_PHOENIX + ' by tools/export_catalog.py.\n'))
    for path in ['modules/init.txt', 'src/map/packets/s2c/0x063_miscdata_status_icons.cpp',
                 'src/map/packets/s2c/0x076_group_effects.cpp', 'src/map/status_effect_container.cpp',
                 'src/map/packets/s2c/0x028_battle2.cpp', 'src/map/packets/s2c/0x029_battle_message.cpp',
                 'src/map/packets/s2c/0x08c_merit.h', 'data/enums/msg_basic.yaml', 'src/map/enums/msg_std.h',
                 'scripts/globals/spells/enhancing_spell.lua', 'scripts/globals/spells/enhancing_song.lua',
                 'scripts/globals/spells/enfeebling_spell.lua', 'scripts/globals/spells/enfeebling_song.lua',
                 'scripts/globals/job_utils/corsair.lua', 'modules/era/lua/globals/job_utils/corsair.lua',
                 'modules/phoenix/lua/globals/spells/enhancing_spell.lua',
                 'modules/phoenix/lua/globals/spells/enfeebling_spell.lua',
                 'modules/phoenix/lua/globals/spells/enhancing_ninjutsu.lua']:
        read(args.phoenix, PHOENIX, path)
    ability_text = read(args.phoenix, PHOENIX, 'scripts/enum/job_ability.lua')
    abilities = {k: int(v) for k, v in re.findall(r'^\s*(\w+)\s*=\s*(\d+)', ability_text, re.M)}
    effect_ids = {m[1]: int(re.search(r'^    id:\s*(\d+)', m[2], re.M)[1])
                  for m in re.finditer(r'^  (\w+):\n(.*?)(?=^  \w+:|\Z)', status_text, re.M | re.S)
                  if re.search(r'^    id:\s*(\d+)', m[2], re.M)}
    corsair = blob(args.phoenix, PHOENIX, 'scripts/globals/job_utils/corsair.lua').decode()
    result = phoenix_statuses(statuses(status_text))
    item_art(result, read(args.phoenix, PHOENIX, 'scripts/enum/item.lua'))
    for ident, text in DESCRIPTIONS.items():
        result[ident]['description'] = text
    rolls = {abilities[name]: effect_ids[effect.lower()]
             for name, effect in re.findall(r'\[xi.jobAbility.(\w+_ROLL)\]\s*=\s*\{\s*effect\s*=\s*xi.effect.(\w+)', corsair)
             if name in abilities and effect.lower() in effect_ids and effect_ids[effect.lower()] in result}
    # Only the era rolls exist on Phoenix.
    if len(rolls) != 18:
        raise RuntimeError('Pinned roll list changed unexpectedly.')
    supplemental = {'rolls': rolls}
    spell_rows = dataset(lambda path: read(args.phoenix, PHOENIX, path), args.phoenix, 'spells')
    supplemental['spells'], supplemental['abilities'] = player_actions(spell_rows, read(args.phoenix, PHOENIX, 'sql/abilities.sql'))
    spell_ids = {name.upper(): entry['id'] for name, entry in spell_rows.items()}
    enhancing = blob(args.phoenix, PHOENIX, 'scripts/globals/spells/enhancing_spell.lua').decode()
    supplemental['enhancing'] = {}
    for name, level, composure in re.findall(r'^\s*\[xi.magic.spell.(\w+)\s*\]\s*=\s*\{\s*\d+,\s*xi.effect.\w+,\s*(\d+),\s*\d+,\s*\d+,\s*(true|false)', enhancing, re.M):
        supplemental['enhancing'][spell_ids[name]] = {'level': int(level), 'composure': composure == 'true'}
    songs = blob(args.phoenix, PHOENIX, 'scripts/globals/spells/enhancing_song.lua').decode()
    supplemental['songs'] = {}
    for name, body in re.findall(r'^\s*\[xi.magic.spell.(\w+)\s*\]\s*=\s*\{(.*?)\}', songs, re.M):
        values = [v.strip() for v in body.split(',')]
        supplemental['songs'][spell_ids[name]] = {'modifier': values[3].removeprefix('xi.mod.').lower(), 'soul_voice_duration': values[11] == 'false'}
    merits = read(args.phoenix, PHOENIX, 'data/merits.yaml')
    era_merits = read(args.phoenix, PHOENIX, 'modules/era/data/merits.yaml')
    group2_cap = len(re.search(r'job_group_2:\s*\[([^\]]+)\]', era_merits)[1].split(','))
    supplemental['merits'] = {}
    for name in ('winning_streak', 'bust_duration'):
        match = re.search(r'\b' + name + r':\s*\n\s*id:\s*(0x[\da-fA-F]+)\s*\n\s*value:\s*(\d+)', merits)
        if not match:
            raise RuntimeError('Missing merit rule: ' + name)
        supplemental['merits'][name] = {'id': int(match[1], 16), 'value': int(match[2]), 'most': group2_cap if name == 'winning_streak' else 5}
    mod_text = read(args.phoenix, PHOENIX, 'data/enums/mod.yaml')
    mod_ids = {name: int(value) for name, value in re.findall(r'^  (\w+):\s*(\d+)', mod_text, re.M)}
    wanted = {name for name in mod_ids if name in {'enh_magic_duration', 'enf_mag_duration', 'song_duration_bonus',
              'phantom_duration', 'regen_duration', 'invisible_duration', 'sneak_duration', 'all_songs_effect'}
              or name in {s + '_effect' for s in ('ballad', 'carol', 'etude', 'madrigal', 'mambo', 'march', 'minne', 'minuet', 'paeon', 'prelude')}}
    wanted.update(row['modifier'] for row in supplemental['songs'].values() if row['modifier'] in mod_ids)
    names = {mod_ids[name]: name for name in wanted}
    item_mods = read(args.phoenix, PHOENIX, 'sql/item_mods.sql')
    gear = {}
    for item, mod, value in re.findall(r'INSERT INTO `item_mods` VALUES \((\d+),(\d+),(-?\d+)\)', item_mods):
        if int(mod) in names:
            gear.setdefault(int(item), {})[names[int(mod)]] = int(value)
    chains = skillchain_data(lambda path: read(args.phoenix, PHOENIX, path), args.phoenix)
    outputs = {
        ROOT / 'vantage/data/skillchains.lua': skillchain_lua(chains),
        ROOT / 'vantage/data/ranged.lua': ranged_lua(ranged_data(lambda path: read(args.phoenix, PHOENIX, path))),
        ROOT / 'vantage/data/catalog.lua': '-- Generated by tools/export_catalog.py.\nreturn {\n' +
            ''.join(f'    [{k}] = {lua(v)},\n' for k, v in sorted(result.items())) + '}\n',
        ROOT / 'vantage/data/effects.lua': effects,
        ROOT / 'vantage/data/actions.lua': '-- Generated by tools/export_catalog.py.\nreturn ' + lua(supplemental) + '\n',
        ROOT / 'vantage/data/gear.lua': '-- Base item duration modifiers. Augments and script-only bonuses remain unknown.\nreturn ' + lua(gear) + '\n',
        ROOT / 'docs/SOURCE_MANIFEST.json': json.dumps(manifest, indent=2, sort_keys=True) + '\n',
    }
    for path, text in outputs.items():
        if args.check:
            if not path.exists() or path.read_text(encoding='utf-8') != text:
                raise RuntimeError('Generated file differs: ' + str(path))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding='utf-8', newline='\n')
    print(f'{len(result)} status definitions; {len(rolls)} roll mappings; pinned source manifest verified.')


if __name__ == '__main__':
    main()
