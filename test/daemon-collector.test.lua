-- The collector's connectivity probe and crash watch (src/lib/mudimodemd/collector.lua) through a
-- redial and a first modem crash, with a fake netifd, ping and dump directory. Both cases come
-- from a 4.10.0 box (2026-12-25): a band change takes modem_cpu down for ~11 s and brings it back
-- on another rmnet_dataN, and a modem that has never crashed has no dump directory at all. The
-- same code end to end on the emulated bus: test/collectd-emu.test.py.
-- Runs under the host's lua5.1, the router's lua and eco.
local dir = (arg and arg[0] and arg[0]:match("^(.*)/[^/]*$") or ".") .. "/../src/lib/"
package.path = dir .. "?.lua;" .. package.path

local n = 0
local function eq(a, b, what)
  n = n + 1
  if a ~= b then error(string.format("%s: got %s, want %s", what, tostring(a), tostring(b)), 2) end
end

-- ---- fakes ----------------------------------------------------------------------------------
local clock = 1000                                          -- wall clock, s
local dump_dir = nil                                        -- nil = the directory does not exist
local alive = {}                                            -- device -> does ping get a reply?
local pinged = {}
package.loaded["eco.time"] = { now = function() return clock end, sleep = function() end }
package.loaded["eco.file"] = {
  access = function() return dump_dir ~= nil end,
  dir = function()
    local i = 0
    return function() i = i + 1; local e = dump_dir[i]; if e then return e, { mtime = 7, size = 1 } end end
  end,
}
package.loaded["mudimodemd.tasks"] = { run = function(argv)
  if argv[1] ~= "ping" then return "9.9.9.9" end            -- uci get ... track_ip
  pinged[#pinged + 1] = argv[3]
  return alive[argv[3]] and "64 bytes from 9.9.9.9: seq=0 ttl=57 time=20.0 ms" or ""
end }
local collector = require "mudimodemd.collector"

local tmp = os.getenv("MM_TMP") or (os.tmpname() .. ".d")
os.execute("mkdir -p '" .. tmp .. "'")
local function put(path, body)
  local f = assert(io.open(path, "w")); f:write(body); f:close()
end

local iface, lookups                                        -- what netifd says; how often it was asked
local conn = { call = function(_, obj, method)
  if obj ~= "network.interface" or method ~= "dump" then return nil end
  lookups = lookups + 1
  return { interface = { { interface = "modem_cpu", proto = "rmnet", up = iface ~= nil, l3_device = iface } } }
end }
local events
local function new()
  local cfg = collector.config()
  cfg.ping, cfg.crash_seen, cfg.net_sysfs, cfg.link_targets = "ping", tmp .. "/crash-seen", tmp .. "/net", nil
  cfg.netdev_interval, cfg.link_fail_after = 60, 2
  os.remove(cfg.crash_seen)
  events, lookups, pinged, iface, alive = {}, 0, {}, "rmnet_data0", { rmnet_data0 = true, rmnet_data1 = true }
  return collector.new(conn, cfg, function() end, function(_, label, detail, extra)
    events[#events + 1] = { label = label, detail = detail, extra = extra }
  end), cfg
end
local function probe(c) clock = clock + 10; return c.probe() end

-- ---- a steady link: one lookup serves many probes -------------------------------------------
local c, cfg = new()
eq(probe(c), 20, "a reply"); probe(c); probe(c)
eq(c.state.link, "up", "up"); eq(lookups, 1, "an up interface is looked up per netdev_interval")

-- ---- a redial seen while it is down: back at the next probe, no made-up outage ----------------
iface, cfg.netdev_interval = nil, 0                         -- the lookup falls into the 11 s gap
eq(probe(c), nil, "interface down: nothing sent")
iface, cfg.netdev_interval = "rmnet_data1", 60              -- 10 s later it is up again
eq(probe(c), 20, "a down interface is looked up again, not remembered as down")
eq(pinged[#pinged], "rmnet_data1", "on its new device")
eq(#events, 0, "one miss is no outage")

-- ---- a redial between two probes: the remembered device is gone ------------------------------
c = new(); probe(c)
iface, alive.rmnet_data0 = "rmnet_data1", false
eq(probe(c), false, "the old device gives no reply")
eq(probe(c), 20, "a miss makes the next probe use the current device")
eq(pinged[#pinged], "rmnet_data1", "the current device"); eq(#events, 0, "no outage")

-- ---- a real outage keeps its reason, start and length ----------------------------------------
c = new(); probe(c)
iface = nil; alive.rmnet_data0 = false
probe(c); local first = clock * 1000
probe(c); probe(c)
eq(#events, 1, "one event"); eq(events[1].label, "Offline", "Offline")
eq(events[1].detail, "Cellular interface down", "the reason is what netifd says now")
eq(events[1].extra.from, first, "from the first miss")
iface, alive.rmnet_data0 = "rmnet_data0", true
probe(c)
eq(events[2] and events[2].label, "Back online", "back at the first probe after it returned")
eq(events[2].extra.secs, 30, "its length")

-- ---- up, but nothing gets through --------------------------------------------------------------
c = new(); probe(c); alive.rmnet_data0 = false
eq(probe(c), false, "sent, no reply"); probe(c)
eq(events[1] and events[1].detail, "No reply to ping", "the interface is up"); eq(c.state.link_lost, 2, "both count as lost")

-- ---- throughput: a released device is dropped at the next tick ---------------------------------
c, cfg = new()
for i, dev in ipairs({ "rmnet_data0", "rmnet_data1" }) do
  os.execute("mkdir -p '" .. cfg.net_sysfs .. "/" .. dev .. "/statistics'")
  put(cfg.net_sysfs .. "/" .. dev .. "/statistics/rx_bytes", tostring(i * 1000))
  put(cfg.net_sysfs .. "/" .. dev .. "/statistics/tx_bytes", tostring(i * 1000))
  put(cfg.net_sysfs .. "/" .. dev .. "/operstate", "unknown\n")
end
c.throughput(); c.throughput()
eq(lookups, 1, "'unknown' is a working rmnet device: no lookup per tick")
iface = "rmnet_data1"; put(cfg.net_sysfs .. "/rmnet_data0/operstate", "down\n")
eq(c.throughput(), nil, "no rate across the change"); eq(lookups, 2, "looked up again")
c.throughput(); eq(lookups, 2, "and remembered")

-- ---- modem crash: the first one counts -----------------------------------------------------------
c = new(); dump_dir = nil
c.crash_tick(); c.crash_tick()
eq(c.state.modem_crashes, 0, "never crashed")
dump_dir = { "ramdump_modem.elf" }
c.crash_tick(); c.crash_tick()
eq(c.state.modem_crashes, 1, "GL creates the directory with the first dump: one crash")
eq(events[1] and events[1].label, "Modem crash", "and one event"); eq(#events, 1, "only one")
c = new()                                                   -- a reboot: the old dump is still there
c.crash_tick(); eq(c.state.modem_crashes, 0, "a dump from before is only remembered")
dump_dir = { "ramdump_modem.elf", "ramdump_modem2.elf" }
c.crash_tick(); eq(c.state.modem_crashes, 1, "the next one counts")

print(string.format("daemon-collector: %d checks OK", n))
