-- Check for table that is shared between executions.
if not shared then
	return warn("No shared, no script.")
end

loadstring("getfenv().LPH_NO_VIRTUALIZE = function(...) return ... end")()
getfenv().PP_SCRAMBLE_NUM = function(...) return ... end
getfenv().PP_SCRAMBLE_STR = function(...) return ... end
getfenv().PP_SCRAMBLE_RE_NUM = function(...) return ... end

-- Module table.
local Ren = {}

-- Session counters shown on the Home page.
Ren.stats = { startedAt = os.clock(), blocks = 0, m1s = 0, punishes = 0, cancels = 0, stops = 0, hits = 0, damage = 0 }

-- Constants.
local BLOCK_KEY = Enum.KeyCode.F
local TOGGLE_KEY = Enum.KeyCode.RightShift
local COLORS = {
	bg = Color3.fromRGB(13, 15, 22),
	side = Color3.fromRGB(18, 20, 30),
	card = Color3.fromRGB(25, 28, 40),
	accent = Color3.fromRGB(94, 234, 212),
	accentDark = Color3.fromRGB(45, 140, 128),
	text = Color3.fromRGB(235, 240, 248),
	dim = Color3.fromRGB(140, 150, 172),
	off = Color3.fromRGB(52, 57, 76),
	good = Color3.fromRGB(110, 231, 160),
	now = Color3.fromRGB(250, 224, 110),
	bad = Color3.fromRGB(255, 105, 125),
	warn = Color3.fromRGB(255, 180, 100),
	ink = Color3.fromRGB(10, 12, 18),
}
local DASH_TYPES = {
	["10480793962"] = "RIGHT",
	["10480796021"] = "LEFT",
	["10491993682"] = "BACK",
	["10479335397"] = "FRONT",
}
local UPPERCUT_IDS = { ["10503381238"] = true, ["13379003796"] = true }
-- Seed animation ids from memory; unverified. Learn buttons add the real ones.
local SEED_IDS = {
	barrage = { ["10466974800"] = true },
	shove = { ["10471336737"] = true },
}
local ACTION_PRIORITIES = {
	[Enum.AnimationPriority.Action] = true,
	[Enum.AnimationPriority.Action2] = true,
	[Enum.AnimationPriority.Action3] = true,
	[Enum.AnimationPriority.Action4] = true,
}
local REACTION_STATES = {
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.PlatformStanding] = true,
	[Enum.HumanoidStateType.Dead] = true,
}
-- Enemies in these states are skipped, from the ignore list.
local ENEMY_IGNORE = { "DoingEmote", "CancelEmote", "CancelEmote2", "BeingLaunched", "Freeze" }
-- Animation names of blocks and hit reactions; these are never attacks.
local DEFENSIVE_WORDS = { "block", "guard", "stun", "react", "hurt", "flinch", "recoil", "ragdoll", "getup", "knock" }
local COUNTER_NAMES = { "Counter", "HunterCounter", "AtomicCounter" }
-- Features that can be toggled with a rebindable key.
local TOGGLE_BINDS = {
	{ setting = "autoBlock", key = "keyAutoBlock", title = "Auto Block" },
	{ setting = "consecBlock", key = "keyConsecBlock", title = "Consec Block" },
	{ setting = "frontBlock", key = "keyFrontBlock", title = "Front Dash Block" },
	{ setting = "shoveM1", key = "keyShoveM1", title = "Shove M1" },
	{ setting = "catchEnabled", key = "keySideDashM1", title = "Side Dash M1" },
	{ setting = "bdcCatch", key = "keyBackdashM1", title = "Backdash Cancel M1" },
	{ setting = "autoEvasive", key = "keyEvasive", title = "Auto Evasive" },
	{ setting = "punishBlock", key = "keyPunishBlock", title = "Punish M1" },
	{ setting = "punishConsec", key = "keyPunishConsec", title = "Punish Consec" },
	{ setting = "sideBoost", key = "keySideBoost", title = "Side Dash Boost" },
	{ setting = "dashStop", key = "keyDashStopToggle", title = "Dash Cancel" },
}
-- Swings at or under this length count as M1s for Punish Blocked M1.
local M1_MAX_LENGTH = 1.0
local EVASIVE_KEYS = { Back = Enum.KeyCode.S, Left = Enum.KeyCode.A, Right = Enum.KeyCode.D }
local SMOOTH = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local QUICK = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Services.
local playersService = game:GetService("Players")
local runService = game:GetService("RunService")
local lightingService = game:GetService("Lighting")
local userInputService = game:GetService("UserInputService")
local tweenService = game:GetService("TweenService")
local statsService = game:GetService("Stats")
local httpService = game:GetService("HttpService")
local coreGuiService = game:GetService("CoreGui")

-- Bot.
-- Only the fields the Combat and Dashes engine reads; Bot.* helpers live further down.
local Bot = {
	swings = setmetatable({}, { __mode = "k" }),
	backs = setmetatable({}, { __mode = "k" }),
	dashMemory = setmetatable({}, { __mode = "k" }),
	selfLastM1 = nil,
	armed = nil,
	anticipateAt = 0,
	lastAction = nil,
	lastUppercut = nil,
	expectDash = nil,
	cancelCount = 0,
	cancelAt = 0,
	boosting = false,
	popups = {},
}

-- State.
local localPlayer = playersService.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local connections = {}
local logLines = {}
local seenTracks = setmetatable({}, { __mode = "k" })
local ownSeen = setmetatable({}, { __mode = "k" })
local lastTime = setmetatable({}, { __mode = "k" })
local ownTime = setmetatable({}, { __mode = "k" })
local watched = setmetatable({}, { __mode = "k" })
local enemyHealth = setmetatable({}, { __mode = "k" })
local enemyHurtAt = setmetatable({}, { __mode = "k" })
local enemyBlockedAt = setmetatable({}, { __mode = "k" })
local lastMoveEnd = setmetatable({}, { __mode = "k" })
local counterSeen = setmetatable({}, { __mode = "k" })
local moves = {}
local dashes = {}
local espObjects = {}
local uiRefreshers = {}
local friendCache = {}
-- Learned animations and move timings survive re-executes.
local learned = shared.RenLearned or { barrage = {}, shove = {}, uppercut = {} }
shared.RenLearned = learned
learned.back = learned.back or {}
learned.front = learned.front or {}
learned.left = learned.left or {}
learned.right = learned.right or {}
learned.m1 = learned.m1 or {}
-- Measured dash speeds per dash kind survive re-executes.
local dashSpeeds = shared.RenSpeeds or {}
shared.RenSpeeds = dashSpeeds
local moveData = shared.RenMoves or {}
shared.RenMoves = moveData
local remoteCache = nil
local heldBlocks = 0
local blockHoldUntil = 0
local blockUntil = 0
local pingAverage = nil
local pingDeviation = 0
local pingSampledAt = 0
local frameTime = 1 / 60
local punishLockedUntil = 0
local bindCapture = nil
local blockDown = false
local nextEvasiveAt = 0
local ragdollSince = nil
local m1ButtonCache = nil
local evasiveLockedUntil = 0
local ownActionUntil = 0
local ownReactUntil = 0
local lockState = nil
local alignOrientation = nil
local alignAttachment = nil
local techBusy = false
local learning = nil
local labRun = nil
local labDummy = nil
local boundHumanoid = nil
local lastHealth = 0
local gui = nil
local holder = nil
local presetStatus = "No preset action yet"
local originalShadows = lightingService.GlobalShadows

local Settings = {
	friendCheck = false,
	autoBlock = false,
	blockRate = 100,
	blockAfterMode = "Auto",
	blockAfter = 0.06,
	blockHoldMode = "Auto",
	frontRate = 100,
	catchRate = 100,
	bdcRate = 100,
	punishRate = 100,
	shoveRate = 100,
	evasiveChance = 100,
	blockFull = true,
	broadDetect = true,
	m1Method = "Remote+Mobile",
	adaptiveBlock = true,
	blockRange = 22,
	blockHold = 0.35,
	blockLead = 0.1,
	faceCheck = false,
	selfGrace = 0.1,
	blockTail = 0.25,
	autoEvasive = false,
	uppercutMacro = false,
	evasiveMode = "Ragdoll",
	evasiveDirection = "Back",
	evasiveBlock = false,
	evasiveRate = 0.06,
	consecBlock = false,
	consecChance = 100,
	consecRange = 18,
	shoveM1 = false,
	shoveDelay = 0.07,
	shoveRange = 15,
	catchEnabled = false,
	catchVisual = true,
	catchFace = true,
	catchPing = true,
	catchRange = 30,
	catchReach = 10,
	catchSmart = true,
	catchSpeed = 60,
	blockShove = false,
	blockFov = 360,
	blockFace = true,
	dashPredict = true,
	predictRange = 28,
	predictReach = 11,
	predictTail = 0.5,
	catchOffset = 0.05,
	catchDelay = 0.2,
	catchLock = 1.5,
	catchZones = true,
	catchCloseRange = 15,
	catchCloseDelay = 0,
	catchFarDelay = 0.3,
	catchAccurate = true,
	lagComp = true,
	lagMax = 300,
	lagJitter = 1,
	punishBlock = false,
	punishConsec = false,
	punishRange = 18,
	punishOffset = 0.03,
	sideBoost = false,
	boostLength = 1.65,
	dashCancelPopup = true,
	keyAutoBlock = "None",
	keyConsecBlock = "None",
	keyFrontBlock = "None",
	keyShoveM1 = "None",
	keySideDashM1 = "None",
	keyBackdashM1 = "None",
	keyEvasive = "None",
	keyPunishBlock = "None",
	keyPunishConsec = "None",
	keySideBoost = "None",
	bdcCatch = false,
	bdcRange = 25,
	bdcReach = 12,
	bdcDelay = 0,
	frontBlock = true,
	frontRange = 30,
	frontM1 = true,
	frontM1Range = 30,
	frontMaxHold = 0,
	frontTail = 0.4,
	frontLane = 9,
	frontLead = 0.15,
	bdcWindow = 0.4,
	counterBait = true,
	counterPunish = false,
	esp = false,
	fovEnabled = false,
	fov = 90,
	noShadows = false,
	debugConsole = false,
	presetSlot = "Slot 1",
	labPing = 60,
	labDryRun = true,
	hookWindow = 0.5,
	dashPredictor = true,
	dashAnticipate = true,
	predictLead = 0.03,
	uiTransparency = 0.3,
	animatedBg = true,
	uiTheme = "Teal",
	uiScale = 1,
	toasts = true,
	hud = true,
	autoSave = true,
	keyMenu = TOGGLE_KEY.Name,
	keyPanic = "None",
	favorites = "",
	spinModel = true,
	dashStop = false,
	keyDashStopToggle = "None",
	keyDashStop = "None",
	dashStopHold = 0.12,
	dashStopAnim = true,
	dashStopSize = 72,
	dashStopX = 0.88,
	dashStopY = 0.62,
}

---Connect a signal and track it for detach.
---@param signal RBXScriptSignal
---@param callback function
local function connect(signal, callback)
	local connection = signal:Connect(callback)
	table.insert(connections, connection)
	return connection
end

---Create an instance with properties in one call.
---@param className string
---@param properties table
---@param parent Instance?
local function newInstance(className, properties, parent)
	local instance = Instance.new(className)
	for key, value in pairs(properties) do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

---Play a smooth tween on an instance.
---@param instance Instance
---@param properties table
---@param info TweenInfo?
local function tween(instance, properties, info)
	tweenService:Create(instance, info or SMOOTH, properties):Play()
end

---Add a line to the debug log.
---@param text string
local function log(text)
	table.insert(logLines, string.format("%5.1f  %s", os.clock() % 1000, text))
	if #logLines > 60 then
		table.remove(logLines, 1)
	end

	if Settings.debugConsole then
		print("[Ren] " .. text)
	end
end

---Get the current ping in milliseconds.
---@return number
local function getPing()
	local ok, value = pcall(function()
		return statsService.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)

	return ok and value or 0
end

---Get the ping used for timing; the lab can simulate a different one.
---@return number
function Ren.effectivePing()
	if labRun then
		return Settings.labPing
	end

	return getPing()
end

---Sample ping and frame time so timing uses a smoothed value plus jitter.
---@param delta number
function Ren.updateLag(delta)
	frameTime = frameTime * 0.9 + math.clamp(delta, 0.002, 0.1) * 0.1

	local now = os.clock()
	if now - pingSampledAt < 0.1 then
		return
	end
	pingSampledAt = now

	local ping = getPing()
	if ping <= 0 then
		return
	end

	if not pingAverage then
		pingAverage = ping
		return
	end

	pingDeviation = pingDeviation * 0.9 + math.abs(ping - pingAverage) * 0.1
	pingAverage = pingAverage * 0.9 + ping * 0.1
end

---Seconds to send an input early: the round trip (the animation we see is half a
---ping old and the input needs half a ping to arrive), plus jitter and one frame.
---@return number
local function getLead()
	if labRun then
		return Settings.labPing / 1000
	end

	if not Settings.lagComp then
		return getPing() / 1000
	end

	local base = pingAverage or getPing()
	local milliseconds = math.min(base + pingDeviation * Settings.lagJitter, Settings.lagMax)
	return milliseconds / 1000 + frameTime
end

---Roll a feature's rate: true when it should react to this trigger.
---@param rate number 0 to 100
---@return boolean
function Ren.roll(rate)
	if rate >= 100 then
		return true
	end

	return rate > 0 and math.random() * 100 < rate
end

---Random reaction slop in seconds that grows as a rate drops below 100.
---@param rate number 0 to 100
---@param maximum number Slop at 0%.
---@return number
function Ren.slop(rate, maximum)
	return (1 - math.clamp(rate, 0, 100) / 100) * maximum * math.random()
end

-- Timings per animation and the timing log survive re-executes.
Ren.timings = shared.RenTimings or {}
shared.RenTimings = Ren.timings
Ren.timingLog = {}

---Add a line to the timing log.
---@param text string
function Ren.timeLog(text)
	table.insert(Ren.timingLog, string.format("%6.2f  %s", os.clock() % 1000, text))
	if #Ren.timingLog > 80 then
		table.remove(Ren.timingLog, 1)
	end
end

---Record a seen enemy animation in the timings table.
---@param ctx table
---@return string
function Ren.noteTiming(ctx)
	local key = ctx.id or ("name:" .. ctx.track.Name)
	local row = Ren.timings[key]
	if not row then
		row = { seen = 0 }
		Ren.timings[key] = row
	end

	row.id = ctx.id
	row.name = ctx.track.Name
	row.kind = ctx.kind
	row.length = ctx.track.Length
	row.moveKey = ctx.id or "0"
	row.lastAt = os.clock()
	row.seen += 1

	Ren.timeLog(string.format("%s %s len %.2fs d=%d", ctx.kind, ctx.id or ctx.track.Name, ctx.track.Length, ctx.distance))
	return key
end

---Text for the animation timings list: length, learned hit frame and our block timing.
---@return string
function Ren.timingText()
	local rows = {}
	for _, row in pairs(Ren.timings) do
		table.insert(rows, row)
	end

	table.sort(rows, function(a, b)
		return (a.lastAt or 0) > (b.lastAt or 0)
	end)

	local lines = {}
	for index = 1, math.min(#rows, 30) do
		local row = rows[index]
		local data = moveData[row.moveKey]
		local hit = data and data.hit and string.format("%.2fs x%d", data.hit, data.hits) or "-"
		local block = row.blockAt and string.format("%.2fs", row.blockAt) or "-"
		table.insert(lines, string.format("%-7s %-11s len %.2fs hit %s block %s seen %d", row.kind, (row.id or row.name):sub(1, 11), row.length or 0, hit, block, row.seen))
	end

	return #lines > 0 and table.concat(lines, "\n") or "No animations seen yet"
end

---Text for the timing logger: the latest lines.
---@return string
function Ren.timingLogText()
	local log = Ren.timingLog
	if #log == 0 then
		return "Nothing logged yet"
	end

	return table.concat(log, "\n", math.max(#log - 24, 1), #log)
end

---Record an event while a lab test is running.
---@param name string
---@param data table?
local function labEvent(name, data)
	if labRun then
		table.insert(labRun.events, { name = name, t = os.clock() - labRun.t0, data = data or {} })
	end
end

---Get our character, root and humanoid.
---@return Model?, BasePart?, Humanoid?
local function getMe()
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return character, root, humanoid
end

---Check whether a character belongs to a friend.
---@param character Model
---@return boolean
local function isFriend(character)
	local player = playersService:GetPlayerFromCharacter(character)
	if not player then
		return false
	end

	if friendCache[player.UserId] == nil then
		friendCache[player.UserId] = false
		task.spawn(function()
			local ok, result = pcall(function()
				return localPlayer:IsFriendsWith(player.UserId)
			end)
			friendCache[player.UserId] = ok and result == true
		end)
	end

	return friendCache[player.UserId] == true
end

---Check whether a character is whitelisted or a skipped friend.
---@param character Model
---@return boolean
local function isIgnored(character)
	local player = playersService:GetPlayerFromCharacter(character)
	if player and Settings["wl_" .. player.Name] then
		return true
	end

	return Settings.friendCheck and isFriend(character)
end

---Get the character's input remote that the game's own controls fire.
---@return RemoteEvent?
local function getRemote()
	local character = localPlayer.Character
	if remoteCache and remoteCache.Parent and character and remoteCache:IsDescendantOf(character) then
		return remoteCache
	end

	remoteCache = nil
	local found = character and character:FindFirstChild("Communicate", true)
	if found and found:IsA("RemoteEvent") then
		remoteCache = found
	end

	return remoteCache
end

---Fire the game's own listeners of an input signal with a synthetic input.
---@param signal RBXScriptSignal
---@param inputType Enum.UserInputType
---@param state Enum.UserInputState
---@return boolean
local function fireInputListeners(signal, inputType, state)
	if not getconnections then
		return false
	end

	local fakeInput = {
		UserInputType = inputType,
		UserInputState = state,
		KeyCode = Enum.KeyCode.Unknown,
		Position = Vector3.zero,
		Delta = Vector3.zero,
		IsModifierKeyDown = function()
			return false
		end,
	}

	local fired = 0
	for _, connection in ipairs(getconnections(signal)) do
		local callback = connection.Function
		-- Engine connections have no Lua function; skip them and our own.
		if callback and not (isexecutorclosure and isexecutorclosure(callback)) then
			fired += 1
			task.spawn(function()
				pcall(function()
					connection:Fire(fakeInput, false)
				end)
			end)
		end
	end

	return fired > 0
end

---Find an on-screen M1 button.
---@return GuiButton?
local function findM1Button()
	if m1ButtonCache and m1ButtonCache.Parent then
		return m1ButtonCache
	end

	for _, descendant in ipairs(playerGui:GetDescendants()) do
		if descendant:IsA("GuiButton") then
			local name = descendant.Name:lower()
			if name == "m1" or name:find("attack", 1, true) or name:find("click", 1, true) then
				m1ButtonCache = descendant
				return descendant
			end
		end
	end

	return nil
end

---Fire the signals of a gui button the way a tap would.
---@param button GuiButton
---@param down boolean
local function pressButton(button, down)
	local names = down and { "MouseButton1Down", "InputBegan", "Activated", "MouseButton1Click" } or { "MouseButton1Up", "InputEnded" }
	for _, signalName in ipairs(names) do
		for _, connection in ipairs(getconnections(button[signalName])) do
			task.spawn(function()
				pcall(function()
					connection:Fire({
						UserInputType = Enum.UserInputType.Touch,
						UserInputState = down and Enum.UserInputState.Begin or Enum.UserInputState.End,
						KeyCode = Enum.KeyCode.Unknown,
						Position = Vector3.zero,
					})
				end)
			end)
		end
	end
end

---Send an M1 with a specific method.
---@param method string
---@param reason string?
---@return boolean
local function sendM1(method, reason)
	Ren.lastM1At = os.clock()
	local tag = string.format("%s (%s)", method, reason or "?")

	if method == "Remote+Mobile" or method == "Remote" then
		local remote = getRemote()
		if not remote then
			log("M1 FAILED: no Communicate remote " .. tag)
			return false
		end

		local mobile = method == "Remote+Mobile"
		remote:FireServer(mobile and { Goal = "LeftClick", Mobile = true } or { Goal = "LeftClick" })
		task.delay(0.06, function()
			local current = getRemote()
			if current then
				current:FireServer(mobile and { Goal = "LeftClickRelease", Mobile = true } or { Goal = "LeftClickRelease" })
			end
		end)
	elseif method == "Signal" then
		if not fireInputListeners(userInputService.InputBegan, Enum.UserInputType.MouseButton1, Enum.UserInputState.Begin) then
			log("M1 FAILED: no input listeners " .. tag)
			return false
		end

		task.delay(0.06, function()
			fireInputListeners(userInputService.InputEnded, Enum.UserInputType.MouseButton1, Enum.UserInputState.End)
		end)
	else
		local button = getconnections and findM1Button()
		if not button then
			log("M1 FAILED: no M1 button found " .. tag)
			return false
		end

		pressButton(button, true)
		task.delay(0.06, function()
			pressButton(button, false)
		end)
	end

	log("M1 sent via " .. tag)
	return true
end

---Send an M1 with the selected method.
---@param reason string?
---@return boolean
local function clickM1(reason)
	if labRun then
		labEvent("M1", { reason = reason })
		if Settings.labDryRun then
			log("M1 (dry run) " .. tostring(reason))
			return true
		end
	end

	local sent = sendM1(Settings.m1Method, reason)
	if sent then
		Ren.stats.m1s += 1
	end

	return sent
end

---Keep block held for at least a duration; overlapping requests extend it.
---@param duration number
---@return boolean
local function requestBlock(duration)
	if labRun then
		labEvent("BLOCK", { duration = duration })
		if Settings.labDryRun then
			return true
		end
	end

	if not getRemote() then
		log("block FAILED: no Communicate remote")
		return false
	end

	blockUntil = math.max(blockUntil, os.clock() + duration)
	blockHoldUntil = blockUntil
	return true
end

---Start holding block until releaseBlock is called.
---@return boolean
local function holdBlock()
	if labRun then
		labEvent("HOLD")
		if Settings.labDryRun then
			return true
		end
	end

	if not getRemote() then
		log("block hold FAILED: no Communicate remote")
		return false
	end

	heldBlocks += 1
	return true
end

---Let go of one held block.
local function releaseBlock()
	if labRun then
		labEvent("RELEASE")
	end

	heldBlocks = math.max(heldBlocks - 1, 0)
end

---Hold block for a duration, defaulting to the Hold Time setting.
---@param duration number?
---@return boolean
local function pressBlock(duration)
	return requestBlock(duration or Settings.blockHold)
end

---Press or release the block key so it matches what has been requested.
function Ren.updateBlockController()
	local now = os.clock()
	local want = now < blockUntil or heldBlocks > 0
	if heldBlocks > 0 then
		blockHoldUntil = now + 0.2
	end

	if want == blockDown then
		return
	end

	local remote = getRemote()
	if not remote then
		blockDown = false
		return
	end

	blockDown = want
	Ren.blockPressedAt = now
	remote:FireServer({ Goal = want and "KeyPress" or "KeyRelease", Key = BLOCK_KEY })
	if want then
		Ren.stats.blocks += 1
		log("block down")
	end
end

---Check the game's cooldown display for a move or dash.
---@param name string
---@return boolean
local function isOnCooldown(name)
	local bar = playerGui:FindFirstChild("Bar")
	local magic = bar and bar:FindFirstChild("MagicHealth")
	local cooldowns = magic and magic:FindFirstChild("cdholder")
	local entry = cooldowns and cooldowns:FindFirstChild(name, true)
	local template = entry and entry:FindFirstChild("template")
	local fill = template and template:FindFirstChild("Fill")

	return fill ~= nil and fill.Size.Y.Scale > 0.01
end

---Hold block and dash away to dodge a move.
---@return boolean
function Ren.pressEvasive()
	local now = os.clock()
	if now < evasiveLockedUntil or not Ren.roll(Settings.evasiveChance) then
		return false
	end

	local remote = getRemote()
	if not remote then
		log("evasive FAILED: no Communicate remote")
		return false
	end

	evasiveLockedUntil = now + 1
	requestBlock(0.4)
	task.delay(0.04, function()
		local current = getRemote()
		if current then
			current:FireServer({ Dash = EVASIVE_KEYS[Settings.evasiveDirection], Key = Enum.KeyCode.Q, Goal = "KeyPress" })
		end
	end)

	log("evasive sent (" .. Settings.evasiveDirection .. ")")
	return true
end

---Check whether we are ragdolled or knocked down.
---@param character Model
---@param humanoid Humanoid
---@return boolean
local function isRagdolled(character, humanoid)
	if character:FindFirstChild("Ragdoll") or character:GetAttribute("Ragdoll") then
		return true
	end

	return REACTION_STATES[humanoid:GetState()] == true
end

---Spam dash while ragdolled so the ragdoll gets cancelled.
function Ren.updateEvasive()
	local character, _, humanoid = getMe()
	local active = Settings.autoEvasive and Settings.evasiveMode ~= "Consec"
	if not active or not character or not humanoid or humanoid.Health <= 0 or not isRagdolled(character, humanoid) then
		ragdollSince = nil
		return
	end

	local now = os.clock()
	if not ragdollSince then
		ragdollSince = now
		Ren.ragdollSkip = not Ren.roll(Settings.evasiveChance)
		log("ragdolled: spamming dash")
	end

	-- Stop after a while so a long knockdown does not spam forever.
	if Ren.ragdollSkip or now - ragdollSince > 4 or now < nextEvasiveAt then
		return
	end

	local remote = getRemote()
	if not remote then
		return
	end

	nextEvasiveAt = now + Settings.evasiveRate
	if Settings.evasiveBlock then
		requestBlock(0.15)
	end
	remote:FireServer({ Dash = EVASIVE_KEYS[Settings.evasiveDirection], Key = Enum.KeyCode.Q, Goal = "KeyPress" })
end

---Get the numeric asset id of an animation track.
---@param track AnimationTrack
---@return string?
local function getTrackId(track)
	local animation = track.Animation
	local id = animation and animation.AnimationId
	return id and id:match("%d+")
end

---Decide whether an animation track just started a new play.
---Games replay one track object, so a seen track can still start again.
---@param seen table
---@param times table
---@param track AnimationTrack
---@param fromEvent boolean
---@return boolean
local function isNewPlay(seen, times, track, fromEvent)
	local now = os.clock()
	local seenAt = seen[track]
	local position = track.TimePosition
	local previous = times[track]
	times[track] = position

	if not seenAt then
		seen[track] = now
		return fromEvent or position <= 0.35
	end

	if fromEvent then
		-- The poll and the event can report the same play a frame apart.
		if now - seenAt < 0.05 then
			return false
		end

		seen[track] = now
		return true
	end

	-- Polled: the track restarted if its time went backwards.
	if previous and position < previous - 0.05 and track.IsPlaying then
		seen[track] = now
		return position <= 0.35
	end

	return false
end

---Check whether a character is mid counter.
---@param character Model
---@return boolean
local function isCountering(character)
	for _, name in ipairs(COUNTER_NAMES) do
		if character:FindFirstChild(name) then
			return true
		end
	end

	return false
end

---Check whether a character looks like it is blocking.
---@param character Model
---@return boolean
local function isBlocking(character)
	if character:GetAttribute("Blocking") or character:FindFirstChild("Blocking") then
		return true
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return false
	end

	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		if track.Name:lower():find("block", 1, true) and track.WeightCurrent > 0.1 then
			return true
		end
	end

	return false
end

---While block should be held, make sure the game still has it held.
---The game can drop block on its own when the screen is touched, so press it again.
function Ren.resyncBlock()
	if not blockDown then
		return
	end

	local now = os.clock()
	local character = localPlayer.Character
	if not character then
		return
	end

	local holding = isBlocking(character)
	if holding then
		-- The block signal works for us, so a missing one later means it was dropped.
		Ren.blockSignal = true
		return
	end

	if not Ren.blockSignal or now - (Ren.blockPressedAt or 0) < 0.2 then
		return
	end

	local remote = getRemote()
	if remote then
		Ren.blockPressedAt = now
		remote:FireServer({ Goal = "KeyPress", Key = BLOCK_KEY })
		log("block resync: pressed again")
	end
end

---Remove the orientation constraint used by the lock.
local function releaseAlign()
	if alignOrientation then
		alignOrientation:Destroy()
		alignOrientation = nil
	end

	if alignAttachment then
		alignAttachment:Destroy()
		alignAttachment = nil
	end
end

---Get the orientation constraint, creating it if needed.
---@param myRoot BasePart
---@return AlignOrientation
function Ren.getAlign(myRoot)
	if alignOrientation and alignOrientation.Parent == myRoot and alignAttachment and alignAttachment.Parent == myRoot then
		return alignOrientation
	end

	releaseAlign()
	alignAttachment = newInstance("Attachment", { Name = "RenAlign" }, myRoot)
	alignOrientation = newInstance("AlignOrientation", {
		Mode = Enum.OrientationAlignmentMode.OneAttachment,
		Attachment0 = alignAttachment,
		RigidityEnabled = false,
		MaxTorque = 1e9,
		MaxAngularVelocity = math.huge,
		Responsiveness = 80,
	}, myRoot)

	return alignOrientation
end

---Release the character lock and give rotation back to the game.
local function stopLock()
	releaseAlign()

	if not lockState then
		return
	end

	local humanoid = lockState.humanoid
	if humanoid and humanoid.Parent and lockState.autoRotate ~= nil then
		humanoid.AutoRotate = lockState.autoRotate
	end

	lockState = nil
end

---Lock our character onto a target for the configured time.
---@param targetRoot BasePart
---@param force boolean? Keep locking even when Lock Target is off.
local function startLock(targetRoot, force)
	if lockState then
		lockState.force = force or lockState.force
		lockState.root = targetRoot
		lockState.expires = os.clock() + Settings.catchLock
		return
	end

	local _, _, humanoid = getMe()
	lockState = {
		force = force,
		root = targetRoot,
		expires = os.clock() + Settings.catchLock,
		humanoid = humanoid,
		autoRotate = humanoid and humanoid.AutoRotate,
	}

	-- Stop the game turning the character back while locked.
	if humanoid then
		humanoid.AutoRotate = false
	end
end

---Turn the character at the target's predicted position.
---@param myRoot BasePart
---@param snap boolean
local function updateLock(myRoot, snap)
	if not lockState then
		return
	end

	if (not Settings.catchFace and not lockState.force) or os.clock() > lockState.expires or not lockState.root.Parent then
		return stopLock()
	end

	-- Aim where the target will be once our input reaches the server.
	local lead = (Settings.catchPing and getLead() or 0) + 0.03
	local predicted = lockState.root.Position + lockState.root.AssemblyLinearVelocity * lead
	local direction = (predicted - myRoot.Position) * Vector3.new(1, 0, 1)
	if direction.Magnitude < 0.1 then
		return
	end

	local goal = CFrame.lookAt(myRoot.Position, myRoot.Position + direction)
	if snap then
		myRoot.CFrame = goal
	end

	-- A constraint turns us without rewriting position, so walking still works.
	Ren.getAlign(myRoot).CFrame = goal
end

---Keep the character lock tracking its target every frame.
function Ren.updateLockFrame()
	local _, myRoot = getMe()
	if not myRoot then
		return stopLock()
	end

	-- The tech turns the character itself.
	if not techBusy then
		updateLock(myRoot, false)
	end
end

---Stretch a box adornment into a line between two world positions.
---@param adornment BoxHandleAdornment
---@param myRoot BasePart
---@param startPosition Vector3
---@param endPosition Vector3
local function setLine(adornment, myRoot, startPosition, endPosition)
	local length = (endPosition - startPosition).Magnitude
	if length < 0.05 then
		adornment.Visible = false
		return
	end

	adornment.Visible = true
	adornment.Adornee = myRoot
	adornment.Size = Vector3.new(adornment.Size.X, adornment.Size.Y, length)
	adornment.CFrame = myRoot.CFrame:ToObjectSpace(CFrame.lookAt((startPosition + endPosition) / 2, endPosition))
end

---Build the timing rings, line and card for a tracked dash.
---@param entry table
---@param myRoot BasePart
function Ren.createVisual(entry, myRoot)
	local flat = CFrame.new(0, -2.9, 0) * CFrame.Angles(math.rad(90), 0, 0)

	local target = newInstance("CylinderHandleAdornment", {
		Adornee = entry.root,
		Height = 0.12,
		Radius = 2.6,
		InnerRadius = 2.2,
		CFrame = flat,
		Color3 = COLORS.accent,
		Transparency = 0.35,
		AlwaysOnTop = true,
		ZIndex = 1,
	}, holder)

	local ring = newInstance("CylinderHandleAdornment", {
		Adornee = entry.root,
		Height = 0.12,
		Radius = 7,
		InnerRadius = 6.65,
		CFrame = flat,
		Color3 = COLORS.accentDark,
		Transparency = 0.1,
		AlwaysOnTop = true,
		ZIndex = 2,
	}, holder)

	local baseLine = newInstance("BoxHandleAdornment", {
		Adornee = myRoot,
		Size = Vector3.new(0.2, 0.05, 1),
		Color3 = COLORS.accentDark,
		Transparency = 0.55,
		AlwaysOnTop = true,
		ZIndex = 1,
	}, holder)

	local progressLine = newInstance("BoxHandleAdornment", {
		Adornee = myRoot,
		Size = Vector3.new(0.3, 0.08, 1),
		Color3 = COLORS.accent,
		Transparency = 0.05,
		AlwaysOnTop = true,
		ZIndex = 3,
	}, holder)

	local billboard = newInstance("BillboardGui", {
		Adornee = entry.root,
		Size = UDim2.fromOffset(170, 44),
		StudsOffset = Vector3.new(0, 4.2, 0),
		AlwaysOnTop = true,
	}, holder)

	local card = newInstance("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(10, 10, 10),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, billboard)
	newInstance("UICorner", { CornerRadius = UDim.new(1, 0) }, card)
	local stroke = newInstance("UIStroke", { Color = COLORS.accent, Transparency = 0.3, Thickness = 1.5 }, card)

	local label = newInstance("TextLabel", {
		Position = UDim2.fromOffset(0, 5),
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
	}, card)

	local track = newInstance("Frame", {
		Position = UDim2.new(0.1, 0, 0, 30),
		Size = UDim2.new(0.8, 0, 0, 6),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
	}, card)
	newInstance("UICorner", { CornerRadius = UDim.new(1, 0) }, track)

	local fill = newInstance("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
	}, track)
	newInstance("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)

	entry.visual = {
		baseLine = baseLine,
		progressLine = progressLine,
		target = target,
		ring = ring,
		billboard = billboard,
		stroke = stroke,
		label = label,
		fill = fill,
	}
end

---Update the rings, line and card for the time left until the M1.
---@param entry table
---@param remaining number
---@param myRoot BasePart
function Ren.updateVisual(entry, remaining, myRoot)
	local visual = entry.visual
	local alpha = math.clamp(remaining / math.max(entry.delay or 0.2, 0.01), 0, 1)
	local counter = entry.countering
	local now = remaining <= 0.04 and not counter
	local radius = 2.6 + (7 - 2.6) * alpha
	local color = counter and COLORS.bad or (now and COLORS.now or COLORS.accent)

	-- Inner radius first so it never exceeds the radius while shrinking.
	visual.ring.InnerRadius = math.max(radius - 0.35, 0)
	visual.ring.Radius = radius
	visual.ring.Color3 = counter and COLORS.bad or (now and COLORS.now or COLORS.accentDark)

	visual.target.InnerRadius = now and 0 or 2.2
	visual.target.Color3 = color
	visual.target.Transparency = now and 0.15 or 0.35

	visual.stroke.Color = color
	visual.fill.BackgroundColor3 = color
	visual.fill.Size = UDim2.fromScale(1 - alpha, 1)
	visual.label.TextColor3 = counter and COLORS.bad or (now and COLORS.now or COLORS.text)
	if counter then
		visual.label.Text = string.format("%s  COUNTER", entry.kind)
	elseif now then
		visual.label.Text = string.format("%s  M1 NOW", entry.kind)
	else
		visual.label.Text = string.format("%s  M1 in %.2fs", entry.kind, remaining)
	end

	-- Ground line from us to them; the bright part fills as the M1 window nears.
	local ground = Vector3.new(0, -2.9, 0)
	local startPosition = myRoot.Position + ground
	local endPosition = entry.root.Position + ground
	local progress = startPosition:Lerp(endPosition, 1 - alpha)

	setLine(visual.baseLine, myRoot, startPosition, endPosition)
	setLine(visual.progressLine, myRoot, startPosition, progress)
	visual.baseLine.Color3 = counter and COLORS.bad or (now and COLORS.now or COLORS.accentDark)
	visual.progressLine.Color3 = color
end

---Destroy the visual of a tracked dash.
---@param entry table
local function destroyVisual(entry)
	local visual = entry.visual
	if not visual then
		return
	end

	visual.baseLine:Destroy()
	visual.progressLine:Destroy()
	visual.target:Destroy()
	visual.ring:Destroy()
	visual.billboard:Destroy()
	entry.visual = nil
end

---Check whether an animation track has finished.
---@param track AnimationTrack
---@param elapsed number
---@return boolean
local function trackEnded(track, elapsed)
	if not track.IsPlaying then
		return true
	end

	local length = track.Length
	if length > 0 and elapsed > length + 0.5 then
		return true
	end

	return elapsed > 6
end

---Hold block while a front dash is aimed at us and about to arrive, let go if it veers off.
---@param entry table
---@param myRoot BasePart
function Ren.updateFront(entry, myRoot)
	local now = os.clock()
	local offset = (myRoot.Position - entry.root.Position) * Vector3.new(1, 0, 1)
	local distance = offset.Magnitude
	local look = entry.root.CFrame.LookVector * Vector3.new(1, 0, 1)

	-- Aimed means we sit inside the lane their dash runs down.
	local aimed = distance < 6
	if not aimed and look.Magnitude > 0.1 and distance > 0.1 then
		local along = look.Unit:Dot(offset)
		local lateral = math.sqrt(math.max(distance * distance - along * along, 0))
		aimed = along > 0 and lateral <= Settings.frontLane
	end

	if aimed then
		entry.aimedAt = now
	end

	-- Closing speed over a short window, other players only update a few times a second.
	local history = entry.history
	if not history then
		history = {}
		entry.history = history
	end

	table.insert(history, { t = now, distance = distance })
	while #history > 2 and now - history[1].t > 0.15 do
		table.remove(history, 1)
	end

	local closing = 0
	local oldest = history[1]
	if oldest and now - oldest.t >= 0.03 then
		closing = (oldest.distance - distance) / (now - oldest.t)
	end

	if aimed then
		entry.peakSpeed = math.max(entry.peakSpeed or 0, closing)
	end

	-- Seconds until the dash is inside hit range; assume a fast dash until one is measured.
	local speed = math.max(closing, dashSpeeds.FRONT or 0, 40)
	local eta = math.max(distance - Settings.predictReach, 0) / speed

	if not entry.holding then
		if entry.rolled and aimed and eta <= getLead() + Settings.frontLead - entry.slop and holdBlock() then
			entry.holding = true

			-- Face them so the block covers the hit.
			if Settings.blockFace then
				startLock(entry.root, true)
				updateLock(myRoot, true)
			end

			log(string.format("front dash: holding block (arrives in %.2fs)", eta))
			Ren.timeLog(string.format("front dash block, arrives in %.2fs", eta))
		end
	elseif now - (entry.aimedAt or 0) > 0.25 then
		entry.holding = false
		releaseBlock()
		log("front dash: veered off, block released")
	end
end

---Release held blocks and M1 when a front dash ends close to us.
---@param entry table
---@param silent boolean?
function Ren.onDashEnded(entry, silent)
	if entry.holding then
		entry.holding = false

		-- Keep blocking a moment longer: the M1 usually comes right after the dash.
		if not silent then
			requestBlock(Settings.frontTail)
		end
		releaseBlock()
	end

	if silent or entry.kind ~= "FRONT" or not Settings.frontM1 or not entry.rolled or not entry.root.Parent then
		return
	end

	local _, myRoot = getMe()
	if not myRoot or (entry.root.Position - myRoot.Position).Magnitude > Settings.frontM1Range then
		return
	end

	if Settings.counterBait and isCountering(entry.root.Parent) then
		return
	end

	if Settings.catchFace then
		startLock(entry.root, true)
		updateLock(myRoot, true)
	end
	clickM1("front dash end")
end

---Remove a tracked dash and its visual.
---@param track AnimationTrack
---@param silent boolean? Skip the end-of-dash M1.
local function untrackDash(track, silent)
	local entry = dashes[track]
	if entry then
		destroyVisual(entry)

		-- Remember how fast this kind of dash really is.
		local peak = entry.peakSpeed or 0
		if not silent and peak > 20 and peak < 200 then
			local previous = dashSpeeds[entry.kind]
			dashSpeeds[entry.kind] = previous and (previous * 0.7 + peak * 0.3) or peak
		end

		Ren.onDashEnded(entry, silent)
	end
	dashes[track] = nil
end

---Start tracking a dash in range.
---@param ctx table
local function onDashTrack(ctx)
	local kind = ctx.kind
	local enabled, range
	if kind == "BACK" then
		enabled, range = Settings.bdcCatch, Settings.bdcRange
	elseif kind == "FRONT" then
		enabled, range = Settings.autoBlock and Settings.frontBlock, Settings.frontRange
	else
		enabled = Settings.catchEnabled or Settings.catchVisual or Settings.catchFace or Settings.dashPredict
		range = math.max(Settings.catchRange, Settings.dashPredict and Settings.predictRange or 0)
	end

	if not enabled or ctx.distance > range then
		return
	end

	-- A backdash cancel is a move followed right away by a back dash. The move
	-- can register on either side of the dash animation, so check both orders.
	local cancel = false
	local cancelFrom = nil
	if kind == "BACK" then
		local now = os.clock()
		local swing = Bot.swings[ctx.root]
		if swing and now - swing.at <= math.min(swing.length, 5) + Settings.bdcWindow then
			cancel = true
			cancelFrom = swing.kind
		end

		if labRun ~= nil and ctx.character == labDummy then
			cancel = true
		end

		if not cancel then
			-- Their move may still be about to play: wait for it.
			ctx.seenAt = ctx.seenAt or now
			Bot.backs[ctx.root] = ctx
			return
		end

		Bot.backs[ctx.root] = nil
		Ren.timeLog(string.format("backdash cancel from %s, d=%d", cancelFrom or "lab", ctx.distance))
	end

	local entry = {
		root = ctx.root,
		kind = kind,
		range = range,
		startedAt = ctx.seenAt or os.clock(),
		t0 = ctx.t0,
		fired = false,
		bdc = cancel,
		bdcFrom = cancelFrom,
	}

	-- The rate decides how often we react and how late we are when we do.
	local rate = (kind == "BACK" and Settings.bdcRate) or (kind == "FRONT" and Settings.frontRate) or Settings.catchRate
	entry.rolled = Ren.roll(rate)
	entry.slop = Ren.slop(rate, 0.1)
	entry.notBefore = entry.startedAt + entry.slop

	if dashes[ctx.track] then
		untrackDash(ctx.track, true)
	end
	dashes[ctx.track] = entry

	-- A dash we saw coming starts with the predictor already armed.
	local armed = Bot.armed
	entry.armed = Settings.dashAnticipate and armed ~= nil and armed.root == ctx.root and os.clock() < armed.untilAt
	if kind == "RIGHT" or kind == "LEFT" then
		Bot.noteSideDash(ctx.root)
	end

	if kind == "FRONT" then
		-- Judge the dash right away, the per frame update keeps watching it.
		local _, myRoot = getMe()
		if myRoot then
			Ren.updateFront(entry, myRoot)
		end
	elseif Settings.catchFace then
		startLock(ctx.root)
	end

	-- Already inside reach: M1 now instead of waiting for the next frame.
	if kind ~= "FRONT" and Settings.catchSmart and entry.rolled and entry.slop < 0.02 then
		local reach = kind == "BACK" and Settings.bdcReach or Settings.catchReach
		local autoM1 = (kind == "BACK" and Settings.bdcCatch) or (kind ~= "BACK" and Settings.catchEnabled)
		local flat = Vector3.new(ctx.offset.X, 0, ctx.offset.Z).Magnitude
		local _, myRoot = getMe()

		-- A cancel moves away from us, so judge where they will be when the M1 lands.
		if kind == "BACK" then
			flat += (dashSpeeds.BACK or Settings.catchSpeed) * math.clamp(getLead() + Settings.catchOffset, 0, 0.4)
		end

		if autoM1 and myRoot and flat <= reach + (entry.armed and 2 or 0) and not (Settings.counterBait and isCountering(ctx.character)) then
			entry.fired = true
			if Settings.catchFace then
				updateLock(myRoot, true)
			end
			clickM1(string.format("%s dash d=%d (instant)", kind, flat))
			Ren.timeLog(string.format("%s M1 sent instantly, d=%.1f", entry.bdc and "BDC" or kind, flat))
		end
	end
end

-- Position samples per enemy root, used to see a back dash by movement alone.
Ren.motion = setmetatable({}, { __mode = "k" })

---A backdash cancel can cut the back dash animation, leaving only the move playing.
---So also watch enemies that just swung: a fast move backwards right after counts as the cancel.
function Ren.watchBackMotion()
	if not Settings.bdcCatch then
		return
	end

	local _, myRoot = getMe()
	if not myRoot then
		return
	end

	local now = os.clock()
	for root, swing in pairs(Bot.swings) do
		local window = math.min(swing.length, 5) + Settings.bdcWindow
		if not root.Parent or now - swing.at > window then
			continue
		end

		-- Sample their position, keeping about a fifth of a second.
		local history = Ren.motion[root]
		if not history then
			history = {}
			Ren.motion[root] = history
		end

		table.insert(history, { t = now, position = root.Position })
		while #history > 2 and now - history[1].t > 0.2 do
			table.remove(history, 1)
		end

		if swing.motionDone or #history < 2 then
			continue
		end

		local oldest = history[1]
		local dt = now - oldest.t
		if dt < 0.05 then
			continue
		end

		local velocity = (root.Position - oldest.position) / dt
		local reported = root.AssemblyLinearVelocity
		if reported.Magnitude > velocity.Magnitude then
			velocity = reported
		end

		local flatVelocity = Vector3.new(velocity.X, 0, velocity.Z)
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		local minimum = math.max((dashSpeeds.BACK or 60) * 0.55, 28)
		if flatVelocity.Magnitude < minimum or look.Magnitude < 0.1 then
			continue
		end

		-- A back dash goes against the way they face; knockback from our own hits does not count.
		local character = root.Parent
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local backwards = flatVelocity.Unit:Dot(look.Unit) <= -0.6
		local hurt = humanoid and now - (enemyHurtAt[humanoid] or 0) < 0.5
		if not backwards or hurt or not humanoid or humanoid.Health <= 0 or character:FindFirstChild("Ragdoll") then
			continue
		end

		-- A real back dash track for this enemy already covers it.
		local covered = false
		for _, entry in pairs(dashes) do
			if entry.root == root and entry.kind == "BACK" and now - entry.startedAt < 0.8 then
				covered = true
				break
			end
		end

		swing.motionDone = true
		if covered then
			continue
		end

		local offset = myRoot.Position - root.Position
		onDashTrack({
			character = character,
			root = root,
			humanoid = humanoid,
			track = { IsPlaying = true, Length = 0.45, Speed = 1, Name = "BDC motion" },
			kind = "BACK",
			offset = offset,
			distance = offset.Magnitude,
			t0 = 0,
			seenAt = now,
		})
	end
end

-- Front dashes seen by movement, so one is only reported once.
Ren.frontSeen = setmetatable({}, { __mode = "k" })
Ren.frontMotion = setmetatable({}, { __mode = "k" })

---A front dash is spotted by movement when its animation id is not known:
---an enemy suddenly moving fast straight at us the way they face.
function Ren.watchFrontMotion()
	if not (Settings.autoBlock and Settings.frontBlock) then
		return
	end

	local myCharacter, myRoot = getMe()
	if not myRoot then
		return
	end

	local now = os.clock()
	local container = workspace:FindFirstChild("Live") or workspace
	for _, character in ipairs(container:GetChildren()) do
		if character == myCharacter or not character:IsA("Model") then
			continue
		end

		local root = character:FindFirstChild("HumanoidRootPart")
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not (root and humanoid and humanoid.Health > 0) then
			continue
		end

		local offset = myRoot.Position - root.Position
		local flatOffset = Vector3.new(offset.X, 0, offset.Z)
		if flatOffset.Magnitude > Settings.frontRange * 1.3 or flatOffset.Magnitude < 3 then
			Ren.frontMotion[root] = nil
			continue
		end

		local history = Ren.frontMotion[root]
		if not history then
			history = {}
			Ren.frontMotion[root] = history
		end

		table.insert(history, { t = now, position = root.Position })
		while #history > 2 and now - history[1].t > 0.2 do
			table.remove(history, 1)
		end

		local oldest = history[1]
		local dt = now - oldest.t
		if dt < 0.05 or now - (Ren.frontSeen[root] or 0) < 1.2 then
			continue
		end

		local velocity = (root.Position - oldest.position) / dt
		local reported = root.AssemblyLinearVelocity
		if reported.Magnitude > velocity.Magnitude then
			velocity = reported
		end

		local flatVelocity = Vector3.new(velocity.X, 0, velocity.Z)
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		local minimum = math.max((dashSpeeds.FRONT or 70) * 0.6, 42)
		if flatVelocity.Magnitude < minimum or look.Magnitude < 0.1 then
			continue
		end

		-- Fast, the way they face and toward us; knockback and ragdolls do not qualify.
		local forward = flatVelocity.Unit:Dot(look.Unit) >= 0.7
		local toward = flatVelocity.Unit:Dot(flatOffset.Unit) >= 0.8
		local hurt = now - (enemyHurtAt[humanoid] or 0) < 0.5
		if not forward or not toward or hurt or isRagdolled(character, humanoid) or isIgnored(character) then
			continue
		end

		-- A real front dash track for this enemy already covers it.
		local covered = false
		for _, entry in pairs(dashes) do
			if entry.root == root and entry.kind == "FRONT" and now - entry.startedAt < 1 then
				covered = true
				break
			end
		end

		Ren.frontSeen[root] = now
		if covered then
			continue
		end

		Ren.timeLog(string.format("front dash seen by movement, d=%d", flatOffset.Magnitude))
		onDashTrack({
			character = character,
			root = root,
			humanoid = humanoid,
			track = { IsPlaying = true, Length = 0.5, Speed = 1, Name = "Front motion" },
			kind = "FRONT",
			offset = offset,
			distance = offset.Magnitude,
			t0 = 0,
			seenAt = now,
		})
	end
end

---Run the dash timing, visuals and auto M1 every frame.
function Ren.updateDashes()
	local _, myRoot = getMe()
	if not myRoot then
		for track in pairs(dashes) do
			untrackDash(track, true)
		end
		return
	end

	-- Lead the M1 by half the ping so it lands on time.
	local lead = Settings.catchPing and (getLead() / 2) or 0
	Bot.anticipate(myRoot)

	for track, entry in pairs(dashes) do
		local distance = (entry.root.Position - myRoot.Position).Magnitude
		local elapsed = os.clock() - entry.startedAt + entry.t0
		local ended = not entry.root.Parent or trackEnded(track, elapsed)
		if ended or distance > entry.range * 1.5 then
			if ended and elapsed < 0.1 then
				log("dash track ended instantly; IsPlaying may be unreliable")
			end
			untrackDash(track, not ended)
			continue
		end

		if entry.kind == "FRONT" then
			Ren.updateFront(entry, myRoot)
			if entry.holding then
				blockHoldUntil = os.clock() + 0.2

				-- Max hold of 0 means hold until the dash ends.
				if Settings.frontMaxHold > 0 and elapsed > Settings.frontMaxHold then
					entry.holding = false
					releaseBlock()
				end
			end
			continue
		end

		local reach = entry.kind == "BACK" and Settings.bdcReach or Settings.catchReach
		local flatOffset = (entry.root.Position - myRoot.Position) * Vector3.new(1, 0, 1)
		local flatDistance = flatOffset.Magnitude

		-- Estimate how fast they are moving. Other players only update a few times
		-- a second, so measure over a short window instead of frame to frame.
		local now = os.clock()
		local history = entry.history
		if not history then
			history = {}
			entry.history = history
		end

		table.insert(history, { t = now, position = entry.root.Position })
		while #history > 2 and now - history[1].t > 0.18 do
			table.remove(history, 1)
		end

		local velocity = Vector3.zero
		local oldest = history[1]
		if oldest and now - oldest.t >= 0.04 then
			velocity = (entry.root.Position - oldest.position) / (now - oldest.t)
		end

		local reported = entry.root.AssemblyLinearVelocity
		if reported.Magnitude > velocity.Magnitude then
			velocity = reported
		end

		local flatVelocity = Vector3.new(velocity.X, 0, velocity.Z)
		entry.peakSpeed = math.max(entry.peakSpeed or 0, flatVelocity.Magnitude)

		-- Before their speed is measured, assume the dash goes the way the animation says.
		if flatVelocity.Magnitude < 8 and elapsed < 0.3 then
			local cframe = entry.root.CFrame
			local direction = nil
			if entry.kind == "RIGHT" then
				direction = cframe.RightVector
			elseif entry.kind == "LEFT" then
				direction = -cframe.RightVector
			elseif entry.kind == "BACK" then
				direction = -cframe.LookVector
			end

			local flatDirection = direction and Vector3.new(direction.X, 0, direction.Z)
			if flatDirection and flatDirection.Magnitude > 0.1 then
				velocity = flatDirection.Unit * (dashSpeeds[entry.kind] or Settings.catchSpeed)
			end
		end

		-- Dashes run at a constant speed, so trust the measured dash speed over
		-- replicated positions that only update a few times a second.
		local knownSpeed = Settings.catchAccurate and dashSpeeds[entry.kind]
		if knownSpeed and knownSpeed > 10 then
			local measured = Vector3.new(velocity.X, 0, velocity.Z)
			local cframe = entry.root.CFrame
			local facing = (entry.kind == "RIGHT" and cframe.RightVector) or (entry.kind == "LEFT" and -cframe.RightVector) or (entry.kind == "BACK" and -cframe.LookVector) or nil
			local animDirection = facing and Vector3.new(facing.X, 0, facing.Z)

			local direction = nil
			if measured.Magnitude > 8 then
				direction = measured.Unit
			elseif animDirection and animDirection.Magnitude > 0.1 then
				direction = animDirection.Unit
			end

			if direction then
				velocity = direction * (measured.Magnitude * 0.35 + knownSpeed * 0.65)
			end
		end

		-- The animation we see is half a ping old and our M1 takes half a ping to
		-- arrive, so look a full ping ahead, plus the M1's own startup (the offset).
		local lookahead = (Settings.catchPing and getLead() or 0) + Settings.catchOffset + (Settings.dashPredictor and Settings.predictLead or 0)
		local relativeVelocity = (velocity - myRoot.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)

		-- A dash stops, so never predict movement past its end.
		local duration = track.Length > 0 and track.Length or 0.4
		local travel = math.min(lookahead, math.max(duration - elapsed, 0))
		local predictedDistance = (flatOffset + relativeVelocity * travel).Magnitude
		local sideDash = entry.kind == "RIGHT" or entry.kind == "LEFT"
		local remainingDash = math.max(duration - elapsed, 0)
		local armBonus = entry.armed and 2 or 0

		-- Predictor: walk the whole dash path. M1 if they will be in reach, block if they
		-- will only get near enough to hit us, and send it a ping early.
		if Settings.dashPredictor and Settings.dashPredict and sideDash and not entry.predicted and flatDistance <= Settings.predictRange then
			local canCatch = Settings.catchEnabled and entry.rolled and Bot.pathIntercept(flatOffset, relativeVelocity, remainingDash, reach + armBonus)
			local threat = Bot.pathIntercept(flatOffset, relativeVelocity, remainingDash, Settings.predictReach)
			if threat and not canCatch and threat <= math.max(lookahead, 0) + 0.15 + (entry.armed and 0.1 or 0) then
				entry.predicted = true

				if Settings.blockFace then
					startLock(entry.root, true)
					updateLock(myRoot, true)
				end

				pressBlock(math.max(remainingDash, 0.2) + Settings.predictTail)
				log(string.format("side dash predictor: block in %.2fs", threat))
			end
		end

		-- Side dash prediction for blocking: work out the closest they will come
		-- along the dash, and have block up before they get there. Auto M1 catch
		-- handles side dashes itself when it is on.
		if not Settings.dashPredictor and Settings.dashPredict and (entry.kind == "RIGHT" or entry.kind == "LEFT") and not entry.predicted and not Settings.catchEnabled and flatDistance <= Settings.predictRange then
			local path = relativeVelocity * remainingDash
			local pathLength = path.Magnitude
			local closestAlong = pathLength > 0.1 and math.clamp(-flatOffset:Dot(path) / (pathLength * pathLength), 0, 1) or 0
			local closest = (flatOffset + path * closestAlong).Magnitude

			if flatDistance <= Settings.predictReach or closest <= Settings.predictReach then
				entry.predicted = true

				if Settings.blockFace then
					startLock(entry.root, true)
					updateLock(myRoot, true)
				end

				pressBlock(math.max(remainingDash, 0.2) + Settings.predictTail)
				log(string.format("side dash predicted: block (closest %.1f studs)", closest))
			end
		end

		-- How long until the M1 should go out, for the timing card.
		local closing = flatDistance > 0.1 and -flatOffset:Dot(relativeVelocity) / flatDistance or 0
		local eta = 0
		if flatDistance > reach then
			eta = closing > 1 and math.max((flatDistance - reach) / closing - lookahead, 0) or math.huge
		end

		local delay, remaining
		if Settings.catchSmart then
			if not entry.baseDelay then
				entry.baseDelay = math.clamp(eta < math.huge and eta + lookahead or 0.3, 0.15, 0.6)
			end

			delay = entry.baseDelay
			remaining = eta < math.huge and eta or delay
		else
			delay = Settings.catchDelay
			if entry.kind == "BACK" then
				delay = Settings.bdcDelay
			elseif Settings.catchZones then
				delay = flatDistance <= Settings.catchCloseRange and Settings.catchCloseDelay or Settings.catchFarDelay
			end

			remaining = delay - elapsed
		end
		entry.delay = delay
		entry.countering = Settings.counterBait and isCountering(entry.root.Parent)

		if Settings.catchVisual then
			if not entry.visual then
				Ren.createVisual(entry, myRoot)
			end
			Ren.updateVisual(entry, remaining, myRoot)
		else
			destroyVisual(entry)
		end

		-- Smart timing fires as soon as they are, or will be when the M1 lands,
		-- inside hit reach. A target already inside reach gets hit at once.
		local autoM1 = ((entry.kind == "BACK" and Settings.bdcCatch) or (entry.kind ~= "BACK" and Settings.catchEnabled)) and entry.rolled and os.clock() >= entry.notBefore
		local timeOk = Settings.catchSmart or remaining <= lead
		local interceptTime = Settings.dashPredictor and Bot.pathIntercept(flatOffset, relativeVelocity, remainingDash, reach + armBonus) or nil
		local inReach = flatDistance <= reach or predictedDistance <= reach or (interceptTime ~= nil and interceptTime <= math.max(lookahead, 0))
		if autoM1 and not entry.fired and not entry.countering and timeOk and inReach then
			entry.fired = true
			if Settings.catchFace then
				updateLock(myRoot, true)
			end
			clickM1(string.format("%s dash d=%d", entry.kind, flatDistance))
			Ren.timeLog(string.format("%s M1 sent %.2fs into the dash, d=%.1f", entry.bdc and "BDC" or entry.kind, elapsed, flatDistance))
		end
	end
end

---Store when in a move we got hit, and whether it went through our block.
---@param id string
---@param hitTime number
---@param pierced boolean
function Ren.learnMove(id, hitTime, pierced)
	local data = moveData[id]
	if not data then
		data = { hits = 0, pierce = 0 }
		moveData[id] = data
	end

	data.hit = data.hit and (data.hit * 0.7 + hitTime * 0.3) or hitTime
	data.hits += 1
	if pierced then
		data.pierce += 1
	end

	Ren.timeLog(string.format("hit by %s at %.2fs %s", id, hitTime, pierced and "(through block)" or "(unblocked)"))
end

---Attribute damage we take to the nearest recent move and learn from it.
---@param health number
local function onHealthChanged(health)
	local drop = lastHealth - health
	lastHealth = health
	if drop < 0.5 then
		return
	end

	Ren.stats.hits += 1
	Ren.stats.damage += drop

	local bestEntry
	for _, entry in pairs(moves) do
		if entry.near and (not bestEntry or entry.startedAt > bestEntry.startedAt) then
			bestEntry = entry
		end
	end

	if not bestEntry then
		return
	end

	local elapsed = os.clock() - bestEntry.startedAt + bestEntry.t0
	if elapsed < 0.03 then
		return
	end

	Ren.learnMove(bestEntry.id, elapsed, os.clock() < blockHoldUntil)
	bestEntry.hitUs = true
end

---Follow the current character's humanoid for damage learning.
---@param humanoid Humanoid
function Ren.bindHealth(humanoid)
	if humanoid == boundHumanoid then
		return
	end

	boundHumanoid = humanoid
	lastHealth = humanoid.Health
	connect(humanoid.HealthChanged, onHealthChanged)
end

---Seconds until a swing's animation ends, or nil when that cannot be predicted.
---@param track AnimationTrack
---@param entry table
---@param elapsed number
---@return number?
function Ren.punishRemaining(track, entry, elapsed)
	local length = entry.length or 0
	if track.Looped or length <= 0 then
		return nil
	end

	-- Real time since the swing began; a blocked swing can freeze its animation, so never wait on that alone.
	local byClock = math.max(length - elapsed, 0)
	if track.Speed <= 0.01 then
		return byClock
	end

	local position = track.IsPlaying and track.TimePosition or elapsed
	return math.min(math.max(length - position, 0) / track.Speed, byClock)
end

---Check whether a "move" from this enemy is really the reaction to our own M1.
---@param entry table
---@return string?
function Ren.punishBlocker(entry)
	local now = os.clock()
	local ownM1 = math.max(Bot.selfLastM1 or 0, Ren.lastM1At or 0)
	if now - ownM1 < 0.6 then
		return "our own M1"
	end

	local character = entry.root.Parent
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		local hurtAt = enemyHurtAt[humanoid] or 0
		if now - hurtAt < 0.6 or hurtAt > entry.startedAt then
			return "enemy hit"
		end
	end

	return nil
end

---Check whether a punish M1 may go out against this enemy right now.
---@param entry table
---@return boolean, string?
function Ren.canPunish(entry)
	if entry.hitUs then
		return false, "we were hit"
	end

	local blocker = Ren.punishBlocker(entry)
	if blocker then
		return false, blocker
	end

	if not entry.root.Parent then
		return false, "enemy gone"
	end

	local _, myRoot = getMe()
	local character = entry.root.Parent
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not myRoot or not humanoid or humanoid.Health <= 0 then
		return false, "no target"
	end

	local flat = ((entry.root.Position - myRoot.Position) * Vector3.new(1, 0, 1)).Magnitude
	if flat > Settings.punishRange then
		return false, string.format("out of range %.0f", flat)
	end

	-- An M1 into a counter or a block is wasted.
	if isCountering(character) then
		return false, "countering"
	end

	if isBlocking(character) then
		return false, "blocking"
	end

	return true
end

---Let go of block right now, so an M1 sent next is not eaten by a held block.
local function dropBlock()
	for _, other in pairs(moves) do
		if other.holding then
			other.holding = false
			releaseBlock()
		end
	end

	blockUntil = 0
	blockHoldUntil = 0

	if blockDown then
		blockDown = false
		local remote = getRemote()
		if remote then
			remote:FireServer({ Goal = "KeyRelease", Key = BLOCK_KEY })
		end
	end
end

---Face the enemy and send the punish M1. A temporary no keeps retrying for a moment.
---@param entry table
---@param why string
local function firePunish(entry, why)
	local now = os.clock()

	-- A punish for a swing that ended a while ago would land on their next move instead.
	if now - entry.startedAt + (entry.t0 or 0) > (entry.length or 0.6) + 0.4 then
		entry.punishFired = true
		Ren.timeLog("punish skipped: too late")
		return
	end

	entry.punishUntil = entry.punishUntil or (now + 0.3)

	local ok, reason = Ren.canPunish(entry)
	if now < punishLockedUntil then
		ok, reason = false, "cooldown"
	end

	if not ok then
		-- Retry on the next frames while the window is open.
		if now < entry.punishUntil and reason ~= "we were hit" and reason ~= "enemy gone" and reason ~= "enemy hit" and reason ~= "our own M1" then
			entry.punishFired = false
			entry.punishRetry = reason
			return
		end

		entry.punishFired = true
		log(string.format("punish skipped (%s: %s)", why, reason or "?"))
		Ren.timeLog(string.format("punish skipped: %s", reason or "?"))
		return
	end

	entry.punishFired = true
	local _, myRoot = getMe()
	punishLockedUntil = now + 0.2
	if Settings.catchFace then
		startLock(entry.root, true)
		updateLock(myRoot, true)
	end
	-- Auto block holds F through the swing; an M1 with block down only blocks.
	dropBlock()
	Ren.stats.punishes += 1
	clickM1(string.format("punish %s (%s)", entry.punish, why))
	Ren.timeLog(string.format("punish M1 sent (%s)", why))
end

---Evasive out of an uppercut launch, then turn and M1 the enemy.
function Ren.updateUppercutMacro()
	if not Settings.uppercutMacro or Ren.uppercutBusy then
		return
	end

	local character, myRoot, humanoid = getMe()
	local launch = Bot.lastUppercut
	if not character or not myRoot or not humanoid or humanoid.Health <= 0 or not launch then
		return
	end

	local now = os.clock()
	if now - launch.at > 1 or launch.distance > 16 or now < (Ren.uppercutCooldown or 0) then
		return
	end

	if not isRagdolled(character, humanoid) then
		return
	end

	Ren.uppercutBusy = true
	Ren.uppercutCooldown = now + 2
	Bot.lastUppercut = nil
	Ren.timeLog("uppercut macro: launched, evading")

	task.spawn(function()
		local startedAt = os.clock()

		-- Dash out until the ragdoll is gone.
		while os.clock() - startedAt < 1.5 and isRagdolled(character, humanoid) and humanoid.Health > 0 do
			local remote = getRemote()
			if remote then
				requestBlock(0.15)
				remote:FireServer({ Dash = EVASIVE_KEYS[Settings.evasiveDirection], Key = Enum.KeyCode.Q, Goal = "KeyPress" })
			end
			task.wait(0.06)
		end

		-- Then catch them with an M1 if they are still in reach.
		local enemyRoot = launch.root
		local _, currentRoot = getMe()
		if currentRoot and enemyRoot and enemyRoot.Parent and humanoid.Health > 0 then
			local flat = Vector3.new(enemyRoot.Position.X - currentRoot.Position.X, 0, enemyRoot.Position.Z - currentRoot.Position.Z).Magnitude
			if flat <= Settings.catchReach + 6 then
				startLock(enemyRoot, true)
				updateLock(currentRoot, true)
				dropBlock()
				clickM1("uppercut escape")
				Ren.timeLog(string.format("uppercut macro: M1 sent, d=%.1f", flat))
			else
				Ren.timeLog(string.format("uppercut macro: enemy too far (d=%.1f)", flat))
			end
		end

		Ren.uppercutBusy = false
	end)
end

---Mark a move so an M1 goes out when it ends.
---@param entry table
---@param kind string
local function armPunish(entry, kind)
	local blocker = Ren.punishBlocker(entry)
	if blocker then
		Ren.timeLog(string.format("punish not armed (%s)", blocker))
		return
	end

	if not Ren.roll(Settings.punishRate) then
		log("punish skipped: rate roll")
		return
	end

	entry.punish = kind
	entry.punishFired = false
	entry.punishUntil = nil
	entry.punishSlop = Ren.slop(Settings.punishRate, 0.1)
	Ren.timeLog(string.format("punish armed (%s)", kind))
end

---Register an enemy attack animation and start any move-specific reaction.
---@param ctx table
function Ren.onThreatTrack(ctx)
	local humanoid = ctx.humanoid
	local now = os.clock()

	-- The uppercut macro needs to know who launched us.
	if ctx.kind == "UPPERCUT" then
		Bot.lastUppercut = { root = ctx.root, at = now, distance = ctx.distance }
	end

	-- Remember every real move (M1, shove, consec, uppercut, unknown long moves) so a back
	-- dash right after one reads as a backdash cancel. Hit reactions are not moves.
	local isMove = now - (enemyHurtAt[humanoid] or 0) >= 0.3 and not ctx.character:FindFirstChild("Ragdoll")
	if isMove then
		Bot.swings[ctx.root] = { at = now, length = ctx.track.Length, kind = ctx.kind }
	end

	-- Back dash first, move right after: still a backdash cancel.
	local pending = Bot.backs[ctx.root]
	if pending and isMove then
		Bot.backs[ctx.root] = nil
		local _, myRoot = getMe()
		if myRoot and pending.root.Parent and pending.track.IsPlaying and now - pending.seenAt <= Settings.bdcWindow then
			pending.offset = myRoot.Position - pending.root.Position
			pending.distance = pending.offset.Magnitude
			onDashTrack(pending)
		end
	end

	-- Hit reactions look like attacks, so skip enemies that were just hit,
	-- are ragdolled, or reacting to our own attack.
	local reason = nil
	if now < ownActionUntil then
		reason = "our own attack"
	elseif now - (enemyHurtAt[humanoid] or 0) < 0.3 then
		reason = "just hurt"
	elseif ctx.character:FindFirstChild("Ragdoll") then
		reason = "ragdolled"
	elseif ctx.kind == "ATTACK" and now < ownReactUntil and not (ctx.id and learned.m1[ctx.id]) then
		reason = "reaction to our attack"
	end

	if reason then
		log(string.format("%s %s ignored (%s)", ctx.character.Name, ctx.kind, reason))
		labEvent("IGNORED", { reason = reason })
		return
	end

	-- Enemies facing away are not swinging at us.
	local facing = not Settings.faceCheck or ctx.distance < 8 or ctx.root.CFrame.LookVector:Dot(ctx.offset.Unit) >= -0.1

	-- Our own view cone: 360 blocks attackers from every direction.
	local _, myRoot = getMe()
	if facing and myRoot and Settings.blockFov < 359 then
		local toEnemy = Vector3.new(-ctx.offset.X, 0, -ctx.offset.Z)
		local ourLook = Vector3.new(myRoot.CFrame.LookVector.X, 0, myRoot.CFrame.LookVector.Z)
		if toEnemy.Magnitude > 0.1 and ourLook.Magnitude > 0.1 then
			local angle = math.deg(math.acos(math.clamp(ourLook.Unit:Dot(toEnemy.Unit), -1, 1)))
			facing = angle <= Settings.blockFov / 2
		end
	end

	local entry = {
		id = ctx.id or "0",
		name = ctx.track.Name,
		kind = ctx.kind,
		root = ctx.root,
		startedAt = now,
		t0 = ctx.t0,
		length = ctx.track.Length,
		near = ctx.distance <= Settings.blockRange + 6,
		threat = ctx.distance <= Settings.blockRange and facing and (ctx.kind ~= "SHOVE" or Settings.blockShove),
		handled = false,
		timingKey = ctx.timingKey,
		rolled = Ren.roll(Settings.blockRate),
		slop = Ren.slop(Settings.blockRate, 0.12),
	}
	-- A new swing from the same enemy means the window is gone.
	for otherTrack, other in pairs(moves) do
		if other.root == ctx.root and other.punish and not other.punishFired and otherTrack ~= ctx.track then
			other.punishFired = true
			log("punish cancelled: they swung again")
		end
	end

	local previous = moves[ctx.track]
	if previous and previous.holding then
		previous.holding = false
		releaseBlock()
	end
	moves[ctx.track] = entry
	labEvent("THREAT", { threat = entry.threat, distance = ctx.distance })

	if ctx.kind == "BARRAGE" and Settings.punishConsec and ctx.distance <= Settings.punishRange + 8 then
		armPunish(entry, "consec")
	end

	if ctx.kind == "BARRAGE" and Settings.consecBlock and ctx.distance <= Settings.consecRange then
		if math.random() * 100 < Settings.consecChance and holdBlock() then
			entry.holding = true
			entry.handled = true
			log("consec: holding block")
		end
	elseif ctx.kind == "SHOVE" and Settings.shoveM1 and ctx.distance <= Settings.shoveRange and Ren.roll(Settings.shoveRate) then
		local targetRoot = ctx.root
		log("shove seen: M1 queued")
		task.delay(Settings.shoveDelay + Ren.slop(Settings.shoveRate, 0.1), function()
			local _, myRoot = getMe()
			if myRoot and targetRoot.Parent then
				if Settings.catchFace then
					startLock(targetRoot, true)
					updateLock(myRoot, true)
				end
				clickM1("shove")
			end
		end)
	end
end

---Check whether an enemy's move can reach us right now.
---@param root BasePart
---@param kind string
---@param strict boolean? Also require them to face us.
---@return boolean
function Ren.canThreaten(root, kind, strict)
	local _, myRoot = getMe()
	if not myRoot or not root.Parent then
		return false
	end

	local offset = myRoot.Position - root.Position
	local distance = offset.Magnitude
	if distance > Settings.blockRange then
		return false
	end

	if kind == "SHOVE" and not Settings.blockShove then
		return false
	end

	local flat = Vector3.new(offset.X, 0, offset.Z)
	if flat.Magnitude < 0.1 then
		return true
	end

	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if look.Magnitude > 0.1 then
		local facing = look.Unit:Dot(flat.Unit)
		if strict and facing < 0.2 then
			return false
		end

		if Settings.faceCheck and distance >= 8 and facing < -0.1 then
			return false
		end
	end

	if Settings.blockFov < 359 then
		local ourLook = Vector3.new(myRoot.CFrame.LookVector.X, 0, myRoot.CFrame.LookVector.Z)
		if ourLook.Magnitude > 0.1 then
			local angle = math.deg(math.acos(math.clamp(ourLook.Unit:Dot((-flat).Unit), -1, 1)))
			if angle > Settings.blockFov / 2 then
				return false
			end
		end
	end

	return true
end

---Block or evade due attacks and release finished holds.
function Ren.updateThreats()
	local _, _, myHumanoid = getMe()
	if myHumanoid then
		Ren.bindHealth(myHumanoid)
	end

	-- Lead the reaction by our setting plus half the ping.
	local lead = Settings.blockLead + Ren.effectivePing() / 2000

	for track, entry in pairs(moves) do
		local elapsed = os.clock() - entry.startedAt + entry.t0

		if not entry.root.Parent or trackEnded(track, elapsed) then
			if entry.holding then
				entry.holding = false
				releaseBlock()
			end

			-- They cancelled the move early: do not stay stuck in block for the rest of it.
			if entry.blockEnd and blockUntil == entry.blockEnd and (entry.length or 0) > 0 and elapsed < entry.length - 0.12 and not entry.hitUs then
				local keep = os.clock() + math.max(Settings.blockTail * 0.5, 0.1)
				local chained = false
				for otherTrack, other in pairs(moves) do
					if otherTrack ~= track then
						chained = chained or other.root == entry.root
						if other.blockEnd and other.blockEnd > keep then
							keep = other.blockEnd
						end
					end
				end

				-- A new swing from the same enemy keeps the block, so a string never drops it.
				if not chained and keep < blockUntil then
					blockUntil = keep
					blockHoldUntil = keep
					log("block cut short: move cancelled")
				end
			end

			-- Late fallback for swings whose end could not be predicted.
			if entry.punish and not entry.punishFired then
				entry.punishUntil = 0
				firePunish(entry, "move ended")
			end

			if entry.root.Parent and not entry.hitUs then
				lastMoveEnd[entry.root] = os.clock()
			end
			moves[track] = nil
			continue
		end

		-- Send the punish early enough that it arrives as the swing ends.
		if entry.punish and not entry.punishFired and elapsed > 0.15 then
			local remaining = Ren.punishRemaining(track, entry, elapsed)
			if remaining and remaining <= getLead() + Settings.punishOffset - (entry.punishSlop or 0) then
				firePunish(entry, "timed")
			end
		end

		if entry.holding then
			blockHoldUntil = os.clock() + 0.2
			if elapsed > 4 then
				entry.holding = false
				releaseBlock()
			end
		end

		-- A move that started out of range can still come for us: check again early on.
		if not entry.threat and not entry.handled and elapsed < 0.7 and Ren.canThreaten(entry.root, entry.kind, true) then
			entry.threat = true
			log(string.format("%s: late threat, now in range", entry.kind))
		end

		if entry.threat and not entry.handled then
			-- Learned hit timing is only trusted after a few hits, and never delays the block past 0.6s.
			local data = moveData[entry.id]
			local hitTime = Settings.adaptiveBlock and data and data.hits >= 3 and data.hit

			-- Block After: Auto learns it, Ping waits your average ping, Fixed uses the slider.
			local ready
			local sinceSeen = os.clock() - entry.startedAt
			if Settings.blockAfterMode == "Ping" then
				ready = sinceSeen >= (pingAverage or getPing()) / 1000 + entry.slop
			elseif Settings.blockAfterMode == "Fixed" then
				ready = sinceSeen >= Settings.blockAfter + entry.slop
			elseif hitTime then
				ready = elapsed >= math.min(hitTime - lead, 0.6) + entry.slop
			else
				ready = sinceSeen >= entry.slop
			end

			if ready then
				entry.handled = true

				-- Consec moves get dodged when evasive covers them.
				local evaded = false
				if Settings.autoEvasive and Settings.evasiveMode ~= "Ragdoll" and entry.kind == "BARRAGE" then
					evaded = Ren.pressEvasive()
				end

				if not evaded and Settings.autoBlock and not entry.rolled then
					log("block skipped: rate roll")
				end

				if not evaded and Settings.autoBlock and entry.rolled then
					-- Face the attacker so the block covers the hit.
					if Settings.blockFace and entry.root.Parent then
						local _, myRoot = getMe()
						if myRoot then
							startLock(entry.root, true)
							updateLock(myRoot, true)
						end
					end

					-- Hold through the whole move so a late hit frame is still blocked.
					local duration = Settings.blockHold
					if Settings.blockHoldMode == "Fixed" then
						duration = Settings.blockHold
					elseif hitTime then
						duration = math.max(hitTime - elapsed + 0.3, Settings.blockHold)
					elseif Settings.blockFull then
						duration = math.clamp((entry.length or 0.5) - elapsed + 0.1, Settings.blockHold, 1.4)
					end

					local expectedEnd = os.clock() + duration + Settings.blockTail
					pressBlock(duration + Settings.blockTail)

					-- Remember our own block end so a cancelled move can shorten it.
					if blockUntil <= expectedEnd + 0.001 then
						entry.blockEnd = blockUntil
					end

					-- Log when the block went down after the animation was seen.
					local row = entry.timingKey and Ren.timings[entry.timingKey]
					if row then
						row.blockAt = row.blockAt and (row.blockAt * 0.7 + sinceSeen * 0.3) or sinceSeen
					end
					Ren.timeLog(string.format("block %d ms after %s [%s %s], hold %.2fs (%s/%s)", math.floor(sinceSeen * 1000), entry.kind, tostring(entry.name), tostring(entry.id), duration, Settings.blockAfterMode, Settings.blockHoldMode))

					-- Blocked an M1: punish it when the swing ends.
					if Settings.punishBlock and entry.kind == "ATTACK" and (learned.m1[entry.id] or (entry.length or 0) <= M1_MAX_LENGTH) then
						armPunish(entry, "block")
					end
				end
			end
		end
	end
end
---Find the closest living enemy inside a stud range.
---@param myRoot BasePart
---@param range number
---@return BasePart?
local function getNearestTarget(myRoot, range)
	local targetRoot, closest = nil, range
	local container = workspace:FindFirstChild("Live") or workspace

	for _, character in ipairs(container:GetChildren()) do
		if character == myRoot.Parent or not character:IsA("Model") or isIgnored(character) then
			continue
		end

		local root = character:FindFirstChild("HumanoidRootPart")
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not (root and humanoid and humanoid.Health > 0) then
			continue
		end

		local distance = (root.Position - myRoot.Position).Magnitude
		if distance <= closest then
			targetRoot, closest = root, distance
		end
	end

	return targetRoot
end

---Handle one of our own animation tracks: grace window, learning and tech trigger.
---@param track AnimationTrack
---@param fromEvent boolean
local function onOwnTrack(track, fromEvent)
	if not isNewPlay(ownSeen, ownTime, track, fromEvent) then
		return
	end

	local id = getTrackId(track)

	-- Learn mode: our own next move becomes the chosen move.
	if learning then
		-- Dashes use any one-shot animation; moves need an action priority.
		local broad = learning == "back" or learning == "front"
		local priority = track.Priority
		local accepted = id
			and (
				ACTION_PRIORITIES[priority]
				or (broad and not track.Looped and track.Length > 0.1 and priority ~= Enum.AnimationPriority.Core and priority ~= Enum.AnimationPriority.Idle)
			)

		if accepted then
			learned[learning][id] = true
			log(string.format("learned %s = %s (%s)", learning, id, track.Name))

			-- The M1 string keeps learning for a few seconds to catch every swing.
			if learning ~= "m1" then
				learning = nil
			end
		elseif fromEvent then
			log(string.format("learn: skipped %s (priority %s)", track.Name, tostring(track.Priority)))
		end
		return
	end

	-- Our own dash teaches the dash animation ids, so enemies' dashes are recognised.
	local expected = Bot.expectDash
	if expected and fromEvent and id and os.clock() - expected.at < 0.6 then
		local known = DASH_TYPES[id] or learned.back[id] or learned.front[id] or learned.left[id] or learned.right[id]
		local priority = track.Priority
		local recentM1 = os.clock() - math.max(Ren.lastM1At or 0, Bot.selfLastM1 or 0) < 1
		if not known and not recentM1 and not learned.m1[id] and not track.Looped and track.Length > 0.1 and track.Length < 1.5 and priority ~= Enum.AnimationPriority.Core and priority ~= Enum.AnimationPriority.Idle then
			local bucket = ({ FRONT = learned.front, BACK = learned.back, LEFT = learned.left, RIGHT = learned.right })[expected.kind]
			bucket[id] = true
			Bot.expectDash = nil
			log(string.format("auto learned %s dash = %s (%s)", expected.kind, id, track.Name))
			Ren.timeLog(string.format("learned %s dash id %s", expected.kind, id))
		end
	end

	local ownDash = id and (DASH_TYPES[id] or (learned.back[id] and "BACK") or (learned.front[id] and "FRONT") or (learned.left[id] and "LEFT") or (learned.right[id] and "RIGHT"))
	if ownDash then
		Bot.onOwnDash(ownDash, track)
	end

	if not ACTION_PRIORITIES[track.Priority] then
		return
	end

	ownActionUntil = os.clock() + Settings.selfGrace
	-- Their reaction to our hit arrives a ping later, so unknown animations stay ignored longer.
	ownReactUntil = os.clock() + 0.3 + Ren.effectivePing() / 1000

	if not ownDash then
		Bot.lastAction = track
	end
end

---Hook and poll our own animator.
function Ren.scanOwn()
	local _, _, humanoid = getMe()
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end

	if not watched[animator] then
		watched[animator] = true
		connect(animator.AnimationPlayed, function(track)
			onOwnTrack(track, true)
		end)
	end

	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		onOwnTrack(track, false)
	end
end

---Work out what an enemy animation is.
---@param track AnimationTrack
---@param id string?
---@return string?
function Ren.classify(track, id)
	if id then
		if DASH_TYPES[id] then
			return DASH_TYPES[id]
		end

		-- A known M1 is never a dash, even if its id got learned as one.
		if learned.m1[id] then
			return "ATTACK"
		end

		if learned.back[id] then
			return "BACK"
		end

		if learned.front[id] then
			return "FRONT"
		end

		if learned.left[id] then
			return "LEFT"
		end

		if learned.right[id] then
			return "RIGHT"
		end

		if UPPERCUT_IDS[id] or learned.uppercut[id] then
			return "UPPERCUT"
		end

		if learned.barrage[id] or SEED_IDS.barrage[id] then
			return "BARRAGE"
		end

		if learned.shove[id] or SEED_IDS.shove[id] then
			return "SHOVE"
		end

		if learned.m1[id] then
			return "ATTACK"
		end
	end

	local name = track.Name:lower()
	for _, word in ipairs(DEFENSIVE_WORDS) do
		if name:find(word, 1, true) then
			return nil
		end
	end

	if name:find("consecutive", 1, true) or name:find("barrage", 1, true) or name:find("machine gun", 1, true) then
		return "BARRAGE"
	end

	if name:find("shove", 1, true) then
		return "SHOVE"
	end

	-- Broad detection counts any one-shot move; walking and idling loop.
	if Settings.broadDetect then
		local priority = track.Priority
		if not track.Looped and track.Length > 0.1 and priority ~= Enum.AnimationPriority.Core and priority ~= Enum.AnimationPriority.Idle then
			return "ATTACK"
		end
	elseif ACTION_PRIORITIES[track.Priority] then
		return "ATTACK"
	end

	return nil
end

---Handle one enemy animation track.
---@param character Model
---@param track AnimationTrack
---@param fromEvent boolean
local function onEnemyTrack(character, track, fromEvent)
	if not isNewPlay(seenTracks, lastTime, track, fromEvent) then
		return
	end

	local _, myRoot = getMe()
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (myRoot and root and humanoid and humanoid.Health > 0) then
		return
	end

	if isIgnored(character) then
		return
	end

	for _, name in ipairs(ENEMY_IGNORE) do
		if character:FindFirstChild(name) then
			return
		end
	end

	local id = getTrackId(track)
	local kind = Ren.classify(track, id)
	if not kind then
		return
	end

	-- A blocking enemy (their auto block answering our M1) is not attacking us.
	if kind == "ATTACK" and (isBlocking(character) or os.clock() - (enemyBlockedAt[humanoid] or 0) < 0.25) then
		return
	end

	local offset = myRoot.Position - root.Position
	local distance = offset.Magnitude
	if distance == 0 then
		return
	end

	if kind ~= "ATTACK" or distance <= Settings.blockRange + 6 then
		log(string.format("%s %s id=%s d=%d", character.Name, kind, tostring(id), distance))
	end

	if labRun and character == labDummy then
		labEvent("DETECT", { kind = kind, distance = distance })
	end

	local ctx = {
		character = character,
		root = root,
		humanoid = humanoid,
		track = track,
		id = id,
		kind = kind,
		offset = offset,
		distance = distance,
		t0 = track.TimePosition,
	}
	ctx.timingKey = Ren.noteTiming(ctx)

	if kind == "RIGHT" or kind == "LEFT" or kind == "BACK" or kind == "FRONT" then
		onDashTrack(ctx)
	else
		Ren.onThreatTrack(ctx)
	end
end

---Check whether any feature needs to watch enemy animations.
---@return boolean
function Ren.needsScan()
	return Settings.autoBlock
		or Settings.autoEvasive
		or Settings.uppercutMacro
		or Settings.adaptiveBlock
		or Settings.consecBlock
		or Settings.shoveM1
		or Settings.catchEnabled
		or Settings.catchVisual
		or Settings.catchFace
		or Settings.bdcCatch
		or Settings.frontBlock
		or Settings.counterBait
		or Settings.counterPunish
		or Settings.punishBlock
		or Settings.punishConsec
end

---Hook and poll every enemy animator in range.
function Ren.scanEnemies()
	local myCharacter, myRoot = getMe()
	if not myRoot or not Ren.needsScan() then
		return
	end

	local now = os.clock()
	local container = workspace:FindFirstChild("Live") or workspace

	for _, character in ipairs(container:GetChildren()) do
		if character == myCharacter or not character:IsA("Model") then
			continue
		end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
		if not animator then
			continue
		end

		-- Track recent damage so hit reactions are not mistaken for attacks.
		local previousHealth = enemyHealth[humanoid]
		if previousHealth and humanoid.Health < previousHealth - 0.01 then
			enemyHurtAt[humanoid] = now
		end
		enemyHealth[humanoid] = humanoid.Health

		if isBlocking(character) then
			enemyBlockedAt[humanoid] = now
		end

		if not watched[animator] then
			watched[animator] = true
			connect(animator.AnimationPlayed, function(track)
				onEnemyTrack(character, track, true)
			end)
		end

		for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
			onEnemyTrack(character, track, false)
		end
	end
end

---Pause M1s into counters and punish the endlag when a counter ends.
function Ren.updateCounterBait()
	if not (Settings.counterBait or Settings.counterPunish) then
		table.clear(counterSeen)
		return
	end

	local myCharacter, myRoot = getMe()
	if not myRoot then
		return
	end

	local container = workspace:FindFirstChild("Live") or workspace
	for _, character in ipairs(container:GetChildren()) do
		if character == myCharacter or not character:IsA("Model") or isIgnored(character) then
			continue
		end

		local root = character:FindFirstChild("HumanoidRootPart")
		if not root then
			continue
		end

		if (root.Position - myRoot.Position).Magnitude > Settings.catchRange then
			counterSeen[character] = nil
			continue
		end

		if isCountering(character) then
			counterSeen[character] = true
		elseif counterSeen[character] then
			counterSeen[character] = nil

			if Settings.counterPunish then
				if Settings.catchFace then
					startLock(root, true)
				end
				task.delay(0.08, function()
					local _, currentRoot = getMe()
					if currentRoot and root.Parent then
						if Settings.catchFace then
							updateLock(currentRoot, true)
						end
						clickM1("counter punish")
					end
				end)
			end
		end
	end
end

---Our own dash just started: pop a dash cancel counter and stretch side dashes.
---@param kind string
---@param track AnimationTrack
function Bot.onOwnDash(kind, track)
	-- Dashing while an attack is still playing is a dash cancel.
	local now = os.clock()
	local cancelled = Bot.lastAction and Bot.lastAction ~= track and Bot.lastAction.IsPlaying
	if cancelled then
		Ren.stats.cancels += 1
	end

	if Settings.dashCancelPopup and cancelled then
		Bot.cancelCount = (now - Bot.cancelAt < 3) and Bot.cancelCount + 1 or 1
		Bot.cancelAt = now
		Bot.popup(string.format("+%d DASH CANCEL", Bot.cancelCount), COLORS.now, 0.62)
	end

	if Settings.sideBoost and (kind == "LEFT" or kind == "RIGHT") then
		Bot.boostDash(kind, track)
	end
end

---Stretch a side dash: once the game's own dash ends, keep pushing along it.
---@param kind string
---@param track AnimationTrack
function Bot.boostDash(kind, track)
	local character, myRoot, humanoid = getMe()
	if Bot.boosting or not (character and myRoot and humanoid) or Settings.boostLength <= 1.01 then
		return
	end

	local cframe = myRoot.CFrame
	local side = kind == "RIGHT" and cframe.RightVector or -cframe.RightVector
	local direction = Vector3.new(side.X, 0, side.Z)
	if direction.Magnitude < 0.1 then
		return
	end
	direction = direction.Unit

	Bot.boosting = true
	task.spawn(function()
		local length = track.Length > 0 and track.Length or 0.4
		local speed = dashSpeeds[kind] or Settings.catchSpeed
		local startedAt = os.clock()
		local endAt = startedAt + length * Settings.boostLength

		while os.clock() < endAt and myRoot.Parent and humanoid.Health > 0 and not (Ren.dashStoppedAt and Ren.dashStoppedAt > startedAt) do
			runService.Heartbeat:Wait()
			if isRagdolled(character, humanoid) then
				break
			end

			-- The game's own dash covers the first stretch.
			if os.clock() - startedAt >= length then
				local velocity = myRoot.AssemblyLinearVelocity
				myRoot.AssemblyLinearVelocity = Vector3.new(direction.X * speed, velocity.Y, direction.Z * speed)
			end
		end

		Bot.boosting = false
	end)
end

---Flash a short message on screen; a new one at the same height replaces the old.
---@param text string
---@param color Color3
---@param height number Screen height as a 0-1 scale.
function Bot.popup(text, color, height)
	if not gui then
		return
	end

	local previous = Bot.popups[height]
	if previous then
		previous:Destroy()
	end

	local label = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, height),
		Size = UDim2.fromOffset(280, 30),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = color,
		TextTransparency = 1,
		TextStrokeTransparency = 0.5,
		Font = Enum.Font.GothamBlack,
		TextSize = 20,
	}, gui)
	Bot.popups[height] = label

	tween(label, { TextTransparency = 0, Position = UDim2.fromScale(0.5, height - 0.02) }, QUICK)
	task.delay(0.9, function()
		if not label.Parent then
			return
		end

		tween(label, { TextTransparency = 1, TextStrokeTransparency = 1 })
		task.delay(0.3, function()
			label:Destroy()
		end)
	end)
end

---Flip a feature from its toggle key and show the result.
---@param bind table
function Bot.toggle(bind)
	Settings[bind.setting] = not Settings[bind.setting]

	local refresh = uiRefreshers[bind.setting]
	if refresh then
		refresh(true)
	end

	local on = Settings[bind.setting]
	Bot.popup(string.format("%s %s", bind.title, on and "ON" or "OFF"), on and COLORS.good or COLORS.bad, 0.12)
	log(string.format("%s toggled %s", bind.title, on and "on" or "off"))
end

---Time until a point moving at a velocity first comes within a radius, or nil if it never does.
---@param offset Vector3 Flat offset from us to them.
---@param velocity Vector3 Flat velocity relative to us.
---@param remaining number Seconds the movement lasts.
---@param radius number
---@return number?
function Bot.pathIntercept(offset, velocity, remaining, radius)
	if offset.Magnitude <= radius then
		return 0
	end

	-- Solve |offset + velocity * t| = radius for the first time they get inside.
	local a = velocity:Dot(velocity)
	if a < 1e-4 then
		return nil
	end

	local b = 2 * offset:Dot(velocity)
	local c = offset:Dot(offset) - radius * radius
	local discriminant = b * b - 4 * a * c
	if discriminant < 0 then
		return nil
	end

	local time = (-b - math.sqrt(discriminant)) / (2 * a)
	if time < 0 or time > remaining then
		return nil
	end

	return time
end

---Remember a side dash so chained dashes can be expected.
---@param root BasePart
function Bot.noteSideDash(root)
	local now = os.clock()
	local record = Bot.dashMemory[root]
	if not record or now - record.last > 3 then
		record = { count = 0, last = now }
		Bot.dashMemory[root] = record
	end

	record.count += 1
	record.last = now
end

---Guess that the nearest enemy is about to side dash, before the animation reaches us.
---Chained dashes, a just-finished move and fast sideways movement all raise the score.
---@param myRoot BasePart
function Bot.anticipate(myRoot)
	local now = os.clock()
	if not Settings.dashAnticipate or not Settings.dashPredictor or now - Bot.anticipateAt < 0.05 then
		return
	end

	Bot.anticipateAt = now
	local root = getNearestTarget(myRoot, Settings.predictRange)
	if not root then
		Bot.armed = nil
		return
	end

	local offset = (root.Position - myRoot.Position) * Vector3.new(1, 0, 1)
	if offset.Magnitude < 0.1 then
		return
	end

	local score = 0
	local record = Bot.dashMemory[root]
	if record and now - record.last < 2.5 then
		score += 0.35 + 0.1 * math.min(record.count, 3)
	end

	local endedAt = lastMoveEnd[root]
	if endedAt and now - endedAt < Settings.hookWindow + 0.3 then
		score += 0.4
	end

	local velocity = root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
	local direction = offset.Unit
	local sideways = (velocity - direction * velocity:Dot(direction)).Magnitude
	if sideways > 8 then
		score += 0.3
	end

	if score >= 0.5 then
		Bot.armed = { root = root, untilAt = now + 0.4 }
	elseif Bot.armed and (Bot.armed.root ~= root or now > Bot.armed.untilAt) then
		Bot.armed = nil
	end
end

---Handle one remote the game fires: our own M1s and dashes teach the engine.
---@param remote Instance
function Bot.onRemote(remote, ...)
	if remote.Name ~= "Communicate" then
		return
	end

	local args = ...
	if type(args) ~= "table" then
		return
	end

	if args.Goal == "LeftClick" then
		Bot.selfLastM1 = os.clock()
	end

	if args.Dash and args.Goal == "KeyPress" then
		local dashKinds = { [Enum.KeyCode.W] = "FRONT", [Enum.KeyCode.S] = "BACK", [Enum.KeyCode.A] = "LEFT", [Enum.KeyCode.D] = "RIGHT" }
		local kind = dashKinds[args.Dash]
		Bot.expectDash = kind and { kind = kind, at = os.clock() } or nil
	end
end

---Decide whether a call the game itself made should be dropped.
---Touching the screen makes the game release or re-press block, which flickers
---auto block, so those are swallowed while auto block is holding it.
---@param remote Instance
---@return boolean
function Bot.filterRemote(remote, ...)
	if remote.Name ~= "Communicate" then
		return false
	end

	local args = ...
	if type(args) ~= "table" or args.Key ~= BLOCK_KEY then
		return false
	end

	if args.Goal ~= "KeyRelease" and args.Goal ~= "KeyPress" then
		return false
	end

	return blockDown and (os.clock() < blockUntil or heldBlocks > 0)
end

---Hook FireServer once so we can see the game's own input remote calls.
function Bot.installHook()
	-- An older hook from a previous execute reads RenRecord; silence it so calls are not counted twice.
	shared.RenRecord = nil
	shared.RenRecord2 = Bot.onRemote
	shared.RenFilter = Bot.filterRemote

	if shared.RenHooked2 or not (hookmetamethod and getnamecallmethod and newcclosure) then
		return
	end

	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local method = getnamecallmethod()
		local record = shared.RenRecord2
		local filter = shared.RenFilter
		if filter and method == "FireServer" and not checkcaller() then
			local ok, drop = pcall(filter, self, ...)
			if ok and drop then
				return
			end

			if setnamecallmethod then
				setnamecallmethod(method)
			end
		end

		if record and method == "FireServer" and not checkcaller() then
			pcall(record, self, ...)
			if setnamecallmethod then
				setnamecallmethod(method)
			end
		end

		return old(self, ...)
	end))
	shared.RenHooked2 = true
end

---Handle key presses: bind capture, the window key and the feature toggle keys.
---@param input InputObject
---@param processed boolean
function Bot.onKey(input, processed)
	-- Taps and clicks carry KeyCode.Unknown; only real keyboard keys may bind or toggle.
	if input.UserInputType ~= Enum.UserInputType.Keyboard or input.KeyCode == Enum.KeyCode.Unknown then
		return
	end

	-- A keybind row is waiting for its key.
	if bindCapture then
		bindCapture(input.KeyCode)
		return
	end

	if processed then
		return
	end

	local code = input.KeyCode
	if code.Name == Settings.keyMenu then
		Ren.toggleWindow()
		return
	end

	if Settings.keyPanic ~= "None" and code.Name == Settings.keyPanic then
		Ren.panic()
		return
	end

	if Settings.dashStop and Settings.keyDashStop ~= "None" and code.Name == Settings.keyDashStop then
		Ren.dashStop()
		return
	end

	if code == Enum.KeyCode.K and userInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
		Ren.focusSearch()
		return
	end

	for _, bind in ipairs(TOGGLE_BINDS) do
		local bound = Settings[bind.key]
		if bound ~= "None" and bound ~= "Unknown" and bound == code.Name then
			Bot.toggle(bind)
			break
		end
	end
end

---Drop dash ids that were wrongly learned from M1 animations.
function Bot.cleanLearned()
	for _, bucket in ipairs({ learned.back, learned.front, learned.left, learned.right }) do
		for id in pairs(bucket) do
			if learned.m1[id] then
				bucket[id] = nil
			end
		end
	end
end

---Reset toggle keybinds that were saved as Unknown, which every screen tap matches.
function Bot.cleanBinds()
	for _, bind in ipairs(TOGGLE_BINDS) do
		if Settings[bind.key] == "Unknown" then
			Settings[bind.key] = "None"
			local refresh = uiRefreshers[bind.key]
			if refresh then
				refresh(true)
			end
		end
	end
end


-- Interface state.
local infoRows = {}
local pages = {}
local tabButtons = {}
local orders = setmetatable({}, { __mode = "k" })
local activeTab = nil
local window = nil
local launcher = nil
local activeDrag = nil
local infoAccumulator = 0
local glass = {}
local blobs = {}
local particles = {}
local backdrop = nil
local backdropFx = nil
local backdropGradient = nil
local sidebarFrame = nil
local lastTransparency = nil

-- Everything the premium layer adds lives in one table to stay under the local limit.
local UI = {
	themes = {
		{ name = "Teal", accent = Color3.fromRGB(94, 234, 212), dark = Color3.fromRGB(45, 140, 128) },
		{ name = "Violet", accent = Color3.fromRGB(167, 139, 250), dark = Color3.fromRGB(99, 80, 170) },
		{ name = "Rose", accent = Color3.fromRGB(251, 113, 133), dark = Color3.fromRGB(160, 62, 80) },
		{ name = "Amber", accent = Color3.fromRGB(251, 191, 36), dark = Color3.fromRGB(150, 110, 20) },
		{ name = "Azure", accent = Color3.fromRGB(96, 165, 250), dark = Color3.fromRGB(52, 100, 170) },
	},
	themeNames = { "Teal", "Violet", "Rose", "Amber", "Azure" },
	theme = "Teal",
	themed = {},
	sections = {},
	sectionOf = setmetatable({}, { __mode = "k" }),
	pageNames = setmetatable({}, { __mode = "k" }),
	tabOrder = {},
	badges = {},
	toasts = {},
	toastCount = 0,
	hudLines = {},
	hudAccumulator = 0,
	hudFrames = 0,
	saveAccumulator = 0,
	autoWasOn = false,
	snapshot = nil,
	query = "",
	open = true,
	token = 0,
	defaults = {},
	refreshList = {},
	decor = {},
	makers = {},
	homeUpdaters = {},
	homeReady = false,
	homeTick = 0,
	angle = 0,
	favApplied = nil,
	autosavePath = "Ren/Auto.json",
	-- Collapsed sections survive re-executes.
	collapsed = shared.RenCollapsed or {},
}
shared.RenCollapsed = UI.collapsed

-- Defaults come from the untouched settings so right click can restore them.
for key, value in pairs(Settings) do
	UI.defaults[key] = value
end

---Round a number to four decimals so slider steps carry no float noise.
---@param value number
---@return number
local function roundValue(value)
	return math.floor(value * 10000 + 0.5) / 10000
end

---Check whether an input is a click or a tap.
---@param input InputObject
---@return boolean
local function isPointer(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

---Check whether an input moves the pointer or a finger.
---@param input InputObject
---@return boolean
local function isPointerMove(input)
	return input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
end

---Next layout order inside a parent.
---@param parent Instance
---@return number
local function nextOrder(parent)
	orders[parent] = (orders[parent] or 0) + 1
	return orders[parent]
end

---Count the animation ids learned for a move.
---@param name string
---@return number
local function countLearned(name)
	local count = 0
	for _ in pairs(learned[name]) do
		count += 1
	end

	return count
end

---Bind a color property to a theme key so theme changes recolor it.
---@param instance Instance
---@param property string
---@param key string?
---@return Instance
local function themeBind(instance, property, key)
	key = key or "accent"
	instance[property] = COLORS[key]
	table.insert(UI.themed, { instance = instance, property = property, key = key })
	return instance
end

---Give a gui object rounded corners.
---@param parent GuiObject
---@param radius number
local function corner(parent, radius)
	return newInstance("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

---Draw a thin themed outline around a gui object.
---@param parent GuiObject
---@param transparency number?
---@param thickness number?
local function outline(parent, transparency, thickness)
	local stroke = newInstance("UIStroke", {
		Transparency = transparency or 0.85,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)

	return themeBind(stroke, "Color")
end

---Slide a short message in from the corner of the screen.
---@param text string
---@param kind string? "good", "bad", "dim" or nil for the accent color.
local function notify(text, kind)
	local stack = UI.toastHolder
	if not Settings.toasts or not stack then
		return
	end

	local color = COLORS.accent
	if kind == "good" then
		color = COLORS.good
	elseif kind == "bad" then
		color = COLORS.bad
	elseif kind == "dim" then
		color = COLORS.dim
	end

	-- Keep the stack short; the oldest toast leaves early.
	if #UI.toasts >= 4 then
		local oldest = table.remove(UI.toasts, 1)
		if oldest.Parent then
			oldest:Destroy()
		end
	end

	UI.toastCount += 1
	local slot = newInstance("Frame", {
		Size = UDim2.fromOffset(240, 34),
		BackgroundTransparency = 1,
		LayoutOrder = UI.toastCount,
	}, stack)
	local card = newInstance("Frame", {
		Position = UDim2.fromOffset(260, 0),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
	}, slot)
	corner(card, 8)
	newInstance("UIStroke", { Color = color, Transparency = 0.6, Thickness = 1 }, card)
	corner(newInstance("Frame", {
		Position = UDim2.fromOffset(8, 6),
		Size = UDim2.new(0, 3, 1, -12),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	}, card), 2)
	newInstance("TextLabel", {
		Position = UDim2.fromOffset(20, 0),
		Size = UDim2.new(1, -28, 1, 0),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
	}, card)

	table.insert(UI.toasts, slot)
	tween(card, { Position = UDim2.fromOffset(0, 0) }, SMOOTH)

	task.delay(2.4, function()
		if not slot.Parent then
			return
		end

		tween(card, { Position = UDim2.fromOffset(260, 0) }, QUICK)
		task.wait(0.15)

		local index = table.find(UI.toasts, slot)
		if index then
			table.remove(UI.toasts, index)
		end
		slot:Destroy()
	end)
end

---Brighten a button while the pointer is over it.
---@param button GuiButton
---@param rest function Returns the resting color.
---@param amount number?
local function hover(button, rest, amount)
	connect(button.MouseEnter, function()
		tween(button, { BackgroundColor3 = rest():Lerp(Color3.new(1, 1, 1), amount or 0.12) }, QUICK)
	end)
	connect(button.MouseLeave, function()
		tween(button, { BackgroundColor3 = rest() }, QUICK)
	end)
end

---Default value of a setting.
---@param key string
---@return any
local function defaultOf(key)
	local value = UI.defaults[key]
	if value ~= nil then
		return value
	end

	-- Whitelist entries have no default row and start off.
	if type(Settings[key]) == "boolean" then
		return false
	end

	return Settings[key]
end

---Restore one setting to its default and refresh its control.
---@param key string
---@param title string
---@param refresh function
local function resetControl(key, title, refresh)
	local value = defaultOf(key)
	if Settings[key] == value then
		return
	end

	Settings[key] = value
	refresh(true)
	notify(title .. " reset", "dim")
end

---Reset a setting when any of the given objects is right clicked.
---@param targets GuiObject[]
---@param key string
---@param title string
---@param refresh function
local function bindReset(targets, key, title, refresh)
	for _, target in ipairs(targets) do
		connect(target.InputBegan, function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton2 then
				resetControl(key, title, refresh)
			end
		end)
	end
end

---Set the accent colors from a theme name.
---@param name string
---@return boolean
local function setThemeColors(name)
	for _, theme in ipairs(UI.themes) do
		if theme.name == name then
			COLORS.accent = theme.accent
			COLORS.accentDark = theme.dark
			UI.theme = name
			return true
		end
	end

	return false
end

---Show one page and highlight its tab.
---@param name string
---@param instant boolean? Skip the slide in.
local function selectTab(name, instant)
	if not pages[name] then
		return
	end

	local changed = activeTab ~= name
	activeTab = name
	for pageName, page in pairs(pages) do
		page.Visible = pageName == name
	end

	if changed and not instant then
		local page = pages[name]
		page.Position = UDim2.fromOffset(0, 12)
		tween(page, { Position = UDim2.fromOffset(0, 0) }, SMOOTH)
	end

	for buttonName, button in pairs(tabButtons) do
		local selected = buttonName == name
		tween(button, { BackgroundTransparency = selected and 0.84 or 1, TextColor3 = selected and COLORS.accent or COLORS.dim }, QUICK)

		local bar = button:FindFirstChild("Bar")
		if bar then
			bar.BackgroundColor3 = COLORS.accent
			tween(bar, { Size = UDim2.fromOffset(3, selected and 16 or 0) }, QUICK)
		end
	end
end

---Switch the accent theme and recolor everything already built.
---@param name string
local function applyTheme(name)
	if not setThemeColors(name) then
		return
	end

	for index = #UI.themed, 1, -1 do
		local entry = UI.themed[index]
		if entry.instance.Parent then
			tween(entry.instance, { [entry.property] = COLORS[entry.key] }, SMOOTH)
		else
			table.remove(UI.themed, index)
		end
	end

	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, false)
	end

	if activeTab then
		selectTab(activeTab, true)
	end
end

---Whether a setting is pinned to the Home page.
---@param key string
---@return boolean
local function isFavorite(key)
	return (",%s,"):format(Settings.favorites):find("," .. key .. ",", 1, true) ~= nil
end

---Update the changed dot and the pin of every row copy of a setting.
---@param key string
local function refreshDecor(key)
	local list = UI.decor[key]
	if not list then
		return
	end

	local modified = Settings[key] ~= defaultOf(key)
	local pinned = isFavorite(key)
	for index = #list, 1, -1 do
		local entry = list[index]
		if entry.anchor.Parent then
			entry.dot.Visible = modified
			entry.pin.BackgroundTransparency = pinned and 0 or 1
		else
			table.remove(list, index)
		end
	end
end

---Chain a refresh onto a setting so every copy of its row stays in sync.
---@param key string
---@param refresh function
---@param anchor Instance The row; copies that left the tree are dropped.
local function register(key, refresh, anchor)
	local list = UI.refreshList[key]
	if not list then
		list = {}
		UI.refreshList[key] = list
	end

	table.insert(list, { fn = refresh, anchor = anchor })
	uiRefreshers[key] = function(animate)
		for index = #list, 1, -1 do
			local entry = list[index]
			if entry.anchor.Parent then
				entry.fn(animate)
			else
				table.remove(list, index)
			end
		end

		refreshDecor(key)
	end
end

---Pin a setting to the Home page or take it off again.
---@param key string
---@param title string
local function toggleFavorite(key, title)
	local parts = {}
	local found = false
	for entry in Settings.favorites:gmatch("[^,]+") do
		if entry == key then
			found = true
		else
			table.insert(parts, entry)
		end
	end

	if not found then
		table.insert(parts, key)
	end

	Settings.favorites = table.concat(parts, ",")
	refreshDecor(key)
	notify(title .. (found and " unpinned" or " pinned to Home"), "dim")
end

---Add the changed from default dot and the pin diamond to a setting row.
---@param row Frame
---@param key string
---@param title string
local function decorateRow(row, key, title)
	if key:sub(1, 3) == "wl_" then
		return
	end

	local dot = newInstance("Frame", {
		Position = UDim2.fromOffset(-8, 6),
		Size = UDim2.fromOffset(4, 4),
		BorderSizePixel = 0,
		Visible = false,
	}, row)
	themeBind(dot, "BackgroundColor3")
	corner(dot, 2)

	local hit = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(16, 16),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
	}, row.Body.Title)
	local pin = newInstance("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(7, 7),
		Rotation = 45,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, hit)
	themeBind(pin, "BackgroundColor3")
	newInstance("UIStroke", { Color = COLORS.dim, Transparency = 0.3, Thickness = 1 }, pin)
	connect(hit.MouseButton1Click, function()
		toggleFavorite(key, title)
	end)

	UI.decor[key] = UI.decor[key] or {}
	table.insert(UI.decor[key], { anchor = row, dot = dot, pin = pin })
	refreshDecor(key)
end

---Add a scrolling page to the window and a tab button for it.
---@param name string
---@param order number
---@param content Frame
---@param sidebar Frame
---@return ScrollingFrame
local function addPage(name, order, content, sidebar)
	local page = newInstance("ScrollingFrame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, content)
	themeBind(page, "ScrollBarImageColor3", "accentDark")
	newInstance("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, page)
	newInstance("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 10), PaddingRight = UDim.new(0, 6) }, page)
	pages[name] = page
	UI.pageNames[page] = name
	table.insert(UI.tabOrder, order == 0 and 1 or #UI.tabOrder + 1, name)

	local button = newInstance("TextButton", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = COLORS.accent,
		BackgroundTransparency = 1,
		Text = name,
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		AutoButtonColor = false,
		LayoutOrder = order,
	}, sidebar)
	corner(button, 8)
	newInstance("UIPadding", { PaddingLeft = UDim.new(0, 14) }, button)
	corner(newInstance("Frame", {
		Name = "Bar",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, -9, 0.5, 0),
		Size = UDim2.fromOffset(3, 0),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
	}, button), 2)
	UI.badges[name] = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -2, 0.5, 0),
		Size = UDim2.fromOffset(22, 14),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 10,
	}, button)
	tabButtons[name] = button

	-- Unselected tabs light up softly under the pointer.
	connect(button.MouseEnter, function()
		if activeTab ~= name then
			tween(button, { BackgroundTransparency = 0.93 }, QUICK)
		end
	end)
	connect(button.MouseLeave, function()
		if activeTab ~= name then
			tween(button, { BackgroundTransparency = 1 }, QUICK)
		end
	end)

	return page
end

---Show or hide the rows of a section from its collapsed flag and the search text.
---@param section table
local function refreshSection(section)
	local searching = UI.query ~= ""
	local titleHit = searching and section.title:lower():find(UI.query, 1, true) ~= nil
	local matches = 0

	for index = #section.rows, 1, -1 do
		local entry = section.rows[index]
		if not entry.row.Parent then
			table.remove(section.rows, index)
		else
			local match = not searching or titleHit or entry.text:find(UI.query, 1, true) ~= nil
			entry.row.Visible = match and (searching or not section.collapsed)
			if match then
				matches += 1
			end
		end
	end

	section.card.Visible = not searching or titleHit or matches > 0
	section.chevron.Text = section.collapsed and "+" or "–"
	section.matches = searching and matches or 0
end

---Start a collapsible card with a heading on a page.
---@param page ScrollingFrame
---@param title string
---@return Frame
local function addSection(page, title)
	local card = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLORS.card,
		BorderSizePixel = 0,
		LayoutOrder = nextOrder(page),
	}, page)
	corner(card, 10)
	outline(card, 0.88)
	table.insert(glass, card)
	newInstance("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, card)

	-- The header stays at layout order 1; the whitelist rebuild depends on it.
	local header = newInstance("TextButton", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		LayoutOrder = nextOrder(card),
	}, card)
	corner(themeBind(newInstance("Frame", {
		Position = UDim2.fromOffset(10, 9),
		Size = UDim2.fromOffset(3, 12),
		BorderSizePixel = 0,
	}, header), "BackgroundColor3"), 2)
	themeBind(newInstance("TextLabel", {
		Position = UDim2.fromOffset(20, 0),
		Size = UDim2.new(1, -50, 1, 0),
		BackgroundTransparency = 1,
		Text = title:upper(),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
	}, header), "TextColor3")
	local chevron = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 0),
		Size = UDim2.fromOffset(20, 30),
		BackgroundTransparency = 1,
		Text = "–",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
	}, header)

	local key = (UI.pageNames[page] or "?") .. "/" .. title
	local section = {
		card = card,
		title = title,
		page = UI.pageNames[page],
		rows = {},
		chevron = chevron,
		collapsed = UI.collapsed[key] == true,
		matches = 0,
	}
	table.insert(UI.sections, section)
	UI.sectionOf[card] = section

	connect(header.MouseButton1Click, function()
		section.collapsed = not section.collapsed
		UI.collapsed[key] = section.collapsed or nil
		refreshSection(section)
	end)

	return card
end

---Build a row with a title and a wrapped subtitle on the left; controls go on the right.
---@param card Frame
---@param title string
---@param subtitle string?
---@return Frame
local function createRow(card, title, subtitle)
	local row = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(card),
	}, card)
	newInstance("UIPadding", {
		PaddingTop = UDim.new(0, 7),
		PaddingBottom = UDim.new(0, 7),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, row)

	-- Hairline above each row; anchored to the top so the automatic size cannot feed back on it.
	newInstance("Frame", {
		Position = UDim2.fromOffset(0, -7),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, row)

	local text = newInstance("Frame", {
		Name = "Body",
		Size = UDim2.new(1, -164, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, row)
	newInstance("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, text)
	newInstance("TextLabel", {
		Name = "Title",
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		Text = title,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		LayoutOrder = 1,
	}, text)

	if subtitle then
		newInstance("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Text = subtitle,
			TextColor3 = COLORS.dim,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = Enum.Font.Gotham,
			TextSize = 10,
			LayoutOrder = 2,
		}, text)
	end

	local section = UI.sectionOf[card]
	if section then
		table.insert(section.rows, { row = row, text = (title .. " " .. (subtitle or "")):lower() })
		if section.collapsed or UI.query ~= "" then
			refreshSection(section)
		end
	end

	return row
end

---Add an on/off switch bound to a setting.
---@param card Frame
---@param title string
---@param subtitle string?
---@param key string
local function addSwitch(card, title, subtitle, key)
	UI.makers[key] = function(target)
		addSwitch(target, title, subtitle, key)
	end

	local row = createRow(card, title, subtitle)
	local pill = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(42, 22),
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = COLORS.off,
	}, row)
	corner(pill, 11)
	local knob = newInstance("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(18, 18),
		Position = UDim2.new(0, 2, 0.5, 0),
		BackgroundColor3 = COLORS.text,
		BorderSizePixel = 0,
	}, pill)
	corner(knob, 9)

	local function rest()
		return Settings[key] == true and COLORS.accent or COLORS.off
	end

	local function refresh(animate)
		local on = Settings[key] == true
		local position = on and UDim2.new(0, 22, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
		if animate then
			tween(pill, { BackgroundColor3 = rest() }, QUICK)
			tween(knob, { Position = position }, QUICK)
		else
			pill.BackgroundColor3 = rest()
			knob.Position = position
		end
	end

	refresh(false)
	register(key, refresh, row)
	decorateRow(row, key, title)
	hover(pill, rest, 0.1)
	bindReset({ row, pill }, key, title, refresh)
	connect(pill.MouseButton1Click, function()
		Settings[key] = not Settings[key]
		refresh(true)
		notify(title .. (Settings[key] and " enabled" or " disabled"), Settings[key] and "good" or "dim")
	end)
end

---Add a draggable slider bound to a numeric setting. Click the value to type one.
---@param card Frame
---@param title string
---@param subtitle string?
---@param key string
---@param min number
---@param max number
---@param step number
---@param suffix string?
local function addSlider(card, title, subtitle, key, min, max, step, suffix)
	UI.makers[key] = function(target)
		addSlider(target, title, subtitle, key, min, max, step, suffix)
	end

	local row = createRow(card, title, subtitle)
	local control = newInstance("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(150, 30),
		BackgroundTransparency = 1,
	}, row)
	local valueBox = newInstance("TextBox", {
		Size = UDim2.new(1, 0, 0, 13),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		ClearTextOnFocus = false,
	}, control)
	local hit = newInstance("TextButton", {
		Position = UDim2.fromOffset(0, 14),
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
	}, control)
	local track = newInstance("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
	}, hit)
	corner(track, 3)
	local fill = newInstance("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0 }, track)
	themeBind(fill, "BackgroundColor3")
	corner(fill, 3)
	local knob = newInstance("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = COLORS.text,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 6)

	local function render()
		local current = Settings[key] or min
		local alpha = math.clamp((current - min) / (max - min), 0, 1)
		fill.Size = UDim2.fromScale(alpha, 1)
		knob.Position = UDim2.fromScale(alpha, 0.5)
		if step < 1 then
			valueBox.Text = string.format("%.2f", current) .. (suffix or "")
		else
			valueBox.Text = string.format("%d", math.floor(current + 0.5)) .. (suffix or "")
		end
	end

	---Snap a raw number to the slider step and range.
	local function snap(raw)
		return math.clamp(roundValue(min + math.floor((raw - min) / step + 0.5) * step), min, max)
	end

	local function setFromX(x)
		local alpha = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		Settings[key] = snap(min + (max - min) * alpha)
		render()
	end

	render()
	register(key, render, row)
	decorateRow(row, key, title)
	bindReset({ row, hit }, key, title, render)

	connect(hit.InputBegan, function(input)
		if isPointer(input) then
			activeDrag = setFromX
			setFromX(input.Position.X)
		end
	end)
	connect(hit.MouseEnter, function()
		tween(knob, { Size = UDim2.fromOffset(15, 15) }, QUICK)
	end)
	connect(hit.MouseLeave, function()
		tween(knob, { Size = UDim2.fromOffset(12, 12) }, QUICK)
	end)

	-- Typing an exact value.
	connect(valueBox.Focused, function()
		valueBox.Text = (valueBox.Text:gsub("[^%d%.%-]", ""))
	end)
	connect(valueBox.FocusLost, function()
		local number = tonumber((valueBox.Text:gsub("[^%d%.%-]", "")))
		if number then
			Settings[key] = snap(number)
		end
		render()
	end)
end

---Add a button that steps through a list of options; shift click goes back.
---@param card Frame
---@param title string
---@param subtitle string?
---@param key string
---@param options string[]
local function addCycle(card, title, subtitle, key, options)
	UI.makers[key] = function(target)
		addCycle(target, title, subtitle, key, options)
	end

	local row = createRow(card, title, subtitle)
	local button = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(120, 24),
		BackgroundColor3 = COLORS.off,
		Text = tostring(Settings[key]),
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		AutoButtonColor = false,
	}, row)
	corner(button, 6)

	local function refresh()
		button.Text = tostring(Settings[key])
	end

	register(key, refresh, row)
	decorateRow(row, key, title)
	hover(button, function()
		return COLORS.off
	end)
	bindReset({ row, button }, key, title, refresh)
	connect(button.MouseButton1Click, function()
		local index = table.find(options, Settings[key]) or 0
		local direction = userInputService:IsKeyDown(Enum.KeyCode.LeftShift) and -1 or 1
		Settings[key] = options[(index - 1 + direction) % #options + 1]
		refresh()
	end)
end

---Add a key capture button bound to a setting. Backspace restores the default, Escape cancels.
---@param card Frame
---@param title string
---@param subtitle string?
---@param key string
local function addKeybind(card, title, subtitle, key)
	UI.makers[key] = function(target)
		addKeybind(target, title, subtitle, key)
	end

	local row = createRow(card, title, subtitle)
	local button = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(100, 24),
		BackgroundColor3 = COLORS.off,
		Text = tostring(Settings[key]),
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		AutoButtonColor = false,
	}, row)
	corner(button, 6)

	local function refresh()
		local value = tostring(Settings[key])
		button.Text = value
		button.TextColor3 = value == "None" and COLORS.dim or COLORS.text
	end

	refresh()
	register(key, refresh, row)
	decorateRow(row, key, title)
	hover(button, function()
		return COLORS.off
	end)
	bindReset({ row }, key, title, refresh)
	connect(button.MouseButton1Click, function()
		button.Text = "press a key"
		button.TextColor3 = COLORS.accent
		bindCapture = function(code)
			bindCapture = nil
			if code == Enum.KeyCode.Escape then
				refresh()
				return
			end

			if code == Enum.KeyCode.Backspace then
				Settings[key] = defaultOf(key)
				refresh()
				return
			end

			Settings[key] = code.Name
			refresh()

			-- A key can only drive one feature; the older bind gives it up.
			for _, bind in ipairs(TOGGLE_BINDS) do
				if bind.key ~= key and Settings[bind.key] == code.Name then
					Settings[bind.key] = "None"
					local other = uiRefreshers[bind.key]
					if other then
						other(false)
					end
					notify(code.Name .. " moved from " .. bind.title, "dim")
				end
			end
		end
	end)
end

---Add a button row that runs a callback. A confirm button needs a second click within 2.5s.
---@param card Frame
---@param title string
---@param subtitle string?
---@param buttonText string
---@param callback function
---@param confirm boolean?
local function addAction(card, title, subtitle, buttonText, callback, confirm)
	local row = createRow(card, title, subtitle)
	local armed = false
	local button = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(80, 24),
		Text = buttonText,
		TextColor3 = COLORS.ink,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		AutoButtonColor = false,
	}, row)
	themeBind(button, "BackgroundColor3")
	corner(button, 6)

	local function rest()
		return armed and COLORS.warn or COLORS.accent
	end

	hover(button, rest, 0.18)
	connect(button.MouseButton1Click, function()
		if confirm and not armed then
			armed = true
			button.Text = "Sure?"
			tween(button, { BackgroundColor3 = COLORS.warn }, QUICK)
			task.delay(2.5, function()
				if armed and button.Parent then
					armed = false
					button.Text = buttonText
					tween(button, { BackgroundColor3 = COLORS.accent }, QUICK)
				end
			end)
			return
		end

		armed = false
		button.Text = buttonText
		button.BackgroundColor3 = Color3.new(1, 1, 1)
		tween(button, { BackgroundColor3 = COLORS.accent }, SMOOTH)
		callback()
	end)
end

---Add a read only row whose value refreshes while the window is open.
---@param card Frame
---@param title string
---@param getText function
local function addInfo(card, title, getText)
	local row = createRow(card, title)
	local label = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(150, 16),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = Enum.Font.Gotham,
		TextSize = 11,
	}, row)

	table.insert(infoRows, { label = label, get = getText })
end

---Add a card holding a block of text that refreshes while its tab is open.
---@param page ScrollingFrame
---@param pageName string
---@param title string
---@param getText function
local function addTextCard(page, pageName, title, getText)
	local card = addSection(page, title)
	local label = newInstance("TextLabel", {
		Size = UDim2.new(1, -24, 0, 0),
		Position = UDim2.fromOffset(12, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Enum.Font.Code,
		TextSize = 11,
		LayoutOrder = nextOrder(card),
	}, card)
	newInstance("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 10) }, card)

	local section = UI.sectionOf[card]
	table.insert(section.rows, { row = label, text = title:lower() })
	if section.collapsed then
		refreshSection(section)
	end

	table.insert(infoRows, {
		label = label,
		get = function()
			return activeTab == pageName and getText() or label.Text
		end,
	})
end

---Apply the search text to every section, the tab badges and the empty message.
local function refreshSearch()
	local query = UI.query
	local perPage = {}
	local total = 0

	for _, section in ipairs(UI.sections) do
		refreshSection(section)
		perPage[section.page] = (perPage[section.page] or 0) + section.matches
		total += section.matches
	end

	for name, badge in pairs(UI.badges) do
		badge.Text = query ~= "" and tostring(perPage[name] or 0) or ""
	end

	if UI.emptyLabel then
		UI.emptyLabel.Visible = query ~= "" and total == 0
	end

	-- Jump to the first tab that has a hit when the current one has none.
	if query ~= "" and (perPage[activeTab] or 0) == 0 then
		for _, name in ipairs(UI.tabOrder) do
			if (perPage[name] or 0) > 0 then
				selectTab(name)
				break
			end
		end
	end
end

---Refresh every info row a few times a second while the window is shown.
---@param delta number
function Ren.updateInfo(delta)
	infoAccumulator += delta
	if infoAccumulator < 0.25 or not window or not window.Visible then
		return
	end
	infoAccumulator = 0

	for _, row in ipairs(infoRows) do
		if row.label.Parent then
			local ok, text = pcall(row.get)
			if ok and row.label.Text ~= tostring(text) then
				row.label.Text = tostring(text)
			end
		end
	end
end

---Apply the transparency setting and animate the backdrop while the window is open.
---@param delta number
function Ren.updateBackground(delta)
	if not backdrop or not window then
		return
	end

	local alpha = Settings.uiTransparency
	if alpha ~= lastTransparency then
		lastTransparency = alpha
		backdrop.BackgroundTransparency = alpha
		sidebarFrame.BackgroundTransparency = math.clamp(alpha + 0.2, 0, 0.95)
		for _, card in ipairs(glass) do
			card.BackgroundTransparency = math.clamp(alpha + 0.15, 0, 0.95)
		end
	end

	local animate = Settings.animatedBg and window.Visible
	backdropFx.Visible = animate
	if not animate then
		return
	end

	local now = os.clock()
	backdropGradient.Rotation = (now * 10) % 360

	for _, blob in ipairs(blobs) do
		local x = 0.5 + math.sin(now * blob.speed + blob.phase) * 0.42
		local y = 0.5 + math.cos(now * blob.speed * 0.8 + blob.phase) * 0.38
		blob.frame.Position = UDim2.fromScale(x, y)
	end

	for _, particle in ipairs(particles) do
		particle.y -= delta * particle.speed
		if particle.y < -0.05 then
			particle.y = 1.05
			particle.x = math.random()
		end

		particle.frame.Position = UDim2.fromScale(particle.x + math.sin(now + particle.phase) * 0.01, particle.y)
	end
end

---Stable text form of the saved settings, used to notice changes.
---@return string
local function settingsSnapshot()
	local keys = {}
	for key, value in pairs(Settings) do
		local kind = type(value)
		if kind == "boolean" or kind == "number" or kind == "string" then
			table.insert(keys, key)
		end
	end

	table.sort(keys)
	local parts = table.create(#keys)
	for index, key in ipairs(keys) do
		parts[index] = key .. "=" .. tostring(Settings[key])
	end

	return table.concat(parts, ";")
end

---Encode every plain setting as json.
---@return string
local function encodeSettings()
	local data = {}
	for key, value in pairs(Settings) do
		local kind = type(value)
		if kind == "boolean" or kind == "number" or kind == "string" then
			data[key] = value
		end
	end

	return httpService:JSONEncode(data)
end

---Copy decoded settings in when the key and type match.
---@param data table
---@param includeSlot boolean? Also restore the selected preset slot.
local function applyData(data, includeSlot)
	for key, value in pairs(data) do
		local current = Settings[key]
		local known = current ~= nil or (key:sub(1, 3) == "wl_" and type(value) == "boolean")
		if known and (includeSlot or key ~= "presetSlot") and (current == nil or type(current) == type(value)) then
			Settings[key] = value
		end
	end
end

---Get the file path of the selected preset slot.
---@return string
local function getPresetPath()
	return "Ren/" .. (Settings.presetSlot:gsub("%s", "_")) .. ".json"
end

---Save the current settings into the selected slot.
function Ren.savePreset()
	if not (writefile and makefolder) then
		presetStatus = "No file access"
		notify(presetStatus, "bad")
		return
	end

	pcall(makefolder, "Ren")
	local ok = pcall(writefile, getPresetPath(), encodeSettings())
	presetStatus = ok and ("Saved " .. Settings.presetSlot) or "Save failed"
	notify(presetStatus, ok and "good" or "bad")
end

---Load the selected slot back into the settings and refresh the controls.
function Ren.loadPreset()
	if not (readfile and isfile) then
		presetStatus = "No file access"
		notify(presetStatus, "bad")
		return
	end

	local path = getPresetPath()
	if not isfile(path) then
		presetStatus = "Nothing in " .. Settings.presetSlot
		notify(presetStatus, "dim")
		return
	end

	local ok, data = pcall(function()
		return httpService:JSONDecode(readfile(path))
	end)
	if not ok or type(data) ~= "table" then
		presetStatus = "Load failed"
		notify(presetStatus, "bad")
		return
	end

	applyData(data, false)
	Bot.cleanBinds()
	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, false)
	end

	presetStatus = "Loaded " .. Settings.presetSlot
	notify(presetStatus, "good")
end

---Restore the settings written by auto save before the window is built.
function Ren.autoLoad()
	if readfile and isfile and isfile(UI.autosavePath) then
		local ok, data = pcall(function()
			return httpService:JSONDecode(readfile(UI.autosavePath))
		end)
		if ok and type(data) == "table" then
			applyData(data, true)
		end
	end

	UI.autoWasOn = Settings.autoSave == true
	UI.snapshot = settingsSnapshot()
end

---Update the status HUD, menu scale and accent theme.
---@param delta number
function Ren.updateHud(delta)
	Ren.updateHome(delta)

	if UI.refreshFavorites and UI.favApplied ~= Settings.favorites then
		UI.refreshFavorites()
	end

	if UI.scale and UI.lastScale ~= Settings.uiScale then
		UI.lastScale = Settings.uiScale
		if UI.open then
			tween(UI.scale, { Scale = Settings.uiScale }, QUICK)
		end
	end

	if UI.theme ~= Settings.uiTheme then
		applyTheme(Settings.uiTheme)
	end

	Ren.updateDashButton()

	if not UI.hud then
		return
	end

	UI.hud.Visible = Settings.hud == true
	if not UI.hud.Visible then
		return
	end

	UI.hudFrames += 1
	UI.hudAccumulator += delta
	if UI.hudAccumulator < 0.5 then
		return
	end

	local fps = math.floor(UI.hudFrames / UI.hudAccumulator + 0.5)
	UI.hudFrames = 0
	UI.hudAccumulator = 0

	local ping = math.floor(getPing() + 0.5)
	local pingColor = ping < 80 and COLORS.good or (ping < 150 and COLORS.warn or COLORS.bad)
	UI.hudHeader.Text = string.format(
		'<font color="#%s"><b>REN</b></font>  %d fps  <font color="#%s">%d ms</font>',
		COLORS.accent:ToHex(),
		fps,
		pingColor:ToHex(),
		ping
	)

	local dot = string.format('<font color="#%s">•</font> ', COLORS.accent:ToHex())
	for index, bind in ipairs(TOGGLE_BINDS) do
		local line = UI.hudLines[index]
		if line then
			line.Visible = Settings[bind.setting] == true
			line.Text = dot .. bind.title
		end
	end
end

---Write the settings to disk a moment after they change.
---@param delta number
function Ren.updateAutosave(delta)
	UI.saveAccumulator += delta
	if UI.saveAccumulator < 3 then
		return
	end
	UI.saveAccumulator = 0

	if not (writefile and makefolder) then
		return
	end

	-- Turning auto save off still writes once so the choice is remembered.
	if Settings.autoSave then
		UI.autoWasOn = true
	elseif UI.autoWasOn then
		UI.autoWasOn = false
	else
		return
	end

	local snapshot = settingsSnapshot()
	if snapshot == UI.snapshot then
		return
	end

	UI.snapshot = snapshot
	pcall(makefolder, "Ren")
	pcall(writefile, UI.autosavePath, encodeSettings())
end

---Show or hide the window with a short scale animation.
function Ren.toggleWindow()
	if not window or not UI.scale then
		return
	end

	UI.open = not UI.open
	UI.token += 1
	local token = UI.token
	local target = Settings.uiScale

	if UI.open then
		window.Visible = true
		UI.scale.Scale = target * 0.92
		tweenService:Create(UI.scale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = target }):Play()
		return
	end

	tween(UI.scale, { Scale = target * 0.92 }, QUICK)
	task.delay(0.13, function()
		if UI.token == token and window then
			window.Visible = false
		end
	end)
end

---Center the window and restore its default size.
function Ren.resetWindow()
	if not window then
		return
	end

	tween(window, { Position = UDim2.fromScale(0.5, 0.5), Size = UI.defaultSize }, SMOOTH)
end

---Put the cursor in the search box.
function Ren.focusSearch()
	if not UI.open or not UI.searchBox then
		return
	end

	task.defer(function()
		UI.searchBox:CaptureFocus()
	end)
end

---Turn every combat feature off at once.
function Ren.disableAll()
	for _, bind in ipairs(TOGGLE_BINDS) do
		Settings[bind.setting] = false
	end
	Settings.uppercutMacro = false
	Settings.esp = false

	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, true)
	end

	notify("All features disabled", "bad")
	log("all features disabled")
end

---Disable everything and hide the window.
function Ren.panic()
	Ren.disableAll()
	if UI.open then
		Ren.toggleWindow()
	end
end

---Restore every setting to its default value.
function Ren.resetSettings()
	for key, value in pairs(UI.defaults) do
		if key ~= "presetSlot" then
			Settings[key] = value
		end
	end

	for key in pairs(Settings) do
		if key:sub(1, 3) == "wl_" then
			Settings[key] = false
		end
	end

	Bot.cleanBinds()
	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, false)
	end

	notify("Settings reset to defaults", "good")
end

---Draw a highlight on every other player, tinted green when they are whitelisted.
function Ren.updateEsp()
	if not Settings.esp then
		for player, highlight in pairs(espObjects) do
			highlight:Destroy()
			espObjects[player] = nil
		end
		return
	end

	for _, player in ipairs(playersService:GetPlayers()) do
		local character = player.Character
		if player == localPlayer or not character then
			continue
		end

		local highlight = espObjects[player]
		if not highlight or highlight.Adornee ~= character then
			if highlight then
				highlight:Destroy()
			end

			highlight = newInstance("Highlight", {
				Adornee = character,
				FillTransparency = 0.78,
				OutlineTransparency = 0.1,
				DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			}, holder)
			espObjects[player] = highlight
		end

		local color = isIgnored(character) and COLORS.good or COLORS.accent
		highlight.FillColor = color
		highlight.OutlineColor = color
	end
end

---Remove the esp highlight of a player who left.
---@param player Player
local function removeEsp(player)
	local highlight = espObjects[player]
	if highlight then
		highlight:Destroy()
		espObjects[player] = nil
	end
end

---Build the Timing, Visuals, Whitelist, Misc and Debug pages.
---@param content Frame
---@param sidebar Frame
local function buildSecondaryPages(content, sidebar)
	-- Timing.
	local timingPage = addPage("Timing", 3, content, sidebar)

	local blockTiming = addSection(timingPage, "Block Timing")
	addCycle(blockTiming, "Block After", "Auto learns it, Ping waits your average ping", "blockAfterMode", { "Auto", "Ping", "Fixed" })
	addSlider(blockTiming, "Fixed Block After", "Used when Block After is Fixed", "blockAfter", 0, 0.4, 0.01, "s")
	addCycle(blockTiming, "Hold", "Auto holds through the whole move", "blockHoldMode", { "Auto", "Fixed" })
	addSlider(blockTiming, "Hold Time", "Minimum time F is held, fixed hold length", "blockHold", 0.1, 1, 0.05, "s")
	addSlider(blockTiming, "Chain Tail", "Extra hold after a move", "blockTail", 0, 0.6, 0.05, "s")
	addInfo(blockTiming, "Avg Ping", function()
		return string.format("%d ms", math.floor(pingAverage or getPing()))
	end)

	local dashTiming = addSection(timingPage, "Dash Timing")
	addSwitch(dashTiming, "Smart Timing", "Predict arrival, skip fixed delays", "catchSmart")
	addSlider(dashTiming, "Timing Offset", "Fire earlier (+) or later (-)", "catchOffset", -0.15, 0.25, 0.01, "s")
	addSlider(dashTiming, "Hit Reach", "Side dash M1 only fires inside this", "catchReach", 4, 30, 1, " studs")
	addSlider(dashTiming, "Backdash Reach", "Backdash cancel M1 only fires inside this", "bdcReach", 4, 30, 1, " studs")
	addSlider(dashTiming, "Front Chain Tail", "Keep blocking after a front dash ends", "frontTail", 0, 0.8, 0.05, "s")

	local timingTools = addSection(timingPage, "Tools")
	addAction(timingTools, "Clear Logger", "Empty the timing log", "Clear", function()
		table.clear(Ren.timingLog)
	end)
	addAction(timingTools, "Clear Timings", "Forget every animation timing", "Clear", function()
		table.clear(Ren.timings)
	end)
	addTextCard(timingPage, "Timing", "Timing Logger", Ren.timingLogText)
	addTextCard(timingPage, "Timing", "Animation Timings", Ren.timingText)

	-- Visuals.
	local visualsPage = addPage("Visuals", 4, content, sidebar)
	local interface = addSection(visualsPage, "Interface")
	addCycle(interface, "Accent Theme", "Recolors the whole menu. Right click any control to reset it", "uiTheme", UI.themeNames)
	addKeybind(interface, "Menu Key", "Backspace restores RightShift", "keyMenu")
	addSlider(interface, "Transparency", "0 is solid, higher shows more of the game behind the menu", "uiTransparency", 0, 0.9, 0.05)
	addSlider(interface, "Menu Scale", "Shrink or grow the whole window", "uiScale", 0.7, 1.4, 0.05, "x")
	addSwitch(interface, "Animated Background", "Drifting gradient, orbs and particles behind the menu", "animatedBg")
	addSwitch(interface, "Toasts", "Slide-in notices for toggles, presets and learning", "toasts")
	addSwitch(interface, "Status HUD", "FPS, ping and the list of features that are on", "hud")
	addAction(interface, "Reset Window", "Center the window and restore its size", "Reset", Ren.resetWindow)

	local players = addSection(visualsPage, "Players")
	addSwitch(players, "ESP", "Highlight every player, whitelisted ones show green", "esp")
	addSwitch(players, "Dash Cancel Popup", "+1 DASH CANCEL when you dash out of a move", "dashCancelPopup")

	local world = addSection(visualsPage, "World")
	addSwitch(world, "Custom FOV", "Override field of view", "fovEnabled")
	addSlider(world, "Field of View", "Degrees", "fov", 40, 120, 1, "°")
	addSwitch(world, "No Shadows", "Turn global shadows off", "noShadows")

	-- Whitelist.
	local whitelistPage = addPage("Whitelist", 5, content, sidebar)
	local friends = addSection(whitelistPage, "Friends")
	addSwitch(friends, "Friend Check", "Skip Roblox friends", "friendCheck")

	local playersCard = addSection(whitelistPage, "Players")
	local function refreshWhitelist()
		for _, child in ipairs(playersCard:GetChildren()) do
			if child:IsA("GuiObject") and child.LayoutOrder > 1 then
				child:Destroy()
			end
		end
		orders[playersCard] = 1

		local added = false
		for _, player in ipairs(playersService:GetPlayers()) do
			if player ~= localPlayer then
				local key = "wl_" .. player.Name
				if Settings[key] == nil then
					Settings[key] = false
				end

				addSwitch(playersCard, player.Name, "Skipped by every feature", key)
				added = true
			end
		end

		if not added then
			createRow(playersCard, "No other players")
		end

		refreshSearch()
	end

	refreshWhitelist()
	connect(playersService.PlayerAdded, function()
		task.delay(0.3, refreshWhitelist)
	end)
	connect(playersService.PlayerRemoving, function()
		task.delay(0.3, refreshWhitelist)
	end)

	-- Misc.
	local miscPage = addPage("Misc", 6, content, sidebar)
	local presets = addSection(miscPage, "Presets")
	addCycle(presets, "Slot", "Preset slot", "presetSlot", { "Slot 1", "Slot 2", "Slot 3" })
	addAction(presets, "Save", "Store current settings", "Save", Ren.savePreset)
	addAction(presets, "Load", "Restore saved settings", "Load", Ren.loadPreset)
	addAction(presets, "Copy Config", "Copy the current settings as json", "Copy", function()
		if setclipboard then
			setclipboard(encodeSettings())
			notify("Config copied to clipboard", "good")
		else
			notify("No clipboard access", "bad")
		end
	end)
	addSwitch(presets, "Auto-Save", "Keep settings between sessions, restored on launch", "autoSave")
	addInfo(presets, "Status", function()
		return presetStatus
	end)

	local safety = addSection(miscPage, "Safety")
	addKeybind(safety, "Panic Key", "Turns every feature off and hides the menu", "keyPanic")
	addAction(safety, "Disable All", "Turn every combat feature off at once", "Disable", Ren.disableAll)

	local data = addSection(miscPage, "Data")
	addAction(data, "Reset Learned", "Clears timings, moves and learned animations", "Reset", function()
		table.clear(moveData)
		table.clear(learned.barrage)
		table.clear(learned.shove)
		table.clear(learned.uppercut)
		table.clear(learned.back)
		table.clear(learned.front)
		table.clear(learned.left)
		table.clear(learned.right)
		table.clear(learned.m1)
		table.clear(dashSpeeds)
		notify("Learned data cleared", "dim")
	end, true)
	addAction(data, "Reset Settings", "Restore every setting to its default", "Reset", Ren.resetSettings, true)
	addAction(data, "Unload", "Remove Ren", "Unload", function()
		Ren.detach()
	end, true)

	-- Debug.
	local debugPage = addPage("Debug", 7, content, sidebar)
	local tools = addSection(debugPage, "Tools")
	addInfo(tools, "Input remote", function()
		return getRemote() and "found" or "MISSING"
	end)
	addAction(tools, "Test M1", "Fire one M1", "Test", function()
		clickM1("test")
	end)
	addAction(tools, "Test Block", "Hold F briefly", "Test", function()
		pressBlock(0.5)
	end)
	addAction(tools, "Clear Log", "Empty the log", "Clear", function()
		table.clear(logLines)
	end)
	addSwitch(tools, "Console Log", "Also print to the console", "debugConsole")
	addTextCard(debugPage, "Debug", "Log", function()
		return #logLines > 0 and table.concat(logLines, "\n", math.max(#logLines - 24, 1), #logLines) or "Nothing logged yet"
	end)
end

---Stop a dash: zero the flat velocity, brake the game's movers and end the dash animation.
function Ren.dashStop()
	local now = os.clock()
	if now < (UI.stopLockedUntil or 0) then
		return
	end

	local character, myRoot, humanoid = getMe()
	if not (character and myRoot and humanoid) or humanoid.Health <= 0 or isRagdolled(character, humanoid) then
		return
	end

	UI.stopLockedUntil = now + 0.15
	Ren.dashStoppedAt = now
	Ren.stats.stops += 1

	local function zero()
		local velocity = myRoot.AssemblyLinearVelocity
		myRoot.AssemblyLinearVelocity = Vector3.new(0, velocity.Y, 0)
	end
	zero()

	-- Movers the game uses for a dash keep pushing unless they are told to hold still.
	for _, child in ipairs(myRoot:GetChildren()) do
		if child:IsA("BodyVelocity") then
			child.Velocity = Vector3.zero
		elseif child:IsA("LinearVelocity") then
			child.VectorVelocity = Vector3.zero
		end
	end

	if Settings.dashStopAnim then
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				local id = tostring(track.Animation and track.Animation.AnimationId or ""):match("%d+")
				if id and (DASH_TYPES[id] or learned.front[id] or learned.back[id] or learned.left[id] or learned.right[id]) then
					track:Stop(0.05)
				end
			end
		end
	end

	-- Hold the speed at zero for a moment in case the game applies it again.
	local hold = Settings.dashStopHold
	if hold > 0 then
		task.spawn(function()
			local untilAt = now + hold
			while os.clock() < untilAt and myRoot.Parent do
				runService.Heartbeat:Wait()
				zero()
			end
		end)
	end
end

---Build the round on-screen button that triggers the dash stop.
---While the menu is open it drags instead, so it can be placed anywhere.
function Ren.buildDashButton()
	local size = Settings.dashStopSize
	local button = newInstance("TextButton", {
		Name = "DashCancel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(Settings.dashStopX, Settings.dashStopY),
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0.12,
		Text = "DASH\nCANCEL",
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = math.floor(size * 0.17),
		AutoButtonColor = false,
		Visible = false,
		ZIndex = 10,
	}, gui)
	newInstance("UICorner", { CornerRadius = UDim.new(0.5, 0) }, button)
	outline(button, 0.15, 2)
	local pop = newInstance("UIScale", {}, button)
	UI.dashButton = button

	local dragging, dragStart, startX, startY = false, nil, 0, 0
	connect(button.InputBegan, function(input)
		if not isPointer(input) then
			return
		end

		if UI.open then
			dragging = true
			dragStart = input.Position
			startX, startY = Settings.dashStopX, Settings.dashStopY
			return
		end

		Ren.dashStop()
		button.BackgroundColor3 = COLORS.accent
		tween(button, { BackgroundColor3 = COLORS.bg }, SMOOTH)
		pop.Scale = 0.88
		tween(pop, { Scale = 1 }, QUICK)
	end)
	connect(userInputService.InputChanged, function(input)
		if not dragging or not isPointerMove(input) then
			return
		end

		local area = gui.AbsoluteSize
		local moved = input.Position - dragStart
		Settings.dashStopX = math.clamp(startX + moved.X / math.max(area.X, 1), 0.04, 0.96)
		Settings.dashStopY = math.clamp(startY + moved.Y / math.max(area.Y, 1), 0.06, 0.94)
	end)
	connect(userInputService.InputEnded, function(input)
		if isPointer(input) then
			dragging = false
		end
	end)
end

---Show the button only while Dash Cancel is on, and keep its size, spot and label current.
function Ren.updateDashButton()
	local button = UI.dashButton
	if not button then
		return
	end

	button.Visible = Settings.dashStop == true
	if not button.Visible then
		return
	end

	local size = Settings.dashStopSize
	if button.Size.X.Offset ~= size then
		button.Size = UDim2.fromOffset(size, size)
		button.TextSize = math.floor(size * 0.17)
	end

	local position = UDim2.fromScale(Settings.dashStopX, Settings.dashStopY)
	if button.Position ~= position then
		button.Position = position
	end

	local label = UI.open and "DRAG" or "DASH\nCANCEL"
	if button.Text ~= label then
		button.Text = label
	end
end

---Rebuild the character preview from the live character.
function Ren.refreshPreview()
	local viewport = UI.preview
	if not viewport or not viewport.Parent then
		return
	end

	if UI.previewModel then
		UI.previewModel:Destroy()
		UI.previewModel = nil
	end

	local character = localPlayer.Character
	if not character then
		return
	end

	-- Some games lock their characters from cloning; open it for the copy only.
	local archivable = character.Archivable
	character.Archivable = true
	local ok, clone = pcall(function()
		return character:Clone()
	end)
	character.Archivable = archivable
	if not ok or not clone then
		return
	end

	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:IsA("BaseScript") or descendant:IsA("Humanoid") or descendant:IsA("Sound") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = true
		end
	end

	local root = clone:FindFirstChild("HumanoidRootPart")
	if root and not clone.PrimaryPart then
		clone.PrimaryPart = root
	end

	clone.Parent = viewport
	clone:PivotTo(CFrame.new())
	UI.previewModel = clone

	-- Characters face -Z, so the camera sits on that side.
	local boxCFrame, size = clone:GetBoundingBox()
	local height = math.max(size.Y, 4)
	UI.previewCamera.CFrame = CFrame.lookAt(boxCFrame.Position + Vector3.new(0, height * 0.05, -height * 1.6), boxCFrame.Position)
end

---Spin the preview and refresh the live Home values.
---@param delta number
function Ren.updateHome(delta)
	if activeTab ~= "Home" or not UI.open or not UI.homeReady then
		return
	end

	if Settings.spinModel and UI.previewModel and UI.previewModel.Parent then
		UI.angle = (UI.angle + delta * 0.9) % (math.pi * 2)
		UI.previewModel:PivotTo(CFrame.Angles(0, UI.angle, 0))
	end

	UI.homeTick += delta
	if UI.homeTick < 0.2 then
		return
	end

	UI.homeTick = 0
	for _, updater in ipairs(UI.homeUpdaters) do
		pcall(updater)
	end
end

---Format seconds as m:ss or h:mm:ss.
---@param seconds number
---@return string
local function formatTime(seconds)
	seconds = math.floor(seconds)
	if seconds >= 3600 then
		return string.format("%d:%02d:%02d", seconds // 3600, seconds % 3600 // 60, seconds % 60)
	end

	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

---Build the Home page: character, quick toggles, session stats and favorites.
---@param content Frame
---@param sidebar Frame
local function buildHomePage(content, sidebar)
	local homePage = addPage("Home", 0, content, sidebar)

	-- Character card.
	local profile = addSection(homePage, "Character")
	local card = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 172),
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(profile),
	}, profile)
	table.insert(UI.sectionOf[profile].rows, { row = card, text = "character profile health server ping" })

	local viewport = newInstance("ViewportFrame", {
		Position = UDim2.fromOffset(12, 10),
		Size = UDim2.fromOffset(132, 152),
		BackgroundColor3 = COLORS.ink,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Ambient = Color3.fromRGB(150, 150, 165),
		LightColor = Color3.new(1, 1, 1),
		LightDirection = Vector3.new(-0.3, -0.5, 1),
	}, card)
	corner(viewport, 10)
	outline(viewport, 0.8)
	UI.preview = viewport
	UI.previewCamera = newInstance("Camera", { FieldOfView = 40 }, viewport)
	viewport.CurrentCamera = UI.previewCamera

	local info = newInstance("Frame", {
		Position = UDim2.fromOffset(156, 10),
		Size = UDim2.new(1, -168, 1, -20),
		BackgroundTransparency = 1,
	}, card)
	newInstance("TextLabel", {
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = localPlayer.DisplayName,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
	}, info)
	newInstance("TextLabel", {
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = string.format("@%s  •  %d days old", localPlayer.Name, localPlayer.AccountAge),
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = Enum.Font.Gotham,
		TextSize = 11,
	}, info)

	local healthLabel = newInstance("TextLabel", {
		Position = UDim2.fromOffset(0, 50),
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = "Health",
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
	}, info)
	local healthTrack = newInstance("Frame", {
		Position = UDim2.fromOffset(0, 68),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
	}, info)
	corner(healthTrack, 3)
	local healthFill = newInstance("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = COLORS.good,
		BorderSizePixel = 0,
	}, healthTrack)
	corner(healthFill, 3)

	local serverLabel = newInstance("TextLabel", {
		Position = UDim2.fromOffset(0, 88),
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.Gotham,
		TextSize = 11,
	}, info)
	local pingLabel = newInstance("TextLabel", {
		Position = UDim2.fromOffset(0, 104),
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.Gotham,
		TextSize = 11,
	}, info)

	local refreshButton = newInstance("TextButton", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromOffset(104, 24),
		Text = "Refresh model",
		TextColor3 = COLORS.ink,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		AutoButtonColor = false,
	}, info)
	themeBind(refreshButton, "BackgroundColor3")
	corner(refreshButton, 6)
	hover(refreshButton, function()
		return COLORS.accent
	end, 0.18)
	connect(refreshButton.MouseButton1Click, function()
		Ren.refreshPreview()
		notify("Preview refreshed", "dim")
	end)

	table.insert(UI.homeUpdaters, function()
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local health = humanoid and humanoid.Health or 0
		local maxHealth = humanoid and humanoid.MaxHealth or 100
		local alpha = math.clamp(health / math.max(maxHealth, 1), 0, 1)

		healthLabel.Text = string.format("Health   %d / %d", math.floor(health + 0.5), math.floor(maxHealth + 0.5))
		tween(healthFill, {
			Size = UDim2.fromScale(alpha, 1),
			BackgroundColor3 = alpha > 0.5 and COLORS.good or (alpha > 0.25 and COLORS.warn or COLORS.bad),
		}, QUICK)
		serverLabel.Text = string.format("Players   %d / %d", #playersService:GetPlayers(), playersService.MaxPlayers)
		pingLabel.Text = string.format("Ping   %d ms", math.floor(getPing() + 0.5))
	end)

	addSwitch(profile, "Spin Preview", "Slowly rotate your character", "spinModel")

	-- Quick toggles: one tap per combat feature.
	local quick = addSection(homePage, "Quick Toggles")
	local grid = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(quick),
	}, quick)
	newInstance("UIPadding", {
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, grid)
	newInstance("UIGridLayout", {
		CellSize = UDim2.new(0.5, -3, 0, 28),
		CellPadding = UDim2.fromOffset(6, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, grid)

	local titles = {}
	for index, bind in ipairs(TOGGLE_BINDS) do
		table.insert(titles, bind.title:lower())

		local chip = newInstance("TextButton", {
			Text = bind.title,
			Font = Enum.Font.GothamMedium,
			TextSize = 11,
			AutoButtonColor = false,
			BackgroundColor3 = COLORS.off,
			TextColor3 = COLORS.dim,
			LayoutOrder = index,
		}, grid)
		corner(chip, 7)

		local function restColor()
			return Settings[bind.setting] == true and COLORS.accent or COLORS.off
		end

		local lastOn = nil
		local function paint()
			local on = Settings[bind.setting] == true
			if on == lastOn then
				return
			end

			lastOn = on
			tween(chip, { BackgroundColor3 = restColor(), TextColor3 = on and COLORS.ink or COLORS.dim }, QUICK)
		end

		paint()
		hover(chip, restColor, 0.1)
		table.insert(UI.homeUpdaters, paint)
		connect(chip.MouseButton1Click, function()
			Settings[bind.setting] = not Settings[bind.setting]
			local refresh = uiRefreshers[bind.setting]
			if refresh then
				refresh(true)
			end

			paint()
			notify(bind.title .. (Settings[bind.setting] and " enabled" or " disabled"), Settings[bind.setting] and "good" or "dim")
		end)
	end
	table.insert(UI.sectionOf[quick].rows, { row = grid, text = "quick toggles " .. table.concat(titles, " ") })
	addAction(quick, "Disable All", "Turn every combat feature off", "Disable", Ren.disableAll)

	-- Session stats, fed by counters in the combat code.
	local session = addSection(homePage, "Session")
	local stats = Ren.stats
	addInfo(session, "Time", function()
		return formatTime(os.clock() - stats.startedAt)
	end)
	addInfo(session, "Blocks pressed", function()
		return tostring(stats.blocks)
	end)
	addInfo(session, "M1s sent", function()
		return tostring(stats.m1s)
	end)
	addInfo(session, "Punishes sent", function()
		return tostring(stats.punishes)
	end)
	addInfo(session, "Dash stops", function()
		return tostring(stats.stops)
	end)
	addInfo(session, "Dash cancels", function()
		return tostring(stats.cancels)
	end)
	addInfo(session, "Hits taken", function()
		return string.format("%d  (%d dmg)", stats.hits, math.floor(stats.damage + 0.5))
	end)
	addAction(session, "Reset Stats", "Zero every counter and the timer", "Reset", function()
		stats.startedAt = os.clock()
		stats.blocks, stats.m1s, stats.punishes, stats.cancels, stats.stops, stats.hits, stats.damage = 0, 0, 0, 0, 0, 0, 0
		notify("Session stats reset", "dim")
	end, true)

	-- Favorites: any setting pinned with the diamond next to its title.
	local favorites = addSection(homePage, "Favorites")
	UI.refreshFavorites = function()
		UI.favApplied = Settings.favorites
		for _, child in ipairs(favorites:GetChildren()) do
			if child:IsA("GuiObject") and child.LayoutOrder > 1 then
				child:Destroy()
			end
		end
		orders[favorites] = 1

		local added = false
		for key in Settings.favorites:gmatch("[^,]+") do
			local maker = UI.makers[key]
			if maker then
				maker(favorites)
				added = true
			end
		end

		if not added then
			createRow(favorites, "Nothing pinned yet", "Click the diamond next to any setting to pin it here")
		end

		refreshSection(UI.sectionOf[favorites])
	end
	UI.refreshFavorites()

	connect(localPlayer.CharacterAdded, function()
		task.delay(1.5, Ren.refreshPreview)
	end)

	UI.homeReady = true
	Ren.refreshPreview()
end

---Build the whole Ren window.
function Ren.buildGui()
	setThemeColors(Settings.uiTheme)

	gui = newInstance("ScreenGui", {
		Name = "Ren",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 50,
	})
	gui.Parent = (gethui and gethui()) or coreGuiService
	holder = newInstance("Folder", { Name = "Holder" }, gui)

	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local width = math.clamp(viewport.X - 24, 320, 600)
	local height = math.clamp(viewport.Y - 60, 260, 420)
	local sideWidth = width >= 480 and 118 or 84

	window = newInstance("Frame", {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width, height),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = true,
	}, gui)
	corner(window, 12)
	outline(window, 0.7)
	UI.scale = newInstance("UIScale", { Scale = Settings.uiScale }, window)
	UI.lastScale = Settings.uiScale
	UI.defaultSize = UDim2.fromOffset(width, height)
	UI.open = true

	-- Soft drop shadow from three stacked layers.
	for layer = 1, 3 do
		local pad = layer * 5
		corner(newInstance("Frame", {
			Position = UDim2.fromOffset(-pad, 6 - pad),
			Size = UDim2.new(1, pad * 2, 1, pad * 2),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.84 + layer * 0.03,
			BorderSizePixel = 0,
			ZIndex = -1,
		}, window), 12 + pad)
	end

	-- Glass backdrop: a slow gradient with orbs and particles drifting behind everything.
	backdrop = newInstance("Frame", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = Settings.uiTransparency,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 0,
	}, window)
	corner(backdrop, 12)
	backdropGradient = newInstance("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(10, 14, 26)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(14, 44, 52)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(30, 18, 54)),
		}),
	}, backdrop)
	backdropFx = newInstance("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 0,
	}, backdrop)

	local orbColors = { COLORS.accent, Color3.fromRGB(150, 110, 255), Color3.fromRGB(80, 160, 255) }
	for index, color in ipairs(orbColors) do
		local orb = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(190 + index * 30, 190 + index * 30),
			BackgroundColor3 = color,
			BackgroundTransparency = 0.9,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, backdropFx)
		corner(orb, 200)
		if index == 1 then
			themeBind(orb, "BackgroundColor3")
		end
		table.insert(blobs, { frame = orb, speed = 0.18 + index * 0.07, phase = index * 2.1 })
	end

	for _ = 1, 22 do
		local size = math.random(2, 4)
		local dot = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = COLORS.accent,
			BackgroundTransparency = 0.55 + math.random() * 0.35,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, backdropFx)
		corner(dot, 4)
		themeBind(dot, "BackgroundColor3")
		table.insert(particles, {
			frame = dot,
			x = math.random(),
			y = math.random(),
			speed = 0.02 + math.random() * 0.05,
			phase = math.random() * 6,
		})
	end

	-- Title bar doubles as the drag handle; double click recenters.
	local titleBar = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundTransparency = 1,
		Active = true,
	}, window)
	themeBind(newInstance("TextLabel", {
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "REN",
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBlack,
		TextSize = 18,
	}, titleBar), "TextColor3")
	newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -48, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "The Strongest Battlegrounds",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.Gotham,
		TextSize = 11,
	}, titleBar)

	-- Accent line that fades out at both ends.
	local divider = newInstance("Frame", {
		Position = UDim2.fromOffset(8, 38),
		Size = UDim2.new(1, -16, 0, 1),
		BorderSizePixel = 0,
	}, window)
	themeBind(divider, "BackgroundColor3")
	newInstance("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.35),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, divider)

	local closeButton = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = COLORS.off,
		Text = "–",
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		AutoButtonColor = false,
	}, titleBar)
	corner(closeButton, 6)
	hover(closeButton, function()
		return COLORS.off
	end)
	connect(closeButton.MouseButton1Click, Ren.toggleWindow)

	local dragStart, windowStart = nil, nil
	local resizeStart, resizeSize, resizePosition = nil, nil, nil
	local lastTitleClick = 0
	connect(titleBar.InputBegan, function(input)
		if not isPointer(input) then
			return
		end

		local now = os.clock()
		if now - lastTitleClick < 0.3 then
			lastTitleClick = 0
			dragStart = nil
			tween(window, { Position = UDim2.fromScale(0.5, 0.5) }, SMOOTH)
			return
		end

		lastTitleClick = now
		dragStart = input.Position
		windowStart = window.Position
	end)

	-- Grip in the bottom right corner resizes the window.
	local grip = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -2, 1, -2),
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 5,
	}, window)
	for _, spot in ipairs({ { 12, 12 }, { 8, 12 }, { 12, 8 } }) do
		corner(newInstance("Frame", {
			Position = UDim2.fromOffset(spot[1], spot[2]),
			Size = UDim2.fromOffset(3, 3),
			BackgroundColor3 = COLORS.dim,
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, grip), 2)
	end
	connect(grip.InputBegan, function(input)
		if isPointer(input) then
			resizeStart = input.Position
			resizeSize = Vector2.new(window.Size.X.Offset, window.Size.Y.Offset)
			resizePosition = window.Position
		end
	end)

	connect(userInputService.InputChanged, function(input)
		if not isPointerMove(input) then
			return
		end

		if dragStart then
			local moved = input.Position - dragStart
			window.Position = UDim2.new(windowStart.X.Scale, windowStart.X.Offset + moved.X, windowStart.Y.Scale, windowStart.Y.Offset + moved.Y)
		end

		if resizeStart then
			local scale = math.max(UI.scale.Scale, 0.1)
			local moved = input.Position - resizeStart
			local newWidth = math.clamp(resizeSize.X + moved.X / scale, 380, 900)
			local newHeight = math.clamp(resizeSize.Y + moved.Y / scale, 280, 700)
			window.Size = UDim2.fromOffset(newWidth, newHeight)

			-- The window is centered on its anchor, so shift it to keep the top left fixed.
			local shiftX = (newWidth - resizeSize.X) * scale / 2
			local shiftY = (newHeight - resizeSize.Y) * scale / 2
			window.Position = UDim2.new(resizePosition.X.Scale, resizePosition.X.Offset + shiftX, resizePosition.Y.Scale, resizePosition.Y.Offset + shiftY)
		end

		if activeDrag then
			activeDrag(input.Position.X)
		end
	end)
	connect(userInputService.InputEnded, function(input)
		if isPointer(input) then
			dragStart = nil
			resizeStart = nil
			activeDrag = nil
		end
	end)

	local sidebar = newInstance("Frame", {
		Position = UDim2.fromOffset(8, 46),
		Size = UDim2.new(0, sideWidth, 1, -54),
		BackgroundColor3 = COLORS.side,
		BorderSizePixel = 0,
	}, window)
	corner(sidebar, 10)
	sidebarFrame = sidebar
	newInstance("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, sidebar)
	newInstance("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 5),
	}, sidebar)

	-- Search bar above the pages.
	local searchFrame = newInstance("Frame", {
		Position = UDim2.fromOffset(sideWidth + 16, 46),
		Size = UDim2.new(1, -(sideWidth + 24), 0, 26),
		BackgroundColor3 = COLORS.card,
		BorderSizePixel = 0,
	}, window)
	corner(searchFrame, 8)
	outline(searchFrame, 0.9)
	table.insert(glass, searchFrame)
	UI.searchBox = newInstance("TextBox", {
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -36, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		PlaceholderText = "Search settings   Ctrl+K",
		PlaceholderColor3 = COLORS.dim,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		Font = Enum.Font.Gotham,
		TextSize = 12,
	}, searchFrame)
	local clearButton = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		Text = "×",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		AutoButtonColor = false,
	}, searchFrame)
	connect(clearButton.MouseButton1Click, function()
		UI.searchBox.Text = ""
	end)
	connect(UI.searchBox:GetPropertyChangedSignal("Text"), function()
		UI.query = UI.searchBox.Text:lower():match("^%s*(.-)%s*$")
		refreshSearch()
	end)

	local content = newInstance("Frame", {
		Position = UDim2.fromOffset(sideWidth + 16, 78),
		Size = UDim2.new(1, -(sideWidth + 24), 1, -86),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	}, window)
	UI.emptyLabel = newInstance("TextLabel", {
		Size = UDim2.fromScale(1, 0.4),
		BackgroundTransparency = 1,
		Text = "No settings match your search",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		Visible = false,
	}, content)

	-- Combat.
	local combat = addPage("Combat", 1, content, sidebar)

	local block = addSection(combat, "Auto Block")
	addSwitch(block, "Auto Block", "Hold F when an attack starts", "autoBlock")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyAutoBlock")
	addSwitch(block, "Lock Target", "Turn at the attacker while blocking, off leaves your aim alone", "blockFace")
	addSlider(block, "Auto Block Rate", "100% blocks everything on time, lower misses more", "blockRate", 0, 100, 5, "%")
	addAction(block, "Whitelist", "Skip friends and chosen players", "Open", function()
		selectTab("Whitelist")
	end)

	block = addSection(combat, "Front Dash Block")
	addSwitch(block, "Front Dash Block", "Block bullet dashes aimed at you, M1 as they land", "frontBlock")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyFrontBlock")
	addSlider(block, "Front Dash Block Rate", "100% never misses a dash, lower misses more", "frontRate", 0, 100, 5, "%")
	addAction(block, "Learn Front Dash", "Then front dash yourself", "Learn", function()
		learning = "front"
		log("learning front dash: front dash now")
		notify("Learning front dash: front dash now")
	end)
	addInfo(block, "Learned", function()
		return learning == "front" and "waiting..." or (countLearned("front") .. " ids")
	end)

	block = addSection(combat, "Consec Block")
	addSwitch(block, "Consec Block", "Hold F during consecutive punches", "consecBlock")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyConsecBlock")
	addSlider(block, "Consec Block Rate", "100% reacts to every barrage, lower misses more", "consecChance", 0, 100, 5, "%")
	addAction(block, "Learn Consec", "Then use your own consec", "Learn", function()
		learning = "barrage"
		log("learning consec: use your consecutive punches now")
		notify("Learning consec: use your consecutive punches now")
	end)
	addInfo(block, "Learned", function()
		return learning == "barrage" and "waiting..." or (countLearned("barrage") .. " ids")
	end)

	block = addSection(combat, "Punish")
	addSwitch(block, "Punish Blocked M1", "Send a timed M1 back after blocking an M1", "punishBlock")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyPunishBlock")
	addSwitch(block, "Punish Consec", "Wait for a consec to end, then send a timed M1", "punishConsec")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyPunishConsec")
	addSlider(block, "Punish Rate", "100% punishes every time, lower misses more", "punishRate", 0, 100, 5, "%")
	addAction(block, "Learn M1 String", "Then swing for 5 seconds", "Learn", function()
		learning = "m1"
		log("learning M1 string: swing now")
		notify("Learning M1 string: swing now")
		task.delay(5, function()
			if learning == "m1" then
				learning = nil
				log("M1 learning finished")
			end
		end)
	end)
	addInfo(block, "Learned M1", function()
		return learning == "m1" and "swing now..." or (countLearned("m1") .. " ids")
	end)

	local evade = addSection(combat, "Auto Evasive")
	addSwitch(evade, "Enabled", "Spams dash to cancel ragdoll", "autoEvasive")
	addSwitch(evade, "Uppercut Escape M1", "Dash out of a Saitama uppercut, then M1 the enemy", "uppercutMacro")
	addKeybind(evade, "Toggle Key", "Backspace clears it", "keyEvasive")
	addSlider(evade, "Auto Evasive Rate", "100% dashes out of every ragdoll, lower misses more", "evasiveChance", 0, 100, 5, "%")

	local shove = addSection(combat, "Shove Auto M1")
	addSwitch(shove, "Enabled", "M1 when a shove is seen", "shoveM1")
	addKeybind(shove, "Toggle Key", "Backspace clears it", "keyShoveM1")
	addSwitch(shove, "Also Block", "Block shoves too", "blockShove")
	addSlider(shove, "Shove M1 Rate", "100% punishes every shove, lower misses more", "shoveRate", 0, 100, 5, "%")
	addAction(shove, "Learn Move", "Then use your own shove", "Learn", function()
		learning = "shove"
		log("learning shove: use your shove now")
		notify("Learning shove: use your shove now")
	end)
	addInfo(shove, "Learned", function()
		return learning == "shove" and "waiting..." or (countLearned("shove") .. " ids")
	end)

	-- Dashes.
	local dashPage = addPage("Dashes", 2, content, sidebar)

	local input = addSection(dashPage, "M1 Input")
	addCycle(input, "M1 Method", "How M1s are sent", "m1Method", { "Remote+Mobile", "Remote", "Signal", "Button" })
	addAction(input, "Test M1", "Send one M1", "Test", function()
		clickM1("test")
	end)
	addSwitch(input, "Lag Compensation", "Send inputs early by ping, jitter and one frame", "lagComp")

	local side = addSection(dashPage, "Side Dash")
	addSwitch(side, "Auto M1", "M1 on a side dash", "catchEnabled")
	addKeybind(side, "Toggle Key", "Backspace clears it", "keySideDashM1")
	addSwitch(side, "Lock Target", "Turn at them for catch, punish and shove M1s, off leaves your aim alone", "catchFace")
	addSlider(side, "Auto M1 Catch Rate", "100% catches every side dash on time, lower misses more", "catchRate", 0, 100, 5, "%")
	addSwitch(side, "Predict And Block", "Block side dashes that will reach you", "dashPredict")
	addSwitch(side, "Visualizer", "Rings and timing line", "catchVisual")

	local boost = addSection(dashPage, "Side Dash Boost")
	addSwitch(boost, "Boost", "Longer side dash", "sideBoost")
	addKeybind(boost, "Toggle Key", "Backspace clears it", "keySideBoost")

	local stop = addSection(dashPage, "Dash Cancel")
	addSwitch(stop, "Dash Cancel", "Shows a button on screen that stops your dash when pressed", "dashStop")
	addKeybind(stop, "Toggle Key", "Backspace clears it", "keyDashStopToggle")
	addKeybind(stop, "Stop Key", "A keyboard key that stops your dash too", "keyDashStop")
	addSlider(stop, "Brake Time", "How long your speed is held at zero", "dashStopHold", 0, 0.4, 0.01, "s")
	addSwitch(stop, "Stop Dash Animation", "Also ends the dash animation so you can act right away", "dashStopAnim")
	addSlider(stop, "Button Size", "Drag the button while this menu is open to move it", "dashStopSize", 48, 120, 2, "px")
	addAction(stop, "Reset Button", "Put the button back in its default spot", "Reset", function()
		Settings.dashStopX = UI.defaults.dashStopX
		Settings.dashStopY = UI.defaults.dashStopY
		notify("Dash cancel button reset", "dim")
	end)

	local back = addSection(dashPage, "Backdash Cancel M1")
	addSwitch(back, "Enabled", "Perfectly timed M1 when someone backdash cancels", "bdcCatch")
	addKeybind(back, "Toggle Key", "Backspace clears it", "keyBackdashM1")
	addSlider(back, "Backdash Cancel M1 Rate", "100% punishes every cancel on time, lower misses more", "bdcRate", 0, 100, 5, "%")
	addAction(back, "Learn Backdash", "Then backdash yourself", "Learn", function()
		learning = "back"
		log("learning backdash: backdash now")
		notify("Learning backdash: backdash now")
	end)
	addInfo(back, "Learned", function()
		return learning == "back" and "waiting..." or (countLearned("back") .. " ids")
	end)

	local counters = addSection(dashPage, "Counters")
	addSwitch(counters, "Counter Bait", "No M1 into a counter", "counterBait")
	addSwitch(counters, "Counter Punish", "M1 when a counter ends", "counterPunish")

	buildSecondaryPages(content, sidebar)
	buildHomePage(content, sidebar)

	-- Small round button that brings the window back, mostly for touch.
	launcher = newInstance("TextButton", {
		Position = UDim2.fromOffset(12, 64),
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = COLORS.bg,
		Text = "R",
		Font = Enum.Font.GothamBlack,
		TextSize = 16,
		AutoButtonColor = false,
	}, gui)
	themeBind(launcher, "TextColor3")
	corner(launcher, 17)
	outline(launcher, 0.4)
	hover(launcher, function()
		return COLORS.bg
	end, 0.08)
	connect(launcher.MouseButton1Click, Ren.toggleWindow)

	Ren.buildDashButton()

	-- Toast stack in the bottom right corner.
	UI.toastHolder = newInstance("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, -16),
		Size = UDim2.fromOffset(240, 220),
		BackgroundTransparency = 1,
	}, gui)
	newInstance("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
	}, UI.toastHolder)

	-- Status HUD: fps, ping and the features that are currently on.
	UI.hud = newInstance("Frame", {
		Position = UDim2.fromOffset(54, 64),
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, gui)
	corner(UI.hud, 8)
	outline(UI.hud, 0.6)
	newInstance("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, UI.hud)
	newInstance("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
	}, UI.hud)
	UI.hudHeader = newInstance("TextLabel", {
		Size = UDim2.fromOffset(0, 16),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		RichText = true,
		Text = "REN",
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		LayoutOrder = 0,
	}, UI.hud)
	for index in ipairs(TOGGLE_BINDS) do
		UI.hudLines[index] = newInstance("TextLabel", {
			Size = UDim2.fromOffset(0, 14),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			RichText = true,
			Text = "",
			TextColor3 = COLORS.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
			Font = Enum.Font.Gotham,
			TextSize = 11,
			Visible = false,
			LayoutOrder = index,
		}, UI.hud)
	end

	selectTab("Home", true)
	for name, button in pairs(tabButtons) do
		connect(button.MouseButton1Click, function()
			selectTab(name)
		end)
	end
end

---Per frame steps in the order they must run.
local STEPS = {
	"updateLag",
	"scanOwn",
	"scanEnemies",
	"updateThreats",
	"watchBackMotion",
	"watchFrontMotion",
	"updateDashes",
	"updateEvasive",
	"updateUppercutMacro",
	"updateBlockController",
	"resyncBlock",
	"updateCounterBait",
	"updateLockFrame",
	"updateEsp",
	"updateBackground",
	"updateHud",
	"updateAutosave",
	"updateInfo",
}
local stepErrors = {}

---Initialize the script.
function Ren.init()
	Ren.autoLoad()
	Ren.buildGui()
	Bot.cleanBinds()
	Bot.cleanLearned()

	-- One failing step is logged once and must not stop the steps after it.
	connect(runService.Heartbeat, function(delta)
		for _, name in ipairs(STEPS) do
			local ok, err = pcall(Ren[name], delta)
			if not ok and not stepErrors[name] then
				stepErrors[name] = true
				log(string.format("step %s failed: %s", name, tostring(err)))
				warn(string.format("[Ren] %s failed: %s", name, tostring(err)))
			end
		end
	end)

	Bot.installHook()
	connect(userInputService.InputBegan, Bot.onKey)

	connect(runService.RenderStepped, function()
		local camera = workspace.CurrentCamera
		if Settings.fovEnabled and camera then
			camera.FieldOfView = Settings.fov
		end

		lightingService.GlobalShadows = not Settings.noShadows and originalShadows
	end)

	connect(playersService.PlayerRemoving, removeEsp)

	log("Ren loaded; input remote " .. (getRemote() and "found" or "missing"))
	notify(string.format("Ren loaded  •  %s opens the menu", Settings.keyMenu), "good")
end

---Tear everything down and restore touched state.
function Ren.detach()
	-- Flush pending settings, but never before they were loaded.
	if UI.snapshot then
		UI.saveAccumulator = 3
		pcall(Ren.updateAutosave, 0)
	end

	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)

	for player in pairs(espObjects) do
		removeEsp(player)
	end

	for track in pairs(dashes) do
		untrackDash(track, true)
	end

	for _, entry in pairs(moves) do
		if entry.holding then
			entry.holding = false
			releaseBlock()
		end
	end
	table.clear(moves)
	table.clear(infoRows)

	if blockDown then
		local remote = getRemote()
		if remote then
			remote:FireServer({ Goal = "KeyRelease", Key = BLOCK_KEY })
		end
		blockDown = false
	end

	-- The namecall hook stays installed; silence what it reads.
	shared.RenRecord2 = nil
	shared.RenFilter = nil

	stopLock()
	lightingService.GlobalShadows = originalShadows

	if gui then
		gui:Destroy()
		gui = nil
	end
end

---@param error string
local function onInitializeError(error)
	warn("Ren failed to initialize.")
	warn(error)
	warn(debug.traceback())
	Ren.detach()
end

-- Shared-state singleton.
if shared.Ren then
	shared.Ren.detach()
end
shared.Ren = Ren

xpcall(Ren.init, onInitializeError)

