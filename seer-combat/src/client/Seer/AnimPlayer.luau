--!strict
-- Loads the Seer clips (SeerAnimations) onto an Animator and plays them with the configured priority, fade,
-- weight and speed. Clips without an uploaded id are skipped; onMarker then falls back to the marker's time
-- from data so gameplay feedback still lines up until the Blender clips are uploaded.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Clips = require(ReplicatedStorage.Shared.Config.Seer.SeerAnimations)

local AnimPlayer = {}

export type Tracks = { [string]: AnimationTrack }

-- Studio testing before upload: KeyframeSequences in ReplicatedStorage.SeerAnims get a temporary id from
-- AnimationClipProvider (vault "Remaking clip animations frame by frame"). Temp ids only work in Studio and
-- only on this client; uploaded ids in SeerAnimations always win.
local tempIds: { [string]: string } = {}
local function studioId(name: string): string?
	if tempIds[name] then
		return tempIds[name]
	end
	if not RunService:IsStudio() then
		return nil
	end
	local folder = ReplicatedStorage:FindFirstChild("SeerAnims")
	local kfs = folder and folder:FindFirstChild(name)
	if not (kfs and kfs:IsA("KeyframeSequence")) then
		return nil
	end
	local ok, res = pcall(function()
		return (game:GetService("AnimationClipProvider") :: any):RegisterAnimationClip(kfs)
	end)
	if not ok then
		ok, res = pcall(function()
			return (game:GetService("KeyframeSequenceProvider") :: any):RegisterKeyframeSequence(kfs)
		end)
	end
	if not ok or res == nil then
		warn(`AnimPlayer: could not register {name}: {res}`)
		return nil
	end
	local id = if typeof(res) == "string" then res else tostring((res :: any).Uri or res)
	tempIds[name] = id
	return id
end

function AnimPlayer.load(animator: Animator): Tracks
	local tracks: Tracks = {}
	for name, clip in Clips do
		local id = if clip.id ~= "" then clip.id else studioId(name)
		if id then
			local anim = Instance.new("Animation")
			anim.Name = name
			anim.AnimationId = id
			local ok, track = pcall(animator.LoadAnimation, animator, anim)
			if ok and track then
				track.Priority = clip.priority
				track.Looped = clip.looped
				tracks[name] = track
			else
				warn(`AnimPlayer: could not load {name} ({clip.id})`)
			end
		end
	end
	return tracks
end

function AnimPlayer.play(tracks: Tracks, name: string, speed: number?): AnimationTrack?
	local track = tracks[name]
	local clip = Clips[name]
	if not track or not clip then
		return nil
	end
	track:Play(clip.fadeIn, clip.weight, speed or 1)
	return track
end

function AnimPlayer.stop(tracks: Tracks, name: string, fade: number?)
	local track = tracks[name]
	local clip = Clips[name]
	if track and track.IsPlaying then
		track:Stop(fade or (clip and clip.fadeOut) or 0.1)
	end
end

function AnimPlayer.length(name: string): number
	local clip = Clips[name]
	return if clip then clip.lengthF / 60 else 0
end

function AnimPlayer.markerTime(name: string, marker: string): number?
	local clip = Clips[name]
	local f = clip and clip.markers[marker]
	return if f then f / 60 else nil
end

-- Calls fn once when `marker` is reached. With a track: the real KeyframeMarker (vault rule: VFX on markers,
-- never on click time). Without one: the marker time from data, divided by the playback speed.
-- Returns a cancel function.
function AnimPlayer.onMarker(track: AnimationTrack?, name: string, marker: string, fn: () -> (), speed: number?): () -> ()
	local done = false
	local function fire()
		if not done then
			done = true
			fn()
		end
	end
	if track then
		local conn: RBXScriptConnection? = nil
		local stopConn: RBXScriptConnection? = nil
		conn = track:GetMarkerReachedSignal(marker):Connect(function()
			if conn then
				conn:Disconnect()
			end
			if stopConn then
				stopConn:Disconnect()
			end
			fire()
		end)
		stopConn = track.Stopped:Connect(function()
			if conn then
				conn:Disconnect()
			end
			if stopConn then
				stopConn:Disconnect()
			end
			done = true
		end)
		return function()
			done = true
			if conn then
				conn:Disconnect()
			end
			if stopConn then
				stopConn:Disconnect()
			end
		end
	end
	local t = AnimPlayer.markerTime(name, marker)
	if t == nil then
		return function() end
	end
	task.delay(t / (speed or 1), fire)
	return function()
		done = true
	end
end

return AnimPlayer
