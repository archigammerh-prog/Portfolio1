--!strict
-- Hit shapes shared by the server (hit queries), the client (debug draw, Danger Sense warnings) and tests,
-- so the telegraph, the feedback and the hit always use the same shape (vault "Server combat system rules").

local Shapes = {}

-- Flat (XZ) cone test: is `point` within `reach` studs of `origin` and within `halfAngle` degrees of its look?
-- `extra` widens the reach (target radius + grace).
function Shapes.inCone(origin: CFrame, reach: number, halfAngle: number, point: Vector3, extra: number?): boolean
	local offset = point - origin.Position
	local flat = Vector3.new(offset.X, 0, offset.Z)
	local dist = flat.Magnitude
	if dist > reach + (extra or 0) then
		return false
	end
	if math.abs(offset.Y) > 6 then -- R6 is ~5 studs tall; ignore targets far above or below
		return false
	end
	if dist < 1.5 then -- overlapping bodies always count
		return true
	end
	local look = origin.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude < 1e-3 then
		return false
	end
	local cos = flat.Unit:Dot(flatLook.Unit)
	return cos >= math.cos(math.rad(halfAngle))
end

function Shapes.inRadius(center: Vector3, radius: number, point: Vector3, extra: number?): boolean
	return (point - center).Magnitude <= radius + (extra or 0)
end

return Shapes
