local _, AddonTable = ...;
local ScriptLoader = LibStub("AceAddon-3.0"):GetAddon(AddonTable.AddonName);
local AceSerializer = LibStub:GetLibrary("AceSerializer-3.0");
local LibDeflate = LibStub:GetLibrary("LibDeflate")

local function GetStatusSummary(execution)
  if execution == nil then
    return "Status: Not yet run"
  end
  if execution.status == AddonTable.Consts.ExecutionStatus.Success then
    if execution.triggerReasons == nil then
      return "Status: Succeeded"
    elseif #execution.triggerReasons == 0 then
      return "Status: Succeeded (awaiting trigger)"
    else
      local summary = "Status: Succeeded\nTriggered by:\n";
      for i, reason in ipairs(execution.triggerReasons) do
        summary = summary .. "  • " .. reason .. "\n";
      end
      return summary;
    end
  elseif execution.status == AddonTable.Consts.ExecutionStatus.Error then
    return "Status: ERROR "..execution.error;
  end
end

function ScriptLoader:GetScriptOptions()
  local options = {
    type = "group",
    name = "Script Loader",
    childGroups = "dropdown",
    args = {
      add = {
        type = "execute",
        name = "Add new script",
        func = function()
          local newID = AddonTable.Utils.GetUUID();
          self.db.profile.scripts[newID] = {
            name = "New script",
            code = "",
            enabled = true,
          };
          self:OnScriptConfigChange();
        end,
      },
      import = {
        type = "execute",
        name = "Import script",
        func = function()
          local this = self;
          StaticPopupDialogs["SCRIPTLOADER_IMPORT_SCRIPT"] = {
            text = "Paste the script code here to import",
            button1 = OKAY,
            button2 = CANCEL,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
            hasEditBox = true,
            OnAccept = function (self)
              local success, importedScript = AceSerializer:Deserialize(LibDeflate:DecompressDeflate(LibDeflate:DecodeForPrint(self.EditBox:GetText())));
              local existingScriptId = false;
              for scriptId, script in pairs(this.db.profile.scripts) do
                if script.name == importedScript.name then
                  existingScriptId = scriptId;
                  break;
                end
              end
              local importAsNew = function()
                local newID = AddonTable.Utils.GetUUID();
                this.db.profile.scripts[newID] = {
                  id = AddonTable.Utils.GetUUID(),
                  name = importedScript.name.." (imported)",
                  code = importedScript.code,
                  enabled = true,
                };
                this:OnScriptConfigChange();
              end
              if existingScriptId then
                StaticPopupDialogs["SCRIPTLOADER_IMPORT_CONFLICT_CONFIRM"] = {
                  text = "A script with the name \""..importedScript.name.."\" already exists. What do you want to do?",
                  button1 = "Cancel import",
                  button2 = "Import as a new script",
                  button3 = "Update the existing script",
                  OnCancel = importAsNew, -- button 2 is "cancel"
                  OnAlt = function() -- button 3 is "alt"
                    this.db.profile.scripts[existingScriptId].code = importedScript.code;
                    this:OnScriptConfigChange();
                  end,
                };
                StaticPopup_Show("SCRIPTLOADER_IMPORT_CONFLICT_CONFIRM");
              else
                importAsNew();
              end
            end,
          };
          StaticPopup_Show("SCRIPTLOADER_IMPORT_SCRIPT");
        end,
      },
    }
  };
  for index, id in ipairs(AddonTable.Utils.GetSortedScriptKeys(self.db.profile.scripts)) do
    local script = self.db.profile.scripts[id];
    options.args["script_" .. id] = {
      type = "group",
      name = script.enabled and script.name or "|cFF808080"..script.name.."|r",
      -- name = scriptData.name..(script.enabled and "" or " - Disabled"),
      args = {
        name = {
          type = "input",
          name = "Script Name",
          get = function() return script.name end,
          set = function(info, value)
            script.name = value;
            self:OnScriptConfigChange();
          end,
          validate = function(info, value)
            if value == "" or value:match("^%s*$") then
              return "Script name cannot be empty";
            end
            return true
          end,
          order = 1,
        },
        enabled = {
          type = "toggle",
          name = "Enabled",
          get = function() return script.enabled end,
          set = function(info, value)
            script.enabled = value;
            self:OnScriptConfigChange();
          end,
          order = 2,
        },
        code = {
          type = "input",
          name = "Script Code",
          multiline = 10,
          width = "full",
          get = function() return script.code end,
          set = function(info, value)
            script.code = value;
          end,
          order = 4,
        },
        expand = {
          type = "execute",
          name = "Expand editor",
          desc = "Open a larger editor window",
          func = function()
            self:OpenLargeEditor(id);
          end,
          order = 4.5,
        },
        execution = {
          type = "group",
          name = "Execution",
          inline = true,
          args = {
            status = {
              type = "description",
              name = GetStatusSummary(self.executions[id]),
              order = 0
            },
            execute = {
              type = "execute",
              name = "Execute",
              func = function()
                self:RunScript(id)
                self:OnScriptConfigChange();
              end,
              disabled = function() return ScriptLoader:ScriptHasStatus(id, AddonTable.Consts.ExecutionStatus.Success) end,
              order = 1
            },
            cleanup = {
              type = "execute",
              name = "Clean up",
              func = function()
                self:CleanUpScript(id)
                self:OnScriptConfigChange();
              end,
              disabled = function() return not ScriptLoader:ScriptHasStatus(id, AddonTable.Consts.ExecutionStatus.Success) end,
              order = 2
            },
          },
          order = 5
        },
        debugging= {
          type = "group",
          name = "Debugging",
          inline = true,
          args = {
            resetStorage = {
              type = "execute",
              name = "Reset storage",
              func = function()
                script.data = {};
                self.sessionStore[id] = {};
              end,
              order = 1,
            },
          },
          order = 5.1
        },
        export = {
          type = "execute",
          name = "Export",
          func = function()
            local toExport = {
              name = script.name,
              code = script.code,
            };
            local exportString = LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(AceSerializer:Serialize(toExport)));
            StaticPopupDialogs["SCRIPTLOADER_EXPORT_SCRIPT"] = {
              text = "Copy the following and send to another user for them to import",
              button1 = OKAY,
              timeout = 0,
              whileDead = true,
              hideOnEscape = true,
              preferredIndex = 3,
              hasEditBox = true,
              OnShow = function (self)
                  self.EditBox:SetText(exportString);
              end,
            };
            StaticPopup_Show("SCRIPTLOADER_EXPORT_SCRIPT");
          end,
          order = 5.5,
        },
        delete = {
          type = "execute",
          name = "Delete",
          func = function()
            self:CleanUpScript(id);
            self.db.profile.scripts[id] = nil;
            self:OnScriptConfigChange();
          end,
          order = 6,
          confirm = true,
          confirmText = "Are you sure you want to delete this script?",
        },
      },
      order = index
    };
  end
  return options
end

function ScriptLoader:OnScriptConfigChange()
  LibStub("AceConfig-3.0"):RegisterOptionsTable(AddonTable.AddonName, self:GetScriptOptions());
  LibStub("AceConfigRegistry-3.0"):NotifyChange(AddonTable.AddonName);
end

function ScriptLoader:OpenLargeEditor(scriptId)
  local script = self.db.profile.scripts[scriptId];
  local AceGUI = LibStub("AceGUI-3.0");
  local frame = AceGUI:Create("Frame");
  frame:SetTitle("Edit Script: " .. script.name);
  frame:SetWidth(800);
  frame:SetHeight(600);
  frame:SetLayout("Fill");
  local editBox = AceGUI:Create("MultiLineEditBox");
  frame:SetCallback("OnClose", function(widget)
    local code = editBox:GetText();
    local hasChanges = script.code ~= code;
    if hasChanges then
      StaticPopupDialogs["SCRIPTLOADER_UNSAVED_CHANGES"] = {
        text = "You have unsaved changes. Save before closing?",
        button1 = "Save",
        button2 = "Discard",
        button3 = "Cancel",
        OnAccept = function()
          script.code = editBox:GetText();
          self:OnScriptConfigChange();
          AceGUI:Release(widget);
        end,
        OnCancel = function()
          AceGUI:Release(widget);
        end,
        OnAlt = function()
          frame:Show();
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
      };
      StaticPopup_Show("SCRIPTLOADER_UNSAVED_CHANGES");
    else
      AceGUI:Release(widget);
    end
  end);
  editBox:SetLabel("");
  editBox:SetFullWidth(true);
  editBox:SetFullHeight(true);
  editBox:SetText(script.code);
  editBox:SetCallback("OnEnterPressed", function(widget)
    script.code = widget:GetText();
    self:OnScriptConfigChange();
    frame:Hide();
  end);
  frame:AddChild(editBox);
end

function ScriptLoader:ScriptHasStatus(scriptId, desiredStatus)
  local status = self.executions[scriptId] and self.executions[scriptId].status;
  return status ~= nil and status == desiredStatus;
end
