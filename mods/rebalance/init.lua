-- rebalance — Rebalance + QoL (design: docs/mods/rebalance.md).  The mod holds policy and numbers; everything it
-- needs from the engine is loader API (mod.config pages + presets, mod.store, pause-menu pages, mod.game.*).
-- Built so far: 1.1 customer ledger, 1.2 deal history, 1.3 deal result line, 1.5 over-budget hint, 1.6 buying /
-- selling banner, 1.7 time cost on the town map, 1.8 order reminders, 1.9 news away from the shop, 1.10 stats in the
-- item box, 4.12 save protection.
local ui, cfg, game, store = mod.ui.native, mod.config, mod.game, mod.store
if not (ui and ui.toast and cfg.page and game.customers and game.customers.limit and game.orders and game.time
        and game.save and game.save.on_picker and game.items.on_window and game.news.text) then
  mod.log("needs loader API 1.15") return
end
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
  local p = portraits[id]
  if p ~= nil then return p or nil end
  local path = game.customers.portrait and game.customers.portrait(id)
  if not path or not mod.assets.load then portraits[id] = false return nil end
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
    if (e.combo_lost or 0) > 0 then d[#d + 1] = { "Combo x" .. e.combo_lost .. " lost", DEAL.note } end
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
function R.reminders(orders)
  local lines = {}
  for _, o in ipairs(orders or game.orders.list()) do
    if o.days < 0 then lines[#lines + 1] = "Order overdue: " .. order_text(o)
    elseif o.days == 0 then lines[#lines + 1] = "Order due today: " .. order_text(o)
    elseif o.days == 1 then lines[#lines + 1] = "Order due tomorrow: " .. order_text(o) end
  end
  return lines
end
local REMIND = { face = "Comic Sans MS", px = 16, weight = 900, top = 0xffffff, bottom = 0xffc0d8, edge_rgb = 0x2a0018, edge = 2, shadow = 2, fat = 1 }
local function remind(orders)
  if not cfg.get("order_reminders") then return end
  R.last_reminders = R.reminders(orders)
  for i, l in ipairs(R.last_reminders) do ui.toast(l, { id = "rebalance.order" .. i, y = 132, ticks = 480, style = REMIND }) end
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
  if c.dungeon == 3 then
    return "A dungeon run from here takes 3 periods" .. ends_day(3) .. ". 2 for the run, 1 for the stop you made"
  elseif c.dungeon then
    return "A dungeon run takes 2 periods" .. ends_day(2) .. ". A stop on the way back takes 1 more"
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
  -- top middle of the map, a little in from the edge: one row per sentence (short rows stay clear of the clock and
  -- gold HUD on the left at 4:3); an order due today goes on the row under them
  local x, y = 344, 60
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

cfg.on_change(function(key) if key == "ledger" or key == "order_tracker" then ledger_sync() end end)
