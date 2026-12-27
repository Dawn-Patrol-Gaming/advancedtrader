-- Previewing items, like furniture and furnishing plans: beside the store window, with the game's own preview.
--
-- The window, its lists and what's being offered stay as they are meanwhile; only the camera changes. The window can
-- be moved aside to see the whole item, leaving a button to bring it back. Where it leaves too little room that
-- happens by itself.
--
-- PreviewItemLink was opened to addons for the items in a store. NOTE: only use it for items that can be had in the
-- game, as those in a store or bag are, or it may be closed again.

local AT = AdvancedTrader
local Store = AT.Store
local Widgets = Store.Widgets

local PREVIEW_TYPE = AT.name .. "Link"
local BLOCKING_NAME = AT.name .. "Preview"
local ENOUGH_SPACE = 500 -- beside the window
local MARGIN = 100       -- around what's shown, in width
local USED_HEIGHT = 300  -- as in the game's store

local isPreviewing = false
local isWindowAside = false
local shownItem = nil -- stays marked in its list after the preview
local center = 0      -- of the space for the preview, from the left
local options = { previewInEmptyWorld = true, dynamicFramingConsumedHeight = USED_HEIGHT }
local targetFragment, optionsFragment = nil, nil

function Store.CanPreview(item)
    return item ~= nil and item.link ~= nil and not Store.IsAtBank() and CanItemLinkBePreviewed(item.link)
end

function Store.IsPreviewing()
    return isPreviewing
end

function Store.IsWindowAside()
    return isWindowAside
end

-- The item previewed now or last.
function Store.WasPreviewed(item)
    return item ~= nil and item == shownItem
end

-- The game's preview knows store results by their number on the page it fetched last. Ours can be from any page, so
-- it gets a kind of its own that goes by the item's link.
local function AddPreviewType()
    local LinkPreview = ZO_ItemPreviewType:Subclass()
    function LinkPreview:SetStaticParameters(link) self.link = link end
    function LinkPreview:ResetStaticParameters() self.link = nil end
    function LinkPreview:HasStaticParameters(link) return self.link == link end
    function LinkPreview:Apply(variation) PreviewItemLink(self.link, variation) end
    function LinkPreview:ApplyAction(variation, action) PreviewItemLinkAction(self.link, variation, action) end
    function LinkPreview:GetNumVariations() return GetNumItemLinkPreviewVariations(self.link) end
    function LinkPreview:GetVariationName(variation) return GetItemLinkPreviewVariationDisplayName(self.link, variation) end
    function LinkPreview:GetNumActions(variation) return GetNumItemLinkPreviewActions(self.link, variation) end
    function LinkPreview:GetActionName(variation, action)
        local name = GetItemLinkPreviewActionDisplayName(self.link, variation, action)
        return name ~= "" and name or tostring(action)
    end
    ITEM_PREVIEW_KEYBOARD.previewTypeObjects[PREVIEW_TYPE] = LinkPreview:New()
end

local function CreateFragments()
    AddPreviewType()
    targetFragment = ZO_NormalizedPointFragment:New(function() return center, GuiRoot:GetHeight() / 2 end,
        SetFrameLocalPlayerTarget)
    optionsFragment = ZO_ItemPreviewOptionsFragment:New(options)
end

-- Where the preview goes: the side of the window with more room, or everything when that isn't enough or the window
-- is aside.
local function FindSpace()
    local screenWidth = GuiRoot:GetWidth()
    local left, right = Store.window:GetLeft(), Store.window:GetRight()
    local from, to = 0, left
    if screenWidth - right > left then from, to = right, screenWidth end
    local isEnough = to - from >= ENOUGH_SPACE and not isWindowAside
    if not isEnough then from, to = 0, screenWidth end
    center = (from + to) / 2
    options.paddingLeft, options.paddingRight = from, screenWidth - to
    options.dynamicFramingConsumedWidth = screenWidth - (to - from) + MARGIN
    return isEnough
end

local function SetWindowAside(isAside)
    if isAside == isWindowAside then return end
    isWindowAside = isAside
    Store.window:SetHidden(isAside)
    Store.handle:SetHidden(not isAside)
end

local function ApplySpace()
    ITEM_PREVIEW_KEYBOARD:SetHorizontalPaddings(options.paddingLeft, options.paddingRight)
    ITEM_PREVIEW_KEYBOARD:SetDynamicFramingConsumedSpace(options.dynamicFramingConsumedWidth, USED_HEIGHT)
    targetFragment.UpdateTarget()
end

-- Moves the window out of the way of the preview, or back.
function Store.ToggleWindow()
    if not isPreviewing then return end
    SetWindowAside(not isWindowAside)
    ClearTooltip(InformationTooltip) -- the button's
    FindSpace()
    ApplySpace()
    Store.OnPreviewChanged()
end

-- Escape ends the preview and not the store. The key of another menu, like the inventory's, still opens that.
local function OnOtherScene()
    if not MAIN_MENU_MANAGER:HasBlockingSceneNextScene() then MAIN_MENU_MANAGER:CancelBlockingSceneNextScene() end
    Store.EndPreview()
end

local function TakeEscape(take)
    if take then
        if not MAIN_MENU_MANAGER:HasBlockingScene() then MAIN_MENU_MANAGER:SetBlockingScene(BLOCKING_NAME, OnOtherScene) end
    elseif MAIN_MENU_MANAGER:GetBlockingSceneName() == BLOCKING_NAME then
        MAIN_MENU_MANAGER:ClearBlockingScene(OnOtherScene)
    end
end

function Store.Preview(item)
    if not Store.CanPreview(item) then return end
    if not targetFragment then CreateFragments() end
    shownItem = item
    if not isPreviewing then
        isPreviewing = true
        SetWindowAside(not FindSpace())
        Widgets.PauseItemTooltip(true)
        ITEM_PREVIEW_KEYBOARD:SetInteractionCameraPreviewEnabled(true, targetFragment, FRAME_PLAYER_ON_SCENE_HIDDEN_FRAGMENT,
            optionsFragment)
        TakeEscape(true)
    end
    ITEM_PREVIEW_KEYBOARD:ClearPreviewCollection()
    ITEM_PREVIEW_KEYBOARD:SharedPreviewSetup(PREVIEW_TYPE, item.link)
    Store.OnPreviewChanged()
end

-- isClosing: the window is being closed. The game ends the preview with it then, without going back to the store's
-- camera for a moment.
function Store.EndPreview(isClosing)
    if not isPreviewing then return end
    isPreviewing = false
    if isClosing then
        isWindowAside = false -- it's shown again when a store is opened
        Store.handle:SetHidden(true)
        Store.window.collapse.SetEnabled(false)
    else
        ITEM_PREVIEW_KEYBOARD:SetInteractionCameraPreviewEnabled(false, targetFragment, FRAME_PLAYER_ON_SCENE_HIDDEN_FRAGMENT,
            optionsFragment)
        SetWindowAside(false)
    end
    Widgets.PauseItemTooltip(false, isClosing)
    TakeEscape(false)
    if not isClosing then Store.OnPreviewChanged() end
end

-- After the window was dragged during a preview.
function Store.PlacePreview()
    if isPreviewing and FindSpace() then ApplySpace() end
end

-- For the menu of a row.
function Store.AddPreviewToMenu(item)
    if Store.CanPreview(item) then AddMenuItem("Preview", function() Store.Preview(item) end) end
end
