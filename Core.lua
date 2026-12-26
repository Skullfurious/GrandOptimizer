local ADDON, GO = ...

-- Shared state, saved settings, event dispatch, error guards, buttons and tooltips.
GO.version = "0.9.0"
GO.errors = {}
local L = GO.L

local DEFAULTS = { hitches = {}, loads = {}, runs = {}, startup = {}, zones = {}, minimapAngle = 200, options = {}, theme = "Match compass" }

-- Milliseconds from the client's high resolution timer. Returns a number.
function GO.Clock() return debugprofilestop() end

-- True when v is an ordinary finite number (not secret, not NaN or infinite).
function GO.Number(v)
  if issecretvalue and issecretvalue(v) then return false end
  return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- Records an error once per source and message, so a failing handler cannot flood memory. Returns nothing.
function GO.Fail(where, err)
  local line = where .. ": " .. tostring(err)
  for _, e in ipairs(GO.errors) do
    if e == line then return end
  end
  if #GO.errors < 30 then GO.errors[#GO.errors + 1] = line end
end

-- Wraps fn so an error is recorded and never reaches the client. Returns the wrapper.
function GO.Guard(where, fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then GO.Fail(where, err) end
  end
end

local handlers = {}
local frame = CreateFrame("Frame")

-- Calls fn(...) with the event's arguments each time the client fires event. Returns nothing.
function GO.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    pcall(frame.RegisterEvent, frame, event) -- an event this client lacks is skipped
  end
  table.insert(handlers[event], GO.Guard(event, fn))
end

frame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event] or {}) do fn(...) end
end)

GO.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  if type(GrandOptimizerDB) ~= "table" then GrandOptimizerDB = {} end
  for k, v in pairs(DEFAULTS) do
    if type(GrandOptimizerDB[k]) ~= type(v) then
      GrandOptimizerDB[k] = type(v) == "table" and {} or v
    end
  end
  GO.db = GrandOptimizerDB
  GO.ApplyLocale() -- the language is part of the settings; no window exists yet
end)

-- True unless the user has turned the switch off (see Options.lua).
function GO.Enabled(key) return not (GO.db and GO.db.options[key] == false) end

local fonts = {} -- the client's font object -> our copy of it
local fontCount = 0

-- Gives a copied font object the font file of the language in use. While no language has needed another file
-- the copy only follows the client's font, so English looks as it always did. Returns nothing.
local function Dress(object, font)
  local path, size, flags = object:GetFont()
  if path and (font.dressed or GO.LocaleFont(path) ~= path) then
    font.dressed = true
    GO.LocFont(font, path, size, flags)
  end
end

-- Our copy of one of the client's font objects (an object or its name), so its letters can change with the
-- language without touching the client's own. Returns a font object, or nil.
function GO.Font(object)
  if type(object) == "string" then object = _G[object] end
  if not object then return nil end
  if not fonts[object] then
    fontCount = fontCount + 1
    local font = CreateFont("GrandOptimizerFont" .. fontCount)
    font:SetFontObject(object)
    fonts[object] = font
    Dress(object, font)
  end
  return fonts[object]
end

-- A font string on parent in the look of the client font object named font, in the theme's colors unless plain
-- is true. Returns the font string.
function GO.Text(parent, font, plain)
  local text = parent:CreateFontString(nil, "OVERLAY", font)
  local own = GO.Font(font)
  if own then text:SetFontObject(own) end
  if not plain then GO.PaintText(text, font:find("Highlight") and "text" or "accent") end
  return text
end

-- Shrinks a translated text that is wider than width, down to 70%. English is never changed. Returns nothing.
function GO.Fit(text, width)
  if not (text and text.SetTextScale) then return end
  text:SetTextScale(1)
  if GO.CurrentLocale() == "enUS" then return end
  local full = text.GetUnboundedStringWidth and text:GetUnboundedStringWidth() or text:GetStringWidth()
  if full > width then text:SetTextScale(math.max(0.7, width / full)) end
end

local buttons = {} -- every button made by GO.Button -> its width

-- Puts an already translated text on a button and makes it fit. Returns nothing.
function GO.Label(b, text)
  b:SetText(text)
  GO.Fit(b:GetFontString(), buttons[b] - 14)
end

GO.OnLocaleChange(function()
  for object, font in pairs(fonts) do Dress(object, font) end
  for b, width in pairs(buttons) do GO.Fit(b:GetFontString(), width - 14) end
end)

-- Shows title and help, both English keys, in the game's tooltip while the mouse is over widget. Returns nothing.
function GO.Tooltip(widget, title, help)
  widget:EnableMouse(true)
  widget:SetScript("OnEnter", GO.Guard("tooltip", function()
    GameTooltip:SetOwner(widget, "ANCHOR_TOP")
    GameTooltip:AddLine(widget.GetText and widget:GetText() or L[title]) -- labels can change
    GameTooltip:AddLine(L[help], 1, 1, 1, true)
    GameTooltip:Show()
  end))
  widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A push button with a label and a tooltip saying what it does, both English keys. Returns the button.
function GO.Button(parent, text, width, help, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  local normal, over = GO.Font(b:GetNormalFontObject()), GO.Font(b:GetHighlightFontObject())
  if normal then b:SetNormalFontObject(normal) end
  if over then b:SetHighlightFontObject(over) end
  buttons[b] = width
  GO.LocText(b, text)
  GO.Fit(b:GetFontString(), width - 14)
  b:SetScript("OnClick", GO.Guard(text, onClick))
  GO.Tooltip(b, text, help)
  return b
end

-- Appends entry to a saved list and drops the oldest beyond limit. Returns nothing.
function GO.Keep(list, entry, limit)
  list[#list + 1] = entry
  while #list > limit do table.remove(list, 1) end
end
