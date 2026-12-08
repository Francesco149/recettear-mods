-- The summoners segments of the 3rd showcase (tools/showcase/summ_cap.sh; movie guild-roster-8 --cut 1330, mods
-- summoners + wide-backgrounds).  video.arg = arche | sana | stella: the guild list (Left / Right puts the guest on
-- the row), the dungeon map (Up = the Tonkiness Catacombs), the floor banner, her moves on 1F ("moves": attack, charge,
-- every skill; SP refilled, all five skills open), then floors of the Catacombs ("f2" …, the boss floor "boss").
-- video.arg = camp: the town map (the way to the camp), the camp's story scene and its menu.
-- One screenshot per tick: clips never overlap.
local m, A = mod.mem, mod.game.adventurers
local D = mod.game.dungeon
local arg = mod.config.get("arg") or "arche"
local BTN = { R = 0x1, L = 0x2, U = 0x4, D = 0x8, A = 0x10, B = 0x20, C = 0x40, X = 0x80, ["1"] = 0x200, ["2"] = 0x400, ["3"] = 0x800,
              ["4"] = 0x1000, ["5"] = 0x2000 }
-- keys("A .*8 A"): one token per tick, as tools/rml tap (X*n = held n ticks, . = idle; 1..5 = the skill buttons)
local function keys(s)
  for tok in s:gmatch("%S+") do
    local body, n = tok:match("^(.-)%*(%d+)$")
    body = body or tok; n = tonumber(n) or 1
    local mask = 0
    if body ~= "." then for c in body:gmatch(".") do mask = mask + (BTN[c] or 0) end end
    for _ = 1, n do if mask ~= 0 then mod.input.inject(mask) end wait(1) end
  end
end
local function scene() return m.read_i32(0x438b1c0) or 0 end
local clip
local only                                                      -- video.arg = boss: Arche's run, only the boss clip kept
local function rec_start(name) if only and name ~= only then clip = nil return end clip = rec(mod.tick(), mod.tick() + 100000, name) end
local function rec_stop() if clip then clip.t1 = mod.tick() end wait(2) clip = nil end
local place = mod.game.town.place()
if place then place.visible = function() return mod.frame() > 1370 end end   -- the movie's own input would walk into it

local BASE = { arche = 0, stella = 1, sana = 2 }
-- keys = the presses, dist = how far in front the targets stand (melee close, shots with room to fly)
local MOVES = {
  -- combo (three presses), the charged flame thrust, somersault slash, wave slash
  arche  = { { keys = "A .*8 A .*12 A .*70", dist = 2.4 }, { keys = "A*75 .*80", dist = 3.2 }, { keys = "1 .*90", dist = 2.6 },
             { keys = "2 .*110", dist = 5 } },
  -- staff, the charged triple shot, Wind Cutter, ice raised early (a second press), homing, the orb ring, the warp
  sana   = { { keys = "A .*50", dist = 2.4 }, { keys = "A*60 .*80", dist = 5 }, { keys = "1 .*90", dist = 5 },
             { keys = "2 .*25 2 .*100", dist = 5 }, { keys = "3 .*110", dist = 5 }, { keys = "4 .*120", dist = 2.6 },
             { keys = "5 .*130", dist = 4 } },
  -- dagger, charge magic, explosion, ice raised early, homing, the orb ring, the warp
  stella = { { keys = "A .*50", dist = 2.2 }, { keys = "A*60 .*80", dist = 5 }, { keys = "1 .*100", dist = 4 },
             { keys = "2 .*25 2 .*100", dist = 5 }, { keys = "3 .*110", dist = 5 }, { keys = "4 .*120", dist = 2.6 },
             { keys = "5 .*130", dist = 4 } },
}

local function in_dungeon()
  return scene() == 1 and (m.read_i32(0x438b4dc) or 0) >= 4 and not mod.game.scene.loading()
end
-- Facing: the sprite has left / right only and the attack follows the walk direction (yaw 0x56db05c: π/2 after
-- Left, 3π/2 after Right on these floors) — so she is turned by a short walk, never by writing the yaw, and the
-- direction in world x / z is measured from that walk (the camera differs per floor).
local dirx, dirz = 1, 0
local function face_left()
  local x0, z0 = m.read_f32(0x56da1d8), m.read_f32(0x56da1e0)
  keys("L*8 .*12")
  local dx, dz = m.read_f32(0x56da1d8) - x0, m.read_f32(0x56da1e0) - z0
  local n = math.sqrt(dx * dx + dz * dz)
  if n > 0.01 then dirx, dirz = dx / n, dz / n end
end
-- Put up to n live enemies in front of the guest (along the measured direction), at full health, and hold them
-- there (`pin`): the moves are shown landing on targets that stay in the picture.  Positions: the actor table
-- (x +0x3f0, z +0x3f8), the player 0x56da1d8 / 0x56da1e0.
local Act = mod.game.actors
local pin = {}
local function gather(n, dist)
  local px, pz = m.read_f32(0x56da1d8), m.read_f32(0x56da1e0)
  pin = {}
  local k = 0
  for _, a in ipairs(Act.list()) do
    if k >= n then break end
    if a.hp > 0 and a.max_hp > 0 then
      local b = Act.BASE + a.index * Act.STRIDE
      local d, side = (dist or 3) + 1.3 * k, ((k % 3) - 1) * 1.5
      pin[#pin + 1] = { b = b, x = px + dirx * d - dirz * side, z = pz + dirz * d + dirx * side, hp = a.max_hp }
      k = k + 1
    end
  end
end
local function release() pin = {} end
-- While a move is shown: the guest is not knocked about (invulnerability ticks 0x56db0f4), her SP stays full and all
-- five skills are open; pinned enemies stay put at full health.
local guard, guard_base, guard_sp = false, 0, 50
mod.on_tick(function()
  if not guard then return end
  m.write_i32(0x56db0f4, 30)
  m.write_i32(0x438b7dc + 4 * guard_base, 5)
  m.write_f32(0x56db0c0, guard_sp)
  for _, e in ipairs(pin) do
    if (m.read_i32(e.b + 0x428) or 0) ~= 0 then
      m.write_f32(e.b + 0x3f0, e.x); m.write_f32(e.b + 0x3f8, e.z); m.write_f32(e.b + 0x42c, e.hp)
    end
  end
end)

local function guest(id)
  local base = BASE[id]
  wait_until(function() return mod.frame() > 1372 end)
  -- the guild list: the cursor on her row, Right = the guest
  for _ = 1, 2 - base do keys("U .*14") end                     -- the list opens on Caillou's row (3): Up to hers
  m.write_i32(0x5c5a9c, base + 1)
  wait(40)
  rec_start("guild")
  wait(50); keys("R .*110")
  rec_stop()
  keys("A .*40 A .*40 A .*45")                                  -- hire, the bag (tutorial banner), Depart! → the dungeon map
  rec_start("dmap")
  wait(40); keys("U .*100")                                     -- Up from Jade Way = the Catacombs
  rec_stop()
  keys("A .*30 A")
  wait_until(function() return scene() == 1 end, 3000)
  rec_start("enter")                                            -- the fade, the floor banner
  wait_until(in_dungeon, 6000)
  wait(150)
  rec_stop()
  wait(120); keys("B .*70 B .*50")                              -- "Equip items in bag?" No
  guard_base, guard_sp = base, m.read_f32(0x56db0c0) or 50
  local function goto_floor(f)
    D.warp(f)
    wait(20)
    wait_until(function() return in_dungeon() end, 6000)
  end
  -- her moves on 4F's open floor (nothing to shoot into), facing left, the targets in a row in front of her
  if not only then
    goto_floor(3)
    wait(240)
    face_left()
    guard = true
    rec_start("moves")
    wait(40)
    for _, s in ipairs(MOVES[id]) do gather(3, s.dist); wait(12); keys(s.keys) end
    wait(30)
    rec_stop()
    release(); guard = false
  end
  -- another floor of the Catacombs each (its own monsters), fought with her kit; Arche also meets the boss on 5F
  local function floor(f, name, script, n)
    goto_floor(f)
    wait(f == 4 and 0 or 200)
    if f == 4 then                                               -- the base floor's own story event (Jade Way 5F) first: through it
      wait(60)
      for _ = 1, 400 do if not mod.game.dialog.active() then break end keys("A .*5") end
      wait(20)
    else
      face_left()
    end
    guard = true
    rec_start(name)
    if f == 4 then wait(560) end                                 -- the Master Ghost's entrance
    for _ = 1, n do if f ~= 4 then gather(4, 3) wait(10) end keys(script) end
    rec_stop()
    release(); guard = false
  end
  if id == "arche" then
    if not only then floor(1, "f2", "A .*8 A .*12 A .*45 1 .*80 2 .*80", 2) end
    floor(4, "boss", "A .*8 A .*12 A .*30 2 .*80 L*20", 4)
  elseif id == "sana" then
    floor(2, "f3", "A*60 .*60 1 .*80 4 .*100", 2)
  else
    floor(0, "f1", "1 .*90 3 .*100 A .*40", 2)
  end
  finish(mod.tick() + 5)
end

local function camp()
  wait_until(function() return mod.frame() > 1372 end)
  keys("B .*30 B .*30")                                         -- leave the guild
  wait_until(function() return scene() == 8 and not mod.game.scene.loading() end, 3000)
  wait(60)
  rec_start("map")
  wait(60); keys("D .*45 D .*45 D .*120")                       -- from the guild's node down to the camp
  rec_stop()
  keys("A")
  wait_until(function() return scene() == 16 end, 2000)
  rec_start("camp")
  wait(150)
  for _ = 1, 40 do                                               -- the day's story scene, a line every 2.3 s
    if not mod.game.dialog.active() then break end
    keys("A .*140")
  end
  wait(120); keys("D .*60 U .*60")                               -- the camp's menu
  rec_stop()
  finish(mod.tick() + 5)
end

if arg == "boss" then only, arg = "boss", "arche" end
live(function() if arg == "camp" then camp() else guest(arg) end end)
