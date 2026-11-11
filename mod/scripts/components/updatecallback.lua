local UpdateCallback = Class(function(self, inst)
	self.inst = inst
	self.onupdatefns = {}
end)

function UpdateCallback:AddOnUpdateFn(fn)
	table.insert(self.onupdatefns, fn)
	-- when first callback is added, start updating
	if #self.onupdatefns == 1 then
		self.inst:StartUpdatingComponent(self)
	end
end

function UpdateCallback:OnUpdate(dt)
	for i, fn in ipairs(self.onupdatefns) do
		fn(self.inst, dt)
	end
end

return UpdateCallback
