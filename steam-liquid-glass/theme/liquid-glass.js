/* Liquid Glass for Steam: runtime.
 *
 * Evaluated in Steam's SharedJSContext, which owns every UI window (main window,
 * menus, dialogs) through g_PopupManager. We style each window's document from
 * here, and hook popup creation so new windows are themed the moment they open.
 * Re-evaluating this file tears down the previous instance first (hot reload).
 */
(function (CSS_TEXT, CONFIG, VERSION) {
  "use strict";

  const prev = window.__liquidGlass;
  if (prev && prev.remove) prev.remove();

  const SEL = {
    heroImg: "{{HeaderBackgroundImage}} {{ImgContainer}} img, {{HeaderBackgroundImage}} img:not({{ImgBlur}})",
    capsule: "{{LibraryItemBox}}",
    firstCapsuleImg: "{{ShowcaseGrid}} {{LibraryItemBox}} img",
    superNav: "{{SuperNav}}",
    superNavItem: "{{SuperNavMenu}}",
    superNavSelected: "{{SuperNavMenu}}{{Selected~SuperNavMenu}}",
    browser: "{{BrowserWrapper~URLBar}}",
    dock: "{{BottomBar~BottomBarContainer}}",
    downloads: "{{DownloadStatus~BottomBarContainer}}",
    titleControls: "{{TitleBarControls}}",
    urlBar: "{{URLBar~BrowserWrapper~URLBarText}}",
    // Surfaces whose background includes var(--lg-sheen); mirrors the CSS.
    sheen: [
      "{{Container~GameListHomeAndSearch}}", "{{UpdatesContainer}}", "{{BottomBar~BottomBarContainer}}",
      "{{PlayBar~Glassy}}{{Glassy}}", "{{AppDetailsSectionContainer}}", "{{Alert~ActionAlert}}",
      "{{Showcase~ShowcaseHeader}}", ".DialogContent", ".DialogButton", "{{HomeBox}} a",
      "{{TitleBarControls}} :is({{Button~AnnouncementsButton}}, {{AccountMenu}}, {{Button~GamepadUIToggle}})",
    ].join(","),
    lensTargets: "{{PlayBar~Glassy}}{{Glassy}}, {{BottomBar~BottomBarContainer}}",
    ripple: [
      ".DialogButton", ".contextMenuItem", "{{RootMenuButton}}", "{{SuperNavMenu}}", "{{PlayButtonContainer}}",
      "{{BottomBar~BottomBarContainer}} > div", "{{HomeBox}}", "{{CollectionsButton}}",
      "{{Container~GameIcon~Uninstalled}}", "{{AlertButton}}", "{{TitleBarControls}} .Focusable", "#lg-downloads",
      "{{LinkInner}}", ".title-area-icon",
    ].join(","),
  };

  // Per-blob drift: [x frequency, y frequency, x amplitude (vmax), y amplitude (vmax)].
  const DRIFT = [[0.071, 0.053, 14, 10], [0.049, 0.067, 16, 12], [0.059, 0.043, 18, 9], [0.037, 0.061, 12, 14]];
  const DEFAULT_PALETTE = ["#4f7cff", "#a24dff", "#19c6d1", "#ff6a4d"];
  const LG = {
    version: VERSION,
    config: CONFIG,
    windows: new Map(),           // Window -> cleanup()
    palette: DEFAULT_PALETTE,
    art: null,                    // URL currently shown on the ambient canvas
    hoverArt: null,
    paletteCache: new Map(),
    removed: false,
  };
  window.__liquidGlass = LG;

  /* ------------------------------------------------------------ utilities */

  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

  function rgbToHsl(r, g, b) {
    r /= 255; g /= 255; b /= 255;
    const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2;
    if (max === min) return [0, 0, l];
    const d = max - min;
    const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
    let h;
    if (max === r) h = (g - b) / d + (g < b ? 6 : 0);
    else if (max === g) h = (b - r) / d + 2;
    else h = (r - g) / d + 4;
    return [h * 60, s, l];
  }

  const hsl = (h, s, l) => `hsl(${Math.round(((h % 360) + 360) % 360)} ${Math.round(s * 100)}% ${Math.round(l * 100)}%)`;

  /* -------------------------------------------- palette from game artwork */

  function loadImage(url) {
    return new Promise((resolve, reject) => {
      const img = new Image();
      const timer = setTimeout(() => reject(new Error("timeout")), 6000);
      img.onload = () => { clearTimeout(timer); resolve(img); };
      img.onerror = () => { clearTimeout(timer); reject(new Error("load failed")); };
      if (!url.startsWith(location.origin)) img.crossOrigin = "anonymous";
      img.src = url;
    });
  }

  async function extractPalette(url) {
    if (LG.paletteCache.has(url)) return LG.paletteCache.get(url);
    const img = await loadImage(url);
    const N = 40;
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = N;
    const ctx = canvas.getContext("2d", { willReadFrequently: true });
    ctx.drawImage(img, 0, 0, N, N);
    const data = ctx.getImageData(0, 0, N, N).data;

    // Hue histogram weighted by "vividness"; muddy and near-grey pixels count little.
    const BUCKETS = 18;
    const buckets = Array.from({ length: BUCKETS }, () => ({ w: 0, h: 0, s: 0, l: 0 }));
    for (let i = 0; i < data.length; i += 4) {
      const [h, s, l] = rgbToHsl(data[i], data[i + 1], data[i + 2]);
      if (l < 0.08 || l > 0.94) continue;
      const w = s * s * (1 - Math.abs(l - 0.5) * 1.6);
      if (w <= 0.01) continue;
      const b = buckets[Math.floor(h / (360 / BUCKETS)) % BUCKETS];
      // Accumulate hue as a vector-free running mean; buckets are narrow enough.
      b.h += h * w; b.s += s * w; b.l += l * w; b.w += w;
    }
    const ranked = buckets.filter((b) => b.w > 0)
      .map((b) => ({ h: b.h / b.w, s: b.s / b.w, l: b.l / b.w, w: b.w }))
      .sort((a, b) => b.w - a.w);

    const hueDist = (a, b) => { const d = Math.abs(a - b) % 360; return Math.min(d, 360 - d); };
    // Keep only colors that are a real presence in the art, and visibly distinct
    // from each other; single-hue art otherwise yields four shades of one color.
    const total = ranked.reduce((n, c) => n + c.w, 0) || 1;
    const picked = [];
    for (const c of ranked) {
      if (picked.length && c.w / total < 0.04) break;
      if (picked.every((p) => hueDist(p.h, c.h) > 42)) picked.push(c);
      if (picked.length === 4) break;
    }
    if (!picked.length) picked.push({ h: 220, s: 0.6, l: 0.5 });
    // Fill missing slots with analogous and split-complementary hues of the dominant one.
    const base = picked[0];
    for (const shift of [48, -56, 150, -150]) {
      if (picked.length >= 4) break;
      const h = (base.h + shift + 360) % 360;
      if (picked.every((p) => hueDist(p.h, h) > 30)) picked.push({ h, s: base.s, l: base.l });
    }

    const palette = picked.map((c) => hsl(c.h, clamp(c.s * 1.15, 0.45, 0.82), clamp(c.l, 0.5, 0.62)));
    LG.paletteCache.set(url, palette);
    return palette;
  }

  function applyPalette(palette) {
    LG.palette = palette;
    for (const win of LG.windows.keys()) paintPalette(win.document);
  }

  function paintPalette(doc) {
    if (!doc || !doc.documentElement) return;
    const p = LG.config.palette || LG.palette;
    const st = doc.documentElement.style;
    st.setProperty("--lg-c1", p[0]);
    st.setProperty("--lg-c2", p[1]);
    st.setProperty("--lg-c3", p[2]);
    st.setProperty("--lg-c4", p[3]);
    st.setProperty("--lg-accent", LG.config.accent || p[0]);
  }

  let artToken = 0;
  async function setArt(url) {
    if (url === LG.art) return;
    LG.art = url;
    const token = ++artToken;
    for (const win of LG.windows.keys()) showArt(win.document, url);
    if (!LG.config.dynamicColor) return;
    if (!url) return applyPalette(DEFAULT_PALETTE);
    try {
      const palette = await extractPalette(url);
      if (token === artToken) applyPalette(palette);
    } catch (e) {
      // Cross-origin or broken art: keep the current palette.
    }
  }

  function showArt(doc, url) {
    const amb = doc.getElementById("lg-ambient");
    if (!amb) return;
    const layers = amb.querySelectorAll(".lg-art");
    const current = amb.querySelector(".lg-art.lg-on");
    const next = layers[0] === current ? layers[1] : layers[0];
    if (current) current.classList.remove("lg-on");
    if (!url) return;
    next.style.backgroundImage = `url("${url.replace(/"/g, '\\"')}")`;
    // Let the new image decode before fading it in.
    const probe = new doc.defaultView.Image();
    probe.onload = probe.onerror = () => { if (LG.art === url) next.classList.add("lg-on"); };
    probe.src = url;
  }

  /* -------------------------------------------- refraction (SVG lens maps) */

  // A displacement map for a rounded rectangle: near the rim, pixels sample the
  // backdrop from further *in* along the edge normal, so the bevel magnifies and
  // bends the content toward the edge like thick glass. Sampling outward instead
  // reads outside the element, where Chromium clamps and smears the edge pixels.
  function lensMapURL(doc, w, h, radius, bezel) {
    const c = doc.createElement("canvas");
    c.width = w; c.height = h;
    const ctx = c.getContext("2d");
    const img = ctx.createImageData(w, h);
    const hw = w / 2, hh = h / 2, r = Math.min(radius, hw, hh);
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const px = x + 0.5 - hw, py = y + 0.5 - hh;
        const qx = Math.abs(px) - (hw - r), qy = Math.abs(py) - (hh - r);
        let nx, ny, dist;
        if (qx > 0 && qy > 0) {
          const len = Math.hypot(qx, qy);
          dist = len - r; nx = qx / len; ny = qy / len;
        } else if (qx > qy) {
          dist = qx - r; nx = 1; ny = 0;
        } else {
          dist = qy - r; nx = 0; ny = 1;
        }
        nx *= Math.sign(px) || 1; ny *= Math.sign(py) || 1;
        const inside = -dist;
        let mag = 0;
        if (inside > 0 && inside < bezel) {
          const t = 1 - inside / bezel;              // 1 at the rim, 0 at the bezel's inner edge
          mag = 1 - Math.sqrt(1 - t * t);            // circular bevel profile
        }
        const i = (y * w + x) * 4;
        img.data[i] = 128 - nx * mag * 127;
        img.data[i + 1] = 128 - ny * mag * 127;
        img.data[i + 2] = 128;
        img.data[i + 3] = 255;
      }
    }
    ctx.putImageData(img, 0, 0);
    return c.toDataURL();
  }

  const SVGNS = "http://www.w3.org/2000/svg";

  function ensureSvg(doc) {
    let svg = doc.getElementById("lg-svg");
    if (svg) return svg;
    svg = doc.createElementNS(SVGNS, "svg");
    svg.id = "lg-svg";
    svg.setAttribute("width", "0");
    svg.setAttribute("height", "0");
    svg.style.cssText = "position:absolute;width:0;height:0;overflow:hidden;pointer-events:none";
    // Generic "liquid" warp for shapes whose size is always changing.
    svg.innerHTML = `
      <filter id="lg-liquid" x="0" y="0" width="100%" height="100%" color-interpolation-filters="sRGB">
        <feTurbulence type="fractalNoise" baseFrequency="0.018 0.05" numOctaves="2" seed="11" result="n"/>
        <feGaussianBlur in="n" stdDeviation="1.5" result="soft"/>
        <feDisplacementMap in="SourceGraphic" in2="soft" scale="14" xChannelSelector="R" yChannelSelector="G"/>
      </filter>`;
    doc.body.appendChild(svg);
    return svg;
  }

  function lensFilter(doc, w, h, radius, opts = {}) {
    w = Math.round(w); h = Math.round(h);
    if (w < 8 || h < 8) return null;
    const bezel = opts.bezel || Math.min(18, h / 2.2);
    const scale = opts.scale || 26;
    const id = `lg-lens-${w}x${h}-${Math.round(radius)}`;
    if (!doc.getElementById(id)) {
      const svg = ensureSvg(doc);
      const f = doc.createElementNS(SVGNS, "filter");
      f.id = id;
      for (const [k, v] of Object.entries({ x: 0, y: 0, width: w, height: h, filterUnits: "userSpaceOnUse", primitiveUnits: "userSpaceOnUse", "color-interpolation-filters": "sRGB" })) f.setAttribute(k, v);
      f.innerHTML = `
        <feImage href="${lensMapURL(doc, w, h, radius, bezel)}" x="0" y="0" width="${w}" height="${h}" preserveAspectRatio="none" result="map"/>
        <feDisplacementMap in="SourceGraphic" in2="map" scale="${scale}" xChannelSelector="R" yChannelSelector="G" result="bent"/>
        <feColorMatrix in="bent" type="saturate" values="1.35"/>`;
      svg.appendChild(f);
      // Keep the number of cached maps bounded while windows are being resized.
      const lenses = svg.querySelectorAll("filter[id^='lg-lens-']");
      if (lenses.length > 24) lenses[0].remove();
    }
    return `url(#${id})`;
  }

  function lensify(el, opts = {}) {
    if (el.__lgLens) return;
    const win = el.ownerDocument.defaultView;
    let timer = 0;
    const apply = () => {
      if (!LG.config.refraction || !LG.config.blur) { el.style.removeProperty("backdrop-filter"); return; }
      const r = el.getBoundingClientRect();
      const radius = parseFloat(win.getComputedStyle(el).borderTopLeftRadius) || 16;
      const url = lensFilter(el.ownerDocument, r.width, r.height, radius, opts);
      if (url) el.style.setProperty("backdrop-filter", `${url} blur(${opts.blur ?? 18}px) saturate(190%) brightness(1.05)`, "important");
    };
    const ro = new win.ResizeObserver(() => { win.clearTimeout(timer); timer = win.setTimeout(apply, 120); });
    ro.observe(el);
    el.__lgLens = () => { ro.disconnect(); el.style.removeProperty("backdrop-filter"); delete el.__lgLens; };
    apply();
  }

  /* ------------------------------------------------ liquid navigation pill */

  function createNavPill(doc) {
    const win = doc.defaultView;
    const pill = doc.createElement("div");
    pill.id = "lg-navpill";
    const s = { x: 0, w: 0, vx: 0, vw: 0, tx: 0, tw: 0, init: false, raf: 0, last: 0, hover: null, lensKey: "" };

    // Measure the label's glyphs, not the item: Steam pads items unevenly (room for
    // its old underline), which would push the text off-center inside the pill.
    function target(nav) {
      const item = s.hover || nav.querySelector(SEL.superNavSelected);
      if (!item) return null;
      const range = doc.createRange();
      range.selectNodeContents(item);
      let b = range.getBoundingClientRect();
      if (!b.width) b = item.getBoundingClientRect();
      const a = nav.getBoundingClientRect();
      const PAD_X = 14, H = Math.min(a.height - 2, b.height + 10);
      return { x: b.left - a.left - PAD_X, w: b.width + PAD_X * 2, y: b.top - a.top + b.height / 2 - H / 2, h: H };
    }

    function step(now) {
      const dt = Math.min(0.032, (now - (s.last || now)) / 1000) || 0.016;
      s.last = now;
      // Under-damped spring: overshoots slightly, the way a liquid blob settles.
      const k = 320, d = 22;
      s.vx += (k * (s.tx - s.x) - d * s.vx) * dt;
      s.vw += (k * (s.tw - s.w) - d * s.vw) * dt;
      s.x += s.vx * dt;
      s.w += s.vw * dt;
      const stretch = clamp(Math.abs(s.vx) / 2600, 0, 0.32);
      pill.style.width = `${Math.max(10, s.w)}px`;
      pill.style.transform = `translateX(${s.x}px) scale(${1 + stretch * 0.35}, ${1 - stretch * 0.45})`;
      const settled = Math.abs(s.tx - s.x) < 0.3 && Math.abs(s.vx) < 2 && Math.abs(s.tw - s.w) < 0.3 && Math.abs(s.vw) < 2;
      if (settled) {
        s.raf = 0; s.last = 0;
        pill.style.transform = `translateX(${s.tx}px)`;
        pill.style.width = `${s.tw}px`;
        refractPill();
        return;
      }
      if (s.lensKey) { s.lensKey = ""; pill.style.removeProperty("backdrop-filter"); }
      s.raf = win.requestAnimationFrame(step);
    }

    // The exact lens map is size-specific, so it's only applied once the pill rests;
    // while moving, the CSS fallback (turbulent liquid warp) is used.
    function refractPill() {
      if (!LG.config.refraction || !LG.config.blur) return;
      const h = pill.getBoundingClientRect().height;
      const key = `${Math.round(s.tw)}x${Math.round(h)}`;
      if (key === s.lensKey) return;
      s.lensKey = key;
      const url = lensFilter(doc, s.tw, h, h / 2, { bezel: h / 2.6, scale: 12 });
      if (url) pill.style.setProperty("backdrop-filter", `${url} blur(2px) saturate(220%) brightness(1.15)`);
    }

    function update() {
      const nav = doc.querySelector(SEL.superNav);
      if (!nav) return;
      if (pill.parentNode !== nav) nav.appendChild(pill);
      const t = target(nav);
      if (!t) { pill.classList.remove("lg-on"); return; }
      s.tx = t.x; s.tw = t.w;
      pill.style.top = `${t.y}px`;
      pill.style.height = `${t.h}px`;
      if (!s.init || !LG.config.motion) {
        s.init = true; s.x = s.tx; s.w = s.tw;
        pill.style.width = `${s.w}px`;
        pill.style.transform = `translateX(${s.x}px)`;
        win.requestAnimationFrame(() => { pill.classList.add("lg-on"); refractPill(); });
        return;
      }
      if (!s.raf) s.raf = win.requestAnimationFrame(step);
    }

    function onOver(e) {
      const item = e.target.closest && e.target.closest(SEL.superNavItem);
      if (item === s.hover) return;
      if (item || !e.target.closest(SEL.superNav)) { s.hover = item; update(); }
    }

    doc.addEventListener("pointerover", onOver, true);
    win.addEventListener("resize", update);
    update();
    return {
      update,
      destroy() {
        doc.removeEventListener("pointerover", onOver, true);
        win.removeEventListener("resize", update);
        if (s.raf) win.cancelAnimationFrame(s.raf);
        pill.remove();
      },
    };
  }

  /* ---------------------------------------------------------- per window */

  function isMenu(popup, doc) {
    return /^contextmenu_/.test(popup?.m_strName || "") || doc.body.classList.contains("ContextMenuPopupBody");
  }

  function setupWindow(win, popup) {
    if (LG.removed || !win || win.closed) return;
    const doc = win.document;
    if (!doc || !doc.body || !doc.head) {
      // Fresh popups get their body a tick after creation.
      const tries = (win.__lgTries = (win.__lgTries || 0) + 1);
      if (tries < 60) setTimeout(() => setupWindow(win, popup), 50);
      return;
    }
    if (LG.windows.has(win)) LG.windows.get(win)();
    const cleanups = [];
    const root = doc.documentElement;
    const menu = isMenu(popup, doc);

    root.classList.add("lg");
    root.classList.toggle("lg-still", !LG.config.motion);
    root.classList.toggle("lg-autohide", LG.config.autohideDock !== false);
    root.classList.toggle("lg-no-blur", !LG.config.blur);
    cleanups.push(() => root.classList.remove("lg", "lg-still", "lg-no-blur", "lg-paused", "lg-autohide", "lg-has-topart"));

    const style = doc.createElement("style");
    style.id = "lg-style";
    style.textContent = CSS_TEXT;
    doc.head.appendChild(style);
    cleanups.push(() => style.remove());
    paintPalette(doc);
    cleanups.push(() => ["--lg-c1", "--lg-c2", "--lg-c3", "--lg-c4", "--lg-accent", "--lg-px", "--lg-py"].forEach((p) => root.style.removeProperty(p)));

    const svg = ensureSvg(doc);
    cleanups.push(() => svg.remove());

    if (!menu) {
      // Auto-hide animates the dock container's height to this exact value.
      const dock = doc.querySelector(SEL.dock);
      if (dock && win.ResizeObserver) {
        const measure = () => {
          const pad = parseFloat(win.getComputedStyle(dock.parentElement).paddingBottom) || 0;
          if (dock.offsetHeight) root.style.setProperty("--lg-dock-h", `${dock.offsetHeight + pad}px`);
        };
        const ro = new win.ResizeObserver(measure);
        ro.observe(dock);
        measure();
        cleanups.push(() => { ro.disconnect(); root.style.removeProperty("--lg-dock-h"); });

        // Open state with hysteresis: a leave only counts if the pointer is still
        // gone a moment later, so a stray crossing event while the page resizes
        // under the dock can't snap it shut mid-animation.
        const box = dock.parentElement;
        let closing = 0;
        const open = () => { win.clearTimeout(closing); box.classList.add("lg-dock-open"); };
        const leave = () => {
          win.clearTimeout(closing);
          closing = win.setTimeout(() => { if (!box.matches(":hover")) box.classList.remove("lg-dock-open"); }, 180);
        };
        box.addEventListener("pointerenter", open);
        box.addEventListener("pointerleave", leave);
        cleanups.push(() => {
          win.clearTimeout(closing);
          box.removeEventListener("pointerenter", open);
          box.removeEventListener("pointerleave", leave);
          box.classList.remove("lg-dock-open");
        });
      }

      // Downloads live in the title bar, left of the News button. React owns both
      // spots, so the dock's widget stays where it is (hidden) and a mirror in the
      // title bar copies its live contents and hands clicks back to it.
      if (LG.config.downloadsInTitleBar !== false) {
        const mirror = doc.createElement("div");
        mirror.id = "lg-downloads";
        mirror.className = "Focusable";
        mirror.tabIndex = 0;
        let source = null, raf = 0, overview = null;
        // Idle: mirror the dock widget. Active: our own line built from Steam's
        // download overview: game, percent, network speed and a progress fill.
        const fmtSpeed = (bps) => {
          if (bps >= 1048576) return `${(bps / 1048576).toFixed(bps >= 10485760 ? 0 : 1)} MB/s`;
          if (bps >= 1024) return `${Math.round(bps / 1024)} KB/s`;
          return `${bps} B/s`;
        };
        const fmtEta = (sec) => {
          if (!(sec > 0)) return "";
          if (sec < 60) return `${sec}s`;
          if (sec < 3600) return `${Math.round(sec / 60)}m`;
          return `${Math.floor(sec / 3600)}h ${Math.round((sec % 3600) / 60)}m`;
        };
        const copy = () => {
          raf = 0;
          const o = overview;
          const active = o && o.update_appid && o.update_state && o.update_state !== "None";
          mirror.classList.toggle("lg-dl-active", !!active);
          mirror.classList.toggle("lg-dl-paused", !!(active && o.paused));
          if (!active) {
            mirror.title = "";
            if (source && mirror.dataset.mode !== "idle") { mirror.dataset.mode = "idle"; mirror.innerHTML = ""; }
            if (source && mirror.innerHTML !== source.innerHTML) mirror.innerHTML = source.innerHTML;
            return;
          }
          // appStore and SteamClient live in SharedJSContext (this script's global), not the popup.
          const app = window.appStore && window.appStore.GetAppOverviewByAppID && window.appStore.GetAppOverviewByAppID(o.update_appid);
          const name = (app && app.display_name) || `App ${o.update_appid}`;
          const pct = Math.max(0, Math.min(100, Math.round(o.overall_percent_complete || 0)));
          const working = o.update_state === "Downloading";
          const status = o.paused ? "Paused" : working ? fmtSpeed(o.update_network_bytes_per_second || 0) : o.update_state;
          const eta = !o.paused && working ? fmtEta(o.overall_estimated_time_remaining_sec) : "";
          if (mirror.dataset.mode !== "active") {
            mirror.dataset.mode = "active";
            const icon = source && source.querySelector("svg");
            mirror.innerHTML = `<span class="lg-dl-icon">${icon ? icon.outerHTML : ""}</span><span class="lg-dl-name"></span>` +
              `<span class="lg-dl-pct"></span><span class="lg-dl-speed"></span><i class="lg-dl-bar"></i>`;
          }
          mirror.querySelector(".lg-dl-name").textContent = name;
          mirror.querySelector(".lg-dl-pct").textContent = `${pct}%`;
          mirror.querySelector(".lg-dl-speed").textContent = status;
          mirror.style.setProperty("--lg-dl-p", `${pct}%`);
          mirror.title = `${name}: ${pct}%${working && !o.paused ? `, ${status}` : ""}${eta ? `, ${eta} left` : ""}`;
        };
        // For checking the look without a real download: pass an overview, or null to stop.
        LG.previewDownload = (o) => { overview = o; copy(); };
        let dlHandle = null;
        try {
          dlHandle = window.SteamClient && window.SteamClient.Downloads.RegisterForDownloadOverview((o) => {
            overview = o;
            if (!raf) raf = win.requestAnimationFrame(copy);
          });
        } catch (e) { /* older client: idle mirror only */ }
        const watch = new win.MutationObserver(() => { if (!raf) raf = win.requestAnimationFrame(copy); });
        const place = () => {
          const src = doc.querySelector(SEL.downloads);
          const bar = doc.querySelector(SEL.titleControls);
          if (!src || !bar) return;
          if (src !== source) {
            source = src;
            watch.disconnect();
            watch.observe(src, { childList: true, subtree: true, characterData: true, attributes: true });
            copy();
          }
          if (mirror.parentElement !== bar || bar.firstElementChild !== mirror) bar.insertBefore(mirror, bar.firstElementChild);
          root.classList.add("lg-dl-moved");
        };
        const activate = (e) => {
          if (e.type === "keydown" && e.key !== "Enter" && e.key !== " ") return;
          const target = source && (source.firstElementChild || source);
          if (target) target.click();
        };
        mirror.addEventListener("click", activate);
        mirror.addEventListener("keydown", activate);
        // React re-renders can drop foreign nodes or swap the widget; put it back.
        let placing = 0;
        const keeper = new win.MutationObserver(() => {
          if (!placing) placing = win.requestAnimationFrame(() => { placing = 0; place(); });
        });
        keeper.observe(doc.body, { childList: true, subtree: true });
        place();
        cleanups.push(() => {
          keeper.disconnect();
          watch.disconnect();
          if (placing) win.cancelAnimationFrame(placing);
          try { if (dlHandle) dlHandle.unregister(); } catch (e) { /* client gone */ }
          if (raf) win.cancelAnimationFrame(raf);
          mirror.remove();
          root.classList.remove("lg-dl-moved");
        });
      }

      const amb = doc.createElement("div");
      amb.id = "lg-ambient";
      amb.innerHTML = '<div class="lg-art"></div><div class="lg-art"></div><i class="b1"></i><i class="b2"></i><i class="b3"></i><i class="b4"></i><div class="lg-vignette"></div><div class="lg-topart"></div><div class="lg-grain"></div>';
      doc.body.insertBefore(amb, doc.body.firstChild);
      cleanups.push(() => amb.remove());
      if (LG.art) showArt(doc, LG.art);

      // Slow Lissajous drift for the color blobs. Driven by a ~6 Hz timer instead of
      // a CSS animation: any running animation keeps the compositor re-blurring every
      // glass panel at 60 fps, while the drift only moves ~1px per tick anyway.
      const blobs = [...amb.querySelectorAll("i")];
      let drift = 0;
      const tick = () => {
        if (LG.config.motion && !root.classList.contains("lg-paused") && doc.visibilityState === "visible") {
          const t = performance.now() / 1000;
          blobs.forEach((el, i) => {
            const p = DRIFT[i];
            el.style.transform = `translate(${(Math.sin(t * p[0] + i) * p[2]).toFixed(2)}vmax, ${(Math.cos(t * p[1] + i * 2) * p[3]).toFixed(2)}vmax) scale(${(1 + Math.sin(t * p[1] * 0.7 + i) * 0.14).toFixed(3)})`;
          });
        }
        drift = win.setTimeout(tick, 160);
      };
      tick();
      cleanups.push(() => win.clearTimeout(drift));
    }

    /* pointer light on the glass under the cursor and the panel containing it */
    let pending = null, raf = 0, lit = [];
    const flushPointer = () => {
      raf = 0;
      if (!pending) return;
      const [x, y, target] = pending;
      const next = [];
      const inner = target && target.closest ? target.closest(SEL.sheen) : null;
      if (inner) {
        next.push(inner);
        const outer = inner.parentElement && inner.parentElement.closest(SEL.sheen);
        if (outer) next.push(outer);
      }
      for (const el of lit) {
        if (!next.includes(el)) {
          el.classList.remove("lg-lit");
          el.style.removeProperty("--lg-px");
          el.style.removeProperty("--lg-py");
        }
      }
      for (const el of next) {
        el.classList.add("lg-lit");
        el.style.setProperty("--lg-px", `${x}px`);
        el.style.setProperty("--lg-py", `${y}px`);
      }
      lit = next;
    };
    const onMove = (e) => {
      if (LG.config.pointerLight) {
        pending = [e.clientX, e.clientY, e.target];
        if (!raf) raf = win.requestAnimationFrame(flushPointer);
      }
      if (LG.config.tilt) tilt(e);
    };
    const onLeave = () => { pending = [0, 0, null]; if (!raf) raf = win.requestAnimationFrame(flushPointer); untilt(); };
    doc.addEventListener("pointermove", onMove, { passive: true });
    doc.documentElement.addEventListener("pointerleave", onLeave);
    cleanups.push(() => {
      doc.removeEventListener("pointermove", onMove);
      doc.documentElement.removeEventListener("pointerleave", onLeave);
      if (raf) win.cancelAnimationFrame(raf);
      pending = [0, 0, null];
      flushPointer();
    });

    /* capsule tilt + glare, and hover-to-recolor */
    let tilted = null, dwell = 0, leaveTimer = 0;
    function tilt(e) {
      const el = e.target.closest && e.target.closest(SEL.capsule);
      if (el !== tilted) {
        untilt();
        tilted = el;
        if (el) {
          win.clearTimeout(leaveTimer);
          const img = el.querySelector("img");
          dwell = win.setTimeout(() => { if (img && img.src) { LG.hoverArt = img.src; refreshArt(); } }, 380);
        } else {
          leaveTimer = win.setTimeout(() => { LG.hoverArt = null; refreshArt(); }, 2500);
        }
      }
      if (!el) return;
      const r = el.getBoundingClientRect();
      const x = (e.clientX - r.left) / r.width, y = (e.clientY - r.top) / r.height;
      el.classList.add("lg-tilting");
      el.style.setProperty("--lg-ry", `${(x - 0.5) * 14}deg`);
      el.style.setProperty("--lg-rx", `${(0.5 - y) * 12}deg`);
      el.style.setProperty("--lg-s", "1.045");
      el.style.setProperty("--lg-gx", `${x * 100}%`);
      el.style.setProperty("--lg-gy", `${y * 100}%`);
    }
    function untilt() {
      win.clearTimeout(dwell);
      if (!tilted) return;
      tilted.classList.remove("lg-tilting");
      for (const p of ["--lg-rx", "--lg-ry", "--lg-s", "--lg-gx", "--lg-gy"]) tilted.style.removeProperty(p);
      tilted = null;
    }
    cleanups.push(() => { untilt(); win.clearTimeout(leaveTimer); });

    /* liquid ripple on press */
    const onDown = (e) => {
      if (!LG.config.motion || e.button !== 0) return;
      if (!(e.target.closest && e.target.closest(SEL.ripple))) return;
      const dot = doc.createElement("span");
      dot.className = "lg-ripple";
      dot.style.left = `${e.clientX}px`;
      dot.style.top = `${e.clientY}px`;
      doc.body.appendChild(dot);
      win.setTimeout(() => dot.remove(), 700);
    };
    doc.addEventListener("pointerdown", onDown, true);
    cleanups.push(() => doc.removeEventListener("pointerdown", onDown, true));

    /* pause the ambient animation while the window is in the background */
    let idle = 0;
    const onBlur = () => { idle = win.setTimeout(() => root.classList.add("lg-paused"), 8000); };
    const onFocus = () => { win.clearTimeout(idle); root.classList.remove("lg-paused"); };
    win.addEventListener("blur", onBlur);
    win.addEventListener("focus", onFocus);
    cleanups.push(() => { win.removeEventListener("blur", onBlur); win.removeEventListener("focus", onFocus); win.clearTimeout(idle); });

    /* DOM-driven pieces: nav pill, lens surfaces, current game art */
    if (!menu) {
      const pill = createNavPill(doc);
      cleanups.push(() => pill.destroy());
      let t = 0;
      const sync = () => {
        t = 0;
        pill.update();
        for (const el of doc.querySelectorAll(SEL.lensTargets)) lensify(el, { blur: 22, scale: 30 });
        refreshArt();
      };
      const mo = new win.MutationObserver(() => { if (!t) t = win.setTimeout(sync, 180); });
      mo.observe(doc.body, { childList: true, subtree: true, attributes: true, attributeFilter: ["class", "src"] });
      cleanups.push(() => {
        mo.disconnect();
        win.clearTimeout(t);
        for (const el of doc.querySelectorAll(SEL.lensTargets)) el.__lgLens && el.__lgLens();
      });
      sync();
    }

    LG.windows.set(win, () => { cleanups.reverse().forEach((f) => { try { f(); } catch (e) { /* window may be gone */ } }); LG.windows.delete(win); });
  }

  function mainDocument() {
    for (const win of LG.windows.keys()) {
      if (!win.closed && win.document.querySelector(SEL.superNav)) return win.document;
    }
    return null;
  }

  /* ------------------- profile background continued into the top bar
   * The injector reports the visible web page's profile background (image or
   * video, natural size, viewport). Both sides then lay it out with the same
   * "cover" math over one box spanning the top bar and the web view, so the
   * client's copy above the page and the page's own copy meet seamlessly. The
   * returned geometry is what the page applies to its copy. */

  LG.topArt = null;
  LG.setTopArt = (info) => {
    const doc = mainDocument();
    const el = doc && doc.querySelector("#lg-ambient .lg-topart");
    if (!el) return null;
    // Steam keeps one browser per tab; only the shown one counts.
    const shown = (sel) => [...doc.querySelectorAll(sel)].find((e) => e.offsetWidth > 0) || null;
    const wrap = shown(SEL.browser);
    const wr = wrap && wrap.getBoundingClientRect();
    if (!info || LG.config.profileArtInTopBar === false || !wr || !wr.width || !info.iw) {
      if (LG.topArt) {
        LG.topArt = null;
        doc.documentElement.classList.remove("lg-has-topart");
        el.classList.remove("lg-on");
      }
      return null;
    }
    const bar = wrap.querySelector(SEL.urlBar);
    const br = bar && bar.getBoundingClientRect();
    const top = Math.round(br && br.height ? br.bottom : wr.top);
    // The box runs from the window top to its bottom, not just to the page's bottom,
    // so the art continues behind the dock. Its size then doesn't depend on whether
    // the dock is showing, and the page's copy never jumps when the dock pops up.
    const winH = doc.defaultView.innerHeight;
    const s = Math.max(info.vw / info.iw, winH / info.ih);
    const g = { x: Math.round((info.vw - info.iw * s) / 2), y: -top, w: Math.ceil(info.iw * s), h: Math.ceil(info.ih * s) };

    const key = [info.kind, info.url, wr.left, top, info.vw, info.fw, winH].join("|");
    if (!LG.topArt || LG.topArt.key !== key) {
      Object.assign(el.style, {
        left: `${wr.left}px`, top: "0px", width: `${info.fw || info.vw}px`, height: `${winH}px`,
      });
      let media = el.firstElementChild;
      const tag = info.kind === "video" ? "VIDEO" : "DIV";
      if (!media || media.tagName !== tag) {
        el.textContent = "";
        media = doc.createElement(tag);
        if (tag === "VIDEO") Object.assign(media, { muted: true, loop: true, autoplay: true, playsInline: true });
        el.appendChild(media);
      }
      Object.assign(media.style, { left: `${g.x}px`, top: "0px", width: `${g.w}px`, height: `${g.h}px` });
      if (tag === "VIDEO") {
        if (media.src !== info.url) media.src = info.url;
        media.play().catch(() => {});
      } else {
        media.style.backgroundImage = `url("${info.url}")`;
      }
      LG.topArt = { key };
      doc.documentElement.classList.add("lg-has-topart");
      el.classList.add("lg-on");
    }
    // Keep a video copy in step with the page's.
    const v = info.kind === "video" && el.firstElementChild;
    if (v && typeof info.t === "number" && Math.abs(v.currentTime - info.t) > 0.25) v.currentTime = info.t;
    return g;
  };

  function refreshArt() {
    const doc = mainDocument();
    if (!doc) return;
    let url = LG.hoverArt;
    if (!url) {
      const hero = doc.querySelector(SEL.heroImg);
      url = (hero && hero.src) || null;
    }
    if (!url) {
      const first = doc.querySelector(SEL.firstCapsuleImg);
      url = (first && first.src) || LG.art;
    }
    setArt(url);
  }

  /* ------------------------------------------------------------ lifecycle */

  const popupFrom = (p) => (p && (p.m_popup || p.window || (p.document ? p : null)));

  const onCreated = (p) => {
    const win = popupFrom(p);
    if (win) setupWindow(win, p);
  };
  const onDestroyed = (p) => {
    const win = popupFrom(p);
    if (win && LG.windows.has(win)) LG.windows.get(win)();
  };

  // g_PopupManager keeps callbacks forever, so route them through a stable
  // trampoline that always calls the *current* instance.
  if (!window.__lgTrampoline) {
    window.__lgTrampoline = true;
    g_PopupManager.AddPopupCreatedCallback((p) => window.__liquidGlass && window.__liquidGlass.onCreated(p));
    if (g_PopupManager.AddPopupDestroyedCallback) {
      g_PopupManager.AddPopupDestroyedCallback((p) => window.__liquidGlass && window.__liquidGlass.onDestroyed(p));
    }
  }
  LG.onCreated = onCreated;
  LG.onDestroyed = onDestroyed;

  // Popups that existed but are closed/replaced get swept periodically.
  const sweep = setInterval(() => {
    for (const p of g_PopupManager.GetPopups()) {
      const win = popupFrom(p);
      if (win && !win.closed && !LG.windows.has(win)) setupWindow(win, p);
    }
    for (const [win, cleanup] of LG.windows) if (win.closed) { try { cleanup(); } catch (e) { LG.windows.delete(win); } }
  }, 1500);

  LG.remove = () => {
    LG.removed = true;
    clearInterval(sweep);
    for (const cleanup of [...LG.windows.values()]) cleanup();
    LG.onCreated = LG.onDestroyed = () => {};
    if (window.__liquidGlass === LG) window.__liquidGlass = null;
  };

  for (const p of g_PopupManager.GetPopups()) onCreated(p);
  return `liquid-glass ${VERSION}: ${LG.windows.size} window(s)`;
});
