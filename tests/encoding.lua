-- C_EncodingUtil for the tests: real base64, deflate and CBOR, so the shipped preset strings work as fixtures.
local M = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function encodeBase64(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        for j = 3, 0, -1 do
            local d = math.floor(n / 64 ^ j) % 64
            out[#out + 1] = ALPHABET:sub(d + 1, d + 1)
        end
        if not c then out[#out] = "=" end
        if not b then out[#out - 1] = "=" end
    end
    return table.concat(out)
end

local function decodeBase64(s)
    if s:find("[^%w%+/=]") or #s % 4 ~= 0 then return nil end
    local out = {}
    for i = 1, #s, 4 do
        local n, pad = 0, 0
        for j = 0, 3 do
            local c = s:sub(i + j, i + j)
            if c == "=" then pad = pad + 1 end
            n = n * 64 + (c == "=" and 0 or ALPHABET:find(c, 1, true) - 1)
        end
        out[#out + 1] = string.char(math.floor(n / 65536), math.floor(n / 256) % 256, n % 256):sub(1, 3 - pad)
    end
    return table.concat(out)
end

local function head(major, n)
    if n < 24 then return string.char(major * 32 + n) end
    for code, size in ipairs({ 1, 2, 4, 8 }) do
        if n < 256 ^ size then
            local bytes = {}
            for i = size, 1, -1 do bytes[i] = string.char(n % 256); n = math.floor(n / 256) end
            return string.char(major * 32 + 23 + code) .. table.concat(bytes)
        end
    end
end

local function encode(v)
    local t = type(v)
    if v == nil then return "\246" end
    if t == "boolean" then return v and "\245" or "\244" end
    if t == "string" then return head(3, #v) .. v end
    if t == "number" then
        assert(v % 1 == 0, "test encoder: whole numbers only")
        return v >= 0 and head(0, v) or head(1, -1 - v)
    end
    local count, max, array = 0, 0, true
    for k in pairs(v) do
        count = count + 1
        if type(k) == "number" and k >= 1 and k % 1 == 0 then max = math.max(max, k) else array = false end
    end
    local out = {}
    if array and max <= count * 2 then
        for i = 1, max do out[i] = encode(v[i]) end
        return head(4, max) .. table.concat(out)
    end
    for k, x in pairs(v) do out[#out + 1] = encode(k) .. encode(x) end
    return head(5, count) .. table.concat(out)
end

local function decode(s)
    local pos = 1
    local function number(size)
        local n = 0
        for i = pos, pos + size - 1 do n = n * 256 + s:byte(i) end
        pos = pos + size
        return n
    end
    local function value()
        local byte = s:byte(pos)
        pos = pos + 1
        local major, n = math.floor(byte / 32), byte % 32
        if major == 7 then return ({ [20] = false, [21] = true })[n] end
        if n >= 24 then n = number(2 ^ (n - 24)) end
        if major == 0 then return n end
        if major == 1 then return -1 - n end
        if major <= 3 then
            pos = pos + n
            return s:sub(pos - n, pos - 1)
        end
        local t = {}
        for i = 1, n do
            if major == 4 then t[i] = value() else local k = value(); t[k] = value() end
        end
        return t
    end
    return value()
end

function M.install(LibDeflate)
    _G.Enum = _G.Enum or {}
    _G.Enum.CompressionMethod = { Deflate = 0 }
    _G.C_EncodingUtil = {
        EncodeBase64 = encodeBase64,
        DecodeBase64 = decodeBase64,
        CompressString = function(s) return (LibDeflate:CompressDeflate(s)) end,
        DecompressString = function(s) return (LibDeflate:DecompressDeflate(s)) end,
        SerializeCBOR = encode,
        DeserializeCBOR = decode,
    }
end

function M.blizzard(t)
    return "1|" .. encodeBase64(C_EncodingUtil.CompressString(encode(t)))
end

function M.table(str)
    return decode(C_EncodingUtil.DecompressString(decodeBase64(str:sub(3))))
end

return M
