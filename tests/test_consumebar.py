"""ConsumeBar tests: Lua 5.1 via lupa with a fake WoW API.  python3 tests/test_consumebar.py"""
import os
import unittest
try:
    from lupa.lua51 import LuaRuntime   # WoW runs Lua 5.1
except ImportError:
    from lupa import LuaRuntime

HERE = os.path.dirname(os.path.abspath(__file__))
FILES = ['Data.lua', 'ConsumeBar.lua']

FAKE = r"""
now, combat, class = 1000.0, false, CLASS
bags, auras, weapon, ohItem, cursor = {}, {}, {false, 0, 0, nil, false, 0, 0}, nil, nil
secretAuras, ctrl = false, false
printed = {}
function GetTime() return now end
function InCombatLockdown() return combat end
function UnitClass() return "X", class end
function IsControlKeyDown() return ctrl end
function IsInGroup() return false end
function IsInRaid() return false end
function IsInInstance() return false, "none" end
function print(s) printed[#printed + 1] = tostring(s) end
function issecretvalue(v) return v == "SECRET" end
unpack = table.unpack or unpackOld
C_Item = {
  GetItemCount = function(id) return bags[id] or 0 end,
  GetItemIconByID = function(id) return 100000 + id end,
  GetItemNameByID = function(id) return nil end,
  GetItemSpell = function(id) return nil end,
  GetItemInfoInstant = function(id) if id == 999 then return id, nil, nil, nil, nil, 4, 0 end
                                    if id == 777 then return id, nil, nil, nil, nil, 0, 5 end
                                    if id == 1007 then return id, nil, nil, nil, nil, 2, 7 end   -- sword
                                    if id == 1013 then return id, nil, nil, nil, nil, 2, 13 end  -- fist weapon
                                    if id == 1004 then return id, nil, nil, nil, nil, 2, 4 end   -- mace
                                    return id, nil, nil, nil, nil, 2, 0 end,
}
C_UnitAuras = { GetAuraDataByIndex = function(unit, i)
  local a = auras[i]
  if not a then return nil end
  if secretAuras then return { spellId = "SECRET", name = "SECRET", expirationTime = "SECRET" } end
  return { spellId = a[1], name = a[2], expirationTime = a[3], auraInstanceID = a[4] or i }
end }
function GetWeaponEnchantInfo() return unpack(weapon) end
mhItem = nil
function GetInventoryItemID(unit, slot) if slot == 17 then return ohItem end if slot == 16 then return mhItem end end
known = {}
C_Spell = { GetSpellInfo = function(id)
  if id == 6673 or id == 25289 or id == 11551 then return { name = "Battle Shout", iconID = 132333 } end
end }
function IsPlayerSpell(id) return known[id] or false end
function GetCursorInfo() if cursor then return "item", cursor end end
function ClearCursor() cursor = nil end
SlashCmdList = {}
local function obj(kind)
  local o = { shown = true, attrs = {}, scripts = {}, events = {}, kind = kind }
  local mt = { __index = function(t, k) if type(k) == "string" and k:match("^%u") then return function() end end end }
  o.Show = function(self) self.shown = true end
  o.Hide = function(self) self.shown = false end
  o.SetShown = function(self, v) self.shown = v and true or false end
  o.IsShown = function(self) return self.shown end
  o.SetAttribute = function(self, k, v) self.attrs[k] = v end
  o.GetAttribute = function(self, k) return self.attrs[k] end
  o.SetScript = function(self, k, f) self.scripts[k] = f end
  o.RegisterEvent = function(self, e) self.events[e] = true end
  o.RegisterUnitEvent = function(self, e) self.events[e] = true end
  o.SetText = function(self, t) self.text = t end
  o.SetTexture = function(self, t) self.texture = t end
  o.SetAlpha = function(self, a) self.alpha = a end
  o.SetPoint = function(self, ...) self.point = { ... } end
  o.GetPoint = function() return "TOP", nil, "TOP", 5, -20 end
  o.CreateTexture = function() return obj("tex") end
  o.CreateFontString = function() return obj("font") end
  return setmetatable(o, mt)
end
frames = {}
function CreateFrame(kind, name, parent, template)
  local f = obj(kind); f.name = name; f.template = template
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
UIParent = obj("UIParent")
GameTooltip = obj("tooltip")
"""


def to_py(t):
    if hasattr(t, 'items'):
        return {k: to_py(v) for k, v in t.items()}
    return t


def to_lua(lua, d):
    if isinstance(d, dict):
        t = lua.table()
        for k, v in d.items():
            t[k] = to_lua(lua, v)
        return t
    return d


class Sim:
    def __init__(self, cls='WARRIOR', bags=None, char_db=None, acct_db=None):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        lua = self.lua
        lua.execute('unpackOld = unpack')
        lua.execute(f'CLASS = "{cls}"')
        lua.execute(FAKE)
        g = lua.globals()
        self.g = g
        for k, v in (bags or {}).items():
            g.bags[k] = v
        if char_db is not None:
            g.ConsumeBarCharDB = to_lua(lua, char_db)
        if acct_db is not None:
            g.ConsumeBarDB = acct_db
        lua.execute('ns = {}')
        for f in FILES:
            with open(os.path.join(HERE, '..', f), encoding='utf-8') as fh:
                code = fh.read()
            lua.execute(f'local f = assert((loadstring or load)([==[{code}]==], "{f}")); f("ConsumeBar", ns)')
        self.ev = [f for f in g.frames.values() if f.scripts['OnEvent']][0]
        self.fire('ADDON_LOADED', 'ConsumeBar')
        self.fire('PLAYER_LOGIN')

    def fire(self, event, *args):
        self.ev.scripts['OnEvent'](self.ev, event, *args)

    @property
    def ns(self):
        return self.g.ns

    def slots(self):
        return [(s.label, s.kind) for s in self.ns.S.slots.values()]

    def button(self, label):
        for i, s in self.ns.S.slots.items():
            if s.label == label:
                return self.ns.S.buttons[i]
        raise KeyError(label)

    def set_auras(self, *auras):
        self.lua.execute('auras = {}')
        for i, a in enumerate(auras, 1):
            self.g.auras[i] = self.lua.table(*a)
        self.fire('UNIT_AURA', 'player')

    def click(self, b, button='LeftButton'):
        b.scripts['PostClick'](b, button, True)
        b.scripts['PostClick'](b, button, False)


class Defaults(unittest.TestCase):
    def test_every_class_and_role_has_known_items(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute('ns = {}')
        with open(os.path.join(HERE, '..', 'Data.lua'), encoding='utf-8') as fh:
            lua.execute(f'local f = (loadstring or load)([==[{fh.read()}]==]); f("ConsumeBar", ns)')
        ns = lua.globals().ns
        for cls, roles in ns.CLASS_ROLES.items():
            for role in roles.values():
                slots = ns.DefaultSlots(cls, role)
                self.assertGreaterEqual(len(slots), 4, (cls, role))
                flask = [s for s in slots.values() if s.label == 'Flask']
                self.assertEqual(len(flask), 1, (cls, role))
                self.assertIn(13510, list(flask[0]['items'].values()), (cls, role))   # Titans at least
                for s in slots.values():
                    self.assertFalse(set(s['items'].values()) & {274273, 274274, 274275, 274276}, 'Hyjal flask')
                for s in slots.values():
                    self.assertIn(s.kind, ('buff', 'food', 'mh', 'oh', 'spell'))
                    for item in s['items'].values():
                        self.assertIsNotNone(ns.ITEMS[item], f'{cls}/{role}: item {item} missing from ITEMS')

    def test_class_swaps(self):
        rogue = Sim('ROGUE')
        self.assertIn(('Main hand poison', 'mh'), rogue.slots())
        druid = Sim('DRUID')
        druid.g.SlashCmdList.CONSUMEBAR('role tank')
        self.assertNotIn('oh', [k for _, k in druid.slots()])
        self.assertIn(('Holy power', 'buff'), Sim('PALADIN').ns.DefaultSlots('PALADIN', 'hybrid') and
                      [(x.label, x.kind) for x in Sim('PALADIN').ns.DefaultSlots('PALADIN', 'hybrid').values()])
        mage = Sim('MAGE')
        self.assertIn(('Fire/Frost power', 'buff'), mage.slots())


    def test_warrior_tank_list(self):
        ns = Sim('WARRIOR').ns
        tank = {x.label: [i for i in x['items'].values()] for x in ns.DefaultSlots('WARRIOR', 'tank').values()}
        melee = {x.label for x in ns.DefaultSlots('WARRIOR', 'melee').values()}
        self.assertEqual(tank['Food'][0], 250081)                        # Clam Linguine first
        self.assertEqual(tank['Dragonbreath Chili'], [12217])
        self.assertEqual(tank['Armor'][0], 250329)                       # Elixir of the Phalanx
        self.assertNotIn(5206, [i for items in tank.values() for i in items])   # no Bogling Root
        self.assertIn('Battle Shout', tank)
        self.assertTrue(melee - {'Physical damage'} <= set(tank))        # everything the melee list has
        for cls, role in (('WARRIOR', 'melee'), ('ROGUE', 'agile')):
            self.assertIn('Dragonbreath Chili', {x.label for x in ns.DefaultSlots(cls, role).values()})
        druid = {x.label for x in ns.DefaultSlots('DRUID', 'tank').values()}
        self.assertIn('Health', druid)                                   # other tanks keep the shared list


class Bar(unittest.TestCase):
    def test_states_and_click_macro(self):
        sim = Sim('WARRIOR', bags={13452: 3, 12404: 5})
        b = sim.button('Agility')
        self.assertEqual(b.attrs['type'], 'macro')
        self.assertEqual(b.attrs['macrotext'], '/use [nomod:ctrl] item:13452')
        self.assertEqual(b.icon.alpha, 0.5)                 # missing, have some
        self.assertEqual(sim.button('Strength').icon.alpha, 0.15)
        self.assertIsNone(sim.button('Strength').attrs['type'])
        mh = sim.button('Main hand')
        self.assertEqual(mh.attrs['macrotext'], '/use [nomod:ctrl] item:12404\n/use [nomod:ctrl] 16')
        sim.set_auras((17538, 'Elixir of the Mongoose', 1000 + 1500))
        self.assertEqual(b.icon.alpha, 1)
        self.assertEqual(b.time.text, '25m')

    def test_battle_shout(self):
        sim = Sim('WARRIOR')
        b = sim.button('Battle Shout')
        self.assertEqual(sim.slots()[0], ('Battle Shout', 'spell'))
        self.assertIsNone(b.attrs['type'])                  # not learned yet
        self.assertEqual(b.icon.alpha, 0.15)
        sim.g.known[6673] = True
        sim.g.known[25289] = True
        sim.fire('SPELLS_CHANGED')
        self.assertEqual(b.attrs['macrotext'], '/cast [nomod:ctrl] Battle Shout')
        self.assertEqual(b.icon.texture, 132333)
        self.assertEqual(b.icon.alpha, 0.5)
        sim.set_auras((99999, 'Battle Shout', 1000 + 100))   # someone's shout, any rank
        self.assertEqual(b.icon.alpha, 1)
        self.assertEqual(b.time.text, '1m')
        sim.set_auras((25289, 'Battle Shout', 1000 + 20))
        self.assertEqual(b.time.text, '20s')
        sim.click(b)                                         # no learning for spells
        self.assertIsNone(sim.ns.S.pending)
        sim.g.SlashCmdList.CONSUMEBAR('list')
        self.assertIn('Battle Shout (known)', ' '.join(sim.g.printed.values()))

    def test_buff_found_by_name_with_other_id(self):
        sim = Sim('WARRIOR', bags={12451: 1})
        sim.set_auras((99999, 'Juju Power', 1000 + 100))        # Forever re-ID'd: name still matches
        self.assertEqual(sim.button('Strength').icon.alpha, 1)
        self.assertEqual(sim.button('Strength').time.text, '1m')

    def test_food(self):
        sim = Sim('WARRIOR', bags={20452: 2})
        food = sim.button('Food')
        sim.set_auras((433, 'Food', 1010))
        self.assertEqual(food.icon.alpha, 0.5)              # still eating
        sim.set_auras((1243969, 'Well Fed XP Boost', 1900))
        self.assertEqual(food.icon.alpha, 0.5)
        sim.set_auras((5555, 'Well Fed', 1900))
        self.assertEqual(food.icon.alpha, 1)

    def test_weapons_and_offhand(self):
        sim = Sim('WARRIOR', bags={12404: 5})
        self.assertFalse(sim.button('Off hand').shown)       # no off-hand weapon
        sim.g.ohItem = 1234
        sim.fire('PLAYER_EQUIPMENT_CHANGED')
        self.assertTrue(sim.button('Off hand').shown)
        sim.g.ohItem = 999                                   # a shield
        sim.fire('PLAYER_EQUIPMENT_CHANGED')
        self.assertFalse(sim.button('Off hand').shown)
        sim.lua.execute('weapon = {true, 600000, 0, 1, false, 0, 0}')
        sim.fire('UNIT_INVENTORY_CHANGED', 'player')
        mh = sim.button('Main hand')
        self.assertEqual(mh.icon.alpha, 1)
        self.assertEqual(mh.time.text, '10m')

    def test_stones_follow_each_hands_weapon(self):
        sim = Sim('WARRIOR', bags={12404: 5, 12643: 5})
        sim.g.mhItem, sim.g.ohItem = 1007, 1013              # sword main hand, fist off hand
        sim.fire('PLAYER_EQUIPMENT_CHANGED')
        self.assertEqual(sim.button('Main hand').item, 12404)   # Dense Sharpening Stone
        self.assertEqual(sim.button('Off hand').item, 12643)    # Dense Weightstone
        self.assertEqual(sim.button('Main hand').count.text, 5)   # only the stones that fit, not 10
        self.assertEqual(sim.button('Off hand').count.text, 5)
        self.assertIn('item:12643', sim.button('Off hand').attrs['macrotext'])
        self.assertIn('/use [nomod:ctrl] 17', sim.button('Off hand').attrs['macrotext'])
        sim.g.mhItem = 1004                                  # mace main hand
        sim.fire('PLAYER_EQUIPMENT_CHANGED')
        self.assertEqual(sim.button('Main hand').item, 12643)
        sim.g.bags[18262] = 1                                # Elemental goes on anything, and is first
        sim.fire('BAG_UPDATE_DELAYED')
        self.assertEqual(sim.button('Off hand').item, 18262)
        sim2 = Sim('WARRIOR', bags={12404: 5})               # only sharpening stones, fist off hand
        sim2.g.mhItem, sim2.g.ohItem = 1007, 1013
        sim2.fire('PLAYER_EQUIPMENT_CHANGED')
        self.assertIsNone(sim2.button('Off hand').item)

    def test_warn_color(self):
        sim = Sim('WARRIOR', bags={13452: 1})
        sim.set_auras((17538, 'Elixir of the Mongoose', 1000 + 120))
        self.assertEqual(sim.button('Agility').time.text, '2m')


class Combat(unittest.TestCase):
    def test_secret_keeps_state_and_defers_layout(self):
        sim = Sim('WARRIOR', bags={13452: 1})
        b = sim.button('Agility')
        sim.set_auras((17538, 'Elixir of the Mongoose', 1000 + 600))
        sim.g.combat = True
        sim.g.secretAuras = True
        sim.fire('UNIT_AURA', 'player')
        self.assertEqual(b.icon.alpha, 1)                    # kept from before the pull
        sim.g.now = 1000 + 300
        sim.ev.scripts['OnUpdate'](sim.ev, 1.0)
        self.assertEqual(b.time.text, '5m')                  # still counting down
        sim.g.bags[13452] = 0
        sim.g.bags[9187] = 2
        sim.fire('BAG_UPDATE_DELAYED')
        self.assertEqual(b.attrs['macrotext'], '/use [nomod:ctrl] item:13452')   # no changes in combat
        self.assertTrue(sim.ns.S.dirty)
        sim.g.combat = False
        sim.g.secretAuras = False
        sim.fire('PLAYER_REGEN_ENABLED')
        self.assertEqual(b.attrs['macrotext'], '/use [nomod:ctrl] item:9187')


class Editing(unittest.TestCase):
    def test_learns_buff_after_click(self):
        sim = Sim('WARRIOR', bags={12460: 2})
        b = sim.button('Attack power')
        sim.set_auras((1, 'Battle Shout', 1100, 'a'))
        sim.click(b)
        sim.g.now = 1002
        sim.g.bags[12460] = 1
        sim.set_auras((1, 'Battle Shout', 1100, 'a'), (424242, 'Mighty Juju', 2800, 'b'))
        learned = sim.g.ConsumeBarDB.learned[12460]
        self.assertEqual(learned[424242], 'Mighty Juju')
        self.assertEqual(b.icon.alpha, 1)

    def test_buff_before_bag_update_still_learned(self):
        sim = Sim('WARRIOR', bags={12460: 2})
        b = sim.button('Attack power')
        sim.click(b)
        sim.g.now = 1001
        sim.set_auras((424242, 'Mighty Juju', 2800, 'b'))       # buff first, bag count not down yet
        self.assertIsNone(sim.g.ConsumeBarDB.learned[12460])
        sim.g.bags[12460] = 1
        sim.fire('BAG_UPDATE_DELAYED')
        self.assertEqual(sim.g.ConsumeBarDB.learned[12460][424242], 'Mighty Juju')

    def test_failed_click_learns_nothing(self):
        # click on the global cooldown: the item isn't used, but a proc lands right then
        sim = Sim('WARRIOR', bags={12460: 2})
        b = sim.button('Attack power')
        sim.click(b)
        sim.g.now = 1001
        sim.set_auras((12968, 'Flurry', 1016, 'p'), (2687, 'Bloodrage', 1011, 'q'),
                      (25289, 'Battle Shout', 1121, 'r'), (999001, 'Some Long Buff', 4600, 's'))
        sim.fire('BAG_UPDATE_DELAYED')
        self.assertIsNone(sim.g.ConsumeBarDB.learned[12460])
        self.assertEqual(b.icon.alpha, 0.5)
        self.assertEqual(b.time.text, '')

    def test_used_item_skips_procs_and_other_slots_buffs(self):
        sim = Sim('WARRIOR', bags={12460: 2, 9187: 1})
        b = sim.button('Attack power')
        sim.click(b)
        sim.g.now = 1001
        sim.g.bags[12460] = 1
        sim.set_auras((12968, 'Flurry', 1016, 'p'),              # short proc
                      (25289, 'Battle Shout', 1121, 'r'),        # Battle Shout slot's buff
                      (11334, 'Greater Agility', 4600, 'g'))     # the agility slot's buff
        self.assertIsNone(sim.g.ConsumeBarDB.learned[12460])
        sim.g.now = 1002
        sim.set_auras((12968, 'Flurry', 1016, 'p'), (25289, 'Battle Shout', 1121, 'r'),
                      (11334, 'Greater Agility', 4600, 'g'), (424242, 'Mighty Juju', 2800, 'b'))
        self.assertEqual(dict(sim.g.ConsumeBarDB.learned[12460]), {424242: 'Mighty Juju'})

    def test_old_learned_buffs_are_wiped(self):
        sim = Sim('WARRIOR', bags={12460: 2})
        sim.lua.execute('ConsumeBarDB = { learned = { [12460] = { [12968] = "Flurry" } } }')
        sim.fire('ADDON_LOADED', 'ConsumeBar')
        sim.set_auras((12968, 'Flurry', 1016, 'p'))
        self.assertIsNone(sim.g.ConsumeBarDB.learned[12460])
        self.assertEqual(sim.g.ConsumeBarDB.learnedVersion, 2)
        self.assertEqual(sim.button('Attack power').icon.alpha, 0.5)

    def test_buff_running_out_in_combat_fades(self):
        sim = Sim('WARRIOR', bags={12460: 2})
        b = sim.button('Attack power')
        sim.set_auras((16329, 'Juju Might', 1030, 'j'))
        self.assertEqual(b.icon.alpha, 1)
        sim.g.combat = True
        sim.g.secretAuras = True
        sim.g.now = 1031
        sim.fire('UNIT_AURA', 'player')
        self.assertEqual(b.icon.alpha, 0.5)
        self.assertEqual(b.time.text, '')

    def test_food_learns_well_fed_not_eating(self):
        sim = Sim('WARRIOR', bags={250072: 2})
        b = sim.button('Food')
        sim.click(b)
        sim.g.now = 1001
        sim.g.bags[250072] = 1
        sim.set_auras((433, 'Food', 1030, 'eat'))
        sim.g.now = 1012
        sim.set_auras((1248399, 'Swift Strikes', 1012 + 900, 'buff'))
        self.assertEqual(sim.g.ConsumeBarDB.learned[250072][1248399], 'Swift Strikes')

    def test_ctrl_right_click_removes_one(self):
        sim = Sim('WARRIOR')
        n = len(sim.slots())
        sim.g.ctrl = True
        sim.click(sim.button('Strength'), 'RightButton')
        self.assertEqual(len(sim.slots()), n - 1)
        self.assertNotIn('Strength', [l for l, _ in sim.slots()])
        sim.g.SlashCmdList.CONSUMEBAR('reset')
        self.assertEqual(len(sim.slots()), n)

    def test_ctrl_left_click_moves_left(self):
        sim = Sim('WARRIOR')
        sim.g.ctrl = True
        sim.click(sim.button('Strength'))
        self.assertEqual([l for l, _ in sim.slots()[:3]], ['Battle Shout', 'Strength', 'Flask'])

    def test_drop_item_adds_slot(self):
        sim = Sim('WARRIOR', bags={777: 1})
        sim.g.cursor = 777
        plus = [f for f in sim.g.frames.values() if f.scripts['OnReceiveDrag']][0]
        plus.scripts['OnReceiveDrag'](plus)
        self.assertEqual(sim.slots()[-1][1], 'food')
        self.assertEqual(sim.button('item 777').attrs['macrotext'], '/use [nomod:ctrl] item:777')

    def test_settings_saved_per_character(self):
        sim = Sim('PALADIN')
        sim.g.SlashCmdList.CONSUMEBAR('role melee')
        sim.g.SlashCmdList.CONSUMEBAR('scale 1.5')
        db = to_py(sim.g.ConsumeBarCharDB)
        again = Sim('PALADIN', char_db=db)
        self.assertEqual(again.g.ConsumeBarCharDB.role, 'melee')
        self.assertEqual(again.slots(), sim.slots())
        self.assertNotIn('oh', [k for _, k in again.slots()])

    def test_old_default_list_refreshes_but_edits_stay(self):
        old = {'role': 'melee', 'listVersion': 1, 'slots': {1: {'label': 'Old', 'kind': 'buff', 'items': {1: 13452}}}}
        self.assertEqual(Sim('WARRIOR', char_db=old).slots()[:2], [('Battle Shout', 'spell'), ('Flask', 'buff')])
        old['edited'] = True
        sim = Sim('WARRIOR', char_db=old)                     # edits stay, Battle Shout added in front once
        self.assertEqual(sim.slots(), [('Battle Shout', 'spell'), ('Old', 'buff')])
        sim.g.ctrl = True
        sim.click(sim.button('Battle Shout'), 'RightButton')  # removed: doesn't come back
        again = Sim('WARRIOR', char_db=to_py(sim.g.ConsumeBarCharDB))
        self.assertEqual(again.slots(), [('Old', 'buff')])
        self.assertNotIn('Battle Shout', [l for l, _ in Sim('ROGUE').slots()])

    def test_slash_help_and_list(self):
        sim = Sim('HUNTER', bags={13452: 2})
        sim.g.SlashCmdList.CONSUMEBAR('')
        sim.g.SlashCmdList.CONSUMEBAR('list')
        text = '\n'.join(sim.g.printed.values())
        self.assertIn('Elixir of the Mongoose x2', text)
        self.assertIn('/cbar role', text)


if __name__ == '__main__':
    unittest.main()
