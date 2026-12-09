-- Sizes for every ARIS window, taken from the fonts the player has chosen.
--
-- The font size option (1x to 4x, or Auto, which picks one from the screen height) loads
-- larger fonts. ARIS windows measure their text with these functions and build every other
-- size from the font heights, so they grow with the fonts and with longer translations.
-- Used by the RV Dashboard, the Room Manager, the Vehicle Manager, Custom Link and the
-- confirmation dialogs. Client only: servers draw no windows.

require "ARIS_Shared"

ARIS.ClientUI = ARIS.ClientUI or {}

-- UIFont.Small's height at the smallest font size (1x); the font scale is measured against it
ARIS.ClientUI.baseFontHeight = 16

-- How much larger the fonts are than at the smallest size: 1 there, about 2.2 at 4x.
-- Measured, so Auto and other languages' fonts are covered too.
function ARIS.ClientUI.getFontScale()
    return getTextManager():getFontHeight(UIFont.Small) / ARIS.ClientUI.baseFontHeight
end

-- A size with no text of its own (a border, a bar, an icon), given as it is at the
-- smallest font size
function ARIS.ClientUI.scale(size)
    return math.floor(size * ARIS.ClientUI.getFontScale() + 0.5)
end

function ARIS.ClientUI.getFontHeight(font)
    return getTextManager():getFontHeight(font)
end

function ARIS.ClientUI.measure(font, text)
    return getTextManager():MeasureStringX(font, text)
end

-- Width of the widest of several texts
function ARIS.ClientUI.measureWidest(font, texts)
    local widest = 0
    for _, text in ipairs(texts) do
        widest = math.max(widest, ARIS.ClientUI.measure(font, text))
    end
    return widest
end

-- Buttons: vanilla's setWidthToTitle makes a button as wide as its title plus 10, and
-- at least the minimum it is given. Windows size their buttons with buttonMinWidth and
-- plan their rows with buttonWidth, so a button always gets the space planned for it.
ARIS.ClientUI.buttonMinWidth = 80
function ARIS.ClientUI.buttonWidth(text, font)
    return math.max(ARIS.ClientUI.measure(font or UIFont.Small, text) + 10, ARIS.ClientUI.buttonMinWidth)
end

-- Longest start of text that fits in maxWidth, ending in "..." when cut
function ARIS.ClientUI.fitText(font, text, maxWidth)
    if ARIS.ClientUI.measure(font, text) <= maxWidth then return text end
    local lo, hi = 0, #text
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2)
        if ARIS.ClientUI.measure(font, text:sub(1, mid) .. "...") <= maxWidth then
            lo = mid
        else
            hi = mid - 1
        end
    end
    return text:sub(1, lo) .. "..."
end

-- Splits text into lines no wider than maxWidth, at most maxLines of them; whatever
-- doesn't fit on the last line is cut with "..."
function ARIS.ClientUI.wrapText(font, text, maxWidth, maxLines)
    local lines, line = {}, ""
    for word in text:gmatch("%S+") do
        local candidate = line == "" and word or (line .. " " .. word)
        if line == "" or ARIS.ClientUI.measure(font, candidate) <= maxWidth then
            line = candidate
        else
            table.insert(lines, line)
            line = word
        end
    end
    if line ~= "" then table.insert(lines, line) end
    if #lines > maxLines then
        lines[maxLines] = table.concat(lines, " ", maxLines)
        for i = #lines, maxLines + 1, -1 do table.remove(lines, i) end
    end
    for i, l in ipairs(lines) do
        lines[i] = ARIS.ClientUI.fitText(font, l, maxWidth)
    end
    return lines
end

-- The sizes windows build on: font heights, padding, list row, control and title bar
-- heights
function ARIS.ClientUI.getMetrics()
    local m = {}
    m.fontS = ARIS.ClientUI.getFontHeight(UIFont.Small)
    m.fontM = ARIS.ClientUI.getFontHeight(UIFont.Medium)
    m.fontL = ARIS.ClientUI.getFontHeight(UIFont.Large)
    m.pad = math.max(6, math.floor(m.fontS * 0.7))
    m.rowH = m.fontS + math.max(6, math.floor(m.fontS * 0.6))
    m.ctrlH = m.fontS + 8
    m.titleH = math.max(16, m.fontS + 1)
    return m
end

function ARIS.ClientUI.getScreenSize()
    return getCore():getScreenWidth(), getCore():getScreenHeight()
end

-- Top-left corner that centres a window of this size on the screen
function ARIS.ClientUI.centerOnScreen(width, height)
    local screenW, screenH = ARIS.ClientUI.getScreenSize()
    return math.floor((screenW - width) / 2), math.floor((screenH - height) / 2)
end

-- Moves a window's top-left corner so all of it is on the screen, when it fits
function ARIS.ClientUI.clampToScreen(x, y, width, height)
    local screenW, screenH = ARIS.ClientUI.getScreenSize()
    return math.max(0, math.min(x, screenW - width)), math.max(0, math.min(y, screenH - height))
end

-- The old name, kept for code that already uses it
function ARIS.getUIFontScale()
    return ARIS.ClientUI.getFontScale()
end
