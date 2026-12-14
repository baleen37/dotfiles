--- === Pomodoro ===
---
--- A Pomodoro timer Spoon that integrates with macOS Focus modes.
--- Automatically starts when Focus mode changes to "Pomodoro" and
--- provides a 25-minute work session followed by a 5-minute break.
---
--- Features:
--- - Event-based Focus mode integration using NSDistributedNotificationCenter
--- - JXA-based Focus mode detection for macOS Sequoia compatibility
--- - Menubar countdown display
--- - Daily statistics tracking
--- - One-cycle-per-session approach
---
--- Requirements:
--- - macOS Sequoia (15.x) or later
--- - Full Disk Access permission for Hammerspoon

local obj = {}
obj.__index = obj

-- Spoon Metadata
obj.name = "Pomodoro"
obj.version = "1.0"
obj.author = "Jiho Hwang <jito.hello@gmail.com>"
obj.license = "MIT"
obj.homepage = "https://github.com/evantravers/dotfiles"
obj.description = "Pomodoro timer with Focus mode integration"

-- Default Configuration
obj.config = {
  workDuration = 25 * 60,        -- 25 minutes in seconds
  breakDuration = 5 * 60,        -- 5 minutes in seconds
  focusMode = "Pomodoro",
  statsCacheDuration = 300,      -- 5 minutes in seconds
  -- Callbacks
  onWorkStart = nil,             -- Called when work session starts
  onBreakStart = nil,            -- Called when break starts (work completed)
  onComplete = nil,              -- Called when session completes (break ends)
  onStopped = nil                -- Called when session is stopped prematurely
}

-- Application State
local State = {
  timerRunning = false,
  isBreak = false,
  sessionsCompleted = 0,
  timeLeft = 0,
  sessionStartTime = nil,
  -- Drag state
  isDragging = false,
  dragStartPos = nil,
  dragStartFrame = nil,
}

-- UI Components
local UI = {
  countdownTimer = nil,
  menubarItem = nil,
  focusWatcherEnabled = nil,
  focusWatcherDisabled = nil,
  lastKnownFocus = nil,
  overlayCanvas = nil,
  dragTimer = nil,
  screenWatcher = nil,
  modalCanvas = nil,
  modalTimer = nil,
  modalFadeTimer = nil,
}

-- Cache Management
local Cache = {
  dateString = nil,
  stats = nil,
  timestamp = 0
}

-- ============================================================================
-- UTILITY FUNCTIONS
-- ============================================================================

local function getCurrentDateString()
  local now = os.time()
  if not Cache.dateString or math.abs(now - Cache.timestamp) > obj.config.statsCacheDuration then
    Cache.dateString = os.date("%Y-%m-%d")
    Cache.timestamp = now
  end
  return Cache.dateString
end

local function formatTime(seconds)
  local minutes = math.floor(seconds / 60)
  local secs = seconds % 60
  return string.format("%02d:%02d", minutes, secs)
end

-- Decide the pomodoro phase from elapsed seconds since Focus started.
-- Returns { stage = "work" | "break" | "complete", timeLeft = <seconds> }.
local function computeSyncPlan(elapsed, workDuration, breakDuration)
  if elapsed < 0 then
    elapsed = 0
  end
  if elapsed < workDuration then
    return { stage = "work", timeLeft = workDuration - elapsed }
  elseif elapsed < workDuration + breakDuration then
    return { stage = "break", timeLeft = workDuration + breakDuration - elapsed }
  end
  return { stage = "complete", timeLeft = 0 }
end

local function shellQuote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function activatePomodoroFocus()
  local command = "/usr/bin/shortcuts run " .. shellQuote(obj.config.focusMode)
  local _, ok = hs.execute(command, true)
  if not ok then
    hs.alert.show("Pomodoro Focus Shortcut 실행 실패", 2)
  end
  return ok
end

-- ============================================================================
-- CACHE MANAGEMENT
-- ============================================================================

local function getCachedStatistics()
  local now = os.time()
  if not Cache.stats or math.abs(now - Cache.timestamp) > obj.config.statsCacheDuration then
    Cache.stats = hs.settings.get("pomodoro.stats") or {}
    Cache.timestamp = now
  end
  return Cache.stats
end

local function invalidateStatisticsCache()
  Cache.stats = nil
  Cache.timestamp = 0
end

local function saveCurrentStatistics()
  local todayStr = getCurrentDateString()
  local stats = getCachedStatistics()
  stats[todayStr] = State.sessionsCompleted
  hs.settings.set("pomodoro.stats", stats)
  invalidateStatisticsCache()
end

local function loadCurrentStatistics()
  local stats = getCachedStatistics()
  local todayStr = getCurrentDateString()
  State.sessionsCompleted = stats[todayStr] or 0
  return State.sessionsCompleted
end

-- ============================================================================
-- OVERLAY MANAGEMENT
-- ============================================================================

local OverlayManager = {}

local OVERLAY_IDLE_ALPHA = 0.75
local OVERLAY_COLORS = {
  work = {red = 1, green = 0.42, blue = 0.35, alpha = 1},
  break_ = {red = 0.35, green = 0.85, blue = 0.55, alpha = 1},
}
local OVERLAY_WIDTH = 132
local OVERLAY_HEIGHT = 44
local OVERLAY_PADDING = 20
local OVERLAY_BAR_INSET = 10

-- The pill and modals live only on the primary display (the one with the menu bar).
-- Screen frames are absolute, so always offset by frame.x/y.
local function homeFrame()
  return hs.screen.primaryScreen():frame()
end

local function clampToScreen(x, y, screenFrame)
  return
    math.max(screenFrame.x, math.min(x, screenFrame.x + screenFrame.w - OVERLAY_WIDTH)),
    math.max(screenFrame.y, math.min(y, screenFrame.y + screenFrame.h - OVERLAY_HEIGHT))
end

-- Saved position if it is on the primary display, else its bottom-right corner.
local function overlayOrigin()
  local frame = homeFrame()
  local saved = hs.settings.get("pomodoro.overlay.position")
  if saved then
    local center = hs.geometry.point(saved.x + OVERLAY_WIDTH / 2, saved.y + OVERLAY_HEIGHT / 2)
    if center:inside(frame) then
      return clampToScreen(saved.x, saved.y, frame)
    end
  end
  return
    frame.x + frame.w - OVERLAY_WIDTH - OVERLAY_PADDING,
    frame.y + frame.h - OVERLAY_HEIGHT - OVERLAY_PADDING
end

function OverlayManager.create()
  OverlayManager.cleanup()

  local canvasWidth = OVERLAY_WIDTH
  local canvasHeight = OVERLAY_HEIGHT
  local canvasX, canvasY = overlayOrigin()

  local canvas = hs.canvas.new({
    x = canvasX,
    y = canvasY,
    w = canvasWidth,
    h = canvasHeight
  })

  -- Dark pill keeps the countdown readable on any background
  canvas[1] = {
    type = "rectangle",
    fillColor = {white = 0, alpha = 0.6},
    roundedRectRadii = {xRadius = 10, yRadius = 10},
    trackMouseEnterExit = true,
    frame = {x = 0, y = 0, w = canvasWidth, h = canvasHeight}
  }

  -- Phase icon (🍅 work / ☕ break)
  canvas[2] = {
    type = "text",
    text = "🍅",
    textSize = 18,
    textAlignment = "center",
    frame = {x = 8, y = 8, w = 26, h = 26}
  }

  -- Monospaced digits so the text does not jitter every second
  canvas[3] = {
    type = "text",
    text = "",
    textFont = "Menlo-Bold",
    textSize = 24,
    textColor = OVERLAY_COLORS.work,
    textAlignment = "center",
    frame = {x = 34, y = 6, w = canvasWidth - 42, h = canvasHeight - 12}
  }

  -- Progress track, then the filled part on top
  local barWidth = canvasWidth - OVERLAY_BAR_INSET * 2
  canvas[4] = {
    type = "rectangle",
    fillColor = {white = 1, alpha = 0.15},
    roundedRectRadii = {xRadius = 1.5, yRadius = 1.5},
    frame = {x = OVERLAY_BAR_INSET, y = canvasHeight - 7, w = barWidth, h = 3}
  }
  canvas[5] = {
    type = "rectangle",
    fillColor = OVERLAY_COLORS.work,
    roundedRectRadii = {xRadius = 1.5, yRadius = 1.5},
    frame = {x = OVERLAY_BAR_INSET, y = canvasHeight - 7, w = 0, h = 3}
  }

  canvas:alpha(OVERLAY_IDLE_ALPHA)
  canvas:level(hs.drawing.windowLevels.floating)
  canvas:behavior({
    hs.drawing.windowBehaviors.canJoinAllSpaces,
    hs.drawing.windowBehaviors.stationary
  })

  -- Mouse event handlers for hover and dragging
  canvas:mouseCallback(function(c, event, id, x, y)
    if event == "mouseEnter" then
      c:alpha(1.0)
    elseif event == "mouseExit" then
      c:alpha(OVERLAY_IDLE_ALPHA)
    elseif event == "mouseDown" then
      State.isDragging = true
      State.dragStartPos = hs.mouse.getAbsolutePosition()
      State.dragStartFrame = c:frame()
      OverlayManager.startDragTimer()
    elseif event == "mouseUp" then
      if State.isDragging then
        State.isDragging = false
        OverlayManager.stopDragTimer()
        -- Save position
        local currentFrame = c:frame()
        hs.settings.set("pomodoro.overlay.position", {
          x = currentFrame.x,
          y = currentFrame.y
        })
      end
    end
  end)

  UI.overlayCanvas = canvas
  OverlayManager.startScreenWatcher()
end

function OverlayManager.update()
  if not UI.overlayCanvas then return end

  if State.timerRunning then
    local color = State.isBreak and OVERLAY_COLORS.break_ or OVERLAY_COLORS.work
    local total = State.isBreak and obj.config.breakDuration or obj.config.workDuration
    local progress = math.max(0, math.min(1, 1 - State.timeLeft / total))
    UI.overlayCanvas[2].text = State.isBreak and "☕" or "🍅"
    UI.overlayCanvas[3].text = formatTime(State.timeLeft)
    UI.overlayCanvas[3].textColor = color
    UI.overlayCanvas[5].fillColor = color
    UI.overlayCanvas[5].frame = {
      x = OVERLAY_BAR_INSET, y = OVERLAY_HEIGHT - 7,
      w = (OVERLAY_WIDTH - OVERLAY_BAR_INSET * 2) * progress, h = 3
    }
    UI.overlayCanvas:show()
  else
    UI.overlayCanvas:hide()
  end
end

function OverlayManager.startDragTimer()
  if UI.dragTimer then return end

  UI.dragTimer = hs.timer.new(0.016, function()
    if not State.isDragging then return end
    if not State.dragStartPos or not State.dragStartFrame then return end

    local currentPos = hs.mouse.getAbsolutePosition()
    local deltaX = currentPos.x - State.dragStartPos.x
    local deltaY = currentPos.y - State.dragStartPos.y

    local newX, newY = clampToScreen(
      State.dragStartFrame.x + deltaX,
      State.dragStartFrame.y + deltaY,
      homeFrame()
    )

    UI.overlayCanvas:topLeft({x = newX, y = newY})
  end)

  UI.dragTimer:start()
end

function OverlayManager.stopDragTimer()
  if UI.dragTimer then
    UI.dragTimer:stop()
    UI.dragTimer = nil
  end
end

function OverlayManager.startScreenWatcher()
  if UI.screenWatcher then
    UI.screenWatcher:stop()
  end

  UI.screenWatcher = hs.screen.watcher.new(function()
    if UI.overlayCanvas and State.timerRunning then
      OverlayManager.create()
      OverlayManager.update()
    end
  end):start()
end

function OverlayManager.cleanup()
  OverlayManager.stopDragTimer()

  if UI.screenWatcher then
    UI.screenWatcher:stop()
    UI.screenWatcher = nil
  end

  if UI.overlayCanvas then
    UI.overlayCanvas:delete()
    UI.overlayCanvas = nil
  end
end

-- ============================================================================
-- MODAL MANAGEMENT
-- ============================================================================

local ModalManager = {}

function ModalManager.create(message, emoji)
  local frame = homeFrame()

  local width = 400
  local height = 200
  local centerX = frame.x + (frame.w - width) / 2
  local centerY = frame.y + (frame.h - height) / 2

  local canvas = hs.canvas.new({
    x = centerX,
    y = centerY,
    w = width,
    h = height
  })

  -- Background
  canvas[1] = {
    type = "rectangle",
    fillColor = {red = 0, green = 0, blue = 0, alpha = 0},  -- Start transparent
    roundedRectRadii = {xRadius = 12, yRadius = 12},
    frame = {x = 0, y = 0, w = width, h = height}
  }

  -- Text
  canvas[2] = {
    type = "text",
    text = emoji .. "\n" .. message,
    textFont = "SF Pro Display",
    textSize = 32,
    textColor = {white = 1, alpha = 0},  -- Start transparent
    textAlignment = "center",
    frame = {x = 20, y = 40, w = 360, h = 120}
  }

  canvas:level(hs.drawing.windowLevels.modalPanel)
  canvas:behavior(hs.drawing.windowBehaviors.canJoinAllSpaces)
  canvas:show()

  return canvas
end

function ModalManager.fadeIn(canvas, callback)
  local currentAlpha = 0
  local targetAlpha = 1
  local fadeStep = 0.056  -- 1.0 / 18 frames ≈ 0.3s at 60fps

  UI.modalFadeTimer = hs.timer.new(0.016, function()
    currentAlpha = currentAlpha + fadeStep
    if currentAlpha >= targetAlpha then
      currentAlpha = targetAlpha
      UI.modalFadeTimer:stop()
      UI.modalFadeTimer = nil
      if callback then callback() end
    end

    -- Update alpha for background and text
    canvas[1].fillColor = {red = 0, green = 0, blue = 0, alpha = currentAlpha * 0.85}
    canvas[2].textColor = {white = 1, alpha = currentAlpha}
  end)

  UI.modalFadeTimer:start()
end

function ModalManager.fadeOut(canvas, callback)
  local currentAlpha = 1
  local targetAlpha = 0
  local fadeStep = 0.056

  UI.modalFadeTimer = hs.timer.new(0.016, function()
    currentAlpha = currentAlpha - fadeStep
    if currentAlpha <= targetAlpha then
      currentAlpha = targetAlpha
      UI.modalFadeTimer:stop()
      UI.modalFadeTimer = nil
      if callback then callback() end
    end

    -- Update alpha for background and text
    canvas[1].fillColor = {red = 0, green = 0, blue = 0, alpha = currentAlpha * 0.85}
    canvas[2].textColor = {white = 1, alpha = currentAlpha}
  end)

  UI.modalFadeTimer:start()
end

function ModalManager.show(message, emoji, duration)
  ModalManager.cleanup()

  local canvas = ModalManager.create(message, emoji)
  UI.modalCanvas = canvas

  -- Fade in, wait, then fade out
  ModalManager.fadeIn(canvas, function()
    UI.modalTimer = hs.timer.doAfter(duration or 2, function()
      ModalManager.fadeOut(canvas, function()
        ModalManager.cleanup()
      end)
    end)
  end)
end

function ModalManager.cleanup()
  if UI.modalTimer then
    UI.modalTimer:stop()
    UI.modalTimer = nil
  end
  if UI.modalFadeTimer then
    UI.modalFadeTimer:stop()
    UI.modalFadeTimer = nil
  end
  if UI.modalCanvas then
    UI.modalCanvas:delete()
    UI.modalCanvas = nil
  end
end

-- ============================================================================
-- UI MANAGEMENT
-- ============================================================================

-- Declared here because buildMenuTable below refers to it; filled in under TIMER MANAGEMENT.
local TimerManager = {}

local function updateMenubarDisplay()
  if not UI.menubarItem then return end

  if not State.timerRunning then
    UI.menubarItem:setTitle("🍅")
  else
    local emoji = State.isBreak and "☕" or "🍅"
    UI.menubarItem:setTitle(emoji .. " " .. formatTime(State.timeLeft))
  end

  OverlayManager.update()
end

local function buildMenuTable()
  local menu = {}

  if not State.timerRunning then
    table.insert(menu, {
      title = "Start Session",
      fn = TimerManager.startWorkSession
    })
  else
    local status = State.isBreak and "Break" or "Work"
    table.insert(menu, {
      title = string.format("Status: %s (%s)", status, formatTime(State.timeLeft)),
      disabled = true
    })

    table.insert(menu, {
      title = "Stop Session",
      fn = TimerManager.stop
    })
  end

  table.insert(menu, {title = "-"})

  table.insert(menu, {
    title = string.format("Today: %d sessions", State.sessionsCompleted),
    disabled = true
  })

  table.insert(menu, {
    title = "Reset Stats",
    fn = function()
      local todayStr = getCurrentDateString()
      local stats = getCachedStatistics()
      stats[todayStr] = 0
      hs.settings.set("pomodoro.stats", stats)
      State.sessionsCompleted = 0
      invalidateStatisticsCache()
    end
  })

  table.insert(menu, {title = "-"})

  table.insert(menu, {
    title = "Quit",
    fn = function()
      obj:stop()
    end
  })

  return menu
end

-- ============================================================================
-- TIMER MANAGEMENT
-- ============================================================================

function TimerManager.cleanup()
  if UI.countdownTimer then
    UI.countdownTimer:stop()
    UI.countdownTimer = nil
  end
end

function TimerManager.stop()
  State.timerRunning = false
  State.isBreak = false
  State.timeLeft = 0
  State.sessionStartTime = nil

  TimerManager.cleanup()
  updateMenubarDisplay()

  -- Callback: onStopped
  if obj.config.onStopped then
    obj.config.onStopped()
  end
end

function TimerManager.createCallback(onComplete)
  return function()
    State.timeLeft = State.timeLeft - 1
    if State.timeLeft <= 0 then
      TimerManager.cleanup()
      onComplete()
    else
      updateMenubarDisplay()
    end
  end
end

function TimerManager.completeSession()
  State.sessionsCompleted = State.sessionsCompleted + 1
  TimerManager.stop()
  saveCurrentStatistics()
  ModalManager.show("Session complete! Great job", "✅", 2)

  -- Callback: onComplete
  if obj.config.onComplete then
    obj.config.onComplete()
  end
end

function TimerManager.runWork(timeLeft, sessionStartTime)
  TimerManager.cleanup()

  State.isBreak = false
  State.timeLeft = timeLeft
  State.timerRunning = true
  State.sessionStartTime = sessionStartTime

  -- Create overlay before the first redraw so the pill shows immediately
  if not UI.overlayCanvas then
    OverlayManager.create()
  end

  updateMenubarDisplay()

  UI.countdownTimer = hs.timer.new(1, TimerManager.createCallback(TimerManager.startBreakSession))
  UI.countdownTimer:start()
end

function TimerManager.runBreak(timeLeft)
  TimerManager.cleanup()

  State.isBreak = true
  State.timeLeft = timeLeft
  State.timerRunning = true

  -- Focus can be picked up mid-break (e.g. after a reload), so the pill may not exist yet
  if not UI.overlayCanvas then
    OverlayManager.create()
  end

  updateMenubarDisplay()

  UI.countdownTimer = hs.timer.new(1, TimerManager.createCallback(TimerManager.completeSession))
  UI.countdownTimer:start()
end

function TimerManager.startWorkSession()
  activatePomodoroFocus()
  TimerManager.runWork(obj.config.workDuration, os.time())

  ModalManager.show("Work session begins!", "🍅", 2)

  -- Callback: onWorkStart
  if obj.config.onWorkStart then
    obj.config.onWorkStart()
  end
end

function TimerManager.startBreakSession()
  TimerManager.runBreak(obj.config.breakDuration)

  ModalManager.show("25 minutes complete! Take a break", "🍅", 2)

  -- Callback: onBreakStart
  if obj.config.onBreakStart then
    obj.config.onBreakStart()
  end
end

function TimerManager.syncFromFocus(startTime)
  local elapsed = os.time() - (startTime or os.time())
  local plan = computeSyncPlan(elapsed, obj.config.workDuration, obj.config.breakDuration)

  if plan.stage == "work" then
    TimerManager.runWork(plan.timeLeft, startTime)
  elseif plan.stage == "break" then
    TimerManager.runBreak(plan.timeLeft)
  else
    -- 사이클이 이미 끝남: 러닝 상태 해제 + 통계 저장(완료 카운트는 올리지 않음)
    TimerManager.stop()
    saveCurrentStatistics()
  end
end

-- ============================================================================
-- FOCUS MODE DETECTION
-- ============================================================================

local FocusManager = {}

local FOCUS_COCOA_EPOCH_OFFSET = 978307200 -- seconds between 1970-01-01 and 2001-01-01

function FocusManager.getCurrentFocusInfo()
  local script = [[
    (function() {
      const app = Application.currentApplication();
      app.includeStandardAdditions = true;

      function getJSON(path) {
        const fullPath = path.replace(/^~/, app.pathTo('home folder'));
        return JSON.parse(app.read(fullPath));
      }

      try {
        const assertions = getJSON("~/Library/DoNotDisturb/DB/Assertions.json").data[0].storeAssertionRecords;
        const config = getJSON("~/Library/DoNotDisturb/DB/ModeConfigurations.json").data[0].modeConfigurations;

        if (!assertions || assertions.length === 0) {
          return null;
        }

        const record = assertions[0];
        const modeid = record.assertionDetails.assertionDetailsModeIdentifier;
        const name = config[modeid] ? config[modeid].mode.name : null;
        if (!name) {
          return null;
        }
        return JSON.stringify({ name: name, startTimestamp: record.assertionStartDateTimestamp });
      } catch (e) {
        return null;
      }
    })();
  ]]

  local ok, result = hs.osascript.javascript(script)
  if not ok or not result then
    return nil
  end

  local decoded = hs.json.decode(result)
  if not decoded or not decoded.name then
    return nil
  end

  local startTime = nil
  if decoded.startTimestamp then
    startTime = math.floor(decoded.startTimestamp + FOCUS_COCOA_EPOCH_OFFSET)
  end

  return { name = decoded.name, startTime = startTime }
end

function FocusManager.getCurrentFocusMode()
  local info = FocusManager.getCurrentFocusInfo()
  return info and info.name or nil
end

function FocusManager.isPomodoroActive()
  local currentMode = FocusManager.getCurrentFocusMode()
  return currentMode == obj.config.focusMode
end

function FocusManager.handleFocusChange()
  local info = FocusManager.getCurrentFocusInfo()
  local hasPomodoro = info ~= nil and info.name == obj.config.focusMode

  if hasPomodoro then
    if not State.timerRunning then
      TimerManager.syncFromFocus(info.startTime)
    end
  else
    if State.timerRunning then
      ModalManager.show("Pomodoro session stopped", "⏹️", 2)
      saveCurrentStatistics()
      TimerManager.stop()
    end
  end
end

function FocusManager.startMonitoring()
  -- Focus mode enabled/disabled 모두 현재 focus를 다시 읽어 상태를 재조정한다.
  UI.focusWatcherEnabled = hs.distributednotifications.new(function()
    FocusManager.handleFocusChange()
  end, "_NSDoNotDisturbEnabledNotification")
  UI.focusWatcherEnabled:start()

  UI.focusWatcherDisabled = hs.distributednotifications.new(function()
    FocusManager.handleFocusChange()
  end, "_NSDoNotDisturbDisabledNotification")
  UI.focusWatcherDisabled:start()

  UI.lastKnownFocus = FocusManager.isPomodoroActive()
end

function FocusManager.stopMonitoring()
  if UI.focusWatcherEnabled then
    UI.focusWatcherEnabled:stop()
    UI.focusWatcherEnabled = nil
  end
  if UI.focusWatcherDisabled then
    UI.focusWatcherDisabled:stop()
    UI.focusWatcherDisabled = nil
  end
end

-- ============================================================================
-- SPOON INTERFACE METHODS
-- ============================================================================

--- Pomodoro:init(config) -> Pomodoro
--- Method
--- Initializes the Pomodoro Spoon with custom configuration
---
--- Parameters:
---  * config - Optional table containing configuration options:
---    * focusMode - String name of the Focus mode to monitor (default: "Pomodoro")
---    * workDuration - Work session duration in seconds (default: 25 * 60)
---    * breakDuration - Break duration in seconds (default: 5 * 60)
---    * onWorkStart - Function called when work session starts (optional)
---    * onBreakStart - Function called when break starts (work completed) (optional)
---    * onComplete - Function called when session completes (break ends) (optional)
---    * onStopped - Function called when session is stopped prematurely (optional)
---
--- Returns:
---  * The Pomodoro object
---
--- Notes:
---  * This method is optional. If not called, default configuration will be used
---  * Can be chained with start(): `spoon.Pomodoro:init({focusMode = "Deep Work"}):start()`
---  * Callbacks allow custom notifications or actions at key moments
---  * Example: `spoon.Pomodoro:init({
---    onStopped = function()
---      hs.alert.show("Session stopped!", {duration = 2})
---    end
---  })`
function obj:init(config)
  if config then
    for k, v in pairs(config) do
      if self.config[k] ~= nil then
        self.config[k] = v
      end
    end
  end
  return self
end

--- Pomodoro:start() -> Pomodoro
--- Method
--- Starts the Pomodoro Spoon and initializes all watchers and timers
---
--- Returns:
---  * The Pomodoro object
function obj:start()
  -- Clear existing cache
  invalidateStatisticsCache()
  Cache.dateString = nil

  -- Initialize menubar with error handling
  local success, menubar = pcall(function()
    return hs.menubar.new()
  end)
  if not success or not menubar then
    hs.alert.show("Failed to create menubar item for Pomodoro")
    return self
  end
  UI.menubarItem = menubar

  -- Set up menu callback
  local menuCallback = function()
    UI.menubarItem:setMenu(buildMenuTable())
  end
  UI.menubarItem:setClickCallback(menuCallback)

  -- Load initial statistics
  loadCurrentStatistics()

  -- Start focus mode monitoring
  FocusManager.startMonitoring()

  -- Initialize UI state
  updateMenubarDisplay()

  -- Handle current focus mode if already active
  if UI.lastKnownFocus then
    FocusManager.handleFocusChange()
  end

  -- Create overlay if timer is running
  if State.timerRunning then
    OverlayManager.create()
    OverlayManager.update()
  end

  return self
end

--- Pomodoro:stop() -> Pomodoro
--- Method
--- Stops the Pomodoro Spoon and cleans up resources
---
--- Returns:
---  * The Pomodoro object
function obj:stop()
  -- Stop active timer
  TimerManager.stop()

  -- Save current statistics
  saveCurrentStatistics()

  -- Stop focus monitoring
  FocusManager.stopMonitoring()

  -- Remove menubar item
  if UI.menubarItem then
    UI.menubarItem:delete()
    UI.menubarItem = nil
  end

  -- Clean up overlay
  OverlayManager.cleanup()

  -- Clean up modal
  ModalManager.cleanup()

  -- Clear all caches and reset state
  invalidateStatisticsCache()
  Cache.dateString = nil
  UI.lastKnownFocus = nil

  return self
end

--- Pomodoro:bindHotkeys(mapping) -> Pomodoro
--- Method
--- Binds hotkeys for Pomodoro control
---
--- Parameters:
---  * mapping - A table containing hotkey modifier/key details for the following items:
---   * start - Start a Pomodoro session
---   * stop - Stop the current session
---
--- Returns:
---  * The Pomodoro object
function obj:bindHotkeys(mapping)
  local specs = {
    start = function()
      if not State.timerRunning then
        TimerManager.startWorkSession()
      end
    end,
    stop = function()
      if State.timerRunning then
        TimerManager.stop()
      end
    end
  }

  hs.spoons.bindHotkeysToSpec(specs, mapping)
  return self
end

--- Pomodoro:getStatistics() -> table
--- Method
--- Returns Pomodoro statistics
---
--- Returns:
---  * A table with keys:
---    * today - Number of sessions completed today
---    * all - Table of daily statistics
function obj:getStatistics()
  local todayStr = getCurrentDateString()
  local stats = getCachedStatistics()

  return {
    today = stats[todayStr] or 0,
    all = stats
  }
end

--- Pomodoro:toggleSession() -> boolean
--- Method
--- Toggle between starting and stopping a Pomodoro session
---
--- Returns:
---  * boolean - true if session was started, false if stopped
function obj:toggleSession()
  if State.timerRunning then
    TimerManager.stop()
    return false
  else
    TimerManager.startWorkSession()
    return true
  end
end

--- Pomodoro:syncFromFocus(startTime) -> Pomodoro
--- Method
--- Reconcile the timer to a Focus mode start time (Unix seconds).
--- Picks work/break/complete from elapsed time. Does NOT enable Focus.
---
--- Parameters:
---  * startTime - Unix timestamp (seconds) when the Focus mode started
---
--- Returns:
---  * The Pomodoro object
function obj:syncFromFocus(startTime)
  TimerManager.syncFromFocus(startTime)
  return self
end

--- Pomodoro:currentFocusInfo() -> table or nil
--- Method
--- Returns the current macOS Focus mode info, or nil if none is active.
---
--- Returns:
---  * A table `{ name = <string>, startTime = <unix seconds or nil> }`, or nil
function obj:currentFocusInfo()
  return FocusManager.getCurrentFocusInfo()
end

--- Pomodoro:isRunning() -> boolean
--- Method
--- Check if a Pomodoro session is currently running
---
--- Returns:
---  * boolean - true if a session is running, false otherwise
function obj:isRunning()
  return State.timerRunning
end

--- Pomodoro:getTimeLeft() -> number
--- Method
--- Get the time remaining in the current session
---
--- Returns:
---  * number - Time remaining in seconds, 0 if no session is running
function obj:getTimeLeft()
  return State.timeLeft or 0
end

--- Pomodoro:isBreak() -> boolean
--- Method
--- Check if the current session is a break
---
--- Returns:
---  * boolean - true if it's break time, false otherwise
function obj:isBreak()
  return State.isBreak
end

return obj
