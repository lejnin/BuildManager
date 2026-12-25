
----------------------------------------------------------------------------
--ћетод сохранени€ данных (начало)
----------------------------------------------------------------------------

--[[ ќписание работы

ќбработка команд чата:
1) "/BuildManager GetSave" - вывести текущий метод сохранени€ ( Avatar - сохран€ет только дл€ текущего игрока, Global - сохран€ет дл€ всех игроков )
2) "/BuildManager Save Avatar" - сохран€ть данные дл€ текущего аватар (необходимо перезапустить аддон)
3) "/BuildManager Save Global" - сохран€ть данные дл€ всех игроков (необходимо перезапустить аддон)
4) "/TypeSave" - ¬ывести параметры ввода
]]

Global("GlobalKeyPostfix", "C7C2FA8793C14AEA84FD14658610145C")

local nameAddonSaveMetod = "BuildManager"
local  typeSaveMod = "Avatar" -- метод сохранени€ по умолчанию
local keyMetodSave = nameAddonSaveMetod .. GlobalKeyPostfix

--функции сохранени€
Global( "SetConfigSection" , nil )
Global( "GetConfigSection" , nil )

function onSlashCommandMetodSave( params ) --ќбработка команд чата
	local text = userMods.FromWString( params.text )
	--Chat(text)
	local getTypeSave = "/"..nameAddonSaveMetod .. " GetSave" --вывести в чат метод сохранени€
	local setTypeSaveAvatar = "/"..nameAddonSaveMetod .. " Save Avatar" --сохран€ть только дл€ аватара
	local setTypeSaveGlobal = "/"..nameAddonSaveMetod .." Save Global" --сохран€ть дл€ всех персонажей
	
	if text == getTypeSave then
		local typeMetodSave = userMods.GetGlobalConfigSection(keyMetodSave) 
		if typeMetodSave == nil then
			typeMetodSave = typeSaveMod
		else
			typeMetodSave = typeMetodSave.typeModSave
		end
		
		

		if typeMetodSave == "Avatar" then
			Chat(Localization:GetText("saveMethod")..typeMetodSave .. " - " .. Localization:GetText("saveLocal") )
		elseif typeMetodSave == "Global" then
			Chat(Localization:GetText("saveMethod")..typeMetodSave .. " - "  .. Localization:GetText("saveGlobalHint") )
		else
			Chat(Localization:GetText("saveMethod")..Localization:GetText("undefine") )
		end
	elseif text == setTypeSaveAvatar then
		userMods.SetGlobalConfigSection( keyMetodSave, {["typeModSave"] = "Avatar"} )
		InitModSave()
		Chat(Localization:GetText("addon").." "..nameAddonSaveMetod.." "..Localization:GetText("saveLocal"))
		ReloadAddon()
	elseif text == setTypeSaveGlobal then
		userMods.SetGlobalConfigSection( keyMetodSave, {["typeModSave"] = "Global"} )
		InitModSave()
		Chat(Localization:GetText("addon").." "..nameAddonSaveMetod.." "..Localization:GetText("saveGlobal"))
		SaveListMode(true)
		ReloadAddon()
	elseif text == "/TypeSave" then -- ¬ывести в чат им€ 
		Chat(getTypeSave .. " - " .. Localization:GetText("currentSaveFormat"))
		Chat(setTypeSaveAvatar .. " - " .. Localization:GetText("saveLocal"))
		Chat(setTypeSaveGlobal .. " - " .. Localization:GetText("saveGlobal"))
	end	
	
end
function isAvatarSave()
	local flagMetodSave = userMods.GetGlobalConfigSection(keyMetodSave)
	if flagMetodSave == nil then
		flagMetodSave = typeSaveMod
	else
		flagMetodSave = flagMetodSave.typeModSave
	end
	if flagMetodSave == "Avatar" then
		return true
	elseif flagMetodSave == "Global" then
		return false
	else	
		return nil
	end
end
function InitModSave()
	if isAvatarSave() == true then
		SetConfigSection = userMods.SetAvatarConfigSection
		GetConfigSection = userMods.GetAvatarConfigSection
	elseif isAvatarSave() == false then
		SetConfigSection = userMods.SetGlobalConfigSection
		GetConfigSection = userMods.GetGlobalConfigSection
	else
		if typeSaveMod == "Avatar" then
			SetConfigSection = userMods.SetAvatarConfigSection
			GetConfigSection = userMods.GetAvatarConfigSection
		elseif typeSaveMod == "Global" then
			SetConfigSection = userMods.SetGlobalConfigSection
			GetConfigSection = userMods.GetGlobalConfigSection
		else
			error ("неопределен метод сохранени€")
		end
	end
end

--true - by class mode
function SaveListMode(aValue)
	userMods.SetGlobalConfigSection( "BM_lastListMode"..GlobalKeyPostfix, {value = aValue} )
end

function ReloadAddon()
	common.StateReloadManagedAddon(common.GetAddonSysName())
end

----------------------------------------------------------------------------
--ћетод сохранени€ данных (конец)
----------------------------------------------------------------------------


-- BuildsTable - table: index (int) -> build
-- 	build - table of:
-- 		name - build name, string
-- 		talents - table: TalentKey( row, line ) -> talent_rank
-- 		fieldTalents - table: FieldTalentKey( field, row, line ) -> true if the talent is learned
-- 		binding - table: action_index -> { action_type (enum), bound_object_name (string) }
Global( "BuildsTable", {} )

Global( "clTable", {
	DRUID = "DRUID",
	MAGE = "MAGE",
	NECROMANCER = "NECROMANCER",
	PALADIN = "PALADIN",
	PRIEST = "PRIEST",
	PSIONIC = "PSIONIC", 
	STALKER = "STALKER",
	WARRIOR = "WARRIOR",
	BARD = "BARD", 
	ENGINEER = "ENGINEER",
	WARLOCK = "WARLOCK"
})

Global( "Localization",  common.GetAddonRelatedTextGroup(common.GetLocalization(), true) or common.GetAddonRelatedTextGroup("eng"))

Global( "NOT_ENOUGH_TALENTS", 1 )
Global( "NOT_EXIST_TALENTS", 2 )
Global( "NOT_ENOUGH_RUBY", 3 )
Global( "IN_COMBAT_NOW", 4 )
Global( "NOT_MOUSE_REACTION", 5 )

local FinalLoadMessage = nil
local LoadErrorMessages = nil
local LoadStartTime = 0

----------------------------------------------------------------------------------------------------
-- Save/Load

function SaveBuildsTable()
	SetConfigSection( "ZBuilds", BuildsTable )
end

function LoadBuildsTable()
	BuildsTable = GetConfigSection( "ZBuilds" )
	if not BuildsTable then
		BuildsTable = {}
	end
end

----------------------------------------------------------------------------------------------------

function AddPanelCompatibility( params )
	if BuildsTable[ params.index ] then
		if not BuildsTable[ params.index ].binding then
			BuildsTable[ params.index ].binding = {}
		end
		for i = 1, params.size do
			if params.binding[ i ] then
				BuildsTable[ params.index ].binding[ i + 100 ] =
					{ type = params.binding[ i ].type, name = params.binding[ i ].name }
			else
				BuildsTable[ params.index ].binding[ i + 100 ] = nil
			end
		end
		SaveBuildsTable()
	end
end
common.RegisterEventHandler( AddPanelCompatibility, "ADD_PANEL_ANSWER_BUILD" )

function SaveCurrentBuild( name )
	GMAuto.cancel()
	local build = {}
	build.name = name
	build.class =  clTable[avatar.GetClass()]
	SaveBaseTalents( build )
	SaveFieldTalents( build )
	SaveKeyBinding( build )

	table.insert( BuildsTable, build )
	SaveBuildsTable()
	common.SendEvent( "BUILD_MANAGER_REQUEST_BILD", { index = table.getn(BuildsTable) } )
end

function UpdateBuild( index )
	GMAuto.cancel()
	BuildsTable[ index ].class = clTable[avatar.GetClass()]
	SaveBaseTalents( BuildsTable[ index ] )
	SaveFieldTalents( BuildsTable[ index ] )
	SaveKeyBinding( BuildsTable[ index ] )
	SaveBuildsTable()
	common.SendEvent( "BUILD_MANAGER_REQUEST_BILD", { index = index } )
end

function LoadBuild( build )
	Chat(" ")
	Chat(Localization:GetText( "start" ).." - "..(build.name or ""))
	LearnBuild( build, true )
end

function LearnBuild( build, needNextStep )
	GMAuto.cancel()
	Chat(" ")
	Chat(Localization:GetText( "startLearn" ))
	LoadStartTime = common.GetLocalDateTimeMs()
	LoadErrorMessages = {}
	if needNextStep then
		FinalLoadMessage = Localization:GetText( "end" )
	else
		FinalLoadMessage = Localization:GetText( "endLearn" )
	end
	
	local freeRubies = avatar.GetViewedBuildFreeRubyPoints()
	local freeTalents = avatar.GetViewedBuildFreeTalentPoints()
	local learnedTalentsCount = LoadBaseTalents( build, freeTalents )
	local learnedFieldsCount = LoadFieldTalents( build, freeRubies )

	if learnedTalentsCount <= freeTalents and learnedFieldsCount <= freeRubies and
		(learnedTalentsCount > 0 or learnedFieldsCount > 0) then
		-- Wait until skills get learned, then bind the keys.
		if needNextStep then GMAuto.await(build) end
		avatar.ApplyStoredTalents()
		if needNextStep then
			Chat(FinalLoadMessage)
		end
	else
		if learnedTalentsCount > 0 or learnedFieldsCount > 0 then
			avatar.ApplyStoredTalents() -- as a way of cancelling changes
		end
		if needNextStep then 
			Chat(FinalLoadMessage)
			LoadKeyBinding( build, true )
		end
	end
end

function DeleteBuild( index )
	GMAuto.cancel()
	table.remove( BuildsTable, index )
	SaveBuildsTable()
end

--по таймеру тк сама игра еще выводит с задержкой сообщени€ об изучении
function NotifyAboutLoadErrors()
	if not LoadErrorMessages then
		return
	end
	if common.GetLocalDateTimeMs() - LoadStartTime > 1000 then
		for _, message in pairs(LoadErrorMessages) do
			Chat(message, "LogColorRed", 16)
		end
		Chat(" ")
		Chat(FinalLoadMessage)
		LoadErrorMessages = nil
	end
end
----------------------------------------------------------------------------------------------------
-- Base talents save/load

function TalentKey( row, column )
	return row * 100 + column
end

function GetCntOfSavedTalents()
	local savedTalentsCount = 0
	for _, savedRank in pairs(build.talents) do
		savedTalentsCount = savedTalentsCount + savedRank + 1
	end
	return savedTalentsCount
end

function SaveBaseTalents( build )
	build.talents = {}

	local size = avatar.GetBaseTalentTableSize()
	for layer = 0, size.layersCount - 1 do
		for line = 0, size.linesCount - 1 do
			local talent = avatar.GetBaseTalentInfo( layer, line )
			if talent and talent.currentRank then
				build.talents[ TalentKey( layer, line ) ] = talent.currentRank - 1
			end
		end
	end
end

function LoadBaseTalents( build, totalLimitTalentsCnt )
	local learnedTalentsCount = 0
	local size = avatar.GetBaseTalentTableSize()
	for row = 0, size.layersCount - 1 do
		for column = 0, size.linesCount - 1 do
			local rank = build.talents[ TalentKey( row, column ) ]
			if rank then
				local talent = avatar.GetBaseTalentInfo( row, column )
				if talent then
					local curRank = -1
					if talent.currentRank then
						curRank = talent.currentRank - 1
					end

					for i = curRank, rank - 1 do
						if learnedTalentsCount + i + 2 <= totalLimitTalentsCnt then
							avatar.StoreBaseTalent( row, column )
							learnedTalentsCount = learnedTalentsCount + i + 2
						else
							LoadErrorMessages[NOT_ENOUGH_TALENTS] = Localization:GetText( "NOT_ENOUGH_TALENTS" )
						end
					end
				else
					LoadErrorMessages[NOT_EXIST_TALENTS] = Localization:GetText( "NOT_EXIST_TALENTS" )
				end
			end
		end
	end

	return learnedTalentsCount
end

----------------------------------------------------------------------------------------------------
-- Field talents save/load

function FieldTalentKey( field, row, col )
	return field * 10000 + row * 100 + col
end

function SaveFieldTalents( build )
	build.fieldTalents = {}

	local size = avatar.GetFieldTalentTableSize()
	for field = 0, size.fieldsCount - 1 do
		for row = 0, size.rowsCount - 1 do
			for col = 0, size.columnsCount - 1 do
				local talent = avatar.GetFieldTalentInfo( field, row, col )
				if talent and talent.isLearned then
					build.fieldTalents[ FieldTalentKey( field, row, col ) ] = true
				end
			end
		end
	end
end

function FloodFillTalents( build, field, totalLimitTalentsCnt )
	-- Flood-filling field talents starting from center of the field
	local size = avatar.GetFieldTalentTableSize()

	local center = { x = 0, y = 0 }
	-- 5.0: first talent is no longer necessarily in the center, so search for it
	for row = 0, size.rowsCount - 1 do
		for col = 0, size.columnsCount - 1 do
			local talent = avatar.GetFieldTalentInfo( field, row, col )
			if talent and talent.isLearned then
				center = { x = row, y = col }
				break;
			end
		end
	end

	local learnedTalents = { [ FieldTalentKey( field, center.x, center.y ) ] = true }
	local learnedFieldsCount = 0

	function ApplyAdjacentTalents( x, y )
		ApplyAdjacentTalent( x + 1, y )
		ApplyAdjacentTalent( x - 1, y )
		ApplyAdjacentTalent( x, y + 1 )
		ApplyAdjacentTalent( x, y - 1 )
	end

	function ApplyAdjacentTalent( x, y )
		local isInBuild = build.fieldTalents[ FieldTalentKey( field, x, y ) ]
		local isLearned = learnedTalents[ FieldTalentKey( field, x, y ) ]

		if isInBuild and not isLearned then
			local talent = avatar.GetFieldTalentInfo( field, x, y )
			if talent and not talent.isLearned then
				if learnedFieldsCount + 1 <= totalLimitTalentsCnt then
					avatar.StoreFieldTalent( field, x, y )
					learnedFieldsCount = learnedFieldsCount + 1
				else
					LoadErrorMessages[NOT_ENOUGH_RUBY] = Localization:GetText( "NOT_ENOUGH_RUBY" )
				end
			end
			learnedTalents[ FieldTalentKey( field, x, y ) ] = true

			ApplyAdjacentTalents( x, y )
		end
	end

	ApplyAdjacentTalents( center.x, center.y )
	return learnedFieldsCount
end

function LoadFieldTalents( build, totalLimitTalentsCnt )
	local learnedFieldsCount = 0
	for field = 0, avatar.GetFieldTalentTableSize().fieldsCount - 1 do
		learnedFieldsCount = FloodFillTalents( build, field, totalLimitTalentsCnt - learnedFieldsCount ) + learnedFieldsCount
	end
	return learnedFieldsCount
end


----------------------------------------------------------------------------------------------------
-- Key binding save/load

function MountSkinKey( skinId )
	local skinInfo = mount.GetSkinInfo( skinId )
	if skinInfo then
		local mountInfo = mount.GetInfo( skinInfo.mountId )
		if mountInfo then
			return userMods.FromWString( mountInfo.name ) .. "_" .. userMods.FromWString( skinInfo.name ) 
		end
	end
	return ""
end

function GetItemInfo( id )
	if avatar.GetItemInfo then -- pre 5.0.1
		return avatar.GetItemInfo( id )
	else
		return itemLib.GetItemInfo( id )
	end
end

function SaveKeyBinding( build )
	-- SpellId changes from session to session, sysName is empty for a lot of spells, so the only
	-- choice left for a permanent object identifier is objectInfo.name
	build.binding = {} -- table: action_index -> { action_type, action_name }
	
	if avatar.SaveActionPanel then
		build.binding_ng = avatar.SaveActionPanel( avatar.GetClass(), avatar.GetActiveBuild() )
		GMAuto.onSave(build)
	else
		local actionsCount = avatar.GetMaxActionCount()
		for i = 0, actionsCount - 1 do
			local action = avatar.GetActionInfo( i )
			if action then
				local actionName = ""
				if action.type == ACTION_TYPE_SPELL then
					local name;
					if avatar.GetSpellObjectInfo then
						name = avatar.GetSpellObjectInfo( action.id ).name
					else -- AO 5.0
						name = spellLib.GetDescription( spellLib.GetObjectSpell( action.id ) ).name
					end
					actionName = userMods.FromWString( name or "" )
				elseif action.type == ACTION_TYPE_ITEM then
					actionName = userMods.FromWString( GetItemInfo( action.id ).name or "" )
				elseif action.type == ACTION_TYPE_MOUNT then
					actionName = MountSkinKey( action.id )
				elseif action.type == ACTION_TYPE_EMOTE then
					actionName = userMods.FromWString( avatar.GetEmoteInfo( action.id ).name or "" )
				end
				build.binding[ i ] = { type = action.type, name = actionName }
			end
		end
	end
end

function CollectObjectIds( objects, GetInfoFunc )
	local objectIds = {}

	for i, id in pairs(objects) do
		local objectInfo = GetInfoFunc( id )
		if objectInfo then
			objectIds[ userMods.FromWString( objectInfo.name ) ] = id
		end
	end
	return objectIds
end

function CollectTrinketId( items, equipType )
	local trinkId = unit.GetEquipmentItemId( avatar.GetId(), DRESS_SLOT_TRINKET, equipType )
	if trinkId then
		local trinkInfo = GetItemInfo( trinkId )
		if trinkInfo then
			items[ userMods.FromWString( trinkInfo.name ) ] = trinkId
		end
	end
end

function CollectItemIds()
	local items = CollectObjectIds( containerLib.GetItems(ITEM_CONT_INVENTORY), GetItemInfo )
	CollectTrinketId( items, ITEM_CONT_EQUIPMENT )
	CollectTrinketId( items, ITEM_CONT_EQUIPMENT_RITUAL )
	return items
end

function CollectMountSkinIds()
	local skins = {}

	for i, mountId in pairs(mount.GetMounts()) do
		for j, skinId in pairs(mount.GetMountSkins( mountId )) do
			local key = MountSkinKey( skinId )
			if key then
				skins[ key ] = skinId
			end

			-- previous version used only skin name as a key
			local skinInfo = mount.GetSkinInfo( skinId )
			if skinInfo then
				skins[ userMods.FromWString( skinInfo.name ) ] = skinId
			end
		end
	end
	return skins
end

function LoadKeyBinding( build, isMouseReaction )
	if object.IsInCombat(avatar.GetId()) then
		Chat(Localization:GetText("inFight"), "LogColorRed", 16)
		return
	end
	
	if isMouseReaction then GMAuto.cancel() end
	local data = build.binding_ng
	if avatar.LoadActionPanel and ((type(data) == "string" and data ~= "") or
		(type(data) == "table" and next(data) ~= nil and avatar.GetClass() == "WARLOCK")) then
		if isMouseReaction then
			Chat(Localization:GetText("startKeyBinding"))
		else
			if GMAuto.queue(build) then return end
			Chat(Localization:GetText("clickAgain"))
			return
		end
		--This method is only allowed in the mouse reaction
		avatar.LoadActionPanel( avatar.GetClass(), avatar.GetActiveBuild(), build.binding_ng )
		GMAuto.watch(build)
	else
		-- A link imported without a panel must never clear the current one.
		local saved = false
		if type(build.binding) ~= "table" then return end
		for i = 0, math.min(avatar.GetMaxActionCount(), 101) - 1 do
			local action = build.binding[i]
			if type(action) == "table" and action.type and action.name then saved = true break end
		end
		if not saved then return end
		Chat(Localization:GetText("startKeyBinding"))
		-- Collect objects that can be bound to the action panel. If an item isn't in the player's
		-- inventory anymore it won't get bound, but there seems to be no way of locating it.
		local spells = CollectObjectIds(
			avatar.GetSpellBook(), avatar.GetSpellInfo or spellLib.GetDescription)  -- AO 5.0
		local items = CollectItemIds()
		local emotes = CollectObjectIds( avatar.GetEmotes(), avatar.GetEmoteInfo )
		local mountSkins = CollectMountSkinIds()
	
		local actionsCount = avatar.GetMaxActionCount()
		for i = 0, actionsCount - 1 do
			local action = build.binding[ i ]
			if not build.binding[ i ] then
				avatar.UnBindFromActionPanel( i )
			elseif action.type == ACTION_TYPE_SPELL then
				if spells[ action.name ] then
					avatar.BindSpellToActionPanel( spells[ action.name ], i )
				else
					avatar.UnBindFromActionPanel( i )
				end
			elseif action.type == ACTION_TYPE_ITEM then
				if items[ action.name ] then
					avatar.BindItemToActionPanel( items[ action.name ], i )
				else
					avatar.UnBindFromActionPanel( i )
				end
			elseif action.type == ACTION_TYPE_EMOTE then
				if emotes[ action.name ] then
					avatar.BindEmoteToActionPanel( emotes[ action.name ], i )
				else
					avatar.UnBindFromActionPanel( i )
				end
			elseif action.type == ACTION_TYPE_MOUNT then
				if mountSkins[ action.name ] then
					avatar.BindMountSkinToActionPanel( mountSkins[ action.name ], i )
				else
					avatar.UnBindFromActionPanel( i )
				end
			elseif action.type == ACTION_TYPE_MOUNT_METAMORPH then
				if mount.GetMetamorph() then
				  avatar.BindMountMetamorphToActionPanel( i )
				else
				  avatar.UnBindFromActionPanel( i )
				end
			end
		end
	end
	common.SendEvent( "BUILD_MANAGER_LOAD_BUILD", { binding = build.binding } )
	
	Chat(Localization:GetText("endKeyBinding"))
end

