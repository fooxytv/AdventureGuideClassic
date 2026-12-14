--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

local widgetType = Mixin({
	name = "Text"
}, WidgetTypeMixin)

--[[
	Measured before the panel has its width, the string reads as one line, and it
	does not re-wrap when the width arrives. So re-set the text and size to it then,
	and let an enclosing section grow with it.
]]
local function Measure(frame)
	local text = frame.text:GetText()
	frame.text:SetText("")
	frame.text:SetText(text)
	frame.measuredWidth = frame:GetWidth()
	frame:SetHeight(frame.text:GetStringHeight() + 12)
	if frame:GetParent().widgetType.name ~= "Root" then
		CollapsibleSectionWidgetTypeMixin:UpdateParentHeights(frame)
	end
end

function widgetType:Construct(parent)
	local frame = WidgetTypeMixin.ConstructDefault(widgetType, "Frame", nil, parent)
	frame:SetSize(1,1)
	--[[
		Not while released. Release clears the anchors, so a pooled widget drops to the
		1 wide it was constructed at, and measuring it there wrapped its text to no
		width and recorded 1 as measured. Acquired again with the same string -- the
		same boss's overview after the Loot tab, or after clicking that boss again --
		nothing re-measured it, and every row stayed one line ending in "...".
	]]
	frame:SetScript("OnSizeChanged", function(self, width)
		if self:IsShown() and self.measuredWidth and math.abs(width - self.measuredWidth) > 0.5 then
			Measure(self)
		end
	end)
	frame.bullet = frame:CreateTexture(nil, "ARTWORK", "UI-PaperOverlay-Bullet")
	frame.bullet:ClearAllPoints()
	frame.bullet:SetPoint("TOPLEFT", 2, -8)
	frame.bullet:Hide()
	frame.text = frame:CreateFontString(nil, "ARTWORK", "GameFontBlack")
	frame.text:SetJustifyH("LEFT")
	frame.text:SetPoint("TOPLEFT", 2, -8)
	--[[
		TOPRIGHT, not RIGHT. A RIGHT anchor pins the font string's vertical centre to
		the frame's, and with TOPLEFT fixing the top that resolves its height from the
		frame's -- which is 1 above, so the text clipped to a single ellipsised line.
		GetStringHeight then reported that clipped height and the frame was sized to
		it. Anchoring both corners to the top constrains the width and leaves the
		height free, so the string wraps and measures truthfully.
	]]
	frame.text:SetPoint("TOPRIGHT", -12, -8)
	frame.text:SetTextColor(0.25, 0.1484375, 0.02, 1)
	frame.text:SetWordWrap(true)
	frame.textBG = frame:CreateTexture(nil, "BACKGROUND", "UI-PaperOverlay-AbilityTextBG")
	frame.textBG:SetDrawLayer("BACKGROUND", -3)
	frame.textBG:SetSize(12, 12)
	frame.textBG:Hide()
	frame.textBGBottom = frame:CreateTexture(nil, "BACKGROUND", "UI-PaperOverlay-AbilityTextBottomBorder")
	frame.textBGBottom:SetDrawLayer("BACKGROUND", -3)
	frame.textBGBottom:ClearAllPoints()
	frame.textBGBottom:SetPoint("LEFT", frame.textBG, "BOTTOMLEFT")
	frame.textBGBottom:SetPoint("RIGHT", frame.textBG, "BOTTOMRIGHT")
	frame.textBGBottom:Hide()
	return frame
end
--[[
			<Layer level="ARTWORK">
				<FontString name="$parentDescription" inherits="GameFontBlack" justifyH="LEFT" parentKey="description">
					<Size x="0" y="0"/>
					<Anchors>
						<Anchor point="TOP" relativePoint="BOTTOM" relativeTo="$parentHeaderButton" x="0" y="-9"/>
					</Anchors>
					<Color r="0.25" g="0.1484375" b=".02" a="1"/>
				</FontString>
			</Layer>
			<Layer level="BACKGROUND">
				<Texture name="$parentDescriptionBG" inherits="UI-PaperOverlay-AbilityTextBG" parentKey="descriptionBG">
					<Size x="12" y="12"/>
					<Anchors>
						<Anchor point="TOPLEFT" relativeTo="$parentDescription" x="-9" y="12"/>
						<Anchor point="BOTTOMRIGHT" relativeTo="$parentDescription" x="9" y="-11"/>
					</Anchors>
				</Texture>
				<Texture inherits="UI-PaperOverlay-AbilityTextBottomBorder" parentKey="descriptionBGBottom">
					<Anchors>
						<Anchor point="LEFT" relativeTo="$parentDescriptionBG" relativePoint="BOTTOMLEFT" x="0" y="0"/>
						<Anchor point="RIGHT" relativeTo="$parentDescriptionBG" relativePoint="BOTTOMRIGHT" x="0" y="0"/>
					</Anchors>
				</Texture>
			</Layer>
]]
function widgetType:IsTypeFor(content)
	return content.text and true or false
end

function widgetType:SetContents(widget, contents, bulleted)
	bulleted = bulleted or false
	local offset = 0
	if (bulleted) then
		offset = 18
	end
	widget.textBG:Hide()
	widget.textBGBottom:Hide()
	if (widget:GetParent().widgetType.name ~= "Root") then
		local bgWidget = widget:GetParent().widgets[1]
		bgWidget.textBG:ClearAllPoints()
		bgWidget.textBG:SetPoint("TOPLEFT", bgWidget.text, "TOPLEFT", -(9+offset), 12)
		bgWidget.textBG:SetPoint("BOTTOMRIGHT", widget.text, "BOTTOMRIGHT", 9, -11)
		bgWidget.textBG:Show()
		bgWidget.textBGBottom:Show()
	end
	widget.text:SetPoint("TOPLEFT", 2 + offset, -8)
	widget.bullet:SetShown(bulleted)
	self:SetAnchors(widget)
	--[[
		Cleared first, as Measure does. The pool hands a redraw back the very frames
		that drew the same boss, holding the same strings, and setting a string the
		font string already has does not wrap it again -- so it kept whatever width it
		was last wrapped at rather than the one it has now.
	]]
	widget.text:SetText("")
	widget.text:SetText(TokenizedTextService.ReplaceTokens(contents.text))
	widget.measuredWidth = widget:GetWidth()
	widget:SetHeight(widget.text:GetStringHeight() + 12)
	widget:Show()
end

Widgets.RegisterType(widgetType)
