local fs = require("@lune/fs")
local model = require("./StudioModel")
local output = "Iceylands/Iceylands.rbxm"
if not fs.isDir("Iceylands") then
    fs.writeDir("Iceylands")
end
fs.writeFile(output, model.bytes)
print("Verified", model.count, "modules in", output)
