const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { test } = require("node:test");
const vm = require("node:vm");
const filename = path.join(__dirname, "PackageSources/html_ui/InGamePanels/AeroScienceP01Radar/RadarSession.js");
const classicScript = { exports: {} };
vm.runInNewContext(fs.readFileSync(filename, "utf8"), { module: classicScript }, { filename });
const { startRadar } = classicScript.exports;

function fixture(synchronous = false) {
  const events = new Map();
  const triggers = [];
  const calls = [];
  const updates = [];
  const statuses = [];
  const timers = new Map();
  const settings = { mode: "TOPVIEW", coneDegrees: 60, tiltDegrees: -5, scansPerMinute: 12, stabilize: true };
  let registration;
  const listener = {
    on: (event, handler) => events.set(event, handler),
    off: (event, handler) => { if (events.get(event) === handler) events.delete(event); },
    trigger: (...args) => triggers.push(args)
  };
  const host = {
    register: ready => { registration = ready; if (synchronous) ready(); return listener; },
    call: (...args) => calls.push(args),
    mode: name => ["OFF", "TOPVIEW", "HORIZONTAL", "VERTICAL"].indexOf(name),
    flags: 1,
    setInterval: (callback, ms) => { timers.set(ms, callback); return ms; },
    clearInterval: timer => timers.delete(timer),
    location: () => ({ latitude: 24, longitude: -79 })
  };
  const start = (id = "experiment-only") => startRadar(host, id, {
    settings: () => settings,
    rangeMetres: () => 50 * 1852,
    frame: (...args) => updates.push(args),
    status: value => statuses.push(value)
  });
  return { start, settings, events, triggers, calls, timers, updates, statuses, host, ready: () => registration() };
}

test("a synchronous host binds once and accepts only its own renderer", async () => {
  const f = fixture(true);
  f.start();
  f.ready();
  await Promise.resolve();
  assert.deepEqual(f.triggers, [["JS_BIND_BINGMAP", "experiment-only", 1]]);
  f.events.get("MapBinded")({ friendlyName: "other" }, 9);
  assert.equal(f.calls.length, 0);
  f.events.get("MapBinded")({ friendlyName: "experiment-only" }, 12);
  const frame = f.events.get("MapUpdated");
  frame(9, "other");
  frame(12, "native-frame");
  assert.deepEqual(f.updates, [["native-frame", 1]]);
});

test("range, cone, tilt and scan settings translate to documented renderer inputs", async () => {
  const f = fixture();
  const session = f.start();
  f.ready();
  await Promise.resolve();
  f.events.get("MapBinded")({ friendlyName: "experiment-only" }, 12);
  assert.deepEqual(f.calls.slice(0, 4), [
    ["SHOW_MAP", 12, true],
    ["SET_MAP_RESOLUTION", 12, 384, 256],
    ["SHOW_MAP_WEATHER", 12, 1, Math.PI / 3],
    ["SET_MAP_WEATHER_RADAR_PBH", 12, -5 * Math.PI / 180, 0, 0]
  ]);
  assert.deepEqual(f.calls.slice(4), [
    ["SET_MAP_WEATHER_RADAR_SCAN_RATE", 12, 12],
    ["SET_MAP_WEATHER_RADAR_STABILIZATION", 12, true, true],
    ["SET_MAP_PARAMS", 12, { latitude: 24, longitude: -79 }, 92600]
  ]);
  f.settings.mode = "VERTICAL";
  f.settings.coneDegrees = 90;
  session.configure();
  assert.deepEqual(f.calls[7], ["SHOW_MAP_WEATHER", 12, 3, Math.PI / 2]);
});

test("stop is idempotent, ignores late frames, and permits a new renderer", async () => {
  const f = fixture(true);
  const session = f.start();
  await Promise.resolve();
  f.events.get("MapBinded")({ friendlyName: "experiment-only" }, 12);
  const frame = f.events.get("MapUpdated");
  session.stop();
  session.stop();
  frame(12, "late");
  assert.equal(f.timers.size, 0);
  assert.equal(f.events.size, 0);
  assert.equal(f.updates.length, 0);
  assert.deepEqual(f.triggers[1], ["JS_UNBIND_BINGMAP", "experiment-only"]);
  f.start("second-experiment");
  await Promise.resolve();
  assert.deepEqual(f.triggers[2], ["JS_BIND_BINGMAP", "second-experiment", 1]);
});

test("stopping before readiness leaves neither a binding nor a timer", async () => {
  const f = fixture();
  f.start().stop();
  f.ready();
  await Promise.resolve();
  assert.equal(f.timers.size, 0);
  assert.equal(f.events.size, 0);
  assert.equal(f.triggers.length, 0);
});
