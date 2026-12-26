-- WoW Tools Forever dark stone UI theme & widget primitives (shared by Lists.lua and History.lua).
local _, ns = ...
local D = ns._listsData
local MAGNIFIER, QUESTION_MARK = D.MAGNIFIER, D.QUESTION_MARK
local try, num, str, settings, coins, itemLink, searchRows =
    D.try, D.num, D.str, D.settings, D.coins, D.itemLink, D.searchRows

---------------------------------------------------------------------------------------------------
-- Look: modern dark stone theme matching the desktop app, shared with History.lua
---------------------------------------------------------------------------------------------------

local THEME = {
    bg            = { 0.055, 0.043, 0.031, 0.97 }, -- main window canvas (#0e0b08)
    bar           = { 0.086, 0.071, 0.051, 1.00 }, -- title bar and footer (#16120d)
    tabs          = { 0.067, 0.055, 0.039, 1.00 }, -- tab strip (#110e0a)
    noteBar       = { 0.078, 0.063, 0.047, 1.00 }, -- context note strip (#14100c)
    panel         = { 0.043, 0.035, 0.027, 0.98 }, -- inset list / chart surface (#0b0907)
    card          = { 0.098, 0.078, 0.057, 1.00 }, -- section header / item header (#19140f)
    input         = { 0.067, 0.055, 0.039, 1.00 }, -- search box (#110e0a)
    border        = { 0.360, 0.275, 0.157, 1.00 }, -- outer bronze frame (#5c4628)
    borderHi      = { 0.604, 0.471, 0.251, 1.00 }, -- warm gold hover edge (#9a7840)
    borderSubtle  = { 0.175, 0.141, 0.106, 1.00 }, -- inner panel border (#2d241b)
    outerShadow   = { 0.000, 0.000, 0.000, 0.95 }, -- crisp 1px outer black edge
    line          = { 0.184, 0.153, 0.118, 0.95 }, -- subtle horizontal divider (#2f271e)
    lineHi        = { 0.280, 0.225, 0.165, 0.95 }, -- tree branch & tab separator (#47392a)
    gold          = { 1.000, 0.820, 0.000, 1.00 }, -- accent gold (#ffd100)
    goldSoft      = { 0.830, 0.650, 0.230, 0.95 }, -- section accent bar (#d4a63b)
    text          = { 0.945, 0.918, 0.867, 1.00 }, -- primary light text (#f1eadd)
    muted         = { 0.659, 0.600, 0.541, 1.00 }, -- secondary warm grey (#a8998a)
    dim           = { 0.459, 0.412, 0.361, 1.00 }, -- tertiary hint text (#75695c)
    count         = { 0.788, 0.702, 0.549, 1.00 }, -- warm sand count (#c9b38c)
    stripe        = { 1.000, 0.960, 0.880, 0.030 }, -- alternating row stripe
    hover         = { 1.000, 0.850, 0.450, 0.090 }, -- row hover wash
    select        = { 1.000, 0.820, 0.000, 0.140 }, -- selected result row
    tabActive     = { 0.118, 0.094, 0.067, 1.00 }, -- active tab fill (#1e1811)
    tabHover      = { 0.098, 0.078, 0.055, 1.00 }, -- hovered tab fill
    primary       = { 0.431, 0.098, 0.082, 1.00 }, -- crimson action button (#6e1915)
    primaryHover  = { 0.549, 0.133, 0.106, 1.00 }, -- crimson hover (#8c221b)
    primaryBorder = { 0.604, 0.471, 0.251, 1.00 }, -- bronze-gold edge
    ghost         = { 0.125, 0.102, 0.075, 1.00 }, -- subtle dark button (#201a13)
    ghostHover    = { 0.180, 0.145, 0.102, 1.00 }, -- subtle dark button hover (#2e251a)
    ghostBorder   = { 0.290, 0.224, 0.133, 1.00 }, -- dark button edge (#4a3922)
    disabledBg    = { 0.102, 0.086, 0.071, 0.90 }, -- disabled button fill
    disabledEdge  = { 0.184, 0.153, 0.118, 0.90 }, -- disabled button edge
    disabledText  = { 0.420, 0.376, 0.333, 1.00 }, -- disabled button text
    closeHover    = { 0.560, 0.140, 0.120, 1.00 }, -- close button crimson hover
    track         = { 0.027, 0.022, 0.016, 0.95 }, -- scrollbar track
    thumb         = { 0.360, 0.275, 0.157, 0.85 }, -- scrollbar thumb
    thumbHover    = { 0.604, 0.471, 0.251, 0.95 }, -- scrollbar thumb hover
    iconFrame     = { 0.200, 0.160, 0.118, 1.00 }, -- default 1px icon frame
    weekReset     = { 1.000, 0.561, 0.439, 0.55 }, -- weekly reset line in the price chart (#ff8f70)
}

local function textWidth(widget, fs)
    local w = fs and num(try(fs.GetUnboundedStringWidth, fs))
    if w and w > 0 then return w end
    w = fs and num(try(fs.GetStringWidth, fs))
    if w and w > 0 then return w end
    return num(try(widget.GetTextWidth, widget))
end
local function hasAtlas(name)
    return C_Texture ~= nil and type(C_Texture.GetAtlasInfo) == "function" and try(C_Texture.GetAtlasInfo, name) ~= nil
end

local function colorTex(tex, c)
    tex:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
    return tex
end

local function solid(parent, layer, c, sublevel)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel)
    if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false) end
    if tex.SetTexelSnappingBias then tex:SetTexelSnappingBias(0) end
    return colorTex(tex, c)
end

-- Crisp 1px pixel-aligned border made of four edge textures, plus optional fill.
local function frameBox(parent, bg, border, inset)
    local box = {}
    inset = inset or 0
    if bg then
        box.bg = solid(parent, "BACKGROUND", bg, -6)
        box.bg:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
        box.bg:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
    end
    local edges = {}
    if border then
        local top = solid(parent, "BORDER", border, 2)
        top:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
        top:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -inset, -inset)
        top:SetHeight(1)
        local bottom = solid(parent, "BORDER", border, 2)
        bottom:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", inset, inset)
        bottom:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
        bottom:SetHeight(1)
        local left = solid(parent, "BORDER", border, 2)
        left:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset - 1)
        left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", inset, inset + 1)
        left:SetWidth(1)
        local right = solid(parent, "BORDER", border, 2)
        right:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -inset, -inset - 1)
        right:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset + 1)
        right:SetWidth(1)
        edges = { top, bottom, left, right }
    end
    box.edges = edges
    function box:setBorder(c)
        for _, edge in ipairs(self.edges) do colorTex(edge, c) end
    end
    function box:setBg(c)
        if self.bg then colorTex(self.bg, c) end
    end
    return box
end

-- The width a button needs for its label: 7 px on both sides, and icon plus gap in front of it. Two pixels are
-- spare because the client rounds glyph widths up and shortens a label that is a hair too long.
local function fitButton(btn, minWidth, fallback, iconSize)
    local text = math.ceil(textWidth(btn, btn.label) or fallback or 60)
    return math.max(minWidth, text + 14 + (iconSize and iconSize + 4 or 0) + 2)
end

local function divider(parent, pointA, xA, yA, pointB, xB, yB, c)
    local line = solid(parent, "BORDER", c or THEME.line, 1)
    line:SetPoint(pointA, parent, pointA, xA, yA)
    line:SetPoint(pointB, parent, pointB, xB, yB)
    line:SetHeight(1)
    return line
end

-- Modern flat button (kind = "primary" | "ghost") with clean hover and disabled states.
local function flatButton(parent, kind, opts)
    opts = opts or {}
    local isPrimary = kind == "primary"
    local bg = isPrimary and THEME.primary or THEME.ghost
    local bgHover = isPrimary and THEME.primaryHover or THEME.ghostHover
    local edge = isPrimary and THEME.primaryBorder or THEME.ghostBorder
    local edgeHover = THEME.borderHi
    local textCol = isPrimary and THEME.gold or THEME.text
    local textHover = THEME.gold

    local btn = CreateFrame("Button", nil, parent)
    try(btn.SetMotionScriptsWhileDisabled, btn, true) -- the tooltip of a disabled button says why it is
    btn.box = frameBox(btn, bg, edge)
    local font = opts.font or (isPrimary and "GameFontNormal" or "GameFontHighlightSmall")
    local label = btn:CreateFontString(nil, "OVERLAY", font)
    label:SetWordWrap(false)
    btn.label = label
    try(btn.SetFontString, btn, label)

    if opts.icon then
        local size = opts.iconSize or 11
        local ic = btn:CreateTexture(nil, "ARTWORK")
        ic:SetSize(size, size)
        ic:SetPoint("LEFT", btn, "LEFT", 7, 0)
        if hasAtlas(opts.icon) then
            ic:SetAtlas(opts.icon)
        else
            ic:SetTexture(opts.icon)
        end
        ic:SetVertexColor(0.88, 0.78, 0.56, 0.95)
        btn.icon = ic
        label:SetPoint("LEFT", ic, "RIGHT", 4, 0)
        label:SetPoint("RIGHT", btn, "RIGHT", -7, 0)
        label:SetJustifyH("CENTER")
    else
        label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    end

    local function paint()
        if not btn:IsEnabled() then
            btn.box:setBg(THEME.disabledBg)
            btn.box:setBorder(THEME.disabledEdge)
            label:SetTextColor(THEME.disabledText[1], THEME.disabledText[2], THEME.disabledText[3])
            if btn.icon then btn.icon:SetVertexColor(0.45, 0.40, 0.35, 0.6) end
        elseif btn.hovered then
            btn.box:setBg(bgHover)
            btn.box:setBorder(edgeHover)
            label:SetTextColor(textHover[1], textHover[2], textHover[3])
            if btn.icon then btn.icon:SetVertexColor(1, 0.85, 0.2, 1) end
        else
            btn.box:setBg(bg)
            btn.box:setBorder(edge)
            label:SetTextColor(textCol[1], textCol[2], textCol[3])
            if btn.icon then btn.icon:SetVertexColor(0.88, 0.78, 0.56, 0.95) end
        end
    end

    local baseSetEnabled = btn.SetEnabled
    function btn:SetEnabled(on)
        if baseSetEnabled then baseSetEnabled(self, on) end
        paint()
    end
    btn:SetScript("OnEnter", function(self)
        self.hovered = true
        paint()
        if self.onEnterExtra then self.onEnterExtra(self) end
    end)
    btn:SetScript("OnLeave", function(self)
        self.hovered = false
        paint()
        if self.onLeaveExtra then self.onLeaveExtra(self) end
    end)
    paint()
    return btn
end

-- Subtle row visuals: warm alternating stripe, hover wash, and gold selection bar + tint.
local function rowArt(line)
    line.stripe = solid(line, "BACKGROUND", THEME.stripe, -4)
    line.stripe:SetAllPoints()
    line.stripe:Hide()
    line.sel = solid(line, "BORDER", THEME.select, -2)
    line.sel:SetAllPoints()
    line.sel:Hide()
    line.selBar = solid(line, "OVERLAY", THEME.gold, 2)
    line.selBar:SetPoint("TOPLEFT", line, "TOPLEFT", 0, -1)
    line.selBar:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", 0, 1)
    line.selBar:SetWidth(2)
    line.selBar:Hide()
    line.hl = solid(line, "HIGHLIGHT", THEME.hover, 0)
    line.hl:SetAllPoints()
end

-- Clean cropped item icon with a sharp 1px frame: subtle dark bronze by default, quality color from
-- uncommon upward.
local function itemIcon(parent, size)
    local icon = parent:CreateTexture(nil, "ARTWORK", nil, 0)
    icon:SetSize(size, size)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local base = solid(parent, "BORDER", THEME.iconFrame, 0)
    base:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
    base:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
    local border = parent:CreateTexture(nil, "BORDER", nil, 1)
    border:SetColorTexture(1, 1, 1, 1)
    border:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
    border:Hide()
    icon.frame = base
    icon.border = border
    return icon
end

local function setIcon(icon, texture, quality)
    icon:SetTexture(texture or QUESTION_MARK)
    icon:Show()
    icon.frame:Show()
    local color = quality and quality >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if color then
        icon.border:SetVertexColor(color.r, color.g, color.b)
        icon.border:Show()
    else
        icon.border:Hide()
    end
end

local function hideIcon(icon)
    icon:Hide()
    icon.frame:Hide()
    icon.border:Hide()
end

-- Slim modern scrollbar without classic arrow buttons.
local function modernSlider(parent, width, onValueChanged)
    width = width or 8
    local slider = CreateFrame("Slider", nil, parent)
    slider:SetOrientation("VERTICAL")
    slider:SetWidth(width)
    slider:EnableMouse(true)
    slider.box = frameBox(slider, THEME.track, THEME.borderSubtle)
    local thumb = solid(slider, "ARTWORK", THEME.thumb, 1)
    thumb:SetSize(math.max(4, width - 2), 36)
    slider:SetThumbTexture(thumb)
    slider.thumb = thumb
    slider:SetMinMaxValues(0, 0)
    slider:SetValueStep(1)
    try(slider.SetObeyStepOnDrag, slider, true)
    slider:SetValue(0)
    slider:SetScript("OnEnter", function() colorTex(thumb, THEME.thumbHover) end)
    slider:SetScript("OnLeave", function() colorTex(thumb, THEME.thumb) end)
    slider:SetScript("OnValueChanged", function(self, value)
        if not self.quiet and onValueChanged then onValueChanged(value) end
    end)
    return slider
end

local function updateThumb(slider, visibleCount, totalCount)
    if not (slider and slider.thumb) then return end
    local h = num(try(slider.GetHeight, slider)) or 200
    if totalCount <= 0 or visibleCount >= totalCount then return end
    local thumbH = math.floor(math.max(24, math.min(h - 6, h * visibleCount / totalCount)))
    slider.thumb:SetHeight(thumbH)
end

local function playTabSound()
    if type(PlaySound) == "function" and type(SOUNDKIT) == "table" and SOUNDKIT.IG_CHARACTER_INFO_TAB then
        pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB)
    end
end

-- What History.lua (the price history tab) shares with this file.
ns.util = {
    try = try, num = num, str = str, lower = D.lower, coins = coins, settings = settings, itemLink = itemLink,
    searchRows = searchRows, QUESTION_MARK = QUESTION_MARK, MAGNIFIER = MAGNIFIER,
    THEME = THEME, hasAtlas = hasAtlas, solid = solid, colorTex = colorTex, frameBox = frameBox,
    flatButton = flatButton, fitButton = fitButton, textWidth = textWidth, rowArt = rowArt, itemIcon = itemIcon, setIcon = setIcon,
    modernSlider = modernSlider, updateThumb = updateThumb,
    divider = divider, hideIcon = hideIcon, playTabSound = playTabSound,
}

