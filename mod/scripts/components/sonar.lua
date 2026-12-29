local CONSTANT_PING_COOLDOWN = 2
local DECAYING_BASE_COOLDOWN = 5
local MAX_PING_COOLDOWN = 25
local FREQUENCY_DECAY_RATE = 1.7

local function remove_sonar(inst)
	inst:RemoveComponent("sonar")
end

local removal_events = {
	"picked",
	"dsa_harvested",
	"death",
	"enterlimbo",
}

local Sonar = Class(function(self, inst)
	self.inst = inst
	self.sound = "dont_starve_access/alerts/hostile_sonar"
	-- add a random ping offset so that sonars added in the same frame don't all play simultaneously
	self.cooldown = math.random() * 0.5
	-- whether should be pinged less frequently as entity remains in range
	self.decay_frequency = true
	self.ping_count = 0
	self.on_radar = false
	self.last_ping_position = self.inst:GetPosition()
	self.inst:StartUpdatingComponent(self)
	if not inst.SoundEmitter then
		inst.entity:AddSoundEmitter()
	end

	for _, event in ipairs(removal_events) do
		self.inst:ListenForEvent(event, remove_sonar)
	end
end)

-- clean up event listeners
function Sonar:OnRemoveFromEntity()
	for _, event in ipairs(removal_events) do
		self.inst:RemoveEventCallback(event, remove_sonar)
	end
end

local MIN_RADAR_PING_COOLDOWN = 0.2
local MAX_RADAR_PING_COOLDOWN = 1.2
local RADAR_MIN_DIST = 2
local RADAR_MAX_DIST = 25

-- interpolate logarithmically so thatthe ping frequency changes more the closer you are to it
-- based on sonar implementation in grimdark
local function compute_radar_cooldown(self)
	local dist = math.sqrt(distsq(GetPlayer():GetPosition(), self.inst:GetPosition()))
	-- Clamp distance to the configured range
	local d = math.max(RADAR_MIN_DIST, math.min(dist, RADAR_MAX_DIST))

	-- Linear interpolation in logarithmic distance
	local u = math.log(d / RADAR_MIN_DIST) / math.log(RADAR_MAX_DIST / RADAR_MIN_DIST)

	return MIN_RADAR_PING_COOLDOWN + u * (MAX_RADAR_PING_COOLDOWN - MIN_RADAR_PING_COOLDOWN)
end

function Sonar:OnUpdate(dt)
	local should_ping = false
	if self.cooldown <= 0 then
		should_ping = true
	else
		self.cooldown = self.cooldown - dt
	end
	if not should_ping and self.inst.components.locomotor then
		-- should ping if moved at least one game tile (4 metres) since last ping
		local current_position = self.inst:GetPosition()
		local distsq = distsq(self.last_ping_position, current_position)
		should_ping = distsq >= 4 * 4
	end
	if should_ping then
		self:PlaySound()
		if self.on_radar then
			-- ping frequency is function of distance from player
			self.cooldown = compute_radar_cooldown(self)
		else
			-- ping frequency is constant for hostiles and decays over time for others
			if self.decay_frequency then
				self.cooldown = DECAYING_BASE_COOLDOWN * FREQUENCY_DECAY_RATE ^ self.ping_count
				self.cooldown = math.min(self.cooldown, MAX_PING_COOLDOWN)
				self.ping_count = self.ping_count + 1
			else
				self.cooldown = CONSTANT_PING_COOLDOWN
			end
		end
		self.last_ping_position = self.inst:GetPosition()
	end
end

function Sonar:PlaySound()
	local x, _, z = self.inst.Transform:GetWorldPosition()
	local pitch = self.pitchfn and self.pitchfn(x, z) or 0
	self.inst.SoundEmitter:PlaySoundWithParams(self.sound, { pitch = pitch })
end

function Sonar:SetPitchFn(pitchfn)
	self.pitchfn = pitchfn
end

function Sonar:SetSound(sound)
	self.sound = sound
end

function Sonar:ToggleOnRadar()
	self:SetOnRadar(not self.on_radar)
end

function Sonar:SetOnRadar(enabled)
	if self.on_radar ~= enabled then
		self.on_radar = enabled
		if enabled then
			self.cooldown = math.min(self.cooldown, compute_radar_cooldown(self))
		end
	end
end

return Sonar
