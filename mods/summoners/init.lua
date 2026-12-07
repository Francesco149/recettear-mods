-- summoners/init.lua — Fortune Summoners: Elemental Guests.  setup.lua converted the user's own Fortune Summoners art
-- into mod.data_dir; guests.lua turns it into Recettear content through the loader's content APIs (API 1.20).
if not mod.setup.done then return end
local chunk, err = loadfile(mod.dir .. 'guests.lua')
if not chunk then mod.log('summoners: ' .. tostring(err)) return end
setfenv(chunk, getfenv(1))
local ok, res = pcall(chunk)
if not ok then mod.log('summoners: ' .. tostring(res)) end
