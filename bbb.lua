-- Big Buck Bunny player for a CC:Tweaked Advanced Monitor wall (built for 8 wide x 5 tall)
-- Streams pre-encoded frames + DFPWM audio over HTTP.

------------------------------------------------------------------ settings
local BASE   = "https://raw.githubusercontent.com/Bearable124/bbb/main/"  -- folder holding the bbb_XX.bin files
local VOLUME = 1.0      -- speaker volume, 0.0 to 3.0
local LOOP   = false    -- true = play forever

------------------------------------------------------------------ video format (must match the encoder)
local W, H, FPS = 164, 61, 10       -- characters wide/tall, frames per second
local FPC, CHUNKS, TOTAL = 185, 33, 5965
local FRAME = 48 + 2 * W * H

------------------------------------------------------------------ peripherals
local mon = peripheral.find("monitor")
if not mon then error("No monitor found - is the computer touching it?") end
local spk = peripheral.find("speaker")
mon.setTextScale(0.5)
local mw, mh = mon.getSize()
if mw < W or mh < H then
  error(("Monitor is %dx%d characters, need at least %dx%d (8 wide x 5 tall)"):format(mw, mh, W, H))
end
local ox, oy = math.floor((mw - W) / 2) + 1, math.floor((mh - H) / 2) + 1
local win = window.create(mon, ox, oy, W, H, false)

-- colour byte (fg<<4 | bg) -> blit hex characters
local HEX = "0123456789abcdef"
local FG, BG = {}, {}
for b = 0, 255 do
  local c = string.char(b)
  local f, g = math.floor(b / 16), b % 16
  FG[c], BG[c] = HEX:sub(f + 1, f + 1), HEX:sub(g + 1, g + 1)
end

local function resetPalette()
  for k = 0, 15 do mon.setPaletteColour(2 ^ k, term.nativePaletteColour(2 ^ k)) end
end

local function status(msg)
  resetPalette()
  mon.setBackgroundColour(colours.black); mon.setTextColour(colours.white); mon.clear()
  mon.setCursorPos(math.max(1, math.floor((mw - #msg) / 2) + 1), math.floor(mh / 2))
  mon.write(msg)
end

local function fetch(name)
  for attempt = 1, 3 do
    local h, err = http.get({ url = BASE .. name, binary = true })
    if h then
      local data = h.readAll(); h.close()
      if data and #data > 0 then return data end
    end
    print(("Download of %s failed (%s), retry %d"):format(name, tostring(err), attempt))
    sleep(2)
  end
  error("Could not download " .. BASE .. name)
end

local function draw(d, i)
  local p = i * FRAME
  for k = 0, 15 do
    local r, g, b = d:byte(p + 1, p + 3)
    win.setPaletteColour(2 ^ k, r / 255, g / 255, b / 255)
    p = p + 3
  end
  for row = 1, H do
    local col = d:sub(p + W + 1, p + 2 * W)
    win.setCursorPos(1, row)
    win.blit(d:sub(p + 1, p + W), (col:gsub(".", FG)), (col:gsub(".", BG)))
    p = p + 2 * W
  end
  win.setVisible(true)   -- pushes palette + all rows to the monitor at once
  win.setVisible(false)
end

local function play()
  local chunks, cur, buffering = {}, 0, false

  status("Loading Big Buck Bunny...")
  local audio = spk and fetch("bbb.dfpwm") or nil
  chunks[0] = fetch("bbb_00.bin")
  mon.setBackgroundColour(colours.black); mon.clear()

  local function loader()
    for i = 1, CHUNKS - 1 do
      while i - cur > 1 do os.pullEvent("bbb_next") end   -- keep one chunk ahead
      chunks[i] = fetch(("bbb_%02d.bin"):format(i))
      os.queueEvent("bbb_loaded")
    end
  end

  local start = os.epoch("utc")

  local function video()
    local last = -1
    while true do
      local f = math.floor((os.epoch("utc") - start) * FPS / 1000)
      if f >= TOTAL then return end
      if f ~= last then
        local ci = math.floor(f / FPC)
        if ci ~= cur then chunks[cur] = nil; cur = ci; os.queueEvent("bbb_next") end
        if not chunks[ci] then
          buffering = true
          local t0 = os.epoch("utc")
          repeat os.pullEvent("bbb_loaded") until chunks[ci]
          start = start + (os.epoch("utc") - t0)
          buffering = false
        else
          draw(chunks[ci], f % FPC)
          last = f
        end
      end
      sleep(0)
    end
  end

  local function sound()
    if not audio then return end
    local dec = require("cc.audio.dfpwm").make_decoder()
    for i = 1, #audio, 16 * 1024 do
      while buffering do sleep(0.05) end
      local buf = dec(audio:sub(i, i + 16 * 1024 - 1))
      while not spk.playAudio(buf, VOLUME) do os.pullEvent("speaker_audio_empty") end
    end
  end

  parallel.waitForAll(video, sound, loader)
end

repeat
  local ok, err = pcall(play)
  if not ok then status("Error - see computer"); print(err); return end
until not LOOP
status("The End")
sleep(3)
resetPalette()
mon.setBackgroundColour(colours.black); mon.clear()
