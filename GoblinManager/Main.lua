-- BuildManager v22.7, goblin window. The standard BM menu owns BuildsTable.
local ui, now = GMView, common.GetLocalDateTimeMs
local s, nearby = {}, {}
local log = GMConfig.log
local function message(title,detail,action)
    s.status, s.detail, s.action = title, detail, action
    if title then log(title) end
    ui.draw(s)
end
local function finish(title,detail)
    if s.pending then GMAuto.stop(s.pending.retry) end
    s.pending, s.replaced = nil, nil
    message(title,detail)
end
local function stage(p, value, seconds)
    p.stage, p.untilMs = value, now()+seconds*1000
    p.canSelect = p.build ~= nil and (value == "reset" or value == "learn" or value == "match")
end
local speaker = GMNpc.speaker
local function remember(id)
    if id then nearby[id] = GMNpc.identify(id) end
end
local function closeDialog(p)
    -- Only a conversation taken over by this specific confirmed action.
    if p and p.ownsTalk and avatar.IsExist() and speaker() == p.npc then
        p.ownsTalk = nil
        avatar.StopInteract()
    end
end
local function ready(p)
    if not avatar.IsExist() or avatar.GetId() ~= s.id or avatar.GetClass() ~= s.class
        or object.IsInCombat(s.id) then return false end
    if p and (now() >= p.untilMs or (p.face and
        (p.face ~= avatar.GetActiveBuild() or p.face ~= avatar.GetViewedBuild()))) then return false end
    if p and p.build and (s.builds[p.position] ~= p.row or p.generation ~= GMAuto.generation
        or BuildsTable[p.index] ~= p.build or p.name ~= p.build.name
        or p.talents ~= p.build.talents or p.fields ~= p.build.fieldTalents
        or p.layout ~= p.build.binding_ng or p.build.class ~= s.class) then return false end
    if p and (p.stage == "learning" or p.stage == "restoring" or p.stage == "match") then return true end
    return s.npc and (not p or s.npc == p.npc) and GMNpc.identify(s.npc)
        and GMNpc.range(s.npc, speaker()) ~= nil
end
local function listBuilds()
    local rows = {}
    for i,b in ipairs(BuildsTable or {}) do
        if b.class == s.class and type(b.name) == "string" then
            rows[#rows+1] = {index=i,name=b.name,build=b}
        end
    end
    s.bp,s.builds,s.received = 1,rows,true
    log("GM builds: "..#rows)
    ui.draw(s)
end
local function disconnect()
    if s.pending then GMAuto.stop(s.pending.retry) end
    s.npc,s.pending,s.replaced,s.action,s.manual = nil,nil,nil,nil,nil
    ui.hide()
end
local function findGoblin()
    if not s.id or not avatar.IsExist() then return end
    local closest, distance, best
    local talking, target = speaker(), avatar.GetTarget()
    if talking and not nearby[talking] then remember(talking) end
    if target and not nearby[target] then remember(target) end
    for id in pairs(nearby) do
        local d = GMNpc.range(id,talking)
        if d then
            local score = d
            if id == target then score = score-20 end
            if id == talking then score = score-40 end
            if s.pending and id == s.pending.npc then score = score-100 end
            if not best or score < best then closest,distance,best = id,d,score end
        elseif not object.IsExist(id) then
            nearby[id] = nil
        end
    end
    if not closest then
        if s.npc then
            local p = s.pending
            if p and (p.stage == "learning" or p.stage == "restoring" or p.stage == "match") then
                s.distance="Нет рядом"
                ui.draw(s)
            else
                disconnect()
            end
        end
        return
    end
    local meters = distance == 0 and "Рядом" or math.floor(distance+0.5).." м"
    if s.npc ~= closest then
        if s.pending and (s.pending.stage == "learning" or s.pending.stage == "restoring" or
            s.pending.stage == "match") then return end
        disconnect()
        s.npc,s.distance,s.sp,s.folded = closest,meters,1,false
        s.status,s.detail = nil,nil
        log("GM nearby: "..nearby[closest]..", cached skills: "..#s.skills.list)
        listBuilds()
    elseif s.distance ~= meters then
        s.distance = meters
        ui.draw(s)
    end
end
local function context()
    if not s.id or not avatar.IsExist() then return end
    for _, action in ipairs(avatar.GetContextActions(false) or {}) do
        local info = avatar.GetContextActionShortInfo(action)
        if info and info.objectId then remember(info.objectId) end
    end
    findGoblin()
end
local function scan()
    s.scanAt = now()+5000
    for _,id in ipairs(avatar.GetUnitList() or {}) do remember(id) end
    for _,id in ipairs(avatar.GetDeviceList() or {}) do remember(id) end
    context()
end
local function start()
    disconnect()
    s,nearby = {},{}
    GMAuto.cancel()
    if not avatar.IsExist() then return end
    local id = avatar.GetId()
    if not id or not object.IsExist(id) then return end
    local class = avatar.GetClass()
    if not class or class == "" then return end
    s = {id=id,class=class,sp=1,bp=1,skills=GMSkills.cached(),builds={}}
    GMAuto.watch()
    scan()
end
local function requestNative(p)
    -- Only invoked synchronously by the user's button reaction. Never retry
    -- this API from a timer or from a talent notification.
    local ok,result = pcall(avatar.LoadActionPanel,s.class,p.face,p.layout)
    p.native = ok and result ~= false
    log((p.native and "GM native requested: " or "GM native failed: ")..p.name)
    return p.native
end
local function nativeLayout(p)
    GMAuto.cancel()
    if requestNative(p) then
        GMAuto.watch(p.build)
        finish("Расстановка запрошена")
    else
        finish("Раскладку загрузить не удалось","Проверьте её в BuildManager")
    end
end
local function hasPanel(p)
    return (type(p.layout) == "string" and p.layout ~= "") or
           (type(p.layout) == "table" and next(p.layout) ~= nil)
end
local function restoring(p)
    return s.pending==p and p.stage=="restoring" and ready(p)
end
local function restore(p,index,last,elapsed)
    if s.pending~=p or p.stage~="restoring" then return true end
    if not ready(p) then finish("Действие отменено") return true end
    local state = GMBuildCheck.inspect(p.build).status
    if state=="invalid" and not last then return false end
    if state~="match" then finish("Билд изменился") return true end
    -- A native load can reveal an unfamiliar mount skin. Resolve it from the
    -- actual panel now, never from a guessed mount or a different character.
    if p.native and p.plan and p.plan.imported then
        local ok,updated=pcall(GMAuto.prepare,p.build)
        if ok and updated then p.plan=updated end
    end
    local ok,done,reason
    if p.plan then
        ok,done,reason=pcall(GMAuto.restore,p.build,p.plan,true,last,function() return restoring(p) end)
    elseif p.native then
        ok,done=pcall(GMAuto.matches,p.build)
    end
    if s.pending~=p then return true end
    local stamp = GMConfig.debug and (" #"..index.." +"..elapsed.."ms")
    if ok and done then
        if stamp then log("GM panel restored: "..p.name..stamp..(reason and " • "..reason or "")) end
        if p.native and not GMAuto.has(p.build) then GMAuto.watch(p.build) end
        finish("Билд и панель восстановлены",reason)
        return true
    end
    if stamp then log("GM panel pending: "..p.name..stamp.." "..tostring(reason or "layout")) end
    if last then
        stage(p,"match",60)
        p.fallback = true
        message(reason or "Проверьте панель", "Повторить загрузку панели", "Повторить")
        return true
    end
    return false
end
local function afterLearn(p)
    if not hasPanel(p) then
        finish("Билд изучен","В этом билде нет сохранённой панели")
        return
    end
    stage(p,"restoring",12)
    message("Билд изучен","Проверяю панель действий")
    p.retry = GMAuto.schedule(function(index,last,elapsed)
        return restore(p,index,last,elapsed)
    end)
end
local function showBuild(p)
    local result = GMBuildCheck.inspect(p.build)
    if result.status == "invalid" then finish(result.reason) return end
    stage(p,result.status,45)
    if result.status == "match" then
        if hasPanel(p) then message("Билд уже изучен","Только панель действий","Залить")
        else finish("Билд уже изучен","Нет сохранённой панели") end
        return
    end
    local info = hasPanel(p) and "Сразу загрузить панель" or "Без сохранённой панели"
    if result.status == "reset" then
        message("Сброс через Концентрат",info,"Залить")
    else
        message("Изучить без сброса",info,"Залить")
    end
end
local function learn(p)
    stage(p,"learning",10)
    message("Ожидаю изучения билда","Следующий шаг после ответа сервера")
    local ok,err = GMLearn.apply(p.build)
    if not ok then finish(err) end
end
local function talents()
    local p = s.pending
    if not p or (p.stage ~= "resetting" and p.stage ~= "learning") then return end
    if not ready(p) then finish("Действие отменено") return end
    local check = GMBuildCheck.inspect(p.build)
    if check.status == "match" then
        closeDialog(p)
        afterLearn(p)
    elseif p.stage == "resetting" and check.status == "learn" then
        closeDialog(p)
        if p.manual then p.manual=nil showBuild(p) else learn(p) end
    end
end
local function interaction()
    if not s.id or not avatar.IsExist() then return end
    local talking = speaker()
    remember(talking)
    findGoblin()
    s.dialog = talking
    local p = s.pending
    if not p or p.stage ~= "opening" then return end
    if not ready(p) or speaker() ~= p.npc then finish("Разговор с гоблином прерван") return end
    local cue = GMNpc.cue(p.build and GMNpc.resetCue or GMNpc.skillCue)
    if GMConfig.debug and cue == nil then
        for i, entry in pairs(avatar.GetInteractorNextCues() or {}) do
            if entry.name then log("GM cue "..i, entry.name) end
        end
    end
    if p.build then
        if GMBuildCheck.inspect(p.build).status ~= "reset" then showBuild(p) return end
        p.manual = cue == nil
        stage(p, "resetting", p.manual and 30 or 12)
        if p.manual then
            message("Нет безопасной реплики сброса", "Проверьте условия и выберите пункт сами")
            return
        end
        message("Ожидаю сброса умений и вех", "После сброса билд изучится автоматически")
    else
        stage(p, "sharing", 15)
        if cue == nil then
            message("Выберите общие способности у гоблина", "Список обновится без смены умения")
            p.wanted = nil
            return
        end
        message("Запрашиваю общие способности")
    end
    p.ownsTalk = true
    avatar.SelectInteractorCue(cue)
end
local function talk(p)
    if avatar.IsTalking() then
        if speaker() ~= p.npc then finish("Завершите другой разговор") return end
        s.pending = p
        stage(p, "opening", 6)
        message("Запрашиваю варианты диалога")
        if s.dialog == p.npc then interaction() else avatar.RequestInteractions() end
        return
    end
    s.pending = p
    stage(p, "opening", 6)
    message("Обращаюсь к гоблину", "Если нет ответа, подойдите ближе")
    avatar.StartInteract(p.npc)
end
local function sharing()
    if not avatar.IsExist() or not s.id or s.id ~= avatar.GetId() then return end
    local p = s.pending
    local data, err = GMSkills.refresh()
    if data then s.skills, s.sp, s.replaced = data, 1, nil end
    log("GM skills: "..(data and #data.list or "unavailable"))
    if not p or p.stage ~= "sharing" then
        if not p then message(err or "Список способностей обновлён") end
        return
    end
    if not ready(p) or speaker() ~= p.npc then finish("Смена умения отменена") return end
    if not data then finish(err) closeDialog(p) return end
    if not p.wanted then
        finish("Список обновлён", "Выберите умение на панели")
    else
        local ids, reason = GMSkills.plan(data, p.wanted, p.replaced)
        if not ids then
            finish(reason, "Проверьте выбранные умения")
        else
            s.pending = nil
            local ok, result = pcall(remort.ChooseSharedAbilities, ids)
            if ok and result ~= false then
                s.skills = GMSkills.preview(data,ids) or data
                finish("Запрошено умение «"..p.wanted.name.."»", "Нажмите «Обновить» для проверки")
            else
                finish("Запрос отклонён", "Проверьте умения в окне гоблина")
                return
            end
        end
    end
    closeDialog(p)
end
local function chooseSkill(entry)
    if entry.selected then
        local replace = entry ~= s.replaced and entry or nil
        s.replaced = replace
        message(replace and "Теперь выберите новое умение" or nil)
        return
    end
    local ids, err = GMSkills.plan(s.skills, entry, s.replaced)
    if not ids then finish(err, "Сначала нажмите на зелёный значок") return end
    local p = {npc=s.npc, wanted=entry, replaced=s.replaced}
    if #ids < s.skills.limit then
        s.pending = p
        stage(p, "partial", 20)
        message("Останутся свободные ячейки", entry.name, "Продолжить")
    else
        talk(p)
    end
end
local function confirm(p)
    if p.stage == "partial" then talk(p) return end
    if not p.build then return end
    if GMBuildCheck.inspect(p.build).status ~= p.stage then showBuild(p) return end
    if p.stage == "reset" or p.stage == "learn" then
        -- Take a fresh read before a confirmed reset in case the panel changed.
        pcall(GMPanel.observeItems)
        local ok,plan = pcall(GMAuto.prepare,p.build)
        p.plan = ok and plan or nil
        p.generation = GMAuto.cancel()
        log("GM apply: "..p.name..(p.plan and " + auto panel" or ""))
        if p.stage == "reset" then talk(p) else learn(p) end
        -- The original user click is the only time bulk loading is available.
        -- Do not write a layout on preview, failed validation or another NPC.
        if s.pending==p and not p.manual and hasPanel(p) and ready(p) and
            (p.stage=="opening" or p.stage=="resetting" or p.stage=="learning" or p.stage=="restoring") then
            requestNative(p)
        end
    elseif p.stage == "match" and p.layout then
        nativeLayout(p)
    end
end
local function click(key)
    if not s.npc and not s.manual then return end
    if key == "GM" and s.manual then disconnect() return end
    if key == "Lock" then ui.draw(s) return end
    if key == "GM" then s.folded = not s.folded ui.draw(s) return end
    if s.folded then return end
    local p = s.pending
    if key == "Cancel" then
        if p and (p.stage == "learning" or (p.stage == "resetting" and not p.manual)) then
            finish("Ожидание остановлено", "Отправленный запрос уже нельзя отозвать")
        else
            finish("Действие отменено")
        end
        return
    end
    -- Until confirmation, the next choice replaces the whole request, including
    -- its talent references and panel plan. Never retarget an operation in flight.
    local choosing = key:match("^B%d+$") or key=="BNext" or key=="BBack" or key=="Reload"
    if p and p.canSelect and (choosing or (p.fallback and key~="Action")) then
        s.pending,s.action,s.status,s.detail,p = nil,nil,nil,nil,nil
    end
    if key == "Reload" and not p then listBuilds() return end
    if not ready(p) then finish("Проверьте гоблина, бой и активную грань") return end
    if key == "Action" and s.action and p then confirm(p) return end
    if p then return end
    if key == "Refresh" then talk({npc=s.npc}) return end
    if key == "SBack" or key == "SNext" then
        s.sp = math.max(1,math.min(math.ceil(#s.skills.list/ui.skillPageSize),s.sp+(key=="SNext" and 1 or -1)))
    elseif key == "BBack" or key == "BNext" then
        s.bp = math.max(1,math.min(math.ceil(#s.builds/ui.buildPageSize),s.bp+(key=="BNext" and 1 or -1)))
    else
        local kind, num = key:match("^([SB])(%d+)$")
        if not kind then return end
        if kind == "S" then
            local entry = s.skills.list[(s.sp-1)*ui.skillPageSize+tonumber(num)]
            if entry then chooseSkill(entry) end
        else
            local position = (s.bp-1)*ui.buildPageSize+tonumber(num)
            local row = s.builds[position]
            if not row then finish("Выберите билд заново") return end
            local face = avatar.GetActiveBuild()
            if face == nil or avatar.GetViewedBuild() ~= face then finish("Откройте активную грань") return end
            local b = BuildsTable[row.index]
            if not b or b ~= row.build or b.name ~= row.name or b.class ~= s.class then
                listBuilds()
                finish("Список обновился, выберите билд заново")
                return
            end
            s.replaced = nil
            s.pending = {npc=s.npc,face=face,generation=GMAuto.generation,build=b,name=b.name,index=row.index,
                         row=row,position=position,
                         talents=b.talents,fields=b.fieldTalents,layout=b.binding_ng}
            log("GM selected: "..b.name.." ["..row.index.."]")
            showBuild(s.pending)
        end
        return
    end
    ui.draw(s)
end
local function tick()
    if not avatar.IsExist() then
        if s.id then disconnect() s,nearby = {},{} end
        return
    end
    if not s.id or avatar.GetId() ~= s.id or avatar.GetClass() ~= s.class then start() return end
    if not s.npc and now() >= s.scanAt then scan() else findGoblin() end
    local p = s.pending
    if not p then return end
    if now() >= p.untilMs then
        finish("Время ожидания истекло","Проверьте результат перед повтором")
    elseif not ready(p) then finish("Действие отменено")
    elseif p.stage == "learning" or p.stage == "resetting" then talents() end
end
local function stopped()
    s.dialog = nil
    local p = s.pending
    if not p then return end
    p.ownsTalk = nil
    if p.stage == "opening" or p.stage == "sharing" then finish("Разговор завершён") end
end
local function units(p)
    if not s.id or not avatar.IsExist() then return end
    for _,id in ipairs(p.despawned or {}) do nearby[id] = nil end
    for _,id in ipairs(p.spawned or {}) do remember(id) end
    findGoblin()
end
local function renamed(p)
    if not s.id or not avatar.IsExist() then return end
    remember(p.id)
    findGoblin()
end
local function slash(p)
    local command = userMods.FromWString(p.text):lower():gsub("%s+", " "):gsub(" $", "")
    if GMConfig.command(command) then return end
    if command ~= "/goblin" and command ~= "/goblin reset" then return end
    if not s.id or not avatar.IsExist() then start() end
    if not s.id then return end
    if command == "/goblin reset" then ui.resetPosition() end
    s.folded = false
    if s.pending then ui.draw(s) return end
    if s.manual and command == "/goblin" then disconnect() return end
    scan()
    if not s.npc then
        s.manual,s.distance = true,"Нет рядом"
        s.status,s.detail = "Подойдите к гоблину","Закрыть окно можно кнопкой GM"
    end
    listBuilds()
end
ui.onClick(click)
common.RegisterEventHandler(start,"EVENT_AVATAR_CREATED")
common.RegisterEventHandler(tick,"EVENT_SECOND_TIMER")
common.RegisterEventHandler(units,"EVENT_UNITS_CHANGED")
common.RegisterEventHandler(units,"EVENT_DEVICES_CHANGED")
common.RegisterEventHandler(renamed,"EVENT_OBJECT_NAME_CHANGED")
common.RegisterEventHandler(context,"EVENT_AVATAR_TARGET_CHANGED")
common.RegisterEventHandler(context,"EVENT_CONTEXT_ACTIONS_CHANGED")
common.RegisterEventHandler(interaction,"EVENT_INTERACTION_STARTED")
common.RegisterEventHandler(stopped,"EVENT_TALK_STOPPED")
common.RegisterEventHandler(sharing,"EVENT_REMORT_ABILITY_SHARING_REQUEST")
common.RegisterEventHandler(talents,"EVENT_TALENTS_CHANGED")
common.RegisterEventHandler(slash,"EVENT_UNKNOWN_SLASH_COMMAND")
start()
log("BM + GM 22.7 ready")
