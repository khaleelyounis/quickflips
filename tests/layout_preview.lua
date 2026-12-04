-- Layout preview (Lua 5.1), from the repo root: lua5.1 tests/layout_preview.lua <outDir>
-- A tool, not a test suite. Loads the addon in QuickFlips.toc order into a generic mock WoW, fills sample data
-- that mirrors the approved mockups, drives the UI through its states and renders each to <outDir>/<state>.svg,
-- plus <outDir>/lint.txt. Geometry is resolved from anchors as the client does; text widths are estimates
-- (characters x 0.55 x font size, an |A or |T escape as wide as its width field), so treat a few px either way as noise.
local root = (arg and arg[0] or ""):match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."
local ADDON = root .. "/QuickFlips/"
local OUT = arg and arg[1]
if not OUT then
  print("usage: lua5.1 tests/layout_preview.lua <outDir>")
  os.exit(1)
end
local W, H = 1600, 800 -- viewport = UIParent
-- the screen's height for the addon's reads (GetTop, UIParent:GetHeight): the user's UI scale 0.64 on 1080p gives
-- about 1200 units; the viewport shows its top 800 (options_small sets 768)
local SCREEN_H = 1200
local ROOM = { l = 0, t = 0, r = W, b = SCREEN_H } -- UIParent for the Sizes over 100%: the whole screen (16:9)
local AH_RECT = { l = 20, t = 104, r = 820, b = 642 } -- Blizzard's AuctionHouseFrame, 800 x 538 (the forever size)

local notes = {}
local function note(s)
  if not notes[s] then notes[s] = true; notes[#notes + 1] = s end
end

-- mock regions and frames (mock state lives in __ fields, addon fields stay plain) ---------------
local objects, M, Obj = {}, {}, {}
local G -- mock globals, filled below
local function isObj(v) return type(v) == "table" and getmetatable(v) == Obj end
Obj.__index = function(o, k)
  if type(k) ~= "string" then return nil end
  if rawget(o, "__fixed") == AH_RECT and k:match("^%u") and not k:match("^Get") and not k:match("^Is") then
    note("addon used AuctionHouseFrame:" .. k .. " (rule: no Blizzard frame touched)")
  end
  if M[k] then return M[k] end
  if k:match("^%u") then return function() end end -- unknown methods exist and return nil
end
local function new(otype, parent, tpl, name)
  local o = setmetatable({ __type = otype, __parent = parent, __tpl = tpl, __name = name, __points = {}, __kids = {},
    __scripts = {}, __events = {}, __shown = true, __enabled = true, __n = #objects + 1 }, Obj)
  objects[#objects + 1] = o
  if parent then table.insert(parent.__kids, o) end
  return o
end
local function isRegion(o) return o.__type == "FontString" or o.__type == "Texture" end
local function visible(o)
  if not o.__shown then return false end
  if o.__fixed then return true end
  return o.__parent ~= nil and visible(o.__parent)
end
local function cascade(o, script) -- OnShow / OnHide on o and its shown descendant frames, parent first
  if o.__scripts[script] then o.__scripts[script](o) end
  for _, k in ipairs(o.__kids) do
    if k.__shown and not isRegion(k) then cascade(k, script) end
  end
end
local function click(b)
  if not b.__enabled then return end
  if b.__type == "CheckButton" then b.__checked = not b.__checked end
  for _, s in ipairs({ "PreClick", "OnClick", "PostClick" }) do
    if b.__scripts[s] then b.__scripts[s](b, "LeftButton", false) end
  end
end

function M.Show(o)
  if o.__shown then return end
  o.__shown = true
  if visible(o) then cascade(o, "OnShow") end
end
function M.Hide(o)
  if not o.__shown then return end
  local was = visible(o)
  o.__shown = false
  if was then cascade(o, "OnHide") end
end
function M.SetShown(o, v) if v then M.Show(o) else M.Hide(o) end end
function M.IsShown(o) return o.__shown end
function M.IsVisible(o) return visible(o) end
function M.SetScript(o, k, fn) o.__scripts[k] = fn end
function M.GetScript(o, k) return o.__scripts[k] end
function M.HasScript() return true end
function M.HookScript(o, k, fn)
  local old = o.__scripts[k]
  o.__scripts[k] = function(...) if old then old(...) end fn(...) end
end
function M.RegisterEvent(o, e) o.__events[e] = true end
M.RegisterUnitEvent = M.RegisterEvent
function M.UnregisterEvent(o, e) o.__events[e] = nil end
function M.UnregisterAllEvents(o) o.__events = {} end
function M.IsEventRegistered(o, e) return o.__events[e] == true end
function M.Enable(o) o.__enabled = true end
function M.Disable(o) o.__enabled = false end
function M.SetEnabled(o, v) o.__enabled = v and true or false end
function M.IsEnabled(o) return o.__enabled end
function M.SetChecked(o, v) o.__checked = v and true or false end
function M.GetChecked(o) return o.__checked or false end
function M.LockHighlight(o) o.__locked = true end
function M.UnlockHighlight(o) o.__locked = false end
function M.Click(o) click(o) end
function M.SetAlpha(o, a) o.__alpha = a end
function M.GetAlpha(o) return o.__alpha or 1 end
function M.SetFrameStrata(o, s) o.__strata = s end
function M.SetFrameLevel(o, l) o.__level = l end
function M.GetName(o) return o.__name end
function M.GetObjectType(o) return o.__type end
function M.IsObjectType(o, t) return o.__type == t or t == "Region" or (t == "Frame" and not isRegion(o)) end
function M.GetParent(o) return o.__parent end
function M.SetParent(o, p)
  local old = o.__parent
  if old then for i, k in ipairs(old.__kids) do if k == o then table.remove(old.__kids, i) break end end end
  o.__parent = p
  if p then table.insert(p.__kids, o) end
end
function M.GetChildren(o)
  local t = {}
  for _, k in ipairs(o.__kids) do if not isRegion(k) then t[#t + 1] = k end end
  return unpack(t)
end
function M.GetRegions(o)
  local t = {}
  for _, k in ipairs(o.__kids) do if isRegion(k) then t[#t + 1] = k end end
  return unpack(t)
end
local function scaleOf(o) local s = 1; while o do s = s * (o.__scale or 1); o = o.__parent end return s end
function M.GetEffectiveScale(o) return scaleOf(o) end -- UIParent's scale is 1
function M.SetScale(o, s) o.__scale = s end
function M.GetScale(o) return o.__scale or 1 end

-- anchors and size
function M.SetPoint(o, point, ...)
  local n, a, b, c, d = select("#", ...), ...
  local rel, rp, x, y
  if n == 0 then
    rel, rp, x, y = o.__parent, point, 0, 0
  elseif type(a) == "number" then
    rel, rp, x, y = o.__parent, point, a, b or 0
  else
    rel = a
    if type(rel) == "string" then rel = G[rel] end
    if rel == nil then rel = o.__parent or G.UIParent end
    if type(b) == "string" then rp, x, y = b, c or 0, d or 0
    elseif type(b) == "number" then rp, x, y = point, b, c or 0
    else rp, x, y = point, 0, 0 end
  end
  point = point:upper()
  for i, p in ipairs(o.__points) do
    if p[1] == point then table.remove(o.__points, i) break end
  end
  table.insert(o.__points, { point, rel, rp:upper(), x, y })
end
function M.SetAllPoints(o, rel)
  if type(rel) ~= "table" then rel = o.__parent end
  o.__points = {}
  M.SetPoint(o, "TOPLEFT", rel, "TOPLEFT", 0, 0)
  M.SetPoint(o, "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0)
end
function M.ClearAllPoints(o) o.__points = {} end
function M.GetNumPoints(o) return #o.__points end
function M.GetPoint(o, i) local p = o.__points[i or 1]; if p then return unpack(p) end end
function M.SetSize(o, w, h) o.__w, o.__h = w, h or w end
function M.SetWidth(o, w) o.__w = w end
function M.SetHeight(o, h) o.__h = h end

-- text
function M.SetText(o, t)
  if o.__type == "Button" or o.__type == "CheckButton" then return M.SetText(M.GetFontString(o), t) end
  o.__text = t ~= nil and tostring(t) or nil
end
function M.GetText(o)
  if o.__type == "Button" or o.__type == "CheckButton" then return o.__fs and o.__fs.__text end
  return o.__text or (o.__type == "EditBox" and "" or nil)
end
function M.SetFormattedText(o, fmt, ...) M.SetText(o, fmt:format(...)) end
function M.GetNumber(o) return tonumber(o.__text) or 0 end
function M.SetNumber(o, n) o.__text = tostring(n) end
function M.SetFontObject(o, f) o.__font = f end
function M.GetFontObject(o) return o.__font end
function M.SetFont(o, path, size) o.__size = size; return true end
function M.SetTextColor(o, r, g, b) o.__tc = { r, g, b } end
function M.SetJustifyH(o, j) o.__jh = j:upper() end
function M.SetJustifyV(o, j) o.__jv = j:upper() end
function M.SetWordWrap(o, v) o.__wrap = v and true or false end
function M.GetWordWrap(o) return o.__wrap ~= false end
function M.SetMaxLines(o, n) o.__maxLines = n end
function M.SetMultiLine(o, v) o.__multi = v and true or false end
function M.CreateFontString(o, name, layer, font)
  local fs = new("FontString", o, nil, name)
  fs.__layer, fs.__font = layer, font
  if name then G[name] = fs end
  return fs
end
function M.GetFontString(o)
  if not o.__fs then
    o.__fs = M.CreateFontString(o, nil, "OVERLAY", (o.__tpl or ""):find("Tab") and "GameFontNormalSmall" or "GameFontNormal")
    M.SetPoint(o.__fs, "CENTER")
  end
  return o.__fs
end
function M.SetFontString(o, fs) o.__fs = fs end
function M.SetNormalFontObject(o, f) M.GetFontString(o).__font = f end
function M.SetNormalAtlas(o, a) o.__natlas = a end -- drawn as a labelled box (the Dock / Float button)

-- textures
function M.CreateTexture(o, name, layer, tpl, sub)
  local t = new("Texture", o, tpl, name)
  t.__layer, t.__sub = layer, sub
  if name then G[name] = t end
  return t
end
M.CreateLine, M.CreateMaskTexture = M.CreateTexture, M.CreateTexture
function M.SetTexture(o, f) o.__file, o.__color = f, nil end
function M.GetTexture(o) return o.__file end
function M.SetAtlas(o, a) o.__file, o.__color = a and ("atlas:" .. a), nil end
function M.SetColorTexture(o, r, g, b, a) o.__color, o.__file = { r, g, b, a or 1 }, nil end
function M.SetVertexColor(o, r, g, b, a) o.__vc = { r, g, b, a or 1 } end
function M.SetGradient(o, orient, a, b, ...)
  if type(a) == "table" then o.__grad = { orient, a, b }
  else local x = { ... }; o.__grad = { orient, { r = a, g = b, b = x[1] }, { r = x[2], g = x[3], b = x[4] } } end
end
function M.SetDrawLayer(o, layer, sub) o.__layer, o.__sub = layer, sub end
function M.GetDrawLayer(o) return o.__layer or "ARTWORK", o.__sub or 0 end
local function buttonTexture(kind)
  return function(o, tex)
    local t = isObj(tex) and tex or M.CreateTexture(o, nil, kind == "highlight" and "HIGHLIGHT" or "ARTWORK")
    if not isObj(tex) then M.SetTexture(t, tex) end
    M.SetAllPoints(t, o)
    t.__special = kind ~= "normal" and kind or nil
    o["__" .. kind] = t
  end
end
for _, k in ipairs({ "Normal", "Pushed", "Disabled", "Highlight", "Checked" }) do
  M["Set" .. k .. "Texture"] = buttonTexture(k:lower())
  M["Get" .. k .. "Texture"] = function(o) return o["__" .. k:lower()] end
end
function M.SetScrollChild(o, child) o.__child = child; child.__scrollParent = o end
local function anim() return setmetatable({}, { __index = function() return function(a) return a end end }) end -- a no-op that chains
function M.CreateAnimationGroup() return anim() end
function M.GetScrollChild(o) return o.__child end

-- text measuring --------------------------------------------------------------------------------
local COIN = { Gold = "ffd100", Silver = "c7c7cf", Copper = "c87533", gold = "ffd100", silver = "c7c7cf", copper = "c87533" }
-- text -> units { ch, color, w (in font-size units) or px (an escape's own width) }; escape codes become colours or glyphs
local function units(text, color)
  local out, stack, i = {}, { color }, 1
  text = text and tostring(text) or ""
  while i <= #text do
    local c, n = text:sub(i, i), text:sub(i + 1, i + 1)
    if c == "|" and n == "c" then
      stack[#stack + 1] = text:sub(i + 4, i + 9):lower(); i = i + 10
    elseif c == "|" and n == "r" then
      if #stack > 1 then stack[#stack] = nil end; i = i + 2
    elseif c == "|" and (n == "T" or n == "A") then
      local e = text:find("|" .. n:lower(), i + 2, true) or #text
      local esc = text:sub(i, e)
      local coin = esc:match("(%u%l+)Icon") or esc:match("coin%-(%l+)")
      -- the width field: the third of |A:name:h:w|a, the second of |Tpath:h:w|t; 0 or none: the font size
      local f = {}
      for x in (esc:sub(3, -3) .. ":"):gmatch("([^:]*):") do f[#f + 1] = x end
      local px = tonumber(n == "A" and f[4] or f[3] or "") -- |A: a leading empty field before the name
      out[#out + 1] = { ch = "\226\151\143", color = COIN[coin] or "aaaaaa", w = 1, px = px and px > 0 and px or nil } -- U+25CF
      i = e + 2
    elseif c == "|" and n == "H" then
      i = (text:find("|h", i + 2, true) or #text) + 2
    elseif c == "|" and n == "h" then
      i = i + 2
    elseif (c == "|" and n == "n") or c == "\n" then
      out[#out + 1] = { nl = true }; i = i + (c == "\n" and 1 or 2)
    else
      if c == "|" and n == "|" then i = i + 1 end
      local b = c:byte()
      local len = b < 0x80 and 1 or b < 0xE0 and 2 or b < 0xF0 and 3 or 4
      out[#out + 1] = { ch = text:sub(i, i + len - 1), color = stack[#stack], w = 0.55 }
      i = i + len
    end
  end
  return out
end
local function plain(s)
  local t = {}
  for _, u in ipairs(units(s, "ffffff")) do t[#t + 1] = u.ch or " " end
  return table.concat(t)
end
local function uw(u, size) return u.px or u.w * size end
local function lineW(line, size)
  local w = 0
  for _, u in ipairs(line) do w = w + uw(u, size) end
  return w
end
-- greedy word wrap within maxW, or "..." truncation when wrap is off; returns lines, truncated
local function layout(us, size, maxW, wrap)
  local lines, line = {}, {}
  for _, u in ipairs(us) do
    if u.nl then
      lines[#lines + 1], line = line, {}
    else
      if wrap and maxW and #line > 0 and lineW(line, size) + uw(u, size) > maxW + 0.5 then
        local sp, rest = nil, {}
        for k = #line, 1, -1 do if line[k].ch == " " then sp = k break end end
        if sp then
          for k = sp + 1, #line do rest[#rest + 1] = line[k] end
          for k = #line, sp, -1 do line[k] = nil end
        end
        lines[#lines + 1], line = line, rest
      end
      if not (u.ch == " " and #line == 0 and #lines > 0) then line[#line + 1] = u end
    end
  end
  lines[#lines + 1] = line
  local cut
  if maxW and not wrap then
    for i, l in ipairs(lines) do
      if lineW(l, size) > maxW + 0.5 then
        cut = true
        local keep, ell = {}, 3 * 0.55 * size
        for _, u in ipairs(l) do
          if lineW(keep, size) + uw(u, size) + ell > maxW then break end
          keep[#keep + 1] = u
        end
        keep[#keep + 1] = { ch = "...", color = (l[#keep] or l[1]).color, w = 1.65 }
        lines[i] = keep
      end
    end
  end
  return lines, cut
end
local function fontOf(o)
  local f = o.__font or "GameFontNormal"
  if type(f) == "table" then f = rawget(f, "__font") or "GameFontNormal" end
  f = tostring(f)
  local size = o.__size or (f:find("Tiny") and 9 or f:find("Small") and 10 or f:find("Large") and 16 or f:find("Huge") and 20
    or (f:find("Med3") or f:find("Medium") or f:find("Med2")) and 14 or 12) -- heights on forever
  local color = "ffffff"
  if f:find("^GameFont") then
    color = f:find("Highlight") and "ffffff" or f:find("Disable") and "808080" or f:find("Red") and "ff2020"
      or f:find("Green") and "20ff20" or f:find("White") and "ffffff" or "ffd100"
  end
  return size, color
end
local function hex3(r, g, b)
  local function c(x) return math.max(0, math.min(255, math.floor((x or 0) * 255 + 0.5))) end
  return ("%02x%02x%02x"):format(c(r), c(g), c(b))
end
local function baseColor(o)
  local p = o.__parent
  if p and p.__fs == o and not p.__enabled then return "808080" end
  if o.__tc then return hex3(unpack(o.__tc)) end
  return select(2, fontOf(o))
end

-- names for lint paths: a field of the parent, else a local (upvalue) name found from ns, else Type#i -----------
local names = {}
local function learnNames(start)
  local seen, queue, qi = {}, { { start, "ns" } }, 1
  while queue[qi] do
    local v, key = queue[qi][1], queue[qi][2]
    qi = qi + 1
    if not seen[v] then
      seen[v] = true
      if isObj(v) and names[v] == nil then names[v] = key end
      if type(v) == "table" then
        for k, x in pairs(v) do
          local skip = type(k) == "string" and k:find("^__") and k ~= "__scripts"
          if not skip and (type(x) == "table" or type(x) == "function") then
            queue[#queue + 1] = { x, type(k) == "string" and k or (key .. "[" .. tostring(k) .. "]") }
          end
        end
      elseif debug.getinfo(v, "S").source:find("QuickFlips[/\\][^/\\]+%.lua$") then -- addon closures only, not the mock's
        local i = 1
        while true do
          local n, x = debug.getupvalue(v, i)
          if not n then break end
          if type(x) == "table" or type(x) == "function" then queue[#queue + 1] = { x, n } end
          i = i + 1
        end
      end
    end
  end
end
local function fieldKey(o)
  local p = o.__parent
  if not p then return end
  for k, v in pairs(p) do
    if type(k) == "string" and not k:find("^__") then
      if v == o then return k end
      if type(v) == "table" and not isObj(v) then
        for k2, v2 in pairs(v) do
          if v2 == o then return type(k2) == "number" and (k .. "[" .. k2 .. "]") or (k .. "." .. tostring(k2)) end
        end
      end
    end
  end
end
local function path(o)
  local parts, x = {}, o
  while x and not x.__fixed do
    local nm = fieldKey(x) or names[x] or x.__name
    if not nm then
      local i = 0
      for _, k in ipairs(x.__parent and x.__parent.__kids or {}) do
        if k.__type == x.__type then i = i + 1 end
        if k == x then break end
      end
      nm = x.__type .. "#" .. i
    end
    table.insert(parts, 1, nm)
    x = x.__parent
  end
  local s = table.concat(parts, ">")
  local t = o.__type == "FontString" and o.__text or (o.__fs and o.__fs.__text)
  if not t and o.__parent and o.__parent.__fixed then -- a window: name it by its first text (its title)
    for _, k in ipairs(o.__kids) do
      if k.__type == "FontString" and plain(k.__text):find("%S") then t = k.__text break end
    end
  end
  if t and plain(t):find("%S") then
    t = plain(t)
    s = s .. ' "' .. (#t > 36 and t:sub(1, 34) .. ".." or t) .. '"'
  end
  return s
end

-- geometry: rect in viewport pixels, y down ------------------------------------------------------
local function span(lo, hi, c, size)
  if lo and hi then return lo, hi, true end
  if lo and c then return lo, 2 * c - lo, true end
  if hi and c then return 2 * c - hi, hi, true end
  if lo then return lo, lo + size end
  if hi then return hi - size, hi end
  return c - size / 2, c + size / 2
end
local function rectOf(o, C)
  if C[o] ~= nil then return C[o] or nil end
  if o.__fixed then C[o] = o.__fixed; return o.__fixed end
  C[o] = false -- cycle guard
  local pts = o.__points
  if #pts == 0 and o.__scrollParent then pts = { { "TOPLEFT", o.__scrollParent, "TOPLEFT", 0, 0 } } end
  if #pts == 0 then C.err[o] = "no anchors"; return nil end
  local h, v, sc = {}, {}, scaleOf(o) -- offsets and sizes are in o's own units: on screen they scale with it
  for _, p in ipairs(pts) do
    local t = p[2] and rectOf(p[2], C)
    if not t then
      C.err[o] = "anchored to " .. (p[2] and (path(p[2]) .. ", which has no position") or "nothing")
      return nil
    end
    local rp, pt = p[3], p[1]
    local ax = rp:find("LEFT") and t.l or rp:find("RIGHT") and t.r or (t.l + t.r) / 2
    local ay = rp:find("TOP") and t.t or rp:find("BOTTOM") and t.b or (t.t + t.b) / 2
    h[pt:find("LEFT") and "l" or pt:find("RIGHT") and "r" or "c"] = ax + p[4] * sc
    v[pt:find("TOP") and "t" or pt:find("BOTTOM") and "b" or "c"] = ay - p[5] * sc
  end
  local fs = o.__type == "FontString"
  local size, us, est
  if fs then
    size = fontOf(o) * sc
    us = units(o.__text, baseColor(o))
    est = 0
    for _, l in ipairs((layout(us, size))) do est = math.max(est, lineW(l, size)) end
  end
  local l, r, two = span(h.l, h.r, h.c, o.__w and o.__w * sc or est or 0)
  local cw = (two or (fs and o.__w)) and r - l or nil
  local lines, cut, lh
  if fs then
    lh = size + 2 * sc
    lines, cut = layout(us, size, cw, o.__wrap ~= false)
    if o.__maxLines and #lines > o.__maxLines then
      for k = #lines, o.__maxLines + 1, -1 do lines[k] = nil end
      cut = true
    end
    if cut then cut = ("est. %d px wide, room for %d"):format(est, cw) end
  end
  local t, b, twoV = span(v.t, v.b, v.c, o.__h and o.__h * sc or (fs and #lines * lh) or 0)
  local rect = { l = l, t = t, r = r, b = b }
  if fs then
    if (twoV or o.__h) and #lines * lh > b - t + 1 then
      cut = ("%d line(s) need %d px, room for %d"):format(#lines, #lines * lh, b - t)
      for k = #lines, math.max(1, math.floor((b - t) / lh)) + 1, -1 do lines[k] = nil end
    end
    local iw, ih = 0, #lines * lh
    for _, ln in ipairs(lines) do iw = math.max(iw, lineW(ln, size)) end
    local jh, jv = o.__jh or "CENTER", o.__jv or "MIDDLE"
    local ix = jh == "LEFT" and l or jh == "RIGHT" and r - iw or (l + r - iw) / 2
    local iy = jv == "TOP" and t or jv == "BOTTOM" and b - ih or (t + b - ih) / 2
    -- unconstrained text is as wide as itself: draw it from the anchored side, the estimate may be off
    local draw = cw and jh or (h.l and "LEFT" or h.r and "RIGHT" or "CENTER")
    rect.lines, rect.size, rect.lh, rect.cut, rect.jh, rect.est = lines, size, lh, cut, draw, est
    rect.ink = { l = ix, r = ix + iw, t = iy, b = iy + ih }
  end
  C[o] = rect
  return rect
end
local function measure(o) return rectOf(o, { err = {} }) end
-- the reads are in the frame's own units, as in the game: screen pixels over its effective scale
function M.GetWidth(o) local r = measure(o); return r and (r.r - r.l) / scaleOf(o) or o.__w or 0 end
function M.GetHeight(o)
  if o == G.UIParent then return SCREEN_H end
  local r = measure(o)
  return r and (r.b - r.t) / scaleOf(o) or o.__h or 0
end
function M.GetSize(o) return M.GetWidth(o), M.GetHeight(o) end
function M.GetLeft(o) local r = measure(o); return r and r.l / scaleOf(o) end
function M.GetRight(o) local r = measure(o); return r and r.r / scaleOf(o) end
function M.GetTop(o) local r = measure(o); return r and (SCREEN_H - r.t) / scaleOf(o) end
function M.GetBottom(o) local r = measure(o); return r and (SCREEN_H - r.b) / scaleOf(o) end
function M.GetCenter(o)
  local r, s = measure(o), scaleOf(o)
  if r then return (r.l + r.r) / 2 / s, (SCREEN_H - (r.t + r.b) / 2) / s end
end
function M.GetStringWidth(o)
  local size, w = fontOf(o), 0
  for _, l in ipairs((layout(units(o.__text, "ffffff"), size))) do w = math.max(w, lineW(l, size)) end
  return w
end
M.GetUnboundedStringWidth = M.GetStringWidth
function M.GetStringHeight(o) local r = measure(o); return r and r.ink and (r.ink.b - r.ink.t) / scaleOf(o) or fontOf(o) end

-- templates: the children Blizzard's templates bring that addon code may reach for
local function applyTemplate(o, tpl)
  if not tpl then return end
  if tpl:find("BasicFrameTemplate") then
    local cb = new("Button", o, "UIPanelCloseButton")
    M.SetSize(cb, 24, 24)
    M.SetPoint(cb, "TOPRIGHT", 0, 0)
    cb.__scripts.OnClick = function() M.Hide(o) end
    o.CloseButton = cb
    o.TitleText = M.CreateFontString(o, nil, "OVERLAY", "GameFontHighlight")
    M.SetPoint(o.TitleText, "TOP", 0, -5)
  elseif o.__type == "CheckButton" then
    M.SetSize(o, 32, 32)
    local t = M.CreateFontString(o, nil, "ARTWORK", "GameFontNormalSmall")
    M.SetPoint(t, "LEFT", o, "RIGHT", -2, 1)
    o.text, o.Text, o.__fs = t, t, t
  elseif tpl:find("ButtonTemplate") then
    o.Text = M.GetFontString(o)
    if tpl:find("UIPanelButtonTemplate") then -- its Left / Middle / Right art: desaturated and shaded, it draws grey
      local art = { SetDesaturated = function(_, d) o.__desat = d end, SetVertexColor = function() end }
      o.Left, o.Middle, o.Right = art, art, art
    end
  end
end

-- mock WoW globals ------------------------------------------------------------------------------
local NOW, D = 1764000000, 86400
local HEX = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }
local ITEMS = { -- id = { name, quality, item level, vendor price }
  [9101] = { "Bloodforged Chestpiece of the Defender", 2, 30, 1250 }, -- the user's names are retail-style and long
  [9102] = { "Emerald Gauntlets of the Champion", 2, 32, 2100 },
  [9103] = { "Glimmering Mithril Insignia", 3, 44, 5000 },
  [9104] = { "Nightblade", 4, 55, 40000 },
  [9105] = { "Heavy Copper Broadaxe", 2, 13, 6100 },
  [9106] = { "Robe of Power of the Prophet", 3, 38, 3000 },
  [9107] = { "Pattern: Red Woolen Bag", 2, 0, 250 },
  [9108] = { "Large Fang", 1, 0, 30 },
  [9109] = { "Thick War Axe of the Knight", 2, 20, 900 },
  [9110] = { "Lofty Legguards of the Defender", 2, 55, 12670 }, -- the phase 1 acceptance row
  [9111] = { "Templar Crown of the Defender", 2, 56, 0 },
  -- the v2 Snipe board's Plate rows and the Ledger board's unsold lots
  [9201] = { "Commander's Leggings of the Champion", 2, 62, 15000 }, [9202] = { "Lofty Legguards of the Defender", 2, 55, 12670 },
  [9203] = { "Revenant Gauntlets of the Champion", 2, 50, 5000 }, [9204] = { "Overlord's Spaulders of the Defender", 2, 50, 6000 },
  [9205] = { "Revenant Girdle of the Champion", 2, 50, 4000 }, [9206] = { "High Chief's Legguards of the Defender", 2, 54, 9000 },
  [9207] = { "Templar Crown of the Defender", 2, 56, 8000 }, [9208] = { "Commander's Pauldrons of the Champion", 2, 61, 9000 },
  [9209] = { "Emerald Pauldrons of the Champion", 2, 61, 9000 }, [9210] = { "Exalted Epaulets of the Defender", 2, 55, 7000 },
  [9211] = { "Revenant Shoulders of the Defender", 2, 50, 5000 }, [9212] = { "Glorious Shoulder Pads of the Champion", 2, 52, 6000 },
  [9213] = { "Hyperion Gauntlets of the Champion", 2, 60, 9000 },
}
local function link(id)
  local it = ITEMS[id]
  return "|cff" .. HEX[it[2]] .. "|Hitem:" .. id .. "::::::::20:::::|h[" .. it[1] .. "]|h|r"
end
local function idOf(x) return type(x) == "number" and x or tonumber(tostring(x or ""):match("item:(%d+)")) end
local function color(r, g, b, a)
  local c = { r = r, g = g, b = b, a = a or 1 }
  function c.GetRGB(s) return s.r, s.g, s.b end
  function c.GetRGBA(s) return s.r, s.g, s.b, s.a end
  function c.GenerateHexColor(s) return "ff" .. hex3(s.r, s.g, s.b) end
  function c.WrapTextInColorCode(s, t) return "|cff" .. hex3(s.r, s.g, s.b) .. t .. "|r" end
  return c
end
local QCOLORS = {}
for q, hx in pairs(HEX) do
  local r, g, b = tonumber(hx:sub(1, 2), 16) / 255, tonumber(hx:sub(3, 4), 16) / 255, tonumber(hx:sub(5, 6), 16) / 255
  QCOLORS[q] = { r = r, g = g, b = b, hex = "|cff" .. hx, color = color(r, g, b) }
end
local function commas(n) return (tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end
local function money(c, sep)
  if c < 0 then note("GetMoneyString got a negative amount (" .. c .. "); drawn as its absolute value") c = -c end
  c = math.floor(c)
  local g, s, k, out = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100, {}
  if g > 0 then out[#out + 1] = (sep and commas(g) or g) .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t" end
  if s > 0 then out[#out + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" end
  return table.concat(out, " ")
end
local function stubbed(label, t) -- a namespace whose unknown members are no-op functions
  return setmetatable(t, { __index = function(_, k) note(label .. "." .. k .. " is a no-op in the mock") return function() end end })
end

local proxyMT = {}
proxyMT.__index = function() return setmetatable({}, proxyMT) end
proxyMT.__call = function() end
-- V2Sell / V2SellAuctions: the bags (BAG[bag][slot] = { id, sfx, count, guid }), Your auctions and their cancel costs
local SELL = dofile(root .. "/tests/fixtures/sell_sample.lua")
local NB = dofile(root .. "/tests/fixtures/sell_nearby.lua") -- the Sell focus boards' real sample
for id, it in pairs(SELL.items) do ITEMS[id] = { it[1], it[6] == 7 and 1 or 2, it[3] or 0, it[5], it[8] } end
local BAG, OWNED, CANCEL, VENDOR = { [0] = {} }, {}, {}, {}
local SLOTNAME = { [1] = "Head", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands" }
local function slotOf(loc) local b = BAG[loc.bagID]; return b and b[loc.slotIndex] end

local TIMERS = {}
local CLOCK = 5000 -- GetTime(); the Sell states move it on (Post's 1 s hold)
local function elapse(sec) -- the timers of at most sec run once (the Sell tab's 5 s post timeout), the rest stay
  local due = {}
  for i = #TIMERS, 1, -1 do if TIMERS[i].sec <= sec then table.insert(due, 1, table.remove(TIMERS, i)) end end
  for _, t in ipairs(due) do t.fn() end
end
local BROWSE, SEARCH = {}, {}
local KEYSFX = {} -- itemSuffix id -> " of the X": the suffixed name GetItemKeyInfo gives a browse row
local KEYONLY = { [14940] = { "Fine Plate Legguards", 2 } } -- a browse-only item: only GetItemKeyInfo knows it

local ALLOWED = { QuickFlipsDB = true, SLASH_QUICKFLIPS1 = true, QuickFlips_Next = true,
  BINDING_HEADER_QUICKFLIPS = true, BINDING_NAME_QUICKFLIPS_NEXT = true }

G = {
  string = string, table = table, math = math, pairs = pairs, ipairs = ipairs, next = next, select = select,
  type = type, tostring = tostring, tonumber = tonumber, unpack = unpack, error = error, assert = assert, pcall = pcall,
  xpcall = xpcall, setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset,
  rawequal = rawequal, date = os.date, time = os.time, format = string.format, floor = math.floor, ceil = math.ceil,
  max = math.max, min = math.min, abs = math.abs, tinsert = table.insert, tremove = table.remove, sort = table.sort,
  strfind = string.find, strsub = string.sub, strlen = string.len, strlower = string.lower, strupper = string.upper,
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  strtrim = function(s) return (s:match("^%s*(.-)%s*$")) end,
  strsplit = function(sep, s)
    local t = {}
    for p in (s .. sep):gmatch("(.-)[" .. sep:gsub("%p", "%%%0") .. "]") do t[#t + 1] = p end
    return unpack(t)
  end,
  print = function() end,
  issecretvalue = function() return false end,
  ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s.",
  debugprofilestop = function() return 0 end,
  GetTime = function() return CLOCK end,
  GetServerTime = function() return NOW end,
  GetMoney = function() return 50000000 end,
  GetBindingKey = function() return "F6" end, -- the user's Next key
  IsShiftKeyDown = function() return false end,
  IsControlKeyDown = function() return false end,
  IsAltKeyDown = function() return false end,
  PlaySound = function() end,
  GetMoneyString = money,
  C_CVar = { GetCVarBool = function() return false end }, -- coins, not colour-blind letters
  CreateAtlasMarkup = function(a, w, h, x, y) return ("|A:%s:%d:%d:%d:%d|a"):format(a, h or 0, w or 0, x or 0, y or 0) end, -- TextureUtil.lua
  BreakUpLargeNumbers = commas,
  CreateColor = color,
  SlashCmdList = {},
  ITEM_QUALITY_COLORS = QCOLORS,
  C_Timer = { After = function(sec, fn) TIMERS[#TIMERS + 1] = { sec = sec, fn = fn } end, -- run only by elapse(sec)
    NewTicker = function() return { Cancel = function() end, IsCancelled = function() end } end },
  C_Item = stubbed("C_Item", {
    GetItemInfo = function(x)
      local id = idOf(x)
      local it = ITEMS[id]
      if it and it[1] then return it[1], link(id), it[2], it[3], 0, "Armor", "", it[5] or 1, "", 134000 + id, VENDOR[x] or it[4] end
    end,
    IsItemDataCachedByID = function(x) local it = ITEMS[idOf(x)]; return it ~= nil and it[1] ~= nil end,
    GetItemInfoInstant = function(x) return idOf(x) end,
    GetItemInventoryTypeByID = function() end,
    GetItemInventorySlotInfo = function(inv) return SLOTNAME[inv] end,
    GetItemNameByID = function(x) local it = ITEMS[idOf(x)]; return it and it[1] end,
    GetItemQualityByID = function(x)
      local it = ITEMS[idOf(x)]
      return it and it[2]
    end,
    GetItemIconByID = function(x) return idOf(x) and 134000 + idOf(x) end,
    GetItemSubClassInfo = function(class, sub) -- the client's armor subclass names (the longest is the real test)
      return class == 4 and ({ [0] = "Miscellaneous", "Cloth", "Leather", "Mail", "Plate", [6] = "Shields" })[sub]
    end,
    DoesItemExist = function(loc) return slotOf(loc) ~= nil end,
    GetItemGUID = function(loc) local it = slotOf(loc); return it and it.guid end,
  }),
  C_Container = {
    GetContainerNumSlots = function(bag) return BAG[bag] and BAG[bag].n or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local it = BAG[bag] and BAG[bag][slot]
      local hl = it and (it.nb and NB.link(it.id, it.sfx) or SELL.items[it.id] and SELL.link(it.id, it.sfx) or link(it.id))
      if it then return { hyperlink = hl, iconFileID = 134000 + it.id, quality = ITEMS[it.id][2], isBound = false,
        itemID = it.id, stackCount = it.count or 1 } end
    end,
  },
  ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
    return { bagID = bag, slotIndex = slot, IsValid = function(self) return slotOf(self) ~= nil end }
  end },
  C_AuctionHouse = stubbed("C_AuctionHouse", {
    IsThrottledMessageSystemReady = function() return true end,
    SupportsCopperValues = function() return true end,
    MakeItemKey = function(id, lvl, sfx, pet) return { itemID = id, itemLevel = lvl or 0, itemSuffix = sfx or 0, battlePetSpeciesID = pet or 0 } end,
    GetItemKeyInfo = function(k)
      local it = ITEMS[k.itemID] or KEYONLY[k.itemID]
      if it then return { itemName = it[1] .. (KEYSFX[k.itemSuffix or 0] or ""), quality = it[2], isEquipment = true, isCommodity = false } end
    end,
    GetItemCommodityStatus = function(loc) local it = slotOf(loc); return it and (it.count and 2 or 1) or 0 end,
    IsSellItemValid = function() return true end,
    CalculateItemDeposit = function(loc, dur) return math.floor(ITEMS[slotOf(loc).id][4] * ({ 0.05, 0.2, 0.6 })[dur]) end,
    GetAvailablePostCount = function(loc) -- the bags' copies of this item and suffix
      local it, n = slotOf(loc), 0
      for _, b in pairs(BAG) do for sl = 1, b.n or 0 do local x = b[sl]; if x and it and x.id == it.id and x.sfx == it.sfx then n = n + 1 end end end
      return n
    end,
    GetTimeLeftBandInfo = function(band) return 0, ({ [0] = 1800, 7200, 43200, 172800 })[band] end, -- Short .. VeryLong
    GetNumItemSearchResults = function() return #SEARCH end,
    GetItemSearchResultInfo = function(_, i) return SEARCH[i] end,
    GetOwnedAuctions = function() return OWNED end,
    GetBrowseResults = function() return BROWSE end,
    HasFullBrowseResults = function() return false end,
    GetCancelCost = function(id) return CANCEL[id] or 0 end,
    CanCancelAuction = function() return true end,
  }),
  Enum = setmetatable({
    AuctionHouseFilter = { UncollectedOnly = 1, PoorQuality = 6, CommonQuality = 7, UncommonQuality = 8, RareQuality = 9, EpicQuality = 10 },
    AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4 },
    ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Gem = 3, Armor = 4, Reagent = 5, Projectile = 6, Tradegoods = 7,
      ItemEnhancement = 8, Recipe = 9, Quiver = 11, Questitem = 12, Key = 13, Miscellaneous = 15, Glyph = 16, Battlepet = 17 },
    ItemArmorSubclass = { Generic = 0, Cloth = 1, Leather = 2, Mail = 3, Plate = 4, Shield = 6 },
    InventoryType = { IndexHeadType = 1, IndexNeckType = 2, IndexShoulderType = 3, IndexChestType = 5, IndexWaistType = 6,
      IndexLegsType = 7, IndexFeetType = 8, IndexWristType = 9, IndexHandType = 10, IndexFingerType = 11, IndexTrinketType = 12,
      IndexCloakType = 16, IndexRobeType = 20, IndexHoldableType = 23 },
    AuctionStatus = { Active = 0, Sold = 1 },
    ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 },
  }, { __index = function(_, k) note("Enum." .. k .. " is a stand-in table in the mock") return setmetatable({}, proxyMT) end }),
}
G._G = G
G.CreateFrame = function(otype, name, parent, tpl)
  if type(parent) == "string" then parent = G[parent] end
  local o = new(otype, parent, tpl, name)
  if name then G[name] = o end
  applyTemplate(o, tpl)
  return o
end
G.UIParent = new("Frame", nil, nil, "UIParent")
G.UIParent.__fixed = { l = 0, t = 0, r = W, b = H }
G.AuctionHouseFrame = new("Frame", G.UIParent, nil, "AuctionHouseFrame")
G.AuctionHouseFrame.__fixed, G.AuctionHouseFrame.__shown = AH_RECT, false
local blizzSell -- the item location in Blizzard's own Sell tab slot (its ItemSellFrame:GetItem(), the one read Sell makes)
G.AuctionHouseFrame.ItemSellFrame = { GetItem = function() return blizzSell end }
local UI, AH = G.UIParent, G.AuctionHouseFrame
-- GameTooltip records its calls during the tooltip pass (docs/V043_SPEC.md 17.7) and does nothing otherwise
local tipLog
G.GameTooltip = setmetatable({}, { __index = function(_, k)
  return function(_, ...) if tipLog then tipLog[#tipLog + 1] = { k, ... } end end
end })

local env = setmetatable({}, {
  __index = function(_, k)
    local v = G[k]
    if v ~= nil then return v end
    if type(k) == "string" and k:find("Font") then G[k] = { __font = k }; return G[k] end
    note("global " .. tostring(k) .. " is a no-op stand-in in the mock")
    return setmetatable({}, proxyMT)
  end,
  __newindex = function(_, k, v)
    if not ALLOWED[k] then note("addon wrote global " .. tostring(k) .. " (not in the allowed list)") end
    G[k] = v
  end,
})

-- sample data mirroring Main.dc.html, Ledger.dc.html and SearchEditor.dc.html ----------------------
local function search(name, t)
  local s = { name = name, text = "", classes = {}, qualities = { 2, 3 }, minLevel = 0, maxLevel = 0, ilvlMin = 0, ilvlMax = 0,
    maxPct = 0.6, minProfit = 10000, suffixes = {}, uncollected = false, vendor = true, sound = true, rotate = true }
  for k, v in pairs(t or {}) do s[k] = v end
  return s
end
-- the user's Plate search: Armor + Plate + all 13 slots (5 of them can't be Plate: the editor greys them)
local PLATE = search("Plate", { classes = { 4, { class = 4, sub = 4 } }, qualities = { 2, 3, 4 }, minLevel = 45, maxLevel = 60,
  ilvlMax = 400, maxPct = 0.7, suffixes = { "of the Champion", "of the Defender", "of the Knight", "of the Physician" } })
for _, inv in ipairs({ 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12, 23 }) do PLATE.classes[#PLATE.classes + 1] = { class = 4, inv = inv } end
local SEARCHES = {
  PLATE,
  search("BoE trinkets", { qualities = { 2, 3, 4 } }),
  search("Cheap BoE belts", { classes = { 4 } }),
  search("Mail legs < 60%", { minLevel = 20, maxLevel = 40, ilvlMin = 25, ilvlMax = 40, minProfit = 20000,
    classes = { 4, { class = 4, sub = 3 }, { class = 4, sub = 4 }, { class = 4, inv = 7 }, { class = 4, inv = 5 } }, -- Mail, Plate; Legs, Chest
    suffixes = { "of the Monkey", "of the Eagle", "of the Bear", "of the Champion" } }), -- 4 checked in the editor
  search("Epic weapons", { qualities = { 4 }, classes = { 2 } }),
  search("Recipes < vendor", { classes = { 9 }, maxPct = 0 }),
  search("Uncollected looks", { uncollected = true }),
  search("Pets and mounts", { rotate = false }),
}
local function ev(daysAgo, e, id, extra)
  local r = { t = NOW - math.floor(daysAgo * D), e = e, name = ITEMS[id][1], house = "F" }
  if id ~= 9108 then r.link, r.key = link(id), tostring(id) end -- the farmed Large Fang has no link: white
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end
local LOG = {
  ev(20, "buy", 9103, { amt = 200000 }), ev(19.8, "post", 9103, { dep = 800, amt = 320000 }), ev(18, "sold", 9103, { amt = 300000 }),
  ev(9, "buy", 9109, { amt = 23000 }), -- held 9 days in bags: STALE
  ev(8, "buy", 9106, { amt = 190000 }), ev(7.9, "post", 9106, { dep = 600 }), ev(5.9, "expired", 9106),
  ev(5.8, "post", 9106, { dep = 600 }), ev(3.8, "expired", 9106), ev(3.7, "post", 9106, { dep = 600 }),
  ev(1.6, "sold", 9106, { amt = 185000 }), -- the loss
  ev(6.2, "buy", 9103, { amt = 210000 }), ev(6.1, "post", 9103, { dep = 800 }), ev(3.7, "sold", 9103, { amt = 330000 }),
  ev(6, "buy", 9101, { amt = 42000 }), ev(5.9, "post", 9101, { dep = 300 }), ev(5.2, "sold", 9101, { amt = 95000 }),
  ev(5.5, "buy", 9104, { amt = 920000 }), ev(5.4, "post", 9104, { dep = 2000 }), ev(2.5, "sold", 9104, { amt = 1380000 }),
  ev(5, "buy", 9102, { amt = 60000 }), ev(4.9, "post", 9102, { dep = 400 }), ev(2.9, "expired", 9102),
  ev(2.8, "post", 9102, { dep = 400 }), ev(1.9, "sold", 9102, { amt = 104000 }),
  ev(4, "buy", 9107, { amt = 11000 }), ev(3.9, "post", 9107, { dep = 100 }), ev(2.1, "sold", 9107, { amt = 32000 }),
  ev(3, "buy", 9101, { amt = 19900 }), ev(2.9, "post", 9101, { dep = 1397 }), ev(2.4, "sold", 9101, { amt = 44147 }), -- 1g 99s, 4g 41s 47c, +2g 28s 50c
  ev(1.2, "buy", 9105, { amt = 4500 }), ev(1.1, "post", 9105, { dep = 60 }), ev(0.6, "sold", 9105, { amt = 6100 }),
  ev(1, "post", 9108, { dep = 20 }), ev(0.8, "sold", 9108, { amt = 4500 }), -- farmed
  ev(1, "buy", 9104, { amt = 15025330 }), ev(0.9, "post", 9104, { dep = 123456 }), -- held, listed: 1,502g 53s 30c, the longest detail line
  ev(1.5, "buy", 9107, { amt = 12000 }), ev(1.4, "post", 9107, { dep = 100 }), -- held, listed
  ev(0.5, "buy", 9101, { amt = 41000 }), -- held, in bags
  ev(0.3, "buy", 9103, { amt = 215000 }), -- held, in bags
  -- the Ledger board's unsold lots: listed, posted again and again (stale), and one without a fair value
  ev(4, "buy", 9201, { amt = 56000 }), ev(3.9, "post", 9201, { dep = 600, amt = 129900 }), ev(2.9, "expired", 9201),
  ev(2.8, "post", 9201, { dep = 600, amt = 129900 }), ev(1.8, "expired", 9201), ev(1.7, "post", 9201, { dep = 600, amt = 129900 }),
  ev(0.9, "expired", 9201), ev(0.8, "post", 9201, { dep = 600, amt = 129900 }),
  ev(6, "buy", 9211, { amt = 11500 }), ev(5.9, "post", 9211, { dep = 100, amt = 49900 }), ev(5, "expired", 9211),
  ev(4.9, "post", 9211, { dep = 100, amt = 49900 }), ev(4, "expired", 9211), ev(3.9, "post", 9211, { dep = 100, amt = 49900 }),
  ev(3, "expired", 9211), ev(2.9, "post", 9211, { dep = 100, amt = 49900 }), ev(2, "expired", 9211),
  ev(1.9, "post", 9211, { dep = 100, amt = 49900 }), ev(1, "expired", 9211), ev(0.9, "post", 9211, { dep = 100, amt = 49900 }),
  ev(0.5, "expired", 9211), ev(0.4, "post", 9211, { dep = 100, amt = 49900 }),
  ev(2, "buy", 9212, { amt = 40000 }), ev(1.9, "post", 9212, { dep = 300, amt = 79900 }),
  ev(1.5, "buy", 9204, { amt = 9288 }), ev(1.4, "post", 9204, { dep = 300, amt = 39900 }),
  ev(3, "buy", 9213, { amt = 30000 }), ev(2.9, "post", 9213, { dep = 450, amt = 89900 }), ev(1.9, "expired", 9213),
  ev(1.8, "post", 9213, { dep = 450, amt = 89900 }),
}
local SEEN = {} -- about 20 suffixes seen in data, retail-style like the user's
for _, x in ipairs({ "of the Champion", "of the Defender", "of the Knight", "of the Prophet", "of the Physician", "of the Elder",
  "of the Channeler", "of the Monkey", "of the Eagle", "of the Owl", "of the Whale", "of the Tiger", "of the Falcon",
  "of the Gorilla", "of the Boar", "of the Wolf", "of the Sorcerer", "of the Invoker", "of Healing", "of the Quickblade" }) do
  SEEN[x] = math.floor(NOW / D)
end
local TODAY = math.floor(NOW / D) -- three days of Nightblade minimums: a market value for the held one
local HIST = { F = { ["9104"] = ("%d:16650000:17000000:3:0:0:0:0;%d:16420000:16800000:4:0:0:0:0;%d:16400000:16600000:3:0:0:0:0")
  :format(TODAY - 2, TODAY - 1, TODAY) }, G = {} }
-- 14 daily lows for the Bloodforged Chestpiece (one day missing); the war axe vanishes near expiry only (a TRAP)
local LOWS = { 11.2, 11.0, 10.9, 11.4, 10.6, false, 10.8, 10.2, 10.0, 10.3, 9.9, 9.7, 9.9, 9.8 }
local pts, axe = {}, {}
for i, g in ipairs(LOWS) do
  if g then pts[#pts + 1] = ("%d:%d:%d:5:0:2:1:2"):format(TODAY - 14 + i, g * 10000, g * 10500) end
  if i > 6 then axe[#axe + 1] = ("%d:%d:%d:22:0:0:1:3"):format(TODAY - 14 + i, 23000 - i * 100, 24000) end
end
HIST.F["9101"], HIST.F["9109"] = table.concat(pts, ";"), table.concat(axe, ";")
G.QuickFlipsDB = { v = 1, lastScan = NOW - 900 + 702, house = "F", searches = SEARCHES, log = LOG, mailReadAt = NOW - 14 * 60,
  suffixSeen = SEEN, h = HIST, sold = { F = { ["9101"] = "98000,97000,99000,100000" }, G = {} } }

-- load the addon in toc order ---------------------------------------------------------------------
local ns = {}
local toc = assert(io.open(ADDON .. "QuickFlips.toc", "rb"))
for line in toc:lines() do
  local f = line:match("^%s*([^#%s][^\r\n]-%.lua)%s*$")
  if f then
    local chunk = assert(loadfile(ADDON .. f))
    setfenv(chunk, env)
    chunk("QuickFlips", ns)
  end
end
toc:close()
local function fire(event, ...)
  for _, o in ipairs(objects) do
    if o.__events[event] and o.__scripts.OnEvent then o.__scripts.OnEvent(o, event, ...) end
  end
end
fire("ADDON_LOADED", "QuickFlips")
fire("PLAYER_LOGIN")
local QF = ns.QF

-- driving: buttons are found by their text, as a player would ------------------------------------
local function findButton(label)
  for pass = 1, 2 do
    for _, o in ipairs(objects) do
      if (o.__type == "Button" or o.__type == "CheckButton") and visible(o) then
        if pass == 1 and o.__fs and plain(o.__fs.__text) == label then return o end
        if pass == 2 then
          for _, k in ipairs(o.__kids) do
            if k.__type == "FontString" and k.__shown and plain(k.__text):sub(1, #label) == label then return o end
          end
        end
      end
    end
  end
end
local function press(label) -- false when no visible button shows that text; a disabled one is found but not clicked
  local b = findButton(label)
  if b then click(b) end
  return b ~= nil
end
local function tops()
  local t = {}
  for _, k in ipairs(UI.__kids) do if k ~= AH and k.__shown and not isRegion(k) then t[#t + 1] = k end end
  return t
end
local function slash(msg) if G.SlashCmdList.QUICKFLIPS then G.SlashCmdList.QUICKFLIPS(msg) end end

-- render -----------------------------------------------------------------------------------------
local STRATA = { WORLD = 1, BACKGROUND = 2, LOW = 3, MEDIUM = 4, HIGH = 5, DIALOG = 6, FULLSCREEN = 7, FULLSCREEN_DIALOG = 8, TOOLTIP = 9 }
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }
local function strata(o) return o.__strata or (o.__parent and strata(o.__parent)) or "MEDIUM" end
local function level(o) return o.__level or (o.__parent and level(o.__parent) + 1) or 0 end
local function top(o) while o.__parent and o.__parent ~= UI do o = o.__parent end return o end
local function underUI(o) local p = o.__parent; while p and p ~= UI do p = p.__parent end return p == UI and o ~= AH end
local function alpha(o) local a = 1; while o do a = a * (o.__alpha or 1); o = o.__parent end return a end
local function ancestor(a, b) -- is a an ancestor of b?
  local p = b.__parent
  while p do if p == a then return true end p = p.__parent end
end
local function related(a, b) return ancestor(a, b) or ancestor(b, a) end
local function laidOn(a, b) -- a region anchored onto another (an icon's border, a mark on its corner) is part of it
  local function on(x, y, depth) -- x anchored to y, or to a region that is itself anchored onto y
    for _, p in ipairs(x.__points) do
      local t = p[2]
      if t == y or (t and depth < 3 and t ~= x.__parent and on(t, y, depth + 1)) then return true end
    end
  end
  return on(a, b, 1) or on(b, a, 1)
end
local function esc(s) return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
local function solid(file) return type(file) == "string" and (file:lower():find("white8x8") or file:find("ChatFrameBackground")) end

local function render(state, sized) -- sized: a Size over 100%: placement and room only (fit is the same at every Size)
  local C, out, gid = { err = {} }, {}, 0
  local W, H = sized and ROOM.r or W, sized and SCREEN_H or H
  local function add(s) out[#out + 1] = s end
  local function box(l, t, w, h, fill, stroke, extra)
    add(('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" stroke="%s" %s/>'):format(l, t, math.max(w, 0), math.max(h, 0), fill, stroke, extra or ""))
  end
  local function lines(ls, ink, size, lh, jh)
    for i, ln in ipairs(ls) do
      local x, anchor = ink.l, "start"
      if jh == "CENTER" then x, anchor = (ink.l + ink.r) / 2, "middle" elseif jh == "RIGHT" then x, anchor = ink.r, "end" end
      local parts, cur, buf = {}, nil, {}
      local function flush() if #buf > 0 then parts[#parts + 1] = ('<tspan fill="#%s">%s</tspan>'):format(cur, esc(table.concat(buf))) end buf = {} end
      for _, u in ipairs(ln) do
        if u.color ~= cur then flush(); cur = u.color end
        buf[#buf + 1] = u.ch
      end
      flush()
      add(('<text x="%.1f" y="%.1f" font-size="%d" text-anchor="%s" xml:space="preserve">%s</text>'):format(x, ink.t + (i - 1) * lh + size * 0.82 + 1, size, anchor, table.concat(parts)))
    end
  end
  local function drawFrame(o, r)
    local tpl, w, h = o.__tpl or "", r.r - r.l, r.b - r.t
    if tpl:find("BasicFrameTemplate") then
      box(r.l, r.t, w, h, "#17130e", "#8a7448", 'stroke-width="2" rx="4"')
      box(r.l + 3, r.t + 3, w - 6, 19, "#6e5214", "#b08a2e", 'rx="2"')
      box(r.l + 5, r.t + 25, w - 10, h - 30, "#0c0a08", "#3d3527")
    elseif tpl:find("CloseButton") then
      box(r.l + 4, r.t + 4, w - 8, h - 8, "#6a1208", "#2a0703", 'rx="3"')
      add(('<text x="%.1f" y="%.1f" font-size="14" fill="#f0d0c0" text-anchor="middle">x</text>'):format((r.l + r.r) / 2, r.t + h / 2 + 4))
    elseif tpl:find("Inset") then
      box(r.l, r.t, w, h, "#0a0907", "#3d3527", 'rx="2"')
    elseif o.__type == "CheckButton" then
      local s = math.min(w, h) * 0.55
      local x, y = (r.l + r.r - s) / 2, (r.t + r.b - s) / 2
      box(x, y, s, s, "#111", o.__enabled and "#9a8a6a" or "#555", 'rx="2"')
      if o.__checked then
        add(('<path d="M%.1f %.1f l%.1f %.1f l%.1f %.1f" stroke="#ffd100" stroke-width="2.5" fill="none"/>'):format(x + s * 0.2, y + s * 0.5, s * 0.25, s * 0.3, s * 0.4, -s * 0.65))
      end
    elseif o.__type == "EditBox" then
      if tpl:find("InputBox") then box(r.l, r.t, w, h, "#000", "#5c5c5c", 'rx="2"') end
      local size, col = fontOf(o)
      if o.__font == nil then size, col = 12, "ffffff" end
      if o.__tc then col = hex3(unpack(o.__tc)) end -- SetTextColor (the Market item in its quality colour)
      local ls = layout(units(o.__text, col), size, w - 12, o.__multi)
      local lh = size + 2
      local n = math.max(1, math.min(#ls, math.floor(h / lh)))
      for k = #ls, n + 1, -1 do ls[k] = nil end
      local ink = { l = r.l + 6, t = o.__multi and r.t + 2 or (r.t + r.b - lh) / 2 }
      lines(ls, ink, size, lh, "LEFT")
    elseif tpl:find("Tab") then
      box(r.l, r.t, w, h, (o.__enabled and not o.__locked) and "#2a1d12" or "#4a3420", "#6b5a3a", 'rx="3"')
    elseif tpl:find("ButtonTemplate") then
      local quiet = o.__desat and o.__enabled
      local fill = not o.__enabled and "#3a3836" or quiet and "#2e2a26" or o.__locked and "#b2321c" or "#8c1c0e"
      box(r.l, r.t, w, h, fill, quiet and "#4d4842" or o.__enabled and "#2a0703" or "#222", 'rx="3"')
      if o.__enabled and not quiet then add(('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#d0603a" stroke-opacity="0.6"/>'):format(r.l + 3, r.t + 1.5, r.r - 3, r.t + 1.5)) end
    elseif tpl:find("ScrollFrame") then
      box(r.r + 4, r.t, 16, h, "#1b1b1b", "#444")
    elseif o.__natlas then
      box(r.l, r.t, w, h, o.__enabled and "#8c1c0e" or "#3a3836", "#2a0703", 'rx="3"')
      add(('<text x="%.1f" y="%.1f" font-size="7" fill="#f0d0c0">%s</text>'):format(r.l + 2, r.t + 8, esc(o.__natlas:match("%-(%a+)") or "")))
    elseif tpl ~= "" then
      box(r.l, r.t, w, h, "none", "#666", 'stroke-dasharray="2 2"')
      add(('<text x="%.1f" y="%.1f" font-size="8" fill="#888">%s</text>'):format(r.l + 2, r.t + 9, esc(tpl)))
    end
  end
  local function drawRegion(o, r)
    local p = o.__parent
    if o.__type == "FontString" then
      if r.lines then lines(r.lines, r.ink, r.size, r.lh, r.jh) end
      return
    end
    local sp = o.__special
    if sp and not ((sp == "highlight" and p.__locked) or (sp == "checked" and p.__checked)) then return end
    local w, h = r.r - r.l, r.b - r.t
    local c = o.__color or (solid(o.__file) and { 1, 1, 1, 1 })
    local v = o.__vc or { 1, 1, 1, 1 }
    if sp == "highlight" and not o.__color then
      box(r.l, r.t, w, h, "#7aa0ff", "none", 'fill-opacity="0.28"')
    elseif o.__grad then
      gid = gid + 1
      local g, a, b = o.__grad, o.__grad[2], o.__grad[3]
      local x2, y1, y2 = g[1] == "HORIZONTAL" and 1 or 0, g[1] == "HORIZONTAL" and 0 or 1, 0
      add(('<defs><linearGradient id="g%d" x1="0" y1="%d" x2="%d" y2="%d"><stop offset="0" stop-color="#%s" stop-opacity="%.2f"/><stop offset="1" stop-color="#%s" stop-opacity="%.2f"/></linearGradient></defs>')
        :format(gid, y1, x2, y2, hex3(a.r, a.g, a.b), a.a or 1, hex3(b.r, b.g, b.b), b.a or 1))
      box(r.l, r.t, w, h, "url(#g" .. gid .. ")", "none")
    elseif c then
      box(r.l, r.t, w, h, "#" .. hex3(c[1] * v[1], c[2] * v[2], c[3] * v[3]), "none", ('fill-opacity="%.3f"'):format((c[4] or 1) * (v[4] or 1)))
    elseif o.__file then
      local tint = "#" .. hex3(v[1], v[2], v[3])
      local f = tostring(o.__file)
      if f:find("Border") or f:find("Frame") or f:find("Edge") then
        box(r.l + 0.5, r.t + 0.5, w - 1, h - 1, "none", o.__vc and tint or "#9a9a9a", 'stroke-width="1.5"')
      else
        box(r.l, r.t, w, h, "#3c3c42", o.__vc and tint or "#77777f")
        local lbl = type(o.__file) == "number" and "icon" or f:match("([^\\/:]+)$") or f
        if w >= 24 and h >= 9 then
          add(('<text x="%.1f" y="%.1f" font-size="7" fill="#aaa">%s</text>'):format(r.l + 2, r.t + 8, esc(lbl:sub(1, math.floor(w / 4)))))
        end
      end
    end
  end

  -- what is visible, in draw order
  local frames, vis = {}, {}
  for _, o in ipairs(objects) do
    if underUI(o) and visible(o) then
      if not o.__special then vis[#vis + 1] = o end -- highlight/pushed textures are not laid out on their own
      if not isRegion(o) then frames[#frames + 1] = o end
    end
  end
  table.sort(frames, function(a, b)
    local sa, sb = STRATA[strata(a)] or 4, STRATA[strata(b)] or 4
    if sa ~= sb then return sa < sb end
    if level(a) ~= level(b) then return level(a) < level(b) end
    return a.__n < b.__n
  end)
  add(('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" font-family="Friz Quadrata TT, Palatino Linotype, Georgia, serif">'):format(W, H, W, H))
  add(('<rect width="%d" height="%d" fill="#23262b"/>'):format(W, H))
  add(('<text x="10" y="18" font-size="12" fill="#9aa">%s: QuickFlips layout preview (mock render; text widths are estimates)</text>'):format(state))
  if AH.__shown then
    local a = AH_RECT
    box(a.l, a.t, a.r - a.l, a.b - a.t, "#1b1c1f", "#8a8f99", 'stroke-dasharray="8 6" stroke-width="1.5"')
    add(('<text x="%.1f" y="%.1f" font-size="14" fill="#8a8f99" text-anchor="middle">AuctionHouseFrame (Blizzard, untouched)</text>'):format((a.l + a.r) / 2, (a.t + a.b) / 2))
  end
  for _, f in ipairs(frames) do
    local r = rectOf(f, C)
    local a = alpha(f)
    if a < 1 then add(('<g opacity="%.2f">'):format(a)) end
    if r then drawFrame(f, r) end
    local regs = {}
    for _, k in ipairs(f.__kids) do if isRegion(k) and k.__shown then regs[#regs + 1] = k end end
    table.sort(regs, function(x, y)
      local lx, ly = LAYER[x.__layer or "ARTWORK"] or 3, LAYER[y.__layer or "ARTWORK"] or 3
      if lx ~= ly then return lx < ly end
      if (x.__sub or 0) ~= (y.__sub or 0) then return (x.__sub or 0) < (y.__sub or 0) end
      return x.__n < y.__n
    end)
    for _, k in ipairs(regs) do
      local kr = rectOf(k, C)
      if kr then drawRegion(k, kr) end
    end
    if a < 1 then add("</g>") end
  end

  -- lint
  local issues, marks = {}, {}
  local function issue(kind, o, msg, r)
    issues[#issues + 1] = kind .. ": " .. path(o) .. (msg and ("  (" .. msg .. ")") or "")
    if r then marks[#marks + 1] = r end
  end
  local content = {}
  for _, o in ipairs(vis) do
    local r = rectOf(o, C)
    local hasText = o.__type == "FontString" and plain(o.__text):find("%S")
    if not r then
      issue("4 unplaced", o, C.err[o])
    elseif o.__type ~= "FontString" or hasText then
      local area = r.ink or r
      if r.cut and not sized then issue("2 truncated", o, r.cut, area) end
      local p = o.__parent
      if area.r > area.l and (area.l < 0 or area.t < 0 or area.r > W or area.b > SCREEN_H) then -- W: the room's
        issue("6 outside room", o, ("%d,%d-%d,%d outside the screen's %dx%d"):format(area.l, area.t, area.r, area.b, W, SCREEN_H), area)
      end
      if o.__type == "FontString" and p.__fs == o and not sized then
        local pr = rectOf(p, C)
        if pr and area.r - area.l > pr.r - pr.l - 4 then
          issue("2 truncated", o, ("button text est. %d px, button %d px"):format(area.r - area.l, pr.r - pr.l), area)
        end
      end
      local tl = top(o)
      local tr = tl ~= o and rectOf(tl, C)
      if tr and area.r > area.l and (area.l < tr.l - 2 or area.r > tr.r + 2 or area.t < tr.t - 2 or area.b > tr.b + 2) then
        issue("3 outside", o, ("%d,%d-%d,%d outside %s"):format(area.l, area.t, area.r, area.b, path(tl)), area)
      end
      local ins = o.__parent -- the nearest InsetFrameTemplate frame above it
      while ins and not (ins.__tpl or ""):find("InsetFrameTemplate") do ins = ins.__parent end
      local ir = ins and rectOf(ins, C)
      if ir and area.r > area.l and (area.l < ir.l - 2 or area.r > ir.r + 2 or area.t < ir.t - 2 or area.b > ir.b + 2) then
        issue("5 outside inset", o, ("%d,%d-%d,%d outside %s"):format(area.l, area.t, area.r, area.b, path(ins)), area)
      end
      local control = o.__type == "Button" or o.__type == "CheckButton" or o.__type == "EditBox"
      if control and (r.r - r.l < 1 or r.b - r.t < 1) then issue("4 unplaced", o, "zero size") end
      local icon = o.__type == "Texture" and o.__file and not solid(o.__file) and not o.__special
        and (LAYER[o.__layer or "ARTWORK"] or 3) >= 3
      if icon then
        local pr = rectOf(p, C)
        icon = pr and (r.r - r.l) * (r.b - r.t) < 0.9 * (pr.r - pr.l) * (pr.b - pr.t)
      end
      if hasText or control or icon then content[#content + 1] = { o = o, r = area, top = tl, strata = strata(o) } end
    end
  end
  local function overlap(a, b)
    return math.min(a.r, b.r) - math.max(a.l, b.l), math.min(a.b, b.b) - math.max(a.t, b.t)
  end
  for i = 1, #content do
    for j = i + 1, #content do
      local a, b = content[i], content[j]
      if a.top == b.top and a.strata == b.strata and not related(a.o, b.o) and not laidOn(a.o, b.o) then
        local dx, dy = overlap(a.r, b.r)
        if dx > 4 and dy > 4 then
          issue("1 overlap", a.o, ("%dx%d px with %s"):format(dx, dy, path(b.o)), a.r)
          marks[#marks + 1] = b.r
        end
      end
    end
  end
  local tl = tops()
  for i = 1, #tl do
    for j = i + 1, #tl do
      local a, b = rectOf(tl[i], C), rectOf(tl[j], C)
      if a and b and strata(tl[i]) == strata(tl[j]) then
        local dx, dy = overlap(a, b)
        if dx > 4 and dy > 4 then issue("1 overlap", tl[i], ("top-level frames: %dx%d px with %s"):format(dx, dy, path(tl[j]))) end
      end
    end
  end
  for _, m in ipairs(marks) do
    box(m.l - 1, m.t - 1, m.r - m.l + 2, m.b - m.t + 2, "none", "#ff3b3b", 'stroke-dasharray="3 2" stroke-opacity="0.8"')
  end
  add("</svg>")
  local f = assert(io.open(OUT .. "/" .. state .. ".svg", "wb"))
  f:write(table.concat(out, "\n"))
  f:close()
  return issues
end

-- states -----------------------------------------------------------------------------------------
local report = {}
-- the tooltip pass (docs/V043_SPEC.md 17.3, 17.7): every shown hover under Price check; a double line within 46
-- characters, a title pair within 40 (PriceUI's chars(): a coin icon counts 2)
local tipWidest = { n = 0 }
local function tipChars(s)
  s = tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "##"):gsub("|A.-|a", "##")
  return #s:gsub("[\128-\191]", "")
end
local function tipPass(name)
  local page, n, over, wide = QF.ui.pages.price, 0, {}, { n = 0 }
  local function under(o) while o do if o == page then return true end o = o.__parent end end
  for _, o in ipairs(objects) do
    if not isRegion(o) and o.__scripts.OnEnter and visible(o) and under(o) then
      tipLog = {}
      local ok = pcall(o.__scripts.OnEnter, o)
      local log = tipLog
      tipLog = nil
      if not ok then over[#over + 1] = "  tooltip raised an error: " .. path(o) end
      if #log > 0 then n = n + 1 end
      local first = true
      for _, c in ipairs(log) do
        if c[1] == "AddDoubleLine" or c[1] == "AddLine" or c[1] == "SetText" then
          if c[1] == "AddDoubleLine" then
            local title, w = first and c[4] == 1 and c[5] == 0.82 and c[6] == 0, tipChars(c[2]) + tipChars(c[3])
            local text = c[2] .. " | " .. c[3]
            if w > (title and 40 or 46) then over[#over + 1] = ("  tooltip line over %d characters (%d): %s"):format(title and 40 or 46, w, text) end
            if w > wide.n then wide.n, wide.text = w, text end
          end
          first = false
        end
      end
    end
  end
  if wide.n > tipWidest.n then tipWidest.n, tipWidest.text, tipWidest.state = wide.n, wide.text, name end
  report[#report + 1] = ("== %s tooltips: %d hover(s), widest double line %d characters%s, %d over"):format(name, n, wide.n,
    wide.text and (" (" .. wide.text .. ")") or "", #over)
  for _, x in ipairs(over) do report[#report + 1] = x end
  print(("%s: %d tooltip(s), %d over"):format(name, n, #over))
end
-- the gate states set the one judge's facts over Data's: JOVER's fields go over f.j (false: none); each state starts
-- without them and with no item's supply counted
local JOVER
do
  local fair = QF.fair
  QF.fair = function(...)
    local f = fair(...)
    if not (JOVER and f and f.j) then return f end
    local g, j = {}, {}
    for k, v in pairs(f) do g[k] = v end
    for k, v in pairs(f.j) do j[k] = v end
    for k, v in pairs(JOVER) do if v == false then j[k] = nil else j[k] = v end end
    g.j = j
    return g
  end
end
local VIEW = UI.__fixed
local function sizeSeg(o) -- Options' Size control: 100% / 115% / 130%
  local p = rawget(o, "parts")
  if p and #p == 3 and p[2].__fs and p[2].__fs.__text == "115%" then return o end
  for _, k in ipairs(o.__kids or {}) do local s = sizeSeg(k); if s then return s end end
end
local function state(name, drive)
  JOVER = nil
  if QF.sup.F then QF.sup.F.s, QF.sup.F.memo = {}, {} end
  local ok, skip = pcall(drive)
  if not ok then
    report[#report + 1] = "== " .. name .. ": SKIPPED, driving it raised an error: " .. tostring(skip)
  elseif skip then
    report[#report + 1] = "== " .. name .. ": SKIPPED, " .. skip
  else
    learnNames(ns)
    local seg, size0
    for _, k in ipairs(tops()) do if path(k):match("^panel") then seg = sizeSeg(k) end end
    -- every Size: Options' own Size control (SetScale on the panel and the addon's placing) in a UIParent the size of
    -- the room (16:9); a Size it greys there is not offered; no panel: 100% only
    for i, s in ipairs(ns.Core.SIZES) do
      local nm = s == 1 and name or ("%s@%d"):format(name, s * 100 + 0.5)
      if s ~= 1 and seg and not size0 then
        size0, ROOM.r, ROOM.b, UI.__fixed = QF.db.opt.size, math.max(W, math.floor(SCREEN_H * 16 / 9)), SCREEN_H, ROOM
        seg.parts[1].__scripts.OnClick(seg.parts[1], "LeftButton") -- placed and the control refreshed in the room
      end
      if s ~= 1 and seg and not seg.parts[i].__enabled then
        report[#report + 1] = "== " .. nm .. ": not offered (Options greys it: too tall for this room)"
      elseif s == 1 or seg then
        if s ~= 1 then seg.parts[i].__scripts.OnClick(seg.parts[i], "LeftButton") end
        local ok2, issues = pcall(render, nm, s ~= 1)
        if not ok2 then
          report[#report + 1] = "== " .. nm .. ": render failed: " .. tostring(issues)
        else
          report[#report + 1] = ("== %s: %d issue(s)"):format(nm, #issues)
          for _, x in ipairs(issues) do report[#report + 1] = x end
          print(("%s: %d lint issue(s)"):format(nm, #issues))
          if s == 1 and name:find("^price_") then tipPass(name) end
        end
      end
    end
    if size0 then -- back to 100% in the viewport, the saved Size as it was
      UI.__fixed = VIEW
      seg.parts[1].__scripts.OnClick(seg.parts[1], "LeftButton")
      QF.db.opt.size = size0
    end
  end
  report[#report + 1] = ""
end

state("floating_ledger", function()
  slash("ledger") -- the AH has never been opened
  if #tops() == 0 then return "/qf ledger shows nothing while the AH is closed" end
end)
-- close whatever /qf ledger left open, as the player would with the X
slash("ledger")
for _, t in ipairs(tops()) do if rawget(t, "CloseButton") then click(t.CloseButton) end end

M.Show(AH)
fire("AUCTION_HOUSE_SHOW")
local st = QF.snipe
-- Snipe row entries as Sniper.lua builds them; f: a fair value (Some unless ev says) with its layers (wm / wo / ns
-- and the detail strip's vm / vo / vs / lo / hi / p25 / p75 / range) and the judge's (r, newest, copies, ratio:
-- the d0 supply); x: the row's facts (grouped, reading: before the market memo)
local function row(id, price, f, x)
  x = x or {}
  local it = ITEMS[id]
  local d = { row = { key = id .. ":" .. it[3] .. ":" .. (x.sfx or 0) .. ":0", min = price, qty = x.qty or 1,
      itemKey = { itemID = id, itemLevel = it[3], itemSuffix = x.sfx or 0, battlePetSpeciesID = 0 } },
    id = id, key = tostring(id), page = x.page or 1, name = x.name or it[1], quality = it[2], search = x.search or PLATE,
    isNew = x.isNew, uncollected = x.uncollected, slot = x.slot, req = x.req, ilvl = x.ilvl, vendor = x.vendor, left = x.left,
    sfx = x.sfxName, loading = x.loading, class = 4, sub = x.sub or 4, inv = x.inv }
  if price > 0 then
    f = f or {}
    d.f = { v = f.v, ev = f.ev or (f.v and "Some"), wm = f.wm or 0, nm = f.wm or 0, wo = f.wo or 0, no = f.wo or 0,
      ws = (f.ns or 0) * 3, ns = f.ns or 0, has = f.has ~= false, gear = true, st = { str = 0.5 }, why = f.why,
      vm = f.vm or (f.wm and f.wm >= 3 and f.v), vo = f.vo or (f.wo and f.wo >= 3 and f.v), vs = f.vs, lo = f.lo, hi = f.hi,
      p25 = f.p25, p75 = f.p75, range = f.range or (x.req and ("req. " .. (x.req - 3) .. "-" .. (x.req + 3))) }
    -- in the suffix model's words (Data.lua's QF.fairSources, section 23): this item's listings drive it when it has any;
    -- its suffix as Snipe learns it (by its id, else from its name), never "without a suffix" for a suffixed name
    local df, sx = d.f, d.sfx or (x.sfx and x.sfx > 0 and "of the Defender") or ns.Core.suffixOf(d.name, nil, true) or "0"
    df.name = x.grouped and "?" or sx -- grouped: a browse row of an item with suffixes, itemSuffix 0
    if f.v then
      local wo, wm = df.wo, df.wm
      df.layer = wo > 0 and "item" or wm > 0 and "similar" or "other"
      df.s2 = wo > 0 and wo / (wo + 1) or 0
      df.s1 = (1 - df.s2) * (wm > 0 and wm / (wm + 1) or 0)
      df.s0 = 1 - df.s2 - df.s1
      df.nsim, df.simRange, df.mid, df.own = wm, df.range, f.vm or f.v, { ne = 0 }
      df.key = wo > 0 and { prices = { f.vo or f.v }, n = wo, t = NOW - 35 * 60, scan = true } or nil
      -- the one judge's facts (Data.lua's f.j): the resale is the fair value with a sale at it, one copy listed and a
      -- known market, unless f says otherwise (f.r false: no resale; f.newest false: no sale; f.copies)
      df.rIn = { fair = f.v }
      local r, term = ns.Core.resale(df.rIn)
      df.r, df.rTerm, df.rEv = f.r == nil and r or f.r or nil, term, f.rEv or df.ev
      df.j = { r = df.r, rEv = df.rEv, newest = f.newest ~= false and (f.newest or df.r) or nil, q = it[2], cls = "good",
        copies = f.copies or 1, hk = tostring(id) }
    end
    d.v = ns.Core.verdict(price, d.f, QF.ruleOf(d.search), { cut = 0.05, deposit = x.deposit or 100, str = 0.5, vendor = x.vendor,
      nosfx = d.f.name == "?", m = { ready = not x.reading, fresh = true, s0 = { known = true, ratio = f.ratio }, s1 = {} } })
    d.st = d.f.st
    if d.left then d.v.star = nil end
  end
  return d
end
local function counts(t)
  local n = { found = 0, match = 0, priced = 0, deals = 0, left = { suffix = 0, nosuffix = 0, own = 0, ilvl = 0, commodity = 0, nobuy = 0 } }
  for k, v in pairs(t or {}) do if type(v) == "table" then for r, x in pairs(v) do n.left[r] = x end else n[k] = v end end
  return n
end
-- the Snipe board's rows: the Plate search, page 1 of the cheapest
local LOFTY = row(9202, 26969, { v = 69900, wm = 4, wo = 3, vm = 74900, vo = 63300, lo = 50000, hi = 100000, p25 = 62100, p75 = 79900,
  range = "req. 47-53" }, { slot = "Legs", req = 50, ilvl = 55, inv = 7, isNew = true, sfx = 14333, deposit = 2534 })
local ROWS = {
  row(9201, 56000, { v = 117900, wm = 4, wo = 4, ns = 2, vs = 129900 }, { slot = "Legs", req = 57, ilvl = 62, inv = 7 }),
  LOFTY,
  row(9203, 9000, { v = 50000, wm = 5, wo = 3 }, { slot = "Hands", req = 45, ilvl = 50, inv = 10 }),
  row(9204, 9500, { v = 48100, wm = 6, wo = 3 }, { slot = "Shoulder", req = 45, ilvl = 50, inv = 3 }),
  row(9205, 9212, { v = 21700, wm = 5, wo = 3 }, { slot = "Waist", req = 45, inv = 6, deposit = 2003 }), -- 94s: under the 1g minimum
  row(9206, 33300, { v = 67200, ev = "Thin", wm = 4 }, { slot = "Legs", req = 49, inv = 7 }),
  row(9207, 34500, { v = 39900, wm = 5, wo = 4 }, { slot = "Head", req = 51, inv = 1 }),
  row(9208, 55200, { v = 47100, wm = 5, wo = 3 }, { slot = "Shoulder", req = 56, inv = 3 }),
  row(9209, 78900, { v = 26700, wm = 4, wo = 3 }, { slot = "Shoulder", req = 56, inv = 3 }),
  row(9210, 45000, { wm = 2 }, { slot = "Shoulder", req = 50, inv = 3 }),
}
table.sort(ROWS, ns.Core.rowOrder)
local LEFT = {
  row(9107, 0, nil, { left = "nobuy" }), row(9103, 250000, { v = 340000 }, { left = "own" }),
  row(9203, 30000, { v = 98000 }, { left = "suffix", sfxName = "of the Wolf", sfx = 14410, slot = "Hands", req = 46,
    name = "Revenant Gauntlets of the Wolf" }),
  row(9102, 31000, nil, { left = "nosuffix" }),
  row(9104, 900000, nil, { left = "ilvl", search = search("Ilvl", { ilvlMin = 60 }) }), row(9108, 25, nil, { left = "commodity" }),
}
local PAGE1 = counts({ found = 500, match = 63, priced = 59, deals = 4, left = { suffix = 398, nosuffix = 33, own = 6 } })
local ARMED = { auctionID = 101, buyout = 26969, link = link(9202), name = ITEMS[9202][1], key = "9202:55:14333:0", t = 5000, uncollected = false }
local function redraw()
  for _, fn in ipairs(QF.onDeals or {}) do fn() end
  for _, fn in ipairs(QF.onTarget or {}) do fn() end
end
-- Snipe's state, then the refreshes that draw it
local function snipe(t)
  st.current, st.i, st.page, st.full, st.owned, st.replaced, st.status, st.at, st.showLeft = PLATE, 1, 1, false, true, nil, "target", 5000 - 42, false
  st.rows, st.left, st.n, st.noScan, st.target, st.opened, st.filter = ROWS, LEFT, PAGE1, false, ARMED, LOFTY, "match"
  st.lastDeals = { Plate = 4, ["Mail legs < 60%"] = 1 }
  for k, v in pairs(t or {}) do if v == false then st[k] = nil else st[k] = v end end -- false: none
  redraw()
end
local function stateFrom(t) return function() snipe(t) end end
local function rowOf(id) for _, d in ipairs(ROWS) do if d.id == id then return d end end end
QF.db.snap = { F = { t = NOW - 35 * 60, n = 87605, u = "", i = {} } } -- the board's "Last scan 21:59 · 35 min ago"
-- Data.lua's market memo for the scan (its login job's, docs/V31_SPEC.md 5): every item known with no supply counted
-- that day or the day before, every suffix a good one
local function marketMemo()
  local t = QF.db.snap.F.t
  local d0 = ns.Core.day(t)
  local good = setmetatable({}, { __index = function() return "good" end })
  QF.sup.F = { t = t, d0 = d0, d1 = d0 - 1, s = {}, tot = { [d0] = 87605, [d0 - 1] = 87605 }, memo = {} }
  QF.sfc.F = { t = t, cls = setmetatable({}, { __index = function() return good end }), why = {} }
end
marketMemo()
state("snipe", function() -- the board: deals, a Thin one (too little data), non-deals, no price; Lofty selected and Buy armed
  if not QF.panel or not QF.panel.__shown then return "no panel shown after AUCTION_HOUSE_SHOW" end
  if not st then return "QF.snipe missing" end
  snipe()
end)
state("snipe_deals", stateFrom({ filter = "deals" }))
state("snipe_left", function()
  snipe({ opened = LEFT[3] })
  if not press("Show left-out (6)") then return "no Show left-out link" end
end)
state("snipe_before", stateFrom({ current = false, i = 0, page = 0, rows = {}, left = {}, n = counts(), owned = false, status = false, lastDeals = {},
  target = false, opened = false }))
local EPICS = search("Plate", { classes = { 4, { class = 4, sub = 4 } }, minLevel = 58, maxLevel = 60, qualities = { 4 } })
state("snipe_stateA", function() -- a saved search of its own (the board's Plate 58-60 epics)
  QF.db.searches[1] = EPICS
  snipe({ current = EPICS, full = true, rows = {}, left = {}, n = counts(), target = false, opened = false, status = "done" })
end)
QF.db.searches[1] = PLATE
state("snipe_stateB", stateFrom({ rows = {}, n = counts({ found = 500, left = { suffix = 431, nosuffix = 63, own = 6 } }), target = false,
  opened = false, status = "done" }))
local LASTSCAN = QF.db.lastScan
state("snipe_stateC", function() -- never scanned: no snapshot, Scan ready
  QF.db.snap, QF.db.lastScan = nil, 0
  local none = {}
  for _, id in ipairs({ 9202, 9201, 9207 }) do none[#none + 1] = row(id, 30000, { why = "noscan" }, { slot = "Legs", req = 50 }) end
  snipe({ full = true, rows = none, left = {}, noScan = true, n = counts({ found = 3, match = 3 }), target = false, opened = none[2],
    status = "done" })
end)
QF.db.snap, QF.db.lastScan = { F = { t = NOW - 35 * 60, n = 87605, u = "", i = {} } }, LASTSCAN
state("snipe_stateD", function()
  local thin = row(9206, 33600, { v = 67200, ev = "Thin", wm = 4 }, { slot = "Legs", req = 49, inv = 7 })
  local close = row(9207, 34500, { v = 39900, wm = 5, wo = 4 }, { slot = "Head", req = 51, inv = 1 })
  snipe({ rows = { thin, close }, left = {}, n = counts({ found = 500, match = 2, priced = 2 }), target = false, opened = thin,
    status = "done" })
end)
state("snipe_replaced", function() snipe({ owned = false, replaced = true, status = "replaced", target = false, opened = rowOf(9207) }) end)
state("snipe_allpages", function()
  snipe({ page = 3, full = true, status = "done", opened = rowOf(9205), target = false,
    n = counts({ found = 1183, match = 63, priced = 59, deals = 4, left = { suffix = 1100, nosuffix = 14, own = 6 } }) })
end)
state("snipe_saturated", function() -- docs/V2_SELL_FOCUS_SPEC.md 24: deals with 2 or more listed; the widest row's badges on line 2
  local sat = row(9203, 9000, { v = 50000, wm = 5, wo = 3 }, { slot = "Hands", req = 45, ilvl = 50, inv = 10, qty = 4 })
  local wide = row(9206, 23000, { v = 67200, wm = 4, wo = 3 }, { slot = "Legs", req = 49, ilvl = 54, inv = 7, qty = 12, isNew = true,
    uncollected = true })
  local thin = row(9201, 33300, { v = 117900, ev = "Thin", wm = 4 }, { slot = "Legs", req = 57, ilvl = 62, inv = 7, qty = 2, page = 2 })
  local list = { wide, sat, thin }
  for _, d in ipairs(ROWS) do if d.id ~= 9203 and d.id ~= 9206 and d.id ~= 9201 then list[#list + 1] = d end end
  table.sort(list, ns.Core.rowOrder)
  snipe({ rows = list, opened = sat, target = false, status = "done" })
end)
state("snipe_more", function()
  snipe()
  local b
  for _, o in ipairs(objects) do
    if o.__type == "Button" and visible(o) then
      for _, k in ipairs(o.__kids) do if k.__type == "FontString" and plain(k.__text):find("^More %(") then b = o end end
    end
  end
  if not b then return "no More (N) chip" end
  click(b)
end)
-- the one judge (docs/V31_SPEC.md 15): a star, a grouped row and rows failing evidence, listed, flooded and price
local GATED = {
  row(9203, 9000, { v = 50000, wm = 5, wo = 3 }, { slot = "Hands", req = 45, ilvl = 50, inv = 10 }),
  row(9204, 9500, { v = 48100, wm = 6, wo = 3 }, { slot = "Shoulder", req = 45, ilvl = 50, inv = 3, grouped = true }),
  row(9206, 20000, { v = 67200, wm = 4, newest = false }, { slot = "Legs", req = 49, inv = 7 }),
  row(9201, 30000, { v = 117900, wm = 4, wo = 4, copies = 3 }, { slot = "Legs", req = 57, ilvl = 62, inv = 7 }),
  row(9207, 20000, { v = 39900, wm = 5, wo = 4, ratio = 1.5 }, { slot = "Head", req = 51, inv = 1 }),
  row(9208, 40000, { v = 47100, wm = 5, wo = 3 }, { slot = "Shoulder", req = 56, inv = 3 }),
}
table.sort(GATED, ns.Core.rowOrder)
local function gated(t)
  local n = counts({ found = 500, match = #GATED, priced = #GATED, deals = 1 })
  local o = { rows = GATED, left = {}, n = n, target = false, opened = GATED[1], lastDeals = { Plate = 1 } }
  for k, v in pairs(t or {}) do o[k] = v end
  snipe(o)
end
state("snipe_gate_rows", function() gated() end)
state("snipe_gate_long", function() -- the longest long forms in the verdict line: too many copies listed, then no sale
  gated({ opened = row(9201, 30000, { v = 117900, wm = 4, wo = 4, copies = 999 }, { slot = "Legs", req = 57, ilvl = 62, inv = 7 }) })
end)
state("snipe_gate_long_evidence", function()
  gated({ opened = row(9206, 20000, { v = 67200, wm = 4, newest = false }, { slot = "Legs", req = 49, inv = 7 }) })
end)
state("snipe_reading", function() -- rows judged before the market memo is ready
  local rows = {}
  for i, d in ipairs(ROWS) do
    if d.f and d.f.v then rows[#rows + 1] = row(d.id, d.row.min, { v = d.f.v, wm = d.f.wm, wo = d.f.wo }, { slot = d.slot, req = d.req, inv = d.inv, reading = true }) end
  end
  snipe({ rows = rows, target = false, opened = rows[1] })
end)
snipe()
-- the editor: the user's Plate search (its old impossible slots), the picker, the details, all armor, a new search
state("editor", function()
  if not press('Edit "Plate"') then return 'no Edit "Plate" button' end
end)
state("editor_picker", function()
  if not (press("+ Add suffix") or press("+1 more")) then return "no + Add suffix chip" end
end)
state("editor_details", function()
  if not press("+ 2 · What counts as a deal") then return "no section 2 title" end
  if not press("details") then return "no details link" end
end)
press("Close")
press("Cancel")
state("editor_all", function()
  snipe({ current = SEARCHES[3] })
  if not press('Edit "Cheap BoE belts"') and not press("Edit search") then return "no Edit button" end
end)
press("Cancel")
state("editor_new", function()
  snipe()
  if not press("+ New search") then return "no + New search chip" end
end)
press("Cancel")
-- the left column's tallest states (8.2): Type and Slots on 3 rows each (a chip that is on is 14 px wider) with an old
-- Neck slot's note, and 12 of 13 slots picked (Slots on 4 rows); then the note reached while editing
local function armor(name, subs, invs)
  local s = search(name, { classes = { 4 }, qualities = { 2, 3, 4 }, minLevel = 45, maxLevel = 60 })
  for _, x in ipairs(subs) do s.classes[#s.classes + 1] = { class = 4, sub = x } end
  for _, x in ipairs(invs) do s.classes[#s.classes + 1] = { class = 4, inv = x } end
  return s
end
local function editOn(s)
  local list = QF.db.searches
  list[#list + 1] = s
  snipe({ current = s })
  local ok = press('Edit "' .. s.name .. '"') or press("Edit search")
  list[#list] = nil
  if not ok then return "no Edit button" end
end
state("editor_tall", function() -- and 5 suffixes: the read-back counts them
  local s = armor("Body armor", { 1, 2, 3, 4 }, { 1, 3, 5, 7, 10, 8, 2 })
  s.suffixes = { "of the Bear", "of the Champion", "of the Defender", "of the Knight", "of the Physician" }
  return editOn(s)
end)
press("Cancel")
state("editor_slots4", function()
  return editOn(armor("Most slots", { 1, 2, 3, 4, 0 }, { 1, 2, 3, 16, 5, 9, 10, 6, 7, 8, 11, 12 }))
end)
press("Cancel")
state("editor_untick", function() -- tick Jewelry & other, pick Neck, untick Jewelry & other
  local skip = editOn(SEARCHES[4])
  if skip then return skip end
  for _, b in ipairs({ "Jewelry & other", "Neck", "Jewelry & other" }) do
    if not press(b) then return "no " .. b .. " chip" end
  end
end)
press("Cancel")
snipe()
-- the Ledger: Sold flips, Unsold (the stale row open), Totals by item (a row open)
local LEDGER_FAIR = { [ITEMS[9201][1]] = 129900, [ITEMS[9211][1]] = 26200, [ITEMS[9212][1]] = 9500, [ITEMS[9204][1]] = 48100,
  [ITEMS[9104][1]] = 16400000 }
local realMarket = QF.market
QF.market = function(key, id, c, price)
  local itemID = id or tonumber(tostring(key or ""):match("^(%d+)"))
  local name = itemID and ITEMS[itemID] and ITEMS[itemID][1]
  local v = name and LEDGER_FAIR[name]
  if not v then return realMarket(key, id, c, price) end
  local f = { v = v, ev = "Some", wm = 5, nm = 5, wo = 3, no = 3, ws = 0, ns = 0, range = "req. 47-53" }
  return v, "Some", 8, nil, f
end
state("ledger_sold", function()
  if not press("Ledger") then return "no Ledger tab" end
  if not press(ITEMS[9101][1]) then return "no Bloodforged Chestpiece row to open" end -- the user's example flip
end)
state("ledger_unsold", function()
  if not press("Unsold") then return "no Unsold view" end
  if not press(ITEMS[9211][1]) then return "no Revenant Shoulders lot to open" end -- held, stale
end)
state("ledger_totals", function()
  if not press("Totals by item") then return "no Totals by item view" end
  if not press("Bloodforged Chestpiece") then return "no Bloodforged Chestpiece item to open" end
end)
-- V2SellFocus, V2SellFocusStates and SellFocusPanel (docs/V2_SELL_FOCUS_SPEC.md 16): the user's six bag items and every
-- listing near them (tests/fixtures/sell_nearby.lua), the scan 4 h 25 min before, their log and fair values; Your
-- auctions from the Sell mockup's 23 auctions (tests/fixtures/sell_sample.lua), 6 of them checked
local Core = ns.Core
local KEEP = { now = NOW, log = QF.db.log, snap = QF.db.snap.F, market = QF.market, lastScan = QF.db.lastScan }
NOW = NB.now
for id, it in pairs(NB.items) do
  local f, i = {}, 0
  for x in (it[2] .. ":"):gmatch("([^:]*):") do i = i + 1; f[i] = tonumber(x) end
  ITEMS[id] = { it[1] or nil, 2, f[6] or 0, f[8] or 0 } -- no name: not cached, so the plain label shows
  QF.db.items[id] = it[2]
end
ITEMS[2772] = { "Iron Ore", 1, 0, 150, 20 }
for i, a in ipairs(SELL.owned) do
  ITEMS[9400 + i] = { a[1], 2, 55, a[7] * 5 } -- vendor x 0.2: a new 8 h deposit equal to the cancel cost
  QF.db.items[9400 + i] = ("4:4:%d:2:50:55:50:%d"):format(a[2], a[7] * 5)
end
QF.loadItems()
QF.db.snap.F = { t = NB.scanAt, n = 997, u = "", i = NB.snap(Core) }
marketMemo()
for id, s in pairs(NB.h) do QF.db.h.F[tostring(id)] = s end
for name, part in pairs(NB.SFX) do QF.learnSuffix("X " .. name, "X", nil, "1:" .. part) end
local FAIR = {}
for _, b in ipairs(NB.bag) do FAIR[b.id] = b.fair end
-- the six's fair values held (the source's), in the layered table's words; sell_fair_suffix shows the suffix model's own
QF.market = function(key, id, c, price)
  local itemID = id or tonumber(tostring(key or ""):match("^(%d+)"))
  local f = FAIR[itemID]
  if f then
    local x = { has = true, gear = false }
    for k, v in pairs(f) do x[k] = v end
    local req = QF.factsFor(itemID, nil, nil, true).req
    x.range = "req. " .. (req - 3) .. "-" .. (req + 3)
    return x.v, x.ev, 8, nil, x
  end
  return KEEP.market(key, id, c, price)
end
-- the log: the fixture's (the six's buys, posts and expiries, your other posts, past sales), then Your auctions' lots
QF.db.log = {}
for i, e in ipairs(NB.log) do
  local x = { house = "F" }
  for k, v in pairs(e) do x[k] = v end
  QF.db.log[i] = x
end
local function sellEv(daysAgo, e, name, extra)
  local r = { t = NOW - math.floor(daysAgo * D), e = e, name = name, house = "F" }
  for k, v in pairs(extra or {}) do r[k] = v end
  QF.db.log[#QF.db.log + 1] = r
end
OWNED = {}
for i, a in ipairs(SELL.owned) do
  local id = 9400 + i
  sellEv(3 - i * 0.01, "buy", a[1], { amt = a[4], link = link(id), key = tostring(id) })
  for k = 1, a[5] do
    sellEv(2.5 - i * 0.01 + k * 0.001, "post", a[1], { amt = a[3], dep = a[7], link = link(id), key = tostring(id) })
    if k < a[5] then sellEv(2.5 - i * 0.01 + k * 0.001 + 0.0002, "expired", a[1]) end
  end
  OWNED[i] = { auctionID = 7000 + i, itemKey = { itemID = id, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 }, itemLink = link(id),
    status = a[8] and 1 or 0, quantity = 1, buyoutAmount = a[3], timeLeftSeconds = a[6] and a[6] + 120 }
  CANCEL[7000 + i] = a[7]
end
table.sort(QF.db.log, function(a, b) return a.t < b.t end)
local LOG0 = {} -- the log as built: each fresh visit starts from it (a state's posts consume the lots)
for i, e in ipairs(QF.db.log) do LOG0[i] = e end
QF.fire(QF.onLog, {})
QF.fairChanged()
local NAMES = {}
for i, b in ipairs(NB.bag) do NAMES[i] = NB.name(b.id, b.sfx) end
local JADE, GAUNT, REV, CROWN, LEGS, PAUL = unpack(NAMES)
local function sellBag(extra)
  BAG[0] = { n = 16 }
  for i, b in ipairs(NB.bag) do BAG[0][i] = { id = b.id, sfx = b.sfx, guid = "Item-" .. i, nb = true } end
  for k, v in pairs(extra or {}) do BAG[0][k] = v end
end
local function sellPage() return QF.ui.pages.sell end
local function bagsChanged() fire("BAG_UPDATE_DELAYED") end
local function tick(sec) -- the clock on: Post's 1 s hold runs out, its repaint and the 1 s ticker's
  CLOCK = CLOCK + sec
  elapse(sec)
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
end
local function line(kind) -- the first shown line of a kind in the nearby list
  for _, l in ipairs(sellPage().B.lines) do if l.__shown and l.it and l.it.kind == kind then return l end end
end
-- every item "checked under 60 s ago" (spec 21.2): the automatic search of an item coming into view stays out of the
-- boards that are not about it (sell_checking shows it)
local function quiet() QF.sell.checked = setmetatable({}, { __index = function() return CLOCK end, __newindex = function() end }) end
local function fresh() -- a new visit: the six back in the bags, nothing posted or chosen, Jade in focus and armed
  local S = QF.sell
  quiet()
  S.auto, S.seen, S.one, S.noFresh, S.moved, S.settle = {}, nil, {}, {}, nil, nil
  S.pend, S.warn, S.late, S.note, S.said, S.cap, S.check = nil, nil, {}, nil, nil, nil, nil
  S.posted, S.released, S.choice, S.custom, S.showAll, S.live, S.liveItem = {}, {}, {}, {}, {}, {}, {}
  S.sort, S.order, S.body, S.lineOffset, S.page = "bag", nil, "nearby", 0, 1
  local o = QF.db.opt
  o.sellRange, o.sellFold3, o.sellDur = 10, false, 2
  TIMERS, BROWSE, SEARCH = {}, {}, {}
  QF.db.log = {}
  for i, e in ipairs(LOG0) do QF.db.log[i] = e end
  QF.fire(QF.onLog, {})
  QF.fairChanged()
  sellBag()
  bagsChanged()
  QF.showSell(JADE)
  tick(1)
end
local function post() -- a click on Post, its item gone, its CREATED
  local pb = sellPage().post
  if not pb.post then return "Post is not armed: " .. tostring(pb.tooltipText) end
  local slot = pb.post.slot
  click(pb)
  BAG[0][slot] = nil
  fire("AUCTION_HOUSE_AUCTION_CREATED", 5000 + slot)
  bagsChanged()
end
fire("OWNED_AUCTIONS_UPDATED")
QF.sell.ownedAt = NOW - 120 -- "Read 2 min ago"
for i, c in pairs(SELL.checked) do
  QF.sell.lows[Core.itemKeyString(OWNED[i].itemKey)] = { low = c[1] or nil, n = c[1] and 3 or 0, t = NOW - c[2] * 60 }
end
sellBag()
quiet()
state("sell_focus", function() -- the default board: Jade in focus, Suggested, Levels +-10, your suffix only, Post armed
  if not press("Sell") then return "no Sell tab" end
  fresh()
  if not sellPage().post.post then return "Post not armed: " .. tostring(sellPage().post.tooltipText) end
end)
state("sell_after_post", function() -- board A: Jade posted (its CREATED), Gauntlets in focus, held 1 s, the status
  return post()
end)
fresh()
state("sell_checking", function() -- 21.3: the Gauntlets come into view and send their one search: Post waits for it
  QF.sell.checked = {}
  QF.showSell(GAUNT)
  tick(1)
  local pb = sellPage().post
  if pb.post or not QF.sell.auto then return "Post is not waiting for the search: " .. tostring(pb.tooltipText) end
end)
fresh()
state("sell_post_all", function() -- 21.4: three Jade Legplates of the Champion, each with its own lot: Post all 3, the totals
  sellBag({ [7] = { id = 14920, sfx = "of the Champion", guid = "Item-7", nb = true }, [8] = { id = 14920, sfx = "of the Champion", guid = "Item-8", nb = true } })
  for _ = 1, 2 do QF.logEvent({ e = "buy", name = JADE, link = NB.link(14920, "of the Champion"), key = NB.key(14920, "of the Champion"), amt = 30000 }) end
  bagsChanged()
  QF.showSell(JADE)
  tick(1)
  local p = sellPage().post.post
  if not (p and p.qty == 3) then return "Post all 3 is not armed: " .. tostring(sellPage().post.tooltipText) end
end)
fresh()
state("sell_nofair", function() QF.showSell(PAUL); tick(1) end) -- board B
state("sell_blizzard", function() -- board C: the Templar Crown in Blizzard's own Sell slot
  blizzSell = { bagID = 0, slotIndex = 4 }
  fire("CURSOR_CHANGED")
  QF.showSell(CROWN)
  tick(1)
end)
blizzSell = nil
state("sell_quick", function() QF.showSell(JADE); tick(1); if not press("Quick") then return "no Quick card" end end)
state("sell_typed", function() -- 2g 00s typed on Jade: under break-even
  press("Suggested")
  local b = sellPage().P.boxes
  b[1].__text, b[2].__text, b[3].__text = "2", "00", "00"
  b[1].__scripts.OnTextChanged(b[1], true)
end)
fresh()
state("sell_posting", function() click(sellPage().post) end) -- no CREATED yet
fresh()
state("sell_confirm", function() click(sellPage().post); fire("AUCTION_HOUSE_POST_WARNING") end)
fresh()
state("sell_failed", function() click(sellPage().post); fire("UI_ERROR_MESSAGE", 1, "Item not found") end)
fresh()
state("sell_stack", function() -- an Iron Ore x35 stack at the end of the queue, in focus
  sellBag({ [7] = { id = 2772, count = 35, guid = "Item-7" } })
  bagsChanged()
  QF.showSell("Iron Ore")
end)
fresh()
state("sell_noscan", function() -- the snapshot 4 days old
  QF.db.snap.F.t = NOW - 4 * D
  QF.fairChanged()
  bagsChanged()
  press("Sell") -- the header repaints with the tab, so its scan line ages too
end)
QF.db.snap.F.t = NB.scanAt
QF.fairChanged()
fresh()
state("sell_search_outcome", function() -- another search answered: "Replaced: press again" for 8 s
  if not press("Check nearby now") then return "no Check nearby now" end
  BROWSE[1] = { itemKey = { itemID = 9104, itemLevel = 55, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 100000, totalQuantity = 1 }
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end)
fresh()
state("sell_live", function() -- Check nearby now's answer for Jade: 8 rows (4 with "of the Champion"), not every page ("First 500 only.")
  if not press("Check nearby now") then return "no Check nearby now" end
  for k, r in ipairs({ { 10208, 13900, 20, 12753 }, { 14850, 15800, 3 }, { 10133, 24500, 7, 12753 }, { 8280, 11700, 12 }, { 14920, 19900, 5 },
    { 14920, 69999, 1, 12753 }, { 14940, 16900, 2, 12753 }, { 12414, 30000, 4 } }) do
    BROWSE[k] = { itemKey = { itemID = r[1], itemLevel = 50, itemSuffix = r[4] or 0, battlePetSpeciesID = 0 }, minPrice = r[2], totalQuantity = r[3],
      containsOwnerItem = false } -- Jade's own post came back to the bags, so its 6g 99s 99c row is another seller's
  end
  QF.db.sfxId[12753] = "of the Champion"
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end)
fresh()
state("sell_exact", function() -- ledger 214-217: Check nearby now finds 3 of Jade "of the Champion" from 6g 83s (other sellers')
  if not press("Check nearby now") then return "no Check nearby now" end
  for k, r in ipairs({ { 14920, 68300, 3 }, { 10133, 113799, 1 }, { 10208, 30000, 5 } }) do
    BROWSE[k] = { itemKey = { itemID = r[1], itemLevel = 50, itemSuffix = 12753, battlePetSpeciesID = 0 }, minPrice = r[2],
      totalQuantity = r[3], containsOwnerItem = false }
  end
  QF.db.sfxId[12753] = "of the Champion"
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  if not line("listing") then return "no listing line" end
end)
fresh()
local stub = QF.market
QF.market = KEEP.market -- the suffix model itself for this state (section 23)
QF.db.live.F = {}
QF.fairChanged()
state("sell_fair_suffix", function() -- the sample data, Check nearby now's 3 of Jade "of the Champion" from 6g 83s recorded
  -- as that key's newest view; the Fair card's words say what drove it
  if not press("Check nearby now") then return "no Check nearby now" end
  for k, r in ipairs({ { 14920, 68300, 3 }, { 10133, 113799, 1 } }) do
    BROWSE[k] = { itemKey = { itemID = r[1], itemLevel = 50, itemSuffix = 12753, battlePetSpeciesID = 0 }, minPrice = r[2],
      totalQuantity = r[3], containsOwnerItem = false }
  end
  QF.db.sfxId[12753] = "of the Champion"
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  if not press("Fair") then return "no Fair card" end
end)
QF.market = stub
QF.db.live.F = {}
QF.fairChanged()
fresh()
state("sell_item_checked", function() -- Check this item now on the Gauntlets: every live listing, its time left
  QF.showSell(GAUNT)
  tick(1)
  if not press("Check this item now") then return "no Check this item now" end
  for k, r in ipairs({ { 39899, 3, true, "of the Champion" }, { 40000, 1, false, "of the Champion" }, { 40000, 1, false, "of the Champion" },
    { 40000, 2, false, "of the Champion" }, { 19300, 2, false, "of the Wolf" }, { 33000, 2, false, "of the Bear" } }) do
    SEARCH[k] = { auctionID = 800 + k, buyoutAmount = r[1], quantity = 1, timeLeft = r[2], containsOwnerItem = r[3],
      itemLink = NB.link(10380, r[4]) }
  end
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10380, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
end)
fresh()
state("sell_suffix_none", function() -- Commander's Leggings at Levels +-2: nothing with "of Holy Wrath" near, said plainly
  QF.db.opt.sellRange = 2
  QF.showSell(LEGS)
  tick(1)
  if not line("note") then return "no note" end
end)
fresh()
state("sell_show_all", function() -- a group 1 of 6 listings, "show all" pressed
  QF.showSell(GAUNT)
  tick(1)
  for k = 1, 6 do
    SEARCH[k] = { auctionID = 820 + k, buyoutAmount = 38000 + k * 1100, quantity = 1, timeLeft = 2, itemLink = NB.link(10380, "of the Champion") }
  end
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10380, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  local l = line("more")
  if not l then return "no show all line" end
  click(l)
end)
fresh()
state("sell_range0", function() QF.db.opt.sellRange = 0; bagsChanged() end)
state("sell_range20", function() QF.db.opt.sellRange = 20; bagsChanged() end)
fresh()
state("sell_history", function() -- the Revenant Chestplate's History
  QF.showSell(REV)
  tick(1)
  if not press("History") then return "no History switch" end
end)
fresh()
state("sell_posted_focus", function() -- every item posted: the last stays in focus, "Posted 8 h"
  for _ = 1, 6 do
    local bad = post()
    if bad then return bad end
    tick(1)
  end
end)
fresh()
state("sell_closed", function() -- floating away from the AH: Post, Check nearby now and Check this item now disabled
  M.Hide(AH)
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger")
  if not press("Sell") then return "no Sell tab" end
end)
M.Show(AH)
fire("AUCTION_HOUSE_SHOW")
press("Sell")
fresh()
state("sell_empty", function() -- board D
  BAG[0] = { n = 16 }
  bagsChanged()
end)
fresh()
state("sell_paged", function() -- 12 rows: the page tiles and the widest header (In your bags 12, Your auctions 23, Most
  -- profit, Next scan in 14:59)
  local more = {}
  for k, id in ipairs({ 10208, 10133, 14850, 8280, 10091, 12414 }) do more[6 + k] = { id = id, guid = "Item-" .. (6 + k), nb = true } end
  sellBag(more)
  bagsChanged()
  QF.db.lastScan = NOW - 1
  press("Ledger")
  press("Sell") -- the header strip laid out again for Sell (UI.lua's header on a tab switch)
  if not press("Bag order") then return "no Order link" end
end)
QF.db.lastScan = KEEP.lastScan
press("Most profit")
fresh()
do -- not drawn: every item's reason, status and Post label in each card fit (at most 2 lines; the label within 224 px)
  local bad = {}
  for _, name in ipairs(NAMES) do
    for _, card in ipairs({ "Quick", "Fair", "Your usual", "Suggested" }) do
      QF.showSell(name)
      tick(1)
      press(card)
      local P = sellPage().P
      for _, part in ipairs({ "why", "status" }) do
        local r = P[part].__shown and measure(P[part])
        if r and r.cut then bad[#bad + 1] = ("2 truncated: %s %s %s (%s)"):format(card, name, part, r.cut) end
      end
      local fs = P.post.__fs
      local w = fs and M.GetStringWidth(fs) or 0
      if w > 224 then bad[#bad + 1] = ("2 truncated: %s %s Post label %q est. %d px, room 224"):format(card, name, plain(fs.__text), w) end
    end
  end
  report[#report + 1] = ("== sell_why (each item in each card, not drawn): %d issue(s)"):format(#bad)
  for _, x in ipairs(bad) do report[#report + 1] = x end
  report[#report + 1] = ""
  print(("sell_why: %d lint issue(s)"):format(#bad))
end
fresh()
-- Your auctions: the mockup (Overlord's Spaulders selected), a cancel in flight, the row cancelled, before any read
fire("OWNED_AUCTIONS_UPDATED")
QF.sell.ownedAt = NOW - 120
state("auctions", function()
  if not press("Your auctions") then return "no Your auctions view" end
  click(sellPage().aucList.rows[2])
end)
state("auctions_cancel", function()
  local b = sellPage().aucList.rows[2].cancel
  if not b.auctionID then return "row 2's Cancel is not armed: " .. tostring(b.tooltipText) end
  click(b)
end)
state("auctions_cancelled", function() fire("AUCTION_CANCELED", 7002) end)
state("auctions_none", function()
  QF.sell.owned, QF.sell.ownedIDs, QF.sell.aSel, QF.sell.status = nil, nil, nil, nil -- a new visit: no status yet
  bagsChanged()
end)
fire("OWNED_AUCTIONS_UPDATED")
press("In your bags")
-- Price check (docs/V2_PHASE4_SPEC.md 19): the Sell focus world's real scan, its log and names; scan days 3 h apart; the
-- Plate search. The preview renders Size 100% only (GetEffectiveScale), so the 115% and 130% boards are not drawn here.
local function pcPage() return QF.ui.pages.price end
local function pcType(text) local b = pcPage().lookup.box; b.__text = text; b.__scripts.OnTextChanged(b, true) end
local function pcEnter(text) local b = pcPage().lookup.box; if text then b.__text = text end; b.__scripts.OnEnterPressed(b) end
local function pcPrice(c) -- typed into the price boxes, then Enter
  local bx = pcPage().lookup.boxes
  bx[1].__text = c and tostring(math.floor(c / 10000)) or ""
  bx[2].__text = c and ("%02d"):format(math.floor(c / 100) % 100) or ""
  bx[3].__text = c and ("%02d"):format(c % 100) or ""
  bx[3].__scripts.OnEnterPressed(bx[3])
end
local function pcCheck(results, id) -- Check listings now, and the item search's answer
  click(pcPage().check)
  SEARCH = results
  NOW = NOW + 5
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  SEARCH = {}
end
local function hit(id, sfx, price) return { auctionID = 8000 + price % 997, buyoutAmount = price, quantity = 1, timeLeft = 2,
  itemLink = NB.link(id, sfx), itemKey = { itemID = id, itemLevel = 54, itemSuffix = 0, battlePetSpeciesID = 0 } } end
QF.db.names = {}
for id, it in pairs(NB.items) do if it[1] then QF.db.names[id] = it[1] end end
QF.db.names[9107] = ITEMS[9107][1]
local scanDay = math.floor(NB.scanAt / D)
QF.db.scanAt.F = { [scanDay - 1] = NB.scanAt - D - 3 * 3600, [scanDay] = NB.scanAt }
QF.fire(QF.onLog, {})
local REV = 10128
state("price_empty", function()
  if not press("Price check") then return "no Price check tab" end
  pcPage().P.item = nil
  QF.fire(QF.onLog, {})
end)
state("price_lofty", function() -- the board: an item with suffixes, its suffix, a typed price, the Plate rule
  pcEnter("Revenant Chestplate of the Defender")
  pcPrice(40000)
end)
state("price_noprice", function() pcPrice(nil) end)
-- the one judge in Price check (docs/V31_SPEC.md 15): the Revenant Chestplate of the Defender with these facts; pct: a
-- price at that share of its base, typed
local SOLD = 100000000 -- a sale over any resale: the base is the resale (4g 89s, as in the spec's words)
local function pcFacts(j, pct)
  JOVER = j
  pcEnter("Revenant Chestplate of the Defender")
  pcPrice(nil)
  local x = pcPage().P.goodX
  if pct and x and x.base then pcPrice(math.floor(x.base * pct / 100) * 100) end
end
local GOOD = { r = 48900, newest = SOLD, copies = 1, cls = "good", yoursBad = false }
local function with(t) local j = {}; for k, v in pairs(GOOD) do j[k] = v end; for k, v in pairs(t) do j[k] = v end; return j end
state("price_good_resale", function() pcFacts(GOOD, 0.5) end)
state("price_gate", function() pcFacts(with({ copies = 3 }), 0.5) end)
state("price_noprice_gate", function() -- prices sliding: its low now half its usual low
  local m, hk = QF.sup.F, tostring(REV)
  m.s[hk] = {}
  for d = m.d0 - 7, m.d0 do m.tot[d], m.s[hk][d] = 87605, { n = 5, min = 100000 } end
  pcFacts(with({ lo1 = 50000 }))
end)
state("price_gate_longest", function() -- the longest word-form line: it fits 386 px at 14 px, or is cut with its text in H.lineTip
  pcFacts(with({ cls = "unknown", q = 2, r = 9999900 }))
  local H -- the header strip: the frame holding the verdict line
  for _, k in ipairs(pcPage().__kids) do if rawget(k, "line") and rawget(k, "good") then H = k end end
  local t = plain(H.line.__text or "")
  local whole -- the cut line's whole text: H.lineTip's last string line
  for _, l in ipairs(H.lineTip and H.lineTip[2] or {}) do if type(l) == "string" then whole = l end end
  note("price_gate_longest: " .. (t:find("%.%.%.$") and ("cut to \"" .. t .. "\", its whole text in H.lineTip: \"" .. tostring(whole) .. "\"")
    or ("\"" .. t .. "\" fits 386 px at 14 px")))
end)
state("price_suggest", function() pcPrice(40000); pcType("rev") end)
state("price_suffixes", function()
  pcPage().suggest:Hide()
  pcEnter("Revenant Chestplate")
end)
state("price_checked", function()
  pcPage().sfxMenu:Hide()
  pcEnter("Revenant Chestplate of the Defender")
  pcPrice(40000)
  pcCheck({ hit(REV, "of the Defender", 30000), hit(REV, "of the Knight", 41000), hit(REV, "of the Champion", 52000) }, REV)
end)
state("price_one_suffix", function()
  QF.pruneLive(function() return false end); QF.sell.liveItem = {}; QF.fairChanged()
  pcCheck({ hit(REV, "of the Knight", 41000) }, REV)
end)
QF.pruneLive(function() return false end); QF.sell.liveItem = {}; QF.fairChanged()
-- one suffix (docs/V043_SPEC.md 1-8): the house's sales of the Revenant Chestplate ("day:price:group", db.sales); a scan
-- counts the sales days again (its supply and suffix classes kept: the mock has no login job to read them again)
local function pcSales(list)
  QF.db.sales.F[tostring(REV)] = list and table.concat(list, ",") or nil
  local sup, sfc = QF.sup.F, QF.sfc.F
  QF.fire(QF.onScanDone)
  QF.sup.F, QF.sfc.F = sup, sfc
end
local function sale(d, p, sfx) return ("%d:%d:%s"):format(QF.today() - d, p, NB.SFX[sfx]) end
state("price_one_borrowed", function() -- the only Strength listed: buying it leaves nothing of the suffix; a sale left out
  pcSales({ sale(1, 10000, "of Strength") })
  pcEnter("Revenant Chestplate of Strength")
  pcPrice(nil)
end)
state("price_one_math_borrowed", function() -- the price math alone under the borrowed line (2 lines): F 88, FX's 5 rows
  JOVER = with({ copies = 3, rEv = "Some" })
  pcPrice(nil)
end)
state("price_one_sold", function() -- 7 rows: 12 Defender sales on 6 days (Sold slot 2 cut), one under half the middle listing
  local s = { sale(3, 20000, "of the Defender") }
  for d = 1, 6 do for i = 1, 2 do s[#s + 1] = sale(d, 45000 + d * 1111 + i * 99, "of the Defender") end end
  pcSales(s)
  pcEnter("Revenant Chestplate of the Defender")
end)
pcSales(nil)
QF.db.sfxId[12754] = "of the Defender"
local function pcExact(results) -- Check listings now on one suffix: the exact key's answer (8)
  click(pcPage().check)
  local k = QF.snipe.itemKey
  if not (k and k.itemSuffix ~= 0) then return "the check did not send the exact key" end
  SEARCH = results
  NOW = NOW + 5
  fire("ITEM_SEARCH_RESULTS_UPDATED", k)
  SEARCH = {}
end
state("price_one_checked", function()
  pcEnter("Revenant Chestplate of the Defender")
  return pcExact({ hit(REV, "of the Defender", 30000), hit(REV, "of the Defender", 35000) })
end)
state("price_one_checked_none", function() return pcExact({}) end)
QF.db.sfxId[12754] = nil
QF.pruneLive(function() return false end); QF.fairChanged()
state("price_one_long", function() -- the longest suffix name and Blocked line: it fits 386 px at 14 px
  pcEnter("Revenant Chestplate of Shadow Protection")
  JOVER = with({ copies = 999, copyCap = 30, rEv = "Some" })
  pcPrice(nil)
  local t = { pcPage().head.line, pcPage().fair.src, pcPage().facts.title }
  for i, f in ipairs(t) do t[i] = "\"" .. plain(f.__text or "") .. "\"" end
  note("price_one_long: " .. table.concat(t, ", "))
end)
state("price_one_math", function() -- the price math alone at its longest: the widest Good buy up to, 999 copies (2 lines)
  pcEnter("Revenant Chestplate of the Defender")
  JOVER = with({ copies = 999, copyCap = 30, r = 1420000 })
  pcPrice(nil)
  note("price_one_math: \"" .. plain(pcPage().fair.math.__text or "") .. "\"")
end)
state("price_menu", function() -- two-line rows; the longest meta: 24 listed from 999g 99s · 12 sold, middle 999g 99s
  local s, ps = {}, {}
  for i = 1, 12 do s[i] = sale(1, 9999900, "of Shadow Protection") end
  for i = 1, 10 do ps[i] = 9999900 end
  pcSales(s)
  QF.recordLive(REV, "of Shadow Protection", ps, 24)
  pcEnter("Revenant Chestplate")
end)
pcPage().sfxMenu:Hide()
pcSales(nil)
QF.pruneLive(function() return false end); QF.fairChanged()
state("price_nofair", function() -- a gear item no scan saw: no fair value, what to do
  QF.db.items[9301] = "4:4:7:2:20:25::"
  QF.db.names[9301] = "Bulwark Legplates"
  QF.loadItems()
  QF.fire(QF.onLog, {})
  pcEnter("Bulwark Legplates of the Physician")
end)
state("price_goods", function() pcEnter(ITEMS[9107][1]); pcPrice(9000) end)
local LONG = "Alabaster Plate Pauldrons"
local function longWorld(on) -- a 30-character search name first; a newer look at the item at about 180g
  if on then
    local s = {}
    for k, v in pairs(PLATE) do s[k] = v end
    s.name = "Plate pauldrons for my alt 60%"
    table.insert(QF.db.searches, 1, s)
    QF.recordLive(8319, "of the Physician", { 1790000, 1800000, 1810000, 1820000, 1830000 }, 5)
  else
    table.remove(QF.db.searches, 1)
    QF.pruneLive(function() return false end)
    QF.fairChanged()
  end
end
state("price_long", function()
  longWorld(true)
  pcEnter(LONG .. " of the Physician")
  pcPrice(1234500)
end)
state("price_wide", function()
  local f = pcPage().P.f
  if not f.v then return "no fair value for the long item" end
  pcPrice(math.floor(f.v * 1.51 / 100) * 100)
end)
longWorld(false)
state("price_history", function() -- a losing item: Risky and a long history line
  local n = #QF.db.log
  for i = 1, 2 do
    local t = NOW - (3 - i) * D
    local name, key = "Templar Crown of the Knight", NB.key(10168, "of the Knight")
    QF.db.log[#QF.db.log + 1] = { e = "buy", t = t, name = name, key = key, link = NB.link(10168, "of the Knight"), amt = 1234500, house = "F" }
    QF.db.log[#QF.db.log + 1] = { e = "post", t = t + 60, name = name, key = key, amt = 999999, dep = 2006, house = "F" }
    QF.db.log[#QF.db.log + 1] = { e = "sold", t = t + 3600, name = name, amt = 949999, house = "F" }
  end
  QF.db.log[#QF.db.log + 1] = { e = "buy", t = NOW - 60, name = "Templar Crown of the Knight", key = NB.key(10168, "of the Knight"),
    amt = 19900, house = "F" }
  QF.fire(QF.onLog, {})
  pcEnter("Templar Crown of the Knight")
  pcPrice(19900)
  for i = #QF.db.log, n + 1, -1 do QF.db.log[i] = nil end
end)
QF.fire(QF.onLog, {})
state("price_trend", function() -- 8 scan days: the trend line under the bars
  local pts = {}
  for k = 1, 8 do pts[k] = ("%d:%d:%d:6"):format(scanDay - 12 + (k > 4 and k + 3 or k), k > 4 and 47000 or 50000, 52000) end
  QF.db.h.F["14920"] = table.concat(pts, ";")
  pcEnter("Jade Legplates") -- Any suffix: one suffix has no moves box (docs/V043_SPEC.md 2)
  pcPage().sfxMenu:Hide()
  pcPrice(30000)
end)
QF.db.h.F["14920"] = NB.h[14920]
state("price_notfound", function() pcEnter("Zzzz Legplates of Nothing at All") end)
state("price_nonames", function() -- a fresh snapshot, but no names yet
  local names = QF.db.names
  QF.db.names, pcPage().P.item, pcPage().P.notFound = {}, nil, nil
  QF.fire(QF.onLog, {})
  QF.db.names = names
end)
state("price_stale_nonames", function()
  local names, snap = QF.db.names, QF.db.snap.F
  QF.db.names, QF.db.snap.F, pcPage().P.item = {}, nil, nil
  QF.fire(QF.onLog, {})
  QF.db.names, QF.db.snap.F = names, snap
end)
state("price_stale", function() -- the scan over 3 days old: the page still renders from history
  local snap = QF.db.snap.F
  QF.db.snap.F = { t = snap.t - 4 * D, n = snap.n, u = "", i = snap.i }
  QF.fairChanged()
  QF.fire(QF.onLog, {})
  pcEnter("Revenant Chestplate of the Defender")
  pcPrice(40000)
  QF.db.snap.F = snap
  QF.fairChanged()
end)
state("price_closed", function() -- floating away from the AH: everything from saved data, Check listings now disabled
  M.Hide(AH)
  fire("AUCTION_HOUSE_CLOSED")
  slash("ledger")
  if not press("Price check") then return "no Price check tab while floating" end
  pcEnter("Revenant Chestplate of the Defender")
  pcPrice(40000)
end)
slash("ledger")
for _, t in ipairs(tops()) do if rawget(t, "CloseButton") then click(t.CloseButton) end end
M.Show(AH)
fire("AUCTION_HOUSE_SHOW")
pcPage().P.item = nil

-- back to the other boards' world
NOW, QF.db.log, QF.db.snap.F, QF.market, QF.db.lastScan = KEEP.now, KEEP.log, KEEP.snap, KEEP.market, KEEP.lastScan
QF.fire(QF.onLog, {})
QF.fairChanged()

state("snipe_caps", function() -- an item cap under the armed buyout; unsold stock over its cap
  QF.db.opt.itemCap, QF.db.opt.dailyCap, QF.db.opt.tiedCap = 2, 300, 1000
  if not press("Snipe") then return "no Snipe tab" end
  snipe({ opened = rowOf(9209) })
end)
QF.db.opt.itemCap, QF.db.opt.tiedCap, QF.db.opt.dailyCap = 0, 0, 0
-- Explore v3 (docs/V3_EXPLORE_SPEC.md 16): a pass's results put straight into QF.explore (the job is
-- glue_explore_test's): entries with their resale, class, flood and gate; the idea buckets; QF.sfc; your flips
do
  local X, realLedger = QF.explore, QF.ledger
  local snapT = QF.db.snap.F.t
  local d0 = Core.day(snapT)
  local NAMES = { [9301] = "Nightscape Tunic", [9302] = "Guardian Armor", [9303] = "Templar Legplates", [9304] = "Lofty Legguards",
    [9305] = "Ravager's Greatsword", [9306] = "Band of the Unbroken Covenant", [9308] = "Shadowhide Vest",
    [9309] = "Exceptionally Long-Named Ceremonial Battle Greatsword", [9310] = "Frostwoven Gloves", [9311] = "Chain Hauberk",
    [9312] = "Wolfstalker Boots", [9313] = "Silver Band", [9314] = "Mooncloth Robe", [9315] = "Revenant Legplates", [9316] = "Jade Pendant" }
  local FACTS = { -- id = class, sub, inv, q, req, ilvl, vendor
    [9301] = { 4, 2, 5, 2, 36, 41, 10000 }, [9302] = { 4, 2, 20, 2, 37, 42, 10000 }, [9303] = { 4, 4, 7, 2, 52, 57, 12000 },
    [9304] = { 4, 4, 7, 2, 50, 55, 12670 }, [9305] = { 2, 8, 17, 2, 47, 52, 9000 }, [9306] = { 4, 0, 11, 3, 58, 63, 8000 },
    [9308] = { 4, 2, 5, 2, 38, 43, 10000 }, [9309] = { 2, 8, 17, 3, 58, 63, 9000 }, [9310] = { 4, 1, 10, 2, 44, 49, 3000 },
    [9311] = { 4, 3, 5, 2, 31, 36, 6000 }, [9312] = { 4, 2, 8, 2, 46, 51, 1400 }, [9313] = { 4, 0, 11, 2, 40, 45, 20 },
    [9314] = { 4, 1, 20, 2, 58, 63, 9000 }, [9315] = { 4, 4, 7, 2, 45, 50, 9000 }, [9316] = { 4, 0, 2, 2, 55, 60, 5000 } }
  for id, x in pairs(FACTS) do
    QF.setItem(id, { class = x[1], sub = x[2], inv = x[3], q = x[4], req = x[5], ilvl = x[6], vendor = x[7] })
  end
  for _, s in ipairs({ { 9304, "of the Defender", "b104" }, { 9301, "of the Monkey", "b100" }, { 9310, "of the Sorcerer", "b106" },
    { 9315, "of the Defender", "b104" }, { 9316, "of Frost Protection", "b120" } }) do
    QF.learnSuffix(NAMES[s[1]] .. " " .. s[2], NAMES[s[1]], false, s[1] .. ":" .. s[3])
  end
  -- the suffix classes at this snapshot: jewelry has 16 good names (the longest Suffixes line)
  local JEWEL = { "of Frost Protection", "of Nature's Wrath", "of Holy Wrath", "of the Physician", "of the Elder", "of the Knight",
    "of the Champion", "of the Owl", "of the Eagle", "of the Falcon", "of the Monkey", "of the Tiger", "of the Bear", "of the Wolf",
    "of the Boar", "of the Gorilla" }
  local function sfc()
    local cls = { ["4.4"] = { ["of the Defender"] = "good", ["of the Monkey"] = "horrible" },
      ["4.2"] = { ["of the Monkey"] = "good", ["of Agility"] = "good", ["of the Bear"] = "mid", ["of the Tiger"] = "good", ["of Stamina"] = "mid" },
      ["4.1"] = { ["of the Sorcerer"] = "good", ["of the Elder"] = "good", ["of Nature's Wrath"] = "good", ["of the Owl"] = "mid",
        ["of Frost Protection"] = "horrible" }, ["4.0"] = {}, ["W.2H"] = { ["of the Quickblade"] = "good" } } -- as on the real file
    local why = { ["4.4"] = { ["of the Defender"] = { ns = 11, sr = 1.3, nf = 40, factor = 1.2 } }, ["4.2"] = {}, ["4.1"] = {}, ["4.0"] = {},
      ["W.2H"] = { ["of the Quickblade"] = { ns = 0, nf = 40, factor = 1.2 } } }
    for i, n in ipairs(JEWEL) do cls["4.0"][n], why["4.0"][n] = "good", { ns = 6, sr = 2 - i / 20, nf = 0 } end
    QF.sfc.F = { t = snapT, cls = cls, why = why }
  end
  local entries = {}
  local function add(id, sfx, t)
    local x = FACTS[id]
    local e = { key = id .. "|" .. (sfx or "0"), id = id, sfx = sfx, name = sfx or "0", parts = { b1 = true }, mine = 0, ev = "Some",
      dep = math.floor(x[7] * 0.2), str = 0.5, st = { str = 0.5 }, class = x[1], sub = x[2], inv = x[3], q = x[4], req = x[5],
      ilvl = x[6], vendor = x[7], cls = sfx and "good" or "none", flooded = false }
    for k, v in pairs(t) do e[k] = v end
    e.n = e.n or 2
    e.rIn = e.rIn or { fair = e.v, next = e.p2 }
    e.r, e.rTerm = Core.resale(e.rIn)
    e.rEv = e.rEv or (e.rIn.sale and "Solid" or "Some")
    -- the one judge, as judgeName runs it: a sale at the resale unless t.newest says (false: none), one copy listed
    -- unless t.copies, the market known and the item's supply ratio as its d0 flood measure
    local j = { r = e.r, rEv = e.rEv, newest = t.newest ~= false and (t.newest or e.r) or nil, q = e.q, cls = e.cls,
      copies = t.copies or 1, lo1 = e.p, lo2 = e.p2 }
    local o = { cut = 0.05, deposit = e.dep, str = 0.5, vendor = e.vendor,
      m = { ready = true, fresh = true, s0 = { known = true, ratio = e.ratio }, s1 = {} } }
    e.gain = Core.profit(0, e.v, o)
    e.vd = Core.verdict(e.p, { v = e.v, ev = e.ev, r = e.r, rEv = e.rEv, j = j }, { maxPct = 0.7, minProfit = 10000, minEv = "Some",
      src = "explore" }, o)
    local x = e.vd.x
    e.x, e.V, e.base, e.profit = x, x.V, x.base, e.vd.profit
    local mp, mn = x.maxPct, x.minProfit
    x.maxPct, x.minProfit = nil, nil
    e.gate0 = Core.stealGate(x) -- without the boxes
    x.maxPct, x.minProfit = mp, mn
    entries[#entries + 1] = e
    return e
  end
  -- steals
  add(9304, "of the Defender", { p = 20000, p2 = 70000, v = 69600, bucket = "U.4.4.50", rIn = { fair = 69600, sale = 70000, ns = 12, salesFrom = "item", next = 70000 } })
  add(9301, "of the Monkey", { p = 19500, p2 = 50000, v = 81300, n = 5, ratio = 0.9, priceRatio = 0.95, bucket = "U.4.2.30",
    rIn = { fair = 81300, sale = 80000, ns = 8, salesFrom = "item", next = 50000 } })
  add(9306, nil, { p = 30000, p2 = 90000, v = 95000, bucket = "R.4.50" })
  add(9309, "of the Quickblade", { p = 12000, p2 = 50500, v = 52000, n = 4, ratio = 1.1, bucket = "R.2.50",
    rIn = { fair = 52000, next = 50500 } })
  add(9302, "of the Bear", { p = 21000, p2 = 66000, v = 67600, n = 3, cls = "mid", rIn = { fair = 67600, sale = 68000, ns = 7, salesFrom = "item", next = 50000, mine = 50000 } })
  add(9308, "of the Tiger", { p = 25500, p2 = 62000, v = 61000, bucket = "U.4.2.30", rIn = { fair = 61000, next = 62000 } })
  add(9310, "of the Sorcerer", { p = 5000, p2 = 25000, v = 20000, n = 3, bucket = "U.4.1.40", rIn = { fair = 20000, sale = 19900, ns = 3, salesFrom = "item", next = 25000 } })
  -- left out: one per gate, and the longest words
  add(9305, nil, { p = 10000, p2 = 50000, v = 51000, n = 3 })
  add(9303, "of the Monkey", { p = 16000, p2 = 60000, v = 61000, n = 3, cls = "horrible" })
  add(9311, "of the Owl", { p = 10000, p2 = 40000, v = 29200, n = 4, cls = "unknown", rIn = { fair = 29200, next = 40000 } })
  add(9312, "of the Monkey", { p = 20000, p2 = 35000, v = 34900, n = 12, ratio = 2.1, flooded = true })
  add(9313, nil, { p = 100, p2 = 150, v = 40400, n = 5 })
  add(9315, "of the Defender", { p = 15000, p2 = 60000, v = 61000, n = 3, copies = 3 })
  add(9316, "of Frost Protection", { p = 9000, p2 = 40000, v = 41000, n = 2, newest = false })
  add(9314, "of the Elder", { p = 700000, p2 = 1200000, v = 2000000, newest = 900000, rIn = { fair = 2000000, sale = 2100000, ns = 12, salesFrom = "similar" } })
  -- your flips by bucket (14 days): plate 50-60 flooded and covered, plate 40-49, cloth, leather, Rare armor
  local FLIPS = {}
  local function flips(key, n, profit, daysAgo)
    for i = 1, n do FLIPS[#FLIPS + 1] = { key = key, profit = profit, sellT = NOW - math.floor((daysAgo or 7) * D) + i, house = "F" } end
  end
  flips("9304:b104", 164, 37800, 14); flips("9315:b104", 40, 30000); flips("9310:b106", 12, 15000); flips("9301:b100", 10, 20000)
  flips("9306", 10, 50000)
  local BUCKETS = { -- L, S, flL, items
    ["U.4.4.50"] = { 900, 68, 459, { 9304, 9303 } }, ["U.4.4.40"] = { 300, 12, 30, { 9315 } }, ["U.4.1.40"] = { 120, 6, 0, { 9310 } },
    ["U.4.2.30"] = { 200, 8, 20, { 9301, 9308 } }, ["R.4.50"] = { 80, 1, 0, { 9306 } }, ["R.2.50"] = { 40, 1, 0, { 9309 } } }
  -- an idea group (docs/V31_SPEC.md 12.2) from { L, S, flL, items }: sales on 10 items over 8 days, bargains on 2 days
  local function group(b, o)
    local g = { L = b[1], S = b[2], flL = b[3], skeys = 10, sdays = {}, crowdL = 0, items = {}, floors = {},
      deals = { { d = d0 - 1, profit = 20000 }, { d = d0 - 2, profit = 25000 } } }
    for _, id in ipairs(b[4]) do g.items[tostring(id)] = true end
    for i = 1, 8 do g.sdays[d0 - i] = true end
    for k, v in pairs(o or {}) do g[k] = v end
    return g
  end
  local function reset()
    X.state, X.house, X.snapT, X.n, X.simX, X.today, X.at, X.stale, X.d0 = "done", "F", snapT, 87776, QF.db.opt.sim, QF.today(), NOW, nil, d0
    X.entries, X.names, X.bySim, X.byId, X.dirty, X.bought = entries, NAMES, {}, {}, {}, {}
    X.total, X.done, X.keys, X.noName, X.noFacts = 3800, 3800, 22392, 41, 3
    X.b, X.tot, X.sup, X.fl, X.mL, X.mS, X.held = {}, {}, {}, {}, 87776, 1914, {}
    for k, b in pairs(BUCKETS) do X.b[k] = group(b) end
    for d = d0 - 7, d0 do X.tot[d] = 10000 end -- supply by day: 0.9 .. 1.2 of usual; prices 11% under usual
    for id in pairs(FACTS) do
      X.sup[id] = {}
      for d = d0 - 7, d0 do X.sup[id][d] = { n = d == d0 and 12 or (d % 2 == 0 and 9 or 11), med = 10000 } end
      X.fl[id] = { nil, false, 0.89 }
    end
    for _, e in ipairs(entries) do X.byId[e.id] = X.byId[e.id] or {}; table.insert(X.byId[e.id], e); e.judged, e.bought = nil, nil end
    X.fl[9312] = { 2.1, true, 0.89 }
    local V = X.V
    V.section, V.showLeft, V.sel, V.saved, V.d, V.de, V.buying, V.failed, V.bought, V.note = "steals", nil, {}, {}, nil, nil, nil, nil, nil, nil
    X.F.maxPct, X.F.minProfit = 0.7, 10000
    st.opened, st.target, st.status = nil, nil, nil
    sfc()
  end
  local function pg() return QF.ui.pages.explore end
  local function rowOfKey(k) -- the row of an entry, the list scrolled until it shows
    local tbl = pg().steals
    for _ = 1, 20 do
      for _, r in ipairs(tbl.rows) do if r.__shown and r.item and r.item.key == k then return r end end
      tbl.__scripts.OnMouseWheel(tbl, -1)
    end
    error("no row " .. k, 0)
  end
  local function repaint() pg().__scripts.OnShow(pg()) end
  local noFlips
  local function explore(fn)
    return function()
      local sub = G.C_Item.GetItemSubClassInfo
      G.C_Item.GetItemSubClassInfo = function(class, s) if class == 2 and s == 8 then return "Two-Handed Swords" end return sub(class, s) end
      QF.ledger = function()
        local led, t = realLedger(), {}
        for k, v in pairs(led) do t[k] = v end
        t.flips = noFlips and {} or FLIPS
        return t
      end
      QF.db.searches = { unpack(SEARCHES) } -- Add to Snipe saves into a copy
      reset()
      pg().steals.offset = 0
      if not press("Explore") then G.C_Item.GetItemSubClassInfo = sub; return "no Explore tab" end
      repaint()
      local ok, skip = pcall(fn or function() end, pg())
      G.C_Item.GetItemSubClassInfo = sub
      if not ok then error(skip, 0) end
      return skip
    end
  end
  local function box(b, v) b.__text = v; b.__scripts.OnEditFocusLost(b) end
  local function ideas(p) click(p.sections.parts[2]) end
  local function check(p, key)
    if key then click(rowOfKey(key)) end
    CLOCK = CLOCK + 1
    click(p.strip.check)
  end
  local function armed(p, key, buyout, judged)
    check(p, key)
    local d = X.V.d
    st.target = { auctionID = 501, buyout = buyout, link = link(9110), name = NAMES[d.id], key = d.id .. ":0:0:0", t = CLOCK }
    st.status = "target"
    if judged then X.V.de.judged = judged end
    redraw()
  end
  state("explore_steals", explore())
  state("explore_steal_long", explore(function(p) -- the longest name with all four badges: the quality badge dropped first
    click(rowOfKey("9309|of the Quickblade"))
  end))
  state("explore_steal_checking", explore(function(p) check(p) end))
  -- the longest Buy label, armed as Check now's live answer would arm it (the strip at the same live price)
  local function live12() return { unit = 123456, units = { 123456, 250000 }, r = 249900, term = "next", t = { fair = 260000, next = 250000 },
    profit = 110000, at = CLOCK } end
  state("explore_steal_armed", explore(function(p) armed(p, nil, 123456, live12()) end))
  state("explore_steal_capped", explore(function(p)
    QF.db.opt.dailyCap = 10
    armed(p, nil, 123456, live12())
  end))
  QF.db.opt.dailyCap = 0
  state("explore_steal_notdeal", explore(function(p)
    check(p)
    st.status = "notdeal"
    X.V.de.judged = { unit = 30000, units = { 30000, 22000 }, r = 21900, term = "next", t = { fair = 95000, next = 22000 }, profit = -9800,
      gate = "price", at = CLOCK }
    redraw()
  end))
  state("explore_steal_live", explore(function(p)
    armed(p, nil, 45000, { unit = 45000, units = { 45000, 80000 }, r = 79900, term = "next", t = { fair = 95000, next = 80000 }, profit = 28800,
      at = CLOCK })
  end))
  state("explore_buying", explore(function(p)
    armed(p, nil, 20000)
    click(p.buy)
    redraw()
  end))
  elapse(11) -- the purchase's 10 s timeout: no Buying... left over
  state("explore_bought", explore(function(p)
    local e = entries[1]
    X.bought[e.key], X.V.bought, X.V.sel.steals = true, { e = e, amt = 20000 }, e.key
    repaint()
  end))
  state("explore_buy_failed", explore(function(p) -- as after a real Buy that failed: PostClick took the target
    armed(p, nil, 45000, { unit = 45000, units = { 45000, 80000 }, r = 79900, term = "next", t = { fair = 95000, next = 80000 }, profit = 28800,
      at = CLOCK })
    st.target = nil
    X.V.failed = X.V.d
    redraw()
  end))
  state("explore_busy", explore(function(p)
    X.V.note = "A commodity: buy it in Blizzard's Buy tab."
    redraw()
  end))
  state("explore_left_out", explore(function(p) click(p.leftLink) end))
  state("explore_left_long", explore(function(p)
    click(p.leftLink)
    rowOfKey("9314|of the Elder")
  end))
  state("explore_left_selected", explore(function(p)
    click(p.leftLink)
    click(rowOfKey("9311|of the Owl"))
  end))
  state("explore_ideas", explore(function(p) ideas(p) end))
  state("explore_idea_long", explore(function(p) -- the longest name with both badges
    ideas(p)
    local cd = X.L.cards[1]
    cd.key, cd.parts.flood, cd.cover = "U.4.0.50", 0.64, { s = SEARCHES[1], share = 0.93 }
    redraw()
  end))
  state("explore_ideas_v31", explore(function(p) -- 5 cards, each passing every bar (docs/V31_SPEC.md 12.3)
    X.b = {}
    for _, k in ipairs({ "U.4.4.50", "U.4.4.40", "U.4.1.40", "U.4.2.30", "R.4.50" }) do X.b[k] = group(BUCKETS[k], { flL = 0, S = 40 }) end
    box(p.atMost, "60") -- judged again with these groups
    ideas(p)
  end))
  state("explore_ideas_none_near", explore(function(p) -- 3 near-miss groups; the first fails every bar, its line 2 cut
    X.b = { ["U.4.4.50"] = group(BUCKETS["U.4.4.50"], { skeys = 1 }), ["U.4.2.30"] = group(BUCKETS["U.4.2.30"], { deals = {} }),
      ["U.4.1.40"] = group(BUCKETS["U.4.1.40"], { flL = 100 }) }
    box(p.atMost, "60")
    ideas(p)
    local cd = X.L.nearCards[1]
    cd.fails, cd.ratio0, cd.growth0, cd.floorMed = { "sales", "sellthrough", "deals", "flooded", "supply", "growing", "sliding", "listed" },
      1.4, 0.4, 0.8
    redraw()
  end))
  state("explore_idea_saved", explore(function(p)
    ideas(p)
    click(p.cards[1].add)
  end))
  state("explore_idea_covered", explore(function(p) -- after a /reload: the card's search (s.idea) reads In your searches
    ideas(p)
    click(p.cards[1].add)
    X.V.saved = {}
    box(p.atMost, "70") -- a rule box change sorts again: Saved (off) and In Snipe as "..."
  end))
  state("explore_steals_none_left", explore(function(p) -- the longest body: every gate and the Rare and Epic line
    box(p.atMost, "1")
    local L = X.L
    L.under, L.left, L.gates, L.rare, L.rareSteals = 507, {}, { vendor = 154, suffix = 28, unknown = 19, listed = 9, flooded = 85,
      evidence = 1, price = 200, profit = 12 }, 35, 0
    for i = 1, 507 do L.left[i] = entries[8] end
    redraw()
  end))
  state("explore_steals_none_empty", explore(function(p) box(p.minProfit, "999") end))
  state("explore_steals_none_near", explore(function(p) -- every steal with 3 of its suffix listed: the near misses
    local was = {}
    for i, e in ipairs(entries) do was[i] = e.x.copies; e.x.copies = 3 end
    box(p.atMost, "60")
    for i, e in ipairs(entries) do e.x.copies = was[i] end
  end))
  state("explore_left_v31", explore(function(p) -- each new word form; the longest ("too little suffix data") fits 292 px
    click(p.leftLink)
    rowOfKey("9311|of the Owl")
  end))
  noFlips = true
  state("explore_ideas_none", explore(function(p)
    X.mS = 0 -- no seen sales: no idea scores
    repaint()
    ideas(p)
  end))
  noFlips = nil
  state("explore_running", explore(function(p)
    X.state, X.done = "running", 1560
    repaint()
  end))
  X.state = "done"
  local realSnap = QF.db.snap.F
  state("explore_stale", explore(function(p)
    QF.db.snap.F = { t = (TODAY - 4) * D + 3600, n = 87605, u = "", i = {} }
    repaint()
    redraw() -- the header's scan age too
  end))
  state("explore_stale3", explore(function(p)
    QF.db.snap.F = { t = (TODAY - 3) * D + 3600, n = 87605, u = "", i = {} }
    repaint()
    redraw()
  end))
  state("explore_noscan", explore(function(p)
    QF.db.snap.F = nil
    repaint()
  end))
  QF.db.snap.F = realSnap
  state("snipe_from_explore", explore(function(p)
    check(p, "9304|of the Defender")
    if not press("Snipe") then return "no Snipe tab" end
  end))
  state("snipe_from_explore_armed", function()
    st.target = { auctionID = 501, buyout = 20000, link = link(9110), name = "Lofty Legguards of the Defender", key = "9304:0:0:0", t = CLOCK }
    st.status = "target"
    redraw()
  end)
  state("snipe_othersfx", function()
    st.target, st.status = nil, "othersfx"
    if st.opened then st.opened.seen = { n = 0, other = 6 } end
    redraw()
  end)
  state("explore_closed", explore(function(p)
    QF.ledger = realLedger -- the Ledger tab reads the real flips
    M.Hide(AH)
    fire("AUCTION_HOUSE_CLOSED")
    slash("ledger")
    if not press("Explore") then return "no Explore tab" end
    repaint()
  end))
  M.Show(AH)
  fire("AUCTION_HOUSE_SHOW")
  QF.ledger, QF.db.searches = realLedger, SEARCHES
  QF.sfc.F = nil
  QF.explore.state = "idle"
  click(QF.panel.tabBar.tabs.snipe)
  snipe()
end

-- the shell: the stale header line; Options at the user's screen and at UI scale 1.0 (room 664: 100% only)
state("header_stale", function()
  QF.db.snap, QF.db.lastScan = { F = { t = NOW - 5 * 3600, n = 87605, u = "", i = {} } }, NOW - 5 * 3600
  snipe({ opened = rowOf(9210) })
end)
QF.db.snap, QF.db.lastScan = { F = { t = NOW - 35 * 60, n = 87605, u = "", i = {} } }, LASTSCAN
snipe()
local function gear()
  for _, o in ipairs(objects) do if o.__file == "atlas:questlog-icon-setting" then return o.__parent end end
end
state("options", function()
  if not gear() then return "no Options gear" end
  click(gear())
end)
state("options_small", function()
  SCREEN_H = 768
  if not press("100%") then return "no Size control" end -- places the panel again: the room is now 664
end)
SCREEN_H = 1200
press("100%")
press("< Back")

state("sale_alert", function() -- a posted lot sells: the centre-screen alert and the chat line
  QF.logEvent({ e = "post", name = ITEMS[9101][1], link = link(9101), key = "9101", amt = 98000, dep = 1397 })
  fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of " .. ITEMS[9101][1] .. ".")
end)

-- A new player: no scan, no saved search, no mail read (the empty states' widths); the sale alert above is gone
for _, o in ipairs(objects) do if rawget(o, "title") and rawget(o, "sub") and rawget(o, "fade") then M.Hide(o) end end
QF.db.snap, QF.db.lastScan, QF.db.searches, QF.db.mailReadAt = {}, 0, {}, nil
state("first_snipe", function()
  if not press("Snipe") then return "no Snipe tab" end
  snipe({ current = false, i = 0, page = 0, rows = {}, left = {}, n = counts(), owned = false, status = false, lastDeals = {},
    target = false, opened = false })
end)
state("first_ledger", function()
  if not press("Ledger") then return "no Ledger tab" end
end)
state("first_explore", function()
  QF.explore.state = "idle"
  if not press("Explore") then return "no Explore tab" end
end)
state("price_first", function()
  if not press("Price check") then return "no Price check tab" end
  QF.ui.pages.price.P.item = nil
  QF.fire(QF.onLog, {})
end)

local f = assert(io.open(OUT .. "/lint.txt", "wb"))
f:write("QuickFlips layout preview lint (mock render; text widths are estimates: chars x 0.55 x font size)\n")
f:write("Kinds: 1 overlap (visible siblings/text >4 px both axes), 2 truncated, 3 outside top-level frame, 4 unplaced,\n"
  .. "5 outside inset (passes its InsetFrameTemplate frame by >2 px), 6 outside room (past the screen the addon fits\n"
  .. "Sizes against: " .. W .. " x " .. SCREEN_H .. ").\n"
  .. "Each state at every Size: name (100%), name@115, name@130 (SetScale on the panel); text fit is checked at 100%.\n"
  .. "Accepted: kind-3 lines whose path starts with panel>tabBar (the tab bar hangs under the panel by design).\n\n")
f:write(("Tooltips (Price check): the widest double line %d characters, in %s: %s\n\n"):format(tipWidest.n,
  tostring(tipWidest.state), tostring(tipWidest.text)))
print(("tooltips: the widest double line %d characters (%s)"):format(tipWidest.n, tostring(tipWidest.text)))
f:write("Mock notes:\n")
for _, s in ipairs(notes) do f:write("  - " .. s .. "\n") end
f:write("\n" .. table.concat(report, "\n") .. "\n")
f:close()
print("wrote " .. OUT)
