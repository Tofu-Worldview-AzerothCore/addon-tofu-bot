-- The Account Sharing window (Tofu Worldview): the accounts that may use each other's characters as bots, and the popup for a request.
-- The server's mod-tofubots-adjustments (BotFamily.cpp) sends what it shows. Requests are ".share ..." and ".family ..." commands on the core's addon command channel; the answers are addon whispers with the prefix TofuFamily. Entries of one message are joined with "~", fields with "^".
--   WB<own account ID^own short name^1 for a GM>, WA<account ID^short name>, WC<account ID^character^class^level> (an account's highest first), WF<family ID^name^founder's account ID>, WM<family ID^account ID^character it joined with>, WS<account ID^account ID^since>, WI<request>, WO<account ID^character asked for^family ID, 0 for account sharing>, WE: the whole window.
--   RQ<request>: someone asks him. RX<asker>: that request is gone. CH: something changed. AS<character^short name of its account>: he tried to add someone else's character, so he is offered to ask for account sharing.
--   A request is <asker>^<his account ID>^<its short name>^<character asked for>^<family, empty for account sharing>^<its accounts>^<token>. The token goes back with a yes, so it never answers another request than the one on the screen.
-- One list is on the screen at a time: accounts (for account sharing, or for the family that is open), families, or requests.

local PREFIX = "TofuFamily";
local WIDTH, HEIGHT = 660, 580;
local BOTTOM = 58;
local ROW_HEIGHT = 22;
local GOLD = {1, 0.82, 0};
local WHITE = {0.95, 0.94, 0.90};
local SOFT = {0.73, 0.71, 0.67};
local GREEN = {0.37, 0.88, 0.37};
local YELLOW = {1, 1, 0.4};
local RISK = {1, 0.62, 0.30};
local CLICK = {0.79, 0.66, 0.29};
local SHARED_TINT = {0.16, 0.45, 0.18, 0.55};
local ASKED_TINT = {0.50, 0.46, 0.10, 0.50};
local SHARE_RULE = "you can each play |cffffffffall|r characters of the other's account as bots, and use, sell, or destroy what they carry. Either of you can end it at any time.";
local FAMILY_RULE = "Everyone in a family can play |cffffffffall|r of each other's characters as bots, and use, sell, or destroy what they carry. The founder can invite more accounts later.";
-- What an account is to him, in the order of the list: rank, filter, color.
local STATES = {
	asks = {1, "asked", YELLOW},
	on = {2, "on", GREEN},
	own = {2, "on", GREEN},
	asked = {3, "asked", YELLOW},
	off = {4, "off", SOFT},
};

local Parts = TofuBotWindowParts;
local Split, Command = Parts.Split, Parts.Command;

local window;
local incoming;                       -- the window being received
local data;                           -- the last whole one, nil until it is there
local tab = "share";                  -- share, families, or requests
local opened;                         -- ID of the family whose accounts are shown
local unfolded = {};                  -- accounts whose characters are shown
local lit = {asked = true, on = true, off = true};
local asks = {};                      -- requests to show as popups, the first one is on the screen
local Refresh;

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
	local who = Gold(ask.asker) .. " (account " .. ask.label .. ")";
	if (ask.family == "") then
		return who .. " asks for account sharing.\n\nIf you accept, " .. SHARE_RULE;
	end
	return who .. " invites your account into the family " .. Gold(ask.family) .. ", with " .. ask.members .. ".\n\n" .. FAMILY_RULE .. " You can leave at any time.";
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

local function RenameBox(dialog)
	return dialog.editBox or _G[dialog:GetName() .. "EditBox"];
end

-- The family is found by its ID at the yes, since its name can have changed while the popup was open.
local function AcceptRename(dialog, id)
	local family = data and data.families[id];
	local name = string.gsub(string.gsub(RenameBox(dialog):GetText(), "^%s+", ""), "%s+$", "");
	if (family and name ~= "" and name ~= family.name) then
		Command("family rename " .. family.name .. " / " .. name);
	end
end

StaticPopupDialogs["TOFUBOT_FAMILY_RENAME"] = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = 1,
	maxLetters = 32,
	OnAccept = function(self, id) AcceptRename(self, id); end,
	EditBoxOnEnterPressed = function(self, id)
		local dialog = self:GetParent();
		AcceptRename(dialog, id or dialog.data);
		dialog:Hide();
	end,
	EditBoxOnEscapePressed = function(self) self:GetParent():Hide(); end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
};

local function AskRename(family)
	StaticPopup_Hide("TOFUBOT_FAMILY_RENAME");
	local dialog = StaticPopup_Show("TOFUBOT_FAMILY_RENAME", "New name for the family " .. Gold(family.name) .. "?\n\nUp to 32 letters, digits, and spaces.", nil, family.id);
	if (dialog) then
		local box = RenameBox(dialog);
		box:SetText(family.name);
		box:HighlightText();
		box:SetFocus();
	end
end

askTimer:SetScript("OnUpdate", function(self)
	self:Hide();
	if (asks[1] and not StaticPopup_Visible("TOFUBOT_FAMILY")) then
		StaticPopup_Show("TOFUBOT_FAMILY", AskText(asks[1]));
	end
end);

local function ReadAsk(text)
	local f = Split(text, "^");
	if (#f >= 7) then
		return {asker = f[1], id = f[2], label = f[3], character = f[4], family = f[5], members = f[6], token = f[7]};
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

-- ---------------- What the lists show

local function Count(number, word)
	return number .. " " .. word .. (number == 1 and "" or "s");
end

local function FullLabel(account)
	local main = account.characters[1];
	return main and main.name .. " (" .. account.label .. ")" or "account " .. account.label;
end

local function AccountOf(id)
	return data.accounts[id] or {id = id, label = "?", characters = {}};
end

local function OpenFamily()
	return data and tab == "families" and data.families[opened] or nil;
end

local function MayManage(family)
	return data.gm or family.founder == data.own;
end

-- What an account is to him in the open family, or in account sharing: a key of STATES and the text.
local function StateOf(id, family)
	local asked = data.sent[id];
	if (family) then
		if (id == data.own and family.members[id]) then
			return "own", id == family.founder and "You, founder" or "You";
		elseif (family.members[id]) then
			return "on", id == family.founder and "Founder" or "In this family";
		elseif (asked == family.id) then
			return "asked", "Invited";
		end
		return "off", "Not in it";
	end
	if (data.shares[id]) then
		return "on", "Shared";
	end
	for _, ask in ipairs(data.asks) do
		if (ask.id == id and ask.family == "") then
			return "asks", "Asks you";
		end
	end
	if (asked == "0") then
		return "asked", "Asked";
	end
	return "off", "Not shared";
end

local function Has(text, search)
	return string.find(string.lower(text), search, 1, true) ~= nil;
end

-- Accounts, each followed by its other characters when it is unfolded, else by those the search finds.
local function AccountRows(page, family, search)
	local rows = {};
	for id, account in pairs(data.accounts) do
		local state, text = StateOf(id, family);
		-- His own account is only ever in a family, and a family of others shows only its members.
		if (lit[STATES[state][2]] and (id ~= data.own or state == "own") and (state ~= "off" or not family or MayManage(family))) then
			local found = {};
			local others = {}; -- the highest one is on the account's own row
			for i, character in ipairs(account.characters) do
				if (search ~= "" and Has(character.name, search)) then
					found[#found + 1] = character;
				end
				if (i > 1) then
					others[#others + 1] = character;
				end
			end
			if (search == "" or #found > 0 or string.lower(account.label) == search) then
				rows[#rows + 1] = {account = account, state = state, text = text, order = account.order, characters = others, found = found, open = unfolded[id]};
			end
		end
	end
	Parts.Sort(page, rows);
	local shown = {};
	for _, row in ipairs(rows) do
		shown[#shown + 1] = row;
		for _, character in ipairs(row.open and row.characters or row.found) do
			if (character ~= row.account.characters[1]) then
				shown[#shown + 1] = {account = row.account, state = row.state, character = character};
			end
		end
	end
	return shown, #rows;
end

-- For a GM account sharing is a list of pairs.
local function PairRows(page, search)
	local rows = {};
	for i, pair in ipairs(data.pairs) do
		local a, b = AccountOf(pair[1]), AccountOf(pair[2]);
		if (search == "" or Has(FullLabel(a), search) or Has(FullLabel(b), search)) then
			rows[#rows + 1] = {account = a, other = b, state = "on", text = "With " .. FullLabel(b), since = pair[3], order = i};
		end
	end
	Parts.Sort(page, rows);
	return rows, #rows;
end

local function FamilyRows(page, search)
	local rows = {};
	for _, family in pairs(data.families) do
		if (search == "" or Has(family.name, search)) then
			rows[#rows + 1] = family;
		end
	end
	Parts.Sort(page, rows);
	return rows, #rows;
end

local function RequestRows()
	local rows = {};
	for _, ask in ipairs(data.asks) do
		rows[#rows + 1] = {ask = ask, order = #rows};
	end
	for id, family in pairs(data.sent) do
		rows[#rows + 1] = {sent = id, family = family, order = 1000 + AccountOf(id).order};
	end
	table.sort(rows, function(a, b) return a.order < b.order; end);
	return rows, #rows;
end

-- ---------------- Clicks

local function Say(text)
	DEFAULT_CHAT_FRAME:AddMessage(text, 1, 1, 0.4);
end

local function AcceptAsk(ask)
	Sure(AskText(ask), "family accept " .. ask.asker .. " " .. ask.token);
end

local function ClickShare(e, right)
	local id = e.account.id;
	if (e.other) then
		if (right) then
			Sure("End the account sharing between " .. Gold(FullLabel(e.account)) .. " and " .. Gold(FullLabel(e.other)) .. "?", "share end #" .. id .. " #" .. e.other.id);
		end
	elseif (right and e.state == "on") then
		Sure("End account sharing with " .. Gold(FullLabel(e.account)) .. "?\n\nBots borrowed between you log out.", "share stop #" .. id);
	elseif (right and e.state == "asked") then
		Command("share cancel #" .. id);
	elseif (right) then
		return;
	elseif (e.state == "asks") then
		for _, ask in ipairs(data.asks) do
			if (ask.id == id and ask.family == "") then
				return AcceptAsk(ask);
			end
		end
	elseif (e.state == "off") then
		Sure("Ask " .. Gold(FullLabel(e.account)) .. " for account sharing?\n\nOnce they accept, " .. SHARE_RULE, "share ask #" .. id);
	end
end

local function ClickMember(e, right, family)
	local id = e.account.id;
	if (e.state == "own") then
		return;
	elseif (not MayManage(family)) then
		Say("Only the founder of " .. family.name .. " can invite or remove accounts.");
	elseif (right and e.state == "on") then
		Sure("Remove " .. Gold(FullLabel(e.account)) .. " from the family " .. Gold(family.name) .. "?\n\nBots borrowed between it and the others log out.", "family remove #" .. id .. " " .. family.name);
	elseif (right and e.state == "asked") then
		Command("family cancel #" .. id);
	elseif (not right and e.state == "off") then
		Sure((data.gm and "Put " or "Invite ") .. Gold(FullLabel(e.account)) .. " into the family " .. Gold(family.name) .. "?\n\n" .. FAMILY_RULE, "family " .. (data.gm and "add" or "invite") .. " #" .. id .. " " .. family.name);
	end
end

-- ---------------- The window

-- A gold title and lines { {text, color}, ... }: what it is in white, facts in gray (SOFT), a risk in orange (RISK), and what a click does in dark gold (CLICK).
local function ShowTip(owner, anchor, title, lines)
	GameTooltip:SetOwner(owner, anchor);
	GameTooltip:ClearLines();
	GameTooltip:AddLine(title, GOLD[1], GOLD[2], GOLD[3]);
	for _, line in ipairs(lines) do
		local color = line[2] or WHITE;
		GameTooltip:AddLine(line[1], color[1], color[2], color[3], 1);
	end
	GameTooltip:Show();
end

-- tip() returns the title and the lines, read each time the mouse comes over the button.
local function SetTip(button, tip)
	button:SetScript("OnEnter", function(self) ShowTip(self, "ANCHOR_TOP", tip(self)); end);
end

local TAB_TIPS = {
	share = {"Account sharing", {
		{"You and one other player can bring each other's characters along as bots."},
		{"It covers every character on both accounts. You ask, and it starts when they accept."},
		{"They can use, sell, or destroy what your characters carry.", RISK},
		{"Nobody gets your password. Either of you can stop at any time.", SOFT},
	}},
	families = {"Account families", {
		{"Account sharing for a group. Everyone in a family can bring everyone's characters along as bots."},
		{"The founder invites accounts. You can leave at any time."},
		{"Everyone in it can use, sell, or destroy what your characters carry.", RISK},
	}},
	requests = {"Requests", {
		{"Players waiting for your answer, and requests you sent."},
		{"Nothing is shared until someone accepts. A request ends after 7 days.", SOFT},
	}},
};

-- The filter buttons, for account sharing and for an open family.
local FILTER_TIPS = {
	on = {"Click to show or hide accounts you share with.", "Click to show or hide accounts in this family."},
	asked = {"Click to show or hide accounts you asked, and accounts that ask you.", "Click to show or hide accounts invited to this family."},
	off = {"Click to show or hide accounts you do not share with.", "Click to show or hide accounts that are not in this family."},
};

-- What an account is to him and what his clicks do there, only those that work (ClickShare, ClickMember).
local function AccountTip(e, family)
	local lines = {};
	local function Add(text, color)
		lines[#lines + 1] = {text, color};
	end
	local characters = Count(#e.account.characters, "character") .. ".";
	if (e.other) then
		Add("Shares with " .. FullLabel(e.other) .. ". They can use each other's characters as bots.");
		Add("Shared since " .. e.since .. ". " .. characters, SOFT);
		Add("Right-click: end it for both.", CLICK);
	elseif (family) then
		local manage = MayManage(family);
		local face = family.members[e.account.id];
		local facts = (face and face ~= "" and "Joined with " .. face .. ". " or "") .. characters;
		if (e.state == "own") then
			Add("This is your account.");
			Add(facts, SOFT);
		elseif (e.state == "on") then
			Add("Everyone in this family can use its characters as bots.");
			Add(facts, SOFT);
			if (manage) then
				Add("Right-click: remove it from the family.", CLICK);
			end
		elseif (e.state == "asked") then
			Add("Invited. They have not answered yet.");
			Add(facts, SOFT);
			if (manage) then
				Add("Right-click: take the invitation back.", CLICK);
			end
		else
			Add("Not in this family.");
			Add(facts, SOFT);
			if (manage) then
				Add(data.gm and "Left-click: put it in this family. Its player is not asked." or "Left-click: invite it. It joins when they accept.", CLICK);
			end
		end
	elseif (e.state == "on") then
		Add("You can use each other's characters as bots.");
		Add("Shared since " .. data.shares[e.account.id] .. ". " .. characters, SOFT);
		Add("Right-click: stop sharing.", CLICK);
	elseif (e.state == "asks") then
		Add("This player wants to share characters with you.");
		Add(characters, SOFT);
		Add("Left-click: read the request, then accept it or not.", CLICK);
	elseif (e.state == "asked") then
		Add("You asked to share. They have not answered yet.");
		Add(characters, SOFT);
		Add("Right-click: take your request back.", CLICK);
	else
		Add("You do not share with this account.");
		Add(characters, SOFT);
		Add("Left-click: ask to share. Nothing is shared until they accept.", CLICK);
	end
	return lines;
end

-- A list that fills the window under its top rows. The fields are those BuildTable reads (Invite.lua).
local function NewPage(name, top, columns, sortColumn, empty)
	local page = CreateFrame("Frame", window:GetName() .. name, window);
	page:SetAllPoints(window);
	page.columns = columns;
	page.sortColumn = sortColumn;
	page.sortDown = false;
	page.shown = {};
	page.tint = function() end;
	page.blocked = function() end;
	page.click = function() end;
	page.tip = function() end;
	page.Refresh = function() Refresh(); end;
	Parts.Table(page, top, BOTTOM, WIDTH, HEIGHT);
	page.nothing = empty;
	return page;
end

local function BuildAccountsPage()
	local page = NewPage("Accounts", 134, {
		{title = "", width = 26, value = function(e) return e.order; end, paint = function() return "", WHITE; end},
		{title = "Account", width = 82, value = function(e) return string.lower(e.account.label); end, paint = function(e) return e.character and "" or e.account.label, WHITE; end},
		{title = "Highest character", width = 190, icons = 1, value = function(e) return e.account.characters[1] and e.account.characters[1].name or ""; end, paint = function(e, icons)
			local character = e.character or e.account.characters[1];
			Parts.ClassIcon(icons[1], character and character.classId);
			if (character) then
				return character.name, Parts.ClassColor(character.classId);
			end
			return "None", SOFT;
		end},
		{title = "Level", width = 60, center = true, value = function(e) return -(e.account.characters[1] and e.account.characters[1].level or 0); end, paint = function(e)
			local character = e.character or e.account.characters[1];
			return character and character.level or "", WHITE;
		end},
		{title = "Characters", width = 84, center = true, value = function(e) return -#e.account.characters; end, paint = function(e) return e.character and "" or #e.account.characters, WHITE; end},
		{title = "Sharing", width = 156, value = function(e) return STATES[e.state][1]; end, paint = function(e) return e.character and "" or e.text, STATES[e.state][3]; end},
	}, 6, "Nothing matches.");
	page.tint = function(e)
		local group = STATES[e.state][2];
		return group == "on" and SHARED_TINT or group == "asked" and ASKED_TINT or nil;
	end;
	page.click = function(e, button)
		local family = OpenFamily();
		if (family) then
			ClickMember(e, button == "RightButton", family);
		else
			ClickShare(e, button == "RightButton");
		end
	end;
	page.tip = function(row)
		local e = row.entry;
		if (e) then
			ShowTip(row, "ANCHOR_CURSOR", FullLabel(e.account), AccountTip(e, OpenFamily()));
		end
	end;
	for _, row in ipairs(page.rows) do
		local fold = CreateFrame("Button", nil, row);
		fold:SetWidth(16);
		fold:SetHeight(16);
		fold:SetPoint("LEFT", row, "LEFT", 5, 0);
		fold:SetFrameLevel(row:GetFrameLevel() + 1);
		fold:SetScript("OnClick", function()
			local id = row.entry and row.entry.account.id;
			if (id) then
				unfolded[id] = not unfolded[id] or nil;
				Refresh();
			end
		end);
		row.fold = fold;
	end
	page.PaintFolds = function(self)
		for _, row in ipairs(self.rows) do
			local e = row.entry;
			if (e and not e.character and not e.other and #e.account.characters > 1) then
				row.fold:SetNormalTexture("Interface\\Buttons\\UI-" .. (e.open and "Minus" or "Plus") .. "Button-Up");
				row.fold:Show();
			else
				row.fold:Hide();
			end
		end
	end;
	-- Scrolling paints the rows without a Refresh.
	page.scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, function()
			Parts.Rows(page);
			page:PaintFolds();
		end);
	end);
	return page;
end

local function BuildFamiliesPage()
	local page = NewPage("List", 106, {
		{title = "Family", width = 280, value = function(e) return string.lower(e.name); end, paint = function(e) return e.name, WHITE; end},
		{title = "Founder", width = 220, value = function(e) return e.founder == data.own and "" or string.lower(FullLabel(AccountOf(e.founder))); end, paint = function(e)
			if (e.founder == data.own) then
				return "You", GREEN;
			end
			return FullLabel(AccountOf(e.founder)), SOFT;
		end},
		{title = "Accounts", width = 98, center = true, value = function(e) return -e.count; end, paint = function(e) return e.count, WHITE; end},
	}, 1, "You are in no family.");
	page.click = function(e)
		opened = e.id;
		window.search:SetText("");
		Refresh();
	end;
	page.tip = function(row)
		if (row.entry) then
			ShowTip(row, "ANCHOR_CURSOR", row.entry.name, {{"Click: see who is in this family.", CLICK}});
		end
	end;
	return page;
end

-- What a request row says and its buttons, { {text, tip, click}, ... }.
local function RequestText(e)
	if (e.sent) then
		local family = data.families[e.family];
		return "You asked " .. FullLabel(AccountOf(e.sent)), family and "into " .. family.name or "Account sharing", {{"Cancel", "Takes your request back.", function() Command("family cancel #" .. e.sent); end}};
	end
	local ask = e.ask;
	return ask.asker .. " (" .. ask.label .. ")", ask.family == "" and "Account sharing" or "Into " .. ask.family, {
		{"Accept", "Shows what you agree to, then asks Yes or No.", function() AcceptAsk(ask); end},
		{"Decline", "Refuses. They can ask again after 24 hours.", function() Answer("decline", ask); end},
		{"Block", "Refuses, and stops all later requests from this player. They are not told.", function() Answer("block", ask); end},
	};
end

local function BuildRequestsPage()
	local page = NewPage("Requests", 78, {
		{title = "Player", width = 210, value = function(e) return e.order; end, paint = function(e) return (RequestText(e)), WHITE; end},
		{title = "Asks for", width = 188, value = function(e) return e.order; end, paint = function(e) return (select(2, RequestText(e))), SOFT; end},
		{title = "", width = 200, value = function(e) return e.order; end, paint = function() return "", WHITE; end},
	}, 3, "Nobody is waiting for an answer.");
	for _, row in ipairs(page.rows) do
		row.buttons = {};
		for i = 1, 3 do
			local button = Parts.Button(row, "", 62, "");
			button:SetHeight(18);
			button:SetFrameLevel(row:GetFrameLevel() + 1);
			button:SetPoint("LEFT", row, "LEFT", 402 + (i - 1) * 65, 0);
			button:SetScript("OnClick", function(self) self.click(); end);
			SetTip(button, function(self) return self.text:GetText(), {{self.tip}}; end);
			row.buttons[i] = button;
		end
	end
	page.PaintButtons = function(self)
		for _, row in ipairs(self.rows) do
			local buttons = row.entry and select(3, RequestText(row.entry)) or {};
			for i, button in ipairs(row.buttons) do
				local use = buttons[i];
				if (use) then
					button.text:SetText(use[1]);
					button.tip, button.click = use[2], use[3];
					button:Show();
				else
					button:Hide();
				end
			end
		end
	end;
	page.scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, function()
			Parts.Rows(page);
			page:PaintButtons();
		end);
	end);
	return page;
end

local function ShowIf(frame, shown)
	if (shown) then
		frame:Show();
	else
		frame:Hide();
	end
end

local function PaintPage(page, rows)
	page.shown = rows;
	page.loading = not data;
	page.empty:SetText(page.nothing);
	Parts.Headers(page);
	Parts.Rows(page);
end

local function SearchText()
	return string.lower((string.gsub(string.gsub(window.search:GetText() or "", "^%s+", ""), "%s+$", "")));
end

Refresh = function()
	if (not window) then
		return;
	end
	if (data and opened and not data.families[opened]) then
		opened = nil;
	end
	local family = OpenFamily();
	local accounts, families, requests = tab == "share" or family ~= nil, tab == "families" and not family, tab == "requests";
	for key, button in pairs(window.tabs) do
		button.on = key == tab;
		Parts.Lit(button);
	end
	window.tabs.requests.text:SetText("Requests" .. (data and #data.asks > 0 and " (" .. #data.asks .. ")" or ""));
	ShowIf(window.accounts, accounts);
	ShowIf(window.families, families);
	ShowIf(window.requests, requests);
	ShowIf(window.search, not requests);
	ShowIf(window.searchLabel, not requests);
	ShowIf(window.newName, families and not (data and data.gm));
	ShowIf(window.newButton, families and not (data and data.gm));
	ShowIf(window.back, family);
	ShowIf(window.leave, family and family.members[data.own]);
	ShowIf(window.disband, family and MayManage(family));
	ShowIf(window.rename, family and MayManage(family));
	ShowIf(window.heading, accounts);
	window.search:ClearAllPoints();
	window.search:SetPoint("TOPLEFT", window, "TOPLEFT", 76, accounts and -104 or -76);
	for key, button in pairs(window.states) do
		ShowIf(button, accounts and not (data and data.gm and not family));
		button.on = lit[key] == true;
		Parts.Lit(button);
	end
	window.states.on.text:SetText(family and "In it" or "Shared");
	window.states.asked.text:SetText(family and "Invited" or "Asked");
	window.states.off.text:SetText(family and "Not in it" or "Not shared");
	window.heading:SetPoint("TOPLEFT", window, "TOPLEFT", family and 84 or 18, -80);
	window.heading:SetText(family and Gold(family.name) or "Two accounts share all their characters with each other, both ways.");
	if (not data) then
		window.summary:SetText("Loading...");
		window.footer:SetText("");
		PaintPage(accounts and window.accounts or families and window.families or window.requests, {});
		window.accounts:PaintFolds();
		window.requests:PaintButtons();
		return;
	end
	window.summary:SetText(data.gm and "GM: every family and share is listed" or "Your account shows as " .. data.label);
	local footer;
	if (accounts) then
		local rows;
		if (data.gm and not family) then
			rows = PairRows(window.accounts, SearchText());
			window.accounts.nothing = "No accounts share with each other.";
			footer = "Right-click to end account sharing between two accounts.";
		else
			rows = AccountRows(window.accounts, family, SearchText());
			window.accounts.nothing = "Nothing matches.";
			footer = not family and "Left-click to ask for account sharing; right-click to end it or take your request back." or MayManage(family) and "Left-click to invite an account; right-click to remove it or take the invitation back." or "Only the founder can invite or remove accounts.";
		end
		PaintPage(window.accounts, rows);
		window.accounts:PaintFolds();
	elseif (families) then
		PaintPage(window.families, FamilyRows(window.families, SearchText()));
		footer = "In an account family everyone can use everyone's characters. Click a family to open it.";
	else
		PaintPage(window.requests, RequestRows());
		window.requests:PaintButtons();
		footer = "Requests stay open for 7 days.";
	end
	window.footer:SetText(footer .. "\nShare only with people you trust: they can use, sell, or destroy your characters' items.");
end;

local function NewBox(name, width, letters)
	local box = CreateFrame("EditBox", window:GetName() .. name, window, "InputBoxTemplate");
	box:SetWidth(width);
	box:SetHeight(20);
	box:SetAutoFocus(false);
	box:SetMaxLetters(letters);
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus(); end);
	return box;
end

local function BuildFamilyWindow()
	window = Parts.Window("TofuBotFamilies", "Account Sharing", WIDTH, HEIGHT, "");
	window.tabs = {};
	local x = 16;
	for _, entry in ipairs({{"share", "Account sharing"}, {"families", "Account families"}, {"requests", "Requests"}}) do
		local button = Parts.Button(window, entry[2], 130, "");
		SetTip(button, function() return unpack(TAB_TIPS[entry[1]]); end);
		button:SetPoint("TOPLEFT", window, "TOPLEFT", x, -44);
		button:SetScript("OnClick", function()
			tab, opened = entry[1], nil;
			window.search:SetText("");
			window.search:ClearFocus();
			Refresh();
		end);
		window.tabs[entry[1]] = button;
		x = x + 135;
	end

	window.heading = Parts.Text(window, 12, SOFT);
	window.back = Parts.Button(window, "Back", 60, "");
	SetTip(window.back, function() return "Back", {{"Back to the list of families."}}; end);
	window.back:SetPoint("TOPLEFT", window, "TOPLEFT", 16, -75);
	window.back:SetScript("OnClick", function()
		opened = nil;
		window.search:SetText("");
		Refresh();
	end);
	window.disband = Parts.Button(window, "Disband", 70, "");
	SetTip(window.disband, function() return "Disband", {{"Ends this family for everyone. Any borrowed bots log out."}}; end);
	window.disband:SetPoint("TOPRIGHT", window, "TOPRIGHT", -16, -75);
	window.disband:SetScript("OnClick", function()
		local family = OpenFamily();
		if (family) then
			Sure("Disband the family " .. Gold(family.name) .. " for everyone?", "family disband " .. family.name);
		end
	end);
	window.rename = Parts.Button(window, "Rename", 65, "");
	SetTip(window.rename, function() return "Rename", {{"Gives this family a new name. Nothing else changes."}}; end);
	window.rename:SetPoint("TOPRIGHT", window, "TOPRIGHT", -156, -75);
	window.rename:SetScript("OnClick", function()
		local family = OpenFamily();
		if (family) then
			AskRename(family);
		end
	end);
	window.leave = Parts.Button(window, "Leave", 60, "");
	SetTip(window.leave, function() return "Leave", {{"You and this family can no longer use each other's characters. Any borrowed bots log out."}, {"If you are the founder, the account that joined first takes over.", SOFT}}; end);
	window.leave:SetPoint("TOPRIGHT", window, "TOPRIGHT", -91, -75);
	window.leave:SetScript("OnClick", function()
		local family = OpenFamily();
		if (family) then
			Sure("Leave the family " .. Gold(family.name) .. "?\n\nBots borrowed between you and the others log out.", "family leave " .. family.name);
		end
	end);

	window.search = NewBox("Search", 150, 32);
	window.searchLabel = Parts.Text(window, 12, GOLD);
	window.searchLabel:SetPoint("RIGHT", window.search, "LEFT", -10, 0);
	window.searchLabel:SetText("Search");
	window.states = {};
	x = 240;
	for _, entry in ipairs({{"on", 90}, {"asked", 90}, {"off", 90}}) do
		local button = Parts.Button(window, "", entry[2], "");
		SetTip(button, function(self) return self.text:GetText(), {{FILTER_TIPS[entry[1]][OpenFamily() and 2 or 1]}}; end);
		button:SetPoint("TOPLEFT", window, "TOPLEFT", x, -103);
		button:SetScript("OnClick", function()
			lit[entry[1]] = not lit[entry[1]];
			Refresh();
		end);
		window.states[entry[1]] = button;
		x = x + entry[2] + 5;
	end

	window.newName = NewBox("NewFamily", 180, 32);
	window.newName:SetPoint("TOPLEFT", window, "TOPLEFT", 352, -76);
	local function Create()
		local name = string.gsub(string.gsub(window.newName:GetText(), "^%s+", ""), "%s+$", "");
		if (name ~= "") then
			Command("family create " .. name);
			window.newName:SetText("");
		end
		window.newName:ClearFocus();
	end
	window.newButton = Parts.Button(window, "New Family", 90, "");
	SetTip(window.newButton, function() return "New Family", {{"Type a name first. You become the founder, and you can then invite accounts."}, {"You can rename it later.", SOFT}}; end);
	window.newButton:SetPoint("TOPLEFT", window, "TOPLEFT", 544, -75);
	window.newButton:SetScript("OnClick", Create);
	window.newName:SetScript("OnEnterPressed", Create);

	window.accounts = BuildAccountsPage();
	window.families = BuildFamiliesPage();
	window.requests = BuildRequestsPage();
	window.search:SetScript("OnTextChanged", function() Refresh(); end);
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

-- The order of accounts that are alike otherwise: by highest character.
local function Finish(received)
	local list = {};
	for _, account in pairs(received.accounts) do
		account.order = 0;
		list[#list + 1] = account;
	end
	table.sort(list, function(a, b)
		local x, y = FullLabel(a), FullLabel(b);
		if (x ~= y) then
			return x < y;
		end
		return a.id < b.id;
	end);
	for i, account in ipairs(list) do
		account.order = i;
	end
	for i, family in ipairs(received.familyList) do
		family.order = i;
	end
	data = received;
	Refresh();
end

local function OnServerMessage(message)
	local kind, body = string.sub(message, 1, 2), string.sub(message, 3);
	if (kind == "RQ") then
		AddAsk(body);
	elseif (kind == "RX") then
		DropAsk(body);
	elseif (kind == "AS") then
		local f = Split(body, "^");
		Sure(Gold(f[1]) .. " belongs to another player (account " .. (f[2] or "?") .. ").\n\nAsk them for account sharing? Once they accept, " .. SHARE_RULE, "share ask " .. f[1]);
	elseif (kind == "CH") then
		if (window and window:IsShown()) then
			Ask();
		end
		TofuBotRefreshInviteAltbots();
	elseif (kind == "WB") then
		local f = Split(body, "^");
		incoming = {own = f[1], label = f[2], gm = f[3] == "1", accounts = {}, families = {}, familyList = {}, shares = {}, pairs = {}, asks = {}, sent = {}};
	elseif (not incoming) then
		return;
	elseif (kind == "WA") then
		Each(body, function(f) incoming.accounts[f[1]] = {id = f[1], label = f[2], characters = {}}; end);
	elseif (kind == "WC") then
		Each(body, function(f)
			local account = incoming.accounts[f[1]];
			if (account) then
				table.insert(account.characters, {name = f[2], classId = tonumber(f[3]), level = tonumber(f[4]) or 0});
			end
		end);
	elseif (kind == "WF") then
		Each(body, function(f)
			local family = {id = f[1], name = f[2], founder = f[3], members = {}, count = 0};
			incoming.families[f[1]] = family;
			table.insert(incoming.familyList, family);
		end);
	elseif (kind == "WM") then
		Each(body, function(f)
			local family = incoming.families[f[1]];
			if (family) then
				family.members[f[2]] = f[3] or "";
				family.count = family.count + 1;
			end
		end);
	elseif (kind == "WS") then
		Each(body, function(f)
			table.insert(incoming.pairs, {f[1], f[2], f[3]});
			if (f[1] == incoming.own) then
				incoming.shares[f[2]] = f[3];
			elseif (f[2] == incoming.own) then
				incoming.shares[f[1]] = f[3];
			end
		end);
	elseif (kind == "WI") then
		for _, text in ipairs(Split(body, "~")) do
			table.insert(incoming.asks, ReadAsk(text));
		end
	elseif (kind == "WO") then
		Each(body, function(f) incoming.sent[f[1]] = f[3]; end);
	elseif (kind == "WE") then
		local received = incoming;
		incoming = nil;
		Finish(received);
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
