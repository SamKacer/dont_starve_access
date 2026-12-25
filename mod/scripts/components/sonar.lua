local PING_COOLDOWN = 2
local MAX_PING_COOLDOWN = 25
local FREQUENCY_DECAY_RATE = 1.7
local MIN_RADAR_PING_FREQUENCY = 0.25
local MAX_RADAR_PING_FREQUENCY = 2.5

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
end)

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
			self.cooldown = math.min(MAX_RADAR_PING_FREQUENCY, math.max(MIN_RADAR_PING_FREQUENCY, distance / 10))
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
	self.on_radar = not self.on_radar
	self.cooldown = math.min(MIN_RADAR_PING_FREQUENCY, self.cooldown)
end

return Sonar
