local _, GO = ...

-- Switches for each monitor, the page under Options > AddOns, and the minimap button's right-click menu.
local Opt = {}
GO.Options = Opt

-- Every switch, in the order shown. All are on until turned off.
Opt.list = {
  { key = "record", label = "Record frames", help = "Off stops all monitoring. Benchmarks still work." },
  { key = "hitches", label = "Detect stutters", help = "Keep a list of long frames and where they likely came from." },
  { key = "history", label = "Graph history", help = "One point per second for 15 minutes." },
  { key = "addonCpu", label = "Per-addon CPU history", help = "Reads every addon once a second." },
  { key = "loads", label = "Log loading", help = "Note addon loads and loading screens." },
  { key = "memory", label = "Memory after loading screens", help = "Read addon memory while the screen hides the pause." },
  { key = "minimap", label = "Minimap button", help = "Show the button on the minimap." },
}

local ACTIONS = {
  { "Open window", "Open the Grand Optimizer window.", function() GO.UI.Show("Graphs") end },
  { "Open benchmark", "Open the window on the Benchmark tab.", function() GO.UI.Show("Benchmark") end },
  { "Copy report", "Open everything recorded in a window to copy and share.", function() GO.CopyReport() end },
  { "Check addon", "Test that Grand Optimizer works on this client, about 15 seconds.", function() GO.Test.Run() end },
}

local menu, panel

-- Flips a switch and applies it. Returns the new state.
function Opt.Toggle(key)
  GO.db.options[key] = not GO.Enabled(key)
  Opt.Apply()
  return GO.db.options[key]
end

-- Makes the screen match the switches. Returns nothing.
function Opt.Apply()
  if GO.db.icon then GO.db.icon.hide = not GO.Enabled("minimap") end -- LibDBIcon reads this at login
  if GO.minimap then GO.minimap:SetShown(GO.Enabled("minimap")) end
  if panel then
    for key, box in pairs(panel.boxes) do box:SetChecked(GO.Enabled(key)) end
  end
  if menu then
    for i, o in ipairs(Opt.list) do menu.toggles[i]:SetText(o.label .. ": " .. (GO.Enabled(o.key) and "on" or "off")) end
  end
end

-- Opens or closes the menu beside anchor. Returns nothing.
function Opt.ToggleMenu(anchor)
  if not menu then
    menu = CreateFrame("Frame", "GrandOptimizerMenu", UIParent)
    menu:SetSize(280, 16 + (#ACTIONS + #Opt.list) * 23)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    local back = menu:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(); back:SetColorTexture(0.05, 0.05, 0.07, 0.96)
    local y = -8
    for _, a in ipairs(ACTIONS) do
      local b = GO.Button(menu, a[1], 264, a[2], function() menu:Hide(); a[3]() end)
      b:SetPoint("TOP", 0, y); y = y - 23
    end
    menu.toggles = {}
    for i, o in ipairs(Opt.list) do
      local b = GO.Button(menu, o.label, 264, o.help, function() Opt.Toggle(o.key) end)
      b:SetPoint("TOP", 0, y); y = y - 23
      menu.toggles[i] = b
    end
    if UISpecialFrames then table.insert(UISpecialFrames, "GrandOptimizerMenu") end
    menu:Hide()
  end
  if menu:IsShown() then return menu:Hide() end
  menu:ClearAllPoints()
  menu:SetPoint("TOPRIGHT", anchor, "BOTTOMLEFT", 0, 0)
  Opt.Apply()
  menu:Show()
end

-- Builds the page shown under Options > AddOns and registers it. Returns nothing.
local function Register()
  if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
  panel = CreateFrame("Frame")
  panel:Hide()
  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16); title:SetText("Grand Optimizer")
  panel.boxes = {}
  local y = -46
  for _, o in ipairs(Opt.list) do
    local box = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    box:SetSize(26, 26)
    box:SetPoint("TOPLEFT", 16, y)
    box:SetScript("OnClick", GO.Guard(o.key, function() Opt.Toggle(o.key) end))
    GO.Tooltip(box, o.label, o.help)
    local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("LEFT", box, "RIGHT", 4, 0)
    text:SetText(o.label .. "  |cff999999" .. o.help .. "|r")
    panel.boxes[o.key] = box
    y = y - 28
  end
  local note = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  note:SetPoint("TOPLEFT", 16, y - 40)
  for i, a in ipairs(ACTIONS) do
    local b = GO.Button(panel, a[1], 130, a[2], function()
      a[3]()
      note:SetText("Close Options to use the window.")
    end)
    b:SetPoint("TOPLEFT", 16 + (i - 1) * 136, y - 10)
  end
  panel:SetScript("OnShow", GO.Guard("options", function() note:SetText(""); Opt.Apply() end))
  local category = Settings.RegisterCanvasLayoutCategory(panel, "Grand Optimizer")
  Settings.RegisterAddOnCategory(category)
  Opt.category = category
end

GO.On("PLAYER_LOGIN", function()
  Register()
  Opt.Apply()
end)
