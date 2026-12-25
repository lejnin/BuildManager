-- BuildManager v22 snapshot. Prepare the complete order before marking cells.
Global("GMLearn", {})

local changed = "Данные талантов изменились. Выберите билд заново"

local function planRanks(talents)
    local size, steps, points = avatar.GetBaseTalentTableSize(), {}, 0
    for row = 0, size.layersCount - 1 do
        for col = 0, size.linesCount - 1 do
            -- Saved 0 is the first rank, -1 is an unused cell.
            local target = (talents[row * 100 + col] or -1) + 1
            if target > 0 then
                local info = avatar.GetBaseTalentInfo(row, col)
                local current = info.currentRank or 0
                for rank = current + 1, target do
                    steps[#steps + 1] = { row, col }
                    points = points + rank
                end
            end
        end
    end
    return steps, points
end

local function planRubies(talents)
    local size, steps = avatar.GetFieldTalentTableSize(), {}
    for field = 0, size.fieldsCount - 1 do
        local queue, missing = {}, {}
        for row = 0, size.rowsCount - 1 do
            for col = 0, size.columnsCount - 1 do
                local key = row * 100 + col
                if talents[field * 10000 + key] then
                    if avatar.GetFieldTalentInfo(field, row, col).isLearned then
                        queue[#queue + 1] = key
                    else
                        missing[key] = { field, row, col }
                    end
                end
            end
        end

        -- Start from every learned cell. Removing on discovery prevents
        -- diamonds and already-learned branches from duplicating a purchase.
        local function visit(key)
            if missing[key] then
                steps[#steps + 1] = missing[key]
                missing[key] = nil
                queue[#queue + 1] = key
            end
        end
        local i = 1
        while i <= #queue do
            local key = queue[i]
            visit(key + 100)
            visit(key - 100)
            if key % 100 + 1 < size.columnsCount then visit(key + 1) end
            if key % 100 > 0 then visit(key - 1) end
            i = i + 1
        end
        if next(missing) then return nil end
    end
    return steps
end

function GMLearn.apply(build)
    local marked = false
    local function apply()
        local id = avatar.GetId()
        if not id then return nil, "Персонаж пока недоступен" end
        if object.IsInCombat(id) then return nil, "Нельзя изучать билд в бою" end
        local active = avatar.GetActiveBuild()
        if active == nil or avatar.GetViewedBuild() ~= active then
            return nil, "Откройте активную грань"
        end
        local check = GMBuildCheck.inspect(build)
        if check.status ~= "learn" then return nil, check.reason end

        local ranks, points = planRanks(build.talents)
        local rubies = planRubies(build.fieldTalents)
        if not rubies or points ~= check.needTalents or #rubies ~= check.needRubies
            or #ranks + #rubies == 0 then
            return nil, changed
        end
        for _, step in ipairs(ranks) do
            if avatar.StoreBaseTalent(step[1], step[2]) == false then return nil, changed end
            marked = true
        end
        for _, step in ipairs(rubies) do
            if avatar.StoreFieldTalent(step[1], step[2], step[3]) == false then return nil, changed end
            marked = true
        end
        if avatar.GetActiveBuild() ~= active or avatar.GetViewedBuild() ~= active
            or object.IsInCombat(id) then return nil, changed end
        if avatar.ApplyStoredTalents() == false then return nil, changed end
        return true
    end

    local ok, submitted, reason = pcall(apply)
    if ok and submitted then return true end
    -- Clear only on a failed attempt that has actually marked cells.
    if marked and not pcall(avatar.ClearStoredTalents) then
        return nil, "Не удалось очистить очередь. Проверьте окно талантов"
    end
    return nil, ok and reason or "Не удалось изучить билд. Проверьте окно талантов"
end
