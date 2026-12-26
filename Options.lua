local _, GO = ...

-- Switches for each monitor, the page under Options > AddOns, and the minimap button's right-click menu.
local L, LocKey, format = GO.L, GO.LocKey, string.format
local Opt = {}
GO.Options = Opt

-- Every switch, in the order shown; label and help are English keys. All are on until turned off.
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
  { LocKey("Open window"), LocKey("Open the Grand Optimizer window."), function() GO.UI.Show("Graphs") end },
  { LocKey("Open benchmark"), LocKey("Open the window on the Benchmark tab."), function() GO.UI.Show("Benchmark") end },
  { LocKey("Copy report"), LocKey("Open everything recorded in a window to copy and share."), function() GO.CopyReport() end },
  { LocKey("Check addon"), LocKey("Test that Grand Optimizer works on this client, about 15 seconds."), function() GO.Test.Run() end },
}

local LANGUAGE_HELP = LocKey("The language of Grand Optimizer's own texts. Automatic follows the game client. Copied reports stay in English.")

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
    for i, o in ipairs(Opt.list) do
      GO.Label(menu.toggles[i], format(GO.Enabled(o.key) and L["%s: on"] or L["%s: off"], L[o.label]))
    end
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

-- Shows the switch texts and the language choice in the language in use. Returns nothing.
local function Relabel()
  if not panel then return end
  for i, o in ipairs(Opt.list) do
    panel.texts[i]:SetText(L[o.label] .. "  |cff999999" .. L[o.help] .. "|r")
    GO.Fit(panel.texts[i], 600)
  end
  GO.Label(panel.language, format(L["Language: %s"], GO.LanguageLabel()))
  GO.Label(panel.theme, format(L["Theme: %s"], GO.ThemeKit.Label(GO.db.theme)))
  panel.link:SetChecked(GO.ThemeKit.Linked())
end
Opt.Relabel = Relabel

local THEME_HELP = LocKey("Colors of the Grand Optimizer window.")

-- Opens or closes the list of themes beside the theme button, in two columns. Returns nothing.
local function ToggleThemes()
  local list, ids = panel.themes, GO.ThemeKit.Ids()
  if list and list:IsShown() then return list:Hide() end
  if not list then
    list = CreateFrame("Frame", nil, panel)
    list:SetFrameStrata("FULLSCREEN_DIALOG")
    list:SetClampedToScreen(true)
    list:EnableMouse(true)
    local back = list:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(); back:SetColorTexture(0.05, 0.05, 0.07, 0.96)
    list:SetPoint("BOTTOMLEFT", panel.theme, "BOTTOMRIGHT", 6, 0)
    list.buttons = {}
    panel.themes = list
  end
  local half = math.ceil(#ids / 2)
  list:SetSize(332, 16 + half * 23)
  for i, id in ipairs(ids) do
    local b = list.buttons[i]
    if not b then
      b = GO.Button(list, "", 154, THEME_HELP, function() list:Hide(); GO.SetTheme(list.ids[i]) end)
      list.buttons[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", 8 + (i > half and 162 or 0), -8 - (i - 1) % half * 23)
    GO.Label(b, GO.ThemeKit.Label(id))
    b:Show()
  end
  for i = #ids + 1, #list.buttons do list.buttons[i]:Hide() end
  list.ids = ids
  list:Show()
end

-- Opens or closes the list of languages beside the language button. Returns nothing.
local function ToggleLanguages()
  local list, choices = panel.languages, GO.LanguageList()
  if not list then
    list = CreateFrame("Frame", nil, panel)
    list:SetFrameStrata("FULLSCREEN_DIALOG")
    list:SetClampedToScreen(true)
    list:EnableMouse(true)
    local back = list:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(); back:SetColorTexture(0.05, 0.05, 0.07, 0.96)
    list:SetSize(216, 16 + #choices * 23)
    list:SetPoint("LEFT", panel.language, "RIGHT", 6, 0)
    list.buttons = {}
    for i, choice in ipairs(choices) do
      local b = GO.Button(list, choice.value, 200, LANGUAGE_HELP, function()
        list:Hide()
        GO.SetLanguage(choice.value)
      end)
      GO.LocText(b, "") -- language names are not translated
      -- The client's own fonts here: each name is in its own alphabet, whatever the language in use.
      b:SetNormalFontObject("GameFontNormal"); b:SetHighlightFontObject("GameFontHighlight")
      b:SetPoint("TOP", 0, -8 - (i - 1) * 23)
      list.buttons[i] = b
    end
    list:Hide()
    panel.languages = list
  end
  if list:IsShown() then return list:Hide() end
  for i, choice in ipairs(choices) do GO.Label(list.buttons[i], choice.text) end
  list:Show()
end

-- Builds the page shown under Options > AddOns and registers it. Returns nothing.
local function Register()
  if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
  panel = CreateFrame("Frame")
  panel:Hide()
  local title = GO.Text(panel, "GameFontNormalLarge", true)
  title:SetPoint("TOPLEFT", 16, -16); title:SetText("Grand Optimizer")
  panel.boxes, panel.texts = {}, {}
  local y = -46
  for i, o in ipairs(Opt.list) do
    local box = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    box:SetSize(26, 26)
    box:SetPoint("TOPLEFT", 16, y)
    box:SetScript("OnClick", GO.Guard(o.key, function() Opt.Toggle(o.key) end))
    GO.Tooltip(box, o.label, o.help)
    local text = GO.Text(panel, "GameFontHighlight", true)
    text:SetPoint("LEFT", box, "RIGHT", 4, 0)
    panel.texts[i] = text
    panel.boxes[o.key] = box
    y = y - 28
  end
  local note = GO.Text(panel, "GameFontNormalSmall", true)
  note:SetPoint("TOPLEFT", 16, y - 40)
  for i, a in ipairs(ACTIONS) do
    local b = GO.Button(panel, a[1], 130, a[2], function()
      a[3]()
      GO.LocText(note, "Close Options to use the window.")
    end)
    b:SetPoint("TOPLEFT", 16 + (i - 1) * 136, y - 10)
  end
  panel:SetScript("OnShow", GO.Guard("options", function()
    GO.LocText(note, "")
    if panel.languages then panel.languages:Hide() end
    if panel.themes then panel.themes:Hide() end
    Opt.Apply()
  end))
  panel.language = GO.Button(panel, "Language: %s", 264, LANGUAGE_HELP, ToggleLanguages)
  panel.language:SetPoint("TOPLEFT", 16, y - 66)
  panel.theme = GO.Button(panel, "Theme: %s", 264, THEME_HELP, ToggleThemes)
  panel.theme:SetPoint("TOPLEFT", 16, y - 94)
  local create = GO.Button(panel, "Create Themes", 264, THEME_HELP, function() GO.ThemeKit.OpenCreator(GO.db.theme) end)
  create:SetPoint("TOPLEFT", 16, y - 122)
  panel.link = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  panel.link:SetSize(26, 26)
  panel.link:SetPoint("TOPLEFT", 16, y - 148)
  panel.link:SetScript("OnClick", GO.Guard("match", function(self) GO.ThemeKit.SetLinked(self:GetChecked() and true or false) end))
  panel.link:SetScript("OnEnter", GO.Guard("tooltip", function()
    GameTooltip:SetOwner(panel.link, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Match All Grand Addons"])
    GameTooltip:AddLine(GO.ThemeKit.LinkHelp(), 1, 1, 1, true)
    GameTooltip:Show()
  end))
  panel.link:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local linkText = GO.Text(panel, "GameFontHighlight", true)
  linkText:SetPoint("LEFT", panel.link, "RIGHT", 4, 0)
  GO.LocText(linkText, "Match All Grand Addons")
  create:SetScript("OnEnter", GO.Guard("tooltip", function()
    GameTooltip:SetOwner(create, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Create Themes"])
    GameTooltip:AddLine(GO.ThemeKit.CreateHelp(), 1, 1, 1, true)
    GameTooltip:Show()
  end))
  Relabel()
  local category = Settings.RegisterCanvasLayoutCategory(panel, "Grand Optimizer")
  Settings.RegisterAddOnCategory(category)
  Opt.category = category
end

GO.OnLocaleChange(function()
  Relabel()
  if menu then Opt.Apply() end
end)

GO.On("PLAYER_LOGIN", function()
  Register()
  Opt.Apply()
end)
