local _, GO = ...

-- The main window (Graphs, Benchmark, Addons, Hitches), the minimap button and the ways to open it.
local Stats, Rec, Bench = GO.Stats, GO.Rec, GO.Bench
local L, LocKey, format = GO.L, GO.LocKey, string.format
local WIDTH, HEIGHT, ROW = 720, 520, 15
local PAGE_HEIGHT = HEIGHT - 74 - 8 -- what the tab buttons and margins leave for a page
local window, current, selected, note = nil, "Graphs", nil, "" -- note: an English key or a translated text
GO.UI = { lists = {} }

-- A button placed at x, y from the parent's top left corner. Returns the button.
local function Button(parent, text, width, x, y, help, fn)
  local b = GO.Button(parent, text, width, help, fn)
  b:SetPoint("TOPLEFT", x, y)
  return b
end

-- A scrollable list of clickable text rows inside page, starting y below its top and sized to end inside it.
-- tab names the page it is on. With columns ({ x, width, justify } each), a line may be a list of cell texts.
-- Returns a fill(lines, onClick, bars) function.
local function List(page, y, tab, columns)
  local count = math.floor((PAGE_HEIGHT + y) / ROW)
  local rows, offset, lines, click, bars = {}, 0, {}, nil, nil
  local function paint()
    offset = math.max(0, math.min(offset, #lines - count))
    local below = #lines - offset - count
    for i = 1, count do
      local text = lines[offset + i] or ""
      if i == count and below > 0 then 
        text = "|cff999999" .. format(L["... %d more lines: scroll with the mouse wheel"], below + 1) .. "|r"
      end
      local cells = type(text) == "table" and text or nil
      rows[i].text:SetText(cells and "" or text)
      for c, cell in ipairs(rows[i].cells) do cell:SetText(cells and cells[c] or "") end
      if rows[i].stripe then rows[i].stripe:SetShown(cells and (offset + i) % 2 == 0 and true or false) end
      -- bars[n] is the length of line n's bar as a share of the row, when the list has bars.
      local share = not (i == count and below > 0) and bars and bars[offset + i]
      rows[i].bar:SetShown(share and true or false)
      if share then rows[i].bar:SetWidth(math.max(1, share * (WIDTH - 30))) end
    end
  end
  for i = 1, count do
    local row = CreateFrame("Button", nil, page)
    row:SetSize(WIDTH - 30, ROW)
    row:SetPoint("TOPLEFT", 4, y - (i - 1) * ROW)
    row.bar = row:CreateTexture(nil, "BACKGROUND")
    row.bar:SetPoint("TOPLEFT", 0, -1); row.bar:SetHeight(ROW - 2)
    row.bar:Hide()
    row.text = GO.Text(row, "GameFontHighlightSmall")
    row.text:SetPoint("LEFT"); row.text:SetPoint("RIGHT")
    row.text:SetJustifyH("LEFT"); row.text:SetWordWrap(false) -- long lines are cut off, never wrapped
    row.cells = {}
    if columns then
      row.stripe = row:CreateTexture(nil, "BACKGROUND")
      row.stripe:SetAllPoints()
      for c, column in ipairs(columns) do
        local cell = GO.Text(row, "GameFontHighlightSmall")
        cell:SetPoint("LEFT", column.x, 0); cell:SetWidth(column.width)
        cell:SetJustifyH(column.justify or "RIGHT"); cell:SetWordWrap(false)
        row.cells[c] = cell
      end
    end
    row:SetScript("OnClick", GO.Guard("row", function()
      if click and lines[offset + i] then click(offset + i) end
    end))
    rows[i] = row
  end
  GO.OnTheme(function(t)
    for _, row in ipairs(rows) do
      row.bar:SetColorTexture(t.accent[1], t.accent[2], t.accent[3], 0.3)
      if row.stripe then row.stripe:SetColorTexture(t.text[1], t.text[2], t.text[3], 0.06) end
    end
  end)
  GO.UI.lists[tab] = { page = page, rows = rows, needs = count * ROW - y, room = PAGE_HEIGHT }
  page:EnableMouseWheel(true)
  page:SetScript("OnMouseWheel", GO.Guard("scroll", function(_, delta)
    offset = offset - delta * 3
    paint()
  end))
  return function(newLines, onClick, newBars)
    lines, click, bars = newLines, onClick, newBars
    paint()
  end
end

-- One value from each second of history. Returns a list.
local function Series(get)
  local out = {}
  for i, p in ipairs(Rec.seconds) do out[i] = get(p) end
  return out
end

-- When each second of history was measured, as graph labels. Returns a list.
local function Times()
  return Series(function(p) return p.loading and format(L["%s (loading)"], p.clock) or p.clock end)
end

local PAGES = {}

-- The Addons table: where each column sits, its heading and what the number means.
local COLUMNS = {
  { x = 0, width = 200, justify = "LEFT", title = "Addon", help = "Click a row to graph that addon's CPU time." },
  { x = 200, width = 70, title = "Average ms", help = "CPU time per frame, averaged since login. Lower is better." },
  { x = 270, width = 70, title = "Recent ms", help = "CPU time per frame over the last few moments (the profiler's recent average)." },
  { x = 340, width = 70, title = "Worst ms", help = "The most time used in a single frame since login, loading included." },
  { x = 410, width = 70, title = "Slow frames", help = "Frames where this addon alone took over 10 ms, loading excluded." },
  { x = 480, width = 60, title = "Stutters", help = "Kept stutters blamed on addon code where this addon used the most." },
  { x = 540, width = 70, title = "Memory MB", help = "Lua memory at the last reading. Press Read memory to update." },
  { x = 610, width = 70, title = "Growth MB", help = "Change in memory since the first reading." },
}

local HITCH_COLUMNS = {
  { x = 0, width = 62, justify = "LEFT", title = "Time", help = "When the stutter happened." },
  { x = 66, width = 58, title = "Length", help = "How long that one frame took." },
  { x = 138, width = 170, justify = "LEFT", title = "Likely source",
    help = "An addon is named only when addon code took at least half of the delay. 'Game or graphics' also covers crowds, scenery, disk, and the drawing of addon windows, which cannot be measured." },
  { x = 312, width = 70, title = "Addons ms", help = "Time all addon code used in that frame." },
  { x = 396, width = 190, justify = "LEFT", title = "Busiest addon",
    help = "The addon that used the most in that frame. It can be tiny; being listed does not mean it is at fault." },
  { x = 590, width = 96, justify = "LEFT", title = "Zone", help = "Where you were." },
}

local headings = {} -- every heading's text and the width it has

-- A column heading that explains itself when the mouse is over it. Returns the heading.
local function Heading(page, column, y)
  local b = CreateFrame("Frame", nil, page)
  b:SetSize(column.width, ROW)
  b:SetPoint("TOPLEFT", 4 + column.x, y)
  local text = GO.Text(b, "GameFontNormalSmall")
  text:SetAllPoints(); text:SetJustifyH(column.justify or "RIGHT"); GO.LocText(text, column.title)
  GO.Fit(text, column.width - 2)
  headings[#headings + 1] = { text = text, width = column.width - 2 }
  GO.Tooltip(b, column.title, column.help)
  return b
end

-- Reads memory per addon and keeps the outcome for the status line. Returns nothing.
local function ReadMemory()
  local ok, reason = Rec.ReadMemory()
  note = ok and LocKey("Memory read.") or reason
end

-- The expanded view of a graph, "cpu" or "memory" (GO.UI.detail): a large graph and every addon's share.
-- Returns a function that redraws it.
local function DetailView(view)
  local picked, shown = nil, nil
  local graph = GO.NewGraph(view, "Total", WIDTH - 24, 150)
  graph:SetPoint("TOPLEFT", 0, -28)
  Button(view, "Back", 70, 0, 0, "Return to all the graphs.", function() GO.UI.detail, note = nil, ""; GO.Refresh() end)
  Button(view, "Show total", 100, 76, 0, "Graph all addons together instead of one.", function() picked = nil; GO.Refresh() end)
  local again = Button(view, "Read again", 100, 182, 0, "Read every addon's memory now. This can cause a brief stutter.",
    function() ReadMemory(); GO.Refresh() end)
  local status = GO.Text(view, "GameFontNormalSmall")
  status:SetPoint("TOPLEFT", 292, -5)
  local totals = GO.Text(view, "GameFontHighlightSmall")
  totals:SetPoint("TOPLEFT", 4, -184)
  local fill = List(view, -200, "Detail")

  -- Every addon's memory, largest first, with the graph of the total or of the picked addon.
  local function Memory()
    local last = Rec.reads[#Rec.reads]
    status:SetText(note ~= "" and L[note] or last and format(L["read at %s"], last.clock) or L["not read yet"])
    GO.Fit(status, WIDTH - 320)
    if picked then
      local values, times = {}, {}
      for _, read in ipairs(Rec.reads) do
        if read.mb[picked] then
          values[#values + 1], times[#times + 1] = read.mb[picked], read.clock
        end
      end
      graph.title = format(L["%s memory, one point per reading"], picked)
      graph:Set(values, "MB", false, times)
    else
      graph.title = "Lua memory, total"
      graph:Set(Series(function(p) return p.heap end), "MB", false, Times())
    end
    local rows, sum = {}, 0
    for name, m in pairs(Rec.memory) do
      local mb = m.now / 1024
      rows[#rows + 1] = { name = name, value = mb, grown = (m.now - m.first) / 1024 }
      sum = sum + mb
    end
    table.sort(rows, function(a, b)
      if a.value ~= b.value then return a.value > b.value end
      return a.name < b.name
    end)
    for _, r in ipairs(rows) do
      r.text = format(L["%s  |  %.1f MB  |  %.0f%% of addons  |  %+.1f MB since first reading"],
        r.name, r.value, sum > 0 and r.value / sum * 100 or 0, r.grown)
    end
    totals:SetText(format(L["Addons %.1f MB, not assigned to an addon %.1f MB. Click an addon to graph it."],
      sum, math.max(0, collectgarbage("count") / 1024 - sum)))
    return rows
  end

  -- Every addon's average CPU time, busiest first, with the graph of the total or of the picked addon.
  local function CPU()
    status:SetText(Rec.HasProfiler() and "" or L["The addon profiler is not available on this client."])
    GO.Fit(status, WIDTH - 320)
    local times = Times()
    if picked then
      graph.title = format(L["%s CPU per frame"], picked)
      graph:Set(Series(function(p) return p.cpu[picked] or 0 end), "ms", false, times)
    else
      graph.title = "All addons CPU per frame"
      graph:Set(Series(function(p) return p.addons end), "ms", false, times)
    end
    local rows, sum = {}, 0
    for _, r in ipairs(GO.AddonRows()) do -- already busiest first
      rows[#rows + 1] = { name = r.name, value = r.session, recent = r.recent }
      sum = sum + r.session
    end
    for _, r in ipairs(rows) do
      r.text = format(L["%s  |  %.3f ms average  |  %.0f%% of addon CPU  |  %.3f ms recently"],
        r.name, r.value, sum > 0 and r.value / sum * 100 or 0, r.recent)
    end
    totals:SetText(format(L["All addons average %.3f ms per frame since login. Click an addon to graph it."], sum))
    return rows
  end

  return function()
    if shown ~= GO.UI.detail then shown, picked = GO.UI.detail, nil end
    again:SetShown(shown == "memory")
    local rows = shown == "memory" and Memory() or CPU()
    GO.Fit(totals, WIDTH - 32)
    local lines, shares = {}, {}
    for i, r in ipairs(rows) do
      lines[i] = r.text
      shares[i] = rows[1].value > 0 and r.value / rows[1].value or 0
    end
    fill(lines, function(i)
      if rows[i] then
        picked = rows[i].name
        GO.Refresh()
      end
    end, shares)
  end
end

PAGES.Graphs = function(root)
  local page, view = CreateFrame("Frame", nil, root), CreateFrame("Frame", nil, root)
  page:SetAllPoints(); view:SetAllPoints()
  view:Hide()
  local paintDetail = DetailView(view)
  local w = WIDTH - 24
  local fps = GO.NewGraph(page, "FPS, last 15 minutes", w, 82)
  local worst = GO.NewGraph(page, "Worst frame each second", w, 82)
  local addons = GO.NewGraph(page, "All addons CPU per frame (click to see addons)", w, 82)
  local heap = GO.NewGraph(page, "Lua memory, total (click to see addons)", w, 82)
  local curve = GO.NewGraph(page, "Frame time curve, fastest to slowest 0.1% of frames", w, 82)
  for i, g in ipairs({ fps, worst, addons, heap, curve }) do g:SetPoint("TOPLEFT", 0, -(i - 1) * 86) end
  -- Opens the expanded view of "cpu" or "memory". Returns nothing.
  function GO.UI.ShowDetail(what)
    GO.UI.detail = what
    if what == "memory" then ReadMemory() end
    GO.Refresh()
  end
  addons:SetScript("OnMouseUp", GO.Guard("cpu graph", function() GO.UI.ShowDetail("cpu") end))
  heap:SetScript("OnMouseUp", GO.Guard("memory graph", function() GO.UI.ShowDetail("memory") end))
  return function()
    page:SetShown(not GO.UI.detail)
    view:SetShown(GO.UI.detail and true or false)
    if GO.UI.detail then return paintDetail() end
    local times = Times()
    fps:Set(Series(function(p) return p.fps end), "fps", true, times)
    worst:Set(Series(function(p) return p.worst end), "ms", false, times)
    addons:Set(Series(function(p) return p.addons end), "ms", false, times)
    heap:Set(Series(function(p) return p.heap end), "MB", false, times)
    local points, shares = {}, {}
    if Rec.session.n > 0 then
      for i = 1, 100 do
        local share = math.min(0.999, i / 100)
        points[i] = Stats.Percentile(Rec.session, share)
        shares[i] = format(L["%.1f%% of frames are this fast or faster"], share * 100)
      end
    end
    curve:Set(points, "ms", false, shares)
  end
end

PAGES.Addons = function(page)
  local cpu = GO.NewGraph(page, "Click an addon to graph its CPU", WIDTH - 24, 90)
  cpu:SetPoint("TOPLEFT", 0, -28)
  Button(page, "Read memory", 110, 0, 0, "Read every addon's memory now. This can cause a brief stutter.", function()
    ReadMemory()
    GO.Refresh()
  end)
  local status = GO.Text(page, "GameFontNormalSmall")
  status:SetPoint("TOPLEFT", 120, -5)
  local legend = GO.Text(page, "GameFontHighlightSmall")
  legend:SetPoint("TOPLEFT", 4, -124); legend:SetPoint("TOPRIGHT", -4, -124)
  legend:SetJustifyH("LEFT")
  GO.LocText(legend, "ms = milliseconds of CPU per frame. At 60 FPS the whole game has 16.7 ms per frame.\nSorted by Average ms. Hover over a heading for its meaning.")
  for _, column in ipairs(COLUMNS) do Heading(page, column, -154) end
  local fill = List(page, -170, "Addons", COLUMNS)
  return function()
    status:SetText(L[Rec.HasProfiler() and note or LocKey("The addon profiler is not available on this client.")])
    GO.Fit(status, WIDTH - 148)
    GO.Fit(legend, WIDTH - 32)
    local rows, lines = GO.AddonRows(), {}
    for i, r in ipairs(rows) do
      lines[i] = { r.name, ("%.3f"):format(r.session), ("%.3f"):format(r.recent), ("%.1f"):format(r.peak),
        tostring(r.spikes), tostring(r.hitches), r.mem and ("%.1f"):format(r.mem) or "-",
        r.mem and ("%+.1f"):format(r.grown) or "-" }
    end
    fill(lines, function(i)
      if rows[i] then
        selected = rows[i].name
        GO.Refresh()
      end
    end)
    if selected then
      cpu.title = format(L["%s CPU"], selected)
      cpu:Set(Series(function(p) return p.cpu[selected] or 0 end), "ms", false, Times())
    else
      cpu:Set({}, "ms")
    end
  end
end

PAGES.Hitches = function(page)
  local loading = false
  Button(page, "Clear", 80, 0, 0, "Delete the recorded stutters, loading stutters and zone totals.", function() wipe(GO.db.hitches); wipe(GO.db.startup); wipe(GO.db.zones); GO.Refresh() end)
  local switch = Button(page, "Show loading", 110, 86, 0,
    "Switch between stutters during play and those from login and loading screens.", function() loading = not loading; GO.Refresh() end)
  local status = GO.Text(page, "GameFontNormalSmall")
  status:SetPoint("TOPLEFT", 204, -5)
  local function line(y, font)
    local text = GO.Text(page, font)
    text:SetPoint("TOPLEFT", 4, y); text:SetPoint("TOPRIGHT", -4, y)
    text:SetJustifyH("LEFT"); text:SetWordWrap(false)
    return text
  end
  local verdict, zones = line(-32, "GameFontNormal"), line(-50, "GameFontHighlightSmall")
  local advice = line(-68, "GameFontHighlightSmall")
  local columns = {}
  for i, column in ipairs(HITCH_COLUMNS) do columns[i] = Heading(page, column, -88) end
  local fill = List(page, -104, "Hitches", HITCH_COLUMNS)
  return function()
    status:SetText(GO.db.offset and L["newest first"]
      or L["newest first (addon names not yet confirmed: run the addon check in Options)"])
    GO.Fit(status, WIDTH - 232)
    local lines = {}
    GO.Label(switch, loading and L["Show stutters"] or L["Show loading"])
    for _, heading in ipairs(columns) do heading:SetShown(not loading) end
    verdict:SetText(loading and L["Login and loading screens, newest first"] or GO.Verdict())
    zones:SetText(loading and "" or GO.ZoneRates())
    advice:SetText(loading and "" or GO.Advice())
    for _, text in ipairs({ verdict, zones, advice }) do GO.Fit(text, WIDTH - 32) end
    if loading then
      for i = #GO.db.startup, 1, -1 do
        lines[#lines + 1] = GO.StartupLine(GO.db.startup[i])
        for _, text in ipairs(GO.StartupDetail(GO.db.startup[i])) do lines[#lines + 1] = text end
      end
      return fill(lines)
    end
    for i = #GO.db.hitches, 1, -1 do
      local h = GO.db.hitches[i]
      local first = h.top and h.top[1]
      local source = GO.Source(h)
      if h.combat then source = format(L["%s (combat)"], source) end
      if h.cause == "addon Lua" then source = "|cffff9955" .. source .. "|r" end
      lines[#lines + 1] = { h.when, ("%.0f ms"):format(h.ms), source,
        h.addons and ("%.1f"):format(h.addons) or "-",
        first and ("%s %.1f"):format(first.name, first.ms) or "-", h.zone or "?" }
    end
    fill(lines)
  end
end

-- A small banner shown while the window is hidden for a test, with a Stop button. Returns the frame.
local function Banner()
  if GO.UI.banner then return GO.UI.banner end
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(520, 56); f:SetPoint("TOP", 0, -60); f:SetFrameStrata("DIALOG")
  local back = f:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints(); back:SetColorTexture(0, 0, 0, 0.8)
  f.text = GO.Text(f, "GameFontNormal", true)
  f.text:SetPoint("TOP", 0, -8)
  Button(f, "Stop", 80, 220, -28, "End the test without saving a score.", Bench.Stop)
  f:Hide()
  GO.UI.banner = f
  return f
end

PAGES.Benchmark = function(page)
  -- Puts the window back after a test.
  local function finished(text)
    note = text or ""
    Banner():Hide()
    if window then window:Show() end
    GO.Refresh()
  end
  local function progress(text)
    note = text
    local f = Banner()
    f.text:SetText(L[text])
    GO.Fit(f.text, 500)
    f:Show()
    window:Hide() -- the window's own drawing would change the result
  end
  local function start(test)
    local ok, reason = Bench.Start(test, function(result, why) finished(not result and why) end)
    if not ok then note = reason; return GO.Refresh() end
    if test == "cpu" then note = LocKey("CPU test running..."); return GO.Refresh() end
    progress(LocKey("Test running. Stand still and leave the camera alone."))
  end
  Button(page, "Run benchmark", 130, 0, 0, "Run all three tests in turn, about a minute. Stand still.", function()
    local ok, reason = Bench.RunAll(progress, finished)
    if not ok then note = reason; GO.Refresh() end
  end)
  Button(page, "CPU only", 90, 144, 0, "Time a fixed Lua workload. A few seconds.", function() start("cpu") end)
  Button(page, "Drawing only", 100, 238, 0, "Draw 2,000 moving squares and measure the frame rate. About 15 seconds.",
    function() start("draw") end)
  Button(page, "Scene only", 90, 342, 0, "Measure the frame rate where you are standing. About 30 seconds.",
    function() start("scene") end)
  Button(page, "Copy results", 110, 450, 0, "Open the scores, hardware and settings in a window to copy.", function()
    GO.ShowText(LocKey("Grand Optimizer: benchmark (Ctrl+C to copy)"), GO.BenchmarkText())
  end)
  local function text(y, font)
    local t = GO.Text(page, font)
    t:SetPoint("TOPLEFT", 4, y); t:SetPoint("TOPRIGHT", -4, y)
    t:SetJustifyH("LEFT")
    return t
  end
  local status = text(-28, "GameFontNormalSmall")
  local scores = text(-46, "GameFontNormalLarge")
  local compared = text(-66, "GameFontHighlightSmall")
  compared:SetWordWrap(false)
  local system = text(-112, "GameFontHighlightSmall")
  local trace = GO.NewGraph(page, "Frame times of the last drawing or scene test", WIDTH - 24, 90)
  trace:SetPoint("TOPLEFT", 0, -170)
  local fill = List(page, -268, "Benchmark")
  return function()
    status:SetText(L[note ~= "" and note
      or LocKey("About a minute. Higher is better. Compare runs from the same spot with the same settings.")])
    GO.Fit(status, WIDTH - 32)
    scores:SetText(GO.ScoreLine())
    GO.Fit(scores, WIDTH - 32)
    compared:SetText(GO.CompareLines())
    GO.Fit(compared, WIDTH - 32)
    local hardware = {}
    for _, item in ipairs(Bench.Hardware()) do hardware[#hardware + 1] = format(L["%s: %s"], L[item[1]], item[2]) end
    system:SetText(table.concat(hardware, "\n"))
    trace:Set(Bench.lastTrace or {}, "ms", false, Bench.lastTimes)
    local lines = {}
    for i = #GO.db.runs, 1, -1 do lines[#lines + 1] = GO.RunLine(GO.db.runs[i]) end
    fill(lines)
  end
end

local ORDER = { LocKey("Graphs"), LocKey("Benchmark"), LocKey("Addons"), LocKey("Hitches") }
local TAB_HELP = {
  Graphs = LocKey("Frame rate, addon CPU and memory over the last 15 minutes."),
  Benchmark = LocKey("Score this computer and see its hardware."),
  Addons = LocKey("CPU and memory used by each addon."),
  Hitches = LocKey("Recorded stutters and where they likely came from."),
}
GO.UI.tabs, GO.UI.width = ORDER, WIDTH

-- True when the window is open.
function GO.UI.IsShown() return window and window:IsShown() and true or false end

-- Opens the window on the named tab. Returns nothing.
function GO.UI.Show(tab)
  if not window then GrandOptimizer_Toggle() end
  current, note, GO.UI.detail = tab or current, "", false
  window:Show()
  GO.Refresh()
end

-- Closes the window. Returns nothing.
function GO.UI.Hide() if window then window:Hide() end end

-- Redraws the page that is showing. Returns nothing.
function GO.Refresh()
  if not (window and window:IsShown()) then return end
  GO.ApplyTheme() -- the compass has no event for a change of its look, so it is read again here
  local avg, low1 = Stats.Summary(Rec.session)
  window.summary:SetText(format(L["Session: %.0f fps average, %.0f fps 1%% low, %d hitches kept"],
    avg, low1, #GO.db.hitches))
  GO.Fit(window.summary, WIDTH - 24)
  for name, page in pairs(window.pages) do page.frame:SetShown(name == current) end
  window.pages[current].paint()
end

-- Builds the window on first use. Returns nothing.
local function Build()
  local ok, f = pcall(CreateFrame, "Frame", "GrandOptimizerWindow", UIParent, "BasicFrameTemplateWithInset")
  if not ok then f = CreateFrame("Frame", "GrandOptimizerWindow", UIParent) end
  window = f
  f:SetSize(WIDTH, HEIGHT); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
  f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton"); f:SetClampedToScreen(true)
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  local back = f:CreateTexture(nil, "ARTWORK") -- over the game's own window art, under the pages
  back:SetPoint("TOPLEFT", 4, -24); back:SetPoint("BOTTOMRIGHT", -5, 4)
  GO.OnTheme(function(t) back:SetColorTexture(t.bg[1], t.bg[2], t.bg[3], t.alpha or 0.94) end)
  local title = GO.Text(f, "GameFontNormal", true)
  title:SetPoint("TOP", 0, -6); title:SetText("Grand Optimizer")
  if UISpecialFrames then table.insert(UISpecialFrames, "GrandOptimizerWindow") end
  f.pages = {}
  for i, name in ipairs(ORDER) do
    Button(f, name, 92, 10 + (i - 1) * 96, -28, TAB_HELP[name], function() current, note, GO.UI.detail = name, "", nil; GO.Refresh() end)
    local page = CreateFrame("Frame", nil, f)
    page:SetPoint("TOPLEFT", 12, -74); page:SetPoint("BOTTOMRIGHT", -12, 8)
    f.pages[name] = { frame = page, paint = PAGES[name](page) }
  end
  Button(f, "Copy report", 110, WIDTH - 122, -28, "Open everything recorded in a window to copy and share.",
    GO.CopyReport)
  f.summary = GO.Text(f, "GameFontHighlightSmall")
  f.summary:SetPoint("TOPLEFT", 12, -56)
  local wait = 0
  f:SetScript("OnUpdate", GO.Guard("window", function(_, elapsed)
    wait = wait + elapsed
    if wait >= 1 then wait = 0; GO.Refresh() end
  end))
end

-- Opens or closes the window. Global because the key binding and the addon list call it.
function GrandOptimizer_Toggle()
  if not GO.db then return end
  if not window then
    Build()
    window:Show()
  else
    window:SetShown(not window:IsShown())
    if window:IsShown() then current, note, GO.UI.detail = "Graphs", "", false end -- open on the main page
  end
  GO.Refresh()
end

local ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"

-- Trims a square icon to a circle, so no corners show inside the ring. Returns nothing.
local function Round(b, icon)
  if not (b.CreateMaskTexture and icon and icon.AddMaskTexture) then return end
  local mask = b:CreateMaskTexture()
  mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(icon)
  icon:AddMaskTexture(mask)
end

-- Left click opens the window, right click the menu.
local function Clicked(b, mouse)
  if mouse == "RightButton" then GO.Options.ToggleMenu(b) else GrandOptimizer_Toggle() end
end

-- A button made by LibDBIcon when another addon has loaded it, so it matches, drags and is arranged like
-- the rest. Returns the button, or nil when the library is not there.
local function LibraryButton()
  if not LibStub then return nil end
  local broker, lib = LibStub("LibDataBroker-1.1", true), LibStub("LibDBIcon-1.0", true)
  if not (broker and lib) then return nil end
  local data = broker:NewDataObject("GrandOptimizer", {
    type = "launcher", icon = ICON, OnClick = GO.Guard("minimap", Clicked),
    OnTooltipShow = function(tip)
      tip:AddLine("Grand Optimizer")
      tip:AddLine(L["Left-click: window. Right-click: menu."], 1, 1, 1)
    end,
  })
  GO.db.icon = GO.db.icon or { minimapPos = GO.db.minimapAngle % 360 }
  GO.db.icon.hide = not GO.Enabled("minimap")
  lib:Register("GrandOptimizer", data, GO.db.icon)
  local b = lib:GetMinimapButton("GrandOptimizer")
  if b then Round(b, b.icon) end
  return b
end

-- Places our own button at its saved angle. Returns nothing.
local function PlaceButton(b)
  local a = math.rad(GO.db.minimapAngle)
  local r = Minimap:GetWidth() / 2 + 5
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

-- The same button drawn by hand, with the game's standard minimap button art. Returns the button.
local function OwnButton()
  local b = CreateFrame("Button", "GrandOptimizerMinimapButton", Minimap)
  b:SetSize(31, 31); b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8)
  local ground = b:CreateTexture(nil, "BACKGROUND")
  ground:SetSize(24, 24); ground:SetPoint("CENTER")
  ground:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18); icon:SetPoint("CENTER"); icon:SetTexture(ICON)
  Round(b, icon)
  local ring = b:CreateTexture(nil, "OVERLAY")
  ring:SetSize(50, 50); ring:SetPoint("TOPLEFT")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnClick", GO.Guard("minimap", Clicked))
  b:SetScript("OnDragStart", function()
    b:SetScript("OnUpdate", GO.Guard("minimap drag", function()
      local mx, my = Minimap:GetCenter()
      local x, y = GetCursorPosition()
      local s = Minimap:GetEffectiveScale()
      GO.db.minimapAngle = math.deg(math.atan2(y / s - my, x / s - mx))
      PlaceButton(b)
    end))
  end)
  b:SetScript("OnDragStop", function() b:SetScript("OnUpdate", nil) end)
  GO.Tooltip(b, "Grand Optimizer", "Left-click: window. Right-click: menu.")
  PlaceButton(b)
  return b
end

GO.On("PLAYER_LOGIN", function()
  if not Minimap then return end
  GO.minimap = LibraryButton() or OwnButton()
end)

BINDING_HEADER_GRANDOPTIMIZER = "Grand Optimizer"
BINDING_NAME_GRANDOPTIMIZER_TOGGLE = L["Open or close the window"]
GO.OnLocaleChange(function()
  BINDING_NAME_GRANDOPTIMIZER_TOGGLE = L["Open or close the window"]
  for _, heading in ipairs(headings) do GO.Fit(heading.text, heading.width) end
  GO.Refresh() -- a closed window is redrawn when it opens
end)
SLASH_GRANDOPTIMIZER1 = "/gopt"
SlashCmdList.GRANDOPTIMIZER = function() GrandOptimizer_Toggle() end
