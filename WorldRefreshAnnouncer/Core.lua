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

-- Si une annonce arrive à 9:57, le palier 10 min se déclenche quand même.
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
    -- Mots-clés recherchés (texte en minuscules, recherche littérale).
    keywords  = { "refresh", "rafraîch", "rafraich", "actualis" },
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

-- Événements où une annonce de refresh peut apparaître.
local WATCHED_EVENTS = {
    "CHAT_MSG_SYSTEM",
    "CHAT_MSG_RAID_WARNING",
    "CHAT_MSG_RAID_BOSS_EMOTE",
    "CHAT_MSG_RAID_BOSS_WHISPER",
    "CHAT_MSG_MONSTER_EMOTE",
    "CHAT_MSG_MONSTER_YELL",
    "RAID_BOSS_EMOTE",
    "RAID_BOSS_WHISPER",
    "UI_INFO_MESSAGE",
}

---------------------------------------------------------------------------
-- Utilitaires
---------------------------------------------------------------------------

local function Print(msg)
    print("|cff33ccffWorldRefresh|r: " .. tostring(msg))
end
ns.Print = Print

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            -- Les listes (mots-clés, log) ne sont copiées que si absentes.
            if #v == 0 then CopyDefaults(v, dst[k]) elseif #dst[k] == 0 and k ~= "log" then
                for i, item in ipairs(v) do dst[k][i] = item end
            end
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local function CleanText(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
    return text
end

local function FormatTime(seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end
ns.FormatTime = FormatTime

function WRA:MatchesKeyword(lower)
    for _, kw in ipairs(self.db.keywords) do
        if kw ~= "" and lower:find(kw:lower(), 1, true) then return true end
    end
    return false
end

-- Renvoie (secondes, précis) ou nil. "précis" = la valeur contient des secondes.
local function ParseSeconds(lower)
    local mins = lower:match("(%d+)%s*min")
    local secs = lower:match("(%d+)%s*sec")
    if mins or secs then
        return (tonumber(mins) or 0) * 60 + (tonumber(secs) or 0), secs ~= nil
    end
    local m, s = lower:match("(%d+):(%d%d)")
    if m then
        return tonumber(m) * 60 + tonumber(s), true
    end
end
ns.ParseSeconds = ParseSeconds

---------------------------------------------------------------------------
-- Debug / journal
---------------------------------------------------------------------------

-- Le journal n'est alimenté qu'en mode debug, et n'est jamais affiché dans le
-- chat (consultable via /wra log ou les SavedVariables).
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
---------------------------------------------------------------------------

function WRA:Alert(threshold)
    -- Palier décoché dans les options : ni son ni message.
    if not self.db.alerts[threshold.key] then return end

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

function WRA:Sync(seconds, precise, source)
    local now = GetTime()
    if self.endTime then
        local remaining = self.endTime - now
        -- Un texte "5 minutes" reste affiché pendant une minute entière : on ne
        -- resynchronise que si l'écart dépasse la précision du texte.
        local tolerance = precise and 3 or 61
        if math.abs(remaining - seconds) <= tolerance then return end
        self:Log(("Resynchronisation (%s) : %s -> %s"):format(source, FormatTime(remaining), FormatTime(seconds)))
    else
        self.fired = {}
        self:Log(("Compte à rebours démarré (%s) : %s"):format(source, FormatTime(seconds)))
    end

    self.endTime = now + seconds
    for _, t in ipairs(ns.THRESHOLDS) do
        if t.seconds > seconds + GRACE then
            self.fired[t.key] = true             -- palier déjà passé : on ne le joue pas
        elseif self.fired[t.key] and t.seconds < seconds - GRACE then
            self.fired[t.key] = nil              -- le refresh a été repoussé
        end
    end
    self:Tick()
end

function WRA:Tick()
    if not self.endTime then return end
    local remaining = self.endTime - GetTime()
    local toFire
    for _, t in ipairs(ns.THRESHOLDS) do
        if not self.fired[t.key] and remaining <= t.seconds then
            self.fired[t.key] = true
            toFire = t -- si plusieurs paliers sont franchis d'un coup, on ne joue que le dernier
        end
    end
    if toFire then self:Alert(toFire) end
    if remaining <= 0 then self:Stop() end
end

function WRA:Finish()
    if self.endTime and not self.fired.done then
        self.fired.done = true
        self:Alert(ns.THRESHOLDS[#ns.THRESHOLDS])
    end
    self:Stop()
end

function WRA:Stop()
    self.endTime = nil
end

function WRA:GetRemaining()
    return self.endTime and (self.endTime - GetTime())
end

---------------------------------------------------------------------------
-- Détection
---------------------------------------------------------------------------

function WRA:HandleText(text, source)
    if not self.db.enabled or type(text) ~= "string" or text == "" then return end
    text = CleanText(text)
    local lower = text:lower()
    if not self:MatchesKeyword(lower) then return end

    if self.lastLogged ~= source .. text then
        self.lastLogged = source .. text
        self:Log(("Annonce [%s] : %s"):format(source, text))
    end

    local seconds, precise = ParseSeconds(lower)
    if seconds and seconds > 0 and seconds <= 3600 then
        self:Sync(seconds, precise, source)
    elseif not seconds then
        local remaining = self:GetRemaining()
        if remaining and remaining < 90 then
            -- Message sans durée peu avant la fin : on considère le refresh terminé.
            self:Finish()
        end
    end
end

local function ScanPopups()
    for i = 1, (STATICPOPUP_NUMDIALOGS or 4) do
        local f = _G["StaticPopup" .. i]
        if f and f:IsShown() then
            local fs = f.text or f.Text or _G["StaticPopup" .. i .. "Text"]
            local txt = fs and fs.GetText and fs:GetText()
            if txt then WRA:HandleText(txt, "popup:" .. tostring(f.which)) end
        end
    end
end

---------------------------------------------------------------------------
-- Mode debug : écoute tous les événements pour trouver l'annonce exacte
---------------------------------------------------------------------------

local debugFrame = CreateFrame("Frame")
local DEBUG_EXTRA = { "layer", "couche", "world", "monde" }
local TIMER_EVENTS = { START_TIMER = true, STOP_TIMER_OF_TYPE = true }

debugFrame:SetScript("OnEvent", function(_, event, ...)
    local n = select("#", ...)
    local hit = TIMER_EVENTS[event]
    local parts = {}
    for i = 1, n do
        local v = select(i, ...)
        parts[i] = tostring(v)
        if not hit and type(v) == "string" then
            local lower = v:lower()
            if WRA:MatchesKeyword(lower) then
                hit = true
            else
                for _, kw in ipairs(DEBUG_EXTRA) do
                    if lower:find(kw, 1, true) then hit = true break end
                end
            end
        end
    end
    if hit then
        WRA:Log(event .. " : " .. table.concat(parts, " | "))
    end
end)

function WRA:SetDebug(on)
    self.db.debug = on and true or false
    if self.db.debug then
        debugFrame:RegisterAllEvents()
        debugFrame:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    else
        debugFrame:UnregisterAllEvents()
    end
end

---------------------------------------------------------------------------
-- Boucle et événements
---------------------------------------------------------------------------

local tickElapsed, popupElapsed = 0, 0
WRA:SetScript("OnUpdate", function(self, elapsed)
    if not self.db then return end
    tickElapsed = tickElapsed + elapsed
    popupElapsed = popupElapsed + elapsed
    if tickElapsed >= 0.2 then
        tickElapsed = 0
        self:Tick()
    end
    if popupElapsed >= 1 then
        popupElapsed = 0
        if self.db.enabled then ScanPopups() end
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
        -- Plus de messages dans le chat ; journal conservé seulement en mode debug.
        self.db.chatPrint = nil
        if not self.db.debug then wipe(self.db.log) end
        self.fired = {}
        for _, ev in ipairs(WATCHED_EVENTS) do
            pcall(self.RegisterEvent, self, ev)
        end
        self:SetDebug(self.db.debug)
        if ns.RegisterOptions then ns.RegisterOptions() end
        self:UnregisterEvent("ADDON_LOADED")
        return
    end

    if event == "UI_INFO_MESSAGE" then
        local _, msg = ...
        self:HandleText(msg, event)
    else
        self:HandleText((...), event)
    end
end)
WRA:RegisterEvent("ADDON_LOADED")

---------------------------------------------------------------------------
-- Commandes
---------------------------------------------------------------------------

SLASH_WORLDREFRESHANNOUNCER1 = "/wra"
SLASH_WORLDREFRESHANNOUNCER2 = "/worldrefresh"
SlashCmdList.WORLDREFRESHANNOUNCER = function(input)
    local cmd, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    if cmd == "" or cmd == "config" or cmd == "options" then
        ns.OpenOptions()
    elseif cmd == "test" then
        local minutes = tonumber(arg) or 2
        WRA:Stop()
        WRA:Sync(minutes * 60, true, "test")
    elseif cmd == "stop" then
        WRA:Stop()
        Print("Compte à rebours arrêté.")
    elseif cmd == "status" then
        local r = WRA:GetRemaining()
        Print(r and ("Refresh dans " .. FormatTime(r)) or "Aucun refresh en cours.")
    elseif cmd == "debug" then
        WRA:SetDebug(not WRA.db.debug)
        Print("Mode debug : " .. (WRA.db.debug and "activé" or "désactivé"))
    elseif cmd == "log" then
        local log = WRA.db.log
        local count = tonumber(arg) or 20
        Print(("%d dernières entrées du journal :"):format(math.min(count, #log)))
        for i = math.max(1, #log - count + 1), #log do print("  " .. log[i]) end
    elseif cmd == "clearlog" then
        wipe(WRA.db.log)
        Print("Journal vidé.")
    elseif cmd == "keyword" or cmd == "kw" then
        if arg ~= "" then
            table.insert(WRA.db.keywords, arg:lower())
            Print("Mot-clé ajouté : " .. arg:lower())
        end
        Print("Mots-clés : " .. table.concat(WRA.db.keywords, ", "))
    elseif cmd == "simulate" then
        WRA:HandleText(arg, "simulate")
    else
        Print("Commandes :")
        print("  /wra - options")
        print("  /wra test [minutes] - simule un refresh (défaut : 2 min)")
        print("  /wra simulate <texte> - teste la détection sur un texte")
        print("  /wra stop | status")
        print("  /wra debug - journalise tous les événements suspects")
        print("  /wra log [n] | clearlog")
        print("  /wra keyword <mot> - ajoute un mot-clé de détection")
    end
end
