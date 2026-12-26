local ADDON, GO = ...

-- Automatic tests run inside the game: they check what the client provides and drive the addon end to end.
local Stats, Rec, Bench = GO.Stats, GO.Rec, GO.Bench
local Test = {}
GO.Test = Test

local runner = CreateFrame("Frame")
local running, lines, counts
local saved -- the session's frame times as they were before the run

-- A copy of a frame time histogram.
local function Copy(h)
  local bins = {}
  for k, v in pairs(h.bins) do bins[k] = v end
  return { n = h.n, sum = h.sum, max = h.max, bins = bins }
end

-- Takes the run's own frames and deliberate freezes back out of the session numbers. Returns nothing.
local function CleanUp()
  Rec.session, Rec.testing = saved, false
  for i = #GO.db.hitches, 1, -1 do
    if GO.db.hitches[i].testing then table.remove(GO.db.hitches, i) end
  end
end

-- Adds one result line; status is "PASS", "WARN" or "FAIL". Returns nothing.
local function Say(status, name, detail)
  counts[status] = counts[status] + 1
  lines[#lines + 1] = status .. "  " .. name .. (detail and ("  -  " .. detail) or "")
end

-- Runs fn, which returns a status and a detail; an error counts as FAIL. fn must not wait.
local function Check(name, fn)
  local ok, status, detail = pcall(fn)
  if ok then Say(status, name, detail) else Say("FAIL", name, tostring(status)) end
end

-- "PASS" when good, otherwise bad (default "FAIL").
local function Is(good, bad) return good and "PASS" or bad or "FAIL" end

-- Waits inside the test run for a number of screen updates.
local function Wait(frames)
  for _ = 1, frames do coroutine.yield() end
end

-- Waits inside the test run for a number of seconds.
local function Sleep(seconds)
  local stop = GO.Clock() + seconds * 1000
  while GO.Clock() < stop do coroutine.yield() end
end

-- What the client provides.
local function ClientChecks()
  local P, M = C_AddOnProfiler, Enum and Enum.AddOnProfilerMetric
  Check("addon profiler", function() return Is(Rec.HasProfiler()), Rec.HasProfiler() and "available" or "missing or off" end)
  Check("profiler metrics", function()
    local missing = {}
    for _, name in ipairs({ "SessionAverageTime", "RecentAverageTime", "EncounterAverageTime", "LastTime", "PeakTime",
      "CountTimeOver1Ms", "CountTimeOver5Ms", "CountTimeOver10Ms", "CountTimeOver50Ms", "CountTimeOver100Ms",
      "CountTimeOver500Ms", "CountTimeOver1000Ms" }) do
      if not (M and M[name]) then missing[#missing + 1] = name end
    end
    return Is(#missing == 0, "WARN"), #missing == 0 and "all 12" or ("missing " .. table.concat(missing, ", "))
  end)
  Check("whole game and all addons time", function()
    local app, all = Rec.Metric("app", "RecentAverageTime"), Rec.Metric("overall", "RecentAverageTime")
    return Is(app > 0 and all >= 0, "WARN"), ("game %.2f ms, addons %.3f ms per frame"):format(app, all)
  end)
  Check("top addons list", function()
    local list = P.GetTopKAddOnsForMetric(M.SessionAverageTime, 3)
    return Is(type(list) == "table" and list[1] and list[1].addOnName ~= nil), list and list[1] and list[1].addOnName
  end)
  Check("measured call", function()
    if not P.MeasureCall then return "WARN", "not available; timer used instead" end
    local results = P.MeasureCall(function() local t = {} for i = 1, 1000 do t[i] = { i } end end)
    return Is(results.elapsedMilliseconds ~= nil and results.allocatedBytes ~= nil),
      ("%.3f ms, %d bytes"):format(results.elapsedMilliseconds or -1, results.allocatedBytes or -1)
  end)
  Check("memory per addon", function()
    local ok, reason = Rec.ReadMemory()
    local mine = Rec.memory[ADDON]
    return Is(ok and mine, "WARN"), mine and ("%.0f KB for this addon"):format(mine.now) or reason
  end)
  Check("hardware details", function()
    local out = {}
    for _, item in ipairs(Bench.Hardware()) do out[#out + 1] = item[1] .. "=" .. item[2] end
    return Is(#out > 0 and out[1]:find("Graphics card", 1, true), "WARN"), table.concat(out, ", ")
  end)
  Check("graphics settings", function()
    local names = {}
    for name, v in pairs(Bench.Settings()) do names[#names + 1] = name .. "=" .. v end
    table.sort(names)
    return Is(#names > 0, "WARN"), table.concat(names, ", ")
  end)
end

-- The options page, the minimap button and its menu.
local function OptionChecks()
  Check("options page under AddOns", function()
    return Is(GO.Options.category ~= nil), GO.Options.category and "registered" or "not registered"
  end)
  Check("minimap button switch", function()
    if not GO.minimap then return "FAIL", "no minimap button" end
    local was = GO.Enabled("minimap")
    GO.Options.Toggle("minimap")
    local flipped = GO.minimap:IsShown() == not was
    GO.Options.Toggle("minimap")
    return Is(flipped and GO.minimap:IsShown() == was)
  end)
  Check("minimap menu", function()
    if not GO.minimap then return "FAIL", "no minimap button" end
    GO.Options.ToggleMenu(GO.minimap)
    local opened = GrandOptimizerMenu and GrandOptimizerMenu:IsShown()
    GO.Options.ToggleMenu(GO.minimap)
    return Is(opened and not GrandOptimizerMenu:IsShown())
  end)
end

-- The addon's own logic.
local function LogicChecks()
  Check("statistics", function()
    local h = Stats.New()
    for _ = 1, 99 do Stats.Add(h, 10.5) end
    Stats.Add(h, 100.5)
    local avg = Stats.Summary(h)
    local short, at = Stats.Shrink({ 1, 9, 2, 3 }, 2)
    return Is(math.abs(avg - 1000 / 11.4) < 0.01 and Stats.Percentile(h, 0.5) == 11 and short[1] == 9 and at[1] == 2)
  end)
end

-- The window, its tabs, graphs and the copy window. Leaves the window as it found it.
local function WindowChecks()
  local was = GO.UI.IsShown()
  local before = #GO.errors
  for _, tab in ipairs(GO.UI.tabs) do
    Check("tab " .. tab, function()
      GO.UI.Show(tab)
      return Is(GO.UI.IsShown() and #GO.errors == before), GO.errors[before + 1]
    end)
    Wait(2)
    local list = GO.UI.lists[tab]
    if list then
      Check("list fits in the window, " .. tab, function()
        local bottom, edge = list.rows[#list.rows]:GetBottom(), list.page:GetBottom()
        local inside = list.needs <= list.room and not (bottom and edge and bottom < edge - 1)
        return Is(inside), ("%d rows"):format(#list.rows)
      end)
    end
  end
  GO.UI.Show("Graphs")
  Wait(2)
  Check("graph hover readout", function()
    local bad = {}
    for _, g in ipairs(GO.graphs) do
      local values, unit, labels = g.values, g.unit, g.labels
      g:Set({ 1, 5, 3 }, "ms", false, { "a", "b", "c" })
      local text = g:Hover(g.width / 2)
      if text ~= "5.00 ms  |  b" then bad[#bad + 1] = g.title .. ": " .. tostring(text) end
      g:Unhover()
      g:Set(values or {}, unit, false, labels)
    end
    return Is(#bad == 0), #bad == 0 and (#GO.graphs .. " graphs") or table.concat(bad, "; ")
  end)
  GO.UI.ShowDetail("memory")
  Wait(2)
  Check("memory view", function()
    local list = GO.UI.lists.Detail
    local bottom, edge = list.rows[#list.rows]:GetBottom(), list.page:GetBottom()
    local inside = list.needs <= list.room and not (bottom and edge and bottom < edge - 1)
    local first = list.rows[1].text:GetText()
    return Is(list.page:IsShown() and inside and first and first:find("MB", 1, true)), first
  end)
  GO.UI.ShowDetail("cpu")
  Wait(2)
  Check("addon CPU view", function()
    local first = GO.UI.lists.Detail.rows[1].text:GetText()
    return Is(first and first:find("ms", 1, true)), first
  end)
  GO.UI.Show("Graphs")
  Wait(2)
  Check("graph size on screen", function()
    local g = GO.graphs[1]
    local w = g:GetWidth()
    return Is(w and math.abs(w - g.width) < 2, "WARN"), ("%.0f wide, expected %d"):format(w or 0, g.width)
  end)
  Check("copy window", function()
    GO.ShowText("Grand Optimizer: test", "test text")
    local shown = GrandOptimizerText and GrandOptimizerText:IsShown()
    local same = shown and GrandOptimizerText.edit:GetText() == "test text"
    if GrandOptimizerText then GrandOptimizerText:Hide() end
    return Is(shown and same)
  end)
  Check("report", function()
    local text = GO.Report()
    return Is(type(text) == "string" and #text > 200), #text .. " characters"
  end)
  if not was then GO.UI.Hide() end
end

-- Freezes one frame on purpose and checks that it is recorded as a hitch and blamed on this addon.
local function HitchChecks()
  if not (GO.Enabled("record") and GO.Enabled("hitches")) then
    return Say("WARN", "stutter tests", "skipped: recording or stutter detection is off")
  end
  local done
  Rec.SelfTest(function(text) done = text end)
  for _ = 1, 300 do
    if done then break end
    Wait(1)
  end
  Check("profiler matches long frames", function()
    return Is(done and done:find("PASS", 1, true)), done and done:gsub("\n", " / ") or "no result"
  end)
  Wait(30)
  local last = GO.db.hitches[#GO.db.hitches]
  local stop = GO.Clock() + 250
  while GO.Clock() < stop do end
  Wait(5)
  Check("stutter recorded and blamed", function()
    local h = GO.db.hitches[#GO.db.hitches]
    if not h or h == last then return "FAIL", "a 250 ms freeze was not recorded" end
    local top = h.top and h.top[1]
    table.remove(GO.db.hitches) -- the deliberate freeze is not a real stutter
    return Is(top and top.name == ADDON and h.cause == "addon Lua"),
      ("%.0f ms, cause %s, top addon %s"):format(h.ms, tostring(h.cause), top and top.name or "none")
  end)
end

-- This addon's own cost, with the window closed and open.
local function OverheadChecks()
  if not Rec.HasProfiler() then return end
  for _, open in ipairs({ false, true }) do
    if open then GO.UI.Show("Graphs") else GO.UI.Hide() end
    Sleep(4)
    local ms = Rec.Metric("addon", "RecentAverageTime", ADDON)
    Say(Is(ms < (open and 1 or 0.25), "WARN"), "own cost, window " .. (open and "open" or "closed"),
      ("%.3f ms per frame"):format(ms))
  end
  GO.UI.Hide()
end

-- Saves and shows the results. Returns nothing.
local function Finish(stopped)
  runner:SetScript("OnUpdate", nil)
  running = false
  CleanUp()
  if stopped then Say("FAIL", "test run", stopped) end
  local head = ("TESTS %s, version %s: %d pass, %d warn, %d fail"):format(date("%Y-%m-%d %H:%M"), GO.version,
    counts.PASS, counts.WARN, counts.FAIL)
  GO.db.testLog = head .. "\n" .. table.concat(lines, "\n")
  GO.ShowText(GO.LocKey("Grand Optimizer: test results (Ctrl+C to copy)"), GO.db.testLog)
end

-- Starts the checks. Returns true, or false with a reason.
function Test.Run()
  if running then return false, "tests are already running" end
  if not GO.db then return false, "settings are not loaded yet" end
  if InCombatLockdown() then return false, "not available in combat" end
  running, lines, counts = true, {}, { PASS = 0, WARN = 0, FAIL = 0 }
  saved, Rec.testing = Copy(Rec.session), true
  local run = coroutine.create(function()
    -- Started from the options page: wait until it is closed, so it is not measured or covering the window.
    while SettingsPanel and SettingsPanel:IsShown() do Wait(1) end
    ClientChecks()
    OptionChecks()
    LogicChecks()
    WindowChecks()
    HitchChecks()
    OverheadChecks()
  end)
  runner:SetScript("OnUpdate", GO.Guard("tests", function()
    if InCombatLockdown() then
      Bench.Stop()
      return Finish("stopped: combat")
    end
    local ok, err = coroutine.resume(run)
    if not ok then return Finish(tostring(err)) end
    if coroutine.status(run) == "dead" then Finish() end
  end))
  return true
end

-- Once for each addon version and client build, when things have settled after login: confirm which update
-- the profiler reports a long frame on, so stutters are blamed correctly.
GO.On("PLAYER_ENTERING_WORLD", function()
  if not (GO.db and C_Timer and C_Timer.After) then return end
  local build = GetBuildInfo and select(2, GetBuildInfo()) or "?"
  local stamp = GO.version .. " " .. build
  if GO.db.calibrated == stamp then return end
  C_Timer.After(15, GO.Guard("after login", function()
    if GO.db.calibrated == stamp or InCombatLockdown() or not (GO.Enabled("record") and GO.Enabled("hitches")) then return end
    GO.db.calibrated = stamp
    Rec.SelfTest(function() end)
  end))
end)
