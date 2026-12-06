-- rebalance — Rebalance + QoL (design: docs/mods/rebalance.md).  The mod holds policy and numbers; everything it
-- needs from the engine is loader API (mod.config pages + presets, mod.store, pause-menu pages, mod.game.*).
-- Built so far: 1.1 customer ledger, 1.2 deal history, 1.3 deal result line, 1.5 over-budget hint, 1.6 buying /
-- selling banner, 1.7 time cost on the town map, 1.8 order reminders, 1.9 news away from the shop, 1.10 stats in the
-- item box, 4.12 save protection; 1.4 honest tutorial, 2.1 combo, 2.2 late pickups, 3.3 scene skip, 4.1–4.3 dungeon
-- rows (S17); 2.3 no downgrades, 2.7 discard, 2.8 window table, 3.1 debt size, 4.8 autosave, 4.11 short trips (S18).
local ui, cfg, game, store = mod.ui.native, mod.config, mod.game, mod.store
if not (ui and ui.toast and cfg.page and game.customers and game.customers.limit and game.orders and game.time
        and game.save and game.save.on_picker and game.items.on_window and game.news.text
        and game.customers.on_combo_break and game.orders.late_pickups and game.dungeon.drops and game.party.set_alpha
        and game.camera.project and game.text and game.events and game.customers.on_equip and game.debt and game.debt.scale and game.debt.on_short
        and game.time.short_trips and game.inventory.discard_at_home and game.shop.fix_window_table and game.save.write and game.guild.fusion_plan and game.dungeon.on_drop and game.dungeon.on_drop_done and game.dungeon.use_item and game.dungeon.on_chest and game.dungeon.on_leave) then
  mod.log("needs loader API 1.17") return
end
local bit = bit or require("bit")
local R = { cfg = cfg, store = store }
_G.rebalance = R

cfg.page{ title = "Rebalance + QoL", width = 400 }

-- ── 1.1 Customer ledger: one row per customer you have dealt with ──
-- Reputation level = points / 10 (0..10; the game shows a heart now and then and never lists them); a deal gives
-- +5 / +2 / +1 points by how close your price was to theirs.  "Rep. + Budget" adds what they can pay now and at most.
local function commas(n)
  local s = tostring(math.floor(n))
  local k
  repeat s, k = s:gsub("^(%-?%d+)(%d%d%d)", "%1,%2") until k == 0
  return s
end
function R.ledger_rows()
  local full = cfg.get("ledger") == "full"
  local rows = {}
  for _, c in ipairs(game.customers.roster()) do
    if c.points > 0 or c.hearts > 0 then
      local rep = c.level >= 10 and "Lv 10 (max)" or ("Lv %d  %d/10"):format(c.level, c.points % 10)
      local help = full and ("Budget: %s pix (%s at Lv 10)"):format(commas(c.budget), commas(c.budget_hi))
               or (c.level >= 10 and "As loyal as they get" or ("%d more point%s to Lv %d"):format(c.to_next, c.to_next == 1 and "" or "s", c.level + 1))
      local lines = { help }                   -- under the list: one fact per line
      for _, l in ipairs(R.history_lines(c.id)) do lines[#lines + 1] = l end
      rows[#rows + 1] = { label = c.name, customer = c.id, value = function() return rep end, help = lines }
    end
  end
  table.sort(rows, function(a, b) return a.customer < b.customer end)
  if #rows == 0 then
    rows[1] = { label = "No customers yet", center = true, enabled = function() return false end,
                help = "Sell something first" }
  end
  return rows
end
-- The selected customer's face beside the list (their dialogue standee, cropped to head and shoulders), so you can
-- tell "Woman" from "Woman".  Pictures load on demand through retail's own loader; the last four stay loaded.
local PORTRAIT_KEEP = 4
local portraits, portrait_order = {}, {}
function R.portrait(id)
  local path = game.customers.portrait and game.customers.portrait(id)
  if not path then return nil end
  return R.portrait_path(path)
end
function R.portrait_path(path)
  local id = path
  local p = portraits[id]
  if p ~= nil then return p or nil end
  if not mod.assets.load then portraits[id] = false return nil end
  local slot, box = mod.assets.load(path, 512, 512)
  if not slot then mod.log("[ledger] no portrait for " .. id .. ": " .. tostring(box)) portraits[id] = false return nil end
  box = box or { 0, 0, 512, 512 }
  -- head and shoulders: a square from just above the top of the figure, as wide as 45 % of its height
  local side = math.max(150, math.min(240, (box[4] - box[2]) * 0.45))
  local cx = (box[1] + box[3]) / 2
  local u0 = math.max(0, math.min(512 - side, cx - side / 2))
  local v0 = math.max(0, box[2] - 10)
  p = { slot = slot, path = path, u0 = u0, v0 = v0, side = side }
  portraits[id] = p
  portrait_order[#portrait_order + 1] = id
  while #portrait_order > PORTRAIT_KEEP do
    local old = table.remove(portrait_order, 1)
    if portraits[old] then mod.assets.free(portraits[old].slot) end
    portraits[old] = nil
  end
  return p
end
local function draw_portrait(id, x, y, size)
  local p = id and R.portrait(id)
  if not p then return end
  ui.fill(x - 3, y - 3, size + 6, size + 6, 0xffc89a48)          -- a gold frame on a dark card, like the panel's edge
  ui.fill(x - 1, y - 1, size + 2, size + 2, 0xff2a1a08)
  ui.fill(x, y, size, size, 0xff3a3550)
  ui.quad(p.slot, x, y, size, size, p.u0, p.v0, p.u0 + p.side, p.v0 + p.side)
end
R.draw_portrait = draw_portrait

local ledger
local function ledger_sync()          -- the page exists only while the row is on
  local on = cfg.get("ledger") ~= "off"
  if on and not ledger then
    ledger = ui.page("pause", "Customers", {})
    ledger.width = 400
    ledger.visible = 4                 -- four customers at a time: the space under them is the selected one's card
    ledger.on_open = function(p) p.rows = R.ledger_rows() end
    ledger.draw = function(sx, by, row)          -- left of the panel (x 0..120 of the 4:3 view)
      local r = ledger.rows[(row or 0) + 1]
      if r and r.customer then draw_portrait(r.customer, sx + 8, by + 104, 104) end
    end
  end
  if ledger then ledger.hidden = not on end
  if R.pages_sync then R.pages_sync() end
end

-- ── 1.2 Deal history + 1.3 deal result line: the loader's on_deal event (one per price decision) ──
-- History = a notebook of what you have seen happen, kept with the save (mod.store): per customer, deals where they
-- paid you (count, best and last price as % of base) and deals where you paid them (count, lowest %).
local function pct(e) return e.base and e.base > 0 and math.floor(e.price * 100 / e.base + 0.5) or 0 end
function R.history(id) return (store.get("deals") or {})["c" .. id] end
function R.history_lines(id)       -- what you have seen this customer accept, one fact per line
  if not cfg.get("deal_history") then return {} end
  local h = R.history(id)
  local t = {}
  local function deals(n) return n == 1 and "1 deal" or (n .. " deals") end
  if h and (h.sold or 0) > 0 then
    t[#t + 1] = h.sold == 1 and ("Paid you: %d%% of base (1 deal)"):format(h.last)
                or ("Paid you: up to %d%%, last %d%% (%s)"):format(h.best, h.last, deals(h.sold))
  end
  if h and (h.bought or 0) > 0 then t[#t + 1] = ("Sold to you: from %d%% (%s)"):format(h.low, deals(h.bought)) end
  return t
end
local function remember(e)
  if e.outcome ~= "accept" or e.scripted or not store.active() then return end
  local all = store.get("deals") or {}
  local h = all["c" .. e.customer] or {}
  local p = pct(e)
  if e.kind == 0 then
    h.bought = (h.bought or 0) + 1
    h.low = math.min(h.low or p, p)
  else
    h.sold = (h.sold or 0) + 1
    h.best = math.max(h.best or p, p)
    h.last = p
  end
  all["c" .. e.customer] = h
  store.set("deals", all)
end
-- The result: what the game computed and shows only as a heart now and then.  A headline (what happened) over a
-- row of numbers, each in its own colour: reputation pink, EXP yellow like the game's own EXP rows, combo orange.
local function signed(n) return (n >= 0 and "+" or "-") .. math.abs(n) end
local function st(px, top, bottom, edge)
  return { face = "Comic Sans MS", px = px, weight = 900, top = top, bottom = bottom, edge_rgb = edge, edge = 2, shadow = 2, fat = 1 }
end
local DEAL = {
  just = st(24, 0xfff6a0, 0xff9a1a, 0x2a0c00), near = st(22, 0xffffff, 0xffd060, 0x2a0c00), deal = st(20, 0xffffff, 0xcfe8b0, 0x0c1c06),
  bad  = st(20, 0xffffff, 0xb9c6ff, 0x14151c),
  rep  = st(15, 0xffe6f0, 0xff8fb8, 0x2a0018), rep_down = st(15, 0xe6e9ff, 0x8f9bd8, 0x10142a),
  xp   = st(15, 0xfffbd0, 0xffd21a, 0x2a1a00), combo = st(15, 0xffe9c0, 0xff8c1a, 0x2a0c00), note = st(15, 0xffffff, 0xc4c9d8, 0x14151c),
}
-- → headline {text, style}, details { {text, style}, … }
function R.deal_parts(e)
  local head, d = nil, {}
  local function rep()
    if e.rep ~= 0 or e.outcome == "accept" then
      d[#d + 1] = { "Reputation " .. signed(e.rep) .. (e.third_round and " (third offer)" or ""), e.rep < 0 and DEAL.rep_down or DEAL.rep }
    end
  end
  if e.outcome == "accept" then
    head = e.grade == 1 and { "Just price!", DEAL.just } or e.grade == 2 and { "Near pin!", DEAL.near } or { "Deal", DEAL.deal }
    if not e.scripted then rep() end
    if e.level_up then d[#d + 1] = { "Level up", DEAL.rep } end
    if e.xp then
      d[#d + 1] = { "EXP +" .. e.xp.total, DEAL.xp }
      if e.xp.combo then d[#d + 1] = { "Combo x" .. e.combo, DEAL.combo } end
    end
  else
    head = { e.outcome == "walk_out" and "No deal" or e.outcome == "over_budget" and "More than they can pay" or "They haggle", DEAL.bad }
    rep()
    if (e.combo_lost or 0) > 0 then
      d[#d + 1] = R.keeps_combo(e) and { "Combo x" .. e.combo_lost .. " kept", DEAL.combo } or { "Combo x" .. e.combo_lost .. " lost", DEAL.note }
    end
    if e.leaving and e.outcome ~= "walk_out" then d[#d + 1] = { "Out of patience", DEAL.note } end
  end
  return head, d
end
function R.deal_line(e)            -- the same as plain text (log, tests)
  local head, d = R.deal_parts(e)
  local t = {}
  for i, p in ipairs(d) do t[i] = p[1] end
  return head[1] .. (#t > 0 and (": " .. table.concat(t, ", ")) or "")
end
-- Where: the spot the buying / selling banner uses (between the Base Price plate and the bubble) — the dial is away
-- while the customer answers, so it is free, and nothing covers the item's picture.  The rows leave when the dial
-- (and the banner) comes back.
local DEAL_X, DEAL_Y = 304, 212
function R.show_deal(e, ticks)
  local head, d = R.deal_parts(e)
  R.deal_toasts = { ui.toast({ head }, { id = "rebalance.deal", x = DEAL_X, y = DEAL_Y, ticks = ticks or 240 }) }
  if #d > 0 then R.deal_toasts[2] = ui.toast(d, { id = "rebalance.deal2", x = DEAL_X, y = DEAL_Y + 24, ticks = ticks or 240, gap = 6 })
  else ui.toast("", { id = "rebalance.deal2", ticks = 0 }) end
end
game.customers.on_deal(function(e)
  R.last_deal = e
  remember(e)
  if e.outcome == "over_budget" and not e.scripted and store.active() then      -- 1.5: this customer has said so once
    local m = store.get("budget_miss") or {}
    m["c" .. e.customer] = true
    store.set("budget_miss", m)
  end
  if cfg.get("deal_line") then
    R.last_line = R.deal_line(e)
    R.show_deal(e)
  end
end)

-- ── 1.8 Order reminders: each morning (and when a save is loaded), what is due today and tomorrow ──
-- An order is gone the moment the shop opens on its day, served or not, so the day it is due is the day to know.
local function order_text(o) return ("%s, %d %s"):format(o.name or "?", o.qty or 0, o.kind_name or "?") end
function R.reminders(orders)       -- at most two lines: what is due today (overdue included), what is due tomorrow
  local today, tomorrow = {}, {}
  for _, o in ipairs(orders or game.orders.list()) do
    if o.days <= 0 then today[#today + 1] = o elseif o.days == 1 then tomorrow[#tomorrow + 1] = o end
  end
  local function line(head, l)
    if #l == 0 then return nil end
    if #l == 1 then return head .. ": " .. order_text(l[1]) end
    local names = {}
    for i = 1, math.min(#l, 3) do names[i] = l[i].name or "?" end
    return ("%d orders %s: %s%s"):format(#l, head:match("due .*"), table.concat(names, ", "), #l > 3 and (", +" .. (#l - 3)) or "")
  end
  local lines = {}
  local late = false
  for _, o in ipairs(today) do if o.days < 0 then late = true end end
  lines[#lines + 1] = line(#today == 1 and late and "Order overdue" or "Order due today", today)
  lines[#lines + 1] = line("Order due tomorrow", tomorrow)
  return lines
end
local REMIND = { face = "Comic Sans MS", px = 16, weight = 900, top = 0xffffff, bottom = 0xffc0d8, edge_rgb = 0x2a0018, edge = 2, shadow = 2, fat = 1 }
local function remind(orders)
  if not cfg.get("order_reminders") then return end
  R.last_reminders = R.reminders(orders)
  for i = 1, 2 do ui.toast(R.last_reminders[i] or "", { id = "rebalance.order" .. i, y = 132, ticks = R.last_reminders[i] and 480 or 0, style = REMIND }) end
end
game.orders.on_morning(remind)
store.on_load(function(reason) if reason == "load" then remind() end end)

-- ── 1.7 Time cost on the town map, before you commit ──
-- The game's own box says "This action will not take any time" for every place, which is true of the door and not of
-- the trip: a stop makes the walk home take a period, and a dungeon run takes two plus the stop you made before it.
local function ends_day(n) return (game.time.period() or 0) + n >= 4 and " and ends the day" or "" end
function R.trip_line()
  if not cfg.get("time_cost") or not game.time.on_map() then return nil end
  local d = game.time.cursor()
  if not d or d == game.time.HOME or game.time.dest(d) == 0 then return nil end   -- the box is right about the walk home
  local c = game.time.cost(d)
  if c.dungeon and game.time.owed() then
    local run = c.dungeon - 1
    return ("A dungeon run from here takes %d periods"):format(c.dungeon) .. ends_day(c.dungeon) .. (". %d for the run, 1 for the stop you made"):format(run)
  elseif c.dungeon then
    return ("A dungeon run takes %d period%s"):format(c.dungeon, c.dungeon == 1 and "" or "s") .. ends_day(c.dungeon) .. ". A stop on the way back takes 1 more"
  elseif c.later == 1 then
    return "Free to enter. The walk home will then take 1 period" .. ends_day(1)
  end
  return "No extra time: the walk home already takes 1 period"
end
local TRIP_ORDER = { face = "Comic Sans MS", px = 15, weight = 900, top = 0xffffff, bottom = 0xffc0d8, edge_rgb = 0x2a0018, edge = 2, shadow = 2, fat = 1 }
local TRIP = { face = "Comic Sans MS", px = 15, weight = 900, top = 0xffffff, bottom = 0xd8ecff, edge_rgb = 0x101828, edge = 2, shadow = 2, fat = 1 }
ui.on_draw(function()
  local line = R.trip_line()
  if not line then return end
  -- top middle of the map (centred on the screen, as the map is), a little in from the edge: one row per sentence
  -- (short rows stay clear of the clock and gold HUD on the left at 4:3)
  local x, y = 320, 60
  for part in (line .. ". "):gmatch("(.-)%. ") do
    local l = ui.label(part, TRIP)
    if l then ui.draw_label(l, x, y) else ui.text(x, y - 8, part, 0xff7f7f7f, 0.8, "c") end
    y = y + 21
  end
end, "map")

-- ── 1.8b Order tracker: orders in progress stay on screen, and have a page in the pause menu ──
-- R.pending(): every order still owed, soonest first — the active slots, and (once the store is open on the day,
-- when the game clears the slot) the pickups waiting in this session's visit queue.
local function when(o)
  if o.coming then return o.late and "Late, coming in" or "Coming in today" end
  return o.days < 0 and "Overdue" or o.days == 0 and "Today" or o.days == 1 and "Tomorrow" or ("In " .. o.days .. " days")
end
function R.pending()
  local t = {}
  for _, o in ipairs(game.orders.coming()) do o.coming = true; o.days = math.min(o.days or 0, 0); t[#t + 1] = o end
  for _, o in ipairs(game.orders.list()) do t[#t + 1] = o end
  return t
end
-- The indicator: a short list in the top right corner (anchored to the screen edge like the game's own HUD): the
-- two soonest orders by name, then where the rest is.  Shown in the shop and on the town map; away during a
-- customer's haggle (the item's stats go there) and during dialogue.
function R.tracker_lines()
  if not cfg.get("order_tracker") then return {} end
  local l, lines = R.pending(), {}
  for i = 1, math.min(#l, 2) do
    local o = l[i]
    lines[i] = { text = when(o) .. ": " .. (o.name or "?"), days = o.days }
  end
  if #l > 0 then lines[#lines + 1] = { text = (#l > 2 and ("+" .. (#l - 2) .. " more, ") or "") .. "Pause: Notebook", hint = true } end
  return lines
end
-- rml.log says what the tracker saw whenever its list changes: the lines, the raw slots, this session's queue
local last_dump
local function tracker_dump(lines)
  local t = {}
  for _, l in ipairs(lines) do t[#t + 1] = l.text end
  local key = table.concat(t, " / ")
  if key == last_dump then return end
  last_dump = key
  local sl, q = {}, {}
  for i = 0, 9 do
    local o = game.orders.get(i)
    if o and (o.active or (o.qty or 0) ~= 0) then sl[#sl + 1] = ("%d:%s %s x%d d%d %s"):format(i, o.active and "on" or "off", tostring(o.name), o.qty or 0, o.days or 0, tostring(o.kind_name)) end
  end
  for _, e in ipairs(game.customers.queue()) do q[#q + 1] = ("%d k%d i%d x%d d%d"):format(e.customer or -1, e.kind or -1, e.item or -1, e.qty or 0, e.days or 0) end
  mod.log(("[orders] day %s period %s mode %s served %s | shown: %s | slots: %s | queue: %s"):format(tostring(game.calendar.day()), tostring(game.time.period()),
          tostring(game.scene.mode()), tostring(game.customers.served()), key, table.concat(sl, "; "), table.concat(q, "; ")))
end
local function tk(px, top, bottom, edge) return { face = "Comic Sans MS", px = px, weight = 900, top = top, bottom = bottom, edge_rgb = edge, edge = 2, shadow = 2, fat = 1 } end
local TRACK = { due = tk(14, 0xfff6a0, 0xff7a3a, 0x2a0c00), soon = tk(14, 0xffffff, 0xffc0d8, 0x2a0018), far = tk(14, 0xffffff, 0xc9d4ff, 0x14151c),
                hint = tk(11, 0xffffff, 0xc4c9d8, 0x14151c) }
local function tracker_draw()
  local lines = R.tracker_lines()
  tracker_dump(lines)
  if #lines == 0 then return end
  ui.anchored("R", function()
    local y = 14
    for _, ln in ipairs(lines) do
      local l = ui.label(ln.text, ln.hint and TRACK.hint or ln.days <= 0 and TRACK.due or ln.days == 1 and TRACK.soon or TRACK.far)
      if l then ui.draw_label(l, 634 - l.w / 2, y) end      -- right edges on one line, 6 px from the screen edge
      y = y + (ln.hint and 14 or 17)
    end
  end)
end
ui.on_draw(function()
  if game.customers.active() or game.scene.dialog() then return end
  tracker_draw()
end)
ui.on_draw(tracker_draw, "map")
function R.order_rows()
  local rows = {}
  for _, o in ipairs(R.pending()) do
    local w = when(o)
    rows[#rows + 1] = { label = ("%s: %d %s"):format(o.name or "?", o.qty or 0, o.kind_name or "?"), order = o.index, customer = o.customer,
                        value = function() return w end,
                        help = o.coming and "They are on their way: have it at hand" or o.days <= 0 and "They come for it when you open the store"
                               or "Have it in stock by then" }
  end
  if #rows == 0 then
    rows[1] = { label = "No orders", center = true, enabled = function() return false end, help = "Customers place them at the counter" }
  end
  return rows
end
local orders_page
function R.pages_sync()            -- the pages exist only while their rows are on; two pages share one pause entry
  local on = cfg.get("order_tracker") and true or false
  if on and not orders_page then
    orders_page = ui.page("pause", "Orders", {})
    orders_page.width = 400
    orders_page.on_open = function(p) p.rows = R.order_rows() end
    orders_page.draw = function(sx, by, row)
      local r = orders_page.rows[(row or 0) + 1]
      if r and r.customer then R.draw_portrait(r.customer, sx + 8, by + 104, 104) end
    end
  end
  if orders_page then orders_page.hidden = not on end
  ui.pause_label = (on and cfg.get("ledger") ~= "off") and "Notebook" or nil
end
ledger_sync()

-- ── 1.6 Buying or selling, while the price dial is up ──
-- Every customer machine shows the dial in state 6 and its confirmation (Okay! / Start Again) in 15.  Kind 0 = the customer sells to you (you pay); 1 = a request
-- ("something to …"), 2 = an item off your shelves, 4 / 5 = an order picked up: you sell.  3 (placing an order) has
-- no price.
local BANNER = {
  [0] = { "You are buying",  { face = "Comic Sans MS", px = 22, weight = 900, top = 0xffe9a0, bottom = 0xff8c1a, edge_rgb = 0x2a0c00, edge = 2, shadow = 2, fat = 1 } },
  sell  = { "You are selling", { face = "Comic Sans MS", px = 22, weight = 900, top = 0xe6ffd0, bottom = 0x4fc23a, edge_rgb = 0x061c06, edge = 2, shadow = 2, fat = 1 } },
}
BANNER[1], BANNER[2], BANNER[4], BANNER[5] = BANNER.sell, BANNER.sell, BANNER.sell, BANNER.sell
function R.banner()
  if not cfg.get("deal_banner") then return nil end
  local c = game.customers.active() and game.customers.current()
  if not c or (c.state ~= 6 and c.state ~= 15) then return nil end   -- 6 the dial, 15 its Okay! / Start Again box
  return BANNER[c.kind]
end
-- between the item's "Base Price" plate (ends y 196) and the dial's bubble (text from y 250), on the plate's centre
ui.on_draw(function()
  local b = R.banner()
  if not b then return end
  if R.deal_toasts then for _, t in ipairs(R.deal_toasts) do t.ticks = 0 end R.deal_toasts = nil end
  local l = ui.label(b[1], b[2])
  if l then ui.draw_label(l, 304, 216) else ui.text(304, 206, b[1], 0xff7f7f7f, 1, "c") end
end)

-- ── 1.5 Over-budget hint: requests and order pickups check your price against what the customer can pay ──
-- The game sends the customer away ("I, uh, forgot my purse") when the price is over 1.2 × their budget (× the
-- order's item count); the dial says so while you set it — after the first time it happened with that customer, or
-- always.  It says nothing about the price they would accept.
function R.over_budget()
  local mode = cfg.get("budget_hint")
  if mode == "off" then return nil end
  local c = game.customers.active() and game.customers.current()
  if not c or (c.state ~= 6 and c.state ~= 15) then return nil end
  local l = game.customers.limit()
  if not l or not l.over then return nil end
  if mode == "after_fail" and not (store.get("budget_miss") or {})["c" .. c.id] then return nil end
  return l
end
local OVER = { face = "Comic Sans MS", px = 15, weight = 900, top = 0xe6e9ff, bottom = 0x8f9bd8, edge_rgb = 0x10142a, edge = 2, shadow = 2, fat = 1 }
ui.on_draw(function()
  if not R.over_budget() then return end
  local l = ui.label("More than they can pay", OVER)     -- under the banner, above the dial's bubble
  if l then ui.draw_label(l, 304, 238) end
end)

-- ── 1.9 News away from the shop: the price news and fads in force, on the town map and in the Market's menu ──
-- Tear reads them out once, in the morning; the game shows them nowhere else.  One short line each: what and for how
-- long ("Longswords: price down, last day"); a fad keeps its sentence.
local RATE = { [2] = "price way up", [1] = "price up", [-1] = "price down", [-2] = "price crash" }
local function cap(x) return (x:gsub("^%l", string.upper)) end
function R.news_lines()
  if not cfg.get("news") then return {} end
  local t = {}
  for _, n in ipairs(game.news.active()) do
    local txt = n.text or ""
    local subj = txt:match("[Pp]rice of (.-) has %a+") or txt:match("Prices for (.-) are") or txt:match("market around (.-) has")
    local line = (RATE[n.rate] and subj) and (cap(subj) .. ": " .. RATE[n.rate]) or txt:gsub("[%s!%.]+$", "")
    local left = n.last_day and "last day" or ((n.days or 0) .. " days")
    t[#t + 1] = { text = line .. " (" .. left .. ")", rate = n.rate or 0 }
  end
  table.sort(t, function(a, b) return math.abs(a.rate) > math.abs(b.rate) end)   -- prices first, fads after
  return t
end
local function wrap(s, n)                  -- word wrap at n characters (the painted face is ~7 px a character)
  local rows, row = {}, ""
  for w in s:gmatch("%S+") do
    if #row > 0 and #row + 1 + #w > n then rows[#rows + 1] = row; row = w else row = #row > 0 and (row .. " " .. w) or w end
  end
  if #row > 0 then rows[#rows + 1] = row end
  return rows
end
local NEWS = { up = tk(13, 0xfff6a0, 0xff9a3a, 0x2a0c00), down = tk(13, 0xffffff, 0xb9c6ff, 0x14151c),
               fad = tk(13, 0xffffff, 0xffc0d8, 0x2a0018), head = tk(11, 0xffffff, 0xc4c9d8, 0x14151c) }
local function news_style(r) return r > 0 and NEWS.up or r < 0 and NEWS.down or NEWS.fad end
-- rows: {text, style} with long fads wrapped
function R.news_rows(width)
  local rows = {}
  for _, n in ipairs(R.news_lines()) do
    for _, r in ipairs(wrap(n.text, width or 44)) do rows[#rows + 1] = { r, news_style(n.rate) } end
  end
  return rows
end
-- the map: bottom right over the stone wall, right-aligned to the screen edge, the newest line at the bottom
ui.on_draw(function()
  local rows = R.news_rows(44)
  if #rows == 0 then return end
  ui.anchored("R", function()
    local y = 466 - 16 * (#rows - 1)
    local h = ui.label("Market news", NEWS.head)
    if h then ui.draw_label(h, 634 - h.w / 2, y - 15) end
    for _, r in ipairs(rows) do
      local l = ui.label(r[1], r[2])
      if l then ui.draw_label(l, 634 - l.w / 2, y) end
      y = y + 16
    end
  end)
end, "map")
-- the Market's menu (Buy / Sell / Leave): in the panel's empty rows under the options
ui.on_draw(function()
  local G = game.guild
  if not G.here() or not G.market() or G.mode() ~= 1 or #G.options() > 3 then return end
  local rows = R.news_rows(38)
  if #rows == 0 then return end
  local h = ui.label("Market news", NEWS.head)
  local y = 186
  if h then ui.draw_label(h, 460, y) end
  for i = 1, math.min(#rows, 5) do
    local l = ui.label(rows[i][1], rows[i][2])
    if l then ui.draw_label(l, 460, y + 2 + 16 * i) end
  end
end, "guild")

-- ── 1.10 Stats in the item box: gear's ATK / DEF / MAG / MDEF under its description ──
-- The game prints them only on the Item Details page (Button 3).  Same numbers, same wording (the +N included),
-- beside "Number possessed".
game.items.on_window(function(e)
  if not cfg.get("item_stats") or not e.gear or not e.priced then return end
  local t = game.items.stats_text(e.handle)
  if not t then return end
  -- under "Number possessed"; a long line moves left (the price trend owns the row's left end) and then shrinks,
  -- never reaching the "Button 3: Item Details" hint at the box's right edge
  local sc, w = 0.8, ui.measure(t, 0.8) or 0
  local x = 304
  if x + w > 438 then x = math.max(190, 438 - w) end
  if x + w > 438 then sc = 0.8 * (438 - x) / w end
  ui.text(e.x + x, e.y + 446, t, e.colour, sc, "l", "x1")
end)

-- ── 4.12 Save protection: the save pickers never start on another game's slot, and say so before writing over one ──
-- Retail starts the pause Save page on the last slot used (after New Game / New Game + / Survival: the game you came
-- from) and the ending's picker on file 001; its "Overwriting file" box is the same for your own game and another.
-- "This game" = the slots it was loaded from or saved into, or whose mod data names it (mod.game.save.run).
function R.save_pick(e)
  if not cfg.get("save_protection") then return nil end
  local S = game.save
  if e.where == "ending" then return S.free() end          -- keep the save you made before the ending
  local own = e.run and e.run.slot
  if own then return own ~= e.cursor and own or nil end
  return S.free()                                         -- a game not saved yet: the first empty file
end
function R.overwrite_box(e)
  if not cfg.get("save_protection") or e.same_run then return nil end
  local day = e.bank and e.bank.day
  return { text = ("File %03d holds another game%s.\nOverwrite it?"):format(e.slot + 1,
                   day and day >= 0 and (" (Day %d)"):format(day + 1) or ""), no = true }
end
game.save.on_picker(R.save_pick)
game.save.on_overwrite(R.overwrite_box)

-- ── 2.1 Saying no keeps your combo: declining is not a bad deal ──
-- Kept: turning down a seller (the only way is an offer they walk away from), a request answered "Nothing", an order
-- pickup without the goods.  Still ended: haggling back, over budget, an overpriced offer, the wrong item, a new
-- session.  (Refusing to take a new order never ended it in the first place.)
R.KEEP = { lowball = true, no_stock = true, no_goods = true }
function R.keeps_combo(e)          -- a deal event (on_deal) whose lost streak the row keeps
  return cfg.get("combo_keep") and e.kind == 0 and e.outcome == "walk_out" and not e.scripted
end
game.customers.on_combo_break(function(e)
  R.last_break = e
  if cfg.get("combo_keep") and R.KEEP[e.reason] then
    mod.log(("[combo] x%d kept (%s)"):format(e.combo, e.reason))
    return true
  end
end)

-- ── 2.2 Late order pickups: the customer comes back late instead of the order being lost ──
local function late_sync() game.orders.late_pickups(cfg.get("late_orders")) end
late_sync()

-- ── 2.3 Adventurers don't buy downgrades ──
-- Retail lets an adventurer take any shelf item they like and can afford, and wears it when ONE stat beats the old
-- piece and the total is at least two thirds of it (sum × 1.5 > old sum): a Worn Sword can replace a better sword.
-- With this on, "better" = a higher total (ATK + DEF + MAG + MDEF, the +N included) than what they wear in that slot:
-- they pass over shelf gear that is not, and keep their old piece if they pay for one anyway (a request, an order).
local CU = game.customers
local function total(h) local t = CU.stats4(h) return t[1] + t[2] + t[3] + t[4] end
-- the worn slot an item would go in (same family, wearable), its kept piece; nil = it fits none of their gear
function R.gear_slot(adv, h)
  local g = CU.gear(adv)
  if not g then return nil end
  for k = 0, 4 do
    local live = g.slots[k + 1]
    if live >= 0 and CU.can_wear(adv, k, h) and CU.same_family(live, h) then return k, g.keep[k + 1] end
  end
  return nil
end
function R.is_downgrade(adv, h)       -- true = they wear something at least as good in that slot
  local k, old = R.gear_slot(adv, h)
  return k ~= nil and total(h) <= total(old)
end
CU.on_want(function(e)
  if not cfg.get("gear_upgrades") or not e.adventurer or not e.handle or e.handle < 0 then return nil end
  if R.is_downgrade(e.adventurer, e.handle) then
    mod.log(("[gear] adventurer %d passes over %s (%d ≤ worn)"):format(e.adventurer, tostring(game.items.name(e.handle)), total(e.handle)))
    return false
  end
end)
function R.equip_answer(e)            -- on_equip's answer: nil = retail, false = not worn, k = worn in slot k
  local h, g = e.handle, e.gear
  if e.hint and g.slots[e.hint + 1] < 0 then return e.hint end          -- an empty slot: anything is better
  local k, old = R.gear_slot(e.adventurer, h)
  if k == nil and e.hint then k, old = e.hint, g.keep[e.hint + 1] end
  local ans = (k ~= nil and total(h) > total(old)) and k or false
  return ans
end
CU.on_equip(function(e)
  if not cfg.get("gear_upgrades") then return nil end
  local ans = R.equip_answer(e)
  mod.log(("[gear] adventurer %d paid for %s: %s (retail: %s)"):format(e.adventurer, tostring(game.items.name(e.handle)),
          ans and ("worn in slot " .. ans) or "kept their own", tostring(e.retail)))
  return ans
end)
R.gear_total = total

-- ── 3.1 Debt size: Relaxed 75 % / Standard / Steep 150 % of every payment, fixed for a game when it starts ──
-- The row is what NEW games start with; a game keeps the size it began with (kept with its mod data), and a save
-- from before the mod (or from a game started with the row on Standard) stays Standard.
R.DEBT = { relaxed = 0.75, standard = 1, steep = 1.5 }
local NEW_RUN = { new = true, ng_plus = true, survival = true }
function R.debt_size()
  local d = store.get("debt")              -- (the day summary runs with the scene id at 0: store.active() is false there)
  if d ~= nil then return d end
  if not store.active() then return cfg.get("debt") end
  do
    local run = game.save.run()
    if not run then return "standard" end
    d = NEW_RUN[run.start] and cfg.get("debt") or "standard"     -- a game started before the mod: Standard
    store.set("debt", d)
    if d ~= "standard" then mod.log("[debt] this game's payments: " .. d) end
  end
  return d
end
-- the scale is native (the day summary that fixes the night's amount runs where Lua doesn't): set it whenever this
-- game's size is known to have changed
local DEBT_FRAC = { relaxed = { 3, 4 }, standard = { 1, 1 }, steep = { 3, 2 } }
local debt_now, carry_now
function R.debt_sync()
  local d = R.debt_size()
  if d ~= debt_now then
    local f = DEBT_FRAC[d] or DEBT_FRAC.standard
    if game.debt.scale(f[1], f[2]) then debt_now = d end
  end
  local c = store.get("carry") or 0
  if c ~= carry_now and game.debt.add(c) then carry_now = c end
end

-- ── 3.2 Tear's extension: once a loop, a short payment night (weeks 1–4) with 75 % of it in hand is forgiven ──
-- The countdown still takes everything you have; Tear adds the rest + 25 % to next week's payment.  The final payment
-- has none.  Kept with the save: the carried amount and the loop it was used in.
R.EXT_MIN, R.EXT_FEE = 0.75, 1.25
local EXT = tk(15, 0xffffff, 0xffc0d8, 0x2a0018)
game.debt.on_short(function(e)
  if not cfg.get("extension") or e.mode == 3 then return nil end
  local loop = game.events.loop() or 0
  if store.get("ext_loop") == loop then mod.log("[debt] short: the extension was used this loop") return nil end
  if (e.gold_before or 0) < e.due * R.EXT_MIN then mod.log(("[debt] short: %d in hand, under 75%% of %d"):format(e.gold_before or 0, e.due)) return nil end
  local carry = math.ceil((e.due - (e.paid or 0)) * R.EXT_FEE)
  store.set("carry", carry); store.set("ext_loop", loop); store.set("carry_day", e.day)
  R.debt_sync()
  mod.log(("[debt] extension: %d of %d paid, %d added to next week"):format(e.paid or 0, e.due, carry))
  ui.toast(("Tear covers you this once: %s pix more next week"):format(commas(carry)), { id = "rebalance.ext", y = 120, ticks = 600, style = EXT })
  return true
end)
function R.carry_tick()                 -- the carried amount is paid with the next full payment
  local c = store.get("carry") or 0
  if c > 0 then
    local due, paid = game.debt.due() or 0, game.debt.paid() or 0
    local new_loop = store.get("ext_loop") ~= (game.events.loop() or 0)        -- a game over started the loop again
    if new_loop or (due > 0 and paid >= due and game.calendar.day() ~= store.get("carry_day")) then
      store.set("carry", 0); store.set("carry_day", nil)
      mod.log("[debt] the extension is paid off")
    end
  end
  R.debt_sync()
end
mod.on_frame(function() if mod.frame() % 30 == 0 then R.carry_tick() end end)
store.on_load(function() R.debt_sync() end)

-- ── 2.7 Discard at home: retail's own Throw Away (dungeon floors only) offered in the shop's pause Items page too ──
local function discard_sync() game.inventory.discard_at_home(cfg.get("discard")) end
discard_sync()

-- ── 2.8 Window table fix: after the second expansion the window table's fourth place can't be reached (game bug) ──
local function window_sync() game.shop.fix_window_table(cfg.get("window_table")) end
window_sync()

-- ── 4.8 Autosave: each morning, the game is saved to File 100 (its own file: never over a save of yours) ──
-- On the day's first free moment in the shop (after the morning's scenes), retail's own save writes this game into
-- File 100 if that file is empty or holds an autosave; a file you saved there yourself is left alone (and the row says
-- so once).  Load it from the title's Load like any file.  Continue still starts from your own last file.
R.AUTOSAVE_SLOT = 99
local autosaved_day, autosave_warned = nil, false
local AUTO = tk(14, 0xffffff, 0xc9d4ff, 0x14151c)
function R.autosave_ok(slot)
  slot = slot or R.AUTOSAVE_SLOT
  local occupied = (game.save.bank(slot) or {}).occupied
  return not occupied or game.save.tag(slot) == "autosave"
end
function R.autosave_tick()
  if not cfg.get("autosave") or not store.active() then return end
  if not (game.scene.id() == 1 and game.scene.free_roam()) or game.customers.active() or game.scene.dialog() then return end
  if game.dungeon.here() or game.time.on_map() then return end
  local day = game.calendar.day()
  if not day or day == autosaved_day then return end
  autosaved_day = day
  if not R.autosave_ok() then
    if not autosave_warned then
      autosave_warned = true
      ui.toast("Autosave off: File 100 holds a save of yours", { id = "rebalance.autosave", y = 160, ticks = 300, style = AUTO })
    end
    return
  end
  if game.save.write(R.AUTOSAVE_SLOT, { tag = "autosave" }) then
    mod.log(("[autosave] day %d → File %03d"):format(day + 1, R.AUTOSAVE_SLOT + 1))
    ui.toast(("Autosaved to File %03d"):format(R.AUTOSAVE_SLOT + 1), { id = "rebalance.autosave", y = 160, ticks = 180, style = AUTO })
  end
end
function R.autosave_forget() autosaved_day = nil end   -- tests: as if the day had just begun
mod.on_frame(function() if mod.frame() % 20 == 0 then R.autosave_tick() end end)
store.on_load(function(reason) autosaved_day = (reason == "load") and game.calendar.day() or nil end)   -- not straight after a load

-- ── 2.6 Fusion: say which copies it takes, and let you keep your best ones ──
-- The game takes the best +N copy of each ingredient first (the result's +N is what the copies add up to, at most 15).
-- "Plain Copies" takes the lowest +N copies instead (a weaker result, your good copies kept).  Either way the box says
-- what will be used: "Uses Iron Sword+3, Slime Liver x2" (the result stays the game's surprise).
local function fusion_sync() game.guild.fusion_policy(cfg.get("fusion") == "plain" and "plain" or nil) end
fusion_sync()
function R.fusion_uses(plan)
  local order, count = {}, {}
  local uses = {}
  for i, h in ipairs(plan.uses) do uses[i] = h end
  table.sort(uses, function(a, b)                       -- copies with a +N first (the ones worth knowing about)
    local pa, pb = bit.band(a, 0xf), bit.band(b, 0xf)
    if pa ~= pb then return pa > pb end
    return a < b
  end)
  for _, h in ipairs(uses) do
    local n = game.items.name(h) or "?"
    if not count[n] then order[#order + 1] = n; count[n] = 0 end
    count[n] = count[n] + 1
  end
  local t = {}
  for _, n in ipairs(order) do t[#t + 1] = count[n] > 1 and (n .. " x" .. count[n]) or n end
  local line = "Uses " .. table.concat(t, ", ")
  if #line > 44 then line = line:sub(1, 41) .. "..." end
  return line, plan.plus
end
game.guild.on_fusion_box(function(e)
  if cfg.get("fusion") == "off" or not e.recipe then return nil end
  local plan = game.guild.fusion_plan(cfg.get("fusion") == "plain" and "plain" or "retail", e.recipe)
  if not plan or plan.short or #plan.uses == 0 then return nil end
  local line, plus = R.fusion_uses(plan)
  R.last_fusion = { line = line, plus = plus, uses = plan.uses }
  local head, tail = (e.text or ""):match("^(.-)<BR>(.*)$")        -- retail's own words kept (an unknown result stays hidden)
  if not head then return nil end
  return head .. " " .. tail .. "<BR>" .. line                   -- the box has two rows: "Fusing Helm. Continue?" / Uses
end)

-- ── 4.11 Shorter expeditions: a dungeon run costs 1 period instead of 2 ──
local function trips_sync() game.time.short_trips(cfg.get("short_trips")) end
trips_sync()

-- ── Dungeons: 4.1 companions out of the way, 4.2 drop labels, 4.3 boss bar (display only) ──
local D, P, CAM, mem = game.dungeon, game.party, game.camera, mod.mem
local ACT_BASE, ACT_STRIDE = 0x76b970, 0xba4
-- 4.1: Recette (party slot 1) and Tear (2) follow the adventurer (0).  Faded = when either one's sprite is over the
-- adventurer or an enemy on screen, drawn at 30 % (eased); Hidden = never drawn.  The game itself is untouched.
local FADE_TO, FADE_STEP = 80, 20
local comp_alpha = { 255, 255 }
local function screen_of(x, y, z) local sx, sy, front = CAM.project(x, y, z) return front and sx, sy end
local function overlaps(slot)
  local p = P.pos(slot)
  if not p[1] then return false end
  local cx, cy = screen_of(p[1], p[2] + 1.2, p[3])
  if not cx then return false end
  local function near(x, y, z, w, h)
    local sx, sy = screen_of(x, y + 1.0, z)
    return sx and math.abs(sx - cx) < (w or 46) and math.abs(sy - cy) < (h or 70)
  end
  local l = P.pos(0)
  if l[1] and near(l[1], l[2], l[3]) then return true end
  for i = 0, 127 do
    local b = ACT_BASE + i * ACT_STRIDE
    local use = mem.read_i32(b + 0x428) or 0
    if use == 1 and (mem.read_f32(b + 0x42c) or 0) > 0 then
      if near(mem.read_f32(b + 0x3f0), mem.read_f32(b + 0x3f4), mem.read_f32(b + 0x3f8), 56, 80) then return true end
    end
  end
  return false
end
function R.companions_step()          -- once per drawn dungeon frame: the alpha for next frame's sprites
  local mode = cfg.get("companions")
  for k = 1, 2 do
    local want = mode == "hidden" and 0 or (mode == "faded" and overlaps(k)) and FADE_TO or 255
    local a = comp_alpha[k]
    if mode == "hidden" or mode == "shown" then a = want
    elseif a < want then a = math.min(want, a + FADE_STEP) else a = math.max(want, a - FADE_STEP) end
    comp_alpha[k] = a
    P.set_alpha(k, a)
  end
end
local comp_live = false
mod.on_frame(function()               -- out of a dungeon (the shop shares the party slots): as the game draws them
  if comp_live and not D.here() then
    comp_live = false
    comp_alpha = { 255, 255 }
    P.set_alpha(1, 255); P.set_alpha(2, 255)
  end
end)

-- 4.2: names over the items lying near the adventurer.  "New!" = not in the encyclopedia and not in the bag (the
-- book is only written when the trip ends).
local LABEL_RANGE = 6.0
local DROP = tk(12, 0xffffff, 0xd8ecff, 0x101828)
local DROP_SEL = tk(13, 0xfff6a0, 0xffc040, 0x2a0c00)
local NEW = tk(11, 0xffe6f0, 0xff5f9a, 0x2a0018)
local seen_cache, seen_at = {}, 0
local function is_new(id)
  local f = mod.lockstep and mod.lockstep.frame and mod.lockstep.frame() or 0
  if f - seen_at > 120 or f < seen_at then seen_cache, seen_at = {}, f end
  local v = seen_cache[id]
  if v == nil then
    v = not game.encyclopedia.seen(id)
    if v then for _, h in ipairs(game.inventory.bag() or {}) do if h.id == id then v = false break end end end
    seen_cache[id] = v
  end
  return v
end
function R.drop_labels()             -- {text, new, reach, x, y} for the drops in range (tests)
  local out = {}
  local l = P.pos(0)
  if not l[1] then return out end
  for _, d in ipairs(D.drops()) do
    if d.state ~= 2 then
      local dx, dz = d.x - l[1], d.z - l[3]
      if dx * dx + dz * dz < LABEL_RANGE * LABEL_RANGE then
        local sx, sy, front = CAM.project(d.x, d.y + 1.3, d.z)
        if front and sx > -40 and sx < 680 and sy > 0 and sy < 480 then
          out[#out + 1] = { text = game.items.name(d.handle) or "?", new = not d.unappraised and is_new(d.id), reach = d.reach, x = sx, y = sy }
        end
      end
    end
  end
  return out
end

-- 4.10 Kinder completion: an enemy's own drops that you have never found (not in the book, not in the bag) come ×2
-- or ×3 as often.  Retail rolls one number against five chances (two fixed lists, the enemy's normal / rare / rarer
-- item, nothing); the chances of its unfound items are multiplied for that roll, taken from "nothing" (all five
-- together never pass 100 %).  Items you have already found keep their odds: no money engine.
R.ODDS = { x1 = 1, x2 = 2, x3 = 3 }
function R.drop_weights(e, mult, new)
  if mult <= 1 then return nil end
  local w, changed = {}, false
  for k = 0, 4 do w[k] = e.weights[k] end
  for r = 0, 2 do
    local id = e.items[r]
    if id and id > 0 and new(id) and w[2 + r] > 0 then w[2 + r] = w[2 + r] * mult; changed = true end
  end
  if not changed then return nil end
  local sum = w[0] + w[1] + w[2] + w[3] + w[4]
  if sum > 1 then                         -- the multiplied ones give way so the five fit in 100 %
    local fixed, grown = 0, 0
    for k = 0, 4 do if w[k] ~= e.weights[k] then grown = grown + w[k] else fixed = fixed + w[k] end end
    local f = math.max(0, (1 - fixed) / grown)
    for k = 0, 4 do if w[k] ~= e.weights[k] then w[k] = w[k] * f end end
  end
  return w
end
D.on_drop(function(e)
  local mult = R.ODDS[cfg.get("completion")] or 1
  if mult <= 1 then return nil end
  local w = R.drop_weights(e, mult, is_new)
  if w then R.last_drop = { type = e.type, before = e.weights, after = w } end
  return w
end)

-- …and chests: the chest's tier stays the game's; within it, unfound items weigh ×2 / ×3 (the pick is redrawn from the
-- game's own random state, read and never advanced, so a replay stays a replay).
function R.chest_pick(c, mult, new, seed)
  local total, ws = 0, {}
  for i, x in ipairs(c) do ws[i] = x.w * (new(x.id) and mult or 1); total = total + ws[i] end
  if total <= 0 then return nil end
  local u = (bit.band(bit.bxor(seed * 1103515245 + 12345, bit.rshift(seed, 7)), 0x7fffffff) % 100000) / 100000 * total
  for i, x in ipairs(c) do u = u - ws[i]; if u < 0 then return x.id end end
  return c[#c].id
end
D.on_chest(function(e)
  local mult = R.ODDS[cfg.get("completion")] or 1
  if mult <= 1 then return nil end
  local seed = bit.bxor(D.rng_state() or 0, e.id * 2654435761 % 4294967296, math.floor((e.x or 0) * 1000))
  local id = R.chest_pick(e.candidates, mult, is_new, seed)
  R.last_chest = { tier = e.tier, retail = e.id, id = id }
  return id
end)

-- 4.6 Bosses drop more: a boss's kill also drops one of its own items, always (retail: at most one, and on a boss
-- floor a 45 % chance: 30 normal / 10 rare / 5 rarer — the extra one is picked with the same proportions, from the
-- game's own random numbers, so a replay stays a replay).
D.on_drop_done(function(e)
  if not cfg.get("boss_drops") or not e.boss then return end
  local r = D.rand() % 45
  local rarity = r < 30 and 0 or r < 40 and 1 or 2
  local id = e.items[rarity]
  if not id or id <= 0 then id = e.items[0] end
  if id and id > 0 and D.spawn_drop(e.x, e.y + 0.5, e.z, id, false) then
    mod.log(("[boss] extra drop: %s (rarity %d)"):format(tostring(game.items.name(game.items.make(id, 0))), rarity))
    R.last_boss_drop = { id = id, rarity = rarity }
  end
end)

-- 4.9 Quick heal: Button 4 on a dungeon floor eats the bag's food that best fits the HP you are missing (the smallest
-- heal that covers it, else the biggest), as the pause menu's Use would — only when the menu's Use would be allowed.
-- Button 4 is not read on a dungeon floor by the game (only the shop's camera uses it).
function R.heal_pick(bag, missing, heals)
  local best, best_hp, big, big_hp
  for _, h in ipairs(bag) do
    local hp = heals(h)
    if hp > 0 then
      if hp >= missing and (not best or hp < best_hp) then best, best_hp = h, hp end
      if not big or hp > big_hp then big, big_hp = h, hp end
    end
  end
  return best or big
end
local HEAL = tk(14, 0xffffff, 0xd8ffd0, 0x0c1c06)
mod.on_tick(function()
  if not cfg.get("quick_heal") or not D.here() then return end
  if bit.band(mod.mem.read_u16(0x73dddd4) or 0, 0x80) == 0 then return end
  local st = D.heal_state()
  if not st.can then return end
  local missing = st.max_hp - st.hp
  if missing < 1 then ui.toast("HP is full", { id = "rebalance.heal", y = 120, ticks = 90, style = HEAL }) return end
  local bag = {}
  for i = 0, (mod.mem.read_i32(0x5c5a98) or 0) - 1 do
    local h = mod.mem.read_i32(0x438b5ec + 4 * i)
    if not h or h == -1 then break end
    bag[#bag + 1] = h
  end
  local h = R.heal_pick(bag, missing, function(x) if not D.is_food(x) then return 0 end return (select(1, D.heals(x))) end)
  if not h then ui.toast("No food in the bag", { id = "rebalance.heal", y = 120, ticks = 120, style = HEAL }) return end
  local dhp = D.use_item(h)
  if dhp then
    R.last_heal = { handle = h, hp = dhp }
    mod.log(("[heal] %s: HP +%d"):format(tostring(game.items.name(h)), dhp))
  end
end)

-- 4.5 Dungeon insurance (our version; the HD Edition only teased the name): on the way into a dungeon the fee is
-- taken (by dungeon: 500 / 1,500 / 4,000 / 10,000 / 25,000 pix; not insured if you can't pay it).  After a defeat you
-- pick your items as usual, and then your three most valuable other bag items come home too.
R.INSURANCE_FEE = { [0] = 500, 1500, 4000, 10000, 25000 }
R.INSURANCE_KEEP = 3
local insured, armed = nil, false
local INS = tk(14, 0xffffff, 0xc9d4ff, 0x14151c)
mod.on_tick(function()
  local scene = mod.mem.read_i32(0x438b1c0) or 0
  if scene == 11 then armed = true end                   -- the Adventurers' Guild: the next dungeon entry is a departure
  local here = D.here()
  if scene == 8 or (scene == 1 and not here) then insured = nil end   -- the town map or the shop (scene 1 is the dungeon too)
  if here and armed then
    armed = false
    if not cfg.get("insurance") then return end
    local fee = R.INSURANCE_FEE[D.id() or 0] or 25000
    local bank = 0x44e3798 + (mod.mem.read_i32(0x438b1e0) or 0) * 0x2dfc8
    local gold = mod.mem.read_i32(bank + 12) or 0
    if gold >= fee then
      mod.mem.write_i32(bank + 12, gold - fee)
      insured = { fee = fee, dungeon = D.id() }
      ui.toast(("Insured for this trip: %s pix"):format(commas(fee)), { id = "rebalance.ins", y = 120, ticks = 240, style = INS })
      mod.log(("[insurance] dungeon %d: %d pix"):format(D.id() or -1, fee))
    else
      insured = nil
      ui.toast(("Not insured: the fee is %s pix"):format(commas(fee)), { id = "rebalance.ins", y = 120, ticks = 240, style = INS })
    end
  end
end)
function R.insurance_pick(bag, kept, n, price)
  local skip, t = {}, {}
  for _, h in ipairs(kept) do skip[h] = (skip[h] or 0) + 1 end
  for _, h in ipairs(bag) do
    if skip[h] and skip[h] > 0 then skip[h] = skip[h] - 1
    elseif bit.band(h, 0x20) == 0 then t[#t + 1] = h end
  end
  table.sort(t, function(a, b)
    if price(a) ~= price(b) then return price(a) > price(b) end
    return bit.band(a, 0xf) > bit.band(b, 0xf)              -- the same item: the better copy
  end)
  local out = {}
  for i = 1, math.min(n, #t) do out[i] = t[i] end
  return out
end
D.on_leave(function(e)
  local ins = insured
  insured = nil
  if not ins or e.kind ~= 1 or e.keep_all then return end
  local function price(h) local r = game.items.get(bit.rshift(h, 6)) return r and r.price or 0 end
  local more = R.insurance_pick(e.bag, e.kept, R.INSURANCE_KEEP, price)
  local names = {}
  for _, h in ipairs(more) do if D.keep(h) then names[#names + 1] = game.items.name(h) or "?" end end
  R.last_insurance = { kept = more }
  mod.log("[insurance] kept after a defeat: " .. table.concat(names, ", "))
  if #names > 0 then ui.toast("Insurance brought home: " .. table.concat(names, ", "), { id = "rebalance.ins", y = 120, ticks = 420, style = INS }) end
end)

-- 4.4 Boss retry (HD Edition): a defeat on a boss floor asks "Retry this floor?" before the result screen.  Yes = the
-- floor again from its start (retail's own floor change to the same floor: the boss and its intro come back) with the
-- bag, HP / SP, level, exp and gear it began with; No = the game's own defeat (Tear's line, the result screen, its keep
-- rule).  The floor's start is snapshotted on its first tick in play; a retry keeps it (retry as often as you like).
-- Needs loader API 1.19 (feature-detected).
R.RETRY_ASK_AT = 90                                      -- floor-end tick: after the defeat voice (60), before 118
local retry = { snap = nil, key = nil, box = nil, go = false }
R.retry = retry
mod.on_tick(function()
  if not (cfg.get("boss_retry") and D.snapshot and ui.yes_no) then retry.snap = nil return end
  if not D.here() then retry.snap, retry.key, retry.box, retry.go = nil, nil, nil, false return end
  local kind, timer = D.floor_end()
  local key = (D.id() or -1) * 1000 + (D.floor() or -1)
  if retry.go then                                       -- the loader was busy: hold the defeat and ask again
    D.hold_floor_end(R.RETRY_ASK_AT)
    if D.reload_floor() then
      retry.go = false
      mod.log(("[retry] dungeon %d floor %d again"):format(D.id() or -1, (D.floor() or -1) + 1))
    end
    return
  end
  if kind == 0 and key ~= retry.key then               -- a new floor (a retry keeps its floor's snapshot)
    retry.key, retry.box = key, nil
    retry.snap = D.boss_floor() and D.snapshot() or nil
    if retry.snap then mod.log(("[retry] floor start saved: dungeon %d floor %d, HP %d"):format(retry.snap.dungeon or -1, (retry.snap.floor or -1) + 1, retry.snap.hp or -1)) end
  end
  if kind ~= 1 or not retry.snap or retry.snap.floor ~= D.floor() or retry.box == false then return end
  if retry.box == nil then
    if timer < R.RETRY_ASK_AT or ui.yes_no_up() then return end
    ui.yes_no("Retry this floor from the start?")
    retry.box = true
  end
  D.hold_floor_end(R.RETRY_ASK_AT)
  local yes = ui.yes_no_poll(mod.input.mask())
  if yes == true then
    D.restore(retry.snap)
    R.retries = (R.retries or 0) + 1
    retry.go, retry.box = true, nil
    if D.reload_floor() then
      retry.go = false
      mod.log(("[retry] dungeon %d floor %d again"):format(D.id() or -1, (D.floor() or -1) + 1))
    end
  elseif yes == false then
    retry.box = false
    D.hold_floor_end(117)                                -- the game's own defeat from here
  end
end)

-- 4.3: the boss's HP on boss floors, a bar at the top middle of the screen (retail's own plate only shows the last
-- enemy hit, for 3 seconds).  Bar pieces from retail's ene_hp2.tga; one bar per boss alive (pairs, the golem's hands).
local BOSS_LV = tk(12, 0xffffff, 0xffd0d0, 0x2a0000)
function R.boss_rows()
  if not cfg.get("boss_bar") or not D.boss_floor() then return {} end
  if (D.hud_slide() or 0) > 0.5 then return {} end         -- the intro slides the HUD away: so does the bar
  local t = {}
  for _, b in ipairs(D.bosses()) do
    if b.ai ~= 8 then t[#t + 1] = b end
  end
  return t
end
local function boss_draw()
  local rows = R.boss_rows()
  local atlas = ui.slot("bmp/ene_hp2.tga")
  local n = math.min(#rows, 3)
  for i = 1, n do
    local b = rows[i]
    -- top middle, under the gold / day HUD's band and clear of retail's own plate (top right): the bottom of the
    -- screen is the party HUD and the floor plate
    local W, H = 240, 12
    local x, y = 200, 78 + (i - 1) * 20
    local f = math.max(0, math.min(1, (b.bar or b.hp) / math.max(b.max_hp or 1, 1)))
    if atlas then
      ui.quad(atlas, x, y, W, H, 56, 148, 263, 167)
      ui.quad(atlas, x, y, W * f, H, 56, 84, 56 + 207 * f, 103)
    else
      ui.fill(x - 1, y - 1, W + 2, H + 2, 0xff2a0a0a); ui.fill(x, y, W * f, H, 0xffd03030)
    end
    local lv = ui.label(("Lv %d"):format((b.level or 0) + 1), BOSS_LV)
    if lv then ui.draw_label(lv, x - 6 - lv.w / 2, y + H / 2) end
    local hp = ui.label(("%d/%d"):format(math.ceil(b.hp), math.floor(b.max_hp or 0)), BOSS_LV)
    if hp then ui.draw_label(hp, x + W + 6 + hp.w / 2, y + H / 2) end
  end
end

ui.on_draw(function()
  if not D.here() then return end
  comp_live = true
  R.companions_step()
  if cfg.get("drop_labels") then
    for _, l in ipairs(R.drop_labels()) do
      local lab = ui.label(l.text, l.reach and DROP_SEL or DROP)
      if lab then
        ui.draw_label(lab, l.x, l.y)
        if l.new then
          local nl = ui.label("New!", NEW)
          if nl then ui.draw_label(nl, l.x, l.y - lab.h / 2 - 6) end
        end
      end
    end
  end
  boss_draw()
end, "dungeon")

-- ── 1.4 Honest tutorial: Tear's selling lesson (tuto1) says what the game rewards ──
-- The shipped lesson says "stores sell at about 30% over base" and teaches haggling down.  The game pays the
-- opposite: an offer the customer takes at once gives the most EXP (and a Just Combo), the closer to their own
-- price the more reputation, and reputation is what grows their wallet.  Same voice, rows of ≤ 26 characters.
-- {lesson, record, shipped text's start, new text}; the lesson also plays as Tear's Selling Lecture.
R.TUTO = {
  { 0, 97,  "A large number of stores",   "Here is a secret: a price<BR>the customer takes at<BR>once is worth the most." },
  { 0, 98,  "It is not a hard and fast",  "Their first yes earns you<BR>far more experience, and<BR>their trust in us grows." },
  { 0, 99,  "... Usually.",               "Trust is what fills their<BR>wallets, too." },
  { 0, 100, "If you can manage to go",    "Every haggle costs you<BR>some of that. So aim near<BR>what they will accept," },
  { 0, 101, "you do not want to risk",    "and you will rarely need<BR>to haggle at all!" },
}
local tuto_done = false
local function tuto_apply()
  local on = cfg.get("honest_tutorial")
  local all = true
  for _, t in ipairs(R.TUTO) do
    if on then all = game.text.tuto_set(t[1], t[2], t[4], t[3]) and all else game.text.tuto_set(t[1], t[2], nil) end
  end
  tuto_done = all or not on
end
mod.on_frame(function()               -- the lesson table loads after the mods start: retry until it is there
  if not tuto_done and mod.frame() % 60 == 0 then tuto_apply() end
end)

-- First-time tips: the first Just price, Near pin, Just Combo and boom of this game, explained once on a card with
-- Tear's face after the customer leaves.  Which ones were shown is kept with the save.
R.TIPS = {
  just  = { "Just price! You named almost", "exactly what they had in mind:", "the most reputation and EXP." },
  near  = { "Near pin: close to their own", "price. A little reputation", "and some extra EXP." },
  combo = { "Just Combo: first offers taken", "one after another add EXP.", "A haggle or a walk-out ends it." },
  boom  = { "A boom! Everyone wants one", "kind of item for a few days.", "Stock it and price it high." },
}
local tip_queue, tip_now = {}, nil
local function tip(id)
  if not cfg.get("honest_tutorial") or not store.active() then return end
  local seen = store.get("tips") or {}
  if seen[id] then return end
  seen[id] = true
  store.set("tips", seen)
  tip_queue[#tip_queue + 1] = id
end
R.tip = tip
game.customers.on_deal(function(e)
  if e.outcome ~= "accept" or e.scripted then return end
  if e.grade == 1 then tip("just") elseif e.grade == 2 then tip("near") end
  if (e.combo or 0) >= 2 then tip("combo") end
end)
game.orders.on_morning(function()
  for _, n in ipairs(game.news.active()) do if n.rate == 0 then tip("boom") end end
end)
local TIP = tk(13, 0xffffff, 0xffe0a0, 0x2a0c00)
local TIP_TICKS, TIP_IN, TIP_OUT = 480, 15, 30
local TIP_FACE, TIP_PAD, TIP_LINE = 64, 8, 19
local function argb(a, rgb) return bit.bor(bit.lshift(math.floor(math.max(0, math.min(1, a)) * 255), 24), rgb) end
-- the card's geometry for a tip: {x, y, w, h, face {x, y, s}, lines {label, cx, cy}} (virtual 640×480, left side)
function R.tip_layout(id)
  local lines = R.TIPS[id]
  if not lines then return nil end
  local labs, tw = {}, 0
  for i, l in ipairs(lines) do
    labs[i] = ui.label(l, TIP)
    if labs[i] then tw = math.max(tw, labs[i].w) end
  end
  local th = #lines * TIP_LINE
  local h = math.max(TIP_FACE, th) + 2 * TIP_PAD
  local w = TIP_PAD + TIP_FACE + TIP_PAD + tw + TIP_PAD + 4
  local x, y = 8, 300
  local t = { x = x, y = y, w = w, h = h, face = { x = x + TIP_PAD, y = y + (h - TIP_FACE) / 2, s = TIP_FACE }, lines = {} }
  local cx = x + TIP_PAD + TIP_FACE + TIP_PAD + tw / 2 + 2      -- the text block centred in the space right of the face
  local y0 = y + (h - th) / 2 + TIP_LINE / 2
  for i, lab in ipairs(labs) do t.lines[i] = { lab, cx, y0 + (i - 1) * TIP_LINE } end
  return t
end
local function tip_draw(id, a)
  local t = R.tip_layout(id)
  if not t then return end
  ui.anchored("L", function()            -- one alpha for every piece: the card, its frame, the face and the text
    ui.fill(t.x - 2, t.y - 2, t.w + 4, t.h + 4, argb(a, 0xc89a48))
    ui.fill(t.x, t.y, t.w, t.h, argb(a * 0.88, 0x180c04))
    local f = R.portrait_path and R.portrait_path("bmp/ivent/02tear_00.tga")
    if f then
      ui.fill(t.face.x - 1, t.face.y - 1, t.face.s + 2, t.face.s + 2, argb(a, 0x8a6a30))
      ui.fill(t.face.x, t.face.y, t.face.s, t.face.s, argb(a, 0x3a3550))
      ui.quad(f.slot, t.face.x, t.face.y, t.face.s, t.face.s, f.u0, f.v0, f.u0 + f.side, f.v0 + f.side, argb(a, 0xffffff))
    end
    for _, l in ipairs(t.lines) do ui.draw_label(l[1], l[2], l[3], argb(a, 0xffffff)) end
  end)
end
R.tip_draw = tip_draw
function R.tip_preview(id) tip_queue[#tip_queue + 1] = id end      -- tests / screenshots: show one now
ui.on_draw(function()
  if not tip_now and #tip_queue > 0 and not game.customers.active() and not game.scene.dialog() then
    tip_now = { id = table.remove(tip_queue, 1), age = 0 }
  end
  if not tip_now then return end
  tip_now.age = tip_now.age + 1
  if tip_now.age > TIP_TICKS then tip_now = nil return end
  tip_draw(tip_now.id, math.min(1, tip_now.age / TIP_IN, (TIP_TICKS - tip_now.age) / TIP_OUT))
end)

-- ── 3.3 Skip what you have seen: from the second loop, a scene already watched fast-forwards by itself ──
-- Retail's own fast-forward (Button 3 held on a seen scene: every command still runs, the scene ends the normal way),
-- turned on for you.  Holding Button 4 while it plays watches it instead.
local watch_g, watch_s
game.events.fast_forward(function(e)
  if not cfg.get("skip_seen") or not e.seen or (e.loop or 0) < 1 then return false end
  if bit.band(game.events.held(), 0x80) ~= 0 then watch_g, watch_s = e.group, e.sub end
  if watch_g == e.group and watch_s == e.sub then return false end
  return true
end)

cfg.on_change(function(key)
  if key == "ledger" or key == "order_tracker" then ledger_sync() end
  if key == "late_orders" then late_sync() end
  if key == "short_trips" then trips_sync() end
  if key == "discard" then discard_sync() end
  if key == "window_table" then window_sync() end
  if key == "fusion" then fusion_sync() end
  if key == "honest_tutorial" then tuto_apply() end
end)
