-- Fruit Hop FH1.0 | Nhặt trái, cất rương, đổi server.
-- Đặt fruit_hop.lua trong workspace của executor để tự nạp lại khi hop.
-- Nếu dùng autoexec, chỉ bật một bản và đặt UseAutoExec = true.
-- Không cất được thì giữ trái và dừng hop, kể cả trái trùng giá thấp.
-- Telegram không bắt buộc. Không chia sẻ bản đã điền token.

-- ============================================================================
-- 1. CAI DAT (CHI CAN CHINH TRONG KHU NAY)
-- ============================================================================
local SCRIPT_VERSION = "FH1.0"
local CONFIG = {
	TelegramBotToken = "DIEN_BOT_TOKEN_VAO_DAY", -- Vi du: "123456789:AAH..."
	TelegramChatID   = "DIEN_CHAT_ID_VAO_DAY",   -- Vi du: "987654321"

	TweenSpeed          = 190,                   -- Toc do bay mac dinh tu sv.lua (kep trong 150..200)
	UsePortalC          = true,  -- Chỉ dùng khi đi nhặt trái.
	PortalMinDistance   = 1500,
	PortalTimeout       = 5,
	UseSea3Portals      = true,                  -- Sea 3: check cong da mo chua va di qua cong cho nhanh

	UseFruitFeed        = true,                  -- Uu tien bao cao AllFruits; false = hop nhu PC1.6
	FruitReportMaxAge   = 90,                    -- Bo qua tin cu hon 90 giay
	PreferLowPlayers    = false,                 -- false = hop ngau nhien (uu tien MinPlayers..MaxPlayers), true = uu tien it nguoi
	MinPlayers          = 2,                     -- Bo qua server qua vang (1/12) khi con server khac
	MaxPlayers          = 10,                    -- Bo qua server gan day (11/12) khi con server khac
	NotifyOnNoFruit     = false,                 -- true = server khong co trai van nhan Telegram
	FruitScanWait       = 2.5,                   -- Cho giay sau khi load map de trai stream vao
	HopRetryDelay       = 3.0,                   -- Cho giua cac lan thu lay danh sach server
	VisitedExpireSec    = 1800,                  -- Quen server da vao sau 30 phut (1800 giay)

	ShowUI                    = true,                  -- Hien bang trang thai tren man hinh
	DataFolder                = "FruitHop",
	UseAutoExec               = false, -- Chi bat neu executor da tu chay file sau moi lan hop
	ScriptFileName            = "fruit_hop.lua",
	RemoteUrl                 = "https://raw.githubusercontent.com/ctquang/fruit-raid-hop/main/fruit_hop.lua", -- FH1.0 tren GitHub, tu nap lai khi hop.
}

local env = (type(getgenv) == "function" and getgenv()) or _G
if type(env.FRUIT_CFG) == "table" then
	for k, v in pairs(env.FRUIT_CFG) do
		if k ~= "ScriptFileName" and k ~= "RemoteUrl" and CONFIG[k] ~= nil and type(v) == type(CONFIG[k]) then
			CONFIG[k] = v
		end
	end
end

-- ============================================================================
-- 2. KIEM TRA PLACE & CHONG CHAY TRUNG
-- ============================================================================
local SUPPORTED_PLACES = {
	[2753915549]      = 1, -- Sea 1
	[85211729168715]  = 1,
	[4442272183]      = 2, -- Sea 2
	[79091703265657]  = 2,
	[7449423635]      = 3, -- Sea 3
	[100117331123089] = 3,
}

if not game:IsLoaded() then game.Loaded:Wait() end
local CURRENT_SEA = SUPPORTED_PLACES[game.PlaceId]
if not CURRENT_SEA then
	warn("[FruitHop] Script chi ho tro Sea 1, Sea 2, Sea 3 Blox Fruits.")
	return
end

local runToken = (game.JobId ~= "" and game.JobId) or ("LOCAL_" .. tostring(game.PlaceId))
-- Dùng chung khóa với PC1.10 để không chạy hai bản cùng lúc.
if env.FruitRaidHopRunning == runToken then
	warn("[FruitHop] Script dang chay o server nay roi.")
	return
end
env.FruitRaidHopRunning = runToken

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")
local RunService        = game:GetService("RunService")
local HttpService       = game:GetService("HttpService")
local VirtualUser       = game:GetService("VirtualUser")
local CoreGui           = game:GetService("CoreGui")
local GuiService        = game:GetService("GuiService")
local TeleportService   = game:GetService("TeleportService")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
	task.wait(0.2)
	LocalPlayer = Players.LocalPlayer
end

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local CommF_  = Remotes:WaitForChild("CommF_")

local World2 = CURRENT_SEA == 2
local World3 = CURRENT_SEA == 3

-- Trang thai dieu khien chung (UI + vong lap)
local stopRequested = false
local activeConns   = {}
local stats = {
	stored = 0,
	dup    = 0,
	tgText = "Chưa gửi",
}

local function TrackConn(conn)
	if conn then
		table.insert(activeConns, conn)
	end
	return conn
end

local function CleanupConnections()
	for _, c in ipairs(activeConns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(activeConns)
end

-- ============================================================================
-- 3. UI HIEN THI TRANG THAI (GON, KEO THA DUOC, KHONG DUNG LIB NGOAI)
-- ============================================================================
local UI = {
	Gui       = nil,
	StepLbl   = nil,
	DetailLbl = nil,
	MetaLbl   = nil,
	StatsLbl  = nil,
	LogLbl    = nil,
	Dot       = nil,
	StopBtn   = nil,
	Body      = nil,
	Frame     = nil,
	Logs      = {},
}

local STATE_COLORS = {
	ok   = Color3.fromRGB(70, 210, 120),
	warn = Color3.fromRGB(245, 190, 65),
	err  = Color3.fromRGB(235, 85, 85),
	info = Color3.fromRGB(95, 175, 255),
}

local function NowTag()
	return os.date("%H:%M:%S")
end

local function GetSafeTweenSpeed()
	local speed = tonumber(CONFIG.TweenSpeed) or 190
	return math.clamp(speed, 150, 200)
end

local function ResolveGuiParent()
	if type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then
			return hui
		end
	end
	local okCore = pcall(function()
		return CoreGui:GetChildren()
	end)
	if okCore then
		return CoreGui
	end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local function UpdateUIStats(bagCount)
	if not UI.Gui then
		return
	end
	local jobShort = (game.JobId ~= "" and game.JobId:sub(1, 8)) or "unknown"
	local pCount = #Players:GetPlayers()
	local pMax = Players.MaxPlayers or 12
	UI.MetaLbl.Text = string.format("Server: %s (%d/%d) | Bay: %d | Túi: %d trái", jobShort, pCount, pMax, GetSafeTweenSpeed(), bagCount or 0)
	UI.StatsLbl.Text = string.format("Đã cất: %d | Trùng: %d | TG: %s", stats.stored, stats.dup, stats.tgText)
end

local LOG_FILE = CONFIG.DataFolder .. "/last_log.txt"
local logFileReady = false

local function WriteCrashLog(line)
	if not writefile then
		return
	end
	pcall(function()
		if isfolder and makefolder and not isfolder(CONFIG.DataFolder) then
			makefolder(CONFIG.DataFolder)
		end
		if not logFileReady then
			logFileReady = true
			writefile(LOG_FILE, line .. "\n")
		elseif appendfile then
			appendfile(LOG_FILE, line .. "\n")
		else
			writefile(LOG_FILE, table.concat(UI.Logs, "\n") .. "\n")
		end
	end)
end

local function AddLog(text)
	local line = string.format("[%s] %s", NowTag(), tostring(text))
	print("[FruitHop] " .. line)
	table.insert(UI.Logs, line)
	while #UI.Logs > 4 do
		table.remove(UI.Logs, 1)
	end
	if UI.LogLbl then
		UI.LogLbl.Text = table.concat(UI.Logs, "\n")
	end
	WriteCrashLog(line)
end

local function SetStatus(stepText, detailText, level)
	if UI.StepLbl then
		UI.StepLbl.Text = tostring(stepText or "")
	end
	if UI.DetailLbl then
		UI.DetailLbl.Text = tostring(detailText or "")
	end
	if UI.Dot then
		UI.Dot.BackgroundColor3 = STATE_COLORS[level or "info"] or STATE_COLORS.info
	end
end

local function RequestStop(reason)
	if stopRequested then
		return
	end
	stopRequested = true
	SetStatus("ĐÃ DỪNG", reason or "Người dùng bấm dừng", "err")
	AddLog(reason or "Đã dừng theo yêu cầu")
	if UI.StopBtn then
		UI.StopBtn.Text = "Đã dừng"
		UI.StopBtn.BackgroundColor3 = Color3.fromRGB(90, 90, 100)
	end
end

local function MakeCorner(parent, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 6)
	c.Parent = parent
end

local function MakeLabel(parent, pos, size, textSize, color, font, alignY)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.Font = font or Enum.Font.Gotham
	l.TextSize = textSize or 12
	l.TextColor3 = color or Color3.fromRGB(235, 238, 245)
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = alignY or Enum.TextYAlignment.Center
	l.TextWrapped = true
	l.Text = ""
	l.Parent = parent
	return l
end

local function CreateStatusUI()
	if not CONFIG.ShowUI then
		return
	end
	local ok, err = pcall(function()
		local parent = ResolveGuiParent()
		local old = parent:FindFirstChild("FruitHopUI")
		if old then
			old:Destroy()
		end

		local gui = Instance.new("ScreenGui")
		gui.Name = "FruitHopUI"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		gui.Parent = parent

		local frame = Instance.new("Frame")
		frame.Name = "Main"
		frame.Size = UDim2.new(0, 320, 0, 236)
		frame.Position = UDim2.new(0, 16, 0, 84)
		frame.BackgroundColor3 = Color3.fromRGB(20, 23, 30)
		frame.BackgroundTransparency = 0.08
		frame.BorderSizePixel = 0
		frame.Active = true
		frame.Draggable = true -- Keo tha bang chuot/cham tren hau het executor
		frame.Parent = gui
		MakeCorner(frame, 10)

		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(60, 72, 95)
		stroke.Thickness = 1
		stroke.Parent = frame

		local header = Instance.new("Frame")
		header.Size = UDim2.new(1, 0, 0, 34)
		header.BackgroundColor3 = Color3.fromRGB(29, 34, 46)
		header.BorderSizePixel = 0
		header.Parent = frame
		MakeCorner(header, 10)

		local dot = Instance.new("Frame")
		dot.Size = UDim2.new(0, 10, 0, 10)
		dot.Position = UDim2.new(0, 12, 0.5, -5)
		dot.BackgroundColor3 = STATE_COLORS.info
		dot.BorderSizePixel = 0
		dot.Parent = header
		MakeCorner(dot, 5)

		local title = MakeLabel(header, UDim2.new(0, 28, 0, 0), UDim2.new(0, 88, 1, 0), 13, Color3.fromRGB(255, 255, 255), Enum.Font.GothamBold)
		title.Text = string.format("FH • Sea %d", CURRENT_SEA)
		title.TextWrapped = false

		local badge = MakeLabel(header, UDim2.new(0, 120, 0.5, -10), UDim2.new(0, 98, 0, 20), 11, Color3.fromRGB(155, 224, 255), Enum.Font.GothamBold)
		badge.Name = "Version"
		badge.Text = "Version " .. SCRIPT_VERSION
		badge.TextXAlignment = Enum.TextXAlignment.Center
		badge.TextWrapped = false
		badge.BackgroundColor3 = Color3.fromRGB(32, 65, 86)
		badge.BackgroundTransparency = 0
		MakeCorner(badge, 5)

		local minBtn = Instance.new("TextButton")
		minBtn.Size = UDim2.new(0, 26, 0, 22)
		minBtn.Position = UDim2.new(1, -94, 0.5, -11)
		minBtn.BackgroundColor3 = Color3.fromRGB(48, 56, 74)
		minBtn.TextColor3 = Color3.fromRGB(235, 238, 245)
		minBtn.Font = Enum.Font.GothamBold
		minBtn.TextSize = 14
		minBtn.Text = "–"
		minBtn.BorderSizePixel = 0
		minBtn.Parent = header
		MakeCorner(minBtn, 5)

		local stopBtn = Instance.new("TextButton")
		stopBtn.Size = UDim2.new(0, 56, 0, 22)
		stopBtn.Position = UDim2.new(1, -64, 0.5, -11)
		stopBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 65)
		stopBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		stopBtn.Font = Enum.Font.GothamBold
		stopBtn.TextSize = 11
		stopBtn.Text = "Dừng"
		stopBtn.BorderSizePixel = 0
		stopBtn.Parent = header
		MakeCorner(stopBtn, 5)

		local body = Instance.new("Frame")
		body.Position = UDim2.new(0, 10, 0, 40)
		body.Size = UDim2.new(1, -20, 1, -48)
		body.BackgroundTransparency = 1
		body.Parent = frame

		local stepLbl   = MakeLabel(body, UDim2.new(0, 0, 0, 0),  UDim2.new(1, 0, 0, 20), 13, Color3.fromRGB(130, 205, 255), Enum.Font.GothamBold)
		local detailLbl = MakeLabel(body, UDim2.new(0, 0, 0, 22), UDim2.new(1, 0, 0, 34), 12, Color3.fromRGB(235, 238, 245), Enum.Font.Gotham, Enum.TextYAlignment.Top)
		local metaLbl   = MakeLabel(body, UDim2.new(0, 0, 0, 60), UDim2.new(1, 0, 0, 18), 11, Color3.fromRGB(180, 190, 210), Enum.Font.GothamMedium)
		local statsLbl  = MakeLabel(body, UDim2.new(0, 0, 0, 79), UDim2.new(1, 0, 0, 18), 11, Color3.fromRGB(180, 220, 190), Enum.Font.GothamMedium)

		local logBox = Instance.new("Frame")
		logBox.Position = UDim2.new(0, 0, 0, 103)
		logBox.Size = UDim2.new(1, 0, 1, -103)
		logBox.BackgroundColor3 = Color3.fromRGB(13, 15, 20)
		logBox.BorderSizePixel = 0
		logBox.Parent = body
		MakeCorner(logBox, 6)

		local logLbl = MakeLabel(logBox, UDim2.new(0, 7, 0, 5), UDim2.new(1, -14, 1, -10), 10, Color3.fromRGB(195, 203, 218), Enum.Font.Code, Enum.TextYAlignment.Top)

		local collapsed = false
		minBtn.MouseButton1Click:Connect(function()
			collapsed = not collapsed
			body.Visible = not collapsed
			frame.Size = collapsed and UDim2.new(0, 320, 0, 34) or UDim2.new(0, 320, 0, 236)
			minBtn.Text = collapsed and "+" or "–"
		end)

		stopBtn.MouseButton1Click:Connect(function()
			RequestStop("Đã bấm nút Dừng trên UI")
		end)

		UI.Gui       = gui
		UI.Frame     = frame
		UI.Body      = body
		UI.Dot       = dot
		UI.StepLbl   = stepLbl
		UI.DetailLbl = detailLbl
		UI.MetaLbl   = metaLbl
		UI.StatsLbl  = statsLbl
		UI.LogLbl    = logLbl
		UI.StopBtn   = stopBtn
	end)
	if not ok then
		warn("[FruitHop] Khong tao duoc UI:", err)
	end
end

CreateStatusUI()
SetStatus("Khởi động", "Đang chuẩn bị vào server...", "info")
AddLog("Fruit Hop | Version " .. SCRIPT_VERSION)

-- ============================================================================
-- 4. HTTP REQUEST + TELEGRAM + LUU LICH SU SERVER
-- ============================================================================
local httpRequest = request
	or http_request
	or (syn and syn.request)
	or (fluxus and fluxus.request)
	or (http and http.request)

local function FormatBeli(amount)
	if type(amount) ~= "number" then
		return "Chưa rõ"
	end
	local str = tostring(math.floor(amount))
	local formatted = str:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return formatted .. " Beli"
end

local function SendTelegram(message)
	local token  = tostring(CONFIG.TelegramBotToken or "")
	local chatId = tostring(CONFIG.TelegramChatID or "")

	if token == "" or token:find("DIEN_") or chatId == "" or chatId:find("DIEN_") then
		stats.tgText = "Chưa điền Token"
		warn("[Telegram] Chua dien BotToken/ChatID. Noi dung:", message)
		return false, "MISSING_TOKEN"
	end
	if not httpRequest then
		stats.tgText = "Không hỗ trợ HTTP"
		warn("[Telegram] Executor khong ho tro ham request(). Noi dung:", message)
		return false, "NO_REQUEST"
	end

	-- Khong bao gio log token ra UI hoac console
	local url = ("https://api.telegram.org/bot%s/sendMessage"):format(token)
	local ok, res = pcall(function()
		return httpRequest({
			Url = url,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode({
				chat_id = chatId,
				text = tostring(message),
			}),
		})
	end)

	if not ok then
		stats.tgText = "Lỗi gửi"
		warn("[Telegram] Loi ket noi khi gui Telegram")
		return false, "REQUEST_ERROR"
	end
	if type(res) == "table" and res.StatusCode and res.StatusCode ~= 200 then
		stats.tgText = "HTTP " .. tostring(res.StatusCode)
		warn("[Telegram] HTTP", res.StatusCode)
		return false, stats.tgText
	end
	stats.tgText = "OK " .. NowTag()
	return true, "OK"
end

local VISITED_FILE = CONFIG.DataFolder .. "/visited_servers.json"

local function EnsureDataFolder()
	if isfolder and makefolder and not isfolder(CONFIG.DataFolder) then
		pcall(makefolder, CONFIG.DataFolder)
	end
end

local function LoadVisitedServers()
	local map = {}
	if not (isfile and readfile and isfile(VISITED_FILE)) then
		return map
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(readfile(VISITED_FILE))
	end)
	if ok and type(decoded) == "table" then
		local now = os.time()
		for jobId, ts in pairs(decoded) do
			if type(jobId) == "string" and type(ts) == "number" and (now - ts) < CONFIG.VisitedExpireSec then
				map[jobId] = ts
			end
		end
	end
	return map
end

local function MarkServerVisited(jobId)
	if not jobId or jobId == "" then
		return
	end
	local map = LoadVisitedServers()
	map[jobId] = os.time()
	if writefile then
		EnsureDataFolder()
		pcall(writefile, VISITED_FILE, HttpService:JSONEncode(map))
	end
end

-- ============================================================================
-- 5. CHON PHE HAI QUAN & CHONG KICK AFK
-- ============================================================================
local function GetStartupWaitReason()
	local char = LocalPlayer.Character
	if not char then
		return "Chưa có nhân vật. Kiểm tra màn hình chọn phe."
	end
	if not char:FindFirstChild("HumanoidRootPart") or not char:FindFirstChildOfClass("Humanoid") then
		return "Nhân vật đang tải (thiếu Humanoid hoặc HumanoidRootPart)."
	end

	local hasData = LocalPlayer:FindFirstChild("Data") ~= nil
	local hasMap = workspace:FindFirstChild("Map") ~= nil
	if not hasData and not hasMap then
		return "Nhân vật đã tải, đang thiếu Data và Map."
	end
	if not hasData then
		return "Nhân vật đã tải, đang thiếu Data."
	end
	if not hasMap then
		return "Nhân vật đã tải, đang thiếu Map."
	end
	return nil
end

local function IsMarine()
	local team = LocalPlayer.Team
	if not team then return false end
	local name = team.Name:lower():gsub("%s+", ""):gsub("Ả","ả"):gsub("Â","â")
	return name == "marines" or name == "marine" or name == "hảiquân"
end

local function JoinTeam()
	local deadline = tick() + 45
	local reason = "Chờ game xác nhận phe Hải Quân."
	local pending, attempts, retryAt = false, 0, 0
	SetStatus("1/5 Hải Quân", reason, "info")
	while tick() < deadline and not stopRequested do
		if IsMarine() then
			local waiting = GetStartupWaitReason()
			if not waiting then
				AddLog("Đã vào Hải Quân, nhân vật và bản đồ sẵn sàng")
				return true
			end
			reason = waiting
			SetStatus("1/5 Hải Quân", reason, "info")
		elseif not pending and attempts < 3 and tick() >= retryAt then
			pending = true
			attempts += 1
			AddLog("Chọn Hải Quân | lần " .. attempts)
			task.spawn(function()
				if stopRequested or tick() >= deadline or IsMarine() then
					pending = false
					return
				end
				local ok, result = pcall(function()
					return CommF_:InvokeServer("SetTeam", "Marines")
				end)
				pending = false
				retryAt = tick() + 3
				if stopRequested or tick() >= deadline or IsMarine() then return end
				if not ok or result == false then
					reason = "Game chưa nhận lệnh chọn Hải Quân."
					SetStatus("1/5 Hải Quân", reason, "warn")
				end
			end)
		end
		task.wait(0.25)
	end
	return false, reason
end

TrackConn(LocalPlayer.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:Button2Down(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
		task.wait(1)
		VirtualUser:Button2Up(Vector2.new(0, 0), workspace.CurrentCamera.CFrame)
	end)
end))

-- ============================================================================
-- 6. DI CHUYỂN TỚI TRÁI
-- ============================================================================
local TpGhost = workspace:FindFirstChild("_FruitHopTpGhost")
if not TpGhost then
	TpGhost = Instance.new("Part")
	TpGhost.Name = "_FruitHopTpGhost"
	TpGhost.Size = Vector3.new(1, 1, 1)
	TpGhost.Anchored = true
	TpGhost.CanCollide = false
	TpGhost.CanTouch = false
	TpGhost.Transparency = 1
	TpGhost.Parent = workspace
end

local currentTween = nil
local isTweening   = false
local noclipParts  = {}
local charConns    = {}

local function BindCharacterNoClip(char)
	for _, c in ipairs(charConns) do
		c:Disconnect()
	end
	table.clear(charConns)
	table.clear(noclipParts)

	local function track(inst)
		if inst:IsA("BasePart") then
			noclipParts[inst] = inst.CanCollide
		end
	end
	table.insert(charConns, char.DescendantAdded:Connect(track))
	table.insert(charConns, char.DescendantRemoving:Connect(function(inst)
		noclipParts[inst] = nil
	end))
	for _, d in ipairs(char:GetDescendants()) do
		track(d)
	end
end

TrackConn(LocalPlayer.CharacterAdded:Connect(BindCharacterNoClip))
if LocalPlayer.Character then
	BindCharacterNoClip(LocalPlayer.Character)
end

TrackConn(RunService.Stepped:Connect(function()
	if not isTweening then
		return
	end
	for part in pairs(noclipParts) do
		if part.Parent and part.CanCollide then
			part.CanCollide = false
		end
	end
end))

TrackConn(RunService.Heartbeat:Connect(function()
	local char = LocalPlayer.Character
	local hrp  = char and char:FindFirstChild("HumanoidRootPart")
	local hum  = char and char:FindFirstChildOfClass("Humanoid")
	if not (hrp and hum and hum.Health > 0) then
		return
	end

	if isTweening then
		local bc = hrp:FindFirstChild("FruitHopBodyClip")
		if not bc then
			bc = Instance.new("BodyVelocity")
			bc.Name = "FruitHopBodyClip"
			bc.Velocity = Vector3.zero
			bc.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
			bc.Parent = hrp
		end
		hrp.CFrame = CFrame.new(TpGhost.Position) * hrp.CFrame.Rotation
		hrp.AssemblyLinearVelocity = Vector3.zero
	else
		local bc = hrp:FindFirstChild("FruitHopBodyClip")
		if bc then
			bc:Destroy()
		end
	end
end))

local function StopTween()
	isTweening = false
	if currentTween then
		pcall(function()
			currentTween:Cancel()
		end)
		currentTween = nil
	end
	for part, orig in pairs(noclipParts) do
		if part.Parent then part.CanCollide = orig end
	end
end

local function IsCharacterAlive()
	local char = LocalPlayer.Character
	local hrp  = char and char:FindFirstChild("HumanoidRootPart")
	local hum  = char and char:FindFirstChildOfClass("Humanoid")
	return (char ~= nil and hrp ~= nil and hum ~= nil and hum.Health > 0), char, hrp, hum
end

local function HandleSubmergedTransition(targetPos, hrp)
	if not World3 then
		return false
	end
	if targetPos.Y < -1000 and hrp.Position.Y > -1000 then
		local subEnt = CFrame.new(-16270, 25, 1379)
		if (hrp.Position - subEnt.Position).Magnitude <= 55 then
			pcall(function()
				ReplicatedStorage.Modules.Net["RF/SubmarineWorkerSpeak"]:InvokeServer("TravelToSubmergedIsland")
			end)
			task.wait(1.5)
			return true
		end
	elseif targetPos.Y > -1000 and hrp.Position.Y < -1000 then
		local subExit = CFrame.new(11427, -2155, 9730)
		if (hrp.Position - subExit.Position).Magnitude <= 55 then
			pcall(function()
				ReplicatedStorage.Modules.Net["RF/SubmarineTransportation"]:InvokeServer("InitiateTeleport", "Tiki Outpost")
			end)
			task.wait(1.5)
			return true
		end
	end
	return false
end

-- Cong dich chuyen Sea 3 copy chinh xac tu sv.lua L4291-L4334
local SEA3_MAIN_PORTALS = {
	{
		name   = "CastleToHydra",
		gate   = CFrame.new(-5027.03, 317.79, -3206.7),
		remote = Vector3.new(5650.9501953125, 1020.5700073242188, -350.3800048828125),
		group  = "main",
	},
	{
		name   = "HydraToCastle",
		gate   = CFrame.new(5650.95, 1020.57, -350.38),
		remote = Vector3.new(-5027.02978515625, 317.7900085449219, -3206.699951171875),
		group  = "main",
	},
	{
		name   = "CastleToMansion",
		gate   = CFrame.new(-5059.82, 326.79, -3192.29),
		remote = Vector3.new(-6381363 / 512, 386.6199951171875, -3873833 / 512),
		group  = "main",
	},
	{
		name   = "MansionToCastle",
		gate   = CFrame.new(-12463.6, 386.62, -7566.08),
		remote = Vector3.new(-5059.81982421875, 326.7900085449219, -3192.2900390625),
		group  = "main",
	},
}

local SEA3_TIKI_PORTALS = {
	{
		name   = "CastleToTiki",
		gate   = CFrame.new(-5095.44, 316.79, -3175.76),
		remote = Vector3.new(-8601779 / 512, 60.2599983215332, 290.2200012207031),
		group  = "tiki",
	},
	{
		name   = "TikiToCastle",
		gate   = CFrame.new(-16800.35, 60.26, 290.22),
		remote = Vector3.new(-5095.43994140625, 316.7900085449219, -3175.760009765625),
		group  = "tiki",
	},
}

local sea3PortalState = {
	checked   = false,
	mainOpen  = false,
	tikiOpen  = false,
	unverified = false,
	failCount = 0,
	cooldown  = 0,
}

local function TableHasTitle(tbl, wantedLower)
	if type(tbl) ~= "table" then
		return false
	end
	for k, v in pairs(tbl) do
		if type(k) == "string" and k:lower() == wantedLower then
			if v == true or (type(v) == "table" and v.Unlocked ~= false) then
				return true
			end
		end
		if type(v) == "string" and v:lower() == wantedLower then
			return true
		end
		if type(v) == "table" then
			local nameVal = v.Name or v.Title or v.Id
			if type(nameVal) == "string" and nameVal:lower() == wantedLower then
				if v.Unlocked ~= false and v.Owned ~= false then
					return true
				end
			end
		end
	end
	return false
end

local function CheckSea3PortalUnlock()
	if not (World3 and CONFIG.UseSea3Portals) then
		return sea3PortalState
	end
	if sea3PortalState.checked then
		return sea3PortalState
	end
	sea3PortalState.checked = true

	-- Check qua CommF_ "getTitles" (khong dung require ItemConfig de tranh crash executor)
	local ok, titles = pcall(function()
		return CommF_:InvokeServer("getTitles")
	end)
	if ok and type(titles) == "table" then
		sea3PortalState.mainOpen = TableHasTitle(titles, "shadow sovereign")
		sea3PortalState.tikiOpen = TableHasTitle(titles, "liberator of the sky")
		sea3PortalState.unverified = false
		AddLog(string.format(
			"Cổng Sea 3: chính=%s | Tiki=%s",
			sea3PortalState.mainOpen and "MỞ" or "CHƯA MỞ",
			sea3PortalState.tikiOpen and "MỞ" or "CHƯA MỞ"
		))
	else
		-- Khong doc duoc danh sach Title -> thu cong chinh 1 lan roi tu khoa neu khong phan hoi
		sea3PortalState.mainOpen = true
		sea3PortalState.tikiOpen = false
		sea3PortalState.unverified = true
		AddLog("Chưa đọc được getTitles, sẽ thử cổng Sea 3 khi bay xa")
	end
	return sea3PortalState
end

local function GetActiveSea3Portals()
	local st = CheckSea3PortalUnlock()
	local list = {}
	if st.mainOpen then
		for _, p in ipairs(SEA3_MAIN_PORTALS) do
			table.insert(list, p)
		end
	end
	if st.tikiOpen then
		for _, p in ipairs(SEA3_TIKI_PORTALS) do
			table.insert(list, p)
		end
	end
	return list
end

local function PickBestSea3PortalStep(myPos, targetPos)
	local directDist = (myPos - targetPos).Magnitude
	if directDist <= 2000 then
		return nil
	end
	local portals = GetActiveSea3Portals()
	if #portals == 0 then
		return nil
	end

	local bestCost = directDist - 400 -- Chi di cong khi tiet kiem it nhat 400 studs
	local bestStep = nil

	-- 1-hop qua cong
	for _, p in ipairs(portals) do
		local cost = (myPos - p.gate.Position).Magnitude + (p.remote - targetPos).Magnitude
		if cost < bestCost then
			bestCost = cost
			bestStep = p
		end
	end

	-- 2-hop qua Castle (vd: Mansion -> Castle -> Hydra / Tiki)
	for _, p1 in ipairs(portals) do
		if p1.name:sub(-8) == "ToCastle" then
			local d1 = (myPos - p1.gate.Position).Magnitude
			for _, p2 in ipairs(portals) do
				if p2.name:sub(1, 8) == "CastleTo" and p2.name ~= p1.name then
					local cost = d1 + (p1.remote - p2.gate.Position).Magnitude + (p2.remote - targetPos).Magnitude
					if cost < bestCost then
						bestCost = cost
						bestStep = p1
					end
				end
			end
		end
	end

	return bestStep
end

local function IsRaidTimerActive()
	local ok, visible = pcall(function()
		return LocalPlayer.PlayerGui.Main.TopHUDList.RaidTimer.Visible
	end)
	-- sv.lua uses Main.Timer on the older HUD. Prefer the raid-specific timer.
	if not ok or type(visible) ~= "boolean" then
		ok, visible = pcall(function() return LocalPlayer.PlayerGui.Main.Timer.Visible end)
	end
	return ok and visible == true, ok and type(visible) == "boolean"
end

-- Chỉ kiểm tra đồng hồ để tránh can thiệp khi người chơi đang Raid.
local portalReadyAt = 0
local function WarpAllowed()
	if not CONFIG.UsePortalC or not (World2 or World3) or stopRequested then
		return false
	end
	local active, known = IsRaidTimerActive()
	return known and not active
end

local function WarpKey(name)
	return (name:lower():gsub("<.->", ""):gsub("[%s%p]", ""))
end

-- Approximate island centers from sv.lua, used for scoring only, never as a teleport.
local function WarpMap()
	local map = {}
	local function add(x,y,z,...)
		local point = Vector3.new(x,y,z)
		for _, name in ipairs({...}) do map[WarpKey(name)] = point end
	end
	if World2 then
		add(-6556,310,-4749,"Hot and Cold","Cold","Docks 4","Laboratory","Bến Tàu 4","Nóng và Lạnh","Phòng Thí Nghiệm")
		add(-5478,16,-5247,"Lava","Magma Side","Dung Nham")
		add(-2372,73,-3166,"Green Zone","Docks 3","Vùng Xanh","Bến Tàu 3")
		add(-385,73,297,"Cafe","Kingdom of Rose")
		add(430,210,-432,"Factory")
		add(-1837,45,1360,"Colosseum")
		add(-5572,195,-795,"Graveyard","Ghost Island")
		add(1385,454,-4990,"Snow Mountain","Snow")
		add(5400,28,-6237,"Ice Castle","Frosted Island")
		add(-3043,239,-10192,"Forgotten Island","Forgotten")
		add(4749,8,2850,"Usoapp Island","Usoap")
		add(902,125,33072,"Haunted Ship","Cursed Ship")
	else
		add(-5017,315,-2823,"Sea Castle","Castle on the Sea","Castle","Lâu Đài Trên Biển","Lâu Đài Biển")
		add(-287,30,5388,"Port Town","Port")
		add(5245,602,251,"Hydra","Hydra Island","Hydra Town")
		add(2443,36,-6573,"Great Tree")
		add(-12548,337,-7481,"Mansion")
		add(-10016,332,-8326,"Floating Turtle","Turtle Mountain","Turtle")
		add(-9509,142,5535,"Haunted Castle","Haunted")
		add(-2131,38,-10106,"Peanut","Peanut Island")
		add(-950,59,-10907,"Ice Cream","Ice Cream Island")
		add(-1762,38,-11878,"Cake","Cake Land","Cake Loaf")
		add(-16204,9,479,"Tiki","Tiki Outpost")
	end
	local wo = workspace:FindFirstChild("_WorldOrigin")
	local loc = wo and wo:FindFirstChild("Locations")
	if loc then
		for _, part in ipairs(loc:GetChildren()) do
			local key = WarpKey(part.Name)
			if part:IsA("BasePart") and not key:match("^island%d+$") and not map[key] then
				map[key] = part.Position
			end
		end
	end
	return map
end

local function WarpButtons(gui, map)
	local results = {}
	for _, item in ipairs(gui:GetDescendants()) do
		if not (item:IsA("GuiButton") or item:IsA("TextLabel")) then continue end
		local point = map[WarpKey(item.Name)]
		if item:IsA("TextButton") or item:IsA("TextLabel") then
			point = map[WarpKey(item.Text)] or map[WarpKey(item.ContentText or "")] or point
		end
		if not point then continue end
		local button, obj = nil, item
		while obj and obj ~= gui do
			if obj:IsA("GuiObject") and not obj.Visible then break end
			if obj:IsA("ScreenGui") and not obj.Enabled then break end
			if not button and obj:IsA("GuiButton") then button = obj end
			obj = obj.Parent
		end
		if obj == gui and button and button.Active then results[button] = point end
	end
	return results
end

local function InWarpMenu(button, gui)
	local obj = button.Parent
	while obj and obj ~= gui do
		local name = WarpKey(obj.Name or "")
		if name:find("portal", 1, true) or name:find("worldwarp", 1, true) or name == "teleport" then return true end
		obj = obj.Parent
	end
	return false
end

local function TryPortalC(target, abortFn, deadline)
	if not WarpAllowed() or tick() < portalReadyAt then return end
	local alive, char, hrp, hum = IsCharacterAlive()
	if not alive or (target - hrp.Position).Magnitude < CONFIG.PortalMinDistance then return end
	local data = LocalPlayer:FindFirstChild("Data")
	local fruit = data and data:FindFirstChild("DevilFruit")
	if not fruit or not (fruit.Value == "Portal-Portal" or fruit.Value == "Portal") then return end
	local bp = LocalPlayer:FindFirstChild("Backpack")
	local function findTool(container)
		if not container then return nil end
		for _, name in ipairs({"Portal", "Portal-Portal"}) do
			local obj = container:FindFirstChild(name)
			if obj and obj:IsA("Tool") and obj:FindFirstChild("Level") then return obj end
		end
	end
	local tool = findTool(char) or findTool(bp)
	if not tool then AddLog("Portal C: chưa tìm thấy công cụ Portal") return end
	if not tool.Enabled then return end
	local level = tool:FindFirstChild("Level")
	if not level or (tonumber(level.Value) or 0) < 200 then AddLog("Portal C: cần mastery 200") return end
	local gui = LocalPlayer.PlayerGui
	local touch
	local function mouse() return game:GetService("VirtualInputManager") end
	local user = game:GetService("UserInputService")
	local start = hrp.Position
	local limit = math.min(deadline, tick() + math.clamp(CONFIG.PortalTimeout, 1, 12))
	local function safe()
		return WarpAllowed() and tick() < limit and hum.Health > 0
			and LocalPlayer.Character == char and not (abortFn and abortFn())
			and not user:GetFocusedTextBox()
	end
	if not safe() then return end
	if user.TouchEnabled then
		pcall(function() touch = user:CreateVirtualInput() end)
	end
	local function press(button, touchOnly)
		local p = button.AbsolutePosition + button.AbsoluteSize * 0.5
		local top = gui:GetGuiObjectsAtPosition(p.X, p.Y)[1]
		if not top or (top ~= button and not top:IsDescendantOf(button)) or not safe() then return false end
		local inset = GuiService:GetGuiInset()
		if touch then
			local pos = touch.ScreenInsets == Enum.ScreenInsets.None and p + inset or p
			touch:SendTouch(1, Enum.UserInputState.Begin, pos)
			task.wait(0.07)
			touch:SendTouch(1, safe() and Enum.UserInputState.End or Enum.UserInputState.Cancel, pos)
		elseif not touchOnly then
			local pos, input = p + inset, mouse()
			input:SendMouseButtonEvent(pos.X,pos.Y,0,true,game,0)
			input:SendMouseButtonEvent(pos.X,pos.Y,0,false,game,0)
		else
			return false
		end
		return true
	end
	local previous = char:FindFirstChildOfClass("Tool")
	local function cast()
		if tool.Parent ~= char then hum:EquipTool(tool) end
		task.wait(0.18)
		if not safe() or tool.Parent ~= char or not tool.Enabled then return end
		local skills = gui.Main:FindFirstChild("Skills")
		local panel = skills and (skills:FindFirstChild(tool.Name) or skills:FindFirstChild("Portal") or skills:FindFirstChild("Portal-Portal"))
		local slot = panel and panel:FindFirstChild("C")
		local cd = slot and slot:FindFirstChild("Cooldown")
		if cd and cd:IsA("GuiObject") and cd.Visible and cd.AbsoluteSize.X > 1 then return end
		local map = WarpMap()
		local worthwhile = false
		for _, point in pairs(map) do
			if (target - point).Magnitude + 500 < (target - start).Magnitude then
				worthwhile = true
				break
			end
		end
		if not worthwhile then return end
		local before = WarpButtons(gui, map)
		if not safe() then return end
		portalReadyAt = tick() + 12
		local tapped = touch and slot and slot:IsA("GuiObject") and slot.Visible and press(slot, true)
		if not tapped then
			if not safe() then return end
			local input = mouse()
			input:SendKeyEvent(true, Enum.KeyCode.C, false, game)
			task.wait(0.07)
			input:SendKeyEvent(false, Enum.KeyCode.C, false, game)
		end
		local clicked, seen, obstructed = false, false, false
		while safe() do
			task.wait(0.12)
			if not safe() then break end
			if (hrp.Position - start).Magnitude > 300 and (target - hrp.Position).Magnitude + 100 < (target - start).Magnitude then
				AddLog("Portal C: đã đổi vị trí, tính lại đường đi")
				return
			end
			if clicked then continue end
			if tool.Parent ~= char then break end
			local best, count = nil, 0
			local cost = (target - start).Magnitude - 500
			for button, point in pairs(WarpButtons(gui, map)) do
				if before[button] then continue end
				count += 1
				local d = (target - point).Magnitude
				if d < cost then best, cost = button, d end
			end
			if count > 0 then seen = true end
			if not best or (count < 2 and not InWarpMenu(best, gui)) then continue end
			clicked = press(best, false)
			obstructed = not clicked
		end
		if WarpAllowed() then
			local reason = clicked and "đã chọn nhưng chưa tới gần đích" or obstructed and "nút bị che"
				or seen and "không có điểm đến phù hợp" or "chưa nhận diện menu"
			AddLog("Portal C: " .. reason .. ", bay thường")
		end
	end
	local ok, err = pcall(cast)
	if WarpAllowed() and LocalPlayer.Character == char and tool.Parent == char and previous ~= tool then
		if previous and previous.Parent == bp then hum:EquipTool(previous) else hum:UnequipTools() end
	end
	if not ok then error(err) end
end

local function MoveToCFrame(targetCF, stopRadius, timeoutSec, abortFn, statusPrefix, allowPortal, useWarp)
	stopRadius = stopRadius or 8
	timeoutSec = timeoutSec or 90
	if allowPortal == nil then
		allowPortal = true
	end
	local deadline = tick() + timeoutSec
	local targetPos = typeof(targetCF) == "CFrame" and targetCF.Position or targetCF
	local destCF = typeof(targetCF) == "CFrame" and targetCF or CFrame.new(targetCF)
	if useWarp and allowPortal then
		local ok, why = pcall(TryPortalC, targetPos, abortFn, deadline)
		if not ok then AddLog("Portal C: " .. tostring(why)) end
		if IsRaidTimerActive() then return false, "raid" end
	end

	while tick() < deadline do
		if stopRequested or (abortFn and abortFn()) then
			StopTween()
			return false, stopRequested and "stopped" or "aborted"
		end

		local alive, _, hrp, hum = IsCharacterAlive()
		if not alive then
			StopTween()
			task.wait(0.5)
			continue
		end

		if hum.Sit then
			hum.Sit = false
			hum.Jump = true
			task.wait(0.1)
		end

		if HandleSubmergedTransition(targetPos, hrp) then
			continue
		end

		if World3 and CONFIG.UseSea3Portals and allowPortal and tick() >= sea3PortalState.cooldown then
			local portal = PickBestSea3PortalStep(hrp.Position, targetPos)
			if portal then
				local stepLabel = statusPrefix and statusPrefix.step or "Di chuyển"
				if (hrp.Position - portal.gate.Position).Magnitude > 18 then
					local reached = MoveToCFrame(portal.gate, 12, 30, abortFn, { step = stepLabel, label = "Vào cổng " .. portal.name }, false)
					if not reached then
						if stopRequested then
							return false, "stopped"
						end
						sea3PortalState.cooldown = tick() + 8
						continue
					end
				end

				local alive2, _, pHrp = IsCharacterAlive()
				if alive2 then
					local startPos = pHrp.Position
					AddLog("Thử qua cổng: " .. portal.name)
					pcall(function()
						CommF_:InvokeServer("requestEntrance", portal.remote)
					end)
					local waitEnd = tick() + 3.5
					local moved = false
					while tick() < waitEnd and not stopRequested do
						task.wait(0.25)
						local okA, _, cHrp = IsCharacterAlive()
						if okA and (cHrp.Position - startPos).Magnitude > 150 then
							moved = true
							break
						end
					end

					if moved then
						sea3PortalState.unverified = false
						sea3PortalState.failCount = 0
						sea3PortalState.cooldown = tick() + 2.5
						AddLog("Đã qua cổng: " .. portal.name)
						continue
					else
						sea3PortalState.failCount += 1
						sea3PortalState.cooldown = tick() + 10
						if portal.group == "tiki" then
							sea3PortalState.tikiOpen = false
							AddLog("Cổng Tiki chưa mở/không phản hồi, tắt Tiki")
						elseif sea3PortalState.unverified or sea3PortalState.failCount >= 2 then
							sea3PortalState.mainOpen = false
							AddLog("Cổng Sea 3 chưa mở/không phản hồi -> bay thường")
						end
					end
				end
			end
		end

		local dist = (hrp.Position - targetPos).Magnitude
		if statusPrefix then
			SetStatus(statusPrefix.step, string.format("%s (còn %dm)", statusPrefix.label, math.floor(dist)), "info")
		end

		if dist <= stopRadius or dist <= 100 then
			StopTween()
			hrp.CFrame = destCF
			return true
		end

		local speed = GetSafeTweenSpeed()
		TpGhost.Position = hrp.Position
		isTweening = true

		local duration = math.max(dist / speed, 0.1)
		local tw = TweenService:Create(
			TpGhost,
			TweenInfo.new(duration, Enum.EasingStyle.Linear, Enum.EasingDirection.Out),
			{ Position = targetPos }
		)
		currentTween = tw
		tw:Play()

		while tw.PlaybackState == Enum.PlaybackState.Playing do
			task.wait(0.12)
			if stopRequested or (abortFn and abortFn()) then
				StopTween()
				return false, stopRequested and "stopped" or "aborted"
			end
			local okAlive, _, curHrp = IsCharacterAlive()
			if not okAlive or tick() >= deadline then
				StopTween()
				break
			end
			local curDist = (curHrp.Position - targetPos).Magnitude
			if statusPrefix then
				SetStatus(statusPrefix.step, string.format("%s (còn %dm)", statusPrefix.label, math.floor(curDist)), "info")
			end
			if curDist <= stopRadius then
				StopTween()
				curHrp.CFrame = destCF
				return true
			end
		end
	end

	StopTween()
	return false, "timeout"
end

-- ============================================================================
-- 7. TIM NHAT TRAI, DOC TEN/GIA & CAT RUONG
-- ============================================================================
local fruitPriceCache = nil

local function NormalizeFruitKey(name)
	if type(name) ~= "string" then
		return ""
	end
	local s = name:gsub("^%s+", ""):gsub("%s+$", "")
	s = s:gsub("%s+Fruit$", "")
	s = s:match("^([^%-]+)") or s
	return s:lower():gsub("%s+", "")
end

local function BuildFruitPriceCache()
	if fruitPriceCache then
		return fruitPriceCache
	end

	local cache = {}
	-- Chi dung CommF_ GetFruits (bo require ItemConfig/ItemReplicationService de tranh crash/treo tren mot so executor)
	for _, args in ipairs({ { "GetFruits", false }, { "GetFruits" } }) do
		local ok, list = pcall(function()
			return CommF_:InvokeServer(unpack(args))
		end)
		if ok and type(list) == "table" then
			for _, item in pairs(list) do
				if type(item) == "table" and item.Name and item.Price then
					local price = tonumber(item.Price)
					if price then
						cache[item.Name] = price
						cache[NormalizeFruitKey(item.Name)] = price
					end
				end
			end
			if next(cache) then
				break
			end
		end
	end

	if next(cache) then
		fruitPriceCache = cache
	else
		AddLog("Cảnh báo: GetFruits không trả bảng giá")
	end
	return cache
end

local function LookupFruitCanonicalInfo(tool)
	local cache = BuildFruitPriceCache()
	local attrName = tool:GetAttribute("OriginalName")
	local rawName = (type(attrName) == "string" and attrName ~= "") and attrName or tool.Name
	local normKey = NormalizeFruitKey(rawName)
	local price = cache[rawName] or cache[normKey] or cache[tool.Name] or cache[NormalizeFruitKey(tool.Name)]

	local storeKeys = {}
	local seen = {}
	local function pushKey(k)
		if type(k) == "string" and k ~= "" and not seen[k] then
			seen[k] = true
			table.insert(storeKeys, k)
		end
	end

	pushKey(attrName)
	-- Tim ten chuan dang "Flame-Flame" tu cache GetFruits (neu co)
	for k in pairs(cache) do
		if type(k) == "string" and k:find("-", 1, true) and NormalizeFruitKey(k) == normKey then
			pushKey(k)
			break
		end
	end
	pushKey(tool.Name)
	local base = rawName:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+Fruit$", "")
	if base ~= "" and base:lower() ~= "fruit" and not base:find("-", 1, true) then
		pushKey(base .. "-" .. base)
	end

	return rawName, price, storeKeys
end

local function IsFruitAlreadyInChest(storeKeys)
	local ok, inv = pcall(function()
		return CommF_:InvokeServer("getInventoryFruits")
	end)
	if not (ok and type(inv) == "table") then
		return nil -- khong xac dinh duoc
	end
	local normTargets = {}
	for _, k in ipairs(storeKeys) do
		normTargets[NormalizeFruitKey(k)] = true
	end
	for _, item in pairs(inv) do
		if type(item) == "table" and type(item.Name) == "string" then
			if normTargets[NormalizeFruitKey(item.Name)] then
				return true
			end
		end
	end
	return false
end

-- Tu kiem tra nhanh CONFIG va cac ham thuan khi nap script
assert(type(CONFIG.ScriptFileName) == "string" and CONFIG.ScriptFileName ~= "", "[FruitHop] ScriptFileName khong duoc de trong")
assert(NormalizeFruitKey("  Flame Fruit ") == "flame" and NormalizeFruitKey("Dragon-Dragon") == "dragon", "[FruitHop] Loi chuan hoa ten trai")
assert(FormatBeli(2000000) == "2,000,000 Beli", "[FruitHop] Loi dinh dang Beli")

local function IsDroppedFruit(inst)
	if not (inst and inst.Parent) then
		return false
	end
	if not (inst:IsA("Tool") or inst:IsA("Model")) then
		return false
	end
	return inst.Name:sub(-6) == " Fruit" or inst.Name == "Fruit "
end

local function GetDroppedFruitsSorted()
	local _, _, hrp = IsCharacterAlive()
	local myPos = hrp and hrp.Position or Vector3.zero
	local found = {}

	for _, child in ipairs(workspace:GetChildren()) do
		if IsDroppedFruit(child) then
			local handle = child:FindFirstChild("Handle") or child:FindFirstChildWhichIsA("BasePart")
			if handle then
				table.insert(found, {
					Instance = child,
					Handle   = handle,
					Dist     = (handle.Position - myPos).Magnitude,
				})
			end
		end
	end

	table.sort(found, function(a, b)
		return a.Dist < b.Dist
	end)
	return found
end

local function GetPhysicalFruitsInBag()
	local results = {}
	local seen = {}
	local char = LocalPlayer.Character
	local bp   = LocalPlayer:FindFirstChild("Backpack")

	for _, container in ipairs({ bp or false, char }) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool") and not seen[child] then
					local isFruit = child:FindFirstChild("EatRemote", true) ~= nil
						or child:GetAttribute("OriginalName") ~= nil
						or child.Name:sub(-6) == " Fruit"
					if isFruit then
						seen[child] = true
						table.insert(results, child)
					end
				end
			end
		end
	end
	return results
end

local function FindLiveBagFruitByKey(name)
	local targetKey = NormalizeFruitKey(name)
	if targetKey == "" then
		return nil
	end
	for _, t in ipairs(GetPhysicalFruitsInBag()) do
		local raw = t:GetAttribute("OriginalName") or t.Name
		if NormalizeFruitKey(raw) == targetKey or NormalizeFruitKey(t.Name) == targetKey then
			return t
		end
	end
	return nil
end

local function CollectAllFruits()
	local pickedAny = false
	local skipped = {}
	local maxAttempts = 10

	SetStatus("2/5 Quét trái", "Đang quét trái rơi trên bản đồ...", "info")

	for _ = 1, maxAttempts do
		if stopRequested or IsRaidTimerActive() then
			return pickedAny
		end

		local fruits = GetDroppedFruitsSorted()
		local target = nil
		for _, entry in ipairs(fruits) do
			if not skipped[entry.Instance] then
				target = entry
				break
			end
		end
		if not target then
			break
		end

		local inst   = target.Instance
		local handle = target.Handle
		AddLog("Thấy trái: " .. inst.Name .. " (" .. math.floor(target.Dist) .. "m)")

		local ok, reason = MoveToCFrame(handle.CFrame, 6, 90, function()
			return inst.Parent ~= workspace or not handle.Parent or IsRaidTimerActive()
		end, { step = "2/5 Nhặt trái", label = "Bay tới " .. inst.Name }, true, true)

		if ok and inst.Parent == workspace and handle.Parent and not IsRaidTimerActive() then
			-- Khong dung firetouchinterest de tranh vang game tren mot so executor; cham truc tiep giong sv.lua L8459
			local _, _, hrp = IsCharacterAlive()
			if hrp then
				hrp.CFrame = handle.CFrame * CFrame.new(0, 0.5, 0)
				hrp.AssemblyLinearVelocity = Vector3.zero
			end
			local waitUntil = tick() + 3.0
			while inst.Parent == workspace and tick() < waitUntil and not stopRequested and not IsRaidTimerActive() do
				local alive2, _, curHrp = IsCharacterAlive()
				if alive2 and handle.Parent then
					curHrp.CFrame = handle.CFrame
					curHrp.AssemblyLinearVelocity = Vector3.zero
				end
				task.wait(0.2)
			end
			if inst.Parent == workspace then
				AddLog("Chưa nhặt được " .. inst.Name .. ", bỏ qua")
				skipped[inst] = true
			else
				task.wait(0.6)
				if (inst.Parent and (inst.Parent == LocalPlayer.Backpack or inst.Parent == LocalPlayer.Character)) or FindLiveBagFruitByKey(inst.Name) then
					pickedAny = true
					AddLog("Đã nhặt: " .. inst.Name)
				else
					AddLog("Trái đã biến mất, chưa xác nhận trong túi: " .. inst.Name)
				end
			end
		else
			AddLog("Bỏ qua " .. inst.Name .. " (" .. tostring(reason) .. ")")
			skipped[inst] = true
		end
	end

	return pickedAny
end

local function WaitOutCombat(maxWaitSec)
	local deadline = tick() + (maxWaitSec or 25)
	while tick() < deadline and not stopRequested do
		local mainGui = LocalPlayer:FindFirstChild("PlayerGui") and LocalPlayer.PlayerGui:FindFirstChild("Main")
		local inCombat = mainGui and mainGui:FindFirstChild("InCombat")
		if not (inCombat and inCombat.Visible) then
			return true
		end
		local left = math.max(0, math.ceil(deadline - tick()))
		SetStatus("3/5 Chờ combat", string.format("Đang dính InCombat, chờ tối đa %ds...", left), "warn")
		task.wait(0.5)
	end
	return false
end

local function ProcessBagFruits()
	local bagFruits = GetPhysicalFruitsInBag()
	UpdateUIStats(#bagFruits)
	if #bagFruits == 0 then
		return "NONE"
	end

	local held = {}

	for _, tool in ipairs(bagFruits) do
		if stopRequested then
			return "STOPPED"
		end

		local originalName, price, storeKeys = LookupFruitCanonicalInfo(tool)
		AddLog(string.format("Xử lý túi: %s | attr=%s | gia=%s", tool.Name, tostring(tool:GetAttribute("OriginalName")), FormatBeli(price)))

		-- Không cất khi đang trong combat.
		local combatClear = WaitOutCombat(25)
		if stopRequested then
			return "STOPPED"
		end
		if not combatClear then
			local msg = string.format(
				"⚠️ Vẫn đang InCombat sau 25s khi cầm trái %s (%s). Đã tạm dừng để không báo sai đầy kho hoặc mất trái!",
				originalName,
				FormatBeli(price)
			)
			SetStatus("TẠM DỪNG", "Kẹt InCombat, chưa dám cất/đổi trái", "warn")
			AddLog("Kẹt InCombat với " .. originalName)
			SendTelegram(msg)
			return "HOLD_COMBAT"
		end

		local alive = IsCharacterAlive()
		if not alive or not (tool.Parent == LocalPlayer.Backpack or tool.Parent == LocalPlayer.Character) then
			if alive and FindLiveBagFruitByKey(originalName) then
				AddLog("Bỏ qua bản copy cũ của " .. originalName .. " (trái thật vẫn trong túi)")
			else
				AddLog("Không thấy trái " .. originalName .. " trong túi nữa (có thể đã chết/mất)")
			end
			continue
		end

		SetStatus("3/5 Cất rương", "Đang thử cất " .. originalName .. " (" .. FormatBeli(price) .. ")", "info")

		-- Thu tat ca khoa ten hop le (vd OriginalName, "Flame-Flame", tool.Name)
		local okStore, storeRes = false, nil
		for _, key in ipairs(storeKeys) do
			if stopRequested then
				return "STOPPED"
			end
			okStore, storeRes = pcall(function()
				return CommF_:InvokeServer("StoreFruit", key, tool)
			end)
			task.wait(0.8)
			if tool.Parent ~= LocalPlayer.Backpack and tool.Parent ~= LocalPlayer.Character then
				originalName = key
				break
			end
			AddLog(string.format("StoreFruit('%s') -> ok=%s res=%s", key, tostring(okStore), tostring(storeRes):sub(1, 30)))
		end

		local stillAlive = IsCharacterAlive()
		local stillHeld = tool.Parent == LocalPlayer.Backpack or tool.Parent == LocalPlayer.Character

		if not stillAlive and not stillHeld then
			AddLog("Nhân vật chết đúng lúc cất " .. originalName .. ", không xác nhận được")
			SendTelegram(string.format("⚠️ Nhân vật chết khi đang cất trái %s (%s) — hãy kiểm tra kho trong game!", originalName, FormatBeli(price)))
			return "HOLD_DEAD"
		end

		if okStore and not stillHeld then
			stats.stored += 1
			AddLog("Đã cất: " .. originalName .. " (" .. FormatBeli(price) .. ")")
			SetStatus("4/5 Telegram", "Đang báo đã cất " .. originalName, "ok")
			SendTelegram(string.format(
				"✅ Da nhat & cat ruong\nTrai: %s\nGia: %s\nTai khoan: %s\nSea: %d",
				originalName,
				FormatBeli(price),
				LocalPlayer.Name,
				CURRENT_SEA
			))
		else
			if not okStore then
				AddLog("Lỗi StoreFruit: " .. tostring(storeRes))
				SetStatus("TẠM DỪNG", "Lỗi gọi StoreFruit, giữ trái an toàn", "err")
				SendTelegram(string.format("⚠️ Lỗi khi gọi StoreFruit cho %s (%s). Đã dừng đổi server để giữ trái!", originalName, FormatBeli(price)))
				return "HOLD_ERROR"
			end

			local duplicate = IsFruitAlreadyInChest(storeKeys) == true
			if duplicate then stats.dup += 1 end
			local why = duplicate and "trùng trong kho" or "chưa xác nhận cất"
			table.insert(held, originalName .. " (" .. why .. ")")
			AddLog("Giữ " .. originalName .. ": " .. why)
		end
		UpdateUIStats(#GetPhysicalFruitsInBag())
	end
	-- Vẫn thử cất các loại khác khi gặp một trái trùng.
	if #held > 0 then
		local detail = "Giữ trong túi: " .. table.concat(held, ", ")
		SetStatus("TẠM DỪNG", detail, "warn")
		SendTelegram("⚠️ Dừng hop. " .. detail .. " | " .. LocalPlayer.Name)
		return "HOLD_FRUIT"
	end
	return "OK"
end

-- ============================================================================
-- 8. TU NAP LAI KHI TELEPORT & DOI SERVER NGAU NHIEN (__ServerBrowser)
-- ============================================================================
local function SerializeFruitCfg()
	if type(env.FRUIT_CFG) ~= "table" then
		return nil
	end
	local parts = {}
	for k, v in pairs(env.FRUIT_CFG) do
		if type(k) == "string" and CONFIG[k] ~= nil and k ~= "RemoteUrl" and k ~= "ScriptFileName" and k:match("^[A-Za-z_][A-Za-z0-9_]*$") then
			local tv = type(v)
			if tv == "string" then
				table.insert(parts, string.format("%s=%q", k, v))
			elseif tv == "number" or tv == "boolean" then
				table.insert(parts, string.format("%s=%s", k, tostring(v)))
			end
		end
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

-- The queued chunk runs in a fresh session. Local paths are executor-relative.
local function QueueSelfOnTeleport()
	if CONFIG.UseAutoExec then
		AddLog("Hop: dùng autoexec đã cấu hình, không xếp thêm bản chạy")
		return true
	end
	local qot
	for _, fn in pairs({queue_on_teleport, queueonteleport,
		syn and syn.queue_on_teleport, fluxus and fluxus.queue_on_teleport}) do
		if type(fn) == "function" then qot = fn break end
	end
	if not qot then return false, "Thiếu queue_on_teleport. Kiểm tra autoexec." end
	if type(loadstring) ~= "function" then return false, "Thiếu loadstring để nạp lại." end

	local paths = {CONFIG.ScriptFileName, CONFIG.DataFolder .. "/" .. CONFIG.ScriptFileName}
	local marker = 'local SCRIPT_VERSION = "' .. SCRIPT_VERSION .. '"'
	local function current(src)
		return type(src) == "string" and src:find(marker, 1, true) ~= nil
	end
	local source
	if type(readfile) == "function" then
		for _, path in ipairs(paths) do
			local ok, src = pcall(readfile, path)
			if ok and current(src) and loadstring(src) then source = path break end
		end
	end
	local url = CONFIG.RemoteUrl
	if not source then
		if url == "" then return false, "Chép fruit_hop.lua đúng bản vào workspace để tự chạy lại." end
		local ok, src = pcall(function() return game:HttpGet(url) end)
		if not ok then return false, "Không tải được GitHub. Kiểm tra mạng hoặc file workspace." end
		if not current(src) or not loadstring(src) then
			return false, "GitHub chưa khớp " .. SCRIPT_VERSION .. ". Chép file vào workspace."
		end
	end

	local payload = string.format([==[
local path, url, marker, cfg, retry = %q, %q, %q, %s, %d
local env = (type(getgenv) == "function" and getgenv()) or _G
local function reload()
	local deadline = os.clock() + 60
	while not game:IsLoaded() or game.PlaceId == 0 do
		if os.clock() >= deadline then return warn("[FH] Game load timeout") end
		task.wait(0.25)
	end
	if game.JobId ~= "" and env.FruitRaidHopRunning == game.JobId then return end
	local function compile(ok, text)
		if ok and type(text) == "string" and text:find(marker, 1, true) then
			return loadstring(text)
		end
	end
	local run
	if path ~= "" and type(readfile) == "function" then
		run = compile(pcall(readfile, path))
	end
	if not run and url ~= "" then
		for i = 1, 3 do
			run = compile(pcall(function() return game:HttpGet(url) end))
			if run then break end
			if i < 3 then task.wait(i) end
		end
	end
	if not run then return warn("[FH] Reload failed: check workspace or GitHub version") end
	if cfg then env.FRUIT_CFG = cfg end
	if retry > 0 then env.FRHFeedRetryAfter = retry end
	run()
end
local ok, err = pcall(reload)
if not ok then warn("[FH] Reload: " .. tostring(err)) end
]==], source or "", url, marker, SerializeFruitCfg() or "nil", tonumber(env.FRHFeedRetryAfter) or 0)
	if not loadstring(payload) then return false, "Không biên dịch được lệnh tự chạy." end
	local ok, result = pcall(qot, payload)
	if not ok or result == false then return false, "Executor từ chối lệnh tự chạy." end
	AddLog("Đã xếp chạy lại " .. SCRIPT_VERSION .. " từ " .. (source or "GitHub"))
	return true
end

local function FetchServerList(visited, blocked, maxPlayers)
	local sb = ReplicatedStorage:FindFirstChild("__ServerBrowser")
	local servers = {}
	local diag = { ok = 0, fail = 0, raw = 0, sampleErr = nil, sampleType = nil }
	if not sb then
		diag.sampleErr = "no __ServerBrowser"
		return nil, servers, diag
	end

	local waitDeadline = tick() + 12
	local function batch(first, last)
		local done = 0
		for page = first, last do
			task.delay((page - first + 1) / 40, function()
				if stopRequested or tick() >= waitDeadline then return end
				local ok, res = pcall(function()
					return sb:InvokeServer(page)
				end)
				if stopRequested or tick() >= waitDeadline then return end
				if ok then
					diag.ok += 1
					if type(res) == "table" then
						for jobId, info in pairs(res) do
							diag.raw += 1
							servers[tostring(jobId)] = type(info) == "table" and info or {}
						end
					elseif diag.sampleType == nil then
						diag.sampleType = type(res) .. ":" .. tostring(res):sub(1, 30)
					end
				else
					diag.fail += 1
					if diag.sampleErr == nil then
						diag.sampleErr = tostring(res):sub(1, 45)
					end
				end
				done += 1
			end)
		end
		while done < last - first + 1 and tick() < waitDeadline and not stopRequested do
			task.wait(0.1)
		end
	end

	if CONFIG.UseFruitFeed then
		batch(1, 4)
		local enough = false
		for id, info in pairs(servers) do
			local n = tonumber(info.Count or info.playing)
			local cap = tonumber(info.Max or info.maxPlayers) or maxPlayers
			if id ~= "" and id ~= game.JobId and not visited[id] and (blocked[id] or 0) <= tick()
				and n and n >= CONFIG.MinPlayers and n <= CONFIG.MaxPlayers and n < cap then
				enough = true
				break
			end
		end
		if not enough and not stopRequested and tick() < waitDeadline then batch(5, 20) end
	else
		batch(1, 20)
	end

	return sb, servers, diag
end

local function FetchRobloxServerPage(sortOrder, cursor)
	local url = string.format(
		"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&excludeFullGames=true&limit=100%s",
		game.PlaceId,
		sortOrder,
		cursor and ("&cursor=" .. HttpService:UrlEncode(cursor)) or ""
	)
	local body, errInfo = nil, nil

	if httpRequest then
		local ok, res = pcall(function()
			return httpRequest({ Url = url, Method = "GET" })
		end)
		if ok and type(res) == "table" then
			if res.StatusCode == 200 or res.StatusCode == nil then
				body = res.Body
			else
				errInfo = "HTTP " .. tostring(res.StatusCode)
			end
		elseif ok and type(res) == "string" then
			body = res
		else
			errInfo = tostring(res):sub(1, 40)
		end
	end

	if not body and not (errInfo == "HTTP 429") then
		local ok, res = pcall(function()
			return game:HttpGet(url)
		end)
		if ok and type(res) == "string" then
			body = res
		else
			errInfo = errInfo or tostring(res):sub(1, 40)
		end
	end

	if not body then
		return nil, nil, errInfo or "no body"
	end

	local okDec, decoded = pcall(function()
		return HttpService:JSONDecode(body)
	end)
	if not (okDec and type(decoded) == "table" and type(decoded.data) == "table") then
		return nil, nil, "bad json"
	end

	return decoded.data, (type(decoded.nextPageCursor) == "string" and decoded.nextPageCursor ~= "" and decoded.nextPageCursor or nil), nil
end

local function FetchRobloxPublicServers()
	local servers = {}
	local targetCount = 0
	local lastErr = nil
	local minP = tonumber(CONFIG.MinPlayers) or 2
	local maxP = tonumber(CONFIG.MaxPlayers) or 10

	-- Quet ca Asc (it nguoi) va Desc (dong nguoi) de gom server trong khoang MinPlayers..MaxPlayers
	-- thay vi chi lay trang 1 Desc (toan 11/12) hoac trang 1 Asc (toan 1/12)
	local orders = { "Asc", "Desc" }
	for _, order in ipairs(orders) do
		local cursor = nil
		local maxPages = (order == "Asc") and 3 or 2
		for _ = 1, maxPages do
			if stopRequested then
				break
			end
			local data, nextCursor, err = FetchRobloxServerPage(order, cursor)
			if err then
				lastErr = err
				if err == "HTTP 429" then
					return servers, lastErr
				end
				break
			end
			for _, item in ipairs(data or {}) do
				if type(item) == "table" and type(item.id) == "string" and not servers[item.id] then
					local playing = tonumber(item.playing)
					servers[item.id] = {
						Count = playing,
						Max   = tonumber(item.maxPlayers),
					}
					if playing and playing >= minP and playing <= maxP then
						targetCount += 1
					end
				end
			end
			if targetCount >= 25 or not nextCursor then
				break
			end
			cursor = nextCursor
			task.wait(0.25)
		end
		if targetCount >= 25 then
			break
		end
	end

	if next(servers) == nil then
		return {}, lastErr or "no servers"
	end
	return servers, nil
end

-- One outstanding request at a time. Never treat silence as success or failure.
local function HopCode(message)
	local s = tostring(message or ""):lower()
	return s:match("%f[%d](279)%f[%D]") or s:match("%f[%d](773)%f[%D]")
		or s:match("error code:%s*(%d+)") or (s:find("no response from server", 1, true) and "279")
end

local function HopPrompt()
	local ok, prompt, code = pcall(function()
		local gui = CoreGui:FindFirstChild("RobloxPromptGui")
		local overlay = gui and gui:FindFirstChild("promptOverlay")
		local err = overlay and overlay:FindFirstChild("ErrorPrompt")
		if not (err and err.Visible) then return end
		local labels = {}
		for _, label in ipairs(err:GetDescendants()) do
			if label:IsA("TextLabel") then table.insert(labels, label.Text) end
		end
		return err, HopCode(table.concat(labels, " "))
	end)
	if ok then return prompt, code end
end

local function WatchHop()
	local watch = {}
	TrackConn(TeleportService.TeleportInitFailed:Connect(function(player, result, message, placeId, options)
		local req = watch.active
		if not req or player ~= LocalPlayer or (placeId and placeId ~= game.PlaceId) then return end
		local ok, id = pcall(function() return options.ServerInstanceId end)
		if ok and id and id ~= "" and id ~= req.id then return end
		req.failed = true
		req.code = HopCode(message) or req.code
	end))
	TrackConn(LocalPlayer.OnTeleport:Connect(function(state, placeId)
		local req = watch.active
		if not req or (placeId and placeId ~= game.PlaceId) then return end
		if state == Enum.TeleportState.Failed then req.failed = true end
	end))
	return watch
end

local function WaitForHop(req, originalJob)
	local deadline = tick() + 45
	local failedAt
	while not stopRequested and game.JobId == originalJob and LocalPlayer.Parent == Players do
		local prompt, code = HopPrompt()
		if prompt and not code and not req.failed then
			return nil, "Roblox hiện thông báo khác. Kiểm tra màn hình."
		end
		if code then req.failed, req.code = true, code end
		if req.failed then
			-- Give the more detailed failure event time to arrive after OnTeleport.
			failedAt = failedAt or tick()
			if req.code or tick() - failedAt >= 1 then
				if prompt then
					if not code then return nil, "Kiểm tra thông báo Roblox." end
					pcall(function() GuiService:ClearError() end)
					local untilClosed = tick() + 2.5
					while prompt.Parent and prompt.Visible and tick() < untilClosed and not stopRequested do
						task.wait(0.1)
					end
					if prompt.Parent and prompt.Visible then
						return nil, "Lỗi " .. code .. " chưa đóng. Bấm Retry trong Roblox."
					end
				end
				return req.code or "FAILED"
			end
		elseif tick() >= deadline then
			return nil, "Chưa có kết quả sau 45s. Không gửi thêm lệnh hop."
		end
		task.wait(0.25)
	end
	return nil
end

local function BuildCandidates(servers, visited, maxPlayers, blocked)
	local preferred = {}
	local fallback = {}
	local curJob = tostring(game.JobId)
	local minP = tonumber(CONFIG.MinPlayers) or 2
	local maxP = tonumber(CONFIG.MaxPlayers) or (maxPlayers - 1)
	for jobId, info in pairs(servers) do
		local idStr = tostring(jobId)
		if blocked[idStr] and blocked[idStr] > tick() then continue end
		local count = (type(info) == "table" and tonumber(info.Count or info.playing)) or nil
		local cap = (type(info) == "table" and tonumber(info.Max or info.maxPlayers)) or maxPlayers
		local hasSlot = (count == nil) or (count < cap)
		if idStr ~= curJob and idStr ~= "" and not visited[idStr] and hasSlot then
			local entry = { JobId = idStr, Count = count or -1 }
			if count == nil or (count >= minP and count <= maxP) then
				table.insert(preferred, entry)
			else
				table.insert(fallback, entry)
			end
		end
	end
	if #preferred > 0 then
		return preferred
	end
	return fallback
end

local function ValidJobId(value)
	if type(value) ~= "string" or #value ~= 36 then return nil end
	if not value:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then return nil end
	return value:lower()
end

-- sv.lua fn3: preserve the reachable format checks only. 91 base64url
-- characters encode 68 bytes; the last two padding bits must be zero.
-- The supplied helper has no reachable JobId return for this format.
local function fn3(value, explicitId, resolver)
	if type(value) ~= "string" or #value ~= 99 then return nil end
	if not value:match("^REALKID_[A-Za-z0-9_-]+[AEIMQUYcgkosw048]$") then return nil end
	local id = ValidJobId(explicitId)
	if id then return id end
	-- Optional, local, synchronous provider only. Never load code from feed rows.
	if type(resolver) == "function" then
		local ok, result = pcall(resolver, value)
		if ok then return ValidJobId(result) end
	end
	return nil
end

-- sv.lua fn4, scoped to one response (max 256 rows). false caches a miss.
local function fn4(cache, value, explicitId, resolver)
	local cached = cache[value]
	if cached == nil or (cached == false and ValidJobId(explicitId)) then
		cached = fn3(value, explicitId, resolver) or false
		cache[value] = cached
	end
	return cached or nil
end

-- One bounded JSON read per hop session. Never execute content received from the feed.
local function FetchFruitReports()
	if not CONFIG.UseFruitFeed then return {} end
	local now = os.time()
	local retry = tonumber(env.FRHFeedRetryAfter) or 0
	if retry > now then
		AddLog("AllFruits: tạm nghỉ " .. math.ceil(retry - now) .. "s | hop thường")
		return {}
	end
	local function fallback(reason, seconds)
		if seconds then env.FRHFeedRetryAfter = os.time() + seconds end
		AddLog("AllFruits: " .. reason .. " | hop thường")
		return {}
	end
	local url = "https://realkidapi.online/api.php?placeId=" .. tostring(game.PlaceId) .. "&target=AllFruits"
	SetStatus("5/5 Tìm server", "Kiểm tra báo cáo AllFruits...", "info")
	local done, reply = false, nil
	task.spawn(function()
		local ok, result = pcall(function()
			if httpRequest then return httpRequest({Url = url, Method = "GET"}) end
			return game:HttpGet(url)
		end)
		if ok then reply = result end
		done = true
	end)
	local deadline = tick() + 2
	while not done and not stopRequested and tick() < deadline do task.wait(0.05) end
	if stopRequested then return {} end
	if not done then return fallback("quá 2s", 60) end
	local body = reply
	if type(reply) == "table" then
		local status = tonumber(reply.StatusCode or reply.Status)
		if status and status ~= 200 then
			return fallback("HTTP " .. status, (status == 403 or status == 429) and 600 or 60)
		end
		body = reply.Body
	end
	if type(body) ~= "string" or #body > 262144 then return fallback("phản hồi lỗi", 60) end
	local ok, rows = pcall(function() return HttpService:JSONDecode(body) end)
	if not ok or type(rows) ~= "table" or rows.error or rows.status == 403 then
		return fallback("không có danh sách", 60)
	end

	local reports, count = {}, 0
	local cache, unresolved = nil, 0
	now = os.time()
	for i = 1, math.min(#rows, 256) do
		local row = rows[i]
		if type(row) ~= "table" then continue end
		if row.placeId ~= nil and tonumber(row.placeId) ~= game.PlaceId then continue end
		local stamp = tonumber(row.updated_at)
		if not stamp then continue end
		if stamp >= 1e12 then stamp = math.floor(stamp / 1000) end
		if stamp > now + 5 or now - stamp > CONFIG.FruitReportMaxAge then continue end
		local value = row.jobId
		local id = ValidJobId(value)
		if not id and type(value) == "string" and value:sub(1, 8) == "REALKID_" then
			cache = cache or {}
			id = fn4(cache, value, row.serverInstanceId, env.FRHResolveRealKid)
			if not id then unresolved += 1 end
		end
		if not id or id == game.JobId:lower() then continue end
		local prev = reports[id]
		if prev and prev.stamp >= stamp then continue end
		if not prev then count += 1 end
		reports[id] = {stamp = stamp, Count = tonumber(row.player_count), Max = Players.MaxPlayers}
	end
	if count == 0 then
		if unresolved > 0 then return fallback("REALKID chưa có JobId hợp lệ", 600) end
		return fallback("không có tin mới")
	end
	AddLog("AllFruits: " .. count .. " báo cáo mới" .. (unresolved > 0 and (" | bỏ qua " .. unresolved .. " mã") or ""))
	return reports
end

local function FruitCandidates(reports, visited, blocked, maxPlayers)
	local now = os.time()
	for id, info in pairs(reports) do
		if now - info.stamp > CONFIG.FruitReportMaxAge then reports[id] = nil end
	end
	local choices = BuildCandidates(reports, visited, maxPlayers, blocked)
	table.sort(choices, function(a, b)
		return reports[a.JobId].stamp > reports[b.JobId].stamp
	end)
	return choices
end

local function ReadyToHop()
	if stopRequested then return false end
	if IsRaidTimerActive() then
		SetStatus("TẠM DỪNG", "Đồng hồ Raid đang bật, không đổi server.", "warn")
		return false
	end
	if not IsCharacterAlive() or not LocalPlayer:FindFirstChild("Backpack") then
		SetStatus("TẠM DỪNG", "Chưa kiểm tra được túi, không đổi server.", "warn")
		return false
	end
	if #GetPhysicalFruitsInBag() > 0 then
		SetStatus("TẠM DỪNG", "Còn trái trong túi, không đổi server.", "warn")
		SendTelegram("⚠️ Còn trái trong túi, dừng đổi server để giữ trái!")
		return false
	end
	return true
end

local function HopToNextServer()
	MarkServerVisited(game.JobId)
	local visited = LoadVisitedServers()
	local maxPlayers = Players.MaxPlayers or 12
	local queued = false
	local originalJob = game.JobId
	local watch, blocked, failures = WatchHop(), {}, 0
	local useDirect = false
	local reports = FetchFruitReports()

	while not stopRequested do
		local sb
		local source = "AllFruits"
		local candidates = FruitCandidates(reports, visited, blocked, maxPlayers)
		if #candidates > 0 then
			sb = ReplicatedStorage:FindFirstChild("__ServerBrowser")
		else
			if next(reports) then
				AddLog("AllFruits: không còn server phù hợp | hop thường")
				reports = {}
			end
			SetStatus("5/5 Đổi server", "Đang lấy danh sách server...", "info")
			local servers, diag
			sb, servers, diag = FetchServerList(visited, blocked, maxPlayers)
			if stopRequested then
				return
			end

			source = "SB"
			candidates = BuildCandidates(servers, visited, maxPlayers, blocked)

			if #candidates == 0 and next(servers) ~= nil then
				candidates = BuildCandidates(servers, {}, maxPlayers, blocked)
			end

			-- Fallback sang Roblox Public Servers API neu __ServerBrowser tra rong/loi
			if #candidates == 0 then
				local detail = diag.sampleErr or diag.sampleType or ("ok=" .. diag.ok .. ",raw=" .. diag.raw)
				AddLog("SB trống (" .. tostring(detail) .. "), thử API Roblox")
				local apiServers, apiErr = FetchRobloxPublicServers()
				if stopRequested then
					return
				end
				source = "API"
				candidates = BuildCandidates(apiServers, visited, maxPlayers, blocked)
				if #candidates == 0 and next(apiServers) ~= nil then
					candidates = BuildCandidates(apiServers, {}, maxPlayers, blocked)
				end
				if #candidates == 0 then
					local reason = apiErr or ("API raw=0")
					SetStatus("5/5 Đổi server", "Không lấy được server (" .. tostring(reason) .. ")", "warn")
					AddLog("API Roblox trống: " .. tostring(reason))
					task.wait(CONFIG.HopRetryDelay)
					continue
				end
			end
		end

		local minSeen, maxSeen = math.huge, -1
		for _, c in ipairs(candidates) do
			if c.Count >= 0 then
				if c.Count < minSeen then minSeen = c.Count end
				if c.Count > maxSeen then maxSeen = c.Count end
			end
		end
		if maxSeen >= 0 then
			AddLog(string.format("Tìm thấy %d server [%s] (%d-%d/%d)", #candidates, source, minSeen, maxSeen, maxPlayers))
		end

		if source == "AllFruits" then
			AddLog("Ưu tiên tin mới nhất: " .. math.max(0, os.time() - reports[candidates[1].JobId].stamp) .. "s trước")
		elseif CONFIG.PreferLowPlayers then
			table.sort(candidates, function(a, b)
				local ca = a.Count >= 0 and a.Count or 999
				local cb = b.Count >= 0 and b.Count or 999
				return ca < cb
			end)
		else
			for i = #candidates, 2, -1 do
				local j = math.random(1, i)
				candidates[i], candidates[j] = candidates[j], candidates[i]
			end
		end

		if game.JobId ~= originalJob or LocalPlayer.Parent ~= Players then return end
		if HopPrompt() then
			SetStatus("TẠM DỪNG (Hop)", "Kiểm tra thông báo Roblox trước khi hop.", "warn")
			return
		end
		for _, target in ipairs(candidates) do
			if not ReadyToHop() then return end

			if not queued then
				local reason
				queued, reason = QueueSelfOnTeleport()
				if not queued then
					SetStatus("TẠM DỪNG (Hop)", reason, "warn")
					AddLog("Không hop: " .. reason)
					return
				end
			end
			if not ReadyToHop() then return end

			visited[target.JobId] = os.time()
			MarkServerVisited(target.JobId)

			local countTxt = target.Count >= 0 and (tostring(target.Count) .. "/" .. maxPlayers) or "?"
			SetStatus("5/5 Đổi server", string.format("[%s] Nhảy tới %s (%s)...", source, target.JobId:sub(1, 8), countTxt), "info")
			AddLog(string.format("Hop [%s] %s (%s)", source, target.JobId:sub(1, 8), countTxt))

			local req = {id = target.JobId}
			watch.active = req
			-- A returned call is not confirmation that Roblox has joined the server.
			task.spawn(function()
				if stopRequested or watch.active ~= req then return end
				local ok, err = pcall(function()
					if sb and not useDirect then
						return sb:InvokeServer("teleport", target.JobId)
					end
					TeleportService:TeleportToPlaceInstance(game.PlaceId, target.JobId, LocalPlayer)
				end)
				if not ok or err == false then
					req.failed = true
					req.code = HopCode(err) or req.code
				end
			end)
			local code, reason = WaitForHop(req, originalJob)
			watch.active = nil
			if stopRequested or game.JobId ~= originalJob or LocalPlayer.Parent ~= Players then return end
			if not code then
				if reason then
					SetStatus("TẠM DỪNG (Hop)", reason, "warn")
					AddLog(reason)
				end
				return
			end
			-- The reload remains queued until a successful transfer.
			blocked[target.JobId] = tick() + 180
			failures += 1
			useDirect = true
			local label = code == "FAILED" and "Không kết nối được" or "Lỗi " .. code
			AddLog(string.format("%s | %s | lần %d/3", label, target.JobId:sub(1,8), failures))
			if failures >= 3 then
				SetStatus("TẠM DỪNG (Hop)", label .. " | 3 lần thất bại. Kiểm tra mạng Cloud Phone.", "err")
				return
			end
			local delay = 5 * failures
			SetStatus("5/5 Đổi server", label .. " | Thử server khác sau " .. delay .. "s", "warn")
			local retryAt = tick() + delay
			while tick() < retryAt and not stopRequested do task.wait(0.25) end
			if stopRequested or game.JobId ~= originalJob or LocalPlayer.Parent ~= Players then return end
			if HopPrompt() then
				SetStatus("TẠM DỪNG (Hop)", "Kiểm tra thông báo Roblox trước khi thử lại.", "warn")
				return
			end
			-- Re-fetch rather than trusting stale occupancy data.
			break
		end
	end
end

-- ============================================================================
-- 9. LUONG CHINH
-- ============================================================================
math.randomseed(os.time())

task.spawn(function()
	while not stopRequested do
		UpdateUIStats(#GetPhysicalFruitsInBag())
		task.wait(1)
	end
end)

local function Main()
	local okJoin, errJoin = JoinTeam()
	if stopRequested then
		return
	end
	if not okJoin then
		local detail = "Chưa vào game: " .. errJoin
		SetStatus("LỖI KHỞI ĐỘNG", detail, "err")
		AddLog(detail)
		SendTelegram("⚠️ " .. detail)
		return
	end

	if IsRaidTimerActive() then
		SetStatus("TẠM DỪNG", "Đang Raid. Chạy lại sau khi kết thúc.", "warn")
		return
	end

	if World3 and CONFIG.UseSea3Portals then
		CheckSea3PortalUnlock()
	end

	SetStatus("2/5 Chờ tải map", string.format("Chờ %.1fs để trái rơi hiện ra...", CONFIG.FruitScanWait), "info")
	task.wait(CONFIG.FruitScanWait)
	if stopRequested then
		return
	end

	if IsRaidTimerActive() then
		SetStatus("TẠM DỪNG", "Đang Raid, không nhặt trái.", "warn")
		return
	end
	local picked = CollectAllFruits()
	if stopRequested then return end
	if IsRaidTimerActive() then
		SetStatus("TẠM DỪNG", "Đang Raid, đã dừng nhặt trái.", "warn")
		return
	end
	local status = ProcessBagFruits()
	if status ~= "NONE" and status ~= "OK" then return end

	if status == "NONE" and not picked then
		AddLog("Server không có trái rơi")
		if CONFIG.NotifyOnNoFruit then
			SendTelegram(string.format("🔎 Server %s (Sea %d) khong co trai nao.", game.JobId, CURRENT_SEA))
		end
	end

	if ReadyToHop() then HopToNextServer() end
end

local okMain, errMain = pcall(Main)
stopRequested = true
CleanupConnections()
for _, conn in ipairs(charConns) do
	conn:Disconnect()
end
table.clear(charConns)
StopTween()
local character = LocalPlayer.Character
local root = character and character:FindFirstChild("HumanoidRootPart")
local clip = root and root:FindFirstChild("FruitHopBodyClip")
if clip then
	clip:Destroy()
end
if env.FruitRaidHopRunning == runToken then
	env.FruitRaidHopRunning = nil
end

if not okMain then
	SetStatus("LỖI RUNTIME", tostring(errMain), "err")
	AddLog("Lỗi: " .. tostring(errMain))
	SendTelegram("❌ Script gap loi: " .. tostring(errMain))
end
