-- The Choose Quest Item window: the quest items one of your bots can use. A click makes that bot use the item on your target. The window stays on its bot when you change target.
-- It whispers "qitem ?" to the bot, which answers with one whisper per item, "Quest item: <link>" with "x<count>" behind it for a stack, or with NOTHING. A click whispers "qitem <link>" with the link just as the bot sent it.

local NOTHING = "I have no quest items I can use.";
local WIDTH = 360;
local TOP = 66;
local ROWS = 8;
local ROW_HEIGHT = 36;
local BAR_WIDTH = 28;        -- kept free for the scroll bar
local ANSWER_WAIT = 4;       -- seconds without an answer before the window says so
local LISTEN = 2;            -- seconds after the first answer in which more items are read
local FETCH_EVERY = 5;       -- seconds before the server is asked again for an item the client does not know
local LOOK_EVERY = 1;        -- seconds between two looks whether such an item has become known

local WHITE = {0.95, 0.94, 0.90};
local SOFT = {0.73, 0.71, 0.67};

local window;
local owner;                 -- the bot's name
local items = {};            -- in the bot's order: what TofuBotItemParts.PaintCell needs, and link, name, and color from the whisper
local listenUntil;           -- nil once no more answers are expected
local answered = false;
local lookAt;
local fetchedAt = {};        -- by item id

local function ReadItem(text)
	local link, color, entry, name, rest = string.match(text, "^Quest item: (|c(%x+)|Hitem:(%d+)[^|]*|h%[(.-)%]|h|r)(.*)$");
	if not link then
		return nil;
	end
	return {
		link = link, name = name, color = "|c" .. color,
		entry = tonumber(entry), count = tonumber(string.match(rest, "^x(%d+)")) or 1,
		flags = 0, enchant = 0, gem1 = 0, gem2 = 0, gem3 = 0, random = 0, factor = 0,
	};
end

local function ColoredName(item)
	local _, _, quality = GetItemInfo(item.entry);
	local known = quality and ITEM_QUALITY_COLORS[quality];
	return (known and known.hex or item.color) .. item.name .. "|r";
end

-- The client asks the server for an item it does not know when a tooltip shows it.
local function Fetch(item)
	local now = GetTime();
	if fetchedAt[item.entry] and now - fetchedAt[item.entry] < FETCH_EVERY then
		return;
	end
	fetchedAt[item.entry] = now;
	window.fetcher:SetOwner(UIParent, "ANCHOR_NONE");
	window.fetcher:SetHyperlink("item:" .. item.entry);
end

local function EnterRow(row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT");
	if GetItemInfo(row.item.entry) then
		GameTooltip:SetHyperlink(TofuBotItemParts.LinkString(row.item));
	else
		-- The item's own tooltip would ask the server again each time the row is painted.
		GameTooltip:SetText(ColoredName(row.item));
	end
	GameTooltip:AddLine("Left-click: " .. owner .. " uses it on your current target.", 0.65, 0.55, 0, 1);
	GameTooltip:Show();
end

local function HideTip()
	GameTooltip:Hide();
end

local function ClickRow(row)
	TofuBot.SendLines({"qitem " .. row.item.link}, "WHISPER", owner);
end

local function EmptyText()
	if #items > 0 then
		return "";
	elseif answered then
		return owner .. " has no quest item it can use.";
	elseif listenUntil then
		return "Loading...";
	end
	return owner .. " did not answer.";
end

local function Refresh()
	window.who:SetText("For " .. owner .. " only.");
	window.empty:SetText(EmptyText());
	-- The update first: it moves the offset when the list has become shorter.
	FauxScrollFrame_Update(window.scroll, #items, ROWS, ROW_HEIGHT);
	local offset = FauxScrollFrame_GetOffset(window.scroll);
	local known = true;
	for i, row in ipairs(window.rows) do
		local item = items[i + offset];
		row.item = item;
		if item then
			if not TofuBotItemParts.PaintCell(row.cell, item) then
				known = false;
				Fetch(item);
			end
			row.text:SetText(ColoredName(item));
			row:Show();
			if GameTooltip:IsOwned(row) then
				EnterRow(row);
			end
		else
			row:Hide();
		end
	end
	lookAt = not known and GetTime() + LOOK_EVERY or nil;
end

local function Ask()
	items, answered, listenUntil = {}, false, GetTime() + ANSWER_WAIT;
	TofuBot.SendLines({"qitem ?"}, "WHISPER", owner);
	Refresh();
end

local function OnWhisper(text)
	local item = ReadItem(text);
	if not item and text ~= NOTHING then
		return;
	end
	if not answered then
		answered, listenUntil = true, GetTime() + LISTEN;
	end
	if item then
		table.insert(items, item);
	end
	Refresh();
end

-- ---------------- The window

local function BuildRow(parts, box, i)
	local row = CreateFrame("Button", nil, box);
	row:SetPoint("TOPLEFT", box, "TOPLEFT", 2, -2 - (i - 1) * ROW_HEIGHT);
	row:SetWidth(WIDTH - 36 - BAR_WIDTH);
	row:SetHeight(ROW_HEIGHT);
	row:SetFrameLevel(window.scroll:GetFrameLevel() + 2);
	local light = row:CreateTexture(nil, "HIGHLIGHT");
	light:SetTexture(0.35, 0.33, 0.46, 0.4);
	light:SetAllPoints(row);
	row.cell = TofuBotItemParts.Cell(row, {});
	row.cell:SetPoint("LEFT", row, "LEFT", 2, 0);
	row.cell:EnableMouse(false); -- the whole row is the button
	row.text = parts.Text(row, 12, WHITE);
	row.text:SetPoint("LEFT", row.cell, "RIGHT", 8, 0);
	row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0);
	row.text:SetHeight(ROW_HEIGHT);
	row:SetScript("OnClick", ClickRow);
	row:SetScript("OnEnter", EnterRow);
	row:SetScript("OnLeave", HideTip);
	return row;
end

local function BuildRefresh(parts)
	local button = CreateFrame("Button", nil, window);
	button:SetWidth(80);
	button:SetHeight(22);
	button:SetPoint("TOPRIGHT", window, "TOPRIGHT", -16, -38);
	parts.Flat(button, 0.11, 0.11, 0.15, {0.43, 0.42, 0.38});
	local light = button:CreateTexture(nil, "HIGHLIGHT");
	light:SetTexture(1, 0.82, 0, 0.15);
	light:SetAllPoints(button);
	local text = parts.Text(button, 12, WHITE, "CENTER");
	text:SetPoint("CENTER", button, "CENTER", 0, 0);
	text:SetText("Refresh");
	button:SetScript("OnClick", Ask);
end

local function OnUpdate()
	local now = GetTime();
	if listenUntil and now > listenUntil then
		listenUntil = nil;
		Refresh();
	elseif lookAt and now >= lookAt then
		Refresh();
	end
end

local function Build()
	local parts = TofuBotWindowParts;
	window = parts.Window("TofuBotQuestItems", "Choose Quest Item", WIDTH, TOP + ROWS * ROW_HEIGHT + 4 + 40, "Target a mob or NPC, then click an item.");
	window.who = parts.Text(window, 12, WHITE);
	window.who:SetPoint("TOPLEFT", window, "TOPLEFT", 18, -42);
	BuildRefresh(parts);
	window.fetcher = CreateFrame("GameTooltip", "TofuBotQuestItemsFetcher", UIParent, "GameTooltipTemplate");

	local box = CreateFrame("Frame", nil, window);
	box:SetPoint("TOPLEFT", window, "TOPLEFT", 16, -TOP);
	box:SetWidth(WIDTH - 32);
	box:SetHeight(ROWS * ROW_HEIGHT + 4);
	parts.Flat(box, 0.01, 0.01, 0.02, {0.29, 0.28, 0.25});
	window.empty = parts.Text(box, 12, SOFT, "CENTER");
	window.empty:SetPoint("TOP", box, "TOP", 0, -40);
	window.scroll = CreateFrame("ScrollFrame", "TofuBotQuestItemsScroll", box, "FauxScrollFrameTemplate");
	window.scroll:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -3);
	window.scroll:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -26, 3);
	window.scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, Refresh);
	end);
	window.rows = {};
	for i = 1, ROWS do
		window.rows[i] = BuildRow(parts, box, i);
	end

	window:RegisterEvent("CHAT_MSG_WHISPER");
	window:SetScript("OnEvent", function(self, event, text, sender)
		if listenUntil and sender == owner and self:IsShown() then
			OnWhisper(text);
		end
	end);
	window:SetScript("OnUpdate", OnUpdate);
end

-- ---------------- Used by the bar

function TofuBotShowQuestItems()
	local target = TofuBot.TargetIsBot() and UnitName("target") or nil;
	if window and window:IsShown() and (target == nil or target == owner) then
		window:Hide();
		return;
	end
	local missing = TofuBot.MissingBot();
	if missing then
		TofuBot.Print(missing);
		return;
	end
	if not window then
		Build();
	end
	owner = target;
	Ask();
	window:Show();
end

function TofuBotHideQuestItems()
	if window then
		window:Hide();
	end
end
