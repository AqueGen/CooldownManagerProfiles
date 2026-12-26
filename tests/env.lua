package.path = "./tests/?.lua;" .. package.path
local encoding = require("encoding")
local M = { encoding = encoding }

function M.load(ns, ...)
    for _, file in ipairs({ ... }) do
        assert(loadfile(file))("CooldownManagerProfiles", ns)
    end
    return ns
end

function M.libs()
    _G.strmatch = string.match
    if not _G.LibStub then
        dofile("Libs/LibStub/LibStub.lua")
        dofile("Libs/LibDeflate/LibDeflate.lua")
    end
    local lib = LibStub:GetLibrary("LibDeflate")
    encoding.install(lib)
    return lib
end

return M
