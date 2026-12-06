-- Tear's Extension (3.2) on gameover-loop-dungeon0 (modcfg rebalance.extension=true rebalance.autosave=false): the
-- week-2 night with 25,000 of 30,000 in hand (gold raised when the summary starts) → forgiven, 6,250 carried
-- (tests/lua/debt_trips.lua CASE extension).
local m, DB = mod.mem, mod.game.debt
live(function()
  wait_until(function() return mod.game.scene.id() == 1 and (rebalance.store.info().loads or 0) > 0 end)
  wait(30)
  local b = 0x44e3798 + (m.read_i32(0x438b1e0) or 0) * 0x2dfc8
  wait_until(function() return (m.read_i32(0x74b2f0c) or 0) == 0 and (DB.due() or 0) == 30000 end)
  m.write_i32(b + 12, 25000)
  local c = rec(mod.tick(), mod.tick() + 100000, "ext")
  wait_until(function() return (rebalance.store.get("carry") or 0) > 0 end, 20000)
  wait(420)
  c.t1 = mod.tick()
  -- the toast draws in the house pass only: it shows when the shop is back (after Tear's lines)
  local function toast_age()
    for _, t in ipairs(mod.ui.native.toasts()) do if t.id == "rebalance.ext" then return t.age end end
    return 0
  end
  wait_until(function() return toast_age() > 0 end, 30000)
  local c2 = rec(mod.tick() - 60, mod.tick() + 420, "toast")
  wait(430)
  finish(mod.tick() + 5)
end)
