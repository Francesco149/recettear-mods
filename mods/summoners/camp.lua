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
  return H.cached('mappoint3.tga', function()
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
    -- blended: the text picture's clear pixels must not punch a hole in the plate
    if t then plate:blit(t, 0, 0, t.w, t.h, 30 + math.floor((136 - t.w) / 2), 28 - math.floor(t.h / 2), 'blend') end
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
                          y + math.floor((32 - math.min(t.h, 32)) / 2), 'blend') end
    end
    return img
  end)
end
-- portraits: everyone on stage is a framed card of the same size — the girls' Fortune Summoners busts (160×176 with
-- their own beige panel, ×1.25) and, for Recette and Tear, the head and shoulders of retail's own standees cut to the
-- same shape.  A card sits high on retail's 512×512 event canvas (x 149..363, y 64..298: where retail's standees have
-- their faces), so the text box under it (y ≥ 304) never covers one.  Expressions = the bust order of SotES' sheets
-- (1 neutral, 2 happy, 3 laughing, 4 sweat, 7 surprised, 9 thinking); retail's own standees: Recette 00 neutral, 01
-- talking, 03 surprised, 05 happy, 06 laughing, 07 troubled; Tear 00 neutral, 01 talking, 05 eyes shut (smug), 06
-- annoyed.  Each card sits on a retail standee path only while the camp is open (retail's events never run there).
-- The paper starts at canvas (163, 95): there Recette's head and shoulders can stay exactly where retail's standee
-- has them, unscaled — a recolour of her standee (the wardrobe mod: rules by position on the 512×512 picture) then
-- lands on the card as it does on the standee.  The stage lifts every card by CARD.lift to the height they are meant
-- to sit at.
local CARD = { x = 156, y = 88, w = 200, h = 220, edge = 7, lift = 24 }
local function card(inner)            -- inner: a 200×220 picture (may have clear pixels: the paper shows through)
  local img = image.new(512, 512)
  local x0, y0, w, h, e = CARD.x, CARD.y, CARD.w, CARD.h, CARD.edge
  for y = 0, h + 2 * e - 1 do for x = 0, w + 2 * e - 1 do       -- a soft shadow, down-right
    img:set(x0 + x + 4, y0 + y + 5, 0, 0, 0, 70)
  end end
  for y = 0, h + 2 * e - 1 do for x = 0, w + 2 * e - 1 do
    local d = math.min(x, y, w + 2 * e - 1 - x, h + 2 * e - 1 - y)
    local corner = (x < 2 or x > w + 2 * e - 3) and (y < 2 or y > h + 2 * e - 3) and (math.min(x, w + 2 * e - 1 - x) + math.min(y, h + 2 * e - 1 - y) < 2)
    if not corner then
      if d >= e then                                            -- the paper: the beige of the busts' own panel
        img:set(x0 + x, y0 + y, 238, 226, 211, 255)
      elseif d == 0 or d == e - 1 then img:set(x0 + x, y0 + y, 74, 42, 20, 255)
      elseif d == 3 then img:set(x0 + x, y0 + y, 250, 226, 150, 255)
      else img:set(x0 + x, y0 + y, 176 - 10 * d, 108 - 8 * d, 40, 255) end   -- retail's orange-brown window rim
    end
  end end
  img:blit(inner, 0, 0, w, h, x0 + e, y0 + e, 'blend')
  return img
end
local EXPR = { n = 1, happy = 2, laugh = 3, sweat = 4, surprised = 7, think = 9 }
local EXPR_SLOT = { n = 0, happy = 1, laugh = 2, sweat = 3, surprised = 4, think = 5 }
local ON_PATH = { arche = 'bmp/ivent/04charme_%02d.tga', sana = 'bmp/ivent/05caillou_%02d.tga',
                  stella = 'bmp/ivent/07elan_%02d.tga', recette = 'bmp/ivent/01recette_%02d.tga',
                  tear = 'bmp/ivent/02tear_%02d.tga' }
local function standee(who, expr)
  return H.cached(('card3_%s_%s.tga'):format(who, expr), function()
    local b = H.bust(who, EXPR[expr] or 1) or H.bust(who, 1)
    if not b then return nil end
    return card(b:scale(CARD.w, CARD.h, { filter = 'linear' }))
  end)
end
-- Recette / Tear: the head and shoulders of retail's standee (512×512), cut to the busts' 10:11 shape
local RT = { recette = { n = 0, talk = 1, surprised = 3, happy = 5, laugh = 6, sweat = 7 },
             tear = { n = 0, talk = 1, smug = 5, annoyed = 6 } }
local RT_CROP = { recette = { 163, 95, 200, 220 }, tear = { 148, 108, 182, 200 } }   -- Recette's = the paper's own rectangle (1:1)
local function host_card(who, file_no)
  return H.cached(('card3_%s_%02d.tga'):format(who, file_no), function()
    local raw = mod.assets.extract(ON_PATH[who]:format(file_no))
    local src = raw and image.decode(raw)
    if not src then return nil end
    local c = RT_CROP[who]
    return card(src:crop(c[1], c[2], c[3], c[4]):scale(CARD.w, CARD.h, { filter = 'linear' }))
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
  for who, set in pairs(RT) do
    local seen = {}
    for _, no in pairs(set) do
      if not seen[no] then
        seen[no] = true
        local p = host_card(who, no)
        if p then T[ON_PATH[who]:format(no)] = p end
      end
    end
  end
  return T
end
-- widescreen: the background's side strips.  A shipped pair (strips\camp_L / camp_R: painted sides, as the
-- wide-backgrounds mod's) wins; else the picture's own outer 240 columns, mirrored at the seam and calmed toward the
-- outside (made here from the user's file).
local function mirror_strip(side)
  return H.cached('camp_wide_' .. side .. '.tga', function()
    local bg = M.backgrounds and (M.backgrounds[1971] or M.backgrounds['1971'])
    local src = bg and H.sheet(bg.file)
    if not src or src.w < 640 or src.h < 480 then return nil end
    local W = 240
    local out = image.new(W, 480)
    for y = 0, 479 do
      for x = 0, W - 1 do
        -- strip column x (0 = its left edge).  Left strip: the seam is at its right edge; right strip: at its left.
        local d = side == 'L' and (W - 1 - x) or x              -- distance from the seam
        local sx = side == 'L' and d or (639 - d)               -- the mirror of that distance inside the picture
        -- a horizontal box blur that widens with the distance: the far side reads as soft backdrop, not as a copy
        local rad = math.floor(d / 40)
        local r, g, b, n = 0, 0, 0, 0
        for k = -rad, rad do
          local xx = math.max(0, math.min(639, sx + k))
          local pr, pg, pb = src:get(xx, y)
          r, g, b, n = r + pr, g + pg, b + pb, n + 1
        end
        local dim = 1 - 0.18 * d / W
        out:set(x, y, math.floor(r / n * dim), math.floor(g / n * dim), math.floor(b / n * dim), 255)
      end
    end
    return out
  end)
end
local function strips()
  for _, ext in ipairs({ 'jpg', 'png' }) do
    local l, r = mod.dir .. 'strips\\camp_L.' .. ext, mod.dir .. 'strips\\camp_R.' .. ext
    if fs.exists(l) and fs.exists(r) then return { left = l, right = r } end
  end
  local l, r = mirror_strip('L'), mirror_strip('R')
  if l and r then return { left = l, right = r } end
  return nil
end

if PREBUILD then
  mappoint(); background(); textures(); strips()
  return true
end

-- ── scripts ────────────────────────────────────────────────────────────────────────────────────────────────────
local function pic(who, expr)
  if RT[who] then return ON_PATH[who]:format(RT[who][expr] or 0) end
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
local STAGE_X = { [0] = -113, [1] = 227 }   -- at 4:3 the canvas' left edge = moveto (the card's centre = moveto + 256); widescreen spreads the two outward
local function scene(sc)
  local L = { 'bgset:bmp/ivent/bg_hiro1.bmp', 'skipon:' }
  local on = { [0] = sc.left, [1] = sc.right }
  local cur = {}
  local function put(slot, who, expr, enter)
    -- the card's centre (canvas x 256) lands on screen x 150 (left) / 490 (right) at 4:3
    if slot == 0 then
      L[#L + 1] = 'chr:0:dir:right'; L[#L + 1] = 'chr:0:center:-48'
      if enter then L[#L + 1] = ('chr:0:move:%d,%d'):format(STAGE_X[0] - 280, -CARD.lift); L[#L + 1] = ('chr:0:moveto:%d,%d'):format(STAGE_X[0], -CARD.lift); L[#L + 1] = 'chr:0:speed:8' end
    else
      L[#L + 1] = 'chr:1:dir:left'; L[#L + 1] = 'chr:1:center:-32'
      if enter then L[#L + 1] = ('chr:1:move:%d,%d'):format(STAGE_X[1] + 280, -CARD.lift); L[#L + 1] = ('chr:1:moveto:%d,%d'):format(STAGE_X[1], -CARD.lift); L[#L + 1] = 'chr:1:speed:8' end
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

-- Between scenes the camp is a menu in the style of the Merchants' Guild's (mod.ui.native.list_menu: retail's paper
-- panel, ink rows, the hand): one of the girls hosts it from her card, with a line in retail's own event bubble.
local st = { menu = false, sel = 1, cool = 0, wait = 0, last_chat = 0, after = nil, open = 0, tick = 0, host = 'arche',
             line = '' }
local HOST_LINES = {
  arche = { "Hey, Recette! Pull up a log.", "Back again? Did you bring snacks?", "Welcome to camp! Mind the tent pegs." },
  sana = { "Oh! Recette, welcome back.", "Hello! The kettle is nearly ready.", "It's so nice of you to visit us." },
  stella = { "Hmph. You may sit. Over there.", "Oh, it's you. I suppose you may stay.", "State your business, shopkeeper." },
}
local HOST_NEWS = { arche = "Recette! You have to hear this.", sana = "Um, Recette... do you have a minute?",
                    stella = "You. I have something to say." }
local function options()
  local t = { { label = 'Talk', what = 'talk' } }
  if gift_due() then t[#t + 1] = { label = 'Anything for the shop?', what = 'gift', new = true } end
  t[#t + 1] = { label = 'Leave', what = 'leave' }
  return t
end
local function open_menu()
  st.menu, st.cool, st.open = true, 12, 0
  st.host = GIRLS[math.random(#GIRLS)]
  local lines = HOST_LINES[st.host]
  st.line = lines[math.random(#lines)]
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
local camp_free
local ok, err = TOWN.add_place({
  id = 'summoners_camp', name = "Summoners' Camp", x = 44, y = 372,   -- the trees at the map's bottom left, under the Market
  mappoint = mappoint(), background = background(), wide = strips(),
  state = function() return story_due() and 2 or 1 end,
  on_enter = function()
    for path, f in pairs(tex) do mod.assets.replace(path, f); mod.assets.reload(path) end
    st.menu, st.sel, st.after = false, 1, nil
    local due, i = story_due()
    if due then
      store.set('camp.story', i + 1); store.set('camp.story_day', day())
      begin(STORY[i + 1])
    else chat() end
  end,
  on_tick = function(T)
    st.tick = st.tick + 1
    if DLG.active() then st.wait = 0 return true end
    if st.wait > 0 then st.wait = st.wait - 1 return true end   -- the script is still being set up
    if st.after then local f = st.after; st.after = nil; pcall(f) end
    if not st.menu then open_menu() end
    if st.open < 1 then st.open = math.min(1, st.open + 1 / 10) end
    if st.cool > 0 then st.cool = st.cool - 1 return true end
    local opts = options()
    if st.sel > #opts then st.sel = #opts end
    if T.pressed('U') then st.sel = (st.sel - 2) % #opts + 1; T.se(326)
    elseif T.pressed('D') then st.sel = st.sel % #opts + 1; T.se(326)
    elseif T.pressed('B') then st.menu = false; T.leave(); return false
    elseif T.pressed('A') then
      local what = opts[st.sel].what
      T.se(0x143)
      if what == 'talk' then chat()
      elseif what == 'gift' then gift()
      else st.menu = false; T.leave(); return false end
    end
    return true
  end,
  on_exit = function()
    for path in pairs(tex or {}) do mod.assets.replace(path, nil); mod.assets.reload(path) end
    st.menu = false
    if camp_free then camp_free() end
  end,
})
log('summoners: camp ' .. (ok and 'on the town map' or tostring(err)))

-- the menu: the host's card on the left (the same card picture her scenes use, in a loader-owned slot), her line in
-- retail's event bubble (bmp/ivent/ive_window.tga, slot 0x735dc30: the bubble's art (0, 0, 416, 176); her nameplate
-- from chrname.tga, slot 0x73a3dd8) and the paper list on the right
local host_slot, ui_slot = {}, {}
local function host_quad(who, x, y, a)
  local file = standee(who, 'happy') or standee(who, 'n')
  if not file then return end
  if not host_slot[who] then host_slot[who] = mod.assets.load(file, 512, 512) or false end   -- nil while retail loads: asked again
  local sl = host_slot[who]
  if not sl then host_slot[who] = nil return end
  N.quad(sl, x, y, CARD.w + 2 * CARD.edge + 6, CARD.h + 2 * CARD.edge + 6, CARD.x, CARD.y,
         CARD.x + CARD.w + 2 * CARD.edge + 6, CARD.y + CARD.h + 2 * CARD.edge + 6, a * 0x1000000 + 0xffffff)
end
camp_free = function()
  for k, sl in pairs(ui_slot) do if sl then mod.assets.free(sl) end ui_slot[k] = nil end
end
N.on_draw(function()
  if not TOWN.active() or not st.menu or DLG.active() then return end
  local open = st.open
  local a = math.floor(255 * open)
  host_quad(st.host, 26 - (1 - open) * 40, 60, a)
  -- retail frees its event window with the script: both pictures come back through loader-owned slots
  ui_slot.win = ui_slot.win or mod.assets.load('bmp/ivent/ive_window.tga', 512, 512)
  ui_slot.name = ui_slot.name or mod.assets.load('bmp/ivent/chrname.tga', 512, 512)
  if ui_slot.win and N.quad(ui_slot.win, 16, 300, 416, 176, 416, 0, 0, 176, a * 0x1000000 + 0xffffff) then   -- mirrored: the tail toward the host
    local b = PLATE[st.host]
    if ui_slot.name then
      N.quad(ui_slot.name, 164, 312, 128, 32, 128 * math.floor((b - 22) / 8), 256 + 32 * ((b - 22) % 8),
             128 * math.floor((b - 22) / 8) + 128, 256 + 32 * ((b - 22) % 8) + 32, a * 0x1000000 + 0xffffff)
    end
    N.text(66, 372, st.line, a * 0x1000000 + 0x7f7f7f, 0.86)
  end
  local rows = options()
  if story_due() then rows[1].new = true end
  N.list_menu({ rows = rows, sel = st.sel, open = open, tick = st.tick })
end, 'place')

-- the town map: with the cursor on Recettear, the way to the camp — Down — and an arrow from the shop's plate to it
N.on_draw(function()
  if not TOWN.on_map() or TOWN.cursor() ~= 0 then return end
  local hx, hy = TOWN.layout(0)
  local cx, cy = TOWN.layout(7)
  if not hx or not cx then return end
  local t = mod.frame() or 0
  local bob = math.sin(t * 0.12) * 3
  -- a dotted path from the shop plate's left tip to the camp plate's right tip, the arrow at the camp's end
  local x0, y0, x1, y1 = hx + 26, hy + 30, cx + 176, cy + 28
  for k = 1, 3 do
    local f = k / 4
    N.fill(math.floor(x0 + (x1 - x0) * f) - 2, math.floor(y0 + (y1 - y0) * f) - 2, 4, 4, 0xffffe890)
  end
  N.art('arrow_l', x1 - 6 + bob, y1 - 20, 20, 16)
  local s = "Down: Summoners' Camp"
  local w = (N.measure(s, 0.55) or 180) + 34
  local tx, ty = math.floor(hx + 128 - w / 2), hy + 52
  if ty > 458 then ty = 458 end
  N.fill(tx, ty, w, 18, 0xc0201028)
  N.art('arrow_d', tx + 5, ty + 2 + math.max(0, bob * 0.5), 14, 14)
  N.text(tx + 24, ty + 2, s, 0xfffff0c0, 0.55)
end, 'map')

return true
