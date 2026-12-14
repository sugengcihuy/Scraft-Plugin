--!strict
-- ScraftPlugin.plugin.luau
-- Floating CoreGui Roblox Studio Plugin (starts closed, opens via toolbar toggle).
-- Packaged into ScraftPlugin.rbxmx by build_rbxmx.py.

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local CoreGui = game:GetService("CoreGui")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")
local StarterGui = game:GetService("StarterGui")
local StudioService = game:GetService("StudioService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

if not RunService:IsEdit() then
	return
end

local BRIDGE_URL = "http://127.0.0.1:8765"
local POS_SETTING_KEY = "ScraftFloatingPos_v4"

-- Single self-contained LocalScript placed directly inside the target ScreenGui (fully optimized)
local INLINE_UI_ANIMATOR_SOURCE = [=[
--!strict
-- ScraftUIAnimator (Single-script per ScreenGui: Button & Frame Masuk/Hover/Idle/Keluar + Hover/Click SFX)
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local rootGui = script.Parent
if not rootGui then return end

local wired = setmetatable({}, { __mode = "k" })
type IdleEntry = {
	pos: UDim2,
	rot: number,
	scale: UIScale,
	baseThick: number?,
	stroke: UIStroke?,
	hasLayout: boolean,
	isFloat: boolean,
	isBreathe: boolean,
	isPulse: boolean,
	isSway: boolean,
	isGlowLoop: boolean,
	isSpin: boolean,
	isBobble: boolean,
	isJelly: boolean,
}
local idleEntries: { [GuiObject]: IdleEntry } = {}
local idleCount = 0
local idleConn: RBXScriptConnection? = nil
local audioOutput: AudioDeviceOutput? = nil

local function getAudioOutput(): AudioDeviceOutput
	if audioOutput and audioOutput.Parent then return audioOutput end
	local existing = SoundService:FindFirstChild("Scraft2DOutput")
	if existing and existing:IsA("AudioDeviceOutput") then
		audioOutput = existing
		return existing
	end
	local out = Instance.new("AudioDeviceOutput")
	out.Name = "Scraft2DOutput"
	out.Parent = SoundService
	audioOutput = out
	return out
end

local function playSfx(uri: string?, vol: number?)
	if type(uri) ~= "string" or not string.match(uri, "^rbxassetid://%d+") then return end
	local out = getAudioOutput()
	local player = Instance.new("AudioPlayer")
	player.Asset = uri
	player.Volume = vol or 0.65
	player.Parent = SoundService
	local wire = Instance.new("Wire")
	wire.SourceInstance = player
	wire.TargetInstance = out
	wire.Parent = player
	player:Play()
	player.Ended:Once(function() player:Destroy() end)
end

local function hasTag(inst: Instance, suffix: string): boolean
	return CollectionService:HasTag(inst, "Scraft" .. suffix) or string.find(inst.Name, suffix, 1, true) ~= nil
end

local function parentHasLayout(gui: GuiObject): boolean
	local p = gui.Parent
	if not p then return false end
	for _, c in ipairs(p:GetChildren()) do
		if c:IsA("UIGridStyleLayout") or c:IsA("UIPageLayout") then
			return true
		end
	end
	return false
end

local function getMaxDirectChildZ(gui: GuiObject): number
	local maxZ = gui.ZIndex
	for _, c in ipairs(gui:GetChildren()) do
		if c:IsA("GuiObject") and c.ZIndex > maxZ then
			maxZ = c.ZIndex
		end
	end
	return maxZ
end

local function getOrCreateScale(gui: GuiObject): UIScale
	local existing = gui:FindFirstChild("ScraftAnimScale")
	if existing and existing:IsA("UIScale") then return existing end
	local s = Instance.new("UIScale")
	s.Name = "ScraftAnimScale"
	s.Scale = 1
	s.Parent = gui
	return s
end

local function tweenOpacity(gui: GuiObject, hide: boolean, dur: number, restoreAfter: boolean?)
	local info = TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	if gui:IsA("CanvasGroup") then
		local orig = gui.GroupTransparency
		if hide then
			TweenService:Create(gui, info, { GroupTransparency = 1 }):Play()
			if restoreAfter then
				task.delay(dur + 0.05, function() if gui.Parent then gui.GroupTransparency = orig end end)
			end
		else
			gui.GroupTransparency = 1
			TweenService:Create(gui, info, { GroupTransparency = orig }):Play()
		end
		return
	end

	local props: { { obj: Instance, key: string, orig: number } } = {}
	local function addProp(obj: Instance, key: string, val: number)
		if val < 0.99 then
			table.insert(props, { obj = obj, key = key, orig = val })
		end
	end
	local function collect(inst: Instance)
		if inst:IsA("GuiObject") then
			addProp(inst, "BackgroundTransparency", inst.BackgroundTransparency)
			if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
				addProp(inst, "ImageTransparency", inst.ImageTransparency)
			end
			if inst:IsA("TextLabel") or inst:IsA("TextButton") then
				addProp(inst, "TextTransparency", inst.TextTransparency)
			end
		elseif inst:IsA("UIStroke") then
			addProp(inst, "Transparency", inst.Transparency)
		end
	end
	collect(gui)
	for _, d in ipairs(gui:GetDescendants()) do
		if d.Name ~= "ScraftGleamClip" and d.Name ~= "ScraftRippleClip" then
			collect(d)
		end
	end

	for _, p in ipairs(props) do
		if hide then
			TweenService:Create(p.obj, info, { [p.key] = 1 }):Play()
		else
			(p.obj :: any)[p.key] = 1
			TweenService:Create(p.obj, info, { [p.key] = p.orig }):Play()
		end
	end
	if hide and restoreAfter then
		task.delay(dur + 0.05, function()
			for _, p in ipairs(props) do
				if p.obj.Parent then (p.obj :: any)[p.key] = p.orig end
			end
		end)
	end
end

local function ensureIdleLoop()
	if idleConn then return end
	local t0 = os.clock()
	idleConn = RunService.RenderStepped:Connect(function()
		if idleCount <= 0 or not rootGui.Parent then
			if idleConn then idleConn:Disconnect(); idleConn = nil end
			return
		end
		local t = os.clock() - t0
		local dy = math.round(math.sin(t * 2.4) * 4)
		local breathe = 1 + math.sin(t * 2.6) * 0.032
		local beat = 1 + math.max(0, math.sin(t * 4.5)) * 0.048
		local jelly = 1 + math.sin(t * 5.2) * 0.038
		local sway = math.sin(t * 2.0) * 2.4
		local glowWave = (math.sin(t * 3.0) + 1) * 0.5
		for gui, info in pairs(idleEntries) do
			if gui.Parent then
				if gui.Visible then
					if info.isFloat or info.isBobble then
						if info.hasLayout then
							gui.Rotation = info.rot + math.sin(t * 2.4) * 1.6
						else
							gui.Position = info.pos + UDim2.fromOffset(0, dy)
						end
					end
					if info.isPulse then
						info.scale.Scale = beat
					elseif info.isJelly then
						info.scale.Scale = jelly
					elseif info.isBreathe then
						info.scale.Scale = breathe
					end
					if info.isSway or info.isBobble then
						gui.Rotation = info.rot + sway
					elseif info.isSpin then
						gui.Rotation = (info.rot + t * 48) % 360
					end
					if info.isGlowLoop and info.stroke and info.baseThick then
						info.stroke.Thickness = info.baseThick + glowWave * 1.8
					end
				end
			else
				idleEntries[gui] = nil
				idleCount -= 1
			end
		end
	end)
end

local shimmerMap: { [GuiObject]: () -> () } = {}
local shimmerRunning = false

local function registerShimmer(gui: GuiObject, fn: () -> ())
	shimmerMap[gui] = fn
	if shimmerRunning then return end
	shimmerRunning = true
	task.spawn(function()
		while rootGui.Parent do
			local active = 0
			for g, sweep in pairs(shimmerMap) do
				if g.Parent then
					active += 1
					if g.Visible then sweep() end
				else
					shimmerMap[g] = nil
				end
			end
			if active == 0 then
				shimmerRunning = false
				break
			end
			task.wait(2.6)
		end
	end)
end

local function createClippedGleam(gui: GuiObject): () -> ()
	local existing = gui:FindFirstChild("ScraftGleamClip")
	if existing then existing:Destroy() end

	local clip = Instance.new("CanvasGroup")
	clip.Name = "ScraftGleamClip"
	clip.Size = UDim2.fromScale(1, 1)
	clip.BackgroundTransparency = 1
	clip.GroupTransparency = 1
	clip.ClipsDescendants = true
	clip.Interactable = false
	clip.ZIndex = getMaxDirectChildZ(gui) + 10
	clip.Parent = gui

	local srcCorner = gui:FindFirstChildOfClass("UICorner")
	if srcCorner then srcCorner:Clone().Parent = clip end

	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Position = UDim2.fromScale(-1.1, 0.5)
	bar.Size = UDim2.fromScale(0.32, 1.85)
	bar.Rotation = 25
	bar.BackgroundColor3 = Color3.new(1, 1, 1)
	bar.BorderSizePixel = 0

	local grad = Instance.new("UIGradient")
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 1.0),
		NumberSequenceKeypoint.new(0.5, 0.62),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	grad.Parent = bar
	bar.Parent = clip

	local gleamToken = 0
	local sweepInfo = TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	return function()
		if not bar.Parent or not clip.Parent then return end
		gleamToken += 1
		local myTok = gleamToken
		bar.Position = UDim2.fromScale(-1.1, 0.5)
		clip.GroupTransparency = 1
		TweenService:Create(clip, TweenInfo.new(0.06), { GroupTransparency = 0 }):Play()
		TweenService:Create(bar, sweepInfo, { Position = UDim2.fromScale(2.1, 0.5) }):Play()
		task.delay(0.35, function()
			if clip.Parent and gleamToken == myTok then
				TweenService:Create(clip, TweenInfo.new(0.11), { GroupTransparency = 1 }):Play()
			end
		end)
	end
end

local function spawnBurst(gui: GuiObject, isRipple: boolean)
	local host: GuiObject = gui
	local clipHolder: CanvasGroup? = nil
	local topZ = getMaxDirectChildZ(gui) + 12
	if isRipple then
		local clip = Instance.new("CanvasGroup")
		clip.Name = "ScraftRippleClip"
		clip.Size = UDim2.fromScale(1, 1)
		clip.BackgroundTransparency = 1
		clip.GroupTransparency = 0
		clip.ClipsDescendants = true
		clip.Interactable = false
		clip.ZIndex = topZ
		clip.Parent = gui
		local srcCorner = gui:FindFirstChildOfClass("UICorner")
		if srcCorner then srcCorner:Clone().Parent = clip end
		host = clip
		clipHolder = clip
	end

	local ring = Instance.new("Frame")
	ring.Size = UDim2.fromOffset(10, 10)
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.BackgroundColor3 = Color3.new(1, 1, 1)
	ring.BackgroundTransparency = if isRipple then 0.78 else 1
	ring.Interactable = false
	ring.ZIndex = topZ + 1
	local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(1, 0); rc.Parent = ring
	local rs = Instance.new("UIStroke"); rs.Color = Color3.new(1, 1, 1); rs.Thickness = if isRipple then 1.2 else 1.6; rs.Transparency = 0.25; rs.Parent = ring
	ring.Parent = host
	local maxSide = math.max(28, math.max(gui.AbsoluteSize.X, gui.AbsoluteSize.Y) * (if isRipple then 1.05 else 1.16))
	TweenService:Create(ring, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromOffset(maxSide, maxSide),
		BackgroundTransparency = 1,
	}):Play()
	TweenService:Create(rs, TweenInfo.new(0.26), { Transparency = 1 }):Play()
	if clipHolder then
		TweenService:Create(clipHolder, TweenInfo.new(0.26), { GroupTransparency = 1 }):Play()
	end
	task.delay(0.3, function()
		if clipHolder and clipHolder.Parent then clipHolder:Destroy()
		elseif ring.Parent then ring:Destroy() end
	end)
end

local function playFrameEnter(gui: GuiObject, basePos: UDim2, baseSize: UDim2, baseRot: number, sc: UIScale, dur: number, hasLayout: boolean)
	local enterDur = math.max(0.24, dur * 1.7)
	local easeStyle = if hasTag(gui, "_elasticin") then Enum.EasingStyle.Elastic else Enum.EasingStyle.Back
	local ease = TweenInfo.new(enterDur, easeStyle, Enum.EasingDirection.Out)

	if hasTag(gui, "_popin") or hasTag(gui, "_zoomin") or hasTag(gui, "_elasticin") then
		sc.Scale = if hasTag(gui, "_zoomin") then 0.48 elseif hasTag(gui, "_elasticin") then 0.62 else 0.80
		TweenService:Create(sc, ease, { Scale = 1 }):Play()
	end
	if hasTag(gui, "_flipin") then
		gui.Rotation = baseRot - 14
		sc.Scale = 0.82
		TweenService:Create(gui, ease, { Rotation = baseRot }):Play()
		TweenService:Create(sc, ease, { Scale = 1 }):Play()
	end
	if hasTag(gui, "_expandx") and not hasLayout then
		gui.Size = UDim2.new(0, 2, baseSize.Y.Scale, baseSize.Y.Offset)
		TweenService:Create(gui, ease, { Size = baseSize }):Play()
	elseif hasTag(gui, "_expandy") and not hasLayout then
		gui.Size = UDim2.new(baseSize.X.Scale, baseSize.X.Offset, 0, 2)
		TweenService:Create(gui, ease, { Size = baseSize }):Play()
	end
	local wantSlide = hasTag(gui, "_slideup") or hasTag(gui, "_slideleft") or hasTag(gui, "_slideright") or hasTag(gui, "_dropin")
	if wantSlide then
		if hasLayout then
			sc.Scale = 0.84
			gui.Rotation = baseRot - 3
			TweenService:Create(sc, ease, { Scale = 1 }):Play()
			TweenService:Create(gui, ease, { Rotation = baseRot }):Play()
		elseif hasTag(gui, "_slideup") then
			gui.Position = basePos + UDim2.fromOffset(0, 28)
			TweenService:Create(gui, ease, { Position = basePos }):Play()
		elseif hasTag(gui, "_dropin") then
			gui.Position = basePos - UDim2.fromOffset(0, 28)
			TweenService:Create(gui, ease, { Position = basePos }):Play()
		elseif hasTag(gui, "_slideleft") then
			gui.Position = basePos + UDim2.fromOffset(32, 0)
			TweenService:Create(gui, ease, { Position = basePos }):Play()
		elseif hasTag(gui, "_slideright") then
			gui.Position = basePos - UDim2.fromOffset(32, 0)
			TweenService:Create(gui, ease, { Position = basePos }):Play()
		end
	end
	if hasTag(gui, "_fadein") then
		tweenOpacity(gui, false, 0.25, false)
	end
	if hasTag(gui, "_cascade") then
		local idx = 0
		for _, child in ipairs(gui:GetChildren()) do
			if child:IsA("GuiObject") and child.Name ~= "ScraftGleamClip" and child.Name ~= "ScraftRippleClip" then
				idx += 1
				local dest = child.Position
				child.Position = dest + UDim2.fromOffset(0, 12)
				task.delay(idx * 0.025, function()
					if child.Parent then
						TweenService:Create(child, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = dest }):Play()
					end
				end)
			end
		end
	end
end

local function playExitOnTarget(win: GuiObject, tagSource: Instance?, hideAfter: boolean)
	local sc = getOrCreateScale(win)
	local exitDur = 0.22
	local src = tagSource or win
	local function check(tag: string): boolean
		return hasTag(win, tag) or hasTag(src, tag)
	end
	local hasAny = check("_popout") or check("_zoomout") or check("_slidedown") or check("_slideout") or check("_slideoutleft") or check("_fadeout") or check("_shrink") or check("_flipout")
	if check("_popout") or check("_zoomout") or check("_shrink") or check("_flipout") or not hasAny then
		local targetSc = if check("_shrink") then 0.06 elseif check("_zoomout") then 0.35 else 0.78
		TweenService:Create(sc, TweenInfo.new(exitDur, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = targetSc }):Play()
	end
	if check("_flipout") then
		local r0 = win.Rotation
		TweenService:Create(win, TweenInfo.new(exitDur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Rotation = r0 + 14 }):Play()
		task.delay(exitDur + 0.03, function() if win.Parent then win.Rotation = r0 end end)
	end
	if not parentHasLayout(win) then
		local p = win.Position
		if check("_slidedown") then
			TweenService:Create(win, TweenInfo.new(exitDur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = p + UDim2.fromOffset(0, 30) }):Play()
			task.delay(exitDur + 0.03, function() if win.Parent then win.Position = p end end)
		elseif check("_slideout") then
			TweenService:Create(win, TweenInfo.new(exitDur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = p + UDim2.fromOffset(34, 0) }):Play()
			task.delay(exitDur + 0.03, function() if win.Parent then win.Position = p end end)
		elseif check("_slideoutleft") then
			TweenService:Create(win, TweenInfo.new(exitDur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = p - UDim2.fromOffset(34, 0) }):Play()
			task.delay(exitDur + 0.03, function() if win.Parent then win.Position = p end end)
		end
	end
	if check("_fadeout") or not hasAny then
		tweenOpacity(win, true, exitDur, true)
	end
	task.delay(exitDur + 0.01, function()
		if win.Parent then
			if hideAfter then win.Visible = false end
			sc.Scale = 1
		end
	end)
end

local function closeWindowWithExit(gui: GuiObject)
	local win = gui:FindFirstAncestorWhichIsA("Frame")
	while win and win.Parent and win.Parent:IsA("Frame") do
		win = win.Parent
	end
	if not win then win = gui end
	playExitOnTarget(win, gui, true)
end

local function attachGui(gui: GuiObject)
	if wired[gui] then return end
	wired[gui] = true

	local basePos, baseSize, baseRot = gui.Position, gui.Size, gui.Rotation
	local baseBgCol = gui.BackgroundColor3
	local hasLayout = parentHasLayout(gui)
	local hoverScale = (gui:GetAttribute("ScraftHoverScale") :: number?) or 1.06
	local pressScale = (gui:GetAttribute("ScraftPressScale") :: number?) or 0.94
	local dur = (gui:GetAttribute("ScraftDuration") :: number?) or 0.14
	local clickSfx = gui:GetAttribute("ScraftClickSfx") :: string?
	local hoverSfx = gui:GetAttribute("ScraftHoverSfx") :: string?

	local ease = if hasTag(gui, "_smooth") then Enum.EasingStyle.Quint else Enum.EasingStyle.Back
	local info = TweenInfo.new(dur, ease, Enum.EasingDirection.Out)
	local pressInfo = TweenInfo.new(dur * 0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local sc = getOrCreateScale(gui)

	local glowStroke = if (hasTag(gui, "_glow") or hasTag(gui, "_glowloop")) then gui:FindFirstChildOfClass("UIStroke") else nil
	local isFloat, isBreathe, isPulse, isSway, isGlowLoop, isSpin, isBobble, isJelly =
		hasTag(gui, "_float"), hasTag(gui, "_breathe"), hasTag(gui, "_pulse"),
		hasTag(gui, "_sway"), hasTag(gui, "_glowloop"), hasTag(gui, "_spin"),
		hasTag(gui, "_bobble"), hasTag(gui, "_jellyidle")
	if isFloat or isBreathe or isPulse or isSway or isGlowLoop or isSpin or isBobble or isJelly then
		idleEntries[gui] = {
			pos = basePos, rot = baseRot, scale = sc,
			baseThick = if glowStroke then glowStroke.Thickness else nil,
			stroke = glowStroke, hasLayout = hasLayout,
			isFloat = isFloat, isBreathe = isBreathe, isPulse = isPulse,
			isSway = isSway, isGlowLoop = isGlowLoop, isSpin = isSpin,
			isBobble = isBobble, isJelly = isJelly,
		}
		idleCount += 1
		ensureIdleLoop()
	end

	local sweepGleam = if hasTag(gui, "_gleam") or hasTag(gui, "_shimmer") then createClippedGleam(gui) else nil
	if hasTag(gui, "_shimmer") and sweepGleam then
		registerShimmer(gui, sweepGleam)
	end

	local hasEnterTag = hasTag(gui, "_popin") or hasTag(gui, "_zoomin") or hasTag(gui, "_slideup")
		or hasTag(gui, "_slideleft") or hasTag(gui, "_slideright") or hasTag(gui, "_dropin")
		or hasTag(gui, "_fadein") or hasTag(gui, "_cascade") or hasTag(gui, "_flipin")
		or hasTag(gui, "_elasticin") or hasTag(gui, "_expandx") or hasTag(gui, "_expandy")
	if hasEnterTag or not gui:IsA("GuiButton") then
		gui:GetPropertyChangedSignal("Visible"):Connect(function()
			if gui.Visible then
				playFrameEnter(gui, basePos, baseSize, baseRot, sc, dur, hasLayout)
				if sweepGleam then sweepGleam() end
			end
		end)
		if gui.Visible and hasEnterTag then
			task.spawn(function()
				if not game:IsLoaded() then game.Loaded:Wait() end
				task.wait(0.12)
				if gui.Parent and gui.Visible then
					playFrameEnter(gui, basePos, baseSize, baseRot, sc, dur, hasLayout)
				end
			end)
		end
	end

	local hasHoverClickTag = hasTag(gui, "_3dpress") or hasTag(gui, "_gleam") or hasTag(gui, "_lean")
		or hasTag(gui, "_tiltleft") or hasTag(gui, "_jump") or hasTag(gui, "_burst")
		or hasTag(gui, "_ripple") or hasTag(gui, "_shake") or hasTag(gui, "_smooth")
		or hasTag(gui, "_glow") or hasTag(gui, "_wobble") or hasTag(gui, "_brighten")
		or hasTag(gui, "_close") or (type(hoverSfx) == "string" and string.match(hoverSfx, "^rbxassetid://%d+") ~= nil)
		or (type(clickSfx) == "string" and string.match(clickSfx, "^rbxassetid://%d+") ~= nil)
	local interactive = gui:IsA("GuiButton") or hasHoverClickTag
	if not interactive then return end

	local function onHoverEnter()
		playSfx(hoverSfx, 0.5)
		if hasTag(gui, "_3dpress") or hasTag(gui, "_smooth") or (hasTag(gui, "_jump") and hasLayout) then
			TweenService:Create(sc, info, { Scale = hoverScale }):Play()
		end
		local goal: { [string]: any } = {}
		if hasTag(gui, "_lean") then goal.Rotation = baseRot + 3.0
		elseif hasTag(gui, "_tiltleft") then goal.Rotation = baseRot - 3.5 end
		if hasTag(gui, "_jump") and not hasLayout then goal.Position = basePos - UDim2.fromOffset(0, 5) end
		if hasTag(gui, "_brighten") and gui.BackgroundTransparency < 0.99 then
			goal.BackgroundColor3 = baseBgCol:Lerp(Color3.new(1, 1, 1), 0.16)
		end
		if next(goal) then TweenService:Create(gui, info, goal):Play() end
		if hasTag(gui, "_wobble") then
			TweenService:Create(gui, TweenInfo.new(0.08), { Rotation = baseRot - 4 }):Play()
			task.delay(0.08, function() TweenService:Create(gui, TweenInfo.new(0.12), { Rotation = baseRot + 3 }):Play() end)
		end
		if hasTag(gui, "_glow") and glowStroke then
			TweenService:Create(glowStroke, info, { Thickness = glowStroke.Thickness + 1.8 }):Play()
		end
		if sweepGleam then sweepGleam() end
	end

	local function onHoverLeave()
		TweenService:Create(sc, info, { Scale = 1 }):Play()
		local leaveGoal: { [string]: any } = { Rotation = baseRot }
		if not hasLayout then leaveGoal.Position = basePos end
		if hasTag(gui, "_brighten") and gui.BackgroundTransparency < 0.99 then leaveGoal.BackgroundColor3 = baseBgCol end
		TweenService:Create(gui, info, leaveGoal):Play()
		if hasTag(gui, "_glow") and glowStroke then
			TweenService:Create(glowStroke, info, { Thickness = math.max(1, glowStroke.Thickness - 1.8) }):Play()
		end
	end

	local function onPressDown()
		if hasTag(gui, "_3dpress") or hasTag(gui, "_smooth") then
			TweenService:Create(sc, pressInfo, { Scale = pressScale }):Play()
		end
		if hasTag(gui, "_3dpress") and not hasLayout then
			TweenService:Create(gui, pressInfo, { Position = basePos + UDim2.fromOffset(0, 2) }):Play()
		end
	end

	local function onPressUp()
		if hasTag(gui, "_3dpress") or hasTag(gui, "_smooth") then
			TweenService:Create(sc, info, { Scale = hoverScale }):Play()
		end
		if not hasLayout then
			TweenService:Create(gui, info, { Position = basePos }):Play()
		end
		playSfx(clickSfx, 0.65)
		if hasTag(gui, "_shake") then
			if hasLayout then
				TweenService:Create(gui, TweenInfo.new(0.05), { Rotation = baseRot + 5 }):Play()
				task.delay(0.05, function() TweenService:Create(gui, TweenInfo.new(0.05), { Rotation = baseRot - 5 }):Play() end)
				task.delay(0.1, function() TweenService:Create(gui, TweenInfo.new(0.05), { Rotation = baseRot }):Play() end)
			else
				TweenService:Create(gui, TweenInfo.new(0.05), { Position = basePos + UDim2.fromOffset(4, 0) }):Play()
				task.delay(0.05, function() TweenService:Create(gui, TweenInfo.new(0.05), { Position = basePos - UDim2.fromOffset(4, 0) }):Play() end)
				task.delay(0.1, function() TweenService:Create(gui, TweenInfo.new(0.05), { Position = basePos }):Play() end)
			end
		end
		if hasTag(gui, "_burst") then spawnBurst(gui, false) end
		if hasTag(gui, "_ripple") then spawnBurst(gui, true) end
		if hasTag(gui, "_close") then closeWindowWithExit(gui) end
	end

	gui.MouseEnter:Connect(onHoverEnter)
	gui.MouseLeave:Connect(onHoverLeave)

	if gui:IsA("GuiButton") then
		gui.MouseButton1Down:Connect(onPressDown)
		gui.MouseButton1Up:Connect(onPressUp)
	else
		gui.InputBegan:Connect(function(inp: InputObject)
			if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
				onPressDown()
			end
		end)
		gui.InputEnded:Connect(function(inp: InputObject)
			if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
				onPressUp()
			end
		end)
	end
end

local function scan(container: Instance)
	for _, d in ipairs(container:GetDescendants()) do
		if d:IsA("GuiObject") then attachGui(d) end
	end
end

scan(rootGui)
rootGui.DescendantAdded:Connect(function(d)
	if d:IsA("GuiObject") then
		task.defer(function() if d.Parent then attachGui(d) end end)
	end
end)
]=]

-- Palette tokens from ScraftPlugin FigCraft (3980 & 4131)
local C_SHELL_BG = Color3.fromHex("#151821")
local C_TRAY_BG = Color3.fromHex("#0B0E14")
local C_CARD_BG = Color3.fromHex("#07090E")
local C_ROW_BG = Color3.fromHex("#111622")
local C_GOLD = Color3.fromHex("#D99B26")
local C_BORDER_MUTED = Color3.fromHex("#1E293B")
local C_CYAN = Color3.fromHex("#38BDF8")
local C_PURPLE = Color3.fromHex("#C084FC")
local C_GREEN = Color3.fromHex("#32E855")
local C_ORANGE = Color3.fromHex("#FB923C")
local C_YELLOW = Color3.fromHex("#FACC15")
local C_ROSE = Color3.fromHex("#F43F5E")

local ROLE_CYCLE = { "FRAME", "BAKE BG", "BUTTON", "IMAGE" }
local ROLE_STYLES: { [string]: { stroke: Color3, top: Color3, bot: Color3 } } = {
	["FRAME"] = { stroke = C_CYAN, top = Color3.fromRGB(10, 54, 82), bot = Color3.fromRGB(3, 19, 30) },
	["BAKE BG"] = { stroke = C_PURPLE, top = Color3.fromRGB(57, 18, 97), bot = Color3.fromRGB(20, 6, 36) },
	["BUTTON"] = { stroke = C_GREEN, top = Color3.fromRGB(11, 66, 29), bot = Color3.fromRGB(3, 21, 9) },
	["IMAGE"] = { stroke = C_YELLOW, top = Color3.fromRGB(82, 49, 7), bot = Color3.fromRGB(31, 17, 2) },
}

-- 42 Stackable Animations organized into 4 Topbar Tabs: MASUK, HOVER, IDLE, KELUAR
local MASUK_SLOTS = {
	{ tag = "_popin", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_zoomin", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_slideup", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_dropin", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_slideleft", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_slideright", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_fadein", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_cascade", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_flipin", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_elasticin", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_expandx", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_expandy", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
}

local HOVER_SLOTS = {
	{ tag = "_3dpress", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_gleam", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_lean", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_tiltleft", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_jump", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_wobble", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_glow", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_brighten", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_burst", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_ripple", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_shake", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_smooth", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
}

local IDLE_SLOTS = {
	{ tag = "_float", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_breathe", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_pulse", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_sway", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_glowloop", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_shimmer", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_spin", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_bobble", activeColor = "cyan", stroke = C_CYAN, top = Color3.fromRGB(10, 48, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_jellyidle", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
}

local KELUAR_SLOTS = {
	{ tag = "_popout", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_zoomout", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_slidedown", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_slideout", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_slideoutleft", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_fadeout", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_shrink", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_flipout", activeColor = "purple", stroke = C_PURPLE, top = Color3.fromRGB(45, 12, 77), bot = Color3.fromRGB(9, 11, 16) },
	{ tag = "_close", activeColor = "rose", stroke = C_ROSE, top = Color3.fromRGB(74, 10, 27), bot = Color3.fromRGB(9, 11, 16) },
}

local ALL_SLOTS = {}
for _, s in ipairs(MASUK_SLOTS) do table.insert(ALL_SLOTS, s) end
for _, s in ipairs(HOVER_SLOTS) do table.insert(ALL_SLOTS, s) end
for _, s in ipairs(IDLE_SLOTS) do table.insert(ALL_SLOTS, s) end
for _, s in ipairs(KELUAR_SLOTS) do table.insert(ALL_SLOTS, s) end

local function getFont(weight: Enum.FontWeight): Font
	local ok, f = pcall(function() return Font.fromName("Montserrat", weight) end)
	if ok and f then return f end
	return Font.fromEnum(Enum.Font.GothamBold)
end

local FONT_BLACK = getFont(Enum.FontWeight.Heavy)
local FONT_BOLD = getFont(Enum.FontWeight.Bold)
local FONT_SEMI = getFont(Enum.FontWeight.SemiBold)

local function addCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

local function addStroke(inst: GuiObject, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	return s
end

local function addGrad(inst: GuiObject, top: Color3, bot: Color3, rot: number?): UIGradient
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(top, bot)
	g.Rotation = rot or 90
	g.Parent = inst
	return g
end

local function addInnerBrackets(parent: GuiObject, color: Color3, inset: number, radius: number): UIStroke
	local frame = Instance.new("Frame")
	frame.Name = "InnerBracket"
	frame.Position = UDim2.fromOffset(inset, inset)
	frame.Size = UDim2.new(1, -inset * 2, 1, -inset * 2)
	frame.BackgroundTransparency = 1
	frame.ZIndex = parent.ZIndex + 2
	frame.Parent = parent
	addCorner(frame, radius)

	local st = addStroke(frame, color, 1.4)
	st.Transparency = 0.15
	local grad = Instance.new("UIGradient")
	grad.Rotation = 38
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.00, 0.00), NumberSequenceKeypoint.new(0.24, 0.00),
		NumberSequenceKeypoint.new(0.34, 1.00), NumberSequenceKeypoint.new(0.66, 1.00),
		NumberSequenceKeypoint.new(0.76, 0.00), NumberSequenceKeypoint.new(1.00, 0.00),
	})
	grad.Parent = st
	return st
end

local function makeOutlinedLabel(parent: Instance, text: string, sizePx: number, color: Color3, pos: UDim2, sz: UDim2, align: Enum.TextXAlignment?): (TextLabel, TextLabel)
	local baseZ = (parent:IsA("GuiObject") and parent.ZIndex or 1) + 3
	local shadow = Instance.new("TextLabel")
	shadow.BackgroundTransparency = 1
	shadow.Position = pos + UDim2.fromOffset(0, 1.5)
	shadow.Size = sz
	shadow.FontFace = FONT_BLACK
	shadow.TextSize = sizePx
	shadow.TextColor3 = Color3.new(0, 0, 0)
	shadow.Text = text
	shadow.TextXAlignment = align or Enum.TextXAlignment.Center
	shadow.TextWrapped = true
	shadow.TextTruncate = Enum.TextTruncate.AtEnd
	shadow.ZIndex = baseZ
	shadow.Parent = parent

	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Position = pos
	lbl.Size = sz
	lbl.FontFace = FONT_BLACK
	lbl.TextSize = sizePx
	lbl.TextColor3 = color
	lbl.Text = text
	lbl.TextXAlignment = align or Enum.TextXAlignment.Center
	lbl.TextWrapped = true
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.ZIndex = baseZ + 1
	lbl.Parent = parent
	local ts = Instance.new("UIStroke")
	ts.Color = Color3.new(0, 0, 0)
	ts.Thickness = 1.1
	ts.Parent = lbl
	return lbl, shadow
end

local skinAssets: { [string]: string } = {
	ecf2eed60986eff7 = "rbxassetid://122294744153206",
	logo_s = "rbxassetid://97026776524468",
	spark_4pt = "rbxassetid://95348918737417",
	icon_fetch = "rbxassetid://100744660831994",
	icon_preview = "rbxassetid://94089547545345",
	icon_build = "rbxassetid://131729865216786",
	icon_1img = "rbxassetid://91999992828475",
	icon_check = "rbxassetid://107394796703190",
	icon_arr_l = "rbxassetid://103331783508040",
	icon_arr_u = "rbxassetid://71175347985095",
	icon_arr_d = "rbxassetid://76321854665143",
	icon_arr_r = "rbxassetid://87429770666980",
	icon_indent = "rbxassetid://124641915836687",
	icon_play = "rbxassetid://133843275440911",
	icon_apply = "rbxassetid://108146844639864",
	chip_purple = "rbxassetid://113302798613731",
	chip_cyan = "rbxassetid://111606294166615",
	chip_rose = "rbxassetid://133469736641588",
	chip_slate = "rbxassetid://98320396637894",
}

local roleOverrides: { [string]: string } = {}
local currentFetch: { [string]: any }? = nil
local lastUploadedIds: { number } = {}
local makeOpenUse = true
local activeTags: { [string]: boolean } = { _3dpress = true, _gleam = true, _burst = true }
local currentTab = 1

-- Slightly larger & wider compact UI (~316x475 on 1019x551 viewport)
local BASE_W = 416
local BASE_H_TAB1 = 626
local BASE_H_TAB2 = 626

local oldGui = CoreGui:FindFirstChild("ScraftFloatingPlugin")
if oldGui then oldGui:Destroy() end

local toolbar = plugin:CreateToolbar("Scraft")
local toggleBtn = toolbar:CreateButton("ScraftToggle", "Toggle Scraft Floating UI", "rbxassetid://97026776524468", "SCRAFT")
toggleBtn.ClickableWhenViewportHidden = true
toggleBtn:SetActive(false)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "ScraftFloatingPlugin"
screenGui.DisplayOrder = 1000
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.IgnoreGuiInset = true
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = CoreGui

plugin.Unloading:Connect(function()
	if screenGui.Parent then screenGui:Destroy() end
end)

toggleBtn.Click:Connect(function()
	screenGui.Enabled = not screenGui.Enabled
	toggleBtn:SetActive(screenGui.Enabled)
end)

local function getViewportSize(): Vector2
	local cam = workspace.CurrentCamera
	return if cam and cam.ViewportSize.Y > 100 then cam.ViewportSize else Vector2.new(1280, 720)
end

local function computeTargetScale(): number
	local vp = getViewportSize()
	return math.clamp((vp.Y - 76) / BASE_H_TAB1, 0.60, 0.77)
end

local savedPos = plugin:GetSetting(POS_SETTING_KEY)
local initX = (type(savedPos) == "table" and tonumber(savedPos.x)) or 24
local initY = (type(savedPos) == "table" and tonumber(savedPos.y)) or 24

local windowFrame = Instance.new("Frame")
windowFrame.Name = "ScraftWindow"
windowFrame.Position = UDim2.fromOffset(initX, initY)
windowFrame.Size = UDim2.fromOffset(BASE_W, BASE_H_TAB1)
windowFrame.BackgroundColor3 = C_SHELL_BG
windowFrame.Active = true
windowFrame.Parent = screenGui
addCorner(windowFrame, 13)
addStroke(windowFrame, Color3.new(0, 0, 0), 2.2)

local uiScale = Instance.new("UIScale")
uiScale.Scale = computeTargetScale()
uiScale.Parent = windowFrame

local function clampWindowPos()
	local vp = getViewportSize()
	local s = uiScale.Scale
	local curH = if currentTab == 1 then BASE_H_TAB1 else BASE_H_TAB2
	local maxX = math.max(8, vp.X - math.round(BASE_W * s) - 8)
	local maxY = math.max(8, vp.Y - math.round(curH * s) - 8)
	windowFrame.Position = UDim2.fromOffset(
		math.clamp(windowFrame.Position.X.Offset, 8, maxX),
		math.clamp(windowFrame.Position.Y.Offset, 8, maxY)
	)
end
clampWindowPos()

-- Header Banner (Draggable handle)
local header = Instance.new("Frame")
header.Name = "HeaderBanner"
header.Size = UDim2.fromOffset(BASE_W, 58)
header.BackgroundColor3 = Color3.new(1, 1, 1)
header.ClipsDescendants = true
header.Active = true
header.ZIndex = 5
header.Parent = windowFrame
addCorner(header, 13)
local headerStroke = addStroke(header, C_CYAN, 2.0)
local headerGrad = addGrad(header, Color3.fromRGB(10, 52, 82), Color3.fromRGB(13, 17, 26), 25)

local hdrHalftone = Instance.new("ImageLabel")
hdrHalftone.Position = UDim2.new(1, -92, 0, -14)
hdrHalftone.Size = UDim2.fromOffset(96, 86)
hdrHalftone.Rotation = -140
hdrHalftone.BackgroundTransparency = 1
hdrHalftone.Image = skinAssets.ecf2eed60986eff7
hdrHalftone.ImageTransparency = 0.84
hdrHalftone.ScaleType = Enum.ScaleType.Fit
hdrHalftone.ZIndex = 6
hdrHalftone.Parent = header

local hdrSpark1 = Instance.new("ImageLabel")
hdrSpark1.Position = UDim2.fromOffset(272, 9)
hdrSpark1.Size = UDim2.fromOffset(10, 10)
hdrSpark1.BackgroundTransparency = 1
hdrSpark1.Image = skinAssets.spark_4pt
hdrSpark1.ImageColor3 = Color3.fromHex("#E0F2FE")
hdrSpark1.ZIndex = 7
hdrSpark1.Parent = header

local hdrSpark2 = Instance.new("ImageLabel")
hdrSpark2.Position = UDim2.fromOffset(284, 20)
hdrSpark2.Size = UDim2.fromOffset(6, 6)
hdrSpark2.BackgroundTransparency = 1
hdrSpark2.Image = skinAssets.spark_4pt
hdrSpark2.ImageColor3 = Color3.fromHex("#E0F2FE")
hdrSpark2.ZIndex = 7
hdrSpark2.Parent = header

local logoBadge = Instance.new("Frame")
logoBadge.Position = UDim2.fromOffset(10, 8)
logoBadge.Size = UDim2.fromOffset(42, 42)
logoBadge.BackgroundColor3 = Color3.new(1, 1, 1)
logoBadge.ZIndex = 7
logoBadge.Parent = header
addCorner(logoBadge, 10)
local badgeStroke = addStroke(logoBadge, C_CYAN, 2.2)
local badgeGrad = addGrad(logoBadge, Color3.fromRGB(12, 60, 92), Color3.fromRGB(5, 9, 18), 45)
local badgeBracket = addInnerBrackets(logoBadge, Color3.fromHex("#E0F2FE"), 3, 7)

local logoImg = Instance.new("ImageLabel")
logoImg.Position = UDim2.fromOffset(5, 5)
logoImg.Size = UDim2.fromOffset(32, 32)
logoImg.BackgroundTransparency = 1
logoImg.Image = skinAssets.logo_s
logoImg.ScaleType = Enum.ScaleType.Fit
logoImg.ZIndex = 9
logoImg.Parent = logoBadge

makeOutlinedLabel(header, "SCRAFT", 16, Color3.new(1, 1, 1), UDim2.fromOffset(60, 8), UDim2.fromOffset(130, 22), Enum.TextXAlignment.Left)
local targetLbl, targetShadow = makeOutlinedLabel(header, "SELECTED: (NONE)", 9.5, Color3.fromHex("#BAE6FD"), UDim2.fromOffset(60, 32), UDim2.fromOffset(250, 14), Enum.TextXAlignment.Left)

do
	local dragging = false
	local dragStart = Vector2.zero
	local startPos = Vector2.zero

	header.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = Vector2.new(windowFrame.Position.X.Offset, windowFrame.Position.Y.Offset)
		end
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
			local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
			windowFrame.Position = UDim2.fromOffset(math.round(startPos.X + delta.X), math.round(startPos.Y + delta.Y))
			clampWindowPos()
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and dragging then
			dragging = false
			plugin:SetSetting(POS_SETTING_KEY, { x = windowFrame.Position.X.Offset, y = windowFrame.Position.Y.Offset })
		end
	end)
end

local function createCleanBtn(parent: Instance, labelText: string, pos: UDim2, sz: UDim2, strokeCol: Color3, topCol: Color3, botCol: Color3, txtCol: Color3, iconKey: string?, textSize: number?): (TextButton, UIStroke, UIGradient, TextLabel, UIStroke, TextLabel)
	local btn = Instance.new("TextButton")
	btn.Position = pos
	btn.Size = sz
	btn.BackgroundColor3 = Color3.new(1, 1, 1)
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ClipsDescendants = true
	btn.ZIndex = 8
	btn.Parent = parent
	addCorner(btn, 9)
	local st = addStroke(btn, strokeCol, 2.1)
	local gr = addGrad(btn, topCol, botCol, 30)

	local ht = Instance.new("ImageLabel")
	ht.Position = UDim2.new(1, -56, 0, -10)
	ht.Size = UDim2.fromOffset(64, 64)
	ht.Rotation = -140
	ht.BackgroundTransparency = 1
	ht.Image = skinAssets.ecf2eed60986eff7
	ht.ImageTransparency = 0.84
	ht.ScaleType = Enum.ScaleType.Fit
	ht.ZIndex = 9
	ht.Parent = btn

	local band = Instance.new("Frame")
	band.Position = UDim2.new(0.45, 0, -0.45, 0)
	band.Size = UDim2.fromOffset(12, 90)
	band.Rotation = -28
	band.BackgroundColor3 = Color3.new(1, 1, 1)
	band.BackgroundTransparency = 0.94
	band.BorderSizePixel = 0
	band.ZIndex = 9
	band.Parent = btn

	local sp1 = Instance.new("ImageLabel")
	sp1.Position = UDim2.new(1, -14, 0, 4)
	sp1.Size = UDim2.fromOffset(8, 8)
	sp1.BackgroundTransparency = 1
	sp1.Image = skinAssets.spark_4pt
	sp1.ImageColor3 = txtCol
	sp1.ZIndex = 10
	sp1.Parent = btn

	local sp2 = Instance.new("ImageLabel")
	sp2.Position = UDim2.new(0, 6, 1, -11)
	sp2.Size = UDim2.fromOffset(6, 6)
	sp2.BackgroundTransparency = 1
	sp2.Image = skinAssets.spark_4pt
	sp2.ImageColor3 = txtCol
	sp2.ZIndex = 10
	sp2.Parent = btn

	local brk = addInnerBrackets(btn, txtCol, 3, 6)

	local xOffset = 0
	if iconKey then
		local ico = Instance.new("ImageLabel")
		ico.Name = "BtnIcon"
		ico.Position = UDim2.new(0, 9, 0.5, -7)
		ico.Size = UDim2.fromOffset(14, 14)
		ico.BackgroundTransparency = 1
		ico.Image = skinAssets[iconKey] or ""
		ico.ScaleType = Enum.ScaleType.Fit
		ico.ZIndex = 11
		ico.Parent = btn
		xOffset = 18
	end

	local lbl, sh = makeOutlinedLabel(btn, labelText, textSize or 11, txtCol, UDim2.fromOffset(xOffset, 0), UDim2.new(1, -xOffset, 1, 0), Enum.TextXAlignment.Center)
	return btn, st, gr, lbl, brk, sh
end

local syncHeaderBtn = createCleanBtn(header, "SYNC", UDim2.fromOffset(328, 13), UDim2.fromOffset(76, 32), C_CYAN, Color3.fromRGB(10, 61, 92), Color3.fromRGB(4, 22, 36), Color3.fromHex("#BAE6FD"), nil, 11)

-- Inner Tray
local TRAY_W = BASE_W - 16 -- 400
local innerTray = Instance.new("Frame")
innerTray.Position = UDim2.fromOffset(8, 64)
innerTray.Size = UDim2.fromOffset(TRAY_W, BASE_H_TAB1 - 72) -- 400 x 554
innerTray.BackgroundColor3 = C_TRAY_BG
innerTray.ClipsDescendants = true
innerTray.Active = true
innerTray.ZIndex = 2
innerTray.Parent = windowFrame
addCorner(innerTray, 10)
addStroke(innerTray, C_GOLD, 1.5)

-- Tab Switcher
local tabSwitcher = Instance.new("Frame")
tabSwitcher.Position = UDim2.fromOffset(10, 10)
tabSwitcher.Size = UDim2.fromOffset(TRAY_W - 20, 36) -- 380
tabSwitcher.BackgroundColor3 = C_CARD_BG
tabSwitcher.Active = true
tabSwitcher.ZIndex = 4
tabSwitcher.Parent = innerTray
addCorner(tabSwitcher, 9)
addStroke(tabSwitcher, C_BORDER_MUTED, 1.2)

local TAB_BTN_W = math.floor((TRAY_W - 32) / 2) -- 184
local tab1Btn, tab1Stroke, tab1Grad, tab1Lbl, tab1Brk = createCleanBtn(tabSwitcher, "SYNC & PREVIEW", UDim2.fromOffset(4, 3), UDim2.fromOffset(TAB_BTN_W, 30), C_CYAN, Color3.fromRGB(10, 61, 92), Color3.fromRGB(4, 22, 36), Color3.fromHex("#BAE6FD"), nil, 10.5)
local tab2Btn, tab2Stroke, tab2Grad, tab2Lbl, tab2Brk = createCleanBtn(tabSwitcher, "ANIMATION STUDIO", UDim2.fromOffset(TAB_BTN_W + 8, 3), UDim2.fromOffset(TAB_BTN_W, 30), C_BORDER_MUTED, Color3.fromHex("#0E131D"), Color3.fromHex("#0E131D"), Color3.fromHex("#94A3B8"), nil, 10.5)
tab2Stroke.Thickness = 0
tab2Brk.Enabled = false

local tab1Page = Instance.new("Frame")
tab1Page.Position = UDim2.fromOffset(0, 48)
tab1Page.Size = UDim2.new(1, 0, 1, -48) -- 400 x 506
tab1Page.BackgroundTransparency = 1
tab1Page.Active = true
tab1Page.ZIndex = 3
tab1Page.Parent = innerTray

local tab2Page = Instance.new("Frame")
tab2Page.Position = UDim2.fromOffset(0, 48)
tab2Page.Size = UDim2.new(1, 0, 1, -48) -- 400 x 506
tab2Page.BackgroundTransparency = 1
tab2Page.Active = true
tab2Page.Visible = false
tab2Page.ZIndex = 3
tab2Page.Parent = innerTray

local function switchTab(tabIdx: number)
	currentTab = tabIdx
	tab1Page.Visible = (tabIdx == 1)
	tab2Page.Visible = (tabIdx == 2)
	if tabIdx == 1 then
		windowFrame.Size = UDim2.fromOffset(BASE_W, BASE_H_TAB1)
		innerTray.Size = UDim2.fromOffset(TRAY_W, BASE_H_TAB1 - 72)
		headerStroke.Color = C_CYAN; badgeStroke.Color = C_CYAN
		badgeBracket.Color = Color3.fromHex("#E0F2FE")
		headerGrad.Color = ColorSequence.new(Color3.fromRGB(10, 52, 82), Color3.fromRGB(13, 17, 26))
		badgeGrad.Color = ColorSequence.new(Color3.fromRGB(12, 60, 92), Color3.fromRGB(5, 9, 18))
		targetLbl.TextColor3 = Color3.fromHex("#BAE6FD")
		tab1Stroke.Color = C_CYAN; tab1Stroke.Thickness = 2.1; tab1Brk.Enabled = true
		tab1Grad.Color = ColorSequence.new(Color3.fromRGB(10, 61, 92), Color3.fromRGB(4, 22, 36))
		tab1Lbl.TextColor3 = Color3.fromHex("#BAE6FD")
		tab2Stroke.Thickness = 0; tab2Brk.Enabled = false
		tab2Grad.Color = ColorSequence.new(Color3.fromHex("#0E131D"), Color3.fromHex("#0E131D"))
		tab2Lbl.TextColor3 = Color3.fromHex("#94A3B8")
	else
		windowFrame.Size = UDim2.fromOffset(BASE_W, BASE_H_TAB2)
		innerTray.Size = UDim2.fromOffset(TRAY_W, BASE_H_TAB2 - 72)
		headerStroke.Color = C_PURPLE; badgeStroke.Color = C_PURPLE
		badgeBracket.Color = Color3.fromHex("#FAE8FF")
		headerGrad.Color = ColorSequence.new(Color3.fromRGB(46, 12, 77), Color3.fromRGB(13, 17, 26))
		badgeGrad.Color = ColorSequence.new(Color3.fromRGB(46, 12, 77), Color3.fromRGB(5, 9, 18))
		targetLbl.TextColor3 = Color3.fromHex("#E9D5FF")
		tab2Stroke.Color = C_PURPLE; tab2Stroke.Thickness = 2.1; tab2Brk.Enabled = true
		tab2Grad.Color = ColorSequence.new(Color3.fromRGB(61, 10, 92), Color3.fromRGB(24, 4, 36))
		tab2Lbl.TextColor3 = Color3.fromHex("#F3E8FF")
		tab1Stroke.Thickness = 0; tab1Brk.Enabled = false
		tab1Grad.Color = ColorSequence.new(Color3.fromHex("#0E131D"), Color3.fromHex("#0E131D"))
		tab1Lbl.TextColor3 = Color3.fromHex("#94A3B8")
	end
	clampWindowPos()
end

tab1Btn.MouseButton1Click:Connect(function() switchTab(1) end)
tab2Btn.MouseButton1Click:Connect(function() switchTab(2) end)

-- ============================================================================
-- TAB 1: SYNC & PREVIEW (400px inner tray)
-- ============================================================================
local BTN_W4 = 90
local fetchBtn = createCleanBtn(tab1Page, "FETCH", UDim2.fromOffset(10, 6), UDim2.fromOffset(BTN_W4, 36), C_CYAN, Color3.fromRGB(12, 61, 92), Color3.fromRGB(4, 22, 36), Color3.fromHex("#BAE6FD"), "icon_fetch", 10.5)
local previewBtn, _, _, previewLbl, _, previewShadow = createCleanBtn(tab1Page, "PREVIEW", UDim2.fromOffset(106, 6), UDim2.fromOffset(BTN_W4, 36), C_PURPLE, Color3.fromRGB(61, 10, 92), Color3.fromRGB(24, 4, 36), Color3.fromHex("#F3E8FF"), "icon_preview", 10)
local buildBtn = createCleanBtn(tab1Page, "BUILD", UDim2.fromOffset(202, 6), UDim2.fromOffset(BTN_W4, 36), C_GREEN, Color3.fromRGB(14, 77, 36), Color3.fromRGB(3, 23, 10), Color3.fromHex("#86EFAC"), "icon_build", 10.5)
local oneImgBtn = createCleanBtn(tab1Page, "1-IMG", UDim2.fromOffset(298, 6), UDim2.fromOffset(BTN_W4, 36), C_ORANGE, Color3.fromRGB(74, 36, 5), Color3.fromRGB(27, 13, 2), Color3.fromHex("#FED7AA"), "icon_1img", 10.5)

local openUseToggle = Instance.new("TextButton")
openUseToggle.Position = UDim2.fromOffset(10, 50)
openUseToggle.Size = UDim2.fromOffset(234, 32)
openUseToggle.BackgroundColor3 = Color3.fromHex("#0D131F")
openUseToggle.Text = ""
openUseToggle.AutoButtonColor = false
openUseToggle.ZIndex = 6
openUseToggle.Parent = tab1Page
addCorner(openUseToggle, 7)
addStroke(openUseToggle, C_GREEN, 1.7)

local checkSq = Instance.new("Frame")
checkSq.Position = UDim2.fromOffset(7, 7)
checkSq.Size = UDim2.fromOffset(18, 18)
checkSq.BackgroundColor3 = Color3.fromHex("#22C55E")
checkSq.ZIndex = 7
checkSq.Parent = openUseToggle
addCorner(checkSq, 4)
addStroke(checkSq, Color3.fromHex("#86EFAC"), 1.4)

local checkMark = Instance.new("ImageLabel")
checkMark.Position = UDim2.fromOffset(3, 3)
checkMark.Size = UDim2.fromOffset(12, 12)
checkMark.BackgroundTransparency = 1
checkMark.Image = skinAssets.icon_check
checkMark.ScaleType = Enum.ScaleType.Fit
checkMark.ZIndex = 8
checkMark.Parent = checkSq

makeOutlinedLabel(openUseToggle, "MAKE OPEN-USE ON UPLOAD", 9.5, Color3.fromHex("#F8FAFC"), UDim2.fromOffset(31, 0), UDim2.fromOffset(198, 32), Enum.TextXAlignment.Left)

local openUseNowBtn = createCleanBtn(tab1Page, "OPEN-USE NOW", UDim2.fromOffset(250, 50), UDim2.fromOffset(140, 32), C_YELLOW, Color3.fromRGB(74, 43, 4), Color3.fromRGB(27, 15, 2), Color3.fromHex("#FDE047"), nil, 10)

local nudgeBar = Instance.new("Frame")
nudgeBar.Position = UDim2.fromOffset(10, 90)
nudgeBar.Size = UDim2.fromOffset(TRAY_W - 20, 34) -- 380
nudgeBar.BackgroundColor3 = Color3.fromHex("#0D131F")
nudgeBar.ZIndex = 6
nudgeBar.Parent = tab1Page
addCorner(nudgeBar, 7)
addStroke(nudgeBar, C_CYAN, 1.4)

local nudgeLbl = Instance.new("TextLabel")
nudgeLbl.Position = UDim2.fromOffset(8, 0)
nudgeLbl.Size = UDim2.fromOffset(48, 34)
nudgeLbl.BackgroundTransparency = 1
nudgeLbl.FontFace = FONT_BOLD
nudgeLbl.TextSize = 8.5
nudgeLbl.TextColor3 = Color3.fromHex("#94A3B8")
nudgeLbl.Text = "MOVE UI"
nudgeLbl.TextXAlignment = Enum.TextXAlignment.Left
nudgeLbl.ZIndex = 7
nudgeLbl.Parent = nudgeBar

local stepBox = Instance.new("TextBox")
stepBox.Position = UDim2.fromOffset(56, 5)
stepBox.Size = UDim2.fromOffset(44, 24)
stepBox.BackgroundColor3 = C_CARD_BG
stepBox.FontFace = FONT_BLACK
stepBox.TextSize = 9.5
stepBox.TextColor3 = Color3.fromHex("#BAE6FD")
stepBox.Text = "10px"
stepBox.ClearTextOnFocus = false
stepBox.ClipsDescendants = true
stepBox.TextWrapped = true
stepBox.TextTruncate = Enum.TextTruncate.AtEnd
stepBox.ZIndex = 7
stepBox.Parent = nudgeBar
addCorner(stepBox, 5)
addStroke(stepBox, Color3.fromHex("#334155"), 1.2)

local function makeNudgeBtn(x: number, w: number, iconKey: string?, txt: string, accentCol: Color3?, fillCol: Color3?, txtCol: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.Position = UDim2.fromOffset(x, 5)
	b.Size = UDim2.fromOffset(w, 24)
	b.BackgroundColor3 = fillCol or Color3.fromHex("#132238")
	b.FontFace = FONT_BLACK
	b.TextSize = 9.5
	b.TextColor3 = txtCol or Color3.fromHex("#BAE6FD")
	b.Text = if iconKey then "" else txt
	b.ZIndex = 7
	b.Parent = nudgeBar
	addCorner(b, 5)
	addStroke(b, accentCol or C_CYAN, 1.3)
	if iconKey then
		local ico = Instance.new("ImageLabel")
		ico.Position = UDim2.new(0.5, -5, 0.5, -5)
		ico.Size = UDim2.fromOffset(10, 10)
		ico.BackgroundTransparency = 1
		ico.Image = skinAssets[iconKey] or ""
		ico.ScaleType = Enum.ScaleType.Fit
		ico.ZIndex = 8
		ico.Parent = b
	end
	return b
end

local nudgeL = makeNudgeBtn(104, 36, "icon_arr_l", "<")
local nudgeU = makeNudgeBtn(143, 36, "icon_arr_u", "^")
local nudgeD = makeNudgeBtn(182, 36, "icon_arr_d", "v")
local nudgeR = makeNudgeBtn(221, 36, "icon_arr_r", ">")
local nudgeCtr = makeNudgeBtn(261, 48, nil, "CTR", C_PURPLE, Color3.fromHex("#2E1049"), Color3.fromHex("#F3E8FF"))
local nudgeFreeBtn = makeNudgeBtn(313, 60, nil, "FREE", C_GOLD, Color3.fromHex("#3B2305"), Color3.fromHex("#FDE68A"))

local prevSecLbl = Instance.new("TextLabel")
prevSecLbl.Position = UDim2.fromOffset(10, 132)
prevSecLbl.Size = UDim2.fromOffset(300, 14)
prevSecLbl.BackgroundTransparency = 1
prevSecLbl.FontFace = FONT_BOLD
prevSecLbl.TextSize = 9.5
prevSecLbl.TextColor3 = C_GOLD
prevSecLbl.Text = "LIVE UI PREVIEW (FIGCRAFT SELECTION)"
prevSecLbl.TextXAlignment = Enum.TextXAlignment.Left
prevSecLbl.ZIndex = 5
prevSecLbl.Parent = tab1Page

local previewViewport = Instance.new("Frame")
previewViewport.Position = UDim2.fromOffset(10, 148)
previewViewport.Size = UDim2.fromOffset(TRAY_W - 20, 100)
previewViewport.BackgroundColor3 = C_CARD_BG
previewViewport.ZIndex = 5
previewViewport.Parent = tab1Page
addCorner(previewViewport, 9)
addStroke(previewViewport, C_BORDER_MUTED, 1.4)

local miniWireframe = Instance.new("Frame")
miniWireframe.Position = UDim2.fromOffset(85, 8)
miniWireframe.Size = UDim2.fromOffset(210, 84)
miniWireframe.BackgroundColor3 = Color3.fromHex("#0D131F")
miniWireframe.ClipsDescendants = true
miniWireframe.ZIndex = 6
miniWireframe.Parent = previewViewport
addCorner(miniWireframe, 5)
addStroke(miniWireframe, C_CYAN, 1.4)

local wireHint = Instance.new("TextLabel")
wireHint.Size = UDim2.fromScale(1, 1)
wireHint.BackgroundTransparency = 1
wireHint.FontFace = FONT_SEMI
wireHint.TextSize = 9.5
wireHint.TextColor3 = Color3.fromHex("#64748B")
wireHint.Text = "Click SYNC / FETCH to preview selection"
wireHint.TextWrapped = true
wireHint.TextTruncate = Enum.TextTruncate.AtEnd
wireHint.ZIndex = 7
wireHint.Parent = miniWireframe

local livePreviewImg = Instance.new("ImageLabel")
livePreviewImg.Position = UDim2.fromOffset(8, 6)
livePreviewImg.Size = UDim2.new(1, -16, 1, -12)
livePreviewImg.BackgroundTransparency = 1
livePreviewImg.ScaleType = Enum.ScaleType.Fit
livePreviewImg.Visible = false
livePreviewImg.ZIndex = 9
livePreviewImg.Parent = previewViewport

local cloudBarBtn = Instance.new("TextButton")
cloudBarBtn.Position = UDim2.fromOffset(10, 256)
cloudBarBtn.Size = UDim2.fromOffset(TRAY_W - 20, 26)
cloudBarBtn.BackgroundColor3 = C_ROW_BG
cloudBarBtn.FontFace = FONT_BLACK
cloudBarBtn.TextSize = 9.5
cloudBarBtn.TextColor3 = Color3.fromHex("#FBBF24")
cloudBarBtn.Text = "OPEN CLOUD KEY, GROUP ID & UNIVERSE CONFIG  [+]"
cloudBarBtn.ZIndex = 12
cloudBarBtn.Parent = tab1Page
addCorner(cloudBarBtn, 6)
addStroke(cloudBarBtn, C_GOLD, 1.3)

local configDrawer = Instance.new("Frame")
configDrawer.Position = UDim2.fromOffset(10, 286)
configDrawer.Size = UDim2.fromOffset(TRAY_W - 20, 182)
configDrawer.BackgroundColor3 = Color3.fromHex("#0D131F")
configDrawer.Visible = false
configDrawer.ZIndex = 20
configDrawer.Parent = tab1Page
addCorner(configDrawer, 9)
addStroke(configDrawer, C_GOLD, 1.5)

local function makeCfgInput(y: number, labelTxt: string, defaultTxt: string): TextBox
	local l = Instance.new("TextLabel")
	l.Position = UDim2.fromOffset(10, y)
	l.Size = UDim2.fromOffset(128, 22)
	l.BackgroundTransparency = 1
	l.FontFace = FONT_SEMI
	l.TextSize = 10
	l.TextColor3 = Color3.fromHex("#CBD5E1")
	l.Text = labelTxt
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.ZIndex = 21
	l.Parent = configDrawer

	local box = Instance.new("TextBox")
	box.Position = UDim2.fromOffset(142, y)
	box.Size = UDim2.fromOffset(226, 22)
	box.BackgroundColor3 = C_CARD_BG
	box.FontFace = FONT_SEMI
	box.TextSize = 10
	box.TextColor3 = Color3.new(1, 1, 1)
	box.Text = defaultTxt
	box.ClearTextOnFocus = false
	box.ClipsDescendants = true
	box.TextWrapped = true
	box.TextTruncate = Enum.TextTruncate.AtEnd
	box.ZIndex = 21
	box.Parent = configDrawer
	addCorner(box, 5)
	addStroke(box, Color3.fromHex("#334155"), 1.2)
	return box
end

local cfgApiKeyBox = makeCfgInput(10, "Open Cloud Key", "")
local cfgCreatorTypeBox = makeCfgInput(38, "Creator (user/group)", "user")
local cfgCreatorIdBox = makeCfgInput(66, "User / Group ID", "")
local cfgUniverseBox = makeCfgInput(94, "Universe ID", tostring(game.GameId))

local saveCfgBtn = createCleanBtn(configDrawer, "SAVE CONFIG", UDim2.fromOffset(10, 130), UDim2.fromOffset(174, 34), C_GREEN, Color3.fromRGB(14, 77, 36), Color3.fromRGB(3, 23, 10), Color3.fromHex("#86EFAC"), nil, 10.5)
saveCfgBtn.ZIndex = 22
local uploadSkinBtn = createCleanBtn(configDrawer, "REFRESH SKIN", UDim2.fromOffset(196, 130), UDim2.fromOffset(174, 34), C_CYAN, Color3.fromRGB(12, 61, 92), Color3.fromRGB(4, 22, 36), Color3.fromHex("#BAE6FD"), nil, 10.5)
uploadSkinBtn.ZIndex = 22

cloudBarBtn.MouseButton1Click:Connect(function()
	configDrawer.Visible = not configDrawer.Visible
	cloudBarBtn.Text = if configDrawer.Visible
		then "OPEN CLOUD KEY, GROUP ID & UNIVERSE CONFIG  [-]"
		else "OPEN CLOUD KEY, GROUP ID & UNIVERSE CONFIG  [+]"
end)

local treeSecLbl = Instance.new("TextLabel")
treeSecLbl.Position = UDim2.fromOffset(10, 290)
treeSecLbl.Size = UDim2.fromOffset(360, 14)
treeSecLbl.BackgroundTransparency = 1
treeSecLbl.FontFace = FONT_BOLD
treeSecLbl.TextSize = 9.5
treeSecLbl.TextColor3 = C_GOLD
treeSecLbl.Text = "LAYER ROLES & TAGS (CLICK TAG TO OVERRIDE)"
treeSecLbl.TextXAlignment = Enum.TextXAlignment.Left
treeSecLbl.ZIndex = 5
treeSecLbl.Parent = tab1Page

local treeScroll = Instance.new("ScrollingFrame")
treeScroll.Position = UDim2.fromOffset(10, 306)
treeScroll.Size = UDim2.fromOffset(TRAY_W - 20, 170)
treeScroll.BackgroundColor3 = C_CARD_BG
treeScroll.ScrollBarThickness = 4
treeScroll.ScrollBarImageColor3 = C_CYAN
treeScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
treeScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
treeScroll.ZIndex = 5
treeScroll.Parent = tab1Page
addCorner(treeScroll, 9)
addStroke(treeScroll, C_BORDER_MUTED, 1.4)

local treePad = Instance.new("UIPadding")
treePad.PaddingTop = UDim.new(0, 6); treePad.PaddingLeft = UDim.new(0, 6)
treePad.PaddingRight = UDim.new(0, 6); treePad.PaddingBottom = UDim.new(0, 6)
treePad.Parent = treeScroll

local treeList = Instance.new("UIListLayout")
treeList.Padding = UDim.new(0, 5)
treeList.SortOrder = Enum.SortOrder.LayoutOrder
treeList.Parent = treeScroll

local footerStatus = Instance.new("TextLabel")
footerStatus.Position = UDim2.fromOffset(12, 484)
footerStatus.Size = UDim2.fromOffset(TRAY_W - 24, 16)
footerStatus.BackgroundTransparency = 1
footerStatus.FontFace = FONT_BOLD
footerStatus.TextSize = 9.5
footerStatus.TextColor3 = Color3.fromHex("#64748B")
footerStatus.Text = "Ready - Klik SYNC untuk connect ke FigCraft"
footerStatus.TextXAlignment = Enum.TextXAlignment.Left
footerStatus.TextWrapped = true
footerStatus.TextTruncate = Enum.TextTruncate.AtEnd
footerStatus.ZIndex = 5
footerStatus.Parent = tab1Page

-- ============================================================================
-- TAB 2: ANIMATION STUDIO (Scrolling 2 Sections: Button & Frame Animations)
-- ============================================================================
local selCard = Instance.new("Frame")
selCard.Position = UDim2.fromOffset(10, 6)
selCard.Size = UDim2.fromOffset(TRAY_W - 20, 58)
selCard.BackgroundColor3 = C_CARD_BG
selCard.ZIndex = 5
selCard.Parent = tab2Page
addCorner(selCard, 9)
addStroke(selCard, C_BORDER_MUTED, 1.4)

local selLbl = Instance.new("TextLabel")
selLbl.Position = UDim2.fromOffset(10, 6)
selLbl.Size = UDim2.fromOffset(360, 15)
selLbl.BackgroundTransparency = 1
selLbl.FontFace = FONT_BOLD
selLbl.TextSize = 10
selLbl.TextColor3 = Color3.fromHex("#F8FAFC")
selLbl.Text = "Target: (Pilih UI di StarterGui)"
selLbl.TextXAlignment = Enum.TextXAlignment.Left
selLbl.TextWrapped = true
selLbl.TextTruncate = Enum.TextTruncate.AtEnd
selLbl.ZIndex = 6
selLbl.Parent = selCard

local selAllBtns = createCleanBtn(selCard, "SELECT ALL BUTTONS", UDim2.fromOffset(10, 25), UDim2.fromOffset(175, 26), C_CYAN, Color3.fromRGB(10, 54, 82), Color3.fromRGB(4, 22, 36), Color3.fromHex("#BAE6FD"), nil, 9.5)
local selRootBtn = createCleanBtn(selCard, "SELECT FRAME ROOT", UDim2.fromOffset(195, 25), UDim2.fromOffset(175, 26), C_PURPLE, Color3.fromRGB(57, 18, 97), Color3.fromRGB(24, 4, 36), Color3.fromHex("#F3E8FF"), nil, 9.5)

local fxLbl = Instance.new("TextLabel")
fxLbl.Position = UDim2.fromOffset(10, 70)
fxLbl.Size = UDim2.fromOffset(360, 14)
fxLbl.BackgroundTransparency = 1
fxLbl.FontFace = FONT_BOLD
fxLbl.TextSize = 9
fxLbl.TextColor3 = C_GOLD
fxLbl.Text = "ANIMATION EFFECTS (4 MENU SCROLLABLE BY TAB)"
fxLbl.TextXAlignment = Enum.TextXAlignment.Left
fxLbl.ZIndex = 5
fxLbl.Parent = tab2Page

local fxPanel = Instance.new("Frame")
fxPanel.Position = UDim2.fromOffset(10, 86)
fxPanel.Size = UDim2.fromOffset(TRAY_W - 20, 174)
fxPanel.BackgroundColor3 = C_CARD_BG
fxPanel.ClipsDescendants = true
fxPanel.Active = true
fxPanel.ZIndex = 5
fxPanel.Parent = tab2Page
addCorner(fxPanel, 9)
addStroke(fxPanel, C_BORDER_MUTED, 1.4)

local animTopbar = Instance.new("Frame")
animTopbar.Position = UDim2.fromOffset(6, 6)
animTopbar.Size = UDim2.fromOffset(TRAY_W - 32, 28) -- 368 x 28
animTopbar.BackgroundColor3 = Color3.fromHex("#0B111C")
animTopbar.Active = true
animTopbar.ZIndex = 6
animTopbar.Parent = fxPanel
addCorner(animTopbar, 7)
addStroke(animTopbar, C_BORDER_MUTED, 1.2)

local function makeTopAnimTab(x: number, title: string): (TextButton, UIStroke)
	local b = Instance.new("TextButton")
	b.Position = UDim2.fromOffset(x, 3)
	b.Size = UDim2.fromOffset(88, 22)
	b.BackgroundColor3 = Color3.fromHex("#0E131D")
	b.FontFace = FONT_BLACK
	b.TextSize = 9.2
	b.TextColor3 = Color3.fromHex("#94A3B8")
	b.Text = title
	b.AutoButtonColor = false
	b.ZIndex = 7
	b.Parent = animTopbar
	addCorner(b, 5)
	local st = addStroke(b, C_BORDER_MUTED, 1.4)
	st.Thickness = 0
	return b, st
end

local topTabMasuk, stTopMasuk = makeTopAnimTab(3, "MASUK")
local topTabHover, stTopHover = makeTopAnimTab(94, "HOVER")
local topTabIdle, stTopIdle = makeTopAnimTab(185, "IDLE")
local topTabKeluar, stTopKeluar = makeTopAnimTab(276, "KELUAR")

local fxScroll = Instance.new("ScrollingFrame")
fxScroll.Position = UDim2.fromOffset(4, 38)
fxScroll.Size = UDim2.new(1, -8, 1, -42)
fxScroll.BackgroundTransparency = 1
fxScroll.ScrollBarThickness = 4
fxScroll.ScrollBarImageColor3 = C_CYAN
fxScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
fxScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
fxScroll.ZIndex = 6
fxScroll.Parent = fxPanel

local fxPad = Instance.new("UIPadding")
fxPad.PaddingTop = UDim.new(0, 4); fxPad.PaddingBottom = UDim.new(0, 6)
fxPad.PaddingLeft = UDim.new(0, 4); fxPad.PaddingRight = UDim.new(0, 8)
fxPad.Parent = fxScroll

local chipRefs: { [string]: { bg: Frame, grad: UIGradient, skinImg: ImageLabel, lbl: TextLabel } } = {}

local function refreshChipVisual(tag: string, slot: typeof(MASUK_SLOTS[1]))
	local ref = chipRefs[tag]
	if not ref then return end
	local isOn = activeTags[tag] == true
	ref.grad.Color = if isOn
		then ColorSequence.new(slot.top, slot.bot)
		else ColorSequence.new(Color3.fromHex("#181D2A"), Color3.fromHex("#090B10"))
	ref.lbl.TextColor3 = if isOn then Color3.new(1, 1, 1) else Color3.fromHex("#94A3B8")
	local skinKey = if isOn then ("chip_" .. slot.activeColor) else "chip_slate"
	ref.skinImg.Image = skinAssets[skinKey] or ""
end

local function makeAnimPage(visible: boolean): Frame
	local pg = Instance.new("Frame")
	pg.Size = UDim2.new(1, 0, 0, 0)
	pg.AutomaticSize = Enum.AutomaticSize.Y
	pg.BackgroundTransparency = 1
	pg.Visible = visible
	pg.ZIndex = 6
	pg.Parent = fxScroll
	local lay = Instance.new("UIListLayout")
	lay.Padding = UDim.new(0, 5)
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	lay.Parent = pg
	return pg
end

local pageMasuk = makeAnimPage(true)
local pageHover = makeAnimPage(false)
local pageIdle = makeAnimPage(false)
local pageKeluar = makeAnimPage(false)

local function buildFxGroupInto(parentPage: Frame, titleText: string, titleCol: Color3, slots: { typeof(MASUK_SLOTS[1]) }, orderStart: number)
	local hdr = Instance.new("TextLabel")
	hdr.Size = UDim2.new(1, 0, 0, 14)
	hdr.BackgroundTransparency = 1
	hdr.FontFace = FONT_BLACK
	hdr.TextSize = 8.5
	hdr.TextColor3 = titleCol
	hdr.Text = titleText
	hdr.TextXAlignment = Enum.TextXAlignment.Left
	hdr.LayoutOrder = orderStart
	hdr.ZIndex = 6
	hdr.Parent = parentPage

	local gridContainer = Instance.new("Frame")
	local rows = math.ceil(#slots / 3)
	gridContainer.Size = UDim2.new(1, 0, 0, rows * 43)
	gridContainer.BackgroundTransparency = 1
	gridContainer.LayoutOrder = orderStart + 1
	gridContainer.ZIndex = 6
	gridContainer.Parent = parentPage

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(112, 38)
	grid.CellPadding = UDim2.fromOffset(7, 5)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = gridContainer

	for i, slot in ipairs(slots) do
		local chip = Instance.new("TextButton")
		chip.BackgroundTransparency = 1
		chip.Text = ""
		chip.LayoutOrder = i
		chip.ZIndex = 6
		chip.Parent = gridContainer

		local bg = Instance.new("Frame")
		bg.Position = UDim2.fromOffset(0, 3)
		bg.Size = UDim2.fromOffset(112, 31)
		bg.BackgroundColor3 = Color3.new(1, 1, 1)
		bg.ZIndex = 6
		bg.Parent = chip
		addCorner(bg, 5)
		local grad = addGrad(bg, Color3.fromHex("#181D2A"), Color3.fromHex("#090B10"), 90)

		local skinImg = Instance.new("ImageLabel")
		skinImg.Size = UDim2.fromScale(1, 1)
		skinImg.BackgroundTransparency = 1
		skinImg.ScaleType = Enum.ScaleType.Stretch
		skinImg.ZIndex = 7
		skinImg.Parent = chip

		local lbl = makeOutlinedLabel(chip, slot.tag, 9.2, Color3.fromHex("#94A3B8"), UDim2.fromOffset(0, 10), UDim2.fromOffset(112, 16))
		chipRefs[slot.tag] = { bg = bg, grad = grad, skinImg = skinImg, lbl = lbl }
		refreshChipVisual(slot.tag, slot)

		chip.MouseButton1Click:Connect(function()
			activeTags[slot.tag] = not (activeTags[slot.tag] == true)
			refreshChipVisual(slot.tag, slot)
		end)
	end
end

buildFxGroupInto(pageMasuk, "MASUK ANIMATIONS (FRAME & UI ENTRANCE)", C_CYAN, MASUK_SLOTS, 1)
buildFxGroupInto(pageHover, "HOVER & CLICK ANIMATIONS (BUTTON & FRAME)", C_GOLD, HOVER_SLOTS, 1)
buildFxGroupInto(pageIdle, "IDLE LOOP ANIMATIONS (BUTTON & FRAME)", C_PURPLE, IDLE_SLOTS, 1)
buildFxGroupInto(pageKeluar, "KELUAR & CLOSE ANIMATIONS (BUTTON & FRAME)", C_ROSE, KELUAR_SLOTS, 1)

local function selectAnimTopTab(cat: number)
	pageMasuk.Visible = (cat == 1)
	pageHover.Visible = (cat == 2)
	pageIdle.Visible = (cat == 3)
	pageKeluar.Visible = (cat == 4)
	fxScroll.CanvasPosition = Vector2.zero

	local function styleTab(b: TextButton, st: UIStroke, active: boolean, bgCol: Color3, borderCol: Color3, txtCol: Color3)
		b.BackgroundColor3 = if active then bgCol else Color3.fromHex("#0E131D")
		b.TextColor3 = if active then txtCol else Color3.fromHex("#94A3B8")
		st.Color = borderCol
		st.Thickness = if active then 1.6 else 0
	end
	styleTab(topTabMasuk, stTopMasuk, cat == 1, Color3.fromHex("#0C3D5C"), C_CYAN, Color3.fromHex("#BAE6FD"))
	styleTab(topTabHover, stTopHover, cat == 2, Color3.fromHex("#3B2305"), C_GOLD, Color3.fromHex("#FDE68A"))
	styleTab(topTabIdle, stTopIdle, cat == 3, Color3.fromHex("#2E1049"), C_PURPLE, Color3.fromHex("#F3E8FF"))
	styleTab(topTabKeluar, stTopKeluar, cat == 4, Color3.fromHex("#4C0B1B"), C_ROSE, Color3.fromHex("#FECDD3"))
	fxScroll.ScrollBarImageColor3 = if cat == 1 then C_CYAN elseif cat == 2 then C_GOLD elseif cat == 3 then C_PURPLE else C_ROSE
end

selectAnimTopTab(1)
topTabMasuk.MouseButton1Click:Connect(function() selectAnimTopTab(1) end)
topTabHover.MouseButton1Click:Connect(function() selectAnimTopTab(2) end)
topTabIdle.MouseButton1Click:Connect(function() selectAnimTopTab(3) end)
topTabKeluar.MouseButton1Click:Connect(function() selectAnimTopTab(4) end)

local tuneLbl = Instance.new("TextLabel")
tuneLbl.Position = UDim2.fromOffset(10, 266)
tuneLbl.Size = UDim2.fromOffset(220, 14)
tuneLbl.BackgroundTransparency = 1
tuneLbl.FontFace = FONT_BOLD
tuneLbl.TextSize = 9.5
tuneLbl.TextColor3 = C_GOLD
tuneLbl.Text = "PHYSICS & SFX TUNING"
tuneLbl.TextXAlignment = Enum.TextXAlignment.Left
tuneLbl.ZIndex = 5
tuneLbl.Parent = tab2Page

local tunePanel = Instance.new("Frame")
tunePanel.Position = UDim2.fromOffset(10, 282)
tunePanel.Size = UDim2.fromOffset(TRAY_W - 20, 110)
tunePanel.BackgroundColor3 = C_CARD_BG
tunePanel.Active = true
tunePanel.ZIndex = 5
tunePanel.Parent = tab2Page
addCorner(tunePanel, 9)
addStroke(tunePanel, C_BORDER_MUTED, 1.4)

local function makeTuneRow(y: number, name: string, defVal: string, strokeCol: Color3): TextBox
	local l = Instance.new("TextLabel")
	l.Position = UDim2.fromOffset(12, y)
	l.Size = UDim2.fromOffset(130, 18)
	l.BackgroundTransparency = 1
	l.FontFace = FONT_BOLD
	l.TextSize = 9.5
	l.TextColor3 = Color3.fromHex("#CBD5E1")
	l.Text = name
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.ZIndex = 6
	l.Parent = tunePanel

	local box = Instance.new("TextBox")
	box.Position = UDim2.fromOffset(244, y)
	box.Size = UDim2.fromOffset(124, 18)
	box.BackgroundColor3 = C_ROW_BG
	box.FontFace = FONT_BOLD
	box.TextSize = 9.2
	box.TextColor3 = Color3.new(1, 1, 1)
	box.Text = defVal
	box.ClearTextOnFocus = false
	box.ClipsDescendants = true
	box.TextWrapped = true
	box.TextTruncate = Enum.TextTruncate.AtEnd
	box.ZIndex = 6
	box.Parent = tunePanel
	addCorner(box, 5)
	addStroke(box, strokeCol, 1.2)
	return box
end

local hoverBox = makeTuneRow(4, "Hover Scale", "1.06x", C_CYAN)
local pressBox = makeTuneRow(25, "Press Scale", "0.94x", Color3.fromHex("#334155"))
local durBox = makeTuneRow(46, "Duration (sec)", "0.14s", Color3.fromHex("#334155"))
local sfxBox = makeTuneRow(67, "Click SFX ID", "rbxassetid://...", Color3.fromHex("#334155"))
local hoverSfxBox = makeTuneRow(88, "Hover SFX ID", "rbxassetid://...", C_CYAN)

local previewAnimBtn = createCleanBtn(tab2Page, "PREVIEW LIVE IN VIEWPORT", UDim2.fromOffset(10, 398), UDim2.fromOffset(TRAY_W - 20, 34), C_CYAN, Color3.fromRGB(12, 61, 92), Color3.fromRGB(4, 22, 36), Color3.fromHex("#BAE6FD"), "icon_play", 11)
local applyAnimBtn = createCleanBtn(tab2Page, "APPLY TAGS & INSTALL ANIMATOR", UDim2.fromOffset(10, 438), UDim2.fromOffset(TRAY_W - 20, 34), C_GREEN, Color3.fromRGB(14, 77, 36), Color3.fromRGB(3, 23, 10), Color3.fromHex("#86EFAC"), "icon_apply", 11)

local footerNote2 = Instance.new("TextLabel")
footerNote2.Position = UDim2.fromOffset(12, 478)
footerNote2.Size = UDim2.fromOffset(TRAY_W - 24, 16)
footerNote2.BackgroundTransparency = 1
footerNote2.FontFace = FONT_BOLD
footerNote2.TextSize = 9.5
footerNote2.TextColor3 = Color3.fromHex("#64748B")
footerNote2.Text = "1 LocalScript per ScreenGui (Pilih Button / Frame / ScreenGui)"
footerNote2.TextXAlignment = Enum.TextXAlignment.Left
footerNote2.TextWrapped = true
footerNote2.TextTruncate = Enum.TextTruncate.AtEnd
footerNote2.ZIndex = 5
footerNote2.Parent = tab2Page

-- ============================================================================
-- NETWORK & LOGIC
-- ============================================================================
local function httpJson(method: string, path: string, bodyTbl: { [string]: any }?): (boolean, any)
	local ok, res = pcall(function()
		return HttpService:RequestAsync({
			Url = BRIDGE_URL .. path,
			Method = method,
			Headers = { ["Content-Type"] = "application/json" },
			Body = if bodyTbl then HttpService:JSONEncode(bodyTbl) else nil,
		})
	end)
	if not ok then
		local msg = tostring(res)
		if string.find(msg, "Connect", 1, true) then
			return false, "Bridge offline — jalankan bridge.py (port 8765)"
		end
		return false, msg
	end
	local decOk, data = pcall(HttpService.JSONDecode, HttpService, res.Body)
	if not decOk then return false, "Invalid JSON from bridge" end
	if not data.ok then return false, tostring(data.error or res.StatusMessage) end
	return true, data
end

local function renderPreview(fetchData: { [string]: any })
	targetLbl.Text = "SELECTED: " .. tostring(fetchData.selectedName or "NONE")
	targetShadow.Text = targetLbl.Text
	wireHint.Visible = false

	local pImg = fetchData.previewImage
	if type(pImg) == "string" and string.find(pImg, "rbxassetid://", 1, true) then
		livePreviewImg.Image = pImg
		livePreviewImg.Visible = true
		miniWireframe.Visible = false
	else
		livePreviewImg.Visible = false
		miniWireframe.Visible = true
	end

	for _, c in ipairs(miniWireframe:GetChildren()) do
		if c:IsA("Frame") then c:Destroy() end
	end
	for _, box in ipairs(fetchData.wireframe or {}) do
		local f = Instance.new("Frame")
		f.Position = UDim2.fromScale(box.x or 0, box.y or 0)
		f.Size = UDim2.fromScale(math.max(0.02, box.w or 0.1), math.max(0.02, box.h or 0.1))
		local stCol = (ROLE_STYLES[box.role or "FRAME"] or ROLE_STYLES["FRAME"]).stroke
		f.BackgroundColor3 = stCol
		f.BackgroundTransparency = 0.84
		f.ZIndex = 7
		f.Parent = miniWireframe
		addCorner(f, 3)
		addStroke(f, stCol, 1.1)
	end

	for _, c in ipairs(treeScroll:GetChildren()) do
		if c:IsA("Frame") then c:Destroy() end
	end
	for idx, row in ipairs(fetchData.layers or {}) do
		local rowFrame = Instance.new("Frame")
		rowFrame.Size = UDim2.new(1, 0, 0, 28)
		rowFrame.BackgroundColor3 = C_ROW_BG
		rowFrame.LayoutOrder = idx
		rowFrame.ZIndex = 6
		rowFrame.Parent = treeScroll
		addCorner(rowFrame, 6)
		addStroke(rowFrame, if idx == 1 then C_CYAN else C_BORDER_MUTED, 1.1)

		local indent = math.min(2, row.depth or 0) * 12
		if (row.depth or 0) > 0 then
			local arr = Instance.new("ImageLabel")
			arr.Position = UDim2.fromOffset(6 + indent - 10, 10)
			arr.Size = UDim2.fromOffset(8, 8)
			arr.BackgroundTransparency = 1
			arr.Image = skinAssets.icon_indent
			arr.ScaleType = Enum.ScaleType.Fit
			arr.ZIndex = 7
			arr.Parent = rowFrame
		end

		local rTxt = Instance.new("TextLabel")
		rTxt.Position = UDim2.fromOffset(8 + indent, 0)
		rTxt.Size = UDim2.new(1, -(86 + indent), 1, 0)
		rTxt.BackgroundTransparency = 1
		rTxt.FontFace = FONT_BOLD
		rTxt.TextSize = 10
		rTxt.TextColor3 = Color3.fromHex("#F1F5F9")
		rTxt.Text = tostring(row.name or "Layer")
		rTxt.TextXAlignment = Enum.TextXAlignment.Left
		rTxt.TextWrapped = true
		rTxt.TextTruncate = Enum.TextTruncate.AtEnd
		rTxt.ZIndex = 7
		rTxt.Parent = rowFrame

		local role = roleOverrides[row.id] or row.role or "FRAME"
		local style = ROLE_STYLES[role] or ROLE_STYLES["FRAME"]

		local tagBtn = Instance.new("TextButton")
		tagBtn.Position = UDim2.new(1, -72, 0.5, -9)
		tagBtn.Size = UDim2.fromOffset(66, 18)
		tagBtn.BackgroundColor3 = Color3.new(1, 1, 1)
		tagBtn.Text = ""
		tagBtn.AutoButtonColor = false
		tagBtn.ClipsDescendants = true
		tagBtn.ZIndex = 7
		tagBtn.Parent = rowFrame
		addCorner(tagBtn, 4)
		local tagStroke = addStroke(tagBtn, style.stroke, 1.5)
		local tagGrad = addGrad(tagBtn, style.top, style.bot, 90)

		local acc = Instance.new("Frame")
		acc.Size = UDim2.fromOffset(4, 18)
		acc.BackgroundColor3 = style.stroke
		acc.BorderSizePixel = 0
		acc.ZIndex = 8
		acc.Parent = tagBtn

		local tagLbl, tagSh = makeOutlinedLabel(tagBtn, role, 8.5, Color3.new(1, 1, 1), UDim2.fromOffset(4, 0), UDim2.fromOffset(62, 18))
		tagBtn.MouseButton1Click:Connect(function()
			local curIdx = table.find(ROLE_CYCLE, role) or 1
			role = ROLE_CYCLE[(curIdx % #ROLE_CYCLE) + 1]
			roleOverrides[row.id] = role
			local ns = ROLE_STYLES[role]
			tagStroke.Color = ns.stroke
			acc.BackgroundColor3 = ns.stroke
			tagGrad.Color = ColorSequence.new(ns.top, ns.bot)
			tagLbl.Text = role
			tagSh.Text = role
		end)
	end
end

local function safeHexColor(hexStr: string?): Color3
	if type(hexStr) == "string" and #hexStr >= 7 then
		local ok, col = pcall(Color3.fromHex, hexStr)
		if ok then return col end
	end
	return Color3.new(1, 1, 1)
end

local function buildGuiNode(node: { [string]: any }, parent: Instance, zIndex: number): GuiObject
	local className = node.className or "Frame"
	local inst = Instance.new(className) :: GuiObject
	inst.Name = tostring(node.name or className)
	local w = math.max(1, tonumber(node.width) or 100)
	local h = math.max(1, tonumber(node.height) or 100)
	local pw = math.max(1, tonumber(node.parentWidth) or w)
	local ph = math.max(1, tonumber(node.parentHeight) or h)
	local isRoot = (zIndex == 1)

	if isRoot then
		inst.AnchorPoint = Vector2.new(0.5, 0.5)
		inst.Position = UDim2.fromScale(0.5, 0.5)
		inst.Size = if w >= 1600 or h >= 900 then UDim2.fromScale(1, 1) else UDim2.fromScale(math.min(0.92, w / 1920), math.min(0.92, h / 1080))
		local ar = Instance.new("UIAspectRatioConstraint")
		ar.AspectRatio = w / h
		ar.AspectType = Enum.AspectType.FitWithinMaxSize
		ar.Parent = inst
	else
		inst.Position = UDim2.fromScale((tonumber(node.x) or 0) / pw, (tonumber(node.y) or 0) / ph)
		inst.Size = UDim2.fromScale(w / pw, h / ph)
	end

	inst.Rotation = node.rotation or 0
	inst.ClipsDescendants = node.clip == true
	inst.BorderSizePixel = 0
	inst.ZIndex = zIndex
	inst.BackgroundTransparency = node.backgroundTransparency or 0
	inst.BackgroundColor3 = safeHexColor(node.backgroundColor)
	local imgTransp = 1 - math.clamp(tonumber(node.opacity) or 1, 0, 1)

	if inst:IsA("ImageLabel") then
		inst.Image = tostring(node.image or "")
		inst.ImageTransparency = imgTransp
		inst.ScaleType = Enum.ScaleType.Stretch
	elseif inst:IsA("ImageButton") then
		inst.Image = tostring(node.image or "")
		inst.ImageTransparency = imgTransp
		inst.ScaleType = Enum.ScaleType.Stretch
		inst.AutoButtonColor = false
	elseif inst:IsA("TextLabel") then
		inst.Text = tostring(node.text or "")
		local fz = math.max(1, math.round(tonumber(node.fontSize) or 14))
		inst.TextSize = fz
		inst.TextScaled = true
		local tCon = Instance.new("UITextSizeConstraint")
		tCon.MaxTextSize = fz
		tCon.MinTextSize = 4
		tCon.Parent = inst
		inst.TextColor3 = safeHexColor(node.textColor)
		inst.TextTransparency = node.textTransparency or 0
		inst.TextWrapped = node.textWrapped == true
		local fw = tonumber(node.fontWeight) or 700
		inst.FontFace = if fw >= 800 then FONT_BLACK elseif fw >= 700 then FONT_BOLD else FONT_SEMI
		inst.TextXAlignment = if node.textAlign == "CENTER" then Enum.TextXAlignment.Center elseif node.textAlign == "RIGHT" then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left
		inst.TextYAlignment = if node.textAlignVertical == "CENTER" then Enum.TextYAlignment.Center elseif node.textAlignVertical == "BOTTOM" then Enum.TextYAlignment.Bottom else Enum.TextYAlignment.Top
		if node.textStroke then
			local ts = Instance.new("UIStroke")
			ts.Color = safeHexColor(node.textStroke.color)
			ts.Thickness = node.textStroke.thickness or 1.2
			ts.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
			ts.Parent = inst
		end
	elseif inst:IsA("TextButton") then
		inst.Text = ""
		inst.AutoButtonColor = false
	end

	for _, t in ipairs(node.tags or {}) do
		CollectionService:AddTag(inst, "Scraft" .. tostring(t))
	end

	if (node.cornerRadius or 0) > 0 then
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(math.min(0.5, (node.cornerRadius or 0) / math.max(1, math.min(w, h))), 0)
		c.Parent = inst
	end
	if node.stroke then addStroke(inst, safeHexColor(node.stroke.color), node.stroke.thickness or 1) end
	if node.gradient and node.gradient.stops and #node.gradient.stops >= 2 then
		local kps = {}
		for _, s in ipairs(node.gradient.stops) do
			table.insert(kps, ColorSequenceKeypoint.new(math.clamp(s.position or 0, 0, 1), safeHexColor(s.color)))
		end
		table.sort(kps, function(a, b) return a.Time < b.Time end)
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new(kps)
		g.Rotation = node.gradient.rotation or 0
		g.Parent = inst
	end

	inst.Parent = parent
	for idx, child in ipairs(node.children or {}) do
		local cg = buildGuiNode(child, inst, zIndex + idx)
		cg.LayoutOrder = idx
	end
	return inst
end

local function doFetch(): boolean
	footerStatus.Text = "Connecting & fetching FigCraft selection..."
	local ok, data = httpJson("POST", "/fetch", { roleOverrides = roleOverrides })
	if not ok then
		footerStatus.Text = tostring(data)
		return false
	end
	currentFetch = data
	renderPreview(data)
	footerStatus.Text = string.format("Connected! Fetched %d layers (%s). Klik BUILD untuk buat UI.", #(data.layers or {}), tostring(data.selectedName))
	return true
end

local function setPreviewBtnActive(isPreviewing: boolean)
	local txt = if isPreviewing then "HIDE" else "PREVIEW"
	previewLbl.Text = txt
	previewShadow.Text = txt
end

local function toggleViewportPreview()
	local existing = StarterGui:FindFirstChild("ScraftLivePreview")
	if existing then
		existing:Destroy()
		setPreviewBtnActive(false)
		footerStatus.Text = "Live preview closed."
		return
	end
	if not currentFetch then
		if not doFetch() then return end
	end
	footerStatus.Text = "Rendering 1:1 FigCraft preview..."
	local ok, data = httpJson("POST", "/build-single", {
		targetId = currentFetch and currentFetch.targetId or nil,
	})
	if not ok then
		footerStatus.Text = tostring(data)
		return
	end
	if data.requiresOpenCloud then
		configDrawer.Visible = true
		cloudBarBtn.Text = "OPEN CLOUD KEY, GROUP ID & UNIVERSE CONFIG  [-]"
		footerStatus.Text = "PERLU API KEY! Isi Open Cloud Key & ID di [+] agar gambar jadi rbxassetid://"
		return
	end

	local sg = Instance.new("ScreenGui")
	sg.Name = "ScraftLivePreview"
	sg.Archivable = false
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	sg.Parent = StarterGui

	local root = data.root
	local rw = math.max(1, tonumber(root.width) or 800)
	local rh = math.max(1, tonumber(root.height) or 500)
	local img = Instance.new("ImageLabel")
	img.Name = "ExactFigCraftPreview"
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.Size = if rw >= 1600 or rh >= 900 then UDim2.fromScale(1, 1) else UDim2.fromScale(math.min(0.92, rw / 1920), math.min(0.92, rh / 1080))
	img.BackgroundTransparency = 1
	img.Image = tostring(root.image or "")
	img.ScaleType = Enum.ScaleType.Stretch
	img.Parent = sg
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = rw / rh
	ar.AspectType = Enum.AspectType.FitWithinMaxSize
	ar.Parent = img
	setPreviewBtnActive(true)
	footerStatus.Text = "1:1 Preview active — klik HIDE untuk menutup."
end

local function doBuild(singleImg: boolean)
	local ghost = StarterGui:FindFirstChild("ScraftLivePreview")
	if ghost then
		ghost:Destroy()
		setPreviewBtnActive(false)
	end
	footerStatus.Text = if singleImg then "Baking 1-IMG + Parallel Upload..." else "Building UI + Auto-Upload Open-Use..."
	local endpoint = if singleImg then "/build-single" else "/build"
	local ok, data = httpJson("POST", endpoint, {
		targetId = currentFetch and currentFetch.targetId or nil,
		roleOverrides = roleOverrides,
	})
	if not ok then
		footerStatus.Text = tostring(data)
		return
	end
	if data.requiresOpenCloud then
		configDrawer.Visible = true
		cloudBarBtn.Text = "OPEN CLOUD KEY, GROUP ID & UNIVERSE CONFIG  [-]"
		footerStatus.Text = "PERLU API KEY! Isi Open Cloud Key & ID di [+] agar gambar jadi rbxassetid://"
		return
	end

	local okRec, rec = pcall(function() return ChangeHistoryService:TryBeginRecording("Scraft Build UI") end)
	local sg = Instance.new("ScreenGui")
	sg.Name = tostring(data.root.name or "ScraftUI")
	sg.ResetOnSpawn = false
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	sg.Parent = StarterGui
	local built = buildGuiNode(data.root, sg, 1)
	if okRec and rec then pcall(function() ChangeHistoryService:FinishRecording(rec, Enum.FinishRecordingOperation.Commit) end) end
	Selection:Set({ built })

	lastUploadedIds = data.uploadedAssetIds or {}
	local s = data.stats or {}
	footerStatus.Text = string.format(
		"Built! Up: %d | Cache: %d | OpenUse: %d | Local: %d",
		s.uploaded or 0, s.cacheHits or 0, s.openUseGranted or 0, s.localOnly or 0
	)
end

syncHeaderBtn.MouseButton1Click:Connect(doFetch)
fetchBtn.MouseButton1Click:Connect(doFetch)
previewBtn.MouseButton1Click:Connect(toggleViewportPreview)
buildBtn.MouseButton1Click:Connect(function() doBuild(false) end)
oneImgBtn.MouseButton1Click:Connect(function() doBuild(true) end)

openUseToggle.MouseButton1Click:Connect(function()
	makeOpenUse = not makeOpenUse
	checkSq.BackgroundColor3 = if makeOpenUse then Color3.fromHex("#22C55E") else C_CARD_BG
	checkMark.Visible = makeOpenUse
	httpJson("POST", "/config", { makeOpenUseOnUpload = makeOpenUse })
end)

openUseNowBtn.MouseButton1Click:Connect(function()
	local ids: { number } = {}
	for _, id in ipairs(lastUploadedIds) do table.insert(ids, id) end
	for _, sel in ipairs(Selection:Get()) do
		for _, desc in ipairs(sel:GetDescendants()) do
			if desc:IsA("ImageLabel") or desc:IsA("ImageButton") then
				local num = tonumber(string.match(desc.Image, "rbxassetid://(%d+)"))
				if num then table.insert(ids, num) end
			end
		end
	end
	if #ids == 0 then
		footerStatus.Text = "Tidak ada rbxassetid:// di Selection untuk Open-Use."
		return
	end
	footerStatus.Text = string.format("Granting Public Open-Use (%d assets)...", #ids)
	local ok, res = httpJson("POST", "/open-use", { assetIds = ids })
	footerStatus.Text = if ok then "Public Open-Use Granted!" else tostring(res)
end)

local lastValidGuiSelection: { Instance } = {}

local function getEffectiveSelection(): { Instance }
	local raw = Selection:Get()
	if #raw > 0 then
		local validInStarter: { Instance } = {}
		local hasNonStarter = false
		for _, inst in ipairs(raw) do
			if inst:IsDescendantOf(StarterGui) and inst.Name ~= "ScraftLivePreview" then
				table.insert(validInStarter, inst)
			else
				hasNonStarter = true
			end
		end
		if #validInStarter > 0 then
			lastValidGuiSelection = validInStarter
			return validInStarter
		elseif hasNonStarter then
			lastValidGuiSelection = {}
			return {}
		end
	end
	local alive: { Instance } = {}
	for _, inst in ipairs(lastValidGuiSelection) do
		if inst.Parent and inst:IsDescendantOf(StarterGui) and inst.Name ~= "ScraftLivePreview" then
			table.insert(alive, inst)
		end
	end
	lastValidGuiSelection = alive
	return alive
end

-- Strict Nudge Controls (moves selected individual GuiObject, auto-frees UIListLayout/UIGridLayout if needed)
local function findLayoutController(container: Instance?): Instance?
	if not container then return nil end
	for _, c in ipairs(container:GetChildren()) do
		if c:IsA("UIGridStyleLayout") or c:IsA("UIPageLayout") then
			return c
		end
	end
	return nil
end

local function detachContainerLayout(targetContainer: GuiObject): boolean
	local lay = findLayoutController(targetContainer)
	if not lay then return false end
	local cPos = targetContainer.AbsolutePosition
	local cSz = targetContainer.AbsoluteSize
	if cSz.X <= 1 or cSz.Y <= 1 then return false end
	local snaps: { { obj: GuiObject, pos: UDim2, sz: UDim2 } } = {}
	for _, child in ipairs(targetContainer:GetChildren()) do
		if child:IsA("GuiObject") then
			local ap = child.AbsolutePosition
			local asz = child.AbsoluteSize
			local ax = child.AnchorPoint.X * asz.X
			local ay = child.AnchorPoint.Y * asz.Y
			table.insert(snaps, {
				obj = child,
				pos = UDim2.fromScale((ap.X + ax - cPos.X) / cSz.X, (ap.Y + ay - cPos.Y) / cSz.Y),
				sz = UDim2.fromScale(asz.X / cSz.X, asz.Y / cSz.Y),
			})
		end
	end
	lay:Destroy()
	for _, sn in ipairs(snaps) do
		sn.obj.Position = sn.pos
		sn.obj.Size = sn.sz
	end
	return true
end

local function unlockLayoutSelected()
	local sel = getEffectiveSelection()
	local unlockedNames: { string } = {}
	local okRec, rec = pcall(function() return ChangeHistoryService:TryBeginRecording("Scraft Free Layout") end)
	for _, s in ipairs(sel) do
		local targetContainer: GuiObject? = nil
		if s:IsA("GuiObject") and findLayoutController(s) then
			targetContainer = s
		elseif s.Parent and s.Parent:IsA("GuiObject") and findLayoutController(s.Parent) then
			targetContainer = s.Parent
		end
		if targetContainer and detachContainerLayout(targetContainer) then
			table.insert(unlockedNames, targetContainer.Name)
		end
	end
	if okRec and rec then
		pcall(function() ChangeHistoryService:FinishRecording(rec, Enum.FinishRecordingOperation.Commit) end)
	end
	if #unlockedNames > 0 then
		footerStatus.Text = "Layout dibuka (" .. table.concat(unlockedNames, ", ") .. ")! Sekarang tiap item bisa digeser bebas."
	else
		footerStatus.Text = "Tidak ada UIListLayout/UIGridLayout pada Selection (sudah bebas digeser)."
	end
end

local function nudgeSelected(dx: number, dy: number, center: boolean?)
	local objs: { GuiObject } = {}
	local seen: { [GuiObject]: boolean } = {}
	for _, s in ipairs(getEffectiveSelection()) do
		local g: GuiObject? = nil
		if s:IsA("GuiObject") then
			g = s
		elseif s:IsA("ScreenGui") then
			for _, c in ipairs(s:GetChildren()) do
				if c:IsA("GuiObject") and not seen[c] then
					seen[c] = true
					table.insert(objs, c)
				end
			end
		else
			g = s:FindFirstAncestorWhichIsA("GuiObject")
		end
		if g and not seen[g] then
			seen[g] = true
			table.insert(objs, g)
		end
	end
	if #objs == 0 then
		footerStatus.Text = "Pilih Button / Frame / ScreenGui di StarterGui dulu untuk digeser."
		return
	end

	local step = math.abs(tonumber(string.match(stepBox.Text, "%d+")) or 10)
	local okRec, rec = pcall(function() return ChangeHistoryService:TryBeginRecording("Scraft Move UI") end)
	local autoFreed: { string } = {}
	for _, g in ipairs(objs) do
		if g.Parent and g.Parent:IsA("GuiObject") and findLayoutController(g.Parent) then
			if detachContainerLayout(g.Parent) then
				table.insert(autoFreed, g.Parent.Name)
			end
		end
		if center then
			g.AnchorPoint = Vector2.new(0.5, 0.5)
			g.Position = UDim2.fromScale(0.5, 0.5)
		else
			local p = g.Parent
			local pAbs = if p and p:IsA("GuiBase2d") then p.AbsoluteSize else Vector2.zero
			if g.Position.X.Offset == 0 and g.Position.Y.Offset == 0 and pAbs.X > 1 and pAbs.Y > 1 then
				g.Position = g.Position + UDim2.fromScale((dx * step) / pAbs.X, (dy * step) / pAbs.Y)
			else
				g.Position = g.Position + UDim2.fromOffset(dx * step, dy * step)
			end
		end
	end
	if okRec and rec then
		pcall(function() ChangeHistoryService:FinishRecording(rec, Enum.FinishRecordingOperation.Commit) end)
	end
	local freeNote = if #autoFreed > 0 then ("Auto-Free " .. table.concat(autoFreed, ",") .. " -> ") else ""
	footerStatus.Text = if center
		then string.format("%sCentered %s (%d obj)", freeNote, objs[1].Name, #objs)
		else string.format("%sMoved %s (%+d, %+d px)", freeNote, objs[1].Name, dx * step, dy * step)
end

nudgeL.MouseButton1Click:Connect(function() nudgeSelected(-1, 0) end)
nudgeR.MouseButton1Click:Connect(function() nudgeSelected(1, 0) end)
nudgeU.MouseButton1Click:Connect(function() nudgeSelected(0, -1) end)
nudgeD.MouseButton1Click:Connect(function() nudgeSelected(0, 1) end)
nudgeCtr.MouseButton1Click:Connect(function() nudgeSelected(0, 0, true) end)
nudgeFreeBtn.MouseButton1Click:Connect(unlockLayoutSelected)

local function getAutoUserId(): string
	local ok, uid = pcall(function() return StudioService:GetUserId() end)
	if ok and type(uid) == "number" and uid > 0 then return tostring(uid) end
	return ""
end

saveCfgBtn.MouseButton1Click:Connect(function()
	local cid = string.gsub(cfgCreatorIdBox.Text, "%s+", "")
	if cid == "" then
		cid = getAutoUserId()
		cfgCreatorIdBox.Text = cid
	end
	local ok, res = httpJson("POST", "/config", {
		apiKey = cfgApiKeyBox.Text,
		creatorType = string.lower(cfgCreatorTypeBox.Text),
		creatorId = cid,
		universeId = cfgUniverseBox.Text,
		makeOpenUseOnUpload = makeOpenUse,
	})
	footerStatus.Text = if ok then "Open Cloud config saved! (ID: " .. cid .. ")" else tostring(res)
end)

uploadSkinBtn.MouseButton1Click:Connect(function()
	footerStatus.Text = "Checking skin assets on bridge..."
	local ok, res = httpJson("POST", "/skin/upload", {})
	if ok and res.assets then
		for k, v in pairs(res.assets) do skinAssets[k] = v end
		footerStatus.Text = string.format("Skin synced (%d new)!", res.uploaded or 0)
	else
		footerStatus.Text = tostring(res)
	end
end)

-- ============================================================================
-- TAB 2 LOGIC: STRICT SELECTION TARGET LOCK (BUTTON / FRAME / SCREENGUI)
-- ============================================================================
local function collectAnimTargets(): ({ GuiObject }, ScreenGui?, boolean)
	local targets: { GuiObject } = {}
	local seen: { [GuiObject]: boolean } = {}
	local targetSg: ScreenGui? = nil
	local fromScreenGui = false

	for _, s in ipairs(getEffectiveSelection()) do
		if s:IsA("GuiObject") then
			local sg = s:FindFirstAncestorWhichIsA("ScreenGui")
			if sg and sg:IsDescendantOf(StarterGui) and sg.Name ~= "ScraftLivePreview" then
				if not targetSg then targetSg = sg end
				if sg == targetSg and not seen[s] then
					seen[s] = true
					table.insert(targets, s)
				end
			end
		elseif s:IsA("ScreenGui") and s:IsDescendantOf(StarterGui) and s.Name ~= "ScraftLivePreview" then
			fromScreenGui = true
			if not targetSg then targetSg = s end
			if s == targetSg then
				for _, d in ipairs(s:GetDescendants()) do
					if d:IsA("GuiButton") and not seen[d] then
						seen[d] = true
						table.insert(targets, d)
					end
				end
				if #targets == 0 then
					for _, c in ipairs(s:GetChildren()) do
						if c:IsA("GuiObject") and not seen[c] then
							seen[c] = true
							table.insert(targets, c)
						end
					end
				end
			end
		else
			local g = s:FindFirstAncestorWhichIsA("GuiObject")
			if g then
				local sg = g:FindFirstAncestorWhichIsA("ScreenGui")
				if sg and sg:IsDescendantOf(StarterGui) and sg.Name ~= "ScraftLivePreview" then
					if not targetSg then targetSg = sg end
					if sg == targetSg and not seen[g] then
						seen[g] = true
						table.insert(targets, g)
					end
				end
			end
		end
	end

	return targets, targetSg, fromScreenGui
end

local function updateSelectionLabel()
	local targets, sg, fromSg = collectAnimTargets()
	if not sg or #targets == 0 then
		selLbl.Text = "Target: (Pilih Button / Frame / ScreenGui di StarterGui)"
		return
	end
	if fromSg then
		selLbl.Text = string.format("Target (ScreenGui): %s (%d obj)", sg.Name, #targets)
	elseif #targets == 1 then
		local t = targets[1]
		local kind = if t:IsA("GuiButton") then "Button" else t.ClassName
		local pBtn = if (t.Parent and t.Parent:IsA("GuiButton")) then t.Parent.Name else nil
		if pBtn then
			selLbl.Text = string.format("Target: %s -> %s (%s dlm %s)", sg.Name, t.Name, kind, pBtn)
		else
			selLbl.Text = string.format("Target: %s -> %s (%s)", sg.Name, t.Name, kind)
		end
	else
		local btns, frms = 0, 0
		for _, t in ipairs(targets) do
			if t:IsA("GuiButton") then btns += 1 else frms += 1 end
		end
		selLbl.Text = string.format("Target: %s (%d Buttons, %d Frames)", sg.Name, btns, frms)
	end
end
Selection.SelectionChanged:Connect(updateSelectionLabel)
updateSelectionLabel()

selAllBtns.MouseButton1Click:Connect(function()
	local _, sg = collectAnimTargets()
	if not sg then
		footerNote2.Text = "Pilih salah satu UI di dalam ScreenGui dulu!"
		return
	end
	local btns = {}
	for _, d in ipairs(sg:GetDescendants()) do
		if d:IsA("GuiButton") then table.insert(btns, d) end
	end
	if #btns > 0 then
		Selection:Set(btns)
	else
		footerNote2.Text = "Tidak ada GuiButton di dalam " .. sg.Name
	end
end)

selRootBtn.MouseButton1Click:Connect(function()
	local _, sg = collectAnimTargets()
	if not sg then
		footerNote2.Text = "Pilih salah satu UI di dalam ScreenGui dulu!"
		return
	end
	local frameRoot = sg:FindFirstChildWhichIsA("GuiObject")
	if frameRoot then Selection:Set({ frameRoot }) end
end)

local function previewFadeOnGui(gui: GuiObject, hide: boolean, dur: number): ((number?) -> ())
	local restoreItems: { { inst: Instance, prop: string, val: number } } = {}
	if gui:IsA("CanvasGroup") then
		local orig = gui.GroupTransparency
		if hide then
			TweenService:Create(gui, TweenInfo.new(dur), { GroupTransparency = 1 }):Play()
		else
			gui.GroupTransparency = 1
			TweenService:Create(gui, TweenInfo.new(dur), { GroupTransparency = orig }):Play()
		end
		table.insert(restoreItems, { inst = gui, prop = "GroupTransparency", val = orig })
	else
		local info = TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		local function track(inst: Instance, prop: string, val: number)
			if val < 0.99 then
				if hide then
					TweenService:Create(inst, info, { [prop] = 1 }):Play()
				else
					(inst :: any)[prop] = 1
					TweenService:Create(inst, info, { [prop] = val }):Play()
				end
				table.insert(restoreItems, { inst = inst, prop = prop, val = val })
			end
		end
		local function scanInst(inst: Instance)
			if inst:IsA("GuiObject") then
				track(inst, "BackgroundTransparency", inst.BackgroundTransparency)
				if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then track(inst, "ImageTransparency", inst.ImageTransparency) end
				if inst:IsA("TextLabel") or inst:IsA("TextButton") then track(inst, "TextTransparency", inst.TextTransparency) end
			elseif inst:IsA("UIStroke") then
				track(inst, "Transparency", inst.Transparency)
			end
		end
		scanInst(gui)
		for _, d in ipairs(gui:GetDescendants()) do
			if d.Name ~= "ScraftPreviewGleam" and d.Name ~= "ScraftPreviewRipple" then
				scanInst(d)
			end
		end
	end
	return function(tweenDur: number?)
		local td = tweenDur or 0
		for _, item in ipairs(restoreItems) do
			if item.inst.Parent then
				if td > 0 then
					TweenService:Create(item.inst, TweenInfo.new(td, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { [item.prop] = item.val }):Play()
				else
					(item.inst :: any)[item.prop] = item.val
				end
			end
		end
	end
end

local previewNonce = 0

previewAnimBtn.MouseButton1Click:Connect(function()
	local hScale = tonumber(string.match(hoverBox.Text, "[%d%.]+")) or 1.06
	local pScale = tonumber(string.match(pressBox.Text, "[%d%.]+")) or 0.94
	local dur = math.max(0.14, tonumber(string.match(durBox.Text, "[%d%.]+")) or 0.14)

	local targets, sg = collectAnimTargets()
	if not sg or #targets == 0 then
		footerNote2.Text = "Pilih Button / Frame / ScreenGui di StarterGui dulu!"
		return
	end

	previewNonce += 1
	local myNonce = previewNonce
	footerNote2.Text = string.format("Previewing %d target(s) in %s...", #targets, sg.Name)
	local easeStyle = if activeTags._elasticin then Enum.EasingStyle.Elastic elseif activeTags._smooth then Enum.EasingStyle.Quint else Enum.EasingStyle.Back
	local info = TweenInfo.new(dur, easeStyle, Enum.EasingDirection.Out)

	for _, gui in ipairs(targets) do
		task.spawn(function()
			local origPos, origSize, origRot = gui.Position, gui.Size, gui.Rotation
			local origBgCol = gui.BackgroundColor3
			local hasLayout = findLayoutController(gui.Parent) ~= nil
			local oldSc = gui:FindFirstChild("ScraftPreviewScale")
			if oldSc then oldSc:Destroy() end
			local oldGl = gui:FindFirstChild("ScraftPreviewGleam")
			if oldGl then oldGl:Destroy() end
			local oldRp = gui:FindFirstChild("ScraftPreviewRipple")
			if oldRp then oldRp:Destroy() end

			local sc = Instance.new("UIScale")
			sc.Name = "ScraftPreviewScale"
			sc.Scale = 1
			sc.Parent = gui

			local maxChildZ = gui.ZIndex
			for _, ch in ipairs(gui:GetChildren()) do
				if ch:IsA("GuiObject") and ch.ZIndex > maxChildZ then maxChildZ = ch.ZIndex end
			end

			local restoreFade: ((number?) -> ())? = nil
			-- 1. MASUK / ENTER
			if activeTags._popin or activeTags._zoomin or activeTags._elasticin then
				sc.Scale = if activeTags._zoomin then 0.48 elseif activeTags._elasticin then 0.62 else 0.80
				TweenService:Create(sc, info, { Scale = 1 }):Play()
			end
			if activeTags._flipin then
				gui.Rotation = origRot - 14
				sc.Scale = 0.82
				TweenService:Create(gui, info, { Rotation = origRot }):Play()
				TweenService:Create(sc, info, { Scale = 1 }):Play()
			end
			if activeTags._expandx and not hasLayout then
				gui.Size = UDim2.new(0, 2, origSize.Y.Scale, origSize.Y.Offset)
				TweenService:Create(gui, info, { Size = origSize }):Play()
			elseif activeTags._expandy and not hasLayout then
				gui.Size = UDim2.new(origSize.X.Scale, origSize.X.Offset, 0, 2)
				TweenService:Create(gui, info, { Size = origSize }):Play()
			end
			local wantSlide = activeTags._slideup or activeTags._slideleft or activeTags._slideright or activeTags._dropin
			if wantSlide then
				if hasLayout then
					sc.Scale = 0.84
					gui.Rotation = origRot - 3
					TweenService:Create(sc, info, { Scale = 1 }):Play()
					TweenService:Create(gui, info, { Rotation = origRot }):Play()
				elseif activeTags._slideup then
					gui.Position = origPos + UDim2.fromOffset(0, 26)
					TweenService:Create(gui, info, { Position = origPos }):Play()
				elseif activeTags._dropin then
					gui.Position = origPos - UDim2.fromOffset(0, 26)
					TweenService:Create(gui, info, { Position = origPos }):Play()
				elseif activeTags._slideleft then
					gui.Position = origPos + UDim2.fromOffset(28, 0)
					TweenService:Create(gui, info, { Position = origPos }):Play()
				elseif activeTags._slideright then
					gui.Position = origPos - UDim2.fromOffset(28, 0)
					TweenService:Create(gui, info, { Position = origPos }):Play()
				end
			end
			if activeTags._fadein then
				restoreFade = previewFadeOnGui(gui, false, math.max(0.24, dur * 1.4))
			end
			if activeTags._cascade then
				local idx = 0
				for _, child in ipairs(gui:GetChildren()) do
					if child:IsA("GuiObject") and child.Name ~= "ScraftPreviewGleam" and child.Name ~= "ScraftPreviewRipple" then
						idx += 1
						local dPos = child.Position
						child.Position = dPos + UDim2.fromOffset(0, 12)
						task.delay(idx * 0.025, function()
							if child.Parent then
								TweenService:Create(child, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = dPos }):Play()
							end
						end)
					end
				end
			end

			-- Clipped Gleam / Shimmer (no CanvasGroup pop/flash: fade GroupTransparency 1->0->1 & attach grad before parenting)
			local gleamClip: CanvasGroup? = nil
			if activeTags._gleam or activeTags._shimmer then
				local clip = Instance.new("CanvasGroup")
				clip.Name = "ScraftPreviewGleam"
				clip.Size = UDim2.fromScale(1, 1)
				clip.BackgroundTransparency = 1
				clip.GroupTransparency = 1
				clip.ClipsDescendants = true
				clip.Interactable = false
				clip.ZIndex = maxChildZ + 10
				local srcCorner = gui:FindFirstChildOfClass("UICorner")
				if srcCorner then srcCorner:Clone().Parent = clip end

				local bar = Instance.new("Frame")
				bar.AnchorPoint = Vector2.new(0.5, 0.5)
				bar.Position = UDim2.fromScale(-1.1, 0.5)
				bar.Size = UDim2.fromScale(0.32, 1.85)
				bar.Rotation = 25
				bar.BackgroundColor3 = Color3.new(1, 1, 1)
				bar.BorderSizePixel = 0
				local grad = Instance.new("UIGradient")
				grad.Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0.0, 1.0),
					NumberSequenceKeypoint.new(0.5, 0.62),
					NumberSequenceKeypoint.new(1.0, 1.0),
				})
				grad.Parent = bar
				bar.Parent = clip
				clip.Parent = gui
				gleamClip = clip

				local sweepDur = math.max(0.32, dur * 2.4)
				TweenService:Create(clip, TweenInfo.new(0.06), { GroupTransparency = 0 }):Play()
				TweenService:Create(bar, TweenInfo.new(sweepDur, Enum.EasingStyle.Sine), { Position = UDim2.fromScale(2.1, 0.5) }):Play()
				task.delay(sweepDur - 0.1, function()
					if clip.Parent then
						TweenService:Create(clip, TweenInfo.new(0.1), { GroupTransparency = 1 }):Play()
					end
				end)
			end

			-- 2. HOVER / IDLE preview phase
			if activeTags._3dpress or activeTags._smooth or activeTags._pulse or activeTags._breathe or activeTags._jellyidle then
				TweenService:Create(sc, info, { Scale = hScale }):Play()
			end
			if activeTags._lean or activeTags._sway or activeTags._wobble or activeTags._bobble then
				TweenService:Create(gui, info, { Rotation = origRot + 3.0 }):Play()
			elseif activeTags._tiltleft then
				TweenService:Create(gui, info, { Rotation = origRot - 3.5 }):Play()
			elseif activeTags._spin then
				TweenService:Create(gui, TweenInfo.new(dur * 2.2, Enum.EasingStyle.Sine), { Rotation = origRot + 24 }):Play()
			end
			if activeTags._brighten and gui.BackgroundTransparency < 0.99 then
				TweenService:Create(gui, info, { BackgroundColor3 = origBgCol:Lerp(Color3.new(1, 1, 1), 0.16) }):Play()
			end
			if activeTags._jump or activeTags._float or activeTags._bobble then
				if hasLayout then
					TweenService:Create(sc, info, { Scale = hScale }):Play()
				else
					TweenService:Create(gui, info, { Position = origPos - UDim2.fromOffset(0, 8) }):Play()
				end
			end
			local glowStroke = if (activeTags._glow or activeTags._glowloop) then gui:FindFirstChildOfClass("UIStroke") else nil
			local origThick = if glowStroke then glowStroke.Thickness else nil
			if glowStroke and origThick then
				TweenService:Create(glowStroke, info, { Thickness = origThick + 2 }):Play()
			end

			task.wait(dur + 0.1)
			if not gui.Parent or previewNonce ~= myNonce then return end

			-- Click / Impact preview phase
			if activeTags._3dpress or activeTags._smooth then
				TweenService:Create(sc, TweenInfo.new(dur * 0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = pScale }):Play()
			end
			if activeTags._shake then
				if hasLayout then
					TweenService:Create(gui, TweenInfo.new(0.05), { Rotation = origRot + 5 }):Play()
					task.delay(0.05, function() if gui.Parent then TweenService:Create(gui, TweenInfo.new(0.05), { Rotation = origRot - 5 }):Play() end end)
				else
					TweenService:Create(gui, TweenInfo.new(0.05), { Position = origPos + UDim2.fromOffset(5, 0) }):Play()
					task.delay(0.05, function() if gui.Parent then TweenService:Create(gui, TweenInfo.new(0.05), { Position = origPos - UDim2.fromOffset(5, 0) }):Play() end end)
				end
			end
			if activeTags._burst or activeTags._ripple then
				local host: GuiObject = gui
				local ripClip: CanvasGroup? = nil
				if activeTags._ripple then
					local rcClip = Instance.new("CanvasGroup")
					rcClip.Name = "ScraftPreviewRipple"
					rcClip.Size = UDim2.fromScale(1, 1)
					rcClip.BackgroundTransparency = 1
					rcClip.GroupTransparency = 0
					rcClip.ClipsDescendants = true
					rcClip.Interactable = false
					rcClip.ZIndex = maxChildZ + 12
					rcClip.Parent = gui
					local sc2 = gui:FindFirstChildOfClass("UICorner")
					if sc2 then sc2:Clone().Parent = rcClip end
					host = rcClip
					ripClip = rcClip
				end
				local ring = Instance.new("Frame")
				ring.Size = UDim2.fromOffset(10, 10)
				ring.AnchorPoint = Vector2.new(0.5, 0.5)
				ring.Position = UDim2.fromScale(0.5, 0.5)
				ring.BackgroundColor3 = Color3.new(1, 1, 1)
				ring.BackgroundTransparency = if activeTags._ripple then 0.78 else 1
				ring.ZIndex = maxChildZ + 13
				local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(1, 0); rc.Parent = ring
				local rs = Instance.new("UIStroke"); rs.Color = Color3.new(1, 1, 1); rs.Thickness = if activeTags._ripple then 1.2 else 1.5; rs.Transparency = 0.25; rs.Parent = ring
				ring.Parent = host
				local maxSide = math.max(28, math.max(gui.AbsoluteSize.X, gui.AbsoluteSize.Y) * 1.1)
				TweenService:Create(ring, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(maxSide, maxSide), BackgroundTransparency = 1 }):Play()
				TweenService:Create(rs, TweenInfo.new(0.22), { Transparency = 1 }):Play()
				if ripClip then
					TweenService:Create(ripClip, TweenInfo.new(0.22), { GroupTransparency = 1 }):Play()
				end
				task.delay(0.26, function()
					if ripClip and ripClip.Parent then ripClip:Destroy()
					elseif ring.Parent then ring:Destroy() end
				end)
			end

			-- 3. KELUAR / EXIT preview phase (smoothly restores right after without snap flash)
			local hasExit = activeTags._popout or activeTags._zoomout or activeTags._slidedown or activeTags._slideout or activeTags._slideoutleft or activeTags._fadeout or activeTags._shrink or activeTags._flipout or activeTags._close
			if hasExit then
				task.wait(dur + 0.08)
				if not gui.Parent or previewNonce ~= myNonce then return end
				local exitInfo = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.In)
				if activeTags._popout or activeTags._zoomout or activeTags._shrink or activeTags._flipout or activeTags._close then
					local ts = if activeTags._shrink then 0.08 elseif activeTags._zoomout then 0.4 else 0.78
					TweenService:Create(sc, exitInfo, { Scale = ts }):Play()
				end
				if activeTags._flipout then
					TweenService:Create(gui, exitInfo, { Rotation = origRot + 14 }):Play()
				end
				if not hasLayout then
					if activeTags._slidedown then
						TweenService:Create(gui, exitInfo, { Position = origPos + UDim2.fromOffset(0, 28) }):Play()
					elseif activeTags._slideout then
						TweenService:Create(gui, exitInfo, { Position = origPos + UDim2.fromOffset(32, 0) }):Play()
					elseif activeTags._slideoutleft then
						TweenService:Create(gui, exitInfo, { Position = origPos - UDim2.fromOffset(32, 0) }):Play()
					end
				end
				if activeTags._fadeout or activeTags._close then
					restoreFade = previewFadeOnGui(gui, true, 0.2)
				end
				task.wait(0.26)
			else
				task.wait(dur + 0.1)
			end

			if not gui.Parent or previewNonce ~= myNonce then return end
			TweenService:Create(sc, info, { Scale = 1 }):Play()
			if not hasLayout then
				TweenService:Create(gui, info, { Position = origPos, Size = origSize, Rotation = origRot, BackgroundColor3 = origBgCol }):Play()
			else
				TweenService:Create(gui, info, { Rotation = origRot, BackgroundColor3 = origBgCol }):Play()
			end
			if glowStroke and origThick then
				TweenService:Create(glowStroke, info, { Thickness = origThick }):Play()
			end
			if restoreFade then restoreFade(dur) end

			task.wait(dur + 0.08)
			if previewNonce ~= myNonce then return end
			if sc.Parent then sc:Destroy() end
			if gleamClip and gleamClip.Parent then gleamClip:Destroy() end
			if restoreFade then restoreFade(0) end
			if gui.Parent then
				if not hasLayout then gui.Position = origPos; gui.Size = origSize end
				gui.Rotation = origRot
				gui.BackgroundColor3 = origBgCol
			end
			footerNote2.Text = "1 LocalScript per ScreenGui (Pilih Button / Frame / ScreenGui)"
		end)
	end
end)

applyAnimBtn.MouseButton1Click:Connect(function()
	local hScale = tonumber(string.match(hoverBox.Text, "[%d%.]+")) or 1.06
	local pScale = tonumber(string.match(pressBox.Text, "[%d%.]+")) or 0.94
	local dur = tonumber(string.match(durBox.Text, "[%d%.]+")) or 0.14
	local sfx = sfxBox.Text
	local hSfx = hoverSfxBox.Text

	local targets, targetScreenGui = collectAnimTargets()
	if not targetScreenGui or #targets == 0 then
		footerNote2.Text = "Pilih Button / Frame / ScreenGui di StarterGui dulu!"
		return
	end

	local okRec, rec = pcall(function() return ChangeHistoryService:TryBeginRecording("Scraft Apply Tags & Install Animator") end)
	for _, s in ipairs(targets) do
		for _, slot in ipairs(ALL_SLOTS) do
			local tagName = "Scraft" .. slot.tag
			if activeTags[slot.tag] then
				CollectionService:AddTag(s, tagName)
			else
				CollectionService:RemoveTag(s, tagName)
			end
		end
		s:SetAttribute("ScraftHoverScale", hScale)
		s:SetAttribute("ScraftPressScale", pScale)
		s:SetAttribute("ScraftDuration", dur)
		s:SetAttribute("ScraftClickSfx", sfx)
		s:SetAttribute("ScraftHoverSfx", hSfx)
	end

	-- Keep ONLY 1 optimized LocalScript directly inside the selected ScreenGui
	local existing = targetScreenGui:FindFirstChild("ScraftUIAnimator")
	local animScript: LocalScript
	if existing and existing:IsA("LocalScript") then
		animScript = existing
	else
		animScript = Instance.new("LocalScript")
		animScript.Name = "ScraftUIAnimator"
		animScript.Parent = targetScreenGui
	end
	animScript.Source = INLINE_UI_ANIMATOR_SOURCE

	if okRec and rec then
		pcall(function() ChangeHistoryService:FinishRecording(rec, Enum.FinishRecordingOperation.Commit) end)
	end
	footerNote2.Text = string.format("OK! %d UI -> %s.ScraftUIAnimator", #targets, targetScreenGui.Name)
end)

print("[SCRAFT] Floating CoreGui Plugin initialized (closed by default).")

task.spawn(function()
	local autoUid = getAutoUserId()
	if cfgCreatorIdBox.Text == "" and autoUid ~= "" then
		cfgCreatorIdBox.Text = autoUid
	end
	local okCfg, cData = httpJson("GET", "/config", nil)
	if okCfg and cData.config then
		local c = cData.config
		if c.apiKeyMasked ~= "" then cfgApiKeyBox.Text = c.apiKeyMasked end
		if c.creatorType then cfgCreatorTypeBox.Text = tostring(c.creatorType) end
		if c.creatorId ~= "" then
			cfgCreatorIdBox.Text = tostring(c.creatorId)
		elseif autoUid ~= "" then
			cfgCreatorIdBox.Text = autoUid
			httpJson("POST", "/config", { creatorId = autoUid, universeId = tostring(game.GameId) })
		end
		if c.universeId ~= "" then cfgUniverseBox.Text = tostring(c.universeId) end
		makeOpenUse = c.makeOpenUseOnUpload ~= false
		checkSq.BackgroundColor3 = if makeOpenUse then Color3.fromHex("#22C55E") else C_CARD_BG
		checkMark.Visible = makeOpenUse
	end
end)
