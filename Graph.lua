local _, GO = ...

-- A small line graph with a hover readout: GO.NewGraph(parent, title, width, height) returns a frame with
-- :Set(values, unit, low, labels). title is an English key or an already translated text. labels[i] says when
-- or where values[i] was measured: a text, or a number of seconds into a benchmark test.
local Stats, L, format = GO.Stats, GO.L, string.format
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
    g.label:SetText(format(L["%s: no data yet"], L[g.title]))
  else
    g.label:SetText(format(L["%s: min %.1f, avg %.1f, max %.1f %s"], L[g.title], bottom, sum / #values, top, unit or ""))
  end
  GO.Fit(g.label, g.width - 8)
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
      local c = GO.Theme().accent
      line:SetColorTexture(c[1], c[2], c[3], 1)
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
  if type(label) == "number" then label = format(L["%.1f s into the test"], label) end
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
  GO.OnTheme(function(t) bg:SetColorTexture(t.text[1], t.text[2], t.text[3], 0.07) end)
  g.label = GO.Text(g, "GameFontHighlightSmall")
  g.label:SetPoint("TOPLEFT", 4, -2)
  g.title, g.width, g.height, g.lines = title, width, height, {}
  g.Set, g.Hover, g.Unhover = Set, Hover, Unhover
  g.marker = g:CreateTexture(nil, "OVERLAY")
  g.marker:SetSize(1, height - 16)
  g.dot = g:CreateTexture(nil, "OVERLAY")
  g.dot:SetSize(5, 5)
  GO.OnTheme(function(t)
    g.marker:SetColorTexture(t.text[1], t.text[2], t.text[3], 0.5)
    g.dot:SetColorTexture(t.text[1], t.text[2], t.text[3], 1)
    for _, line in ipairs(g.lines) do line:SetColorTexture(t.accent[1], t.accent[2], t.accent[3], 1) end
  end)
  g.tip = CreateFrame("Frame", nil, g)
  g.tip:SetFrameStrata("TOOLTIP")
  local back = g.tip:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints(); back:SetColorTexture(0, 0, 0, 0.92)
  g.tip.text = GO.Text(g.tip, "GameFontHighlightSmall", true)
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
