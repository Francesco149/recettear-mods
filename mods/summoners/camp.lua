-- summoners/camp.lua — the Summoners' Camp: a place of its own on the town map (loader 1.23 mod.game.town), where
-- Arche, Sana and Stella have set up camp after Fortune Summoners' elemental stones dropped them in Pensée.
-- One story scene a day (in order), short chats any time, a small gift once a day.  Scenes are the mod's own event
-- scripts (mod.game.dialog.source: retail's script engine, retail's text box) with standees made from the user's
-- Fortune Summoners busts.  Nothing here is saved in save.dat: what was seen lives in mod.store.
-- H = helpers from guests.lua: {M, sheet, bust, cut_panel, cached, CACHE, image, fs, log, PREBUILD}
local H = ...
local image, fs, M, log = H.image, H.fs, H.M, H.log
local PREBUILD = H.PREBUILD

-- ── pictures (made once from the user's files; H.cached keys them on guests.lua's CACHE_VERSION) ──────────────
local TITLE_FONT = 'Trebuchet MS'
-- the map label: retail's plate (the Pub's row, its text cleared) with the camp's name, in mappoint.tga's free row 10
local function mappoint()
  return H.cached('mappoint2.tga', function()
    local raw = mod.assets.extract('bmp/mappoint.tga')
    local img = raw and image.decode(raw)
    if not img then return nil end
    local plate = img:crop(0, 224, 256, 56)
    local function beige(x, y)
      local r, g, b, a = plate:get(x, y)
      return a > 200 and math.abs(r - 234) < 14 and math.abs(g - 216) < 14 and math.abs(b - 175) < 18
    end
    for y = 10, 46 do
      local x0, x1
      for x = 20, 120 do if beige(x, y) then x0 = x break end end
      for x = 172, 60, -1 do if beige(x, y) then x1 = x break end end
      if x0 and x1 and x1 > x0 then
        for x = x0, x1 do plate:set(x, y, 234, 216, 175, 255) end
      end
    end
    local t = image.text("Summoners' Camp", { font = TITLE_FONT, size = 17, bold = true, color = 0xffffd000,
                                              outline = 0xff8a4210, outline_px = 2 })
    if t and t.w > 132 then t = t:scale(132, math.floor(t.h * 132 / t.w + 0.5), { filter = 'linear' }) end
    if t then plate:blit(t, 0, 0, t.w, t.h, 30 + math.floor((136 - t.w) / 2), 28 - math.floor(t.h / 2), false) end
    img:blit(plate, 0, 0, 256, 56, 0, 560, false)
    return img
  end)
end
-- the scene's background: SotES' mountain forest (day), 640×480 on retail's 1024×512 canvas
local function background()
  return H.cached('camp_bg.tga', function()
    local bg = M.backgrounds and (M.backgrounds[1971] or M.backgrounds['1971'])
    local src = bg and H.sheet(bg.file)
    if not src then return nil end
    local img = image.new(1024, 512)
    img:blit(src, 0, 0, math.min(src.w, 640), math.min(src.h, 480), 0, 0, false)
    for y = 0, 479 do for x = 640, 1023 do img:set(x, y, src:get(639, y)) end end
    return img
  end)
end
-- nameplates: retail's chrname.tga + the three names in its free cells 30..32 (msg:a:30..32), 128×32 each
local PLATE = { arche = 30, sana = 31, stella = 32, recette = 1, tear = 2 }
local function chrname()
  return H.cached('chrname.tga', function()
    local raw = mod.assets.extract('bmp/ivent/chrname.tga')
    local img = raw and image.decode(raw)
    if not img then return nil end
    for who, b in pairs({ arche = 30, sana = 31, stella = 32 }) do
      local x, y = 128 * math.floor((b - 22) / 8), 256 + 32 * ((b - 22) % 8)
      local name = who:sub(1, 1):upper() .. who:sub(2)
      local t = image.text(name, { font = TITLE_FONT, size = 18, bold = true, color = 0xffffe030, outline = 0xffc05010,
                                   outline_px = 2 })
      if t then img:blit(t, 0, 0, math.min(t.w, 128), math.min(t.h, 32), x + math.floor((128 - math.min(t.w, 128)) / 2),
                          y + math.floor((32 - math.min(t.h, 32)) / 2), false) end
    end
    return img
  end)
end
-- standees: a bust (160×176, panel cut away) magnified onto retail's 512×512 event canvas, bottom centre — one per
-- expression.  Expressions = the bust order of SotES' sheets (1 neutral, 2 happy, 3 laughing, 4 sweat, 7 surprised,
-- 9 thinking).  Each sits on a retail standee path only while the camp is open (retail's own events never run there).
local EXPR = { n = 1, happy = 2, laugh = 3, sweat = 4, surprised = 7, think = 9 }
local EXPR_SLOT = { n = 0, happy = 1, laugh = 2, sweat = 3, surprised = 4, think = 5 }
local ON_PATH = { arche = 'bmp/ivent/04charme_%02d.tga', sana = 'bmp/ivent/05caillou_%02d.tga',
                  stella = 'bmp/ivent/07elan_%02d.tga' }
local function standee(who, expr)
  return H.cached(('ev2_%s_%s.tga'):format(who, expr), function()
    local b = H.bust(who, EXPR[expr] or 1) or H.bust(who, 1)
    if not b then return nil end
    local cut = H.cut_panel(b:crop(0, 0, b.w, b.h))
    local s = 1.8                                   -- the head about Recette's size (her standee: ~170 px)
    local big = cut:scale(math.floor(cut.w * s), math.floor(cut.h * s), { filter = 'linear' })
    local img = image.new(512, 512)
    local dx, dy = math.floor(256 - big.w / 2), 512 - big.h
    img:blit(big, 0, 0, big.w, big.h, dx, dy, false)
    return img
  end)
end
local GIRLS = { 'arche', 'sana', 'stella' }
local function textures()
  local T = {}
  local f = chrname()
  if f then T['bmp/ivent/chrname.tga'] = f end
  for _, who in ipairs(GIRLS) do
    for e, slot in pairs(EXPR_SLOT) do
      local p = standee(who, e)
      if p then T[ON_PATH[who]:format(slot)] = p end
    end
  end
  return T
end

if PREBUILD then
  mappoint(); background(); textures()
  return true
end

-- ── scripts ────────────────────────────────────────────────────────────────────────────────────────────────────
-- retail's own standees for the hosts: Recette 01recette_00 neutral, 01 talking, 03 surprised, 05 happy, 06 laughing,
-- 07 troubled; Tear 02tear_00 neutral, 01 talking, 05 eyes shut (smug), 06 annoyed
local RT = { recette = { n = 0, talk = 1, surprised = 3, happy = 5, laugh = 6, sweat = 7 },
             tear = { n = 0, talk = 1, smug = 5, annoyed = 6 } }
local function pic(who, expr)
  if RT[who] then return ('bmp/ivent/%s_%02d.tga'):format(who == 'recette' and '01recette' or '02tear', RT[who][expr] or 0) end
  return ON_PATH[who]:format(EXPR_SLOT[expr] or 0)
end
-- rows of ≤ 28 characters (the box has no word wrap), ≤ 3 rows a box
local function wrap(text)
  local rows, cur = {}, ''
  for word in text:gmatch('%S+') do
    if cur == '' then cur = word
    elseif #cur + 1 + #word <= 28 then cur = cur .. ' ' .. word
    else rows[#rows + 1] = cur; cur = word end
  end
  if cur ~= '' then rows[#rows + 1] = cur end
  local boxes = {}
  for i = 1, #rows, 3 do boxes[#boxes + 1] = table.concat({ rows[i], rows[i + 1], rows[i + 2] }, '<BR>') end
  return boxes
end
-- scene{left = who, right = who, {who, expr, text}…}: two on stage (slot 0 left, slot 1 right); a line whose speaker
-- is not on stage replaces the side it names with `side` ({who, expr, text, side = 'left' | 'right'}).
local function scene(sc)
  local L = { 'bgset:bmp/ivent/bg_hiro1.bmp', 'skipon:' }
  local on = { [0] = sc.left, [1] = sc.right }
  local cur = {}
  local function put(slot, who, expr, enter)
    if slot == 0 then
      L[#L + 1] = 'chr:0:dir:right'; L[#L + 1] = 'chr:0:center:-48'
      if enter then L[#L + 1] = 'chr:0:move:-390,0'; L[#L + 1] = 'chr:0:moveto:-110,0'; L[#L + 1] = 'chr:0:speed:8' end
    else
      L[#L + 1] = 'chr:1:dir:left'; L[#L + 1] = 'chr:1:center:-32'
      if enter then L[#L + 1] = 'chr:1:move:480,0'; L[#L + 1] = 'chr:1:moveto:250,0'; L[#L + 1] = 'chr:1:speed:8' end
    end
    L[#L + 1] = ('chr:%d:grp:%s 512,512'):format(slot, pic(who, expr))
    if enter then L[#L + 1] = ('chr:%d:normal_shade'):format(slot); L[#L + 1] = ('chr:%d:disp'):format(slot) end
    cur[slot] = pic(who, expr)
  end
  if on[0] then put(0, on[0], 'n', true) end
  if on[1] then put(1, on[1], 'n', true) end
  L[#L + 1] = 'wait:40'
  for i, ln in ipairs(sc) do
    local who, expr, text = ln[1], ln[2], ln[3]
    local slot = on[0] == who and 0 or on[1] == who and 1 or nil
    if not slot then
      slot = ln.side == 'left' and 0 or 1
      on[slot] = who
      put(slot, who, expr, false)
    elseif cur[slot] ~= pic(who, expr) then
      put(slot, who, expr, false)
    end
    L[#L + 1] = ('windowpos:304,%d'):format(slot == 0 and 1 or -1)
    local boxes = wrap((text:gsub(':', ' -')))
    for k, b in ipairs(boxes) do
      local last = k == #boxes
      L[#L + 1] = ('msg:%d:%d:%s<KEY>%s'):format(slot, PLATE[who], b, last and '<W><C>' or '')
    end
  end
  L[#L + 1] = 'end:'
  return table.concat(L, '\n') .. '\n'
end

-- ── the scenes ────────────────────────────────────────────────────────────────────────────────────────────────
-- Fortune Summoners is a side-scroller: its girls have sprites for left and right only.  So do they, here.
local STORY = {
  { title = 'Strangers from the side', left = 'recette', right = 'arche',
    { 'arche', 'surprised', 'Where ARE we? One second we were in the catacombs under Tonkiness, the next... this town!' },
    { 'recette', 'happy', "You're in Pensee! Home of the finest item shop in the world. Mine, I mean!" },
    { 'sana', 'sweat', "Um, excuse me... could you tell us why everything here has... depth?", side = 'right' },
    { 'recette', 'surprised', 'Depth?' },
    { 'sana', 'n', "Things go up and down here. And in and out. Back home you just went left or right." },
    { 'arche', 'n', "Like normal people!" },
    { 'recette', 'talk', "So you can't walk... up?", },
    { 'arche', 'happy', "Sure I can! Watch.", side = 'right' },
    { 'arche', 'sweat', "...Okay, I walked left. But I did it with a LOT of conviction." },
    { 'recette', 'laugh', "Customers who only shop sideways! Capitalism, ho!" },
  },
  { title = 'Strafing, with dignity', left = 'tear', right = 'stella',
    { 'stella', 'n', "Hmph. So this is where those two ran off to." },
    { 'tear', 'talk', "Another one. Do you also arrive exclusively from the edges of the screen?" },
    { 'stella', 'think', "I am Stella, a sorceress of considerable talent. I did not 'run off'. I was strafing." },
    { 'tear', 'smug', "Strafing." },
    { 'stella', 'happy', "Laterally. With dignity." },
    { 'tear', 'n', "Then you will have no trouble paying for that tent. Rent is due on the seventh." },
    { 'stella', 'surprised', "R-rent?! For a patch of grass!?" },
  },
  { title = 'The next screen', left = 'recette', right = 'arche',
    { 'recette', 'talk', "Louie says a girl walked into the Adventurers' Guild and asked where the 'next screen' was." },
    { 'arche', 'n', "It's a perfectly normal question!" },
    { 'recette', 'sweat', "He also says she walked out backwards. Sideways. Backwards-sideways." },
    { 'arche', 'sweat', "...The door was behind me. I don't HAVE a 'behind me' pose." },
    { 'arche', 'happy', "Anyway, sign me up. Sword, shield, a sandwich. I'll take anything that isn't a ghost." },
  },
  { title = 'Forward is a direction', left = 'recette', right = 'sana',
    { 'recette', 'happy', "Okay, Sana! Today we practice walking forward. Toward the fountain. Ready?" },
    { 'sana', 'think', "Forward... is that the one where the background gets bigger?" },
    { 'recette', 'talk', "Exactly! One step at a time." },
    { 'sana', 'sweat', "I'm so sorry. I think I ended up at the Pub again." },
    { 'recette', 'surprised', "That's two blocks to the left!" },
    { 'sana', 'laugh', "It always is! Isn't it wonderful? Everything is to the left if you walk long enough." },
  },
  { title = 'An honest appraisal', left = 'tear', right = 'sana',
    { 'sana', 'happy', "This is my elemental stone. Undine lives in it. She helps me summon water." },
    { 'tear', 'talk', "Fascinating. Market value: priceless. What a merchant would actually pay: about 300 pix." },
    { 'sana', 'surprised', "Tear!" },
    { 'tear', 'smug', "I said 'about'. Haggling is a skill." },
    { 'sana', 'sweat', "Undine says she would like to splash you a little." },
  },
  { title = 'Home, sort of', left = 'recette', right = 'arche',
    { 'arche', 'think', "Under the Jade Way there's a stairway down. The stones there look just like the Tonkiness catacombs." },
    { 'recette', 'surprised', "Catacombs? Under my favourite forest?" },
    { 'arche', 'n', "Slimes, bats, skeletons that won't stay down... and a big ghost on the bottom floor. The Master Ghost." },
    { 'stella', 'happy', "Which I could defeat by myself. From the side. Where I am at my most beautiful.", side = 'right' },
    { 'recette', 'happy', "Ooh! Rare loot! Highlight Jade Way on the guild's map and press Up, right?" },
    { 'stella', 'think', "Up. Of course it's 'up'. The one direction none of us can walk." },
  },
  { title = 'The budget', left = 'tear', right = 'stella',
    { 'stella', 'think', "Do you ever get the feeling someone ran out of money halfway through drawing us?" },
    { 'tear', 'n', "Every day." },
    { 'stella', 'sweat', "We have a walking pose, a running pose, a casting pose... all facing one way. Mirrored." },
    { 'tear', 'talk', "Recette has eight directions and still walks into shelves. Count your blessings." },
    { 'recette', 'surprised', "I heard that!", side = 'left' },
  },
}
local CHATS = {
  { left = 'recette', right = 'arche',
    { 'arche', 'happy', "Trick to doors here: walk past them until they're beside you. Then go in. Works every time." },
    { 'recette', 'sweat', "That's... not how doors work." } },
  { left = 'recette', right = 'sana',
    { 'sana', 'think', "Recette... when you turn and face the camera, where does it go?" },
    { 'recette', 'surprised', "The... camera?" },
    { 'sana', 'n', "Never mind. I'm sure it's fine." } },
  { left = 'tear', right = 'stella',
    { 'stella', 'happy', "I can cast in eight directions. I simply choose to cast in two. It's called style." },
    { 'tear', 'smug', "It is called a sprite sheet." } },
  { left = 'recette', right = 'arche',
    { 'arche', 'surprised', "The stairs here go UP. Into the screen! Who builds stairs like that?" },
    { 'recette', 'talk', "Everyone?" } },
  { left = 'tear', right = 'arche',
    { 'tear', 'talk', "By my calculations, walking only sideways adds forty percent to your trip to the market." },
    { 'arche', 'happy', "Worth it. I get to see the market twice." } },
  { left = 'recette', right = 'stella',
    { 'stella', 'surprised', "Do NOT look at me from above. I have only ever been drawn from the side." },
    { 'recette', 'laugh', "Sorry! I'll keep the camera low." } },
  { left = 'recette', right = 'sana',
    { 'sana', 'happy', "The ghosts in the catacombs float sideways too. I think they are from home." },
    { 'recette', 'happy', "Homesick ghosts? Maybe they just want a souvenir." },
    { 'sana', 'think', "...Do you sell ghost souvenirs?" } },
  { left = 'recette', right = 'arche',
    { 'arche', 'n', "Do you sell food? Asking for... me. Mostly me." },
    { 'recette', 'happy', "Bread is 30 pix! Today only, 33." } },
  { left = 'tear', right = 'sana',
    { 'sana', 'sweat', "I tried to wave at Louie but I can only wave left. He was on my right." },
    { 'tear', 'n', "So you waved at the wall." },
    { 'sana', 'laugh', "The wall waved back! ...No, it didn't." } },
  { left = 'recette', right = 'stella',
    { 'stella', 'think', "Your dungeons are three-dimensional. Do you know how many angles I have to look good from now?" },
    { 'recette', 'happy', "Two?" },
    { 'stella', 'happy', "Two. Correct. Both perfect." } },
}
local GIFT = { left = 'recette', right = 'sana',
  { 'sana', 'happy', "Recette! We found this in the catacombs. Please take it, for the shop." },
  { 'recette', 'happy', "For free!? You're my favourite customers!" },
  { 'sana', 'laugh', "We're not customers, we're... sideways friends!" } }
local GIFT_ITEMS = { 'Ghost Tear', 'Slime Liver', 'Poison Crystal', 'Ruby Heart', 'Angel Feather' }

-- ── the place ─────────────────────────────────────────────────────────────────────────────────────────────────
local TOWN, DLG, N = mod.game.town, mod.game.dialog, mod.ui.native
local store = mod.store
local CAL = mod.game.calendar
local pending
DLG.source(20, 1, function() return pending end)
local function play(sc) pending = scene(sc); DLG.start(20, 1, 0) end
local function day() return CAL.day() or 0 end
local function story_due()
  local i = store.get('camp.story', 0)
  return i < #STORY and (store.get('camp.story_day', -1) < day()), i
end
local function gift_due() return store.get('camp.gift_day', -1) < day() end

local st = { menu = false, sel = 1, cool = 0, wait = 0, last_chat = 0, after = nil }
local function options()
  local t = { { 'Talk', 'talk' } }
  if gift_due() then t[#t + 1] = { 'Anything for the shop?', 'gift' } end
  t[#t + 1] = { 'Leave', 'leave' }
  return t
end
local function begin(sc, after)
  play(sc); st.menu, st.wait, st.after = false, 30, after
end
local function chat()
  local i
  repeat i = math.random(#CHATS) until i ~= st.last_chat or #CHATS < 2
  st.last_chat = i
  begin(CHATS[i])
end
local function gift()
  local ids = {}
  for _, n in ipairs(GIFT_ITEMS) do
    local f = mod.game.items.find('^' .. n .. '$')
    if f and f[1] then ids[#ids + 1] = f[1] end
  end
  begin(GIFT, function()
    store.set('camp.gift_day', day())
    local id = ids[math.random(math.max(1, #ids))]
    if id and mod.game.inventory.give(id) then
      local nm = mod.game.items.name(mod.game.items.make(id)) or 'an item'
      N.toast('Received ' .. tostring(nm) .. ' (in storage)')
    end
  end)
end

local tex = textures()
local ok, err = TOWN.add_place({
  id = 'summoners_camp', name = "Summoners' Camp", x = 44, y = 372,   -- the trees at the map's bottom left, under the Market
  mappoint = mappoint(), background = background(),
  state = function() return story_due() and 2 or 1 end,
  on_enter = function()
    for path, f in pairs(tex) do mod.assets.replace(path, f) end
    st.menu, st.sel, st.after = false, 1, nil
    local due, i = story_due()
    if due then
      store.set('camp.story', i + 1); store.set('camp.story_day', day())
      begin(STORY[i + 1])
    else chat() end
  end,
  on_tick = function(T)
    if DLG.active() then st.wait = 0 return true end
    if st.wait > 0 then st.wait = st.wait - 1 return true end   -- the script is still being set up
    if st.after then local f = st.after; st.after = nil; pcall(f) end
    if not st.menu then st.menu, st.cool = true, 12 end
    if st.cool > 0 then st.cool = st.cool - 1 return true end
    local opts = options()
    if st.sel > #opts then st.sel = #opts end
    if T.pressed('U') then st.sel = (st.sel - 2) % #opts + 1; T.se(326)
    elseif T.pressed('D') then st.sel = st.sel % #opts + 1; T.se(326)
    elseif T.pressed('B') then st.menu = false; T.leave(); return false
    elseif T.pressed('A') then
      local what = opts[st.sel][2]
      T.se(0x143)
      if what == 'talk' then chat()
      elseif what == 'gift' then gift()
      else st.menu = false; T.leave(); return false end
    end
    return true
  end,
  on_exit = function()
    for path in pairs(tex or {}) do mod.assets.replace(path, nil) end
    st.menu = false
  end,
})
log('summoners: camp ' .. (ok and 'on the town map' or tostring(err)))

N.on_draw(function()
  if not TOWN.active() or not st.menu or DLG.active() then return end
  local opts = options()
  local x, y, w = 400, 300, 210
  N.panel(x, y, w, 30 + 26 * #opts)
  N.text(x + w / 2, y + 6, "Summoners' Camp", 0xfffff0c0, 0.6, 'c')
  for i, o in ipairs(opts) do
    local yy = y + 30 + 26 * (i - 1)
    if i == st.sel then N.fill(x + 10, yy - 2, w - 20, 22, 0x50ffffff) end
    N.text(x + 24, yy, o[1], i == st.sel and 0xffffffff or 0xffc8bca8, 0.55)
  end
end, 'place')

return true
