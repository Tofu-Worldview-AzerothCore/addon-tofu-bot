-- The shared table TofuBot: chat output, who the target is, and running a command by its id. Also the slash commands and the saved variables.
-- TofuBotCommandBarConfig (account): slot key to the id of the button the player put on that slot. TofuBotMinimapConfig (account): angle. TofuBotCharConfig (character): hidden, expanded, left and bottom (the place of the bar).

TofuBot = {};

local NO_GROUP = "You are not in a group with any bots.";
local NO_BOT = "Target one of your group's bots first.";
local NO_TARGET = "You need a target for that.";

function TofuBot.Print(text)
	DEFAULT_CHAT_FRAME:AddMessage(text, 0, 0.8, 0.8);
end

function TofuBot.InGroup()
	return GetNumPartyMembers() > 0 or GetNumRaidMembers() > 0;
end

-- True for offline members too, so that an offline bot can be brought back through its party frame.
function TofuBot.TargetIsBot()
	return (UnitInParty("target") or UnitInRaid("target")) and not UnitIsUnit("target", "player") and true or false;
end

-- MissingGroup and MissingBot return what the player has to do before a command can go to the group, or to one bot; nil when nothing is missing.
function TofuBot.MissingGroup()
	return not TofuBot.InGroup() and NO_GROUP or nil;
end

function TofuBot.MissingBot()
	return TofuBot.MissingGroup() or not TofuBot.TargetIsBot() and NO_BOT or nil;
end

function TofuBot.IconPath(name)
	return "Interface\\Icons\\" .. name;
end

function TofuBot.SendLines(lines, channel, target)
	for _, line in ipairs(lines) do
		SendChatMessage(line, channel, nil, target);
	end
end

-- ---------------- Sending

local function SayLines(command)
	TofuBot.SendLines(command.lines, "SAY");
end

local function WhisperTarget(command)
	TofuBot.SendLines(command.lines, "WHISPER", (UnitName("target")));
end

-- Party chat is right in a raid too: the server hands it to every bot of the whole group.
local function TellGroup(command)
	TofuBot.SendLines(command.groupLines or command.lines, "PARTY");
end

-- A command for one bot shows no line of its own in party chat, so the player is told where it went.
local function ConfirmSent(command)
	TofuBot.Print("Sent '" .. command.title .. "' to " .. UnitName("target") .. ".");
end

local function TellBotOrGroup(command)
	if TofuBot.TargetIsBot() then
		WhisperTarget(command);
		ConfirmSent(command);
	else
		TellGroup(command);
	end
end

local function SayServerCommand(command)
	if TofuBot.TargetIsBot() then
		TofuBot.SendLines({string.format(command.sendTarget, (UnitName("target")))}, "SAY");
		ConfirmSent(command);
	else
		SayLines(command);
	end
end

local function MissingTarget()
	return TofuBot.MissingGroup() or not UnitExists("target") and NO_TARGET or nil;
end

-- By the type numbers of Commands.lua. missing() returns what the player has to do first, or nil.
local WAYS = {
	[1] = {send = SayLines},
	[2] = {send = WhisperTarget, missing = TofuBot.MissingBot},
	[3] = {send = TellGroup, missing = MissingTarget},
	[4] = {send = TellGroup, missing = TofuBot.MissingGroup},
	[5] = {send = TellBotOrGroup, missing = TofuBot.MissingGroup},
	[6] = {send = SayServerCommand, missing = TofuBot.MissingGroup},
};

local function CanSend(command)
	local missing = WAYS[command.type].missing;
	local text = missing and missing();
	if text then
		TofuBot.Print(text);
	end
	return not text;
end

local function Send(command)
	if CanSend(command) then
		WAYS[command.type].send(command);
	end
end

StaticPopupDialogs["TOFUBOT_CONFIRM"] = {
	text = "%s",
	button1 = YES,
	button2 = NO,
	OnAccept = function(self, command) Send(command); end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
};

local function Ask(command)
	local who = TofuBot.TargetIsBot() and UnitName("target") or "every bot in your group";
	local dialog = StaticPopup_Show("TOFUBOT_CONFIRM", string.format(command.confirm, who));
	if dialog then
		dialog.data = command;
	end
end

function TofuBot.Click(id)
	local command = TofuBotCommandById[id];
	if not command then
		TofuBot.Print("TofuBot has no button with the number " .. tostring(id) .. ".");
	elseif command.todo then
		TofuBot.Print(command.title .. " is not built yet.");
	elseif command.realize then
		_G[command.realize](id);
	elseif not command.confirm then
		Send(command);
	elseif CanSend(command) then
		Ask(command);
	end
end

-- ---------------- Slash commands

SLASH_TOFUBOT1 = "/tofubot";
SLASH_TOFUBOT2 = "/tb";
SlashCmdList["TOFUBOT"] = function() TofuBot.ToggleBar(); end;

SLASH_TOFUBOTCOMMAND1 = "/tbc";
SlashCmdList["TOFUBOTCOMMAND"] = function(text)
	local id = tonumber(text);
	if id then
		TofuBot.Click(id);
	else
		TofuBot.Print("Type /tbc and the number of a button, for example /tbc 13.");
	end
end;

-- ---------------- Saved variables and start

-- Done at login, not when this addon loads, because another addon may put a whole new table in place while it loads.
local function DropStaleButtons()
	for key, id in pairs(TofuBotCommandBarConfig) do
		local command = TofuBotCommandById[id];
		if not command or command.slot ~= key or command.window then
			TofuBotCommandBarConfig[key] = nil;
		end
	end
end

local starter = CreateFrame("Frame");
starter:RegisterEvent("ADDON_LOADED");
starter:RegisterEvent("PLAYER_LOGIN");
starter:SetScript("OnEvent", function(self, event, name)
	if event == "PLAYER_LOGIN" then
		DropStaleButtons();
		TofuBot.StartBar();
	elseif name == "TofuBot" then
		TofuBotCommandBarConfig = TofuBotCommandBarConfig or {};
		TofuBotMinimapConfig = TofuBotMinimapConfig or {};
		TofuBotCharConfig = TofuBotCharConfig or {};
	end
end);
