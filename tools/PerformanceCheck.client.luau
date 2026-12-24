-- Read-only Studio client sampler. Run once in a test place with the toggle wired up.
-- Keep camera, scene, window size and FPS limit unchanged. Use Output for the prompts.
local Stats = game:GetService("Stats")
local RunService = game:GetService("RunService")
assert(RunService:IsClient(), "Use a client LocalScript in a playtest")

local function findUI()
    local playerGui = game:GetService("Players").LocalPlayer:FindFirstChild("PlayerGui")
    local gui = playerGui and playerGui:FindFirstChild("IceylandsGui")
    if gui then return gui end
    local ok, other = pcall(function() return game:GetService("CoreGui"):FindFirstChild("IceylandsGui") end)
    return ok and other or nil
end

local gui
local deadline = os.clock() + 15
repeat
    gui = findUI()
    if gui and gui:GetAttribute("LowDetailActive") ~= nil then break end
    task.wait(0.25)
until os.clock() >= deadline
assert(gui and gui:GetAttribute("LowDetailActive") ~= nil,
    "No compatible Iceylands UI found. Start the updated UI before measuring.")

local function median(samples)
    if #samples == 0 then return nil end
    table.sort(samples)
    local i = math.floor((#samples + 1) / 2)
    if #samples % 2 == 0 then return (samples[i] + samples[i+1]) / 2 end
    return samples[i]
end

local function record(samples, read)
    local ok, x = pcall(read)
    if ok and type(x) == "number" and x > 0 and x < math.huge then
        samples[#samples + 1] = x
    end
end

local function measure(label, expected)
    local function matches()
        local overlay = gui:FindFirstChild("LowDetailBackdrop")
        return gui.Parent ~= nil and gui.Enabled and gui:GetAttribute("LowDetailActive") == expected
            and overlay and overlay.Visible == expected
    end
    print("[Performance] Set low detail " .. label .. " now. Sampling starts in 8 seconds.")
    task.wait(8)
    assert(matches(), "Skipped invalid measurement. Switch low detail " .. label .. " before sampling.")
    local changed = false
    local monitor = gui:GetAttributeChangedSignal("LowDetailActive"):Connect(function() changed = true end)
    print("[Performance] Sampling " .. label .. " for 15 seconds. Keep the scene still.")
    local cpu, gpu, ram = {}, {}, {}
    local frames = 0
    local connection = RunService.PreRender:Connect(function() frames += 1 end)
    local start = os.clock()
    repeat
        task.wait(0.25)
        if changed or not matches() then changed = true break end
        record(cpu, function() return Stats.RenderCPUFrameTime end)
        record(gpu, function() return Stats.RenderGPUFrameTime end)
        record(ram, function() return Stats:GetTotalMemoryUsageMb() end)
    until os.clock() - start >= 15
    local elapsed = os.clock() - start
    connection:Disconnect()
    monitor:Disconnect()
    assert(not changed, "Low detail changed mid-sample. Discarding the run.")
    return { cpu = median(cpu), gpu = median(gpu), ram = median(ram), fps = frames / elapsed }
end

local function relative(value, base)
    if not value or not base then return "n/a" end
    return ("%+.1f%%"):format(100 * (value / base - 1))
end

local before = measure("OFF", false)
local enabled = measure("ON", true)
local after = measure("OFF again", false)
print("[Performance] Render times are relative to the first OFF sample. Negative means less time per frame.")
for i, row in ipairs({before, enabled, after}) do
    print(("[Performance] %s | %.1f FPS | CPU render %s | GPU render %s | RAM %s"):format(
        ({"OFF", "ON", "OFF again"})[i], row.fps, relative(row.cpu, before.cpu),
        relative(row.gpu, before.gpu), row.ram and ("%.1f MB"):format(row.ram) or "n/a"))
end
