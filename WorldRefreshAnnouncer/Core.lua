local ADDON, ns = ...

local WRA = CreateFrame("Frame")
ns.WRA = WRA
_G.WorldRefreshAnnouncer = WRA

---------------------------------------------------------------------------
-- Constantes
---------------------------------------------------------------------------

-- Paliers d'alerte, triés du plus grand au plus petit.
ns.THRESHOLDS = {
    { key = "m10",  seconds = 600, label = "10 minutes" },
    { key = "m5",   seconds = 300, label = "5 minutes" },
    { key = "m2",   seconds = 120, label = "2 minutes" },
    { key = "m1",   seconds = 60,  label = "1 minute" },
    { key = "done", seconds = 0,   label = "Refresh effectué" },
}

-- Si le refresh est proposé à 9:57 du terme, le palier 10 min se déclenche quand même.
local GRACE = 5

-- Sons intégrés au jeu.
local BUILTIN_SOUNDS = {
    { kit = "RAID_WARNING",          label = "Raid Warning" },
    { kit = "READY_CHECK",           label = "Ready Check" },
    { kit = "ALARM_CLOCK_WARNING_2", label = "Alarm Clock 2" },
    { kit = "ALARM_CLOCK_WARNING_3", label = "Alarm Clock 3" },
    { kit = "PVP_THROUGH_QUEUE",     label = "PvP Queue Pop" },
    { kit = "TELL_MESSAGE",          label = "Whisper" },
    { kit = "IG_PLAYER_INVITE",      label = "Invite" },
    { kit = "UI_BNET_TOAST",         label = "Battle.net Toast" },
}

-- Voix fournies avec l'addon (sounds\world_refresh_<min>_<fr|en>.mp3).
-- "voice:<min>" choisit automatiquement la langue du client.
local SOUND_DIR = "Interface\\AddOns\\" .. ADDON .. "\\sounds\\"
local CLIENT_LANG = (GetLocale():sub(1, 2) == "fr") and "fr" or "en"

ns.VOICE_LANGS = {
    { value = "auto", label = "Auto (" .. CLIENT_LANG:upper() .. ")" },
    { value = "fr",   label = "FR" },
    { value = "en",   label = "EN" },
}

-- Langue des voix : réglage "fr"/"en", ou celle du client si "auto".
local function VoiceLang()
    local lang = WRA.db and WRA.db.voiceLang
    if lang == "fr" or lang == "en" then return lang end
    return CLIENT_LANG
end
local VOICES = {
    { min = 10, label = "10 minutes" },
    { min = 5,  label = "5 minutes" },
    { min = 2,  label = "2 minutes" },
    { min = 1,  label = "1 minute" },
    { min = 0,  label = "Refresh effectué" },
}

local function VoicePath(min, lang)
    return SOUND_DIR .. ("world_refresh_%d_%s.mp3"):format(min, lang or VoiceLang())
end

local DEFAULTS = {
    enabled   = true,
    channel   = "Master",
    voiceLang = "auto",
    showText  = true,
    debug     = false,
    alerts    = { m10 = true, m5 = true, m2 = true, m1 = true, done = true },
    sounds    = {
        m10  = "voice:10",
        m5   = "voice:5",
        m2   = "voice:2",
        m1   = "voice:1",
        done = "voice:0",
    },
    log = {},
}

ns.DEFAULTS = DEFAULTS
ns.CHANNELS = { "Master", "SFX", "Music", "Ambience", "Dialog" }

---------------------------------------------------------------------------
-- Utilitaires
---------------------------------------------------------------------------

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            -- Les listes (log) ne sont pas recopiées.
            if #v == 0 then CopyDefaults(v, dst[k]) elseif #dst[k] == 0 and k ~= "log" then
                for i, item in ipairs(v) do dst[k][i] = item end
            end
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local function FormatTime(seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end
ns.FormatTime = FormatTime

---------------------------------------------------------------------------
-- Debug / journal
---------------------------------------------------------------------------

-- Le journal n'est alimenté qu'en mode debug, et n'est jamais affiché dans le
-- chat (consultable dans les SavedVariables).
function WRA:Log(msg)
    if not self.db.debug then return end
    local log = self.db.log
    log[#log + 1] = date("%Y-%m-%d %H:%M:%S") .. " " .. msg
    while #log > 300 do table.remove(log, 1) end
end

---------------------------------------------------------------------------
-- Sons
---------------------------------------------------------------------------

local function VoiceLabel(min)
    for _, v in ipairs(VOICES) do
        if v.min == min then
            return ("[Voix %s] %s"):format(VoiceLang():upper(), v.label)
        end
    end
end

function ns.GetSoundChoices()
    local choices = { { value = "None", label = "Aucun" } }
    for _, v in ipairs(VOICES) do
        choices[#choices + 1] = { value = "voice:" .. v.min, label = VoiceLabel(v.min) }
    end
    for _, s in ipairs(BUILTIN_SOUNDS) do
        if SOUNDKIT and SOUNDKIT[s.kit] then
            choices[#choices + 1] = { value = "kit:" .. s.kit, label = "[WoW] " .. s.label }
        end
    end
    return choices
end

function ns.GetSoundLabel(value)
    if not value or value == "None" then return "Aucun" end
    local voice = tonumber(value:match("^voice:(%d+)$"))
    if voice then return VoiceLabel(voice) or value end
    local kit = value:match("^kit:(.+)$")
    if kit then
        for _, s in ipairs(BUILTIN_SOUNDS) do
            if s.kit == kit then return "[WoW] " .. s.label end
        end
        return "[WoW] " .. kit
    end
    return value .. " (introuvable)"
end

function WRA:PlaySoundByName(value)
    if not value or value == "None" then return end
    local channel = self.db.channel or "Master"
    local voice = tonumber(value:match("^voice:(%d+)$"))
    if voice then
        if not PlaySoundFile(VoicePath(voice), channel) then
            self:Log("Impossible de jouer " .. VoicePath(voice))
        end
        return
    end
    local kit = value:match("^kit:(.+)$")
    if kit then
        if SOUNDKIT and SOUNDKIT[kit] then PlaySound(SOUNDKIT[kit], channel) end
        return
    end
    self:Log("Son inconnu : " .. value)
end

---------------------------------------------------------------------------
-- Compte à rebours
--
-- Basé uniquement sur l'API du jeu (WoW Forever) :
--   SHARD_TRANSFER_IMMINENT  : le jeu propose un world refresh ;
--   GetEvictionTimeRemaining : secondes avant le refresh automatique ;
--   SHARD_TRANSFER           : le refresh a eu lieu ;
--   SHARD_TRANSFER_CANCELLED : la proposition est annulée.
-- Une fois le compte à rebours écoulé, le jeu peut encore effectuer le
-- refresh à tout moment : le son « Refresh effectué » attend SHARD_TRANSFER.
---------------------------------------------------------------------------

-- Délai après la fin du compte à rebours au-delà duquel on abandonne une
-- proposition que le jeu n'a jamais terminée.
local STALE_OFFER = 120

local function EvictionTimeRemaining()
    local left = GetEvictionTimeRemaining and GetEvictionTimeRemaining()
    return left and left > 0 and left or nil
end

function WRA:Alert(threshold)
    -- Addon désactivé ou palier décoché dans les options : ni son ni message.
    if not self.db.enabled or not self.db.alerts[threshold.key] then return end

    local msg
    if threshold.seconds == 0 then
        msg = "World refresh effectué !"
    else
        msg = "World refresh dans " .. threshold.label .. " !"
    end

    self:PlaySoundByName(self.db.sounds[threshold.key])
    if self.db.showText and RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.3, b = 0.1 })
    end
end

-- Temps restant (secondes) avant le refresh, ou nil si aucun n'est proposé.
function WRA:GetRemaining()
    if self.testEnd then
        return math.max(0, self.testEnd - GetTime())
    end
    if self.offered then
        return EvictionTimeRemaining() or 0
    end
end

function WRA:IsActive()
    return self.offered or self.testEnd ~= nil
end

-- Le jeu propose un refresh (ou un refresh était déjà en cours au chargement).
function WRA:OnOffer(source)
    if not self.offered then
        self.fired, self.primed, self.zeroSince = {}, false, nil
    end
    self.offered, self.testEnd = true, nil
    self:Log(("Refresh proposé (%s), temps restant : %s"):format(source, tostring(EvictionTimeRemaining())))
    self:Tick()
end

-- Simulation depuis le panneau d'options.
function WRA:StartTest(seconds)
    self:Stop()
    self.fired, self.primed = {}, false
    self.testEnd = GetTime() + seconds
    self:Tick()
end

-- Arrête la simulation ; un vrai refresh en cours reprend son compte à rebours.
function WRA:StopTest()
    if not self.testEnd then return end
    self:Stop()
    if EvictionTimeRemaining() then self:OnOffer("reprise après test") end
end

function WRA:OnTransfer(source)
    if self:IsActive() and not self.fired.done then
        self.fired.done = true
        self:Log("Refresh effectué (" .. source .. ")")
        self:Alert(ns.THRESHOLDS[#ns.THRESHOLDS])
    end
    local wasTest = self.testEnd ~= nil
    self:Stop()
    if wasTest and EvictionTimeRemaining() then self:OnOffer("reprise après test") end
end

function WRA:Stop()
    self.offered, self.testEnd, self.zeroSince = false, nil, nil
end

function WRA:Tick()
    if not self:IsActive() then return end
    local remaining = self:GetRemaining()

    -- Paliers déjà dépassés quand le refresh est découvert : on ne les joue pas.
    -- Si le jeu repousse le refresh, les paliers redeviennent jouables.
    -- Tant que le jeu n'a pas encore fourni de durée (0), on attend.
    if remaining > 0 or self.primed then
        local toFire
        for _, t in ipairs(ns.THRESHOLDS) do
            if t.seconds > 0 then
                if not self.primed and t.seconds > remaining + GRACE then
                    self.fired[t.key] = true
                elseif self.fired[t.key] and t.seconds < remaining - GRACE then
                    self.fired[t.key] = nil
                elseif not self.fired[t.key] and remaining <= t.seconds then
                    self.fired[t.key] = true
                    toFire = t -- plusieurs paliers franchis d'un coup : on ne joue que le dernier
                end
            end
        end
        self.primed = true
        if toFire then self:Alert(toFire) end
    end

    if remaining <= 0 then
        if self.testEnd then
            self:OnTransfer("test")
        else
            self.zeroSince = self.zeroSince or GetTime()
            if GetTime() - self.zeroSince > STALE_OFFER then
                self:Log("Proposition abandonnée : aucun refresh après la fin du compte à rebours")
                self:Stop()
            end
        end
    else
        self.zeroSince = nil
    end
end

---------------------------------------------------------------------------
-- Debug
---------------------------------------------------------------------------

function WRA:SetDebug(on)
    self.db.debug = on and true or false
end

---------------------------------------------------------------------------
-- Boucle et événements
---------------------------------------------------------------------------

local tickElapsed = 0
WRA:SetScript("OnUpdate", function(self, elapsed)
    if not self.db then return end
    tickElapsed = tickElapsed + elapsed
    if tickElapsed >= 0.2 then
        tickElapsed = 0
        self:Tick()
    end
end)

WRA:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        WorldRefreshAnnouncerDB = WorldRefreshAnnouncerDB or {}
        CopyDefaults(DEFAULTS, WorldRefreshAnnouncerDB)
        self.db = WorldRefreshAnnouncerDB
        -- v2 : passage aux voix fournies avec l'addon.
        if (self.db.dbVersion or 1) < 2 then
            for key, value in pairs(DEFAULTS.sounds) do self.db.sounds[key] = value end
            self.db.dbVersion = 2
        end
        -- v3 : plus de LibSharedMedia ; les sons qui en venaient reprennent la voix par défaut.
        if self.db.dbVersion < 3 then
            for key, value in pairs(self.db.sounds) do
                if value ~= "None" and not value:match("^voice:%d+$") and not value:match("^kit:") then
                    self.db.sounds[key] = DEFAULTS.sounds[key]
                end
            end
            self.db.dbVersion = 3
        end
        -- v4 : détection par l'API ; les mots-clés ne servent plus.
        if self.db.dbVersion < 4 then
            self.db.keywords = nil
            self.db.dbVersion = 4
        end
        -- Plus de messages dans le chat ; journal conservé seulement en mode debug.
        self.db.chatPrint = nil
        if not self.db.debug then wipe(self.db.log) end
        self.fired = {}
        for _, ev in ipairs({ "PLAYER_LOGIN", "SHARD_TRANSFER_IMMINENT", "SHARD_TRANSFER", "SHARD_TRANSFER_CANCELLED" }) do
            self:RegisterEvent(ev)
        end
        if ns.RegisterOptions then ns.RegisterOptions() end
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        -- Un refresh peut déjà être proposé avant un /reload.
        if EvictionTimeRemaining() then self:OnOffer("connexion") end
        self:UnregisterEvent("PLAYER_LOGIN")
    elseif event == "SHARD_TRANSFER_IMMINENT" then
        self:OnOffer(event)
    elseif event == "SHARD_TRANSFER" then
        self:OnTransfer(event)
    elseif event == "SHARD_TRANSFER_CANCELLED" then
        self:Log("Refresh annulé")
        self:Stop()
    end
end)
WRA:RegisterEvent("ADDON_LOADED")
