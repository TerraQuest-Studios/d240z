-- Paint colors: finds the color of a dye and puts it on the car's textures

local S = core.get_translator("d240z")

local BODY_TEXTURE = "d240z_baseColor.png"
-- The part of the texture that only the painted panels use, in pixels
local AREA = {x = 24, y = 24, width = 8, height = 8}

local ITEM_TEXTURE = "d240z_inventory.png"
-- Only the painted panels of the item's texture, in white
local ITEM_MASK = "d240z_inventory_paint.png"

local ORIGINAL = "black"
local COLORS = {
    white = {S("White"), "#e4e4e0"},
    light_grey = {S("Light Grey"), "#b4b6ba"},
    grey = {S("Grey"), "#7c7e82"},
    dark_grey = {S("Dark Grey"), "#46484c"},
    red = {S("Red"), "#b81818"},
    orange = {S("Orange"), "#e0601a"},
    yellow = {S("Yellow"), "#e8b818"},
    lime = {S("Lime"), "#7cc820"},
    green = {S("Green"), "#3c9c28"},
    dark_green = {S("Dark Green"), "#1c4c28"},
    cyan = {S("Cyan"), "#189ca4"},
    light_blue = {S("Light Blue"), "#5ca4dc"},
    blue = {S("Blue"), "#1c48a8"},
    violet = {S("Violet"), "#5c2498"},
    magenta = {S("Magenta"), "#b8207c"},
    pink = {S("Pink"), "#e890a8"},
    brown = {S("Brown"), "#5c3418"},
}
-- Other names that games have for these colors
local ALIASES = {
    gray = "grey",
    dark_gray = "dark_grey",
    light_gray = "light_grey",
    silver = "light_grey",
    purple = "violet",
}

local paint = {}

-- Returns the name of the color, or nil if it is the original or unknown
function paint.normalize(name)
    return COLORS[name] and name or nil
end

-- Returns whether the item is a dye, and if the car can have its color, the name
-- of that. It is "black" for the original paint, which normalize turns into nil.
function paint.get_dye_color(item_name)
    if core.get_item_group(item_name, "dye") == 0 then
        return false
    end
    -- Dyes are called mod:color or mod:color_dye, depending on the game
    local name = item_name:gsub("^.*:", ""):gsub("_dye$", "")
    name = ALIASES[name] or name
    return true, (name == ORIGINAL or COLORS[name]) and name or nil
end

-- The functions below take a result of paint.normalize

function paint.get_description(name)
    return COLORS[name][1]
end

function paint.get_texture(name)
    if not name then
        return BODY_TEXTURE
    end
    return ("%s^[fill:%dx%d:%d,%d:%s"):format(BODY_TEXTURE,
        AREA.width, AREA.height, AREA.x, AREA.y, COLORS[name][2])
end

function paint.get_item_texture(name)
    return ("%s^(%s^[multiply:%s)"):format(ITEM_TEXTURE, ITEM_MASK, COLORS[name][2])
end

return paint
