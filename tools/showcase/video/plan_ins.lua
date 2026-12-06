-- Dungeon Insurance (4.5) with a REAL defeat: dungeon0-wipe --cut 2610 (MODCFG="rebalance.insurance=true"): the
-- party's own wipe in the Hall of Trials (f2604), the result screen (keep the Apple), back on the map with what the
-- insurance brought.  The movie's bag is empty: once the party has fallen (the fight untouched) it gets Willpower Ring,
-- Iron Spear, Longbow, Longsword, Leather Armor, Apple.  Any gold change in the trip changes this movie's replay (no
-- wipe: openrecet probes/mod-loader-s19-boss-retry.md), so the trip's fee is 0 here (the departure is not recorded; the
-- fee clip is dungeon1-run's CDUNQ_ins).  After the cut: Tear's lecture by A presses, then the picker by hand.
local m, I = mod.mem, mod.game.items
local function scene() return m.read_i32(0x438b1c0) or 0 end
local function tap(b) mod.input.inject(b); wait(12) end
rec(2470, 2830, "defeat")
live(function()
  wait_until(function() return rebalance ~= nil end)
  rebalance.INSURANCE_FEE[0] = 0
  wait_until(function() return (m.read_i32(0x438be98) or 0) == 1 end)
  for i, id in ipairs({ 2502, 402, 302, 2, 1301, 4001 }) do m.write_i32(0x438b5ec + 4 * (i - 1), I.make(id, 0)) end
  wait_until(function() return mod.tick() > 2840 and (m.read_i32(0x438be94) or 0) >= 118 end)
  while scene() ~= 9 do tap(0x10); wait(3) end                       -- Tear's first-defeat lecture
  wait(40)
  local c = rec(mod.tick(), mod.tick() + 99999, "result")
  wait(50)
  tap(0x10)                                                          -- the keep slot → the bag
  for _ = 1, 5 do tap(0x8) end                                       -- down to the Apple
  tap(0x10); wait(30)
  tap(0x4); wait(20)                                                 -- up to Confirm
  tap(0x10)
  wait_until(function() return scene() == 8 end, 3000)
  c.t1 = mod.tick() - 1
  rec(mod.tick(), mod.tick() + 300, "home")
  wait(310)
  finish(mod.tick() + 5)
end)
