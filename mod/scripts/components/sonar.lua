local PING_COOLDOWN = 2

local Sonar = Class(function(self, inst)
	self.inst = inst
	self.sound = "dont_starve_access/alerts/hostile_sonar"
	-- add a random ping offset so that sonars added in the same frame don't all play simultaneously
	self.cooldown = math.random() * 0.5
	self.last_ping_position = self.inst:GetPosition()
	self.inst:StartUpdatingComponent(self)
	if not inst.SoundEmitter then
		inst.entity:AddSoundEmitter()
	end
end)

function Sonar:OnUpdate(dt)
	local health = self.inst.components.health
	if health and health:IsDead() then
		self.inst:StopUpdatingComponent(self)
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
		self.cooldown = PING_COOLDOWN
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

return Sonar
