local _, GO = ...

-- Three repeatable tests with relative scores. The scales are arbitrary: a score only means something next to
-- another score from the same test (and, for the scene test, the same spot and camera).
local Stats, Rec = GO.Stats, GO.Rec
local L, LocKey = GO.L, GO.LocKey
local Bench = {}
GO.Bench = Bench

local CPU_SCALE, DRAW_SCALE = 5000, 10000
local CPU_CHUNKS, DRAW_SECONDS, SCENE_SECONDS, WARMUP = 120, 12, 30, 2
local SQUARES = 2000
local SETTINGS = { "RenderScale", "graphicsQuality", "graphicsShadowQuality", "graphicsViewDistance",
  "graphicsEnvironmentDetail", "graphicsLiquidDetail", "graphicsParticleDensity", "vsync", "maxFPS", "useMaxFPS" }

local driver = CreateFrame("Frame")
local active

-- The value of a console variable as the client gives it, or nil when it cannot be read.
local function ReadCVar(name)
  local get = (C_CVar and C_CVar.GetCVar) or GetCVar
  local ok, v = pcall(get, name)
  if ok then return v end
end

-- Sets a console variable; a name this client refuses is left alone. Returns nothing.
local function WriteCVar(name, value)
  pcall((C_CVar and C_CVar.SetCVar) or SetCVar, name, value)
end

-- Graphics settings that affect results. Returns a table of name to value; names this client lacks are absent.
function Bench.Settings()
  local out = {}
  for _, name in ipairs(SETTINGS) do
    local v = ReadCVar(name)
    if v ~= nil then out[name] = tostring(v) end
  end
  return out
end

-- The hardware and system details the game lets an addon read. The processor model and amount of RAM are
-- not among them. Returns a list of { label, value }, the label an English key; anything the client will not give is left out.
function Bench.Hardware()
  local out = {}
  local function add(label, get)
    local ok, v = pcall(get)
    if ok and type(v) == "string" and v ~= "" then out[#out + 1] = { label, v } end
  end
  add(LocKey("Graphics card"), function()
    -- The list can repeat a card as "name [1]", "name [2]" and includes graphics built into the processor.
    local cards, builtIn, seen = {}, {}, {}
    local chosen = tostring(ReadCVar("gxAdapter") or ""):gsub("%s*%[%d+%]$", "")
    for _, a in ipairs(C_VideoOptions.GetGxAdapterInfo()) do
      local name = a.name:gsub("%s*%[%d+%]$", "")
      if name == chosen then return name end
      if not seen[name] then
        seen[name] = true
        local list = (a.isLowPower or name:find("Graphics$")) and builtIn or cards
        list[#list + 1] = name
      end
    end
    return table.concat(#cards > 0 and cards or builtIn, " / ")
  end)
  add(LocKey("Graphics API"), function() return GetCurrentGraphicsAPI() end)
  add(LocKey("Screen"), function()
    local w, h = GetPhysicalScreenSize()
    return w .. "x" .. h
  end)
  add(LocKey("System"), function()
    local os = IsMacClient and IsMacClient() and "macOS" or IsWindowsClient and IsWindowsClient() and "Windows"
      or IsLinuxClient and IsLinuxClient() and "Linux"
    if not os then return nil end
    return os .. ((Is64BitClient and Is64BitClient()) and ", 64-bit" or "")
  end)
  return out
end

-- The fixed Lua workload: table writes, arithmetic, string building and sorting. Returns a checksum.
function Bench.Work()
  local t, sum = {}, 0
  for i = 1, 3000 do
    t[i] = (i * 7919) % 10007
    sum = sum + math.sqrt(t[i]) + math.sin(i)
  end
  table.sort(t)
  local parts = {}
  for i = 1, 300 do parts[i] = tostring(t[i * 10]) end
  return sum + #table.concat(parts, ",")
end

local CAPS = { "vsync", "useMaxFPS" }
local FRIEND_PLATES = { "nameplateShowFriends", "nameplateShowFriendlyPlayers" } -- clients use one or the other
local COUNT_WAIT = 1 -- s for nameplates to appear before they are counted

-- Changes a console variable for the length of a test. The old value is saved first, so it can be put back
-- even after a crash. Returns nothing.
local function Change(name, value)
  local v = ReadCVar(name)
  if v == nil or tostring(v) == value then return end
  GO.db.restore = GO.db.restore or {}
  if GO.db.restore[name] == nil then GO.db.restore[name] = tostring(v) end
  WriteCVar(name, value)
end

-- True when players around the character can be counted: not in instances, where nameplates are protected.
local function CanCount()
  if not (C_NamePlate and C_NamePlate.GetNamePlates and UnitIsPlayer) then return false end
  return not (IsInInstance and IsInInstance())
end

-- Other players with a nameplate on screen. Returns a number, or nil when the client will not say.
local function CountPlayers()
  local ok, n = pcall(function()
    local count = 0
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
      local unit = plate.namePlateUnitToken
      if unit then
        local player, me = UnitIsPlayer(unit), UnitIsUnit(unit, "player")
        if not (issecretvalue and (issecretvalue(player) or issecretvalue(me))) and player and not me then
          count = count + 1
        end
      end
    end
    return count
  end)
  if ok then return n end
end

-- Turns off vsync and the frame rate cap so a test is not held at them. Returns nothing.
local function Uncap()
  for _, name in ipairs(CAPS) do Change(name, "0") end
end

-- Puts back the settings Uncap changed. Waits for combat to end. Returns nothing.
function Bench.Restore()
  if not (GO.db and GO.db.restore) or InCombatLockdown() then return end
  for name, v in pairs(GO.db.restore) do WriteCVar(name, v) end
  GO.db.restore = nil
end

GO.On("PLAYER_LOGIN", function() Bench.Restore() end)
GO.On("PLAYER_LOGOUT", function() Bench.Restore() end)
GO.On("PLAYER_REGEN_ENABLED", function() if not active then Bench.Restore() end end)

-- True when the character is moving (false when the client will not say).
local function Moving()
  if not GetUnitSpeed then return false end
  local ok, speed = pcall(GetUnitSpeed, "player")
  return ok and GO.Number(speed) and speed > 0
end

-- Ends the running test, stores result (when given) and tells the caller. reason is an English key. Returns nothing.
local function Finish(result, reason)
  local run = active
  if not run then return end
  active = nil
  driver:SetScript("OnUpdate", nil)
  Rec.onFrame, Rec.paused, Rec.stress = nil, false, false
  Rec.Skip()
  if run.stage then run.stage:Hide() end
  if result then
    result.when, result.test, result.settings = date("%Y-%m-%d %H:%M"), run.test, Bench.Settings()
    result.players = run.players
    result.zone = GetZoneText and GetZoneText() or "?"
    result.spot = GetSubZoneText and GetSubZoneText() or ""
    local w, h = 0, 0
    if GetPhysicalScreenSize then w, h = GetPhysicalScreenSize() end
    result.screen = w .. "x" .. h
    result.addons = #Rec.Addons()
    local parts = {}
    for _, item in ipairs(Bench.Hardware()) do parts[#parts + 1] = item[2] end
    result.hardware = table.concat(parts, ", ")
    GO.Keep(GO.db.runs, result, 30)
  end
  Bench.Restore() -- after the result has recorded the settings it ran with
  run.done(result, reason)
end

-- A scored result from a histogram of frame times. Returns a table.
local function FromHistogram(h)
  local avg, low1, low01 = Stats.Summary(h)
  return { fps = avg, low1 = low1, low01 = low01, worst = h.max, frames = h.n }
end

-- The 2,000 moving squares of the drawing test. Returns the frame and a step(t) function.
local function Stage()
  local stage = Bench.stage
  if not stage then
    stage = CreateFrame("Frame", nil, UIParent)
    stage:SetSize(600, 400)
    stage:SetPoint("CENTER")
    stage:SetFrameStrata("BACKGROUND")
    stage.squares = {}
    for i = 1, SQUARES do
      local s = stage:CreateTexture(nil, "ARTWORK")
      s:SetSize(24, 24)
      s:SetColorTexture((i % 7) / 7, (i % 11) / 11, (i % 13) / 13, 0.35)
      stage.squares[i] = s
    end
    Bench.stage = stage
  end
  stage:Show()
  return stage, function(t)
    for i = 1, SQUARES do
      local a = t + i * 0.137
      stage.squares[i]:SetPoint("CENTER", stage, "CENTER", math.cos(a) * (i % 300), math.sin(a * 1.3) * (i % 200))
    end
  end
end

-- Runs the test held in active. Returns true.
local function Measure()
  local test = active.test
  if test == "cpu" then
    local chunks = {}
    Rec.paused = true -- the workload's own frames must not count as stutters
    driver:SetScript("OnUpdate", GO.Guard("cpu test", function()
      if InCombatLockdown() then return Finish(nil, LocKey("stopped: combat")) end
      local t0 = GO.Clock()
      Bench.Work()
      chunks[#chunks + 1] = GO.Clock() - t0
      if #chunks >= CPU_CHUNKS then
        local median = Stats.Median(chunks)
        Finish({ score = math.floor(CPU_SCALE / math.max(median, 0.001) + 0.5), chunk = median })
      end
    end))
    return true
  end
  local seconds = test == "draw" and DRAW_SECONDS or SCENE_SECONDS
  local h, step = Stats.New(), nil
  Uncap()
  if test == "draw" then
    active.stage, step = Stage()
    Rec.stress = true
  end
  Rec.onFrame = function(ms)
    if active and active.time > WARMUP then
      Stats.Add(h, ms)
      active.trace = active.trace or {}
      active.trace[#active.trace + 1] = ms
    end
  end
  driver:SetScript("OnUpdate", GO.Guard(test .. " test", function(_, elapsed)
    if InCombatLockdown() then return Finish(nil, LocKey("stopped: combat")) end
    active.time = active.time + elapsed
    if step then step(active.time) end
    if test == "scene" and Moving() then active.moved = true end
    if active.time >= seconds + WARMUP then
      local result = FromHistogram(h)
      if h.n == 0 then return Finish(nil, LocKey("no frames recorded")) end
      result.score = math.floor(test == "draw" and DRAW_SCALE * h.n / h.sum + 0.5 or result.fps * 10 + 0.5)
      local times, t = {}, 0
      for i, ms in ipairs(active.trace) do
        t = t + ms / 1000
        times[i] = t
      end
      Bench.lastTrace, Bench.lastTimes = active.trace, times
      result.moved = active.moved
      Finish(result)
    end
  end))
  return true
end

-- Starts test "cpu", "draw" or "scene"; done(result, reason) is called once at the end. The drawing and scene
-- tests first show friendly nameplates for a moment to count the players around.
-- Returns true, or false with a reason (an English key, as every reason here).
function Bench.Start(test, done)
  if active then return false, LocKey("a test is already running") end
  if not GO.db then return false, "settings are not loaded yet" end
  if InCombatLockdown() then return false, LocKey("not available in combat") end
  if test ~= "cpu" and test ~= "draw" and test ~= "scene" then return false, "unknown test" end
  active = { test = test, done = done, time = 0 }
  if test == "cpu" or not CanCount() then return Measure() end
  for _, name in ipairs(FRIEND_PLATES) do Change(name, "1") end
  Rec.paused = true -- nameplates appearing must not count as a stutter
  local waited = 0
  driver:SetScript("OnUpdate", GO.Guard("player count", function(_, elapsed)
    if InCombatLockdown() then return Finish(nil, LocKey("stopped: combat")) end
    waited = waited + elapsed
    if waited < COUNT_WAIT then return end
    active.players = CountPlayers()
    Bench.Restore() -- nameplates off again before anything is measured
    Rec.paused = false
    Rec.Skip()
    Measure()
  end))
  return true
end

local ALL = { { "cpu", LocKey("processor (Lua)") }, { "draw", LocKey("UI drawing") }, { "scene", LocKey("the scene") } }

-- Runs all three tests in turn. progress(text) is told what is running; done(reason) is called once, with a
-- reason when the run ended early. Returns true, or false with a reason.
function Bench.RunAll(progress, done)
  local function step(i)
    local test = ALL[i]
    if not test then return done() end
    local ok, reason = Bench.Start(test[1], function(result, why)
      if not result then return done(why) end
      step(i + 1)
    end)
    if not ok then
      if i == 1 then return false, reason end
      return done(reason)
    end
    progress(L["Test %d of %d: %s. Stand still and leave the camera alone."]:format(i, #ALL, L[test[2]]))
    return true
  end
  return step(1)
end

-- The newest saved result of a test, or nil.
function Bench.Last(test)
  for i = #GO.db.runs, 1, -1 do
    if GO.db.runs[i].test == test then return GO.db.runs[i] end
  end
end

-- The newest earlier run that run can fairly be set against: same test and, except for the processor test,
-- same place. Runs where the character moved are passed over. Returns it, or nil.
function Bench.Previous(run)
  local before = false
  for i = #GO.db.runs, 1, -1 do
    local r = GO.db.runs[i]
    if r == run then
      before = true
    elseif before and r.test == run.test and not r.moved
      and (run.test == "cpu" or (r.zone == run.zone and r.spot == run.spot)) then
      return r
    end
  end
end

-- Stops a running test without saving. Returns nothing.
function Bench.Stop() Finish(nil, LocKey("stopped")) end
