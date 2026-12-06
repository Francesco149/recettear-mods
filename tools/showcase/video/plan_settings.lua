-- Options -> Rebalance + QoL: scroll every row, switch the preset live
local ffi = require("ffi")
local function esc() ffi.cast("void(__cdecl*)(void)", 0x45337b)() end
local t = tap(510, "A .*120 A .*120 A")
t = t + 400
at(t, esc)
local m = tap(t + 40, "D .*10 D .*10 D .*10 A .*50 U .*12 R .*40 R .*70")
local r0 = m - 60
m = tap(m, "R .*60")
m = tap(m, ("D .*12 "):rep(33) .. ".*40")
m = tap(m, ("U .*4 "):rep(33) .. ".*40")
m = tap(m, "R .*100 R .*100 R .*100")
rec(r0, m + 20, "set")
finish(m + 30)
