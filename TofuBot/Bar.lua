-- The bar: one button per slot, the close button, the arrow that switches between the short and the full bar, the flyout over a slot, and the tooltip of every command.
-- A left click, or the slot's key, runs the button on the slot. A right click on a slot opens its flyout; a right click in the flyout puts that button on the slot.

local BAR_HEIGHT = 44;
local MARGIN = 6;
local SIZE = 32;
local PITCH = 36;
local ARROW_SIZE = 16;
local MENU_PITCH = 34;
local MENU_ROWS = 10;        -- a flyout with more buttons gets another column
local MENU_GAP = 8;          -- from the slot to its flyout, so the flyout clears the bar's edge
local FIRST_RIGHT, FIRST_BOTTOM = 230, 100; -- a new character's bar: from the right edge of the screen to the short bar, and from the bottom

local GOLD = {1, 0.82, 0};
local WHITE = {1, 1, 1};
local GREY = {0.62, 0.61, 0.58};
local TEAL = {0.35, 0.80, 0.78};
local DARK_GOLD = {0.65, 0.55, 0};
local RED = {1, 0.3, 0.3};

-- By the type numbers of Commands.lua; a command's own targeting replaces it.
local BOT_OR_GROUP = "Goes to the target bot only, or to the whole group if no bot is targeted.";
local TARGETING = {
	[2] = "Target one of your group's bots first.",
	[3] = "Needs a target. Sent to the whole group.",
	[4] = "Sent to the whole group.",
	[5] = BOT_OR_GROUP,
	[6] = BOT_OR_GROUP,
};
local RIGHT_CLICK = {
	slot = "Right-click for more buttons",
	menu = "Right-click to put it on the bar",
	close = "Right-click to close the bar too",
};

local slotButtons = {};
local menuButtons = {};

-- ---------------- Tooltip

local function AddLine(text, color)
	if text then
		GameTooltip:AddLine(text, color[1], color[2], color[3], 1);
	end
end

local function LeftClickText(command)
	if command.clickText then
		return command.clickText;
	elseif command.realize then
		return "Left-click to open or close the window";
	elseif command.confirm then
		return "Left-click to send it; you are asked first";
	end
	return "Left-click to send it";
end

-- place: "slot", "menu" (a flyout), "window" (a button in a window), or "close" (the bar's close button).
function TofuBot.CommandTooltip(owner, id, place)
	local command = TofuBotCommandById[id];
	GameTooltip:SetOwner(owner, place == "window" and "ANCHOR_TOPRIGHT" or "ANCHOR_RIGHT");
	AddLine(command.title, GOLD);
	AddLine(command.family, GREY);
	AddLine(command.targeting or TARGETING[command.type], TEAL);
	AddLine(command.help, WHITE);
	AddLine(command.detail, GREY);
	if command.todo then
		AddLine("Not built yet.", RED);
	else
		AddLine(LeftClickText(command), DARK_GOLD);
		if place ~= "slot" or #TofuBotSlotByKey[command.slot].commands > 1 then
			AddLine(RIGHT_CLICK[place], DARK_GOLD);
		end
	end
	GameTooltip:Show();
end

local function ShowTip(button)
	TofuBot.CommandTooltip(button, button.command.id, button.place);
end

local function HideTip()
	GameTooltip:Hide();
end

-- ---------------- Buttons

local function NewButton(name, parent, place, click)
	local button = CreateFrame("Button", name, parent);
	button.place = place;
	button:SetWidth(SIZE);
	button:SetHeight(SIZE);
	button.icon = button:CreateTexture(nil, "BACKGROUND");
	button.icon:SetAllPoints(button);
	button.badge = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall");
	button.badge:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 2);
	button:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress");
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD");
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp");
	button:SetScript("OnClick", click);
	button:SetScript("OnEnter", ShowTip);
	button:SetScript("OnLeave", HideTip);
	return button;
end

local function Paint(button, command)
	button.command = command;
	local cut = command.texture and 0 or 0.08; -- the game's icons have a border of their own
	button.icon:SetTexture(command.texture or TofuBot.IconPath(command.icon));
	button.icon:SetTexCoord(cut, 1 - cut, cut, 1 - cut);
	local shade = command.todo and 0.45 or 1;
	button.icon:SetDesaturated(command.todo and 1 or nil);
	button.icon:SetVertexColor(shade, shade, shade);
	local badge = command.badge or "";
	button.badge:SetFontObject(tonumber(badge) and NumberFontNormalLarge or NumberFontNormalSmall);
	button.badge:SetText(badge);
	if GameTooltip:IsOwned(button) then
		ShowTip(button);
	end
end

local function PaintSlot(button)
	Paint(button, TofuBotCommandById[TofuBotCommandBarConfig[button.slot.key] or button.slot.default]);
end

local function PaintKeys()
	for _, button in ipairs(slotButtons) do
		local key = GetBindingKey("CLICK " .. button:GetName() .. ":LeftButton");
		button.key:SetText(key and GetBindingText(key, "KEY_", 1) or "");
	end
end

-- ---------------- The bar and its flyout

local bar = CreateFrame("Frame", "TofuBotFrame");
bar:Hide();
bar:SetFrameStrata("LOW");
bar:SetHeight(BAR_HEIGHT);
bar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = false, edgeSize = 16, insets = {left = 4, right = 4, top = 4, bottom = 4}});
bar:SetBackdropColor(0, 0, 0, 0.2);
bar:EnableMouse(true);
bar:SetMovable(true);
bar:RegisterForDrag("LeftButton");

-- The place is kept in TofuBotCharConfig alone. Moving a frame makes the client keep it in its layout cache too, so that is turned off after every move.
local function StopDrag()
	if not bar.dragging then
		return;
	end
	bar.dragging = nil;
	bar:StopMovingOrSizing();
	bar:SetUserPlaced(false);
	TofuBotCharConfig.left, TofuBotCharConfig.bottom = bar:GetLeft(), bar:GetBottom();
end

bar:SetScript("OnDragStart", function()
	bar.dragging = true;
	bar:StartMoving();
end);
bar:SetScript("OnDragStop", StopDrag);

local menu = CreateFrame("Frame", nil, bar);
menu:Hide();
menu:SetFrameStrata("HIGH");
menu:SetWidth(SIZE);
menu:SetHeight(SIZE);

-- A bar hidden in the middle of a drag would stay on the cursor.
bar:SetScript("OnHide", function()
	StopDrag();
	menu:Hide();
end);

local function ClickMenu(button, click)
	if click == "RightButton" then
		TofuBotCommandBarConfig[menu.owner.slot.key] = button.command.id;
		menu:Hide();
		PaintSlot(menu.owner);
	else
		TofuBot.Click(button.command.id);
	end
end

local function OpenMenu(owner)
	local commands = owner.slot.commands;
	menu.owner = owner;
	menu:ClearAllPoints();
	menu:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, MENU_GAP);
	for i = #menuButtons + 1, #commands do
		local button = NewButton(nil, menu, "menu", ClickMenu);
		button:SetPoint("BOTTOMLEFT", menu, "BOTTOMLEFT", math.floor((i - 1) / MENU_ROWS) * MENU_PITCH, (i - 1) % MENU_ROWS * MENU_PITCH);
		menuButtons[i] = button;
	end
	for i, button in ipairs(menuButtons) do
		if commands[i] then
			Paint(button, commands[i]);
			button:Show();
		else
			button:Hide();
		end
	end
	menu:Show();
end

local function ClickSlot(button, click)
	if click ~= "RightButton" then
		TofuBot.Click(button.command.id);
		return;
	end
	local open = menu:IsShown() and menu.owner == button;
	menu:Hide();
	if not open and #button.slot.commands > 1 then
		OpenMenu(button);
	end
end

for i, slot in ipairs(TofuBotSlots) do
	local button = NewButton("TofuBotCommandButton" .. i, bar, "slot", ClickSlot);
	button.slot = slot;
	button:SetPoint("LEFT", bar, "LEFT", MARGIN + (i - 1) * PITCH, 0);
	button.key = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall");
	button.key:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -2);
	slotButtons[i] = button;
end

local close = NewButton("TofuBotCommandButtonFunc", bar, "close", function(button, click)
	if click == "RightButton" then
		TofuBot.CloseBar();
	else
		TofuBot.Click(button.command.id);
	end
end);

local arrow = CreateFrame("Button", nil, bar);
arrow:SetWidth(ARROW_SIZE);
arrow:SetHeight(ARROW_SIZE);
arrow:SetPoint("RIGHT", bar, "RIGHT", -MARGIN, 0);
arrow.icon = arrow:CreateTexture(nil, "ARTWORK");
arrow.icon:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow");
arrow.icon:SetAllPoints(arrow);

local function WidthFor(count)
	return MARGIN + count * PITCH + SIZE + MARGIN + ARROW_SIZE + MARGIN;
end

-- Where the bar was dropped, or the first place, moved as far as the screen needs; the saved place stays as it is. The bar's own edges are never read here: at login they can still be old ones.
-- Without a parent the bar is measured in unscaled units, so the screen has to be too.
local function Place(width)
	local scale = UIParent:GetEffectiveScale();
	local screenWidth, screenHeight = UIParent:GetWidth() * scale, UIParent:GetHeight() * scale;
	local left = TofuBotCharConfig.left or screenWidth - FIRST_RIGHT - WidthFor(TofuBotShortBarSlots);
	local bottom = TofuBotCharConfig.bottom or FIRST_BOTTOM;
	bar:ClearAllPoints();
	bar:SetPoint("BOTTOMLEFT", nil, "BOTTOMLEFT", math.max(0, math.min(left, screenWidth - width)), math.max(0, math.min(bottom, screenHeight - BAR_HEIGHT)));
end

local function LayOut()
	local count = TofuBotCharConfig.expanded and #TofuBotSlots or TofuBotShortBarSlots;
	local width = WidthFor(count);
	Place(width);
	bar:SetWidth(width);
	bar:SetHeight(BAR_HEIGHT);
	for i, button in ipairs(slotButtons) do
		if i <= count then
			button:Show();
		else
			button:Hide();
		end
	end
	close:SetPoint("LEFT", bar, "LEFT", MARGIN + count * PITCH, 0);
	if TofuBotCharConfig.expanded then
		arrow.icon:SetTexCoord(1, 0, 0, 1);
	else
		arrow.icon:SetTexCoord(0, 1, 0, 1);
	end
end

local function ShowArrowTip()
	GameTooltip:SetOwner(arrow, "ANCHOR_RIGHT");
	AddLine(TofuBotCharConfig.expanded and "Show fewer slots" or "Show all slots", GOLD);
	GameTooltip:Show();
end

arrow:SetScript("OnEnter", ShowArrowTip);
arrow:SetScript("OnLeave", HideTip);
arrow:SetScript("OnClick", function()
	TofuBotCharConfig.expanded = not TofuBotCharConfig.expanded;
	menu:Hide();
	LayOut();
	-- The arrow has moved away from the cursor.
	HideTip();
end);

-- ---------------- Showing and hiding

-- The bar has no parent that would hide it with the rest of the interface, so this frame tells it.
local interface = CreateFrame("Frame", nil, UIParent);

local function ShowIfWanted()
	if interface:IsVisible() and not TofuBotCharConfig.hidden then
		bar:Show();
	else
		bar:Hide();
	end
end

function TofuBot.ShowBar()
	TofuBotCharConfig.hidden = nil;
	ShowIfWanted();
end

function TofuBot.CloseBar()
	TofuBotCloseWindows();
	TofuBotCharConfig.hidden = true;
	ShowIfWanted();
	TofuBot.Print("The bar is closed. Click the TofuBot button by the minimap, or type /tofubot, to show it again.");
end

function TofuBot.ToggleBar()
	if TofuBotCharConfig.hidden then
		TofuBot.ShowBar();
	else
		TofuBot.CloseBar();
	end
end

function TofuBot.StartBar()
	for _, button in ipairs(slotButtons) do
		PaintSlot(button);
	end
	Paint(close, TofuBotCloseCommand);
	PaintKeys();
	bar:SetUserPlaced(false);
	LayOut();
	interface:SetScript("OnShow", ShowIfWanted);
	interface:SetScript("OnHide", function() bar:Hide(); end);
	interface:RegisterEvent("UPDATE_BINDINGS");
	-- Once more when the world is there, in case the client has moved the bar to a place in its layout cache.
	interface:RegisterEvent("PLAYER_ENTERING_WORLD");
	interface:SetScript("OnEvent", function(self, event)
		if event == "PLAYER_ENTERING_WORLD" then
			self:UnregisterEvent(event);
			LayOut();
		else
			PaintKeys();
		end
	end);
	ShowIfWanted();
end

-- ---------------- Named by the realize field in Commands.lua

function TofuBotToggleFormationDistance(id)
	local missing = TofuBot.MissingGroup();
	if missing then
		TofuBot.Print(missing);
		return;
	end
	TofuBotSetFormationWide(not TofuBotFormationWide);
	TofuBot.SendLines({"formation " .. (TofuBotFormationWide and "wide" or "close")}, "PARTY");
	for _, buttons in ipairs({slotButtons, menuButtons}) do
		for _, button in ipairs(buttons) do
			if button.command.id == id then
				Paint(button, button.command);
			end
		end
	end
end

function TofuBotCloseWindows()
	menu:Hide();
	TofuBotHideInviteWindows();
	TofuBotHideFamilies();
	TofuBotHideAutoBehaviors();
	TofuBotHideProfession();
	TofuBotHideInventory();
	TofuBotHideStrategyEditor();
	TofuBotHideSpellbook();
	TofuBotHideQuestItems();
end
