Global( "LastAoPanelParams", nil )

local ShowInSimpleListOnlyMyClass = true
local ListInClassMode = false
local ListButton = mainForm:GetChildChecked( "ListButton", true )
ListButton:SetVal("button_label", userMods.ToWString( ListInClassMode and "Bc" or "B" )) 

local menuGlobal = nil

local MainMenuDesc = mainForm:GetChildChecked( "SaveBuildTemplate", false ):GetWidgetDesc()
local WikiLinkDesc = mainForm:GetChildChecked( "WikiLinkEdit", false ):GetWidgetDesc()

----------------------------------------------------------------------------------------------------
-- AddonManager support

function onMemUsageRequest( params )
	common.SendEvent( "U_EVENT_ADDON_MEM_USAGE_RESPONSE",
		{ sender = common.GetAddonName(), memUsage = gcinfo() } )
end

function onToggleDND( params )
	if params.target == common.GetAddonName() then
		DnD:Enable( ListButton, params.state )
	end
end

function onToggleVisibility( params )
	if params.target == common.GetAddonName() then
		mainForm:Show( params.state == true )
	end
end

function onInfoRequest( params )
	if params.target == common.GetAddonName() then
		common.SendEvent( "SCRIPT_ADDON_INFO_RESPONSE", {
			sender = params.target,
			desc = "",
			showDNDButton = true,
			showHideButton = true,
			showSettingsButton = false,
		} )
	end
end

----------------------------------------------------------------------------------------------------
-- AOPanel support

local IsAOPanelEnabled = GetConfig( "EnableAOPanel" ) or GetConfig( "EnableAOPanel" ) == nil

function onAOPanelStart( params )
	if IsAOPanelEnabled then
		local SetVal = { val = userMods.ToWString( ListInClassMode and "Bc" or "B" ) }
		local params = { header = SetVal, ptype = "button", size = 32 }
		common.SendEvent( "AOPANEL_SEND_ADDON",
			{ name = common.GetAddonName(), sysName = common.GetAddonName(), param = params } )

		ListButton:Show( false )
	end
end

function onAOPanelLeftClick( params )
	if params.sender == common.GetAddonName() then
		LastAoPanelParams = params
		onShowList(LastAoPanelParams)
	else
		hideMainMenu()
	end
end

function onAOPanelRightClick( params )
	if params.sender == common.GetAddonName() then
		local SetVal = { val = userMods.ToWString( ListInClassMode and "B" or "Bc" )}
		common.SendEvent( "AOPANEL_UPDATE_ADDON", { sysName = common.GetAddonName(), header = SetVal } )
		ListInClassMode = not ListInClassMode
		SaveListMode(ListInClassMode)
		hideMainMenu()
	end
end

function RightClick(param)
	ListButton:SetVal("button_label", userMods.ToWString( ListInClassMode and "B" or "Bc" )) 
	ListInClassMode = not ListInClassMode
	SaveListMode(ListInClassMode)
	hideMainMenu()
end

function onAOPanelChange( params )
	if params.state == ADDON_STATE_NOT_LOADED and string.find(params.name, "AOPanel") then
		ListButton:Show( true )
	end
end

function enableAOPanelIntegration( enable )
	IsAOPanelEnabled = enable
	SetConfig( "EnableAOPanel", enable )

	if enable then
		onAOPanelStart()
	else
		ListButton:Show( true )
	end
end

----------------------------------------------------------------------------------------------------
-- Stats distribution
-- Adds a slash command "/стат" with 1 or more parameters of the form:
-- <letter>=<number> (make a stat equal to <number>)
-- <letter>+<number> (add <number> points to stat)
-- <letter>++ (put all remaining points into stat)
-- where <letter> is the first letter of the stat name
-- Example:
-- /стат и=720 у+40 р++
-- this makes intuition equal to 720, adds 40 points to precision and puts all the rest into intelligence

-- first letter -> corresponding stat
local statIdTable = {}
if avatar.GetSpellInfo then -- AO 4.0
	statIdTable = {
		[ "\243" ] = INNATE_STAT_PRECISION, -- удача о_ќ
		[ "\241" ] = INNATE_STAT_STRENGTH, -- сила
		[ "\242" ] = INNATE_STAT_MIGHT, -- точность -_-
		[ "\235" ] = INNATE_STAT_DEXTERITY, -- ловкость
		[ "\240" ] = INNATE_STAT_INTELLECT, -- разум
		[ "\232" ] = INNATE_STAT_INTUITION, -- интуици€
		[ "\228" ] = INNATE_STAT_SPIRIT -- дух
	}
else
	statIdTable = {
		[ "\236" ] = ENUM_InnateStats_Plain, -- мастерство
		[ "\240" ] = ENUM_InnateStats_Rage, -- решимость
		[ "\225" ] = ENUM_InnateStats_Finisher, -- беспощадность
		[ "\255" ] = ENUM_InnateStats_Lethality, -- €рость
		[ "\241" ] = ENUM_InnateStats_Vitality, -- стойкость
		[ "\226" ] = ENUM_InnateStats_Will, -- вол€
		[ "\234" ] = ENUM_InnateStats_Lifesteal, -- кровожадность
		[ "\251" ] = ENUM_InnateStats_Endurance, -- выдержка
	}
end

function multByTalents( statId, arg )
	if not avatar.GetSpellInfo then -- AO 5.0
		return math.ceil(arg)
	end

	-- calculate stat multiplier from talents
	-- x points put into stat add x*statMultiplier points
	local equipBonus = avatar.GetInnateStats()[ statId ].base + avatar.GetInnateStats()[ statId ].equipment
	local talentBonus = avatar.GetInnateStats()[ statId ].talents

	local fairyInfo = unit.GetFairyInfo( avatar.GetId() )
	if fairyInfo ~= nil and fairyInfo.bonusStat == statId then
		talentBonus = talentBonus - fairyInfo.bonusStatValue
		equipBonus = equipBonus + fairyInfo.bonusStatValue
	end

	if avatar.GetContainerItem( DRESS_SLOT_TRINKET, ITEM_CONT_EQUIPMENT ) ~= nil then
		talentBonus = talentBonus - guild.GetTabardBonus().characteristicPercent
	end

	local statMultiplier = ( equipBonus + talentBonus ) / equipBonus
	return math.floor( arg / statMultiplier + 0.5 )
end

-- Parse a slash command
function onSlashCommand( params )
	local iter = string.gmatch( userMods.FromWString( params.text ), "[^%s]+")

	local cmd = iter()
	if cmd == "/buildmanager" or cmd == "\\buildmanager" then
		local _, _, option, value = string.find( iter(), "(%w*)=(%w*)" )
		if option == "aopanel" then
			enableAOPanelIntegration( value == "true" )
		end
		return
	elseif cmd ~= "/\241\242\224\242" and cmd ~= "\\\241\242\224\242" then
		return
	end

	local commands = {}
	for w in iter do
		local _, _, stat, op, arg = string.find( w, "^([\192-\255])([+=]+)(%d*)" )

		local statId = statIdTable[ stat ]
		if statId then
			local toAdd = 0
			if op == "++" then
				toAdd = avatar.GetFreeStatPointsToDistribute()
			elseif op == "+" then
				toAdd = multByTalents( statId, arg )
			elseif op == "=" then
				toAdd = multByTalents( statId, arg - avatar.GetInnateStats()[ statId ].effective )
			end
			toAdd = math.min( toAdd, avatar.GetFreeStatPointsToDistribute() )

			avatar.ImproveInnateStat( statId, toAdd )
		end
	end
	avatar.DistributeStatPoints()
end

----------------------------------------------------------------------------------------------------


local BuildsMenu = nil
local ClassMenu = nil

function onSaveBuild( params )
	local wtEdit = params.widget:GetParent():GetChildChecked( "BuildNameEdit", true )
	local text = userMods.FromWString( wtEdit:GetText() )

	if text ~= "" then
		if string.find( text, "http" ) then
			local build = ImportBuild( text )
			if build then
				LoadBuild( build )
			end
			onShowList(LastAoPanelParams)
		else
			SaveCurrentBuild( text )
			onShowList(LastAoPanelParams)
			onShowList(LastAoPanelParams)
		end
	end
end

function createLinkEdit( aParent, aBuild, aClass )
	local linkEdit = aParent:CreateChildByDesc( WikiLinkDesc )
	linkEdit:SetText( userMods.ToWString( ExportBuild( aBuild, aClass ) ) )
	return linkEdit
end

function getBuildIndex( build )
	for i = 1, table.getn( BuildsTable ) do
		if BuildsTable[i] == build then
			return i
		end
	end
end

function getBuildIndexByClass( aBuild )
	local cnt = 1
	for _, currBuild in ipairs( BuildsTable ) do
		if aBuild.class == currBuild.class then 
			if currBuild == aBuild then
				return cnt
			end
			cnt = cnt + 1
		end
	end
end

function hideMainMenu()
	if ClassMenu and ClassMenu:IsValid() then
		DestroyMenu( ClassMenu )
		ClassMenu = nil 
	end
end

function CreateSubMenu(ClassName)
	local SubMenu = {}
	
	for i, v in ipairs( BuildsTable ) do
		local build = BuildsTable[i]
		if ClassName == nil or v.class == clTable[ClassName] then
			local MenuName = v.name 
			table.insert( SubMenu, {
				name = userMods.ToWString( MenuName ),
				isDNDEnabled = true,
				onActivate = function() LoadBuild( build ) hideMainMenu() end,
				buildIndex = build,
				submenu = {
					{ name = Localization:GetText( "learn" ),
						onActivate = function(wdg) LearnBuild( build, false ) return true end },
					{ name = Localization:GetText( "bindToPanel" ),
						onActivate = function(wdg) LoadKeyBinding( build, true ) hideMainMenu() end },
					{ name = Localization:GetText( "rename" ),
						onActivate = function(wdg) onRenameBuild( build ) end },
					{ name = Localization:GetText( "delete" ),
						onActivate = function(wdg) DeleteBuild( getBuildIndex( build ) ); onShowList(LastAoPanelParams); onShowList(LastAoPanelParams) end },
					{ name = Localization:GetText( "update" ),
						onActivate = function(wdg) UpdateBuild( getBuildIndex( build ) ) end },
					{ name = Localization:GetText( "link" ),
						submenu = { { createWidget = function(aParent) return createLinkEdit( aParent, build, v.class ) end } } },
				}
			})
		end
	end
	return SubMenu
end

function onShowList( params )
	if DnD.IsDragging() then
		return
	end
	
	menuGlobal = nil

	if not ClassMenu or not ClassMenu:IsValid() then
		local menu = {}
		
		if ListInClassMode then
			for i, v in pairs( clTable ) do
				local SubMenus = CreateSubMenu(i)
			 	if table.getn(SubMenus) > 0 then table.insert( menu, { name = userMods.ToWString(v),submenu = SubMenus} ) end
			end		
		else
			menu = CreateSubMenu(ShowInSimpleListOnlyMyClass and avatar.GetClass() or nil)
		end

		table.insert( menu, { createWidget = function(aParent) return aParent:CreateChildByDesc( MainMenuDesc ) end } )

		if ListButton:IsVisible() then
			local pos = ListButton:GetPlacementPlain()
			ClassMenu = ShowMenu( { x = pos.posX, y = pos.posY + pos.sizeY }, menu )
		else
			ClassMenu = ShowMenu( { x = params and params.x or 0, y = 32 }, menu )
		end

		ClassMenu:GetChildChecked( "BuildNameEdit", true ):SetFocus( true )
		
		menuGlobal = menu
		
	else
		hideMainMenu()
	end
end

----------------------------------------------------------------------------------------------------
-- Renaming

local RenameBuildIndex = nil
local RenameMenuIndex = nil

function GetMenuItems()
	if ClassMenu then 
		local children = ListInClassMode and (GetChildMenu(ClassMenu) and GetChildMenu(ClassMenu):GetNamedChildren() or {}) or ClassMenu:GetNamedChildren()
		table.sort( children,
			function( a, b )
				if a:GetName() == "ItemEditTemplate" then return false end
				if b:GetName() == "ItemEditTemplate" then return true end
				return a:GetPlacementPlain().posY < b:GetPlacementPlain().posY
			end )
		return children
	else
		return nil
	
	end
end

function onRenameBuild( build )
	if RenameBuildIndex then
		onRenameCancel()
	end

	RenameBuildIndex = getBuildIndex( build )
	RenameMenuIndex = (ShowInSimpleListOnlyMyClass or ListInClassMode) and getBuildIndexByClass(build) or RenameBuildIndex
	local item = GetMenuItems()[ RenameMenuIndex ]
	item:Show( false )
	local menu = ListInClassMode and GetChildMenu(ClassMenu) or ClassMenu
	local edit = menu:GetChildChecked( "ItemEditTemplate", false )
	edit:SetText( userMods.ToWString( build.name ) )
	edit:SetPlacementPlain( item:GetPlacementPlain() )
	edit:Show( true )
	edit:Enable( true )
	edit:SetFocus( true )
	ClassMenu:GetChildChecked( "BuildNameEdit", true ):SetFocus( false )
end

function onRenameCancel( params )
	local item = GetMenuItems()[ RenameMenuIndex ]
	item:Show( true )
	local menu = ListInClassMode and GetChildMenu(ClassMenu) or ClassMenu
	local edit = menu:GetChildChecked( "ItemEditTemplate", false )
	edit:Show( false )
	edit:Enable( false )

	ClassMenu:GetChildChecked( "BuildNameEdit", true ):SetFocus( true )
	RenameBuildIndex = nil
	RenameMenuIndex = nil
end

function onRenameAccept( params )
	local menu = ListInClassMode and GetChildMenu(ClassMenu) or ClassMenu
	if not menu:IsValid() then
		return
	end
	local edit = menu:GetChildChecked( "ItemEditTemplate", false )
	BuildsTable[ RenameBuildIndex ].name = userMods.FromWString( edit:GetText() )
	SaveBuildsTable()
	RenameBuildIndex = nil
	RenameMenuIndex = nil

	onShowList(LastAoPanelParams)
	onShowList(LastAoPanelParams)
end

function onRenameFocus( params )
	if not params.active then
		onRenameAccept( params )
	end
end

----------------------------------------------------------------------------------------------------
-- DnD support
local DraggedItem = nil
local SettingsIndexDragFrom = nil
local SettingsIndexDragTo = nil
local MenuIndexDragFrom = nil
local MenuIndexDragTo = nil

function IsDragging()
	return DraggedItem ~= nil
end

local function GetClassSubMenu(className)
	for _, classMenu in pairs(menuGlobal) do
		if classMenu.name == className then
			return classMenu.submenu
		end
	end
end

function GetAssociateWithMenuClassName(wdg)
	if ListInClassMode then
		local searchingID = wdg:GetInstanceId()
		for _, classMenu in pairs(menuGlobal) do
			for _, element in ipairs(classMenu.submenu) do
				if element.wdgInstanceId == searchingID then
					return classMenu.name
				end
			end
		end
	end
end

function GetAssociateWithMenuBuild(wdg)
	local searchingID = wdg:GetInstanceId()
	if not ListInClassMode then
		for _, element in ipairs(menuGlobal) do
			if element.wdgInstanceId == searchingID then
				return element.buildIndex
			end
		end
	else
		for _, classMenu in pairs(menuGlobal) do
			for _, element in ipairs(classMenu.submenu) do
				if element.wdgInstanceId == searchingID then
					return element.buildIndex
				end
			end
		end
	end
end

function GetAssociateWithMenuPosBuild(pos, className)
	if not ListInClassMode then
		return menuGlobal[pos].buildIndex
	else
		return GetClassSubMenu(className)[pos].buildIndex
	end
end

function GetMenuBuildElementCnt(className)
	if not ListInClassMode then
		return table.getn(menuGlobal) - 1
	else
		return table.getn(GetClassSubMenu(className))
	end
end


function OnDndPick( params )
	if not IsMyMenuPicked(params.srcId) then
		return
	end
	DraggedItem = params.srcWidget:GetParent()
		
	local children = GetMenuItems()
	if children then
		SettingsIndexDragFrom = getBuildIndex(GetAssociateWithMenuBuild(DraggedItem))

		for i, w in ipairs( children ) do
			if w:GetInstanceId() == DraggedItem:GetInstanceId() then
				MenuIndexDragFrom = i
			end
		end
		if RenameBuildIndex then
			onRenameCancel()
		end

		common.RegisterEventHandler( OnDndDragTo, "EVENT_DND_DRAG_TO" )
		common.RegisterEventHandler( OnDndEnd, "EVENT_DND_DROP_ATTEMPT" )
		common.RegisterEventHandler( OnDndCancelled, "EVENT_DND_DRAG_CANCELLED" )
		DraggedItem:DNDConfirmPickAttempt()
	end
end

function OnDndDragTo( params )
	if not DraggedItem then 
		return
	end
	local posConverter = common.GetPosConverterParams()
	local cursorY = params.posY * posConverter.fullVirtualSizeY / posConverter.realSizeY
	local cursorY = cursorY - DraggedItem:GetParent():GetPlacementPlain().posY

	local children = GetMenuItems()
	local childrenPos = {}
	local dragIndex = nil

	local height = 16
	for i, w in ipairs( children ) do
		if w:GetInstanceId() == DraggedItem:GetInstanceId() then
			dragIndex = i
		end
		childrenPos[ i ] = w:GetPlacementPlain()
		childrenPos[ i ].posY = height
		height = height + childrenPos[ i ].sizeY
	end

	local dragTo = dragIndex
	if cursorY < childrenPos[dragIndex].posY then
		while dragTo > 1 and cursorY < childrenPos[dragTo].posY do
			dragTo = dragTo - 1
		end
	else
		while dragTo < GetMenuBuildElementCnt(GetAssociateWithMenuClassName(DraggedItem)) and cursorY > childrenPos[dragTo].posY + childrenPos[dragTo].sizeY do
			dragTo = dragTo + 1
		end
	end
	MenuIndexDragTo = dragTo
	SettingsIndexDragTo = getBuildIndex(GetAssociateWithMenuPosBuild(dragTo, GetAssociateWithMenuClassName(DraggedItem)))

	table.insert( children, dragTo, table.remove( children, dragIndex ) )

	for i, w in ipairs( children ) do
		w:PlayMoveEffect( w:GetPlacementPlain(), childrenPos[i], 100, EA_MONOTONOUS_INCREASE )
	end
end

function OnDndCancelled( params )
	common.UnRegisterEventHandler( OnDndDragTo, "EVENT_DND_DRAG_TO" )
	common.UnRegisterEventHandler( OnDndEnd, "EVENT_DND_DROP_ATTEMPT" )
	common.UnRegisterEventHandler( OnDndCancelled, "EVENT_DND_DRAG_CANCELLED" )
	if DraggedItem then
		DraggedItem:DNDConfirmDropAttempt()
	end
	
	DraggedItem = nil
	SettingsIndexDragFrom = nil
	SettingsIndexDragTo = nil
	MenuIndexDragFrom = nil
	MenuIndexDragTo = nil
end

function ApplyChangePosition()
	local removingItem = table.remove( BuildsTable, SettingsIndexDragFrom )
	table.insert( BuildsTable, SettingsIndexDragTo, removingItem )
	if not ListInClassMode then
		removingItem = table.remove( menuGlobal, MenuIndexDragFrom )
		table.insert( menuGlobal, MenuIndexDragTo, removingItem )
	else
		local subMenu = GetClassSubMenu(GetAssociateWithMenuClassName(DraggedItem))
		removingItem = table.remove( subMenu, MenuIndexDragFrom )
		table.insert( subMenu, MenuIndexDragTo, removingItem )
	end
end

function OnDndEnd( params )
	local backupSettings = table.clone(BuildsTable)
	local someBroken = false
	if SettingsIndexDragFrom ~= nil and SettingsIndexDragTo ~= nil 
		and SettingsIndexDragTo <= GetTableSize(BuildsTable)
		and SettingsIndexDragFrom > 0 and SettingsIndexDragTo > 0
		and SettingsIndexDragFrom ~= SettingsIndexDragTo 
	then
		if pcall(ApplyChangePosition) then
			SaveBuildsTable()
		else
			--был случай когда "залип" одиночный клик и затем как-то при тасканиях потерлись билды
			--поэтому обернул проверками для сохранения данных
			someBroken = true
		end
	end
	
	OnDndCancelled(params)
	
	if someBroken then
		BuildsTable = backupSettings
		onShowList(g_lastAoPanelParams)
		onShowList(g_lastAoPanelParams)
	end
end

----------------------------------------------------------------------------------------------------

function OnEventSecondTimer()
	NotifyAboutLoadErrors()
end

function Init()
	InitModSave()

	common.RegisterEventHandler( onSlashCommandMetodSave, "EVENT_UNKNOWN_SLASH_COMMAND" )
	

	local lastListMode = userMods.GetGlobalConfigSection( "BM_lastListMode"..GlobalKeyPostfix )
	ListInClassMode = lastListMode and lastListMode.value
	ListButton:SetVal("button_label", userMods.ToWString( ListInClassMode and "Bc" or "B" )) 
	
	LoadBuildsTable()

	DnD.Init( ListButton, ListButton, true )

	common.RegisterEventHandler( onInfoRequest, "SCRIPT_ADDON_INFO_REQUEST" )
	common.RegisterEventHandler( onMemUsageRequest, "U_EVENT_ADDON_MEM_USAGE_REQUEST" )
	common.RegisterEventHandler( onToggleDND, "SCRIPT_TOGGLE_DND" )
	common.RegisterEventHandler( onToggleVisibility, "SCRIPT_TOGGLE_VISIBILITY" )

	common.RegisterEventHandler( onSlashCommand, "EVENT_UNKNOWN_SLASH_COMMAND" )

	common.RegisterEventHandler( onAOPanelStart, "AOPANEL_START" )
	common.RegisterEventHandler( onAOPanelLeftClick, "AOPANEL_BUTTON_LEFT_CLICK" )
	common.RegisterEventHandler( onAOPanelRightClick, "AOPANEL_BUTTON_RIGHT_CLICK" )
	common.RegisterEventHandler( onAOPanelChange, "EVENT_ADDON_LOAD_STATE_CHANGED" )

	common.RegisterReactionHandler( onSaveBuild, "SaveBuildReaction" )
	common.RegisterReactionHandler( onShowList, "ShowBuildsReaction" )
	common.RegisterReactionHandler( RightClick, "RIGHT_CLICK" )
	common.RegisterReactionHandler( onRenameCancel, "RenameCancelReaction" )
	common.RegisterReactionHandler( onRenameAccept, "RenameBuildReaction" )
	common.RegisterReactionHandler( onRenameFocus, "RenameFocusChanged" )
	common.RegisterReactionHandler( onShowList, "WikiEscReaction" )

	common.RegisterEventHandler( OnDndPick, "EVENT_DND_PICK_ATTEMPT" )
	
	common.RegisterEventHandler(OnEventSecondTimer, "EVENT_SECOND_TIMER")
	
	InitMenu()
end

Init()

