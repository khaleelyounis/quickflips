-- The size in bytes of the SavedVariables text the game writes for QuickFlipsDB: "\r\nQuickFlipsDB = " .. value .. "\r\n",
-- a table as "{\r\n", its array part as "value,\r\n" and every other pair as "[key] = value,\r\n", then "}"; strings
-- %q-quoted, integers %.0f, other numbers %.14g, no indentation. Never run in game. Usage: local size = dofile(path)
local function key(k)
  if type(k) == "string" then return #("%q"):format(k) end
  return #(k == math.floor(k) and ("%.0f"):format(k) or ("%.14g"):format(k))
end

local function size(v)
  local t = type(v)
  if t == "string" then return #("%q"):format(v) end
  if t == "number" then return key(v) end
  if t == "boolean" then return v and 4 or 5 end
  if t ~= "table" then return 3 end
  local n, b = #v, 4 -- "{\r\n" and "}"
  for i = 1, n do b = b + size(v[i]) + 3 end -- "value,\r\n"
  for k, x in pairs(v) do
    if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) then
      b = b + 2 + key(k) + 3 + size(x) + 3 -- "[key] = value,\r\n"
    end
  end
  return b
end

return function(db) return 2 + #"QuickFlipsDB = " + size(db) + 2 end
