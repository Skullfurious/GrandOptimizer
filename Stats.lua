local _, GO = ...

-- Frame time statistics. No client calls, so everything here can be checked offline.
local Stats = {}
GO.Stats = Stats

local TOP_BIN = 500 -- ms; longer frames share the last bin

-- A new frame time histogram with 1 ms bins. Returns a table.
function Stats.New()
  return { n = 0, sum = 0, max = 0, bins = {} }
end

-- Adds one frame of ms milliseconds to histogram h. Returns nothing.
function Stats.Add(h, ms)
  h.n, h.sum = h.n + 1, h.sum + ms
  if ms > h.max then h.max = ms end
  local i = math.floor(ms) + 1
  if i > TOP_BIN then i = TOP_BIN end
  h.bins[i] = (h.bins[i] or 0) + 1
end

-- The frame time that fraction p (0 to 1) of frames do not exceed, to within 1 ms. Returns ms, or 0 with no frames.
function Stats.Percentile(h, p)
  if h.n == 0 then return 0 end
  local need, seen = p * h.n, 0
  for i = 1, TOP_BIN do
    seen = seen + (h.bins[i] or 0)
    if seen >= need then return math.min(i, h.max) end
  end
  return h.max
end

-- Average FPS, "1% low" FPS (from the 99th percentile frame) and "0.1% low" FPS. Returns three numbers.
function Stats.Summary(h)
  if h.n == 0 or h.sum <= 0 then return 0, 0, 0 end
  local p99, p999 = Stats.Percentile(h, 0.99), Stats.Percentile(h, 0.999)
  return 1000 * h.n / h.sum, p99 > 0 and 1000 / p99 or 0, p999 > 0 and 1000 / p999 or 0
end

-- Reduces values to at most count points, keeping the largest (or smallest, when low is set) of each group
-- so that spikes survive. Returns the new list and, for each entry, its position in values.
function Stats.Shrink(values, count, low)
  local n = #values
  local out, at = {}, {}
  if n <= count then
    for i = 1, n do at[i] = i end
    return values, at
  end
  for i = 1, count do
    local first = math.floor((i - 1) * n / count) + 1
    local last = math.floor(i * n / count)
    local best, where = values[first], first
    for j = first + 1, last do
      if (low and values[j] < best) or (not low and values[j] > best) then best, where = values[j], j end
    end
    out[i], at[i] = best, where
  end
  return out, at
end

-- The middle value of a list (the list is not changed). Returns a number, or 0 for an empty list.
function Stats.Median(values)
  if #values == 0 then return 0 end
  local copy = {}
  for i = 1, #values do copy[i] = values[i] end
  table.sort(copy)
  return copy[math.floor((#copy + 1) / 2)]
end
