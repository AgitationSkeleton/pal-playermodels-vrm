local Config = require("config")
local active = nil
local Renderer = require("renderer")
local function log(message)
    message = "[PalPlayerModels] " .. tostring(message)
    print(message .. "\n")
    local file = io.open(Config.LogPath, "a")
    if file then file:write(os.date("!%Y-%m-%dT%H:%M:%SZ"), " ", message, "\n"); file:close() end
end
Renderer.init(Config, log)
local function valid(object)
    if object == nil then return false end
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result == true
end
local function name(object)
    if not valid(object) then return "<invalid>" end
    local ok, result = pcall(function() return object:GetFullName() end)
    return ok and tostring(result) or "<unavailable>"
end
local function property(object, key)
    if not valid(object) then return nil end
    local ok, result = pcall(function() return object:GetPropertyValue(key) end)
    if ok then return result end
    return nil
end
local function mesh_asset(component)
    local ok, result = pcall(function() return component:GetSkeletalMeshAsset() end)
    if ok and valid(result) then return result end
    return property(component, "SkeletalMesh")
end
local function local_pawn()
    -- UEHelpers.GetPlayerController may return a remote player on a listen server.
    for _, controller in ipairs(FindAllOf("PlayerController") or {}) do
        local ok, local_only = pcall(function() return controller:IsLocalController() end)
        if valid(controller) and ok and local_only == true then
            local pawn = property(controller, "Pawn")
            if valid(pawn) then return pawn end
        end
    end
    return nil
end
local function snapshot()
    log("snapshot_begin")
    for _, player in ipairs(FindAllOf("PalPlayerCharacter") or {}) do
        if valid(player) then
            log("player=" .. name(player) .. " state=" .. name(property(player,"PlayerState")))
            local mesh = property(player,"Mesh")
            local asset = mesh_asset(mesh)
            log("component=" .. name(mesh) .. " asset=" .. name(asset) .. " skeleton=" .. name(property(asset,"Skeleton")))
        end
    end
    log("local_pawn=" .. name(local_pawn()))
    local pawn=local_pawn()
    local mesh=property(pawn,"Mesh")
    if valid(mesh) then
        local ok, message=pcall(function()
            local bones={}
            for i=0,math.min(mesh:GetNumBones(),512)-1 do bones[#bones+1]=mesh:GetBoneName(i):ToString() end
            log("bones="..table.concat(bones,","))
            local state=property(pawn,"PlayerState")
            log("local_player_id="..tostring(property(state,"PlayerId")))
        end)
        if not ok then log("bone_discovery_failed: "..tostring(message)) end
    end
    log("snapshot_end")
end
local function restore()
    if not active then log("No active mesh override"); return end
    local previous = active
    if not valid(previous.component) then active=nil;log("Override component expired");return end
    local original = LoadAsset(previous.original_path)
    if not valid(original) then error("Original mesh unavailable; override remains tracked") end
    previous.component:SetSkeletalMesh(original, true)
    active=nil;log("Original mesh restored")
end
local function apply()
    if not Config.AllowMeshSwap then log("Mesh smoke test disabled in config.lua");return end
    if type(Config.TargetMesh)~="string" or not Config.TargetMesh:match("^/Game/") then
        log("Configure a cooked /Game/ skeletal mesh path first");return
    end
    if active then log("Restore current override with Ctrl+F7 first");return end
    local pawn=local_pawn()
    if not valid(pawn) then log("No local pawn; no mesh changed");return end
    local component=property(pawn,"Mesh")
    if not valid(component) then log("No standard Mesh component; inspect F8 diagnostics");return end
    local original=mesh_asset(component)
    local target=LoadAsset(Config.TargetMesh)
    if not valid(original) or not valid(target) then log("Original or target unavailable");return end
    if not target:IsA("/Script/Engine.SkeletalMesh") then log("Target is not a skeletal mesh");return end
    local skeleton=property(original,"Skeleton")
    if not valid(skeleton) or name(skeleton)~=name(property(target,"Skeleton")) then
        log("Refused: different skeleton; runtime retargeting is not implemented");return
    end
    local path=name(original):match("^%S+ (.+)$")
    if not path then log("Cannot preserve original asset path");return end
    -- Track restoration before calling a reflected setter; pcall cannot catch native access violations.
    active={component=component,original_path=path}
    component:SetSkeletalMesh(target,true)
    log("Experimental local mesh override applied: " .. name(target))
end
local function guarded(callback)
    return function()
        local ok,error_message=pcall(callback)
        if not ok then log("operation_failed: " .. tostring(error_message)) end
    end
end
RegisterKeyBind(Key.F9,function() ExecuteInGameThread(guarded(Renderer.toggle)) end)
RegisterKeyBind(Key.F8,function() ExecuteInGameThread(guarded(snapshot)) end)
RegisterKeyBind(Key.F7,function() ExecuteInGameThread(guarded(apply)) end)
RegisterKeyBind(Key.F7,{ModifierKey.CONTROL},function() ExecuteInGameThread(guarded(restore)) end)
local ok, error_message=pcall(function()
    RegisterHook("/Script/Engine.PlayerController:ClientRestart",function()
        -- Do not attach a stale selection to a replacement pawn.
        if active then guarded(restore)() end
        guarded(snapshot)()
    end)
end)
if not ok then log("ClientRestart hook unavailable: " .. tostring(error_message)) end
ExecuteInGameThread(guarded(snapshot))
local last_command=""
local function runtime_tick()
    local file=io.open(Config.RuntimeRoot.."/command.txt","rb")
    if file then
        local text=file:read(256);file:close()
        if text and text~=last_command then
            last_command=text
            local action=text:match("^%S+%s+(%S+)")
            if action=="snapshot" then guarded(snapshot)()
            elseif action=="pause" then Renderer.paused=true;Renderer.clear_all()
            elseif action=="resume" then Renderer.paused=false;Renderer.failed={}
            elseif action=="reload" then
                local previous=Renderer;previous.clear_all()
                for _,module in ipairs({"renderer","model_reader","pose_math","rig_profile","config"}) do
                    package.loaded[module]=nil
                    -- UE4SS caches source loader functions separately from package.loaded.
                    if type(ue4ss_loaded_modules)=="table" then
                        for path in pairs(ue4ss_loaded_modules) do
                            if path:match("/"..module.."%.lua$") then ue4ss_loaded_modules[path]=nil end
                        end
                    end
                end
                local ok,new_renderer=pcall(require,"renderer")
                if ok then
                    local config_ok,new_config=pcall(require,"config");if config_ok then Config=new_config end
                    Renderer=new_renderer;Renderer.init(Config,log);log("renderer_reloaded")
                else Renderer=previous;Renderer.paused=true;package.loaded.renderer=previous;log("reload_failed: "..tostring(new_renderer)) end
            end
        end
    end
    Renderer.tick()
end
if Config.RuntimeEnabled then
    if Config.UpdateEveryFrame~=false then LoopInGameThreadAfterFrames(1,guarded(runtime_tick))
    else LoopInGameThreadWithDelay(Config.UpdateMs or 66,guarded(runtime_tick)) end
end
log("adapter_started; procedural renderer enabled; F9 toggle avatars; F8 snapshot; F7 optional compatible cooked mesh; Ctrl+F7 restore")
