local _, GO = ...

-- A small line graph with a hover readout: GO.NewGraph(parent, title, width, height) returns a frame with
-- :Set(values, unit, low, labels). labels[i] says when or where values[i] was measured.
local Stats = GO.Stats
local POINTS = 240
GO.graphs = {}

-- Draws values (a list of numbers, oldest first) scaled from zero to the largest. low keeps the dips when
-- the list is shortened. Returns nothing.
local function Set(g, values, unit, low, labels)
  local v, at = Stats.Shrink(values, POINTS, low)
  g.values, g.shown, g.at, g.labels, g.unit = values, v, at, labels, unit or ""
  local top, bottom, sum = 0, math.huge, 0
  for i = 1, #values do
    top, bottom, sum = math.max(top, values[i]), math.min(bottom, values[i]), sum + values[i]
  end
  if #values == 0 then
    g.label:SetText(g.title .. ": no data yet")
  else
    g.label:SetText(("%s: min %.1f, avg %.1f, max %.1f %s"):format(g.title, bottom, sum / #values, top, unit or ""))
  end
  local scale = top > 0 and top * 1.1 or 1
  local w, h = g.width, g.height - 16
  g.scale = scale
  local used = 0
  for i = 2, #v do
    used = used + 1
    local line = g.lines[used]
    if not line then
      line = g:CreateLine(nil, "ARTWORK")
      line:SetThickness(1.5)
      line:SetColorTexture(0.35, 0.8, 1, 1)
      g.lines[used] = line
    end
    line:SetStartPoint("BOTTOMLEFT", g, (i - 2) * w / (#v - 1), v[i - 1] / scale * h)
    line:SetEndPoint("BOTTOMLEFT", g, (i - 1) * w / (#v - 1), v[i] / scale * h)
    line:Show()
  end
  for i = used + 1, #g.lines do g.lines[i]:Hide() end
end

-- Hides the hover readout. Returns nothing.
local function Unhover(g)
  g.marker:Hide(); g.dot:Hide(); g.tip:Hide()
end

-- Shows the value nearest to x pixels from the graph's left edge, with a marker on the line.
-- Returns the readout text, or nil when there is nothing to show.
local function Hover(g, x)
  local v = g.shown
  if not v or #v == 0 then Unhover(g); return nil end
  local n = #v
  local i = n > 1 and math.floor(x / g.width * (n - 1) + 0.5) + 1 or 1
  i = math.max(1, math.min(n, i))
  local px = n > 1 and (i - 1) * g.width / (n - 1) or 0
  local py = v[i] / g.scale * (g.height - 16)
  g.marker:ClearAllPoints()
  g.marker:SetPoint("BOTTOMLEFT", g, "BOTTOMLEFT", px, 0)
  g.dot:ClearAllPoints()
  g.dot:SetPoint("CENTER", g, "BOTTOMLEFT", px, py)
  local label = g.labels and g.labels[g.at[i]]
  local text = ("%.2f %s"):format(v[i], g.unit) .. (label and ("  |  " .. label) or "")
  g.tip.text:SetText(text)
  g.tip:SetSize(g.tip.text:GetStringWidth() + 12, 18)
  g.tip:ClearAllPoints()
  g.tip:SetPoint("BOTTOM", g, "BOTTOMLEFT", math.max(80, math.min(g.width - 80, px)), math.min(py + 8, g.height - 18))
  g.marker:Show(); g.dot:Show(); g.tip:Show()
  return text
end

-- Creates a graph widget. Returns the frame.
function GO.NewGraph(parent, title, width, height)
  local g = CreateFrame("Frame", nil, parent)
  g:SetSize(width, height)
  local bg = g:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.45)
  g.label = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  g.label:SetPoint("TOPLEFT", 4, -2)
  g.title, g.width, g.height, g.lines = title, width, height, {}
  g.Set, g.Hover, g.Unhover = Set, Hover, Unhover
  g.marker = g:CreateTexture(nil, "OVERLAY")
  g.marker:SetSize(1, height - 16); g.marker:SetColorTexture(1, 1, 1, 0.5)
  g.dot = g:CreateTexture(nil, "OVERLAY")
  g.dot:SetSize(5, 5); g.dot:SetColorTexture(1, 0.85, 0.2, 1)
  g.tip = CreateFrame("Frame", nil, g)
  g.tip:SetFrameStrata("TOOLTIP")
  local back = g.tip:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints(); back:SetColorTexture(0, 0, 0, 0.92)
  g.tip.text = g.tip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  g.tip.text:SetPoint("CENTER")
  Unhover(g)
  -- The cursor is only followed while it is over the graph.
  local follow = GO.Guard("graph hover", function()
    local x = GetCursorPosition()
    Hover(g, x / g:GetEffectiveScale() - g:GetLeft())
  end)
  g:EnableMouse(true)
  g:SetScript("OnEnter", function() g:SetScript("OnUpdate", follow) end)
  g:SetScript("OnLeave", function() g:SetScript("OnUpdate", nil); Unhover(g) end)
  g:SetScript("OnHide", function() g:SetScript("OnUpdate", nil); Unhover(g) end)
  GO.graphs[#GO.graphs + 1] = g
  return g
end
