(function () {
  "use strict";

  class AeroScienceP01RadarPanel extends TemplateElement {
    connectedCallback() {
      super.connectedCallback();
      const find = id => this.querySelector("#" + id);
      const frame = find("frame");
      const status = text => { find("status").textContent = text; };
      let session;
      const stop = () => {
        try { if (session) session.stop(); }
        finally {
          session = null;
          frame.removeAttribute("src");
          status("Renderer stopped.");
        }
      };
      this.stopRadar = stop;
      this.onRadarVisibility = () => { if (document.hidden) stop(); };
      window.addEventListener("pagehide", stop);
      document.addEventListener("visibilitychange", this.onRadarVisibility);
      find("stop").onclick = stop;
      find("start").onclick = () => {
        if (session) return;
        const modes = typeof EWeatherRadar !== "undefined" ? EWeatherRadar : null;
        if (!modes || typeof RegisterViewListener !== "function" || typeof Coherent === "undefined" ||
            typeof LatLong === "undefined" || typeof SimVar === "undefined" || typeof BingMapsFlags === "undefined" ||
            !Number.isInteger(BingMapsFlags.FL_BINGMAP_REF_PLANE)) {
          status("Required public map bindings are unavailable in this toolbar host.");
          return;
        }
        const name = "AeroScience-P01-Radar-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2);
        const start = performance.now();
        status("Waiting for map listener.");
        find("counts").textContent = "Updates 0";
        try {
          session = window.AeroScienceP01Radar.startRadar({
            register: ready => RegisterViewListener("JS_LISTENER_MAPS", ready),
            call: (operation, ...args) => Coherent.call(operation, ...args),
            mode: mode => modes[mode],
            flags: BingMapsFlags.FL_BINGMAP_REF_PLANE,
            location: () => {
              const latitude = SimVar.GetSimVarValue("PLANE LATITUDE", "degrees");
              const longitude = SimVar.GetSimVarValue("PLANE LONGITUDE", "degrees");
              return Number.isFinite(latitude) && Number.isFinite(longitude) ? new LatLong(latitude, longitude) : null;
            },
            setInterval: (callback, ms) => window.setInterval(callback, ms),
            clearInterval: timer => window.clearInterval(timer)
          }, name, {
            settings: () => ({
              mode: find("mode").value,
              coneDegrees: Number(find("cone").value),
              tiltDegrees: Number(find("tilt").value),
              scansPerMinute: Number(find("scan").value),
              stabilize: find("stabilize").checked
            }),
            status,
            frame: (url, count) => {
              if (frame.getAttribute("src") !== url) frame.src = url;
              if (count === 1 || count % 10 === 0) {
                find("counts").textContent = "Updates " + count + " over " +
                  ((performance.now() - start) / 1000).toFixed(1) + " s";
              }
            },
            rangeMetres: () => Number(find("range").value) * 1852
          });
        } catch (error) {
          status("Map startup failed: " + error);
        }
      };
      for (const id of ["mode", "range", "tilt", "cone", "scan", "stabilize"]) {
        find(id).onchange = () => { if (session) session.configure(); };
      }
    }

    disconnectedCallback() {
      if (this.stopRadar) {
        window.removeEventListener("pagehide", this.stopRadar);
        document.removeEventListener("visibilitychange", this.onRadarVisibility);
        this.stopRadar();
      }
      if (super.disconnectedCallback) super.disconnectedCallback();
    }
  }

  window.customElements.define("ingamepanel-aeroscience-p01-radar", AeroScienceP01RadarPanel);
})();
