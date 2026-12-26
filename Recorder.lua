local ADDON, GO = ...

-- Watches every frame: session histogram, one-second history, hitches, loads and memory.
local Stats, LocKey = GO.Stats, GO.LocKey
local Rec = { session = Stats.New(), seconds = {}, memory = {}, reads = {}, paused = false }
GO.Rec = Rec

local HISTORY = 900          -- seconds of history kept (15 minutes)
local TOP = 5                -- addons named per hitch
local HITCH_FLOOR = 40       -- ms; no frame shorter than this counts as a stutter
local typical = 16.7         -- smoothed length of an ordinary frame, ms
local second = { t = 0, frames = 0, worst = 0 }
local lastHeap, pending, skip = nil, nil, 2
local loadingSince, loadedNow = nil, {}
local SETTLE = 10000         -- ms after entering the world that count as loading, not play
local beforeLoad             -- each addon's slow tick count when a loading screen began
local screenSeconds          -- how long that loading screen lasted
Rec.excluded = {}            -- slow ticks per addon that happened while loading

local P = C_AddOnProfiler
local M = Enum and Enum.AddOnProfilerMetric

-- True when the client's addon profiler can be read.
function Rec.HasProfiler()
  if not (P and M and P.GetAddOnMetric) then return false end
  if not P.IsEnabled then return true end
  local ok, on = pcall(P.IsEnabled)
  return ok and on and true or false
end

-- A profiler value by kind ("addon", "overall" or "app") and metric name. Returns a number, 0 when unavailable.
function Rec.Metric(kind, metric, name)
  if not (P and M and M[metric]) then return 0 end
  local ok, v
  if kind == "addon" then ok, v = pcall(P.GetAddOnMetric, name, M[metric])
  elseif kind == "overall" then ok, v = pcall(P.GetOverallMetric, M[metric])
  else ok, v = pcall(P.GetApplicationMetric, M[metric]) end
  return (ok and GO.Number(v)) and v or 0
end

local addonCache             -- cached list of loaded addon names, invalidated on ADDON_LOADED
local curZone                -- cached zone text, updated on zone/world events instead of every frame

-- Refreshes the cached zone text. Returns the zone name string.
local function RefreshZone()
  curZone = (GetZoneText and GetZoneText()) or "?"
  if curZone == "" then curZone = "?" end
  return curZone
end

-- Names of the loaded user addons. Returns a cached list (invalidated whenever an addon loads).
function Rec.Addons()
  if addonCache then return addonCache end
  local out = {}
  local A = C_AddOns
  if not (A and A.GetNumAddOns) then return out end
  for i = 1, A.GetNumAddOns() do
    if A.IsAddOnLoaded(i) then
      local name = A.GetAddOnInfo(i)
      if name then out[#out + 1] = name end
    end
  end
  addonCache = out
  return out
end

-- The addons that used the most time in the profiler's last tick. Returns a list of { name, ms }.
local function TopNow()
  local out = {}
  if not (P and M and P.GetTopKAddOnsForMetric) then return out end
  local ok, list = pcall(P.GetTopKAddOnsForMetric, M.LastTime, TOP)
  if not ok or type(list) ~= "table" then return out end
  for _, r in ipairs(list) do
    if GO.Number(r.metricValue) and r.metricValue > 0.05 then
      out[#out + 1] = { name = r.addOnName, ms = r.metricValue }
    end
  end
  return out
end

-- Total Lua memory of all addons, in MB (cheap; does not split by addon).
local function HeapMB() return collectgarbage("count") / 1024 end

-- Reads memory per addon. This walks every addon and can itself cause a hitch, so it runs only on request.
-- Returns true, or false with a reason (an English key).
function Rec.ReadMemory()
  if InCombatLockdown() then return false, LocKey("not read in combat") end
  if not (UpdateAddOnMemoryUsage and GetAddOnMemoryUsage) then return false, LocKey("this client has no memory API") end
  skip = 2
  UpdateAddOnMemoryUsage()
  local read = { clock = date("%H:%M:%S"), mb = {} } -- one reading, kept for the graph of a single addon
  for _, name in ipairs(Rec.Addons()) do
    local kb = GetAddOnMemoryUsage(name)
    if GO.Number(kb) then
      local m = Rec.memory[name]
      if not m then Rec.memory[name] = { first = kb, now = kb } else m.now = kb end
      read.mb[name] = kb / 1024
    end
  end
  GO.Keep(Rec.reads, read, 200)
  return true
end

-- A short guess at what a hitch was, from the numbers saved with it. Returns a string.
function Rec.Cause(h)
  local excess = h.ms - h.typical
  if h.loaded then return "addon load" end
  if h.addons and h.addons >= 0.5 * excess then return "addon Lua" end
  if h.heapDrop and h.heapDrop > 2 then return "memory cleanup likely" end
  if h.heapGrow and h.heapGrow > 5 then return "large allocation" end
  return "outside addon Lua (game, graphics, disk)"
end

-- Fills in the profiler's numbers for a hitch. The profiler may report a long frame on the same update or
-- on the next one; the self test stores which (db.offset). Returns nothing.
local function Attribute(h)
  h.addons = Rec.Metric("overall", "LastTime")
  h.top = TopNow()
  h.cause = Rec.Cause(h)
end

-- The running totals for a zone: ms played with stutter detection on, and stutters. Returns a table.
function Rec.Zone(name)
  local z = GO.db.zones[name]
  if not z then z = { ms = 0, stutters = 0 }; GO.db.zones[name] = z end
  return z
end

-- Stores a hitch of ms milliseconds. Returns nothing.
local function Hitch(ms, heapDelta)
  local h = {
    when = date("%H:%M:%S"), ms = ms, typical = typical,
    combat = InCombatLockdown() and true or false, zone = curZone or RefreshZone(),
    testing = Rec.testing,
    loaded = #loadedNow > 0 and table.concat(loadedNow, ", ") or nil,
    heapDrop = heapDelta < 0 and -heapDelta or nil, heapGrow = heapDelta > 0 and heapDelta or nil,
  }
  if IsCpuBound then
    local ok, bound = pcall(IsCpuBound)
    if ok and not (issecretvalue and issecretvalue(bound)) then h.cpuBound = bound and true or false end
  end
  if (GO.db.offset or 0) == 1 then pending = h else Attribute(h) end
  h.cause = h.cause or Rec.Cause(h)
  GO.Keep(GO.db.hitches, h, 200)
  if not h.testing then
    local z = Rec.Zone(h.zone)
    z.stutters = z.stutters + 1
  end
end

-- Each addon's count of ticks over 10 ms so far. Returns a table.
local function SlowCounts()
  local out = {}
  for _, name in ipairs(Rec.Addons()) do out[name] = Rec.Metric("addon", "CountTimeOver10Ms", name) end
  return out
end

-- Starts (or restarts) the loading period; what is "login", "reload" or "loading screen". Returns nothing.
function Rec.Settle(what)
  local from = beforeLoad or (Rec.settle and Rec.settle.from) or {}
  if Rec.settle and what == "loading screen" then what = Rec.settle.what end
  Rec.settle = { what = what, from = from, t = 0, stutters = 0, lost = 0, worst = 0, list = {},
    frames = Stats.New() }
  beforeLoad = nil
end

-- Ends the loading period: saves its summary apart from the session and sets aside its slow ticks.
local function EndSettle(s)
  local peaks = {}
  for _, name in ipairs(Rec.Addons()) do
    local slow = Rec.Metric("addon", "CountTimeOver10Ms", name) - (s.from[name] or 0)
    if slow > 0 then Rec.excluded[name] = (Rec.excluded[name] or 0) + slow end
    local peak = s.what ~= "loading screen" and Rec.Metric("addon", "PeakTime", name) or 0
    if peak >= 10 then peaks[#peaks + 1] = { name = name, ms = peak } end
  end
  table.sort(peaks, function(a, b) return a.ms > b.ms end)
  while #peaks > TOP do table.remove(peaks) end
  local fps, low1 = Stats.Summary(s.frames)
  GO.Keep(GO.db.startup, { when = date("%H:%M:%S"), what = s.what, seconds = screenSeconds, stutters = s.stutters,
    lost = s.lost, worst = s.worst, list = s.list, peaks = peaks, fps = fps, low1 = low1 }, 30)
  Rec.settle, screenSeconds = nil, nil
end

-- One frame of the loading period. Returns nothing.
local function Settling(ms)
  local s = Rec.settle
  s.t = s.t + ms
  Stats.Add(s.frames, ms)
  if ms > math.max(HITCH_FLOOR, typical * 2.5) then
    s.stutters, s.lost = s.stutters + 1, s.lost + ms
    if ms > s.worst then s.worst = ms end
    GO.Keep(s.list, { at = s.t / 1000, ms = ms, top = TopNow() }, 100)
  end
  if s.t >= SETTLE then EndSettle(s) end
end

-- Closes the current second: adds a point to the history and each busy addon's CPU. Returns nothing.
local function CloseSecond()
  local list = Rec.seconds
  local point = {
    clock = date("%H:%M:%S"), loading = second.loading,
    fps = second.frames * 1000 / second.t, worst = second.worst,
    addons = Rec.Metric("overall", "RecentAverageTime"),
    heap = HeapMB(), cpu = {},
  }
  if GO.Enabled("addonCpu") and Rec.HasProfiler() then
    for _, name in ipairs(Rec.Addons()) do
      local v = Rec.Metric("addon", "RecentAverageTime", name)
      if v > 0.02 then point.cpu[name] = v end
    end
  end
  GO.Keep(list, point, HISTORY)
  second.t, second.frames, second.worst, second.loading = 0, 0, 0, nil
end

-- Handles one frame; elapsed is in seconds, as the client passes it to OnUpdate. Returns nothing.
function Rec.Frame(elapsed)
  if not GO.db or Rec.paused then return end
  local ms = elapsed * 1000
  if not GO.Enabled("record") then
    if Rec.onFrame then Rec.onFrame(ms) end -- benchmarks still measure
    lastHeap = nil
    return
  end
  local heap = HeapMB()
  local delta = lastHeap and (heap - lastHeap) or 0
  lastHeap = heap
  if pending then Attribute(pending); pending = nil end
  if skip > 0 or loadingSince then
    if skip > 0 then skip = skip - 1 end
  elseif Rec.stress then
    if Rec.onFrame then Rec.onFrame(ms) end -- a deliberate load: keep it out of the session and hitches
  elseif Rec.settle and not Rec.testing then
    Settling(ms)
    second.loading = true
    second.t, second.frames = second.t + ms, second.frames + 1
    if ms > second.worst then second.worst = ms end
    if second.t >= 1000 then
      if GO.Enabled("history") then CloseSecond() else second.t, second.frames, second.worst = 0, 0, 0 end
    end
    if Rec.onFrame then Rec.onFrame(ms) end
  else
    Stats.Add(Rec.session, ms)
    if GO.Enabled("hitches") and not Rec.testing then
      local z = Rec.Zone(curZone or RefreshZone())
      z.ms = z.ms + ms
    end
    second.t, second.frames = second.t + ms, second.frames + 1
    if ms > second.worst then second.worst = ms end
    local limit = math.max(HITCH_FLOOR, typical * 2.5)
    if ms > limit and GO.Enabled("hitches") then Hitch(ms, delta) end
    -- A long hitch barely moves "typical"; a lasting drop in frame rate moves it within a few seconds.
    typical = typical + (math.min(ms, typical * 1.5) - typical) * 0.02
    if Rec.onFrame then Rec.onFrame(ms) end
    if second.t >= 1000 then
      if GO.Enabled("history") then CloseSecond() else second.t, second.frames, second.worst = 0, 0, 0 end
    end
  end
  if #loadedNow > 0 then
    for i = #loadedNow, 1, -1 do loadedNow[i] = nil end
  end
end

local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", GO.Guard("frame", function(_, elapsed) Rec.Frame(elapsed) end))

GO.On("ADDON_LOADED", function(name)
  addonCache = nil
  if name == ADDON or not GO.db then return end
  loadedNow[#loadedNow + 1] = name
  if not (GO.Enabled("record") and GO.Enabled("loads")) then return end
  GO.Keep(GO.db.loads, { when = date("%H:%M:%S"), what = "addon " .. name }, 100)
end)

GO.On("ZONE_CHANGED_NEW_AREA", RefreshZone)
GO.On("ZONE_CHANGED", RefreshZone)
GO.On("ZONE_CHANGED_INDOORS", RefreshZone)

GO.On("LOADING_SCREEN_ENABLED", function()
  loadingSince = GO.Clock()
  if GO.db then beforeLoad = SlowCounts() end
end)

GO.On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
  RefreshZone()
  Rec.Settle(isLogin and LocKey("login") or isReload and LocKey("reload") or LocKey("loading screen"))
end)

GO.On("LOADING_SCREEN_DISABLED", function()
  if loadingSince then
    screenSeconds = (GO.Clock() - loadingSince) / 1000
    Rec.Settle("loading screen")
  end
  if loadingSince and GO.db and GO.Enabled("record") and GO.Enabled("loads") then
    local s = (GO.Clock() - loadingSince) / 1000
    GO.Keep(GO.db.loads, { when = date("%H:%M:%S"), what = "loading screen", seconds = s }, 100)
  end
  -- A loading screen hides the pause that reading addon memory causes, so read it now.
  if GO.db and GO.Enabled("record") and GO.Enabled("memory") then Rec.ReadMemory() end
  loadingSince, skip = nil, 2 -- the next frames span the screen itself, whose length is saved
end)

-- Ignores the next few frames, after something this addon did that would distort them. Returns nothing.
function Rec.Skip() skip = 3 end

-- Burns time on purpose and records which following update the profiler reports it on, which tells hitch
-- attribution where to look. done(text) receives the result. Returns nothing.
function Rec.SelfTest(done)
  if not Rec.HasProfiler() then
    return done("Self test: the addon profiler is not available, so stutters cannot be blamed on addons here.")
  end
  local step, seen = 0, {}
  local f = CreateFrame("Frame")
  f:SetScript("OnUpdate", GO.Guard("selftest", function(_, elapsed)
    step = step + 1
    if step == 1 then
      skip = 4 -- keep the deliberate stall out of the records
      local stop = GO.Clock() + 80
      while GO.Clock() < stop do end
      return
    end
    seen[#seen + 1] = { ms = elapsed * 1000, mine = Rec.Metric("addon", "LastTime", ADDON) }
    if step < 4 then return end
    f:SetScript("OnUpdate", nil)
    local long, hit = nil, nil
    for i, s in ipairs(seen) do
      if not long and s.ms >= 70 then long = i end
      if not hit and s.mine >= 60 then hit = i end
    end
    local lines = { "Self test: 80 ms of deliberate work." }
    for i, s in ipairs(seen) do
      lines[#lines + 1] = ("  update %d: frame %.1f ms, profiler says this addon used %.1f ms"):format(i, s.ms, s.mine)
    end
    local offset = long and hit and hit - long
    if offset == 0 or offset == 1 then
      GO.db.offset = offset
      lines[#lines + 1] = "Result: PASS. Hitches are matched to addons " .. (offset == 0 and "on the same update." or "one update later.")
    else
      lines[#lines + 1] = "Result: FAIL. The profiler did not line up with the long frame; do not trust the addon names on hitches."
    end
    GO.db.selfTest = table.concat(lines, "\n")
    done(GO.db.selfTest)
  end))
end
