--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

local widgetType = Mixin({
	name = "Text"
}, WidgetTypeMixin)

-- The font string's left and right margins inside the frame.
local TEXT_LEFT, TEXT_RIGHT = 2, 12

function widgetType:Construct(parent)
	local frame = WidgetTypeMixin.ConstructDefault(widgetType, "Frame", nil, parent)
	frame:SetSize(1,1)
	frame.bullet = frame:CreateTexture(nil, "ARTWORK", "UI-PaperOverlay-Bullet")
	frame.bullet:ClearAllPoints()
	frame.bullet:SetPoint("TOPLEFT", 2, -8)
	frame.bullet:Hide()
	frame.text = frame:CreateFontString(nil, "ARTWORK", "GameFontBlack")
	frame.text:SetJustifyH("LEFT")
	--[[
		One anchor and a width set in SetContents, not a pair of anchors. A font string
		wraps when its text is set, at the width it has then, and fixes its height to
		that; a width that arrives later through the anchors re-wraps GetStringHeight
		but not the box it draws in. So an anchored string set before layout drew one
		line ending in "..." at the full width -- what AGC_TextDump caught in #179:
		box 12 high, string 85, seven lines. Blizzard's journal does the same thing for
		the same reason: SetWidth on the description, then SetText, then read the height.

		Not RIGHT either (03950f1): a RIGHT anchor would tie the height to the frame's.
	]]
	frame.text:SetPoint("TOPLEFT", TEXT_LEFT, -8)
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
	widget.text:SetPoint("TOPLEFT", TEXT_LEFT + offset, -8)
	widget.bullet:SetShown(bulleted)
	self:SetAnchors(widget)
	-- The width first, from what the anchors will resolve to, so the text wraps right
	-- the first time. See Construct.
	widget.text:SetWidth(widget.layoutWidth - TEXT_LEFT - offset - TEXT_RIGHT)
	--[[
		Cleared first. The pool hands a redraw back the very frames that drew the same
		boss, holding the same strings, and setting a string the font string already
		has may not wrap it again.
	]]
	widget.text:SetText("")
	widget.text:SetText(TokenizedTextService.ReplaceTokens(contents.text))
	widget:SetHeight(widget.text:GetStringHeight() + 12)
	widget:Show()
end

Widgets.RegisterType(widgetType)
