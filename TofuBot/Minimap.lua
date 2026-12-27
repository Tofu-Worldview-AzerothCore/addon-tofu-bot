-- The button on the minimap's edge: a click shows or closes the bar, a drag moves the button along the edge. TofuBotMinimapConfig (account) keeps its place as an angle.
-- Addons that collect minimap buttons (Carbonite) take every shown child of Minimap into a window of their own and place it there, so the button leaves its place alone while its parent is not Minimap.

local SIZE = 31;
local FIRST_ANGLE = 225;     -- degrees, counted from the right side against the clock: the lower left
local BEYOND_EDGE = 10;

local button = CreateFrame("Button", "TofuBotMinimapButton", Minimap);
button:SetWidth(SIZE);
button:SetHeight(SIZE);
button:SetFrameStrata("MEDIUM");
button:SetFrameLevel(8);
button:RegisterForClicks("LeftButtonUp", "RightButtonUp");
button:RegisterForDrag("LeftButton");
button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight");

local icon = button:CreateTexture(nil, "BACKGROUND");
icon:SetTexture(TofuBot.IconPath("INV_Gizmo_GoblingTonkController"));
icon:SetTexCoord(0.08, 0.92, 0.08, 0.92);
icon:SetWidth(20);
icon:SetHeight(20);
icon:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -5);

local ring = button:CreateTexture(nil, "OVERLAY");
ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder");
ring:SetWidth(53);
ring:SetHeight(53);
ring:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0);

local function OnMinimap()
	return button:GetParent() == Minimap;
end

local function Place()
	if not OnMinimap() then
		return;
	end
	local angle = math.rad(TofuBotMinimapConfig.angle or FIRST_ANGLE);
	local radius = Minimap:GetWidth() / 2 + BEYOND_EDGE;
	button:ClearAllPoints();
	button:SetPoint("CENTER", Minimap, "CENTER", radius * math.cos(angle), radius * math.sin(angle));
end

local function FollowCursor()
	local x, y = GetCursorPosition();
	local scale = Minimap:GetEffectiveScale();
	local middleX, middleY = Minimap:GetCenter();
	TofuBotMinimapConfig.angle = math.deg(math.atan2(y / scale - middleY, x / scale - middleX));
	Place();
end

local function ShowTip()
	GameTooltip:SetOwner(button, "ANCHOR_LEFT");
	GameTooltip:AddLine("TofuBot", 1, 0.82, 0);
	GameTooltip:AddLine(TofuBotCharConfig.hidden and "Click to show the bot bar" or "Click to close the bot bar and its windows", 1, 1, 1);
	if OnMinimap() then
		GameTooltip:AddLine("Drag to move", 0.62, 0.61, 0.58);
	end
	GameTooltip:Show();
end

button:SetScript("OnEnter", ShowTip);
button:SetScript("OnLeave", function() GameTooltip:Hide(); end);
button:SetScript("OnClick", function()
	TofuBot.ToggleBar();
	ShowTip();
end);
button:SetScript("OnDragStart", function(self)
	if OnMinimap() then
		GameTooltip:Hide();
		self:SetScript("OnUpdate", FollowCursor);
	end
end);
button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil); end);
button:RegisterEvent("PLAYER_LOGIN");
button:SetScript("OnEvent", Place);
