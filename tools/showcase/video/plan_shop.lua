-- shop-session-week3 to its end, then pause -> Notebook (Customers: deal history of this session) -> Orders
local ffi = require("ffi")
local function esc() ffi.cast("void(__cdecl*)(void)", 0x45337b)() end
rec(6060, 6260, "overbudget")
rec(6700, 6900, "sellto")
local t = 9060
at(t, esc)
local m = tap(t + 40, "D .*10 D .*10 D .*10 D .*10 D .*10 A .*90 D .*45 D .*45 D .*45 D .*45 U .*45 U .*45 U .*60 R .*120")
rec(t + 60, m, "led")
finish(m + 20)
