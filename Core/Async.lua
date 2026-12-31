-- Long jobs (building the search index) split across frames so the game never hitches.
-- A job only starts from something the player did (opening the window, a page), and stops when it is done:
-- the next slice is asked for with C_Timer.After(0) while work is left, never on a repeating timer.
local _, ns = ...

local A = {}
ns.Async = A

local BUDGET_MS = 8          -- work per frame, all jobs together
local jobs = {}              -- in start order: { key, co, done = {fn...} }
local byKey = {}
local scheduled = false
local deadline = 0
local now = debugprofilestop

-- Inside a job: call often. Yields when this frame's budget is used up.
function A.Check()
  if now() > deadline then coroutine.yield() end
end

local tick
local function schedule()
  if scheduled then return end
  scheduled = true
  C_Timer.After(0, tick)
end

tick = function()
  scheduled = false
  deadline = now() + BUDGET_MS
  local i = 1
  while i <= #jobs do
    local job = jobs[i]
    local ok, err = coroutine.resume(job.co)
    if not ok then
      table.remove(jobs, i)
      byKey[job.key] = nil
      ns.Error(err, job.key)
    elseif coroutine.status(job.co) == "dead" then
      table.remove(jobs, i)
      byKey[job.key] = nil
      for k = 1, #job.done do
        local okCb, errCb = pcall(job.done[k])
        if not okCb then ns.Error(errCb, job.key) end
      end
    else
      i = i + 1
    end
    if now() > deadline then break end
  end
  if #jobs > 0 then schedule() end
end

-- Start fn as job `key` (once: a second Start with the same key only adds onDone). onDone runs when it ends.
function A.Start(key, fn, onDone)
  local job = byKey[key]
  if not job then
    job = { key = key, co = coroutine.create(fn), done = {} }
    byKey[key] = job
    jobs[#jobs + 1] = job
    schedule()
  end
  if onDone then job.done[#job.done + 1] = onDone end
end

function A.Running(key) return byKey[key] ~= nil end
