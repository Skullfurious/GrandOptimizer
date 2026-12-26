local _, GO = ...

-- The copy window, the text reports, and the per-addon, per-stutter and per-zone summaries the window shows.
local Stats, Rec, Bench = GO.Stats, GO.Rec, GO.Bench
local LocKey, format = GO.LocKey, string.format
local popup

-- The texts below are shown in the window and also copied out to share with addon authors. Copied text stays
-- English whatever the language, so L returns the key itself while a report is being written.
local english = false
local L = setmetatable({}, { __index = function(_, key) return english and key or GO.L[key] end })

-- Wraps a function that writes a text to copy so that it is written in English. Returns the wrapper.
local function InEnglish(write)
  return function()
    english = true
    local ok, text = pcall(write)
    english = false
    if not ok then error(text, 0) end
    return text
  end
end

-- The tests: what they are called in the window and in a line of the results list.
local TESTS = {
  { id = "cpu", name = LocKey("CPU"), word = LocKey("cpu") },
  { id = "draw", name = LocKey("Drawing"), word = LocKey("draw") },
  { id = "scene", name = LocKey("Scene"), word = LocKey("scene") },
}

-- The word for test id in the results list. Returns a string.
local function TestWord(id)
  for _, test in ipairs(TESTS) do
    if test.id == id then return L[test.word] end
  end
  return id
end

-- Shows text in a window, already selected, ready for Ctrl+C. title is an English key. Returns nothing.
function GO.ShowText(title, text)
  if not popup then
    local ok, f = pcall(CreateFrame, "Frame", "GrandOptimizerText", UIParent, "BasicFrameTemplateWithInset")
    if not ok then f = CreateFrame("Frame", "GrandOptimizerText", UIParent) end
    popup = f
    f:SetSize(760, 500); f:SetPoint("CENTER"); f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton"); f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.title = GO.Text(f, "GameFontNormal", true); f.title:SetPoint("TOP", 0, -6)
    local sf = CreateFrame("ScrollFrame", "GrandOptimizerTextScroll", f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 12, -30); sf:SetPoint("BOTTOMRIGHT", -32, 12)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true); eb:SetFontObject("ChatFontNormal"); eb:SetWidth(700); eb:SetHeight(400); eb:SetAutoFocus(false)
    pcall(eb.SetMaxLetters, eb, 2000000)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    sf:SetScrollChild(eb)
    f.edit = eb
    if UISpecialFrames then table.insert(UISpecialFrames, "GrandOptimizerText") end
  end
  GO.LocText(popup.title, title)
  GO.Fit(popup.title, 680)
  popup.edit:SetText(text)
  popup:Show()
  popup.edit:SetFocus()
  popup.edit:HighlightText()
end

-- One line of text for a saved benchmark result. Returns a string.
function GO.RunLine(r)
  local head = format(L["%s  %-5s score %d"], r.when, TestWord(r.test), r.score)
  if r.test == "cpu" then return head .. "  " .. format(L["(%.2f ms per chunk)"], r.chunk) end
  local s = r.settings or {}
  if s.vsync == "1" or s.useMaxFPS == "1" then head = head .. " " .. L["[vsync or FPS cap on: may be limited]"] end
  if r.moved then head = head .. " " .. L["[character moved: do not compare]"] end
  if r.players then head = head .. " " .. format(L["[%d players in view]"], r.players) end
  return head .. "  " .. format(L["avg %.1f fps, 1%% low %.1f, 0.1%% low %.1f, worst %.0f ms, %s %s, %s, %d addons"],
    r.fps, r.low1, r.low01, r.worst, r.zone, r.spot, r.screen, r.addons)
end

-- The newest score of each test on one line. Returns a string.
function GO.ScoreLine()
  local out = {}
  for _, test in ipairs(TESTS) do
    local r = Bench.Last(test.id)
    local score = r and (r.moved and format(L["%s (moved)"], r.score) or r.score) or L["not run"]
    out[#out + 1] = format(L["%s: %s"], L[test.name], score)
  end
  return table.concat(out, "     ")
end

-- The benchmark results with the system and settings behind them, for sharing, in English. Returns a string.
GO.BenchmarkText = InEnglish(function()
  local out = { "Grand Optimizer " .. GO.version .. " benchmark", GO.ScoreLine() }
  for _, item in ipairs(Bench.Hardware()) do out[#out + 1] = item[1] .. ": " .. item[2] end
  local settings = {}
  for k, v in pairs(Bench.Settings()) do settings[#settings + 1] = k .. "=" .. v end
  table.sort(settings)
  out[#out + 1] = "Current settings: " .. table.concat(settings, ", ")
  out[#out + 1] = ""
  for i = #GO.db.runs, 1, -1 do
    out[#out + 1] = GO.RunLine(GO.db.runs[i])
    out[#out + 1] = "    " .. GO.Compare(GO.db.runs[i])
  end
  return table.concat(out, "\n")
end)

local SETTING_NAMES = {
  RenderScale = LocKey("Render scale"), graphicsQuality = LocKey("Graphics quality"), graphicsShadowQuality = LocKey("Shadows"),
  graphicsViewDistance = LocKey("View distance"), graphicsEnvironmentDetail = LocKey("Environment detail"),
  graphicsLiquidDetail = LocKey("Liquid detail"), graphicsParticleDensity = LocKey("Particles"),
}

-- How a saved run differs from the last comparable one: the change in score and what else changed.
-- Returns a sentence.
function GO.Compare(run)
  if run.moved then return L["character moved, not compared"] end
  local old = Bench.Previous(run)
  if not old or old.score <= 0 then return L["no earlier run here to compare with"] end
  local changed = {}
  for key, label in pairs(SETTING_NAMES) do
    local a, b = old.settings and old.settings[key], run.settings and run.settings[key]
    if a and b and a ~= b then
      changed[#changed + 1] = format(L["%s %.3g to %.3g"], L[label], tonumber(a) or 0, tonumber(b) or 0)
    end
  end
  table.sort(changed)
  if old.players and run.players and old.players ~= run.players then
    changed[#changed + 1] = format(L["players in view %d to %d"], old.players, run.players)
  end
  if old.addons and run.addons and old.addons ~= run.addons then
    changed[#changed + 1] = format(L["addons %d to %d"], old.addons, run.addons)
  end
  return format(L["%+.0f%% since %s; %s"], (run.score / old.score - 1) * 100, old.when,
    #changed > 0 and table.concat(changed, ", ") or L["same settings"])
end

-- The comparison for the newest run of each test, one line each. Returns a string.
function GO.CompareLines()
  local out = {}
  for _, test in ipairs(TESTS) do
    local r = Bench.Last(test.id)
    if r then out[#out + 1] = format(L["%s: %s"], L[test.name], GO.Compare(r)) end
  end
  return table.concat(out, "\n")
end

-- One concrete thing to try, based on the kept stutters. Returns a sentence.
function GO.Advice()
  local n = #GO.db.hitches
  if n < 5 then return L["What to try: nothing yet, fewer than 5 stutters recorded."] end
  local blamed, addon, memory, bound, free = {}, 0, 0, 0, 0
  local worst, most = nil, 0
  for _, h in ipairs(GO.db.hitches) do
    if h.cause == "addon Lua" then
      addon = addon + 1
      local name = h.top and h.top[1] and h.top[1].name
      if name then
        blamed[name] = (blamed[name] or 0) + 1
        if blamed[name] > most then worst, most = name, blamed[name] end
      end
    elseif h.cause == "memory cleanup likely" or h.cause == "large allocation" then
      memory = memory + 1
    elseif h.cpuBound ~= nil then
      if h.cpuBound then bound = bound + 1 else free = free + 1 end
    end
  end
  if worst and addon >= n / 2 then
    return format(L["What to try: disable %s and play the same way. It was behind %d of %d stutters."], worst, most, n)
  end
  if memory >= n / 2 then
    return L["What to try: look on the memory graph for an addon that keeps growing, and disable it to compare."]
  end
  if bound > free then
    return L["What to try: the processor was often the limit. Lower View Distance, then Environment Detail."]
  end
  if free > bound then
    return L["What to try: the processor was rarely the limit. Lower Render Scale, then Shadows."]
  end
  return L["What to try: lower View Distance, then Shadows, one at a time, and compare with the benchmark."]
end

-- One line of text for a saved loading period. Returns a string.
function GO.StartupLine(s)
  local peaks = {}
  for _, t in ipairs(s.peaks or {}) do peaks[#peaks + 1] = ("%s %.0f"):format(t.name, t.ms) end
  local line
  if s.seconds then
    line = format(L["%s  %s (%.1f s screen): %d stutters, %.0f ms in them, worst %.0f ms"], s.when, L[s.what],
      s.seconds, s.stutters, s.lost, s.worst)
  else
    line = format(L["%s  %s: %d stutters, %.0f ms in them, worst %.0f ms"], s.when, L[s.what], s.stutters, s.lost, s.worst)
  end
  if s.fps then line = line .. " | " .. format(L["avg %.0f fps, 1%% low %.0f"], s.fps, s.low1) end
  if #peaks > 0 then line = line .. " | " .. format(L["addon peaks ms: %s"], table.concat(peaks, ", ")) end
  return line
end

-- One line for each stutter of a loading period. Returns a list.
function GO.StartupDetail(s)
  local out = {}
  for _, h in ipairs(s.list or {}) do
    local top = {}
    for _, t in ipairs(h.top or {}) do top[#top + 1] = ("%s %.1f"):format(t.name, t.ms) end
    out[#out + 1] = ("    +%.1f s  %.0f ms  %s"):format(h.at, h.ms, table.concat(top, ", "))
  end
  return out
end

-- The causes saved with a stutter, and what the window calls them.
local SOURCES = {
  ["outside addon Lua (game, graphics, disk)"] = LocKey("Game or graphics"),
  ["memory cleanup likely"] = LocKey("Memory cleanup"),
  ["large allocation"] = LocKey("Sudden memory use"),
  ["addon load"] = LocKey("Loading an addon"),
}

-- Where a stutter most likely came from, in plain words. An addon is named only when addon code accounts
-- for at least half of the delay. Returns a string.
function GO.Source(h)
  if h.cause == "addon Lua" then return format(L["Addon: %s"], h.top and h.top[1] and h.top[1].name or L["unknown"]) end
  return L[SOURCES[h.cause] or LocKey("Unknown")]
end

-- What the kept stutters add up to. Returns a sentence.
function GO.Verdict()
  local n, addon, game = #GO.db.hitches, 0, 0
  if n == 0 then return L["No stutters recorded."] end
  for _, h in ipairs(GO.db.hitches) do
    if h.cause == "addon Lua" then addon = addon + 1
    elseif SOURCES[h.cause] == "Game or graphics" then game = game + 1 end
  end
  local lead = game >= n * 0.6 and L["Mostly the game or graphics."]
    or addon >= n * 0.6 and L["Mostly addon code."] or L["Mixed causes."]
  return format(L["%s Of %d stutters: %d game or graphics, %d addon code, %d other."],
    lead, n, game, addon, n - game - addon)
end

-- Stutters per minute in each zone played at least a minute, worst first. Returns a sentence.
function GO.ZoneRates()
  local list = {}
  for name, z in pairs(GO.db.zones) do
    if z.ms >= 60000 then
      list[#list + 1] = { name = name, rate = z.stutters / (z.ms / 60000), minutes = z.ms / 60000 }
    end
  end
  table.sort(list, function(a, b)
    if a.rate ~= b.rate then return a.rate > b.rate end
    return a.name < b.name
  end)
  local out = {}
  for i = 1, math.min(3, #list) do
    out[i] = format(L["%s %.1f (%.0f min)"], list[i].name, list[i].rate, list[i].minutes)
  end
  if #out == 0 then return L["Stutters per minute by zone: needs a minute of play in a zone."] end
  return format(L["Stutters per minute by zone: %s"], table.concat(out, ",  "))
end

-- Per-addon numbers, busiest first. Returns a list of rows.
function GO.AddonRows()
  local blamed = {}
  for _, h in ipairs(GO.db.hitches) do
    local first = h.top and h.top[1]
    if first and h.cause == "addon Lua" then blamed[first.name] = (blamed[first.name] or 0) + 1 end
  end
  local rows = {}
  for _, name in ipairs(Rec.Addons()) do
    local m = Rec.memory[name]
    rows[#rows + 1] = {
      name = name,
      recent = Rec.Metric("addon", "RecentAverageTime", name),
      session = Rec.Metric("addon", "SessionAverageTime", name),
      peak = Rec.Metric("addon", "PeakTime", name),
      spikes = math.max(0, Rec.Metric("addon", "CountTimeOver10Ms", name) - (Rec.excluded[name] or 0)),
      loadSpikes = Rec.excluded[name] or 0,
      hitches = blamed[name] or 0,
      mem = m and m.now / 1024, grown = m and (m.now - m.first) / 1024,
    }
  end
  table.sort(rows, function(a, b)
    if a.session ~= b.session then return a.session > b.session end
    return a.name < b.name
  end)
  return rows
end

-- Opens the whole report in the copy window. Returns nothing.
function GO.CopyReport() GO.ShowText(LocKey("Grand Optimizer: report (Ctrl+C to copy)"), GO.Report()) end

-- The whole report as text, in English. Returns a string.
GO.Report = InEnglish(function()
  local out = {}
  local function add(fmt, ...) out[#out + 1] = select("#", ...) > 0 and fmt:format(...) or fmt end
  local version, build = "?", "?"
  if GetBuildInfo then version, build = GetBuildInfo() end
  add("Grand Optimizer %s, client %s (%s), %s", GO.version, version, build, date("%Y-%m-%d %H:%M"))
  add("Addon profiler: %s", Rec.HasProfiler() and "available" or "NOT available")
  add(GO.db.selfTest or "Self test: not run yet.")
  local avg, low1, low01 = Stats.Summary(Rec.session)
  add("")
  add("SESSION (play only; loading is listed apart): %d frames, avg %.1f fps, 1%% low %.1f, 0.1%% low %.1f, worst %.0f ms",
    Rec.session.n, avg, low1, low01, Rec.session.max)
  local settings = {}
  for k, v in pairs(Bench.Settings()) do settings[#settings + 1] = k .. "=" .. v end
  table.sort(settings)
  add("Settings: %s", table.concat(settings, ", "))
  for _, item in ipairs(Bench.Hardware()) do add("%s: %s", item[1], item[2]) end
  add("")
  add("ADDONS (ms per frame: session, recent, peak; ticks over 10 ms in play+loading; hitches led; MB)")
  add("Session and peak come from the game's profiler and include loading.")
  for i, r in ipairs(GO.AddonRows()) do
    if i > 40 then break end
    add("  %-32s %7.3f %7.3f %8.1f %5d+%-4d %4d %s", r.name, r.session, r.recent, r.peak, r.spikes, r.loadSpikes, r.hitches,
      r.mem and ("%.1f (%+.1f)"):format(r.mem, r.grown) or "-")
  end
  add("")
  add("HITCHES (%d kept, newest last)", #GO.db.hitches)
  add(GO.Verdict())
  add(GO.ZoneRates())
  add(GO.Advice())
  for i = math.max(1, #GO.db.hitches - 59), #GO.db.hitches do
    local h = GO.db.hitches[i]
    local top = {}
    for _, t in ipairs(h.top or {}) do top[#top + 1] = ("%s %.1f"):format(t.name, t.ms) end
    add("  %s %6.0f ms (usual %.0f) %s%s, %s | %s%s", h.when, h.ms, h.typical, h.cause or "?",
      h.combat and ", combat" or "", h.zone, table.concat(top, ", "), h.loaded and (" | loaded " .. h.loaded) or "")
  end
  add("")
  add("LOADING (each login or loading screen and the 10 seconds after; not in session or hitches)")
  for i = math.max(1, #GO.db.startup - 9), #GO.db.startup do
    add("  " .. GO.StartupLine(GO.db.startup[i]))
    for _, line in ipairs(GO.StartupDetail(GO.db.startup[i])) do out[#out + 1] = line end
  end
  add("")
  add("LOADS")
  for i = math.max(1, #GO.db.loads - 29), #GO.db.loads do
    local l = GO.db.loads[i]
    add("  %s %s%s", l.when, l.what, l.seconds and (" (%.1f s)"):format(l.seconds) or "")
  end
  add("")
  add("BENCHMARKS (scores compare only within one test)")
  for _, r in ipairs(GO.db.runs) do add("  " .. GO.RunLine(r)) end
  if GO.db.testLog then
    add("")
    add(GO.db.testLog)
  end
  if #GO.errors > 0 then
    add("")
    add("ERRORS")
    for _, e in ipairs(GO.errors) do add("  " .. e) end
  end
  return table.concat(out, "\n")
end)
