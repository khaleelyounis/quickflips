-- QuickFlips test runner (Lua 5.1): lua5.1 tests/run.lua
-- Loads the pure files the way WoW does (chunk("QuickFlips", ns)) inside a strict sandbox,
-- checks they touch nothing WoW-specific, then runs the test files. Exit code 1 on any failure.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\]run%.lua$") or "."
local ADDON = root .. "/QuickFlips/"
local PURE = { "Core.lua", "Ledger.lua", "Ideas.lua" }
local TESTS = { "core_test.lua", "ledger_test.lua", "ideas_test.lua" }
local BANNED = {
  "%f[%w_]C_%u", "CreateFrame", "GetTime", "GetServerTime", "%f[%w_]_G%f[^%w_]", "strsplit", "%f[%w_]wipe%f[^%w_]",
  "tinsert", "%f[%w_]time%s*%(", "%f[%w_]date%s*%(", "%f[%w_]print%s*%(", "goto", "bit32", "utf8", "//",
}

local passed, failed = 0, 0
local function fail(msg) failed = failed + 1; print("FAIL " .. msg) end

local function readAll(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function strict(env, label)
  return setmetatable(env, {
    __index = function(_, k) error(label .. " read unknown global '" .. tostring(k) .. "'", 2) end,
    __newindex = function(_, k) error(label .. " wrote global '" .. tostring(k) .. "'", 2) end,
  })
end

local function baseEnv()
  return {
    string = string, table = table, math = math, pairs = pairs, ipairs = ipairs, tonumber = tonumber,
    tostring = tostring, type = type, select = select, next = next, unpack = unpack, error = error,
    assert = assert, pcall = pcall, setmetatable = setmetatable, getmetatable = getmetatable,
    rawget = rawget, rawset = rawset,
  }
end

-- 1. purity: banned names in pure files (comments stripped first)
local ns = {}
for _, f in ipairs(PURE) do
  local src = readAll(ADDON .. f)
  if not src then
    fail(f .. " is missing")
  else
    local code = src:gsub("%-%-%[%[.-%]%]", ""):gsub("%-%-[^\n]*", "")
    for _, pat in ipairs(BANNED) do
      if code:find(pat) then fail("purity " .. f .. ": matches banned pattern " .. pat) end
    end
    local chunk, err = loadfile(ADDON .. f)
    if not chunk then
      fail(f .. " does not compile: " .. tostring(err))
    else
      setfenv(chunk, strict(baseEnv(), f))
      local ok, lerr = pcall(chunk, "QuickFlips", ns)
      if not ok then fail(f .. " failed to load: " .. tostring(lerr)) end
    end
  end
end

-- 2. tests
local function T(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else fail(name .. ": " .. tostring(err)) end
end

local function eq(a, b, msg)
  if a ~= b then error((msg and (msg .. ": ") or "") .. "expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

local function near(a, b, eps, msg)
  if type(a) ~= "number" or math.abs(a - b) > (eps or 1e-9) then
    error((msg and (msg .. ": ") or "") .. "expected ~" .. tostring(b) .. ", got " .. tostring(a), 2)
  end
end

for _, f in ipairs(TESTS) do
  local chunk, err = loadfile(root .. "/tests/" .. f)
  if not chunk then
    fail(f .. ": " .. tostring(err))
  else
    setfenv(chunk, setmetatable({ ns = ns, T = T, eq = eq, near = near, root = root }, { __index = _G }))
    local ok, rerr = pcall(chunk)
    if not ok then fail(f .. " crashed: " .. tostring(rerr)) end
  end
end

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
