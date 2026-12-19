local ADDON, GO = ...

-- Shared state, saved settings, event dispatch, error guards, buttons and tooltips.
GO.version = "0.9.0"
GO.errors = {}

local DEFAULTS = { hitches = {}, loads = {}, runs = {}, startup = {}, zones = {}, minimapAngle = 200, options = {} }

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
end)

-- True unless the user has turned the switch off (see Options.lua).
function GO.Enabled(key) return not (GO.db and GO.db.options[key] == false) end

-- Shows title and help in the game's tooltip while the mouse is over widget. Returns nothing.
function GO.Tooltip(widget, title, help)
  widget:EnableMouse(true)
  widget:SetScript("OnEnter", GO.Guard("tooltip", function()
    GameTooltip:SetOwner(widget, "ANCHOR_TOP")
    GameTooltip:AddLine(widget.GetText and widget:GetText() or title) -- labels can change
    GameTooltip:AddLine(help, 1, 1, 1, true)
    GameTooltip:Show()
  end))
  widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A push button with a label and a tooltip saying what it does. Returns the button.
function GO.Button(parent, text, width, help, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", GO.Guard(text, onClick))
  GO.Tooltip(b, text, help)
  return b
end

-- Appends entry to a saved list and drops the oldest beyond limit. Returns nothing.
function GO.Keep(list, entry, limit)
  list[#list + 1] = entry
  while #list > limit do table.remove(list, 1) end
end
