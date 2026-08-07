local WarpMouse             = {}
WarpMouse.__index           = WarpMouse

-- Metadata
WarpMouse.name              = "WarpMouse"
WarpMouse.version           = "0.3"
WarpMouse.author            = "Michael Mogenson"
WarpMouse.homepage          = "https://github.com/mogenson/WarpMouse.spoon"
WarpMouse.license           = "MIT - https://opensource.org/licenses/MIT"

local eventTypes <const>    = hs.eventtap.event.types
local isPointInRect <const> = hs.geometry.isPointInRect
local newMouseEvent <const> = hs.eventtap.event.newMouseEvent
WarpMouse.logger            = hs.logger.new(WarpMouse.name)
WarpMouse.margin            = 2
WarpMouse.reverseScreens    = false
WarpMouse.cooldown          = 0.05

-- a global variable that PaperWM can use to disable the eventtap while Mission Control is open
_WarpMouseEventTap          = nil

--- Calculates the relative y position of the cursor on a new screen.
--- @param y number the y position of the cursor on the current screen
--- @param current_frame table the frame of the current screen
--- @param new_frame table the frame of the new screen
--- @return number the y position of the cursor on the new screen
local function relative_y(y, current_frame, new_frame)
    return new_frame.h * (y - current_frame.y) / current_frame.h + new_frame.y
end

--- Warps the mouse from one position to another.
--- @param from table the position to warp from
--- @param to table the position to warp to
local function warp(from, to)
    _WarpMouseEventTap:stop()
    newMouseEvent(eventTypes.mouseMoved, to):post();
    _WarpMouseEventTap:start()
    if WarpMouse.logger.getLogLevel() < 5 then
        WarpMouse.logger.df("Warping mouse from %s to %s", hs.inspect(from), hs.inspect(to))
    end
end

--- Gets the screen that the cursor is currently on.
--- @param cursor table the position of the cursor
--- @param frames table a list of screen frames
--- @return number the index of the screen that the cursor is on
--- @return table the frame of the screen that the cursor is on
local function get_screen(cursor, frames)
    for index, frame in ipairs(frames) do
        if isPointInRect(cursor, frame) then
            return index, frame
        end
    end
    error("cursor is not in any screen")
end

--- Starts the WarpMouse spoon.
function WarpMouse:start()
    self.screens = hs.screen.allScreens()

    local reverse = self.reverseScreens and -1 or 1
    table.sort(self.screens, function(a, b)
        -- sort list by screen postion top to bottom
        return reverse * select(2, a:position()) < select(2, b:position())
    end)

    for i, screen in ipairs(self.screens) do
        self.screens[i] = screen:fullFrame()
    end

    self.logger.f("Starting with screens from left to right: %s",
        hs.inspect(self.screens))

    self._last_index = nil
    self._warping = false

    local function begin_warp(target_index)
        self._warping = true
        self._last_index = target_index
        if self._warp_timer then self._warp_timer:stop() end
        self._warp_timer = hs.timer.doAfter(self.cooldown, function()
            self._warping = false
        end)
    end

    _WarpMouseEventTap = hs.eventtap.new({
        eventTypes.mouseMoved,
        eventTypes.leftMouseDragged,
        eventTypes.rightMouseDragged,
    }, function(event)
        if self._warping then return end

        local cursor = event:location()
        local ok, index, frame = pcall(get_screen, cursor, self.screens)
        if not ok then return end

        -- Left/right edge: intentional warp to adjacent screen.
        if cursor.x == frame.x then
            local left_frame = self.screens[index - 1]
            if left_frame then
                begin_warp(index - 1)
                warp(cursor, { x = left_frame.x2 - self.margin, y = relative_y(cursor.y, frame, left_frame) })
            end
            self._last_index = self._last_index or index
            return
        elseif cursor.x > frame.x2 - 0.5 and cursor.x <= frame.x2 then
            local right_frame = self.screens[index + 1]
            if right_frame then
                begin_warp(index + 1)
                warp(cursor, { x = right_frame.x + self.margin, y = relative_y(cursor.y, frame, right_frame) })
            end
            self._last_index = self._last_index or index
            return
        end

        -- Detect unwanted vertical transition: screen changed without a
        -- horizontal edge warp.  Push cursor back to the previous screen.
        if self._last_index and self._last_index ~= index then
            local prev_frame = self.screens[self._last_index]
            if prev_frame then
                local cy = math.max(prev_frame.y + self.margin, math.min(cursor.y, prev_frame.y2 - self.margin))
                local cx = math.max(prev_frame.x + self.margin, math.min(cursor.x, prev_frame.x2 - self.margin))
                begin_warp(self._last_index)
                warp(cursor, { x = cx, y = cy })
                return
            end
        end

        self._last_index = index
    end):start()

    self.screen_watcher = hs.screen.watcher.new(function()
        self.logger.d("Screen layout change")
        self:stop()
        self:start()
    end):start()
end

--- Stops the WarpMouse spoon.
function WarpMouse:stop()
    self.logger.i("Stopping")

    if _WarpMouseEventTap then
        _WarpMouseEventTap:stop()
        _WarpMouseEventTap = nil
    end

    if self.screen_watcher then
        self.screen_watcher:stop()
        self.screen_watcher = nil
    end

    if self._warp_timer then
        self._warp_timer:stop()
        self._warp_timer = nil
    end

    self.screens = nil
    self._last_index = nil
    self._warping = false
end

return WarpMouse
