local _, AddonTable = ...;

AddonTable.AddonName = "ScriptLoader";

AddonTable.Consts = {};
AddonTable.Utils = {};

AddonTable.Consts.ExecutionStatus = { Success = 1, Error = 2 };

AddonTable.Utils.GetUUID = function()
  local template ='xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'
  local result = string.gsub(template, '[xy]', function (c)
    local v = (c == 'x') and math.random(0, 0xf) or math.random(8, 0xb)
    return string.format('%x', v)
  end)
  return result;
end

AddonTable.Utils.GetSortedScriptKeys = function(scripts)
  local ids = {}
  for id, _ in pairs(scripts or {}) do
    table.insert(ids, id)
  end
  table.sort(ids, function(a, b)
    return scripts[a].name < scripts[b].name
  end)
  return ids
end
