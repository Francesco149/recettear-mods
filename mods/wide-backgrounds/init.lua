-- wide-backgrounds — side strips for the 4:3 full-screen pictures (mod.screen.widen, loader API 1.21).
-- strips/index.txt: one picture per line, `<game path> <left strip> <right strip> [x y w h] [inset=k]` (files in
-- strips/; rect = the picture inside its texture, default 0 0 640 480; inset = the strips cover the picture's outer k
-- columns).  With hd-textures, its pack has HD strips built from these + the picture (the loader picks them).  The strips are outpainted continuations of each
-- picture (../../tools/widebg: how they were made), drawn beside the original, which stays as retail draws it.
if mod.config.get and mod.config.get("enabled") == false then return end
local f = io.open(mod.dir .. "strips/index.txt")
if not f then mod.log("wide-backgrounds: strips/index.txt missing") return end
local n, bad = 0, 0
for line in f:lines() do
  local path, l, r, rest = line:match("^(%S+)%s+(%S+)%s+(%S+)%s*(.*)$")
  if path and not path:match("^#") then
    local rect
    local x, y, w, h = rest:match("(%d+)%s+(%d+)%s+(%d+)%s+(%d+)")
    if x then rect = {x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h)} end
    local inset = tonumber(rest:match("inset=(%d+)"))
    local ok, err = mod.screen.widen(path, mod.dir .. "strips/" .. l, mod.dir .. "strips/" .. r, rect,
                                     inset and { inset = inset } or nil)
    if ok then n = n + 1 else bad = bad + 1; mod.log("wide-backgrounds: " .. path .. ": " .. tostring(err)) end
  end
end
f:close()
mod.log(("wide-backgrounds: %d pictures widened%s"):format(n, bad > 0 and (", " .. bad .. " failed") or ""))
