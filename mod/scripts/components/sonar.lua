local PING_COOLDOWN = 2
local MAX_PING_COOLDOWN = 25
local FREQUENCY_DECAY_RATE = 1.7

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
	self.removers = {}
	if self.inst.components.pickable then
		local remove_self = function()
			self.inst:RemoveComponent("sonar")
		end
		self.inst:ListenForEvent("picked", remove_self)
		self.removers.picked = remove_self
	end
end)

-- clean up remover callbacks so that this can be garbage collected
function Sonar:OnRemoveFromEntity()
	for event, remove_fn in pairs(self.removers) do
		self.inst:RemoveEventCallback(event, remove_fn)
	end
end

local MIN_RADAR_PING_COOLDOWN = 0.14
local MAX_RADAR_PING_COOLDOWN = 0.8
local RADAR_DIST_NEAR = 2
local RADAR_DIST_FAR = 25

-- interpolate logarithmically so thatthe ping frequency changes more the closer you are to it
-- based on sonar implementation in grimdark
local function compute_radar_cooldown(dist)
	-- Clamp distance to the configured range
	local d = math.max(RADAR_DIST_NEAR, math.min(dist, RADAR_DIST_FAR))

	-- Linear interpolation in logarithmic distance
	local u = math.log(d / RADAR_DIST_NEAR) / math.log(RADAR_DIST_FAR / RADAR_DIST_NEAR)

	return MIN_RADAR_PING_COOLDOWN + u * (MAX_RADAR_PING_COOLDOWN - MIN_RADAR_PING_COOLDOWN)
end

function Sonar:OnUpdate(dt)
	local health = self.inst.components.health
	if health and health:IsDead() or self.inst:HasTag("INLIMBO") then
		self.inst:RemoveComponent("sonar")
		return
	end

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
			local distance = math.sqrt(distsq(GetPlayer():GetPosition(), self.inst:GetPosition()))
			self.cooldown = compute_radar_cooldown(distance)
		else
			-- ping frequency is constant for hostiles and decays over time for others
			if self.decay_frequency then
				self.cooldown = PING_COOLDOWN * FREQUENCY_DECAY_RATE ^ self.ping_count
				self.cooldown = math.min(self.cooldown, MAX_PING_COOLDOWN)
				self.ping_count = self.ping_count + 1
			else
				self.cooldown = PING_COOLDOWN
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
	self.on_radar = enabled
	if enabled then
		self.cooldown = math.min(MAX_RADAR_PING_COOLDOWN, self.cooldown)
	end
end

return Sonar
