-- IP-NET: rotate the CS 1.6 game between the 3 HLTVs every few minutes.
-- The slot is computed from the clock, the same way overlay.html does it,
-- so the overlay always shows which server is on screen.
-- v2: GoldSrc leaks textures when it changes server many times ("Texture Overflow"
-- crash), so the game is restarted on every switch, and a watchdog relaunches it
-- if it is closed or shows a "Fatal Error" box.
-- OBS: Tools > Scripts > + > pick this file.
obs = obslua

local SLOT = 300            -- seconds per server (must match SLOT in overlay.html)
local RESTART_EVERY = 12     -- full game restart only every 12th switch (~1 h), else switch in-game (no focus steal)
local switches = 0
local WATCHDOG_EVERY = 60   -- seconds
local SERVERS = {
  { name = "X-MAS",       addr = "135.181.177.123:27021" },
  { name = "CLASSIC",     addr = "135.181.177.123:27020" },
  { name = "CSGO CLASSY", addr = "135.181.177.123:27022" },
}
local LIVE_MAX = 8*3600 + 45*60   -- restart the live (Kick + YouTube) before 9 hours
local live_since = nil
local restart_at = nil
local enabled = true
local last_slot = -1
local cur = 1
local ticks = 0
local bat = nil

-- All slow work (tasklist/taskkill/wait) runs in a detached, minimized cmd,
-- so the OBS video thread is never blocked.
local BAT = [[
@echo off
set A=%1
if /I "%2"=="check" goto check
if /I "%2"=="switch" goto switch
goto restart
:switch
rem game healthy: let Steam pass the connect to the running game (it stays in the background)
tasklist /V /FI "IMAGENAME eq hl.exe" /FI "WINDOWTITLE eq Counter-Strike" /NH | find /I "hl.exe" >NUL || goto restart
start "" steam://connect/%A%
exit
:check
rem healthy = an hl.exe whose window is titled Counter-Strike (a hung/zombie hl.exe or a Fatal Error box is not)
tasklist /V /FI "IMAGENAME eq hl.exe" /FI "WINDOWTITLE eq Counter-Strike" /NH | find /I "hl.exe" >NUL && exit
:restart
taskkill /IM hl.exe /F >NUL 2>&1
ping -n 5 127.0.0.1 >NUL
rem start hl.exe directly (steam://connect does nothing while Steam thinks a hung hl.exe still runs)
cd /d "C:\Program Files (x86)\Steam\steamapps\common\Half-Life"
start "" hl.exe -steam -game cstrike +connect %A%
exit
]]

local function ensure_bat()
  if bat then return bat end
  local dir = os.getenv("TEMP") or "C:\\Windows\\Temp"
  bat = dir .. "\\ipnet-hltv.bat"
  local f = io.open(bat, "w")
  if f then f:write(BAT) f:close() end
  return bat
end

local function run(mode)
  local s = SERVERS[cur]
  os.execute('start "" /min "' .. ensure_bat() .. '" ' .. s.addr .. ' ' .. mode)
  if mode ~= "check" then
    obs.script_log(obs.LOG_INFO, "IP-NET rotate: " .. mode .. " " .. s.name .. " HLTV " .. s.addr)
  end
end

local function live_guard()
  local now = os.time()
  if restart_at then
    if now >= restart_at and not obs.obs_frontend_streaming_active() then
      restart_at = nil
      obs.script_log(obs.LOG_INFO, "IP-NET live: starting stream again")
      obs.obs_frontend_streaming_start()
    end
    return
  end
  if obs.obs_frontend_streaming_active() then
    if not live_since then
      -- script (re)loaded mid-stream: estimate how long we've been live from the frame count
      live_since = now
      local out = obs.obs_frontend_get_streaming_output()
      if out then
        local frames = obs.obs_output_get_total_frames(out)
        obs.obs_output_release(out)
        if frames and frames > 0 then live_since = now - math.floor(frames / 30) end
      end
    end
    if now - live_since >= LIVE_MAX then
      obs.script_log(obs.LOG_INFO, "IP-NET live: 8h45m reached, restarting stream")
      live_since = nil
      restart_at = now + 15
      obs.obs_frontend_streaming_stop()
    end
  else
    live_since = nil
  end
end

local function on_event(ev)
  if ev == obs.OBS_FRONTEND_EVENT_STREAMING_STARTED then live_since = os.time() end
  if ev == obs.OBS_FRONTEND_EVENT_STREAMING_STOPPED and not restart_at then live_since = nil end
end

-- "No signal" guard: if the game capture has no picture for NOSIG_AFTER seconds,
-- show a browser source with the Radio IP-NET pause screen (overlay.html?pause=1)
-- on top of the scene; hide it again as soon as the game picture is back.
local PAUSE_NAME = "IP-NET Radio Pause"
local PAUSE_URL = "file:///C:/Users/cretzujtm/Documents/IPNET-OBS/overlay.html?pause=1"
local NOSIG_AFTER = 30
local nosig_since = nil

local function pause_item(scene)
  local item = obs.obs_scene_find_source(scene, PAUSE_NAME)
  if item then return item end
  local st = obs.obs_data_create()
  obs.obs_data_set_bool(st, "is_local_file", false)
  obs.obs_data_set_string(st, "url", PAUSE_URL)
  obs.obs_data_set_int(st, "width", 1920)
  obs.obs_data_set_int(st, "height", 1080)
  obs.obs_data_set_bool(st, "reroute_audio", true)
  obs.obs_data_set_bool(st, "shutdown", true)
  obs.obs_data_set_bool(st, "restart_when_active", true)
  local src = obs.obs_get_source_by_name(PAUSE_NAME)
  if not src then src = obs.obs_source_create("browser_source", PAUSE_NAME, st, nil) end
  obs.obs_data_release(st)
  item = obs.obs_scene_add(scene, src)
  obs.obs_source_release(src)
  if item then obs.obs_sceneitem_set_visible(item, false) end
  obs.script_log(obs.LOG_INFO, "IP-NET: added pause source to scene")
  return item
end

local function nosignal_guard()
  local scene_src = obs.obs_frontend_get_current_scene()
  if not scene_src then return end
  local scene = obs.obs_scene_from_source(scene_src)
  local has_game, picture = false, false
  local items = obs.obs_scene_enum_items(scene)
  if items then
    for _, it in ipairs(items) do
      local src = obs.obs_sceneitem_get_source(it)
      if obs.obs_source_get_unversioned_id(src) == "game_capture" and obs.obs_sceneitem_visible(it) then
        has_game = true
        if obs.obs_source_get_width(src) > 0 then picture = true end
      end
    end
    obs.sceneitem_list_release(items)
  end
  if has_game then
    local item = pause_item(scene)
    if item then
      local now = os.time()
      if picture then
        nosig_since = nil
        if obs.obs_sceneitem_visible(item) then
          obs.obs_sceneitem_set_visible(item, false)
          obs.script_log(obs.LOG_INFO, "IP-NET: game picture back, pause hidden")
        end
      else
        nosig_since = nosig_since or now
        if now - nosig_since >= NOSIG_AFTER and not obs.obs_sceneitem_visible(item) then
          obs.obs_sceneitem_set_visible(item, true)
          obs.script_log(obs.LOG_INFO, "IP-NET: no game picture, showing Radio pause")
        end
      end
    end
  end
  obs.obs_source_release(scene_src)
end

local function tick()
  live_guard()
  nosignal_guard()
  if not enabled then return end
  local slot = math.floor(os.time() / SLOT)
  if slot ~= last_slot then
    local first = (last_slot == -1)
    last_slot = slot
    cur = (slot % #SERVERS) + 1
    ticks = 0
    if first then
      run("check")
    else
      switches = switches + 1
      run((switches % RESTART_EVERY == 0) and "restart" or "switch")
    end
    return
  end
  ticks = ticks + 1
  if ticks * 5 >= WATCHDOG_EVERY then
    ticks = 0
    run("check")
  end
end

function script_description()
  return "IP-NET: switches the CS 1.6 game between the X-MAS, CLASSIC and CSGO CLASSY HLTVs every 5 minutes (the overlay shows which one is on screen). v3: switches in-game (restarts the game only once an hour) and relaunches it if it crashes, and restarts the live every 8h45m (before 9 hours). Shows the Radio IP-NET pause screen when the game has no picture."
end

function script_properties()
  local p = obs.obs_properties_create()
  obs.obs_properties_add_bool(p, "enabled", "Rotate HLTVs")
  return p
end

function script_defaults(settings)
  obs.obs_data_set_default_bool(settings, "enabled", true)
end

function script_update(settings)
  enabled = obs.obs_data_get_bool(settings, "enabled")
  last_slot = -1
end

function script_load(settings)
  enabled = obs.obs_data_get_bool(settings, "enabled")
  obs.obs_frontend_add_event_callback(on_event)
  obs.timer_add(tick, 5000)
end

function script_unload()
  obs.timer_remove(tick)
end
