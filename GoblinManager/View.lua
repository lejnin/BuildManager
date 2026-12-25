Global("GMView", {})

local ui, ws = GMView, userMods.ToWString
local templates = common.GetAddonRelatedWidgetGroup("GoblinManager")
local marks = common.GetAddonRelatedTextureGroup("GoblinSelection")
local equippedMark, replaceMark = marks:GetTexture("Equipped"), marks:GetTexture("Replace")
local panel = mainForm:CreateChildByDesc(templates:GetWidget("Window"))
panel:SetName("GMWindow")
panel:Show(false)
local buttons, tips = {}, {}
local function widget(kind, name, x, y, w, h)
    local obj = panel:CreateChildByDesc(templates:GetWidget(kind))
    obj:SetName(name)
    obj:SetPlacementPlain({posX=x, posY=y, sizeX=w, sizeY=h})
    obj:Show(true)
    return obj
end
local function block(name, x, y, w, h, color, priority)
    local obj = widget("Block", name, x, y, w, h)
    obj:SetPriority(priority or 1)
    if color then obj:SetBackgroundColor(color) end
    return obj
end
local function set(obj, text)
    obj:SetVal("t", ws(text or ""))
end
local function label(name, x, y, w, h, size, color, text)
    local obj = widget("Label", name, x, y, w, h)
    obj:SetTextAttributes(false, ws("header"), {
        [ws("fontsize")]=tostring(size), [ws("color")]="0xff"..color
    })
    set(obj, text)
    return obj
end
local function caption(obj, text)
    obj:SetVal("button_label", ws(text or ""))
end
local function button(name, x, y, w, h, text, tip)
    local obj = widget("Button", name, x, y, w, h)
    obj:SetVariant(0)
    caption(obj, text)
    buttons[name], tips[name] = obj, tip
    return obj
end
local function short(text, count)
    return #text > count and text:sub(1, count-3).."..." or text
end

local gold, white, muted = "ffda92", "eef3f8", "a6bccb"
local rule = {r=.21,g=.32,b=.39,a=1}
local green = {r=.17,g=.96,b=.6,a=1}
local brass = {r=.98,g=.71,b=.3,a=1}
local dark = {r=.09,g=.17,b=.22,a=1}
block("Trim", 0, 0, 398, 2, brass)
local grip = block("Grip", 0, 2, 398, 34, dark)
grip:SetTransparentInput(false)
button("GM", 6, 5, 43, 28, "GM", "ЛКМ свернуть   /   ПКМ закрепить")
label("Title", 60, 3, 246, 30, 17, gold, "Goblin Manager")
local range = label("Distance", 304, 3, 88, 30, 14, muted)
local skillCount = label("Shared", 12, 39, 151, 26, 15, white)
local refresh = button("Refresh", 296, 39, 91, 25, "Обновить", "Запросить список способностей у гоблина")
local function pager(key)
    button(key.."Back", 266, 0, 26, 25, "<", "Предыдущая страница")
    button(key.."Next", 361, 0, 26, 25, ">", "Следующая страница")
    return label(key.."Page", 299, 0, 60, 25, 13, muted)
end
local skillPage = pager("S")
local empty = label("Empty", 12, 75, 374, 30, 14, muted)
local hint = label("Hint", 12, 0, 374, 23, 13, "84e5ce")
local divider = block("Divider", 12, 0, 374, 1, rule)
local reload = button("Reload", 12, 0, 144, 25, "Билды класса", "Обновить список билдов")
local buildCount = label("Count", 166, 0, 96, 25, 14, muted)
local buildPage = pager("B")
local noBuilds = label("NoBuilds", 14, 0, 372, 28, 14, muted)
local footer = block("Footer", 0, 0, 398, 52, dark)
local status = label("Status", 11, 0, 376, 23, 14, gold)
local detail = label("Detail", 11, 0, 376, 23, 13, white)
local action = button("Action", 230, 0, 118, 24, "")
local cancel = button("Cancel", 353, 0, 33, 24, "X", "Отменить действие")
local origin = panel:GetPlacementPlain()
panel:SetPlacementPlain({sizeY=36})
DnD.Init(panel, grip, true)

local hover, locked, current
local skills, builds = {}, {}
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max
local skillStep, buildStep = 43, 29
ui.skillPageSize, ui.buildPageSize = 8, 2

local function updateDetail()
    local s = current
    if not s then return end
    local text = not s.pending and hover and tips[hover] or s.detail
    set(detail, short(text or "Перетащите окно за заголовок", s.action and 29 or
        (s.pending or s.replaced) and 43 or 51))
end

local function pages(key, obj, y, count, page, size)
    local total = max(1, ceil(count/size))
    page = min(total, max(1, page or 1))
    local back, nextBtn = buttons[key.."Back"], buttons[key.."Next"]
    obj:Show(total > 1)
    back:Show(total > 1)
    nextBtn:Show(total > 1)
    if total > 1 then
        obj:SetPlacementPlain({posY=y})
        back:SetPlacementPlain({posY=y})
        nextBtn:SetPlacementPlain({posY=y})
        set(obj, page.."/"..total)
        back:Enable(page > 1)
        nextBtn:Enable(page < total)
    end
    return page
end

-- Reserve one row for each empty state. Share the screen only when necessary.
-- The two headers, hint, divider and footer occupy 182 virtual units in total.
local function rows(ns, nb, height)
    local sr, br = max(1, ceil(ns/10)), max(1, ceil(nb/2))
    local columns = max(8, ceil(ns/sr))
    local room = height - 182
    if sr*skillStep + br*buildStep > room then
        local reserve = min(sr, max(1, floor(room/(2*skillStep))))
        br = min(br, max(1, floor((room - reserve*skillStep)/buildStep)))
        sr = min(sr, max(1, floor((room - br*buildStep)/skillStep)))
    end
    return sr, br, columns
end

-- The window uses WIDGET_ALIGN_LOW on both axes. Coordinates are virtual,
-- even when the real display and the game's interface scale differ.
local function place(width, height, sizeY, initial)
    local p = initial or panel:GetPlacementPlain()
    -- LibDnD snapshots the whole placement on pick. If the list grows while
    -- dragging, the next mouse move must not restore the old clipped height.
    if DnD.Dragging and p.sizeY ~= sizeY and DnD.GetWidgetID(grip) == DnD.Dragging then
        DnD.Place.sizeY, DnD.Reset.sizeY = sizeY, sizeY
        DnD.LimitMin, DnD.LimitMax = DnD.PrepareLimits(DnD.Dragging, DnD.Place)
        DnD.NormalizePlacement(DnD.Place, DnD.LimitMin, DnD.LimitMax)
        DnD.NormalizePlacement(DnD.Reset, DnD.LimitMin, DnD.LimitMax)
    end
    panel:SetPlacementPlain({
        posX=max(0, min(p.posX, width - p.sizeX)),
        posY=max(0, min(p.posY, height - sizeY)),
        sizeY=sizeY
    })
end

-- A transparent Block sits above the spell artwork. It never takes mouse
-- input, and is allocated only for slots that need a mark on this page.
local function showMark(slot, index, texture)
    if not texture then
        if slot.mark then slot.mark:Show(false) end
        return
    end
    if not slot.mark then slot.mark = block("Mark"..index, 0, 0, 1, 1, nil, 8) end
    slot.mark:SetPlacementPlain(slot.box)
    slot.mark:SetBackgroundTexture(texture)
    slot.mark:Show(true)
end
local function showSkills(s, columns)
    local list = s.skills.list
    local offset = (s.sp-1)*ui.skillPageSize
    local count = min(ui.skillPageSize, #list-offset)
    local step = floor(378/columns)
    local size = min(step-3, 40)
    local left = floor((398-(columns-1)*step-size)/2)
    for i=1,max(count, #skills) do
        local slot, key = skills[i], "S"..i
        local entry = i <= count and list[offset+i] or nil
        if not slot then
            slot = {
                border=block("Edge"..i, 0, 0, size, size, rule),
                button=button(key, 0, 0, size-4, size-4, ""),
                icon=block("Icon"..i, 0, 0, size-6, size-6, nil, 7)
            }
            skills[i] = slot
        end
        slot.border:Show(entry ~= nil)
        slot.button:Show(entry ~= nil)
        slot.icon:Show(entry ~= nil and entry.icon ~= nil)
        tips[key] = nil
        if entry then
            if slot.columns ~= columns then
                local x = left+(i-1)%columns*step
                local y = 69+floor((i-1)/columns)*skillStep+floor((41-size)/2)
                slot.box = {posX=x,posY=y,sizeX=size,sizeY=size}
                slot.border:SetPlacementPlain(slot.box)
                slot.button:SetPlacementPlain({posX=x+2,posY=y+2,sizeX=size-4,sizeY=size-4})
                slot.icon:SetPlacementPlain({posX=x+3,posY=y+3,sizeX=size-6,sizeY=size-6})
                slot.columns = columns
            end
            local replacing = s.replaced == entry
            tips[key] = entry.name..(replacing and "  (на замену)" or entry.selected and "  (выбрано)" or "")
            slot.border:SetBackgroundColor(replacing and brass or entry.selected and green or rule)
            if entry.icon then slot.icon:SetBackgroundTexture(entry.icon) end
            caption(slot.button, entry.icon and "" or entry.name:sub(1, 3))
        end
        showMark(slot, i, entry and entry.selected and (s.replaced == entry and replaceMark or equippedMark))
    end
end

local function showBuilds(s, top)
    local offset = (s.bp-1)*ui.buildPageSize
    local count = min(ui.buildPageSize, #s.builds-offset)
    for i=1,max(count, #builds) do
        local key = "B"..i
        local btn = builds[i]
        if not btn then
            btn = button(key, 12+(i-1)%2*189, 0, 185, 27, "")
            builds[i] = btn
        end
        local row = i <= count and s.builds[offset+i] or nil
        btn:Show(row ~= nil)
        if row then
            -- The confirmation and the highlight use the exact same row.
            local selected = s.pending and s.pending.row == row
            btn:SetPlacementPlain({posY=top+floor((i-1)/2)*buildStep})
            btn:SetVariant(selected and 1 or 0)
            btn:Enable(not s.pending or s.pending.canSelect == true)
            caption(btn, selected and ("• "..short(row.name,20)) or short(row.name,22))
        end
    end
end

-- InterfaceCleaner puts its background inside the game's storage panel.
-- Priorities are relative to siblings, so change our form, never the bank.
local boxName = "ContextDepositeBox"
local boxForm, boxPanel, previousPriority
local function syncPriority()
    local visible = current and boxPanel and boxPanel:IsValid() and boxForm:IsValid()
        and boxPanel:IsVisibleEx()
    if visible then
        local bank = boxForm:GetPriority()
        local before = previousPriority or mainForm:GetPriority()
        local target = min(before,bank-1)
        if mainForm:GetPriority() ~= target then
            previousPriority = before
            mainForm:SetPriority(target)
            common.LogInfo("GoblinManager","GM storage priority: "..bank..", BM "..before.." -> "..mainForm:GetPriority())
        end
    elseif previousPriority then
        mainForm:SetPriority(previousPriority)
        previousPriority = nil
        common.LogInfo("GoblinManager","GM priority restored: "..mainForm:GetPriority())
    end
end
local function detachBox()
    -- This API counts requests. Release exactly the one made by this module.
    if boxPanel and boxPanel:IsValid() then boxPanel:SetOnShowNotification(false) end
    boxForm,boxPanel=nil,nil
    syncPriority()
end
local function watchBox()
    if not current then return end
    if not boxPanel or not boxPanel:IsValid() then
        boxForm = common.GetAddonMainForm(boxName)
        boxPanel = boxForm and boxForm:GetChildUnchecked("MainPanel")
        if boxPanel then boxPanel:SetOnShowNotification(true) end
    end
    syncPriority()
end
common.RegisterEventHandler(function(p)
    if p.widget == boxPanel then syncPriority() end
end, "EVENT_WIDGET_SHOW_CHANGED", {addonName=boxName})
common.RegisterEventHandler(function(p)
    if p.state == ADDON_STATE_LOADED then watchBox() else detachBox() end
end, "EVENT_ADDON_LOAD_STATE_CHANGED", {name=boxName})
common.RegisterEventHandler(function(p)
    if p.state==ADDON_STATE_UNLOADING or p.state==ADDON_STATE_RELOADING then detachBox() end
end, "EVENT_ADDON_LOAD_STATE_CHANGED", {name="BuildManager"})

function ui.hide()
    current, hover = nil, nil
    panel:Show(false)
    detachBox()
end

function ui.draw(s)
    if not s.npc and not s.manual then ui.hide() return end
    current = s
    watchBox()
    local screen = common.GetPosConverterParams()
    local width, height = floor(screen.fullVirtualSizeX), floor(screen.fullVirtualSizeY)
    set(range, locked and "Закреплено" or s.distance)
    if s.folded then
        place(width, height, 36)
        panel:Show(true)
        return
    end

    local data = s.skills
    local ns, nb = #data.list, #s.builds
    local sr, br, columns = rows(ns, nb, height)
    ui.skillPageSize, ui.buildPageSize = columns*sr, 2*br
    local hintY = 68 + sr*skillStep
    local buildY = hintY + 30
    local footerY = buildY + 32 + br*buildStep
    place(width, height, footerY+52)
    set(skillCount, ns == 0 and "Умения воплощений" or "Воплощения   "..#data.selected.."/"..data.limit)
    refresh:SetPlacementPlain({posX=ns > ui.skillPageSize and 168 or 296})
    refresh:Enable(s.npc ~= nil)
    s.sp = pages("S", skillPage, 39, ns, s.sp, ui.skillPageSize)
    empty:Show(ns == 0)
    set(empty, s.npc and "Нажмите «Обновить» для списка умений" or "Рядом с гоблином нажмите «Обновить»")
    showSkills(s, columns)

    hint:SetPlacementPlain({posY=hintY})
    divider:SetPlacementPlain({posY=hintY+25})
    reload:SetPlacementPlain({posY=buildY})
    buildCount:SetPlacementPlain({posY=buildY})
    set(buildCount, s.received and "Всего "..nb or "")
    -- Keep the selected row visible if scaling changes the page size.
    local p = s.pending
    if p and p.position and s.builds[p.position] == p.row then
        s.bp = ceil(p.position/ui.buildPageSize)
    end
    s.bp = pages("B", buildPage, buildY, nb, s.bp, ui.buildPageSize)
    noBuilds:SetPlacementPlain({posY=buildY+29})
    noBuilds:Show(nb == 0)
    set(noBuilds, s.buildInfo or "Нет сохранённых билдов этого класса")
    showBuilds(s, buildY+29)

    local help = s.replaced and "Выберите новое умение взамен отмеченного" or
        (ns == 0 and "Список сохраняется для каждого персонажа" or
        #data.selected > 0 and #data.selected >= data.limit and "Выберите подсвеченное умение для замены" or
        #data.selected == 0 and "Выберите умение воплощения" or
        "Зелёная рамка отмечает выбранное умение")
    set(hint, help)
    footer:SetPlacementPlain({posY=footerY})
    status:SetPlacementPlain({posY=footerY+2})
    local hasCancel = s.pending ~= nil or s.replaced ~= nil
    detail:SetPlacementPlain({posY=footerY+24, sizeX=s.action and 213 or hasCancel and 336 or 376})
    action:SetPlacementPlain({posY=footerY+25})
    cancel:SetPlacementPlain({posY=footerY+25})
    local prompt = s.npc and "Выберите умение или билд" or "Подойдите к Уважаемому Гоблину"
    set(status, short(s.status or prompt, 47))
    updateDetail()
    action:Show(s.action ~= nil)
    cancel:Show(hasCancel)
    if s.action then caption(action, s.action) end
    panel:Show(true)
end

function ui.resetPosition()
    local screen = common.GetPosConverterParams()
    place(screen.fullVirtualSizeX, screen.fullVirtualSizeY, panel:GetPlacementPlain().sizeY, origin)
    local id = DnD.GetWidgetID(grip)
    local info = id and DnD.Widgets[id]
    if info then
        info.Initial = { X=origin.posX, Y=origin.posY, HX=origin.highPosX, HY=origin.highPosY }
        if info.CfgName then SetConfig(info.CfgName, nil) end
    end
end

common.RegisterEventHandler(function()
    if current then ui.draw(current) end
end, "EVENT_POS_CONVERTER_CHANGED")

function ui.onClick(click)
    common.RegisterReactionHandler(function(p)
        if DnD.IsDragging() then return end
        click(p.widget:GetName())
    end, "gm_click")
    common.RegisterReactionHandler(function(p)
        if p.widget:GetName() ~= "GM" then return end
        locked = not locked
        DnD.Enable(grip, not locked)
        click("Lock")
    end, "gm_right")
    common.RegisterReactionHandler(function(p)
        local key = p.widget:GetName()
        if p.active then hover = key elseif hover == key then hover = nil end
        updateDetail()
    end, "gm_point")
end
