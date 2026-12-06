require("hs.ipc")
-- 許可が無ければ macOS 自身の許可の画面を出す（この macOS では「システムとアプリの保護の上書き」）
hs.accessibilityState(true)

-- Dock のアイコンを右クリックしたら、自前のメニューを出す（Windows のタスクバー右クリック相当）:
--   終了 / 強制終了 / Dock のメニュー…（いつもの Dock のメニュー）
-- 起動していないアプリ・ゴミ箱などは、いつもの Dock のメニューのまま。ほかの場所の右クリックは変えない。

local types = hs.eventtap.event.types
local passThrough = false     -- 「Dock のメニュー…」で送り直す右クリックは素通しする
local swallowUp = false

local function dockItemAt(p)
  local el = hs.axuielement.systemElementAtPosition(p)
  if not el then return nil end
  if el:attributeValue("AXRole") ~= "AXDockItem" then
    local parent = el:attributeValue("AXParent")
    if not parent or parent:attributeValue("AXRole") ~= "AXDockItem" then return nil end
    el = parent
  end
  return el
end

local function runningAppFor(item)
  local url = item:attributeValue("AXURL")
  local path = type(url) == "table" and url.filePath or (type(url) == "string" and url) or nil
  if path then
    path = path:gsub("^file://", ""):gsub("%%20", " "):gsub("/$", "")
    local info = hs.application.infoForBundlePath(path)
    if info and info.CFBundleIdentifier then
      local apps = hs.application.applicationsForBundleID(info.CFBundleIdentifier)
      if apps and #apps > 0 then return apps[1] end
    end
  end
  return nil
end

local function resendRightClick(p)
  passThrough = true
  hs.eventtap.event.newMouseEvent(types.rightMouseDown, p):post()
  hs.timer.usleep(30000)
  hs.eventtap.event.newMouseEvent(types.rightMouseUp, p):post()
  hs.timer.doAfter(0.3, function() passThrough = false end)
end

dockMenuTap = hs.eventtap.new({ types.rightMouseDown, types.rightMouseUp }, function(e)
  if passThrough then return false end
  if e:getType() == types.rightMouseUp then
    if swallowUp then swallowUp = false; return true end
    return false
  end
  local p = hs.mouse.absolutePosition()
  local item = dockItemAt(p)
  if not item then return false end
  local app = runningAppFor(item)
  if not app then return false end            -- 起動していない・ゴミ箱など → いつもの Dock のメニュー
  swallowUp = true
  local url = item:attributeValue("AXURL")
  local path = type(url) == "table" and url.filePath or nil
  hs.timer.doAfter(0, function()
    local m = hs.menubar.new(false)
    local q = path and string.format("%q", path) or nil
    local pinned = q and hs.execute("/usr/bin/python3 ~/llm/dock_pin.py status " .. q):match("^pinned") ~= nil
    local appName = app:name()
    local loginOut = hs.execute([[/usr/bin/osascript -e 'tell application "System Events" to get the name of every login item' 2>/dev/null]])
    local atLogin = loginOut and loginOut:find(appName, 1, true) ~= nil
    m:setMenu({
      { title = "オプション", menu = {
          { title = "Dock に固定", checked = pinned, disabled = q == nil,
            fn = function() hs.execute("/usr/bin/python3 ~/llm/dock_pin.py " .. (pinned and "remove " or "add ") .. q) end },
          { title = "ログイン時に開く", checked = atLogin, disabled = q == nil,
            fn = function()
              if atLogin then
                hs.execute(string.format([[/usr/bin/osascript -e 'tell application "System Events" to delete login item "%s"']], appName))
              else
                hs.execute(string.format([[/usr/bin/osascript -e 'tell application "System Events" to make login item at end with properties {path:%s, hidden:false}']], q))
              end
            end },
          { title = "-" },
          { title = "Finder に表示", disabled = q == nil, fn = function() hs.execute("open -R " .. q) end },
      } },
      { title = "-" },
      { title = "すべてのウインドウを表示", fn = function() item:performAction("AXShowExpose") end },
      { title = app:isHidden() and "表示" or "非表示",
        fn = function() if app:isHidden() then app:unhide() else app:hide() end end },
      { title = "-" },
      { title = "強制終了", fn = function() app:kill9() end },
      { title = "終了", fn = function() app:kill() end },
    })
    m:popupMenu(p)
    m:delete()
  end)
  return true
end)
dockMenuTap:start()

-- メニューバーにも Dock にもアイコンを出さない（常駐するだけ）
hs.menuIcon(false)
hs.dockIcon(false)

-- ログイン時に自動で起動
hs.autoLaunch(true)
