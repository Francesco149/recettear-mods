-- summoners/setup.lua — the one-time setup step (the loader asks the user before it runs; MOD-FORMAT "First-time
-- setup").  Finds the user's own Fortune Summoners (old EN, Steam 203510, or the Special Edition, 1381770), reads the
-- art the mod needs straight out of its files and writes it, decoded, to mod.data_dir.  Nothing of SotES ships with
-- the mod; nothing is sent anywhere.
--
-- A LuaJIT port of tools/summoners/extract.py (spec: docs/mods/summoners-assets.md in recettear-mods):
--   PE files parsed by hand (no LoadLibrary): resource tree type "DATA" -> id -> first language; the exe's .rdata
--   for the animation clips and palette-variant tables.  SteamStub only encrypts .text, so the packed Steam exes work.
--   Sheets: the Lizsoft container (self-rebasing header, a bottom-up DIB, 8-bit palette or 24-bit).
--   Keys: 8-bit = palette INDEX 0 transparent; 24-bit = 0xFF00FF; backgrounds opaque.
--
-- Output (mod.data_dir): manifest.lua (`return {...}`, data only) + 32-bit TGAs (top-down, alpha) + the raw WMA BGM.
-- The tables (ids, cells, mirrors, boxes, clip VAs per edition) come from tables.lua, generated from extract.py.
local ffi = require('ffi')
local fs = mod.fs
local floor, min, max = math.floor, math.min, math.max
local progress = mod.setup.progress
local OUT = mod.data_dir
local T = dofile(mod.dir .. 'tables.lua')

-- ── find the install ─────────────────────────────────────────────────────────────────────────────────────────────
local function slash(d) return d:match('[\\/]$') and d or d .. '\\' end
local function source_dir()
  local cfg = mod.config and mod.config.get('sotes_dir')
  if type(cfg) == 'string' and cfg ~= '' then return slash(cfg), 'the sotes_dir setting' end
  local s = mod.setup.source
  if s and s.dir and s.dir ~= '' then return slash(s.dir), s.appid and ('Steam app ' .. s.appid) or 'the loader' end
  for _, a in ipairs { { 1381770, 'sotes' }, { 203510, 'Fortune Summoners' } } do
    local app = mod.steam.app(a[1], { dir = a[2], marker = 'sotesd.dll' })
    if app then return slash(app.dir), 'Steam app ' .. a[1] end
  end
  error('Fortune Summoners was not found. Install it through Steam, or set the mod\'s sotes_dir setting to its ' ..
        'folder (rml_mods.cfg: summoners.sotes_dir = C:\\...\\Fortune Summoners).', 0)
end
-- a real (non-empty) file in the folder (OpenSummoners' staging keeps the DLLs in rhost-assets\)
local function find_file(dir, names)
  for _, sub in ipairs { '', 'rhost-assets\\' } do
    for _, n in ipairs(names) do
      local p = dir .. sub .. n
      local sz = fs.size(p)
      if sz and sz > 0 then return p end
    end
  end
end

-- ── PE files (read on demand: sotesd.dll is 160 MB, only the blobs used are read) ───────────────────────────────
local function u16(s, o) local a, b = s:byte(o + 1, o + 2) return a + b * 256 end
local function u32(s, o) local a, b, c, d = s:byte(o + 1, o + 4) return a + b * 256 + c * 65536 + d * 16777216 end
local PE = {}
PE.__index = PE
function PE:raw(off, len)
  self.f:seek('set', off)
  local d = self.f:read(len)
  if not d or #d < len then error(self.name .. ': truncated at ' .. off, 0) end
  return d
end
function PE:win(off, len)                                    -- small reads through a 256 KiB window
  local wo, w = self.wo, self.wbuf
  if not w or off < wo or off + len > wo + #w then
    local n = max(len, 262144)
    self.f:seek('set', off)
    w = self.f:read(n) or ''
    self.wo, self.wbuf, wo = off, w, off
    if #w < len then error(self.name .. ': truncated at ' .. off, 0) end
  end
  return w:sub(off - wo + 1, off - wo + len)
end
function PE:off(rva)
  for _, s in ipairs(self.secs) do
    if rva >= s.va and rva < s.va + max(s.vs, s.rs) then return rva - s.va + s.raw end
  end
  error(('%s: rva 0x%x outside every section'):format(self.name, rva), 0)
end
function PE:va_bytes(va, n) return self:raw(self:off(va - self.image_base), n) end
function PE:resource(id)
  local r = self.res[id]
  if not r then return nil end
  return self:raw(self:off(r[1]), r[2])
end
function PE:wave(id)                                          -- a "WAVE" resource (RIFF bytes) | nil
  local r = self.waves[id]
  if not r then return nil end
  return self:raw(self:off(r[1]), r[2])
end
function PE:close() if self.f then self.f:close() self.f = nil end end
local function open_pe(path)
  local f, err = io.open(path, 'rb')
  if not f then error('cannot open ' .. path .. ': ' .. tostring(err), 0) end
  local self = setmetatable({ f = f, name = path:match('[^\\/]+$'), secs = {}, res = {}, waves = {} }, PE)
  local h = self:raw(0, 64)
  local e = u32(h, 0x3c)
  h = self:raw(0, e + 24 + 240 + 40 * 96)                     -- NT headers + a generous section table
  if h:sub(e + 1, e + 4) ~= 'PE\0\0' then error(path .. ' is not a PE file', 0) end
  local nsec, optsz = u16(h, e + 6), u16(h, e + 20)
  local opt = e + 24
  self.image_base = u32(h, opt + 28)
  local rsrc_rva = u32(h, opt + 96 + 2 * 8)
  for i = 0, nsec - 1 do
    local o = opt + optsz + 40 * i
    local s = { name = h:sub(o + 1, o + 8):gsub('%z+$', ''), vs = u32(h, o + 8), va = u32(h, o + 12),
                rs = u32(h, o + 16), raw = u32(h, o + 20) }
    self.secs[#self.secs + 1] = s
    self.secs[s.name] = s
  end
  if rsrc_rva ~= 0 then                                       -- type "DATA" -> integer id -> first language
    local base = self:off(rsrc_rva)
    local function entries(o)
      local d = self:win(o, 16)
      local n = u16(d, 12) + u16(d, 14)
      local t, ents = self:win(o + 16, 8 * n), {}
      for i = 0, n - 1 do
        local nm, tg = u32(t, 8 * i), u32(t, 8 * i + 4)
        if nm >= 0x80000000 then
          local so = base + nm - 0x80000000
          local len = u16(self:win(so, 2), 0)
          local w = self:win(so + 2, 2 * len)
          nm = w:gsub('(.)%z', '%1')                          -- UTF-16LE, ASCII names
        end
        ents[#ents + 1] = { nm, tg % 0x80000000 }
      end
      return ents
    end
    for _, te in ipairs(entries(base)) do
      if te[1] == 'DATA' or te[1] == 'WAVE' then
        local into = te[1] == 'DATA' and self.res or self.waves
        for _, ne in ipairs(entries(base + te[2])) do
          local le = entries(base + ne[2])[1]
          if le and type(ne[1]) == 'number' then
            local d = self:win(base + le[2], 8)
            into[ne[1]] = { u32(d, 0), u32(d, 4) }
          end
        end
      end
    end
  end
  self.wbuf = nil
  return self
end

-- ── the sheet container (engine 0x5b7c10 / 0x5b7800) ─────────────────────────────────────────────────────────────
local P8, PI32, PI16 = ffi.typeof('const uint8_t *'), ffi.typeof('const int32_t *'), ffi.typeof('const int16_t *')
local function sheet_header(b)
  if not b or #b < 0x458 then return nil end
  local p = ffi.cast(P8, b)
  local function i32(o) if o < 0 or o + 4 > #b then return nil end return ffi.cast(PI32, p + o)[0] end
  local base = i32(0x448)
  if i32(0x438) - base ~= 0x2711 then return nil end
  local po = i32(0x450) - base
  if po < 0 or po > 0x80 then return nil end
  local bpp = bit.band(ffi.cast(PI16, p + 0x430)[0] - base, 0xffff)
  local hi, wi = i32(0x18) - base, i32(0x440) - base
  local hv, wv = i32(0x420 + 4 * hi), i32(4 + 4 * wi)
  if not hv or not wv then return nil end
  local w, h = wv - base, hv - base
  if (bpp ~= 8 and bpp ~= 24) or w <= 0 or w > 8192 or h <= 0 or h > 16384 then return nil end
  return w, h, bpp, 0x458 + po
end

-- blob -> image {w, h, px = uint32 BGRA (a TGA's pixel order), rows top-down}.  key: 'auto' (8-bit: index 0;
-- 24-bit: magenta) | 'none' (opaque).  swap: a 520-byte palette-variant table (engine 0x417bc0).  keep_h: only the top
-- keep_h rows.  Transparent pixels are 0,0,0,0 (the prototype keeps their colour under alpha 0).
-- The loader runs Lua with the JIT off: the loops here are kept to one table / pointer op per pixel.
local PU32 = ffi.typeof('const uint32_t *')
local band = bit.band
local function decode(blob, key, swap, keep_h)
  local w, h, bpp, po = sheet_header(blob)
  if not w then return nil end
  local oh = min(h, keep_h or h)
  local stride = band(floor(w * bpp / 8) + 3, bit.bnot(3))
  if #blob < po + stride * h then error('a sheet is truncated', 0) end
  local px = ffi.new('uint32_t[?]', w * oh)
  local src = ffi.cast(P8, blob)
  local keyed = key ~= 'none'
  if bpp == 8 then
    local pal = ffi.new('uint8_t[1024]')
    ffi.copy(pal, src + 0x20, 1024)
    if swap then
      local orig = ffi.new('uint8_t[1024]')
      ffi.copy(orig, pal, 1024)
      for i = 0, 255 do
        local d, s = swap:byte(3 + i), swap:byte(0x103 + i)
        if s == 0 then break end
        ffi.copy(pal + 4 * d, orig + 4 * s, 4)
      end
    end
    local lut = ffi.new('uint32_t[256]')
    for i = 0, 255 do
      lut[i] = (keyed and i == 0) and 0 or (pal[4 * i] + pal[4 * i + 1] * 256 + pal[4 * i + 2] * 65536 + 0xff000000)
    end
    for y = 0, oh - 1 do
      local row, d = src + po + (h - 1 - y) * stride, px + y * w
      for x = 0, w - 1 do d[x] = lut[row[x]] end
    end
  else
    -- four pixels from three little-endian u32s (B0 G0 R0 B1 | G1 R1 B2 G2 | R2 B3 G3 R3); a BGR value + the alpha
    -- is the TGA's BGRA u32.  Rows are 3 * w bytes + padding: the loads never pass the row's own bytes.
    local MAG = keyed and 0xff00ff or -1
    local rshift, lshift = bit.rshift, bit.lshift
    local A = 0xff000000
    local w4 = w - w % 4
    for y = 0, oh - 1 do
      local row, d = src + po + (h - 1 - y) * stride, px + y * w
      local q = ffi.cast(PU32, row)
      local k = 0
      for x = 0, w4 - 1, 4 do
        local a, b, c = q[k], q[k + 1], q[k + 2]
        k = k + 3
        local p0 = band(a, 0xffffff)
        local p1 = rshift(a, 24) + lshift(band(b, 0xffff), 8)
        local p2 = rshift(b, 16) + lshift(band(c, 0xff), 16)
        local p3 = rshift(c, 8)
        d[x] = p0 == MAG and 0 or p0 + A
        d[x + 1] = p1 == MAG and 0 or p1 + A
        d[x + 2] = p2 == MAG and 0 or p2 + A
        d[x + 3] = p3 == MAG and 0 or p3 + A
      end
      for x = w4, w - 1 do
        local v = row[3 * x] + row[3 * x + 1] * 256 + row[3 * x + 2] * 65536
        d[x] = v == MAG and 0 or v + A
      end
    end
  end
  return { w = w, h = oh, px = px }, h
end
-- a 32-bit TGA, top-left origin, 8 alpha bits (what mod.image's img:tga() writes)
local function tga(img)
  local w, h = img.w, img.h
  return string.char(0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, w % 256, floor(w / 256), h % 256, floor(h / 256), 32, 40) ..
    ffi.string(img.px, w * h * 4)
end

-- the opaque box of one cell (the engine's trim, 0x5b6f80), relative to the cell; nil = empty
local function trim(img, cx, cy, cw, ch)
  local px, w = img.px, img.w
  local function row_hit(y, xa, xb, dx)                      -- first opaque x in [xa .. xb] stepping dx, or nil
    local row = px + (cy + y) * w + cx
    for x = xa, xb, dx do if row[x] ~= 0 then return x end end
  end
  local y0, y1
  for y = 0, ch - 1 do if row_hit(y, 0, cw - 1, 1) then y0 = y break end end
  if not y0 then return nil end
  for y = ch - 1, y0, -1 do if row_hit(y, 0, cw - 1, 1) then y1 = y break end end
  local x0, x1 = cw, -1                                       -- each row only scans outside the box found so far
  for y = y0, y1 do
    local a = row_hit(y, 0, min(x0, cw) - 1, 1)
    if a then x0 = a end
    local b = row_hit(y, cw - 1, max(x1, x0 - 1) + 1, -1)
    if b then x1 = b end
  end
  return x0, y0, x1 - x0 + 1, y1 - y0 + 1
end

-- ── animation clips (OpenSummoners src/anim_clip.h: 0x154 bytes in .rdata) ───────────────────────────────────────
local function i16(s, o) local v = u16(s, o) return v >= 32768 and v - 65536 or v end
local function i32(s, o) local v = u32(s, o) return v >= 2147483648 and v - 4294967296 or v end
local function clip_at(exe, va)
  local ok, b = pcall(exe.va_bytes, exe, va, 0x154)
  if not ok then return nil end
  local base, n, dur = i16(b, 0), u16(b, 0x42), u16(b, 0x44)
  if n < 1 or n > 32 or dur < 1 or dur > 1000 then return nil end
  local c = { frames = {}, ticks = dur, loop = i32(b, 0x48) == 0, loop_to = u16(b, 0x152), dx = {}, dy = {},
              offset_mode = i32(b, 0x4c) }
  for k = 0, n - 1 do
    c.frames[k + 1] = base + i16(b, 2 + 2 * k)
    c.dx[k + 1] = floor(i32(b, 0x50 + 4 * k) / 100)            -- 1/100 px -> px (floored, as the prototype)
    c.dy[k + 1] = floor(i32(b, 0xd0 + 4 * k) / 100)
  end
  return c
end

-- ── a Lua literal (data only; sorted keys so the file is stable) ─────────────────────────────────────────────────
local function literal(v, ind)
  ind = ind or ''
  local t = type(v)
  if t == 'number' then
    if v == floor(v) and v > -1e15 and v < 1e15 then return ('%d'):format(v) end
    return ('%.17g'):format(v)
  elseif t == 'string' then return ('%q'):format(v)
  elseif t == 'boolean' then return tostring(v)
  elseif t ~= 'table' then return 'nil' end
  local n, keys = #v, {}
  for i = 1, n do if v[i] == nil then n = 0 break end end   -- holes: every key written out
  for k in pairs(v) do
    if not (type(k) == 'number' and k >= 1 and k <= n and k == floor(k)) then keys[#keys + 1] = k end
  end
  table.sort(keys, function(a, b)
    if type(a) == type(b) then return a < b end
    return type(a) == 'number'
  end)
  local flat = true                                         -- short tables of scalars on one line
  for _, x in pairs(v) do if type(x) == 'table' then flat = false break end end
  local parts = {}
  for i = 1, n do parts[#parts + 1] = literal(v[i], ind .. ' ') end
  for _, k in ipairs(keys) do
    local ks = (type(k) == 'string' and k:match('^[%a_][%w_]*$')) and k or ('[' .. literal(k) .. ']')
    parts[#parts + 1] = ks .. ' = ' .. literal(v[k], ind .. ' ')
  end
  if #parts == 0 then return '{}' end
  if flat then return '{ ' .. table.concat(parts, ', ') .. ' }' end
  return '{\n' .. ind .. ' ' .. table.concat(parts, ',\n' .. ind .. ' ') .. '\n' .. ind .. '}'
end

-- ── run ──────────────────────────────────────────────────────────────────────────────────────────────────────────
local t0 = os.clock()
progress(0, 'Looking for Fortune Summoners...')
local dir, via = source_dir()
mod.log(('setup: Fortune Summoners at %s (%s)'):format(dir, via))

local exe_path = find_file(dir, { 'sotes_en.exe', 'sotes_en.unpacked.exe', 'sotes.exe', 'sotes.unpacked.exe' })
if not exe_path then error('No sotes.exe / sotes_en.exe in ' .. dir, 0) end
local exe = open_pe(exe_path)
local edition
do
  local rd = exe.secs['.rdata']
  for _, e in ipairs(T.editions) do
    if rd and exe.image_base + rd.va == e[1] and rd.vs == e[2] then edition = e[3] end
  end
  if not edition then
    error(('%s is a version of Fortune Summoners this mod does not know (.rdata %s).'):format(exe_path,
      rd and ('0x%x / 0x%x'):format(exe.image_base + rd.va, rd.vs) or 'missing'), 0)
  end
end
local mods = { exe = exe }
for k, n in pairs { d = 'sotesd.dll', den = 'sotesd_en.dll', w = 'sotesw.dll', x2 = 'sotesx_d2.dll', xs = 'sotesx_s.dll' } do
  local p = find_file(dir, { n })
  if p then mods[k] = open_pe(p) end
end
if not mods.d then error('No sotesd.dll in ' .. dir, 0) end
mod.log(('setup: edition %s (%s), modules: sotesd%s%s'):format(edition, exe_path:match('[^\\/]+$'),
  mods.den and ', sotesd_en' or '', mods.w and ', sotesw' or ''))
local function ed_va(va)
  if edition == 'enold' then return va end
  local m = T.edition_va[va]
  return m and m[edition == 'se_en' and 1 or 2]
end

assert(fs.mkdir(OUT))
local man = { edition = edition, setup_version = mod.setup.version, entities = {}, portraits = {}, effects = {},
              tiles = {}, backgrounds = {}, bgm = {} }
local nfiles, nbytes = 0, 0
local function put(rel, data)
  local ok, err = fs.write(OUT .. rel:gsub('/', '\\'), data)
  if not ok then error('cannot write ' .. OUT .. rel .. ': ' .. tostring(err), 0) end
  nfiles, nbytes = nfiles + 1, nbytes + #data
end
local function blob(m, res)
  local pe = mods[m]
  return pe and pe:resource(res)
end

local nport = 0
for _ in pairs(T.portraits) do nport = nport + 1 end
local steps = #T.entities + nport + #T.effects + 7
local step = 0
local function tick(what) step = step + 1 progress(min(0.99, step / steps), what) end

-- entities: sheets cropped to the right-facing half (frames below the mirror offset, + any a clip uses)
for _, E in ipairs(T.entities) do
  tick('Sprites: ' .. E.name)
  local box = E.box
  local anchor = { x = -box.dx + floor(box.w / 200), y = -box.dy + floor(box.h / 100) }
  local e = { name = E.name, group = E.group, anchor = anchor,
              box = { w = box.w / 100, h = box.h / 100, cell_dx = box.dx, cell_dy = box.dy },
              sheets = {}, anims = {}, variants = {} }
  -- clips first: they say which frames each sheet must keep
  local C, common = T.clips[E.clipkey], T.clips.party_common
  local groups = { { 'named', C.named }, { 'skill', {} } }
  for _, va in ipairs(C.skill) do groups[2][2][#groups[2][2] + 1] = { ('skill_%x'):format(va), va } end
  if E.group == 'party' and E.key ~= 'chiffon' then
    local g = { 'common', {} }
    for _, va in ipairs(common.skill) do g[2][#g[2] + 1] = { ('party_%x'):format(va), va } end
    groups[#groups + 1] = g
  end
  local clips, maxf = {}, {}
  for _, g in ipairs(groups) do
    for _, it in ipairs(g[2]) do
      local tva = ed_va(it[2])
      local c = tva and clip_at(exe, tva)
      if c then
        c.group, c.res, c.va, c.enold_va = g[1], E.clipsheet[g[1]] or E.sheets[1].res, tva, it[2]
        clips[it[1]] = c
        for _, f in ipairs(c.frames) do if f >= (maxf[c.res] or -1) then maxf[c.res] = f end end
      end
    end
  end
  local idx_of = {}
  for _, S in ipairs(E.sheets) do
    local cw, ch, mirror = T.res[S.res][1], T.res[S.res][2], T.res[S.res][3] or 0
    local b = blob(S.module, S.res)
    local w, h = sheet_header(b)
    if not w then
      mod.log(('setup: %s: sheet %d missing'):format(E.key, S.res))
    else
      local cols, rows = floor(w / cw), floor(h / ch)
      local limit = cols * rows
      if mirror > 0 then limit = min(limit, max(mirror, (maxf[S.res] or -1) + 1)) end
      local keep_rows = min(rows, floor((limit + cols - 1) / cols))
      local img = decode(b, 'auto', nil, keep_rows * ch)
      local file = ('sprites/%s_%d.tga'):format(E.key, S.res)
      put(file, tga(img))
      local frames = {}
      for i = 0, limit - 1 do
        local x, y = (i % cols) * cw, floor(i / cols) * ch
        local tx, ty, tw, th = trim(img, x, y, cw, ch)
        if tx then frames[i] = { x = x, y = y, w = cw, h = ch, tx = tx, ty = ty, tw = tw, th = th } end
      end
      e.sheets[#e.sheets + 1] = { file = file, res = S.res, role = S.role, w = img.w, h = img.h, full_h = h,
                                  cell_w = cw, cell_h = ch, cols = cols, rows = keep_rows, mirror = mirror,
                                  anchor = anchor, frames = frames }
      idx_of[S.res] = #e.sheets
      -- palette variants of this sheet: the same pixels through a remapped palette
      for _, V in ipairs(E.variants) do
        if V.res == S.res then
          local vkey = V.name:match('^(.-) /') or V.name
          vkey = vkey:gsub(' ', '_'):lower()
          local tva = ed_va(V.swap_va)
          if tva then
            local vimg = decode(b, 'auto', exe:va_bytes(tva, 0x208), keep_rows * ch)
            local vfile = ('sprites/%s_%d_%s.tga'):format(E.key, S.res, vkey)
            put(vfile, tga(vimg))
            e.variants[vkey] = { name = V.name, res = S.res, sheet = #e.sheets, file = vfile }
          else
            mod.log(('setup: %s: variant %s has no table in this edition'):format(E.key, V.name))
          end
        end
      end
    end
    collectgarbage()
  end
  if #e.sheets == 0 then error(('%s: no sheet could be read (is this a complete install?)'):format(E.name), 0) end
  e.cell_w, e.cell_h = e.sheets[1].cell_w, e.sheets[1].cell_h
  local nanim = 0
  for name, c in pairs(clips) do
    local si = idx_of[c.res]
    if si then
      e.anims[name] = { frames = c.frames, ticks = c.ticks, loop = c.loop, loop_to = c.loop_to, sheet = si,
                        dx = c.dx, dy = c.dy, offset_mode = c.offset_mode, group = c.group,
                        va = ('0x%x'):format(c.va), enold_va = ('0x%x'):format(c.enold_va) }
      nanim = nanim + 1
    end
  end
  man.entities[E.key] = e
  local nv = 0
  for _ in pairs(e.variants) do nv = nv + 1 end
  mod.log(('setup: %s: %d sheets, %d anims, %d variants'):format(E.key, #e.sheets, nanim, nv))
end

-- portraits: 160x176 busts, 176x144 dialogue crops, face icons (24-bit, magenta key)
for _, who in ipairs { 'arche', 'sana', 'stella', 'chiffon' } do
  tick('Portraits: ' .. who)
  local P = T.portraits[who]
  local out = { busts = {}, faces = {}, icons = {} }
  local function one(list, kind, m, res, extra)
    local img = decode(blob(m, res) or '', 'auto')
    if not img then return end
    local file = ('portraits/%s_%s_%d.tga'):format(who, kind, res)
    put(file, tga(img))
    local r = { file = file, w = img.w, h = img.h, res = res }
    if extra then for k, v in pairs(extra) do r[k] = v end end
    list[#list + 1] = r
  end
  for _, r in ipairs(P.busts) do one(out.busts, 'bust', 'd', r) end
  for _, r in ipairs(P.faces) do one(out.faces, 'face', 'd', r) end
  for _, r in ipairs(P.icons) do
    local se = T.icon_se[r]
    if se and edition ~= 'enold' then                       -- the name-labelled framed face: SE keeps it in sotesd_en
      if mods.den then one(out.icons, 'icon', 'den', se, { module = 'sotesd_en', labelled = true }) end
    else
      one(out.icons, 'icon', 'd', r, { module = 'sotesd', labelled = se ~= nil })
    end
  end
  man.portraits[who] = out
  collectgarbage()
end

-- full-figure art (SE only: sotesx_d2.dll DATA 21003, 640×4320 = nine 640×480 panels of the bonus game's ending on
-- magenta; panel 1 Sana, 2 Stella, 3 Arche).  Kept opaque: guests.lua keys the magenta with its anti-aliased fringe.
if mods.x2 then
  local img = decode(mods.x2:resource(21003) or '', 'none')
  if img and img.w == 640 and img.h >= 480 * 4 then
    for who, k in pairs { sana = 1, stella = 2, arche = 3 } do
      local file = ('portraits/%s_full.tga'):format(who)
      put(file, tga({ w = 640, h = 480, px = img.px + 640 * 480 * k }))
      man.portraits[who] = man.portraits[who] or {}
      man.portraits[who].full = { file = file, w = 640, h = 480, res = 21003, panel = k, key = 'magenta' }
    end
  else
    mod.log('setup: sotesx_d2.dll 21003 is not the 640×4320 art sheet - framed busts instead')
  end
  collectgarbage()
end

-- combat voices (spec §5h; ids per character as {original sotesd ids} / {re-recorded sotesx_s ids}): the
-- re-recorded set when the SE's sotesx_s.dll is there, else the original grunts.  Written as 44.1 kHz mono 16-bit
-- WAV (retail's own clips' format; SotES' are 22.05 kHz: each sample doubled, linearly).  Roles = what guests.lua
-- maps retail's clips to.
local VOICES = {
  arche = { attack = { { 1341, 1342, 1343, 1553, 1554 }, { 2235, 2236, 2239, 2240 } },
            crit = { { 1344, 1345, 1567, 1568 }, { 2242, 2243, 2244, 2245 } },
            skill = { { 1559, 1555, 1556, 1565 }, { 2234, 2228, 2233, 2231 } },
            hurt = { { 1304, 1305, 1346, 1560, 1562 }, { 2255, 2256, 2257, 2260, 2261 } },
            start = { { 1569, 1570, 1571 }, { 2249, 2250, 2251 } }, boss = { { 1572, 1573 }, { 2252, 2253 } } },
  sana = { attack = { { 1386, 1387, 1388, 1389 }, { 2281, 2282, 2283, 2284 } },
           crit = { { 1395, 1396, 1397 }, { 2290, 2291, 2292 } },
           charge = { { 1945, 1779 }, { 2344, 2342 } }, skill = { { 1334, 1399, 1788 }, { 2326, 2327, 2341 } },
           hurt = { { 1311, 1312, 1328, 1351, 1352 }, { 2303, 2304, 2305, 2308, 2309 } },
           start = { { 1363 }, { 2297 } }, boss = { { 1364 }, { 2298 } } },
  stella = { attack = { { 1314, 1315, 1458, 1459, 1460 }, { 2393, 2394, 2395, 2396, 2397 } },
             crit = { { 1461, 1462 }, { 2398, 2399 } },
             skill = { { 1492, 1493, 1494, 1496, 1498 }, { 2433, 2436, 2435, 2439, 2441 } },
             hurt = { { 1317, 1318, 1466, 1489, 1490 }, { 2411, 2412, 2413, 2416, 2417 } },
             start = { { 1478, 1479, 1480 }, { 2405, 2406, 2407 } }, boss = { { 1585, 1586 }, { 2408, 2409 } } },
}
local function wav44(riff)                                   -- RIFF PCM mono 16-bit (any rate ≤ 44100) → 44.1 kHz
  if not riff or riff:sub(1, 4) ~= 'RIFF' or riff:sub(9, 12) ~= 'WAVE' then return nil end
  local o, fmt, data = 13, nil, nil
  while o + 8 <= #riff do
    local id, n = riff:sub(o, o + 3), u32(riff, o + 3)
    if id == 'fmt ' then fmt = riff:sub(o + 8, o + 7 + n) elseif id == 'data' then data = riff:sub(o + 8, o + 7 + n) end
    o = o + 8 + n + n % 2
  end
  if not fmt or not data or u16(fmt, 0) ~= 1 or u16(fmt, 2) ~= 1 or u16(fmt, 14) ~= 16 then return nil end
  local rate = u32(fmt, 4)
  local k = floor(44100 / rate + 0.5)
  if k < 1 then return nil end
  local n = floor(#data / 2)
  local src = ffi.cast(PI16, data)
  local out = ffi.new('int16_t[?]', n * k)
  for i = 0, n - 1 do
    local a, b = src[i], src[min(i + 1, n - 1)]
    for j = 0, k - 1 do out[i * k + j] = floor(a + (b - a) * j / k) end
  end
  local bytes = n * k * 2
  local function le32(v) return string.char(v % 256, floor(v / 256) % 256, floor(v / 65536) % 256, floor(v / 16777216)) end
  return 'RIFF' .. le32(36 + bytes) .. 'WAVEfmt ' .. le32(16) .. string.char(1, 0, 1, 0) .. le32(44100) ..
    le32(88200) .. string.char(2, 0, 16, 0) .. 'data' .. le32(bytes) .. ffi.string(out, bytes)
end
tick('Voices')
man.voices = {}
do
  local deluxe = mods.xs ~= nil
  for who, roles in pairs(VOICES) do
    local V = {}
    for role, sets in pairs(roles) do
      local files = {}
      for _, id in ipairs(deluxe and sets[2] or sets[1]) do
        local w = wav44(deluxe and mods.xs:wave(id) or mods.d:wave(id))
        if w then
          local file = ('voices/%s/%s_%d.wav'):format(who, role, id)
          put(file, w)
          files[#files + 1] = file
        end
      end
      V[role] = files
    end
    man.voices[who] = V
  end
  local n = 2205                                              -- 50 ms of silence (Recette's call of the base's name)
  local function le32(v) return string.char(v % 256, floor(v / 256) % 256, floor(v / 65536) % 256, floor(v / 16777216)) end
  put('voices/silent.wav', 'RIFF' .. le32(36 + 2 * n) .. 'WAVEfmt ' .. le32(16) .. string.char(1, 0, 1, 0) ..
    le32(44100) .. le32(88200) .. string.char(2, 0, 16, 0) .. 'data' .. le32(2 * n) .. string.rep('\0', 2 * n))
  man.voices.silent = 'voices/silent.wav'
  mod.log('setup: voices from ' .. (deluxe and 'sotesx_s.dll (re-recorded)' or 'sotesd.dll'))
  if mods.xs then mods.xs:close() mods.xs = nil end
  collectgarbage()
end

-- effects (8-bit, index-0 key; 1186 is opaque)
for _, res in ipairs(T.effects) do
  tick('Effects: ' .. res)
  local R = T.res[res]
  local img = decode(blob('d', res) or '', R[4] == 'none' and 'none' or 'auto')
  if img then
    local file = ('effects/effect_%d.tga'):format(res)
    put(file, tga(img))
    man.effects[res] = { file = file, w = img.w, h = img.h, cell_w = R[1], cell_h = R[2], mirror = R[3] or 0,
                         cells = floor(img.w / R[1]) * floor(img.h / R[2]), keyed = R[4] ~= 'none' }
  end
end

-- tiles (whole sheets + the doc's floor / wall crops) and backgrounds (opaque)
tick('Tiles')
for res, rects in pairs(T.tiles) do
  local img = decode(blob('d', res) or '', 'auto')
  if img then
    local file = ('tiles/tiles_%d.tga'):format(res)
    put(file, tga(img))
    man.tiles[res] = { file = file, w = img.w, h = img.h, rects = rects }
  end
end
tick('Backgrounds')
for _, res in ipairs(T.backgrounds) do
  local img = decode(blob('d', res) or '', 'none')
  if img then
    local file = ('backgrounds/bg_%d.tga'):format(res)
    put(file, tga(img))
    man.backgrounds[res] = { file = file, w = img.w, h = img.h }
  end
end
collectgarbage()

-- BGM: the WMA files as they are (sotesw.dll DATA; each a complete ASF file)
tick('Music')
if mods.w then
  for _, res in ipairs(T.bgm) do
    local b = mods.w:resource(res)
    if b and b:sub(1, 4) == '\48\38\178\117' then           -- the ASF header GUID 3026b275...
      local file = ('bgm/bgm_%d.wma'):format(res)
      put(file, b)
      man.bgm[res] = { file = file, bytes = #b }
    else
      mod.log(('setup: no WMA at sotesw.dll %d'):format(res))
    end
  end
else
  mod.log('setup: no sotesw.dll - no music')
end

for _, pe in pairs(mods) do pe:close() end
tick('Writing the manifest')
local text = '-- summoners: what the setup extracted (data only; written by setup.lua)\nreturn ' .. literal(man) .. '\n'
assert(load(text, '=manifest'), 'manifest: not valid Lua')
put('manifest.lua', text)
mod.log(('setup: wrote %d files, %.1f MB in %.1f s'):format(nfiles, nbytes / 1048576, os.clock() - t0))
-- the game-side pictures (sprite atlases, standees, HUD faces, the Catacombs' textures, music) are built here too,
-- behind this progress window, instead of on the game's first frame: guests.lua in its prebuild mode (no hooks, no
-- registrations).  Anything that fails here is built again at start.
do
  local chunk = loadfile(mod.dir .. 'guests.lua')
  if chunk then
    local env = setmetatable({ PREBUILD = function(f, what) progress(0.9 + 0.09 * f, what) end }, { __index = getfenv(1) })
    setfenv(chunk, env)
    local ok, err = pcall(chunk)
    if not ok then mod.log('setup: prebuild: ' .. tostring(err)) end
  end
end
progress(1, 'Done.')
return true
