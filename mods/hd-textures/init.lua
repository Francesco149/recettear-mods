-- hd-textures — builds an HD pack of the game's 2D pictures on the user's PC (tools/hd rml-hd: their own archives →
-- Real-ESRGAN through ncnn, GPU via Vulkan else CPU) into mod_data\hd-textures\x<N>\, in the background, then has the
-- loader use it (mod.assets.hd: N× texels, retail's logical sizes kept) and reloads what is resident.
-- The pack is incremental: an interrupted build (the game closed) resumes where it stopped next start.
local cfg, A = mod.config, mod.assets
if cfg.get("enabled") == false then return end

local bin = mod.dir .. "bin\\"
local exe = bin .. "rml-hd.exe"
if not (mod.fs and mod.fs.exists(exe)) then mod.log("hd-textures: " .. exe .. " missing") return end

local scale = tonumber(cfg.get("scale"))
if not scale then
  local g = mod.screen.info()
  scale = (g.out_h or 1080) > 1600 and 4 or 2
end
local pack = mod.data_dir .. "x" .. scale .. "\\"
local done_flag = pack .. "complete.txt"
-- the field sprite sheets (bmp/chr: pixel art, point-sampled by retail): never the AI model; off = left out, else
-- rml-hd's pixel-art engine (sharp = nearest neighbour, mmpx = MMPX)
local sprites = cfg.get("pixel_sprites")
if sprites ~= "sharp" and sprites ~= "mmpx" then sprites = "off" end
-- wide-backgrounds installed: its strips get HD versions too, upscaled together with the picture they continue
-- (rml-hd --widen → <pack>widebg\<strip>.png; the loader prefers them).  The key follows its index + version.
local gd = mod.fs.game_dir:gsub("[\\/]$", "")
local widen = gd .. "\\mods\\wide-backgrounds\\strips"
local wsig = "none"
do
  local f = io.open(widen .. "\\index.txt", "rb")
  if f then
    local s = f:read("*a"); f:close()
    local h = #s
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
    local t = io.open(gd .. "\\mods\\wide-backgrounds\\mod.toml")
    local v = t and t:read("*a"):match('version%s*=%s*"([^"]+)"'); if t then t:close() end
    wsig = ("%d-%s"):format(h, v or "?")
  else widen = nil end
end
local key = ("scale %d sprites %s widen %s"):format(scale, sprites, wsig)

-- what is already there is used at once (finished pictures only: a picture is written whole, then listed)
A.hd(pack)

local function complete()
  local f = io.open(done_flag)
  if not f then return false end
  local s = f:read("*l"); f:close()
  return s == key
end
if complete() then mod.log("hd-textures: pack " .. pack .. " ready") return end

mod.fs.mkdir(pack)
local args = { "build", "--game", mod.fs.game_dir, "--out", pack, "--bin", bin, "--models", bin .. "models",
               "--scale", tostring(scale), "--include", "bmp/", "--progress", pack .. "progress.txt", "--prune" }
local function add(...) for _, a in ipairs({ ... }) do args[#args + 1] = a end end
if sprites == "off" then add("--exclude", "bmp/chr/")   -- --prune drops sheets an earlier mode left in the pack
else add("--pixel", sprites, "--pixel-include", "bmp/chr/") end
if widen then add("--widen", widen) end
local dev = cfg.get("device")
if dev == "classic" then add("--classic")
elseif dev == "cpu-ai" then add("--cpu", "--cpu-ai") end
local id, err = mod.proc.spawn(exe, args, { cwd = pack })
if not id then mod.log("hd-textures: cannot start rml-hd: " .. tostring(err)) return end
mod.log("hd-textures: building " .. pack)

local ui = mod.ui and mod.ui.native
local last_note, next_check, frames = nil, 0, 0
local function note(text, ticks)
  if ui and ui.toast then pcall(ui.toast, text, { id = "hd-textures", ticks = ticks or 240, y = 440 }) end
end
mod.on_frame(function()
  frames = frames + 1
  if frames < next_check then return end
  next_check = frames + 60
  local st = mod.proc.poll(id)
  local f = io.open(pack .. "progress.txt")
  local line = f and f:read("*l"); if f then f:close() end
  local frac, msg = (line or ""):match("^([%d%.]+)\t(.*)$")
  if st == "running" then
    if msg and msg ~= last_note and frames % 600 < 60 then note("HD textures: " .. msg); last_note = msg end
    return
  end
  if st == nil then return end
  next_check = math.huge
  -- success = exit 0, or a complete progress line (a crash in a library's exit-time teardown after the work is done)
  if st == 0 or (frac == "1.0000" and msg and msg:match("^done:.* 0 failed")) then
    local w = io.open(done_flag, "w"); if w then w:write(key, "\n"); w:close() end
    local n = A.reload("bmp/*")
    mod.log(("hd-textures: pack done, %d resident pictures reloaded"):format(n or 0))
    note("HD textures ready", 300)
  else
    mod.log("hd-textures: rml-hd exited with " .. tostring(st) .. (msg and (": " .. msg) or ""))
    if st == 3 or st == 1 then note("HD textures: " .. (msg or "could not finish"), 400) end
  end
end)
