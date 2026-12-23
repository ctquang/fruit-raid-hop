--[[
	Fruit Hunter + Telegram + Auto Raid + Server Hop (Standalone + Status UI)
	Rut gon va viet lai sach se dua tren sv.lua (khong dung UI lib ngoai, khong link la).

	HUONG DAN:
	1. Dien Bot Token va Chat ID Telegram o muc CONFIG ben duoi (khong share file nay khi da dien token!).
	2. Chep file vao thu muc "workspace" (ten: fruit_raid_hop.lua) HOAC "autoexec" cua executor (neu dung autoexec, dat UseAutoExec = true).
	3. Chay o Sea 2 hoac Sea 3 neu muon tu di Raid khi trung trai <= 2M.
]]

-- ============================================================================
-- 1. CAI DAT (CHI CAN CHINH TRONG KHU NAY)
-- ============================================================================
local SCRIPT_VERSION = "PC1.18"
local CONFIG = {
	TelegramBotToken = "DIEN_BOT_TOKEN_VAO_DAY", -- Vi du: "123456789:AAH..."
	TelegramChatID   = "DIEN_CHAT_ID_VAO_DAY",   -- Vi du: "987654321"

	TweenSpeed          = 190,                   -- Toc do bay mac dinh tu sv.lua (kep trong 150..200)
	UsePortalC          = true,  -- Chi nhat trai / den phong truoc Raid
	PortalMinDistance   = 1500,
	PortalTimeout       = 5,
	UseSea3Portals      = true,                  -- Sea 3: check cong da mo chua va di qua cong cho nhanh
	KeepFruitAbovePrice = 2000000,               -- Trai trung > 2,000,000 Beli (hoac chua ro gia) -> giu lai & dung hop
	RaidChip            = "Flame",               -- "Flame", "Ice", "Quake", "Light", "Dark", "Spider", "Rumble", "Magma", "Buddha", "Sand", "Phoenix", "Dough", hoac "Auto"
	WeaponType          = "Melee",               -- "Melee", "Sword", "Blox Fruit", "Gun"
	FarmHeight          = 25,                    -- Do cao bay tren dau quai khi danh Raid
	AutoBuso            = true,                  -- Tu bat Haki Vu Trang (Buso) khi vao game va trong Raid
	RemoteRaid          = true,                  -- Thu mua chip + bam nut Raid tu xa; that bai moi bay toi phong Raid
	RaidKillAura        = true,                  -- Kill Aura dao 4-5 (chi chay sethiddenproperty khi UseUnsafeSimulationRadius = true)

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
	UseUnsafeSimulationRadius = false,                 -- false de tranh vang game/kick do sethiddenproperty
	DataFolder                = "FruitRaidHop",
	UseAutoExec               = false, -- Chi bat neu executor da tu chay file sau moi lan hop
	ScriptFileName            = "fruit_raid_hop.lua",  -- Ten file luu trong thu muc workspace cua executor
	RemoteUrl                 = "https://raw.githubusercontent.com/ctquang/fruit-raid-hop/main/fruit_raid_hop.lua",
}

local env = (type(getgenv) == "function" and getgenv()) or _G
if type(env.FRUIT_CFG) == "table" then
	for k, v in pairs(env.FRUIT_CFG) do
		if CONFIG[k] ~= nil and type(v) == type(CONFIG[k]) then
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
	warn("[FruitRaidHop] Script chi ho tro Sea 1, Sea 2, Sea 3 Blox Fruits.")
	return
end

local runToken = (game.JobId ~= "" and game.JobId) or ("LOCAL_" .. tostring(game.PlaceId))
if env.FruitRaidHopRunning == runToken then
	warn("[FruitRaidHop] Script dang chay o server nay roi.")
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

local CommF_ -- Resolve after the status UI is visible, with a bounded wait.

local World1 = CURRENT_SEA == 1
local World2 = CURRENT_SEA == 2
local World3 = CURRENT_SEA == 3

-- Trang thai dieu khien chung (UI + vong lap)
local stopRequested = false
local activeConns   = {}
local stats = {
	stored = 0,
	dup    = 0,
	raided = 0,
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
	local pCount, pMax = #Players:GetPlayers(), Players.MaxPlayers or 12
	local speed = GetSafeTweenSpeed()
	if UI.players ~= pCount or UI.cap ~= pMax or UI.speed ~= speed or UI.bag ~= bagCount then
		UI.players, UI.cap, UI.speed, UI.bag = pCount, pMax, speed, bagCount
		local job = game.JobId ~= "" and game.JobId:sub(1, 8) or "—"
		UI.MetaLbl.Text = string.format("%s   •   %d/%d người   •   Bay %d   •   Túi %d", job, pCount, pMax, speed, bagCount or 0)
	end
	if UI.stored ~= stats.stored or UI.dup ~= stats.dup or UI.raided ~= stats.raided or UI.tg ~= stats.tgText then
		UI.stored, UI.dup, UI.raided, UI.tg = stats.stored, stats.dup, stats.raided, stats.tgText
		UI.StatsLbl.Text = string.format("Cất %d   •   Trùng %d   •   Raid %d   •   TG: %s", stats.stored, stats.dup, stats.raided, stats.tgText)
	end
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
	print("[FruitRaidHop] " .. line)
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
	if not UI.StepLbl then return end
	local step, detail = tostring(stepText or ""), tostring(detailText or "")
	if UI.StepLbl.Text ~= step then
		UI.StepLbl.Text = step
		local n = tonumber(step:match("^([1-6])/6"))
		if UI.Progress and n then UI.Progress.Size = UDim2.new(n / 6, 0, 1, 0) end
	end
	if UI.DetailLbl.Text ~= detail then UI.DetailLbl.Text = detail end
	local color = STATE_COLORS[level or "info"] or STATE_COLORS.info
	if UI.Dot.BackgroundColor3 ~= color then
		UI.Dot.BackgroundColor3 = color
		UI.StepLbl.TextColor3 = color
		if UI.Progress then UI.Progress.BackgroundColor3 = color end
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
		local old = parent:FindFirstChild("FruitRaidHopUI")
		if old then
			old:Destroy()
		end

		local gui = Instance.new("ScreenGui")
		gui.Name = "FruitRaidHopUI"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		gui.Parent = parent

		local frame = Instance.new("Frame")
		frame.Name = "Main"
		frame.Size = UDim2.new(0, 320, 0, 236)
		frame.Position = UDim2.new(0, 10, 0, 64)
		frame.BackgroundColor3 = Color3.fromRGB(15, 21, 32)
		frame.BackgroundTransparency = 0.04
		frame.BorderSizePixel = 0
		frame.Active = true
		frame.Draggable = true -- Keo tha bang chuot/cham tren hau het executor
		frame.Parent = gui
		MakeCorner(frame, 10)

		local scale = Instance.new("UIScale")
		scale.Parent = frame
		local camera = workspace.CurrentCamera
		if camera then
			local function resize()
				local v = camera.ViewportSize
				if v.X > 20 and v.Y > 74 then
					scale.Scale = math.min(1, (v.X - 20) / 320, (v.Y - 74) / 236)
				end
			end
			resize()
			TrackConn(camera:GetPropertyChangedSignal("ViewportSize"):Connect(resize))
		end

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

		local rail = Instance.new("Frame")
		rail.Position = UDim2.new(0, 10, 1, 1)
		rail.Size = UDim2.new(1, -20, 0, 2)
		rail.BorderSizePixel = 0
		rail.BackgroundColor3 = Color3.fromRGB(40, 51, 71)
		rail.Parent = header
		local progress = Instance.new("Frame")
		progress.Size = UDim2.new(0, 0, 1, 0)
		progress.BorderSizePixel = 0
		progress.BackgroundColor3 = STATE_COLORS.info
		progress.Parent = rail
		UI.Progress = progress

		local dot = Instance.new("Frame")
		dot.Size = UDim2.new(0, 10, 0, 10)
		dot.Position = UDim2.new(0, 12, 0.5, -5)
		dot.BackgroundColor3 = STATE_COLORS.info
		dot.BorderSizePixel = 0
		dot.Parent = header
		MakeCorner(dot, 5)

		local title = MakeLabel(header, UDim2.new(0, 28, 0, 0), UDim2.new(0, 88, 1, 0), 13, Color3.fromRGB(255, 255, 255), Enum.Font.GothamBold)
		title.Text = string.format("FRH • Sea %d", CURRENT_SEA)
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
		for _, label in ipairs({ stepLbl, metaLbl, statsLbl }) do
			label.TextWrapped = false
			label.TextTruncate = Enum.TextTruncate.AtEnd
		end
		logLbl.TextTruncate = Enum.TextTruncate.AtEnd

		local collapsed = false
		minBtn.MouseButton1Click:Connect(function()
			collapsed = not collapsed
			body.Visible = not collapsed
			rail.Visible = not collapsed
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
		warn("[FruitRaidHop] Khong tao duoc UI:", err)
	end
end

CreateStatusUI()
SetStatus("Khởi động", "Đang chuẩn bị vào server...", "info")
AddLog("Fruit Raid Hop | Version " .. SCRIPT_VERSION)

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
	if not readfile then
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

local function MarkServerVisited(jobId, map)
	if not jobId or jobId == "" then
		return
	end
	map[jobId] = os.time()
	if writefile then
		pcall(function()
			EnsureDataFolder()
			writefile(VISITED_FILE, HttpService:JSONEncode(map))
		end)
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
	SetStatus("1/6 Hải Quân", reason, "info")
	while tick() < deadline and not stopRequested do
		if IsMarine() then
			local waiting = GetStartupWaitReason()
			if not waiting then
				AddLog("Đã vào Hải Quân, nhân vật và bản đồ sẵn sàng")
				return true
			end
			reason = waiting
			SetStatus("1/6 Hải Quân", reason, "info")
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
					SetStatus("1/6 Hải Quân", reason, "warn")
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
-- 6. DONG CO BAY (TWEEN + NOCLIP + BODYCLIP TACH RIENG HOVER CHO RAID)
-- ============================================================================
local TpGhost = workspace:FindFirstChild("_FruitRaidTpGhost")
if not TpGhost then
	TpGhost = Instance.new("Part")
	TpGhost.Name = "_FruitRaidTpGhost"
	TpGhost.Size = Vector3.new(1, 1, 1)
	TpGhost.Anchored = true
	TpGhost.CanCollide = false
	TpGhost.CanTouch = false
	TpGhost.Transparency = 1
	TpGhost.Parent = workspace
end

local currentTween = nil
local isTweening   = false
local isHovering   = false -- Giu BodyClip/NoClip khi lo lung danh Raid, khong bi rot giua tick
local inRaidActive = false -- Khong dung cong Sea 3 khi dang o trong dao Raid
-- Entry hold is passive: no position writes, no collision changes, no old tween.
local raidEntryHold = false
local raidLabRoute = nil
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
	if not (isTweening or isHovering) then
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
		local clip = hrp and hrp:FindFirstChild("FruitRaidBodyClip")
		if clip then clip:Destroy() end
		return
	end

	if isTweening or isHovering or raidEntryHold then
		local bc = hrp:FindFirstChild("FruitRaidBodyClip")
		if not bc then
			bc = Instance.new("BodyVelocity")
			bc.Name = "FruitRaidBodyClip"
			bc.Velocity = Vector3.zero
			bc.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
			bc.Parent = hrp
		end
		if isTweening then
			-- A server relocation can arrive between two 120 ms movement checks.
			if raidLabRoute and (raidLabRoute.jumped or (hrp.Position - TpGhost.Position).Magnitude > 300) then
				raidLabRoute.jumped = true
				return
			end
			hrp.CFrame = CFrame.new(TpGhost.Position) * hrp.CFrame.Rotation
			hrp.AssemblyLinearVelocity = Vector3.zero
		end
	else
		local bc = hrp:FindFirstChild("FruitRaidBodyClip")
		if bc then
			bc:Destroy()
		end
	end
end))

local function StopTween(keepHover)
	isTweening = false
	if not keepHover then
		isHovering = false
		raidEntryHold = false
	end
	if currentTween then
		pcall(function()
			currentTween:Cancel()
		end)
		currentTween = nil
	end
	if not keepHover then
		for part, orig in pairs(noclipParts) do
			if part.Parent then
				part.CanCollide = orig
			end
		end
	end
end

local function HoldRaidEntry()
	if raidEntryHold and not isTweening and not isHovering then return end
	StopTween(false)
	raidEntryHold = true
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

-- PC1.12: dung dung menu PlayerGui.Main.Gateway + danh sach dao tu balala.txt (L14869-L15040, L20077-L20099).
local PORTAL_GATEWAY_POINTS = {
	[1] = {
		["Colosseum"]       = Vector3.new(-2143.4133, 152.07433, -3025.5461),
		["Desert"]          = Vector3.new(1330.683, 103.55368, 4489.306),
		["Fountain"]        = Vector3.new(5420.3364, 431.04068, 4396.387),
		["Jungle"]          = Vector3.new(-1340.2195, 136.02054, -101.374214),
		["Marine Fortress"] = Vector3.new(-5180.2383, 281.34344, 4383.0317),
		["Middle Town"]     = Vector3.new(-703.1675, 9.5518875, 1575.1864),
		["Pirate Village"]  = Vector3.new(-807.6621, 27.802052, 4119.3013),
		["Prison"]          = Vector3.new(5270.5693, 163.50847, 844.7282),
		["Sky"]             = Vector3.new(-4808.769, 721.32635, -2668.8179),
		["Snow"]            = Vector3.new(1394.464, 39.044888, -1321.639),
		["Starter Island"]  = Vector3.new(1038.2997, 112.136505, 1287.8345),
		["Starter Marine"]  = Vector3.new(-3096.5193, 231.44356, 2087.5193),
		["Underwater"]      = Vector3.new(61147.977, 20.57084, 1366.0984),
		["Upper Sky"]       = Vector3.new(-7950.0366, 5815.6846, -1968.3374),
		["Volcano"]         = Vector3.new(-5513.9785, 64.494316, 8577.4),
	},
	[2] = {
		["Cafe"]          = Vector3.new(-382, 74, 356),
		["Colosseum"]     = Vector3.new(-1836, 46, 1642),
		["Dark Arena"]    = Vector3.new(3948, 13, -3479),
		["Docks 1"]       = Vector3.new(-923, 8, 1810),
		["Docks 2"]       = Vector3.new(-13, 39, 2708),
		["Docks 3"]       = Vector3.new(-1944, 9, -2594),
		["Docks 4"]       = Vector3.new(-5798, 1, -5021),
		["Doghouse"]      = Vector3.new(-1984, 125, -82),
		["Graveyard"]     = Vector3.new(-5710, 126, -775),
		["Haunted Ship"]  = Vector3.new(937, 125, 32879),
		["Lab"]           = Vector3.new(-5542, 335, -5924),
		["Lava"]          = Vector3.new(-5280, 7, -5618),
		["Mansion"]       = Vector3.new(-494, 339, 593),
		["Raid"]          = Vector3.new(-6503, 251, -4495),
		["Remote"]        = Vector3.new(4766, 8, 2911),
		["Skull"]         = Vector3.new(-2956.2434, 123.39932, -9981.069),
		["Snow"]          = Vector3.new(1210, 429, -4663),
		["Winter Castle"] = Vector3.new(5544.718, 60.139385, -6359.089),
	},
	[3] = {
		["Cake Land"]       = Vector3.new(-2098.9705, 76.39494, -12128.359),
		["Chocolate Land"]  = Vector3.new(379.13962, 130.206, -12720.84),
		["Great Tree"]      = Vector3.new(4345.0938, 575.0524, -6159.0044),
		["Haunted Castle"]  = Vector3.new(-9515.001, 149.18877, 5534.0503),
		["Hydra Arena"]     = Vector3.new(5020.946, 174.08646, -2011.185),
		["Hydra Town"]      = Vector3.new(5288.6216, 1011.6528, 392.4297),
		["Ice Cream Land"]  = Vector3.new(-917.5485, 63.364143, -10858.696),
		["Peanut Land"]     = Vector3.new(-2037.8002, 13.651118, -9948.202),
		["Port"]            = Vector3.new(-342.43436, 23.831549, 5547.3457),
		["Sea Castle"]      = Vector3.new(-5502.1787, 323.6709, -2863.4617),
		["Tiki Outpost"]    = Vector3.new(-16456.463, 530.25195, 436.2318),
		["Turtle Center"]   = Vector3.new(-12007.9795, 339.1555, -9178.58),
		["Turtle Entrance"] = Vector3.new(-10163.965, 340.29028, -8320.768),
		["Turtle Mansion"]  = Vector3.new(-12538.422, 339.3936, -7817.071),
		["Turtle Mountain"] = Vector3.new(-12856.613, 852.7536, -10715.23),
	},
}

local portalReadyAt = 0
local function WarpAllowed()
	if not CONFIG.UsePortalC or stopRequested or inRaidActive or isHovering or raidEntryHold then
		return false
	end
	if not PORTAL_GATEWAY_POINTS[CURRENT_SEA] then
		return false
	end
	local active, known = IsRaidTimerActive()
	return known and not active
end

local function WarpKey(name)
	return (tostring(name or ""):lower():gsub("<.->", ""):gsub("[%s%p]", ""))
end

local function PickBestGatewayDest(startPos, targetPos)
	local points = PORTAL_GATEWAY_POINTS[CURRENT_SEA]
	if not points then return nil, nil end
	local directDist = (targetPos - startPos).Magnitude
	local bestKey, bestPos, bestDist = nil, nil, directDist - 500
	for key, pos in pairs(points) do
		local d = (targetPos - pos).Magnitude
		if d < bestDist then
			bestKey, bestPos, bestDist = key, pos, d
		end
	end
	return bestKey, bestPos
end

local function IsPortalCSkillReady(gui, toolName)
	local main = gui and gui:FindFirstChild("Main")
	local skills = main and main:FindFirstChild("Skills")
	local panel = skills and (skills:FindFirstChild(toolName) or skills:FindFirstChild("Portal-Portal") or skills:FindFirstChild("Portal"))
	local slot = panel and panel:FindFirstChild("C")
	if not slot then return true, nil end
	local title = slot:FindFirstChild("Title")
	if title and title:IsA("TextLabel") and title.TextColor3 ~= Color3.new(1, 1, 1) then
		return false, slot, "ô C chưa sẵn sàng"
	end
	local cd = slot:FindFirstChild("Cooldown")
	if cd and cd:IsA("GuiObject") then
		local zeroSize = (cd.Size == UDim2.new(0, 0, 1, -1) or cd.Size == UDim2.new(1, 0, 1, -1))
		if not zeroSize and cd.Visible and cd.AbsoluteSize.X > 1 then
			return false, slot, "chiêu C đang hồi"
		end
	end
	return true, slot
end

local function FindGatewayButton(gateway, destKey)
	local content = gateway:FindFirstChild("MainContent")
	local scroller = content and content:FindFirstChild("ScrollingFrame")
	if not scroller then return nil end
	local exact = scroller:FindFirstChild(destKey)
	if exact and exact:IsA("GuiButton") then return exact end
	local wanted = WarpKey(destKey)
	for _, child in ipairs(scroller:GetChildren()) do
		if child:IsA("GuiButton") then
			if WarpKey(child.Name) == wanted then return child end
			if child:IsA("TextButton") and WarpKey(child.Text) == wanted then return child end
		end
	end
	return nil
end

-- Read mastery from the fruit tool, not the skill label (the unlock requirement).
local PORTAL_C_MASTERY = 200
local function PortalLevel(raw)
	if type(raw) ~= "number" and type(raw) ~= "string" then return nil end
	local n = tonumber(raw)
	if n and n > 0 and n < math.huge and n % 1 == 0 then return n end
end

local function AwaitPortalTool(char, hum, limit, abortFn)
	local function findTool(container)
		if not container then return nil end
		for _, name in ipairs({"Portal-Portal", "Portal"}) do
			local obj = container:FindFirstChild(name)
			if obj and obj:IsA("Tool") then return obj end
		end
	end
	-- Tool and Level can replicate in different frames after a hop.
	local untilTime = math.min(limit, tick() + 1.2)
	while WarpAllowed() and tick() < limit and LocalPlayer.Character == char
		and hum.Health > 0 and not (abortFn and abortFn()) do
		local bp = LocalPlayer:FindFirstChild("Backpack")
		local tool = findTool(char) or findTool(bp)
		local level = tool and tool:FindFirstChild("Level")
		local value = level and level:IsA("ValueBase") and PortalLevel(level.Value) or nil
		local attr = tool and PortalLevel(tool:GetAttribute("Level")) or nil
		local mastery = value or attr
		local conflict = value and attr and (value >= PORTAL_C_MASTERY) ~= (attr >= PORTAL_C_MASTERY)
		if mastery and mastery >= PORTAL_C_MASTERY and not conflict then
			return tool, bp
		end
		local remaining = untilTime - tick()
		if remaining <= 0 then
			if not tool then
				AddLog("Portal C: chưa tìm thấy công cụ Portal")
			elseif conflict then
				AddLog(string.format("Portal C: mastery chưa đồng bộ (Level %d, thuộc tính %d)", value, attr))
			elseif not mastery then
				AddLog("Portal C: chưa đọc được mastery, bay thường")
			else
				AddLog(string.format("Portal C: mastery đọc được %d/%d", mastery, PORTAL_C_MASTERY))
			end
			break
		end
		task.wait(math.min(0.1, remaining))
	end
	return nil
end

local function TryPortalC(target, abortFn, deadline)
	if not WarpAllowed() or tick() < portalReadyAt then return end
	local alive, char, hrp, hum = IsCharacterAlive()
	if not alive or (target - hrp.Position).Magnitude < CONFIG.PortalMinDistance then return end
	local data = LocalPlayer:FindFirstChild("Data")
	local fruit = data and data:FindFirstChild("DevilFruit")
	if not fruit or not (fruit.Value == "Portal-Portal" or fruit.Value == "Portal") then return end

	local bestKey, bestPos = PickBestGatewayDest(hrp.Position, target)
	if not bestKey then return end

	local limit = math.min(deadline, tick() + math.clamp(CONFIG.PortalTimeout, 1, 12))
	local tool, bp = AwaitPortalTool(char, hum, limit, abortFn)
	if not tool then return end

	local gui = LocalPlayer:FindFirstChild("PlayerGui")
	local main = gui and gui:FindFirstChild("Main")
	if not main then return end
	local gateway = main:FindFirstChild("Gateway")
	if gateway and gateway.Visible then return end -- Don't close or reuse a user's menu.
	local user = game:GetService("UserInputService")
	local function safe()
		return WarpAllowed() and tick() < limit and hum.Health > 0
			and LocalPlayer.Character == char and not (abortFn and abortFn())
			and not user:GetFocusedTextBox() and not GuiService.MenuIsOpen
	end
	if not safe() then return end
	local available, input = pcall(function() return user:CreateVirtualInput() end)
	if not available or not input then
		AddLog("Portal C: không có VirtualInput, bay thường")
		return
	end
	local touch = user.TouchEnabled and not user.KeyboardEnabled
	local function press(button)
		if not button.Visible or button.AbsoluteSize.X < 1 or button.AbsoluteSize.Y < 1 then return false end
		local p = button.AbsolutePosition + button.AbsoluteSize * 0.5
		-- Decorative HUD frames may be layered above a clickable destination.
		local hit = false
		for _, obj in ipairs(gui:GetGuiObjectsAtPosition(p.X, p.Y)) do
			if obj == button or obj:IsDescendantOf(button) then hit = true break end
			if obj.Active or obj:IsA("GuiButton") or obj:IsA("TextBox") then break end
		end
		if not hit or not safe() then return false end
		local pos = input.ScreenInsets == Enum.ScreenInsets.None and p + GuiService:GetGuiInset() or p
		if touch then
			input:SendTouch(1, Enum.UserInputState.Begin, pos)
			task.wait(0.07)
			input:SendTouch(1, safe() and Enum.UserInputState.End or Enum.UserInputState.Cancel, pos)
		else
			input:SendMouseButton(pos, Enum.UserInputType.MouseButton1, true, 0)
			task.wait(0.05)
			input:SendMouseButton(pos, Enum.UserInputType.MouseButton1, false, 0)
		end
		return true
	end

	local previous = char:FindFirstChildOfClass("Tool")
	local function cast()
		StopTween(false)
		if tool.Parent ~= char then hum:EquipTool(tool) end
		local equipLimit = math.min(limit, tick() + 0.8)
		local ready, slot, reason
		repeat
			task.wait(0.06)
			if not safe() then return end
			ready, slot, reason = IsPortalCSkillReady(gui, tool.Name)
		until (tool.Parent == char and slot and ready and tool.Enabled) or tick() >= equipLimit
		if tool.Parent ~= char or not slot then AddLog("Portal C: chưa tải ô C") return end
		if not ready then AddLog("Portal C: " .. reason) return end
		if not tool.Enabled then AddLog("Portal C: công cụ chưa sẵn sàng") return end
		if gateway and gateway.Visible then return end
		if touch then
			if not press(slot) then AddLog("Portal C: ô C bị che, bay thường") return end
		elseif user.KeyboardEnabled then
			input:SendKey(true, Enum.KeyCode.C, false)
			task.wait(0.07)
			input:SendKey(false, Enum.KeyCode.C, false)
		else
			AddLog("Portal C: không có bàn phím hoặc cảm ứng")
			return
		end
		portalReadyAt = tick() + 12

		-- Gateway and its buttons can arrive on different frames.
		local openLimit = math.min(limit, tick() + 3)
		local clicked = false
		while safe() and tick() < openLimit and tool.Parent == char do
			gateway = main:FindFirstChild("Gateway")
			if gateway and gateway.Visible then
				local button = FindGatewayButton(gateway, bestKey)
				if button and press(button) then clicked = true break end
			end
			task.wait(0.08)
		end
		if not clicked then
			if not WarpAllowed() then return end
			if not gateway or not gateway.Visible then
				AddLog("Portal C: Gateway chưa mở, bay thường")
			else
				AddLog("Portal C: chưa thấy hoặc bị che nút '" .. bestKey .. "'")
			end
			return
		end
		AddLog("Portal C: chọn Gateway '" .. bestKey .. "', chờ dịch chuyển...")
		-- An open two-way gate can return a stationary character after ~1.5 s.
		-- Walk a short grounded path only; never overwrite position or player input.
		local function stepClear()
			if hum.MoveDirection.Magnitude > 0.05 or hum.Sit or hum.WalkSpeed <= 0 then return end
			local origin = hrp.Position
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = {char}
			params.RespectCanCollide = true
			local function path(dir)
				local flat = Vector3.new(dir.X, 0, dir.Z)
				if flat.Magnitude < 0.5 then return nil end
				local delta = flat.Unit * 20
				if workspace:Raycast(origin, delta, params) then return nil end
				for i = 1, 4 do
					local floor = workspace:Raycast(origin + delta * (i / 4), Vector3.new(0, -7, 0), params)
					if not floor or floor.Normal.Y < 0.75 or floor.Material == Enum.Material.Water then return nil end
				end
				return origin + delta
			end
			local facing = hrp.CFrame.LookVector
			local outward = origin - bestPos
			local side = Vector3.new(-outward.Z, 0, outward.X)
			local point = path(outward) or path(side) or path(-side) or path(facing)
			if point and safe() then hum:MoveTo(point) end
		end
		local nearSince, stepped
		while safe() do
			task.wait(0.1)
			if not safe() then break end
			if (hrp.Position - bestPos).Magnitude < 500 then
				nearSince = nearSince or tick()
				if not stepped and tick() - nearSince >= 0.2 then
					stepped = true
					stepClear()
				end
				if tick() - nearSince >= 2 then
					AddLog("Portal C: đã tới gần '" .. bestKey .. "'")
					return
				end
			else
				nearSince = nil
			end
		end
		if WarpAllowed() then
			AddLog("Portal C: chưa xác nhận tới '" .. bestKey .. "', bay thường")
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
	if useWarp and allowPortal and not inRaidActive then
		local ok, why = pcall(TryPortalC, targetPos, abortFn, deadline)
		if not ok then AddLog("Portal C: " .. tostring(why)) end
		if inRaidActive or IsRaidTimerActive() then return false, "raid" end
	end

	while tick() < deadline do
		if stopRequested or (abortFn and abortFn()) then
			StopTween(false)
			return false, stopRequested and "stopped" or "aborted"
		end

		local alive, _, hrp, hum = IsCharacterAlive()
		if not alive then
			StopTween(false)
			task.wait(0.5)
			continue
		end

		if hum.Sit then
			hum.Sit = false
			hum.Jump = true
			task.wait(0.1)
		end

		if not inRaidActive and HandleSubmergedTransition(targetPos, hrp) then
			continue
		end

		if World3 and CONFIG.UseSea3Portals and allowPortal and not isHovering and not inRaidActive and tick() >= sea3PortalState.cooldown then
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
			StopTween(false)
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
				StopTween(false)
				return false, stopRequested and "stopped" or "aborted"
			end
			local okAlive, _, curHrp = IsCharacterAlive()
			if not okAlive or tick() >= deadline then
				StopTween(false)
				break
			end
			local curDist = (curHrp.Position - targetPos).Magnitude
			if statusPrefix then
				SetStatus(statusPrefix.step, string.format("%s (còn %dm)", statusPrefix.label, math.floor(curDist)), "info")
			end
			if curDist <= stopRadius then
				StopTween(false)
				curHrp.CFrame = destCF
				return true
			end
		end
	end

	StopTween(false)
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
assert(type(CONFIG.KeepFruitAbovePrice) == "number" and CONFIG.KeepFruitAbovePrice >= 0, "[FruitRaidHop] KeepFruitAbovePrice phai la so >= 0")
assert(type(CONFIG.ScriptFileName) == "string" and CONFIG.ScriptFileName ~= "", "[FruitRaidHop] ScriptFileName khong duoc de trong")
assert(NormalizeFruitKey("  Flame Fruit ") == "flame" and NormalizeFruitKey("Dragon-Dragon") == "dragon", "[FruitRaidHop] Loi chuan hoa ten trai")
assert(FormatBeli(2000000) == "2,000,000 Beli", "[FruitRaidHop] Loi dinh dang Beli")

local function LookupFruitPrice(fruitName)
	local cache = BuildFruitPriceCache()
	return cache[fruitName] or cache[NormalizeFruitKey(fruitName)]
end

local function IsDroppedFruit(inst)
	if not (inst and inst.Parent) then
		return false
	end
	if not (inst:IsA("Tool") or inst:IsA("Model")) then
		return false
	end
	return inst.Name:sub(-6) == " Fruit" or inst.Name == "Fruit "
end

-- Only one fruit is used per pass. Re-evaluate distance after each move.
local function NearestFruit(skipped)
	local _, _, hrp = IsCharacterAlive()
	local myPos = hrp and hrp.Position or Vector3.zero
	local best, handle, distance = nil, nil, math.huge
	for _, child in ipairs(workspace:GetChildren()) do
		if not skipped[child] and IsDroppedFruit(child) then
			local part = child:FindFirstChild("Handle") or child:FindFirstChildWhichIsA("BasePart")
			if part and part:IsA("BasePart") then
				local d = (part.Position - myPos).Magnitude
				if d < distance then best, handle, distance = child, part, d end
			end
		end
	end
	return best, handle, distance
end

local function GetPhysicalFruitsInBag()
	local results = {}
	local char = LocalPlayer.Character
	local bp   = LocalPlayer:FindFirstChild("Backpack")

	for _, container in ipairs({ bp or false, char }) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool") and (child.Name:sub(-6) == " Fruit"
					or child:GetAttribute("OriginalName") ~= nil
					or child:FindFirstChild("EatRemote", true) ~= nil) then
					table.insert(results, child)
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

local function CollectAllFruits(scanUntil)
	local pickedAny = false
	local skipped = {}
	local maxAttempts = 10

	SetStatus("2/6 Quét trái", "Đang quét trái rơi trên bản đồ...", "info")

	for _ = 1, maxAttempts do
		if stopRequested then
			return pickedAny
		end

		local inst, handle, dist = NearestFruit(skipped)
		if not inst and tick() < scanUntil then
			-- Keep the streaming window for late spawns, but don't delay a visible fruit.
			SetStatus("2/6 Chờ tải map", "Đợi trái xuất hiện trên bản đồ...", "info")
			repeat task.wait(math.min(0.2, math.max(0, scanUntil - tick())))
			until stopRequested or tick() >= scanUntil
			if stopRequested then return pickedAny end
			inst, handle, dist = NearestFruit(skipped)
		end
		if not inst then break end
		AddLog("Thấy trái: " .. inst.Name .. " (" .. math.floor(dist) .. "m)")

		local ok, reason = MoveToCFrame(handle.CFrame, 6, 90, function()
			return not (inst and inst.Parent and handle and handle.Parent)
		end, { step = "2/6 Nhặt trái", label = "Bay tới " .. inst.Name }, true, true)

		if ok and inst.Parent and handle.Parent then
			-- Khong dung firetouchinterest de tranh vang game tren mot so executor; cham truc tiep giong sv.lua L8459
			local _, _, hrp = IsCharacterAlive()
			if hrp then
				hrp.CFrame = handle.CFrame * CFrame.new(0, 0.5, 0)
				hrp.AssemblyLinearVelocity = Vector3.zero
			end
			local waitUntil = tick() + 3.0
			while inst.Parent == workspace and tick() < waitUntil and not stopRequested do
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
				pickedAny = true
				AddLog("Đã nhặt: " .. inst.Name)
				task.wait(0.6) -- Cho tool & OriginalName kip dong bo vao tui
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
		SetStatus("3/6 Chờ combat", string.format("Đang dính InCombat, chờ tối đa %ds...", left), "warn")
		task.wait(0.5)
	end
	return false
end

local function ProcessBagFruits()
	local bagFruits = GetPhysicalFruitsInBag()
	UpdateUIStats(#bagFruits)
	if #bagFruits == 0 then
		return "NONE", {}
	end

	local raidQueue = {}

	for _, tool in ipairs(bagFruits) do
		if stopRequested then
			return "STOPPED", raidQueue
		end

		local originalName, price, storeKeys = LookupFruitCanonicalInfo(tool)
		AddLog(string.format("Xử lý túi: %s | attr=%s | gia=%s", tool.Name, tostring(tool:GetAttribute("OriginalName")), FormatBeli(price)))

		-- Neu het 25s van con InCombat thi dung han, khong do thua day kho / dot nham trai
		local combatClear = WaitOutCombat(25)
		if stopRequested then
			return "STOPPED", raidQueue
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
			return "HOLD_COMBAT", raidQueue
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

		SetStatus("3/6 Cất rương", "Đang thử cất " .. originalName .. " (" .. FormatBeli(price) .. ")", "info")

		-- Thu tat ca khoa ten hop le (vd OriginalName, "Flame-Flame", tool.Name)
		local okStore, storeRes = false, nil
		local triedKeys = {}
		for _, key in ipairs(storeKeys) do
			if stopRequested then
				return "STOPPED", raidQueue
			end
			table.insert(triedKeys, key)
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
			return "HOLD_DEAD", raidQueue
		end

		if okStore and not stillHeld then
			stats.stored += 1
			AddLog("Đã cất: " .. originalName .. " (" .. FormatBeli(price) .. ")")
			SetStatus("4/6 Telegram", "Đang báo đã cất " .. originalName, "ok")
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
				return "HOLD_ERROR", raidQueue
			end

			-- Kiem tra xem kho co THUC SU co trai nay chua (tranh dot nham trai moi do loi ten/remote)
			local inChest = IsFruitAlreadyInChest(storeKeys)
			if inChest == false then
				SetStatus("TẠM DỪNG (Store)", "Chưa cất được " .. originalName .. " (kho chưa có)", "err")
				AddLog("Kho chưa có " .. originalName .. ", keys=" .. table.concat(triedKeys, ","))
				SendTelegram(string.format(
					"⚠️ Khong cat duoc trai %s (%s) du kho chua co! Keys=%s | Res=%s -> Da dung de khong mat/dot nham trai!",
					originalName,
					FormatBeli(price),
					table.concat(triedKeys, ", "),
					tostring(storeRes)
				))
				return "HOLD_STORE_UNKNOWN", raidQueue
			end

			stats.dup += 1
			if not price or price > CONFIG.KeepFruitAbovePrice then
				SetStatus("TẠM DỪNG (>2M)", "Giữ trái hiếm: " .. originalName .. " (" .. FormatBeli(price) .. ")", "warn")
				AddLog("GIỮ TRÁI: " .. originalName .. " — dừng hop!")
				SendTelegram(string.format(
					"🚨 TRAI HIEM / CHUA RO GIA (> 2M)!\nTrai: %s\nGia: %s\nTrang thai: Khong cat duoc vao ruong (inChest=%s).\n-> DA TAM DUNG DOI SERVER de giu trai trong tui (%s - Sea %d)!",
					originalName,
					FormatBeli(price),
					tostring(inChest),
					LocalPlayer.Name,
					CURRENT_SEA
				))
				return "HOLD_RARE", raidQueue
			else
				AddLog("Trùng/đầy rương: " .. originalName .. " -> Raid")
				SetStatus("4/6 Telegram", "Trùng " .. originalName .. " -> chuẩn bị Raid", "warn")
				SendTelegram(string.format(
					"📦 Khong cat duoc (day kho / trung trai)\nTrai: %s (%s)\n-> Chuyen sang di Raid (Sea %d | %s)",
					originalName,
					FormatBeli(price),
					CURRENT_SEA,
					LocalPlayer.Name
				))
				table.insert(raidQueue, {
					Tool  = tool,
					Name  = originalName,
					Price = price,
				})
			end
		end
		if UI.Body and UI.Body.Visible then UpdateUIStats(#GetPhysicalFruitsInBag()) end
	end

	return "OK", raidQueue
end

-- ============================================================================
-- 8. DI RAID KHI TRAI BI TRUNG <= 2M BELI (SEA 2 / SEA 3)
-- ============================================================================
local function EquipByToolTip(toolTip)
	local char = LocalPlayer.Character
	if not char then
		return
	end
	local held = char:FindFirstChildOfClass("Tool")
	if held and held.ToolTip == toolTip then
		return held
	end
	local bp = LocalPlayer:FindFirstChild("Backpack")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not (bp and hum) then
		return
	end
	for _, t in ipairs(bp:GetChildren()) do
		if t:IsA("Tool") and t.ToolTip == toolTip then
			hum:EquipTool(t)
			return t
		end
	end
end

local function EquipByName(name)
	local char = LocalPlayer.Character
	local bp   = LocalPlayer:FindFirstChild("Backpack")
	local hum  = char and char:FindFirstChildOfClass("Humanoid")
	if not (char and bp and hum) then
		return false
	end
	if char:FindFirstChild(name) then
		return true
	end
	local t = bp:FindFirstChild(name)
	if t then
		hum:EquipTool(t)
		return true
	end
	return false
end

local function HasChip()
	local char = LocalPlayer.Character
	local bp   = LocalPlayer:FindFirstChild("Backpack")
	return (bp and bp:FindFirstChild("Special Microchip"))
		or (char and char:FindFirstChild("Special Microchip"))
end

local function ResolveChipName()
	local choice = CONFIG.RaidChip or "Flame"
	if choice ~= "Auto" then
		return choice
	end
	local ok, raidsData = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Raids"))
	end)
	local currentFruit = ""
	pcall(function()
		currentFruit = LocalPlayer.Data.DevilFruit.Value:match("([^%-: ]+)$") or ""
	end)
	if ok and type(raidsData) == "table" then
		for _, list in ipairs({ raidsData.raids or {}, raidsData.advancedRaids or {} }) do
			for _, chip in ipairs(list) do
				if chip == currentFruit then
					return chip
				end
			end
		end
	end
	return "Flame"
end

local function GetRaidLabAndModel()
	local map = workspace:FindFirstChild("Map")
	if not map then
		return nil, nil
	end
	local container, refPos, entryCF
	if World2 then
		container = map:FindFirstChild("CircleIsland")
		refPos    = Vector3.new(-6556, 310, -4749.50684)
		entryCF   = CFrame.new(-6556, 310, -4749.50684)
	elseif World3 then
		container = map:FindFirstChild("Boat Castle")
		refPos    = Vector3.new(-5017.40869, 314.844055, -2823.0127)
		entryCF   = CFrame.new(-5017.40869, 314.844055, -2823.0127)
	else
		return nil, nil
	end
	if not container then
		return entryCF, nil
	end

	local bestDist = math.huge
	local bestModel = nil
	for _, child in ipairs(container:GetChildren()) do
		if child.Name == "RaidSummon2" then
			local d = (child:GetPivot().Position - refPos).Magnitude
			if d < bestDist then
				bestDist = d
				bestModel = child
			end
		end
	end
	return entryCF, bestModel
end

-- Raid markers may stream out. Keep the last verified position, not the Instance.
local function RaidMarker(index, origin, limit)
	local world = workspace:FindFirstChild("_WorldOrigin")
	local locations = world and world:FindFirstChild("Locations")
	if not locations then return nil end
	local nearest
	for _, part in ipairs(locations:GetChildren()) do
		if part:IsA("BasePart") and tonumber(part.Name:match("^%s*Island%s+(%d+)") or "") == index then
			local dist = (part.Position - origin).Magnitude
			if dist <= limit then
				limit, nearest = dist, part.Position
			end
		end
	end
	return nearest
end

local function RaidTargetValid(mob, root, hum, center)
	return mob and mob.Parent and root and root.Parent == mob
		and hum and hum.Parent == mob and hum.Health > 0
		and math.abs(root.Position.Y - center.Y) <= 180
		and (root.Position - center).Magnitude <= 330
end

local function RaidEnemy(center, playerPos, skip, untilTime)
	local enemies = workspace:FindFirstChild("Enemies")
	if not enemies then return nil end
	local best, bestRoot, bestHum
	local distance = math.huge
	for _, mob in ipairs(enemies:GetChildren()) do
		if mob == skip and tick() < untilTime then continue end
		local root = mob:FindFirstChild("HumanoidRootPart")
		local hum = mob:FindFirstChildOfClass("Humanoid")
		if RaidTargetValid(mob, root, hum, center) then
			local d = (root.Position - playerPos).Magnitude
			if d < distance then
				best, bestRoot, bestHum, distance = mob, root, hum, d
			end
		end
	end
	return best, bestRoot, bestHum
end

local function ResumeAnchor(origin)
	local best, idx, distance = nil, 0, 380
	for i = 1, 5 do
		local point = RaidMarker(i, origin, distance)
		if point then
			best, idx, distance = point, i, (point - origin).Magnitude
		end
	end
	return best, idx
end

local lastBusoAt = 0
local busoFailCount = 0
local busoChar = nil

local function EnsureBusoHaki(force)
	if not CONFIG.AutoBuso then return false end
	local alive, char = IsCharacterAlive()
	if not alive then return false end
	if char ~= busoChar then
		busoChar = char
		busoFailCount = 0
		lastBusoAt = 0
	end
	local okAttr, enabled = pcall(function() return char:GetAttribute("BusoEnabled") end)
	if okAttr and enabled == true then
		busoFailCount = 0
		return true
	end
	local cooldown = busoFailCount >= 3 and 30 or 2
	if not force and tick() - lastBusoAt < cooldown then return false end
	lastBusoAt = tick()
	local ok = pcall(function()
		CommF_:InvokeServer("Buso")
	end)
	local okAfter, enabledAfter = pcall(function() return char:GetAttribute("BusoEnabled") end)
	if ok and okAfter and enabledAfter == true then
		busoFailCount = 0
		return true
	end
	busoFailCount += 1
	return false
end

local cachedNetModule = nil
local cachedNetTried = false

local function GetAttackRemotes()
	local modules = ReplicatedStorage:FindFirstChild("Modules")
	local net = modules and modules:FindFirstChild("Net")
	if not net then return nil, nil end
	local regAtk = net:FindFirstChild("RE/RegisterAttack")
	local regHit = net:FindFirstChild("RE/RegisterHit")
	if not regHit and not cachedNetTried then
		cachedNetTried = true
		pcall(function()
			local mod = require(net)
			if type(mod) == "table" and type(mod.RemoteEvent) == "function" then
				cachedNetModule = mod
			end
		end)
	end
	if not regHit and cachedNetModule then
		pcall(function()
			regHit = cachedNetModule:RemoteEvent("RegisterHit", true)
		end)
	end
	return regAtk, regHit
end

local function FastHitTarget(hrp, targetMob, targetRoot)
	local regAtk, regHit = GetAttackRemotes()
	if not (regAtk and regHit) then return false end
	local enemies = workspace:FindFirstChild("Enemies")
	if not enemies then return false end

	local hits = {}
	local primaryPart = nil
	local seen = {}
	local function pushMob(mob)
		if not mob or seen[mob] or #hits >= 8 then return end
		local hum = mob:FindFirstChildOfClass("Humanoid")
		local part = mob:FindFirstChild("HumanoidRootPart") or mob:FindFirstChild("Head") or mob.PrimaryPart
		if hum and hum.Health > 0 and part and (part.Position - hrp.Position).Magnitude <= 60 then
			seen[mob] = true
			table.insert(hits, { mob, part })
			primaryPart = part
		end
	end

	pushMob(targetMob)
	for _, mob in ipairs(enemies:GetChildren()) do
		pushMob(mob)
		if #hits >= 8 then break end
	end
	if not primaryPart then
		if targetMob and targetRoot and (targetRoot.Position - hrp.Position).Magnitude <= 60 then
			table.insert(hits, { targetMob, targetRoot })
			primaryPart = targetRoot
		else
			return false
		end
	end

	local ok = pcall(function()
		-- Khop realkidmain.lua L7219/L7360-7361/L7394-7400: danh da muc tieu trong 60 studs
		regAtk:FireServer(0)
		regHit:FireServer(primaryPart, hits)
	end)
	return ok
end

local function BringRaidMobs(center, anchorPos)
	local enemies = workspace:FindFirstChild("Enemies")
	if not enemies then return end
	if CONFIG.UseUnsafeSimulationRadius and type(sethiddenproperty) == "function" then
		pcall(sethiddenproperty, LocalPlayer, "SimulationRadius", 2000)
	end
	local brought = 0
	for _, mob in ipairs(enemies:GetChildren()) do
		if brought >= 6 then break end
		local root = mob:FindFirstChild("HumanoidRootPart")
		local hum = mob:FindFirstChildOfClass("Humanoid")
		if RaidTargetValid(mob, root, hum, center) and (root.Position - anchorPos).Magnitude <= 250 then
			local canMove = CONFIG.UseUnsafeSimulationRadius
			if not canMove then
				if type(isnetworkowner) == "function" then
					local okOwn, owned = pcall(isnetworkowner, root)
					canMove = okOwn and owned == true
				else
					local okAge, age = pcall(function() return root.ReceiveAge end)
					canMove = okAge and age == 0
				end
			end
			if canMove then
				root.CFrame = CFrame.new(anchorPos)
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				root.CanCollide = false
				brought += 1
			end
		end
	end
end

local function TryRaidKillAura(mob, targetHum)
	if not (CONFIG.RaidKillAura and CONFIG.UseUnsafeSimulationRadius) then return end
	pcall(function()
		if mob and mob.Parent and targetHum and targetHum.Health > 0 then
			targetHum:ChangeState(15)
			if type(sethiddenproperty) == "function" then
				sethiddenproperty(LocalPlayer, "SimulationRadius", 2000)
			end
		end
	end)
end

local function FightRaid(chipName, resume)
	HoldRaidEntry()
	local deadline = tick() + 900
	local index, center = 1, nil
	local nextCheck = 0
	local nextBring = 0
	local timerLost, emptySince, missingSince, characterLost
	local nextWaitLog, reachedFinal, closeRange = 0, false, false
	local focus, lastHp, progressAt
	local skip, skipUntil = nil, 0
	local recovering = false
	local nextAttack = 0
	local step = "5/6 Đang Raid"
	if CONFIG.AutoBuso then
		local busoOn = EnsureBusoHaki(true)
		AddLog("Buso Haki: " .. (busoOn and "ĐÃ BẬT" or "chưa bật được (sẽ thử lại)"))
	end
	if CONFIG.RaidKillAura and not CONFIG.UseUnsafeSimulationRadius then
		AddLog("Kill Aura đảo 4-5 đang tắt (UseUnsafeSimulationRadius = false để tránh văng)")
	end
	local function low(hum)
		return hum.MaxHealth > 0 and hum.Health <= hum.MaxHealth * 0.35
	end
	local function fly(pos, label, cancel)
		isHovering = false
		local ok, why = MoveToCFrame(CFrame.new(pos), 10, 16, function()
			local alive, _, _, hum = IsCharacterAlive()
			return not alive or not IsRaidTimerActive() or tick() >= deadline
				or (not recovering and low(hum)) or (cancel and cancel())
		end, { step = step, label = label }, false)
		if not ok and why == "timeout" then AddLog("Bay quá hạn: " .. label) end
		return ok
	end
	local function hover(hrp, pos, target)
		StopTween(true)
		isHovering = true
		hrp.CFrame = target and CFrame.lookAt(pos, target) or CFrame.new(pos)
		hrp.AssemblyLinearVelocity = Vector3.zero
	end

	while tick() < deadline and not stopRequested do
		task.wait(0.12)
		if stopRequested then break end
		local alive, _, hrp, hum = IsCharacterAlive()
		if not alive then
			StopTween(false)
			if hum and hum.Health <= 0 then return false, "RAID_DEAD" end
			characterLost = characterLost or tick()
			if tick() - characterLost >= 6 then return false, "RAID_CHARACTER_MISSING" end
			SetStatus(step, "Chờ tải nhân vật sau dịch chuyển", "warn")
			continue
		end
		characterLost = nil
		if index == 5 and center and (hrp.Position - center).Magnitude <= 360 then reachedFinal = true end
		local active, timerKnown = IsRaidTimerActive()
		if not active then
			if not center then
				HoldRaidEntry()
			elseif not timerLost then
				StopTween(false)
			end
			timerLost = timerLost or tick()
			if tick() - timerLost >= 8 then
				if reachedFinal and timerKnown then
					return true
				end
				return false, "RAID_TIMER_LOST"
			end
			SetStatus(step, "Chờ xác nhận kết thúc Raid...", "warn")
			continue
		end
		timerLost = nil
		if not center then
			-- The timer, stream and actual teleport can arrive in any order.
			-- Re-sample the live root, never the lab or an intermediate spawn.
			HoldRaidEntry()
			if resume then
				center, index = ResumeAnchor(hrp.Position)
			else
				center = RaidMarker(1, hrp.Position, 380)
			end
			if not center then
				missingSince = missingSince or tick()
				if tick() - missingSince >= 30 then return false, "RAID_NO_NEARBY_ISLAND" end
				SetStatus(step, "Giữ vị trí, chờ tải đảo Raid gần nhân vật...", "info")
				continue
			end
			raidEntryHold = false
			AddLog("Đã xác định Đảo " .. index .. " | cách " .. math.floor((hrp.Position - center).Magnitude))
		end

		if tick() >= nextCheck then
			nextCheck = tick() + 2
			local marker = RaidMarker(index, center, 220)
			if marker then center = marker end
		end
		local tag = chipName .. " | Đảo " .. index .. "/5"
		if low(hum) then recovering = true end
		if recovering and hum.Health >= hum.MaxHealth * 0.65 then recovering = false end
		local rest = center + Vector3.new(0, recovering and 120 or 60, 0)
		if recovering or (hrp.Position - center).Magnitude > 360 then
			focus, emptySince = nil, nil
			local label = tag .. (recovering and " | Hồi máu" or " | Về đảo")
			SetStatus(step, label, "warn")
			if (hrp.Position - rest).Magnitude > 80 then
				fly(rest, label)
			else
				hover(hrp, rest)
			end
			continue
		end

		local mob, root, targetHum = RaidEnemy(center, hrp.Position, skip, skipUntil)
		if not mob then
			focus = nil
			if tick() < skipUntil then
				emptySince = nil
			else
				emptySince = emptySince or tick()
			end
			if index < 5 and emptySince and tick() - emptySince >= 2 then
				local nextPos = RaidMarker(index + 1, center, 2000)
				if nextPos and (nextPos - center).Magnitude < 100 then nextPos = nil end
				if nextPos then
					index, center, emptySince = index + 1, nextPos, nil
					AddLog("Chuyển đến Đảo " .. index)
					continue
				end
			end
			if emptySince and tick() - emptySince >= 10 and tick() >= nextWaitLog then
				nextWaitLog = tick() + 20
				AddLog(tag .. " | Không thấy NPC gần đảo, đang chờ mốc tiếp theo")
			end
			SetStatus(step, tag .. " | Chờ NPC hoặc đảo kế tiếp", "info")
			if (hrp.Position - rest).Magnitude > 80 then
				fly(rest, tag .. " | Về tâm đảo")
			else
				hover(hrp, rest)
			end
			continue
		end

		emptySince = nil
		local start = root.Position
		if focus ~= mob then closeRange = false end
		local height = math.clamp(CONFIG.FarmHeight, 10, 60)
		if CONFIG.WeaponType == "Blox Fruit" or closeRange then height = 10 end
		local dest = start + Vector3.new(0, height, 4)
		if (hrp.Position - dest).Magnitude > 80 then
			focus = nil
			fly(dest, tag .. " | Tới NPC", function()
				return not RaidTargetValid(mob, root, targetHum, center)
					or (root.Position - start).Magnitude > 55
			end)
			continue
		end

		hover(hrp, dest, start)
		if focus ~= mob or targetHum.Health < lastHp then
			focus, progressAt = mob, tick()
		end
		lastHp = targetHum.Health
		if not closeRange and height > 10 and tick() - progressAt >= 2 and hum.Health >= hum.MaxHealth * 0.65 then
			closeRange = true
			AddLog(tag .. " | HP chưa giảm, thử tầm gần")
		end
		if tick() - progressAt >= 5 then
			AddLog("HP NPC không giảm trong 5s: " .. mob.Name .. " | " .. CONFIG.WeaponType)
			skip, skipUntil, focus = mob, tick() + 3, nil
			fly(rest, tag .. " | Đổi mục tiêu")
			continue
		end
		SetStatus(step, tag .. " | " .. mob.Name .. " | HP " .. math.ceil(lastHp), "info")
		EnsureBusoHaki(false)
		if tick() >= nextBring then
			nextBring = tick() + 0.25
			BringRaidMobs(center, start)
		end
		if index > 3 then
			TryRaidKillAura(mob, targetHum)
		end
		if tick() >= nextAttack then
			nextAttack = tick() + 0.12
			local tool = EquipByToolTip(CONFIG.WeaponType)
			if tool and tool.Parent == LocalPlayer.Character then
				local hitOk = FastHitTarget(hrp, mob, root)
				if not hitOk and tool.Enabled then
					local ok = pcall(function()
						tool:Activate()
					end)
					if not ok then SetStatus(step, tag .. " | Không kích hoạt được vũ khí", "warn") end
				end
			elseif not tool then
				SetStatus(step, tag .. " | Thiếu vũ khí: " .. CONFIG.WeaponType, "warn")
			end
		end
	end
	return false, stopRequested and "STOPPED" or "RAID_TIMEOUT"
end

local function HasAnyProtectedRareFruitInBag()
	for _, t in ipairs(GetPhysicalFruitsInBag()) do
		local name  = t:GetAttribute("OriginalName") or t.Name
		local price = LookupFruitPrice(name)
		if not price or price > CONFIG.KeepFruitAbovePrice then
			return true, name
		end
	end
	return false
end

-- Once the chip disappears or the server moves the character, never route back
-- to the lab. A missing timer during streaming is not a failed summon.
local function RaidTransition(origin)
	if IsRaidTimerActive() or not HasChip() then return true end
	local alive, _, root = IsCharacterAlive()
	return not alive or (origin and (root.Position - origin).Magnitude > 300)
end

local function ApproachRaidLab(entryCF, timeout, status, allowPortal)
	local route = {jumped = false}
	raidLabRoute = route
	local function cancel()
		return route.jumped or RaidTransition(nil)
	end
	local ok, reached = pcall(MoveToCFrame, entryCF, 8, timeout, cancel, status, allowPortal, allowPortal)
	raidLabRoute = nil
	if not ok then error(reached) end
	if not stopRequested and cancel() then
		HoldRaidEntry()
		return true
	end
	return false
end

local function WaitForRaidStart(entryCF, chipName, pending)
	local deadline, nextPress = tick() + 45, 0
	local presses, reason = 0, "Chờ phòng RaidSummon2"
	local previous, pressOrigin
	while not stopRequested and tick() < deadline do
		if IsRaidTimerActive() then return true end
		local alive, _, hrp, hum = IsCharacterAlive()
		if hum and hum.Health <= 0 then return false, "RAID_DEAD" end
		local distance = alive and (hrp.Position - entryCF.Position).Magnitude or math.huge
		if not pending and (not HasChip() or (pressOrigin and RaidTransition(pressOrigin))) then
			pending = true
		end
		if pending then
			HoldRaidEntry()
			reason = "Đã nhận tín hiệu chuyển Raid, chờ đồng hồ"
		elseif not alive then
			reason = "Chờ nhân vật"
		elseif distance > 10 and presses == 0 then
			reason = "Về đúng vị trí triệu hồi"
			pending = ApproachRaidLab(entryCF, math.min(12, deadline - tick()), nil, false)
		elseif distance > 10 then
			HoldRaidEntry()
			reason = "Đã bấm triệu hồi, chờ game chuyển đảo"
		elseif type(fireclickdetector) ~= "function" then
			reason = "Hãy bấm nút bắt đầu Raid bằng tay"
		elseif tick() >= nextPress then
			local _, model = GetRaidLabAndModel()
			local btn = model and model:FindFirstChild("Button")
			local main = btn and btn:FindFirstChild("Main")
			local cd = main and main:FindFirstChildOfClass("ClickDetector")
			if cd then
				pressOrigin = hrp.Position
				HoldRaidEntry()
				presses += 1
				nextPress = tick() + 15
				local ok = pcall(fireclickdetector, cd)
				reason = (ok and "Chờ Raid " .. chipName or "Không bấm được nút Raid") .. " | lần " .. presses
			else
				reason = "Chờ tải nút RaidSummon2"
			end
		end
		if reason ~= previous then
			SetStatus("5/6 Bắt đầu Raid", reason, "info")
			AddLog(reason)
			previous = reason
		end
		task.wait(0.1)
	end
	return false, stopRequested and "STOPPED" or reason
end

local function BuyRaidChip(chipName, fruitEntry, maxTries, labelPrefix)
	local tryBuy = 0
	while not HasChip() and tryBuy < maxTries and not stopRequested do
		tryBuy += 1
		SetStatus("5/6 Mua chip Raid", string.format("%s %s (%d/%d)...", labelPrefix, chipName, tryBuy, maxTries), "info")
		if tryBuy >= 2 and fruitEntry.Tool and fruitEntry.Tool.Parent == LocalPlayer.Backpack then
			EquipByName(fruitEntry.Tool.Name)
			task.wait(0.2)
		end
		local okBuy, buyRes = pcall(function()
			return CommF_:InvokeServer("RaidsNpc", "Select", chipName)
		end)
		AddLog(string.format("RaidsNpc(%s) [%s] #%d -> %s", chipName, labelPrefix, tryBuy, tostring(okBuy and buyRes or buyRes):sub(1, 28)))
		task.wait(0.8)
	end
	return HasChip() ~= nil
end

local function TryStartRaidRemote(chipName)
	if not (CONFIG.RemoteRaid and HasChip()) then
		return false, "SKIP", nil
	end
	if type(fireclickdetector) ~= "function" then
		return false, "NO_FIRECLICKDETECTOR", nil
	end
	local _, model = GetRaidLabAndModel()
	local btn = model and model:FindFirstChild("Button")
	local main = btn and btn:FindFirstChild("Main")
	local cd = main and main:FindFirstChildOfClass("ClickDetector")
	if not cd then
		AddLog("Raid từ xa: nút RaidSummon2 chưa tải về máy, chuyển sang bay")
		return false, "NO_BUTTON", nil
	end

	local alive, _, hrp = IsCharacterAlive()
	local preRaidPos = alive and hrp.Position or nil
	local bp = LocalPlayer:FindFirstChild("Backpack")
	local chip = bp and bp:FindFirstChild("Special Microchip")
	if chip then
		EquipByName(chip.Name)
		task.wait(0.25)
	end

	local deadline = tick() + 12
	local presses = 0
	while not stopRequested and not IsRaidTimerActive() and tick() < deadline do
		if RaidTransition(preRaidPos) then break end
		HoldRaidEntry()
		presses += 1
		SetStatus("5/6 Raid từ xa", string.format("Bấm nút Raid %s từ xa (%d/3)...", chipName, presses), "info")
		local ok = pcall(fireclickdetector, cd, 0)
		if not ok then
			ok = pcall(fireclickdetector, cd)
		end
		AddLog(string.format("Remote fireclickdetector #%d -> %s", presses, ok and "OK" or "ERR"))
		local waitEnd = presses == 3 and deadline or math.min(deadline, tick() + 2.5)
		while not stopRequested and tick() < waitEnd and not RaidTransition(preRaidPos) do
			task.wait(0.1)
		end
		if presses >= 3 then break end
	end

	if stopRequested then return false, "STOPPED" end
	if IsRaidTimerActive() then
		AddLog("Raid từ xa thành công!")
		return true, "REMOTE_OK"
	end
	if RaidTransition(preRaidPos) then
		HoldRaidEntry()
		AddLog("Đang chuyển vào Raid, không bay ngược về phòng")
		return false, "PENDING"
	end
	StopTween(false)
	AddLog("Chip vẫn còn, chưa thấy dịch chuyển, chuyển sang phòng Raid")
	return false, "REMOTE_BLOCKED"
end

local function RunRaidWithFruit(fruitEntry)
	if stopRequested then
		return false, "STOPPED"
	end
	if World1 then
		SetStatus("TẠM DỪNG (Sea 1)", "Sea 1 không có Raid, giữ " .. fruitEntry.Name, "warn")
		AddLog("Sea 1 không có phòng Raid")
		SendTelegram(string.format(
			"⚠️ Dang o Sea 1 khong co phong Raid!\nTrai trung: %s (%s)\n-> Da dung de khong lam mat trai khi doi server.",
			fruitEntry.Name,
			FormatBeli(fruitEntry.Price)
		))
		return false, "SEA1_NO_RAID"
	end

	-- Kiem tra lai trai con trong tui (cap nhat neu game tao lai Tool instance khac cung ten)
	if not HasChip() and fruitEntry.Tool and fruitEntry.Tool.Parent ~= LocalPlayer.Backpack and fruitEntry.Tool.Parent ~= LocalPlayer.Character then
		local liveTool = FindLiveBagFruitByKey(fruitEntry.Name)
		if liveTool then
			fruitEntry.Tool = liveTool
		else
			AddLog("Trái " .. fruitEntry.Name .. " không còn trong túi, bỏ qua lượt này")
			return true, "ALREADY_USED"
		end
	end

	local hasRare, rareName = HasAnyProtectedRareFruitInBag()
	if hasRare then
		SetStatus("TẠM DỪNG (>2M)", "Có trái hiếm trong túi: " .. tostring(rareName), "warn")
		SendTelegram("⚠️ Phat hien co trai > 2M (" .. tostring(rareName) .. ") trong tui, huy doi chip de tranh mat trai!")
		return false, "PROTECTED_FRUIT_IN_BAG"
	end

	local entryCF = GetRaidLabAndModel()
	if not entryCF then
		return false, "NO_LAB"
	end

	local chipName = ResolveChipName()

	-- Raid nang cao (Dough/Phoenix) trong sv.lua L15944 doi trai > 1M va < 2M
	if (chipName == "Dough" or chipName == "Phoenix") and (not fruitEntry.Price or fruitEntry.Price <= 1000000 or fruitEntry.Price >= 2000000) then
		SetStatus("TẠM DỪNG (Chip)", "Trái " .. fruitEntry.Name .. " không khớp giá chip " .. chipName, "warn")
		SendTelegram(string.format("⚠️ Chip %s can trai >1M va <2M (dang cam %s = %s). Dung de khong ket!", chipName, fruitEntry.Name, FormatBeli(fruitEntry.Price)))
		return false, "CHIP_PRICE_MISMATCH"
	end

	-- 1. Neu chua co chip: thu mua tu xa truoc (neu bat RemoteRaid), that bai moi bay toi phong Raid
	if not HasChip() and CONFIG.RemoteRaid then
		if BuyRaidChip(chipName, fruitEntry, 2, "Mua xa chip") then
			AddLog("Đã mua chip " .. chipName .. " từ xa")
		else
			AddLog("Mua chip từ xa chưa được, bay tới phòng Raid")
		end
	end

	if not HasChip() then
		local reached = MoveToCFrame(entryCF, 8, 90, function()
			return IsRaidTimerActive() or HasChip() ~= nil
		end, { step = "5/6 Mua chip Raid", label = "Bay tới phòng Raid" }, true, true)
		if stopRequested then return false, "STOPPED" end
		if not reached and not HasChip() and not IsRaidTimerActive() then
			SetStatus("TẠM DỪNG (Raid)", "Chưa tới phòng Raid, chưa đổi trái", "warn")
			return false, "LAB_UNREACHABLE"
		end
		if not HasChip() then
			BuyRaidChip(chipName, fruitEntry, 5, "Thử đổi chip")
		end
	end

	if not HasChip() then
		SetStatus("TẠM DỪNG (Chip)", "Không đổi được chip " .. chipName, "err")
		AddLog("Đổi chip " .. chipName .. " thất bại")
		SendTelegram(string.format(
			"⚠️ Khong doi duoc chip Raid (%s) bang trai %s (co the do thieu Lv 1100, cooldown, hoac game tu choi). Dung de bao toan trai!",
			chipName,
			fruitEntry.Name
		))
		return false, "BUY_CHIP_FAILED"
	end

	-- Do not overlap the lab fallback with a pending transfer.
	local started, startReason = IsRaidTimerActive(), "ALREADY_ACTIVE"
	if not started and CONFIG.RemoteRaid then
		started, startReason = TryStartRaidRemote(chipName)
	end
	if not started and not stopRequested then
		local pending = startReason == "PENDING" or RaidTransition(nil)
		if not pending then
			pending = ApproachRaidLab(entryCF, 60, {step = "5/6 Vào Raid", label = "Bay vào phòng Summon"}, true)
		end
		local remote = startReason == "PENDING"
		started, startReason = WaitForRaidStart(entryCF, chipName, pending)
		if started and remote then startReason = "REMOTE_OK" end
	end
	if not started or stopRequested then
		StopTween(false)
		if stopRequested then return false, "STOPPED" end
		SetStatus("TẠM DỪNG (Raid)", startReason, "err")
		AddLog("Raid chưa bắt đầu: " .. startReason)
		SendTelegram("Raid chưa bắt đầu: " .. startReason)
		return false, "START_RAID_FAILED"
	end

	inRaidActive = true
	HoldRaidEntry()
	AddLog("Bắt đầu Raid " .. chipName .. " (" .. fruitEntry.Name .. (startReason == "REMOTE_OK" and " | từ xa" or "") .. ")")
	task.spawn(SendTelegram, string.format("⚔️ Da bat dau Raid [%s]%s bang trai trung: %s", chipName, startReason == "REMOTE_OK" and " (tu xa)" or "", fruitEntry.Name))

	-- 3. Danh qua 5 dao cho toi khi het Raid
	local ok, finished, reason = pcall(FightRaid, chipName, false)
	inRaidActive = false
	StopTween(false)
	if not ok then error(finished) end
	if not finished then
		if not stopRequested then
			SetStatus("TẠM DỪNG (Raid)", reason, "warn")
			AddLog("Raid dừng: " .. reason)
		end
		return false, reason
	end

	stats.raided += 1
	UpdateUIStats(#GetPhysicalFruitsInBag())
	AddLog("Xong Raid " .. chipName)
	SendTelegram(string.format("🏆 Da ket thuc Raid [%s] (trai: %s)! Chuan bi doi server...", chipName, fruitEntry.Name))
	task.wait(2)
	return true
end

-- ============================================================================
-- 9. TU NAP LAI KHI TELEPORT & DOI SERVER NGAU NHIEN (__ServerBrowser)
-- ============================================================================
local function SerializeFruitCfg()
	if type(env.FRUIT_CFG) ~= "table" then
		return nil
	end
	local parts = {}
	for k, v in pairs(env.FRUIT_CFG) do
		if k ~= "Team" and type(k) == "string" and k:match("^[A-Za-z_][A-Za-z0-9_]*$") then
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
		if url == "" then return false, "Không có file đúng bản trong workspace và thiếu RemoteUrl." end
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
		if os.clock() >= deadline then return warn("[FRH] Game load timeout") end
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
	if not run then return warn("[FRH] Reload failed: check workspace or GitHub version") end
	if cfg then env.FRUIT_CFG = cfg end
	if retry > 0 then env.FRHFeedRetryAfter = retry end
	run()
end
local ok, err = pcall(reload)
if not ok then warn("[FRH] Reload: " .. tostring(err)) end
]==], source or "", url, marker, SerializeFruitCfg() or "nil", tonumber(env.FRHFeedRetryAfter) or 0)
	if not loadstring(payload) then return false, "Không biên dịch được lệnh tự chạy." end
	local ok, result = pcall(qot, payload)
	if not ok or result == false then return false, "Executor từ chối lệnh tự chạy." end
	AddLog("Đã xếp chạy lại " .. SCRIPT_VERSION .. " từ " .. (source or "GitHub"))
	return true
end

local function ValidJobId(value)
	if type(value) ~= "string" or #value ~= 36 then return nil end
	if not value:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then return nil end
	return value:lower()
end

-- One filter for both discovery and final selection. Unknown counts are
-- usable, but never trigger an early stop.
local function ServerFit(id, info, visited, blocked, maxPlayers, now)
	if id == "" or id == game.JobId:lower() or info.IsFull == true or info.full == true or visited[id] or (blocked[id] or 0) > now then return nil end
	local n = tonumber(info.Count or info.playing)
	local cap = tonumber(info.Max or info.maxPlayers) or maxPlayers
	if cap <= 0 or (n and (n < 0 or n >= cap)) then return nil end
	if not n then return "unknown", -1 end
	if n >= CONFIG.MinPlayers and n <= CONFIG.MaxPlayers then return "preferred", n end
	return "fallback", n
end

local browserInFlight = 0
local function FetchServerList(visited, blocked, maxPlayers)
	local sb = ReplicatedStorage:FindFirstChild("__ServerBrowser")
	local servers = {}
	local diag = { ok = 0, fail = 0, raw = 0, sampleErr = nil, sampleType = nil }
	if not sb then
		diag.sampleErr = "no __ServerBrowser"
		return nil, servers, diag
	end

	-- Stagger requests. Stop launching pages once there are usable results.
	local started = tick()
	local deadline = started + 3
	local page, pending, ready, closed = 1, 0, 0, false
	local nextAt = tick()
	local function fetch(index)
		local ok, res = pcall(function() return sb:InvokeServer(index) end)
		pending -= 1
		browserInFlight -= 1
		if closed or stopRequested or tick() >= deadline then return end
		if not ok then
			diag.fail += 1
			diag.sampleErr = diag.sampleErr or tostring(res):sub(1, 45)
			return
		end
		diag.ok += 1
		if type(res) ~= "table" then
			diag.sampleType = diag.sampleType or type(res)
			return
		end
		local now = started -- stable eligibility for duplicate IDs
		for jobId, info in pairs(res) do
			diag.raw += 1
			if type(info) ~= "table" then continue end
			if info.placeId and tonumber(info.placeId) ~= game.PlaceId then continue end
			local id = ValidJobId(jobId) or ValidJobId(info.id) or ValidJobId(info.JobId)
			if not id then continue end
			local old = servers[id]
			if old and ServerFit(id, old, visited, blocked, maxPlayers, now) == "preferred" then ready -= 1 end
			servers[id] = info
			if ServerFit(id, info, visited, blocked, maxPlayers, now) == "preferred" then ready += 1 end
		end
	end
	while not stopRequested and tick() < deadline do
		if ready >= 3 or (ready > 0 and pending == 0) then break end
		if page > 4 and pending == 0 then break end
		if diag.raw == 0 and (diag.ok + diag.fail) >= 2 then break end
		if pending == 0 and browserInFlight >= 3 then break end
		if ready == 0 and browserInFlight < 3 and page <= 4 and tick() >= nextAt then
			pending += 1
			browserInFlight += 1
			nextAt = tick() + 0.2
			task.spawn(fetch, page)
			page += 1
		end
		if ready > 0 then deadline = math.min(deadline, tick() + 0.15) end
		if ready >= 3 or (ready > 0 and pending == 0) then break end
		task.wait(0.05)
	end
	closed = true
	if pending > 0 and not next(servers) then diag.sampleErr = diag.sampleErr or "quá 3s" end

	return sb, servers, diag
end

-- Public API: one page per refill. Never retry a throttled request with another transport.
local function RetrySeconds(headers)
	if type(headers) ~= "table" then return 0 end
	for key, value in pairs(headers) do
		if tostring(key):lower() ~= "retry-after" then continue end
		local s = tostring(value)
		local seconds = tonumber(s)
		if seconds and seconds >= 0 and seconds < math.huge then return math.ceil(seconds) end
		local day, mon, year, h, m, sec = s:match("(%d+) (%a+) (%d+) (%d+):(%d+):(%d+) GMT")
		if not mon then return 0 end
		local month = table.find({"Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"}, mon)
		if month then
			local ok, date = pcall(function()
				return DateTime.fromUniversalTime(tonumber(year), month, tonumber(day), tonumber(h), tonumber(m), tonumber(sec))
			end)
			if ok then return math.max(0, date.UnixTimestamp - os.time()) end
		end
	end
	return 0
end

local function FetchRobloxServerPage(order, cursor)
	local url = string.format(
		"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&excludeFullGames=true&limit=100%s",
		game.PlaceId, order, cursor and ("&cursor=" .. HttpService:UrlEncode(cursor)) or ""
	)
	local ok, res = pcall(function()
		if httpRequest then return httpRequest({Url = url, Method = "GET"}) end
		return game:HttpGet(url)
	end)
	local status, retry
	if ok and type(res) == "table" then
		status = tonumber(res.StatusCode or res.Status)
		retry = RetrySeconds(res.Headers or res.headers)
		res = res.Body
	end
	local message = type(res) == "string" and res:sub(1, 180):lower() or ""
	if status == 429 or (not status and (not ok or not message:match("^%s*[%[{]")) and (message:find("%f[%d]429%f[%D]") or message:find("too many requests", 1, true))) then
		return nil, nil, "HTTP 429", retry
	end
	if status and status ~= 200 then return nil, nil, "HTTP " .. status, retry end
	if not ok or type(res) ~= "string" or #res > 524288 then return nil, nil, "lỗi mạng" end
	local parsed, page = pcall(function() return HttpService:JSONDecode(res) end)
	if not parsed or type(page) ~= "table" or type(page.data) ~= "table" then return nil, nil, "JSON lỗi" end
	local token = page.nextPageCursor
	if type(token) ~= "string" or token == "" or token == cursor then token = nil end
	return page.data, token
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
	local now = tick()
	for jobId, info in pairs(servers) do
		if type(info) ~= "table" then continue end
		local id = tostring(jobId)
		local kind, count = ServerFit(id, info, visited, blocked, maxPlayers, now)
		if kind then
			local pool = kind == "fallback" and fallback or preferred
			table.insert(pool, {JobId = id, Count = count})
		end
	end
	if #preferred > 0 then
		return preferred
	end
	return fallback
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

-- One bounded JSON read per feed refresh. Never execute content received from the feed.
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
	SetStatus("6/6 Tìm server", "Kiểm tra báo cáo AllFruits...", "info")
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
			local base = (status == 403 or status == 429) and 600 or 60
			return fallback("HTTP " .. status, math.max(base, RetrySeconds(reply.Headers or reply.headers)))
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

-- Persist only public server metadata, never code, fruit reports or user credentials.
local POOL_FILE = CONFIG.DataFolder .. "/server_pool_v1.json"
local POOL_TTL, POOL_LIMIT = 120, 40

local function LoadPool()
	local state = {rows = {}, apiAt = 0, strikes = 0, sbAt = 0, empty = 0, order = "Asc"}
	local raw = env.FRHServerPool
	if readfile then
		local ok, data = pcall(readfile, POOL_FILE)
		if ok and type(data) == "string" and #data <= 24576 then raw = data end
	end
	if type(raw) ~= "string" or #raw > 24576 then return state end
	local ok, saved = pcall(function() return HttpService:JSONDecode(raw) end)
	if not ok or type(saved) ~= "table" then return state end
	local now = os.time()
	-- Cooldown applies to the public source even after switching seas.
	if type(saved.apiAt) == "number" and saved.apiAt > now then state.apiAt = saved.apiAt end
	state.strikes = math.clamp(tonumber(saved.strikes) or 0, 0, 5)
	if saved.place ~= game.PlaceId or type(saved.rows) ~= "table" then return state end
	if saved.order == "Desc" then state.order = "Desc" end
	local size = 0
	for key, row in pairs(saved.rows) do
		local id = ValidJobId(key)
		if id and type(row) == "table" and type(row.at) == "number" and row.at <= now
			and now - row.at < POOL_TTL and type(row.Count) == "number" and type(row.Max) == "number"
			and row.Count >= 0 and row.Count < row.Max and row.Max <= 1000 then
			state.rows[id] = {Count = row.Count, Max = row.Max, at = row.at}
			size += 1
			if size >= POOL_LIMIT then break end
		end
	end
	return state
end

local function SavePool(state)
	local ok, raw = pcall(function()
		return HttpService:JSONEncode({place = game.PlaceId, rows = state.rows,
			apiAt = state.apiAt, strikes = state.strikes, order = state.order})
	end)
	if not ok or type(raw) ~= "string" or #raw > 24576 then return end
	env.FRHServerPool = raw
	if writefile then
		pcall(function()
			EnsureDataFolder()
			writefile(POOL_FILE, raw)
		end)
	end
end

local function PoolChoices(state, visited, blocked, cap)
	local now = os.time()
	for id, row in pairs(state.rows) do
		if now - row.at >= POOL_TTL or row.at > now or not ServerFit(id, row, visited, blocked, cap, tick()) then
			state.rows[id] = nil
		end
	end
	return BuildCandidates(state.rows, visited, cap, blocked)
end

local function StoreBatch(state, servers, visited, blocked, cap)
	-- Called only when the old pool is exhausted. Retain spare servers too.
	local now, best, spare = os.time(), {}, {}
	for key, info in pairs(servers) do
		local id = ValidJobId(key)
		if id and type(info) == "table" then
			local kind, n = ServerFit(id, info, visited, blocked, cap, tick())
			if kind and kind ~= "unknown" then
				local list = kind == "preferred" and best or spare
				table.insert(list, {id, n, tonumber(info.Max or info.maxPlayers) or cap})
			end
		end
	end
	local size = 0
	for _, list in ipairs({best, spare}) do
		for _, item in ipairs(list) do
			state.rows[item[1]] = {Count = item[2], Max = item[3], at = now}
			size += 1
			if size >= POOL_LIMIT then return end
		end
	end
end

local function PublicBatch(state, cap)
	if stopRequested then return {}, "dừng" end
	local ticket = state.pending
	if not ticket then
		if os.time() < state.apiAt then return {}, "đang chờ" end
		local order = state.order
		ticket = {}
		state.pending = ticket
		task.spawn(function()
			local ok, data, cursor, err, retry = pcall(FetchRobloxServerPage, order, state.cursor)
			if not ok then data, err = nil, "lỗi API" end
			local delay = math.max(10, CONFIG.HopRetryDelay, retry or 0)
			if err == "HTTP 429" then
				state.strikes = math.min(5, state.strikes + 1)
				delay = math.max(delay, math.min(300, 30 * 2 ^ (state.strikes - 1))) + math.random(0, 3)
			elseif not err then
				state.strikes = 0
			end
			state.apiAt = os.time() + math.ceil(delay) + 1
			ticket.data, ticket.err, ticket.done = data, err, true
			if not err and cursor and not state.cursor then
				state.cursor = cursor
			else
				state.cursor = nil
				state.order = order == "Asc" and "Desc" or "Asc"
			end
		end)
	end
	local deadline = tick() + 6
	while not ticket.done and not stopRequested and tick() < deadline do task.wait(0.1) end
	if stopRequested then return {}, "dừng" end
	if not ticket.done then return {}, "quá 6s" end
	state.pending = nil
	local servers = {}
	for _, item in ipairs(ticket.data or {}) do
		local id = type(item) == "table" and ValidJobId(item.id)
		if id and item.full ~= true and item.IsFull ~= true then
			servers[id] = {Count = tonumber(item.playing), Max = tonumber(item.maxPlayers) or cap}
		end
	end
	return servers, ticket.err
end

local function DiscoverServers(state, visited, blocked, cap)
	local choices = PoolChoices(state, visited, blocked, cap)
	if #choices > 0 then return choices, "Dự phòng" end
	local now = os.time()
	-- Prefer unseen servers. Only reconsider older visits after a dry search.
	local recent = {}
	for id, ts in pairs(visited) do
		if now - ts < 180 then recent[id] = ts end
	end
	local fallback = {}
	if now >= state.sbAt then
		SetStatus("6/6 Đổi server", "Đang tìm server còn chỗ...", "info")
		local _, servers, diag = FetchServerList(visited, blocked, cap)
		if stopRequested then return {}, "SB" end
		choices = BuildCandidates(servers, visited, cap, blocked)
		if #choices > 0 then
			StoreBatch(state, servers, visited, blocked, cap)
			return choices, "SB"
		end
		fallback = BuildCandidates(servers, recent, cap, blocked)
		state.empty = math.min(3, state.empty + 1)
		state.sbAt = os.time() + math.max(CONFIG.HopRetryDelay, 5 * 2 ^ (state.empty - 1))
		if state.empty == 1 then AddLog("SB chưa có server mới | nhận " .. diag.raw) end
	end
	if (state.pending and state.pending.done) or (not state.pending and os.time() >= state.apiAt) then
		SetStatus("6/6 Đổi server", "Đang lấy danh sách công khai...", "info")
		local servers, err = PublicBatch(state, cap)
		if stopRequested then return {}, "API" end
		if err then AddLog("API Roblox: " .. err) end
		StoreBatch(state, servers, visited, blocked, cap)
		choices = BuildCandidates(servers, visited, cap, blocked)
		if #choices > 0 then return choices, "API" end
		SavePool(state)
		if #fallback == 0 then fallback = BuildCandidates(servers, recent, cap, blocked) end
	end
	return fallback, "Đã ghé"
end

local function WaitForSource(state, feedAt)
	local last
	while not stopRequested do
		local now = os.time()
		if state.pending and state.pending.done then break end
		local api = state.pending and math.huge or state.apiAt
		local remain = math.ceil(math.min(state.sbAt, api, feedAt) - now)
		if remain <= 0 then break end
		if remain ~= last then
			local why = state.pending and "API chưa phản hồi" or "Chưa có server còn chỗ"
			if not state.pending and state.strikes > 0 then
				why = "API 429: còn " .. math.ceil(api - now) .. "s"
			end
			SetStatus("6/6 Chờ server", why .. " • Thử lại sau " .. remain .. "s", "warn")
			last = remain
		end
		task.wait(0.25)
	end
end

local function HopToNextServer()
	local visited = LoadVisitedServers()
	MarkServerVisited(game.JobId, visited)
	local maxPlayers = Players.MaxPlayers or 12
	local queued = false
	local originalJob = game.JobId
	local watch, blocked, failures = WatchHop(), {}, 0
	local useDirect = false
	local searchStarted = tick()
	local state = LoadPool()
	local reports = {}
	local feedAt = CONFIG.UseFruitFeed and (tonumber(env.FRHFeedRetryAfter) or 0) or math.huge

	while not stopRequested do
		if game.JobId ~= originalJob or LocalPlayer.Parent ~= Players then return end
		if os.time() >= feedAt then
			reports = FetchFruitReports()
			feedAt = math.max(os.time() + 60, tonumber(env.FRHFeedRetryAfter) or 0)
		end
		if stopRequested then return end
		local source = "AllFruits"
		local candidates = FruitCandidates(reports, visited, blocked, maxPlayers)
		if #candidates == 0 then
			candidates, source = DiscoverServers(state, visited, blocked, maxPlayers)
			if stopRequested then return end
			if #candidates == 0 then
				WaitForSource(state, feedAt)
				searchStarted = tick()
				continue
			end
		end
		local sb = ReplicatedStorage:FindFirstChild("__ServerBrowser")

		local minSeen, maxSeen = math.huge, -1
		for _, c in ipairs(candidates) do
			if c.Count >= 0 then
				if c.Count < minSeen then minSeen = c.Count end
				if c.Count > maxSeen then maxSeen = c.Count end
			end
		end
		local elapsed = tick() - searchStarted
		local range = maxSeen >= 0 and string.format(" • %d–%d/%d", minSeen, maxSeen, maxPlayers) or ""
		AddLog(string.format("%s • %d server%s • %.2fs", source, #candidates, range, elapsed))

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
			if stopRequested then
				return
			end

			if not queued then
				local reason
				queued, reason = QueueSelfOnTeleport()
				if not queued then
					SetStatus("TẠM DỪNG (Hop)", reason, "warn")
					AddLog("Không hop: " .. reason)
					return
				end
			end
			if stopRequested then return end

			-- Consume the chosen row before teleport so a failure never loops back to it.
			state.rows[target.JobId] = nil
			SavePool(state)
			MarkServerVisited(target.JobId, visited)

			local countTxt = target.Count >= 0 and (tostring(target.Count) .. "/" .. maxPlayers) or "?"
			SetStatus("6/6 Đổi server", string.format("[%s] Nhảy tới %s (%s)...", source, target.JobId:sub(1, 8), countTxt), "info")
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
			SetStatus("6/6 Đổi server", label .. " | Thử server khác sau " .. delay .. "s", "warn")
			local retryAt = tick() + delay
			while tick() < retryAt and not stopRequested do task.wait(0.25) end
			if stopRequested or game.JobId ~= originalJob or LocalPlayer.Parent ~= Players then return end
			if HopPrompt() then
				SetStatus("TẠM DỪNG (Hop)", "Kiểm tra thông báo Roblox trước khi thử lại.", "warn")
				return
			end
			searchStarted = tick() -- Don't include the retry delay in the next search.
			break
		end
	end
end

-- ============================================================================
-- 10. LUONG CHINH
-- ============================================================================
math.randomseed(os.time())

local teamReady = false
task.spawn(function()
	while not stopRequested do
		if UI.Body and UI.Body.Visible then UpdateUIStats(#GetPhysicalFruitsInBag()) end
		if teamReady and CONFIG.AutoBuso and IsMarine() then
			EnsureBusoHaki(false)
		end
		task.wait(1)
	end
end)

local function Main()
	local deadline = tick() + 30
	repeat
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		CommF_ = remotes and remotes:FindFirstChild("CommF_")
		if CommF_ then break end
		task.wait(0.15)
	until stopRequested or tick() >= deadline
	if stopRequested then return end
	if not CommF_ then
		SetStatus("LỖI KHỞI ĐỘNG", "Không tải được dữ liệu game sau 30 giây.", "err")
		AddLog("Hết thời gian chờ Remotes/CommF_")
		return
	end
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
	local scanUntil = tick() + math.max(0, CONFIG.FruitScanWait)
	if CONFIG.AutoBuso then
		local busoOn = EnsureBusoHaki(true)
		AddLog("Haki Vũ Trang (Buso): " .. (busoOn and "BẬT" or "chưa bật được (có thể chưa mua hoặc đang tải)"))
	end
	teamReady = true
	if stopRequested then return end

	if IsRaidTimerActive() then
		inRaidActive = true
		HoldRaidEntry()
		AddLog(SCRIPT_VERSION .. ": tiếp tục Raid đang chạy, khóa Portal C")
		local ok, finished, reason = pcall(FightRaid, "Tiếp tục", true)
		inRaidActive = false
		StopTween(false)
		if not ok then error(finished) end
		if not finished then
			if not stopRequested then SetStatus("TẠM DỪNG (Raid)", reason, "warn") end
			return
		end
		stats.raided += 1
		scanUntil = tick() + math.max(0, CONFIG.FruitScanWait)
	end

	-- Sea 3 titles are already fetched lazily by GetActiveSea3Portals.
	CollectAllFruits(scanUntil)
	if stopRequested then
		return
	end

	local status, raidQueue = ProcessBagFruits()
	if status == "HOLD_RARE" or status == "HOLD_COMBAT" or status == "HOLD_DEAD" or status == "HOLD_ERROR" or status == "HOLD_STORE_UNKNOWN" or status == "STOPPED" then
		return
	end

	if status == "NONE" then
		AddLog("Server không có trái rơi")
		if CONFIG.NotifyOnNoFruit then
			SendTelegram(string.format("🔎 Server %s (Sea %d) khong co trai nao.", game.JobId, CURRENT_SEA))
		end
	end

	for _ = 1, 5 do
		if stopRequested or #raidQueue == 0 then
			break
		end
		for _, fruitEntry in ipairs(raidQueue) do
			local okRaid = RunRaidWithFruit(fruitEntry)
			if not okRaid then
				return
			end
		end
		local nextStatus, nextQueue = ProcessBagFruits()
		if nextStatus == "HOLD_RARE" or nextStatus == "HOLD_COMBAT" or nextStatus == "HOLD_DEAD" or nextStatus == "HOLD_ERROR" or nextStatus == "HOLD_STORE_UNKNOWN" or nextStatus == "STOPPED" then
			return
		end
		raidQueue = nextQueue
	end

	if #GetPhysicalFruitsInBag() > 0 then
		SetStatus("TẠM DỪNG", "Vẫn còn trái trong túi, dừng đổi server!", "warn")
		SendTelegram("⚠️ Van con trai trong tui sau khi Raid, da dung doi server de tranh mat trai!")
		return
	end

	HopToNextServer()
end

local okMain, errMain = pcall(Main)
stopRequested = true
CleanupConnections()
for _, conn in ipairs(charConns) do
	conn:Disconnect()
end
table.clear(charConns)
StopTween(false)
local character = LocalPlayer.Character
local root = character and character:FindFirstChild("HumanoidRootPart")
local clip = root and root:FindFirstChild("FruitRaidBodyClip")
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
