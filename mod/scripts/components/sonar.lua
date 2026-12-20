local PING_COOLDOWN = 2

local Sonar = Class(function(self, inst)
	self.inst = inst
	self.cooldown = 0
	self.inst:StartUpdatingComponent(self)
	if not inst.SoundEmitter then
		inst:AddSoundEmitter()
	end
end)

function Sonar:OnUpdate(dt)
	if self.cooldown <= 0 then
		self:PlaySound()
		self.cooldown = PING_COOLDOWN
	else
		self.cooldown = self.cooldown - dt
	end
end

function Sonar:PlaySound()
	self.inst.SoundEmitter:PlaySoundWithParams("dont_starve_access/alerts/hostile_sonar", { pitch = 0 })
end

return Sonar
