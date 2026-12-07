-- wide-backgrounds/setup.lua — fetches the side strips into mod.data_dir\strips\ (loader API 1.22 mod.net).
-- Source: the GitHub release `wide-backgrounds-strips-<[setup] version>` of recettear-mods (SHA256SUMS + the files
-- it lists: index.txt and the JPEG strips; ../../tools/widebg/release_strips.py makes it).  A mod folder that still
-- carries its own strips/ (a developer install) is copied instead: no network.
local fs, net = mod.fs, mod.net
local OUT = mod.data_dir .. 'strips\\'
local TAG = 'wide-backgrounds-strips-' .. mod.setup.version
local url = (mod.config.get and mod.config.get('strips_url')) or ''
if url == '' then url = 'https://github.com/Francesco149/recettear-mods/releases/download/' .. TAG .. '/' end
if not url:match('/$') then url = url .. '/' end
assert(fs.mkdir(OUT))

local localdir = mod.dir .. 'strips\\'
if fs.exists(localdir .. 'index.txt') then
  local list = fs.list(localdir) or {}
  for i, e in ipairs(list) do
    if not e.dir then
      mod.setup.progress(i / #list, 'Copying ' .. e.name)
      assert(fs.write(OUT .. e.name, assert(fs.read(localdir .. e.name))))
    end
  end
  mod.log(('setup: %d strips copied from the mod folder'):format(#list))
  return true
end

if not net then error('this loader has no mod.net (API 1.22): update the mod loader', 0) end
mod.setup.progress(0, 'Downloading the file list')
local sums, err = net.get(url .. 'SHA256SUMS')
if not sums then error('Could not download the strips list: ' .. tostring(err), 0) end
local files = {}
for sha, name in sums:gmatch('(%x+)%s+%*?([%w%._%-]+)') do files[#files + 1] = { sha = sha, name = name } end
if #files == 0 then error('The strips list is empty (' .. url .. 'SHA256SUMS)', 0) end
for i, f in ipairs(files) do
  mod.setup.progress((i - 1) / #files, ('Downloading %s (%d / %d)'):format(f.name, i, #files))
  if not (fs.exists(OUT .. f.name) and net.sha256(fs.read(OUT .. f.name) or '') == f.sha) then
    local ok, e = net.download(url .. f.name, OUT .. f.name, { sha256 = f.sha })
    if not ok then error(('Could not download %s: %s'):format(f.name, tostring(e)), 0) end
  end
end
mod.log(('setup: %d files from %s'):format(#files, url))
return true
