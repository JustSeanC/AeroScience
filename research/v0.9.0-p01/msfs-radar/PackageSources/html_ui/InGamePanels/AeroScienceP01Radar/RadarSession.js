(function (exports) {
  "use strict";

  function startRadar(host, name, events) {
    let listener;
    let stopped = false;
    let registered = false;
    let mapId = null;
    let updates = 0;
    let timer;

    function command(operation, ...args) {
      try {
        return Promise.resolve(host.call(operation, ...args)).catch(error => {
          if (!stopped) events.status(operation + " rejected: " + error);
        });
      } catch (error) {
        if (!stopped) events.status(operation + " unavailable: " + error);
        return Promise.resolve();
      }
    }

    function position() {
      if (stopped || mapId === null) return;
      const location = host.location();
      if (location) command("SET_MAP_PARAMS", mapId, location, events.rangeMetres());
    }

    function configure() {
      if (stopped || mapId === null) return;
      const settings = events.settings();
      command("SHOW_MAP_WEATHER", mapId, host.mode(settings.mode), settings.coneDegrees * Math.PI / 180);
      command("SET_MAP_WEATHER_RADAR_PBH", mapId, settings.tiltDegrees * Math.PI / 180, 0, 0);
      command("SET_MAP_WEATHER_RADAR_SCAN_RATE", mapId, settings.scansPerMinute);
      command("SET_MAP_WEATHER_RADAR_STABILIZATION", mapId, settings.stabilize, settings.stabilize);
      position();
    }

    function bound(binder, id) {
      if (stopped || !binder || binder.friendlyName !== name || !Number.isInteger(id)) return;
      if (mapId === id) return;
      mapId = id;
      events.status("Renderer bound. Wait for map updates.");
      command("SHOW_MAP", mapId, true);
      command("SET_MAP_RESOLUTION", mapId, 384, 256);
      configure();
    }

    function changed(id, url) {
      if (stopped || mapId === null || id !== mapId || typeof url !== "string" || !url) return;
      updates++;
      events.frame(url, updates);
    }

    function ready() {
      // Some hosts fire readiness before the registration call has returned.
      Promise.resolve().then(() => {
        if (stopped || registered) return;
        try {
          listener.on("MapBinded", bound);
          listener.on("MapUpdated", changed);
          registered = true;
          listener.trigger("JS_BIND_BINGMAP", name, host.flags);
        } catch (error) {
          try { stop(); } finally { events.status("Map binding unavailable: " + error); }
        }
      });
    }

    function stop() {
      if (stopped) return;
      stopped = true;
      host.clearInterval(timer);
      try {
        if (listener) {
          listener.off("MapBinded", bound);
          listener.off("MapUpdated", changed);
          if (registered) listener.trigger("JS_UNBIND_BINGMAP", name);
        }
      } finally {
        mapId = null;
      }
    }

    listener = host.register(ready);
    timer = host.setInterval(position, 1000);
    return { configure, stop };
  }

  exports.startRadar = startRadar;
})(typeof module === "object" ? module.exports : (window.AeroScienceP01Radar = {}));
