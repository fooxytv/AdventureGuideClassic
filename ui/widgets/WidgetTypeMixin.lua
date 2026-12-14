--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

WidgetTypeMixin = { }

function WidgetTypeMixin:Acquire(parent)
	if (not self.pool) then self.pool = { } end
	local widget = table.remove(self.pool)
	if (widget == nil) then
		widget = self:Construct(parent)
		widget.type = self
	end
	widget:SetParent(parent)
	if (parent.widgets) then
		table.insert(parent.widgets, widget)
		widget.idx = #parent.widgets
	end
	widget:Show()
	return widget
end

function WidgetTypeMixin:Construct(parent)
	return self:ConstructDefault("Frame", nil, parent)
end

function WidgetTypeMixin:ConstructDefault(frameType, name, parent, template, id)
	local frame = CreateFrame(frameType, name, parent, template, id)
	frame.widgetType = self
	frame.widgets = { }
	if (string.upper(frameType) == "FRAME") then
		frame:SetHyperlinksEnabled(true)
		frame:SetScript("OnHyperlinkEnter", HyperlinkService.OnHyperlinkEnter)
		frame:SetScript("OnHyperlinkLeave", HyperlinkService.OnHyperlinkLeave)
	end
	return frame
end

function WidgetTypeMixin:Release(widget)
	if (widget.widgets) then
		while(#widget.widgets > 0) do
			local child = table.remove(widget.widgets)
			child.widgetType:Release(child)
		end
	end
	widget:ClearAllPoints()
	widget:Hide()
	table.insert(self.pool, widget)
end

--[[
	Every widget's right edge is its parent's, so its width is the parent's less how
	far in its left edge sits. That is worked out here, beside the anchors that cause
	it, and kept as widget.layoutWidth.

	Text needs it before the frame is laid out. Its font string wraps when its text is
	set, at the width it has at that moment, and an anchor-derived width is not there
	yet on a first draw or a redraw from the pool. Reading it from the anchors was the
	cause of every "..." line in the overview; this is the number they will resolve to.
	The root's width is the one it is given with SetSize, not an anchored one.
]]
function WidgetTypeMixin:SetAnchors(widget)
	widget:ClearAllPoints()
	local parent = widget:GetParent()
	local inset
	if (widget.idx == 1) then
		if (parent.type.name == "Root") then
			-- Matches the gap between siblings, so the first row is not flush
			-- against the top of the page.
			widget:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -8)
			widget:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -8)
			inset = 0
		else
			widget:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -24)
			widget:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
			inset = 10
		end
	else
		local previous = widget:GetParent().widgets[widget.idx - 1]
		inset = previous.layoutInset or 0
		if (self.type == "Button") then
			if (parent.type.name == "Root") then
				widget:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -8)
				widget:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
			else
				widget:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 8, -16)
				widget:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
				inset = inset + 8
			end
		else
			widget:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, 0)
			widget:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
		end
	end
	local parentWidth = parent.layoutWidth or parent:GetWidth()
	widget.layoutInset = inset
	widget.layoutWidth = parentWidth - inset
end

function WidgetTypeMixin:SetContents(widget, content)

end

function WidgetTypeMixin:IsTypeFor()
	return false
end
