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
