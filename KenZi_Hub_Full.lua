--[[
    KENZI HUB (Fluent UI Edition) - FULL DEOBFUSCATED SOURCE
    Da doi toan bo brand + config sang KenZi va them he thong Combo San (preset).
    15 module duoc nhung truc tiep trong file nay - khong can file ngoai.
]]

local MODULES = {}

MODULES["Core"] = [=[
--[[
    KENZI ROBLOX GUI HUB - Core.lua
    Trách nhiệm: Quản lý trạng thái ứng dụng, vòng đời (lifecycle), cleanup kết nối/task/instance
    (idempotent), lưu/tải cấu hình JSON an toàn và ghi nhận lỗi runtime cho Diagnostics.
]]

local Core = {}

Core.Version = "1.0.0-final"
Core.ConfigVersion = 1
Core.Folder = "KenZi"
Core.ConfigPath = "KenZi/config.json"

Core.DefaultConfig = {
    ConfigVersion = 1,
    Theme = "KenZiDarkGlass",
    AccentPreset = "CyanPurple",
    Transparent = true,
    TransparencyValue = 0.15,
    AnimationsEnabled = true,
    UIScale = 1.0,
    ToggleKey = "LeftControl",
    Notes = "",
    AntiBanSafeMode = true,
    FixLag = false,
    HideSkillEffects = false,
}

Core.State = {
    Initialized = false,
    StartTime = os.clock(),
    Window = nil,
    WindUI = nil,
    ActiveTab = "Dashboard",
    Config = {},
    ModuleStatus = {},
    Errors = {},
    Connections = {},
    CleanupCallbacks = {},
    Tasks = {},
    OwnedInstances = {},
    Disposed = false,
}

local function deepCopy(tbl)
    local copy = {}
    for k, v in pairs(tbl) do
        if type(v) == "table" then
            copy[k] = deepCopy(v)
        else
            copy[k] = v
        end
    end
    return copy
end

function Core.LogError(source, err)
    local entry = {
        time = os.date("%H:%M:%S"),
        source = tostring(source or "Unknown"),
        message = tostring(err),
    }
    table.insert(Core.State.Errors, entry)
    warn(string.format("[KenZi][%s] %s", entry.source, entry.message))
end

function Core.SafeCall(source, fn, ...)
    local ok, res = pcall(fn, ...)
    if not ok then
        Core.LogError(source, res)
        return false, res
    end
    return true, res
end

function Core.SetModuleStatus(name, ok, detail)
    Core.State.ModuleStatus[name] = {
        ok = ok,
        detail = detail or (ok and "Loaded" or "Failed"),
        updatedAt = os.date("%H:%M:%S"),
    }
end

function Core.Connect(signal, fn)
    if Core.State.Disposed then
        return nil
    end
    if STATE and type(STATE.connect) == "function" then
        local conn = STATE.connect(signal, fn)
        table.insert(Core.State.Connections, conn)
        return conn
    end
    local conn = signal:Connect(fn)
    table.insert(Core.State.Connections, conn)
    return conn
end

function Core.SpawnTask(fn)
    if Core.State.Disposed then
        return nil
    end
    local thread = task.spawn(fn)
    table.insert(Core.State.Tasks, thread)
    return thread
end

function Core.TrackInstance(inst)
    if typeof(inst) == "Instance" then
        for _, existing in ipairs(Core.State.OwnedInstances) do
            if existing == inst then
                return inst
            end
        end
        table.insert(Core.State.OwnedInstances, inst)
    end
    return inst
end

function Core.SnapshotGuiRoot()
    local snapshot = {}
    local hui = type(gethui) == "function" and gethui() or nil
    if hui then
        for _, child in ipairs(hui:GetChildren()) do
            snapshot[child] = true
        end
    end
    return snapshot
end

local _tagRng = Random.new()
local _tagFirst = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
local _tagChars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

function Core.RandomTagName(len)
    local n = math.max(8, tonumber(len) or 14)
    local firstIdx = _tagRng:NextInteger(1, #_tagFirst)
    local out = { string.sub(_tagFirst, firstIdx, firstIdx) }
    for i = 2, n do
        local idx = _tagRng:NextInteger(1, #_tagChars)
        out[i] = string.sub(_tagChars, idx, idx)
    end
    return table.concat(out)
end

function Core.GetSafeGuiParent()
    if type(gethui) == "function" then
        local okH, hui = pcall(gethui)
        if okH and typeof(hui) == "Instance" then
            return hui
        end
    end
    local okCG, cg = pcall(function()
        return game:GetService("CoreGui")
    end)
    if okCG and typeof(cg) == "Instance" then
        return cg
    end
    local okPG, pg = pcall(function()
        local lp = game:GetService("Players").LocalPlayer
        return lp and lp:FindFirstChildOfClass("PlayerGui")
    end)
    if okPG and typeof(pg) == "Instance" then
        return pg
    end
    return nil
end

function Core.IsSafeMode()
    if Core.State and Core.State.Config and Core.State.Config.AntiBanSafeMode ~= nil then
        return Core.State.Config.AntiBanSafeMode == true
    end
    return true
end

function Core.CaptureNewGuiInstances(beforeSnapshot)
    local hui = type(gethui) == "function" and gethui() or nil
    if not hui or type(beforeSnapshot) ~= "table" then
        return 0
    end
    local count = 0
    for _, child in ipairs(hui:GetChildren()) do
        if not beforeSnapshot[child] and child:IsA("ScreenGui") then
            Core.TrackInstance(child)
            count += 1
        end
    end
    return count
end

function Core.OnCleanup(fn)
    if type(fn) ~= "function" then
        return
    end
    table.insert(Core.State.CleanupCallbacks, fn)
    if STATE and type(STATE.onCleanup) == "function" then
        STATE.onCleanup(fn)
    end
end

function Core.EnsureFolder()
    if type(isfolder) == "function" and type(makefolder) == "function" then
        if not isfolder(Core.Folder) then
            makefolder(Core.Folder)
        end
        return true
    end
    return false
end

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Teams = game:GetService("Teams")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")

local safeZonePartsCache, safeZoneCacheAt = {}, -30
local safeZoneHooked = false
local hasTeamsCache, hasTeamsCacheAt = false, -10
local pvpBtnCache, pvpBtnSearchAt = nil, -10
local pvpBlockCache = setmetatable({}, { __mode = "k" })
local staticPvpCache = setmetatable({}, { __mode = "k" })
local PVP_BLOCK_CACHE_TTL = 0.12
local STATIC_PVP_CACHE_TTL = 2.0
local overriddenAutoRotateHum = nil

function Core.IsMobileClient()
    if Core.State and Core.State.Platform == "Mobile" then
        return true
    end
    if Core.State and Core.State.Platform == "PC" then
        return false
    end
    local genv = type(getgenv) == "function" and getgenv() or nil
    if type(genv) == "table" and genv.__KENZI_IS_MOBILE ~= nil then
        return genv.__KENZI_IS_MOBILE == true
    end
    local okPlat, platEnum = pcall(function()
        return UserInputService:GetPlatform()
    end)
    if okPlat and platEnum then
        if platEnum == Enum.Platform.Android or platEnum == Enum.Platform.IOS then
            return true
        elseif platEnum == Enum.Platform.Windows or platEnum == Enum.Platform.OSX or platEnum == Enum.Platform.Linux then
            if not UserInputService.TouchEnabled then
                return false
            end
        end
    end
    local cam = Workspace.CurrentCamera
    local vpX = cam and cam.ViewportSize.X or 1280
    if UserInputService.TouchEnabled then
        if not UserInputService.KeyboardEnabled or not UserInputService.MouseEnabled or vpX <= 1024 then
            return true
        end
    end
    return false
end

-- =========================================================
-- Shared Silent Aim Core (Single-Owner Hook & State Bus)
-- =========================================================
local silentMouseState = nil
local cachedBfMouseTable = nil
local bfMouseResolved = false

local function getGenv()
    if type(getgenv) == "function" then
        local ok, env = pcall(getgenv)
        if ok and type(env) == "table" then
            return env
        end
    end
    return nil
end

local function getBfMouseTable()
    if not bfMouseResolved then
        bfMouseResolved = true
        local ok, tbl = pcall(function()
            local mod = ReplicatedStorage:FindFirstChild("Mouse")
            if mod and mod:IsA("ModuleScript") then
                return require(mod)
            end
            return nil
        end)
        if ok and type(tbl) == "table" then
            cachedBfMouseTable = tbl
        end
    end
    return cachedBfMouseTable
end

local function buildSilentAimCFrame(aimPos, originPos)
    if originPos then
        local dir = aimPos - originPos
        if dir.Magnitude > 0.05 then
            return CFrame.lookAt(aimPos, aimPos + dir.Unit)
        end
    end
    return CFrame.new(aimPos)
end

function Core.GetSilentMouse()
    local genv = getGenv()
    if type(genv) == "table" and type(genv.__KENZI_SILENT_MOUSE) == "table" then
        silentMouseState = genv.__KENZI_SILENT_MOUSE
    elseif type(silentMouseState) ~= "table" then
        silentMouseState = {
            Active = false,
            TargetPos = nil,
            TargetPart = nil,
            OriginPos = nil,
            Owner = nil,
        }
        if type(genv) == "table" then
            genv.__KENZI_SILENT_MOUSE = silentMouseState
        end
    elseif type(genv) == "table" then
        genv.__KENZI_SILENT_MOUSE = silentMouseState
    end
    return silentMouseState
end

local function installBfMouseProxy(genv, silentMouse)
    local bfMouseTable = getBfMouseTable()
    if not bfMouseTable or type(bfMouseTable) ~= "table" then
        return false
    end
    if genv.__KENZI_BF_MOUSE_ORIG_MT == nil and not genv.__KENZI_BF_MOUSE_PROXY then
        genv.__KENZI_BF_MOUSE_ORIG_MT = getmetatable(bfMouseTable) or false
    end
    local origMt = (type(genv.__KENZI_BF_MOUSE_ORIG_MT) == "table") and genv.__KENZI_BF_MOUSE_ORIG_MT or nil
    genv.__KENZI_BF_MOUSE_REAL = genv.__KENZI_BF_MOUSE_REAL or {}
    local realFields = genv.__KENZI_BF_MOUSE_REAL

    local curHit = rawget(bfMouseTable, "Hit")
    if curHit ~= nil then
        realFields.Hit = curHit
        rawset(bfMouseTable, "Hit", nil)
    end
    local curTarget = rawget(bfMouseTable, "Target")
    if curTarget ~= nil then
        realFields.Target = curTarget
        rawset(bfMouseTable, "Target", nil)
    end

    local origIndex = origMt and origMt.__index or nil
    local origNewIndex = origMt and origMt.__newindex or nil
    local isMobileClient = Core.IsMobileClient()

    local okProxy = pcall(setmetatable, bfMouseTable, {
        __index = function(t, k)
            if k == "Hit" then
                if silentMouse.Active and silentMouse.TargetPos then
                    return buildSilentAimCFrame(silentMouse.TargetPos, silentMouse.OriginPos)
                end
                if realFields.Hit ~= nil then
                    return realFields.Hit
                end
                if type(origIndex) == "function" then
                    return origIndex(t, k)
                elseif type(origIndex) == "table" then
                    return origIndex[k]
                end
                return CFrame.new()
            elseif k == "Target" then
                if silentMouse.Active and silentMouse.TargetPos then
                    return (silentMouse.TargetPart and silentMouse.TargetPart.Parent) and silentMouse.TargetPart or nil
                end
                if realFields.Target ~= nil then
                    return realFields.Target
                end
            elseif isMobileClient and (k == "X" or k == "Y") and silentMouse.Active and silentMouse.TargetPos then
                local cam = Workspace.CurrentCamera
                if cam then
                    local vp = cam:WorldToViewportPoint(silentMouse.TargetPos)
                    local vps = cam.ViewportSize
                    if vp.Z > 0 then
                        return (k == "X") and math.clamp(vp.X, 0, vps.X) or math.clamp(vp.Y, 0, vps.Y)
                    else
                        local bx = vps.X - vp.X
                        local by = vps.Y - vp.Y
                        return (k == "X") and math.clamp(bx, 0, vps.X) or math.clamp(by, 0, vps.Y)
                    end
                end
            end
            if type(origIndex) == "function" then
                return origIndex(t, k)
            elseif type(origIndex) == "table" then
                return origIndex[k]
            end
            return nil
        end,
        __newindex = function(t, k, v)
            if k == "Hit" or k == "Target" then
                realFields[k] = v
                return
            end
            if type(origNewIndex) == "function" then
                origNewIndex(t, k, v)
            else
                rawset(t, k, v)
            end
        end,
    })
    if okProxy then
        genv.__KENZI_BF_MOUSE_PROXY = true
        genv.__KENZI_MOUSE_HOOK_INSTALLED = true
    end
    return okProxy
end

function Core.EnsureSilentAimHooks()
    local genv = getGenv() or {}
    local silentMouse = Core.GetSilentMouse()
    genv.__KENZI_ENSURE_SILENT_HOOKS = Core.EnsureSilentAimHooks

    if not genv.__KENZI_MOUSE_HOOK_INSTALLED and not genv.__KENZI_BF_MOUSE_PROXY_TRIED then
        genv.__KENZI_BF_MOUSE_PROXY_TRIED = true
        installBfMouseProxy(genv, silentMouse)
    end

    if not genv.__KENZI_LP_MOUSE_HOOKED and not genv.__KENZI_LP_MOUSE_TRIED then
        genv.__KENZI_LP_MOUSE_TRIED = true
        pcall(function()
            local lp = Players.LocalPlayer
            local lpMouse = lp and lp:GetMouse() or nil
            if lpMouse and type(hookmetamethod) == "function" then
                genv.__KENZI_LP_MOUSE_HOOKED = true
                local origIndex
                origIndex = hookmetamethod(game, "__index", function(self, key)
                    if (not checkcaller or not checkcaller()) and self == lpMouse then
                        local sm = genv.__KENZI_SILENT_MOUSE or silentMouse
                        local targetPos = (sm and sm.Active and sm.TargetPos) or nil
                        local targetPart = (sm and sm.Active) and sm.TargetPart or nil
                        local originPos = (sm and sm.Active) and sm.OriginPos or nil
                        if not targetPos and genv.__KENZI_AIMBOT_TARGET_POS then
                            local soruDown = false
                            pcall(function()
                                soruDown = UserInputService:IsKeyDown(Enum.KeyCode.R)
                            end)
                            if not soruDown then
                                local okG, gTbl = pcall(function()
                                    local gMod = ReplicatedStorage:FindFirstChild("Global")
                                    return (gMod and gMod:IsA("ModuleScript")) and require(gMod) or nil
                                end)
                                if okG and type(gTbl) == "table" and gTbl.mobileSoru == true then
                                    soruDown = true
                                end
                            end
                            if soruDown then
                                targetPos = genv.__KENZI_AIMBOT_TARGET_POS
                                targetPart = genv.__KENZI_AIMBOT_TARGET_PART
                                originPos = genv.__KENZI_AIMBOT_ORIGIN_POS
                            end
                        end
                        if targetPos then
                            if key == "Hit" then
                                return buildSilentAimCFrame(targetPos, originPos)
                            elseif key == "Target" then
                                return (targetPart and targetPart.Parent) and targetPart or nil
                            end
                        end
                    end
                    return origIndex(self, key)
                end)
                genv.__KENZI_LP_MOUSE_ORIG = origIndex
            end
        end)
    end

    if not genv.__KENZI_AIMASSIST_HOOKED and not genv.__KENZI_AIMASSIST_TRIED then
        genv.__KENZI_AIMASSIST_TRIED = true
        pcall(function()
            local ctrl = ReplicatedStorage:FindFirstChild("Controllers")
            local cc = ctrl and ctrl:FindFirstChild("CombatController")
            local aaMod = cc and cc:FindFirstChild("AimAssist")
            if aaMod and aaMod:IsA("ModuleScript") then
                local aa = require(aaMod)
                if type(aa) == "table" and type(aa.getTargetInfo) == "function" then
                    genv.__KENZI_AIMASSIST_HOOKED = true
                    local origGetTargetInfo = genv.__KENZI_AIMASSIST_ORIG or aa.getTargetInfo
                    genv.__KENZI_AIMASSIST_ORIG = origGetTargetInfo
                    genv.__KENZI_AIMASSIST_TBL = aa
                    aa.getTargetInfo = function(...)
                        if silentMouse.Active and silentMouse.TargetPart and silentMouse.TargetPart.Parent then
                            return {
                                Part = silentMouse.TargetPart,
                                Position = silentMouse.TargetPos or silentMouse.TargetPart.Position,
                                CFrame = silentMouse.TargetPart.CFrame,
                            }
                        end
                        return origGetTargetInfo(...)
                    end
                end
            end
        end)
    end
end

function Core.RestoreSilentAimHooks()
    local genv = getGenv()
    local sm = silentMouseState or (type(genv) == "table" and type(genv.__KENZI_SILENT_MOUSE) == "table" and genv.__KENZI_SILENT_MOUSE or nil)
    if type(sm) == "table" then
        sm.Active = false
        sm.TargetPos = nil
        sm.TargetPart = nil
        sm.OriginPos = nil
        sm.Owner = nil
    end
    silentMouseState = nil

    if type(genv) == "table" then
        if type(genv.__KENZI_AIMASSIST_TBL) == "table" and type(genv.__KENZI_AIMASSIST_ORIG) == "function" then
            pcall(function()
                genv.__KENZI_AIMASSIST_TBL.getTargetInfo = genv.__KENZI_AIMASSIST_ORIG
            end)
        end
        genv.__KENZI_AIMASSIST_HOOKED = nil
        genv.__KENZI_AIMASSIST_TRIED = nil
        genv.__KENZI_AIMASSIST_ORIG = nil
        genv.__KENZI_AIMASSIST_TBL = nil

        local bfMouseTable = getBfMouseTable()
        if bfMouseTable and type(bfMouseTable) == "table" and genv.__KENZI_BF_MOUSE_PROXY then
            local origMt = (type(genv.__KENZI_BF_MOUSE_ORIG_MT) == "table") and genv.__KENZI_BF_MOUSE_ORIG_MT or nil
            pcall(setmetatable, bfMouseTable, origMt)
            local realFields = genv.__KENZI_BF_MOUSE_REAL
            if type(realFields) == "table" then
                if realFields.Hit ~= nil then
                    rawset(bfMouseTable, "Hit", realFields.Hit)
                end
                if realFields.Target ~= nil then
                    rawset(bfMouseTable, "Target", realFields.Target)
                end
            end
        end
        genv.__KENZI_BF_MOUSE_PROXY = nil
        genv.__KENZI_BF_MOUSE_PROXY_TRIED = nil
        genv.__KENZI_BF_MOUSE_ORIG_MT = nil
        genv.__KENZI_BF_MOUSE_REAL = nil
        genv.__KENZI_MOUSE_HOOK_INSTALLED = nil
        genv.__KENZI_ENSURE_SILENT_HOOKS = nil
        genv.__KENZI_SILENT_MOUSE = nil
    end
end

do
    local initGenv = getGenv()
    if type(initGenv) == "table" then
        Core.GetSilentMouse()
        initGenv.__KENZI_ENSURE_SILENT_HOOKS = Core.EnsureSilentAimHooks
    end
end

local PVP_TAGS = { "SafeZone", "InSafeZone", "PvpDisabled", "NoPvP" }

local function hasAnyTeams()
    local now = os.clock()
    if (now - hasTeamsCacheAt) >= 5 then
        hasTeamsCacheAt = now
        local ok, list = pcall(function()
            return Teams:GetTeams()
        end)
        hasTeamsCache = ok and type(list) == "table" and #list > 0
    end
    return hasTeamsCache
end

local function readValueObjectNumber(obj)
    if not obj then
        return nil
    end
    if obj:IsA("IntValue") or obj:IsA("NumberValue") then
        return tonumber(obj.Value)
    end
    if obj:IsA("StringValue") then
        return tonumber(obj.Value)
    end
    return nil
end

function Core.ReadPlayerLevel(plr)
    if typeof(plr) ~= "Instance" then
        return nil
    end
    local data = plr:FindFirstChild("Data")
    local dataLvl = data and data:FindFirstChild("Level")
    local n = readValueObjectNumber(dataLvl)
    if n ~= nil then
        return n
    end
    local ls = plr:FindFirstChild("leaderstats")
    local lsLvl = ls and ls:FindFirstChild("Level")
    n = readValueObjectNumber(lsLvl)
    if n ~= nil then
        return n
    end
    local attr = plr:GetAttribute("Level")
    if attr ~= nil then
        return tonumber(attr)
    end
    return nil
end

local function isSafeZoneName(name)
    local ln = string.lower(name)
    return ln == "safezone" or ln == "safezones" or ln == "nopvp"
end

local function appendSafeZoneParts(container, parts, seen)
    if not container then
        return
    end
    if container:IsA("BasePart") then
        if not seen[container] then
            seen[container] = true
            table.insert(parts, container)
        end
        return
    end
    for _, desc in ipairs(container:GetDescendants()) do
        if desc:IsA("BasePart") and not seen[desc] then
            seen[desc] = true
            table.insert(parts, desc)
        end
    end
end

function Core.GetSafeZoneParts()
    if not safeZoneHooked and not Core.State.Disposed then
        safeZoneHooked = true
        local mapFolderInit = Workspace:FindFirstChild("Map")
        if mapFolderInit then
            Core.Connect(mapFolderInit.DescendantAdded, function(desc)
                if isSafeZoneName(desc.Name) then
                    safeZoneCacheAt = -30
                end
            end)
        end
        Core.Connect(Workspace.ChildAdded, function(child)
            if child.Name == "Map" then
                safeZoneCacheAt = -30
                Core.Connect(child.DescendantAdded, function(desc)
                    if isSafeZoneName(desc.Name) then
                        safeZoneCacheAt = -30
                    end
                end)
            elseif isSafeZoneName(child.Name) or child.Name == "_WorldOrigin" then
                safeZoneCacheAt = -30
            end
        end)
    end
    local now = os.clock()
    local cacheTtl = (#safeZonePartsCache > 0) and 10 or 15
    if (now - safeZoneCacheAt) >= cacheTtl then
        safeZoneCacheAt = now
        local parts = {}
        local seen = {}
        local wo = Workspace:FindFirstChild("_WorldOrigin")
        local woSz = wo and wo:FindFirstChild("SafeZones")
        if woSz then
            appendSafeZoneParts(woSz, parts, seen)
        end
        local wsSz = Workspace:FindFirstChild("SafeZones")
        if wsSz and wsSz ~= woSz then
            appendSafeZoneParts(wsSz, parts, seen)
        end
        local mapFolder = Workspace:FindFirstChild("Map")
        if mapFolder then
            for _, desc in ipairs(mapFolder:GetDescendants()) do
                if isSafeZoneName(desc.Name) then
                    appendSafeZoneParts(desc, parts, seen)
                end
            end
        end
        safeZonePartsCache = parts
    end
    return safeZonePartsCache
end

function Core.IsPointInSafeZonePart(part, pos)
    if not part or not part:IsA("BasePart") then
        return false
    end
    local rel = part.CFrame:PointToObjectSpace(pos)
    local half = part.Size * 0.5
    if part:IsA("Part") then
        if part.Shape == Enum.PartType.Ball then
            local r = math.max(half.X, half.Y, half.Z)
            return rel.Magnitude <= r
        elseif part.Shape == Enum.PartType.Cylinder then
            local r = math.max(half.Y, half.Z)
            return (rel.Y * rel.Y + rel.Z * rel.Z) <= (r * r) and math.abs(rel.X) <= (half.X + 20)
        end
    end
    local up = part.CFrame:VectorToObjectSpace(Vector3.yAxis)
    local padded = half + Vector3.new(math.abs(up.X), math.abs(up.Y), math.abs(up.Z)) * 20
    return math.abs(rel.X) <= padded.X
        and math.abs(rel.Y) <= padded.Y
        and math.abs(rel.Z) <= padded.Z
end

function Core.IsLocalPvpDisabled(localPlr)
    if not localPlr then
        return false
    end
    local pvpBtn = pvpBtnCache
    if not (pvpBtn and pvpBtn.Parent) then
        pvpBtn = nil
        local now = os.clock()
        if (now - pvpBtnSearchAt) >= 1.5 then
            pvpBtnSearchAt = now
            local ok, found = pcall(function()
                local pg = localPlr:FindFirstChildOfClass("PlayerGui")
                local mainGui = pg and pg:FindFirstChild("Main")
                return mainGui and mainGui:FindFirstChild("PvpDisabled", true) or nil
            end)
            pvpBtn = ok and found or nil
            pvpBtnCache = pvpBtn
        end
    end
    return pvpBtn ~= nil and pvpBtn:IsA("GuiObject") and pvpBtn.Visible == true
end

local function isContainerPvpBlocked(inst)
    if not inst then
        return false
    end
    local okAttr, attrs = pcall(function()
        return inst:GetAttributes()
    end)
    if okAttr and type(attrs) == "table" then
        for k, v in pairs(attrs) do
            local lk = string.lower(tostring(k))
            if lk == "pvpenabled" or lk == "pvp" then
                if v == false or (type(v) == "number" and v == 0) then
                    return true
                end
            elseif lk == "pvpdisabled" or lk == "nopvp" or lk == "safezone" or lk == "insafezone" then
                if v == true or (type(v) == "number" and v > 0) then
                    return true
                end
            end
        end
    end
    for _, child in ipairs(inst:GetChildren()) do
        local ln = string.lower(child.Name)
        if ln == "pvpdisabled" or ln == "safezone" or ln == "insafezone" or ln == "nopvp" then
            if child:IsA("BoolValue") then
                if child.Value then
                    return true
                end
            elseif child:IsA("IntValue") or child:IsA("NumberValue") then
                if (tonumber(child.Value) or 0) > 0 then
                    return true
                end
            elseif child:IsA("StringValue") then
                local sv = string.lower(child.Value)
                if sv == "true" or sv == "1" then
                    return true
                end
            else
                return true
            end
        elseif ln == "pvpenabled" or ln == "pvp" then
            if child:IsA("BoolValue") then
                if not child.Value then
                    return true
                end
            elseif child:IsA("IntValue") or child:IsA("NumberValue") then
                if (tonumber(child.Value) or 0) <= 0 then
                    return true
                end
            end
        end
    end
    return false
end

local function hasBlockedTag(inst)
    if typeof(inst) ~= "Instance" then
        return false
    end
    for i = 1, #PVP_TAGS do
        if CollectionService:HasTag(inst, PVP_TAGS[i]) then
            return true
        end
    end
    return false
end

function Core.IsInSafeZone(char, root)
    if not char then
        return false
    end
    if not root then
        root = char:FindFirstChild("HumanoidRootPart")
    end
    if char:FindFirstChildOfClass("ForceField") ~= nil then
        return true
    end
    if isContainerPvpBlocked(char) or hasBlockedTag(char) then
        return true
    end
    if root and root:IsA("BasePart") then
        local szParts = Core.GetSafeZoneParts()
        for i = 1, #szParts do
            if Core.IsPointInSafeZonePart(szParts[i], root.Position) then
                return true
            end
        end
    end
    return false
end

function Core.IsPvpBlocked(localPlr, targetPlr, char, root, opts)
    if opts then
        if opts.checkLocalUi and Core.IsLocalPvpDisabled(localPlr) then
            return true
        end
        if opts.isLocal and Core.IsLocalPvpDisabled(targetPlr or localPlr) then
            return true
        end
    end

    if char and char:FindFirstChildOfClass("ForceField") then
        if targetPlr ~= nil then
            pvpBlockCache[targetPlr] = nil
        end
        if char ~= nil then
            pvpBlockCache[char] = nil
        end
        return true
    end

    local cacheKey = targetPlr or char
    local now = os.clock()
    if cacheKey ~= nil then
        local cached = pvpBlockCache[cacheKey]
        if cached and now < cached.expiresAt and cached.char == char then
            return cached.blocked
        end
    end

    local blocked = false
    if targetPlr ~= nil then
        if targetPlr.Neutral == true then
            blocked = true
        elseif targetPlr.Team == nil and ((localPlr and localPlr.Team ~= nil) or hasAnyTeams()) then
            blocked = true
        else
            local sCached = staticPvpCache[targetPlr]
            if not sCached or now >= sCached.expiresAt then
                local sBlocked = false
                local lvl = Core.ReadPlayerLevel(targetPlr)
                if lvl ~= nil and lvl < 20 then
                    sBlocked = true
                elseif isContainerPvpBlocked(targetPlr) or hasBlockedTag(targetPlr) then
                    sBlocked = true
                else
                    local dataFolder = targetPlr:FindFirstChild("Data")
                    if dataFolder and isContainerPvpBlocked(dataFolder) then
                        sBlocked = true
                    end
                end
                sCached = {
                    blocked = sBlocked,
                    expiresAt = now + STATIC_PVP_CACHE_TTL,
                }
                staticPvpCache[targetPlr] = sCached
            end
            blocked = sCached.blocked
        end
    end

    if not blocked and char and Core.IsInSafeZone(char, root) then
        blocked = true
    end

    if cacheKey ~= nil then
        pvpBlockCache[cacheKey] = {
            blocked = blocked,
            expiresAt = now + PVP_BLOCK_CACHE_TTL,
            char = char,
        }
    end

    return blocked
end

function Core.RestoreAutoRotate()
    local hum = overriddenAutoRotateHum
    overriddenAutoRotateHum = nil
    if hum and hum.Parent and hum:IsA("Humanoid") then
        hum.AutoRotate = true
    end
end

function Core.FaceTargetSafe(char, lRoot, aimPos, alpha)
    if not char or not lRoot or not lRoot:IsA("BasePart") or not aimPos then
        Core.RestoreAutoRotate()
        return false
    end
    if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
        Core.RestoreAutoRotate()
        return false
    end
    local cam = Workspace.CurrentCamera
    if cam and (cam.CFrame.Position - cam.Focus.Position).Magnitude < 1.5 then
        Core.RestoreAutoRotate()
        return false
    end
    local flatTarget = Vector3.new(aimPos.X, lRoot.Position.Y, aimPos.Z)
    if (flatTarget - lRoot.Position).Magnitude <= 1.5 then
        Core.RestoreAutoRotate()
        return false
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health > 0 then
        if overriddenAutoRotateHum and overriddenAutoRotateHum ~= hum then
            Core.RestoreAutoRotate()
        end
        if hum.AutoRotate then
            hum.AutoRotate = false
            overriddenAutoRotateHum = hum
        end
    end
    local targetCF = CFrame.lookAt(lRoot.Position, flatTarget)
    lRoot.CFrame = lRoot.CFrame:Lerp(targetCF, alpha or 0.45)
    return true
end

local function jsonEncode(tbl)
    if json and type(json.encodePretty) == "function" then
        return json.encodePretty(tbl)
    end
    return HttpService:JSONEncode(tbl)
end

local function jsonDecode(raw)
    if json and type(json.decodeSafe) == "function" then
        local ok, decoded, err = json.decodeSafe(raw)
        if not ok then
            error(err or "Invalid JSON")
        end
        return decoded
    end
    return HttpService:JSONDecode(raw)
end

function Core.BackupFile(path)
    if type(isfile) == "function" and type(readfile) == "function" and type(writefile) == "function" then
        if isfile(path) then
            local okRead, content = pcall(readfile, path)
            if okRead and type(content) == "string" and #content > 0 then
                pcall(writefile, path .. ".bak", content)
                return true
            end
        end
    end
    return false
end

function Core.SafeReadJson(path, fallback)
    Core.EnsureFolder()
    if type(isfile) == "function" and type(readfile) == "function" and isfile(path) then
        local okRead, raw = pcall(readfile, path)
        if okRead and type(raw) == "string" and #raw > 0 then
            local okDec, decoded = pcall(jsonDecode, raw)
            if okDec and type(decoded) == "table" then
                return true, decoded
            else
                Core.LogError("Core.SafeReadJson:" .. path, tostring(decoded or "Invalid JSON"))
            end
        elseif not okRead then
            Core.LogError("Core.SafeReadJson:" .. path, tostring(raw))
        end
    end
    return false, fallback
end

function Core.SafeWriteJson(path, tbl)
    Core.EnsureFolder()
    if type(writefile) ~= "function" then
        return false
    end
    local okEnc, encoded = pcall(jsonEncode, tbl)
    if not okEnc or type(encoded) ~= "string" then
        Core.LogError("Core.SafeWriteJson:" .. path, tostring(encoded))
        return false
    end
    Core.BackupFile(path)
    local okWrite, writeErr = pcall(writefile, path, encoded)
    if not okWrite then
        Core.LogError("Core.SafeWriteJson:" .. path, tostring(writeErr))
        return false
    end
    return true
end

function Core.LoadConfig()
    local cfg = deepCopy(Core.DefaultConfig)
    local ok, decoded = Core.SafeReadJson(Core.ConfigPath, nil)
    if ok and type(decoded) == "table" then
        for k, v in pairs(decoded) do
            if cfg[k] ~= nil then
                cfg[k] = v
            end
        end
        -- Migrate older config versions safely
        if type(decoded.ConfigVersion) ~= "number" or decoded.ConfigVersion < Core.ConfigVersion then
            cfg.ConfigVersion = Core.ConfigVersion
        end
    end

    Core.State.Config = cfg
    return cfg
end

function Core.SaveConfig()
    Core.State.Config.ConfigVersion = Core.ConfigVersion
    return Core.SafeWriteJson(Core.ConfigPath, Core.State.Config)
end

function Core.ResetConfig()
    Core.State.Config = deepCopy(Core.DefaultConfig)
    return Core.SaveConfig()
end

function Core.CountOwnedAlive()
    local alive = 0
    for _, inst in ipairs(Core.State.OwnedInstances) do
        if typeof(inst) == "Instance" and inst.Parent ~= nil then
            alive += 1
        end
    end
    return alive
end

function Core.Cleanup(waitForAnimation)
    if Core.State.Disposed then
        return
    end
    Core.State.Disposed = true

    -- 1. Cancel tracked tasks
    for _, thread in ipairs(Core.State.Tasks) do
        pcall(function()
            if type(task.cancel) == "function" then
                task.cancel(thread)
            end
        end)
    end
    Core.State.Tasks = {}

    -- 2. Disconnect tracked connections
    for _, conn in ipairs(Core.State.Connections) do
        pcall(function()
            if conn and conn.Disconnect then
                conn:Disconnect()
            end
        end)
    end
    Core.State.Connections = {}

    -- 3. Run registered cleanup callbacks
    for _, fn in ipairs(Core.State.CleanupCallbacks) do
        pcall(fn)
    end
    Core.State.CleanupCallbacks = {}

    -- 4. Destroy UI Library (KenZi UI / Window)
    if Core.State.Window and type(Core.State.Window.Destroy) == "function" then
        pcall(function()
            Core.State.Window:Destroy()
        end)
    end
    if Core.State.WindUI then
        if type(Core.State.WindUI.Unload) == "function" then
            pcall(function() Core.State.WindUI:Unload() end)
        elseif type(Core.State.WindUI.Destroy) == "function" then
            pcall(function() Core.State.WindUI:Destroy() end)
        end
    end
    if Core.State.Library and Core.State.Library ~= Core.State.WindUI then
        if type(Core.State.Library.Destroy) == "function" then
            pcall(function() Core.State.Library:Destroy() end)
        end
    end
    Core.State.Window = nil
    Core.State.WindUI = nil
    Core.State.Library = nil

    -- 5. Bounded wait for WindUI close animation, then fallback destroy ONLY owned instances
    if waitForAnimation ~= false then
        local maxSteps = 16 -- max 0.8s
        for _ = 1, maxSteps do
            if Core.CountOwnedAlive() == 0 then
                break
            end
            task.wait(0.05)
        end
    end

    for _, inst in ipairs(Core.State.OwnedInstances) do
        pcall(function()
            if typeof(inst) == "Instance" and inst.Parent ~= nil then
                inst:Destroy()
            end
        end)
    end
    Core.State.OwnedInstances = {}
    Core.State.Initialized = false
    table.clear(pvpBlockCache)
    table.clear(staticPvpCache)
    safeZonePartsCache = {}
    safeZoneCacheAt = -30
    safeZoneHooked = false
    Core.RestoreAutoRotate()
    Core.RestoreSilentAimHooks()

    local genv = getGenv()
    if type(genv) == "table" then
        local kenziKeys = {
            "__KENZI_ENSURE_SILENT_HOOKS",
            "__KENZI_SILENT_MOUSE",
            "__KENZI_APPLY_CUSTOM_COMBO",
            "__KENZI_IS_MOBILE",
            "__KENZI_TRIGGER_COMBO",
            "__KENZI_COMBO_RUNNING",
            "__KENZI_AIMBOT_ACTIVE",
            "__KENZI_AIMBOT_GET_LOCK",
            "__KENZI_CUSTOM_STEP_DELAYS",
            "__KENZI_CUSTOM_BLOCK_META",
            "__KENZI_AIM_STATE",
            "__KENZI_INDEX_HANDLER",
            "__KENZI_MOBILE_INPUT_LOCKED",
            "__KENZI_MOBILE_ACTIONS",
            "__KENZI_MOBILE_UI_HOOKED",
            "__KENZI_BF_MOUSE_ORIG_MT",
            "__KENZI_BF_MOUSE_REAL",
            "__KENZI_BF_MOUSE_PROXY",
            "__KENZI_BF_MOUSE_PROXY_TRIED",
            "__KENZI_MOUSE_HOOK_INSTALLED",
            "__KENZI_AIMASSIST_HOOKED",
            "__KENZI_AIMASSIST_TRIED",
            "__KENZI_AIMASSIST_ORIG",
            "__KENZI_AIMASSIST_TBL",
        }
        for _, k in ipairs(kenziKeys) do
            genv[k] = nil
        end
    end
end


-- ============================================================
--  KENZI PRESET COMBOS - macro co san di kem theo KenZi
-- ============================================================
local function kenziBlock(weapon, skill, delay, opts)
	opts = opts or {}
	return {
		Enabled = true,
		Mode = opts.mode or "CHẠM",
		Hold = opts.hold or 0.5,
		Weapon = weapon,
		Skill = skill,
		Jumps = opts.jumps or 0,
		Backup = opts.backup or "Không Có",
		Delay = delay,
		soruAim = opts.soruAim ~= false,
		raceV3 = opts.raceV3 ~= false,
		m1 = opts.m1 == true,
	}
end

Core.KenZiPresets = {
	{
		Id = "flame",
		Name = "Flame (Nhanh & Chuẩn)",
		Category = "Melee",
		Desc = "Combo Flame tốc độ chuẩn: Melee Z → X → C + M1, trễ 0.05-0.07s. Không tụt skill, farm nhanh.",
		Blocks = {
			kenziBlock("Melee", "Z", 0.06, { m1 = true }),
			kenziBlock("Melee", "X", 0.06, { m1 = true }),
			kenziBlock("Melee", "C", 0.07, { m1 = true }),
			kenziBlock("Melee", "M1", 0.05),
		},
	},
	{
		Id = "flamev2",
		Name = "Flame V2 (Siêu Tốc)",
		Category = "Melee",
		Desc = "Flame V2 siêu tốc: Z → X → C → Z → X kèm M1 tự động, trễ 0.03-0.04s. Đánh nhanh nhất.",
		Blocks = {
			kenziBlock("Melee", "Z", 0.04, { m1 = true }),
			kenziBlock("Melee", "X", 0.04, { m1 = true }),
			kenziBlock("Melee", "C", 0.04, { m1 = true }),
			kenziBlock("Melee", "Z", 0.03, { m1 = true }),
			kenziBlock("Melee", "X", 0.03, { m1 = true }),
			kenziBlock("Melee", "M1", 0.04),
		},
	},
	{
		Id = "kabucha",
		Name = "Kabucha",
		Category = "Melee",
		Desc = "Combo Kabucha: Z → X → C → V + M1, trễ 0.07-0.08s ổn định, hợp đánh trúng mục tiêu.",
		Blocks = {
			kenziBlock("Melee", "Z", 0.07, { m1 = true }),
			kenziBlock("Melee", "X", 0.07),
			kenziBlock("Melee", "C", 0.08),
			kenziBlock("Melee", "V", 0.07),
			kenziBlock("Melee", "M1", 0.05),
		},
	},
	{
		Id = "cdk",
		Name = "CDK (Combo Đấu Trường)",
		Category = "Melee",
		Desc = "CDK full chain: Z → X → C → V → F + M1, trễ 0.08-0.10s. Chậm hơn nhưng ăn hết combo.",
		Blocks = {
			kenziBlock("Melee", "Z", 0.09),
			kenziBlock("Melee", "X", 0.09),
			kenziBlock("Melee", "C", 0.10),
			kenziBlock("Melee", "V", 0.09),
			kenziBlock("Melee", "F", 0.08),
			kenziBlock("Melee", "M1", 0.06),
		},
	},
	{
		Id = "godhuman",
		Name = "God Human",
		Category = "Melee",
		Desc = "God Human: Z → X → C → V kèm SORU + Race V3 + M1. Bật/tắt nhanh, hợp PvP.",
		Blocks = {
			kenziBlock("Melee", "Z", 0.08),
			kenziBlock("Melee", "X", 0.08),
			kenziBlock("Melee", "C", 0.09),
			kenziBlock("SORU", "Z", 0.05),
			kenziBlock("V3", "Z", 0.05),
			kenziBlock("Melee", "V", 0.08),
			kenziBlock("Melee", "M1", 0.05),
		},
	},
	{
		Id = "fruit",
		Name = "Fruit Full (Trái Cây)",
		Category = "Fruit",
		Desc = "Combo trái cây: Fruit Z → X → C + M1, trễ 0.10s cho chiêu dài.",
		Blocks = {
			kenziBlock("Fruit", "Z", 0.10, { m1 = true }),
			kenziBlock("Fruit", "X", 0.10),
			kenziBlock("Fruit", "C", 0.10),
			kenziBlock("Fruit", "M1", 0.06),
		},
	},
	{
		Id = "sword",
		Name = "Sword Rush",
		Category = "Sword",
		Desc = "Combo kiếm: Sword Z → X + M1, trễ 0.09s, hợp đánh bộc máu.",
		Blocks = {
			kenziBlock("Sword", "Z", 0.09, { m1 = true }),
			kenziBlock("Sword", "X", 0.09),
			kenziBlock("Sword", "M1", 0.05),
		},
	},
	{
		Id = "gun",
		Name = "Gun Spam",
		Category = "Gun",
		Desc = "Combo súng: Gun Z → M1 liên tục, trễ 0.04-0.08s.",
		Blocks = {
			kenziBlock("Gun", "Z", 0.08, { m1 = true }),
			kenziBlock("Gun", "M1", 0.04),
			kenziBlock("Gun", "Z", 0.08, { m1 = true }),
			kenziBlock("Gun", "M1", 0.04),
		},
	},
	{
		Id = "m1spam",
		Name = "M1 Spam (Auto Click)",
		Category = "Melee",
		Desc = "Spam M1 liên tục, trễ 0.04s. Phù hợp khi chỉ cần đánh thường nhanh.",
		Blocks = {
			kenziBlock("Melee", "M1", 0.04),
			kenziBlock("Melee", "M1", 0.04),
			kenziBlock("Melee", "M1", 0.04),
			kenziBlock("Melee", "M1", 0.04),
			kenziBlock("Melee", "M1", 0.04),
		},
	},
	{
		Id = "mixed",
		Name = "KenZi Mix (Đổi Vũ Khí)",
		Category = "Mixed",
		Desc = "Combo tổng hợp: Melee Z → Fruit Z → Sword X → Gun Z + M1.",
		Blocks = {
			kenziBlock("Melee", "Z", 0.06),
			kenziBlock("Fruit", "Z", 0.08),
			kenziBlock("Sword", "X", 0.08),
			kenziBlock("Gun", "Z", 0.07),
			kenziBlock("Melee", "M1", 0.05),
		},
	},
}

function Core.GetKenZiPreset(idOrName)
	for _, preset in ipairs(Core.KenZiPresets or {}) do
		if preset.Id == idOrName or preset.Name == idOrName then
			return preset
		end
	end
	return nil
end

function Core.BuildKenZiPresetPayload(preset)
	if type(preset) ~= "table" then
		return "", {}, nil
	end
	local tokens, delays, metas = {}, {}, {}
	local function push(token, delay, meta)
		table.insert(tokens, token)
		table.insert(delays, delay)
		table.insert(metas, meta)
	end
	for _, b in ipairs(preset.Blocks or {}) do
		if b.Enabled ~= false then
			local weapon = tostring(b.Weapon or "Melee")
			local skill = tostring(b.Skill or "Z")
			local token
			if weapon == "SORU" then
				token = "SORU"
			elseif weapon == "V3" then
				token = "V3"
			elseif b.Mode == "HOLD" and skill ~= "M1" then
				token = string.format("%s:%s:%.1f", weapon, skill, math.max(0.1, tonumber(b.Hold) or 0.5))
			else
				token = string.format("%s:%s", weapon, skill)
			end
			local delay = tonumber(b.Delay) or 0.08
			push(token, delay, {
				Type = "SkillBlock",
				Weapon = weapon,
				Skill = skill,
				Mode = b.Mode,
				Hold = b.Hold,
				Jumps = tonumber(b.Jumps) or 0,
				Backup = b.Backup or "Không Có",
				Delay = delay,
				soruAim = b.soruAim == true,
				raceV3 = b.raceV3 == true,
				m1 = b.m1 == true,
			})
		end
	end
	local meta = {
		SlotIndex = 0,
		SlotName = tostring(preset.Name or "KenZi Preset"),
		ExtraActions = {
			SoruAim = true,
			RaceV3 = true,
			BlockM1 = true,
		},
		Steps = metas,
		Delays = delays,
		Backup = metas,
		Jumps = metas,
	}
	return table.concat(tokens, ", "), delays, meta
end

return Core

]=]

MODULES["FluentUI"] = [=[
--[[
    KENZI - FluentUI.lua
    Pure-Luau Windows 11 Fluent UI Library (không phụ thuộc link ngoài, siêu nhẹ, tối ưu PC & Mobile).
    Thiết kế theo phong cách Fluent: nền tối xám than (#202024), card bo góc (#2B2B31),
    vạch chỉ báo xanh dương (#00B7FF) ở tab đang chọn, nút cửa sổ — □ ×, hỗ trợ Responsive Mobile + nút nổi.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local FluentUI = {}
FluentUI.__index = FluentUI

local THEME = {
	WindowBg = Color3.fromRGB(32, 32, 36),
	TopbarBg = Color3.fromRGB(32, 32, 36),
	SidebarBg = Color3.fromRGB(32, 32, 36),
	TabActiveBg = Color3.fromRGB(48, 48, 54),
	TabHoverBg = Color3.fromRGB(42, 42, 48),
	CardBg = Color3.fromRGB(45, 45, 51),
	CardHoverBg = Color3.fromRGB(53, 53, 60),
	InputBg = Color3.fromRGB(26, 26, 30),
	Border = Color3.fromRGB(62, 62, 70),
	Accent = Color3.fromRGB(0, 183, 255),
	AccentDark = Color3.fromRGB(0, 120, 180),
	Text = Color3.fromRGB(244, 244, 246),
	Muted = Color3.fromRGB(165, 168, 176),
	ToggleOff = Color3.fromRGB(72, 74, 82),
	Knob = Color3.fromRGB(255, 255, 255),
	Danger = Color3.fromRGB(239, 68, 68),
}

local TWEEN_FAST = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function getSafeGuiParent()
	if type(gethui) == "function" then
		local ok, res = pcall(gethui)
		if ok and typeof(res) == "Instance" then
			return res
		end
	end
	local okCg, cg = pcall(function()
		return game:GetService("CoreGui")
	end)
	if okCg and typeof(cg) == "Instance" then
		return cg
	end
	local lp = Players.LocalPlayer
	return lp and lp:FindFirstChildOfClass("PlayerGui")
end

local function make(className, props, parent)
	local inst = Instance.new(className)
	if props then
		for k, v in pairs(props) do
			inst[k] = v
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function corner(parent, r)
	return make("UICorner", { CornerRadius = UDim.new(0, r or 6) }, parent)
end

local function stroke(parent, color, trans, thick)
	return make("UIStroke", {
		Color = color or THEME.Border,
		Transparency = trans or 0.25,
		Thickness = thick or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

function FluentUI:CreateWindow(opts)
	opts = opts or {}
	local isMobile = (opts.Platform == "Mobile")
		or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)

	local screenGui = make("ScreenGui", {
		Name = opts.Name or "KenZiFluentUI",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = opts.DisplayOrder or 50,
	}, getSafeGuiParent())

	local cam = Workspace.CurrentCamera
	local vp = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
	local narrowScreen = vp.X < 740 or isMobile

	local defaultW = narrowScreen and math.clamp(vp.X - 24, 320, 620) or (opts.Width or 740)
	local defaultH = narrowScreen and math.clamp(vp.Y - 70, 290, 440) or (opts.Height or 490)

	local window = setmetatable({
		ScreenGui = screenGui,
		Tabs = {},
		TabOrder = {},
		ActiveTab = nil,
		Minimized = false,
		Maximized = false,
		Destroyed = false,
		IsMobile = narrowScreen,
		DrawerOpen = false,
		Connections = {},
		ToggleKey = opts.ToggleKey or Enum.KeyCode.RightShift,
		OnUnload = opts.OnUnload,
		OnMobileCombo = opts.OnMobileCombo,
	}, FluentUI)

	local main = make("Frame", {
		Name = "MainWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(defaultW, defaultH),
		BackgroundColor3 = THEME.WindowBg,
		BackgroundTransparency = 0.02,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, screenGui)
	window.Main = main
	corner(main, 10)
	stroke(main, THEME.Border, 0.25, 1)
	make("UIGradient", {
		Rotation = 35,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(36, 36, 42)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(30, 30, 34)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(26, 26, 30)),
		}),
	}, main)

	-- Topbar (38px)
	local topbar = make("Frame", {
		Name = "Topbar",
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundColor3 = THEME.TopbarBg,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, main)

	-- Mobile Menu Toggle (3 gạch ngang bằng Frame để không bị lỗi font ô vuông trên Mobile)
	local menuBtn = make("TextButton", {
		Name = "MenuBtn",
		Position = UDim2.fromOffset(8, 5),
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = THEME.CardBg,
		BackgroundTransparency = 0.3,
		AutoButtonColor = false,
		Text = "",
		Visible = narrowScreen,
	}, topbar)
	corner(menuBtn, 6)
	for barIdx = 0, 2 do
		local bar = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 8 + barIdx * 5),
			Size = UDim2.fromOffset(14, 2),
			BackgroundColor3 = THEME.Text,
			BorderSizePixel = 0,
		}, menuBtn)
		corner(bar, 1)
	end

	local titleX = narrowScreen and 42 or 14
	make("TextLabel", {
		Name = "Title",
		Position = UDim2.fromOffset(titleX, 0),
		Size = UDim2.new(1, -(titleX + 116), 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = string.format("%s   <font color='#9CA3AF' size='11'>%s</font>", tostring(opts.Title or "KENZI"), tostring(opts.Subtitle or "Blox Fruits")),
		RichText = true,
		TextColor3 = THEME.Text,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, topbar)

	-- Window Controls: Crisp Lucide Icons (Minimize, Maximize, Close)
	local function makeWinBtn(iconId, offsetRight, hoverColor, iconSize, onClick)
		local btn = make("TextButton", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -offsetRight, 0.5, 0),
			Size = UDim2.fromOffset(32, 26),
			BackgroundColor3 = hoverColor or THEME.CardBg,
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
		}, topbar)
		corner(btn, 6)
		local img = make("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(iconSize or 14, iconSize or 14),
			BackgroundTransparency = 1,
			Image = iconId,
			ImageColor3 = THEME.Text,
			ScaleType = Enum.ScaleType.Fit,
		}, btn)
		btn.MouseEnter:Connect(function()
			btn.BackgroundTransparency = 0.15
			img.ImageColor3 = Color3.new(1, 1, 1)
		end)
		btn.MouseLeave:Connect(function()
			btn.BackgroundTransparency = 1
			img.ImageColor3 = THEME.Text
		end)
		btn.MouseButton1Click:Connect(onClick)
		return btn
	end

	makeWinBtn("rbxassetid://10747384394", 8, THEME.Danger, 13, function()
		if type(window.OnUnload) == "function" then
			pcall(window.OnUnload)
		else
			window:Destroy()
		end
	end)

	makeWinBtn("rbxassetid://10734965702", 42, THEME.TabHoverBg, 13, function()
		window.Maximized = not window.Maximized
		if window.Maximized then
			window._restoreSize = main.Size
			window._restorePos = main.Position
			main.Position = UDim2.fromScale(0.5, 0.5)
			main.Size = UDim2.new(1, -24, 1, -48)
		else
			main.Size = window._restoreSize or UDim2.fromOffset(defaultW, defaultH)
			main.Position = window._restorePos or UDim2.fromScale(0.5, 0.5)
		end
	end)

	makeWinBtn("rbxassetid://10734896206", 76, THEME.TabHoverBg, 13, function()
		window:Toggle()
	end)

	-- Body
	local body = make("Frame", {
		Name = "Body",
		Position = UDim2.fromOffset(0, 38),
		Size = UDim2.new(1, 0, 1, -38),
		BackgroundTransparency = 1,
	}, main)
	window.Body = body

	local sidebarW = narrowScreen and 154 or 172
	local sidebar = make("ScrollingFrame", {
		Name = "Sidebar",
		Position = UDim2.fromOffset(6, 4),
		Size = UDim2.new(0, sidebarW, 1, -10),
		BackgroundColor3 = THEME.SidebarBg,
		BackgroundTransparency = narrowScreen and 0.04 or 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = THEME.Border,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = not narrowScreen,
		ZIndex = 10,
	}, body)
	window.Sidebar = sidebar
	if narrowScreen then
		corner(sidebar, 8)
		stroke(sidebar, THEME.Border, 0.2, 1)
	end
	make("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, sidebar)
	make("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4) }, sidebar)

	local drawerShade = make("TextButton", {
		Name = "DrawerShade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		AutoButtonColor = false,
		Text = "",
		Visible = false,
		ZIndex = 9,
	}, body)
	drawerShade.MouseButton1Click:Connect(function()
		window:SetDrawer(false)
	end)

	function window:SetDrawer(open)
		if not self.IsMobile then
			return
		end
		self.DrawerOpen = (open == true)
		sidebar.Visible = self.DrawerOpen
		drawerShade.Visible = self.DrawerOpen
	end

	menuBtn.MouseButton1Click:Connect(function()
		window:SetDrawer(not window.DrawerOpen)
	end)

	local contentX = narrowScreen and 10 or (sidebarW + 14)
	local content = make("Frame", {
		Name = "Content",
		Position = UDim2.fromOffset(contentX, 2),
		Size = UDim2.new(1, -(contentX + 10), 1, -8),
		BackgroundTransparency = 1,
	}, body)
	window.Content = content

	-- Bottom-Right Resize Handle (Kéo to/nhỏ giao diện trên PC & Mobile)
	local resizeGrip = make("TextButton", {
		Name = "ResizeGrip",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -3, 1, -3),
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 20,
	}, main)
	make("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundTransparency = 1,
		Image = "rbxassetid://10734898355",
		ImageColor3 = THEME.Muted,
		ImageTransparency = 0.35,
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 21,
	}, resizeGrip)

	local resizing, resizeTouch, resizeStart, startSize = false, nil, nil, nil
	resizeGrip.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			resizing = true
			resizeTouch = input
			resizeStart = input.Position
			startSize = main.AbsoluteSize
			window.Maximized = false
		end
	end)
	table.insert(window.Connections, UserInputService.InputChanged:Connect(function(input)
		if resizing and (input.UserInputType == Enum.UserInputType.MouseMovement or (input.UserInputType == Enum.UserInputType.Touch and input == resizeTouch)) then
			local delta = input.Position - resizeStart
			local curCam = Workspace.CurrentCamera
			local curVp = (curCam and curCam.ViewportSize) or Vector2.new(1280, 720)
			local maxW = math.max(360, curVp.X - 16)
			local maxH = math.max(300, curVp.Y - 32)
			local nw = math.clamp(startSize.X + delta.X, 320, maxW)
			local nh = math.clamp(startSize.Y + delta.Y, 280, maxH)
			main.Size = UDim2.fromOffset(nw, nh)
		end
	end))
	table.insert(window.Connections, UserInputService.InputEnded:Connect(function(input)
		if resizing and (input.UserInputType == Enum.UserInputType.MouseButton1 or input == resizeTouch) then
			resizing = false
		end
	end))

	-- Dragging Topbar (PC + Mobile Touch)
	local dragging = false
	local dragInput, dragStart, startPos
	table.insert(window.Connections, topbar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragInput = input
			dragStart = input.Position
			startPos = main.Position
		end
	end))
	table.insert(window.Connections, UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or (input.UserInputType == Enum.UserInputType.Touch and input == dragInput)) then
			local delta = input.Position - dragStart
			main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end
	end))
	table.insert(window.Connections, UserInputService.InputEnded:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input == dragInput) then
			dragging = false
		end
	end))

	-- Responsive Viewport Watcher
	if cam then
		table.insert(window.Connections, cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			local v = cam.ViewportSize
			local isNowMobile = (v.X < 740) or isMobile
			if isNowMobile ~= window.IsMobile then
				window.IsMobile = isNowMobile
				menuBtn.Visible = isNowMobile
				sidebar.Visible = not isNowMobile
				drawerShade.Visible = false
				local cx = isNowMobile and 10 or (sidebarW + 14)
				content.Position = UDim2.fromOffset(cx, 2)
				content.Size = UDim2.new(1, -(cx + 10), 1, -8)
			end
			if not window.Maximized then
				local nw = isNowMobile and math.clamp(v.X - 24, 320, 620) or math.min(opts.Width or 740, v.X - 32)
				local nh = isNowMobile and math.clamp(v.Y - 70, 290, 440) or math.min(opts.Height or 490, v.Y - 48)
				main.Size = UDim2.fromOffset(nw, nh)
			end
		end))
	end

	-- Toggle Keybind (RightShift / LeftControl)
	table.insert(window.Connections, UserInputService.InputBegan:Connect(function(input, processed)
		if processed or UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == window.ToggleKey or input.KeyCode == Enum.KeyCode.RightShift then
			window:Toggle()
		end
	end))

	-- Mobile Floating Buttons (MENU + COMBO tách rời độc lập, kéo thả riêng + chống double-tap)
	if narrowScreen then
		local lastComboTap = 0
		local function makeFloatingFab(btnName, defaultPos, btnSize, text, bgColor, onTap)
			local btn = make("TextButton", {
				Name = btnName,
				Position = defaultPos,
				Size = btnSize,
				BackgroundColor3 = bgColor,
				BackgroundTransparency = 0.08,
				AutoButtonColor = false,
				Font = Enum.Font.GothamBold,
				Text = text,
				TextColor3 = Color3.new(1, 1, 1),
				TextSize = 11.5,
				ZIndex = 31,
			}, screenGui)
			corner(btn, 10)
			stroke(btn, THEME.Accent, 0.2, 1.2)

			local fabDrag, fabTouch, fabStart, fabOrigin, fabMoved = false, nil, nil, nil, false
			btn.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					fabDrag = true
					fabTouch = input
					fabStart = input.Position
					fabOrigin = btn.Position
					fabMoved = false
				end
			end)
			table.insert(window.Connections, UserInputService.InputChanged:Connect(function(input)
				if fabDrag and (input.UserInputType == Enum.UserInputType.MouseMovement or (input.UserInputType == Enum.UserInputType.Touch and input == fabTouch)) then
					local delta = input.Position - fabStart
					if delta.Magnitude > 8 then
						fabMoved = true
						local cam = workspace.CurrentCamera
						local vp = cam and cam.ViewportSize or Vector2.new(800, 450)
						local absPos = Vector2.new(
							fabOrigin.X.Scale * vp.X + fabOrigin.X.Offset + delta.X,
							fabOrigin.Y.Scale * vp.Y + fabOrigin.Y.Offset + delta.Y
						)
						local clampedX = math.clamp(absPos.X, 6, math.max(6, vp.X - btnSize.X.Offset - 6))
						local clampedY = math.clamp(absPos.Y, 6, math.max(6, vp.Y - btnSize.Y.Offset - 6))
						btn.Position = UDim2.fromOffset(clampedX, clampedY)
					end
				end
			end))
			table.insert(window.Connections, UserInputService.InputEnded:Connect(function(input)
				if fabDrag and (input.UserInputType == Enum.UserInputType.MouseButton1 or input == fabTouch) then
					fabDrag = false
					if not fabMoved then
						onTap()
					end
				end
			end))
			return btn
		end

		makeFloatingFab("MobileMenuBtn", UDim2.new(0, 14, 0, 74), UDim2.fromOffset(58, 34), "MENU", THEME.WindowBg, function()
			window:Toggle()
		end)
		makeFloatingFab("MobileComboBtn", UDim2.new(1, -180, 1, -135), UDim2.fromOffset(68, 42), "COMBO", THEME.AccentDark, function()
			local now = os.clock()
			if (now - lastComboTap) < 0.35 then
				return
			end
			lastComboTap = now
			if type(window.OnMobileCombo) == "function" then
				pcall(window.OnMobileCombo)
			elseif type(getgenv) == "function" and type(getgenv().__KENZI_TRIGGER_COMBO) == "function" then
				pcall(getgenv().__KENZI_TRIGGER_COMBO)
			end
		end)
	end

	-- Notification Layer (Bottom Right)
	local notifHolder = make("Frame", {
		Name = "Notifications",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -14, 1, -14),
		Size = UDim2.fromOffset(narrowScreen and 260 or 310, 400),
		BackgroundTransparency = 1,
		ZIndex = 40,
	}, screenGui)
	make("UIListLayout", {
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, notifHolder)
	window.NotifHolder = notifHolder

	return window
end

function FluentUI:Toggle()
	if self.Destroyed then
		return
	end
	self.Main.Visible = not self.Main.Visible
end

function FluentUI:Notify(spec)
	if self.Destroyed then
		return
	end
	local title = tostring((type(spec) == "table" and spec.Title) or "KenZi")
	local content = tostring((type(spec) == "table" and (spec.Content or spec.Desc)) or "")
	local duration = tonumber(type(spec) == "table" and spec.Duration) or 3.5

	local card = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = THEME.WindowBg,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		ZIndex = 41,
	}, self.NotifHolder)
	corner(card, 8)
	stroke(card, THEME.Accent, 0.35, 1)
	make("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, card)
	make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, card)

	make("TextLabel", {
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = title,
		TextColor3 = THEME.Accent,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, card)

	make("TextLabel", {
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = content,
		TextColor3 = THEME.Text,
		TextSize = 11.5,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, card)

	task.delay(duration, function()
		if card and card.Parent then
			pcall(function() card:Destroy() end)
		end
	end)
end

function FluentUI:AddTab(title, icon)
	local tabBtnHeight = self.IsMobile and 38 or 34
	local tabBtn = make("TextButton", {
		Name = "TabBtn_" .. tostring(title),
		Size = UDim2.new(1, 0, 0, tabBtnHeight),
		BackgroundColor3 = THEME.TabActiveBg,
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 11,
	}, self.Sidebar)
	corner(tabBtn, 6)

	local indicator = make("Frame", {
		Name = "Indicator",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(3, 16),
		BackgroundColor3 = THEME.Accent,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 12,
	}, tabBtn)
	corner(indicator, 4)

	local iconStr = tostring(icon or "•")
	local isImageIcon = iconStr:sub(1, 13) == "rbxassetid://"
	local iconLbl
	if isImageIcon then
		iconLbl = make("ImageLabel", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 12, 0.5, 0),
			Size = UDim2.fromOffset(16, 16),
			BackgroundTransparency = 1,
			Image = iconStr,
			ImageColor3 = THEME.Muted,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = 12,
		}, tabBtn)
	else
		iconLbl = make("TextLabel", {
			Position = UDim2.fromOffset(12, 0),
			Size = UDim2.fromOffset(18, tabBtnHeight),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = iconStr,
			TextColor3 = THEME.Muted,
			TextSize = 13,
			ZIndex = 12,
		}, tabBtn)
	end

	local titleLbl = make("TextLabel", {
		Position = UDim2.fromOffset(34, 0),
		Size = UDim2.new(1, -40, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = tostring(title or "Tab"),
		TextColor3 = THEME.Muted,
		TextSize = 12.5,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 12,
	}, tabBtn)

	local page = make("ScrollingFrame", {
		Name = "Page_" .. tostring(title),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = THEME.Border,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, self.Content)
	make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, page)
	make("UIPadding", { PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 10) }, page)

	-- Big Fluent Header Title inside Page
	make("TextLabel", {
		LayoutOrder = 0,
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = tostring(title or "Tab"),
		TextColor3 = THEME.Text,
		TextSize = 21,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, page)

	local tab = {
		Window = self,
		Title = title,
		Button = tabBtn,
		Indicator = indicator,
		IconLabel = iconLbl,
		TitleLabel = titleLbl,
		Page = page,
		OrderCounter = 0,
	}

	function tab:_nextOrder()
		self.OrderCounter += 1
		return self.OrderCounter
	end

	function tab:GetContainer()
		if self._dynamicHolder and self._dynamicHolder.Parent then
			return self._dynamicHolder
		end
		local holder = make("Frame", {
			Name = "KenZiDynamicHolder",
			LayoutOrder = 99999,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
		}, self.Page)
		make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, holder)
		self._dynamicHolder = holder
		return holder
	end

	function tab:ClearDynamicCards()
		local holder = self:GetContainer()
		for _, child in ipairs(holder:GetChildren()) do
			if typeof(child) == "Instance" and child:GetAttribute("KenZiDynamic") == true then
				pcall(function() child:Destroy() end)
			end
		end
	end

	function tab:AddSection(secTitle)
		local hdr = make("TextLabel", {
			LayoutOrder = self:_nextOrder(),
			Size = UDim2.new(1, 0, 0, 24),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = tostring(secTitle or ""),
			TextColor3 = THEME.Text,
			TextSize = 13.5,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, self.Page)
		return hdr
	end

	function tab:AddParagraph(pTitle, pDesc)
		local card = make("Frame", {
			LayoutOrder = self:_nextOrder(),
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = THEME.CardBg,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
		}, self.Page)
		corner(card, 6)
		stroke(card, THEME.Border, 0.45, 1)
		make("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, card)
		make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, card)

		local tLbl = make("TextLabel", {
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamSemibold,
			Text = tostring(pTitle or ""),
			TextColor3 = THEME.Text,
			TextSize = 12.5,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, card)

		local dLbl = make("TextLabel", {
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(pDesc or ""),
			TextColor3 = THEME.Muted,
			TextSize = 11,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Visible = (#tostring(pDesc or "") > 0),
		}, card)

		local lastT, lastD = tLbl.Text, dLbl.Text
		local obj = {}
		function obj:Update(newT, newD)
			local nt = tostring(newT or "")
			local nd = tostring(newD or "")
			if nt ~= lastT then
				lastT = nt
				tLbl.Text = nt
			end
			if nd ~= lastD then
				lastD = nd
				dLbl.Text = nd
				dLbl.Visible = (#nd > 0)
			end
		end
		function obj:Set(newT, newD)
			self:Update(newT, newD)
		end
		return obj
	end

	function tab:AddButton(bTitle, bDesc, callback)
		local hasDesc = (#tostring(bDesc or "") > 0)
		local rowH = self.Window.IsMobile and (hasDesc and 52 or 42) or (hasDesc and 48 or 38)
		local card = make("TextButton", {
			LayoutOrder = self:_nextOrder(),
			Size = UDim2.new(1, 0, 0, rowH),
			BackgroundColor3 = THEME.CardBg,
			BackgroundTransparency = 0,
			AutoButtonColor = false,
			Text = "",
		}, self.Page)
		corner(card, 6)
		stroke(card, THEME.Border, 0.45, 1)

		make("TextLabel", {
			Position = UDim2.fromOffset(12, hasDesc and 6 or 0),
			Size = UDim2.new(1, -38, 0, hasDesc and 18 or rowH),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(bTitle or "Button"),
			TextColor3 = THEME.Text,
			TextSize = 12.5,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, card)

		if hasDesc then
			make("TextLabel", {
				Position = UDim2.fromOffset(12, 24),
				Size = UDim2.new(1, -38, 0, 16),
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				Text = tostring(bDesc),
				TextColor3 = THEME.Muted,
				TextSize = 10.5,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, card)
		end

		-- Signature Fluent '>' chevron
		make("TextLabel", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(14, 18),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = ">",
			TextColor3 = THEME.Muted,
			TextSize = 13,
		}, card)

		card.MouseEnter:Connect(function() card.BackgroundColor3 = THEME.CardHoverBg end)
		card.MouseLeave:Connect(function() card.BackgroundColor3 = THEME.CardBg end)
		card.MouseButton1Click:Connect(function()
			if type(callback) == "function" then
				callback()
			end
		end)
		return card
	end

	function tab:AddToggle(tTitle, tDesc, defaultVal, callback)
		local hasDesc = (#tostring(tDesc or "") > 0)
		local rowH = self.Window.IsMobile and (hasDesc and 52 or 42) or (hasDesc and 48 or 38)
		local state = defaultVal == true

		local card = make("TextButton", {
			LayoutOrder = self:_nextOrder(),
			Size = UDim2.new(1, 0, 0, rowH),
			BackgroundColor3 = THEME.CardBg,
			BackgroundTransparency = 0,
			AutoButtonColor = false,
			Text = "",
		}, self.Page)
		corner(card, 6)
		stroke(card, THEME.Border, 0.45, 1)

		make("TextLabel", {
			Position = UDim2.fromOffset(12, hasDesc and 6 or 0),
			Size = UDim2.new(1, -68, 0, hasDesc and 18 or rowH),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(tTitle or "Toggle"),
			TextColor3 = THEME.Text,
			TextSize = 12.5,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, card)

		if hasDesc then
			make("TextLabel", {
				Position = UDim2.fromOffset(12, 24),
				Size = UDim2.new(1, -68, 0, 16),
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				Text = tostring(tDesc),
				TextColor3 = THEME.Muted,
				TextSize = 10.5,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, card)
		end

		local track = make("Frame", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(40, 20),
			BackgroundColor3 = state and THEME.Accent or THEME.ToggleOff,
			BorderSizePixel = 0,
		}, card)
		corner(track, 12)

		local knob = make("Frame", {
			Position = UDim2.fromOffset(state and 22 or 3, 3),
			Size = UDim2.fromOffset(14, 14),
			BackgroundColor3 = THEME.Knob,
			BorderSizePixel = 0,
		}, track)
		corner(knob, 10)

		local function paint()
			TweenService:Create(track, TWEEN_FAST, { BackgroundColor3 = state and THEME.Accent or THEME.ToggleOff }):Play()
			TweenService:Create(knob, TWEEN_FAST, { Position = UDim2.fromOffset(state and 22 or 3, 3) }):Play()
		end

		local obj = {}
		function obj:Set(val, silent)
			state = (val == true)
			paint()
			if not silent and type(callback) == "function" then
				callback(state)
			end
		end
		function obj:Get()
			return state
		end

		card.MouseButton1Click:Connect(function()
			obj:Set(not state, false)
		end)
		return obj
	end

	function tab:AddSlider(sTitle, sDesc, minVal, maxVal, defaultVal, stepVal, callback)
		minVal = tonumber(minVal) or 0
		maxVal = tonumber(maxVal) or 100
		stepVal = tonumber(stepVal) or 1
		local value = math.clamp(tonumber(defaultVal) or minVal, minVal, maxVal)
		local hasDesc = (#tostring(sDesc or "") > 0)
		local rowH = self.Window.IsMobile and (hasDesc and 66 or 54) or (hasDesc and 60 or 48)

		local card = make("Frame", {
			LayoutOrder = self:_nextOrder(),
			Size = UDim2.new(1, 0, 0, rowH),
			BackgroundColor3 = THEME.CardBg,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
		}, self.Page)
		corner(card, 6)
		stroke(card, THEME.Border, 0.45, 1)

		make("TextLabel", {
			Position = UDim2.fromOffset(12, 6),
			Size = UDim2.new(1, -80, 0, 18),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(sTitle or "Slider"),
			TextColor3 = THEME.Text,
			TextSize = 12.5,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, card)

		local valLbl = make("TextLabel", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 6),
			Size = UDim2.fromOffset(60, 18),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = tostring(value),
			TextColor3 = THEME.Accent,
			TextSize = 12,
			TextXAlignment = Enum.TextXAlignment.Right,
		}, card)

		if hasDesc then
			make("TextLabel", {
				Position = UDim2.fromOffset(12, 23),
				Size = UDim2.new(1, -24, 0, 14),
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				Text = tostring(sDesc),
				TextColor3 = THEME.Muted,
				TextSize = 10.5,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, card)
		end

		local bar = make("TextButton", {
			Position = UDim2.new(0, 12, 1, -18),
			Size = UDim2.new(1, -24, 0, 8),
			BackgroundColor3 = THEME.InputBg,
			AutoButtonColor = false,
			Text = "",
		}, card)
		corner(bar, 6)

		local initRatio = (value - minVal) / math.max(maxVal - minVal, 1e-6)
		local fill = make("Frame", {
			Size = UDim2.fromScale(math.clamp(initRatio, 0, 1), 1),
			BackgroundColor3 = THEME.Accent,
			BorderSizePixel = 0,
		}, bar)
		corner(fill, 6)

		local function snap(raw)
			local stepped = math.floor((raw - minVal) / stepVal + 0.5) * stepVal + minVal
			local rounded = math.floor(stepped * 1000 + 0.5) / 1000
			return math.clamp(rounded, minVal, maxVal)
		end

		local obj = {}
		function obj:Set(v, silent)
			value = snap(tonumber(v) or minVal)
			local r = (value - minVal) / math.max(maxVal - minVal, 1e-6)
			fill.Size = UDim2.fromScale(math.clamp(r, 0, 1), 1)
			valLbl.Text = tostring(value)
			if not silent and type(callback) == "function" then
				callback(value)
			end
		end
		function obj:Get()
			return value
		end

		local draggingBar = false
		local dragTouch = nil
		local function updateFromX(x)
			local ratio = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
			obj:Set(minVal + (maxVal - minVal) * ratio, false)
		end

		bar.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				draggingBar = true
				dragTouch = input
				updateFromX(input.Position.X)
			end
		end)
		table.insert(self.Window.Connections, UserInputService.InputChanged:Connect(function(input)
			if draggingBar and (input.UserInputType == Enum.UserInputType.MouseMovement or (input.UserInputType == Enum.UserInputType.Touch and input == dragTouch)) then
				updateFromX(input.Position.X)
			end
		end))
		table.insert(self.Window.Connections, UserInputService.InputEnded:Connect(function(input)
			if draggingBar and (input.UserInputType == Enum.UserInputType.MouseButton1 or input == dragTouch) then
				draggingBar = false
			end
		end))

		return obj
	end

	function tab:AddDropdown(dTitle, dDesc, values, defaultVal, callback)
		local items = values or {}
		local selected = defaultVal or items[1] or ""
		local opened = false
		local hasDesc = (#tostring(dDesc or "") > 0)
		local hdrH = self.Window.IsMobile and (hasDesc and 52 or 42) or (hasDesc and 48 or 38)

		local holder = make("Frame", {
			LayoutOrder = self:_nextOrder(),
			Size = UDim2.new(1, 0, 0, hdrH),
			BackgroundColor3 = THEME.CardBg,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			ClipsDescendants = true,
		}, self.Page)
		corner(holder, 6)
		stroke(holder, THEME.Border, 0.45, 1)

		local hdrBtn = make("TextButton", {
			Size = UDim2.new(1, 0, 0, hdrH),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
		}, holder)

		make("TextLabel", {
			Position = UDim2.fromOffset(12, hasDesc and 6 or 0),
			Size = UDim2.new(0.55, -12, 0, hasDesc and 18 or hdrH),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(dTitle or "Dropdown"),
			TextColor3 = THEME.Text,
			TextSize = 12.5,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, hdrBtn)

		if hasDesc then
			make("TextLabel", {
				Position = UDim2.fromOffset(12, 24),
				Size = UDim2.new(0.55, -12, 0, 16),
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				Text = tostring(dDesc),
				TextColor3 = THEME.Muted,
				TextSize = 10.5,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, hdrBtn)
		end

		local selBadge = make("TextLabel", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.new(0.42, -12, 0, 26),
			BackgroundColor3 = THEME.InputBg,
			Font = Enum.Font.GothamMedium,
			Text = tostring(selected) .. "  ▾",
			TextColor3 = THEME.Text,
			TextSize = 11.5,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, hdrBtn)
		corner(selBadge, 5)
		stroke(selBadge, THEME.Border, 0.35, 1)

		local listScroll = make("ScrollingFrame", {
			Position = UDim2.fromOffset(8, hdrH + 2),
			Size = UDim2.new(1, -16, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 2,
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.new(),
		}, holder)
		make("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, listScroll)

		local obj = {}
		local function rebuildOptions()
			for _, c in ipairs(listScroll:GetChildren()) do
				if c:IsA("TextButton") then
					c:Destroy()
				end
			end
			for i, item in ipairs(items) do
				local itemStr = tostring(item)
				local opt = make("TextButton", {
					LayoutOrder = i,
					Size = UDim2.new(1, 0, 0, 28),
					BackgroundColor3 = (itemStr == tostring(selected)) and THEME.TabActiveBg or THEME.InputBg,
					AutoButtonColor = false,
					Font = Enum.Font.Gotham,
					Text = "  " .. itemStr,
					TextColor3 = (itemStr == tostring(selected)) and THEME.Accent or THEME.Text,
					TextSize = 11.5,
					TextXAlignment = Enum.TextXAlignment.Left,
				}, listScroll)
				corner(opt, 5)
				opt.MouseButton1Click:Connect(function()
					opened = false
					holder.Size = UDim2.new(1, 0, 0, hdrH)
					obj:Set(item, false)
				end)
			end
			local listH = math.min(#items * 31, 155)
			listScroll.Size = UDim2.new(1, -16, 0, listH)
			if opened then
				holder.Size = UDim2.new(1, 0, 0, hdrH + listH + 8)
			end
		end

		function obj:Set(val, silent)
			selected = val
			selBadge.Text = tostring(selected or "") .. "  ▾"
			rebuildOptions()
			if not silent and type(callback) == "function" then
				callback(selected)
			end
		end
		function obj:Refresh(newValues, keepCurrent)
			items = newValues or {}
			if not keepCurrent and #items > 0 then
				selected = items[1]
				selBadge.Text = tostring(selected) .. "  ▾"
			end
			rebuildOptions()
		end
		function obj:Get()
			return selected
		end

		rebuildOptions()
		hdrBtn.MouseButton1Click:Connect(function()
			opened = not opened
			local listH = math.min(#items * 31, 155)
			holder.Size = UDim2.new(1, 0, 0, opened and (hdrH + listH + 8) or hdrH)
		end)
		return obj
	end

	function tab:AddInput(iTitle, iDesc, placeholder, defaultVal, callback)
		local hasDesc = (#tostring(iDesc or "") > 0)
		local rowH = self.Window.IsMobile and (hasDesc and 54 or 44) or (hasDesc and 50 or 40)
		local card = make("Frame", {
			LayoutOrder = self:_nextOrder(),
			Size = UDim2.new(1, 0, 0, rowH),
			BackgroundColor3 = THEME.CardBg,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
		}, self.Page)
		corner(card, 6)
		stroke(card, THEME.Border, 0.45, 1)

		make("TextLabel", {
			Position = UDim2.fromOffset(12, hasDesc and 6 or 0),
			Size = UDim2.new(0.45, -12, 0, hasDesc and 18 or rowH),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(iTitle or "Input"),
			TextColor3 = THEME.Text,
			TextSize = 12.5,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, card)

		if hasDesc then
			make("TextLabel", {
				Position = UDim2.fromOffset(12, 24),
				Size = UDim2.new(0.45, -12, 0, 16),
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				Text = tostring(iDesc),
				TextColor3 = THEME.Muted,
				TextSize = 10.5,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, card)
		end

		local box = make("TextBox", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.new(0.52, -10, 0, 28),
			BackgroundColor3 = THEME.InputBg,
			ClearTextOnFocus = false,
			Font = Enum.Font.Gotham,
			PlaceholderText = tostring(placeholder or ""),
			PlaceholderColor3 = THEME.Muted,
			Text = tostring(defaultVal or ""),
			TextColor3 = THEME.Text,
			TextSize = 11.5,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, card)
		corner(box, 5)
		stroke(box, THEME.Border, 0.35, 1)
		make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, box)

		local silentGuard = false
		box.FocusLost:Connect(function()
			if silentGuard then
				return
			end
			if type(callback) == "function" then
				callback(box.Text)
			end
		end)

		local obj = {}
		function obj:Set(val, silent)
			silentGuard = (silent == true)
			box.Text = tostring(val or "")
			silentGuard = false
			if not silent and type(callback) == "function" then
				callback(box.Text)
			end
		end
		function obj:Get()
			return box.Text
		end
		return obj
	end

	function tab:AddKeybind(kTitle, kDesc, defaultKey, callback)
		local curKey = tostring(defaultKey or "Insert")
		local listening = false
		local hasDesc = (#tostring(kDesc or "") > 0)
		local rowH = self.Window.IsMobile and (hasDesc and 52 or 42) or (hasDesc and 48 or 38)

		local card = make("Frame", {
			LayoutOrder = self:_nextOrder(),
			Size = UDim2.new(1, 0, 0, rowH),
			BackgroundColor3 = THEME.CardBg,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
		}, self.Page)
		corner(card, 6)
		stroke(card, THEME.Border, 0.45, 1)

		make("TextLabel", {
			Position = UDim2.fromOffset(12, hasDesc and 6 or 0),
			Size = UDim2.new(1, -106, 0, hasDesc and 18 or rowH),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(kTitle or "Keybind"),
			TextColor3 = THEME.Text,
			TextSize = 12.5,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, card)

		if hasDesc then
			make("TextLabel", {
				Position = UDim2.fromOffset(12, 24),
				Size = UDim2.new(1, -106, 0, 16),
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				Text = tostring(kDesc),
				TextColor3 = THEME.Muted,
				TextSize = 10.5,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, card)
		end

		local isMobWin = (self.Window and self.Window.IsMobile == true)
		local keyBtn = make("TextButton", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(84, 26),
			BackgroundColor3 = THEME.InputBg,
			AutoButtonColor = false,
			Active = not isMobWin,
			Font = Enum.Font.GothamBold,
			Text = isMobWin and "Chỉ PC" or curKey,
			TextColor3 = isMobWin and THEME.Muted or THEME.Accent,
			TextSize = 11.5,
		}, card)
		corner(keyBtn, 5)
		stroke(keyBtn, THEME.Border, 0.35, 1)

		local onChangedCbs = {}
		local RESERVED_COMBO_KEYS = {
			One = true, Two = true, Three = true, Four = true,
			Z = true, X = true, C = true, V = true, F = true,
			R = true, T = true, J = true, Space = true,
		}
		local listenSeq = 0

		keyBtn.MouseButton1Click:Connect(function()
			if isMobWin then
				return
			end
			if listening then
				listening = false
				keyBtn.Text = curKey
				return
			end
			listening = true
			listenSeq += 1
			local mySeq = listenSeq
			keyBtn.Text = "..."
			task.delay(5, function()
				if listening and listenSeq == mySeq and not self.Window.Destroyed then
					listening = false
					keyBtn.Text = curKey
				end
			end)
		end)

		if not isMobWin then
			table.insert(self.Window.Connections, UserInputService.InputBegan:Connect(function(input, processed)
				if processed or UserInputService:GetFocusedTextBox() then
					return
				end
				if input.UserInputType ~= Enum.UserInputType.Keyboard then
					return
				end
				local genv = type(getgenv) == "function" and getgenv() or nil
				local keyName = input.KeyCode.Name
				if listening then
					-- Không nhận phím kỹ năng/slot hoặc phím do AutoCombo đang bấm
					if (genv and genv.__KENZI_COMBO_RUNNING) or RESERVED_COMBO_KEYS[keyName] then
						return
					end
					listening = false
					curKey = (input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Escape) and "None" or keyName
					keyBtn.Text = curKey
					for _, fn in ipairs(onChangedCbs) do
						pcall(fn, curKey)
					end
				elseif curKey ~= "None" and keyName == curKey then
					if genv and genv.__KENZI_COMBO_RUNNING and RESERVED_COMBO_KEYS[keyName] then
						return
					end
					if type(callback) == "function" then
						callback(curKey)
					end
				end
			end))
		end

		return {
			Set = function(_, k)
				curKey = tostring(k or "None")
				keyBtn.Text = isMobWin and "Chỉ PC" or curKey
			end,
			OnChanged = function(_, fn)
				if type(fn) == "function" then
					table.insert(onChangedCbs, fn)
				end
			end,
		}
	end

	tabBtn.MouseButton1Click:Connect(function()
		self:SelectTab(tab)
	end)

	self.Tabs[title] = tab
	table.insert(self.TabOrder, tab)
	if not self.ActiveTab then
		self:SelectTab(tab)
	end
	return tab
end

function FluentUI:SelectTab(tab)
	if type(tab) == "string" then
		tab = self.Tabs[tab]
	end
	if not tab then
		return
	end
	self.ActiveTab = tab
	for _, t in ipairs(self.TabOrder) do
		local active = (t == tab)
		t.Page.Visible = active
		t.Indicator.Visible = active
		t.Button.BackgroundTransparency = active and 0.15 or 1
		t.TitleLabel.TextColor3 = active and THEME.Text or THEME.Muted
		if t.IconLabel:IsA("ImageLabel") then
			t.IconLabel.ImageColor3 = active and THEME.Accent or THEME.Muted
		else
			t.IconLabel.TextColor3 = active and THEME.Accent or THEME.Muted
		end
	end
	if self.IsMobile then
		self:SetDrawer(false)
	end
end

function FluentUI:Destroy()
	if self.Destroyed then
		return
	end
	self.Destroyed = true
	for _, conn in ipairs(self.Connections) do
		pcall(function() conn:Disconnect() end)
	end
	table.clear(self.Connections)
	if self.ScreenGui and self.ScreenGui.Parent then
		pcall(function() self.ScreenGui:Destroy() end)
	end
end

return FluentUI

]=]

MODULES["Components"] = [=[
--[[
    KENZI AUTO COMBO - Components.lua (Fluent UI Adapter)
    Trách nhiệm: Cầu nối thống nhất chuyển toàn bộ control của Marci-PvP / KenZi sang FluentUI.
]]

local Components = {}

local function resolveTab(tabOrProxy)
	if type(tabOrProxy) == "table" and tabOrProxy._container then
		return tabOrProxy._container
	end
	return tabOrProxy
end

function Components.Notify(Library, Core, title, content, duration, _icon)
	if not Library or type(Library.Notify) ~= "function" then
		return
	end
	Core.SafeCall("Components.Notify", function()
		Library:Notify({
			Title = tostring(title or "KenZi"),
			Content = tostring(content or ""),
			Duration = tonumber(duration) or 4,
		})
	end)
end

function Components.Section(tabOrProxy, Core, title)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Section", function()
		return target:AddSection(tostring(title or "Mục"))
	end)
	return ok and obj or nil
end

function Components.Divider(_tabOrProxy, _Core, _title)
	return nil
end

function Components.Label(tabOrProxy, Core, text)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Label", function()
		return target:AddParagraph(tostring(text or ""), "")
	end)
	return ok and obj or nil
end

function Components.Paragraph(tabOrProxy, Core, title, desc)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Paragraph", function()
		return target:AddParagraph(tostring(title or ""), tostring(desc or ""))
	end)
	return ok and obj or nil
end

function Components.UpdateParagraph(paragraphObj, Core, title, desc)
	if not paragraphObj then
		return
	end
	Core.SafeCall("Components.UpdateParagraph", function()
		if type(paragraphObj.Update) == "function" then
			paragraphObj:Update(tostring(title or ""), tostring(desc or ""))
		elseif type(paragraphObj.Set) == "function" then
			paragraphObj:Set(tostring(title or ""), tostring(desc or ""))
		end
	end)
end

function Components.DualButtons(tabOrProxy, Core, leftSpec, rightSpec)
	local leftBtn = leftSpec and Components.Button(
		tabOrProxy,
		Core,
		tostring(leftSpec.Text or leftSpec.Title or "Trái"),
		tostring(leftSpec.Desc or ""),
		leftSpec.Callback
	) or nil
	local rightBtn = rightSpec and Components.Button(
		tabOrProxy,
		Core,
		tostring(rightSpec.Text or rightSpec.Title or "Phải"),
		tostring(rightSpec.Desc or ""),
		rightSpec.Callback
	) or nil
	return { Left = leftBtn, Right = rightBtn }
end

function Components.Button(tabOrProxy, Core, title, desc, callback)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Button", function()
		return target:AddButton(tostring(title or "Nút bấm"), tostring(desc or ""), function()
			if type(callback) == "function" then
				Core.SafeCall("Button:" .. tostring(title), callback)
			end
		end)
	end)
	return ok and obj or nil
end

function Components.Toggle(tabOrProxy, Core, title, desc, defaultValue, callback)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Toggle", function()
		return target:AddToggle(tostring(title or "Bật/Tắt"), tostring(desc or ""), defaultValue == true, function(val)
			if type(callback) == "function" then
				Core.SafeCall("Toggle:" .. tostring(title), callback, val)
			end
		end)
	end)
	return ok and obj or nil
end

function Components.Dropdown(tabOrProxy, Core, title, desc, values, defaultValue, callback)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Dropdown", function()
		return target:AddDropdown(tostring(title or "Danh sách"), tostring(desc or ""), values or {}, defaultValue, function(val)
			if type(callback) == "function" then
				Core.SafeCall("Dropdown:" .. tostring(title), callback, val)
			end
		end)
	end)
	return ok and obj or nil
end

function Components.Slider(tabOrProxy, Core, title, desc, minVal, maxVal, defaultVal, step, callback)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Slider", function()
		return target:AddSlider(
			tostring(title or "Thanh trượt"),
			tostring(desc or ""),
			minVal or 0,
			maxVal or 100,
			defaultVal or minVal or 0,
			step or 1,
			function(val)
				if type(callback) == "function" then
					Core.SafeCall("Slider:" .. tostring(title), callback, val)
				end
			end
		)
	end)
	return ok and obj or nil
end

function Components.Input(tabOrProxy, Core, title, desc, placeholder, defaultVal, callback)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Input", function()
		return target:AddInput(
			tostring(title or "Ô nhập"),
			tostring(desc or ""),
			tostring(placeholder or ""),
			tostring(defaultVal or ""),
			function(val)
				if type(callback) == "function" then
					Core.SafeCall("Input:" .. tostring(title), callback, val)
				end
			end
		)
	end)
	return ok and obj or nil
end

function Components.Keybind(tabOrProxy, Core, title, desc, defaultKey, callback)
	local target = resolveTab(tabOrProxy)
	local ok, obj = Core.SafeCall("Components.Keybind", function()
		return target:AddKeybind(tostring(title or "Phím tắt"), tostring(desc or ""), tostring(defaultKey or "Insert"), function(key)
			if type(callback) == "function" then
				Core.SafeCall("Keybind:" .. tostring(title), callback, key)
			end
		end)
	end)
	return ok and obj or nil
end

return Components

]=]

MODULES["ComboShare"] = [=[
--[[
    KENZI - ComboShare.lua
    Trách nhiệm: Mã hóa & giải mã cấu hình Slot Combo thành mã chia sẻ ngắn gọn (KENZI1-...)
    sử dụng Binary Encoding + CRC16-CCITT + Base64URL (Offline, không cần server, không loadstring).
]]

local ComboShare = {}

ComboShare.PREFIX = "KENZI1-"
ComboShare.FORMAT_VERSION = 1
ComboShare.MAX_CODE_LEN = 2048
ComboShare.MAX_BLOCKS = 32
ComboShare.MAX_NAME_BYTES = 64

local B64URL_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local B64URL_MAP = {}
for i = 1, #B64URL_ALPHABET do
    B64URL_MAP[string.byte(B64URL_ALPHABET, i)] = i - 1
end

local WEAPON_LIST = { "Melee", "Fruit", "Sword", "Gun" }
local SKILL_LIST = { "M1", "Z", "X", "C", "V", "F" }
local BACKUP_LIST = {
    "Không Có",
    "Melee:Z",
    "Melee:X",
    "Melee:C",
    "Fruit:Z",
    "Fruit:X",
    "Sword:Z",
    "Sword:X",
    "Gun:Z",
    "Gun:X",
}

local function indexOf(list, val)
    for idx, item in ipairs(list) do
        if item == val then
            return idx - 1
        end
    end
    return 0
end

local function crc16(bytes, len)
    local crc = 0xFFFF
    for i = 1, len do
        crc = bit32.bxor(crc, bit32.lshift(bytes[i], 8))
        for _ = 1, 8 do
            if bit32.band(crc, 0x8000) ~= 0 then
                crc = bit32.band(bit32.bxor(bit32.lshift(crc, 1), 0x1021), 0xFFFF)
            else
                crc = bit32.band(bit32.lshift(crc, 1), 0xFFFF)
            end
        end
    end
    return crc
end

local function base64UrlEncode(bytes)
    local out = {}
    local n = #bytes
    local i = 1
    while i <= n do
        local b1 = bytes[i]
        local b2 = bytes[i + 1]
        local b3 = bytes[i + 2]
        local v = bit32.lshift(b1, 16) + bit32.lshift(b2 or 0, 8) + (b3 or 0)

        local c1 = bit32.band(bit32.rshift(v, 18), 63) + 1
        local c2 = bit32.band(bit32.rshift(v, 12), 63) + 1
        table.insert(out, string.sub(B64URL_ALPHABET, c1, c1))
        table.insert(out, string.sub(B64URL_ALPHABET, c2, c2))

        if b2 ~= nil then
            local c3 = bit32.band(bit32.rshift(v, 6), 63) + 1
            table.insert(out, string.sub(B64URL_ALPHABET, c3, c3))
        end
        if b3 ~= nil then
            local c4 = bit32.band(v, 63) + 1
            table.insert(out, string.sub(B64URL_ALPHABET, c4, c4))
        end
        i += 3
    end
    return table.concat(out)
end

local function base64UrlDecode(str)
    if type(str) ~= "string" or #str < 2 then
        return false, "Mã quá ngắn"
    end
    local rem = #str % 4
    if rem == 1 then
        return false, "Độ dài mã không hợp lệ"
    end
    local out = {}
    local len = #str
    local i = 1
    while i <= len do
        local v1 = B64URL_MAP[string.byte(str, i)]
        local v2 = B64URL_MAP[string.byte(str, i + 1)]
        if v1 == nil or v2 == nil then
            return false, "Mã chứa ký tự không hợp lệ"
        end
        local b3ch = (i + 2 <= len) and string.byte(str, i + 2) or nil
        local b4ch = (i + 3 <= len) and string.byte(str, i + 3) or nil
        local v3 = b3ch and B64URL_MAP[b3ch] or nil
        local v4 = b4ch and B64URL_MAP[b4ch] or nil
        if (b3ch and v3 == nil) or (b4ch and v4 == nil) then
            return false, "Mã chứa ký tự không hợp lệ"
        end

        local v = bit32.lshift(v1, 18)
            + bit32.lshift(v2, 12)
            + (v3 and bit32.lshift(v3, 6) or 0)
            + (v4 or 0)

        table.insert(out, bit32.band(bit32.rshift(v, 16), 0xFF))
        if v3 ~= nil then
            table.insert(out, bit32.band(bit32.rshift(v, 8), 0xFF))
        end
        if v4 ~= nil then
            table.insert(out, bit32.band(v, 0xFF))
        end
        i += 4
    end
    return true, out
end

local function trimUtf8Bytes(str, maxBytes)
    local s = tostring(str or "")
    if #s <= maxBytes then
        return s
    end
    local cut = string.sub(s, 1, maxBytes)
    -- Tránh cắt giữa ký tự UTF-8 đa byte
    while #cut > 0 do
        local lastByte = string.byte(cut, #cut)
        if lastByte < 0x80 or lastByte >= 0xC0 then
            break
        end
        cut = string.sub(cut, 1, #cut - 1)
    end
    if #cut > 0 and string.byte(cut, #cut) >= 0xC0 then
        cut = string.sub(cut, 1, #cut - 1)
    end
    return cut
end

function ComboShare.Encode(slot)
    if type(slot) ~= "table" then
        return false, "Dữ liệu combo không hợp lệ"
    end
    local blocks = type(slot.Blocks) == "table" and slot.Blocks or {}
    if #blocks == 0 then
        return false, "Slot hiện tại chưa có khối chiêu nào để chia sẻ"
    end
    if #blocks > ComboShare.MAX_BLOCKS then
        return false, string.format("Vượt quá giới hạn tối đa %d khối chiêu", ComboShare.MAX_BLOCKS)
    end

    local bytes = {}
    table.insert(bytes, ComboShare.FORMAT_VERSION)

    -- Master toggle theo slot đã bỏ: cờ trên từng khối là giá trị hiệu lực,
    -- nên mã share luôn mang mask bật hết để client cũ không chặn thêm lần nữa.
    local extraMask = 7
    table.insert(bytes, extraMask)

    local cleanName = trimUtf8Bytes(slot.Name or "Shared Combo", ComboShare.MAX_NAME_BYTES)
    table.insert(bytes, #cleanName)
    for i = 1, #cleanName do
        table.insert(bytes, string.byte(cleanName, i))
    end

    table.insert(bytes, #blocks)
    for _, blk in ipairs(blocks) do
        local b = type(blk) == "table" and blk or {}
        local enabledBit = (b.Enabled ~= false) and 1 or 0
        local modeBit = (b.Mode == "HOLD") and 1 or 0
        local weaponIdx = indexOf(WEAPON_LIST, b.Weapon)
        local skillIdx = indexOf(SKILL_LIST, b.Skill)
        local byte1 = bit32.lshift(enabledBit, 7)
            + bit32.lshift(modeBit, 6)
            + bit32.lshift(bit32.band(weaponIdx, 3), 4)
            + bit32.band(skillIdx, 15)

        local jumps = math.clamp(math.floor((tonumber(b.Jumps) or 0) + 0.5), 0, 3)
        local backupIdx = indexOf(BACKUP_LIST, b.Backup)
        local soruBit = (b.soruAim == true or b.SoruAim == true) and 1 or 0
        local v3Bit = (b.raceV3 == true or b.RaceV3 == true) and 1 or 0
        local byte2 = bit32.lshift(jumps, 6)
            + bit32.lshift(bit32.band(backupIdx, 15), 2)
            + bit32.lshift(soruBit, 1)
            + v3Bit

        local m1Bit = (b.m1 == true or b.M1 == true) and 1 or 0
        local holdTenths = math.clamp(math.floor((tonumber(b.Hold) or 0.5) * 10 + 0.5), 1, 40)
        local byte3 = bit32.lshift(m1Bit, 7) + bit32.band(holdTenths, 127)

        local delayVal = math.clamp(tonumber(b.Delay) or 0.08, 0.02, 4.00)
        local delayEncoded = (delayVal <= 2.00)
            and math.clamp(math.floor(delayVal * 100 + 0.5), 2, 200)
            or (200 + math.clamp(math.floor((delayVal - 2.00) * 20 + 0.5), 1, 40))

        table.insert(bytes, byte1)
        table.insert(bytes, byte2)
        table.insert(bytes, byte3)
        table.insert(bytes, delayEncoded)
    end

    local sum = crc16(bytes, #bytes)
    table.insert(bytes, bit32.band(bit32.rshift(sum, 8), 0xFF))
    table.insert(bytes, bit32.band(sum, 0xFF))

    local code = ComboShare.PREFIX .. base64UrlEncode(bytes)
    if #code > ComboShare.MAX_CODE_LEN then
        return false, "Mã chia sẻ vượt quá độ dài cho phép"
    end
    return true, code
end

function ComboShare.Decode(rawInput)
    if type(rawInput) ~= "string" then
        return false, "Mã chia sẻ không hợp lệ"
    end
    local trimmed = (rawInput:gsub("%s+", ""))
    if #trimmed == 0 then
        return false, "Chưa nhập mã chia sẻ"
    end
    if #trimmed > ComboShare.MAX_CODE_LEN then
        return false, string.format("Mã quá dài (tối đa %d ký tự)", ComboShare.MAX_CODE_LEN)
    end
    if string.sub(trimmed, 1, #ComboShare.PREFIX) ~= ComboShare.PREFIX then
        return false, "Mã phải bắt đầu bằng " .. ComboShare.PREFIX
    end

    local payloadStr = string.sub(trimmed, #ComboShare.PREFIX + 1)
    local okB64, bytesOrErr = base64UrlDecode(payloadStr)
    if not okB64 then
        return false, bytesOrErr
    end
    local bytes = bytesOrErr
    if #bytes < 7 then
        return false, "Mã bị thiếu dữ liệu"
    end

    local payloadLen = #bytes - 2
    local expectedCrc = bit32.lshift(bytes[payloadLen + 1], 8) + bytes[payloadLen + 2]
    local actualCrc = crc16(bytes, payloadLen)
    if expectedCrc ~= actualCrc then
        return false, "Checksum không khớp (mã sai hoặc đã bị sửa)"
    end

    local pos = 1
    local version = bytes[pos]
    pos += 1
    if version ~= ComboShare.FORMAT_VERSION then
        return false, "Phiên bản mã không được hỗ trợ"
    end

    local extraMask = bytes[pos]
    pos += 1
    local nameLen = bytes[pos]
    pos += 1
    if nameLen > ComboShare.MAX_NAME_BYTES or (pos + nameLen) > payloadLen then
        return false, "Tên combo trong mã không hợp lệ"
    end

    local nameChars = {}
    for i = 1, nameLen do
        table.insert(nameChars, string.char(bytes[pos + i - 1]))
    end
    pos += nameLen

    local blockCount = bytes[pos]
    pos += 1
    if blockCount == 0 or blockCount > ComboShare.MAX_BLOCKS then
        return false, "Số lượng khối chiêu không hợp lệ"
    end
    if (pos + blockCount * 4 - 1) ~= payloadLen then
        return false, "Dữ liệu khối chiêu bị thiếu hoặc dư byte"
    end

    local blocks = {}
    for _ = 1, blockCount do
        local byte1 = bytes[pos]
        local byte2 = bytes[pos + 1]
        local byte3 = bytes[pos + 2]
        local byte4 = bytes[pos + 3]
        pos += 4

        local enabled = bit32.band(bit32.rshift(byte1, 7), 1) == 1
        local mode = (bit32.band(bit32.rshift(byte1, 6), 1) == 1) and "HOLD" or "CHẠM"
        local weaponIdx = bit32.band(bit32.rshift(byte1, 4), 3) + 1
        local skillIdx = bit32.band(byte1, 15) + 1

        local jumps = bit32.band(bit32.rshift(byte2, 6), 3)
        local backupIdx = bit32.band(bit32.rshift(byte2, 2), 15) + 1
        local soruAim = bit32.band(bit32.rshift(byte2, 1), 1) == 1
        local raceV3 = bit32.band(byte2, 1) == 1

        local m1 = bit32.band(bit32.rshift(byte3, 7), 1) == 1
        local holdSec = math.clamp(bit32.band(byte3, 127) / 10, 0.1, 4.0)
        local delaySec = (byte4 <= 200)
            and math.clamp(byte4 / 100, 0.02, 2.00)
            or math.clamp(2.00 + (byte4 - 200) / 20, 2.05, 4.00)

        table.insert(blocks, {
            Enabled = enabled,
            Mode = mode,
            Hold = holdSec,
            Weapon = WEAPON_LIST[weaponIdx] or "Melee",
            Skill = SKILL_LIST[skillIdx] or "Z",
            Jumps = jumps,
            Backup = BACKUP_LIST[backupIdx] or "Không Có",
            Delay = delaySec,
            soruAim = soruAim,
            raceV3 = raceV3,
            m1 = m1,
        })
    end

    local decodedSlot = {
        Name = (#nameChars > 0) and table.concat(nameChars) or "Shared Combo",
        ExtraActions = {
            SoruAim = bit32.band(extraMask, 1) ~= 0,
            RaceV3 = bit32.band(extraMask, 2) ~= 0,
            BlockM1 = bit32.band(extraMask, 4) ~= 0,
        },
        Blocks = blocks,
    }
    return true, decodedSlot
end

function ComboShare.FormatPreview(slot)
    if type(slot) ~= "table" then
        return "Không có dữ liệu", ""
    end
    local blocks = type(slot.Blocks) == "table" and slot.Blocks or {}
    local tokens = {}
    local enabledCount = 0
    for _, b in ipairs(blocks) do
        if type(b) == "table" and b.Enabled ~= false then
            enabledCount += 1
            local w = tostring(b.Weapon or "Melee")
            local s = tostring(b.Skill or "Z")
            local tok = (b.Mode == "HOLD" and s ~= "M1")
                and string.format("%s:%s(%.1fs)", w, s, tonumber(b.Hold) or 0.5)
                or string.format("%s:%s", w, s)
            if (tonumber(b.Jumps) or 0) > 0 then
                tok ..= string.format("[J%d]", tonumber(b.Jumps))
            end
            table.insert(tokens, tok)
        end
    end
    -- Chỉ liệt kê hành động phụ thực sự được bật trên ít nhất một khối
    for _, b in ipairs(blocks) do
        if b.soruAim == true or b.SoruAim == true then table.insert(ex, "Soru") break end
    end
    for _, b in ipairs(blocks) do
        if b.raceV3 == true or b.RaceV3 == true then table.insert(ex, "V3") break end
    end
    for _, b in ipairs(blocks) do
        if b.m1 == true or b.M1 == true then table.insert(ex, "M1") break end
    end
    local exStr = (#ex > 0) and table.concat(ex, ", ") or "Không có"
    local seqStr = (#tokens > 0) and table.concat(tokens, " → ") or "(Trống)"

    local title = string.format("Preview: %s (%d/%d chiêu)", tostring(slot.Name or "Combo"), enabledCount, #blocks)
    local desc = string.format("Hành động phụ: %s\nChuỗi: %s", exStr, seqStr)
    return title, desc
end

function ComboShare.TryCopyClipboard(text)
    local s = tostring(text or "")
    local copyFn = (type(setclipboard) == "function" and setclipboard)
        or (type(toclipboard) == "function" and toclipboard)
        or (type(Clipboard) == "table" and type(Clipboard.set) == "function" and Clipboard.set)
    if copyFn then
        local ok = pcall(copyFn, s)
        return ok == true
    end
    return false
end

function ComboShare.TryPasteClipboard()
    local pasteFn = (type(getclipboard) == "function" and getclipboard)
        or (type(Clipboard) == "table" and type(Clipboard.get) == "function" and Clipboard.get)
    if pasteFn then
        local ok, res = pcall(pasteFn)
        if ok and type(res) == "string" then
            return true, res
        end
    end
    return false, nil
end

return ComboShare

]=]

MODULES["Shop"] = [=[
--[[
    KENZI - Shop.lua
    Trách nhiệm: Tab Shop — Reset chỉ số nhanh (2,500 Fragments),
    Đổi tộc Quỷ (Ghoul), Đổi tộc Cyborg, và Random Race nhanh (3,000 Fragments).
]]

local Shop = {}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local function formatNum(n)
    local v = math.floor(tonumber(n) or 0)
    local s = tostring(v)
    local pos = #s % 3
    if pos == 0 then
        pos = 3
    end
    local res = string.sub(s, 1, pos)
    for i = pos + 1, #s, 3 do
        res = res .. "," .. string.sub(s, i, i + 2)
    end
    return res
end

function Shop.Build(tab, ctx)
    local Core = ctx.Core
    local Components = ctx.Components
    local Library = ctx.Library or ctx.Window
    local localPlr = Players.LocalPlayer

    local function getDataValues()
        local d = localPlr and localPlr:FindFirstChild("Data")
        local race = d and d:FindFirstChild("Race") and tostring(d.Race.Value) or "Không rõ"
        local frag = d and d:FindFirstChild("Fragments") and tonumber(d.Fragments.Value) or 0
        local beli = d and d:FindFirstChild("Beli") and tonumber(d.Beli.Value) or 0
        return race, frag, beli
    end

    local statusPara = Components.Paragraph(tab, Core, "TRẠNG THÁI NHÂN VẬT", "Đang đọc dữ liệu...")

    local function refreshInfo()
        local race, frag, beli = getDataValues()
        Components.UpdateParagraph(
            statusPara,
            Core,
            "TRẠNG THÁI NHÂN VẬT",
            string.format("Tộc: %s  |  Fragments: %s  |  Beli: %s", race, formatNum(frag), formatNum(beli))
        )
    end
    refreshInfo()

    local function getCommF()
        local rs = ReplicatedStorage:FindFirstChild("Remotes")
        local commF = rs and rs:FindFirstChild("CommF_")
        if commF and commF:IsA("RemoteFunction") then
            return commF
        end
        return nil
    end

    Components.Section(tab, Core, "Chỉ Số (Stats)")

    Components.Button(tab, Core, "Reset Chỉ Số Nhanh (2,500 Fragments)", "Hoàn trả toàn bộ điểm chỉ số không cần gặp NPC Plokster", function()
        task.spawn(function()
            local commF = getCommF()
            if not commF then
                Components.Notify(Library, Core, "Shop", "Không tìm thấy Remote CommF_!", 3)
                return
            end
            local _, fragBefore = getDataValues()
            if fragBefore < 2500 then
                Components.Notify(Library, Core, "Reset Chỉ Số", "Không đủ 2,500 Fragments!", 3)
                return
            end
            local ok, res = pcall(function()
                return commF:InvokeServer("BlackbeardReward", "Refund", "2")
            end)
            task.wait(0.2)
            refreshInfo()
            if ok and res ~= false then
                Components.Notify(Library, Core, "Reset Chỉ Số", "Đã reset toàn bộ điểm chỉ số thành công!", 3)
            else
                Components.Notify(Library, Core, "Reset Chỉ Số", "Không thể reset chỉ số lúc này!", 3)
            end
        end)
    end)

    Components.Section(tab, Core, "Đổi Tộc Nhanh (Race)")

    Components.Button(tab, Core, "Random Tộc Nhanh (3,000 Fragments)", "Quay ngẫu nhiên tộc cơ bản (Human / Shark / Angel / Rabbit)", function()
        task.spawn(function()
            local commF = getCommF()
            if not commF then
                Components.Notify(Library, Core, "Shop", "Không tìm thấy Remote CommF_!", 3)
                return
            end
            local _, fragBefore = getDataValues()
            if fragBefore < 3000 then
                Components.Notify(Library, Core, "Random Tộc", "Không đủ 3,000 Fragments!", 3)
                return
            end
            local ok = pcall(function()
                return commF:InvokeServer("BlackbeardReward", "Reroll", "2")
            end)
            task.wait(0.25)
            refreshInfo()
            local newRace = getDataValues()
            if ok then
                Components.Notify(Library, Core, "Random Tộc", "Tộc mới của bạn: " .. tostring(newRace), 3)
            else
                Components.Notify(Library, Core, "Random Tộc", "Không thể random tộc lúc này!", 3)
            end
        end)
    end)

    Components.Button(tab, Core, "Đổi Tộc Quỷ (Ghoul)", "Chuyển sang tộc Ghoul nhanh (cần đã mở khóa ở Sea 2/3)", function()
        local curRace = getDataValues()
        if curRace == "Ghoul" then
            Components.Notify(Library, Core, "Đổi Tộc Quỷ", "Bạn đang dùng tộc Ghoul rồi!", 2.5)
            return
        end
        task.spawn(function()
            local commF = getCommF()
            if not commF then
                Components.Notify(Library, Core, "Shop", "Không tìm thấy Remote CommF_!", 3)
                return
            end
            pcall(function()
                commF:InvokeServer("Ectoplasm", "Change", 4)
            end)
            task.wait(0.25)
            refreshInfo()
            local newRace = getDataValues()
            if newRace == "Ghoul" then
                Components.Notify(Library, Core, "Đổi Tộc Quỷ", "Đã chuyển sang tộc Ghoul!", 3)
            else
                Components.Notify(Library, Core, "Đổi Tộc Quỷ", "Chưa chuyển được (cần mở khóa Ghoul hoặc đủ Ectoplasm)!", 3)
            end
        end)
    end)

    Components.Button(tab, Core, "Đổi Tộc Cyborg (2,500 Fragments)", "Chuyển sang tộc Cyborg nhanh (cần đã mở khóa Cyborg)", function()
        local curRace, fragBefore = getDataValues()
        if curRace == "Cyborg" then
            Components.Notify(Library, Core, "Đổi Tộc Cyborg", "Bạn đang dùng tộc Cyborg rồi!", 2.5)
            return
        end
        if fragBefore < 2500 then
            Components.Notify(Library, Core, "Đổi Tộc Cyborg", "Cần ít nhất 2,500 Fragments (nếu đổi lần sau)!", 2.5)
        end
        task.spawn(function()
            local commF = getCommF()
            if not commF then
                Components.Notify(Library, Core, "Shop", "Không tìm thấy Remote CommF_!", 3)
                return
            end
            pcall(function()
                commF:InvokeServer("CyborgTrainer", "Buy")
            end)
            task.wait(0.25)
            refreshInfo()
            local newRace = getDataValues()
            if newRace == "Cyborg" then
                Components.Notify(Library, Core, "Đổi Tộc Cyborg", "Đã chuyển sang tộc Cyborg!", 3)
            else
                Components.Notify(Library, Core, "Đổi Tộc Cyborg", "Chưa chuyển được (cần mở khóa Cyborg hoặc đủ Fragments)!", 3)
            end
        end)
    end)

    Core.SpawnTask(function()
        local lastKey = ""
        while not Core.State.Disposed do
            local r, f, b = getDataValues()
            local k = r .. "|" .. tostring(f) .. "|" .. tostring(b)
            if k ~= lastKey then
                lastKey = k
                refreshInfo()
            end
            task.wait(2)
        end
    end)
end

return Shop

]=]

MODULES["AutoCombo"] = [=[
--[[
    KENZI AUTO COMBO - AutoCombo.lua
    Trách nhiệm: Hệ thống Macro Combo (1-Key Toggle) + Target ESP + Pure Silent Aim:
    - KHÔNG BAO GIỜ tự động tung combo. Bấm phím Macro (mặc định F6) lần 1 để chạy combo,
      bấm lần 2 khi đang chạy để hủy ngay lập tức và thả toàn bộ phím.
    - Pure Silent Aim (ReplicatedStorage.Mouse + LocalPlayer:GetMouse() __index + Tool.MousePos),
      KHÔNG xoay Camera.
    - Hỗ trợ Target Selection (Nearest / Closest To Crosshair / Máu thấp nhất, Players Only / Players+NPC),
      Movement Prediction, FaceTargetOnCast, Target ESP, Auto Buso Haki (J) định kỳ,
      full sequence parsing + TOOL_ALIASES + CustomComboBuilder hooks.
]]

local AutoCombo = {}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StatsService = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Workspace = game:GetService("Workspace")

local CONFIG_PATH = "KenZi/autocombo.json"
local COMBO_TIMEOUT = 45

local _acRng = Random.new()
local function jitterWait(baseSec, pct, minSec)
    local p = pct or 0.15
    local factor = 1 + _acRng:NextNumber(-p, p)
    return math.max(minSec or 0.01, (tonumber(baseSec) or 0.01) * factor)
end
local function jitterCoord(val, maxDelta)
    local d = maxDelta or 6
    return math.floor(val + _acRng:NextNumber(-d, d))
end

local KEYCODE_MAP = {
    ["1"] = Enum.KeyCode.One,
    ["2"] = Enum.KeyCode.Two,
    ["3"] = Enum.KeyCode.Three,
    ["4"] = Enum.KeyCode.Four,
    ["5"] = Enum.KeyCode.Five,
    ["6"] = Enum.KeyCode.Six,
    ["7"] = Enum.KeyCode.Seven,
    ["8"] = Enum.KeyCode.Eight,
    ["9"] = Enum.KeyCode.Nine,
    Q = Enum.KeyCode.Q,
    E = Enum.KeyCode.E,
    R = Enum.KeyCode.R,
    T = Enum.KeyCode.T,
    F = Enum.KeyCode.F,
    J = Enum.KeyCode.J,
    Z = Enum.KeyCode.Z,
    X = Enum.KeyCode.X,
    C = Enum.KeyCode.C,
    V = Enum.KeyCode.V,
    G = Enum.KeyCode.G,
    SPACE = Enum.KeyCode.Space,
}

local SLOT_KEYS = {
    ["1"] = true, ["2"] = true, ["3"] = true, ["4"] = true, ["5"] = true,
    ["6"] = true, ["7"] = true, ["8"] = true, ["9"] = true,
}

local DEFAULT_CFG = {
    ConfigVersion = 34,
    TriggerKey = "F6",
    DetectionRange = 350,
    ComboRange = 200,
    TargetPriority = "Nearest",
    TargetMode = "Players Only",
    SavedCombo = "Không có",
    SequenceText = "",
    StepDelay = 0.04,
    SlotDelay = 0.12,
    FastComboMode = false,
    SmartDelay = true,
    FaceTargetOnCast = true,
    AutoBusoHaki = true,
    IgnoreTeammates = true,
    RequirePvPCheck = true,
    CancelOnTargetLost = true,
    TargetESP = true,
    SilentAim = true,
    PredictMovement = true,
    PredictStrength = 1.0,
    MochiVPull = false,
}

local isBloxFruits = ReplicatedStorage:FindFirstChild("AllianceUtil") ~= nil

local okGlobal, bfGlobalTable = pcall(function()
    local mod = ReplicatedStorage:FindFirstChild("Global")
    if mod and mod:IsA("ModuleScript") then
        return require(mod)
    end
    return nil
end)
if not okGlobal or type(bfGlobalTable) ~= "table" then
    bfGlobalTable = nil
end

local okMouseMod, bfMouseTable = pcall(function()
    local mod = ReplicatedStorage:FindFirstChild("Mouse")
    if mod and mod:IsA("ModuleScript") then
        return require(mod)
    end
    return nil
end)
if not okMouseMod or type(bfMouseTable) ~= "table" then
    bfMouseTable = nil
end

local function parseSequence(seqText)
    local steps = {}
    for token in string.gmatch(tostring(seqText or ""), "[^,]+") do
        local clean = string.gsub(token, "^%s*(.-)%s*$", "%1")
        if #clean > 0 then
            if SLOT_KEYS[clean] then
                table.insert(steps, {
                    Kind = "Slot",
                    Key = clean,
                    HoldDuration = 0,
                    Label = "Slot " .. clean,
                })
            else
                local parenKey, parenSec = string.match(clean, "^([A-Za-z])%((%d+%.?%d*)s?%)$")
                if parenKey and parenSec then
                    local k = string.upper(parenKey)
                    local sec = tonumber(parenSec) or 0
                    if KEYCODE_MAP[k] then
                        table.insert(steps, {
                            Kind = "Skill",
                            Key = k,
                            HoldDuration = math.clamp(sec, 0, 10),
                            Label = sec > 0 and string.format("%s (Hold %.1fs)", k, sec) or k,
                        })
                    end
                else
                    local holdKey, holdSecStr = string.match(clean, "^([A-Za-z]):(%d+%.?%d*)s?$")
                    if holdKey and holdSecStr then
                        local k = string.upper(holdKey)
                        local sec = tonumber(holdSecStr) or 0
                        if KEYCODE_MAP[k] then
                            table.insert(steps, {
                                Kind = "Skill",
                                Key = k,
                                HoldDuration = math.clamp(sec, 0, 10),
                                Label = sec > 0 and string.format("%s (Hold %.1fs)", k, sec) or k,
                            })
                        end
                    else
                        local tTypeHold, kHold, secHold = string.match(clean, "^([^:]+):([A-Za-z0-9]+):([%d%.]+)s?$")
                        if not tTypeHold then
                            tTypeHold, kHold, secHold = string.match(clean, "^([^:]+):([A-Za-z0-9]+)%(([%d%.]+)s?%)$")
                        end
                        if tTypeHold and kHold and secHold then
                            local k = string.upper(kHold)
                            local dur = math.clamp(tonumber(secHold) or 0, 0, 8)
                            if KEYCODE_MAP[k] then
                                table.insert(steps, {
                                    Kind = "Skill",
                                    ToolType = tTypeHold,
                                    Key = k,
                                    HoldDuration = dur,
                                    Label = string.format("%s:%s(%.1fs)", tTypeHold, k, dur),
                                })
                            end
                        else
                            local toolType, keyPart = string.match(clean, "^([^:]+):([A-Za-z0-9]+)$")
                            if toolType and keyPart then
                                local k = string.upper(keyPart)
                                if k == "M1" or k == "CLICK" then
                                    table.insert(steps, {
                                        Kind = "Skill",
                                        IsClick = true,
                                        ToolType = toolType,
                                        Key = "M1",
                                        HoldDuration = 0,
                                        Label = toolType .. ":M1",
                                    })
                                elseif KEYCODE_MAP[k] then
                                    table.insert(steps, {
                                        Kind = "Skill",
                                        ToolType = toolType,
                                        Key = k,
                                        HoldDuration = 0,
                                        Label = toolType .. ":" .. k,
                                    })
                                end
                            else
                                local k = string.upper(clean)
                                if k == "M1" or k == "CLICK" then
                                    table.insert(steps, {
                                        Kind = "Skill",
                                        IsClick = true,
                                        Key = "M1",
                                        HoldDuration = 0,
                                        Label = "M1",
                                    })
                                elseif k == "SORU" then
                                    table.insert(steps, {
                                        Kind = "Skill",
                                        NoToolRequired = true,
                                        Key = "R",
                                        HoldDuration = 0,
                                        Label = "SORU",
                                    })
                                elseif k == "V3" or k == "RACE" then
                                    table.insert(steps, {
                                        Kind = "Skill",
                                        NoToolRequired = true,
                                        Key = "T",
                                        HoldDuration = 0,
                                        Label = "V3",
                                    })
                                elseif KEYCODE_MAP[k] then
                                    table.insert(steps, {
                                        Kind = "Skill",
                                        Key = k,
                                        HoldDuration = 0,
                                        Label = k,
                                    })
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return steps
end

local function isValidCharacter(char)
    if typeof(char) ~= "Instance" or not char:IsA("Model") or not char.Parent then
        return false, nil, nil
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 or hum:GetState() == Enum.HumanoidStateType.Dead then
        return false, nil, nil
    end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp or not hrp:IsA("BasePart") then
        return false, nil, nil
    end
    return true, hum, hrp
end

local function getEquippedTool(char)
    if not char then
        return nil
    end
    for _, child in ipairs(char:GetChildren()) do
        if child:IsA("Tool") then
            return child
        end
    end
    return nil
end

local function getHotbarItemName(localPlr, slotStr)
    local pg = localPlr:FindFirstChildOfClass("PlayerGui")
    local bpGui = pg and pg:FindFirstChild("Backpack")
    local hotbar = bpGui and bpGui:FindFirstChild("Hotbar")
    local container = hotbar and hotbar:FindFirstChild("Container")
    if not container then
        return nil
    end
    for _, slotObj in ipairs(container:GetChildren()) do
        if slotObj:IsA("GuiObject") then
            local h = slotObj:FindFirstChild("Hotkey") or slotObj:FindFirstChild("Number")
            if h and h:IsA("TextLabel") and h.Text == slotStr then
                local itemName = slotObj:GetAttribute("ItemName")
                if type(itemName) == "string" and #itemName > 0 then
                    return itemName
                end
            end
        end
    end
    return nil
end

local MOBILE_SKILL_KEYS = {
    Z = true,
    X = true,
    C = true,
    V = true,
    F = true,
}

local MOBILE_ACTION_MAP = {
    Z = "Skill_Z",
    X = "Skill_X",
    C = "Skill_C",
    V = "Skill_V",
    F = "Skill_F",
    R = "BoundActionSoru",
    T = "BoundActionRaceAbility",
    J = "BoundActionBuso",
}

local function findMobileButtonContainer(localPlr, actionName)
    local pg = localPlr and localPlr:FindFirstChildOfClass("PlayerGui")
    if not pg then
        return nil
    end
    local mobCtx = pg:FindFirstChild("MobileContextButtons")
    local ctxFrame = mobCtx and mobCtx:FindFirstChild("ContextButtonFrame")
    if ctxFrame then
        local c = ctxFrame:FindFirstChild(actionName)
        if c then
            return c
        end
    end
    local mainGui = pg:FindFirstChild("Main")
    if mainGui then
        local bottomHud = mainGui:FindFirstChild("BottomHUDList")
        local uniCtx = bottomHud and bottomHud:FindFirstChild("UniversalContextButtons")
        if uniCtx then
            local c = uniCtx:FindFirstChild(actionName)
            if c then
                return c
            end
        end
    end
    return nil
end

local activeMobileTouchInputs = {}

local function makeFakeTouchInput(stateEnum, kc)
    local listeners = {}
    local changedSignal = {}
    function changedSignal:Connect(fn)
        local conn = {
            Connected = true,
            _fn = fn,
            Disconnect = function(s)
                s.Connected = false
            end,
        }
        table.insert(listeners, conn)
        return conn
    end
    changedSignal.connect = changedSignal.Connect

    return {
        UserInputType = Enum.UserInputType.Touch,
        UserInputState = stateEnum,
        KeyCode = kc or Enum.KeyCode.Unknown,
        Position = Vector3.zero,
        Delta = Vector3.zero,
        Changed = changedSignal,
        GetPropertyChangedSignal = function()
            return changedSignal
        end,
        _fireChanged = function(propName)
            for _, conn in ipairs(listeners) do
                if conn.Connected and type(conn._fn) == "function" then
                    task.spawn(conn._fn, propName)
                end
            end
        end,
    }
end

local function triggerMobileSkillInput(key, isDown, localPlr)
    local actionName = MOBILE_ACTION_MAP[key]
    if not actionName then
        return false
    end
    local genv = type(getgenv) == "function" and getgenv() or nil
    local stateEnum = isDown and Enum.UserInputState.Begin or Enum.UserInputState.End
    local kc = (key == "R") and Enum.KeyCode.Unknown or KEYCODE_MAP[key]
    local fakeInput
    if isDown then
        fakeInput = makeFakeTouchInput(stateEnum, kc)
        activeMobileTouchInputs[key] = fakeInput
    else
        fakeInput = activeMobileTouchInputs[key] or makeFakeTouchInput(stateEnum, kc)
        activeMobileTouchInputs[key] = nil
        fakeInput.UserInputState = Enum.UserInputState.End
        if type(fakeInput._fireChanged) == "function" then
            pcall(fakeInput._fireChanged, "UserInputState")
        end
    end

    -- Path 1: Weapon skills (Z/X/C/V/F) directly invoke MovesetClientRunner's casFunc (non-blocking: casFunc yields!)
    if MOBILE_SKILL_KEYS[key] and bfGlobalTable and type(bfGlobalTable.casFunc) == "function" and kc then
        local casFn = bfGlobalTable.casFunc
        task.spawn(function()
            pcall(casFn, "DevilFruit", stateEnum, fakeInput, kc)
        end)
        return true
    end

    -- Path 2: Context actions (R/T/J or fallback) via MobileUIController callback or genuine TouchEvent
    local actions = genv and genv.__KENZI_MOBILE_ACTIONS
    local cb = type(actions) == "table" and actions[actionName] or nil
    if type(cb) == "function" then
        task.spawn(function()
            pcall(cb, actionName, stateEnum, fakeInput)
        end)
        return true
    end

    local container = findMobileButtonContainer(localPlr, actionName)
    if container then
        local btn = container:FindFirstChild("Button") or container
        if btn and btn:IsA("GuiObject") then
            local okTouch = pcall(function()
                local cx = jitterCoord(btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5, 5)
                local cy = jitterCoord(btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5, 5)
                VirtualInputManager:SendTouchEvent(91, isDown and 0 or 2, cx, cy)
            end)
            if okTouch then
                return true
            end
        end
    end

    return false
end

local PcInputAdapter = {}

function PcInputAdapter.pressSkill(key, heldKeys)
    local kc = KEYCODE_MAP[key]
    if not kc then
        return
    end
    if heldKeys then
        heldKeys[key] = true
    end
    VirtualInputManager:SendKeyEvent(true, kc, false, game)
end

function PcInputAdapter.releaseSkill(key, heldKeys)
    if heldKeys then
        heldKeys[key] = nil
    end
    local kc = KEYCODE_MAP[key]
    if not kc then
        return
    end
    VirtualInputManager:SendKeyEvent(false, kc, false, game)
end

function PcInputAdapter.postReleaseGuard(key, heldKeys, localPlr, fallbackTool)
    for _ = 1, 2 do
        local eqTool = getEquippedTool(localPlr.Character) or fallbackTool
        local holdVal = eqTool and eqTool:FindFirstChild("Holding")
        if not (holdVal and holdVal:IsA("BoolValue")) then
            return
        end
        task.wait(0.04)
        if not holdVal.Parent or not holdVal.Value then
            return
        end
        PcInputAdapter.releaseSkill(key, heldKeys)
    end
end

function PcInputAdapter.tapSkill(key, heldKeys, localPlr, fallbackTool)
    PcInputAdapter.releaseSkill(key, heldKeys)
    PcInputAdapter.pressSkill(key, heldKeys)
    task.wait(jitterWait(0.088, 0.15, 0.075))
    PcInputAdapter.releaseSkill(key, heldKeys)
    PcInputAdapter.postReleaseGuard(key, heldKeys, localPlr, fallbackTool)
end

function PcInputAdapter.leftClick(char)
    if char then
        local eq = getEquippedTool(char)
        if eq then
            pcall(function()
                eq:Activate()
            end)
        end
    end
    local cam = Workspace.CurrentCamera
    local cx = jitterCoord(cam and (cam.ViewportSize.X * 0.5) or 500, 6)
    local cy = jitterCoord(cam and (cam.ViewportSize.Y * 0.5) or 300, 6)
    VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
    task.wait(jitterWait(0.024, 0.16, 0.018))
    VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
end

function PcInputAdapter.jump(_localPlr, lHumJ, lRootJ, heldKeys)
    local prevY = lRootJ.Position.Y
    PcInputAdapter.releaseSkill("SPACE", heldKeys)
    RunService.Heartbeat:Wait()
    PcInputAdapter.pressSkill("SPACE", heldKeys)
    lHumJ.Jump = true
    pcall(function()
        lHumJ:ChangeState(Enum.HumanoidStateType.Jumping)
    end)
    task.wait(0.08)
    PcInputAdapter.releaseSkill("SPACE", heldKeys)

    local jp = (lHumJ.JumpPower and lHumJ.JumpPower > 0) and lHumJ.JumpPower or 52
    local targetVy = math.max(jp, 56)
    for _ = 1, 3 do
        local curVel = lRootJ.AssemblyLinearVelocity
        if curVel.Y >= 35 or lRootJ.Position.Y >= prevY + 3.0 then
            break
        end
        lRootJ.AssemblyLinearVelocity = Vector3.new(curVel.X, targetVy, curVel.Z)
        RunService.Heartbeat:Wait()
    end
end

function PcInputAdapter.busoFallback(heldKeys)
    PcInputAdapter.pressSkill("J", heldKeys)
    task.wait(jitterWait(0.032, 0.15, 0.025))
    PcInputAdapter.releaseSkill("J", heldKeys)
end

local MobileInputAdapter = {}

function MobileInputAdapter.pressSkill(key, heldKeys)
    local kc = KEYCODE_MAP[key]
    if not kc then
        return
    end
    if heldKeys then
        heldKeys[key] = true
    end
    if MOBILE_ACTION_MAP[key] and triggerMobileSkillInput(key, true, Players.LocalPlayer) then
        return
    end
    VirtualInputManager:SendKeyEvent(true, kc, false, game)
end

function MobileInputAdapter.releaseSkill(key, heldKeys)
    if heldKeys then
        heldKeys[key] = nil
    end
    local kc = KEYCODE_MAP[key]
    if not kc then
        return
    end
    if MOBILE_ACTION_MAP[key] and triggerMobileSkillInput(key, false, Players.LocalPlayer) then
        return
    end
    VirtualInputManager:SendKeyEvent(false, kc, false, game)
end

function MobileInputAdapter.postReleaseGuard(key, heldKeys, localPlr, fallbackTool)
    for _ = 1, 2 do
        local eqTool = getEquippedTool(localPlr.Character) or fallbackTool
        local holdVal = eqTool and eqTool:FindFirstChild("Holding")
        if not (holdVal and holdVal:IsA("BoolValue")) then
            return
        end
        task.wait(0.04)
        if not holdVal.Parent or not holdVal.Value then
            return
        end
        MobileInputAdapter.releaseSkill(key, heldKeys)
    end
end

function MobileInputAdapter.tapSkill(key, heldKeys, localPlr, fallbackTool)
    MobileInputAdapter.releaseSkill(key, heldKeys)
    MobileInputAdapter.pressSkill(key, heldKeys)
    task.wait(jitterWait(0.075, 0.14, 0.062))
    MobileInputAdapter.releaseSkill(key, heldKeys)
    MobileInputAdapter.postReleaseGuard(key, heldKeys, localPlr, fallbackTool)
end

function MobileInputAdapter.leftClick(char)
    if char then
        local eq = getEquippedTool(char)
        if eq then
            pcall(function()
                eq:Activate()
            end)
            return
        end
    end
    PcInputAdapter.leftClick(char)
end

function MobileInputAdapter.jump(localPlr, lHumJ, lRootJ, _heldKeys)
    local prevY = lRootJ.Position.Y
    local pg = localPlr:FindFirstChildOfClass("PlayerGui")
    local touchGui = pg and pg:FindFirstChild("TouchGui")
    local touchCtrl = touchGui and touchGui:FindFirstChild("TouchControlFrame")
    local jumpBtn = touchCtrl and touchCtrl:FindFirstChild("JumpButton")
    if jumpBtn and jumpBtn:IsA("GuiObject") and jumpBtn.Visible then
        pcall(function()
            local cx = math.floor(jumpBtn.AbsolutePosition.X + jumpBtn.AbsoluteSize.X * 0.5)
            local cy = math.floor(jumpBtn.AbsolutePosition.Y + jumpBtn.AbsoluteSize.Y * 0.5)
            VirtualInputManager:SendTouchEvent(92, 0, cx, cy)
            task.wait(0.05)
            VirtualInputManager:SendTouchEvent(92, 2, cx, cy)
        end)
    end
    VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
    lHumJ.Jump = true
    pcall(function()
        lHumJ:ChangeState(Enum.HumanoidStateType.Jumping)
    end)
    task.wait(0.05)
    VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)

    local jp = (lHumJ.JumpPower and lHumJ.JumpPower > 0) and lHumJ.JumpPower or 52
    local targetVy = math.max(jp, 56)
    for _ = 1, 3 do
        local afterVel = lRootJ.AssemblyLinearVelocity
        if afterVel.Y >= 35 or lRootJ.Position.Y >= prevY + 3.0 then
            break
        end
        lRootJ.AssemblyLinearVelocity = Vector3.new(afterVel.X, targetVy, afterVel.Z)
        RunService.Heartbeat:Wait()
    end
end

function MobileInputAdapter.busoFallback(_heldKeys)
    -- No-op on Mobile (CommE remote handles Buso)
end

local activeInputAdapter = PcInputAdapter

local function pressKeyDown(key, heldKeys)
    activeInputAdapter.pressSkill(key, heldKeys)
end

local function releaseKeyUp(key, heldKeys)
    local adapter = activeInputAdapter
    if adapter and type(adapter.releaseSkill) == "function" then
        adapter.releaseSkill(key, heldKeys)
    end
end

local function releaseAllHeldKeys(heldKeys)
    if type(heldKeys) == "table" then
        local keysToRelease = {}
        for k, isHeld in pairs(heldKeys) do
            if isHeld then
                keysToRelease[#keysToRelease + 1] = k
            end
        end
        for _, k in ipairs(keysToRelease) do
            pcall(releaseKeyUp, k, heldKeys)
        end
        table.clear(heldKeys)
    end
    if type(activeMobileTouchInputs) == "table" then
        table.clear(activeMobileTouchInputs)
    end
end

local cachedPingSec = 0.06
local lastPingReadAt = 0

local function getLivePingSec()
    local now = os.clock()
    if (now - lastPingReadAt) < 0.50 then
        return cachedPingSec
    end
    lastPingReadAt = now
    local ok, pingMs = pcall(function()
        return StatsService.Network.ServerStatsItem["Data Ping"]:GetValue()
    end)
    if ok and type(pingMs) == "number" and pingMs > 0 then
        cachedPingSec = math.clamp(pingMs / 1000, 0.03, 0.16)
    else
        cachedPingSec = 0.06
    end
    return cachedPingSec
end

local TOOL_FALLBACK_SLOT = {
    melee = "1",
    fruit = "2",
    sword = "3",
    gun = "4",
}

local function getExplicitToolCategory(t)
    if not t then
        return nil
    end
    local wType = string.lower(tostring(t:GetAttribute("WeaponType") or t:GetAttribute("Category") or t:GetAttribute("Type") or t.ToolTip or ""))
    if wType:find("blox fruit", 1, true) or wType == "fruit" or wType:find("devil fruit", 1, true) then
        return "fruit"
    end
    if wType:find("sword", 1, true) then
        return "sword"
    end
    if wType:find("gun", 1, true) then
        return "gun"
    end
    if wType:find("melee", 1, true) or wType:find("fighting", 1, true) or wType:find("combat", 1, true) then
        return "melee"
    end
    return nil
end

local lastSlotKeyAt = {}
local SLOT_CATEGORY = {}
for cat, key in pairs(TOOL_FALLBACK_SLOT) do
    SLOT_CATEGORY[key] = cat
end

local function getEquipTimeout()
    local genv = type(getgenv) == "function" and getgenv() or nil
    local isMob = (genv and genv.__KENZI_IS_MOBILE == true)
        or (UserInputService.TouchEnabled and not UserInputService.MouseEnabled)
    if isMob then
        return math.max(0.65, 0.45 + getLivePingSec() * 3)
    end
    return math.max(0.38, 0.28 + getLivePingSec() * 2.5)
end

-- Client Skills UI đang hiển thị đúng vũ khí này => đã được chọn (bấm lại phím sẽ toggle cất vào Backpack)
local function isSlotUiSelected(localPlr, itemName)
    if not itemName then
        return false
    end
    local pg = localPlr:FindFirstChildOfClass("PlayerGui")
    local mainGui = pg and pg:FindFirstChild("Main")
    local skillsGui = mainGui and mainGui:FindFirstChild("Skills")
    local f = skillsGui and skillsGui:FindFirstChild(itemName)
    return f ~= nil and f:IsA("GuiObject") and f.Visible
end

local function waitNotBusy(char, maxWaitSec, shouldAbortFn, forceClearBusy)
    if not char then
        return 0
    end
    local startClock = os.clock()
    local genv = type(getgenv) == "function" and getgenv() or nil
    local isMob = (genv and genv.__KENZI_IS_MOBILE == true)
        or (UserInputService.TouchEnabled and not UserInputService.MouseEnabled)
    local deadline = startClock + (maxWaitSec or 1.20)
    local notCharBusySince = nil
    local staleBusyThreshold = isMob and 0.12 or 0.22
    while os.clock() < deadline do
        if shouldAbortFn and shouldAbortFn() then
            return os.clock() - startClock
        end
        local busyVal = char:FindFirstChild("Busy")
        local tool = getEquippedTool(char)
        local holdingVal = tool and tool:FindFirstChild("Holding")
        local isBusy = busyVal and busyVal:IsA("BoolValue") and busyVal.Value
        local isHolding = holdingVal and holdingVal:IsA("BoolValue") and holdingVal.Value
        local isGlobalBusy = bfGlobalTable and bfGlobalTable.busy ~= false and bfGlobalTable.busy ~= nil
        if not isBusy and not isHolding then
            if not isGlobalBusy then
                return os.clock() - startClock
            else
                if notCharBusySince == nil then
                    notCharBusySince = os.clock()
                elseif (os.clock() - notCharBusySince) >= staleBusyThreshold then
                    bfGlobalTable.busy = false
                    return os.clock() - startClock
                end
            end
        else
            notCharBusySince = nil
        end
        RunService.Heartbeat:Wait()
    end
    if forceClearBusy and bfGlobalTable and bfGlobalTable.busy then
        local tool = getEquippedTool(char)
        local holdingVal = tool and tool:FindFirstChild("Holding")
        if not (holdingVal and holdingVal:IsA("BoolValue") and holdingVal.Value) then
            bfGlobalTable.busy = false
        end
    end
    return os.clock() - startClock
end

local function clearStaleBusyIfNotHolding(char)
    if not bfGlobalTable or bfGlobalTable.busy == false or bfGlobalTable.busy == nil then
        return
    end
    local alive = isValidCharacter(char)
    if not alive then
        bfGlobalTable.busy = false
        return
    end
    local busyVal = char:FindFirstChild("Busy")
    local tool = getEquippedTool(char)
    local holdingVal = tool and tool:FindFirstChild("Holding")
    local isBusy = busyVal and busyVal:IsA("BoolValue") and busyVal.Value
    local isHolding = holdingVal and holdingVal:IsA("BoolValue") and holdingVal.Value
    if not isBusy and not isHolding then
        bfGlobalTable.busy = false
    end
end

local function equipSlot(localPlr, char, hum, slotStr, slotDelay, heldKeys)
    if not char or not hum then
        return getEquippedTool(char)
    end
    local itemName = getHotbarItemName(localPlr, slotStr)
    local prevEquipped = getEquippedTool(char)
    if itemName and prevEquipped and prevEquipped.Name == itemName then
        return prevEquipped
    end

    local minEquipSec = math.max(0.11, tonumber(slotDelay) or 0.11)
    local equipStart = os.clock()
    local timeout = getEquipTimeout()

    local function settle(tool)
        local rem = (equipStart + minEquipSec) - os.clock()
        if rem > 0 then
            task.wait(rem)
        end
        return tool
    end

    -- Ưu tiên: hum:EquipTool khi đã tìm thấy Tool trong Backpack (PC + Mobile)
    local bp = localPlr:FindFirstChildOfClass("Backpack")
    local tool = (itemName and bp) and bp:FindFirstChild(itemName) or nil
    if tool and tool:IsA("Tool") then
        local lastTry = 0
        local deadline = equipStart + timeout
        while os.clock() < deadline do
            if tool.Parent == char then
                return settle(tool)
            end
            if (os.clock() - lastTry) >= 0.12 then
                lastTry = os.clock()
                pcall(hum.EquipTool, hum, tool)
            end
            task.wait(0.02)
        end
        if tool.Parent == char then
            return settle(tool)
        end
        -- UI đã hiện vũ khí này => TUYỆT ĐỐI không bấm lại phím (toggle cất tool)
        if isSlotUiSelected(localPlr, itemName) then
            return getEquippedTool(char)
        end
    else
        tool = nil
        if isSlotUiSelected(localPlr, itemName) then
            return getEquippedTool(char)
        end
    end

    -- Fallback: SendKeyEvent chỉ khi không tìm thấy Tool (hoặc EquipTool thất bại và UI chưa chọn slot)
    local lastKeyAt = lastSlotKeyAt[slotStr]
    if lastKeyAt and (os.clock() - lastKeyAt) < 1.0 then
        return getEquippedTool(char)
    end
    lastSlotKeyAt[slotStr] = os.clock()
    pressKeyDown(slotStr, heldKeys)
    task.wait(0.055)
    releaseKeyUp(slotStr, heldKeys)

    local slotCat = SLOT_CATEGORY[slotStr]
    local deadline = os.clock() + timeout
    while os.clock() < deadline do
        local eq = getEquippedTool(char)
        local matched = false
        if eq then
            if itemName then
                matched = (eq.Name == itemName)
            elseif eq ~= prevEquipped then
                local cat = getExplicitToolCategory(eq)
                matched = (cat == slotCat) or (cat == nil and prevEquipped ~= nil)
            end
        end
        if matched then
            return settle(eq)
        end
        task.wait(0.02)
    end

    return getEquippedTool(char)
end

local function findToolByType(localPlr, char, desiredType)
    if not desiredType or not char then
        return getEquippedTool(char), true
    end
    local desiredLower = string.lower(desiredType)
    local current = getEquippedTool(char)
    local bp = localPlr:FindFirstChildOfClass("Backpack")

    -- 1. Kiểm tra nhãn phân loại chính thức (WeaponType / ToolTip) trước — chính xác ngay cả khi người chơi đổi thứ tự ô hotbar
    if current and getExplicitToolCategory(current) == desiredLower then
        return current, true
    end
    if bp then
        for _, tool in ipairs(bp:GetChildren()) do
            if tool:IsA("Tool") and getExplicitToolCategory(tool) == desiredLower then
                return tool, false
            end
        end
    end

    -- 2. Fallback: đọc tên item tại ô hotbar mặc định (1: Melee, 2: Fruit, 3: Sword, 4: Gun)
    local slotStr = TOOL_FALLBACK_SLOT[desiredLower]
    if slotStr then
        local hotbarName = getHotbarItemName(localPlr, slotStr)
        if hotbarName then
            if current and current.Name == hotbarName then
                local cat = getExplicitToolCategory(current)
                if cat == nil or cat == desiredLower then
                    return current, true
                end
            end
            local hotbarTool = bp and bp:FindFirstChild(hotbarName)
            if hotbarTool and hotbarTool:IsA("Tool") then
                local cat = getExplicitToolCategory(hotbarTool)
                if cat == nil or cat == desiredLower then
                    return hotbarTool, false
                end
            end
        end
    end

    return nil, false
end

local function equipToolByType(localPlr, char, hum, desiredType, slotDelay, heldKeys)
    if not desiredType or not char or not hum then
        return getEquippedTool(char)
    end
    local desiredLower = string.lower(desiredType)
    local prevEquipped = getEquippedTool(char)
    local tool, alreadyEquipped = findToolByType(localPlr, char, desiredType)
    if tool and alreadyEquipped then
        return tool
    end

    -- Không ép Busy=false nữa: chờ server thật sự nhận (ping-aware) rồi mới equip
    local function waitServerReady()
        waitNotBusy(char, 0.35 + getLivePingSec() * 2, nil, false)
    end

    local genv = type(getgenv) == "function" and getgenv() or nil
    local isMob = (genv and genv.__KENZI_IS_MOBILE == true)
        or (UserInputService.TouchEnabled and not UserInputService.MouseEnabled)
    local minEquipSec = math.max(isMob and 0.11 or 0.16, tonumber(slotDelay) or (isMob and 0.11 or 0.16))
    local timeout = getEquipTimeout()

    local function tryHumEquip(targetTool, timeoutSec)
        if not targetTool then
            return false
        end
        local equipStart = os.clock()
        local deadline = equipStart + (timeoutSec or 0.40)
        local unequipAt = equipStart + (timeoutSec or 0.40) * 0.6
        local lastTry = 0
        local triedUnequip = false
        while os.clock() < deadline do
            if targetTool.Parent == char then
                local rem = minEquipSec - (os.clock() - equipStart)
                if rem > 0 then
                    task.wait(rem)
                end
                -- Chờ Skills UI đồng bộ trên Mobile/PC để casFunc nhận đúng vũ khí mới
                local uiWaitEnd = os.clock() + (isMob and 0.14 or 0.06)
                while os.clock() < uiWaitEnd and targetTool.Parent == char and not isSlotUiSelected(localPlr, targetTool.Name) do
                    RunService.Heartbeat:Wait()
                end
                return true
            end
            -- Chỉ UnequipTools khi đang cầm tool KHÁC mà không chịu đổi
            local cur = getEquippedTool(char)
            if cur and cur ~= targetTool and not triedUnequip and os.clock() >= unequipAt then
                triedUnequip = true
                pcall(function()
                    hum:UnequipTools()
                end)
            end
            if (os.clock() - lastTry) >= 0.10 then
                lastTry = os.clock()
                pcall(function()
                    hum:EquipTool(targetTool)
                end)
            end
            RunService.Heartbeat:Wait()
        end
        return targetTool.Parent == char
    end

    -- Ưu tiên 1: hum:EquipTool khi đã tìm thấy Tool (PC + Mobile)
    if tool and not alreadyEquipped then
        waitServerReady()
        if tryHumEquip(tool, timeout) then
            return tool
        end
    end

    -- Fallback: phím slot (1 lần, equipSlot tự chặn bấm lặp / toggle)
    local slotKey = TOOL_FALLBACK_SLOT[desiredLower]
    if slotKey and heldKeys and (not tool or not isSlotUiSelected(localPlr, tool.Name)) then
        if not tool then
            waitServerReady()
        end
        local slotTool = equipSlot(localPlr, char, hum, slotKey, slotDelay, heldKeys)
        if slotTool and slotTool.Parent == char then
            if tool then
                if slotTool == tool then
                    return slotTool
                end
            else
                local cat = getExplicitToolCategory(slotTool)
                if slotTool ~= prevEquipped and (cat == nil or cat == desiredLower) then
                    return slotTool
                end
            end
        end
    end

    local matchedEq, isMatch = findToolByType(localPlr, char, desiredType)
    if isMatch and matchedEq and matchedEq.Parent == char then
        return matchedEq
    end
    if tool and tool.Parent == char then
        return tool
    end
    return nil
end

local function isSkillOnCooldown(localPlr, tool, key)
    if not tool then
        return false
    end
    local playerGui = localPlr:FindFirstChildOfClass("PlayerGui")
    local mainGui = playerGui and playerGui:FindFirstChild("Main")
    local skillsGui = mainGui and mainGui:FindFirstChild("Skills")
    local toolFrame = skillsGui and skillsGui:FindFirstChild(tool.Name)
    local keyFrame = toolFrame and toolFrame:FindFirstChild(key)
    local cdFrame = keyFrame and keyFrame:FindFirstChild("Cooldown")
    if cdFrame and cdFrame:IsA("GuiObject") and cdFrame.Visible then
        return cdFrame.Size.X.Scale > 0.02
    end
    return false
end

local motionTracker = {
    Root = nil :: BasePart?,
    PrevVel = Vector3.zero,
    SmoothVel = Vector3.zero,
    Accel = Vector3.zero,
    LastTime = 0,
}

local function updateMotionTracker(targetRoot)
    local now = os.clock()
    local vel = targetRoot.AssemblyLinearVelocity
    if motionTracker.Root ~= targetRoot or (now - motionTracker.LastTime) > 0.25 then
        motionTracker.Root = targetRoot
        motionTracker.PrevVel = vel
        motionTracker.SmoothVel = vel
        motionTracker.Accel = Vector3.zero
        motionTracker.LastTime = now
        return vel, Vector3.zero
    end

    local dt = now - motionTracker.LastTime
    if dt < 0.012 then
        return motionTracker.SmoothVel, motionTracker.Accel
    end

    local alpha = math.clamp(dt * 16, 0.15, 0.70)
    local smoothVel = motionTracker.SmoothVel:Lerp(vel, alpha)
    local rawAccel = (smoothVel - motionTracker.PrevVel) / dt
    local horizAccel = Vector3.new(rawAccel.X, 0, rawAccel.Z)
    if horizAccel.Magnitude > 90 then
        horizAccel = horizAccel.Unit * 90
    end

    motionTracker.PrevVel = smoothVel
    motionTracker.SmoothVel = smoothVel
    motionTracker.Accel = horizAccel
    motionTracker.LastTime = now
    return smoothVel, horizAccel
end

local function getPredictedPos(targetRoot, predictMovement, localRoot, predictStrength, toolType)
    local pos = targetRoot.Position
    if not predictMovement then
        return pos
    end

    local rawVel = targetRoot.AssemblyLinearVelocity
    local vel, accel = updateMotionTracker(targetRoot)
    local horizSpeed = Vector3.new(vel.X, 0, vel.Z).Magnitude
    local rawHorizSpeed = Vector3.new(rawVel.X, 0, rawVel.Z).Magnitude
    -- Nếu địch bị hất văng/knockback quá mạnh hoặc đứng yên thì không phóng đại dự đoán
    if horizSpeed <= 1.2 or rawVel.Magnitude >= 220 or math.abs(rawVel.Y) > 75 then
        return pos
    end

    local isGun = (type(toolType) == "string" and string.lower(toolType) == "gun")
    local dist = (localRoot and localRoot.Parent) and (localRoot.Position - pos).Magnitude or 30
    local projSpeed = isGun and 420 or 260
    local travelTime = math.clamp(dist / projSpeed, 0, isGun and 0.11 or 0.18)
    local strength = math.clamp(tonumber(predictStrength) or 1.0, 0.3, 2.0)
    local leadTime = math.clamp((getLivePingSec() + 0.04 + travelTime) * strength, 0.04, isGun and 0.24 or 0.34)

    -- Khi vừa ăn đòn Sword/Fruit (tốc độ tức thời/knockback > 45), giảm mạnh leadTime và bỏ gia tốc
    local useAccel = accel
    if horizSpeed > 45 or rawHorizSpeed > 52 then
        leadTime = leadTime * 0.25
        useAccel = Vector3.zero
    end

    local horizLead = Vector3.new(vel.X, 0, vel.Z) * leadTime + useAccel * (0.22 * leadTime * leadTime)
    local maxLeadStuds = isGun and math.clamp(dist * 0.16, 1.5, 7.5) or math.clamp(dist * 0.22, 2.5, 10.5)
    if horizLead.Magnitude > maxLeadStuds then
        horizLead = horizLead.Unit * maxLeadStuds
    end

    local vertLead = math.clamp(vel.Y * (isGun and 0.025 or 0.04), -1.8, 1.8)
    return Vector3.new(pos.X + horizLead.X, pos.Y + vertLead, pos.Z + horizLead.Z)
end

function AutoCombo.Build(tab, ctx)
    local Core = ctx.Core
    local Components = ctx.Components
    local Library = ctx.WindUI or ctx.Library
    local localPlr = Players.LocalPlayer

    local cfg = {}
    for k, v in pairs(DEFAULT_CFG) do
        cfg[k] = v
    end
    local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
    if okLoad and type(saved) == "table" then
        if tonumber(saved.ConfigVersion) == DEFAULT_CFG.ConfigVersion then
            for k, v in pairs(saved) do
                if cfg[k] ~= nil and type(v) == type(cfg[k]) then
                    cfg[k] = v
                end
            end
        else
            for _, keepKey in ipairs({
                "TriggerKey", "DetectionRange", "ComboRange",
                "TargetPriority", "TargetMode", "SavedCombo", "SequenceText",
                "StepDelay", "SlotDelay", "FastComboMode", "FaceTargetOnCast",
                "IgnoreTeammates", "RequirePvPCheck", "CancelOnTargetLost",
                "TargetESP", "SilentAim", "PredictMovement", "PredictStrength",
            }) do
                if saved[keepKey] ~= nil and type(saved[keepKey]) == type(cfg[keepKey]) then
                    cfg[keepKey] = saved[keepKey]
                end
            end
        end
    end
    cfg.AutoBusoHaki = true
    local RESERVED_TRIGGER_KEYS = {
        One = true, Two = true, Three = true, Four = true,
        Z = true, X = true, C = true, V = true, F = true,
        R = true, T = true, J = true, Space = true,
        [""] = true, ["nil"] = true,
    }
    if type(cfg.TriggerKey) ~= "string" or RESERVED_TRIGGER_KEYS[cfg.TriggerKey] then
        cfg.TriggerKey = "F6"
        pcall(Core.SafeWriteJson, CONFIG_PATH, cfg)
    end

    local state = "SẴN SÀNG"
    local currentTarget = nil
    local currentDist = nil
    local currentSkill = "-"
    local stepIdx = 0
    local totalSteps = #parseSequence(cfg.SequenceText)
    local lastReason = "Sẵn sàng kích hoạt Macro"
    local comboRunning = false
    local activeComboTargetModel = nil
    local activeComboTargetPlayer = nil
    local activeComboToolType = nil
    local mochiPullOverridePos = nil
    local cancelRequested = false
    local comboRunId = 0
    local activeComboThread = nil
    local uiDirty = true
    local heldKeys = {}

    local genv = type(getgenv) == "function" and getgenv() or {}
    if type(genv.__KENZI_AIM_STATE) == "table" then
        genv.__KENZI_AIM_STATE.Active = false
        genv.__KENZI_AIM_STATE.TargetPos = nil
    end

    genv.__KENZI_COMBO_RUNNING = false
    local silentMouse = Core.GetSilentMouse()

    local function clearOwnedSilentMouse()
        if silentMouse.Owner == "AutoCombo" or not genv.__KENZI_AIMBOT_ACTIVE then
            silentMouse.Active = false
            silentMouse.TargetPos = nil
            silentMouse.TargetPart = nil
            silentMouse.OriginPos = nil
            silentMouse.Owner = nil
        end
    end

    local function buildAimCFrame(aimPos, originPos)
        if originPos then
            local dir = aimPos - originPos
            if dir.Magnitude > 0.05 then
                return CFrame.lookAt(aimPos, aimPos + dir.Unit)
            end
        end
        return CFrame.new(aimPos)
    end

    -- Pure Silent Aim: shared hooks owned by Core (prevents init-order coupling & mobile startup crash)
    local isMobileClient = Core.IsMobileClient()
    genv.__KENZI_IS_MOBILE = isMobileClient
    local inputAdapter = isMobileClient and MobileInputAdapter or PcInputAdapter
    activeInputAdapter = inputAdapter

    local origLastInputTbl, origLastInputIsMobile, origLastInputGet, origLastInputFire = nil, nil, nil, nil
    local origMobileUiTbl, origCreateCtxBtn, origUnbindCtxBtn = nil, nil, nil

    -- Khóa LastInput về "Touch" trên Mobile để thanh máu / nút chiêu không bị nhảy qua lại PC <-> Mobile
    if isMobileClient then
        pcall(function()
            local mods = ReplicatedStorage:FindFirstChild("Modules")
            local lastInputMod = mods and mods:FindFirstChild("LastInput")
            if lastInputMod and lastInputMod:IsA("ModuleScript") then
                local li = require(lastInputMod)
                if type(li) == "table" and not genv.__KENZI_MOBILE_INPUT_LOCKED then
                    genv.__KENZI_MOBILE_INPUT_LOCKED = true
                    origLastInputTbl = li
                    origLastInputIsMobile = li.IsMobile
                    origLastInputGet = li.Get
                    li.IsMobile = function()
                        return true
                    end
                    li.Get = function()
                        return "Touch", "Touch"
                    end
                    if type(li.Changed) == "table" and type(li.Changed.Fire) == "function" then
                        local origFire = li.Changed.Fire
                        origLastInputFire = origFire
                        li.Changed.Fire = function(self, newMode, oldMode, ...)
                            if newMode ~= "Touch" then
                                return
                            end
                            return origFire(self, newMode, oldMode, ...)
                        end
                    end
                end
            end
        end)

        pcall(function()
            local ctrls = ReplicatedStorage:FindFirstChild("Controllers")
            local uiCtrls = ctrls and ctrls:FindFirstChild("UI")
            local mobileUiMod = uiCtrls and uiCtrls:FindFirstChild("MobileUIController")
            if mobileUiMod and mobileUiMod:IsA("ModuleScript") then
                local mobileUi = require(mobileUiMod)
                genv.__KENZI_MOBILE_ACTIONS = genv.__KENZI_MOBILE_ACTIONS or {}
                if type(mobileUi) == "table"
                    and type(mobileUi.CreateContextButton) == "function"
                    and not genv.__KENZI_MOBILE_UI_HOOKED then
                    genv.__KENZI_MOBILE_UI_HOOKED = true
                    origMobileUiTbl = mobileUi
                    local origCreateCtx = mobileUi.CreateContextButton
                    origCreateCtxBtn = origCreateCtx
                    mobileUi.CreateContextButton = function(a1, a2, a3, ...)
                        local actionName, cb = a1, a2
                        if type(a1) == "table" then
                            actionName, cb = a2, a3
                        end
                        if type(actionName) == "string" and type(cb) == "function" then
                            genv.__KENZI_MOBILE_ACTIONS[actionName] = cb
                        end
                        return origCreateCtx(a1, a2, a3, ...)
                    end
                    if type(mobileUi.UnbindContextButton) == "function" then
                        local origUnbindCtx = mobileUi.UnbindContextButton
                        origUnbindCtxBtn = origUnbindCtx
                        mobileUi.UnbindContextButton = function(a1, a2, ...)
                            local actionName = (type(a1) == "table") and a2 or a1
                            if type(actionName) == "string" and type(genv.__KENZI_MOBILE_ACTIONS) == "table" then
                                genv.__KENZI_MOBILE_ACTIONS[actionName] = nil
                            end
                            return origUnbindCtx(a1, a2, ...)
                        end
                    end
                end
            end
        end)
    end

    pcall(function()
        RunService:UnbindFromRenderStep("KENZI_SilentAimPost")
    end)
    RunService:BindToRenderStep("KENZI_SilentAimPost", Enum.RenderPriority.Last.Value + 5, function()
        if Core.State.Disposed or genv.__KENZI_BF_MOUSE_PROXY == true or not silentMouse.Active or not silentMouse.TargetPos or not bfMouseTable then
            return
        end
        bfMouseTable.Hit = buildAimCFrame(silentMouse.TargetPos, silentMouse.OriginPos)
        if silentMouse.TargetPart and silentMouse.TargetPart.Parent then
            bfMouseTable.Target = silentMouse.TargetPart
        end
    end)

    -- Target ESP
    local espHighlight = nil
    local espBillboard = nil
    local espNameLabel = nil
    local espTargetModel = nil
    local tracerLine = nil
    local predictCircle = nil
    local espGuiOverlay = nil
    local guiTracerFrame = nil
    local guiPredictFrame = nil

    local function getOverlayParent()
        return Core.GetSafeGuiParent()
    end

    local function ensureEspOverlay()
        if espGuiOverlay and espGuiOverlay.Parent then
            return espGuiOverlay
        end
        local parent = getOverlayParent()
        if not parent then
            return nil
        end
        local gui = Instance.new("ScreenGui")
        gui.Name = Core.RandomTagName()
        gui.IgnoreGuiInset = true
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 10
        gui.Parent = parent
        Core.TrackInstance(gui)
        espGuiOverlay = gui
        return gui
    end

    if not isMobileClient and (type(Drawing) == "table" or type(Drawing) == "userdata") and type(Drawing.new) == "function" then
        local okLine, lineObj = pcall(Drawing.new, "Line")
        if okLine and lineObj then
            lineObj.Color = Color3.fromRGB(0, 229, 255)
            lineObj.Thickness = 1.6
            lineObj.Transparency = 0.85
            lineObj.Visible = false
            tracerLine = lineObj
        end
        local okCircle, circleObj = pcall(Drawing.new, "Circle")
        if okCircle and circleObj then
            circleObj.Color = Color3.fromRGB(157, 78, 221)
            circleObj.Radius = 6
            circleObj.Thickness = 2
            circleObj.Filled = false
            circleObj.Transparency = 0.9
            circleObj.Visible = false
            predictCircle = circleObj
        end
    end

    if not tracerLine or not predictCircle then
        local overlay = ensureEspOverlay()
        if overlay then
            if not tracerLine then
                local lineFrame = Instance.new("Frame")
                lineFrame.Name = Core.RandomTagName()
                lineFrame.AnchorPoint = Vector2.new(0.5, 0.5)
                lineFrame.Position = UDim2.fromOffset(0, 0)
                lineFrame.Size = UDim2.fromOffset(1, 2)
                lineFrame.BorderSizePixel = 0
                lineFrame.BackgroundColor3 = Color3.fromRGB(0, 229, 255)
                lineFrame.BackgroundTransparency = 0.15
                lineFrame.Visible = false
                lineFrame.Parent = overlay
                guiTracerFrame = lineFrame
            end
            if not predictCircle then
                local dotFrame = Instance.new("Frame")
                dotFrame.Name = Core.RandomTagName()
                dotFrame.AnchorPoint = Vector2.new(0.5, 0.5)
                dotFrame.Position = UDim2.fromOffset(0, 0)
                dotFrame.Size = UDim2.fromOffset(12, 12)
                dotFrame.BorderSizePixel = 0
                dotFrame.BackgroundTransparency = 1
                dotFrame.Visible = false
                dotFrame.Parent = overlay

                local corner = Instance.new("UICorner")
                corner.CornerRadius = UDim.new(1, 0)
                corner.Parent = dotFrame

                local stroke = Instance.new("UIStroke")
                stroke.Color = Color3.fromRGB(157, 78, 221)
                stroke.Thickness = 2
                stroke.Transparency = 0.1
                stroke.Parent = dotFrame

                guiPredictFrame = dotFrame
            end
        end
    end

    local espLastText, espLastColorKey = nil, nil
    local function clearESP(destroy)
        if destroy then
            if espHighlight then
                pcall(function() espHighlight:Destroy() end)
                espHighlight = nil
            end
            if espBillboard then
                pcall(function() espBillboard:Destroy() end)
                espBillboard = nil
                espNameLabel = nil
            end
        else
            -- Pool: chỉ ẩn trong safeGuiParent, giữ instance để tái sử dụng khi đổi mục tiêu
            if espHighlight and (espHighlight.Adornee ~= nil or espHighlight.Enabled) then
                pcall(function()
                    espHighlight.Adornee = nil
                    espHighlight.Enabled = false
                end)
            end
            if espBillboard and (espBillboard.Adornee ~= nil or espBillboard.Enabled) then
                pcall(function()
                    espBillboard.Adornee = nil
                    espBillboard.Enabled = false
                end)
            end
        end
        espTargetModel = nil
        espLastText, espLastColorKey = nil, nil
        if tracerLine then
            pcall(function() tracerLine.Visible = false end)
        end
        if predictCircle then
            pcall(function() predictCircle.Visible = false end)
        end
        if guiTracerFrame then
            guiTracerFrame.Visible = false
        end
        if guiPredictFrame then
            guiPredictFrame.Visible = false
        end
    end

    local function ensureESPForTarget(targetModel, targetName, dist, hp, maxHp, inComboRange)
        if not cfg.TargetESP or not targetModel or not targetModel.Parent then
            clearESP()
            return
        end
        local root = targetModel:FindFirstChild("HumanoidRootPart")
        if not root or not root:IsA("BasePart") then
            clearESP()
            return
        end

        if espTargetModel ~= targetModel
            or not espHighlight or not espHighlight.Parent or not espHighlight.Enabled
            or not espBillboard or not espBillboard.Parent or not espBillboard.Enabled then
            espTargetModel = targetModel
            espLastText, espLastColorKey = nil, nil
            local safeParent = getOverlayParent()
            local reused = false
            if espHighlight and espHighlight.Parent and espBillboard and espBillboard.Parent and espNameLabel then
                reused = pcall(function()
                    espHighlight.Adornee = targetModel
                    espHighlight.Enabled = true
                    espBillboard.Adornee = root
                    espBillboard.Enabled = true
                end)
                if not reused then
                    pcall(function() espHighlight:Destroy() end)
                    pcall(function() espBillboard:Destroy() end)
                    espHighlight, espBillboard, espNameLabel = nil, nil, nil
                end
            end
            if not reused and safeParent then
                local okHl, hl = pcall(function()
                    local h = Instance.new("Highlight")
                    h.Name = Core.RandomTagName()
                    h.FillColor = Color3.fromRGB(0, 229, 255)
                    h.OutlineColor = Color3.fromRGB(157, 78, 221)
                    h.FillTransparency = 0.65
                    h.OutlineTransparency = 0.1
                    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    h.Adornee = targetModel
                    h.Enabled = true
                    h.Parent = safeParent
                    Core.TrackInstance(h)
                    return h
                end)
                if okHl and hl then
                    espHighlight = hl
                end

                local bb = Instance.new("BillboardGui")
                bb.Name = Core.RandomTagName()
                bb.Size = UDim2.fromOffset(220, 44)
                bb.StudsOffset = Vector3.new(0, 4.2, 0)
                bb.AlwaysOnTop = true
                bb.MaxDistance = math.huge
                bb.ResetOnSpawn = false
                bb.Adornee = root
                bb.Enabled = true
                bb.Parent = safeParent
                Core.TrackInstance(bb)
                espBillboard = bb

                local lbl = Instance.new("TextLabel")
                lbl.Size = UDim2.fromScale(1, 1)
                lbl.BackgroundTransparency = 1
                lbl.Font = Enum.Font.GothamBold
                lbl.TextScaled = false
                lbl.TextSize = 13
                lbl.TextStrokeTransparency = 0.2
                lbl.TextColor3 = Color3.fromRGB(0, 229, 255)
                lbl.Parent = bb
                espNameLabel = lbl
            end
        end

        local colorKey = inComboRange and true or false
        if colorKey ~= espLastColorKey then
            espLastColorKey = colorKey
            local col = colorKey and Color3.fromRGB(46, 229, 157) or Color3.fromRGB(0, 229, 255)
            if espHighlight then
                espHighlight.FillColor = col
            end
            if espNameLabel then
                espNameLabel.TextColor3 = col
            end
        end
        if espNameLabel then
            local txt = string.format("%s\n[%.1f studs | HP %d/%d]", tostring(targetName), dist or 0, math.floor(hp or 0), math.max(1, math.floor(maxHp or 1)))
            if txt ~= espLastText then
                espLastText = txt
                espNameLabel.Text = txt
            end
        end
    end

    local statusCard = Components.Paragraph(tab, Core, "TRẠNG THÁI COMBO", "")
    local targetCard = Components.Paragraph(tab, Core, "THÔNG TIN MỤC TIÊU", "")
    local sequenceInput = nil
    local savedComboMap = {}
    local savedComboMetaMap = {}
    local lastSyncedSeqText = nil

    local function loadSavedCombosFromBuilder()
        local options = { "Không có" }
        local map = {}
        local metaMap = {}
        local okRead, builderData = Core.SafeReadJson("KenZi/customcombo_builder_v3.json", nil)
        if okRead and type(builderData) == "table" and type(builderData.Slots) == "table" then
            for idx, slot in ipairs(builderData.Slots) do
                if type(slot) == "table" and type(slot.Blocks) == "table" then
                    local tokens = {}
                    local stepMetas = {}
                    local stepDelays = {}
                    local extra = type(slot.ExtraActions) == "table" and slot.ExtraActions or {}
                    -- Master toggle theo slot đã bỏ: nil/true = không chặn, false = dữ liệu cũ còn master tắt
                    local slotSoruOn = extra.SoruAim ~= false
                    local slotV3On = extra.RaceV3 ~= false
                    local slotM1On = extra.BlockM1 ~= false

                    for bIdx, blk in ipairs(slot.Blocks) do
                        if type(blk) == "table" and blk.Enabled ~= false then
                            local w = tostring(blk.Weapon or "Melee")
                            local s = tostring(blk.Skill or "Z")
                            local tok
                            if w == "SORU" or w == "V3" then
                                tok = w
                            elseif blk.Mode == "HOLD" and s ~= "M1" then
                                tok = string.format("%s:%s:%.1f", w, s, math.max(0.1, tonumber(blk.Hold) or 0.5))
                            else
                                tok = string.format("%s:%s", w, s)
                            end
                            local dVal = tonumber(blk.Delay) or 0.08
                            table.insert(tokens, tok)
                            table.insert(stepDelays, dVal)
                            table.insert(stepMetas, {
                                Type = "SkillBlock",
                                BlockIndex = bIdx,
                                Weapon = w,
                                Skill = s,
                                Mode = blk.Mode,
                                Hold = blk.Hold,
                                Jumps = tonumber(blk.Jumps) or 0,
                                Backup = blk.Backup or "Không Có",
                                Delay = dVal,
                                soruAim = slotSoruOn and ((blk.soruAim == true) or (blk.SoruAim == true)),
                                raceV3 = slotV3On and ((blk.raceV3 == true) or (blk.RaceV3 == true)),
                                m1 = slotM1On and ((blk.m1 == true) or (blk.M1 == true)),
                            })
                        end
                    end

                    if #tokens > 0 then
                        local label = string.format("Slot %d: %s", idx, tostring(slot.Name or ("Combo " .. idx)))
                        table.insert(options, label)
                        map[label] = table.concat(tokens, ", ")
                        metaMap[label] = {
                            ExtraActions = {
                                SoruAim = slotSoruOn,
                                RaceV3 = slotV3On,
                                BlockM1 = slotM1On,
                            },
                            Steps = stepMetas,
                            Delays = stepDelays,
                        }
                    end
                end
            end
        end

        -- KenZi: luon hien them combo co san vao danh sach combo da luu
        for _, preset in ipairs((type(Core.KenZiPresets) == "table") and Core.KenZiPresets or {}) do
            local label = string.format("Sẵn: %s", tostring(preset.Name or "Preset"))
            local presetText, presetDelays, presetMeta = Core.BuildKenZiPresetPayload(preset)
            if type(presetText) == "string" and #presetText > 0 and map[label] == nil then
                table.insert(options, label)
                map[label] = presetText
                metaMap[label] = presetMeta
            end
        end
        savedComboMap = map
        savedComboMetaMap = metaMap
        return options
    end

    local function getActiveSequenceText()
        if cfg.SavedCombo and cfg.SavedCombo ~= "Không có" and type(savedComboMap[cfg.SavedCombo]) == "string" and #savedComboMap[cfg.SavedCombo] > 0 then
            return savedComboMap[cfg.SavedCombo]
        end
        return tostring(cfg.SequenceText or "")
    end

    local function getActiveBlockMeta()
        if cfg.SavedCombo and cfg.SavedCombo ~= "Không có" and type(savedComboMetaMap[cfg.SavedCombo]) == "table" then
            return savedComboMetaMap[cfg.SavedCombo]
        end
        return type(genv.__KENZI_CUSTOM_BLOCK_META) == "table" and genv.__KENZI_CUSTOM_BLOCK_META or nil
    end

    local function saveCfg()
        cfg.ConfigVersion = DEFAULT_CFG.ConfigVersion
        Core.SafeWriteJson(CONFIG_PATH, cfg)
    end

    local savedComboDropdown = nil

    genv.__KENZI_APPLY_CUSTOM_COMBO = function(seqText, perStepDelays, blockMeta)
        if type(seqText) == "string" then
            lastSyncedSeqText = seqText
            cfg.SavedCombo = "Không có"
            if savedComboDropdown and type(savedComboDropdown.Set) == "function" then
                pcall(function()
                    savedComboDropdown:Set("Không có", true)
                end)
            end
            cfg.SequenceText = seqText
            totalSteps = #parseSequence(getActiveSequenceText())
            genv.__KENZI_CUSTOM_STEP_DELAYS = perStepDelays
            genv.__KENZI_CUSTOM_BLOCK_META = blockMeta
            if sequenceInput and type(sequenceInput.Set) == "function" then
                pcall(function()
                    sequenceInput:Set(seqText, true)
                end)
            end
            saveCfg()
            uiDirty = true
        end
    end

    local function isInSafeZone(char, root)
        return Core.IsInSafeZone(char, root)
    end

    local function isPvpReady(plr, char, root, isLocal)
        if not plr or not char then
            return false
        end
        return not Core.IsPvpBlocked(localPlr, plr, char, root, {
            isLocal = isLocal == true,
            checkLocalUi = true,
        })
    end

    local function isPlayerHostile(lPlr, targetPlr, ignoreTeammates, skipPvp)
        if not targetPlr or targetPlr == lPlr or targetPlr.Parent ~= Players then
            return false
        end
        if not skipPvp and Core.IsPvpBlocked(lPlr, targetPlr, targetPlr.Character, nil, { checkLocalUi = true }) then
            return false
        end
        if ignoreTeammates then
            local t1 = lPlr.Team and lPlr.Team.Name or nil
            local t2 = targetPlr.Team and targetPlr.Team.Name or nil
            local inBloxFruits = isBloxFruits or (t1 == "Pirates" or t1 == "Marines" or t2 == "Pirates" or t2 == "Marines")
            if inBloxFruits then
                local okAlly, isAlly = pcall(function()
                    return lPlr:HasTag("Ally" .. targetPlr.Name) and targetPlr:HasTag("Ally" .. lPlr.Name)
                end)
                if okAlly and isAlly then
                    return false
                end
                if t1 == "Marines" and t2 == "Marines" then
                    return false
                end
            else
                if not lPlr.Neutral and not targetPlr.Neutral and lPlr.Team ~= nil and lPlr.Team == targetPlr.Team then
                    return false
                end
                local f1 = lPlr:GetAttribute("Faction")
                local f2 = targetPlr:GetAttribute("Faction")
                if f1 ~= nil and f2 ~= nil and f1 == f2 then
                    return false
                end
            end
        end
        return true
    end

    local function findBestTarget(maxRange)
        local localAlive, _, localRoot = isValidCharacter(localPlr.Character)
        if not localAlive or not localRoot then
            return nil, nil
        end

        local rangeLimit = tonumber(maxRange) or cfg.DetectionRange

        -- Ưu tiên tuyệt đối mục tiêu đang bị ghim từ tab Khóa Mục Tiêu
        local pinnedId = genv.__KENZI_PINNED_TARGET_USERID
        if pinnedId ~= nil then
            local pinnedPlr = Players:GetPlayerByUserId(pinnedId)
            if not pinnedPlr then
                genv.__KENZI_PINNED_TARGET_USERID = nil
            else
                local pChar = pinnedPlr.Character
                local pOk, pHum, pRoot = isValidCharacter(pChar)
                if pHum and pHum.Health <= 0 then
                    genv.__KENZI_PINNED_TARGET_USERID = nil
                elseif pOk and pRoot then
                    local pDist = (localRoot.Position - pRoot.Position).Magnitude
                    if pDist <= rangeLimit then
                        return {
                            Model = pChar,
                            Player = pinnedPlr,
                            Name = pinnedPlr.Name,
                            Humanoid = pHum,
                            Root = pRoot,
                            Team = (pinnedPlr.Team and pinnedPlr.Team.Name) or "Neutral",
                        }, pDist
                    end
                end
            end
        end
        local useCrosshair = (cfg.TargetPriority == "Closest To Crosshair")
        local useLowestHp = (cfg.TargetPriority == "Máu thấp nhất")
        local cam = useCrosshair and Workspace.CurrentCamera or nil
        local mousePos2D = nil
        if useCrosshair then
            if isMobileClient and cam then
                local vpSize = cam.ViewportSize
                mousePos2D = Vector2.new(vpSize.X * 0.5, vpSize.Y * 0.5)
            else
                mousePos2D = UserInputService:GetMouseLocation()
            end
        end

        local bestScore = math.huge
        local bestHealth = math.huge
        local bestDist = nil
        local bestModel = nil
        local bestPlayer = nil
        local bestName = nil
        local bestHum = nil
        local bestRoot = nil
        local bestTeam = "Neutral"

        local function evaluateCandidate(model, plrObj, displayName, hum, root, teamName)
            local dist = (localRoot.Position - root.Position).Magnitude
            if dist > rangeLimit then
                return
            end

            local isBetter = false
            if useLowestHp then
                local hp = hum.Health
                if (hp < bestHealth - 0.01) or (math.abs(hp - bestHealth) <= 0.01 and (not bestDist or dist < bestDist)) then
                    isBetter = true
                end
            else
                local score = dist
                if useCrosshair and cam and mousePos2D then
                    local vp, onScreen = cam:WorldToViewportPoint(root.Position)
                    if onScreen and vp.Z > 0 then
                        score = (Vector2.new(vp.X, vp.Y) - mousePos2D).Magnitude
                    else
                        score = 100000 + dist
                    end
                end
                if score < bestScore then
                    bestScore = score
                    isBetter = true
                end
            end

            if isBetter then
                bestHealth = hum.Health
                bestDist = dist
                bestModel = model
                bestPlayer = plrObj
                bestName = displayName
                bestHum = hum
                bestRoot = root
                bestTeam = teamName
            end
        end

        for _, candidate in ipairs(Players:GetPlayers()) do
            if isPlayerHostile(localPlr, candidate, cfg.IgnoreTeammates, not cfg.RequirePvPCheck) then
                local alive, hum, root = isValidCharacter(candidate.Character)
                if alive and hum and root then
                    if not cfg.RequirePvPCheck or isPvpReady(candidate, candidate.Character, root, false) then
                        evaluateCandidate(
                            candidate.Character,
                            candidate,
                            candidate.DisplayName .. " (@" .. candidate.Name .. ")",
                            hum,
                            root,
                            candidate.Team and candidate.Team.Name or "Neutral"
                        )
                    end
                end
            end
        end

        if cfg.TargetMode == "Players + Enemies (NPC)" then
            local enemiesFolder = Workspace:FindFirstChild("Enemies")
            if enemiesFolder then
                for _, npc in ipairs(enemiesFolder:GetChildren()) do
                    local alive, hum, root = isValidCharacter(npc)
                    if alive and hum and root then
                        evaluateCandidate(npc, nil, "[NPC] " .. npc.Name, hum, root, "Enemy NPC")
                    end
                end
            end
        end

        if not bestModel then
            return nil, nil
        end
        return {
            Model = bestModel,
            Player = bestPlayer,
            Name = bestName,
            Humanoid = bestHum,
            Root = bestRoot,
            Team = bestTeam,
        }, bestDist
    end

    -- Ưu tiên mục tiêu Aimbot đang khóa (nếu hợp lệ và trong ComboRange) để tránh bị người đứng cạnh cướp lock
    local function getAimbotLockCandidate(maxRange)
        local getLock = genv.__KENZI_AIMBOT_GET_LOCK
        if type(getLock) ~= "function" then
            return nil, nil
        end
        local lt = getLock()
        if type(lt) ~= "table" or not lt.Model or not lt.Model.Parent then
            return nil, nil
        end
        local alive, hum, root = isValidCharacter(lt.Model)
        if not alive or not hum or not root then
            return nil, nil
        end
        local localAlive, _, localRoot = isValidCharacter(localPlr.Character)
        if not localAlive or not localRoot then
            return nil, nil
        end
        local plrObj = lt.Player
        if plrObj then
            if plrObj == localPlr or not isPlayerHostile(localPlr, plrObj, cfg.IgnoreTeammates, not cfg.RequirePvPCheck) then
                return nil, nil
            end
            if cfg.RequirePvPCheck and not isPvpReady(plrObj, lt.Model, root, false) then
                return nil, nil
            end
        end
        local d = (localRoot.Position - root.Position).Magnitude
        if d > (tonumber(maxRange) or cfg.ComboRange) then
            return nil, nil
        end
        return {
            Model = lt.Model,
            Player = plrObj,
            Name = plrObj and (plrObj.DisplayName .. " (@" .. plrObj.Name .. ")") or tostring(lt.Name),
            Humanoid = hum,
            Root = root,
            Team = plrObj and (plrObj.Team and plrObj.Team.Name or "Neutral") or "Enemy NPC",
        }, d
    end

    local function updateSilentAim(tool, targetRoot, faceTarget, maxAimDist, toolType)
        if not targetRoot or not targetRoot.Parent then
            return
        end
        local char = localPlr.Character
        local lRoot = char and char:FindFirstChild("HumanoidRootPart")
        local effectiveType = toolType or activeComboToolType or (tool and getExplicitToolCategory(tool))
        local aimPos = getPredictedPos(targetRoot, cfg.PredictMovement, lRoot, cfg.PredictStrength, effectiveType)
        local originPos = lRoot and lRoot.Position or nil
        if maxAimDist and originPos then
            local delta = aimPos - originPos
            if delta.Magnitude > maxAimDist then
                aimPos = originPos + delta.Unit * maxAimDist
            end
        end

        local aimCf = buildAimCFrame(aimPos, originPos)
        if cfg.SilentAim then
            silentMouse.Owner = "AutoCombo"
            silentMouse.Active = true
            silentMouse.TargetPos = aimPos
            silentMouse.TargetPart = targetRoot
            silentMouse.OriginPos = originPos

            if bfMouseTable and genv.__KENZI_BF_MOUSE_PROXY ~= true then
                bfMouseTable.Hit = aimCf
                bfMouseTable.Target = targetRoot
            end
        end

        local mousePosVal = tool and tool:FindFirstChild("MousePos")
        if mousePosVal and mousePosVal:IsA("Vector3Value") then
            mousePosVal.Value = aimPos
        end
        local mouseCfVal = tool and tool:FindFirstChild("Mouse")
        if mouseCfVal and mouseCfVal:IsA("CFrameValue") then
            mouseCfVal.Value = aimCf
        end

        -- Xoay HumanoidRootPart thẳng về mục tiêu lúc tung chiêu (KHÔNG xoay Camera)
        if faceTarget and cfg.FaceTargetOnCast then
            Core.FaceTargetSafe(localPlr.Character, lRoot, aimPos, 1.0)
        else
            Core.RestoreAutoRotate()
        end
    end

    local function getPriorityLabel()
        if cfg.TargetPriority == "Closest To Crosshair" then
            return "Gần tâm chuột"
        elseif cfg.TargetPriority == "Máu thấp nhất" then
            return "Máu thấp nhất"
        end
        return "Gần nhất"
    end

    local lastSeqKey, lastSeqCount = nil, 0
    local lastStatusTitle, lastStatusBody, lastTargetTitle, lastTargetBody = nil, nil, nil, nil
    local function refreshUI()
        local activeSeq = getActiveSequenceText()
        if activeSeq ~= lastSeqKey then
            lastSeqKey = activeSeq
            lastSeqCount = #parseSequence(activeSeq)
        end
        totalSteps = lastSeqCount
        local sTitle = string.format("TRẠNG THÁI: %s  |  MACRO (%s)", state, tostring(cfg.TriggerKey))
        local sBody = string.format(
            "Bước hiện tại: %s  (%d / %d)\nChuỗi chiêu: %s\nTình trạng: %s",
            currentSkill,
            stepIdx,
            totalSteps,
            #activeSeq > 0 and activeSeq or "(Trống)",
            lastReason
        )
        if sTitle ~= lastStatusTitle or sBody ~= lastStatusBody then
            lastStatusTitle, lastStatusBody = sTitle, sBody
            Components.UpdateParagraph(statusCard, Core, sTitle, sBody)
        end

        local priorityLabel = getPriorityLabel()
        if currentTarget and currentDist then
            local hp = currentTarget.Humanoid and math.floor(currentTarget.Humanoid.Health) or 0
            local maxHp = currentTarget.Humanoid and math.max(1, math.floor(currentTarget.Humanoid.MaxHealth)) or 1
            local inCombo = currentDist <= cfg.ComboRange
            local inRange = inCombo and "TRONG TẦM COMBO" or "NGOÀI TẦM COMBO"
            local tTitle = "Mục tiêu: " .. tostring(currentTarget.Name)
            local tBody = string.format(
                "Khoảng cách: %.1f studs (%s)\nƯu tiên: %s  |  Phe: %s  |  Máu: %d / %d",
                currentDist,
                inRange,
                priorityLabel,
                tostring(currentTarget.Team),
                hp,
                maxHp
            )
            if tTitle ~= lastTargetTitle or tBody ~= lastTargetBody then
                lastTargetTitle, lastTargetBody = tTitle, tBody
                Components.UpdateParagraph(targetCard, Core, tTitle, tBody)
            end
            ensureESPForTarget(currentTarget.Model, currentTarget.Name, currentDist, hp, maxHp, inCombo)
        else
            local tTitle = "Mục tiêu: Không có"
            local tBody = string.format(
                "Ưu tiên: %s  |  Quét: %d studs  |  Tầm combo: %d studs",
                priorityLabel,
                cfg.DetectionRange,
                cfg.ComboRange
            )
            if tTitle ~= lastTargetTitle or tBody ~= lastTargetBody then
                lastTargetTitle, lastTargetBody = tTitle, tBody
                Components.UpdateParagraph(targetCard, Core, tTitle, tBody)
            end
            clearESP()
        end
    end

    local function stopCombo(reason)
        comboRunId += 1
        cancelRequested = true
        comboRunning = false
        activeComboTargetModel = nil
        activeComboTargetPlayer = nil
        activeComboToolType = nil
        mochiPullOverridePos = nil
        genv.__KENZI_COMBO_RUNNING = false
        if activeComboThread and coroutine.status(activeComboThread) ~= "dead" then
            pcall(task.cancel, activeComboThread)
        end
        activeComboThread = nil
        releaseAllHeldKeys(heldKeys)
        clearOwnedSilentMouse()
        Core.RestoreAutoRotate()
        clearStaleBusyIfNotHolding(localPlr.Character)
        currentSkill = "-"
        stepIdx = 0
        lastReason = reason or "Đã dừng"
        state = "SẴN SÀNG"
        uiDirty = true
        refreshUI()
    end

    local lastBusoFireAt = 0
    local function ensureBusoHaki()
        if Core.State.Disposed or not cfg.AutoBusoHaki then
            return
        end
        if UserInputService:GetFocusedTextBox() then
            return
        end
        local alive, _, _ = isValidCharacter(localPlr.Character)
        if not alive then
            return
        end
        local char = localPlr.Character
        local hasBuso = char:FindFirstChild("HasBuso") ~= nil
            or char:GetAttribute("HasBuso") == true
            or char:GetAttribute("Buso") == true
            or localPlr:GetAttribute("HasBuso") == true
        if hasBuso then
            return
        end
        local now = os.clock()
        if (now - lastBusoFireAt) < 1.5 then
            return
        end
        lastBusoFireAt = now
        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        local commE = remotes and remotes:FindFirstChild("CommE")
        if commE and commE:IsA("RemoteEvent") then
            pcall(function()
                commE:FireServer("Buso")
            end)
            return
        end
        inputAdapter.busoFallback(heldKeys)
    end

    local function executeCombo(targetData, myRunId)
        pcall(Core.EnsureSilentAimHooks)
        comboRunning = true
        activeComboTargetModel = targetData and targetData.Model or nil
        activeComboTargetPlayer = targetData and targetData.Player or nil
        activeComboToolType = nil
        mochiPullOverridePos = nil
        genv.__KENZI_COMBO_RUNNING = true
        cancelRequested = false
        state = "ĐANG CHẠY COMBO"
        do
            local hs = genv.__KENZI_COMBO_HUD_STATE
            if type(hs) ~= "table" then
                hs = {}
                genv.__KENZI_COMBO_HUD_STATE = hs
            end
            hs.Running = true
            hs.Title = "STARTING COMBO..."
            hs.Sub = ""
        end
        local steps = parseSequence(getActiveSequenceText())
        totalSteps = #steps
        local startedAt = os.clock()
        local lastSlotKey = nil

        local function shouldAbort()
            if Core.State.Disposed or cancelRequested or (myRunId ~= comboRunId) then
                return true
            end
            local localAlive = isValidCharacter(localPlr.Character)
            if not localAlive then
                lastReason = "Nhân vật đã chết hoặc đang hồi sinh"
                return true
            end
            if cfg.RequirePvPCheck then
                local lChar = localPlr.Character
                local lRoot = lChar and lChar:FindFirstChild("HumanoidRootPart")
                if not isPvpReady(localPlr, lChar, lRoot, true) then
                    lastReason = "Bạn đang tắt PvP hoặc ở Vùng An Toàn"
                    return true
                end
                if targetData and targetData.Player then
                    local tModel = targetData.Model
                    local tRoot = tModel and tModel:FindFirstChild("HumanoidRootPart")
                    if not isPvpReady(targetData.Player, tModel, tRoot, false) then
                        lastReason = "Mục tiêu đang tắt PvP hoặc ở Vùng An Toàn"
                        return true
                    end
                end
            end
            return false
        end

        ensureBusoHaki()

        for i, step in ipairs(steps) do
            if shouldAbort() then
                break
            end
            if (os.clock() - startedAt) > COMBO_TIMEOUT then
                lastReason = "Hết thời gian chờ combo"
                break
            end

            local localAlive, localHum, localRoot = isValidCharacter(localPlr.Character)
            local targetAlive, _, targetRoot = isValidCharacter(targetData.Model)
            if not localAlive or not localHum or not localRoot then
                lastReason = "Nhân vật đã chết"
                break
            end
            if not targetAlive or not targetRoot then
                lastReason = "Mục tiêu đã chết hoặc mất dấu"
                break
            end

            local dist = (localRoot.Position - targetRoot.Position).Magnitude
            currentDist = dist
            if cfg.CancelOnTargetLost and dist > math.max(cfg.ComboRange + 200, 380) then
                lastReason = "Mục tiêu ra ngoài tầm combo"
                break
            end
            if cfg.RequirePvPCheck then
                if not isPvpReady(localPlr, localPlr.Character, localRoot, true) then
                    lastReason = "Bạn đang tắt PvP hoặc ở Vùng An Toàn"
                    break
                end
                if targetData.Player and not isPvpReady(targetData.Player, targetData.Model, targetRoot, false) then
                    lastReason = "Mục tiêu đang tắt PvP hoặc ở Vùng An Toàn"
                    break
                end
            end

            local char = localPlr.Character
            if not step.NoToolRequired then
                local hsWait = genv.__KENZI_COMBO_HUD_STATE
                if type(hsWait) == "table" then
                    hsWait.Running = true
                    hsWait.Title = "CHUẨN BỊ: " .. string.upper(tostring(step.Label or "SKILL"))
                    hsWait.Sub = ""
                end
                if cfg.FastComboMode then
                    waitNotBusy(char, 0.62, shouldAbort, true)
                else
                    local _, alreadyEq = findToolByType(localPlr, char, step.ToolType)
                    if not step.IsClick or not alreadyEq then
                        waitNotBusy(char, 1.20, shouldAbort, false)
                    end
                end
            end
            if shouldAbort() then
                break
            end

            currentSkill = step.Label
            stepIdx = i
            local nextStep = steps[i + 1]
            local nextLabel = nextStep and tostring(nextStep.Label or "NEXT") or "FINISH"
            local hudState = genv.__KENZI_COMBO_HUD_STATE
            if type(hudState) ~= "table" then
                hudState = {}
                genv.__KENZI_COMBO_HUD_STATE = hudState
            end
            hudState.Running = true
            hudState.Title = string.upper(tostring(step.Label or "COMBO"))
            hudState.Sub = nextStep and ("NEXT: " .. string.upper(nextLabel)) or ""

            if step.Kind == "Slot" then
                lastSlotKey = step.Key
                lastReason = "Đang rút " .. step.Label
                if cfg.SilentAim then
                    updateSilentAim(getEquippedTool(char), targetRoot, false)
                end
                equipSlot(localPlr, char, localHum, step.Key, cfg.SlotDelay, heldKeys)
                refreshUI()
            else
                local tool = nil
                local activeStep = step
                local blockMetaTable = getActiveBlockMeta()
                local stepMeta = blockMetaTable and ((type(blockMetaTable.Steps) == "table" and blockMetaTable.Steps[i]) or blockMetaTable[i]) or nil

                local function tryResolveBackup()
                    if type(stepMeta) ~= "table" then
                        return nil, nil
                    end
                    local bType = stepMeta.BackupToolType
                    local bKeyRaw = stepMeta.BackupKey
                    if (type(bType) ~= "string" or #bType == 0 or type(bKeyRaw) ~= "string" or #bKeyRaw == 0)
                        and type(stepMeta.Backup) == "string"
                        and #stepMeta.Backup > 0
                        and stepMeta.Backup ~= "Không Có"
                    then
                        local parsedType, parsedKey = string.match(stepMeta.Backup, "^([^:]+):([A-Za-z0-9]+)$")
                        if parsedType and parsedKey then
                            bType = parsedType
                            bKeyRaw = parsedKey
                        end
                    end
                    if type(bType) ~= "string" or #bType == 0 or type(bKeyRaw) ~= "string" or #bKeyRaw == 0 then
                        return nil, nil
                    end
                    local bKey = string.upper(bKeyRaw)
                    local bIsClick = (bKey == "M1" or bKey == "CLICK")
                    if not bIsClick and not KEYCODE_MAP[bKey] then
                        return nil, nil
                    end
                    local bCand = findToolByType(localPlr, char, bType)
                    if bCand and not bIsClick and isSkillOnCooldown(localPlr, bCand, bKey) then
                        return nil, nil
                    end
                    local bTool = equipToolByType(localPlr, char, localHum, bType, cfg.SlotDelay, heldKeys)
                    if bTool and bTool.Parent == char and (bIsClick or not isSkillOnCooldown(localPlr, bTool, bKey)) then
                        return bTool, {
                            Kind = "Skill",
                            ToolType = bType,
                            Key = bIsClick and "M1" or bKey,
                            IsClick = bIsClick,
                            HoldDuration = 0,
                            Label = bType .. ":" .. (bIsClick and "M1" or bKey),
                        }
                    end
                    return nil, nil
                end

                if not activeStep.NoToolRequired then
                    local usedBackup = false
                    local candidateTool = findToolByType(localPlr, char, activeStep.ToolType)
                    if candidateTool and not activeStep.IsClick and isSkillOnCooldown(localPlr, candidateTool, activeStep.Key) then
                        local bTool, bStep = tryResolveBackup()
                        if bTool and bStep then
                            tool = bTool
                            activeStep = bStep
                            usedBackup = true
                            currentSkill = activeStep.Label .. " (Dự phòng)"
                        else
                            lastReason = activeStep.Label .. " đang hồi chiêu (Bỏ qua)"
                            refreshUI()
                            continue
                        end
                    end
                    if not usedBackup then
                        tool = equipToolByType(localPlr, char, localHum, activeStep.ToolType, cfg.SlotDelay, heldKeys)
                        if (not tool or tool.Parent ~= char) and lastSlotKey then
                            tool = equipSlot(localPlr, char, localHum, lastSlotKey, cfg.SlotDelay, heldKeys)
                        end
                        if not tool or tool.Parent ~= char then
                            lastReason = activeStep.Label .. " chưa trang bị vũ khí (Bỏ qua)"
                            refreshUI()
                            continue
                        end
                        if not activeStep.IsClick and isSkillOnCooldown(localPlr, tool, activeStep.Key) then
                            local bTool, bStep = tryResolveBackup()
                            if bTool and bStep then
                                tool = bTool
                                activeStep = bStep
                                currentSkill = activeStep.Label .. " (Dự phòng)"
                            else
                                lastReason = activeStep.Label .. " đang hồi chiêu (Bỏ qua)"
                                refreshUI()
                                continue
                            end
                        end
                    end
                end

                lastReason = "Đang tung " .. activeStep.Label
                hudState.Running = true
                hudState.Title = string.upper(tostring(activeStep.Label or "SKILL"))
                hudState.Sub = nextStep and ("NEXT: " .. string.upper(nextLabel)) or ""
                hudState.LastAction = string.upper(tostring(activeStep.Label or "SKILL"))

                if activeStep.IsClick and activeStep.ToolType and string.lower(activeStep.ToolType) == "sword" and dist > 18 then
                    lastReason = activeStep.Label .. " quá xa (" .. string.format("%.0f", dist) .. "s -> Bỏ qua)"
                    refreshUI()
                    continue
                end

                activeComboToolType = activeStep.ToolType
                if cfg.SilentAim or cfg.FaceTargetOnCast then
                    local clampDist = (activeStep.Label == "SORU") and 95 or nil
                    updateSilentAim(tool or getEquippedTool(char), targetRoot, true, clampDist, activeStep.ToolType)
                end

                if not activeStep.NoToolRequired and not activeStep.IsClick then
                    waitNotBusy(char, cfg.FastComboMode and 0.08 or 0.25, shouldAbort, false)
                end

                local effectiveHold = activeStep.HoldDuration or 0
                if effectiveHold <= 0 and type(stepMeta) == "table" and stepMeta.Mode == "HOLD" and tonumber(stepMeta.Hold) then
                    effectiveHold = math.clamp(tonumber(stepMeta.Hold), 0.1, 8)
                end
                if effectiveHold <= 0 and activeStep.ToolType and string.lower(activeStep.ToolType) == "sword" and activeStep.Key == "X" then
                    effectiveHold = 0.18
                end

                if activeStep.IsClick then
                    inputAdapter.leftClick(char)
                    task.wait((activeStep.ToolType and string.lower(activeStep.ToolType) == "sword") and 0.04 or 0.02)
                elseif effectiveHold > 0 then
                    local isMochiVPullStep = (cfg.MochiVPull == true)
                        and activeStep.ToolType
                        and string.lower(activeStep.ToolType) == "fruit"
                        and activeStep.Key == "V"
                    inputAdapter.releaseSkill(activeStep.Key, heldKeys)
                    task.wait(0.02)
                    inputAdapter.pressSkill(activeStep.Key, heldKeys)
                    local holdStart = os.clock()
                    local holdEnd = holdStart + effectiveHold
                    local lastUiTick = holdStart
                    while os.clock() < holdEnd do
                        if shouldAbort() then
                            break
                        end
                        local lOk, _, lRootHold = isValidCharacter(localPlr.Character)
                        local tOk, _, tRoot = isValidCharacter(targetData.Model)
                        if not lOk or not tOk then
                            cancelRequested = true
                            lastReason = "Mục tiêu đã chết khi đang giữ chiêu"
                            break
                        end
                        local elapsedHold = os.clock() - holdStart
                        local grabWait = (effectiveHold >= 1.2) and 0.75 or math.max(0.55, effectiveHold * 0.55)
                        if isMochiVPullStep and elapsedHold >= grabWait and lRootHold and tRoot then
                            local destPos = lRootHold.Position + lRootHold.CFrame.LookVector * 5 + Vector3.new(0, 1.5, 0)
                            local pullAlpha = math.clamp((elapsedHold - grabWait) / 0.45, 0, 1)
                            local pullPos = tRoot.Position:Lerp(destPos, pullAlpha)
                            mochiPullOverridePos = pullPos
                            if cfg.SilentAim then
                                silentMouse.Owner = "AutoCombo"
                                silentMouse.Active = true
                                silentMouse.TargetPos = pullPos
                                silentMouse.TargetPart = nil
                                silentMouse.OriginPos = lRootHold.Position
                                if bfMouseTable and genv.__KENZI_BF_MOUSE_PROXY ~= true then
                                    bfMouseTable.Hit = buildAimCFrame(pullPos, lRootHold.Position)
                                    bfMouseTable.Target = nil
                                end
                            end
                            local eqTool = getEquippedTool(localPlr.Character)
                            local mousePosVal = eqTool and eqTool:FindFirstChild("MousePos")
                            if mousePosVal and mousePosVal:IsA("Vector3Value") then
                                mousePosVal.Value = pullPos
                            end
                        elseif (cfg.SilentAim or cfg.FaceTargetOnCast) and tRoot then
                            mochiPullOverridePos = nil
                            updateSilentAim(getEquippedTool(localPlr.Character), tRoot, true)
                        end
                        local remaining = holdEnd - os.clock()
                        currentSkill = string.format("%s (%.1fs)", activeStep.Key, math.max(0, remaining))
                        hudState.Title = string.format("%s (HOLD %.1fs)", string.upper(tostring(activeStep.Label or activeStep.Key)), math.max(0, remaining))
                        if (os.clock() - lastUiTick) >= 0.20 then
                            lastUiTick = os.clock()
                            refreshUI()
                        end
                        task.wait(math.min(0.04, math.max(0.01, remaining)))
                    end
                    mochiPullOverridePos = nil
                    local tOkEnd, _, tRootEnd = isValidCharacter(targetData.Model)
                    if not isMochiVPullStep and (cfg.SilentAim or cfg.FaceTargetOnCast) and tOkEnd and tRootEnd then
                        updateSilentAim(getEquippedTool(localPlr.Character), tRootEnd, true)
                    end
                    inputAdapter.releaseSkill(activeStep.Key, heldKeys)
                    inputAdapter.postReleaseGuard(activeStep.Key, heldKeys, localPlr, tool)
                else
                    local prevCastTimer = bfGlobalTable and bfGlobalTable.castTimer or nil
                    local function tapSkillKey()
                        inputAdapter.tapSkill(activeStep.Key, heldKeys, localPlr, tool)
                    end

                    local function isSkillStarted()
                        local busyV = char and char:FindFirstChild("Busy")
                        if busyV and busyV:IsA("BoolValue") and busyV.Value then
                            return true
                        end
                        local holdV = tool and tool:FindFirstChild("Holding")
                        if holdV and holdV:IsA("BoolValue") and holdV.Value then
                            return true
                        end
                        if bfGlobalTable and bfGlobalTable.busy ~= false and bfGlobalTable.busy ~= nil then
                            return true
                        end
                        if bfGlobalTable and bfGlobalTable.castTimer ~= nil and bfGlobalTable.castTimer ~= prevCastTimer then
                            return true
                        end
                        if tool and isSkillOnCooldown(localPlr, tool, activeStep.Key) then
                            return true
                        end
                        return false
                    end

                    local function refreshTapAim()
                        if not (cfg.SilentAim or cfg.FaceTargetOnCast) then
                            return
                        end
                        local tOkTap, _, tRootTap = isValidCharacter(targetData.Model)
                        if tOkTap and tRootTap then
                            local clampTap = (activeStep.Label == "SORU") and 95 or nil
                            updateSilentAim(tool or getEquippedTool(localPlr.Character), tRootTap, true, clampTap, activeStep.ToolType)
                        end
                    end

                    refreshTapAim()
                    tapSkillKey()
                    refreshTapAim()

                    if not activeStep.NoToolRequired and tool then
                        for retryAttempt = 1, 2 do
                            local verifyEnd = os.clock() + math.clamp(0.14 + getLivePingSec(), 0.14, 0.35)
                            local started = isSkillStarted()
                            while not started and os.clock() < verifyEnd do
                                if shouldAbort() then
                                    break
                                end
                                refreshTapAim()
                                RunService.Heartbeat:Wait()
                                started = isSkillStarted()
                            end
                            if started or shouldAbort() then
                                break
                            end
                            local tOkRetry, _, tRootRetry = isValidCharacter(targetData.Model)
                            local lOkRetry, lHumRetry = isValidCharacter(localPlr.Character)
                            if not (tOkRetry and tRootRetry and lOkRetry and lHumRetry) then
                                break
                            end
                            if tool.Parent ~= localPlr.Character then
                                tool = equipToolByType(localPlr, localPlr.Character, lHumRetry, activeStep.ToolType, cfg.SlotDelay, heldKeys)
                            else
                                task.wait(0.03)
                            end
                            refreshTapAim()
                            if tool and tool.Parent == localPlr.Character
                                and not isSkillOnCooldown(localPlr, tool, activeStep.Key)
                                and not isSkillStarted() then
                                tapSkillKey()
                                refreshTapAim()
                            else
                                break
                            end
                        end
                    end
                end

                local waitedBusy = 0
                if not activeStep.NoToolRequired and not activeStep.IsClick then
                    local busyMax = cfg.SmartDelay and (cfg.FastComboMode and 0.90 or 2.20) or (cfg.FastComboMode and 0.55 or 1.20)
                    waitedBusy = waitNotBusy(char, busyMax, shouldAbort, cfg.FastComboMode) or 0
                end
                refreshUI()

                if type(stepMeta) == "table" and tonumber(stepMeta.Jumps) and tonumber(stepMeta.Jumps) > 0 then
                    local jumpCount = math.clamp(math.floor(tonumber(stepMeta.Jumps) or 0), 0, 5)
                    waitNotBusy(char, isMobileClient and 0.25 or 0.45, shouldAbort, isMobileClient)
                    if not isMobileClient then
                        inputAdapter.releaseSkill("SPACE", heldKeys)
                    end
                    task.wait()
                    for j = 1, jumpCount do
                        if shouldAbort() then
                            break
                        end
                        local lOkJ, lHumJ, lRootJ = isValidCharacter(localPlr.Character)
                        if not lOkJ or not lHumJ or not lRootJ then
                            break
                        end
                        inputAdapter.jump(localPlr, lHumJ, lRootJ, heldKeys)

                        if j < jumpCount then
                            task.wait(isMobileClient and 0.18 or 0.22)
                        else
                            task.wait(isMobileClient and 0.08 or 0.10)
                        end
                    end
                    -- Cập nhật lại tọa độ Silent Aim ngay sau khi nhảy xong để chiêu kế tiếp không bắn lệch
                    local tOkPostJ, _, tRootPostJ = isValidCharacter(targetData.Model)
                    if tOkPostJ and tRootPostJ and (cfg.SilentAim or cfg.FaceTargetOnCast) then
                        updateSilentAim(getEquippedTool(localPlr.Character), tRootPostJ, true)
                    end
                end

                if type(stepMeta) == "table" and not shouldAbort() then
                    local slotExtra = blockMetaTable and type(blockMetaTable.ExtraActions) == "table" and blockMetaTable.ExtraActions or nil
                    local wantV3 = (stepMeta.raceV3 == true) and (not slotExtra or slotExtra.RaceV3 == true)
                    local wantSoru = (stepMeta.soruAim == true) and (not slotExtra or slotExtra.SoruAim == true)
                    local wantM1 = (stepMeta.m1 == true) and (not slotExtra or slotExtra.BlockM1 == true)

                    if wantV3 and not shouldAbort() then
                        local tAliveV3, _, tRootV3 = isValidCharacter(targetData.Model)
                        if tAliveV3 and tRootV3 then
                            inputAdapter.pressSkill("T", heldKeys)
                            task.wait(0.04)
                            inputAdapter.releaseSkill("T", heldKeys)
                            if wantSoru or wantM1 then
                                task.wait(0.03)
                            end
                        end
                    end

                    if wantSoru and not shouldAbort() then
                        waitNotBusy(localPlr.Character, 0.18, shouldAbort, false)
                        local tAliveS, _, tRootS = isValidCharacter(targetData.Model)
                        if tAliveS and tRootS then
                            updateSilentAim(getEquippedTool(localPlr.Character), tRootS, true, 95)
                            inputAdapter.pressSkill("R", heldKeys)
                            task.wait(0.06)
                            local tAliveS2, _, tRootS2 = isValidCharacter(targetData.Model)
                            if tAliveS2 and tRootS2 then
                                updateSilentAim(getEquippedTool(localPlr.Character), tRootS2, true, 95)
                            end
                            inputAdapter.releaseSkill("R", heldKeys)
                            task.wait(0.05)
                            if wantM1 then
                                task.wait(0.04)
                            end
                        end
                    end

                    if wantM1 and not shouldAbort() then
                        waitNotBusy(localPlr.Character, 0.25, shouldAbort, false)
                        local tAliveM1, _, tRootM1 = isValidCharacter(targetData.Model)
                        local lOkM1, lHumM1 = isValidCharacter(localPlr.Character)
                        if tAliveM1 and tRootM1 and lOkM1 and lHumM1 and not shouldAbort() then
                            local eqM1 = getEquippedTool(localPlr.Character)
                            if not eqM1 and activeStep.ToolType and not activeStep.NoToolRequired then
                                eqM1 = equipToolByType(localPlr, localPlr.Character, lHumM1, activeStep.ToolType, cfg.SlotDelay, heldKeys)
                            end
                            if cfg.SilentAim or cfg.FaceTargetOnCast then
                                updateSilentAim(eqM1, tRootM1, true)
                            end
                            inputAdapter.leftClick(localPlr.Character)
                            task.wait(0.05)
                            local busyM1 = localPlr.Character and localPlr.Character:FindFirstChild("Busy")
                            local isBusyM1 = busyM1 and busyM1:IsA("BoolValue") and busyM1.Value
                            if not isBusyM1 and not shouldAbort() then
                                inputAdapter.leftClick(localPlr.Character)
                                task.wait(0.04)
                            end
                        end
                    end
                end

                local aliveAfter = isValidCharacter(targetData.Model)
                if not aliveAfter then
                    lastReason = "Đã hạ gục mục tiêu"
                    break
                end

                local customDelay = (type(blockMetaTable) == "table" and type(blockMetaTable.Delays) == "table" and tonumber(blockMetaTable.Delays[i]))
                    or (type(genv.__KENZI_CUSTOM_STEP_DELAYS) == "table" and tonumber(genv.__KENZI_CUSTOM_STEP_DELAYS[i]))
                    or nil
                local waitSec
                if cfg.SmartDelay then
                    local switchingTool = nextStep and nextStep.ToolType and (nextStep.ToolType ~= activeStep.ToolType)
                    local livePing = getLivePingSec()
                    local minSafe = activeStep.NoToolRequired and 0.025
                        or (switchingTool and math.max(0.055, livePing * 0.65) or math.max(0.035, livePing * 0.45))
                    local targetManual = customDelay or math.max(0.01, cfg.StepDelay)
                    local remaining = math.max(minSafe, targetManual - waitedBusy)
                    waitSec = jitterWait(remaining, 0.10, minSafe)
                else
                    waitSec = customDelay and jitterWait(customDelay, 0.14, 0.01)
                        or (activeStep.NoToolRequired and jitterWait(0.022, 0.15, 0.016))
                        or jitterWait(math.max(0.01, cfg.StepDelay), 0.14, 0.01)
                end
                hudState.Title = nextStep
                    and string.format("%s %.2fs → %s", cfg.SmartDelay and "SMART" or "WAIT", waitSec, string.upper(nextLabel))
                    or "FINISHING COMBO..."
                hudState.Sub = ""
                task.wait(waitSec)
            end
        end

        releaseAllHeldKeys(heldKeys)
        clearOwnedSilentMouse()
        Core.RestoreAutoRotate()
        clearStaleBusyIfNotHolding(localPlr.Character)
        if myRunId == comboRunId then
            comboRunning = false
            activeComboTargetModel = nil
        activeComboTargetPlayer = nil
            activeComboToolType = nil
            mochiPullOverridePos = nil
            genv.__KENZI_COMBO_RUNNING = false
            activeComboThread = nil
            cancelRequested = false
            currentSkill = "-"
            stepIdx = 0
            state = "SẴN SÀNG"
            if lastReason:find("Đang tung") or lastReason:find("Đang rút") then
                lastReason = "Hoàn thành combo"
            end
            local hudStateEnd = genv.__KENZI_COMBO_HUD_STATE
            if type(hudStateEnd) == "table" then
                hudStateEnd.Running = false
                hudStateEnd.Title = "IDLE"
                local lastAct = hudStateEnd.LastAction
                hudStateEnd.Sub = (lastAct and #lastAct > 0)
                    and ("LAST: " .. lastAct .. " — " .. string.upper(lastReason))
                    or "READY"
            end
            uiDirty = true
            refreshUI()
        end
    end

    local lastToggleAt = 0
    local function toggleCombo(triggerSource)
        if Core.State.Disposed then
            return
        end
        local now = os.clock()
        if (now - lastToggleAt) < 0.15 then
            return
        end
        lastToggleAt = now
        if comboRunning then
            stopCombo("Đã dừng bằng phím Macro")
            return
        end

        local activeSeq = getActiveSequenceText()
        local parsed = parseSequence(activeSeq)
        if #parsed == 0 then
            lastReason = "Chuỗi chiêu trống"
            uiDirty = true
            refreshUI()
            Components.Notify(Library, Core, "Macro Combo", "Chưa có chiêu nào! Hãy nhập Chuỗi chiêu tùy chỉnh hoặc Áp dụng từ Tạo Combo Riêng.", 2)
            return
        end

        local localAlive, _, localRoot = isValidCharacter(localPlr.Character)
        if not localAlive or not localRoot then
            lastReason = "Nhân vật đã chết"
            uiDirty = true
            refreshUI()
            return
        end

        if cfg.RequirePvPCheck and not isPvpReady(localPlr, localPlr.Character, localRoot, true) then
            lastReason = "Bạn chưa bật PvP hoặc đang trong Vùng An Toàn"
            state = "TẮT PVP / VÙNG AN TOÀN"
            uiDirty = true
            refreshUI()
            Components.Notify(Library, Core, "Macro Combo", lastReason, 2)
            return
        end

        local tgt, dist = nil, nil
        local pinnedId = genv.__KENZI_PINNED_TARGET_USERID
        if pinnedId ~= nil then
            tgt, dist = findBestTarget(cfg.ComboRange)
            if not tgt then
                local pinnedPlr = Players:GetPlayerByUserId(pinnedId)
                local pChar = pinnedPlr and pinnedPlr.Character
                local pOk, _, pRoot = isValidCharacter(pChar)
                if pOk and pRoot then
                    local pDist = (localRoot.Position - pRoot.Position).Magnitude
                    lastReason = string.format("Mục tiêu ghim (%s) ở xa (%.0f / %d studs)", pinnedPlr.Name, pDist, cfg.ComboRange)
                else
                    lastReason = "Mục tiêu ghim không khả dụng"
                end
                uiDirty = true
                refreshUI()
                Components.Notify(Library, Core, "Macro Combo", lastReason, 2)
                return
            end
        else
            if cfg.TargetPriority == "Máu thấp nhất" or cfg.TargetPriority == "Closest To Crosshair" then
                tgt, dist = findBestTarget(cfg.ComboRange)
                if not tgt then
                    tgt, dist = getAimbotLockCandidate(cfg.ComboRange)
                end
            else
                tgt, dist = getAimbotLockCandidate(cfg.ComboRange)
                if not tgt then
                    tgt, dist = findBestTarget(cfg.ComboRange)
                end
            end
        end
        if not tgt or not dist then
            lastReason = string.format("Không có mục tiêu trong %d studs", cfg.ComboRange)
            uiDirty = true
            refreshUI()
            Components.Notify(Library, Core, "Macro Combo", lastReason, 2)
            return
        end

        currentTarget = tgt
        currentDist = dist
        lastReason = "Đã kích hoạt (" .. tostring(triggerSource or "Macro") .. ")"
        comboRunId += 1
        local myRunId = comboRunId
        activeComboThread = task.spawn(function()
            local okExec, errExec = pcall(executeCombo, tgt, myRunId)
            if not okExec and myRunId == comboRunId then
                comboRunning = false
                activeComboTargetModel = nil
                activeComboTargetPlayer = nil
                activeComboToolType = nil
                mochiPullOverridePos = nil
                genv.__KENZI_COMBO_RUNNING = false
                activeComboThread = nil
                clearOwnedSilentMouse()
                releaseAllHeldKeys(heldKeys)
                clearStaleBusyIfNotHolding(localPlr.Character)
                Core.RestoreAutoRotate()
                lastReason = "Lỗi combo: " .. tostring(errExec)
                state = "SẴN SÀNG"
                uiDirty = true
                refreshUI()
            end
        end)
    end

    Core.Connect(localPlr.CharacterAdded, function(newChar)
        comboRunId += 1
        cancelRequested = true
        comboRunning = false
        activeComboTargetModel = nil
        activeComboTargetPlayer = nil
        activeComboToolType = nil
        mochiPullOverridePos = nil
        genv.__KENZI_COMBO_RUNNING = false
        if activeComboThread and coroutine.status(activeComboThread) ~= "dead" then
            pcall(task.cancel, activeComboThread)
        end
        activeComboThread = nil
        releaseAllHeldKeys(heldKeys)
        clearOwnedSilentMouse()
        if bfGlobalTable then
            bfGlobalTable.busy = false
        end
        clearStaleBusyIfNotHolding(newChar)
        Core.RestoreAutoRotate()
        state = "SẴN SÀNG"
        currentSkill = "-"
        stepIdx = 0
        uiDirty = true
        refreshUI()
    end)

    genv.__KENZI_TRIGGER_COMBO = function()
        toggleCombo("MobileButton")
    end

    local lastComboPvpCheckAt = 0
    local lastComboPvpModel = nil
    local cachedComboPvpOk = true

    -- RenderStepped: CHỈ bật Silent Aim khi đang COMBO_RUNNING (manual trigger)
    Core.Connect(RunService.RenderStepped, function()
        if Core.State.Disposed then
            return
        end

        if not comboRunning and not cfg.TargetESP then
            if silentMouse.Owner == "AutoCombo" then
                clearOwnedSilentMouse()
            end
            if tracerLine and tracerLine.Visible then tracerLine.Visible = false end
            if predictCircle and predictCircle.Visible then predictCircle.Visible = false end
            if guiTracerFrame and guiTracerFrame.Visible then guiTracerFrame.Visible = false end
            if guiPredictFrame and guiPredictFrame.Visible then guiPredictFrame.Visible = false end
            return
        end

        local tgt = currentTarget
        local tRoot = tgt and tgt.Root
        local validTgt = tRoot and tRoot.Parent and tgt.Humanoid and tgt.Humanoid.Health > 0

        if comboRunning and activeComboTargetModel and activeComboTargetModel.Parent then
            local cAlive, _, cRoot = isValidCharacter(activeComboTargetModel)
            if cAlive and cRoot then
                local pvpOk = true
                if cfg.RequirePvPCheck then
                    local now = os.clock()
                    if lastComboPvpModel ~= activeComboTargetModel or (now - lastComboPvpCheckAt) >= 0.20 then
                        lastComboPvpModel = activeComboTargetModel
                        lastComboPvpCheckAt = now
                        local lRootCheck = localPlr.Character and localPlr.Character:FindFirstChild("HumanoidRootPart")
                        if not isPvpReady(localPlr, localPlr.Character, lRootCheck, true) then
                            cachedComboPvpOk = false
                        elseif activeComboTargetPlayer and not isPvpReady(activeComboTargetPlayer, activeComboTargetModel, cRoot, false) then
                            cachedComboPvpOk = false
                        else
                            cachedComboPvpOk = true
                        end
                    end
                    pvpOk = cachedComboPvpOk
                end
                if pvpOk then
                    tRoot = cRoot
                    validTgt = true
                else
                    validTgt = false
                end
            else
                validTgt = false
            end
        else
            lastComboPvpModel = nil
            lastComboPvpCheckAt = 0
            cachedComboPvpOk = true
        end

        local lRoot = localPlr.Character and localPlr.Character:FindFirstChild("HumanoidRootPart")
        local needPredict = validTgt and (comboRunning or (cfg.TargetESP and cfg.PredictMovement))
        local predictedAimPos = needPredict and getPredictedPos(tRoot, cfg.PredictMovement, lRoot, cfg.PredictStrength, comboRunning and activeComboToolType or nil) or nil

        local isPullOverride = (comboRunning and mochiPullOverridePos ~= nil)
        local finalAimPos = isPullOverride and mochiPullOverridePos or predictedAimPos
        if validTgt and cfg.SilentAim and comboRunning and finalAimPos then
            local originPos = lRoot and lRoot.Position or nil
            local aimCf = buildAimCFrame(finalAimPos, originPos)
            silentMouse.Owner = "AutoCombo"
            silentMouse.Active = true
            silentMouse.TargetPos = finalAimPos
            silentMouse.TargetPart = isPullOverride and nil or tRoot
            silentMouse.OriginPos = originPos
            if bfMouseTable and genv.__KENZI_BF_MOUSE_PROXY ~= true then
                bfMouseTable.Hit = aimCf
                bfMouseTable.Target = isPullOverride and nil or tRoot
            end
            local eqNow = getEquippedTool(localPlr.Character)
            if eqNow then
                local mpv = eqNow:FindFirstChild("MousePos")
                if mpv and mpv:IsA("Vector3Value") then
                    mpv.Value = finalAimPos
                end
                local mcf = eqNow:FindFirstChild("Mouse")
                if mcf and mcf:IsA("CFrameValue") then
                    mcf.Value = aimCf
                end
            end
            if cfg.FaceTargetOnCast and lRoot then
                Core.FaceTargetSafe(localPlr.Character, lRoot, finalAimPos, isMobileClient and 0.85 or 0.55)
            end
        elseif silentMouse.Owner == "AutoCombo" or (not comboRunning and not genv.__KENZI_AIMBOT_ACTIVE) then
            clearOwnedSilentMouse()
        end

        if tracerLine or predictCircle or guiTracerFrame or guiPredictFrame then
            if cfg.TargetESP and validTgt and tRoot then
                local cam = Workspace.CurrentCamera
                if cam then
                    local vpPos, onScreen = cam:WorldToViewportPoint(tRoot.Position)
                    local tracerColor = (currentDist and currentDist <= cfg.ComboRange)
                        and Color3.fromRGB(46, 229, 157)
                        or Color3.fromRGB(0, 229, 255)
                    local vpSize = cam.ViewportSize
                    local fromVec = Vector2.new(vpSize.X * 0.5, vpSize.Y * 0.88)

                    if tracerLine then
                        if onScreen and vpPos.Z > 0 then
                            tracerLine.From = fromVec
                            tracerLine.To = Vector2.new(vpPos.X, vpPos.Y)
                            tracerLine.Color = tracerColor
                            tracerLine.Visible = true
                        else
                            tracerLine.Visible = false
                        end
                    elseif guiTracerFrame then
                        if onScreen and vpPos.Z > 0 then
                            local toVec = Vector2.new(vpPos.X, vpPos.Y)
                            local delta = toVec - fromVec
                            local mid = (fromVec + toVec) * 0.5
                            guiTracerFrame.Position = UDim2.fromOffset(mid.X, mid.Y)
                            guiTracerFrame.Size = UDim2.fromOffset(math.max(1, delta.Magnitude), 2)
                            guiTracerFrame.Rotation = math.deg(math.atan2(delta.Y, delta.X))
                            guiTracerFrame.BackgroundColor3 = tracerColor
                            guiTracerFrame.Visible = true
                        else
                            guiTracerFrame.Visible = false
                        end
                    end

                    if predictCircle then
                        if cfg.PredictMovement and predictedAimPos then
                            local pVp, pOn = cam:WorldToViewportPoint(predictedAimPos)
                            if pOn and pVp.Z > 0 then
                                predictCircle.Position = Vector2.new(pVp.X, pVp.Y)
                                predictCircle.Visible = true
                            else
                                predictCircle.Visible = false
                            end
                        else
                            predictCircle.Visible = false
                        end
                    elseif guiPredictFrame then
                        if cfg.PredictMovement and predictedAimPos then
                            local pVp, pOn = cam:WorldToViewportPoint(predictedAimPos)
                            if pOn and pVp.Z > 0 then
                                guiPredictFrame.Position = UDim2.fromOffset(pVp.X, pVp.Y)
                                guiPredictFrame.Visible = true
                            else
                                guiPredictFrame.Visible = false
                            end
                        else
                            guiPredictFrame.Visible = false
                        end
                    end
                else
                    if tracerLine then tracerLine.Visible = false end
                    if predictCircle then predictCircle.Visible = false end
                    if guiTracerFrame then guiTracerFrame.Visible = false end
                    if guiPredictFrame then guiPredictFrame.Visible = false end
                end
            else
                if tracerLine then tracerLine.Visible = false end
                if predictCircle then predictCircle.Visible = false end
                if guiTracerFrame then guiTracerFrame.Visible = false end
                if guiPredictFrame then guiPredictFrame.Visible = false end
            end
        end
    end)

    -- UI Controls
    Components.Section(tab, Core, "Macro Keybind")

    local keybindDesc = isMobileClient
        and "Mobile dùng nút COMBO nổi trên màn hình (Đổi phím chỉ dùng trên PC)"
        or "Bấm lần 1 để chạy combo, bấm lần 2 để hủy ngay (Mặc định: F6)"
    local triggerKeybind = Components.Keybind(tab, Core, "Phím Kích Hoạt Combo", keybindDesc, cfg.TriggerKey, function()
        if isMobileClient then
            return
        end
        toggleCombo("Phím Macro")
    end)
    if triggerKeybind and type(triggerKeybind.OnChanged) == "function" then
        triggerKeybind:OnChanged(function(newKey)
            cfg.TriggerKey = tostring(newKey or "F6")
            saveCfg()
            uiDirty = true
        end)
    end

    Components.Section(tab, Core, "Combo")

    local savedComboOptions = loadSavedCombosFromBuilder()
    if not savedComboMap[cfg.SavedCombo] then
        cfg.SavedCombo = "Không có"
    end
    savedComboDropdown = Components.Dropdown(tab, Core, "Combo đã lưu", "Chọn 'Không có' để chạy Chuỗi chiêu tùy chỉnh, hoặc chọn combo đã lưu", savedComboOptions, cfg.SavedCombo, function(selected)
        cfg.SavedCombo = tostring(selected or "Không có")
        totalSteps = #parseSequence(getActiveSequenceText())
        saveCfg()
        uiDirty = true
    end)


    -- KenZi: chon combo co san de ap dung nhanh vao chuoi chieu
    local kenziPresetByName = {}
    local kenziPresetOptions = { "Chọn combo sẵn..." }
    for _, preset in ipairs((type(Core.KenZiPresets) == "table") and Core.KenZiPresets or {}) do
        local presetName = tostring(preset.Name or "Preset")
        kenziPresetByName[presetName] = preset
        table.insert(kenziPresetOptions, presetName)
    end
    local selectedKenZiPreset = nil

    Components.Dropdown(tab, Core, "Combo Sẵn (KenZi)", "Flame, Flame V2, Kabucha, CDK, God Human và nhiều combo khác", kenziPresetOptions, kenziPresetOptions[1], function(selected)
        selectedKenZiPreset = kenziPresetByName[tostring(selected or "")] or nil
    end)

    Components.Button(tab, Core, "Áp Dụng Combo Sẵn", "Đưa combo mẫu vào chuỗi chiêu đang chạy ngay lập tức", function()
        local preset = selectedKenZiPreset or kenziPresetByName[kenziPresetOptions[2]]
        if not preset then
            Components.Notify(Library, Core, "Combo Sẵn", "Chưa chọn combo mẫu nào!", 2)
            return
        end
        local seqText, presetDelays, presetMeta = Core.BuildKenZiPresetPayload(preset)
        if type(seqText) ~= "string" or #seqText == 0 then
            Components.Notify(Library, Core, "Combo Sẵn", "Combo mẫu không có bước nào!", 2)
            return
        end
        cfg.SavedCombo = "Không có"
        cfg.SequenceText = seqText
        lastSyncedSeqText = seqText
        genv.__KENZI_CUSTOM_STEP_DELAYS = presetDelays
        genv.__KENZI_CUSTOM_BLOCK_META = presetMeta
        if savedComboDropdown and type(savedComboDropdown.Set) == "function" then
            pcall(function()
                savedComboDropdown:Set("Không có", true)
            end)
        end
        if sequenceInput and type(sequenceInput.Set) == "function" then
            pcall(function()
                sequenceInput:Set(seqText, true)
            end)
        end
        totalSteps = #parseSequence(seqText)
        saveCfg()
        uiDirty = true
        Components.Notify(Library, Core, "Combo Sẵn (KenZi)", string.format("Đã áp dụng %s (%d bước)!", tostring(preset.Name), #presetDelays), 3)
    end)

    sequenceInput = Components.Input(tab, Core, "Chuỗi Chiêu Tùy Chỉnh", "Tự đồng bộ với Tạo Combo Riêng (VD: Gun:Z, Fruit:M1, SORU, Sword:X)", "Nhập chuỗi chiêu...", cfg.SequenceText, function(text)
        if type(text) == "string" then
            cfg.SequenceText = text
            totalSteps = #parseSequence(getActiveSequenceText())
            if text ~= lastSyncedSeqText then
                genv.__KENZI_CUSTOM_STEP_DELAYS = nil
                genv.__KENZI_CUSTOM_BLOCK_META = nil
            end
            saveCfg()
            uiDirty = true
        end
    end)

    Components.Slider(tab, Core, "Độ Trễ Giữa Chiêu (s)", "Thời gian chờ giữa mỗi kỹ năng", 0.01, 4.0, cfg.StepDelay, 0.01, function(v)
        cfg.StepDelay = v
        saveCfg()
    end)

    Components.Slider(tab, Core, "Độ Trễ Đổi Vũ Khí (s)", "Thời gian chờ tối đa khi đổi vũ khí/slot", 0.04, 0.5, cfg.SlotDelay, 0.01, function(v)
        cfg.SlotDelay = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Combo Nhanh / Bỏ Chờ Busy", "Tắt để đợi hết hoạt ảnh khống chế/ra đòn (khuyên dùng cho combo khống chế)", cfg.FastComboMode, function(v)
        cfg.FastComboMode = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Smart Delay (Tự Động Căn Chiêu)", "Tự đợi hết khóa chiêu với chiêu dài, bắn nhanh với chiêu không khóa và vẫn giữ độ trễ (s) bạn chỉnh", cfg.SmartDelay, function(v)
        cfg.SmartDelay = v
        saveCfg()
    end)

    Components.Section(tab, Core, "Chọn Mục Tiêu & Phạm Vi")

    Components.Dropdown(tab, Core, "Ưu Tiên Mục Tiêu", "Ưu tiên mục tiêu gần nhất, gần tâm chuột hoặc máu thấp nhất", {
        "Nearest",
        "Closest To Crosshair",
        "Máu thấp nhất",
    }, cfg.TargetPriority, function(selected)
        cfg.TargetPriority = selected
        saveCfg()
        uiDirty = true
    end)

    Components.Dropdown(tab, Core, "Chế Độ Mục Tiêu", "Chỉ người chơi đối địch hoặc bao gồm Enemy NPC", {
        "Players Only",
        "Players + Enemies (NPC)",
    }, cfg.TargetMode, function(selected)
        cfg.TargetMode = selected
        saveCfg()
        uiDirty = true
    end)

    Components.Slider(tab, Core, "Phạm Vi Quét (studs)", "Phạm vi hiển thị thông tin & ESP mục tiêu", 20, 1000, cfg.DetectionRange, 5, function(v)
        cfg.DetectionRange = v
        saveCfg()
        uiDirty = true
    end)

    Components.Slider(tab, Core, "Tầm Combo (studs)", "Khoảng cách tối đa cho phép khi kích hoạt combo", 5, 300, cfg.ComboRange, 5, function(v)
        cfg.ComboRange = v
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Bỏ Qua Đồng Đội / Ally", "Bỏ qua đồng đội (Hải Quân hoặc Ally trong Blox Fruits)", cfg.IgnoreTeammates, function(v)
        cfg.IgnoreTeammates = v
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Kiểm Tra PvP & Vùng An Toàn", "Không combo nếu bạn hoặc địch chưa bật PvP hoặc đang ở trong vùng an toàn", cfg.RequirePvPCheck, function(v)
        cfg.RequirePvPCheck = v
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Hủy Khi Mất Mục Tiêu", "Hủy combo nếu mục tiêu chết, thoát hoặc ra ngoài phạm vi", cfg.CancelOnTargetLost, function(v)
        cfg.CancelOnTargetLost = v
        saveCfg()
    end)

    Components.Section(tab, Core, "Ngắm Ẩn, Dự Đoán & Hiển Thị")

    Components.Toggle(tab, Core, "Ngắm Ẩn (Không Xoay Camera)", "Chiêu tự bay đúng hướng địch, không xoay Camera", cfg.SilentAim, function(v)
        cfg.SilentAim = v
        if not v then
            clearOwnedSilentMouse()
        end
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Dự Đoán Hướng Địch", "Đoán hướng chạy/lướt & độ cong di chuyển của địch để đón đầu chiêu", cfg.PredictMovement, function(v)
        cfg.PredictMovement = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Kéo Địch Mochi V2 (Fruit:V)", "Khi giữ Fruit:V (HOLD), tự kéo địch về phía trước mặt bạn (không ảnh hưởng chiêu khác)", cfg.MochiVPull, function(v)
        cfg.MochiVPull = v
        saveCfg()
    end)

    Components.Slider(tab, Core, "Độ Mạnh Dự Đoán", "Độ mạnh đón đầu hướng địch (1.0 = cân bằng, 1.4+ = bắt địch lướt nhanh)", 0.4, 2.0, cfg.PredictStrength, 0.1, function(v)
        cfg.PredictStrength = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Xoay Mặt Về Địch Khi Tung Chiêu", "Xoay hướng nhân vật về phía địch lúc tung chiêu (không xoay Camera)", cfg.FaceTargetOnCast, function(v)
        cfg.FaceTargetOnCast = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "ESP Mục Tiêu & Đường Kẻ", "Hiện Highlight, tên/máu và đường kẻ chỉ tới mục tiêu", cfg.TargetESP, function(v)
        cfg.TargetESP = v
        if not v then
            clearESP()
        end
        saveCfg()
        uiDirty = true
    end)

    -- Passive target-preview, periodic Auto Buso Haki (0.75s), & UI refresh loop
    Core.SpawnTask(function()
        local busoAccum = 0
        local wasRunning = false
        local lastComboEndAt = -10
        local lastTargetModel = nil
        while not Core.State.Disposed do
            if not comboRunning then
                if wasRunning then
                    wasRunning = false
                    lastComboEndAt = os.clock()
                    uiDirty = true
                end
                if cfg.TargetESP then
                    local tgt, dist = nil, nil
                    local pinnedId = genv.__KENZI_PINNED_TARGET_USERID
                    if pinnedId ~= nil then
                        tgt, dist = findBestTarget(math.max(cfg.DetectionRange, 2500))
                    else
                        local preferCustomPrio = (cfg.TargetPriority == "Máu thấp nhất" or cfg.TargetPriority == "Closest To Crosshair")
                        if preferCustomPrio then
                            tgt, dist = findBestTarget(cfg.DetectionRange)
                        else
                            tgt, dist = getAimbotLockCandidate(cfg.ComboRange)
                            if not tgt and currentTarget and (os.clock() - lastComboEndAt) <= 2.0 then
                                -- Grace sau combo: giữ mục tiêu cũ, không nhảy sang người đứng cạnh
                                local aliveC, _, rootC = isValidCharacter(currentTarget.Model)
                                local lAliveC, _, lRootC = isValidCharacter(localPlr.Character)
                                if aliveC and rootC and lAliveC and lRootC then
                                    local dC = (lRootC.Position - rootC.Position).Magnitude
                                    if dC <= cfg.DetectionRange * 1.15
                                        and (not cfg.RequirePvPCheck or not currentTarget.Player
                                            or isPvpReady(currentTarget.Player, currentTarget.Model, rootC, false)) then
                                        tgt, dist = currentTarget, dC
                                    end
                                end
                            end
                            if not tgt then
                                tgt, dist = findBestTarget(cfg.DetectionRange)
                            end
                        end
                    end
                    local newModel = tgt and tgt.Model or nil
                    if newModel ~= lastTargetModel then
                        lastTargetModel = newModel
                        uiDirty = true
                    end
                    currentTarget = tgt
                    currentDist = dist
                else
                    if currentTarget ~= nil or currentDist ~= nil or lastTargetModel ~= nil then
                        currentTarget = nil
                        currentDist = nil
                        lastTargetModel = nil
                        uiDirty = true
                    end
                end
                if uiDirty then
                    uiDirty = false
                    refreshUI()
                end
            else
                wasRunning = true
                if uiDirty then
                    uiDirty = false
                    refreshUI()
                end
            end
            busoAccum += 0.25
            if busoAccum >= 0.75 then
                busoAccum = 0
                local lChar = localPlr.Character
                local hasBusoNow = lChar ~= nil and (
                    lChar:FindFirstChild("HasBuso") ~= nil
                    or lChar:GetAttribute("HasBuso") == true
                    or lChar:GetAttribute("Buso") == true
                    or localPlr:GetAttribute("HasBuso") == true
                )
                if comboRunning or not hasBusoNow then
                    ensureBusoHaki()
                end
            end
            task.wait(0.25)
        end
    end)

    local cleanedUp = false
    Core.OnCleanup(function()
        if cleanedUp then
            return
        end
        cleanedUp = true
        comboRunId += 1
        cancelRequested = true
        comboRunning = false
        activeComboTargetModel = nil
        activeComboTargetPlayer = nil
        activeComboToolType = nil
        mochiPullOverridePos = nil
        if activeComboThread and coroutine.status(activeComboThread) ~= "dead" then
            pcall(task.cancel, activeComboThread)
        end
        activeComboThread = nil
        pcall(releaseAllHeldKeys, heldKeys)
        clearOwnedSilentMouse()
        pcall(function()
            RunService:UnbindFromRenderStep("KENZI_SilentAimPost")
        end)
        genv.__KENZI_COMBO_RUNNING = nil
        genv.__KENZI_TRIGGER_COMBO = nil
        genv.__KENZI_INDEX_HANDLER = nil
        genv.__KENZI_APPLY_CUSTOM_COMBO = nil
        genv.__KENZI_IS_MOBILE = nil
        genv.__KENZI_CUSTOM_STEP_DELAYS = nil
        genv.__KENZI_CUSTOM_BLOCK_META = nil
        genv.__KENZI_AIM_STATE = nil
        if type(origLastInputTbl) == "table" then
            pcall(function()
                if origLastInputIsMobile ~= nil then origLastInputTbl.IsMobile = origLastInputIsMobile end
                if origLastInputGet ~= nil then origLastInputTbl.Get = origLastInputGet end
                if type(origLastInputTbl.Changed) == "table" and origLastInputFire ~= nil then
                    origLastInputTbl.Changed.Fire = origLastInputFire
                end
            end)
        end
        genv.__KENZI_MOBILE_INPUT_LOCKED = nil
        if type(origMobileUiTbl) == "table" then
            pcall(function()
                if origCreateCtxBtn ~= nil then origMobileUiTbl.CreateContextButton = origCreateCtxBtn end
                if origUnbindCtxBtn ~= nil then origMobileUiTbl.UnbindContextButton = origUnbindCtxBtn end
            end)
        end
        genv.__KENZI_MOBILE_UI_HOOKED = nil
        genv.__KENZI_MOBILE_ACTIONS = nil
        activeInputAdapter = PcInputAdapter
        clearESP(true)
        if tracerLine then
            pcall(function() tracerLine:Remove() end)
            tracerLine = nil
        end
        if predictCircle then
            pcall(function() predictCircle:Remove() end)
            predictCircle = nil
        end
        if guiTracerFrame then
            pcall(function() guiTracerFrame:Destroy() end)
            guiTracerFrame = nil
        end
        if guiPredictFrame then
            pcall(function() guiPredictFrame:Destroy() end)
            guiPredictFrame = nil
        end
        if espGuiOverlay then
            pcall(function() espGuiOverlay:Destroy() end)
            espGuiOverlay = nil
        end
    end)

    refreshUI()
    Core.SetModuleStatus("AutoCombo", true, "Loaded v34 (Macro 1-Key Toggle)")
end

return AutoCombo

]=]

MODULES["Aimbot"] = [=[
--[[
    KENZI - Aimbot.lua
    Trách nhiệm: Aimbot chuyên dụng cho PvP Blox Fruits (Silent Aim + Face On Cast + Dự đoán chuyển động + FOV/Target Lock).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StatsService = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Aimbot = {}

local CONFIG_PATH = "KenZi/aimbot_cfg.json"

local AIM_PART = "HumanoidRootPart"

local DEFAULT_CFG = {
    ConfigVersion = 2,
    Enabled = true,
    AimMode = "Khóa liên tục", -- "Khóa liên tục" | "Khi dùng chiêu / Click"
    TargetPriority = "Gần nhất (360°)", -- "Gần nhất (360°)" | "Gần tâm chuột nhất"
    AimRange = 600,
    FOVRadius = 260,
    ShowFOV = false,
    SilentAim = true,
    FaceTargetOnCast = true,
    PredictMovement = false,
    PredictStrength = 1.0,
    IgnoreTeammates = true,
    TargetMode = "Chỉ người chơi",
    ShowTracer = true,
    ShowPredictDot = true,
    HitboxEnabled = false,
    HitboxSize = 20,
    HitboxTransparency = 0.75,
}

local SKILL_KEYS = {
    [Enum.KeyCode.Z] = true,
    [Enum.KeyCode.X] = true,
    [Enum.KeyCode.C] = true,
    [Enum.KeyCode.V] = true,
    [Enum.KeyCode.F] = true,
    [Enum.KeyCode.R] = true,
}

local cachedPingSec = 0.06
local lastPingReadAt = 0

local function getLivePingSec()
    local now = os.clock()
    if (now - lastPingReadAt) < 0.50 then
        return cachedPingSec
    end
    lastPingReadAt = now
    local ok, pingMs = pcall(function()
        return StatsService.Network.ServerStatsItem["Data Ping"]:GetValue()
    end)
    if ok and type(pingMs) == "number" and pingMs > 0 then
        cachedPingSec = math.clamp(pingMs / 1000, 0.02, 0.16)
    else
        cachedPingSec = 0.06
    end
    return cachedPingSec
end

local function isValidCharacter(model)
    if not model or not model.Parent then
        return false, nil, nil
    end
    local hum = model:FindFirstChildOfClass("Humanoid")
    local root = model:FindFirstChild("HumanoidRootPart")
    if not hum or not root or not root:IsA("BasePart") then
        return false, nil, nil
    end
    if hum.Health <= 0 then
        return false, nil, nil
    end
    return true, hum, root
end

local function isTeammate(localPlr, targetPlr)
    if not localPlr or not targetPlr then
        return false
    end
    local okAlly, isAlly = pcall(function()
        return localPlr:HasTag("Ally" .. targetPlr.Name) and targetPlr:HasTag("Ally" .. localPlr.Name)
    end)
    if okAlly and isAlly then
        return true
    end
    local t1 = localPlr.Team and localPlr.Team.Name or nil
    local t2 = targetPlr.Team and targetPlr.Team.Name or nil
    if t1 == "Pirates" or t1 == "Marines" or t2 == "Pirates" or t2 == "Marines" then
        return (t1 == "Marines" and t2 == "Marines")
    end
    if localPlr.Neutral or targetPlr.Neutral then
        return false
    end
    if localPlr.Team ~= nil and targetPlr.Team ~= nil and localPlr.Team == targetPlr.Team then
        return true
    end
    if localPlr.TeamColor ~= nil and targetPlr.TeamColor ~= nil and localPlr.TeamColor == targetPlr.TeamColor then
        return true
    end
    return false
end

local function buildAimCFrame(aimPos, originPos)
    if originPos then
        local dir = aimPos - originPos
        if dir.Magnitude > 0.05 then
            return CFrame.lookAt(aimPos, aimPos + dir.Unit)
        end
    end
    return CFrame.new(aimPos)
end

local function getEquippedTool(char)
    if not char then
        return nil
    end
    for _, child in ipairs(char:GetChildren()) do
        if child:IsA("Tool") then
            return child
        end
    end
    return nil
end

local function setHitboxProps(root, size, transp)
    root.CanCollide = false
    pcall(function()
        root.Shape = Enum.PartType.Ball
    end)
    root.Size = size
    root.Transparency = transp
end

function Aimbot.Build(tab, ctx)
    local Core = ctx.Core
    local Components = ctx.Components
    local localPlr = Players.LocalPlayer

    -- true nếu người chơi đang trong SafeZone / ForceField / tắt PvP / Neutral / < Lv20 (không được khóa)
    local function isPvpBlocked(plr, char, root)
        if not plr or not char then
            return false
        end
        return Core.IsPvpBlocked(localPlr, plr, char, root, { checkLocalUi = true })
    end

    local cfg = {}
    for k, v in pairs(DEFAULT_CFG) do
        cfg[k] = v
    end
    local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
    if okLoad and type(saved) == "table" and tonumber(saved.ConfigVersion) == DEFAULT_CFG.ConfigVersion then
        for k, v in pairs(saved) do
            if cfg[k] ~= nil and type(v) == type(cfg[k]) then
                cfg[k] = v
            end
        end
    end
    cfg.PredictMovement = false
    cfg.AimRange = math.clamp(tonumber(cfg.AimRange) or DEFAULT_CFG.AimRange, 30, 2500)
    cfg.HitboxSize = math.clamp(tonumber(cfg.HitboxSize) or DEFAULT_CFG.HitboxSize, 6, 60)
    cfg.HitboxTransparency = math.clamp(tonumber(cfg.HitboxTransparency) or DEFAULT_CFG.HitboxTransparency, 0.0, 1.0)
    if cfg.AimMode == "Always Lock" then
        cfg.AimMode = "Khóa liên tục"
    elseif cfg.AimMode == "On Skill / Click" then
        cfg.AimMode = "Khi dùng chiêu / Click"
    end
    if cfg.TargetPriority == "Closest To Crosshair" then
        cfg.TargetPriority = "Gần tâm chuột nhất"
    elseif cfg.TargetPriority == "Nearest Distance" or cfg.TargetPriority == "Khoảng cách gần nhất" then
        cfg.TargetPriority = "Gần nhất (360°)"
    elseif cfg.TargetPriority == "Lowest HP" then
        cfg.TargetPriority = "Yếu máu nhất"
    end
    if cfg.TargetMode == "Players Only" then
        cfg.TargetMode = "Chỉ người chơi"
    elseif cfg.TargetMode == "Players + Enemies (NPC)" then
        cfg.TargetMode = "Người chơi + Quái (NPC)"
    end

    local genv = type(getgenv) == "function" and getgenv() or {}
    local isMobileClient = Core.IsMobileClient()

    local cachedCharForTool = nil
    local cachedEquippedTool = nil
    local toolAddedConn, toolRemovedConn = nil, nil
    local toolActivatedConn = nil
    local onMobileToolActivated = nil

    local function disconnectToolActivated()
        if toolActivatedConn then
            pcall(function()
                toolActivatedConn:Disconnect()
            end)
            toolActivatedConn = nil
        end
    end

    local function bindToolActivated(tool)
        disconnectToolActivated()
        if not isMobileClient or not tool or not tool:IsA("Tool") then
            return
        end
        toolActivatedConn = Core.Connect(tool.Activated, function()
            if type(onMobileToolActivated) == "function" then
                onMobileToolActivated()
            end
        end)
    end

    local function bindCharToolCache(char)
        if toolAddedConn then pcall(function() toolAddedConn:Disconnect() end) toolAddedConn = nil end
        if toolRemovedConn then pcall(function() toolRemovedConn:Disconnect() end) toolRemovedConn = nil end
        disconnectToolActivated()
        cachedCharForTool = char
        cachedEquippedTool = getEquippedTool(char)
        bindToolActivated(cachedEquippedTool)
        if char then
            toolAddedConn = Core.Connect(char.ChildAdded, function(c)
                if c:IsA("Tool") then
                    cachedEquippedTool = c
                    bindToolActivated(c)
                end
            end)
            toolRemovedConn = Core.Connect(char.ChildRemoved, function(c)
                if c == cachedEquippedTool then
                    cachedEquippedTool = getEquippedTool(char)
                    bindToolActivated(cachedEquippedTool)
                end
            end)
        end
    end
    bindCharToolCache(localPlr.Character)
    Core.Connect(localPlr.CharacterAdded, function(newChar)
        bindCharToolCache(newChar)
    end)
    local function getCachedEquippedTool(char)
        if not char then
            return nil
        end
        if char ~= cachedCharForTool then
            bindCharToolCache(char)
        end
        return cachedEquippedTool
    end

    local silentMouse = Core.GetSilentMouse()

    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local okMouseMod, bfMouseTable = pcall(function()
        local mod = ReplicatedStorage:FindFirstChild("Mouse")
        if mod and mod:IsA("ModuleScript") then
            return require(mod)
        end
        return nil
    end)
    if not okMouseMod or type(bfMouseTable) ~= "table" then
        bfMouseTable = nil
    end

    local lastHookAttemptAt = 0
    local function ensureAimbotHooks(force)
        local now = os.clock()
        if not force and (now - lastHookAttemptAt) < 1.5 then
            return
        end
        lastHookAttemptAt = now
        pcall(Core.EnsureSilentAimHooks)
    end
    local function getCrosshairScreenPos(cam)
        if isMobileClient and cam then
            local vp = cam.ViewportSize
            return Vector2.new(vp.X * 0.5, vp.Y * 0.5)
        end
        return UserInputService:GetMouseLocation()
    end

    local motion = {
        Part = nil :: BasePart?,
        PrevVel = Vector3.zero,
        SmoothVel = Vector3.zero,
        Accel = Vector3.zero,
        LastTime = 0,
    }

    local function getPredictedAimPos(targetPart, _localRoot, _isGun)
        return targetPart.Position
    end

    local function applyAimbotSilentTarget(aimPart, char, lRoot, aimPos)
        if not cfg.SilentAim or genv.__KENZI_COMBO_RUNNING then
            return
        end
        if (not genv.__KENZI_MOUSE_HOOK_INSTALLED and not genv.__KENZI_BF_MOUSE_PROXY_TRIED)
            or (not genv.__KENZI_AIMASSIST_HOOKED and not genv.__KENZI_AIMASSIST_TRIED) then
            ensureAimbotHooks(false)
        end
        local cam = Workspace.CurrentCamera
        local originPos = (lRoot and lRoot.Position) or (cam and cam.CFrame.Position) or nil
        genv.__KENZI_AIMBOT_ACTIVE = true
        silentMouse.Owner = "Aimbot"
        silentMouse.Active = true
        silentMouse.TargetPos = aimPos
        silentMouse.TargetPart = aimPart
        silentMouse.OriginPos = originPos
        local aimCf = buildAimCFrame(aimPos, originPos)
        if bfMouseTable and genv.__KENZI_BF_MOUSE_PROXY ~= true then
            bfMouseTable.Hit = aimCf
            bfMouseTable.Target = aimPart
        end
        local eqTool = getCachedEquippedTool(char)
        local mPosVal = eqTool and eqTool:FindFirstChild("MousePos")
        if mPosVal and mPosVal:IsA("Vector3Value") then
            mPosVal.Value = aimPos
        end
        local mCfVal = eqTool and eqTool:FindFirstChild("Mouse")
        if mCfVal and mCfVal:IsA("CFrameValue") then
            mCfVal.Value = aimCf
        end
    end

    local lockedTarget = nil
    local lockedDist = nil
    local lastCastAt = 0
    local uiDirty = true

    local statusCard = Components.Paragraph(tab, Core, "TRẠNG THÁI AIMBOT", "")

    local function saveCfg()
        cfg.ConfigVersion = DEFAULT_CFG.ConfigVersion
        Core.SafeWriteJson(CONFIG_PATH, cfg)
    end

    local function refreshUI()
        local tgtText = "Không có"
        if lockedTarget and lockedTarget.Root and lockedTarget.Root.Parent then
            local hp = lockedTarget.Humanoid and math.floor(lockedTarget.Humanoid.Health) or 0
            local spd = math.floor(lockedTarget.Root.AssemblyLinearVelocity.Magnitude)
            tgtText = string.format("%s (%.1f studs | Máu %d | Tốc độ %d)", tostring(lockedTarget.Name), lockedDist or 0, hp, spd)
        end
        Components.UpdateParagraph(statusCard, Core, string.format("AIMBOT: %s  |  %s", cfg.Enabled and "BẬT (F8)" or "TẮT (F8)", cfg.AimMode), string.format(
            "Mục tiêu đang khóa: %s\nƯu tiên: %s  |  Tầm ngắm: %d  |  FOV: %d",
            tgtText,
            cfg.TargetPriority,
            cfg.AimRange,
            cfg.FOVRadius
        ))
    end

    -- Drawing overlays + Roblox ScreenGui Frame fallback (for Mobile or executors without Drawing)
    local fovCircle, tracerLine, predictDot = nil, nil, nil
    local hasDrawing = (not isMobileClient)
        and (type(Drawing) == "table" or type(Drawing) == "userdata")
        and type(Drawing.new) == "function"
    if hasDrawing then
        local okFov, c = pcall(Drawing.new, "Circle")
        if okFov and c and pcall(function() c.Visible = false end) then
            c.Color = Color3.fromRGB(0, 229, 255)
            c.Thickness = 1.5
            c.NumSides = 48
            c.Filled = false
            c.Transparency = 0.75
            c.Visible = false
            fovCircle = c
        end
        local okTr, l = pcall(Drawing.new, "Line")
        if okTr and l and pcall(function() l.Visible = false end) then
            l.Color = Color3.fromRGB(46, 229, 157)
            l.Thickness = 1.6
            l.Transparency = 0.85
            l.Visible = false
            tracerLine = l
        end
        local okDot, d = pcall(Drawing.new, "Circle")
        if okDot and d and pcall(function() d.Visible = false end) then
            d.Color = Color3.fromRGB(255, 80, 120)
            d.Radius = 5
            d.Thickness = 2
            d.Filled = true
            d.Transparency = 0.9
            d.Visible = false
            predictDot = d
        end
    end

    local overlayGui = nil
    local fallbackFov, fallbackTracer, fallbackDot = nil, nil, nil

    local function ensureOverlayGui()
        if overlayGui and overlayGui.Parent then
            return overlayGui
        end
        local guiParent = Core.GetSafeGuiParent()
        if not guiParent then
            return nil
        end
        local okGui, gui = pcall(function()
            local sg = Instance.new("ScreenGui")
            sg.Name = Core.RandomTagName()
            sg.ResetOnSpawn = false
            sg.IgnoreGuiInset = true
            sg.DisplayOrder = 999
            sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
            sg.Parent = guiParent
            Core.TrackInstance(sg)
            return sg
        end)
        if okGui and gui then
            overlayGui = gui
            return gui
        end
        return nil
    end

    if not fovCircle or not tracerLine or not predictDot then
        local gui = ensureOverlayGui()
        if gui then
            if not fovCircle then
                local f = Instance.new("Frame")
                f.Name = Core.RandomTagName()
                f.AnchorPoint = Vector2.new(0.5, 0.5)
                f.BackgroundTransparency = 1
                f.BorderSizePixel = 0
                f.Visible = false
                f.ZIndex = 1
                f.Parent = gui
                local corner = Instance.new("UICorner")
                corner.CornerRadius = UDim.new(1, 0)
                corner.Parent = f
                local stroke = Instance.new("UIStroke")
                stroke.Color = Color3.fromRGB(0, 229, 255)
                stroke.Thickness = 1.5
                stroke.Transparency = 0.25
                stroke.Parent = f
                fallbackFov = f
            end
            if not tracerLine then
                local tr = Instance.new("Frame")
                tr.Name = Core.RandomTagName()
                tr.AnchorPoint = Vector2.new(0.5, 0.5)
                tr.BackgroundColor3 = Color3.fromRGB(46, 229, 157)
                tr.BackgroundTransparency = 0.15
                tr.BorderSizePixel = 0
                tr.Visible = false
                tr.ZIndex = 2
                tr.Parent = gui
                fallbackTracer = tr
            end
            if not predictDot then
                local dot = Instance.new("Frame")
                dot.Name = Core.RandomTagName()
                dot.AnchorPoint = Vector2.new(0.5, 0.5)
                dot.Size = UDim2.fromOffset(10, 10)
                dot.BackgroundColor3 = Color3.fromRGB(255, 80, 120)
                dot.BackgroundTransparency = 0.1
                dot.BorderSizePixel = 0
                dot.Visible = false
                dot.ZIndex = 3
                dot.Parent = gui
                local corner = Instance.new("UICorner")
                corner.CornerRadius = UDim.new(1, 0)
                corner.Parent = dot
                local stroke = Instance.new("UIStroke")
                stroke.Color = Color3.new(1, 1, 1)
                stroke.Thickness = 1.2
                stroke.Transparency = 0.25
                stroke.Parent = dot
                fallbackDot = dot
            end
        end
    end

    local pinHighlight = nil
    local pinHighlightModel = nil

    local function clearPinHighlight()
        -- Pool: chỉ ẩn (giữ instance trong safeGuiParent), tránh Destroy + Instance.new khi đổi mục tiêu
        if pinHighlight and (pinHighlight.Adornee ~= nil or pinHighlight.Enabled) then
            pcall(function()
                pinHighlight.Adornee = nil
                pinHighlight.Enabled = false
            end)
        end
        pinHighlightModel = nil
    end

    local function createPinHighlight()
        local safeParent = Core.GetSafeGuiParent()
        if not safeParent then
            return nil
        end
        local okHl, hl = pcall(function()
            local h = Instance.new("Highlight")
            h.Name = Core.RandomTagName()
            h.FillColor = Color3.fromRGB(46, 229, 157)
            h.OutlineColor = Color3.fromRGB(0, 229, 255)
            h.FillTransparency = 0.72
            h.OutlineTransparency = 0.10
            h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            h.Enabled = false
            h.Parent = safeParent
            Core.TrackInstance(h)
            return h
        end)
        if okHl and hl then
            return hl
        end
        return nil
    end

    local function updatePinHighlight(targetModel)
        if not cfg.Enabled or not cfg.ShowTracer or not targetModel or not targetModel.Parent then
            clearPinHighlight()
            return
        end
        if pinHighlight and pinHighlight.Parent and pinHighlight.Enabled and pinHighlightModel == targetModel then
            return
        end
        if not pinHighlight or not pinHighlight.Parent then
            pinHighlight = createPinHighlight()
            if not pinHighlight then
                return
            end
        end
        local okAttach = pcall(function()
            pinHighlight.Adornee = targetModel
            pinHighlight.Enabled = true
        end)
        if not okAttach then
            pcall(function() pinHighlight:Destroy() end)
            pinHighlight = createPinHighlight()
            if pinHighlight then
                okAttach = pcall(function()
                    pinHighlight.Adornee = targetModel
                    pinHighlight.Enabled = true
                end)
            end
        end
        pinHighlightModel = okAttach and targetModel or nil
    end

    local function hideDrawings()
        if fovCircle then pcall(function() fovCircle.Visible = false end) end
        if tracerLine then pcall(function() tracerLine.Visible = false end) end
        if predictDot then pcall(function() predictDot.Visible = false end) end
        if fallbackFov then fallbackFov.Visible = false end
        if fallbackTracer then fallbackTracer.Visible = false end
        if fallbackDot then fallbackDot.Visible = false end
        clearPinHighlight()
    end

    local function isFovActive()
        local modeStr = string.lower(tostring(cfg.AimMode or ""))
        local prioStr = string.lower(tostring(cfg.TargetPriority or ""))
        return modeStr:find("fov", 1, true) ~= nil
            or prioStr:find("chuột", 1, true) ~= nil
            or prioStr:find("crosshair", 1, true) ~= nil
            or prioStr:find("fov", 1, true) ~= nil
    end

    local function computeScore(hum, aimPart, dist, cam, mouseLoc)
        if dist > cfg.AimRange then
            return nil
        end
        local fovMode = isFovActive()
        local score = dist
        if fovMode and cam then
            local vp, onScreen = cam:WorldToViewportPoint(aimPart.Position)
            if not onScreen or vp.Z <= 0 then
                return nil
            end
            local screenDist = (Vector2.new(vp.X, vp.Y) - mouseLoc).Magnitude
            if screenDist > cfg.FOVRadius then
                return nil
            end
            if cfg.TargetPriority == "Yếu máu nhất" or cfg.TargetPriority == "Lowest HP" then
                score = hum.Health + screenDist * 0.05
            else
                score = screenDist + dist * 0.08
            end
        elseif cfg.TargetPriority == "Yếu máu nhất" or cfg.TargetPriority == "Lowest HP" then
            score = hum.Health + dist * 0.05
        end
        return score
    end

    local function findBestTarget()
        local localAlive, _, localRoot = isValidCharacter(localPlr.Character)
        if not localAlive or not localRoot then
            return nil, nil
        end

        local cam = Workspace.CurrentCamera
        local mouseLoc = getCrosshairScreenPos(cam)
        local bestScore = math.huge
        local bestData, bestDist = nil, nil

        -- Ưu tiên tuyệt đối mục tiêu đang bị ghim từ tab Khóa Mục Tiêu
        local genv = type(getgenv) == "function" and getgenv() or _G
        local pinnedId = genv.__KENZI_PINNED_TARGET_USERID
        if pinnedId ~= nil then
            local pinnedPlr = Players:GetPlayerByUserId(pinnedId)
            if pinnedPlr and pinnedPlr ~= localPlr then
                local pChar = pinnedPlr.Character
                local pOk, pHum, pRoot = isValidCharacter(pChar)
                if pOk and pRoot then
                    local pAim = pChar:FindFirstChild(AIM_PART) or pRoot
                    if not pAim or not pAim:IsA("BasePart") then
                        pAim = pRoot
                    end
                    local pDist = (localRoot.Position - pRoot.Position).Magnitude
                    if pDist <= cfg.AimRange then
                        return {
                            Model = pChar,
                            Player = pinnedPlr,
                            Name = pinnedPlr.Name,
                            Humanoid = pHum,
                            Root = pRoot,
                            AimPart = pAim,
                            Team = pinnedPlr.Team and pinnedPlr.Team.Name or "Neutral",
                        }, pDist, 0
                    end
                end
            end
        end

        local function considerModel(model, name, teamName, plr)
            local ok, hum, root = isValidCharacter(model)
            if not ok or not root then
                return
            end
            if plr and isPvpBlocked(plr, model, root) then
                return
            end
            local aimPart = model:FindFirstChild(AIM_PART) or root
            if not aimPart or not aimPart:IsA("BasePart") then
                aimPart = root
            end
            local dist = (localRoot.Position - root.Position).Magnitude
            local score = computeScore(hum, aimPart, dist, cam, mouseLoc)
            if not score then
                return
            end
            if score < bestScore then
                bestScore = score
                bestDist = dist
                bestData = {
                    Model = model,
                    Player = plr,
                    Name = name,
                    Humanoid = hum,
                    Root = root,
                    AimPart = aimPart,
                    Team = teamName,
                }
            end
        end

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= localPlr then
                if not (cfg.IgnoreTeammates and isTeammate(localPlr, plr)) then
                    considerModel(plr.Character, plr.Name, plr.Team and plr.Team.Name or "Neutral", plr)
                end
            end
        end

        if cfg.TargetMode == "Người chơi + Quái (NPC)" or cfg.TargetMode == "Players + Enemies (NPC)" then
            local enemiesFolder = Workspace:FindFirstChild("Enemies")
            if enemiesFolder then
                for _, npc in ipairs(enemiesFolder:GetChildren()) do
                    if npc:IsA("Model") then
                        considerModel(npc, npc.Name, "EnemyNPC", nil)
                    end
                end
            end
        end

        return bestData, bestDist, bestScore
    end

    local lastLockPvpAt = 0
    local lastLockPvpTarget = nil
    local cachedLockPvpBlocked = false

    -- Giữ lock hiện tại nếu còn hợp lệ (còn sống, trong AimRange*1.15, không SafeZone/PvP off)
    local function isLockValid()
        local lt = lockedTarget
        if not lt or not lt.Model or not lt.Model.Parent then
            return false
        end
        local genv = type(getgenv) == "function" and getgenv() or _G
        local pinnedId = genv.__KENZI_PINNED_TARGET_USERID
        if pinnedId ~= nil and (not lt.Player or lt.Player.UserId ~= pinnedId) then
            return false
        end
        if not lt.AimPart or not lt.AimPart.Parent or not lt.Root or not lt.Root.Parent then
            return false
        end
        local hum = lt.Humanoid
        if not hum or hum.Health <= 0 then
            return false
        end
        local lAlive, _, lRoot = isValidCharacter(localPlr.Character)
        if not lAlive or not lRoot then
            return false
        end
        local d = (lRoot.Position - lt.Root.Position).Magnitude
        if d > cfg.AimRange * 1.15 then
            return false
        end
        if isFovActive() then
            local cam = Workspace.CurrentCamera
            if cam then
                local vp, onScreen = cam:WorldToViewportPoint(lt.AimPart.Position)
                if not onScreen or vp.Z <= 0 then
                    return false
                end
                local screenDist = (Vector2.new(vp.X, vp.Y) - getCrosshairScreenPos(cam)).Magnitude
                if screenDist > cfg.FOVRadius * 1.15 then
                    return false
                end
            end
        end
        if lt.Player then
            local now = os.clock()
            if lastLockPvpTarget ~= lt.Model or (now - lastLockPvpAt) >= 0.20 then
                lastLockPvpTarget = lt.Model
                lastLockPvpAt = now
                cachedLockPvpBlocked = isPvpBlocked(lt.Player, lt.Model, lt.Root)
            end
            if cachedLockPvpBlocked then
                return false
            end
        end
        lockedDist = d
        return true
    end

    genv.__KENZI_AIMBOT_GET_LOCK = function()
        if Core.State.Disposed or not cfg.Enabled then
            return nil, nil
        end
        if lockedTarget and not isLockValid() then
            lockedTarget = nil
            lockedDist = nil
            return nil, nil
        end
        return lockedTarget, lockedDist
    end

    -- UI Controls
    local enableToggle = Components.Toggle(tab, Core, "Bật Aimbot (F8)", "Bật/tắt Aimbot khóa mục tiêu khi đánh tay hoặc PvP", cfg.Enabled, function(v)
        cfg.Enabled = v
        if v and cfg.SilentAim then
            ensureAimbotHooks(true)
        end
        if not v then
            genv.__KENZI_AIMBOT_ACTIVE = false
            if silentMouse.Owner == "Aimbot" then
                silentMouse.Active = false
                silentMouse.TargetPos = nil
                silentMouse.TargetPart = nil
                silentMouse.OriginPos = nil
                silentMouse.Owner = nil
            end
            lockedTarget = nil
            lockedDist = nil
            hideDrawings()
        end
        saveCfg()
        uiDirty = true
    end)

    Components.Dropdown(tab, Core, "Chế độ ngắm", "Khóa liên tục hoặc chỉ khóa ngay lúc bạn bấm chiêu / click", {
        "Khóa liên tục",
        "Khi dùng chiêu / Click",
    }, cfg.AimMode, function(selected)
        cfg.AimMode = selected
        saveCfg()
        uiDirty = true
    end)

    Components.Dropdown(tab, Core, "Ưu tiên mục tiêu", "Gần nhất (360°): tự khóa mục tiêu gần nhất trong tầm | Gần tâm chuột: trong vòng FOV | Yếu máu nhất: bắt người ít máu nhất trong tầm", {
        "Gần nhất (360°)",
        "Gần tâm chuột nhất",
        "Yếu máu nhất",
    }, cfg.TargetPriority, function(selected)
        cfg.TargetPriority = selected
        saveCfg()
        uiDirty = true
    end)

    Components.Slider(tab, Core, "Tầm ngắm tối đa (studs)", "Khoảng cách tối đa để Aimbot khóa mục tiêu", 30, 2500, cfg.AimRange, 25, function(v)
        cfg.AimRange = v
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Hiện vòng tròn FOV", "Hiện vòng tròn FOV quanh con trỏ chuột", cfg.ShowFOV, function(v)
        cfg.ShowFOV = v
        saveCfg()
    end)

    Components.Slider(tab, Core, "Bán kính FOV (px)", "Bán kính vòng tròn tìm mục tiêu quanh con trỏ chuột", 40, 600, cfg.FOVRadius, 10, function(v)
        cfg.FOVRadius = v
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Silent Aim (Khóa tọa độ)", "Bẻ tọa độ chiêu thẳng vào địch mà không giật camera", cfg.SilentAim, function(v)
        cfg.SilentAim = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Quay mặt về mục tiêu khi đánh", "Tự quay nhân vật về phía địch ngay khi bấm chiêu/M1", cfg.FaceTargetOnCast, function(v)
        cfg.FaceTargetOnCast = v
        saveCfg()
    end)

    Components.Dropdown(tab, Core, "Đối tượng mục tiêu", "Chỉ người chơi đối địch hoặc cả Enemy NPC", {
        "Chỉ người chơi",
        "Người chơi + Quái (NPC)",
    }, cfg.TargetMode, function(selected)
        cfg.TargetMode = selected
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Bỏ qua đồng đội / Đồng minh", "Không khóa mục tiêu đồng đội", cfg.IgnoreTeammates, function(v)
        cfg.IgnoreTeammates = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Hiện đường kẻ & ghim mục tiêu", "Hiện đường kẻ, chấm tâm mục tiêu và highlight ghim mục tiêu đang khóa", cfg.ShowTracer, function(v)
        cfg.ShowTracer = v
        cfg.ShowPredictDot = v
        if not v then
            if tracerLine then pcall(function() tracerLine.Visible = false end) end
            if predictDot then pcall(function() predictDot.Visible = false end) end
            if fallbackTracer then fallbackTracer.Visible = false end
            if fallbackDot then fallbackDot.Visible = false end
            clearPinHighlight()
        end
        saveCfg()
    end)

    local modifiedHitboxes = {}

    local function restoreHitbox(root)
        local orig = modifiedHitboxes[root]
        if not orig then
            return
        end
        modifiedHitboxes[root] = nil
        if root and root.Parent then
            pcall(function()
                if orig.Shape ~= nil then
                    root.Shape = orig.Shape
                end
                root.Size = orig.Size
                root.Transparency = orig.Transparency
                root.CanCollide = orig.CanCollide
            end)
        end
    end

    local function restoreAllHitboxes()
        while true do
            local root = next(modifiedHitboxes)
            if not root then
                break
            end
            restoreHitbox(root)
        end
    end

    local function updateHitboxes()
        if not cfg.HitboxEnabled then
            if next(modifiedHitboxes) ~= nil then
                restoreAllHitboxes()
            end
            return
        end

        local localAlive, _, localRoot = isValidCharacter(localPlr.Character)
        local activeRoots = {}
        local maxHitbox = Core.IsSafeMode() and 18 or 60
        local sz = math.clamp(tonumber(cfg.HitboxSize) or DEFAULT_CFG.HitboxSize, 6, maxHitbox)
        local targetSize = Vector3.new(sz, sz, sz)
        local targetTransp = math.clamp(tonumber(cfg.HitboxTransparency) or DEFAULT_CFG.HitboxTransparency, 0.0, 1.0)

        local function applyHitbox(model, plr)
            if not model or model == localPlr.Character then
                return
            end
            local ok, _, root = isValidCharacter(model)
            if not ok or not root then
                return
            end
            if plr and isPvpBlocked(plr, model, root) then
                return
            end
            if localAlive and localRoot and (localRoot.Position - root.Position).Magnitude > cfg.AimRange then
                return
            end
            activeRoots[root] = true
            if not modifiedHitboxes[root] then
                local okShape, curShape = pcall(function() return root.Shape end)
                modifiedHitboxes[root] = {
                    Shape = okShape and curShape or nil,
                    Size = root.Size,
                    Transparency = root.Transparency,
                    CanCollide = root.CanCollide,
                }
            end
            if root.CanCollide ~= false or root.Size ~= targetSize or math.abs(root.Transparency - targetTransp) > 0.005 then
                pcall(setHitboxProps, root, targetSize, targetTransp)
            end
        end

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= localPlr then
                if not (cfg.IgnoreTeammates and isTeammate(localPlr, plr)) then
                    applyHitbox(plr.Character, plr)
                end
            end
        end

        if cfg.TargetMode == "Người chơi + Quái (NPC)" or cfg.TargetMode == "Players + Enemies (NPC)" then
            local enemiesFolder = Workspace:FindFirstChild("Enemies")
            if enemiesFolder then
                for _, npc in ipairs(enemiesFolder:GetChildren()) do
                    if npc:IsA("Model") then
                        applyHitbox(npc, nil)
                    end
                end
            end
        end

        local toRestore = {}
        for root in pairs(modifiedHitboxes) do
            if not activeRoots[root] or not root.Parent then
                table.insert(toRestore, root)
            end
        end
        for _, root in ipairs(toRestore) do
            restoreHitbox(root)
        end
    end

    Components.Section(tab, Core, "Mở Rộng Hitbox (Hitbox Expander)")

    Components.Toggle(tab, Core, "Bật Hitbox Mục Tiêu", "Mở rộng vùng va chạm (HumanoidRootPart) của địch để đánh trúng dễ hơn", cfg.HitboxEnabled, function(v)
        cfg.HitboxEnabled = v
        if not v then
            restoreAllHitboxes()
        else
            updateHitboxes()
        end
        saveCfg()
    end)

    Components.Slider(tab, Core, "Kích Thước Hitbox", "Kích thước vùng va chạm của mục tiêu (studs)", 6, 60, cfg.HitboxSize, 2, function(v)
        cfg.HitboxSize = v
        saveCfg()
    end)

    Components.Slider(tab, Core, "Độ Mờ Hitbox", "Độ trong suốt của Hitbox mở rộng (0 = đặc, 1 = vô hình)", 0.0, 1.0, cfg.HitboxTransparency, 0.05, function(v)
        cfg.HitboxTransparency = v
        saveCfg()
    end)

    local function triggerCastDetection()
        if Core.State.Disposed or not cfg.Enabled or UserInputService:GetFocusedTextBox() then
            return
        end
        lastCastAt = os.clock()
        if cfg.SilentAim and lockedTarget and lockedTarget.AimPart and lockedTarget.AimPart.Parent then
            local char = localPlr.Character
            local lRoot = char and char:FindFirstChild("HumanoidRootPart")
            local eqTool = getCachedEquippedTool(char)
            local isGun = eqTool and eqTool.ToolTip == "Gun"
            local aimPos = getPredictedAimPos(lockedTarget.AimPart, lRoot, isGun)
            applyAimbotSilentTarget(lockedTarget.AimPart, char, lRoot, aimPos)
        end
    end
    onMobileToolActivated = triggerCastDetection

    -- PC-only Hotkey (F8) listener — gated so PC keyboard input never runs on Mobile
    if not isMobileClient then
        Core.Connect(UserInputService.InputBegan, function(input, _gameProcessed)
            if Core.State.Disposed or UserInputService:GetFocusedTextBox() then
                return
            end
            if input.KeyCode == Enum.KeyCode.F8 then
                cfg.Enabled = not cfg.Enabled
                if enableToggle and type(enableToggle.Set) == "function" then
                    pcall(function() enableToggle:Set(cfg.Enabled) end)
                end
                if cfg.Enabled and cfg.SilentAim then
                    ensureAimbotHooks(true)
                elseif not cfg.Enabled then
                    genv.__KENZI_AIMBOT_ACTIVE = false
                    if silentMouse.Owner == "Aimbot" then
                        silentMouse.Active = false
                        silentMouse.TargetPos = nil
                        silentMouse.TargetPart = nil
                        silentMouse.OriginPos = nil
                        silentMouse.Owner = nil
                    end
                    hideDrawings()
                end
                saveCfg()
                uiDirty = true
            end
        end)
    end

    -- Platform-separated Cast Detection (Mobile: Tool.Activated + non-gameProcessed Touch; PC: SKILL_KEYS / MouseButton1)
    if isMobileClient then
        local function handleMobileCastInput(input, gameProcessed)
            if input.UserInputType == Enum.UserInputType.Touch and not gameProcessed then
                triggerCastDetection()
            end
        end
        Core.Connect(UserInputService.InputBegan, handleMobileCastInput)
        Core.Connect(UserInputService.InputEnded, handleMobileCastInput)
    else
        local function handlePcCastInput(input, _gameProcessed)
            if SKILL_KEYS[input.KeyCode] or input.UserInputType == Enum.UserInputType.MouseButton1 then
                triggerCastDetection()
            end
        end
        Core.Connect(UserInputService.InputBegan, handlePcCastInput)
        Core.Connect(UserInputService.InputEnded, handlePcCastInput)
    end

    local lastSearchAt = 0
    local lastUiAt = 0
    local lastHitboxAt = 0
    local wasEnabled = cfg.Enabled

    Core.Connect(RunService.RenderStepped, function()
        if Core.State.Disposed then
            return
        end

        if not cfg.Enabled then
            if wasEnabled or genv.__KENZI_AIMBOT_ACTIVE then
                wasEnabled = false
                genv.__KENZI_AIMBOT_ACTIVE = false
                genv.__KENZI_AIMBOT_TARGET_POS = nil
                genv.__KENZI_AIMBOT_TARGET_PART = nil
                genv.__KENZI_AIMBOT_ORIGIN_POS = nil
                hideDrawings()
                if not genv.__KENZI_COMBO_RUNNING then
                    Core.RestoreAutoRotate()
                end
            end
            return
        end
        wasEnabled = true

        local now = os.clock()
        if (now - lastHitboxAt) >= 0.30 then
            lastHitboxAt = now
            updateHitboxes()
        end

        local cam = Workspace.CurrentCamera
        local showFovNow = cfg.ShowFOV and (cfg.TargetPriority == "Gần tâm chuột nhất" or cfg.TargetPriority == "Closest To Crosshair")
        if fovCircle then
            if showFovNow then
                local mLoc = getCrosshairScreenPos(cam)
                fovCircle.Position = mLoc
                fovCircle.Radius = cfg.FOVRadius
                if not fovCircle.Visible then fovCircle.Visible = true end
            elseif fovCircle.Visible then
                fovCircle.Visible = false
            end
        elseif fallbackFov then
            if showFovNow then
                local mLoc = getCrosshairScreenPos(cam)
                local dia = cfg.FOVRadius * 2
                fallbackFov.Position = UDim2.fromOffset(mLoc.X, mLoc.Y)
                fallbackFov.Size = UDim2.fromOffset(dia, dia)
                if not fallbackFov.Visible then fallbackFov.Visible = true end
            elseif fallbackFov.Visible then
                fallbackFov.Visible = false
            end
        end

        local lockValid = isLockValid()
        if lockedTarget and not lockValid then
            lockedTarget = nil
            lockedDist = nil
            uiDirty = true
        end
        local isCastingNow = ((now - lastCastAt) <= 1.5) or (genv.__KENZI_COMBO_RUNNING == true)
        if not lockValid or not isCastingNow then
            local interval = 0.18
            if (now - lastSearchAt) >= interval then
                lastSearchAt = now
                local cand, candDist, candScore = findBestTarget()
                if not lockValid then
                    lockedTarget, lockedDist = cand, candDist
                    uiDirty = true
                elseif cand and cand.Model ~= lockedTarget.Model then
                    -- Đang rảnh: chỉ đổi khi mục tiêu mới tốt hơn >35%
                    local curScore = computeScore(
                        lockedTarget.Humanoid, lockedTarget.AimPart, lockedDist or math.huge,
                        Workspace.CurrentCamera, getCrosshairScreenPos(Workspace.CurrentCamera)
                    )
                    if not curScore or (candScore and candScore < curScore * 0.65) then
                        lockedTarget, lockedDist = cand, candDist
                        uiDirty = true
                    end
                end
            end
        end

        local validTgt = lockedTarget
            and lockedTarget.AimPart
            and lockedTarget.AimPart.Parent
            and lockedTarget.Humanoid
            and lockedTarget.Humanoid.Health > 0

        if not validTgt then
            genv.__KENZI_AIMBOT_ACTIVE = false
            genv.__KENZI_AIMBOT_TARGET_POS = nil
            genv.__KENZI_AIMBOT_TARGET_PART = nil
            genv.__KENZI_AIMBOT_ORIGIN_POS = nil
            if silentMouse.Owner == "Aimbot" then
                silentMouse.Active = false
                silentMouse.TargetPos = nil
                silentMouse.TargetPart = nil
                silentMouse.OriginPos = nil
                silentMouse.Owner = nil
            end
            if (tracerLine and tracerLine.Visible) or (predictDot and predictDot.Visible)
                or (fallbackTracer and fallbackTracer.Visible) or (fallbackDot and fallbackDot.Visible)
                or (pinHighlight and pinHighlight.Adornee ~= nil) then
                if tracerLine then tracerLine.Visible = false end
                if predictDot then predictDot.Visible = false end
                if fallbackTracer then fallbackTracer.Visible = false end
                if fallbackDot then fallbackDot.Visible = false end
                clearPinHighlight()
            end
            if uiDirty and (now - lastUiAt) >= 0.20 then
                uiDirty = false
                lastUiAt = now
                refreshUI()
            end
            return
        end

        updatePinHighlight(lockedTarget.Model)

        local char = localPlr.Character
        local lRoot = char and char:FindFirstChild("HumanoidRootPart")
        local eqTool = getCachedEquippedTool(char)
        local isGun = eqTool and eqTool.ToolTip == "Gun"
        local aimPos = getPredictedAimPos(lockedTarget.AimPart, lRoot, isGun)
        if cfg.SilentAim and not genv.__KENZI_COMBO_RUNNING then
            genv.__KENZI_AIMBOT_TARGET_POS = aimPos
            genv.__KENZI_AIMBOT_TARGET_PART = lockedTarget.AimPart
            genv.__KENZI_AIMBOT_ORIGIN_POS = lRoot and lRoot.Position or nil
        else
            genv.__KENZI_AIMBOT_TARGET_POS = nil
            genv.__KENZI_AIMBOT_TARGET_PART = nil
            genv.__KENZI_AIMBOT_ORIGIN_POS = nil
        end

        local shouldLockNow = (cfg.AimMode == "Khóa liên tục" or cfg.AimMode == "Always Lock") or ((now - lastCastAt) <= 0.55)

        if shouldLockNow and cfg.SilentAim and not genv.__KENZI_COMBO_RUNNING then
            applyAimbotSilentTarget(lockedTarget.AimPart, char, lRoot, aimPos)
        elseif not genv.__KENZI_COMBO_RUNNING then
            genv.__KENZI_AIMBOT_ACTIVE = false
            if silentMouse.Owner == "Aimbot" then
                silentMouse.Active = false
                silentMouse.TargetPos = nil
                silentMouse.TargetPart = nil
                silentMouse.OriginPos = nil
                silentMouse.Owner = nil
            end
        end

        if shouldLockNow and cfg.FaceTargetOnCast and (now - lastCastAt) <= 0.25 and lRoot and lRoot:IsA("BasePart") and not genv.__KENZI_COMBO_RUNNING then
            Core.FaceTargetSafe(char, lRoot, aimPos, 0.45)
        elseif not genv.__KENZI_COMBO_RUNNING then
            Core.RestoreAutoRotate()
        end

        if cam then
            if cfg.ShowTracer then
                local vp, onScreen = cam:WorldToViewportPoint(lockedTarget.AimPart.Position)
                if onScreen and vp.Z > 0 then
                    local vpSize = cam.ViewportSize
                    local fromVec = Vector2.new(vpSize.X * 0.5, vpSize.Y * 0.88)
                    local toVec = Vector2.new(vp.X, vp.Y)
                    if tracerLine then
                        tracerLine.From = fromVec
                        tracerLine.To = toVec
                        tracerLine.Visible = true
                    elseif fallbackTracer then
                        local delta = toVec - fromVec
                        local len = delta.Magnitude
                        if len >= 1 then
                            local mid = (fromVec + toVec) * 0.5
                            fallbackTracer.Position = UDim2.fromOffset(mid.X, mid.Y)
                            fallbackTracer.Size = UDim2.fromOffset(len, 2)
                            fallbackTracer.Rotation = math.deg(math.atan2(delta.Y, delta.X))
                            fallbackTracer.Visible = true
                        else
                            fallbackTracer.Visible = false
                        end
                    end
                else
                    if tracerLine then tracerLine.Visible = false end
                    if fallbackTracer then fallbackTracer.Visible = false end
                end
            else
                if tracerLine then tracerLine.Visible = false end
                if fallbackTracer then fallbackTracer.Visible = false end
            end

            if cfg.ShowPredictDot then
                local pVp, pOn = cam:WorldToViewportPoint(aimPos)
                if pOn and pVp.Z > 0 then
                    if predictDot then
                        predictDot.Position = Vector2.new(pVp.X, pVp.Y)
                        predictDot.Visible = true
                    elseif fallbackDot then
                        fallbackDot.Position = UDim2.fromOffset(pVp.X, pVp.Y)
                        fallbackDot.Visible = true
                    end
                else
                    if predictDot then predictDot.Visible = false end
                    if fallbackDot then fallbackDot.Visible = false end
                end
            else
                if predictDot then predictDot.Visible = false end
                if fallbackDot then fallbackDot.Visible = false end
            end
        end

        if uiDirty and (now - lastUiAt) >= 0.20 then
            uiDirty = false
            lastUiAt = now
            refreshUI()
        end
    end)

    pcall(function()
        RunService:UnbindFromRenderStep("KENZI_AimbotSilentPost")
    end)
    RunService:BindToRenderStep("KENZI_AimbotSilentPost", Enum.RenderPriority.Last.Value + 6, function()
        if Core.State.Disposed or genv.__KENZI_BF_MOUSE_PROXY == true or not cfg.Enabled or not cfg.SilentAim or genv.__KENZI_COMBO_RUNNING then
            return
        end
        if silentMouse.Owner ~= "Aimbot" or not silentMouse.Active or not silentMouse.TargetPos or not bfMouseTable then
            return
        end
        bfMouseTable.Hit = buildAimCFrame(silentMouse.TargetPos, silentMouse.OriginPos)
        if silentMouse.TargetPart and silentMouse.TargetPart.Parent then
            bfMouseTable.Target = silentMouse.TargetPart
        end
    end)

    Core.OnCleanup(function()
        pcall(function()
            RunService:UnbindFromRenderStep("KENZI_AimbotSilentPost")
        end)
        disconnectToolActivated()
        onMobileToolActivated = nil
        genv.__KENZI_AIMBOT_ACTIVE = nil
        genv.__KENZI_AIMBOT_GET_LOCK = nil
        if silentMouse.Owner == "Aimbot" then
            silentMouse.Active = false
            silentMouse.TargetPos = nil
            silentMouse.TargetPart = nil
            silentMouse.OriginPos = nil
            silentMouse.Owner = nil
        end
        if fovCircle then pcall(function() fovCircle:Remove() end) fovCircle = nil end
        if tracerLine then pcall(function() tracerLine:Remove() end) tracerLine = nil end
        if predictDot then pcall(function() predictDot:Remove() end) predictDot = nil end
        if overlayGui then pcall(function() overlayGui:Destroy() end) overlayGui = nil end
        fallbackFov, fallbackTracer, fallbackDot = nil, nil, nil
        restoreAllHitboxes()
        clearPinHighlight()
        Core.RestoreAutoRotate()
    end)

    refreshUI()
    Core.SetModuleStatus("Aimbot", true, "Đã tải v2 (360° Auto-Lock + Trace Ghim)")
end

return Aimbot

]=]

MODULES["TargetLock"] = [=[
--[[
    KENZI - TargetLock.lua
    Trách nhiệm: Tab Khóa Mục Tiêu — danh sách người chơi (3 người / hàng ngang) kèm Avatar, Phe, Bounty,
    HUD nổi xem mục tiêu đang nhìn / đang ghim (tối ưu Mobile), phím tắt Ghim Nhanh (mặc định G),
    nút nổi Ghim cho Mobile (bật/tắt được), và tự động tắt ghim khi kẻ địch bị hạ hoặc rời server.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local TargetLock = {}

local CONFIG_PATH = "KenZi/targetlock_cfg.json"

local function formatBounty(val)
	local num = tonumber(val)
	if not num then
		return "0"
	end
	if num >= 1000000 then
		return string.format("%.2fM", num / 1000000)
	elseif num >= 1000 then
		return string.format("%.1fK", num / 1000)
	end
	return tostring(math.floor(num))
end

local function readPlayerBounty(plr)
	local ls = plr:FindFirstChild("leaderstats")
	if ls then
		local stat = ls:FindFirstChild("Bounty/Honor") or ls:FindFirstChild("Bounty") or ls:FindFirstChild("Honor")
		if stat and stat:IsA("ValueBase") then
			return formatBounty(stat.Value)
		end
	end
	local attr = plr:GetAttribute("Bounty") or plr:GetAttribute("Honor")
	if attr ~= nil then
		return formatBounty(attr)
	end
	return "0"
end

local function readFaction(plr)
	local tName = plr.Team and plr.Team.Name or ""
	if tName == "Marines" then
		return "Hải Quân", Color3.fromRGB(56, 189, 248)
	elseif tName == "Pirates" then
		return "Hải Tặc", Color3.fromRGB(248, 113, 113)
	end
	return (tName ~= "" and tName or "Trung Lập"), Color3.fromRGB(165, 168, 176)
end

function TargetLock.Build(tab, ctx)
	local Core = ctx.Core
	local Components = ctx.Components
	local Library = ctx.WindUI or ctx.Library
	local localPlr = Players.LocalPlayer
	local genv = type(getgenv) == "function" and getgenv() or _G

	local isMobile = (Core.IsMobileClient and Core.IsMobileClient())
		or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)

	local cfg = {
		ConfigVersion = 1,
		ShowHud = true,
		ShowMobilePinBtn = isMobile,
		QuickPinKey = "G",
		HudPosX = -1,
		HudPosY = -1,
		BtnPosX = -1,
		BtnPosY = -1,
	}

	local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
	if okLoad and type(saved) == "table" and tonumber(saved.ConfigVersion) == 1 then
		for k, v in pairs(saved) do
			if cfg[k] ~= nil and type(v) == type(cfg[k]) then
				cfg[k] = v
			end
		end
	end

	local function saveCfg()
		Core.SafeWriteJson(CONFIG_PATH, cfg)
	end

	local avatarCache = {} -- [UserId] = imageUrl
	local function loadAvatarAsync(uid, imgLabel)
		if not uid or uid <= 0 or not imgLabel then
			return
		end
		if avatarCache[uid] then
			imgLabel.Image = avatarCache[uid]
			return
		end
		task.spawn(function()
			local okThumb, thumbUrl, isReady = pcall(function()
				return Players:GetUserThumbnailAsync(uid, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
			end)
			if okThumb and isReady and type(thumbUrl) == "string" and #thumbUrl > 0 then
				avatarCache[uid] = thumbUrl
				if imgLabel and imgLabel.Parent then
					imgLabel.Image = thumbUrl
				end
			end
		end)
	end

	-- ScreenGui cho HUD mục tiêu đang ghim/nhìn & Nút nổi ghim nhanh trên Mobile
	local overlayGui = Instance.new("ScreenGui")
	overlayGui.Name = Core.RandomTagName()
	overlayGui.ResetOnSpawn = false
	overlayGui.IgnoreGuiInset = true
	overlayGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	overlayGui.DisplayOrder = 45
	overlayGui.Parent = Core.GetSafeGuiParent()
	Core.TrackInstance(overlayGui)

	local cam0 = Workspace.CurrentCamera
	local vp0 = (cam0 and cam0.ViewportSize) or Vector2.new(1280, 720)
	local compactHud = isMobile or vp0.X < 900
	local hudW = compactHud and 216 or 256
	local hudH = compactHud and 52 or 60
	local hudX = (cfg.HudPosX >= 0) and math.clamp(cfg.HudPosX, 0, math.max(0, vp0.X - hudW)) or math.max(8, math.floor((vp0.X - hudW) * 0.5))
	local hudY = (cfg.HudPosY >= 0) and math.clamp(cfg.HudPosY, 0, math.max(0, vp0.Y - hudH)) or (compactHud and 98 or 16)

	local hudFrame = Instance.new("Frame")
	hudFrame.Name = "TargetLockHUD"
	hudFrame.Position = UDim2.fromOffset(hudX, hudY)
	hudFrame.Size = UDim2.fromOffset(hudW, hudH)
	hudFrame.BackgroundColor3 = Color3.fromRGB(28, 28, 33)
	hudFrame.BackgroundTransparency = 0.08
	hudFrame.BorderSizePixel = 0
	hudFrame.Visible = cfg.ShowHud
	hudFrame.Parent = overlayGui

	local hudCorner = Instance.new("UICorner")
	hudCorner.CornerRadius = UDim.new(0, 8)
	hudCorner.Parent = hudFrame

	local hudStroke = Instance.new("UIStroke")
	hudStroke.Color = Color3.fromRGB(62, 62, 70)
	hudStroke.Thickness = 1
	hudStroke.Transparency = 0.25
	hudStroke.Parent = hudFrame

	local hudAvtSize = compactHud and 36 or 42
	local hudAvt = Instance.new("ImageLabel")
	hudAvt.Position = UDim2.fromOffset(8, math.floor((hudH - hudAvtSize) * 0.5))
	hudAvt.Size = UDim2.fromOffset(hudAvtSize, hudAvtSize)
	hudAvt.BackgroundColor3 = Color3.fromRGB(38, 38, 44)
	hudAvt.BorderSizePixel = 0
	hudAvt.ScaleType = Enum.ScaleType.Crop
	hudAvt.Image = ""
	hudAvt.Parent = hudFrame
	local hac = Instance.new("UICorner")
	hac.CornerRadius = UDim.new(1, 0)
	hac.Parent = hudAvt

	local textX = hudAvtSize + 16
	local hudStateLbl = Instance.new("TextLabel")
	hudStateLbl.Position = UDim2.fromOffset(textX, 5)
	hudStateLbl.Size = UDim2.new(1, -(textX + 8), 0, 14)
	hudStateLbl.BackgroundTransparency = 1
	hudStateLbl.Font = Enum.Font.GothamBold
	hudStateLbl.Text = "NHÌN MỤC TIÊU"
	hudStateLbl.TextColor3 = Color3.fromRGB(165, 168, 176)
	hudStateLbl.TextSize = compactHud and 9 or 10
	hudStateLbl.TextXAlignment = Enum.TextXAlignment.Left
	hudStateLbl.Parent = hudFrame

	local hudNameLbl = Instance.new("TextLabel")
	hudNameLbl.Position = UDim2.fromOffset(textX, 18)
	hudNameLbl.Size = UDim2.new(1, -(textX + 8), 0, 16)
	hudNameLbl.BackgroundTransparency = 1
	hudNameLbl.Font = Enum.Font.GothamBold
	hudNameLbl.Text = "Chưa có mục tiêu"
	hudNameLbl.TextColor3 = Color3.fromRGB(244, 244, 246)
	hudNameLbl.TextSize = compactHud and 11 or 12
	hudNameLbl.TextXAlignment = Enum.TextXAlignment.Left
	hudNameLbl.TextTruncate = Enum.TextTruncate.AtEnd
	hudNameLbl.Parent = hudFrame

	local hudInfoLbl = Instance.new("TextLabel")
	hudInfoLbl.Position = UDim2.fromOffset(textX, 34)
	hudInfoLbl.Size = UDim2.new(1, -(textX + 8), 0, 14)
	hudInfoLbl.BackgroundTransparency = 1
	hudInfoLbl.Font = Enum.Font.GothamSemibold
	hudInfoLbl.Text = "Nhìn về phía địch để chọn"
	hudInfoLbl.TextColor3 = Color3.fromRGB(250, 204, 21)
	hudInfoLbl.TextSize = compactHud and 9.5 or 10.5
	hudInfoLbl.TextXAlignment = Enum.TextXAlignment.Left
	hudInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd
	hudInfoLbl.Parent = hudFrame

	-- Kéo thả HUD
	local hudDragging, hudTouch, hudDragStart, hudStartPos = false, nil, nil, nil
	Core.Connect(hudFrame.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			hudDragging = true
			hudTouch = input
			hudDragStart = input.Position
			hudStartPos = hudFrame.Position
		end
	end)
	Core.Connect(UserInputService.InputChanged, function(input)
		if hudDragging and (input.UserInputType == Enum.UserInputType.MouseMovement or (input.UserInputType == Enum.UserInputType.Touch and input == hudTouch)) then
			local delta = input.Position - hudDragStart
			local c = Workspace.CurrentCamera
			local v = c and c.ViewportSize or Vector2.new(1280, 720)
			local nx = math.clamp(hudStartPos.X.Offset + delta.X, 0, math.max(0, v.X - hudW))
			local ny = math.clamp(hudStartPos.Y.Offset + delta.Y, 0, math.max(0, v.Y - hudH))
			hudFrame.Position = UDim2.fromOffset(nx, ny)
		end
	end)
	Core.Connect(UserInputService.InputEnded, function(input)
		if hudDragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input == hudTouch) then
			hudDragging = false
			cfg.HudPosX = hudFrame.Position.X.Offset
			cfg.HudPosY = hudFrame.Position.Y.Offset
			saveCfg()
		end
	end)

	-- Nút nổi Ghim Mục Tiêu cho Mobile (bật/tắt được)
	local btnW, btnH = 74, 38
	local btnX = (cfg.BtnPosX >= 0) and math.clamp(cfg.BtnPosX, 0, math.max(0, vp0.X - btnW)) or math.max(12, vp0.X - btnW - 18)
	local btnY = (cfg.BtnPosY >= 0) and math.clamp(cfg.BtnPosY, 0, math.max(0, vp0.Y - btnH)) or math.floor(vp0.Y * 0.42)

	local mobilePinBtn = Instance.new("TextButton")
	mobilePinBtn.Name = "MobileQuickPinBtn"
	mobilePinBtn.Position = UDim2.fromOffset(btnX, btnY)
	mobilePinBtn.Size = UDim2.fromOffset(btnW, btnH)
	mobilePinBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 38)
	mobilePinBtn.BackgroundTransparency = 0.08
	mobilePinBtn.BorderSizePixel = 0
	mobilePinBtn.AutoButtonColor = false
	mobilePinBtn.Font = Enum.Font.GothamBold
	mobilePinBtn.Text = "GHIM"
	mobilePinBtn.TextColor3 = Color3.fromRGB(244, 244, 246)
	mobilePinBtn.TextSize = 11.5
	mobilePinBtn.Visible = cfg.ShowMobilePinBtn
	mobilePinBtn.Parent = overlayGui

	local mbc = Instance.new("UICorner")
	mbc.CornerRadius = UDim.new(0, 10)
	mbc.Parent = mobilePinBtn

	local mbStroke = Instance.new("UIStroke")
	mbStroke.Color = Color3.fromRGB(0, 183, 255)
	mbStroke.Thickness = 1.2
	mbStroke.Transparency = 0.2
	mbStroke.Parent = mobilePinBtn

	-- Tìm mục tiêu đang ở phía trước hướng nhìn Camera
	local function findLookedAtPlayer()
		local cam = Workspace.CurrentCamera
		local char = localPlr and localPlr.Character
		local lRoot = char and char:FindFirstChild("HumanoidRootPart")
		if not cam or not lRoot then
			return nil, nil
		end
		local camPos = cam.CFrame.Position
		local camLook = cam.CFrame.LookVector
		local bestPlr, bestDist, bestScore = nil, nil, math.huge

		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= localPlr then
				local pChar = plr.Character
				local hum = pChar and pChar:FindFirstChildOfClass("Humanoid")
				local root = pChar and pChar:FindFirstChild("HumanoidRootPart")
				if hum and hum.Health > 0 and root and root:IsA("BasePart") then
					local toTarget = root.Position - camPos
					local dist = toTarget.Magnitude
					if dist > 1 and dist <= 2000 then
						local dir = toTarget / dist
						local dot = camLook:Dot(dir)
						if dot > 0.35 then
							local realDist = (lRoot.Position - root.Position).Magnitude
							local anglePenalty = (1 - dot) * 800
							local score = anglePenalty + realDist * 0.15
							if score < bestScore then
								bestScore = score
								bestPlr = plr
								bestDist = realDist
							end
						end
					end
				end
			end
		end
		return bestPlr, bestDist
	end

	-- UI Controls trong Tab Khóa Mục Tiêu
	Components.Section(tab, Core, "Mục Tiêu Đang Ghim")
	local statusPara = Components.Paragraph(tab, Core, "Chưa ghim mục tiêu nào", "Chọn 'Ghim' bên dưới hoặc nhìn về phía địch rồi bấm phím tắt.")

	local quickPinToggle
	Components.Button(tab, Core, "Bỏ Ghim Hiện Tại", "Tắt ghim mục tiêu và quay lại chế độ chọn mục tiêu bình thường", function()
		if quickPinToggle then
			quickPinToggle(nil, true)
		end
	end)

	Components.Section(tab, Core, "HUD & Ghim Nhanh (PC / Mobile)")
	Components.Toggle(tab, Core, "Hiện HUD Ghim Mục Tiêu", "Hiện bảng nổi xem mục tiêu đang nhìn & mục tiêu đang bị ghim", cfg.ShowHud, function(v)
		cfg.ShowHud = v
		hudFrame.Visible = v
		saveCfg()
	end)

	Components.Keybind(tab, Core, "Phím Tắt Ghim Nhanh", "Nhìn về phía kẻ địch rồi bấm phím này để ghim / bỏ ghim", cfg.QuickPinKey, function(keyName)
		local k = tostring(keyName or "G")
		if k ~= cfg.QuickPinKey then
			cfg.QuickPinKey = k
			saveCfg()
		end
		if quickPinToggle then
			quickPinToggle()
		end
	end)

	Components.Toggle(tab, Core, "Hiện Nút Ghim Nổi (Mobile)", "Hiện nút nổi GHIM trên màn hình để ghim nhanh giống phím tắt PC", cfg.ShowMobilePinBtn, function(v)
		cfg.ShowMobilePinBtn = v
		mobilePinBtn.Visible = v
		saveCfg()
	end)

	Components.Section(tab, Core, "Danh Sách Người Chơi (3 người / hàng)")

	local container = tab:GetContainer()
	local gridHolder = Instance.new("Frame")
	gridHolder.Name = "TargetLockGrid"
	gridHolder.LayoutOrder = 100
	gridHolder.Size = UDim2.new(1, 0, 0, 0)
	gridHolder.AutomaticSize = Enum.AutomaticSize.Y
	gridHolder.BackgroundTransparency = 1
	gridHolder.Parent = container

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.333, -5, 0, 88)
	gridLayout.CellPadding = UDim2.fromOffset(6, 6)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = gridHolder

	local playerCards = {}
	local pinnedDeathConn = nil

	local function disconnectPinnedDeath()
		if pinnedDeathConn then
			pcall(function() pinnedDeathConn:Disconnect() end)
			pinnedDeathConn = nil
		end
	end

	local function refreshAllCardButtons()
		local pinnedId = genv.__KENZI_PINNED_TARGET_USERID
		local isPinnedAny = (pinnedId ~= nil)
		mobilePinBtn.Text = isPinnedAny and "BỎ GHIM" or "GHIM"
		mobilePinBtn.BackgroundColor3 = isPinnedAny and Color3.fromRGB(0, 120, 180) or Color3.fromRGB(32, 32, 38)

		for plr, entry in pairs(playerCards) do
			local isPinned = (pinnedId ~= nil and plr.UserId == pinnedId)
			entry.PinBtn.BackgroundColor3 = isPinned and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(36, 36, 42)
			entry.PinBtn.Text = isPinned and "Đang Ghim ✓" or "Ghim"
			entry.PinBtn.TextColor3 = isPinned and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(228, 228, 234)
			entry.Stroke.Color = isPinned and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(62, 62, 70)
			entry.Stroke.Transparency = isPinned and 0.15 or 0.45
		end
	end

	local function unpinTarget(reasonText)
		if genv.__KENZI_PINNED_TARGET_USERID == nil then
			return
		end
		genv.__KENZI_PINNED_TARGET_USERID = nil
		disconnectPinnedDeath()
		Components.UpdateParagraph(
			statusPara,
			Core,
			"Chưa ghim mục tiêu nào",
			reasonText or "Đã tự động tắt ghim và quay lại bình thường."
		)
		refreshAllCardButtons()
		if reasonText then
			Components.Notify(Library, Core, "Khóa Mục Tiêu", reasonText, 3)
		end
	end

	local function watchPinnedHumanoid(plr)
		disconnectPinnedDeath()
		local char = plr and plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			pinnedDeathConn = hum.Died:Connect(function()
				if genv.__KENZI_PINNED_TARGET_USERID == plr.UserId then
					unpinTarget(plr.Name .. " đã bị hạ — Tự động tắt ghim!")
				end
			end)
		end
	end

	local function pinTarget(plr)
		if not plr or not plr.Parent then
			return
		end
		if genv.__KENZI_PINNED_TARGET_USERID == plr.UserId then
			unpinTarget("Đã bỏ ghim " .. plr.Name)
			return
		end
		genv.__KENZI_PINNED_TARGET_USERID = plr.UserId
		local fac, _ = readFaction(plr)
		local bounty = readPlayerBounty(plr)
		Components.UpdateParagraph(
			statusPara,
			Core,
			"Đang Ghim: " .. plr.Name,
			string.format("Phe: %s  |  Bounty: %s  (Tự tắt ghim khi địch bị hạ)", fac, bounty)
		)
		watchPinnedHumanoid(plr)
		refreshAllCardButtons()
		Components.Notify(Library, Core, "Khóa Mục Tiêu", "Đã ghim: " .. plr.Name, 2)
	end

	quickPinToggle = function(explicitPlr, forceUnpin)
		if forceUnpin or genv.__KENZI_PINNED_TARGET_USERID ~= nil then
			unpinTarget("Đã bỏ ghim mục tiêu")
			return
		end
		local target = explicitPlr
		if not target then
			target = findLookedAtPlayer()
		end
		if target then
			pinTarget(target)
		else
			Components.Notify(Library, Core, "Khóa Mục Tiêu", "Hãy nhìn về phía kẻ địch để ghim!", 2)
		end
	end

	-- Kéo thả + bấm nút MobileQuickPinBtn (chống double-tap)
	local btnDrag, btnTouch, btnStart, btnOrigin, btnMoved, lastBtnTap = false, nil, nil, nil, false, 0
	Core.Connect(mobilePinBtn.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			btnDrag = true
			btnTouch = input
			btnStart = input.Position
			btnOrigin = mobilePinBtn.Position
			btnMoved = false
		end
	end)
	Core.Connect(UserInputService.InputChanged, function(input)
		if btnDrag and (input.UserInputType == Enum.UserInputType.MouseMovement or (input.UserInputType == Enum.UserInputType.Touch and input == btnTouch)) then
			local delta = input.Position - btnStart
			if delta.Magnitude > 8 then
				btnMoved = true
				local c = Workspace.CurrentCamera
				local v = c and c.ViewportSize or Vector2.new(1280, 720)
				local nx = math.clamp(btnOrigin.X.Offset + delta.X, 0, math.max(0, v.X - btnW))
				local ny = math.clamp(btnOrigin.Y.Offset + delta.Y, 0, math.max(0, v.Y - btnH))
				mobilePinBtn.Position = UDim2.fromOffset(nx, ny)
			end
		end
	end)
	Core.Connect(UserInputService.InputEnded, function(input)
		if btnDrag and (input.UserInputType == Enum.UserInputType.MouseButton1 or input == btnTouch) then
			btnDrag = false
			if btnMoved then
				cfg.BtnPosX = mobilePinBtn.Position.X.Offset
				cfg.BtnPosY = mobilePinBtn.Position.Y.Offset
				saveCfg()
			else
				local now = os.clock()
				if (now - lastBtnTap) >= 0.30 then
					lastBtnTap = now
					quickPinToggle()
				end
			end
		end
	end)

	local function buildPlayerCard(plr, order)
		if plr == localPlr or playerCards[plr] then
			return
		end
		local card = Instance.new("Frame")
		card.Name = "TargetCard_" .. plr.Name
		card.LayoutOrder = order
		card.BackgroundColor3 = Color3.fromRGB(45, 45, 51)
		card.BorderSizePixel = 0
		card.Parent = gridHolder

		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = card

		local st = Instance.new("UIStroke")
		st.Color = Color3.fromRGB(62, 62, 70)
		st.Thickness = 1
		st.Transparency = 0.45
		st.Parent = card

		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 6)
		pad.PaddingBottom = UDim.new(0, 6)
		pad.PaddingLeft = UDim.new(0, 7)
		pad.PaddingRight = UDim.new(0, 7)
		pad.Parent = card

		local avt = Instance.new("ImageLabel")
		avt.Name = "Avatar"
		avt.Position = UDim2.fromOffset(0, 2)
		avt.Size = UDim2.fromOffset(36, 36)
		avt.BackgroundColor3 = Color3.fromRGB(32, 32, 37)
		avt.BorderSizePixel = 0
		avt.ScaleType = Enum.ScaleType.Crop
		avt.Parent = card

		local avtCorner = Instance.new("UICorner")
		avtCorner.CornerRadius = UDim.new(1, 0)
		avtCorner.Parent = avt

		local avtStroke = Instance.new("UIStroke")
		avtStroke.Color = Color3.fromRGB(72, 74, 82)
		avtStroke.Thickness = 1
		avtStroke.Parent = avt

		loadAvatarAsync(plr.UserId, avt)

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.fromOffset(42, 0)
		nameLbl.Size = UDim2.new(1, -42, 0, 15)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.GothamBold
		nameLbl.Text = plr.DisplayName ~= plr.Name and (plr.DisplayName .. " (@" .. plr.Name .. ")") or plr.Name
		nameLbl.TextColor3 = Color3.fromRGB(244, 244, 246)
		nameLbl.TextSize = 10.5
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.Parent = card

		local facText, facColor = readFaction(plr)
		local facLbl = Instance.new("TextLabel")
		facLbl.Position = UDim2.fromOffset(42, 16)
		facLbl.Size = UDim2.new(1, -42, 0, 13)
		facLbl.BackgroundTransparency = 1
		facLbl.Font = Enum.Font.GothamSemibold
		facLbl.Text = facText
		facLbl.TextColor3 = facColor
		facLbl.TextSize = 9.5
		facLbl.TextXAlignment = Enum.TextXAlignment.Left
		facLbl.Parent = card

		local bountyLbl = Instance.new("TextLabel")
		bountyLbl.Position = UDim2.fromOffset(42, 30)
		bountyLbl.Size = UDim2.new(1, -42, 0, 13)
		bountyLbl.BackgroundTransparency = 1
		bountyLbl.Font = Enum.Font.GothamSemibold
		bountyLbl.Text = "Bounty: " .. readPlayerBounty(plr)
		bountyLbl.TextColor3 = Color3.fromRGB(250, 204, 21)
		bountyLbl.TextSize = 9.5
		bountyLbl.TextXAlignment = Enum.TextXAlignment.Left
		bountyLbl.TextTruncate = Enum.TextTruncate.AtEnd
		bountyLbl.Parent = card

		local pinBtn = Instance.new("TextButton")
		pinBtn.AnchorPoint = Vector2.new(0, 1)
		pinBtn.Position = UDim2.new(0, 0, 1, 0)
		pinBtn.Size = UDim2.new(1, 0, 0, 24)
		pinBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 42)
		pinBtn.BorderSizePixel = 0
		pinBtn.AutoButtonColor = false
		pinBtn.Font = Enum.Font.GothamBold
		pinBtn.Text = "Ghim"
		pinBtn.TextColor3 = Color3.fromRGB(228, 228, 234)
		pinBtn.TextSize = 10.5
		pinBtn.Parent = card

		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(0, 5)
		bc.Parent = pinBtn

		pinBtn.MouseButton1Click:Connect(function()
			pinTarget(plr)
		end)

		playerCards[plr] = {
			Card = card,
			Stroke = st,
			NameLbl = nameLbl,
			FactionLbl = facLbl,
			BountyLbl = bountyLbl,
			PinBtn = pinBtn,
		}
	end

	local function syncPlayerList()
		local order = 0
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= localPlr then
				order += 1
				if not playerCards[plr] then
					buildPlayerCard(plr, order)
				else
					local entry = playerCards[plr]
					entry.Card.LayoutOrder = order
					local facText, facColor = readFaction(plr)
					entry.FactionLbl.Text = facText
					entry.FactionLbl.TextColor3 = facColor
					entry.BountyLbl.Text = "Bounty: " .. readPlayerBounty(plr)
				end
			end
		end
		refreshAllCardButtons()
	end

	Core.Connect(Players.PlayerAdded, function()
		task.defer(syncPlayerList)
	end)

	Core.Connect(Players.PlayerRemoving, function(plr)
		if genv.__KENZI_PINNED_TARGET_USERID == plr.UserId then
			unpinTarget(plr.Name .. " đã rời server — Tự động tắt ghim!")
		end
		local entry = playerCards[plr]
		if entry then
			playerCards[plr] = nil
			pcall(function() entry.Card:Destroy() end)
		end
	end)

	local lastSyncAt = 0
	local lastHudAt = 0
	local lastHudUid = nil

	Core.Connect(RunService.Heartbeat, function()
		if Core.State.Disposed then
			return
		end
		local now = os.clock()
		local pinnedId = genv.__KENZI_PINNED_TARGET_USERID
		local pinnedPlr = nil

		if pinnedId ~= nil then
			pinnedPlr = Players:GetPlayerByUserId(pinnedId)
			if not pinnedPlr then
				unpinTarget("Mục tiêu ghim không còn trong server — Tự động tắt ghim!")
			else
				local char = pinnedPlr.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if hum and hum.Health <= 0 then
					unpinTarget(pinnedPlr.Name .. " đã bị hạ — Tự động tắt ghim!")
					pinnedPlr = nil
				end
			end
		end

		if cfg.ShowHud and (now - lastHudAt) >= 0.12 then
			lastHudAt = now
			if pinnedPlr then
				local lRoot = localPlr.Character and localPlr.Character:FindFirstChild("HumanoidRootPart")
				local pRoot = pinnedPlr.Character and pinnedPlr.Character:FindFirstChild("HumanoidRootPart")
				local dist = (lRoot and pRoot) and math.floor((lRoot.Position - pRoot.Position).Magnitude) or 0
				local facText, _ = readFaction(pinnedPlr)
				local bounty = readPlayerBounty(pinnedPlr)

				hudStateLbl.Text = "ĐÃ GHIM ✓"
				hudStateLbl.TextColor3 = Color3.fromRGB(0, 183, 255)
				hudStroke.Color = Color3.fromRGB(0, 183, 255)
				hudNameLbl.Text = pinnedPlr.Name
				hudInfoLbl.Text = string.format("%s • %s • %dm", facText, bounty, dist)
				if lastHudUid ~= pinnedPlr.UserId then
					lastHudUid = pinnedPlr.UserId
					loadAvatarAsync(pinnedPlr.UserId, hudAvt)
				end
			else
				local lookPlr, lookDist = findLookedAtPlayer()
				hudStroke.Color = Color3.fromRGB(62, 62, 70)
				if lookPlr then
					local facText, _ = readFaction(lookPlr)
					local bounty = readPlayerBounty(lookPlr)
					hudStateLbl.Text = string.format("NHÌN MỤC TIÊU [%s]", cfg.QuickPinKey)
					hudStateLbl.TextColor3 = Color3.fromRGB(56, 189, 248)
					hudNameLbl.Text = lookPlr.Name
					hudInfoLbl.Text = string.format("%s • %s • %dm", facText, bounty, math.floor(lookDist or 0))
					if lastHudUid ~= lookPlr.UserId then
						lastHudUid = lookPlr.UserId
						loadAvatarAsync(lookPlr.UserId, hudAvt)
					end
				else
					hudStateLbl.Text = string.format("NHÌN MỤC TIÊU [%s]", cfg.QuickPinKey)
					hudStateLbl.TextColor3 = Color3.fromRGB(165, 168, 176)
					hudNameLbl.Text = "Chưa có mục tiêu"
					hudInfoLbl.Text = "Nhìn về phía địch để ghim nhanh"
					if lastHudUid ~= 0 then
						lastHudUid = 0
						hudAvt.Image = ""
					end
				end
			end
		end

		if (now - lastSyncAt) >= 2.0 then
			lastSyncAt = now
			syncPlayerList()
		end
	end)

	Core.OnCleanup(function()
		disconnectPinnedDeath()
		genv.__KENZI_PINNED_TARGET_USERID = nil
		table.clear(playerCards)
		if overlayGui and overlayGui.Parent then
			pcall(function() overlayGui:Destroy() end)
		end
	end)

	syncPlayerList()
	Core.SetModuleStatus("TargetLock", true, "Đã tải v2 (HUD + Ghim Nhanh)")
end

return TargetLock

]=]

MODULES["CooldownHUD"] = [=[
--[[
    KENZI - CooldownHUD.lua (v2 - Horizontal Bar Layout)
    Trách nhiệm:
    - Hiển thị trạng thái Combo ở trên (IDLE / chiêu đang tung + bước chờ tiếp theo).
    - Hiển thị hàng thanh hồi chiêu ngang cho tối đa 4 loại vũ khí (Melee, Fruit, Sword, Gun)
      tùy theo vũ khí người chơi đang sở hữu (có bao nhiêu loại hiện bấy nhiêu).
    - Mỗi chiêu sử dụng trừ đi 1/N thanh (ví dụ Melee 3 chiêu trừ 1/3, dùng hết 3 chiêu mất hết)
      và đầy lên từ từ theo tiến trình hồi chiêu thực tế.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CooldownHUD = {}

local CONFIG_PATH = "KenZi/cooldownhud_v3_cfg.json"

local DEFAULT_CFG = {
	ConfigVersion = 2,
	Enabled = true,
	LockPosition = false,
	Opacity = 0.35,
	PosX = -1, -- -1 = auto center bottom
	PosY = -1,
}

local SKILL_KEYS = { "Z", "X", "C", "V", "F" }

local TOOL_CATEGORIES = {
	{
		Name = "Melee",
		Slot = 1,
		DefaultKeys = { "Z", "X", "C" },
		Keywords = { "melee", "fighting", "combat", "sanguine", "godhuman", "superhuman", "dragon talon", "sharkman", "electric claw", "death step", "dark step" },
	},
	{
		Name = "Fruit",
		Slot = 2,
		DefaultKeys = { "Z", "X", "C", "V", "F" },
		Keywords = { "fruit", "blox fruit", "portal", "kitsune", "dough", "leopard", "buddha", "venom", "rumble", "ice", "light", "magma", "spirit", "control", "shadow", "trex", "mammoth", "gas", "yeti", "dragon" },
	},
	{
		Name = "Sword",
		Slot = 3,
		DefaultKeys = { "Z", "X" },
		Keywords = { "sword", "katana", "cdk", "cursed dual", "ttk", "true triple", "yama", "tushita", "spikey", "cane", "trident", "anchor", "lamp", "buddy", "rengoku", "saber", "bisento", "pole", "gravity", "shark" },
	},
	{
		Name = "Gun",
		Slot = 4,
		DefaultKeys = { "Z", "X" },
		Keywords = { "gun", "guitar", "skull", "soul", "kabucha", "acidum", "bizarre", "serpent", "bow", "dragonstorm" },
	},
}

local function classifyTool(tool)
	local wType = string.lower(tostring(tool:GetAttribute("WeaponType") or tool.ToolTip or ""))
	local tName = string.lower(tool.Name)
	for _, cat in ipairs(TOOL_CATEGORIES) do
		for _, kw in ipairs(cat.Keywords) do
			if wType:find(kw, 1, true) or tName:find(kw, 1, true) then
				return cat
			end
		end
	end
	return nil
end

local function getWeaponsByCategory(localPlr)
	local byCat = {}
	local seen = {}

	local function scan(container, isEquipped)
		if not container then
			return
		end
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") and not seen[child] then
				seen[child] = true
				local cat = classifyTool(child)
				if cat then
					local prev = byCat[cat.Slot]
					if not prev or isEquipped then
						byCat[cat.Slot] = {
							Tool = child,
							Category = cat,
							Equipped = isEquipped,
						}
					end
				end
			end
		end
	end

	scan(localPlr.Character, true)
	scan(localPlr:FindFirstChildOfClass("Backpack"), false)

	local list = {}
	for _, cat in ipairs(TOOL_CATEGORIES) do
		if byCat[cat.Slot] then
			table.insert(list, byCat[cat.Slot])
		end
	end
	return list
end

local function computeWeaponFillRatio(skillsGui, toolName, defaultKeys)
	local toolFrame = skillsGui and skillsGui:FindFirstChild(toolName) or nil
	local skillCount = 0
	local readySum = 0

	if toolFrame then
		for _, key in ipairs(SKILL_KEYS) do
			local keyFrame = toolFrame:FindFirstChild(key)
			if keyFrame then
				skillCount += 1
				local cdFrame = keyFrame:FindFirstChild("Cooldown")
				if cdFrame and cdFrame:IsA("GuiObject") and cdFrame.Visible then
					local scale = math.clamp(cdFrame.Size.X.Scale, 0, 1)
					if scale <= 0.015 then
						readySum += 1
					else
						readySum += (1 - scale)
					end
				else
					readySum += 1
				end
			end
		end
	end

	if skillCount == 0 then
		return 1
	end
	return math.clamp(readySum / skillCount, 0, 1)
end

function CooldownHUD.Build(tab, ctx)
	local Core = ctx.Core
	local Components = ctx.Components
	local localPlr = Players.LocalPlayer

	local cfg = {}
	for k, v in pairs(DEFAULT_CFG) do
		cfg[k] = v
	end
	local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
	if okLoad and type(saved) == "table" and tonumber(saved.ConfigVersion) == DEFAULT_CFG.ConfigVersion then
		for k, v in pairs(saved) do
			if cfg[k] ~= nil and type(v) == type(cfg[k]) then
				cfg[k] = v
			end
		end
	end

	local function saveCfg()
		cfg.ConfigVersion = DEFAULT_CFG.ConfigVersion
		Core.SafeWriteJson(CONFIG_PATH, cfg)
	end

	local guiParent = Core.GetSafeGuiParent()
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = Core.RandomTagName()
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Enabled = cfg.Enabled
	screenGui.Parent = guiParent
	Core.TrackInstance(screenGui)

	local isMobileHud = (Core.IsMobileClient and Core.IsMobileClient())
		or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)

	local function isCompactViewport()
		local cam = Workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		return isMobileHud or vp.X < 900
	end

	local compact = isCompactViewport()
	local titleW = compact and 240 or 360
	local titleH = compact and 18 or 22
	local titleSz = compact and 13 or 18
	local subH = compact and 12 or 14
	local subSz = compact and 9.5 or 11
	local slotW = compact and 58 or 86
	local slotH = compact and 22 or 28
	local trackH = compact and 6 or 9
	local lblY = compact and 10 or 14
	local lblSz = compact and 9.5 or 11
	local rowGap = compact and 5 or 8
	local estW = compact and 260 or 390
	local estH = compact and 58 or 86

	local function getDefaultPosition(frameSize)
		local cam = Workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		local fw = (frameSize and frameSize.X > 0) and frameSize.X or estW
		local fh = (frameSize and frameSize.Y > 0) and frameSize.Y or estH
		local x = math.floor((vp.X - fw) * 0.5)
		local y = isCompactViewport() and 42 or math.floor(vp.Y - fh - 115)
		return math.max(0, x), math.max(0, y)
	end

	local function clampHudPosition(x, y, frameSize)
		local cam = Workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		local fw = (frameSize and frameSize.X > 0) and frameSize.X or estW
		local fh = (frameSize and frameSize.Y > 0) and frameSize.Y or estH
		local maxX = math.max(0, math.floor(vp.X - math.max(60, fw)))
		local maxY = math.max(0, math.floor(vp.Y - math.max(40, fh)))
		return math.clamp(math.floor(x), 0, maxX), math.clamp(math.floor(y), 0, maxY)
	end

	local initX, initY
	if cfg.PosX >= 0 and cfg.PosY >= 0 then
		initX, initY = clampHudPosition(cfg.PosX, cfg.PosY, Vector2.new(estW, estH))
	else
		initX, initY = getDefaultPosition(Vector2.new(estW, estH))
	end

	local mainFrame = Instance.new("Frame")
	mainFrame.Name = "CooldownMainPanel"
	mainFrame.Size = UDim2.fromOffset(0, 0)
	mainFrame.AutomaticSize = Enum.AutomaticSize.XY
	mainFrame.Position = UDim2.fromOffset(initX, initY)
	mainFrame.BackgroundTransparency = 1
	mainFrame.BorderSizePixel = 0
	mainFrame.Parent = screenGui

	local mainCorner = Instance.new("UICorner")
	mainCorner.CornerRadius = UDim.new(0, 10)
	mainCorner.Parent = mainFrame

	local mainPad = Instance.new("UIPadding")
	mainPad.PaddingTop = UDim.new(0, compact and 3 or 6)
	mainPad.PaddingBottom = UDim.new(0, compact and 3 or 6)
	mainPad.PaddingLeft = UDim.new(0, compact and 6 or 12)
	mainPad.PaddingRight = UDim.new(0, compact and 6 or 12)
	mainPad.Parent = mainFrame

	local mainLayout = Instance.new("UIListLayout")
	mainLayout.SortOrder = Enum.SortOrder.LayoutOrder
	mainLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	mainLayout.Padding = UDim.new(0, compact and 2 or 3)
	mainLayout.Parent = mainFrame

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "ComboStatusTitle"
	titleLbl.LayoutOrder = 1
	titleLbl.Size = UDim2.fromOffset(titleW, titleH)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.TextSize = titleSz
	titleLbl.TextColor3 = Color3.fromRGB(245, 247, 250)
	titleLbl.TextStrokeTransparency = 0.25
	titleLbl.TextStrokeColor3 = Color3.new(0, 0, 0)
	titleLbl.Text = "IDLE"
	titleLbl.Parent = mainFrame

	local subLbl = Instance.new("TextLabel")
	subLbl.Name = "ComboStatusSub"
	subLbl.LayoutOrder = 2
	subLbl.Size = UDim2.fromOffset(titleW, subH)
	subLbl.BackgroundTransparency = 1
	subLbl.Font = Enum.Font.GothamSemibold
	subLbl.TextSize = subSz
	subLbl.TextColor3 = Color3.fromRGB(220, 225, 232)
	subLbl.TextStrokeTransparency = 0.25
	subLbl.TextStrokeColor3 = Color3.new(0, 0, 0)
	subLbl.Text = "READY"
	subLbl.Parent = mainFrame

	local barsRow = Instance.new("Frame")
	barsRow.Name = "WeaponBarsRow"
	barsRow.LayoutOrder = 3
	barsRow.Size = UDim2.fromOffset(0, slotH)
	barsRow.AutomaticSize = Enum.AutomaticSize.X
	barsRow.BackgroundTransparency = 1
	barsRow.Parent = mainFrame

	local barsLayout = Instance.new("UIListLayout")
	barsLayout.FillDirection = Enum.FillDirection.Horizontal
	barsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	barsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	barsLayout.Padding = UDim.new(0, rowGap)
	barsLayout.Parent = barsRow

	-- Dragging logic
	local dragging = false
	local activeDragInput = nil
	local dragStart, startPos
	Core.Connect(mainFrame.InputBegan, function(input)
		if cfg.LockPosition then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			activeDragInput = input
			dragStart = input.Position
			startPos = mainFrame.Position
		end
	end)
	Core.Connect(UserInputService.InputChanged, function(input)
		if not dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement
			or (input.UserInputType == Enum.UserInputType.Touch and input == activeDragInput) then
			local delta = input.Position - dragStart
			local nx, ny = clampHudPosition(startPos.X.Offset + delta.X, startPos.Y.Offset + delta.Y, mainFrame.AbsoluteSize)
			mainFrame.Position = UDim2.fromOffset(nx, ny)
		end
	end)
	Core.Connect(UserInputService.InputEnded, function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1
			or (input.UserInputType == Enum.UserInputType.Touch and input == activeDragInput)) then
			dragging = false
			activeDragInput = nil
			cfg.PosX = mainFrame.Position.X.Offset
			cfg.PosY = mainFrame.Position.Y.Offset
			saveCfg()
		end
	end)

	-- Pool 4 weapon slot widgets (Melee, Fruit, Sword, Gun)
	local BAR_COLOR_EQUIPPED = Color3.fromRGB(92, 255, 145)
	local BAR_COLOR_DEFAULT = Color3.fromRGB(245, 200, 75)
	local LABEL_COLOR_EQUIPPED = Color3.fromRGB(92, 255, 145)
	local LABEL_COLOR_DEFAULT = Color3.fromRGB(230, 234, 240)
	local TRACK_BG = Color3.fromRGB(20, 22, 26)

	local slotPool = {}
	for i, cat in ipairs(TOOL_CATEGORIES) do
		local slotFrame = Instance.new("Frame")
		slotFrame.Name = "Slot_" .. cat.Name
		slotFrame.LayoutOrder = i
		slotFrame.Size = UDim2.fromOffset(slotW, slotH)
		slotFrame.BackgroundTransparency = 1
		slotFrame.Visible = false
		slotFrame.Parent = barsRow

		local track = Instance.new("Frame")
		track.Name = "Track"
		track.Position = UDim2.fromOffset(0, 2)
		track.Size = UDim2.new(1, 0, 0, trackH)
		track.BackgroundColor3 = TRACK_BG
		track.BorderSizePixel = 0
		track.ClipsDescendants = true
		track.Parent = slotFrame

		local trackCorner = Instance.new("UICorner")
		trackCorner.CornerRadius = UDim.new(1, 0)
		trackCorner.Parent = track

		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.Size = UDim2.fromScale(1, 1)
		fill.BackgroundColor3 = BAR_COLOR_DEFAULT
		fill.BorderSizePixel = 0
		fill.Parent = track

		local fillCorner = Instance.new("UICorner")
		fillCorner.CornerRadius = UDim.new(1, 0)
		fillCorner.Parent = fill

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Name = "Label"
		nameLbl.Position = UDim2.fromOffset(0, lblY)
		nameLbl.Size = UDim2.new(1, 0, 0, 12)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.GothamSemibold
		nameLbl.TextSize = lblSz
		nameLbl.TextColor3 = LABEL_COLOR_DEFAULT
		nameLbl.TextStrokeTransparency = 0.25
		nameLbl.TextStrokeColor3 = Color3.new(0, 0, 0)
		nameLbl.Text = cat.Name
		nameLbl.Parent = slotFrame

		slotPool[cat.Slot] = {
			Frame = slotFrame,
			Fill = fill,
			Label = nameLbl,
			LastVisible = false,
			LastRatio = -1,
			LastEquipped = nil,
		}
	end

	-- UI Tab Controls
	Components.Toggle(tab, Core, "Hiện bảng hồi chiêu (HUD)", "Hiện thanh hồi chiêu ngang & trạng thái combo trên màn hình", cfg.Enabled, function(v)
		cfg.Enabled = v
		screenGui.Enabled = v
		saveCfg()
	end)

	Components.Toggle(tab, Core, "Khóa vị trí bảng HUD", "Khóa vị trí bảng HUD để không kéo nhầm khi PvP", cfg.LockPosition, function(v)
		cfg.LockPosition = v
		saveCfg()
	end)

	Components.Button(tab, Core, "Đặt lại vị trí bảng HUD", "Đưa bảng HUD về vị trí mặc định ở giữa phía dưới", function()
		cfg.PosX = -1
		cfg.PosY = -1
		local dx, dy = getDefaultPosition(mainFrame.AbsoluteSize)
		mainFrame.Position = UDim2.fromOffset(dx, dy)
		saveCfg()
	end)

	local lastTitleText = ""
	local lastSubText = ""
	local lastTitleColor = nil
	local lastUpdateAt = 0

	Core.Connect(RunService.RenderStepped, function()
		if Core.State.Disposed or not cfg.Enabled then
			return
		end
		local now = os.clock()
		if (now - lastUpdateAt) < 0.03 then
			return
		end
		lastUpdateAt = now

		-- 1. Cập nhật trạng thái Combo (IDLE / đang dùng chiêu nào / chờ làm gì tiếp theo)
		local genv = type(getgenv) == "function" and getgenv() or nil
		local hudState = genv and genv.__KENZI_COMBO_HUD_STATE or nil
		local isRunning = (type(hudState) == "table" and hudState.Running == true) or (genv and genv.__KENZI_COMBO_RUNNING == true)
		local nextTitle = (type(hudState) == "table" and hudState.Title) or (isRunning and "COMBO RUNNING" or "IDLE")
		local nextSub = (type(hudState) == "table" and hudState.Sub) or (isRunning and "" or "READY")
		local nextTitleCol = isRunning and Color3.fromRGB(92, 255, 145) or Color3.fromRGB(245, 247, 250)

		if lastTitleText ~= nextTitle then
			lastTitleText = nextTitle
			titleLbl.Text = nextTitle
		end
		if lastTitleColor ~= nextTitleCol then
			lastTitleColor = nextTitleCol
			titleLbl.TextColor3 = nextTitleCol
		end
		if lastSubText ~= nextSub then
			lastSubText = nextSub
			subLbl.Text = nextSub
			subLbl.Visible = (#nextSub > 0)
		end

		-- 2. Cập nhật các thanh hồi chiêu theo vũ khí đang có
		local playerGui = localPlr:FindFirstChildOfClass("PlayerGui")
		local mainGui = playerGui and playerGui:FindFirstChild("Main")
		local skillsGui = mainGui and mainGui:FindFirstChild("Skills")

		local weapons = getWeaponsByCategory(localPlr)
		local activeSlots = {}
		for _, w in ipairs(weapons) do
			local slotIdx = w.Category.Slot
			activeSlots[slotIdx] = true
			local widget = slotPool[slotIdx]
			if widget then
				if not widget.LastVisible then
					widget.LastVisible = true
					widget.Frame.Visible = true
				end
				local ratio = computeWeaponFillRatio(skillsGui, w.Tool.Name, w.Category.DefaultKeys)
				if math.abs(ratio - widget.LastRatio) >= 0.005 then
					widget.LastRatio = ratio
					widget.Fill.Size = UDim2.fromScale(ratio, 1)
				end
				if widget.LastEquipped ~= w.Equipped then
					widget.LastEquipped = w.Equipped
					widget.Fill.BackgroundColor3 = w.Equipped and BAR_COLOR_EQUIPPED or BAR_COLOR_DEFAULT
					widget.Label.TextColor3 = w.Equipped and LABEL_COLOR_EQUIPPED or LABEL_COLOR_DEFAULT
				end
			end
		end

		for slotIdx, widget in pairs(slotPool) do
			if not activeSlots[slotIdx] and widget.LastVisible then
				widget.LastVisible = false
				widget.Frame.Visible = false
			end
		end
	end)

	Core.OnCleanup(function()
		if screenGui and screenGui.Parent then
			pcall(function() screenGui:Destroy() end)
		end
	end)

	Core.SetModuleStatus("CooldownHUD", true, "Đã tải v2 (Thanh Hồi Chiêu Ngang)")
end

return CooldownHUD

]=]

MODULES["CustomComboBuilder"] = [=[
--[[
    KENZI - CustomComboBuilder.lua
    Trách nhiệm: Trình tạo Combo Macro động (Khối Chiêu BLOCK 1..N + Hành Động Phụ) bằng tiếng Việt trên KenZi UI.
    Lưu cấu hình tại KenZi/customcombo_builder_v3.json và đồng bộ sang AutoCombo qua __KENZI_APPLY_CUSTOM_COMBO.
]]

local CustomComboBuilder = {}
local UserInputService = game:GetService("UserInputService")

-- Palette khối chiêu: đọc trực tiếp từ WindUI.Theme để luôn khớp giao diện WindUI (Dark/Light).
local ACCENT = Color3.fromRGB(0, 183, 255)

local function themeColor(value, fallback)
    if typeof(value) == "Color3" then
        return value
    end
    return fallback
end

local function resolvePalette(Library)
    local t = (type(Library) == "table" and Library.Theme) or nil
    t = (type(t) == "table") and t or {}
    return {
        Card = themeColor(t.Background, Color3.fromRGB(16, 16, 16)),
        Chip = themeColor(t.ElementBackground, Color3.fromRGB(42, 42, 44)),
        Button = themeColor(t.Button, Color3.fromRGB(82, 82, 91)),
        Text = themeColor(t.Text, Color3.fromRGB(255, 255, 255)),
        SubText = themeColor(t.Placeholder, Color3.fromRGB(161, 161, 170)),
        Outline = themeColor(t.Outline, Color3.fromRGB(255, 255, 255)),
        Accent = ACCENT,
    }
end

local CONFIG_PATH = "KenZi/customcombo_builder_v3.json"

local WEAPON_OPTIONS = {
    "Melee",
    "Fruit",
    "Sword",
    "Gun",
    "SORU",
    "V3",
}


local SKILL_OPTIONS = {
    "M1",
    "Z",
    "X",
    "C",
    "V",
    "F",
}

local MODE_OPTIONS = {
    "CHẠM",
    "HOLD",
}

local BACKUP_OPTIONS = {
    "Không Có",
    "Melee:Z",
    "Melee:X",
    "Melee:C",
    "Fruit:Z",
    "Fruit:X",
    "Sword:Z",
    "Sword:X",
    "Gun:Z",
    "Gun:X",
}

local function createDefaultSlot(index)
    return {
        Name = "Combo Slot " .. tostring(index),
        ExtraActions = {
            SoruAim = false,
            RaceV3 = false,
            BlockM1 = false,
        },
        Blocks = {},
    }
end

local function createDefaultBlock()
    return {
        Enabled = true,
        Mode = "CHẠM",
        Hold = 0.5,
        Weapon = "Melee",
        Skill = "Z",
        Jumps = 0,
        Backup = "Không Có",
        Delay = 0.08,
        soruAim = false,
        raceV3 = false,
        m1 = false,
    }
end

local function normalizeBlock(raw)
    local b = createDefaultBlock()
    if type(raw) ~= "table" then
        return b
    end
    b.Enabled = raw.Enabled ~= false
    b.Mode = (raw.Mode == "HOLD") and "HOLD" or "CHẠM"
    b.Hold = math.clamp(tonumber(raw.Hold) or 0.5, 0.1, 4.0)
    b.Weapon = table.find(WEAPON_OPTIONS, raw.Weapon) and raw.Weapon or "Melee"
    b.Skill = table.find(SKILL_OPTIONS, raw.Skill) and raw.Skill or "Z"
    b.Jumps = math.clamp(math.floor((tonumber(raw.Jumps) or 0) + 0.5), 0, 3)
    b.Backup = table.find(BACKUP_OPTIONS, raw.Backup) and raw.Backup or "Không Có"
    b.Delay = math.clamp(tonumber(raw.Delay) or 0.08, 0.00, 4.00)
    b.soruAim = (raw.soruAim == true) or (raw.SoruAim == true)
    b.raceV3 = (raw.raceV3 == true) or (raw.RaceV3 == true)
    b.m1 = (raw.m1 == true) or (raw.M1 == true)
    return b
end

local function normalizeSlot(raw, index)
    local s = createDefaultSlot(index)
    if type(raw) ~= "table" then
        return s
    end
    if type(raw.Name) == "string" and #raw.Name > 0 then
        s.Name = raw.Name
    end
    if type(raw.ExtraActions) == "table" then
        s.ExtraActions.SoruAim = raw.ExtraActions.SoruAim == true
        s.ExtraActions.RaceV3 = raw.ExtraActions.RaceV3 == true
        s.ExtraActions.BlockM1 = raw.ExtraActions.BlockM1 == true
    end
    if type(raw.Blocks) == "table" then
        for _, blk in ipairs(raw.Blocks) do
            table.insert(s.Blocks, normalizeBlock(blk))
        end
    end
    -- Dữ liệu cũ / mã share cũ bị chặn bởi master toggle theo slot (đã bỏ):
    -- gộp master vào từng khối để combo giữ nguyên ý nghĩa như trước.
    for _, blk in ipairs(s.Blocks) do
        blk.soruAim = (s.ExtraActions.SoruAim == true) and (blk.soruAim == true)
        blk.raceV3 = (s.ExtraActions.RaceV3 == true) and (blk.raceV3 == true)
        blk.m1 = (s.ExtraActions.BlockM1 == true) and (blk.m1 == true)
    end
    s.ExtraActions.SoruAim = true
    s.ExtraActions.RaceV3 = true
    s.ExtraActions.BlockM1 = true
    return s
end

local function formatStepToken(block)
    local weapon = block.Weapon or "Melee"
    if weapon == "SORU" then
        return "SORU"
    elseif weapon == "V3" then
        return "V3"
    end
    local keyToken = block.Skill or "Z"
    if block.Mode == "HOLD" and keyToken ~= "M1" then
        local holdSec = math.max(0.1, tonumber(block.Hold) or 0.5)
        return string.format("%s:%s:%.1f", weapon, keyToken, holdSec)
    end
    return string.format("%s:%s", weapon, keyToken)
end

local function markDynamic(obj)
    if type(obj) == "table" and obj.Frame and type(obj.Frame.SetAttribute) == "function" then
        obj.Frame:SetAttribute("KenZiDynamic", true)
    end
    return obj
end

function CustomComboBuilder.Build(tabOrProxy, ctx)
    local Core = ctx.Core
    local Components = ctx.Components
    local Library = ctx.WindUI or ctx.Library
    local ComboShare = ctx.ComboShare
    local palette = resolvePalette(Library)

    local tab = (type(tabOrProxy) == "table" and tabOrProxy._container) or tabOrProxy

    local cfg = {
        ConfigVersion = 4,
        ActiveSlot = 0,
        Slots = {},
    }

    local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
    if okLoad and type(saved) == "table" and type(saved.Slots) == "table" then
        local ver = tonumber(saved.ConfigVersion)
        if ver == 4 then
            for i = 1, #saved.Slots do
                if type(saved.Slots[i]) == "table" then
                    table.insert(cfg.Slots, normalizeSlot(saved.Slots[i], #cfg.Slots + 1))
                end
            end
            if #cfg.Slots > 0 then
                cfg.ActiveSlot = math.clamp(math.floor(tonumber(saved.ActiveSlot) or 1), 1, #cfg.Slots)
            end
        elseif ver == 3 then
            -- Di chuyển từ v3: chỉ giữ lại các slot thực sự có khối chiêu
            for i = 1, #saved.Slots do
                local s = saved.Slots[i]
                if type(s) == "table" and type(s.Blocks) == "table" and #s.Blocks > 0 then
                    table.insert(cfg.Slots, normalizeSlot(s, #cfg.Slots + 1))
                end
            end
            if #cfg.Slots > 0 then
                cfg.ActiveSlot = 1
            end
        end
    end


    -- KenZi: tu tao san cac combo mau (Flame, Flame V2, Kabucha, CDK, God Human...)
    if #cfg.Slots == 0 then
        local presets = (type(Core.KenZiPresets) == "table") and Core.KenZiPresets or {}
        for _, preset in ipairs(presets) do
            local slot = {
                Name = tostring(preset.Name or "Combo"),
                ExtraActions = {
                    SoruAim = true,
                    RaceV3 = true,
                    BlockM1 = true,
                },
                Blocks = {},
            }
            for _, b in ipairs(preset.Blocks or {}) do
                local nb = createDefaultBlock()
                nb.Enabled = b.Enabled ~= false
                nb.Mode = b.Mode or "CHẠM"
                nb.Hold = tonumber(b.Hold) or 0.5
                nb.Weapon = b.Weapon or "Melee"
                nb.Skill = b.Skill or "Z"
                nb.Jumps = tonumber(b.Jumps) or 0
                nb.Backup = b.Backup or "Không Có"
                nb.Delay = tonumber(b.Delay) or 0.08
                nb.soruAim = b.soruAim == true
                nb.raceV3 = b.raceV3 == true
                nb.m1 = b.m1 == true
                table.insert(slot.Blocks, nb)
            end
            table.insert(cfg.Slots, slot)
        end
        if #cfg.Slots > 0 then
            cfg.ActiveSlot = 1
            Core.SafeWriteJson(CONFIG_PATH, cfg)
        end
    end
    local function getActiveSlot()
        if #cfg.Slots == 0 then
            cfg.ActiveSlot = 0
            return nil, 0
        end
        local idx = math.clamp(math.floor(tonumber(cfg.ActiveSlot) or 1), 1, #cfg.Slots)
        cfg.ActiveSlot = idx
        return cfg.Slots[idx], idx
    end

    local function saveCfg()
        cfg.ConfigVersion = 4
        Core.SafeWriteJson(CONFIG_PATH, cfg)
    end

    local function buildSequencePayload(slot)
        local tokens = {}
        local perStepDelays = {}
        local stepMetas = {}

        local function pushStep(token, delayVal, meta)
            table.insert(tokens, token)
            table.insert(perStepDelays, delayVal)
            table.insert(stepMetas, meta)
        end

        for i, block in ipairs(slot.Blocks) do
            if block.Enabled ~= false then
                local delayVal = tonumber(block.Delay) or 0.08
                pushStep(formatStepToken(block), delayVal, {
                    Type = "SkillBlock",
                    BlockIndex = i,
                    Weapon = block.Weapon,
                    Skill = block.Skill,
                    Mode = block.Mode,
                    Hold = block.Hold,
                    Jumps = tonumber(block.Jumps) or 0,
                    Backup = block.Backup or "Không Có",
                    Delay = delayVal,
                    -- Hành động phụ giờ gắn trực tiếp vào từng khối (không còn master toggle theo slot)
                    soruAim = block.soruAim == true,
                    raceV3 = block.raceV3 == true,
                    m1 = block.m1 == true,
                })
            end
        end

        local seqText = table.concat(tokens, ", ")
        local blockMeta = {
            SlotIndex = cfg.ActiveSlot,
            SlotName = slot.Name,
            ExtraActions = {
                SoruAim = true,
                RaceV3 = true,
                BlockM1 = true,
            },
            Steps = stepMetas,
            Delays = perStepDelays,
            Backup = stepMetas,
            Jumps = stepMetas,
        }

        return seqText, perStepDelays, blockMeta
    end

    local slotStatusCard

    local function refreshSlotStatusCard()
        if not slotStatusCard then
            return
        end
        local slot, idx = getActiveSlot()
        if not slot then
            Components.UpdateParagraph(
                slotStatusCard,
                Core,
                "Chưa Có Combo Nào (0/0)",
                "Nhấn '+ Thêm Slot Combo' bên dưới để tạo combo mới và đặt tên."
            )
            return
        end
        local enabledCount = 0
        local soruCount, v3Count, m1Count = 0, 0, 0
        for _, b in ipairs(slot.Blocks) do
            if b.Enabled ~= false then
                enabledCount += 1
                if b.soruAim == true then soruCount += 1 end
                if b.raceV3 == true then v3Count += 1 end
                if b.m1 == true then m1Count += 1 end
            end
        end
        local extraText = string.format("Soru:%d • V3:%d • M1:%d", soruCount, v3Count, m1Count)

        local seqText = buildSequencePayload(slot)
        local previewText = (#seqText > 0) and seqText or "(Chưa có khối chiêu nào đang bật)"

        Components.UpdateParagraph(
            slotStatusCard,
            Core,
            string.format("Combo %d/%d: %s", idx, #cfg.Slots, tostring(slot.Name)),
            string.format("Khối bật: %d/%d | Phụ: %s\nChuỗi: %s", enabledCount, #slot.Blocks, extraText, previewText)
        )
    end

    local function syncToAutoCombo(showNotify)
        local slot, idx = getActiveSlot()
        if not slot then
            if showNotify then
                Components.Notify(Library, Core, "Tạo Combo Riêng", "Chưa có combo nào! Hãy nhấn '+ Thêm Slot Combo' để tạo mới.", 3)
            end
            return
        end
        local seqText, perStepDelays, blockMeta = buildSequencePayload(slot)
        if #seqText == 0 then
            if showNotify then
                Components.Notify(Library, Core, "Tạo Combo Riêng", "Combo '" .. tostring(slot.Name) .. "' chưa có khối chiêu hoặc hành động phụ nào đang bật!", 3)
            end
            return
        end

        local genv = type(getgenv) == "function" and getgenv() or {}
        genv.__KENZI_CUSTOM_STEP_DELAYS = perStepDelays
        genv.__KENZI_CUSTOM_BLOCK_META = blockMeta
        if type(genv.__KENZI_APPLY_CUSTOM_COMBO) == "function" then
            genv.__KENZI_APPLY_CUSTOM_COMBO(seqText, perStepDelays, blockMeta)
        end

        if showNotify then
            Components.Notify(
                Library,
                Core,
                "Tạo Combo Riêng",
                string.format("Đã áp dụng Slot %d (%s) với %d bước vào Combo!", idx, tostring(slot.Name), #perStepDelays),
                3
            )
        end
    end

    local rebuildAllBlocks

    local function clearDynamicCards()
        if tab and type(tab.ClearDynamicCards) == "function" then
            pcall(function()
                tab:ClearDynamicCards()
            end)
        end
    end

    local function buildBlockCard(index)
        local slot = getActiveSlot()
        if not slot then
            return
        end
        local block = slot.Blocks[index]
        if not block then
            return
        end

        local parentScroll = (tab and type(tab.GetContainer) == "function" and tab:GetContainer()) or nil
        if not parentScroll then
            return
        end

        local DELAY_PRESETS = { 0.02, 0.05, 0.08, 0.12, 0.18, 0.25, 0.35, 0.50, 0.80, 1.20, 1.60, 2.00, 2.50, 3.00, 3.50, 4.00 }
        local HOLD_PRESETS = { 0.1, 0.2, 0.3, 0.5, 0.8, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0 }

        local function nextInList(list, curVal)
            for idx, v in ipairs(list) do
                if v == curVal then
                    return list[(idx % #list) + 1]
                end
            end
            return list[1]
        end

        local function nextNearest(list, curVal)
            local bestIdx = 1
            local bestDiff = math.huge
            for idx, v in ipairs(list) do
                local d = math.abs(v - (tonumber(curVal) or 0))
                if d < bestDiff then
                    bestDiff = d
                    bestIdx = idx
                end
            end
            return list[(bestIdx % #list) + 1]
        end

        local card = Instance.new("Frame")
        card.Name = "CompactSkillBlock_" .. tostring(index)
        card.LayoutOrder = index
        card.Size = UDim2.new(1, 0, 0, 0)
        card.AutomaticSize = Enum.AutomaticSize.Y
        card.BackgroundColor3 = palette.Card
        card.BackgroundTransparency = 0
        card:SetAttribute("KenZiDynamic", true)
        card.Parent = parentScroll

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 6)
        corner.Parent = card

        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(62, 62, 70)
        stroke.Thickness = 1
        stroke.Transparency = 0.45
        stroke.Parent = card

        local pad = Instance.new("UIPadding")
        pad.PaddingTop = UDim.new(0, 8)
        pad.PaddingBottom = UDim.new(0, 8)
        pad.PaddingLeft = UDim.new(0, 10)
        pad.PaddingRight = UDim.new(0, 10)
        pad.Parent = card

        local listLayout = Instance.new("UIListLayout")
        listLayout.SortOrder = Enum.SortOrder.LayoutOrder
        listLayout.Padding = UDim.new(0, 6)
        listLayout.Parent = card

        -- Row 1: Fluent Accent Bar + Title + Fluent Switch + Clean Delete
        local row1 = Instance.new("Frame")
        row1.LayoutOrder = 1
        row1.Size = UDim2.new(1, 0, 0, 24)
        row1.BackgroundTransparency = 1
        row1.Parent = card

        local accentBar = Instance.new("Frame")
        accentBar.AnchorPoint = Vector2.new(0, 0.5)
        accentBar.Position = UDim2.new(0, 0, 0.5, 0)
        accentBar.Size = UDim2.fromOffset(3, 16)
        accentBar.BackgroundColor3 = (block.Enabled ~= false) and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(80, 82, 92)
        accentBar.BorderSizePixel = 0
        accentBar.Parent = row1
        local abc = Instance.new("UICorner")
        abc.CornerRadius = UDim.new(1, 0)
        abc.Parent = accentBar

        local headerLbl = Instance.new("TextLabel")
        headerLbl.Position = UDim2.fromOffset(9, 0)
        headerLbl.Size = UDim2.new(1, -104, 1, 0)
        headerLbl.BackgroundTransparency = 1
        headerLbl.Font = Enum.Font.GothamBold
        headerLbl.TextColor3 = Color3.fromRGB(244, 244, 246)
        headerLbl.TextSize = 12
        headerLbl.RichText = true
        headerLbl.TextXAlignment = Enum.TextXAlignment.Left
        headerLbl.TextTruncate = Enum.TextTruncate.AtEnd
        headerLbl.Parent = row1

        local function updateHeader()
            local enabled = (block.Enabled ~= false)
            accentBar.BackgroundColor3 = enabled and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(80, 82, 92)
            local modeText = (block.Mode == "HOLD") and string.format("HOLD %.1fs", tonumber(block.Hold) or 0.5) or "CHẠM"
            headerLbl.TextColor3 = enabled and Color3.fromRGB(244, 244, 246) or Color3.fromRGB(150, 152, 160)
            headerLbl.Text = string.format("#%d  %s : %s   <font color='#9CA3AF' size='10'>%s • %.2fs</font>", index, tostring(block.Weapon), tostring(block.Skill), modeText, tonumber(block.Delay) or 0.08)
        end
        updateHeader()

        local toggleBtn = Instance.new("TextButton")
        toggleBtn.AnchorPoint = Vector2.new(1, 0.5)
        toggleBtn.Position = UDim2.new(1, -48, 0.5, 0)
        toggleBtn.Size = UDim2.fromOffset(36, 18)
        toggleBtn.BackgroundColor3 = (block.Enabled ~= false) and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(72, 74, 82)
        toggleBtn.BorderSizePixel = 0
        toggleBtn.AutoButtonColor = false
        toggleBtn.Text = ""
        toggleBtn.Parent = row1
        local tc = Instance.new("UICorner")
        tc.CornerRadius = UDim.new(1, 0)
        tc.Parent = toggleBtn

        local toggleKnob = Instance.new("Frame")
        toggleKnob.Position = UDim2.fromOffset((block.Enabled ~= false) and 20 or 3, 3)
        toggleKnob.Size = UDim2.fromOffset(12, 12)
        toggleKnob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        toggleKnob.BorderSizePixel = 0
        toggleKnob.Parent = toggleBtn
        local tkc = Instance.new("UICorner")
        tkc.CornerRadius = UDim.new(1, 0)
        tkc.Parent = toggleKnob

        toggleBtn.MouseButton1Click:Connect(function()
            block.Enabled = not (block.Enabled ~= false)
            toggleBtn.BackgroundColor3 = block.Enabled and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(72, 74, 82)
            toggleKnob.Position = UDim2.fromOffset(block.Enabled and 20 or 3, 3)
            saveCfg()
            updateHeader()
            refreshSlotStatusCard()
            syncToAutoCombo(false)
        end)

        local delBtn = Instance.new("TextButton")
        delBtn.AnchorPoint = Vector2.new(1, 0.5)
        delBtn.Position = UDim2.new(1, 0, 0.5, 0)
        delBtn.Size = UDim2.fromOffset(42, 20)
        delBtn.BackgroundColor3 = Color3.fromRGB(68, 30, 36)
        delBtn.BorderSizePixel = 0
        delBtn.AutoButtonColor = false
        delBtn.Font = Enum.Font.GothamSemibold
        delBtn.Text = "Xóa"
        delBtn.TextColor3 = Color3.fromRGB(252, 165, 165)
        delBtn.TextSize = 10.5
        delBtn.Parent = row1
        local dc = Instance.new("UICorner")
        dc.CornerRadius = UDim.new(0, 5)
        dc.Parent = delBtn

        delBtn.MouseButton1Click:Connect(function()
            local removeIdx = nil
            for idx, blk in ipairs(slot.Blocks) do
                if blk == block then
                    removeIdx = idx
                    break
                end
            end
            if removeIdx then
                table.remove(slot.Blocks, removeIdx)
                saveCfg()
                refreshSlotStatusCard()
                syncToAutoCombo(false)
                task.defer(rebuildAllBlocks)
            end
        end)

        local function makeChipRow(order)
            local r = Instance.new("Frame")
            r.LayoutOrder = order
            r.Size = UDim2.new(1, 0, 0, 32)
            r.BackgroundTransparency = 1
            r.Parent = card
            local rl = Instance.new("UIListLayout")
            rl.FillDirection = Enum.FillDirection.Horizontal
            rl.VerticalAlignment = Enum.VerticalAlignment.Center
            rl.Padding = UDim.new(0, 5)
            rl.Parent = r
            return r
        end

        local function makeChip(parentRow, order, scaleW, caption, valueText, onClick)
            local b = Instance.new("TextButton")
            b.LayoutOrder = order
            b.Size = UDim2.new(scaleW, -4, 1, 0)
            b.BackgroundColor3 = Color3.fromRGB(32, 32, 37)
            b.BorderSizePixel = 0
            b.AutoButtonColor = false
            b.Text = ""
            b.Parent = parentRow
            local bc = Instance.new("UICorner")
            bc.CornerRadius = UDim.new(0, 5)
            bc.Parent = b
            local bs = Instance.new("UIStroke")
            bs.Color = Color3.fromRGB(58, 58, 66)
            bs.Thickness = 1
            bs.Transparency = 0.35
            bs.Parent = b

            local capLbl = Instance.new("TextLabel")
            capLbl.Position = UDim2.fromOffset(7, 2)
            capLbl.Size = UDim2.new(1, -14, 0, 11)
            capLbl.BackgroundTransparency = 1
            capLbl.Font = Enum.Font.Gotham
            capLbl.Text = caption
            capLbl.TextColor3 = Color3.fromRGB(150, 154, 164)
            capLbl.TextSize = 9
            capLbl.TextXAlignment = Enum.TextXAlignment.Left
            capLbl.Parent = b

            local valLbl = Instance.new("TextLabel")
            valLbl.Position = UDim2.fromOffset(7, 13)
            valLbl.Size = UDim2.new(1, -14, 0, 16)
            valLbl.BackgroundTransparency = 1
            valLbl.Font = Enum.Font.GothamSemibold
            valLbl.Text = valueText
            valLbl.TextColor3 = Color3.fromRGB(240, 242, 246)
            valLbl.TextSize = 11
            valLbl.TextXAlignment = Enum.TextXAlignment.Left
            valLbl.TextTruncate = Enum.TextTruncate.AtEnd
            valLbl.Parent = b

            local btnProxy = {}
            function btnProxy:SetValue(v)
                valLbl.Text = tostring(v)
            end

            b.MouseButton1Click:Connect(function()
                onClick(btnProxy)
            end)
            return btnProxy
        end

        -- Row 2: Mode | Weapon | Skill
        local row2 = makeChipRow(2)
        makeChip(row2, 1, 0.33, "Kiểu", tostring(block.Mode), function(btn)
            block.Mode = nextInList(MODE_OPTIONS, block.Mode)
            btn:SetValue(block.Mode)
            saveCfg()
            updateHeader()
            refreshSlotStatusCard()
            syncToAutoCombo(false)
            task.defer(rebuildAllBlocks)
        end)
        makeChip(row2, 2, 0.34, "Vũ khí", tostring(block.Weapon), function(btn)
            block.Weapon = nextInList(WEAPON_OPTIONS, block.Weapon)
            btn:SetValue(block.Weapon)
            saveCfg()
            updateHeader()
            refreshSlotStatusCard()
            syncToAutoCombo(false)
        end)
        makeChip(row2, 3, 0.33, "Chiêu", tostring(block.Skill), function(btn)
            block.Skill = nextInList(SKILL_OPTIONS, block.Skill)
            btn:SetValue(block.Skill)
            saveCfg()
            updateHeader()
            refreshSlotStatusCard()
            syncToAutoCombo(false)
        end)

        -- Row 3: Jumps | Backup
        local row3 = makeChipRow(3)
        local isHold = (block.Mode == "HOLD")

        makeChip(row3, 1, 0.40, "Nhảy", tostring(tonumber(block.Jumps) or 0) .. " lần", function(btn)
            block.Jumps = ((tonumber(block.Jumps) or 0) + 1) % 4
            btn:SetValue(tostring(block.Jumps) .. " lần")
            saveCfg()
            syncToAutoCombo(false)
        end)
        makeChip(row3, 2, 0.60, "Chiêu phụ", tostring(block.Backup), function(btn)
            block.Backup = nextInList(BACKUP_OPTIONS, block.Backup)
            btn:SetValue(block.Backup)
            saveCfg()
            syncToAutoCombo(false)
        end)

        local function makeTimeSliderRow(order, labelText, minV, maxV, stepV, curVal, onChange)
            local row = Instance.new("Frame")
            row.Name = "SliderRow_" .. tostring(order)
            row.LayoutOrder = order
            row.Size = UDim2.new(1, 0, 0, 32)
            row.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
            row.BorderSizePixel = 0
            row.Parent = card
            Instance.new("UICorner", row).CornerRadius = UDim.new(0, 7)

            local rs = Instance.new("UIStroke", row)
            rs.Color = Color3.fromRGB(48, 54, 70)
            rs.Thickness = 1

            local lbl = Instance.new("TextLabel")
            lbl.Size = UDim2.new(0, 84, 1, 0)
            lbl.Position = UDim2.new(0, 8, 0, 0)
            lbl.BackgroundTransparency = 1
            lbl.Text = labelText
            lbl.TextColor3 = Color3.fromRGB(190, 200, 220)
            lbl.Font = Enum.Font.GothamSemibold
            lbl.TextSize = 11
            lbl.TextXAlignment = Enum.TextXAlignment.Left
            lbl.Parent = row

            local box = Instance.new("TextBox")
            box.Size = UDim2.new(0, 58, 0, 22)
            box.Position = UDim2.new(1, -64, 0.5, -11)
            box.BackgroundColor3 = Color3.fromRGB(18, 21, 28)
            box.BorderSizePixel = 0
            box.Text = string.format("%.2fs", curVal)
            box.PlaceholderText = "0.00"
            box.TextColor3 = Color3.fromRGB(240, 246, 255)
            box.Font = Enum.Font.GothamBold
            box.TextSize = 11
            box.ClearTextOnFocus = false
            box.TextXAlignment = Enum.TextXAlignment.Center
            box.Parent = row
            Instance.new("UICorner", box).CornerRadius = UDim.new(0, 5)
            local bs = Instance.new("UIStroke", box)
            bs.Color = Color3.fromRGB(60, 70, 92)
            bs.Thickness = 1

            local hitArea = Instance.new("TextButton")
            hitArea.Size = UDim2.new(1, -166, 1, 0)
            hitArea.Position = UDim2.new(0, 94, 0, 0)
            hitArea.BackgroundTransparency = 1
            hitArea.Text = ""
            hitArea.AutoButtonColor = false
            hitArea.Active = true
            hitArea.Parent = row

            local track = Instance.new("Frame")
            track.Size = UDim2.new(1, 0, 0, 6)
            track.Position = UDim2.new(0, 0, 0.5, -3)
            track.BackgroundColor3 = Color3.fromRGB(45, 50, 65)
            track.BorderSizePixel = 0
            track.Parent = hitArea
            Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

            local fill = Instance.new("Frame")
            fill.Size = UDim2.new(0, 0, 1, 0)
            fill.BackgroundColor3 = ACCENT
            fill.BorderSizePixel = 0
            fill.Parent = track
            Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

            local knob = Instance.new("Frame")
            knob.Size = UDim2.new(0, 14, 0, 14)
            knob.AnchorPoint = Vector2.new(0.5, 0.5)
            knob.Position = UDim2.new(0, 0, 0.5, 0)
            knob.BackgroundColor3 = Color3.fromRGB(245, 250, 255)
            knob.BorderSizePixel = 0
            knob.Parent = track
            Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

            local current = math.clamp(tonumber(curVal) or minV, minV, maxV)
            local dragging = false

            local function applyVisual(val)
                local alpha = (maxV > minV) and math.clamp((val - minV) / (maxV - minV), 0, 1) or 0
                fill.Size = UDim2.new(alpha, 0, 1, 0)
                knob.Position = UDim2.new(alpha, 0, 0.5, 0)
                if not box:IsFocused() then
                    box.Text = string.format("%.2fs", val)
                end
            end

            local function commitValue(val, snapStep)
                local v = math.clamp(val, minV, maxV)
                if snapStep and stepV > 0 then
                    v = math.floor((v / stepV) + 0.5) * stepV
                end
                v = math.clamp(math.floor(v * 100 + 0.5) / 100, minV, maxV)
                current = v
                applyVisual(v)
                onChange(v)
            end

            local function updateFromX(posX)
                local absX = track.AbsolutePosition.X
                local absW = track.AbsoluteSize.X
                if absW <= 1 then return end
                local alpha = math.clamp((posX - absX) / absW, 0, 1)
                commitValue(minV + alpha * (maxV - minV), true)
            end

            applyVisual(current)

            hitArea.InputBegan:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                    dragging = true
                    updateFromX(inp.Position.X)
                end
            end)

            local cChanged = UserInputService.InputChanged:Connect(function(inp)
                if not dragging then return end
                if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
                    updateFromX(inp.Position.X)
                end
            end)

            local cEnded = UserInputService.InputEnded:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                    dragging = false
                end
            end)

            local cAncestry
            cAncestry = card.AncestryChanged:Connect(function(_, parent)
                if not parent then
                    dragging = false
                    if cChanged then cChanged:Disconnect() cChanged = nil end
                    if cEnded then cEnded:Disconnect() cEnded = nil end
                    if cAncestry then cAncestry:Disconnect() cAncestry = nil end
                end
            end)

            box.Focused:Connect(function()
                bs.Color = ACCENT
                box.Text = string.format("%.2f", current)
            end)

            box.FocusLost:Connect(function()
                bs.Color = Color3.fromRGB(60, 70, 92)
                local cleaned = tostring(box.Text or ""):gsub(",", "."):gsub("[^%d%.]", "")
                local parsed = tonumber(cleaned)
                if parsed then
                    commitValue(parsed, false)
                else
                    applyVisual(current)
                end
            end)
        end

        -- Row 4: Độ trễ (s) slider + editable input
        makeTimeSliderRow(4, "Độ trễ (s)", 0.00, 4.00, 0.01, tonumber(block.Delay) or 0.08, function(v)
            block.Delay = v
            saveCfg()
            updateHeader()
            syncToAutoCombo(false)
        end)

        -- Row 5 (optional): Giữ chiêu (s) slider + editable input
        if isHold then
            makeTimeSliderRow(5, "Giữ chiêu (s)", 0.10, 4.00, 0.05, tonumber(block.Hold) or 0.50, function(v)
                block.Hold = v
                saveCfg()
                updateHeader()
                refreshSlotStatusCard()
                syncToAutoCombo(false)
            end)
        end

        -- Row 6: [Soru] [V3] [M1]
        local rowExtra = Instance.new("Frame")
        rowExtra.LayoutOrder = 6
        rowExtra.Size = UDim2.new(1, 0, 0, 22)
        rowExtra.BackgroundTransparency = 1
        rowExtra.Parent = card
        local rowExtraLayout = Instance.new("UIListLayout")
        rowExtraLayout.FillDirection = Enum.FillDirection.Horizontal
        rowExtraLayout.VerticalAlignment = Enum.VerticalAlignment.Center
        rowExtraLayout.Padding = UDim.new(0, 5)
        rowExtraLayout.Parent = rowExtra

        local function makeMiniExtra(order, label, fieldName)
            local b = Instance.new("TextButton")
            b.LayoutOrder = order
            b.Size = UDim2.new(0.33, -4, 1, 0)
            b.AutoButtonColor = false
            b.BorderSizePixel = 0
            b.Font = Enum.Font.GothamSemibold
            b.TextSize = 10
            b.TextTruncate = Enum.TextTruncate.AtEnd
            b.Parent = rowExtra
            local bc = Instance.new("UICorner")
            bc.CornerRadius = UDim.new(0, 5)
            bc.Parent = b
            local bs = Instance.new("UIStroke")
            bs.Thickness = 1
            bs.Parent = b

            local function paintMini()
                local active = block[fieldName] == true
                b.Text = active and (label .. " ✓") or label
                b.BackgroundColor3 = active and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(32, 32, 37)
                b.TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(165, 168, 176)
                bs.Color = active and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(58, 58, 66)
                bs.Transparency = active and 0.15 or 0.4
            end

            b.MouseButton1Click:Connect(function()
                block[fieldName] = not (block[fieldName] == true)
                paintMini()
                saveCfg()
                refreshSlotStatusCard()
                syncToAutoCombo(false)
            end)
            paintMini()
            return b
        end

        makeMiniExtra(1, "Soru", "soruAim")
        makeMiniExtra(2, "V3", "raceV3")
        makeMiniExtra(3, "M1", "m1")
    end

    rebuildAllBlocks = function()
        clearDynamicCards()
        local slot = getActiveSlot()
        if slot then
            for i = 1, #slot.Blocks do
                buildBlockCard(i)
            end
        end
        refreshSlotStatusCard()
    end

    local pendingImportSlot = nil
    local shareStatusCard = nil
    local slotSelectorDropdown = nil
    local activeNewSlotGui = nil

    local function resolveModalParent()
        return Core.GetSafeGuiParent()
    end

    local function closeNewSlotModal()
        if activeNewSlotGui then
            pcall(function()
                activeNewSlotGui:Destroy()
            end)
            activeNewSlotGui = nil
        end
    end
    Core.OnCleanup(closeNewSlotModal)

    local function buildSlotDropdownOptions()
        if #cfg.Slots == 0 then
            return { "Chưa có combo nào" }
        end
        local opts = {}
        for i, s in ipairs(cfg.Slots) do
            table.insert(opts, string.format("%d. %s", i, tostring(s.Name or ("Combo " .. i))))
        end
        return opts
    end

    local function refreshSlotSelectorDropdown()
        if not slotSelectorDropdown then
            return
        end
        local opts = buildSlotDropdownOptions()
        if type(slotSelectorDropdown.Refresh) == "function" then
            pcall(function()
                slotSelectorDropdown:Refresh(opts, false)
            end)
        end
        local _, idx = getActiveSlot()
        local targetOpt = (idx > 0 and opts[idx]) or opts[1]
        if targetOpt and type(slotSelectorDropdown.Set) == "function" then
            pcall(function()
                slotSelectorDropdown:Set(targetOpt, true)
            end)
        end
    end

    local function switchToSlot(slotIndex, silentNotify)
        pendingImportSlot = nil
        if #cfg.Slots == 0 then
            cfg.ActiveSlot = 0
            saveCfg()
            refreshSlotSelectorDropdown()
            rebuildAllBlocks()
            return
        end

        cfg.ActiveSlot = math.clamp(math.floor(tonumber(slotIndex) or 1), 1, #cfg.Slots)
        saveCfg()
        refreshSlotSelectorDropdown()
        local slot = getActiveSlot()

        rebuildAllBlocks()
        syncToAutoCombo(false)
        if not silentNotify then
            Components.Notify(Library, Core, "Tạo Combo Riêng", string.format("Đã chọn Combo %d: %s", cfg.ActiveSlot, tostring(slot.Name)), 2)
        end
    end

    local function openNewSlotModal()
        closeNewSlotModal()
        local parentGui = resolveModalParent()
        if not parentGui then
            return
        end
        closeNewSlotModal()

        local modalGui = Instance.new("ScreenGui")
        modalGui.Name = Core.RandomTagName()
        modalGui.ResetOnSpawn = false
        modalGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        modalGui.DisplayOrder = 145
        modalGui.Parent = parentGui
        Core.TrackInstance(modalGui)
        activeNewSlotGui = modalGui

        local backdrop = Instance.new("TextButton")
        backdrop.Name = "Backdrop"
        backdrop.Size = UDim2.fromScale(1, 1)
        backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
        backdrop.BackgroundTransparency = 0.45
        backdrop.BorderSizePixel = 0
        backdrop.AutoButtonColor = false
        backdrop.Text = ""
        backdrop.Parent = modalGui

        local cam = workspace.CurrentCamera
        local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local modalW = math.min(360, math.max(280, math.floor(vp.X - 32)))
        local modalH = 186

        local card = Instance.new("Frame")
        card.Name = "NewSlotCard"
        card.AnchorPoint = Vector2.new(0.5, 0.5)
        card.Position = UDim2.fromScale(0.5, 0.5)
        card.Size = UDim2.fromOffset(modalW, modalH)
        card.BackgroundColor3 = Color3.fromRGB(32, 32, 36)
        card.BackgroundTransparency = 0.02
        card.BorderSizePixel = 0
        card.Parent = modalGui

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 12)
        corner.Parent = card

        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(0, 183, 255)
        stroke.Thickness = 1.2
        stroke.Transparency = 0.25
        stroke.Parent = card

        local pad = Instance.new("UIPadding")
        pad.PaddingTop = UDim.new(0, 14)
        pad.PaddingBottom = UDim.new(0, 14)
        pad.PaddingLeft = UDim.new(0, 16)
        pad.PaddingRight = UDim.new(0, 16)
        pad.Parent = card

        local titleLbl = Instance.new("TextLabel")
        titleLbl.Size = UDim2.new(1, 0, 0, 22)
        titleLbl.BackgroundTransparency = 1
        titleLbl.Font = Enum.Font.GothamBold
        titleLbl.Text = "Đặt Tên Slot Combo Mới"
        titleLbl.TextColor3 = Color3.fromRGB(242, 242, 244)
        titleLbl.TextSize = 14
        titleLbl.TextXAlignment = Enum.TextXAlignment.Left
        titleLbl.Parent = card

        local subLbl = Instance.new("TextLabel")
        subLbl.Position = UDim2.fromOffset(0, 24)
        subLbl.Size = UDim2.new(1, 0, 0, 16)
        subLbl.BackgroundTransparency = 1
        subLbl.Font = Enum.Font.GothamMedium
        subLbl.Text = "Nhập tên gợi nhớ cho combo mới của bạn:"
        subLbl.TextColor3 = Color3.fromRGB(165, 167, 175)
        subLbl.TextSize = 11
        subLbl.TextXAlignment = Enum.TextXAlignment.Left
        subLbl.Parent = card

        local inputBox = Instance.new("TextBox")
        inputBox.Position = UDim2.fromOffset(0, 50)
        inputBox.Size = UDim2.new(1, 0, 0, 38)
        inputBox.BackgroundColor3 = Color3.fromRGB(26, 26, 30)
        inputBox.BorderSizePixel = 0
        inputBox.ClearTextOnFocus = false
        inputBox.Font = Enum.Font.GothamMedium
        inputBox.PlaceholderText = "Ví dụ: Godhuman + CDK..."
        inputBox.PlaceholderColor3 = Color3.fromRGB(110, 112, 120)
        inputBox.Text = ""
        inputBox.TextColor3 = Color3.fromRGB(242, 242, 244)
        inputBox.TextSize = 13
        inputBox.TextXAlignment = Enum.TextXAlignment.Left
        inputBox.Parent = card

        local ic = Instance.new("UICorner")
        ic.CornerRadius = UDim.new(0, 8)
        ic.Parent = inputBox

        local is = Instance.new("UIStroke")
        is.Color = Color3.fromRGB(54, 54, 66)
        is.Thickness = 1
        is.Parent = inputBox

        local ip = Instance.new("UIPadding")
        ip.PaddingLeft = UDim.new(0, 10)
        ip.PaddingRight = UDim.new(0, 10)
        ip.Parent = inputBox

        local btnRow = Instance.new("Frame")
        btnRow.Position = UDim2.fromOffset(0, 104)
        btnRow.Size = UDim2.new(1, 0, 0, 36)
        btnRow.BackgroundTransparency = 1
        btnRow.Parent = card

        local confirmBtn = Instance.new("TextButton")
        confirmBtn.Size = UDim2.new(0.56, -4, 1, 0)
        confirmBtn.BackgroundColor3 = Color3.fromRGB(0, 183, 255)
        confirmBtn.AutoButtonColor = false
        confirmBtn.Font = Enum.Font.GothamBold
        confirmBtn.Text = "Tạo Combo"
        confirmBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        confirmBtn.TextSize = 12.5
        confirmBtn.Parent = btnRow

        local cbc = Instance.new("UICorner")
        cbc.CornerRadius = UDim.new(0, 8)
        cbc.Parent = confirmBtn

        local cancelBtn = Instance.new("TextButton")
        cancelBtn.Position = UDim2.new(0.56, 4, 0, 0)
        cancelBtn.Size = UDim2.new(0.44, -4, 1, 0)
        cancelBtn.BackgroundColor3 = Color3.fromRGB(38, 38, 46)
        cancelBtn.AutoButtonColor = false
        cancelBtn.Font = Enum.Font.GothamBold
        cancelBtn.Text = "Hủy"
        cancelBtn.TextColor3 = Color3.fromRGB(220, 222, 228)
        cancelBtn.TextSize = 12.5
        cancelBtn.Parent = btnRow

        local xbc = Instance.new("UICorner")
        xbc.CornerRadius = UDim.new(0, 8)
        xbc.Parent = cancelBtn

        local submitted = false
        local function submitName()
            if submitted then
                return
            end
            submitted = true
            local raw = tostring(inputBox.Text or ""):gsub("^%s+", ""):gsub("%s+$", "")
            local newIdx = #cfg.Slots + 1
            local finalName = (#raw > 0) and raw or ("Combo " .. newIdx)
            local newSlot = createDefaultSlot(newIdx)
            newSlot.Name = finalName
            table.insert(cfg.Slots, newSlot)
            closeNewSlotModal()
            switchToSlot(newIdx)
        end

        confirmBtn.MouseButton1Click:Connect(submitName)
        confirmBtn.Activated:Connect(submitName)
        inputBox.FocusLost:Connect(function(enterPressed)
            if enterPressed then
                submitName()
            end
        end)
        cancelBtn.MouseButton1Click:Connect(closeNewSlotModal)
        cancelBtn.Activated:Connect(closeNewSlotModal)
        backdrop.MouseButton1Click:Connect(closeNewSlotModal)
        task.defer(function()
            pcall(function()
                inputBox:CaptureFocus()
            end)
        end)
    end

    -- 1.5. Chia Sẻ & Nhập Combo Bằng Mã (Offline KENZI1-)
    if ComboShare then
        Components.Section(tab, Core, "Chia Sẻ Combo (Share / Import)")
        shareStatusCard = Components.Paragraph(tab, Core, "MÃ CHIA SẺ & NHẬP COMBO", "Nhấn Share Combo để tạo mã, hoặc dán mã KENZI1-... rồi bấm Confirm Import.")

        local lastGeneratedCode = ""
        local importCodeText = ""
        local shareCodeInput = nil

        local function setShareInputText(val)
            if shareCodeInput and type(shareCodeInput.Set) == "function" then
                pcall(function()
                    shareCodeInput:Set(tostring(val or ""), true)
                end)
            end
        end

        Components.DualButtons(tab, Core, {
            Text = "Share Combo",
            Desc = "Tạo mã chia sẻ cho Slot đang chọn",
            Callback = function()
                local slot, idx = getActiveSlot()
                if not slot then
                    Components.Notify(Library, Core, "Share Combo", "Chưa có combo nào để chia sẻ! Nhấn '+ Thêm Slot Combo' trước.", 3)
                    return
                end
                local okEnc, codeOrErr = ComboShare.Encode(slot)
                if not okEnc then
                    Components.UpdateParagraph(shareStatusCard, Core, "Không thể tạo mã", tostring(codeOrErr))
                    Components.Notify(Library, Core, "Share Combo", tostring(codeOrErr), 3)
                    return
                end
                lastGeneratedCode = codeOrErr
                importCodeText = codeOrErr
                pendingImportSlot = nil
                setShareInputText(codeOrErr)

                local copied = ComboShare.TryCopyClipboard(codeOrErr)
                Components.UpdateParagraph(
                    shareStatusCard,
                    Core,
                    string.format("Đã tạo mã Slot %d (%s)", idx, tostring(slot.Name)),
                    codeOrErr
                )
                Components.Notify(
                    Library,
                    Core,
                    "Share Combo",
                    copied and "Đã tạo mã và sao chép vào clipboard!" or "Đã tạo mã! Copy thủ công từ ô mã bên dưới.",
                    3
                )
            end,
        }, {
            Text = "Copy Code",
            Desc = "Sao chép mã chia sẻ hiện tại",
            Callback = function()
                local targetCode = (#lastGeneratedCode > 0) and lastGeneratedCode or importCodeText
                if #tostring(targetCode) == 0 then
                    Components.Notify(Library, Core, "Copy Code", "Chưa có mã nào để sao chép!", 2)
                    return
                end
                local copied = ComboShare.TryCopyClipboard(targetCode)
                Components.Notify(
                    Library,
                    Core,
                    "Copy Code",
                    copied and "Đã sao chép mã vào clipboard!" or "Executor không hỗ trợ clipboard, hãy copy thủ công từ ô mã.",
                    3
                )
            end,
        })

        shareCodeInput = Components.Input(tab, Core, "Import By Code", "Dán hoặc nhập mã chia sẻ (KENZI1-...)", "KENZI1-...", "", function(val)
            importCodeText = tostring(val or "")
            pendingImportSlot = nil
        end)

        local activeSlotPickerGui = nil

        local function closeSlotPicker()
            if activeSlotPickerGui and activeSlotPickerGui.Parent then
                pcall(function()
                    activeSlotPickerGui:Destroy()
                end)
            end
            activeSlotPickerGui = nil
        end

        Core.OnCleanup(closeSlotPicker)

        local function openSlotPickerModal(toApply)
            closeSlotPicker()
            local parentGui = resolveModalParent()
            if not parentGui then
                return
            end

            local pickerGui = Instance.new("ScreenGui")
            pickerGui.Name = Core.RandomTagName()
            pickerGui.ResetOnSpawn = false
            pickerGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
            pickerGui.DisplayOrder = 140
            pickerGui.Parent = parentGui
            Core.TrackInstance(pickerGui)
            activeSlotPickerGui = pickerGui

            local backdrop = Instance.new("TextButton")
            backdrop.Name = "Backdrop"
            backdrop.Size = UDim2.fromScale(1, 1)
            backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
            backdrop.BackgroundTransparency = 0.45
            backdrop.BorderSizePixel = 0
            backdrop.AutoButtonColor = false
            backdrop.Text = ""
            backdrop.Parent = pickerGui

            local cam = workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
            local modalW = math.min(360, math.max(280, math.floor(vp.X - 32)))
            local modalH = 336

            local card = Instance.new("Frame")
            card.Name = "SlotPickerCard"
            card.AnchorPoint = Vector2.new(0.5, 0.5)
            card.Position = UDim2.fromScale(0.5, 0.5)
            card.Size = UDim2.fromOffset(modalW, modalH)
            card.BackgroundColor3 = Color3.fromHex("#0D0A16")
            card.BackgroundTransparency = 0.08
            card.BorderSizePixel = 0
            card.Parent = pickerGui

            local corner = Instance.new("UICorner")
            corner.CornerRadius = UDim.new(0, 14)
            corner.Parent = card

            local stroke = Instance.new("UIStroke")
            stroke.Color = Color3.fromHex("#A855F7")
            stroke.Thickness = 1.3
            stroke.Transparency = 0.2
            stroke.Parent = card

            local pad = Instance.new("UIPadding")
            pad.PaddingTop = UDim.new(0, 14)
            pad.PaddingBottom = UDim.new(0, 12)
            pad.PaddingLeft = UDim.new(0, 14)
            pad.PaddingRight = UDim.new(0, 14)
            pad.Parent = card

            local layout = Instance.new("UIListLayout")
            layout.SortOrder = Enum.SortOrder.LayoutOrder
            layout.Padding = UDim.new(0, 7)
            layout.Parent = card

            local titleLbl = Instance.new("TextLabel")
            titleLbl.LayoutOrder = 1
            titleLbl.Size = UDim2.new(1, 0, 0, 20)
            titleLbl.BackgroundTransparency = 1
            titleLbl.Font = Enum.Font.GothamBold
            titleLbl.Text = "Chọn Combo Slot Muốn Nhập"
            titleLbl.TextColor3 = Color3.fromHex("#F5F3FF")
            titleLbl.TextSize = 14
            titleLbl.TextXAlignment = Enum.TextXAlignment.Left
            titleLbl.Parent = card

            local subLbl = Instance.new("TextLabel")
            subLbl.LayoutOrder = 2
            subLbl.Size = UDim2.new(1, 0, 0, 16)
            subLbl.BackgroundTransparency = 1
            subLbl.Font = Enum.Font.GothamMedium
            subLbl.Text = string.format("Combo sắp nhập: %s (%d bước)", tostring(toApply.Name), #(toApply.Blocks or {}))
            subLbl.TextColor3 = Color3.fromHex("#C4B5FD")
            subLbl.TextSize = 11
            subLbl.TextTruncate = Enum.TextTruncate.AtEnd
            subLbl.TextXAlignment = Enum.TextXAlignment.Left
            subLbl.Parent = card

            local picked = false
            local function pickSlot(targetIdx, isNewSlot)
                if picked then
                    return
                end
                picked = true
                closeSlotPicker()
                local destIdx = isNewSlot and (#cfg.Slots + 1) or targetIdx
                cfg.Slots[destIdx] = normalizeSlot(toApply, destIdx)
                pendingImportSlot = nil
                saveCfg()
                switchToSlot(destIdx)
                Components.UpdateParagraph(
                    shareStatusCard,
                    Core,
                    string.format("Đã nhập vào Combo %d: %s", destIdx, tostring(cfg.Slots[destIdx].Name)),
                    "Đã lưu cấu hình và đồng bộ sang Macro Combo."
                )
                Components.Notify(Library, Core, "Confirm Import", string.format("Đã nhập combo '%s' vào Combo %d!", tostring(cfg.Slots[destIdx].Name), destIdx), 3)
            end

            local newBtn = Instance.new("TextButton")
            newBtn.LayoutOrder = 3
            newBtn.Size = UDim2.new(1, 0, 0, 36)
            newBtn.BackgroundColor3 = Color3.fromHex("#3B1D6E")
            newBtn.BackgroundTransparency = 0.08
            newBtn.AutoButtonColor = false
            newBtn.Font = Enum.Font.GothamBold
            newBtn.Text = "  + Tạo Slot Mới Để Nhập"
            newBtn.TextColor3 = Color3.fromHex("#F5F3FF")
            newBtn.TextSize = 12
            newBtn.TextXAlignment = Enum.TextXAlignment.Left
            newBtn.Parent = card

            local nbc = Instance.new("UICorner")
            nbc.CornerRadius = UDim.new(0, 8)
            nbc.Parent = newBtn

            local nbs = Instance.new("UIStroke")
            nbs.Color = Color3.fromHex("#A855F7")
            nbs.Thickness = 1.2
            nbs.Parent = newBtn

            newBtn.MouseButton1Click:Connect(function()
                pickSlot(nil, true)
            end)
            newBtn.Activated:Connect(function()
                pickSlot(nil, true)
            end)

            local scroll = Instance.new("ScrollingFrame")
            scroll.LayoutOrder = 4
            scroll.Size = UDim2.new(1, 0, 0, 176)
            scroll.BackgroundTransparency = 1
            scroll.BorderSizePixel = 0
            scroll.ScrollBarThickness = 4
            scroll.ScrollBarImageColor3 = Color3.fromHex("#A855F7")
            scroll.CanvasSize = UDim2.fromOffset(0, math.max(1, #cfg.Slots) * 42)
            scroll.Parent = card

            local scrollLayout = Instance.new("UIListLayout")
            scrollLayout.SortOrder = Enum.SortOrder.LayoutOrder
            scrollLayout.Padding = UDim.new(0, 6)
            scrollLayout.Parent = scroll

            if #cfg.Slots == 0 then
                local emptyLbl = Instance.new("TextLabel")
                emptyLbl.Size = UDim2.new(1, 0, 0, 36)
                emptyLbl.BackgroundTransparency = 1
                emptyLbl.Font = Enum.Font.GothamMedium
                emptyLbl.Text = "Chưa có combo nào — hãy bấm '+ Tạo Slot Mới Để Nhập'."
                emptyLbl.TextColor3 = Color3.fromHex("#9E95B8")
                emptyLbl.TextSize = 11
                emptyLbl.TextWrapped = true
                emptyLbl.Parent = scroll
            else
                for sIdx = 1, #cfg.Slots do
                    local existing = cfg.Slots[sIdx]
                    local curName = existing and tostring(existing.Name or ("Combo " .. sIdx)) or ("Combo " .. sIdx)
                    local curCount = (existing and type(existing.Blocks) == "table") and #existing.Blocks or 0

                    local btn = Instance.new("TextButton")
                    btn.LayoutOrder = sIdx
                    btn.Size = UDim2.new(1, -6, 0, 36)
                    btn.BackgroundColor3 = (sIdx == cfg.ActiveSlot) and Color3.fromHex("#251746") or Color3.fromHex("#151024")
                    btn.BackgroundTransparency = 0.1
                    btn.AutoButtonColor = false
                    btn.Font = Enum.Font.GothamSemibold
                    btn.Text = string.format("  Ghi đè %d: %s (%d bước)", sIdx, curName, curCount)
                    btn.TextColor3 = Color3.fromHex("#F5F3FF")
                    btn.TextSize = 11.5
                    btn.TextTruncate = Enum.TextTruncate.AtEnd
                    btn.TextXAlignment = Enum.TextXAlignment.Left
                    btn.Parent = scroll

                    local bc = Instance.new("UICorner")
                    bc.CornerRadius = UDim.new(0, 8)
                    bc.Parent = btn

                    local bs = Instance.new("UIStroke")
                    bs.Color = (sIdx == cfg.ActiveSlot) and Color3.fromHex("#A855F7") or Color3.fromHex("#2D234A")
                    bs.Thickness = 1
                    bs.Parent = btn

                    btn.MouseButton1Click:Connect(function()
                        pickSlot(sIdx, false)
                    end)
                    btn.Activated:Connect(function()
                        pickSlot(sIdx, false)
                    end)
                end
            end

            local cancelBtn = Instance.new("TextButton")
            cancelBtn.LayoutOrder = 10
            cancelBtn.Size = UDim2.new(1, 0, 0, 32)
            cancelBtn.BackgroundColor3 = Color3.fromHex("#2B121B")
            cancelBtn.BackgroundTransparency = 0.15
            cancelBtn.AutoButtonColor = false
            cancelBtn.Font = Enum.Font.GothamBold
            cancelBtn.Text = "Hủy Bỏ"
            cancelBtn.TextColor3 = Color3.fromHex("#FCA5A5")
            cancelBtn.TextSize = 11.5
            cancelBtn.Parent = card

            local cc = Instance.new("UICorner")
            cc.CornerRadius = UDim.new(0, 8)
            cc.Parent = cancelBtn

            local cs = Instance.new("UIStroke")
            cs.Color = Color3.fromHex("#7F1D1D")
            cs.Thickness = 1
            cs.Parent = cancelBtn

            cancelBtn.MouseButton1Click:Connect(closeSlotPicker)
            cancelBtn.Activated:Connect(closeSlotPicker)
            backdrop.MouseButton1Click:Connect(closeSlotPicker)
        end

        Components.Button(tab, Core, "Confirm Import", "Tạo slot mới hoặc ghi đè slot có sẵn để nhập combo", function()
            local toApply = pendingImportSlot
            if not toApply then
                local okDec, decodedOrErr = ComboShare.Decode(importCodeText)
                if not okDec then
                    Components.UpdateParagraph(shareStatusCard, Core, "Không thể Import", tostring(decodedOrErr))
                    Components.Notify(Library, Core, "Confirm Import", tostring(decodedOrErr), 3)
                    return
                end
                toApply = normalizeSlot(decodedOrErr, math.max(1, cfg.ActiveSlot))
            end
            openSlotPickerModal(toApply)
        end)
    end

    -- 1. Quản lý Combo Riêng (không giới hạn số lượng, mặc định trống)
    Components.Section(tab, Core, "Quản Lý Combo Riêng")
    slotStatusCard = Components.Paragraph(tab, Core, "Chưa Có Combo Nào (0/0)", "Đang tải...")

    Components.Button(tab, Core, "+ Thêm Slot Combo", "Tạo một combo mới và đặt tên riêng", function()
        openNewSlotModal()
    end)

    local initialOpts = buildSlotDropdownOptions()
    local initialSlot, initialIdx = getActiveSlot()
    local initialOpt = (initialIdx > 0 and initialOpts[initialIdx]) or initialOpts[1]

    slotSelectorDropdown = Components.Dropdown(tab, Core, "Chọn Slot Combo", "Chọn combo để chỉnh sửa và áp dụng", initialOpts, initialOpt, function(selectedVal)
        if #cfg.Slots == 0 then
            return
        end
        local parsedIdx = tonumber(tostring(selectedVal or ""):match("^(%d+)%."))
        if parsedIdx and cfg.Slots[parsedIdx] then
            switchToSlot(parsedIdx)
        end
    end)

    Components.Button(tab, Core, "Xóa Slot Đang Chọn", "Xóa combo hiện tại khỏi danh sách", function()
        local slot, idx = getActiveSlot()
        if not slot then
            Components.Notify(Library, Core, "Tạo Combo Riêng", "Chưa có combo nào để xóa!", 2)
            return
        end
        local removedName = tostring(slot.Name)
        table.remove(cfg.Slots, idx)
        if #cfg.Slots == 0 then
            cfg.ActiveSlot = 0
        else
            cfg.ActiveSlot = math.clamp(idx, 1, #cfg.Slots)
        end
        saveCfg()
        switchToSlot(cfg.ActiveSlot, true)
        Components.Notify(Library, Core, "Tạo Combo Riêng", "Đã xóa combo: " .. removedName, 2)
    end)

    -- 2. Điều khiển Khối Chiêu & Áp Dụng (hành động phụ đã gắn sẵn trên từng khối chiêu)
    Components.Section(tab, Core, "Khối Chiêu (Skill Blocks)")

    Components.Button(tab, Core, "+ Thêm Khối Chiêu", "Thêm một khối chiêu mới vào slot hiện tại", function()
        local slot = getActiveSlot()
        if not slot then
            Components.Notify(Library, Core, "Tạo Combo Riêng", "Chưa có combo nào! Hãy nhấn '+ Thêm Slot Combo' trước.", 3)
            return
        end
        table.insert(slot.Blocks, createDefaultBlock())
        saveCfg()
        buildBlockCard(#slot.Blocks)
        refreshSlotStatusCard()
        syncToAutoCombo(false)
    end)

    Components.Button(tab, Core, "Xóa Tất Cả", "Xóa toàn bộ khối chiêu trong slot hiện tại", function()
        local slot = getActiveSlot()
        if not slot then
            Components.Notify(Library, Core, "Tạo Combo Riêng", "Chưa có combo nào!", 2)
            return
        end
        table.clear(slot.Blocks)
        saveCfg()
        clearDynamicCards()
        refreshSlotStatusCard()
    end)

    Components.Button(tab, Core, "Áp Dụng Vào Combo", "Đồng bộ chuỗi chiêu, độ trễ và dữ liệu phụ sang Macro Combo", function()
        syncToAutoCombo(true)
    end)


    Components.Paragraph(tab, Core, "Hướng dẫn dùng Macro (KenZi)", "Chịn Combo Sấn → bấm 'Áp Dụng Combo Sấn Vào Combo' → quay lại tab Macro Combo → bấm phím kích hoạt (F6) để chạy combo.")

    -- KenZi: Combo co san (preset) - tao slot hoac ap dung ngay
    Components.Section(tab, Core, "Combo Sẵn (KenZi)")

    local presetByName = {}
    local presetOptions = {}
    for _, preset in ipairs((type(Core.KenZiPresets) == "table") and Core.KenZiPresets or {}) do
        local presetName = tostring(preset.Name or "Preset")
        presetByName[presetName] = preset
        table.insert(presetOptions, presetName)
    end

    if #presetOptions == 0 then
        table.insert(presetOptions, "Không có")
    end
    local selectedPresetName = presetOptions[1]
    local presetDropdown = Components.Dropdown(tab, Core, "Chọn Combo Sẵn", "Flame, Flame V2, Kabucha, CDK, God Human và nhiều combo khác", presetOptions, selectedPresetName, function(selected)
        selectedPresetName = tostring(selected or selectedPresetName)
    end)

    local function getSelectedPreset()
        return presetByName[selectedPresetName] or presetByName[presetOptions[1]]
    end

    local function buildSlotFromPreset(preset)
        local slot = {
            Name = tostring(preset.Name or "Combo"),
            ExtraActions = {
                SoruAim = true,
                RaceV3 = true,
                BlockM1 = true,
            },
            Blocks = {},
        }
        for _, b in ipairs(preset.Blocks or {}) do
            local nb = createDefaultBlock()
            nb.Enabled = b.Enabled ~= false
            nb.Mode = b.Mode or "CHẠM"
            nb.Hold = tonumber(b.Hold) or 0.5
            nb.Weapon = b.Weapon or "Melee"
            nb.Skill = b.Skill or "Z"
            nb.Jumps = tonumber(b.Jumps) or 0
            nb.Backup = b.Backup or "Không Có"
            nb.Delay = tonumber(b.Delay) or 0.08
            nb.soruAim = b.soruAim == true
            nb.raceV3 = b.raceV3 == true
            nb.m1 = b.m1 == true
            table.insert(slot.Blocks, nb)
        end
        return slot
    end

    Components.Button(tab, Core, "Tạo Slot Từ Combo Sẵn", "Tạo slot combo mới từ combo mẫu đang chọn", function()
        local preset = getSelectedPreset()
        if not preset then
            Components.Notify(Library, Core, "Combo Sẵn", "Không tìm thấy combo mẫu!", 2)
            return
        end
        local slot = buildSlotFromPreset(preset)
        table.insert(cfg.Slots, slot)
        cfg.ActiveSlot = #cfg.Slots
        saveCfg()
        switchToSlot(cfg.ActiveSlot, true)
        Components.Notify(Library, Core, "Combo Sẵn", string.format("Đã tạo slot '%s' (%d bước)!", tostring(slot.Name), #slot.Blocks), 3)
    end)

    Components.Button(tab, Core, "Áp Dụng Combo Sẵn Vào Combo", "Áp dụng thẳng combo mẫu vào Macro Combo (không cần tạo slot)", function()
        local preset = getSelectedPreset()
        if not preset then
            Components.Notify(Library, Core, "Combo Sẵn", "Không tìm thấy combo mẫu!", 2)
            return
        end
        local seqText, perStepDelays, blockMeta = Core.BuildKenZiPresetPayload(preset)
        if type(seqText) ~= "string" or #seqText == 0 then
            Components.Notify(Library, Core, "Combo Sẵn", "Combo mẫu không có bước nào!", 2)
            return
        end
        local genv = type(getgenv) == "function" and getgenv() or {}
        genv.__KENZI_CUSTOM_STEP_DELAYS = perStepDelays
        genv.__KENZI_CUSTOM_BLOCK_META = blockMeta
        if type(genv.__KENZI_APPLY_CUSTOM_COMBO) == "function" then
            genv.__KENZI_APPLY_CUSTOM_COMBO(seqText, perStepDelays, blockMeta)
        else
            Components.Notify(Library, Core, "Combo Sẵn", "Hãy mở tab Macro Combo trước khi áp dụng!", 3)
            return
        end
        Components.Notify(Library, Core, "Combo Sẵn", string.format("Đã áp dụng %s (%d bước) vào Macro Combo!", tostring(preset.Name), #perStepDelays), 3)
    end)

    Components.Divider(tab, Core)

    rebuildAllBlocks()
    Core.SetModuleStatus("CustomComboBuilder", true, "Đã nạp v6 (Dynamic Combo Builder)")
end

return CustomComboBuilder

]=]

MODULES["AutoMovement"] = [=[
--[[
    KENZI - AutoMovement.lua
    Trách nhiệm: Tăng tốc độ chạy (Speed Boost tối đa 1000), Nhảy cao (JumpPower) và Nhảy vô hạn (Infinite Jump).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local AutoMovement = {}

local CONFIG_PATH = "KenZi/automovement_cfg.json"

local DEFAULT_CFG = {
    ConfigVersion = 3,
    SpeedBoostEnabled = false,
    WalkSpeed = 60,
    HighJumpEnabled = false,
    JumpPower = 100,
    InfiniteJumpEnabled = false,
}

function AutoMovement.Build(tab, ctx)
    local Core = ctx.Core
    local Components = ctx.Components
    local localPlr = Players.LocalPlayer

    local cfg = {}
    for k, v in pairs(DEFAULT_CFG) do
        cfg[k] = v
    end
    local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
    if okLoad and type(saved) == "table" and tonumber(saved.ConfigVersion) >= 2 then
        for k, v in pairs(saved) do
            if cfg[k] ~= nil and type(v) == type(cfg[k]) then
                cfg[k] = v
            end
        end
    end

    local function saveCfg()
        cfg.ConfigVersion = DEFAULT_CFG.ConfigVersion
        Core.SafeWriteJson(CONFIG_PATH, cfg)
    end

    local function restoreWalkSpeed()
        local char = localPlr.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum and hum.Parent then
            pcall(function()
                hum.WalkSpeed = 16
            end)
        end
    end

    local function restoreJumpPower()
        local char = localPlr.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum and hum.Parent then
            pcall(function()
                hum.JumpPower = 50
            end)
        end
    end

    local statusCard = Components.Paragraph(tab, Core, "TRẠNG THÁI DI CHUYỂN", "")

    local function refreshUI()
        Components.UpdateParagraph(
            statusCard,
            Core,
            string.format(
                "Tốc Độ: %s (%d)  |  Nhảy Cao: %s (%d)",
                cfg.SpeedBoostEnabled and "BẬT" or "TẮT",
                cfg.WalkSpeed,
                cfg.HighJumpEnabled and "BẬT" or "TẮT",
                cfg.JumpPower
            ),
            string.format(
                "Nhảy Vô Hạn: %s",
                cfg.InfiniteJumpEnabled and "Đang hoạt động" or "Đang tắt"
            )
        )
    end

    Components.Toggle(tab, Core, "Bật Tăng Tốc Độ Chạy", "Tăng tốc độ di chuyển của nhân vật", cfg.SpeedBoostEnabled, function(v)
        cfg.SpeedBoostEnabled = v
        if not v then
            restoreWalkSpeed()
        end
        saveCfg()
        refreshUI()
    end)

    Components.Slider(tab, Core, "Tốc Độ Chạy", "Điều chỉnh tốc độ chạy tối đa 1000 (mặc định của game là 16)", 16, 1000, cfg.WalkSpeed, 4, function(v)
        cfg.WalkSpeed = v
        saveCfg()
        refreshUI()
    end)

    Components.Toggle(tab, Core, "Bật Nhảy Cao", "Tăng độ cao mỗi lần nhảy của nhân vật", cfg.HighJumpEnabled, function(v)
        cfg.HighJumpEnabled = v
        if not v then
            restoreJumpPower()
        end
        saveCfg()
        refreshUI()
    end)

    Components.Slider(tab, Core, "Độ Cao Nhảy (JumpPower)", "Điều chỉnh độ cao nhảy (mặc định của game là 50)", 50, 350, cfg.JumpPower, 5, function(v)
        cfg.JumpPower = v
        saveCfg()
        refreshUI()
    end)

    Components.Toggle(tab, Core, "Bật Nhảy Vô Hạn", "Cho phép nhảy liên tục trên không trung không giới hạn", cfg.InfiniteJumpEnabled, function(v)
        cfg.InfiniteJumpEnabled = v
        saveCfg()
        refreshUI()
    end)

    Core.Connect(RunService.Heartbeat, function()
        if Core.State.Disposed then
            return
        end
        if not cfg.SpeedBoostEnabled and not cfg.HighJumpEnabled then
            return
        end

        local char = localPlr.Character
        if not char or not char.Parent then
            return
        end
        local hum = char:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Health <= 0 then
            return
        end

        if cfg.HighJumpEnabled then
            local targetJump = math.clamp(tonumber(cfg.JumpPower) or 100, 50, 350)
            pcall(function()
                if hum.UseJumpPower ~= true then
                    hum.UseJumpPower = true
                end
                if hum.JumpPower ~= targetJump then
                    hum.JumpPower = targetJump
                end
            end)
        end

        if cfg.SpeedBoostEnabled then
            local targetSpeed = math.clamp(tonumber(cfg.WalkSpeed) or 60, 16, 1000)
            if hum.Parent and hum.WalkSpeed ~= targetSpeed then
                hum.WalkSpeed = targetSpeed
            end

            local root = char:FindFirstChild("HumanoidRootPart")
            if root and root.Parent and root:IsA("BasePart") and hum.MoveDirection.Magnitude > 0.05 then
                local curVel = root.AssemblyLinearVelocity
                local horizSpeed = Vector3.new(curVel.X, 0, curVel.Z).Magnitude
                if horizSpeed < (targetSpeed * 0.85) then
                    local moveDir = Vector3.new(hum.MoveDirection.X, 0, hum.MoveDirection.Z)
                    if moveDir.Magnitude > 0.05 then
                        local unitDir = moveDir.Unit
                        root.AssemblyLinearVelocity = Vector3.new(
                            unitDir.X * targetSpeed,
                            curVel.Y,
                            unitDir.Z * targetSpeed
                        )
                    end
                end
            end
        end
    end)

    local lastJumpAt = 0
    Core.Connect(UserInputService.JumpRequest, function()
        if Core.State.Disposed or not cfg.InfiniteJumpEnabled or UserInputService:GetFocusedTextBox() then
            return
        end
        local now = os.clock()
        if (now - lastJumpAt) < 0.18 then
            return
        end
        lastJumpAt = now
        local char = localPlr.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum and hum.Parent and hum.Health > 0 then
            pcall(function()
                hum:ChangeState(Enum.HumanoidStateType.Jumping)
            end)
        end
    end)

    Core.OnCleanup(function()
        restoreWalkSpeed()
        restoreJumpPower()
    end)

    refreshUI()
    Core.SetModuleStatus("AutoMovement", true, "Đã tải v3 (Tốc Độ 1000 & Nhảy Cao)")
end

return AutoMovement

]=]

MODULES["Teleport"] = [=[
--[[
    KENZI - Teleport.lua
    Trách nhiệm: Tab Dịch Chuyển Đảo theo Sea (Sea 1 / Sea 2 / Sea 3),
    hiển thị dạng lưới 3 cột giống Khóa Mục Tiêu, hỗ trợ Cổng Game (requestEntrance) + Bay Tween an toàn (Noclip).
]]

local Teleport = {}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ISLAND_IMAGES = {
    "rbxassetid://117177099788723",
    "rbxassetid://74095102426333",
    "rbxassetid://105961223486918",
    "rbxassetid://93688627690669",
    "rbxassetid://134010555627856",
    "rbxassetid://81070810119247",
    "rbxassetid://87302176845013",
    "rbxassetid://135126768778129",
    "rbxassetid://75694993684199",
    "rbxassetid://105690263408353",
    "rbxassetid://94122141064358",
    "rbxassetid://98241227830695",
    "rbxassetid://116123368242359",
    "rbxassetid://131324815140025",
    "rbxassetid://106842947411078",
}

local function getIslandVisual(island, idx)
    local n = string.lower(tostring(island.Name or ""))
    local img = ISLAND_IMAGES[((idx - 1) % #ISLAND_IMAGES) + 1]
    if n:find("castle") or n:find("mansion") or n:find("kingdom") or n:find("fortress") or n:find("prison") then
        return Color3.fromRGB(56, 189, 248), img
    elseif n:find("hydra") or n:find("magma") or n:find("hot") then
        return Color3.fromRGB(249, 115, 22), img
    elseif n:find("frozen") or n:find("ice") or n:find("snow") or n:find("underwater") then
        return Color3.fromRGB(96, 165, 250), img
    elseif n:find("haunted") or n:find("graveyard") or n:find("cursed") or n:find("dark") or n:find("forgotten") then
        return Color3.fromRGB(168, 85, 247), img
    elseif n:find("jungle") or n:find("green") or n:find("tree") or n:find("turtle") then
        return Color3.fromRGB(34, 197, 94), img
    elseif n:find("cake") or n:find("peanut") or n:find("chocolate") or n:find("cafe") then
        return Color3.fromRGB(244, 114, 182), img
    elseif n:find("sky") or n:find("port") or n:find("tiki") or n:find("starter") then
        return Color3.fromRGB(0, 183, 255), img
    end
    return Color3.fromRGB(56, 189, 248), img
end

local SEA_ISLANDS = {
    [1] = {
        { Name = "Starter Pirate", Pos = Vector3.new(1071, 16, 1426) },
        { Name = "Starter Marine", Pos = Vector3.new(-2573, 7, 2046) },
        { Name = "Jungle", Pos = Vector3.new(-1612, 37, 149) },
        { Name = "Pirate Village", Pos = Vector3.new(-1181, 5, 3803) },
        { Name = "Desert", Pos = Vector3.new(944, 21, 4373) },
        { Name = "Middle Town", Pos = Vector3.new(-655, 8, 1573) },
        { Name = "Frozen Village", Pos = Vector3.new(1347, 105, -1319) },
        { Name = "Marine Fortress", Pos = Vector3.new(-4914, 50, 4281) },
        { Name = "Skylands", Pos = Vector3.new(-4869, 733, -2667) },
        { Name = "Upper Skylands", Pos = Vector3.new(-7894, 5547, -380), Portal = Vector3.new(-7894.617, 5547.141, -380.291) },
        { Name = "Prison", Pos = Vector3.new(4875, 6, 734) },
        { Name = "Colosseum", Pos = Vector3.new(-1427, 7, -2792) },
        { Name = "Magma Village", Pos = Vector3.new(-5247, 13, 8504) },
        { Name = "Underwater City", Pos = Vector3.new(61163, 12, 1819), Portal = Vector3.new(61163.851, 11.679, 1819.784) },
        { Name = "Fountain City", Pos = Vector3.new(5127, 60, 4105) },
    },
    [2] = {
        { Name = "Kingdom of Rose", Pos = Vector3.new(-429, 73, 1836) },
        { Name = "Cafe", Pos = Vector3.new(-380, 77, 255) },
        { Name = "Mansion (Swan)", Pos = Vector3.new(2284, 15, 905), Portal = Vector3.new(2284.912, 15.152, 905.482) },
        { Name = "Green Zone", Pos = Vector3.new(-2448, 73, -3210) },
        { Name = "Graveyard", Pos = Vector3.new(-5411, 49, -721) },
        { Name = "Dark Arena", Pos = Vector3.new(3780, 23, -3498) },
        { Name = "Snow Mountain", Pos = Vector3.new(753, 409, -5274) },
        { Name = "Hot & Cold", Pos = Vector3.new(-5924, 16, -4996) },
        { Name = "Cursed Ship", Pos = Vector3.new(923, 126, 32852), Portal = Vector3.new(923.212, 126.976, 32852.832) },
        { Name = "Ice Castle", Pos = Vector3.new(6148, 294, -6741) },
        { Name = "Forgotten Island", Pos = Vector3.new(-3032, 318, -10075) },
    },
    [3] = {
        { Name = "Port Town", Pos = Vector3.new(-290, 7, 5343) },
        { Name = "Hydra Island", Pos = Vector3.new(5749, 611, -276), Portal = Vector3.new(5749.786, 611.973, -276.249) },
        { Name = "Great Tree", Pos = Vector3.new(2681, 1682, -7190) },
        { Name = "Floating Turtle", Pos = Vector3.new(-13274, 532, -7579) },
        { Name = "Mansion (Turtle)", Pos = Vector3.new(-12468, 375, -7551), Portal = Vector3.new(-12468.538, 375.009, -7551.677) },
        { Name = "Castle on the Sea", Pos = Vector3.new(-5075, 315, -3150), Portal = Vector3.new(-5075.509, 314.515, -3150.022) },
        { Name = "Haunted Castle", Pos = Vector3.new(-9515, 164, 5786) },
        { Name = "Peanut Island", Pos = Vector3.new(-2062, 50, -10232) },
        { Name = "Ice Cream Island", Pos = Vector3.new(-902, 79, -10988) },
        { Name = "Cake Island", Pos = Vector3.new(-1884, 19, -11666) },
        { Name = "Chocolate Island", Pos = Vector3.new(87, 25, -12332) },
        { Name = "Tiki Outpost", Pos = Vector3.new(-16218, 9, 445) },
    },
}

local function detectSea()
    local pid = game.PlaceId
    if pid == 2753915549 or pid == 85211729168715 then
        return 1
    elseif pid == 4442272183 or pid == 79091703265657 then
        return 2
    elseif pid == 7449423635 or pid == 100117331123089 then
        return 3
    end
    local worldOrigin = Workspace:FindFirstChild("_WorldOrigin")
    local locs = worldOrigin and worldOrigin:FindFirstChild("Locations")
    if locs then
        if locs:FindFirstChild("Port Town") or locs:FindFirstChild("Hydra Island") or locs:FindFirstChild("Floating Turtle") then
            return 3
        elseif locs:FindFirstChild("Kingdom of Rose") or locs:FindFirstChild("Green Zone") then
            return 2
        end
    end
    return 1
end

function Teleport.Build(tab, ctx)
    local Core = ctx.Core
    local Components = ctx.Components
    local Library = ctx.Library or ctx.Window

    local CONFIG_PATH = "KenZi/teleport_cfg.json"
    local cfg = {
        ConfigVersion = 1,
        TweenSpeed = 320,
        UsePortal = true,
    }
    local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
    if okLoad and type(saved) == "table" and tonumber(saved.ConfigVersion) == 1 then
        for k, v in pairs(saved) do
            if cfg[k] ~= nil and type(v) == type(cfg[k]) then
                cfg[k] = v
            end
        end
    end
    local function saveCfg()
        Core.SafeWriteJson(CONFIG_PATH, cfg)
    end

    local localPlr = Players.LocalPlayer
    local currentSea = detectSea()
    local islands = SEA_ISLANDS[currentSea] or SEA_ISLANDS[1]

    local activeTween = nil
    local activeFlyBv = nil
    local noclipConn = nil
    local activeIslandName = nil
    local flyRunId = 0
    local islandCards = {}

    local statusPara = Components.Paragraph(
        tab,
        Core,
        string.format("DỊCH CHUYỂN • SEA %d", currentSea),
        string.format("Đang ở Sea %d (%d đảo) • Sẵn sàng", currentSea, #islands)
    )

    local function setStatus(text)
        Components.UpdateParagraph(
            statusPara,
            Core,
            string.format("DỊCH CHUYỂN • SEA %d", currentSea),
            text
        )
    end

    local function refreshAllCardButtons()
        for name, refs in pairs(islandCards) do
            local isFlyingHere = (activeIslandName == name)
            if refs.Button and refs.Button.Parent then
                refs.Button.Text = isFlyingHere and "Đang Bay..." or "Bay Tới"
                refs.Button.BackgroundColor3 = isFlyingHere and Color3.fromRGB(0, 150, 220) or Color3.fromRGB(36, 36, 42)
                refs.Button.TextColor3 = isFlyingHere and Color3.new(1, 1, 1) or Color3.fromRGB(228, 228, 234)
            end
            if refs.Stroke and refs.Stroke.Parent then
                refs.Stroke.Color = isFlyingHere and Color3.fromRGB(0, 183, 255) or Color3.fromRGB(62, 62, 70)
                refs.Stroke.Transparency = isFlyingHere and 0.1 or 0.45
            end
        end
    end

    local function stopFlight(reasonText)
        flyRunId += 1
        activeIslandName = nil
        if activeTween then
            pcall(function() activeTween:Cancel() end)
            activeTween = nil
        end
        if activeFlyBv then
            pcall(function() activeFlyBv:Destroy() end)
            activeFlyBv = nil
        end
        if noclipConn then
            pcall(function() noclipConn:Disconnect() end)
            noclipConn = nil
        end
        local char = localPlr and localPlr.Character
        if char then
            for _, p in ipairs(char:GetDescendants()) do
                if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
                    p.CanCollide = true
                end
            end
        end
        refreshAllCardButtons()
        if reasonText then
            setStatus(reasonText)
        end
    end

    Components.Section(tab, Core, "Cài Đặt Bay")

    Components.Slider(tab, Core, "Tốc Độ Bay Tween", "Tốc độ an toàn khuyên dùng: 300 - 350", 150, 450, cfg.TweenSpeed, 10, function(v)
        cfg.TweenSpeed = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Tự Dùng Cổng Game", "Dùng requestEntrance tức thì cho đảo có cổng dịch chuyển", cfg.UsePortal, function(v)
        cfg.UsePortal = v
        saveCfg()
    end)

    Components.Button(tab, Core, "Dừng Bay Ngay", "Hủy chuyến bay Tween đang chạy", function()
        stopFlight("Đã dừng bay")
    end)

    Components.Section(tab, Core, "Dịch Chuyển Giữa Các Sea")

    local function travelToSea(targetSea, remoteCmd, seaLabel)
        if currentSea == targetSea then
            Components.Notify(Library, Core, "Dịch Chuyển Sea", "Bạn đang ở " .. seaLabel .. " rồi!", 2.5)
            return
        end
        stopFlight(nil)
        setStatus("Đang chuyển sang " .. seaLabel .. "...")
        task.spawn(function()
            local rs = ReplicatedStorage:FindFirstChild("Remotes")
            local commF = rs and rs:FindFirstChild("CommF_")
            if not (commF and commF:IsA("RemoteFunction")) then
                Components.Notify(Library, Core, "Dịch Chuyển Sea", "Không tìm thấy Remote CommF_!", 3)
                return
            end
            local ok, res = pcall(function()
                return commF:InvokeServer(remoteCmd)
            end)
            if not ok or res == false then
                setStatus("Không thể chuyển sang " .. seaLabel)
                Components.Notify(Library, Core, "Dịch Chuyển Sea", "Chưa mở khóa hoặc đang trong combat, không thể chuyển " .. seaLabel .. "!", 3)
            end
        end)
    end

    Components.Button(tab, Core, "Về Sea 1 (First Sea)", "Dịch chuyển nhanh sang Sea 1", function()
        travelToSea(1, "TravelMain", "Sea 1")
    end)

    Components.Button(tab, Core, "Qua Sea 2 (Second Sea)", "Dịch chuyển nhanh sang Sea 2", function()
        travelToSea(2, "TravelDressrosa", "Sea 2")
    end)

    Components.Button(tab, Core, "Qua Sea 3 (Third Sea)", "Dịch chuyển nhanh sang Sea 3", function()
        travelToSea(3, "TravelZou", "Sea 3")
    end)

    Components.Section(tab, Core, string.format("Danh Sách Đảo (Sea %d)", currentSea))

    local container = tab:GetContainer()
    local gridHolder = Instance.new("Frame")
    gridHolder.Name = "TeleportIslandGrid"
    gridHolder.LayoutOrder = 100
    gridHolder.Size = UDim2.new(1, 0, 0, 0)
    gridHolder.AutomaticSize = Enum.AutomaticSize.Y
    gridHolder.BackgroundTransparency = 1
    gridHolder.Parent = container

    local gridLayout = Instance.new("UIGridLayout")
    gridLayout.CellSize = UDim2.new(0.333, -5, 0, 74)
    gridLayout.CellPadding = UDim2.fromOffset(6, 6)
    gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
    gridLayout.Parent = gridHolder

    local function flyToIsland(island)
        if activeIslandName == island.Name then
            stopFlight("Đã dừng bay tới " .. island.Name)
            return
        end
        stopFlight(nil)

        local char = localPlr and localPlr.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not root or not hum or hum.Health <= 0 then
            Components.Notify(Library, Core, "Dịch Chuyển", "Nhân vật chưa sẵn sàng!", 2.5)
            return
        end

        flyRunId += 1
        local myRunId = flyRunId
        activeIslandName = island.Name
        refreshAllCardButtons()

        task.spawn(function()
            local dist = (root.Position - island.Pos).Magnitude
            if cfg.UsePortal and island.Portal and dist > 600 then
                setStatus("Đang vào cổng tới " .. island.Name .. "...")
                local rs = ReplicatedStorage:FindFirstChild("Remotes")
                local commF = rs and rs:FindFirstChild("CommF_")
                if commF and commF:IsA("RemoteFunction") then
                    pcall(function()
                        commF:InvokeServer("requestEntrance", island.Portal)
                    end)
                    task.wait(0.25)
                end
                if flyRunId ~= myRunId or Core.State.Disposed then
                    return
                end
                char = localPlr.Character
                root = char and char:FindFirstChild("HumanoidRootPart")
                if root and (root.Position - island.Pos).Magnitude <= 450 then
                    stopFlight("Đã tới " .. island.Name .. " qua cổng!")
                    return
                end
            end

            if not root or not root.Parent or flyRunId ~= myRunId then
                stopFlight("Đã hủy")
                return
            end

            hum.Sit = false
            local speed = math.clamp(tonumber(cfg.TweenSpeed) or 320, 150, 450)
            local distance = (root.Position - island.Pos).Magnitude
            local duration = math.max(0.25, distance / speed)

            activeFlyBv = Instance.new("BodyVelocity")
            activeFlyBv.MaxForce = Vector3.new(9e9, 9e9, 9e9)
            activeFlyBv.Velocity = Vector3.zero
            activeFlyBv.Parent = root

            noclipConn = RunService.Stepped:Connect(function()
                if flyRunId ~= myRunId or not char or not char.Parent then
                    return
                end
                for _, part in ipairs(char:GetDescendants()) do
                    if part:IsA("BasePart") then
                        part.CanCollide = false
                    end
                end
            end)

            setStatus(string.format("Đang bay tới %s (%.0fm)...", island.Name, distance))
            activeTween = TweenService:Create(root, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
                CFrame = CFrame.new(island.Pos + Vector3.new(0, 6, 0)),
            })
            activeTween:Play()

            local done = false
            local conn
            conn = activeTween.Completed:Connect(function()
                done = true
                if conn then conn:Disconnect() end
            end)

            while not done and flyRunId == myRunId and not Core.State.Disposed do
                if not char or not char.Parent or not hum or hum.Health <= 0 then
                    stopFlight("Đã dừng (nhân vật chết)")
                    return
                end
                task.wait(0.1)
            end

            if flyRunId == myRunId then
                stopFlight("Đã bay tới " .. island.Name .. "!")
            end
        end)
    end

    for idx, island in ipairs(islands) do
        local card = Instance.new("Frame")
        card.Name = "IslandCard_" .. tostring(idx)
        card.LayoutOrder = idx
        card.BackgroundColor3 = Color3.fromRGB(45, 45, 51)
        card.BorderSizePixel = 0
        card.Parent = gridHolder

        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 6)
        c.Parent = card

        local st = Instance.new("UIStroke")
        st.Color = Color3.fromRGB(62, 62, 70)
        st.Thickness = 1
        st.Transparency = 0.45
        st.Parent = card

        local pad = Instance.new("UIPadding")
        pad.PaddingTop = UDim.new(0, 6)
        pad.PaddingBottom = UDim.new(0, 6)
        pad.PaddingLeft = UDim.new(0, 7)
        pad.PaddingRight = UDim.new(0, 7)
        pad.Parent = card

        local badgeColor, badgeImg = getIslandVisual(island, idx)
        local avt = Instance.new("ImageLabel")
        avt.Name = "Avatar"
        avt.Position = UDim2.fromOffset(0, 0)
        avt.Size = UDim2.fromOffset(36, 36)
        avt.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
        avt.BorderSizePixel = 0
        avt.Image = badgeImg
        avt.ScaleType = Enum.ScaleType.Crop
        avt.Parent = card

        local avtCorner = Instance.new("UICorner")
        avtCorner.CornerRadius = UDim.new(1, 0)
        avtCorner.Parent = avt

        local avtStroke = Instance.new("UIStroke")
        avtStroke.Color = island.Portal and Color3.fromRGB(56, 189, 248) or badgeColor
        avtStroke.Thickness = 1.4
        avtStroke.Transparency = 0.1
        avtStroke.Parent = avt

        local nameLbl = Instance.new("TextLabel")
        nameLbl.Position = UDim2.fromOffset(42, 0)
        nameLbl.Size = UDim2.new(1, -42, 0, 16)
        nameLbl.BackgroundTransparency = 1
        nameLbl.Font = Enum.Font.GothamBold
        nameLbl.Text = island.Name
        nameLbl.TextColor3 = Color3.fromRGB(244, 244, 246)
        nameLbl.TextSize = 10.5
        nameLbl.TextXAlignment = Enum.TextXAlignment.Left
        nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
        nameLbl.Parent = card

        local subLbl = Instance.new("TextLabel")
        subLbl.Position = UDim2.fromOffset(42, 17)
        subLbl.Size = UDim2.new(1, -42, 0, 14)
        subLbl.BackgroundTransparency = 1
        subLbl.Font = Enum.Font.GothamSemibold
        subLbl.Text = island.Portal and "Cổng Game / Tween" or "Bay Tween"
        subLbl.TextColor3 = island.Portal and Color3.fromRGB(56, 189, 248) or Color3.fromRGB(165, 168, 176)
        subLbl.TextSize = 9.5
        subLbl.TextXAlignment = Enum.TextXAlignment.Left
        subLbl.TextTruncate = Enum.TextTruncate.AtEnd
        subLbl.Parent = card

        local goBtn = Instance.new("TextButton")
        goBtn.AnchorPoint = Vector2.new(0, 1)
        goBtn.Position = UDim2.new(0, 0, 1, 0)
        goBtn.Size = UDim2.new(1, 0, 0, 24)
        goBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 42)
        goBtn.BorderSizePixel = 0
        goBtn.AutoButtonColor = false
        goBtn.Font = Enum.Font.GothamBold
        goBtn.Text = "Bay Tới"
        goBtn.TextColor3 = Color3.fromRGB(228, 228, 234)
        goBtn.TextSize = 10.5
        goBtn.Parent = card

        local bc = Instance.new("UICorner")
        bc.CornerRadius = UDim.new(0, 5)
        bc.Parent = goBtn

        goBtn.MouseButton1Click:Connect(function()
            flyToIsland(island)
        end)

        islandCards[island.Name] = {
            Card = card,
            Stroke = st,
            Sub = subLbl,
            Button = goBtn,
            Island = island,
        }
    end

    -- Cập nhật khoảng cách trực tiếp trên từng card mỗi 1.5s khi tab đang mở
    Core.SpawnTask(function()
        while not Core.State.Disposed do
            local char = localPlr and localPlr.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            if root then
                for _, refs in pairs(islandCards) do
                    if refs.Sub and refs.Sub.Parent then
                        local d = math.floor((root.Position - refs.Island.Pos).Magnitude)
                        local tag = refs.Island.Portal and "Cổng" or "Tween"
                        refs.Sub.Text = string.format("%s • %dm", tag, d)
                    end
                end
            end
            task.wait(1.5)
        end
    end)

    Core.Connect(localPlr.CharacterRemoving, function()
        stopFlight(nil)
    end)
end

return Teleport

]=]

MODULES["EnemyESP"] = [=[
--[[
    KENZI - EnemyESP.lua
    Trách nhiệm: Định vị người chơi đối địch (ESP / Map Locator) hiển thị Tên, Khoảng cách, Bounty và trạng thái Ken (Haki Quan Sát).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local EnemyESP = {}

local CONFIG_PATH = "KenZi/enemy_esp_cfg.json"

local MAX_HIGHLIGHTS = 6

local DEFAULT_CFG = {
    ConfigVersion = 1,
    Enabled = false,
    WholeMap = false,
    MaxDistance = 800,
    IgnoreTeammates = true,
    ShowHighlight = false,
    ShowTracer = false,
}

local function isValidCharacter(model)
    if not model or not model.Parent then
        return false, nil, nil
    end
    local hum = model:FindFirstChildOfClass("Humanoid")
    local root = model:FindFirstChild("HumanoidRootPart")
    if not hum or not root or not root:IsA("BasePart") then
        return false, nil, nil
    end
    if hum.Health <= 0 then
        return false, nil, nil
    end
    return true, hum, root
end

local function isTeammate(localPlr, targetPlr)
    if not localPlr or not targetPlr then
        return false
    end
    local okAlly, isAlly = pcall(function()
        return localPlr:HasTag("Ally" .. targetPlr.Name) and targetPlr:HasTag("Ally" .. localPlr.Name)
    end)
    if okAlly and isAlly then
        return true
    end
    local t1 = localPlr.Team and localPlr.Team.Name or nil
    local t2 = targetPlr.Team and targetPlr.Team.Name or nil
    if t1 == "Pirates" or t1 == "Marines" or t2 == "Pirates" or t2 == "Marines" then
        return (t1 == "Marines" and t2 == "Marines")
    end
    if localPlr.Neutral or targetPlr.Neutral then
        return false
    end
    if localPlr.Team ~= nil and targetPlr.Team ~= nil and localPlr.Team == targetPlr.Team then
        return true
    end
    if localPlr.TeamColor ~= nil and targetPlr.TeamColor ~= nil and localPlr.TeamColor == targetPlr.TeamColor then
        return true
    end
    return false
end

local function formatBounty(val)
    local num = tonumber(val)
    if not num then
        return "?"
    end
    if num >= 1000000 then
        return string.format("%.1fM", num / 1000000)
    elseif num >= 1000 then
        return string.format("%.0fK", num / 1000)
    end
    return tostring(math.floor(num))
end

local function readPlayerBounty(plr)
    local ls = plr:FindFirstChild("leaderstats")
    if ls then
        local stat = ls:FindFirstChild("Bounty/Honor")
            or ls:FindFirstChild("Bounty")
            or ls:FindFirstChild("Honor")
        if stat and stat:IsA("ValueBase") then
            return formatBounty(stat.Value)
        end
    end
    local attr = plr:GetAttribute("Bounty") or plr:GetAttribute("Honor")
    if attr ~= nil then
        return formatBounty(attr)
    end
    return "?"
end

local function readPlayerLevel(plr)
    local data = plr:FindFirstChild("Data")
    if data then
        local lvl = data:FindFirstChild("Level")
        if lvl and lvl:IsA("ValueBase") and tonumber(lvl.Value) then
            return tostring(math.floor(tonumber(lvl.Value)))
        end
    end
    local ls = plr:FindFirstChild("leaderstats")
    if ls then
        local lvl = ls:FindFirstChild("Level")
        if lvl and lvl:IsA("ValueBase") and tonumber(lvl.Value) then
            return tostring(math.floor(tonumber(lvl.Value)))
        end
    end
    local attr = plr:GetAttribute("Level")
    if tonumber(attr) then
        return tostring(math.floor(tonumber(attr)))
    end
    return "?"
end

local function readKenStatus(plr, char)
    local kenOn = (plr:GetAttribute("KenActive") == true)
        or (char and char:GetAttribute("KenActive") == true)
        or (plr:GetAttribute("ObservationActive") == true)
        or (char and char:GetAttribute("ObservationActive") == true)
        or (char and char:FindFirstChild("Ken") ~= nil)

    local dodges = plr:GetAttribute("KenDodgesLeft")
        or (char and char:GetAttribute("KenDodgesLeft"))
        or plr:GetAttribute("DodgesLeft")
        or (char and char:GetAttribute("DodgesLeft"))

    local maxDodges = tonumber(
        plr:GetAttribute("KenMaxDodges")
        or (char and char:GetAttribute("KenMaxDodges"))
    ) or 9

    local kenText = kenOn and "KEN ON" or "KEN OFF"
    if dodges ~= nil and tonumber(dodges) ~= nil then
        return kenOn, string.format("%s • %d/%d", kenText, math.max(0, math.floor(tonumber(dodges))), maxDodges)
    end
    return kenOn, string.format("%s • ?/%d", kenText, maxDodges)
end

function EnemyESP.Build(tab, ctx)
    local Core = ctx.Core
    local Components = ctx.Components
    local localPlr = Players.LocalPlayer

    local cfg = {}
    for k, v in pairs(DEFAULT_CFG) do
        cfg[k] = v
    end
    local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
    if okLoad and type(saved) == "table" and tonumber(saved.ConfigVersion) == DEFAULT_CFG.ConfigVersion then
        for k, v in pairs(saved) do
            if cfg[k] ~= nil and type(v) == type(cfg[k]) then
                cfg[k] = v
            end
        end
    end

    local function saveCfg()
        cfg.ConfigVersion = DEFAULT_CFG.ConfigVersion
        Core.SafeWriteJson(CONFIG_PATH, cfg)
    end

    local isMobileClient = Core.IsMobileClient()
    local hasDrawing = (not isMobileClient) and ((type(Drawing) == "table" or type(Drawing) == "userdata") and type(Drawing.new) == "function")
    local tracerGuiOverlay = nil
    local highlightPool = {}
    local tracked = {} -- [Player] = { Character, Root, Billboard, NameLabel, InfoLabel, Tracer }
    local activeCount = 0
    local uiDirty = true

    local function getOverlayParent()
        return Core.GetSafeGuiParent()
    end

    local function ensureTracerGui()
        if tracerGuiOverlay and tracerGuiOverlay.Parent then
            return tracerGuiOverlay
        end
        local parent = getOverlayParent()
        if not parent then
            return nil
        end
        local gui = Instance.new("ScreenGui")
        gui.Name = Core.RandomTagName()
        gui.IgnoreGuiInset = true
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 9
        gui.Parent = parent
        Core.TrackInstance(gui)
        tracerGuiOverlay = gui
        return gui
    end

    local function destroyTracer(tracer)
        if not tracer then
            return
        end
        if tracer.Kind == "Drawing" and tracer.Obj then
            pcall(function() tracer.Obj:Remove() end)
        elseif tracer.Kind == "Gui" and tracer.Obj then
            pcall(function() tracer.Obj:Destroy() end)
        end
    end

    local statusCard = Components.Paragraph(tab, Core, "TRẠNG THÁI ĐỊNH VỊ ĐỊCH (ESP)", "")

    local function refreshUI()
        local modeText = cfg.WholeMap and "Toàn Map" or string.format("%d studs", cfg.MaxDistance)
        Components.UpdateParagraph(
            statusCard,
            Core,
            string.format("TRẠNG THÁI ESP: %s (F4)", cfg.Enabled and "BẬT" or "TẮT"),
            string.format(
                "Đang theo dõi: %d đối thủ\nPhạm vi: %s  |  Highlight: %s  |  Tracer: %s",
                activeCount,
                modeText,
                cfg.ShowHighlight and "BẬT" or "TẮT",
                cfg.ShowTracer and "BẬT" or "TẮT"
            )
        )
    end

    local function destroyEntry(plr)
        local entry = tracked[plr]
        if not entry then
            return
        end
        tracked[plr] = nil
        if entry.Billboard then
            pcall(function() entry.Billboard:Destroy() end)
        end
        if entry.Tracer then
            destroyTracer(entry.Tracer)
        end
    end

    local function disableAllPooledHighlights()
        for i = 1, #highlightPool do
            local hl = highlightPool[i]
            if hl and hl.Parent then
                if hl.Enabled then hl.Enabled = false end
                if hl.Adornee ~= nil then hl.Adornee = nil end
            end
        end
    end

    local function clearAll()
        local list = {}
        for plr in pairs(tracked) do
            table.insert(list, plr)
        end
        for _, plr in ipairs(list) do
            destroyEntry(plr)
        end
        disableAllPooledHighlights()
        if activeCount ~= 0 then
            activeCount = 0
            uiDirty = true
        end
    end

    local function createBillboard(adornee)
        local safeParent = Core.GetSafeGuiParent()
        local bb = Instance.new("BillboardGui")
        bb.Name = Core.RandomTagName()
        bb.AlwaysOnTop = true
        bb.MaxDistance = math.huge
        bb.Size = UDim2.fromOffset(170, 40)
        bb.StudsOffset = Vector3.new(0, 3.2, 0)
        bb.Adornee = adornee
        bb.Parent = safeParent
        Core.TrackInstance(bb)

        local container = Instance.new("Frame")
        container.Name = "Container"
        container.Size = UDim2.fromScale(1, 1)
        container.BackgroundTransparency = 1
        container.BorderSizePixel = 0
        container.Parent = bb

        local nameLbl = Instance.new("TextLabel")
        nameLbl.Name = "NameLabel"
        nameLbl.Size = UDim2.new(1, 0, 0, 14)
        nameLbl.Position = UDim2.fromOffset(0, 0)
        nameLbl.BackgroundTransparency = 1
        nameLbl.Font = Enum.Font.GothamBold
        nameLbl.TextScaled = false
        nameLbl.TextSize = 11
        nameLbl.TextColor3 = Color3.fromRGB(245, 243, 255)
        nameLbl.TextStrokeTransparency = 0.15
        nameLbl.TextStrokeColor3 = Color3.new(0, 0, 0)
        nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
        nameLbl.Text = ""
        nameLbl.Parent = container

        local bountyLbl = Instance.new("TextLabel")
        bountyLbl.Name = "BountyLabel"
        bountyLbl.Size = UDim2.new(1, 0, 0, 12)
        bountyLbl.Position = UDim2.fromOffset(0, 14)
        bountyLbl.BackgroundTransparency = 1
        bountyLbl.Font = Enum.Font.GothamSemibold
        bountyLbl.TextScaled = false
        bountyLbl.TextSize = 10
        bountyLbl.TextColor3 = Color3.fromRGB(250, 204, 21)
        bountyLbl.TextStrokeTransparency = 0.15
        bountyLbl.TextStrokeColor3 = Color3.new(0, 0, 0)
        bountyLbl.TextTruncate = Enum.TextTruncate.AtEnd
        bountyLbl.Text = ""
        bountyLbl.Parent = container

        local kenLbl = Instance.new("TextLabel")
        kenLbl.Name = "KenLabel"
        kenLbl.Size = UDim2.new(1, 0, 0, 12)
        kenLbl.Position = UDim2.fromOffset(0, 26)
        kenLbl.BackgroundTransparency = 1
        kenLbl.Font = Enum.Font.GothamSemibold
        kenLbl.TextScaled = false
        kenLbl.TextSize = 10
        kenLbl.TextColor3 = Color3.fromRGB(0, 229, 255)
        kenLbl.TextStrokeTransparency = 0.15
        kenLbl.TextStrokeColor3 = Color3.new(0, 0, 0)
        kenLbl.TextTruncate = Enum.TextTruncate.AtEnd
        kenLbl.Text = ""
        kenLbl.Parent = container

        return bb, nameLbl, bountyLbl, kenLbl
    end

    local function createHighlight(char)
        local safeParent = Core.GetSafeGuiParent()
        if not safeParent then
            return nil
        end
        local okHl, hl = pcall(function()
            local h = Instance.new("Highlight")
            h.Name = Core.RandomTagName()
            h.Adornee = char
            h.FillColor = Color3.fromRGB(168, 85, 247)
            h.OutlineColor = Color3.fromRGB(0, 229, 255)
            h.FillTransparency = 0.72
            h.OutlineTransparency = 0.15
            h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            h.Parent = safeParent
            return h
        end)
        if okHl and hl then
            Core.TrackInstance(hl)
            return hl
        end
        return nil
    end

    local function createTracer()
        if hasDrawing then
            local ok, line = pcall(Drawing.new, "Line")
            if ok and line then
                line.Color = Color3.fromRGB(0, 229, 255)
                line.Thickness = 1.4
                line.Transparency = 0.8
                line.Visible = false
                return { Kind = "Drawing", Obj = line }
            end
        end
        local gui = ensureTracerGui()
        if gui then
            local lineFrame = Instance.new("Frame")
            lineFrame.Name = Core.RandomTagName()
            lineFrame.AnchorPoint = Vector2.new(0.5, 0.5)
            lineFrame.Position = UDim2.fromOffset(0, 0)
            lineFrame.Size = UDim2.fromOffset(1, 2)
            lineFrame.BorderSizePixel = 0
            lineFrame.BackgroundColor3 = Color3.fromRGB(0, 229, 255)
            lineFrame.BackgroundTransparency = 0.2
            lineFrame.Visible = false
            lineFrame.Parent = gui
            return { Kind = "Gui", Obj = lineFrame }
        end
        return nil
    end

    -- UI Controls
    local enableToggle = Components.Toggle(tab, Core, "Bật Định Vị Địch (ESP)", "Bật/tắt định vị người chơi đối địch trên bản đồ (phím tắt F4)", cfg.Enabled, function(v)
        cfg.Enabled = v
        if not v then
            clearAll()
        end
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Định Vị Toàn Map", "Hiển thị tất cả đối thủ trên toàn bản đồ, bỏ qua giới hạn khoảng cách", cfg.WholeMap, function(v)
        cfg.WholeMap = v
        saveCfg()
        uiDirty = true
    end)

    Components.Slider(tab, Core, "Khoảng Cách Định Vị (studs)", "Khoảng cách tối đa hiển thị ESP khi tắt Định Vị Toàn Map", 100, 5000, cfg.MaxDistance, 50, function(v)
        cfg.MaxDistance = v
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Bỏ Qua Đồng Đội", "Không hiển thị ESP đối với đồng đội / đồng minh", cfg.IgnoreTeammates, function(v)
        cfg.IgnoreTeammates = v
        saveCfg()
    end)

    Components.Toggle(tab, Core, "Hiện Khung Highlight", "Tô sáng viền và thân nhân vật đối thủ xuyên tường", cfg.ShowHighlight, function(v)
        cfg.ShowHighlight = v
        if not v then
            for _, entry in pairs(tracked) do
                if entry.Highlight then
                    pcall(function() entry.Highlight:Destroy() end)
                    entry.Highlight = nil
                end
            end
        end
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Hiện Đường Kẻ (Tracer)", "Vẽ đường kẻ từ màn hình tới vị trí đối thủ", cfg.ShowTracer, function(v)
        cfg.ShowTracer = v
        if not v then
            for _, entry in pairs(tracked) do
                if entry.Tracer then
                    destroyTracer(entry.Tracer)
                    entry.Tracer = nil
                end
            end
        end
        saveCfg()
        uiDirty = true
    end)

    -- Hotkey F4
    Core.Connect(UserInputService.InputBegan, function(input)
        if Core.State.Disposed or UserInputService:GetFocusedTextBox() then
            return
        end
        if input.KeyCode == Enum.KeyCode.F4 then
            cfg.Enabled = not cfg.Enabled
            if enableToggle and type(enableToggle.Set) == "function" then
                pcall(function() enableToggle:Set(cfg.Enabled) end)
            end
            if not cfg.Enabled then
                clearAll()
            end
            saveCfg()
            uiDirty = true
        end
    end)

    Core.Connect(Players.PlayerRemoving, function(plr)
        destroyEntry(plr)
    end)

    local lastScanAt = 0
    local lastUiAt = 0

    Core.Connect(RunService.Heartbeat, function()
        if Core.State.Disposed then
            return
        end

        local now = os.clock()
        if not cfg.Enabled then
            if next(tracked) ~= nil then
                clearAll()
            end
            if uiDirty and (now - lastUiAt) >= 0.25 then
                uiDirty = false
                lastUiAt = now
                refreshUI()
            end
            return
        end

        if (now - lastScanAt) >= 0.15 then
            lastScanAt = now

            local _, _, localRoot = isValidCharacter(localPlr.Character)
            local validPlayers = {}
            local count = 0

            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= localPlr then
                    local skipTeam = cfg.IgnoreTeammates and isTeammate(localPlr, plr)
                    if not skipTeam then
                        local char = plr.Character
                        local alive, _, root = isValidCharacter(char)
                        if alive and root then
                            local dist = localRoot and (localRoot.Position - root.Position).Magnitude or 0
                            local inRange = cfg.WholeMap or (not localRoot) or (dist <= cfg.MaxDistance)
                            if inRange then
                                validPlayers[plr] = true
                                count += 1

                                local entry = tracked[plr]
                                if entry and entry.Character ~= char then
                                    destroyEntry(plr)
                                    entry = nil
                                end

                                if not entry then
                                    local adornee = char:FindFirstChild("Head") or root
                                    if not adornee or not adornee:IsA("BasePart") then
                                        adornee = root
                                    end
                                    local bb, nameLbl, bountyLbl, kenLbl = createBillboard(adornee)
                                    entry = {
                                        Character = char,
                                        Root = root,
                                        Billboard = bb,
                                        NameLabel = nameLbl,
                                        BountyLabel = bountyLbl,
                                        KenLabel = kenLbl,
                                        Highlight = nil,
                                        Dist = dist,
                                        Tracer = cfg.ShowTracer and createTracer() or nil,
                                    }
                                    tracked[plr] = entry
                                end

                                entry.Dist = dist

                                if cfg.ShowTracer and not entry.Tracer then
                                    entry.Tracer = createTracer()
                                elseif not cfg.ShowTracer and entry.Tracer then
                                    destroyTracer(entry.Tracer)
                                    entry.Tracer = nil
                                end

                                local levelStr = readPlayerLevel(plr)
                                local bountyText = readPlayerBounty(plr)
                                local kenOn, kenText = readKenStatus(plr, char)

                                local nameTxt = string.format("%s - %dm - Lv %s", plr.Name, math.floor(dist), levelStr)
                                if entry.LastName ~= nameTxt then
                                    entry.LastName = nameTxt
                                    entry.NameLabel.Text = nameTxt
                                end
                                if entry.LastBounty ~= bountyText then
                                    entry.LastBounty = bountyText
                                    entry.BountyLabel.Text = bountyText
                                end
                                if entry.LastKen ~= kenText then
                                    entry.LastKen = kenText
                                    entry.KenLabel.Text = kenText
                                end
                                local kenFlag = kenOn and true or false
                                if entry.LastKenOn ~= kenFlag then
                                    entry.LastKenOn = kenFlag
                                    entry.KenLabel.TextColor3 = kenFlag
                                        and Color3.fromRGB(250, 204, 21)
                                        or Color3.fromRGB(0, 229, 255)
                                end
                            end
                        end
                    end
                end
            end

            -- Giới hạn Highlight cho 6 người gần nhất (dùng pool 6 Highlight, không Instance.new/Destroy liên tục)
            if cfg.ShowHighlight then
                local ranked = {}
                for plr in pairs(tracked) do
                    if validPlayers[plr] then
                        ranked[#ranked + 1] = plr
                    end
                end
                table.sort(ranked, function(a, b)
                    return (tracked[a].Dist or math.huge) < (tracked[b].Dist or math.huge)
                end)
                local usedSlots = math.min(#ranked, MAX_HIGHLIGHTS)
                for i = 1, usedSlots do
                    local entry = tracked[ranked[i]]
                    local hl = highlightPool[i]
                    if not hl or not hl.Parent then
                        hl = createHighlight(entry.Character)
                        highlightPool[i] = hl
                    end
                    if hl then
                        if hl.Adornee ~= entry.Character then
                            hl.Adornee = entry.Character
                        end
                        if not hl.Enabled then
                            hl.Enabled = true
                        end
                    end
                end
                for i = usedSlots + 1, #highlightPool do
                    local hl = highlightPool[i]
                    if hl and hl.Parent then
                        if hl.Enabled then hl.Enabled = false end
                        if hl.Adornee ~= nil then hl.Adornee = nil end
                    end
                end
            else
                disableAllPooledHighlights()
            end

            local toRemove = {}
            for plr in pairs(tracked) do
                if not validPlayers[plr] then
                    table.insert(toRemove, plr)
                end
            end
            for _, plr in ipairs(toRemove) do
                destroyEntry(plr)
            end

            if count ~= activeCount then
                activeCount = count
                uiDirty = true
            end
        end

        if uiDirty and (now - lastUiAt) >= 0.25 then
            uiDirty = false
            lastUiAt = now
            refreshUI()
        end
    end)

    Core.Connect(RunService.RenderStepped, function()
        if Core.State.Disposed or not cfg.Enabled or not cfg.ShowTracer then
            return
        end
        local cam = Workspace.CurrentCamera
        if not cam then
            return
        end
        local vpSize = cam.ViewportSize
        local fromPos = Vector2.new(vpSize.X * 0.5, vpSize.Y * 0.92)

        for _, entry in pairs(tracked) do
            local tracer = entry.Tracer
            local root = entry.Root
            if tracer and tracer.Obj and root and root.Parent then
                local vp, onScreen = cam:WorldToViewportPoint(root.Position)
                if onScreen and vp.Z > 0 then
                    local toPos = Vector2.new(vp.X, vp.Y)
                    if tracer.Kind == "Drawing" then
                        tracer.Obj.From = fromPos
                        tracer.Obj.To = toPos
                        tracer.Obj.Visible = true
                    elseif tracer.Kind == "Gui" then
                        local delta = toPos - fromPos
                        local mid = (fromPos + toPos) * 0.5
                        tracer.Obj.Position = UDim2.fromOffset(mid.X, mid.Y)
                        tracer.Obj.Size = UDim2.fromOffset(math.max(1, delta.Magnitude), 2)
                        tracer.Obj.Rotation = math.deg(math.atan2(delta.Y, delta.X))
                        tracer.Obj.Visible = true
                    end
                else
                    if tracer.Kind == "Drawing" then
                        tracer.Obj.Visible = false
                    elseif tracer.Kind == "Gui" then
                        tracer.Obj.Visible = false
                    end
                end
            elseif tracer and tracer.Obj then
                if tracer.Kind == "Drawing" then
                    tracer.Obj.Visible = false
                elseif tracer.Kind == "Gui" then
                    tracer.Obj.Visible = false
                end
            end
        end
    end)

    Core.OnCleanup(function()
        clearAll()
        for i = 1, #highlightPool do
            local hl = highlightPool[i]
            if hl then
                pcall(function() hl:Destroy() end)
            end
        end
        table.clear(highlightPool)
        if tracerGuiOverlay then
            pcall(function() tracerGuiOverlay:Destroy() end)
            tracerGuiOverlay = nil
        end
    end)

    refreshUI()
    Core.SetModuleStatus("EnemyESP", true, "Đã tải v1 (ESP + Bounty + Ken)")
end

return EnemyESP

]=]

MODULES["FruitESP"] = [=[
--[[
    KENZI - FruitESP.lua
    Trách nhiệm: Định vị Trái Ác Quỷ (ESP Fruit) mặc định toàn bản đồ, hiển thị tên trái, khoảng cách và thông báo khi có trái.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FruitESP = {}

local CONFIG_PATH = "KenZi/fruit_esp_cfg.json"

local DEFAULT_CFG = {
    ConfigVersion = 2,
    Enabled = false,
    NotifyOnSpawn = true,
}

local function getFruitPart(obj)
    if not obj or not obj.Parent then
        return nil
    end
    local handle = obj:FindFirstChild("Handle")
    if handle and handle:IsA("BasePart") then
        return handle
    end
    if obj:IsA("Model") then
        if obj.PrimaryPart and obj.PrimaryPart:IsA("BasePart") then
            return obj.PrimaryPart
        end
        return obj:FindFirstChildWhichIsA("BasePart")
    end
    return obj:FindFirstChildWhichIsA("BasePart")
end

local function isPlayerOwnedObject(obj)
    local cur = obj and obj.Parent
    while cur and cur ~= Workspace do
        if cur:IsA("Backpack") or cur:IsA("Player") then
            return true
        end
        if cur:IsA("Model") and Players:GetPlayerFromCharacter(cur) then
            return true
        end
        cur = cur.Parent
    end
    return false
end

local function isSpawnedFruit(obj)
    if not obj or not obj.Parent then
        return false
    end
    if not (obj:IsA("Tool") or obj:IsA("Model")) then
        return false
    end
    if isPlayerOwnedObject(obj) then
        return false
    end

    local lowerName = string.lower(obj.Name or "")
    local looksLikeFruit = string.find(lowerName, "fruit", 1, true) ~= nil
        or obj:FindFirstChild("Fruit") ~= nil
        or obj:GetAttribute("OriginalName") ~= nil
        or obj:GetAttribute("FruitName") ~= nil

    if not looksLikeFruit then
        return false
    end

    return getFruitPart(obj) ~= nil
end

local function resolveFruitName(obj)
    local attr = obj:GetAttribute("OriginalName") or obj:GetAttribute("FruitName")
    if type(attr) == "string" and #attr > 0 then
        return attr
    end
    local nameVal = obj:FindFirstChild("FruitName") or obj:FindFirstChild("OriginalName")
    if nameVal and nameVal:IsA("StringValue") and #nameVal.Value > 0 then
        return nameVal.Value
    end
    local trimmed = (obj.Name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #trimmed == 0 or string.lower(trimmed) == "fruit" then
        return "Trái Ác Quỷ"
    end
    return trimmed
end

function FruitESP.Build(tabOrProxy, ctx)
    local Core = ctx.Core
    local Components = ctx.Components
    local Library = ctx.WindUI or ctx.Library
    local localPlr = Players.LocalPlayer

    local tab = (type(tabOrProxy) == "table" and tabOrProxy._container) or tabOrProxy

    local cfg = {}
    for k, v in pairs(DEFAULT_CFG) do
        cfg[k] = v
    end
    local okLoad, saved = Core.SafeReadJson(CONFIG_PATH, nil)
    if okLoad and type(saved) == "table" and tonumber(saved.ConfigVersion) == DEFAULT_CFG.ConfigVersion then
        for k, v in pairs(DEFAULT_CFG) do
            if saved[k] ~= nil and type(saved[k]) == type(v) then
                cfg[k] = saved[k]
            end
        end
    end

    local function saveCfg()
        cfg.ConfigVersion = DEFAULT_CFG.ConfigVersion
        Core.SafeWriteJson(CONFIG_PATH, cfg)
    end

    local tracked = {}
    local notifiedFruits = {}
    local activeCount = 0
    local uiDirty = true
    local lastScanAt = 0
    local lastUiAt = 0

    Components.Section(tab, Core, "Định Vị Trái Ác Quỷ (ESP Fruit)")
    local statusCard = Components.Paragraph(tab, Core, "TRẠNG THÁI ESP FRUIT", "")

    local function refreshUI()
        Components.UpdateParagraph(
            statusCard,
            Core,
            string.format("ESP FRUIT: %s", cfg.Enabled and "BẬT" or "TẮT"),
            string.format("Đang phát hiện: %d trái  |  Phạm vi: Toàn Bản Đồ", activeCount)
        )
    end

    local function destroyEntry(fruitObj)
        local entry = tracked[fruitObj]
        if not entry then
            return
        end
        tracked[fruitObj] = nil
        if entry.Billboard then
            pcall(function() entry.Billboard:Destroy() end)
        end
    end

    local function clearAll()
        local list = {}
        for obj in pairs(tracked) do
            table.insert(list, obj)
        end
        for _, obj in ipairs(list) do
            destroyEntry(obj)
        end
        if activeCount ~= 0 then
            activeCount = 0
            uiDirty = true
        end
    end

    local function createBillboard(adornee)
        local safeParent = Core.GetSafeGuiParent()
        local bb = Instance.new("BillboardGui")
        bb.Name = Core.RandomTagName()
        bb.AlwaysOnTop = true
        bb.MaxDistance = math.huge
        bb.Size = UDim2.fromOffset(190, 34)
        bb.StudsOffset = Vector3.new(0, 2.5, 0)
        bb.Adornee = adornee
        bb.Parent = safeParent
        Core.TrackInstance(bb)

        local titleLbl = Instance.new("TextLabel")
        titleLbl.Name = "FruitTitle"
        titleLbl.Size = UDim2.new(1, 0, 0, 16)
        titleLbl.Position = UDim2.fromOffset(0, 0)
        titleLbl.BackgroundTransparency = 1
        titleLbl.Font = Enum.Font.GothamBold
        titleLbl.TextSize = 12
        titleLbl.TextColor3 = Color3.fromRGB(251, 191, 36)
        titleLbl.TextStrokeTransparency = 0.15
        titleLbl.TextStrokeColor3 = Color3.new(0, 0, 0)
        titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
        titleLbl.Text = ""
        titleLbl.Parent = bb

        local distLbl = Instance.new("TextLabel")
        distLbl.Name = "FruitDist"
        distLbl.Size = UDim2.new(1, 0, 0, 14)
        distLbl.Position = UDim2.fromOffset(0, 16)
        distLbl.BackgroundTransparency = 1
        distLbl.Font = Enum.Font.GothamSemibold
        distLbl.TextSize = 10.5
        distLbl.TextColor3 = Color3.fromRGB(196, 181, 253)
        distLbl.TextStrokeTransparency = 0.15
        distLbl.TextStrokeColor3 = Color3.new(0, 0, 0)
        distLbl.Text = ""
        distLbl.Parent = bb

        return bb, titleLbl, distLbl
    end

    Components.Toggle(tab, Core, "Bật ESP Trái Ác Quỷ", "Tự động định vị tất cả trái ác quỷ trên toàn bản đồ", cfg.Enabled, function(v)
        cfg.Enabled = v
        if not v then
            clearAll()
        end
        saveCfg()
        uiDirty = true
    end)

    Components.Toggle(tab, Core, "Thông Báo Khi Có Trái", "Gửi thông báo ngay khi phát hiện trái ác quỷ trên bản đồ", cfg.NotifyOnSpawn, function(v)
        cfg.NotifyOnSpawn = v
        saveCfg()
    end)

    local knownFruits = {}
    local watchedContainers = {}

    local function watchFruitContainer(container)
        if not container or watchedContainers[container] then
            return
        end
        watchedContainers[container] = true
        for _, child in ipairs(container:GetChildren()) do
            if isSpawnedFruit(child) then
                knownFruits[child] = true
            end
        end
        Core.Connect(container.ChildAdded, function(child)
            if isSpawnedFruit(child) then
                knownFruits[child] = true
            end
        end)
        Core.Connect(container.ChildRemoved, function(child)
            knownFruits[child] = nil
        end)
    end

    watchFruitContainer(Workspace)
    local initFruitsFolder = Workspace:FindFirstChild("Fruits")
    if initFruitsFolder then
        watchFruitContainer(initFruitsFolder)
    end
    Core.Connect(Workspace.ChildAdded, function(child)
        if child.Name == "Fruits" then
            watchFruitContainer(child)
        end
    end)

    Core.Connect(RunService.Heartbeat, function()
        if Core.State.Disposed then
            return
        end
        local now = os.clock()
        if not cfg.Enabled then
            if uiDirty and (now - lastUiAt) >= 0.25 then
                uiDirty = false
                lastUiAt = now
                refreshUI()
            end
            return
        end

        if (now - lastScanAt) >= 0.35 then
            lastScanAt = now
            local char = localPlr and localPlr.Character
            local lRoot = char and char:FindFirstChild("HumanoidRootPart")
            local cam = Workspace.CurrentCamera
            local refPos = (lRoot and lRoot:IsA("BasePart") and lRoot.Position)
                or (cam and cam.CFrame.Position)
                or Vector3.zero

            local validFruits = {}
            local staleFruits = {}
            local count = 0

            for fruitObj in pairs(knownFruits) do
                if not fruitObj.Parent or not isSpawnedFruit(fruitObj) then
                    table.insert(staleFruits, fruitObj)
                else
                    local part = getFruitPart(fruitObj)
                    if part then
                        local dist = (refPos - part.Position).Magnitude
                        validFruits[fruitObj] = true
                        count += 1
                        local fName = resolveFruitName(fruitObj)

                        if cfg.NotifyOnSpawn and not notifiedFruits[fruitObj] then
                            notifiedFruits[fruitObj] = true
                            Components.Notify(
                                Library,
                                Core,
                                "ESP Fruit",
                                string.format("Phát hiện %s cách %dm!", fName, math.floor(dist)),
                                4
                            )
                        end

                        local entry = tracked[fruitObj]
                        if not entry or entry.Part ~= part or not entry.Billboard or not entry.Billboard.Parent then
                            destroyEntry(fruitObj)
                            local bb, titleLbl, distLbl = createBillboard(part)
                            entry = {
                                Part = part,
                                Billboard = bb,
                                TitleLabel = titleLbl,
                                DistLabel = distLbl,
                                LastTitle = nil,
                                LastDist = nil,
                            }
                            tracked[fruitObj] = entry
                        end

                        local nextTitle = "[FRUIT] " .. fName
                        if entry.LastTitle ~= nextTitle then
                            entry.LastTitle = nextTitle
                            entry.TitleLabel.Text = nextTitle
                        end
                        local nextDist = string.format("%dm", math.floor(dist))
                        if entry.LastDist ~= nextDist then
                            entry.LastDist = nextDist
                            entry.DistLabel.Text = nextDist
                        end
                    end
                end
            end

            for _, stale in ipairs(staleFruits) do
                knownFruits[stale] = nil
            end

            local toRemove = {}
            for obj in pairs(tracked) do
                if not validFruits[obj] then
                    table.insert(toRemove, obj)
                end
            end
            for _, obj in ipairs(toRemove) do
                destroyEntry(obj)
            end

            for obj in pairs(notifiedFruits) do
                if not obj.Parent then
                    notifiedFruits[obj] = nil
                end
            end

            if count ~= activeCount then
                activeCount = count
                uiDirty = true
            end
        end

        if uiDirty and (now - lastUiAt) >= 0.25 then
            uiDirty = false
            lastUiAt = now
            refreshUI()
        end
    end)

    Core.OnCleanup(function()
        clearAll()
        table.clear(notifiedFruits)
        table.clear(knownFruits)
        table.clear(watchedContainers)
    end)

    refreshUI()
    Core.SetModuleStatus("FruitESP", true, "Đã tải v2 (ESP Fruit Toàn Map)")
end

return FruitESP

]=]

MODULES["Main"] = [=[
--[[
    KENZI AUTO COMBO - Main.lua (Fluent UI Edition - PC & Mobile Optimized)
    Nạp đầy đủ toàn bộ module của Marci-PvP / KenZi trên giao diện Fluent UI (không phụ thuộc GitHub).
]]

local BASE_FOLDER = "KenZi_Fluent"

if type(getgenv) == "function" then
	local prevCtx = getgenv().__KENZI_HUB_CTX
	if type(prevCtx) == "table" and prevCtx.Core and type(prevCtx.Core.Cleanup) == "function" then
		pcall(prevCtx.Core.Cleanup, false)
	end
end

local function loadModule(name)
	local bundledLoader = type(getgenv) == "function" and getgenv().__KENZI_FLUENT_LOAD_MODULE
	if type(bundledLoader) == "function" then
		local okB, resB = pcall(bundledLoader, name)
		if okB and resB ~= nil then
			return resB
		elseif not okB then
			warn("[KenZi-Fluent] Module error (" .. tostring(name) .. "): " .. tostring(resB))
		end
	end
	local path = string.format("%s/%s.lua", BASE_FOLDER, name)
	if type(isfile) == "function" and type(readfile) == "function" and isfile(path) then
		local src = readfile(path)
		local chunk, compileErr = loadstring(src, "@" .. path)
		if not chunk then
			error(string.format("Compile error in %s: %s", path, tostring(compileErr)))
		end
		return chunk()
	end
	error("Module file not found in workspace: " .. path)
end

local Core = loadModule("Core")
Core.State.Disposed = false
Core.State.StartTime = os.clock()
Core.SetModuleStatus("Core", true, "Loaded")

local beforeSnap = Core.SnapshotGuiRoot()

local FluentUI = loadModule("FluentUI")
Core.SetModuleStatus("FluentUI", true, "Loaded")
Core.State.WindUI = FluentUI
Core.State.Library = FluentUI

local ctx = {
	Core = Core,
	Components = nil,
	ComboShare = nil,
	WindUI = FluentUI,
	Library = FluentUI,
	Window = nil,
}

if type(getgenv) == "function" then
	getgenv().__KENZI_HUB_CTX = ctx
end

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

local function safeLoad(modName)
	local ok, res = Core.SafeCall("LoadModule:" .. modName, loadModule, modName)
	if ok and res ~= nil then
		Core.SetModuleStatus(modName, true, "Loaded")
		return res
	end
	Core.SetModuleStatus(modName, false, tostring(res or "Load error"))
	return nil
end

local Components = safeLoad("Components")
ctx.Components = Components
if not Components then
	Core.LogError("Main", "Không thể nạp Components adapter.")
	return
end

local ComboShare = safeLoad("ComboShare")
ctx.ComboShare = ComboShare
local Shop = safeLoad("Shop")
local AutoCombo = safeLoad("AutoCombo")
local Aimbot = safeLoad("Aimbot")
local TargetLock = safeLoad("TargetLock")
local CooldownHUD = safeLoad("CooldownHUD")
local CustomComboBuilder = safeLoad("CustomComboBuilder")
local AutoMovement = safeLoad("AutoMovement")
local Teleport = safeLoad("Teleport")
local EnemyESP = safeLoad("EnemyESP")
local FruitESP = safeLoad("FruitESP")

Core.SafeCall("Core.LoadConfig", Core.LoadConfig)

local isMobile = (type(Core.IsMobileClient) == "function") and Core.IsMobileClient() or false
Core.State.Platform = isMobile and "Mobile" or "PC"

local Window = FluentUI:CreateWindow({
	Title = "KENZI HUB",
	Subtitle = "Auto Combo • Macro-PvP • Blox Fruits (" .. Core.State.Platform .. ")",
	Platform = Core.State.Platform,
	ToggleKey = Enum.KeyCode.RightShift,
	OnUnload = function()
		Core.Cleanup(false)
	end,
	OnMobileCombo = function()
		local genv = type(getgenv) == "function" and getgenv() or nil
		if genv and type(genv.__KENZI_TRIGGER_COMBO) == "function" then
			Core.SafeCall("MobileCombo", genv.__KENZI_TRIGGER_COMBO)
		else
			Components.Notify(FluentUI, Core, "KENZI HUB", "Vào tab Macro Combo để kiểm tra phím kích hoạt!", 3)
		end
	end,
})

Core.State.Window = Window
ctx.Window = Window

Core.OnCleanup(function()
	pcall(function()
		if Window and type(Window.Destroy) == "function" then
			Window:Destroy()
		end
	end)
end)

if Window.ScreenGui then
	Core.TrackInstance(Window.ScreenGui)
end
Core.CaptureNewGuiInstances(beforeSnap)

-- Tab 1: Thông Tin (Info)
local infoTab = Window:AddTab("Thông Tin", "rbxassetid://10723415903")
Components.Section(infoTab, Core, "Trạng Thái Tài Khoản")
local playerName = (LocalPlayer and (LocalPlayer.DisplayName or LocalPlayer.Name)) or "Người chơi"
local infoPara = Components.Paragraph(infoTab, Core, "KENZI HUB • Auto Combo • Fluent UI", "Người chơi: " .. playerName .. " | Nền tảng: " .. Core.State.Platform)

local function readBounty()
	if not LocalPlayer then
		return "0"
	end
	local ok, val = pcall(function()
		local ls = LocalPlayer:FindFirstChild("leaderstats")
		if ls then
			local stat = ls:FindFirstChild("Bounty/Honor") or ls:FindFirstChild("Bounty") or ls:FindFirstChild("Honor")
			if stat then
				local n = tonumber(stat.Value)
				if n and n >= 1000000 then
					return string.format("%.2fM", n / 1000000)
				elseif n and n >= 1000 then
					return string.format("%.1fK", n / 1000)
				end
				return tostring(stat.Value)
			end
		end
		return "0"
	end)
	return ok and val or "0"
end

local lastBounty = nil
Core.SpawnTask(function()
	while not Core.State.Disposed and not Window.Destroyed do
		local bounty = readBounty()
		if bounty ~= lastBounty then
			lastBounty = bounty
			Components.UpdateParagraph(
				infoPara,
				Core,
				"KENZI AUTO COMBO • Fluent UI",
				string.format("Người chơi: %s | Bounty: %s | Nền tảng: %s", playerName, bounty, Core.State.Platform)
			)
		end
		task.wait(3)
	end
end)

Components.Section(infoTab, Core, "Đổi Phe Nhanh")
local function switchTeamFast(targetTeam, targetLabel)
	if LocalPlayer and LocalPlayer.Team and LocalPlayer.Team.Name == targetTeam then
		Components.Notify(FluentUI, Core, "Đổi Phe", "Bạn đang ở phe " .. targetLabel .. " rồi!", 2.5)
		return
	end
	task.spawn(function()
		local rs = game:GetService("ReplicatedStorage")
		local remotes = rs:FindFirstChild("Remotes")
		local commF = remotes and remotes:FindFirstChild("CommF_")
		if not (commF and commF:IsA("RemoteFunction")) then
			Components.Notify(FluentUI, Core, "Đổi Phe", "Không tìm thấy Remote đổi phe (CommF_)!", 3)
			return
		end
		local ok = pcall(function()
			commF:InvokeServer("SetTeam", targetTeam)
		end)
		task.wait(0.25)
		if ok and LocalPlayer and LocalPlayer.Team and LocalPlayer.Team.Name == targetTeam then
			Components.Notify(FluentUI, Core, "Đổi Phe", "Đã đổi sang phe " .. targetLabel .. "!", 2.5)
		else
			Components.Notify(FluentUI, Core, "Đổi Phe", "Chưa đổi được (đang trong combat hoặc chờ hồi đổi phe)!", 3)
		end
	end)
end

Components.Button(infoTab, Core, "Đổi Sang Hải Quân (Marines)", "Chuyển phe Hải Quân nhanh không cần lại NPC", function()
	switchTeamFast("Marines", "Hải Quân")
end)

Components.Button(infoTab, Core, "Đổi Sang Hải Tặc (Pirates)", "Chuyển phe Hải Tặc nhanh không cần lại NPC", function()
	switchTeamFast("Pirates", "Hải Tặc")
end)

Components.Section(infoTab, Core, "Cộng Đồng & Hỗ Trợ")
local DISCORD_INVITE = "https://discord.gg/fuY8UmuTV"
Components.Button(infoTab, Core, "Copy Link Discord", DISCORD_INVITE, function()
	local copied = false
	if ComboShare and type(ComboShare.TryCopyClipboard) == "function" then
		copied = ComboShare.TryCopyClipboard(DISCORD_INVITE)
	else
		local copyFn = (type(setclipboard) == "function" and setclipboard)
			or (type(toclipboard) == "function" and toclipboard)
		if copyFn then
			copied = pcall(copyFn, DISCORD_INVITE) == true
		end
	end
	Components.Notify(FluentUI, Core, "Discord", copied and "Đã copy link Discord!" or ("Link: " .. DISCORD_INVITE), 3)
end)

-- Tab Shop nằm ngay dưới Thông Tin
local shopTab = Window:AddTab("Shop", "rbxassetid://10734950309")
if Shop and type(Shop.Build) == "function" then
	Core.SafeCall("BuildTab:Shop", Shop.Build, shopTab, ctx)
end
task.wait()

-- 6 Tab chức năng chính của Marci-PvP / KenZi
local combatTab = Window:AddTab("Macro Combo", "rbxassetid://10734975692")
if AutoCombo and type(AutoCombo.Build) == "function" then
	Core.SafeCall("BuildTab:Macro Combo", AutoCombo.Build, combatTab, ctx)
end
task.wait()

local customComboTab = Window:AddTab("Tạo Combo Riêng", "rbxassetid://10723434711")
if CustomComboBuilder and type(CustomComboBuilder.Build) == "function" then
	Core.SafeCall("BuildTab:Custom Combo", CustomComboBuilder.Build, customComboTab, ctx)
end
task.wait()

local aimbotTab = Window:AddTab("Tự Ngắm", "rbxassetid://10734966248")
if Aimbot and type(Aimbot.Build) == "function" then
	Core.SafeCall("BuildTab:Aimbot", Aimbot.Build, aimbotTab, ctx)
end
task.wait()

local targetLockTab = Window:AddTab("Khóa Mục Tiêu", "rbxassetid://10723396107")
if TargetLock and type(TargetLock.Build) == "function" then
	Core.SafeCall("BuildTab:TargetLock", TargetLock.Build, targetLockTab, ctx)
end
task.wait()

local cooldownTab = Window:AddTab("Thanh Hồi Chiêu", "rbxassetid://10734984606")
if CooldownHUD and type(CooldownHUD.Build) == "function" then
	Core.SafeCall("BuildTab:Cooldown HUD", CooldownHUD.Build, cooldownTab, ctx)
end
task.wait()

local moveTab = Window:AddTab("Di Chuyển", "rbxassetid://10734898355")
if AutoMovement and type(AutoMovement.Build) == "function" then
	Core.SafeCall("BuildTab:Auto Movement", AutoMovement.Build, moveTab, ctx)
end
task.wait()

local teleportTab = Window:AddTab("Dịch Chuyển", "rbxassetid://10723346959")
if Teleport and type(Teleport.Build) == "function" then
	Core.SafeCall("BuildTab:Teleport", Teleport.Build, teleportTab, ctx)
end
task.wait()

local espTab = Window:AddTab("Định Vị (ESP)", "rbxassetid://10723346959")
if EnemyESP and type(EnemyESP.Build) == "function" then
	Core.SafeCall("BuildTab:Enemy ESP", EnemyESP.Build, espTab, ctx)
end
if FruitESP and type(FruitESP.Build) == "function" then
	Core.SafeCall("BuildTab:Fruit ESP", FruitESP.Build, espTab, ctx)
end
task.wait()

-- Tab Cài Đặt (Settings + Fix Lag + Anti-Ban + System)
local settingsTab = Window:AddTab("Cài Đặt", "rbxassetid://10734950309")
Components.Section(settingsTab, Core, "Điều Khiển Menu")
Components.Keybind(settingsTab, Core, "Phím Ẩn/Hiện Phụ", "Phím phụ để ẩn hoặc hiện giao diện", "Insert", function()
	Window:Toggle()
end)
Components.Button(settingsTab, Core, "Ẩn / Hiện Menu (RightShift)", "Thu gọn hoặc mở lại giao diện Fluent UI", function()
	Window:Toggle()
end)

Components.Section(settingsTab, Core, "Tối Ưu FPS (Fix Lag)")
local function isCharacterPart(inst)
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character and inst:IsDescendantOf(p.Character) then
			return true
		end
	end
	return false
end

local function applyFixLag(enabled)
	pcall(function()
		Lighting.GlobalShadows = not enabled
		if enabled then
			Lighting.FogEnd = 9e9
		end
		for _, fx in ipairs(Lighting:GetChildren()) do
			if fx:IsA("PostEffect") then
				fx.Enabled = not enabled
			end
		end
	end)
	pcall(function()
		local terrain = Workspace:FindFirstChildOfClass("Terrain")
		if terrain and enabled then
			terrain.WaterWaveSize = 0
			terrain.WaterWaveSpeed = 0
			terrain.WaterReflectance = 0
			terrain.WaterTransparency = 0
		end
	end)
	if enabled then
		pcall(function()
			settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
		end)
		Core.SpawnTask(function()
			local count = 0
			for _, obj in ipairs(Workspace:GetDescendants()) do
				if Core.State.Disposed then
					break
				end
				if not isCharacterPart(obj) then
					if obj:IsA("BasePart") then
						obj.Material = Enum.Material.SmoothPlastic
						obj.CastShadow = false
					elseif obj:IsA("Decal") or obj:IsA("Texture") then
						obj.Transparency = 1
					end
				end
				count += 1
				if count % 250 == 0 then
					task.wait()
				end
			end
		end)
	end
end

local function stripEffectsIn(obj)
	if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Beam") or obj:IsA("Fire") or obj:IsA("Smoke") or obj:IsA("Sparkles") then
		obj.Enabled = false
	elseif obj:IsA("Explosion") then
		obj.Visible = false
	end
end

local effectsConn = nil
local function applyHideEffects(enabled)
	if effectsConn then
		pcall(function() effectsConn:Disconnect() end)
		effectsConn = nil
	end
	if not enabled then
		return
	end
	Core.SpawnTask(function()
		local count = 0
		for _, obj in ipairs(Workspace:GetDescendants()) do
			if Core.State.Disposed then
				break
			end
			stripEffectsIn(obj)
			count += 1
			if count % 300 == 0 then
				task.wait()
			end
		end
	end)
	effectsConn = Core.Connect(Workspace.DescendantAdded, function(obj)
		if Core.State.Config.HideSkillEffects then
			stripEffectsIn(obj)
		end
	end)
end

local initFixLag = Core.State.Config.FixLag == true
local initHideFx = Core.State.Config.HideSkillEffects == true
if initFixLag then
	applyFixLag(true)
end
if initHideFx then
	applyHideEffects(true)
end

Components.Toggle(settingsTab, Core, "Bật Fix Lag (Giảm Đồ Họa)", "Tắt bóng, ánh sáng và giảm chất liệu map để tăng FPS", initFixLag, function(v)
	Core.State.Config.FixLag = v
	Core.SaveConfig()
	applyFixLag(v)
	Components.Notify(FluentUI, Core, "Fix Lag", v and "Đã bật Fix Lag tối ưu FPS!" or "Đã tắt Fix Lag.", 3)
end)

Components.Toggle(settingsTab, Core, "Ẩn Hiệu Ứng Chiêu Thức", "Tắt Particle, Trail, Beam khi PvP để giữ FPS ổn định", initHideFx, function(v)
	Core.State.Config.HideSkillEffects = v
	Core.SaveConfig()
	applyHideEffects(v)
end)

Components.Section(settingsTab, Core, "Bảo Vệ & Hệ Thống")
Components.Toggle(settingsTab, Core, "Chế Độ An Toàn (Anti-Ban)", "Giới hạn tốc độ/hitbox và làm mượt thao tác", Core.IsSafeMode(), function(v)
	Core.State.Config.AntiBanSafeMode = v
	Core.SaveConfig()
end)

Components.Button(settingsTab, Core, "Tắt Hẳn Script (Dọn Dẹp)", "Dọn dẹp toàn bộ kết nối và đóng giao diện", function()
	Core.Cleanup(false)
end)

Window:SelectTab(combatTab)

Core.State.Initialized = true
Core.SetModuleStatus("Main", true, "FluentUI (" .. Core.State.Platform .. ")")

Components.Notify(
	FluentUI,
	Core,
	"KENZI HUB",
	isMobile
		and "Đã nạp Fluent UI Mobile! Dùng nút nổi MENU & COMBO bên trái màn hình."
		or "Đã nạp Fluent UI! F6: Macro Combo • F8: Tự Ngắm • RightShift: Ẩn/Hiện.",
	4
)

return ctx

]=]

local CACHE = {}
local function loadModule(name)
    if CACHE[name] ~= nil then return CACHE[name] end
    local src = MODULES[name]
    if not src then error("Missing module: " .. tostring(name)) end
    local fn, err = loadstring(src, "@" .. tostring(name))
    if not fn then error("Compile error in " .. tostring(name) .. ": " .. tostring(err)) end
    local res = fn()
    CACHE[name] = res
    return res
end
if type(getgenv) == "function" then
    getgenv().__KENZI_FLUENT_LOAD_MODULE = loadModule
end
return loadModule("Main")
