-- The Families window (Tofu Worldview): the accounts that may use each other's characters as bots, and the popup for a request.
-- The server's mod-tofubots-adjustments (BotFamily.cpp) sends what it shows. Requests are ".family ..." commands on the core's addon command channel; the answers are addon whispers with the prefix TofuFamily. Entries of one message are joined with "~", fields with "^".
--   WB<own account>^<1 for a GM>, WF<family ID^name^1 when he founded it^accounts>, WM<family ID^account ID^account^characters^1 founder^1 himself^character it joined with>, WS<owner ID^owner^user ID^user^characters^since^1 when his own are shared>, WI<request>, WO<account ID^character asked for^family>, WE: the whole window.
--   RQ<request>: someone asks him. RX<asker>: that request is gone. CH: something changed.
--   A request is <asker>^<character asked for>^<family, empty for a one-way share>^<its accounts>^<token>. The token goes back with a yes, so it never answers another request than the one on the screen.

local PREFIX = "TofuFamily";
local ROW_HEIGHT = 22;
local WIDTH, HEIGHT = 760, 560;
local GOLD = {1, 0.82, 0};
local WHITE = {0.95, 0.94, 0.90};
local SOFT = {0.73, 0.71, 0.67};
local PICKED = {0.36, 0.29, 0.07};
local GIVES = "use, sell, or destroy what they carry";

local Parts = TofuBotWindowParts;
local Split, Command = Parts.Split, Parts.Command;

local window;
local incoming;                       -- the window being received
local data = {gm = false, own = "", families = {}, members = {}, shares = {}, asks = {}, sent = {}};
local picked;                         -- ID of the family whose accounts are shown
local asks = {};                      -- requests to show as popups, the first one is on the screen

local function Gold(text)
	return "|cffffd100" .. text .. "|r";
end

local function Ask()
	Command("family window");
end

-- ---------------- Popups

local askTimer = CreateFrame("Frame");
askTimer:Hide();

local function ShowAsk()
	askTimer:Show(); -- on the next frame, because a popup cannot be shown again while it is closing
end

local function Answer(word, ask)
	Command("family " .. word .. " " .. ask.asker .. (word == "accept" and " " .. ask.token or ""));
end

local function AnswerFirst(word)
	local ask = table.remove(asks, 1);
	if (ask) then
		Answer(word, ask);
	end
	ShowAsk();
end

local function AskText(ask)
	if (ask.family == "") then
		return Gold(ask.asker) .. " wants to bring " .. Gold(ask.character) .. " along as a bot.\n\nIf you accept, " .. ask.asker .. "'s account can play |cffffffffall|r characters of your account as bots, and " .. GIVES .. ". You get no access to theirs. You can stop it at any time.";
	end
	return Gold(ask.asker) .. " invites your account into the family " .. Gold(ask.family) .. ", with " .. ask.members .. ".\n\nEveryone in a family can play each other's characters as bots, and " .. GIVES .. ". " .. ask.asker .. " can invite more accounts later. You can leave at any time.";
end

-- No Escape: it would count as a no.
StaticPopupDialogs["TOFUBOT_FAMILY"] = {
	text = "%s",
	button1 = ACCEPT,
	button2 = DECLINE,
	button3 = "Block",
	OnAccept = function() AnswerFirst("accept"); end,
	OnCancel = function(self, data, reason)
		if (reason == "clicked") then
			AnswerFirst("decline");
		end
	end,
	OnAlt = function() AnswerFirst("block"); end,
	timeout = 0,
	whileDead = 1,
};

StaticPopupDialogs["TOFUBOT_FAMILY_SURE"] = {
	text = "%s",
	button1 = YES,
	button2 = NO,
	OnAccept = function(self, command) Command(command); end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
};

local function Sure(text, command)
	StaticPopup_Hide("TOFUBOT_FAMILY_SURE");
	StaticPopup_Show("TOFUBOT_FAMILY_SURE", text, nil, command);
end

askTimer:SetScript("OnUpdate", function(self)
	self:Hide();
	if (asks[1] and not StaticPopup_Visible("TOFUBOT_FAMILY")) then
		StaticPopup_Show("TOFUBOT_FAMILY", AskText(asks[1]));
	end
end);

local function ReadAsk(text)
	local f = Split(text, "^");
	if (#f >= 5) then
		return {asker = f[1], character = f[2], family = f[3], members = f[4], token = f[5]};
	end
end

-- Takes a request off the screen and out of the queue.
local function DropAsk(asker)
	for i = #asks, 1, -1 do
		if (asks[i].asker == asker) then
			table.remove(asks, i);
			if (i == 1) then
				StaticPopup_Hide("TOFUBOT_FAMILY");
			end
		end
	end
	ShowAsk();
end

local function AddAsk(body)
	local ask = ReadAsk(body);
	if (not ask) then
		return;
	end
	for _, other in ipairs(asks) do
		if (other.asker == ask.asker and other.token == ask.token) then
			return ShowAsk();
		end
	end
	DropAsk(ask.asker);
	asks[#asks + 1] = ask;
	ShowAsk();
end

-- ---------------- Window parts

-- A titled list. paint(entry) returns the text, the gray note after it, and its buttons { {text, tip, click}, ... }. list.pick(entry), when set, runs on a click on the row; list.tip(entry) is its tooltip.
local function BuildList(name, title, x, y, width, count, empty, paint)
	local list = {entries = {}, rows = {}};
	list.title = Parts.Text(window, 13, GOLD);
	list.title:SetPoint("TOPLEFT", window, "TOPLEFT", x, y);
	list.title:SetText(title);
	local box = CreateFrame("Frame", nil, window);
	box:SetPoint("TOPLEFT", window, "TOPLEFT", x, y - 18);
	box:SetWidth(width);
	box:SetHeight(count * ROW_HEIGHT + 4);
	Parts.Flat(box, 0.01, 0.01, 0.02, {0.29, 0.28, 0.25});
	list.empty = Parts.Text(box, 12, SOFT);
	list.empty:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -7);
	list.empty:SetText(empty);
	list.scroll = CreateFrame("ScrollFrame", window:GetName() .. name .. "Scroll", box, "FauxScrollFrameTemplate");
	list.scroll:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -2);
	list.scroll:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -26, 2);
	list.scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, function() list:Paint(); end);
	end);
	for i = 1, count do
		local row = CreateFrame("Button", nil, box);
		row:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -2 - (i - 1) * ROW_HEIGHT);
		row:SetWidth(width - 28);
		row:SetHeight(ROW_HEIGHT);
		row:SetFrameLevel(list.scroll:GetFrameLevel() + 2);
		row.back = row:CreateTexture(nil, "BACKGROUND");
		row.back:SetAllPoints(row);
		row.back:SetTexture(PICKED[1], PICKED[2], PICKED[3], 1);
		row.text = Parts.Text(row, 12, WHITE);
		row.text:SetPoint("LEFT", row, "LEFT", 7, 0);
		row.text:SetHeight(ROW_HEIGHT);
		row.buttons = {};
		for b = 1, 3 do
			local button = Parts.Button(row, "", 66, "");
			button:SetHeight(18);
			button:SetFrameLevel(row:GetFrameLevel() + 1);
			button:SetPoint("RIGHT", row, "RIGHT", -3 - (b - 1) * 69, 0);
			button:SetScript("OnClick", function(self) self.click(); end);
			button:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_TOP");
				GameTooltip:SetText(self.tip, 1, 1, 1, 1, true);
				GameTooltip:Show();
			end);
			row.buttons[b] = button;
		end
		row:SetScript("OnClick", function(self)
			if (list.pick and self.entry) then
				list.pick(self.entry);
			end
		end);
		row:SetScript("OnEnter", function(self)
			local tip = self.entry and list.tip and list.tip(self.entry);
			if (tip) then
				GameTooltip:SetOwner(self, "ANCHOR_CURSOR");
				GameTooltip:SetText(tip, 1, 1, 1, 1, true);
				GameTooltip:Show();
			end
		end);
		row:SetScript("OnLeave", function() GameTooltip:Hide(); end);
		list.rows[i] = row;
	end
	list.Paint = function(self)
		FauxScrollFrame_Update(self.scroll, #self.entries, count, ROW_HEIGHT);
		local offset = FauxScrollFrame_GetOffset(self.scroll);
		if (#self.entries == 0) then
			self.empty:Show();
		else
			self.empty:Hide();
		end
		for i, row in ipairs(self.rows) do
			local entry = self.entries[i + offset];
			row.entry = entry;
			if (entry) then
				local text, note, buttons = paint(entry);
				-- Buttons stand from the right in reverse, so the first one is the leftmost.
				for b, button in ipairs(row.buttons) do
					local use = buttons and buttons[#buttons + 1 - b];
					if (use) then
						button.text:SetText(use[1]);
						button.tip = use[2];
						button.click = use[3];
						button:Show();
					else
						button:Hide();
					end
				end
				row.text:SetWidth(width - 28 - 12 - 69 * (buttons and #buttons or 0));
				row.text:SetText(text .. (note and "  |cffbab5ab" .. note .. "|r" or ""));
				if (self.isPicked and self.isPicked(entry)) then
					row.back:Show();
				else
					row.back:Hide();
				end
				row:Show();
			else
				row:Hide();
			end
		end
	end;
	list.Fill = function(self, entries)
		self.entries = entries;
		self:Paint();
	end;
	return list;
end

-- A text box with its button. use(text) runs with what he typed, which is never empty.
local function BuildEntry(name, x, y, width, letters, buttons)
	local box = CreateFrame("EditBox", window:GetName() .. name, window, "InputBoxTemplate");
	box:SetPoint("TOPLEFT", window, "TOPLEFT", x + 6, y);
	box:SetWidth(width);
	box:SetHeight(20);
	box:SetAutoFocus(false);
	box:SetMaxLetters(letters);
	local left = x + width + 14;
	for i, button in ipairs(buttons) do
		local use = button[4];
		local function Use()
			local text = string.gsub(string.gsub(box:GetText(), "^%s+", ""), "%s+$", "");
			if (text ~= "" and use(text)) then
				box:SetText("");
			end
			box:ClearFocus();
		end
		local made = Parts.Button(window, button[1], button[2], button[3]);
		made:SetPoint("TOPLEFT", window, "TOPLEFT", left, y + 1);
		made:SetScript("OnClick", Use);
		left = left + button[2] + 5;
		if (i == 1) then
			box:SetScript("OnEnterPressed", Use);
		end
	end
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus(); end);
	return box;
end

local function Count(number, word)
	return number .. " " .. word .. (number == 1 and "" or "s");
end

local function PickedFamily()
	for _, family in ipairs(data.families) do
		if (family.id == picked) then
			return family;
		end
	end
end

-- ---------------- The window

-- Requests to him, then his own.
local function PaintRequest(e)
	if (e.asker) then
		local what = e.family == "" and "wants to use your characters, one way" or "invites you into the family " .. e.family;
		return e.asker, what, {
			{"Accept", "Read it once more, then say yes.", function() Sure(AskText(e), "family accept " .. e.asker .. " " .. e.token); end},
			{"Decline", "Say no. They can ask again after a day.", function() Answer("decline", e); end},
			{"Block", "No more requests from this player. They are not told.", function() Answer("block", e); end},
		};
	end
	return "You asked " .. e.character .. "'s player", e.family == "" and "to share their characters" or "into " .. e.family, {{"Cancel", "Take the request back.", function() Command("family cancel #" .. e.id); end}};
end

local function PaintFamily(e)
	return e.name, Count(e.accounts, "account") .. (e.founded and ", founded by you" or "");
end

local function PaintMember(e)
	local family = PickedFamily();
	local note = Count(e.characters, "character") .. (e.founder and ", founder" or "");
	if (e.own) then
		return e.label .. " (you)", note;
	end
	if (family and (family.founded or data.gm)) then
		return e.label, note, {{"Remove", "Take this account out of the family.", function() Sure("Remove " .. Gold(e.label) .. " from the family " .. Gold(family.name) .. "?\n\nBots borrowed between you log out.", "family remove #" .. e.id .. " " .. family.name); end}};
	end
	return e.label, note;
end

local function PaintOwned(e)
	if (data.gm) then
		return e.user .. " can use " .. e.owner, "since " .. e.since, {{"End", "End this share.", function() Sure("End the share from " .. Gold(e.owner) .. " to " .. Gold(e.user) .. "?", "family end #" .. e.ownerId .. " #" .. e.userId); end}};
	end
	return e.owner, Count(e.characters, "character") .. ", since " .. e.since, {{"Give Up", "Stop using this account's characters.", function() Sure("Give up the characters of " .. Gold(e.owner) .. "?\n\nThey have to share with you again before you can bring them along.", "family giveup #" .. e.ownerId); end}};
end

local function PaintGiven(e)
	return e.user, "since " .. e.since, {{"Stop", "Stop sharing your characters with this account.", function() Command("family stop #" .. e.userId); end}};
end

local function Refresh()
	if (not window) then
		return;
	end
	if (not PickedFamily()) then
		picked = data.families[1] and data.families[1].id;
	end
	local family = PickedFamily();
	local requests, members, taken, given = {}, {}, {}, {};
	for _, e in ipairs(data.asks) do
		requests[#requests + 1] = e;
	end
	for _, e in ipairs(data.sent) do
		requests[#requests + 1] = e;
	end
	for _, e in ipairs(data.members) do
		if (e.family == picked) then
			members[#members + 1] = e;
		end
	end
	for _, e in ipairs(data.shares) do
		if (e.given) then
			given[#given + 1] = e;
		else
			taken[#taken + 1] = e;
		end
	end
	window.summary:SetText(data.own ~= "" and (data.gm and "You are a GM: every family and share is listed" or "Your account shows as " .. data.own) or "Loading...");
	window.members.title:SetText(family and "Accounts in " .. family.name or "Accounts");
	window.taken.title:SetText(data.gm and "One-way shares" or "I can use their characters");
	window.requests:Fill(requests);
	window.families:Fill(data.families);
	window.members:Fill(members);
	window.taken:Fill(taken);
	window.given:Fill(given);
end

local function NeedFamily()
	local family = PickedFamily();
	if (not family) then
		DEFAULT_CHAT_FRAME:AddMessage("Create or pick a family first.", 1, 1, 0.4);
	end
	return family;
end

local function BuildFamilyWindow()
	window = Parts.Window("TofuBotFamilies", "Families and Shares", WIDTH, HEIGHT, "In a family everyone can use everyone's characters; a one-way share gives one side access.\nOnly share with people you trust.");
	local left, right, half = 16, 388, 356;

	window.requests = BuildList("Requests", "Requests", left, -44, WIDTH - 32, 3, "Nobody is waiting for an answer.", PaintRequest);

	window.families = BuildList("Families", "Families", left, -146, half, 5, "You are in no family.", PaintFamily);
	window.families.isPicked = function(e) return e.id == picked; end;
	window.families.pick = function(e)
		picked = e.id;
		Refresh();
	end;
	window.members = BuildList("Members", "Accounts", right, -146, half, 5, "Create a family, then invite accounts into it.", PaintMember);
	window.members.tip = function(e) return e.face ~= "" and "Joined with " .. e.face .. "." or nil; end;
	BuildEntry("NewFamily", left, -283, 180, 32, {{"New Family", 90, "Founds a family with this name.", function(text)
		Command("family create " .. text);
		return true;
	end}});
	BuildEntry("Invite", right, -283, 110, 12, {{"Invite", 60, "Type a character. Its player is asked to bring that account into the family. Only the founder can invite.", function(text)
		local family = NeedFamily();
		if (family) then
			Command("family " .. (data.gm and "add " or "invite ") .. text .. " " .. family.name);
		end
		return family;
	end}});
	local leave = Parts.Button(window, "Leave", 60, "Leave the family. When its founder leaves, the account that joined first takes over.");
	leave:SetPoint("TOPLEFT", window, "TOPLEFT", right + 220, -282);
	leave:SetScript("OnClick", function()
		local family = NeedFamily();
		if (family) then
			Sure("Leave the family " .. Gold(family.name) .. "?\n\nBots borrowed between you and the others log out.", "family leave " .. family.name);
		end
	end);
	local disband = Parts.Button(window, "Disband", 66, "End the family for everyone. Only the founder can.");
	disband:SetPoint("TOPLEFT", window, "TOPLEFT", right + 285, -282);
	disband:SetScript("OnClick", function()
		local family = NeedFamily();
		if (family) then
			Sure("Disband the family " .. Gold(family.name) .. " for everyone?", "family disband " .. family.name);
		end
	end);

	window.taken = BuildList("Taken", "I can use their characters", left, -322, half, 6, "Nobody shares with you one way.", PaintOwned);
	window.given = BuildList("Given", "They can use my characters", right, -322, half, 6, "You share with nobody one way.", PaintGiven);
	BuildEntry("AskShare", left, -481, 110, 12, {{"Ask", 60, "Type a character. Its player is asked to share all characters of that account with you.", function(text)
		Command("family ask " .. text);
		return true;
	end}});
	BuildEntry("GiveShare", right, -481, 110, 12, {{"Share Mine", 90, "Type a character. Its account can then use all of yours.", function(text)
		Sure("Share your characters with the account of " .. Gold(text) .. "?\n\nIt can play |cffffffffall|r characters of your account as bots, and " .. GIVES .. ". You get no access to theirs. You can stop it at any time.", "family share " .. text);
		return true;
	end}});

	window:SetScript("OnShow", function()
		Ask();
		Refresh();
	end);
end

-- ---------------- Server answers

local function Each(body, add)
	for _, text in ipairs(Split(body, "~")) do
		add(Split(text, "^"));
	end
end

local function OnServerMessage(message)
	local kind, body = string.sub(message, 1, 2), string.sub(message, 3);
	if (kind == "RQ") then
		AddAsk(body);
	elseif (kind == "RX") then
		DropAsk(body);
	elseif (kind == "CH") then
		if (window and window:IsShown()) then
			Ask();
		end
		TofuBotRefreshInviteAltbots();
	elseif (kind == "WB") then
		local f = Split(body, "^");
		incoming = {own = f[1], gm = f[2] == "1", families = {}, members = {}, shares = {}, asks = {}, sent = {}};
	elseif (not incoming) then
		return;
	elseif (kind == "WF") then
		Each(body, function(f) table.insert(incoming.families, {id = f[1], name = f[2], founded = f[3] == "1", accounts = tonumber(f[4]) or 0}); end);
	elseif (kind == "WM") then
		Each(body, function(f) table.insert(incoming.members, {family = f[1], id = f[2], label = f[3], characters = tonumber(f[4]) or 0, founder = f[5] == "1", own = f[6] == "1", face = f[7] or ""}); end);
	elseif (kind == "WS") then
		Each(body, function(f) table.insert(incoming.shares, {ownerId = f[1], owner = f[2], userId = f[3], user = f[4], characters = tonumber(f[5]) or 0, since = f[6], given = f[7] == "1"}); end);
	elseif (kind == "WI") then
		for _, text in ipairs(Split(body, "~")) do
			table.insert(incoming.asks, ReadAsk(text));
		end
	elseif (kind == "WO") then
		Each(body, function(f) table.insert(incoming.sent, {id = f[1], character = f[2], family = f[3] or ""}); end);
	elseif (kind == "WE") then
		data, incoming = incoming, nil;
		Refresh();
	end
end

local watcher = CreateFrame("Frame", "TofuBotFamilyWatcher", UIParent);
watcher:RegisterEvent("CHAT_MSG_ADDON");
watcher:SetScript("OnEvent", function(self, event, prefix, message, channel, sender)
	if (prefix == PREFIX and message and sender == UnitName("player")) then
		OnServerMessage(message);
	end
end);

-- ---------------- Used by the bar

function CommandShowFamilies()
	if (not window) then
		BuildFamilyWindow();
	end
	if (window:IsShown()) then
		window:Hide();
	else
		window:Show();
	end
end

function TofuBotHideFamilies()
	if (window) then
		window:Hide();
	end
end
