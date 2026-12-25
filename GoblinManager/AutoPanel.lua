-- Keep learned layouts separate from ZBuilds. The same template can refer to
-- different inventories on different characters. Never edit binding_ng.
Global("GMAuto", { generation=0 })
local section = userMods.GetGlobalConfigSection and GetConfigSection == userMods.GetGlobalConfigSection
    and "GoblinPanelSlotsGlobalV1" or "GoblinPanelSlotsV1"
local cached, owner, watch, awaiting
-- Try in the learning event itself. DelayedCall only accepts positive delays.
-- At most one job can own a panel write, including a reentrant first attempt.
-- Client timer references are recycled, so stale callbacks also check a serial.
local delays = {200,300,500,1000,1500,2500}
local clock = common.GetAbsTimeMs or common.GetLocalDateTimeMs
local active, serial = nil, 0
function GMAuto.stop(id)
    local job = active
    if not job or job.id ~= id then return end
    active = nil
    local ref = job.ref
    job.ref = nil
    if ref then common.CancelDelayedCall(ref) end
end
local function run(id,index)
    local job = active
    if not job or job.id ~= id or job.index ~= index then return end
    job.ref = nil
    local last = index == #delays+1
    local elapsed = index==1 and 0 or clock()-job.started
    local done = job.callback(index,last,elapsed)
    if active ~= job then return end
    if done or last then active=nil return end
    job.index=index+1
    job.ref=common.DelayedCall(delays[index],run,id,job.index)
end
function GMAuto.schedule(callback)
    if active then GMAuto.stop(active.id) end
    serial=serial+1
    local job={id=serial,index=1,callback=callback,started=clock()}
    active=job
    run(job.id,1)
    return job.id
end
local function maps()
    local id = avatar.GetId()
    if owner ~= id or not cached then
        owner = id
        cached = userMods.GetAvatarConfigSection(section) or {}
    end
    return cached
end
local function find(layout)
    if type(layout) ~= "string" or layout == "" then return nil end
    for _, row in ipairs(maps()) do
        if row.source == layout then return row end
    end
end
local function capture(layout)
    if type(layout) ~= "string" or layout == "" then return end
    local holder = {class=avatar.GetClass(),binding_ng=layout}
    local ok, reason = GMPanel.capture(holder)
    if not ok or not holder.gmPanel then
        common.LogInfo("GoblinManager", "GM capture skipped", tostring(reason))
        return
    end
    return holder.gmPanel
end
local function remember(map)
    if not map then return end
    local rows = maps()
    -- Remove only layouts which no longer belong to any saved template.
    local present = {}
    for _, b in ipairs(BuildsTable) do
        if type(b.binding_ng) == "string" then present[b.binding_ng] = true end
    end
    for i=#rows,1,-1 do
        if rows[i].source == map.source or not present[rows[i].source] then table.remove(rows,i) end
    end
    rows[#rows+1] = map
    userMods.SetAvatarConfigSection(section,rows)
    local preserved = {}
    for i,key in pairs(map.slots) do
        if key:sub(1,1) == "?" then preserved[#preserved+1] = (i+1).."="..key end
    end
    common.LogInfo("GoblinManager","GM saved action slots: "..map.filled..", preserved: "..table.concat(preserved,", "))
end
local function currentLayout()
    local face = avatar.GetActiveBuild()
    if face == nil or not avatar.SaveActionPanel then return nil end
    return avatar.SaveActionPanel(avatar.GetClass(),face)
end
-- Native multi-form snapshots can be freshly allocated tables.
local function sameLayout(a,b)
    if a==b then return true end
    if type(a)~="table" or type(b)~="table" then return false end
    for k,v in pairs(a) do if not sameLayout(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
function GMAuto.matches(build)
    return sameLayout(build.binding_ng,currentLayout())
end
function GMAuto.onSave(build)
    -- An optional capture failure must never interfere with a normal BM save.
    local ok, reason = pcall(function() remember(capture(build.binding_ng)) end)
    if not ok then common.LogInfo("GoblinManager","GM capture error",tostring(reason)) end
end
function GMAuto.watch(build)
    if not avatar.IsExist() then return end
    watch = {id=avatar.GetId(),class=avatar.GetClass(),face=avatar.GetActiveBuild(),
             layout=build and build.binding_ng, remaining=6}
    if active then GMAuto.stop(active.id) end
end
function GMAuto.has(build)
    return find(build.binding_ng) ~= nil
end
-- Resolve the target while the original panel and its mount skins are still visible.
-- A template imported this way stays in memory only, never in the saved builds.
function GMAuto.prepare(build)
    local found = find(build.binding_ng)
    if found then return found end
    return GMPanel.fromTemplate(build,currentLayout(),maps())
end
function GMAuto.restore(build, plan, allowPartial, finalPass, guard)
    local found = plan or find(build.binding_ng)
    if not found then return nil, "Нужна первая расстановка" end
    local holder = {name=build.name,class=build.class,binding_ng=build.binding_ng,gmPanel=found}
    return GMPanel.restore(holder,allowPartial,finalPass,guard)
end
local function valid(job)
    return avatar.IsExist() and avatar.GetId() == job.id and avatar.GetClass() == job.class
        and avatar.GetActiveBuild() == job.face and not object.IsInCombat(job.id)
end
local function sameMap(a,b)
    if not a or not b or a.source ~= b.source or a.size ~= b.size or a.filled ~= b.filled then return false end
    for i, key in pairs(a.slots) do if b.slots[i] ~= key then return false end end
    return true
end
local function checkCapture()
    if not watch then return end
    local job = watch
    job.remaining = job.remaining-1
    if not valid(job) or job.class == "WARLOCK" then watch = nil return end
    if job.remaining == 0 then watch = nil end
    local previous = job.previous
    job.previous = nil
    local value = currentLayout()
    if type(value) ~= "string" or value == "" or (job.layout and job.layout ~= value) then return end
    if not job.layout and find(value) then watch=nil return end
    for _, b in ipairs(BuildsTable) do
        if b.class == job.class and b.binding_ng == value and GMBuildCheck.inspect(b).status == "match" then
            -- Only trust two consecutive equal snapshots, including the actual slots.
            job.previous = capture(value)
            if sameMap(previous,job.previous) then
                watch = nil
                if not sameMap(job.previous,find(value)) then remember(job.previous) end
            end
            return
        end
    end
end

-- Keep only the most recent request. A later manual load from either menu
-- supersedes a pending automatic operation, including late server replies.
function GMAuto.await(build)
    awaiting = {build=build,id=avatar.GetId(),class=avatar.GetClass(),face=avatar.GetActiveBuild(),
                layout=build.binding_ng,expires=common.GetLocalDateTimeMs()+10000}
end
local function talentsLoaded()
    local job = awaiting
    awaiting = nil
    if job and valid(job) and job.layout == job.build.binding_ng and
        common.GetLocalDateTimeMs() < job.expires then LoadKeyBinding(job.build,false) end
end
common.RegisterEventHandler(talentsLoaded,"EVENT_TALENTS_CHANGED")

-- The standard BM menu may also be used without a goblin. Try immediately
-- and retry if the spell book trails EVENT_TALENTS_CHANGED.
function GMAuto.queue(build)
    if not GMAuto.has(build) then return false end
    local job = {id=avatar.GetId(),class=avatar.GetClass(),face=avatar.GetActiveBuild(),
                 layout=build.binding_ng,generation=GMAuto.generation}
    local function current()
        return job.generation==GMAuto.generation and valid(job) and
            job.face==avatar.GetViewedBuild() and job.layout==build.binding_ng
    end
    GMAuto.schedule(function(index,last,elapsed)
        if not current() then return true end
        local state=GMBuildCheck.inspect(build).status
        if state=="match" then
            local ok,restored,detail=pcall(GMAuto.restore,build,nil,true,last,current)
            if ok and restored then
                Chat(Localization:GetText("endKeyBinding"))
                if detail then Chat(userMods.ToWString(detail)) end
                return true
            end
        end
        if last then Chat(Localization:GetText("clickAgain")) end
    end)
    return true
end
function GMAuto.cancel()
    GMAuto.generation = GMAuto.generation+1
    if active then GMAuto.stop(active.id) end
    watch, awaiting = nil,nil
    return GMAuto.generation
end
local function tick()
    if awaiting and (not valid(awaiting) or common.GetLocalDateTimeMs() >= awaiting.expires) then awaiting=nil end
    if watch then
        local ok, err = pcall(checkCapture)
        if not ok then
            watch=nil
            common.LogInfo("GoblinManager","GM capture error",tostring(err))
        end
    end
end
common.RegisterEventHandler(tick,"EVENT_SECOND_TIMER")
