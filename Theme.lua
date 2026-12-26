local _, GO = ...

-- The theme of the main window. The themes themselves are in ThemeKit.lua, which every Grand addon shares; new ones
-- are made in Grand Creator Kit.
local Kit = GO.ThemeKit
local painters = {}
local texts = setmetatable({}, { __mode = "k" }) -- font string -> "text" or "accent"

-- The colors in use: bg, accent, text and more (see Kit.Flat). Returns a table.
function GO.Theme() return Kit.Palette(GO.db and GO.db.theme or Kit.LIVE, GO.db) end

-- Gives a font string the theme's "text" or "accent" color, now and after every change. Returns nothing.
function GO.PaintText(text, role)
  texts[text] = role
  local c = GO.Theme()[role]
  text:SetTextColor(c[1], c[2], c[3])
end

-- Calls fn with the theme now and after every change. Returns nothing.
function GO.OnTheme(fn)
  painters[#painters + 1] = fn
  fn(GO.Theme())
end

local shown -- what the window was last painted with

-- Paints the window again when the theme has changed. Returns nothing.
function GO.ApplyTheme()
  local t = GO.Theme()
  local parts = {}
  for _, k in ipairs({ "bg", "accent", "text" }) do parts[#parts + 1] = ("%.3f,%.3f,%.3f"):format(t[k][1], t[k][2], t[k][3]) end
  parts[#parts + 1] = tostring(t.alpha)
  local now = table.concat(parts, "|")
  if now == shown then return end
  shown = now
  for text, role in pairs(texts) do text:SetTextColor(t[role][1], t[role][2], t[role][3]) end
  for _, fn in ipairs(painters) do fn(t) end
end

-- Picks a theme by id. Returns nothing.
function GO.SetTheme(id)
  GO.db.theme = id
  GO.ApplyTheme()
  Kit.Picked(id)
  if GO.Options.Relabel then GO.Options.Relabel() end
end

Kit.Connect({
  id = "GrandOptimizer", title = "Grand Optimizer",
  Get = function() return GO.db.theme end,
  Set = GO.SetTheme,
  Store = function() return GO.db end,
  Refresh = function()
    if not GO.db then return end
    GO.ApplyTheme()
    if GO.Options.Relabel then GO.Options.Relabel() end
  end,
})
