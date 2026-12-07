-- summoners/guests.lua — the in-game side: Arche, Sana and Stella as adventurers (variants on Louie, Caillou and
-- Charme), the Tonkiness Catacombs (a variant of Jade Way 1F–5F) with SotES monsters and the Master Ghost.
-- Everything is built at start from what setup.lua converted (mod.data_dir: manifest.lua + TGA sheets) into the
-- loader's generic content APIs (mod.game.sprites / adventurers / dungeons, mod.assets): nothing here patches a
-- retail byte directly.
local ffi = require('ffi')
local image, fs = mod.image, mod.fs
-- PREBUILD (set by setup.lua): build every cached picture / sprite / track, register nothing (no hooks at bring-up)
local PREBUILD = rawget(getfenv(1), 'PREBUILD')
local S = mod.game.sprites
local A = not PREBUILD and mod.game.adventurers or nil
local D = not PREBUILD and mod.game.dungeons or nil
local function step(f, what) if PREBUILD then PREBUILD(f, what) end end
local DATA = mod.data_dir
local CACHE = DATA .. 'cache\\'
local CACHE_VERSION = 11          -- bump when a sprite / picture recipe below changes

local function log(...) mod.log(...) end

-- ── the converted data ────────────────────────────────────────────────────────────────────────────────────────
local function load_manifest()
  local f = io.open(DATA .. 'manifest.lua', 'rb')
  if not f then return nil end
  local text = f:read('*a'); f:close()
  local fn = loadstring(text, '=manifest.lua')
  if not fn then return nil end
  setfenv(fn, {})
  local ok, m = pcall(fn)
  return ok and type(m) == 'table' and m or nil
end
local M = load_manifest()
if not M then log('summoners: no converted data (run the setup)') return false end

local sheets = {}
local function sheet(file)
  if not sheets[file] then
    local bytes = fs.read(DATA .. file)
    sheets[file] = bytes and image.decode(bytes) or false
    if not sheets[file] then log('summoners: cannot read ' .. file) end
  end
  return sheets[file] or nil
end

-- a frame of an entity as sprites.pack wants it: {w, h, px, ax, ay}
local function frame(ent, id, sheet_i)
  local E = M.entities[ent]
  local sh = E.sheets[sheet_i or 1]
  local r = sh.frames[id]
  if not r then return nil end
  local img = sheet(sh.file)
  if not img then return nil end
  local c = img:crop(r.x or r[1], r.y or r[2], r.w or r[3], r.h or r[4])
  local ax = E.anchor and (E.anchor.x or E.anchor[1]) or math.floor(c.w / 2)
  local ay = E.anchor and (E.anchor.y or E.anchor[2]) or c.h
  return { w = c.w, h = c.h, px = c.px, ax = ax, ay = ay, img = c }
end

-- build (or reuse) a packed sprite: frames named by `clips` = {name = {ids…} | {sheet = i, ids…}}
local function sprite(name, ent, clips, opts)
  fs.mkdir(CACHE)
  local spr = CACHE .. name .. '.spr'
  local stamp = CACHE .. name .. '.v'
  local v = fs.read(stamp)
  if v == tostring(CACHE_VERSION) and fs.exists(spr) then
    local def = S.load(spr)
    if def then def.map, def.extra = opts.map, opts.extra return def end
  end
  local frames, index, anims = {}, {}, {}
  for clip, ids in pairs(clips) do
    local seq = {}
    for _, id in ipairs(ids) do
      local sh = ids.sheet or opts.sheet or 1
      local key = sh .. ':' .. id
      if not index[key] then
        local f = frame(ent, id, sh)
        if f then frames[#frames + 1] = f; index[key] = #frames end
      end
      if index[key] then seq[#seq + 1] = index[key] end
    end
    if #seq > 0 then anims[clip] = { frames = seq, hold = ids.hold } end
  end
  if #frames == 0 then log('summoners: no frames for ' .. name) return nil end
  -- SotES frames face right; retail's sheets face left in the side banks (its leaf mirrors facings 0..4): flipped
  local def, err = S.pack(frames, anims, { atlas = CACHE .. name .. '.tga', scale = opts.scale or 100, map = opts.map,
                                           extra = opts.extra, flip = opts.flip ~= false })
  if not def then log('summoners: pack ' .. name .. ': ' .. tostring(err)) return nil end
  S.save(def, spr)
  fs.write(stamp, tostring(CACHE_VERSION))
  return def
end

-- ── pictures: the guild standee (512×512) from a 160×176 bust, the HUD face (round, 67 px) ─────────────────────
local function bust(who, i)
  local P = M.portraits[who]
  local b = P and P.busts and P.busts[i or 1]
  return b and sheet(b.file) or nil
end
-- the beige panel behind the shoulders is part of the bust: flood it away from the panel's own colour
local function cut_panel(img)
  local w, h, px = img.w, img.h, img.px
  local seen = ffi.new('uint8_t[?]', w * h)
  local pr, pg, pb = 238, 226, 211
  local stack = {}
  local function near(o, tol)
    return px[o + 3] > 0 and math.abs(px[o] - pr) <= tol and math.abs(px[o + 1] - pg) <= tol and math.abs(px[o + 2] - pb) <= tol
  end
  for y = 0, h - 1 do for x = 0, w - 1 do
    local o = 4 * (y * w + x)
    if near(o, 3) then stack[#stack + 1] = y * w + x end
  end end
  while #stack > 0 do
    local p = table.remove(stack)
    if seen[p] == 0 then
      seen[p] = 1
      local o = 4 * p
      if near(o, 9) then
        px[o + 3] = 0
        local x, y = p % w, math.floor(p / w)
        if x > 0 then stack[#stack + 1] = p - 1 end
        if x < w - 1 then stack[#stack + 1] = p + 1 end
        if y > 0 then stack[#stack + 1] = p - w end
        if y < h - 1 then stack[#stack + 1] = p + w end
      end
    end
  end
  -- the panel's frame: thin beige lines (≤ 3 px between transparent pixels), three passes
  local function clear(x, y) return x < 0 or y < 0 or x >= w or y >= h or px[4 * (y * w + x) + 3] == 0 end
  for _ = 1, 3 do
    local kill = {}
    for y = 0, h - 1 do for x = 0, w - 1 do
      local o = 4 * (y * w + x)
      local r, g, b, a = px[o], px[o + 1], px[o + 2], px[o + 3]
      if a > 0 and r > 120 and r >= b and math.max(r, g, b) - math.min(r, g, b) < 60 then
        local hor = (clear(x - 1, y) or clear(x - 2, y) or clear(x - 3, y)) and (clear(x + 1, y) or clear(x + 2, y) or clear(x + 3, y))
        local ver = (clear(x, y - 1) or clear(x, y - 2) or clear(x, y - 3)) and (clear(x, y + 1) or clear(x, y + 2) or clear(x, y + 3))
        if hor or ver then kill[#kill + 1] = o end
      end
    end end
    for _, o in ipairs(kill) do px[o + 3] = 0 end
  end
  return img
end
-- the guild standee (retail's st_*.tga: 512×512, drawn magnified: head + chest show; Louie's head top y 57, ~70 px tall).  The SE
-- has full-figure art (setup: portraits[who].full, magenta-keyed with an anti-aliased fringe): keyed, de-spilled, scaled
-- (bilinear) and placed by the head.  Without it (old EN) the bust, smaller, on its own beige card with a frame.
local FULL_SCALE = { arche = 0.95, sana = 0.78, stella = 0.8 }
local function keyed_full(img)
  local px = img.px
  for i = 0, img.w * img.h - 1 do
    local o = 4 * i
    local r, g, b = px[o], px[o + 1], px[o + 2]
    local spill = math.min(r, b) - g                  -- how magenta the pixel is
    if spill > 30 then
      px[o + 3] = math.max(0, 255 - (spill - 30) * 3)
    end
    if spill > 0 and px[o + 3] > 0 then
      local h = math.floor(spill / 2)
      px[o], px[o + 2] = math.max(0, r - h), math.max(0, b - h)
    end
  end
  return img
end
local function standee(who, i)
  local out = CACHE .. 'st_' .. who .. '.tga'
  if fs.read(CACHE .. 'st_' .. who .. '.v') == tostring(CACHE_VERSION) and fs.exists(out) then return out end
  local canvas = image.new(512, 512)
  local P = M.portraits[who]
  local full = P and P.full and sheet(P.full.file)
  if full then
    local img = keyed_full(full:crop(0, 0, full.w, full.h))
    local x0, y0 = img:bounds(128)
    if not x0 then return nil end
    local hx0, hx1 = img.w, -1                        -- the head: the opaque columns of the figure's top 50 rows
    for y = y0, math.min(img.h - 1, y0 + 49) do for x = 0, img.w - 1 do
      if img.px[4 * (y * img.w + x) + 3] >= 128 then hx0 = math.min(hx0, x); hx1 = math.max(hx1, x) end
    end end
    local s = FULL_SCALE[who] or 1.1
    local big = img:scale(math.floor(img.w * s), math.floor(img.h * s), { filter = 'linear' })
    local dx, dy = math.floor(160 - (hx0 + hx1) / 2 * s), math.floor(78 - y0 * s)
    local sx, sy = math.max(0, -dx), math.max(0, -dy)
    canvas:blit(big, sx, sy, math.min(big.w - sx, 512 - math.max(dx, 0)), math.min(big.h - sy, 512 - math.max(dy, 0)),
                math.max(dx, 0), math.max(dy, 0), false)
  else
    local b = bust(who, i)
    if not b then return nil end
    local card = b:crop(0, 0, b.w, b.h)                                -- 160×176 as drawn in SotES, panel kept
    local x, y = 150 - card.w / 2, 50
    for yy = y - 6, y + card.h + 5 do for xx = x - 6, x + card.w + 5 do        -- the frame: dark brown, a cream line
      local e = math.min(xx - (x - 6), (x + card.w + 5) - xx, yy - (y - 6), (y + card.h + 5) - yy)
      if e < 6 then
        if e == 3 then canvas:set(xx, yy, 246, 232, 200, 255) else canvas:set(xx, yy, 86, 52, 28, 255) end
      end
    end end
    canvas:blit(card, 0, 0, card.w, card.h, x, y, false)
  end
  fs.write(out, canvas:tga())
  fs.write(CACHE .. 'st_' .. who .. '.v', tostring(CACHE_VERSION))
  return out
end

-- the dungeon HUD's round face (bmp/hpmp_base.tga: base k's circle centred at (40 + 80·(k % 6), 392 + 80·⌊k / 6⌋),
-- radius ≈ 34) → a copy of retail's picture with the guest's round SotES face icon in it, made from the user's files
local FACE = { arche = { 12, 14, 136 }, stella = { 12, 16, 136 }, sana = { 12, 18, 136 } }   -- bust crop: x, y, size
local function hud_face(who, base, i, donor)
  local out = CACHE .. 'hud_' .. who .. '.tga'
  if fs.read(CACHE .. 'hud_' .. who .. '.v') == tostring(CACHE_VERSION) and fs.exists(out) then return out end
  local raw = mod.assets.extract('bmp/hpmp_base.tga')
  local hud = raw and image.decode(raw)
  local b = bust(who, i)
  if not hud or not b then return nil end
  -- from the 160×176 bust (painted, not the pixel-art icon), its beige panel cut away, area-averaged down to 70 px
  local c = FACE[who] or { 12, 14, 136 }
  local face = cut_panel(b:crop(0, 0, b.w, b.h)):crop(c[1], c[2], c[3], c[3]):scale(70, 70)
  local cx, cy = 40 + 80 * (base % 6), 392 + 80 * math.floor(base / 6)
  local R = 35
  for y = cy - 37, cy + 37 do for x = cx - 37, cx + 37 do
    if (x - cx) ^ 2 + (y - cy) ^ 2 <= (R + 1) ^ 2 then hud:set(x, y, 0, 0, 0, 0) end
  end end
  for y = 0, 69 do for x = 0, 69 do                   -- the circle's edge anti-aliased (4×4 samples)
    local n = 0
    for sy = 0, 3 do for sx = 0, 3 do
      local dx, dy = x + (sx + 0.5) / 4 - R, y + (sy + 0.5) / 4 - R
      if dx * dx + dy * dy <= R * R then n = n + 1 end
    end end
    local r, g, bb, a = face:get(x, y)
    if n > 0 and a > 0 then hud:set(cx - R + x, cy - R + y, r, g, bb, math.floor(a * n / 16)) end
  end end
  if donor then   -- the skill icons (320 + 32·skill, 96 + 32·chara): the donor's row in the base's
    local row = hud:crop(320, 96 + 32 * donor, 160, 32)
    for y = 0, 31 do for x = 0, 159 do hud:set(320 + x, 96 + 32 * base + y, row:get(x, y)) end end
  end
  fs.write(out, hud:tga())
  fs.write(CACHE .. 'hud_' .. who .. '.v', tostring(CACHE_VERSION))
  return out
end

-- ── movesets (loader 1.24: adventurers moveset / moves / hits / anims / on_skill, sprite extra animations) ─────
-- Each guest's attack clips are her own Fortune Summoners frames with their own timing, in the free animation rows of
-- the base's sprite (`extra`, rows 8..): a Lua move plays them by name, and `anims` shows them over retail's moves.
-- Arche (Louie's slot): her own sword script on Louie's attack state — a three-hit combo (A again after each hit):
-- an overhead slash, a rising slash, a turning sweep; A held after the first swing charges (sword drawn back) a flame
-- thrust (release once the flash shows).  Louie's two skills stay, as her somersault slash and a slash that throws
-- the wave.  Retail's swing (0x49831c): anim 3, crit roll at tick 1 (flash at 3), the sword record (kind 2, 84 on a
-- crit) at 4, skills chain after a connected hit, done at 25 / 30.
local ARCHE_SEG = {
  { hit = 4, len = 20, anim = 'slash1', power = 1.0, push = 0.06 },
  { hit = 4, len = 20, anim = 'slash2', power = 1.25, push = 0.10 },
  { hit = 6, len = 30, anim = 'slash3', power = 1.7, push = 0.20, spin = true },
}
local LOUIE_VOICE = { attack = 'bin/se/02li/action/02li_01.bin', crit = 'bin/se/02li/action/02li_04.bin',
                      skill = 'bin/se/02li/action/02li_06.bin' }
local arche = { seg = 0, phase = 'swing', charge = 0 }   -- next = 'combo' | 'thrust': set right before a restart
local CHARGE_READY = 40
local function arche_attack(m)
  local C, t = arche, m.t
  if t == 1 then
    local nxt = C.next
    C.next = nil
    C.phase = nxt == 'thrust' and 'thrust' or 'swing'
    if C.phase == 'thrust' then
      m.anim('thrust', true); m.inv(24); m.push(0.42, 12)
      m.particle(44, 0, 1.2, 0, 1.4, 1); m.se(342); m.voice(LOUIE_VOICE.skill)
    else
      C.seg = nxt == 'combo' and math.min(C.seg + 1, #ARCHE_SEG) or 1
      C.want, C.charge = false, 0
      local S = ARCHE_SEG[C.seg]
      m.anim(S.anim, true)
      m.crit_roll()
      m.push(S.push, 8)
    end
  end
  if C.phase == 'thrust' then
    if t == 3 then
      local dx, dz = m.ahead(0.8)
      m.hit(2, { power = 2.0 })
      m.hit(81, { power = 2.4 })               -- Louie's sword wave, as her flame wave
      for k = 0, 5 do m.particle(98, dx * k * 0.4, 0.6, dz * k * 0.4, 0.8, 2) end
      m.hitstop(6); m.se(343)
    end
    if t >= 4 and m.connected() and m.skill_keys() then C.phase = 'swing' return end
    if t >= 30 then C.phase, C.seg = 'swing', 0; m.done() end
    return
  end
  if C.phase == 'charge' then
    C.charge = C.charge + 1
    if C.charge % 8 == 1 then m.particle(99, 0, 0.3, 0, 0.6, 2) end
    if C.charge == CHARGE_READY then m.particle(44, 0, 1.5, 0, 1.0, 1); m.se(322) end
    if not m.held(m.A) then
      if C.charge >= CHARGE_READY then C.next = 'thrust'; m.restart() return end
      C.phase, C.seg = 'swing', 0; m.done()
    end
    return
  end
  local S = ARCHE_SEG[C.seg]
  if t == S.hit - 1 and m.crit() then m.crit_flash() end
  if t == S.hit then
    m.se(343)
    m.voice(m.crit() and LOUIE_VOICE.crit or LOUIE_VOICE.attack)
    if S.spin then m.hit(34, { power = S.power }) else m.hit(m.crit() and 84 or 2, { power_mul = S.power }) end
  end
  if t >= 2 and C.seg < #ARCHE_SEG and m.pressed(m.A) then C.want = true end   -- buffered from the swing's start
  if t > S.hit then
    if m.connected() and m.skill_keys() then C.seg = 0 return end
    if C.want and t >= S.hit + 5 then C.next = 'combo'; m.restart() return end
    if C.seg == 1 and t == S.hit + 8 and m.held(m.A) and not C.want then C.phase = 'charge'; m.anim('charge', true) return end
  end
  if t >= S.len then C.seg = 0; m.done() end
end
-- Caillou's moves under Sana and Stella (0x497e3a: A held = anim 4 while the charge counts; released under 45 = the
-- staff swing, anim 3, its record at tick 12; at 45 or more = the charged bolt, anim 3, record at tick 20; his skills:
-- anim 4 from tick 1, anim 3 from tick 10, the record at 26).  `poses` = which of the guest's clips each shows.
local function caster_anims(poses)
  return function(state, anim, m)
    if state == 'attack' then
      if anim == 4 then return poses.charge end
      if anim == 3 then return m.charge() >= 45 and poses.release or poses.swing end
    elseif state and state:sub(1, 5) == 'skill' then
      if anim == 4 then return poses.chant end
      if anim == 3 then return poses[state] or poses.release end
    end
  end
end
-- The ice skill (Caillou's second: record 97, a marker that drifts ahead for 70 ticks before the crystal rises where
-- it is): pressing the skill again while the marker is out raises the crystal at once, there, instead of casting
-- another (timer +0x98 → 67: retail's own shards at 68.., the crystal at 70).
local function ice_marker(m)
  for _, r in ipairs(m.records(97)) do
    local t = mod.mem.read_i32(r + 0x98) or 999
    if t >= 4 and t < 66 then return r end
  end
end
local function ice_detonate(m)
  local r = ice_marker(m)
  if not r then return false end
  mod.mem.write_i32(r + 0x98, 67)
  m.se(322)
  return true
end
local function caster_on_skill(k, m)
  if k == 2 and ice_detonate(m) then return false end
end
local function caster_ice(m)            -- the cast itself: retail's, plus the same press while still casting
  m.retail()
  if m.t > 30 and m.pressed(0x400) then ice_detonate(m) end
end
-- Sana (Caillou's slot: his staff, charge and five skills): water and wind.  The staff and her charged shot splash
-- (particle 145, retail's water splash); the charged shot flies as three bolts; skill 1 is her own Wind Cutter (three
-- of Louie's travelling sword waves, fanned) in place of Caillou's fire explosion (whose flames are drawn by his skill
-- code, so remapping its record alone kept the fire).
local SANA_HITS = {
  [4] = { power_mul = 1.1, particle = { 145, 0.5, 10, 0, 0.2, 0 } },
  [82] = { power_mul = 1.2, fan = { 3, 0.3 }, particle = { 145, 0.6, 16, 0, 0.2, 0 } },
}
local CAILLOU_SKILL_VOICE = 'bin/se/04ca/skill/04ca_08a.bin'
local function sana_wind(m)
  local t = m.t
  if t == 1 then m.anim('twirl', true); m.inv(12) end
  if t == 6 then m.particle(145, 0, 0.2, 0, 0.5, 10) end
  if t == 14 then
    m.se(343); m.voice(CAILLOU_SKILL_VOICE)
    m.fan(81, 3, 0.35, { power = 1.4 })
    m.particle(145, 0, 0.2, 0, 0.7, 18)
  end
  if t >= 36 then m.done() end
end

-- ── the adventurers ───────────────────────────────────────────────────────────────────────────────────────────
-- retail anims: kensi (Louie) 0 idle, 1 run, 2 damage, 3 attack ×4, 4 rush, 5 attack; caillou 0, 1, 2, 3 attack ×4,
-- 4 charge; felm (Charme) 0, 1, 2, 3 attack ×3, 4 rush ×2, 5 shadow stitch ×3, 6 block.  The SotES clips: the spec
-- docs/mods/summoners-assets.md §5a (sheet 1 = the sword-drawn / battle sheet).
local GIRLS = {
  arche = { base = 0, ent = 'arche', sheet = 2, scale = 150, title = 'Swordswoman Arche', name = 'Arche', bust = 1,
    profile = { 'Arche', 'A summoner girl from Tonkiness.', 'Fights with a sword; short-tempered.', 'Uses swords, shields and armor.' },
    clips = { idle = { 0, 1, 2, 3 }, run = { 16, 17, 18, 19, 20, 21 }, damage = { 38, 39, hold = true },
              slash1 = { 104, 105, 106, 107, 108 },          -- sword back, raised, cut down into a low lunge
              slash2 = { 160, 161, 162, 163, 164 },          -- from the hip up across to overhead
              slash3 = { 168, 169, 170, 171, 172 },          -- a turn (back to the camera), the sweep, the lunge
              charge = { 146, 147 },                         -- sword drawn far back
              thrust = { 112, 113, 117, 118, 119 },
              somer = { 136, 137, 138, 139, 140, 141, 142 }, -- the somersault slash (Louie's jumping spin)
              wave = { 104, 105, 106, 107 } },
    map = { [0] = 'idle', 'run', 'damage', 'slash1', 'thrust', 'slash2' },
    extra = { [8] = { anim = 'slash1', dur = { 2, 1, 5, 5, 8 } }, [9] = { anim = 'slash2', dur = { 1, 2, 4, 5, 8 } },
              [10] = { anim = 'slash3', dur = { 2, 2, 1, 6, 8 } }, [11] = { anim = 'charge', dur = 5, loop = true },
              [12] = { anim = 'thrust', dur = { 1, 2, 3, 3, 8 } }, [13] = { anim = 'somer', dur = { 4, 3, 3, 3, 3, 3, 8 } },
              [14] = { anim = 'wave', dur = { 6, 5, 6, 8 } } },
    moves = { attack = arche_attack }, anims = { skill1 = { [3] = 'somer' }, skill2 = { [3] = 'wave' } },
    stats = { lv1 = { hp = 22, sp = 12, at = 11, df = 9, mt = 5, mf = 5 }, lv100 = { hp = 470, sp = 120, at = 98, df = 90, mt = 55, mf = 70 } },
    fee = { base = 60, per = 100 } },
  sana = { base = 2, ent = 'sana', sheet = 1, scale = 150, title = 'Mage Sana', name = 'Sana', bust = 1,
    profile = { 'Sana', 'A gentle summoner of water and wind.', 'Strong magic, weak in a brawl.', 'Uses staves, robes and charms.' },
    clips = { idle = { 0, 1, 2, 3 }, run = { 16, 17, 18, 19, 20, 21 }, damage = { 38, 39, hold = true },
              attack = { 64, 65, 66, 67 }, cast = { 120, 121, 122, 123 },
              staff = { 65, 66, 68, 69, 70, 71 },            -- staff over the head, down, a low strike
              book = { 80, 81, 82, 83, 84 },                 -- reading the spell
              point = { 72, 73, 74, 75, 76 },                -- staff over the shoulder, the hand points
              poke = { 85, 86, 77, 78 },                     -- a staff thrust
              twirl = { 88, 89, 90, 91, 92 },                -- the staff swung level overhead
              pray = { 132, 133, 134, 135 } },
    map = { [0] = 'idle', 'run', 'damage', 'attack', 'cast' },
    extra = { [8] = { anim = 'staff', dur = { 4, 4, 3, 3, 4, 8 } }, [9] = { anim = 'book', dur = 6, loop = true },
              [10] = { anim = 'point', dur = { 5, 6, 5, 4, 8 } }, [11] = { anim = 'poke', dur = { 6, 8, 5, 8 } },
              [12] = { anim = 'twirl', dur = { 4, 4, 3, 3, 8 } }, [13] = { anim = 'pray', dur = { 5, 6, 6, 8 } } },
    hits = SANA_HITS, moves = { skill1 = sana_wind, skill2 = caster_ice }, on_skill = caster_on_skill,
    anims = caster_anims({ swing = 'staff', charge = 'book', release = 'point', chant = 'book', skill2 = 'point',
                           skill3 = 'poke', skill4 = 'pray', skill5 = 'twirl' }),
    stats = { lv1 = { hp = 12, sp = 55, at = 5, df = 6, mt = 13, mf = 15 }, lv100 = { hp = 200, sp = 720, at = 50, df = 66, mt = 104, mf = 98 } },
    fee = { base = 220, per = 100 } },
  stella = { base = 1, ent = 'stella', sheet = 1, scale = 150, title = 'Sorceress Stella', name = 'Stella', bust = 1,
    profile = { 'Stella', 'A proud young sorceress.', 'Quick on her feet, sharp spells.', 'Uses daggers, robes and charms.' },
    clips = { idle = { 0, 1, 2, 3, 4 }, run = { 16, 17, 18, 19, 20, 21 }, damage = { 38, 39, hold = true },
              attack = { 104, 105, 106, 107 }, focus0 = { 144, 145, 146 }, block = { 31 },
              dagger = { 104, 105, 106, 107, 108 },          -- a step, a turn, the dagger out, the cut
              focus = { 144, 145, 146, 145 },                -- eyes shut, hair lifting: gathering the spell
              throw = { 64, 65, 66, 67 },                    -- the arm swung up and out
              book = { 80, 81, 82, 83, 84 },                 -- reading the spell
              flourish = { 72, 73, 74, 75, 76 },             -- arms wide, a turn
              strike = { 96, 97, 98, 99, 100, 101 },         -- the hand raised, brought down, the burst
              push = { 68, 69, 70, 71 },                     -- both hands thrown forward
              twirl = { 147, 148, 149, 150, 151, 152, 153 },
              proud = { 120, 121, 122, 123 } },              -- the hair flip
    -- on Caillou's moveset (chr 28: 0 idle, 1 run, 2 damage, 3 staff swing, 4 charge; 6 = the guard, keyed by her slot)
    moveset = 2, map = { [0] = 'idle', 'run', 'damage', 'attack', 'focus0' },
    extra = { [6] = { anim = 'block', dur = 20 },
              [8] = { anim = 'dagger', dur = { 5, 5, 5, 6, 8 } }, [9] = { anim = 'focus', dur = 7, loop = true },
              [10] = { anim = 'throw', dur = { 8, 8, 4, 8 } }, [11] = { anim = 'book', dur = 5, loop = true },
              [12] = { anim = 'flourish', dur = { 4, 4, 5, 5, 8 } }, [13] = { anim = 'strike', dur = { 4, 4, 4, 4, 5, 8 } },
              [14] = { anim = 'push', dur = { 6, 10, 6, 8 } }, [15] = { anim = 'twirl', dur = { 3, 3, 3, 3, 3, 3, 8 } },
              [16] = { anim = 'proud', dur = { 5, 5, 5, 8 } } },
    moves = { skill2 = caster_ice }, on_skill = caster_on_skill,
    anims = caster_anims({ swing = 'dagger', charge = 'focus', release = 'throw', chant = 'book', skill1 = 'flourish',
                           skill2 = 'strike', skill3 = 'push', skill4 = 'twirl', skill5 = 'proud' }),
    stats = { lv1 = { hp = 15, sp = 18, at = 8, df = 7, mt = 10, mf = 11 }, lv100 = { hp = 330, sp = 260, at = 85, df = 80, mt = 75, mf = 82 } },
    fee = { base = 110, per = 100 } },
}
-- voices (loader 1.22 adventurers voices): retail's combat clips of the base (openrecet probes/mod-loader-s21-
-- adventurer-voices.md) → a role → the guest's SotES combat clips (setup: manifest voices[who][role] = {files}).
-- A role the guest has no clip for falls back (crit → attack, charge → skill, boss → start); Recette's call of the
-- base's name when the party falls ("Louie!") gets a silent clip.
local function se(dir, names) local t = {} for n in names:gmatch('%S+') do t[#t + 1] = 'bin/se/' .. dir .. n .. '.bin' end return t end
local VOICE_ROLES = {
  [0] = { attack = se('02li/action/02li_', '01 02 03'), crit = se('02li/action/02li_', '04 05a 05b'),
          skill = se('02li/action/02li_', '06 07'), hurt = se('02li/action/02li_', '10 11a 11b 11c'),
          start = se('02li/action/02li_', '08a 08b'), boss = se('02li/action/02li_', '09'),
          silent = se('00re/action/00re_', 'btl11') },
  [1] = { attack = se('03sy/action/03sy_', '01a 01b 02a 02b 03a 03b 04a 04b'), crit = se('03sy/action/03sy_', '06a 06b'),
          skill = se('03sy/action/03sy_', '05a 05b 07a 07b'), hurt = se('03sy/action/03sy_', '09a 09b 10a 10b'),
          start = se('03sy/action/03sy_', '08a 08b'), boss = se('03sy/action/03sy_', '13a 13b'),
          silent = se('00re/action/00re_', 'btl12') },
  [2] = { attack = se('04ca/action/04ca_', '01a 01b 02b 02d'), crit = se('04ca/action/04ca_', '04a 04b 05a 05c 06a'),
          charge = se('04ca/action/04ca_', '03a 03b 07c'), skill = se('04ca/skill/04ca_', '08a 09a 09c 10a 10d'),
          hurt = se('04ca/damage/04ca_', '14a 15a 15b 16a 16b'), start = se('04ca/start/04ca_', '11a 11d 12a 12d'),
          boss = se('04ca/start/04ca_', '13a 13e'), silent = se('00re/action/00re_', 'btl13') },
}
local FALLBACK = { crit = 'attack', charge = 'skill', boss = 'start', start = 'attack', skill = 'attack' }
local function voices(who, base)
  local V = M.voices and M.voices[who]
  local R = VOICE_ROLES[base]
  if not V or not R then return nil end
  local out, n = {}, 0
  for role, paths in pairs(R) do
    local files
    if role == 'silent' then files = M.voices.silent and { DATA .. M.voices.silent:gsub('/', '\\') }
    else
      local r = role
      while r and not (V[r] and #V[r] > 0) do r = FALLBACK[r] end
      if r then files = {} for i, f in ipairs(V[r]) do files[i] = DATA .. f:gsub('/', '\\') end end
    end
    if files then for _, p in ipairs(paths) do out[p] = files; n = n + 1 end end
  end
  return n > 0 and out or nil
end

local added = {}
for who, g in pairs(GIRLS) do
  if M.entities[g.ent] then
    local def = sprite(who, g.ent, g.clips, { scale = g.scale, map = g.map, sheet = g.sheet, extra = g.extra })
    step(0.1 + 0.1 * #added, 'Guests: ' .. g.name)
    local vo = voices(who, g.base)
    if g.moveset then                     -- the donor's action code plays the donor's clips too
      for k, f in pairs(voices(who, g.moveset) or {}) do vo = vo or {}; vo[k] = vo[k] or f end
    end
    local def_ = { id = who, base = g.base, name = g.name, title = g.title, profile = g.profile,
                   portrait = standee(who, g.bust), sprite = def, stats = g.stats, fee = g.fee,
                   textures = { ['bmp/hpmp_base.tga'] = hud_face(who, g.base, g.bust, g.moveset) },
                   voices = vo, moveset = g.moveset, moves = g.moves, hits = g.hits, anims = g.anims, on_skill = g.on_skill }
    local ok, err = true, nil
    if A then ok, err = A.add(def_) end
    if ok then added[#added + 1] = who else log('summoners: ' .. who .. ': ' .. tostring(err)) end
  end
end
log('summoners: adventurers ' .. table.concat(added, ', '))

-- ── Tonkiness Catacombs: Jade Way 1F–5F ──────────────────────────────────────────────────────────────────────
-- Retail enemy types (enemy.txt order) and the SotES monsters drawn for them; each keeps retail's AI.
--   0 / 1 slimes → Green / Purple Slime, 6 / 7 bats → Huge Bat / Vile Bat, 50 / 51 skeletons → Skeletal Soldier
--   (retail's skeletons rise again; SotES' rise from their bones), 52 / 53 ghosts → Ghost, 15 pumpkin → Myconid,
--   55 pumpkin ghost (the boss: floats, calls ghosts) → the Master Ghost.
local MONSTERS = {
  [0] = { ent = 'slime', scale = 130, clips = { idle = { 0, 1, 2, 1 }, attack = { 4, 5, 6, 7 }, damage = { 2, hold = true } },
          map = { [0] = 'idle', 'idle', 'damage', 'idle', 'attack' } },
  [6] = { ent = 'bat', scale = 120, clips = { idle = { 0, 1, 2, 1 }, attack = { 5, 6 }, damage = { 2 } },
          map = { [0] = 'idle', 'idle', 'damage', 'attack' } },
  [50] = { ent = 'skeleton', scale = 80, clips = { idle = { 0, 1, 2 }, walk = { 8, 9, 10, 11, 12, 13 }, attack = { 16, 20, 21, 22 },
          damage = { 0, hold = true }, rise = { 32, 33, 34, 35 } },
          map = { [0] = 'idle', 'walk', 'damage', 'attack', 'rise', 'rise', 'attack' } },
  [52] = { ent = 'ghost', scale = 110, clips = { idle = { 0, 1, 2 }, attack = { 8, 9, 9 }, damage = { 7, hold = true } },
          map = { [0] = 'idle', 'idle', 'damage', 'attack' } },
  [15] = { ent = 'myconid', scale = 120, clips = { idle = { 0, 1, 2 }, walk = { 4, 5, 6, 7 }, attack = { 12, 13, 14 }, damage = { 0 } },
          map = { [0] = 'idle', 'walk', 'damage', 'attack' } },
  [55] = { ent = 'masterghost', scale = 105, clips = { idle = { 0, 1, 2 }, rush = { 8, 9 }, cast = { 6, 5 }, damage = { 4, hold = true } },
          map = { [0] = 'idle', 'idle', 'damage', 'cast' } },
}
MONSTERS[1] = MONSTERS[0]; MONSTERS[7] = MONSTERS[6]; MONSTERS[51] = MONSTERS[50]; MONSTERS[53] = MONSTERS[52]
local skins = {}
for t, mo in pairs(MONSTERS) do
  step(0.5, 'Monsters')
  if M.entities[mo.ent] then
    local def = sprite('m_' .. mo.ent, mo.ent, mo.clips, { scale = mo.scale, map = mo.map })
    if def then skins[t] = def end
  end
end
-- the dungeon's name where retail draws it from pictures: the HUD label (bmp/item_win.tga, Jade Way's 180×40 cell at
-- (448, 560); ~90 px before the floor digits), the entry banner (bmp/title/dungeon_title2.tga) and the 5F boss's name
-- plate (bmp/title/bossname_kingslim.tga: the plate belongs to the floor, Jade Way 5F's crown slime, not to the boss).  Made once from the user's files + text rendered by mod.image.text.
local function cached(name, make)
  local out = CACHE .. name
  if fs.read(out .. '.v') == tostring(CACHE_VERSION) and fs.exists(out) then return out end
  local img = make()
  if not img then return nil end
  fs.write(out, img:tga())
  fs.write(out .. '.v', tostring(CACHE_VERSION))
  return out
end
local function centre(dst, src, cx, cy) dst:blit(src, 0, 0, src.w, src.h, math.floor(cx - src.w / 2), math.floor(cy - src.h / 2), false) end
local TITLE_FONT, PLATE_FONT = 'Trebuchet MS', 'Georgia'
local function hud_label()
  return cached('item_win.tga', function()
    local raw = mod.assets.extract('bmp/item_win.tga')
    local img = raw and image.decode(raw)
    if not img then return nil end
    for y = 560, 599 do for x = 448, 627 do img:set(x, y, 0, 0, 0, 0) end end
    local t = image.text('Catacombs', { font = TITLE_FONT, size = 17, bold = true, color = 0xffffffff,
                                                  glow = 0x90000000, glow_px = 3, pad = 1 })
    if t then img:blit(t, 0, 0, math.min(t.w, 180), math.min(t.h, 40), 450, 560 + math.floor((40 - t.h) / 2), false) end
    return img
  end)
end
local function banner()
  return cached('dungeon_title2.tga', function()
    local img = image.new(1024, 256)
    local a = image.text('Tonkiness', { font = TITLE_FONT, size = 40, bold = true, color = 0xfff4ecff, outline = 0xff3a1a5a,
                                         outline_px = 2, glow = 0xc0b070ff, glow_px = 8 })
    local b = image.text('Catacombs', { font = TITLE_FONT, size = 40, bold = true, color = 0xfff4ecff, outline = 0xff3a1a5a,
                                         outline_px = 2, glow = 0xc0b070ff, glow_px = 8 })
    if not a or not b then return nil end
    centre(img, a, 290, 92)
    for x = 66, 576 do img:set(x, 119, 200, 170, 255, 255); img:set(x, 120, 120, 80, 200, 160) end
    centre(img, b, 320, 150)
    return img
  end)
end
local function boss_plate()
  return cached('bossname_kingslim.tga', function()
    local img = image.new(512, 128)
    local n = image.text('MASTER GHOST', { font = PLATE_FONT, size = 30, bold = true, color = 0xffffffff, glow = 0xa0000000, glow_px = 3 })
    local t = image.text('~ Lord of the Catacombs ~', { font = PLATE_FONT, size = 15, color = 0xffffffff, glow = 0xa0000000, glow_px = 2 })
    if not n or not t then return nil end
    centre(img, n, 256, 52)
    for x = 112, 400 do img:set(x, 74, 255, 255, 255, 255) end
    centre(img, t, 256, 90)
    return img
  end)
end

-- Jade Way's forest → catacomb stone (xfile/mori_dun: the stage's mesh textures, 256×256 unless said): each made once
-- from a SotES tile sheet (manifest tiles: crop rects) or from retail's own picture, recoloured.
local function tile_sheet(res) local t = M.tiles[res] or M.tiles[tostring(res)] return t and sheet(t.file), t end
local function rect(t, kind, i) local r = t and t.rects and t.rects[kind] and t.rects[kind][i or 1]
  return r and { r.x or r[1], r.y or r[2], r.w or r[3], r.h or r[4] } or nil end
local function tiled(src, r, W, H, dark)
  local out = image.new(W, H)
  local piece = src:crop(r[1], r[2], r[3], r[4])
  for y = 0, H - 1, r[4] do for x = 0, W - 1, r[3] do out:blit(piece, 0, 0, r[3], r[4], x, y, false) end end
  if dark then
    for i = 0, W * H - 1 do
      local o = 4 * i
      out.px[o] = math.floor(out.px[o] * dark[1]); out.px[o + 1] = math.floor(out.px[o + 1] * dark[2])
      out.px[o + 2] = math.floor(out.px[o + 2] * dark[3]); out.px[o + 3] = 255
    end
  end
  return out
end
local function withered(path)       -- retail's own picture, desaturated, darkened, a violet cast
  local raw = mod.assets.extract(path)
  local img = raw and image.decode(raw)
  if not img then return nil end
  for i = 0, img.w * img.h - 1 do
    local o = 4 * i
    local r, g, b = img.px[o], img.px[o + 1], img.px[o + 2]
    if not (r == 0 and g == 255 and b == 0) then          -- keep retail's green key
      local l = 0.3 * r + 0.55 * g + 0.15 * b
      img.px[o], img.px[o + 1], img.px[o + 2] = math.floor(l * 0.55 + 18), math.floor(l * 0.5 + 8), math.floor(l * 0.62 + 26)
    end
  end
  return img
end
local function stage_textures()
  local T = {}
  local function put(path, name, make) local f = cached(name, make) if f then T[path] = f end end
  local brick, tb = tile_sheet(1052)
  local cata, tc = tile_sheet(1973)
  local rock, tr = tile_sheet(1045)
  local ruin, tu = tile_sheet(1636)
  if brick and rect(tb, 'wall') then   -- 1973's floor crop has holes between its pieces: 1052's solid brick block instead
    put('xfile/mori_dun/mori_tuchi.bmp', 'st_floor.tga', function() return tiled(brick, rect(tb, 'wall'), 256, 256, { 0.85, 0.83, 0.9 }) end)
  end
  if rock and rect(tr, 'wall') then
    put('xfile/mori_dun/kusa_floor2.bmp', 'st_ground.tga', function() return tiled(rock, rect(tr, 'wall'), 256, 256, { 0.55, 0.52, 0.62 }) end)
    put('xfile/mori_dun/kusa_floor.bmp', 'st_ground_s.tga', function() return tiled(rock, rect(tr, 'wall'), 128, 128, { 0.55, 0.52, 0.62 }) end)
  end
  if ruin and rect(tu, 'wall') then
    put('xfile/mori_dun/mori_gake01.bmp', 'st_cliff.tga', function()
      local r = rect(tu, 'wall')
      local out = image.new(256, 256)
      local w = ruin:crop(r[1], r[2], math.min(r[3], 256), r[4])
      for y = 0, 255, r[4] do out:blit(w, 0, 0, w.w, w.h, 0, y, false) end
      return out
    end)
  end
  local bg = M.backgrounds[1972] or M.backgrounds['1972']
  if bg then put('xfile/mori_dun/bg_mori.bmp', 'st_sky.tga', function() local b = sheet(bg.file) return b and b:scale(256, 256) end) end
  put('xfile/mori_dun/mori_fuchi.tga', 'st_edge.tga', function() return image.new(256, 64) end)
  for _, n in ipairs({ 'mori_tree01.bmp', 'mori_tree02.bmp', 'w_kusa03_s.bmp', 'w_n_kusa04_s.bmp', 'w_n_mori_reaf01.bmp',
                       'kusa_01.bmp', 'kusa_02.bmp', 'tree_01.bmp', 'tree_02.bmp' }) do
    put('xfile/mori_dun/' .. n, 'st_' .. n:gsub('%.bmp$', '') .. '.tga', function() return withered('xfile/mori_dun/' .. n) end)
  end
  return T
end

-- music: SotES' battle themes as WAV (Media Foundation, once; where the system has no WMA decoder — e.g. Proton — the
-- Catacombs keep Recettear's own music).  Retail tracks: 4 = the Jade Way's field theme, 6 = the boss theme.
local function music()
  local out = {}
  for track, res in pairs({ [4] = 1000, [6] = 1001 }) do
    local b = M.bgm and (M.bgm[res] or M.bgm[tostring(res)])
    if b and mod.media then
      local wav = DATA .. b.file:gsub('%.wma$', '.wav'):gsub('/', '\\')
      if not fs.exists(wav) then
        local ok, err = mod.media.to_wav(DATA .. b.file:gsub('/', '\\'), wav)
        if not ok then log('summoners: music ' .. res .. ': ' .. tostring(err)) end
      end
      if fs.exists(wav) then out[track] = wav end
    end
  end
  return out
end

local function item(name) local ids = mod.game.items.find('^' .. name .. '$') return ids and ids[1] or -1 end
local function catacombs()
  local ghost, bone, liver = item('Ghost Tear'), item('Poison Crystal'), item('Slime Liver')
  return {
    id = 'catacombs', base = 1, name = 'Tonkiness Catacombs', floors = 5,
    sections = {
      { lo = 0, hi = 0, enemies = { { 0, 0, 1 }, { 1, 0, 1 }, { 6, 0, 1 } } },
      { lo = 1, hi = 1, enemies = { { 0, 0, 1 }, { 6, 0, 1 }, { 7, 0, 1 }, { 50, 0, 1 } } },
      { lo = 2, hi = 2, enemies = { { 6, 0, 1 }, { 50, 0, 1 }, { 52, 0, 1 }, { 15, 0, 1 } } },
      { lo = 3, hi = 3, enemies = { { 50, 0, 1 }, { 51, 0, 1 }, { 52, 0, 1 }, { 53, 0, 1 } },
        drops = { { bone, -1, -1 }, { bone, -1, -1 }, { ghost, -1, -1 }, { ghost, -1, -1 } } },
      -- the boss first (the generic boss floor spawns line 1), then every type it summons: the floor loads the sheets
      -- of the types its list names (a summoned type without its sheet = retail's divide by zero in the leaf 0x45a56f)
      { lo = 4, hi = 4, enemies = { { 55, 0, 1 }, { 53, 0, 1 }, { 52, 0, 1 }, { 15, 0, 1 } }, drops = { { liver, ghost, -1 } } },
    },
    stats = { [55] = { hp = 120, exp = 60, at = 24, df = 12 }, [50] = { hp = 14, exp = 6 }, [51] = { hp = 18, exp = 8 },
              [52] = { hp = 12, exp = 6 }, [53] = { hp = 12, exp = 6 } },
    skins = skins,
    bgm = music(),
    textures = (function()
      local T = stage_textures()
      T['bmp/item_win.tga'], T['bmp/title/dungeon_title2.tga'] = hud_label(), banner()
      T['bmp/title/bossname_kingslim.tga'] = boss_plate()
      return T
    end)(),
  }
end
-- the Summoners' Camp (camp.lua): a place on the town map with the girls' scenes
do
  local chunk, err = loadfile(mod.dir .. 'camp.lua')
  if not chunk then log('summoners: camp: ' .. tostring(err))
  else
    setfenv(chunk, getfenv(1))
    if PREBUILD then step(0.65, "The Summoners' Camp") end
    local ok, e = pcall(chunk, { M = M, sheet = sheet, bust = bust, cut_panel = cut_panel, cached = cached, image = image,
                                 fs = fs, log = log, PREBUILD = PREBUILD })
    if not ok then log('summoners: camp: ' .. tostring(e)) end
  end
end
if PREBUILD then                      -- the Catacombs' pictures and music (item ids / tables need the game: at start)
  step(0.7, 'The Tonkiness Catacombs')
  for _, f in ipairs({ hud_label, banner, boss_plate, stage_textures }) do pcall(f) end
  step(0.9, 'Music')
  pcall(music)
  return true
end
local cat_added = false
local function add_catacombs()
  if cat_added or (mod.mem.read_u8(0x438ce88) or 0) == 0 then return end   -- after retail parsed its tables
  local ok, err = D.add(catacombs())
  cat_added = true
  log('summoners: Tonkiness Catacombs ' .. (ok and 'added' or tostring(err)))
end
mod.on_tick(add_catacombs)

-- ── guild hints: which rows / dungeons have a guest, and the key that shows it ─────────────────────────────────
local N = mod.ui.native
local mem = mod.mem
local NAMES = { [0] = 'Louie', 'Charme', 'Caillou', 'Tielle', 'Elan', 'Nagi', 'Griff', 'Arma' }
N.on_draw(function()
  if mem.read_i32(0x438b1c0) ~= 11 then return end
  if (mem.read_i32(0x6a49b5c) or 0) ~= 0 then                    -- the adventurer list
    local row, top = mem.read_i32(0x5c5a9c) or 0, mem.read_i32(0x6a49b64) or 0
    local base = A.guild_row()
    if base and #A.variants(base) > 0 then
      local cur, shown = A.selected(base), NAMES[base]
      for _, v in ipairs(A.variants(base)) do if v.id == cur then shown = v.name end end
      local label = '< ' .. shown .. ' >'
      local y = 116 + 43 * (row - top) + 20
      N.text(612, y, label, 0xfffff0c0, 0.62, 'r')
    end
    N.text(470, 318, 'Left / Right: guests from Fortune Summoners', 0xffffffff, 0.5, 'c')
  elseif (mem.read_i32(0x6a49b48) or 0) ~= 0 and (mem.read_i32(0x6a49b4c) or 0) == 0 then   -- the dungeon map
    if D.guild_cursor() == 1 and cat_added then
      -- right over Jade Way's marker (retail's table 0x5c5ab4: the marker's 128×128 quad at (x + 32, y + 24); the
      -- trees fill its middle, top ≈ y + 24 + 25), on a dark tag with a notch pointing down at the trees
      local mx, my = (mem.read_f32(0x5c5abc) or 112) + 32 + 64, (mem.read_f32(0x5c5ac0) or 179) + 24 + 22
      local s = D.selected(1) and 'Up: back to Jade Way' or 'Up: the Tonkiness Catacombs'
      local w = (N.measure(s, 0.55) or 180) + 16
      local x0, y0 = math.floor(mx - w / 2), my - 26
      N.fill(x0, y0, w, 18, 0xc0201028)
      for k = 0, 4 do N.fill(mx - 5 + k, y0 + 18 + k, 10 - 2 * k, 1, 0xc0201028) end
      N.text(mx, y0 + 2, s, 0xfffff0c0, 0.55, 'c')
    end
  end
end, 'adventurers')

return { manifest = M, girls = GIRLS, monsters = MONSTERS }
