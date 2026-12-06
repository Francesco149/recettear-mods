-- Dungeon Insurance (4.5) + Quick Heal (4.9) on dungeon1-run (modcfg rebalance.insurance=true rebalance.quick_heal=true):
-- the fee at the guild departure, Button 4 eats an Apple (HP lowered first, the HUD up), then a defeat forced on the
-- floor (no recording has one; tests/lua/insurance.lua) and, back home, what the insurance brought.  One screenshot
-- per tick: clips must not overlap.
local D, m = mod.game.dungeon, mod.mem
local function toast_age(id)
  for _, t in ipairs(mod.ui.native.toasts()) do if t.id == id then return t.age end end
  return 0
end
live(function()
  wait_until(function() return (m.read_i32(0x438b1c0) or 0) == 11 end)          -- the guild
  wait_until(function() return D.here() end)
  rec(mod.tick() - 30, mod.tick() + 200, "ins")
  wait(210)
  wait_until(function() return D.heal_state().can end, 3000)
  wait(420)                                                                    -- past the equip box: the HUD is up
  local apple = mod.game.items.find("^Apple$")[1]
  local slot = 0
  for i = 0, (m.read_i32(0x5c5a98) or 0) - 1 do local h = m.read_i32(0x438b5ec + 4 * i) if not h or h == -1 then break end slot = i + 1 end
  m.write_i32(0x438b5ec + 4 * slot, mod.game.items.make(apple, 0))
  m.write_f32(0x56db0bc, 6)
  rec(mod.tick(), mod.tick() + 170, "heal")
  wait(70); mod.input.inject(mod.input.PAD.X)
  wait(110)
  for i = 0, 3 do m.write_i32(0x438b5ec + 4 * i, mod.game.items.make(apple, i)) end   -- something to lose
  m.write_f32(0x56db0bc, 0); m.write_i32(0x438be98, 1)
  rec(mod.tick(), mod.tick() + 300, "defeat")
  wait(310)
  wait_until(function() return toast_age("rebalance.ins") > 0 end, 40000)
  rec(mod.tick(), mod.tick() + 400, "home")
  wait(410)
  finish(mod.tick() + 5)
end)
