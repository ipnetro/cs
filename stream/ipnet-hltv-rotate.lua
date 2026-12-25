-- IP-NET: rotate the CS 1.6 game between the 3 HLTVs every few minutes.
-- The slot is computed from the clock, the same way overlay.html does it,
-- so the overlay always shows which server is on screen.
-- v2: GoldSrc leaks textures when it changes server many times ("Texture Overflow"
-- crash), so the game is restarted on every switch, and a watchdog relaunches it
-- if it is closed or shows a "Fatal Error" box.
-- OBS: Tools > Scripts > + > pick this file.
obs = obslua

local SLOT = 300            -- seconds per server (must match SLOT in overlay.html)
local RESTART_ON_SWITCH = true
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
if /I "%2"=="restart" goto restart
if /I "%2"=="connect" goto launch
rem check mode
tasklist /FI "IMAGENAME eq hl.exe" /NH | find /I "hl.exe" >NUL || goto launch
tasklist /V /FI "IMAGENAME eq hl.exe" /FI "WINDOWTITLE eq Fatal Error" /NH | find /I "hl.exe" >NUL && goto restart
exit
:restart
taskkill /IM hl.exe /F >NUL 2>&1
ping -n 5 127.0.0.1 >NUL
:launch
start "" steam://connect/%A%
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

local function tick()
  live_guard()
  if not enabled then return end
  local slot = math.floor(os.time() / SLOT)
  if slot ~= last_slot then
    local first = (last_slot == -1)
    last_slot = slot
    cur = (slot % #SERVERS) + 1
    ticks = 0
    run((RESTART_ON_SWITCH and not first) and "restart" or "connect")
    return
  end
  ticks = ticks + 1
  if ticks * 5 >= WATCHDOG_EVERY then
    ticks = 0
    run("check")
  end
end

function script_description()
  return "IP-NET: switches the CS 1.6 game between the X-MAS, CLASSIC and CSGO CLASSY HLTVs every 5 minutes (the overlay shows which one is on screen). v2: restarts the game on each switch and relaunches it if it crashes, and restarts the live every 8h45m (before 9 hours)."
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
