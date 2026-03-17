local _, AddonTable = ...;

ScriptLoader = LibStub("AceAddon-3.0"):NewAddon(AddonTable.AddonName, "AceConsole-3.0");
local AceConsole = LibStub("AceConsole-3.0");
local AceHook = LibStub("AceHook-3.0");

local defaults = {
  profile = {
    scripts = {},
  },
}

function ScriptLoader:OnInitialize()
  self.db = LibStub("AceDB-3.0"):New("ScriptLoaderDB", defaults, true);
  self.db.RegisterCallback(self, "OnProfileChanged", "OnScriptConfigChange");
  self.db.RegisterCallback(self, "OnProfileCopied", "OnScriptConfigChange");
  self.db.RegisterCallback(self, "OnProfileReset", "OnScriptConfigChange");
  self.sessionStore = {};
  self.executions = {};
  -- Root config page
  LibStub("AceConfig-3.0"):RegisterOptionsTable(AddonTable.AddonName, self:GetScriptOptions());
  self.optionsFrame, optionsName = LibStub("AceConfigDialog-3.0"):AddToBlizOptions(AddonTable.AddonName, AddonTable.AddonName);
  -- "Profiles" config page
  LibStub("AceConfig-3.0"):RegisterOptionsTable("ScriptLoader_Profiles", LibStub("AceDBOptions-3.0"):GetOptionsTable(self.db));
  local profileConfig = LibStub("AceConfigDialog-3.0"):AddToBlizOptions("ScriptLoader_Profiles", "Profiles", AddonTable.AddonName);

  self:RegisterChatCommand("sl", "ChatCommand")
  self:RegisterChatCommand("scriptloader", "ChatCommand")
  for _, id in ipairs(AddonTable.Utils.GetSortedScriptKeys(self.db.profile.scripts)) do
    if self.db.profile.scripts[id].enabled then
      ScriptLoader:RunScript(id);
    end
  end
end

function ScriptLoader:OnEnable()
  self:OnScriptConfigChange();
end

function ScriptLoader:OnDisable()
  for id, _ in pairs(self.executions) do
    ScriptLoader:CleanUpScript(id);
  end
  self:OnScriptConfigChange();
end

function ScriptLoader:ChatCommand()
  C_SettingsUtil.OpenSettingsPanel(self.optionsFrame.name)
end

function ScriptLoader:RunScript(scriptId)
  local script = self.db.profile.scripts[scriptId];
  -- prepend script name to aid identification in errors
  local func, err = loadstring("-- ScriptLoader script: "..script.name.."\n\n"..script.code);
  if not func then
    AceConsole:Print("Error: " .. err)
    self.executions[scriptId] = {
      status = AddonTable.Consts.ExecutionStatus.Error,
      error = err
    }
  else
    local handleContainer = EventUtil.CreateCallbackHandleContainer();
    local triggerSet = false;
    local triggerStates = {};
    local triggerReasons = nil;
    local hooks = {};
    script.data = script.data or {};
    self.sessionStore[scriptId] = self.sessionStore[scriptId] or {};
    AceHook:Embed(hooks);
    setfenv(func, setmetatable({
      -- Patched in globals that are lost in the sandbox --
      ColorMixin = ColorMixin,
      -- Triggers --
      Trigger = function(callback, expr, ...)
        if triggerSet then
          error("Only one Trigger call is allowed per script");
        end
        triggerSet = true;
        local triggerSetups = {...};
        triggerReasons = {};
        for i, setup in ipairs(triggerSetups) do
          triggerStates[i] = false;
          setup(function(reason)
            if not triggerStates[i] then
              triggerStates[i] = true;
              table.insert(triggerReasons, reason);
              if expr(triggerStates) then
                handleContainer:Unregister();
                callback();
                self:OnScriptConfigChange();
              end
            end
          end)
        end
      end,
      AnyOf = function(table)
        for _, v in ipairs(table) do
          if v then return true end
        end
        return false
      end,
      AllOf = function(table)
        for _, v in ipairs(table) do
          if not v then return false end
        end
        return true
      end,
      OnAddOnLoaded = function(addon)
        return function(onFire)
          local loaded, finished = C_AddOns.IsAddOnLoaded(addon);
          if finished then
            -- debounce to allow all triggers to register, otherwise the handleContainer can be cleared too soon
            C_Timer.After(0, function() onFire("Addon '"..addon.."' already loaded") end);
          else
            handleContainer:AddHandle(EventRegistry:RegisterFrameEventAndCallbackWithHandle("ADDON_LOADED", function(cbId, loadedAddon, ...)
              if loadedAddon == addon then
                onFire("Addon '"..addon.."' loaded");
              end
            end, handleContainer));
          end
        end
      end,
      OnEvent = function(event)
        return function(onFire)
          handleContainer:AddHandle(EventRegistry:RegisterFrameEventAndCallbackWithHandle(event, function()
            onFire("Event '"..event.."' fired");
          end, handleContainer));
        end
      end,
      RunOnEvent = function(event, callback)
        handleContainer:AddHandle(EventRegistry:RegisterFrameEventAndCallbackWithHandle(event, function(cbId, ...) callback(...) end, handleContainer));
      end,
      -- Hooks --
      PostHook = function(...) hooks:SecureHook(...) end,
      PostHookScript = function(...) hooks:SecureHookScript(...) end,
      -- Data --
      GetSessionStorage = function() return self.sessionStore[scriptId] end,
      SetSessionStorage = function(data)
        self.sessionStore[scriptId] = data;
      end,
      GetScriptData = function() return script.data end,
      SetScriptData = function(data)
        script.data = data;
      end
    }, { __index = _G }))
    local scriptSuccess, scriptResultOrError = pcall(func);
    if scriptSuccess then
      self.executions[scriptId] = {
        cleanUp = function()
          if type(scriptResultOrError) == "function" then
            local cleanupSuccess, cleanupResultOrError = pcall(scriptResultOrError);
            if not cleanupSuccess then
              AceConsole:Print("Error during clean up for "..script.name..": "..cleanupResultOrError)
            end
          end
          handleContainer:Unregister();
          hooks:UnhookAll();
        end,
        status = AddonTable.Consts.ExecutionStatus.Success,
        triggerReasons = triggerReasons,
      }
    else
      AceConsole:Print("Error: " .. scriptResultOrError)
      handleContainer:Unregister();
      hooks:UnhookAll();
      self.executions[scriptId] = {
        status = AddonTable.Consts.ExecutionStatus.Error,
        error = scriptResultOrError
      }
    end
  end
end

function ScriptLoader:CleanUpScript(scriptId)
  local execution = self.executions[scriptId];
  if execution == nil then
    return;
  end
  if execution.cleanUp ~= nil then
    execution.cleanUp();
  end
  self.executions[scriptId] = nil;
end
