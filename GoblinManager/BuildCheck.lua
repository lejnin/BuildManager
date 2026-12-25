-- BuildManager v22 stores zero-based ranks; the avatar API returns 0..N.
-- Inspect only. Neither selecting a build nor checking it may modify the avatar.
Global("GMBuildCheck", {})

local unavailable = "Данные талантов пока недоступны"

local function invalid(reason)
    return { status = "invalid", reason = reason }
end

local function natural(n)
    return type(n) == "number" and n >= 0 and n % 1 == 0
end

local function dimension(n)
    return natural(n) and n > 0 and n <= 100
end

local function cost(rank)
    return rank * (rank + 1) / 2
end

-- BM learns a field by walking four orthogonal neighbours from one seed.
-- A disconnected selection would silently result in a partial build.
local function connected(cells, start, count)
    if count < 2 then return true end
    local seen, queue = { [start] = true }, { start }
    local function visit(key)
        if cells[key] and not seen[key] then
            seen[key] = true
            queue[#queue + 1] = key
        end
    end
    local i = 1
    while i <= #queue do
        local key = queue[i]
        if key % 100 > 0 then visit(key - 1) end
        if key % 100 < 99 then visit(key + 1) end
        visit(key - 100)
        visit(key + 100)
        i = i + 1
    end
    return #queue == count
end

local function inspect(build)
    if type(build) ~= "table" or type(build.talents) ~= "table"
        or type(build.fieldTalents) ~= "table" then
        return invalid("Повреждены данные билда")
    end
    if not build.class or build.class ~= avatar.GetClass() then
        return invalid("Билд другого класса")
    end
    local active = avatar.GetActiveBuild()
    if not natural(active) or avatar.GetViewedBuild() ~= active then
        return invalid("Откройте активную грань")
    end
    local base = avatar.GetBaseTalentTableSize()
    local fields = avatar.GetFieldTalentTableSize()
    local freeTalents = avatar.GetViewedBuildFreeTalentPoints()
    local freeRubies = avatar.GetViewedBuildFreeRubyPoints()
    if not base or not fields or not dimension(base.layersCount) or not dimension(base.linesCount)
        or not natural(fields.fieldsCount) or not dimension(fields.rowsCount)
        or not dimension(fields.columnsCount) or not natural(freeTalents) or not natural(freeRubies) then
        return invalid(unavailable)
    end

    local talents, rubies = build.talents, build.fieldTalents
    for key, rank in pairs(talents) do
        if not natural(key) or key >= base.layersCount * 100 or key % 100 >= base.linesCount
            or (rank ~= -1 and not natural(rank)) then
            return invalid("Устаревшие данные умений")
        end
    end
    for key, selected in pairs(rubies) do
        if not natural(key) or key >= fields.fieldsCount * 10000
            or key % 10000 >= fields.rowsCount * 100 or key % 100 >= fields.columnsCount
            or selected ~= true then
            return invalid("Устаревшие данные вех")
        end
    end

    -- Count only differences. Shared free starter ranks and rubies cancel out.
    -- Excess points are an upper bound on the amount a reset could return.
    local needTalents, excessTalents, needRubies, excessRubies = 0, 0, 0, 0
    local hasTalent = false
    for row = 0, base.layersCount - 1 do
        for col = 0, base.linesCount - 1 do
            local wanted = (talents[row * 100 + col] or -1) + 1
            local info = avatar.GetBaseTalentInfo(row, col)
            local current = info and info.currentRank or 0
            if not natural(current) or (info and info.isLearned and current == 0) then
                return invalid(unavailable)
            end
            if wanted > 0 then
                hasTalent = true
                if not info or info.isEmpty or wanted > (info.ranks and #info.ranks or 3) then
                    return invalid("Умение или ранг больше недоступны")
                end
                if wanted > current and info.unlockInfo and info.unlockInfo.isLocked then
                    return invalid("Умение заблокировано")
                end
            end
            local delta = cost(wanted) - cost(current)
            if delta > 0 then
                needTalents = needTalents + delta
            else
                excessTalents = excessTalents - delta
            end
        end
    end
    if not hasTalent then return invalid("В билде нет умений") end

    for field = 0, fields.fieldsCount - 1 do
        local cells, start, count = {}, nil, 0
        for row = 0, fields.rowsCount - 1 do
            for col = 0, fields.columnsCount - 1 do
                local key = row * 100 + col
                local info = avatar.GetFieldTalentInfo(field, row, col)
                if rubies[field * 10000 + key] then
                    -- Empty transit cells are valid selections in a ruby field.
                    if not info then return invalid("Веха больше недоступна") end
                    cells[key], count = true, count + 1
                    if info.isLearned then
                        start = key
                    elseif info.unlockInfo and info.unlockInfo.isLocked then
                        return invalid("Веха заблокирована")
                    else
                        needRubies = needRubies + 1
                    end
                elseif info and info.isLearned then
                    excessRubies = excessRubies + 1
                end
            end
        end
        if count > 0 and start == nil then return invalid("Нет начальной вехи") end
        if not connected(cells, start, count) then return invalid("Вехи не соединены") end
    end

    if needTalents > freeTalents + excessTalents then return invalid("Не хватит очков умений") end
    if needRubies > freeRubies + excessRubies then return invalid("Не хватит вех") end
    local result = {
        needTalents = needTalents, needRubies = needRubies,
        freeTalents = freeTalents, freeRubies = freeRubies
    }
    if excessTalents > 0 or excessRubies > 0 then
        result.status, result.reason = "reset", "Нужен сброс умений и вех"
    elseif needTalents > 0 or needRubies > 0 then
        result.status, result.reason = "learn", "Можно изучить билд"
    else
        result.status, result.reason = "match", "Билд уже изучен"
    end
    return result
end

function GMBuildCheck.inspect(build)
    local ok, result = pcall(inspect, build)
    if ok then return result end
    return invalid(unavailable)
end
