local ADDON, GO = ...

-- Tells Locale.lua, which loads next, where the addon's namespace and the saved language choice are.
GO.LocaleHost = GO
GO.LocaleStore = {
  get = function()
    local db = GrandOptimizerDB
    return type(db) == "table" and type(db.options) == "table" and db.options.language or nil
  end,
  set = function(code)
    if GO.db then GO.db.options.language = code end
  end,
}
