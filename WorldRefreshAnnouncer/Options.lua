local ADDON, ns = ...
local WRA = ns.WRA

local panel = CreateFrame("Frame")
panel.name = "World Refresh Announcer"
panel:Hide()

local refreshers = {}

---------------------------------------------------------------------------
-- Menu de choix (MenuUtil, client moderne de WoW Forever)
---------------------------------------------------------------------------

function ns.OpenChoiceMenu(owner, choices, getter, setter)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:SetScrollMode(400)
        for _, c in ipairs(choices) do
            root:CreateRadio(c.label,
                function() return getter() == c.value end,
                function() setter(c.value) end)
        end
    end)
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local function CreateCheck(parent, label, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    local fs = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    fs:SetText(label)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    cb.Refresh = function(self) self:SetChecked(get()) end
    refreshers[#refreshers + 1] = cb
    return cb
end

local function CreateButton(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function RefreshAll()
    for _, w in ipairs(refreshers) do w:Refresh() end
end

---------------------------------------------------------------------------
-- Construction du panneau
---------------------------------------------------------------------------

local function Build(self)
    local db = function() return WRA.db end

    local title = self:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("World Refresh Announcer")

    local sub = self:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("Sons joués avant un world refresh.")

    local y = -60
    CreateCheck(self, "Activer l'addon", function() return db().enabled end,
        function(v) db().enabled = v; if not v then WRA:Stop() end end):SetPoint("TOPLEFT", 16, y)
    CreateCheck(self, "Afficher le message à l'écran", function() return db().showText end,
        function(v) db().showText = v end):SetPoint("TOPLEFT", 260, y)
    y = y - 28
    CreateCheck(self, "Mode debug (journal consultable via /wra log)", function() return db().debug end,
        function(v) WRA:SetDebug(v) end):SetPoint("TOPLEFT", 16, y)

    -- Canal audio
    y = y - 36
    local chanLabel = self:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    chanLabel:SetPoint("TOPLEFT", 20, y - 4)
    chanLabel:SetText("Canal audio :")
    local chanBtn = CreateButton(self, "", 120, function(btn)
        local choices = {}
        for _, c in ipairs(ns.CHANNELS) do choices[#choices + 1] = { value = c, label = c } end
        ns.OpenChoiceMenu(btn, choices, function() return db().channel end,
            function(v) db().channel = v; RefreshAll() end)
    end)
    chanBtn:SetPoint("TOPLEFT", 120, y)
    chanBtn.Refresh = function(b) b:SetText(db().channel) end
    refreshers[#refreshers + 1] = chanBtn

    -- Langue des voix
    local langLabel = self:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    langLabel:SetPoint("TOPLEFT", 264, y - 4)
    langLabel:SetText("Langue des voix :")
    local function LangLabel(value)
        for _, c in ipairs(ns.VOICE_LANGS) do
            if c.value == value then return c.label end
        end
        return value
    end
    local langBtn = CreateButton(self, "", 100, function(btn)
        ns.OpenChoiceMenu(btn, ns.VOICE_LANGS, function() return db().voiceLang end,
            function(v)
                db().voiceLang = v
                RefreshAll()
                WRA:PlaySoundByName("voice:10") -- aperçu de la langue choisie
            end)
    end)
    langBtn:SetPoint("TOPLEFT", 390, y)
    langBtn.Refresh = function(b) b:SetText(LangLabel(db().voiceLang)) end
    refreshers[#refreshers + 1] = langBtn

    -- Paliers
    y = y - 40
    local header = self:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", 20, y)
    header:SetText("Alertes (cocher pour activer)")
    y = y - 22

    for _, t in ipairs(ns.THRESHOLDS) do
        local key = t.key
        CreateCheck(self, t.label, function() return db().alerts[key] end,
            function(v) db().alerts[key] = v; RefreshAll() end):SetPoint("TOPLEFT", 16, y)

        local soundBtn = CreateButton(self, "", 260, function(btn)
            ns.OpenChoiceMenu(btn, ns.GetSoundChoices(),
                function() return db().sounds[key] end,
                function(v)
                    db().sounds[key] = v
                    WRA:PlaySoundByName(v)
                    RefreshAll()
                end)
        end)
        soundBtn:SetPoint("TOPLEFT", 180, y - 2)
        local playBtn = CreateButton(self, "Jouer", 60, function() WRA:PlaySoundByName(db().sounds[key]) end)
        playBtn:SetPoint("LEFT", soundBtn, "RIGHT", 6, 0)

        -- Son et bouton « Jouer » grisés quand le palier est décoché.
        soundBtn.Refresh = function(b)
            b:SetText(ns.GetSoundLabel(db().sounds[key]))
            local on = db().alerts[key] and true or false
            b:SetEnabled(on)
            playBtn:SetEnabled(on)
        end
        refreshers[#refreshers + 1] = soundBtn

        y = y - 30
    end

    -- Tests
    y = y - 14
    CreateButton(self, "Tester (2 min)", 130, function() WRA:Stop(); WRA:Sync(120, true, "test") end)
        :SetPoint("TOPLEFT", 20, y)
    CreateButton(self, "Tester (10 min)", 130, function() WRA:Stop(); WRA:Sync(600, true, "test") end)
        :SetPoint("TOPLEFT", 160, y)
    CreateButton(self, "Arrêter", 100, function() WRA:Stop() end)
        :SetPoint("TOPLEFT", 300, y)

    local status = self:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    status:SetPoint("TOPLEFT", 20, y - 34)
    local acc = 0
    self:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.5 then return end
        acc = 0
        local r = WRA:GetRemaining()
        status:SetText("Refresh : " .. (r and ("dans " .. ns.FormatTime(r)) or "aucun en cours"))
    end)
end

panel:SetScript("OnShow", function()
    RefreshAll()
end)

-- Pas de validation : chaque réglage est enregistré dès qu'il est modifié.
-- Seul le bouton « Par défaut » de la fenêtre Options du jeu est pris en charge.
function panel:OnRefresh() RefreshAll() end
function panel:OnDefault()
    local db, defaults = WRA.db, ns.DEFAULTS
    for _, key in ipairs({ "enabled", "channel", "voiceLang", "showText" }) do
        db[key] = defaults[key]
    end
    for k, v in pairs(defaults.alerts) do db.alerts[k] = v end
    for k, v in pairs(defaults.sounds) do db.sounds[k] = v end
    RefreshAll()
end

---------------------------------------------------------------------------
-- Enregistrement
---------------------------------------------------------------------------

function ns.RegisterOptions()
    -- Le contenu est construit tout de suite pour que la partie droite de la
    -- fenêtre Options soit remplie dès qu'on clique sur l'addon.
    if not panel.built then
        Build(panel)
        panel.built = true
    end
    RefreshAll()

    local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    ns.category = category
end

function ns.OpenOptions()
    Settings.OpenToCategory(ns.category:GetID())
end
