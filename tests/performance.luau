local fs = require("@lune/fs")
local luau = require("@lune/luau")
local source = fs.readFile("tools/PerformanceCheck.client.luau")
local function run(scenario)
    local now, render, monitor, lines = 0, nil, nil, {}
    local function on() return scenario ~= "missed" and now > 23 and now <= 46 end
    local gui = {
        Parent = true, Enabled = true,
        GetAttribute = function() return on() end,
        FindFirstChild = function() return { Visible = on() } end,
        GetAttributeChangedSignal = function()
            return { Connect = function(_, fn)
                monitor = fn
                return { Disconnect = function() monitor = nil end }
            end }
        end,
    }
    local playerGui = { FindFirstChild = function() return gui end }
    local services = {
        Players = { LocalPlayer = { FindFirstChild = function() return playerGui end } },
        Stats = { RenderCPUFrameTime = 2, RenderGPUFrameTime = 3, GetTotalMemoryUsageMb = function() return 123 end },
        RunService = { IsClient = function() return true end, PreRender = { Connect = function(_, fn)
            render = fn
            return { Disconnect = function() render = nil end }
        end } },
    }
    local sampler = luau.load(source, { environment = {
        game = { GetService = function(_, key) return services[key] end },
        os = { clock = function() return now end },
        print = function(line) table.insert(lines, line) end,
        task = { wait = function(dt)
            now += dt
            if scenario == "interrupted" and now == 35 then monitor() end
            services.Stats.RenderGPUFrameTime = on() and 1.5 or 3
            if render then for _ = 1, 15 do render() end end
        end },
    } })
    local ok, err = pcall(sampler)
    assert(not monitor and not render)
    if scenario == "good" then
        assert(ok and now == 69 and lines[#lines-1]:find("GPU render -50.0%", 1, true))
    else
        assert(not ok and tostring(err):find(scenario == "missed" and "Skipped invalid" or "changed mid", 1, true))
    end
end
run("good")
run("missed")
run("interrupted")
print("Measurement timing, verified OFF/ON/OFF, missed switches and interrupted samples passed")
