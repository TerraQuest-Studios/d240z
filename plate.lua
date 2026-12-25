-- License plates: checks the text and draws it onto the plate's texture

local BASE_TEXTURE = "d240z_material_4_baseColor.png"
local MAX_LENGTH = 7
-- The part of the texture the text goes on, in pixels
local AREA = {x = 8, y = 53, width = 39, height = 9}
local AREA_COLOR = "#d4d7dd"

-- d240z_plate_font.png has these characters side by side in cells of 5x7 pixels.
-- They are upside down because the plate is upside down in its texture.
local GLYPHS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"
local GLYPH_WIDTH = 4
local GLYPH_WIDTHS = { -- of those that differ
    I = 3, M = 5, T = 3, W = 5, Y = 3, ["1"] = 3, ["-"] = 3, [" "] = 2,
}

local plate = {MAX_LENGTH = MAX_LENGTH}

local function get_width(text)
    local width = #text - 1 -- gaps between the characters
    for char in text:gmatch(".") do
        width = width + (GLYPH_WIDTHS[char] or GLYPH_WIDTH)
    end
    return width
end

-- Returns the text as it goes on the plate, or nil and "characters" or "length"
-- if it can not be used. The result is safe to use in a texture string.
function plate.normalize(text)
    text = text:trim():upper()
    if not text:find("^[A-Z0-9 %-]+$") then
        return nil, "characters"
    elseif #text > MAX_LENGTH or get_width(text) > AREA.width then
        return nil, "length"
    end
    return text
end

-- text: a result of plate.normalize, or nil for the original plate
function plate.get_texture(text)
    if not text then
        return BASE_TEXTURE
    end
    local parts = {("%s^[fill:%dx%d:%d,%d:%s^[combine:64x64"):format(BASE_TEXTURE,
        AREA.width, AREA.height, AREA.x, AREA.y, AREA_COLOR)}
    local x = AREA.x + math.floor((AREA.width - get_width(text)) / 2)
    for char in text:gmatch(".") do
        local index = GLYPHS:find(char, 1, true)
        if index then -- not a space
            parts[#parts + 1] = (":%d,%d=d240z_plate_font.png\\^[sheet\\:%dx1\\:%d,0")
                :format(x, AREA.y + 1, #GLYPHS, index - 1)
        end
        x = x + (GLYPH_WIDTHS[char] or GLYPH_WIDTH) + 1
    end
    return table.concat(parts)
end

return plate
