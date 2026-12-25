-- IP-NET: rotate the CS 1.6 game between the 3 HLTVs every few minutes.
-- The slot is computed from the clock, the same way overlay.html does it,
-- so the overlay always shows which server is on screen.
-- v4: switches inside the running game and keeps it behind the owner's windows.
-- GoldSrc leaks textures when it changes server many times ("Texture Overflow" crash),
-- so the game is fully restarted about once an hour, and a watchdog relaunches it
-- if it is closed or shows a "Fatal Error" box.
-- OBS: Tools > Scripts > + > pick this file.
obs = obslua

local SLOT = 900            -- seconds per server (must match SLOT in overlay.html)
local RESTART_EVERY = 4      -- full game restart only every 4th switch (~1 h), else switch in-game (no focus steal)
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
-- All slow work runs in ipnet-switch.ps1 (same folder), started completely hidden:
-- a cmd window, even a minimized one, takes the focus from the owner's windows.
local HELPER = "C:\\Users\\cretzujtm\\Documents\\IPNET-OBS\\ipnet-switch.ps1"
local POWERSHELL = (os.getenv("SystemRoot") or "C:\\Windows") .. "\\System32\\WindowsPowerShell\\v1.0\\powershell.exe"
local ffi = require("ffi")
pcall(ffi.cdef, "unsigned int WinExec(const char *cmd, unsigned int show);")
local kernel32 = ffi.load("kernel32")

local function run(mode)
  local s = SERVERS[cur]
  local rc = kernel32.WinExec('"' .. POWERSHELL .. '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'
    .. HELPER .. '" ' .. s.addr .. ' ' .. mode, 0)   -- 0 = SW_HIDE
  if rc <= 31 then
    obs.script_log(obs.LOG_WARNING, "IP-NET rotate: could not start the helper, code " .. tonumber(rc))
  elseif mode ~= "check" then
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
      run("switch")   -- after a (re)load, go to the server the overlay shows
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
  return "IP-NET: switches the CS 1.6 game between the X-MAS, CLASSIC and CSGO CLASSY HLTVs every 15 minutes (the overlay shows which one is on screen). v4: switches in-game and keeps the game in the back (restarts it only once an hour) and relaunches it if it crashes, and restarts the live every 8h45m (before 9 hours). Shows the Radio IP-NET pause screen when the game has no picture."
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
