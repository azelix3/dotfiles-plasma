/* Liquid Glass for Steam: Store and Community web views.
 *
 * Evaluated by the injector in each Store/Community browser target, both on every
 * new document (before Valve's scripts run) and once immediately. The stylesheet is
 * adopted rather than appended, so it cascades last and the site's CSP can't block
 * it. The palette comes from the client theme and is pushed again whenever it
 * changes. Re-evaluating tears down the previous instance first.
 */
(function (CSS_TEXT, PALETTE, CONFIG, VERSION) {
  "use strict";

  const prev = window.__lgWeb;
  if (prev && prev.remove) prev.remove();

  const DRIFT = [[0.071, 0.053, 14, 10], [0.049, 0.067, 16, 12], [0.059, 0.043, 18, 9], [0.037, 0.061, 12, 14]];
  // Valve's link/highlight blues; text in these becomes the palette accent.
  const BLUES = new Set(["102,192,244", "103,193,245", "124,197,251", "164,215,245", "26,159,255", "40,156,255",
    "124,184,228", "134,181,217", "87,203,222", "102,204,255", "47,137,188", "153,212,255"]);
  const RIPPLE = "[class*='btn_'], [class*='btnv6_'], .DialogButton, .app_tag, .tab_row_item, .lg-btn, .lg-btn-primary, " +
    "[role='navigation'] button, form[role='search'] button, .popup_menu_item";

  const cleanups = [];
  const LG = {
    version: VERSION,
    remove() {
      cleanups.splice(0).reverse().forEach((fn) => { try { fn(); } catch (e) { /* page gone */ } });
      if (window.__lgWeb === LG) delete window.__lgWeb;
    },
    setPalette(palette, accent) {
      const st = document.documentElement && document.documentElement.style;
      if (!st || !palette) return;
      ["--lg-c1", "--lg-c2", "--lg-c3", "--lg-c4"].forEach((p, i) => st.setProperty(p, palette[i]));
      st.setProperty("--lg-accent", accent || palette[0]);
    },
  };
  window.__lgWeb = LG;

  /* Profile background, continued into the client's top bar. profileArt() reports
     what the injector needs; placeArt() applies the geometry the client computed
     (a "cover" box that starts above the page, under the top bar). */
  const artSizes = new Map();
  LG.placed = "";
  LG.profileArt = () => {
    if (document.visibilityState !== "visible") return null;
    // vw excludes the scrollbar (the fixed background's positioning area); fw is the
    // whole view, so the client's copy also covers the strip above the scrollbar.
    const vw = document.documentElement.clientWidth, vh = innerHeight, fw = innerWidth;
    const vid = document.querySelector(".profile_animated_background video");
    if (vid && vid.videoWidth) {
      return { kind: "video", url: vid.currentSrc, iw: vid.videoWidth, ih: vid.videoHeight, t: vid.currentTime, vw, vh, fw, placed: LG.placed };
    }
    const page = document.querySelector("div.profile_page.has_profile_background");
    const m = page && /url\("?(.*?)"?\)/.exec(getComputedStyle(page).backgroundImage);
    if (!m) return null;
    const url = m[1], size = artSizes.get(url);
    if (!size) {
      if (!artSizes.has(url)) {
        artSizes.set(url, null);
        const img = new Image();
        img.onload = () => artSizes.set(url, [img.naturalWidth, img.naturalHeight]);
        img.src = url;
      }
      return null;
    }
    LG.artUrl = url;
    return { kind: "image", url, iw: size[0], ih: size[1], vw, vh, fw, placed: LG.placed };
  };
  LG.placeArt = (g) => {
    const root = document.documentElement;
    LG.placed = g ? JSON.stringify(g) : "";
    root.classList.toggle("lg-art-sync", !!g);
    if (!g) return;
    root.style.setProperty("--lg-art-x", `${g.x}px`);
    root.style.setProperty("--lg-art-y", `${g.y}px`);
    root.style.setProperty("--lg-art-w", `${g.w}px`);
    root.style.setProperty("--lg-art-h", `${g.h}px`);
    root.style.setProperty("--lg-art-url", LG.artUrl ? `url("${LG.artUrl}")` : "none");
  };
  cleanups.push(() => {
    const root = document.documentElement;
    if (!root) return;
    root.classList.remove("lg-art-sync");
    ["--lg-art-x", "--lg-art-y", "--lg-art-w", "--lg-art-h", "--lg-art-url"].forEach((p) => root.style.removeProperty(p));
  });

  // Registered (not just declared) so palette changes crossfade instead of snapping.
  [["--lg-c1", "#4f7cff"], ["--lg-c2", "#a24dff"], ["--lg-c3", "#19c6d1"], ["--lg-c4", "#ff6a4d"], ["--lg-accent", "#5b8cff"]]
    .forEach(([name, initialValue]) => {
      try { CSS.registerProperty({ name, syntax: "<color>", inherits: true, initialValue }); } catch (e) { /* already registered */ }
    });

  const sheet = new CSSStyleSheet();
  sheet.replaceSync(CSS_TEXT + `
    :root { transition: --lg-c1 1.6s var(--lg-ease), --lg-c2 1.6s var(--lg-ease), --lg-c3 1.6s var(--lg-ease),
            --lg-c4 1.6s var(--lg-ease), --lg-accent 1.2s var(--lg-ease); }`);
  document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
  cleanups.push(() => { document.adoptedStyleSheets = document.adoptedStyleSheets.filter((s) => s !== sheet); });

  function whenRoot(fn) {
    if (document.documentElement) return fn();
    const mo = new MutationObserver(() => { if (document.documentElement) { mo.disconnect(); fn(); } });
    mo.observe(document, { childList: true });
    cleanups.push(() => mo.disconnect());
  }
  function whenBody(fn) {
    if (document.body) return fn();
    document.addEventListener("DOMContentLoaded", fn, { once: true });
    cleanups.push(() => document.removeEventListener("DOMContentLoaded", fn));
  }

  whenRoot(() => {
    const root = document.documentElement;
    root.classList.toggle("lg-still", !CONFIG.motion);
    root.classList.toggle("lg-noblur", !CONFIG.blur);
    LG.setPalette(CONFIG.palette || PALETTE, CONFIG.accent);
    cleanups.push(() => {
      root.classList.remove("lg-still", "lg-noblur");
      ["--lg-c1", "--lg-c2", "--lg-c3", "--lg-c4", "--lg-accent"].forEach((p) => root.style.removeProperty(p));
    });
  });

  whenBody(() => {
    if (window.__lgWeb !== LG) return;

    /* ambient canvas, drifted by a slow timer (see liquid-glass.js for why not CSS) */
    const amb = document.createElement("div");
    amb.id = "lg-ambient";
    amb.innerHTML = '<i class="b1"></i><i class="b2"></i><i class="b3"></i><i class="b4"></i><div class="lg-vignette"></div><div class="lg-grain"></div>';
    document.body.insertBefore(amb, document.body.firstChild);
    cleanups.push(() => amb.remove());
    const blobs = [...amb.querySelectorAll("i")];
    let drift = 0;
    const tick = () => {
      if (CONFIG.motion && document.visibilityState === "visible") {
        const t = performance.now() / 1000;
        blobs.forEach((el, i) => {
          const p = DRIFT[i];
          el.style.transform = `translate(${(Math.sin(t * p[0] + i) * p[2]).toFixed(2)}vmax, ${(Math.cos(t * p[1] + i * 2) * p[3]).toFixed(2)}vmax) scale(${(1 + Math.sin(t * p[1] * 0.7 + i) * 0.14).toFixed(3)})`;
        });
      }
      drift = setTimeout(tick, 160);
    };
    tick();
    cleanups.push(() => clearTimeout(drift));

    /* Valve's React components have hashed classes, so they're recognized by their
       style signature instead and tagged; web.css styles the tags. Scans new nodes in
       idle batches. */
    const TAGS = ["lg-blue", "lg-lime", "lg-pct", "lg-discount", "lg-btn", "lg-btn-primary"];
    const tagged = new Set();
    const rgb = (c) => { const m = c.match(/[\d.]+/g); return m ? m.map(Number) : [0, 0, 0, 0]; };
    function tag(el, cls) { el.classList.add(cls); tagged.add(el); }
    function classify(el) {
      if (!el.classList || el.id === "lg-ambient" || TAGS.some((t) => el.classList.contains(t))) return;
      const cs = getComputedStyle(el);
      const [r, g, b] = rgb(cs.color);
      const [br, bgG, bb, ba = 1] = rgb(cs.backgroundColor);
      const h = el.offsetHeight;
      if (ba > 0 && ((br === 76 && bgG === 107 && bb === 34) || (br === 161 && bgG === 205 && bb === 68))) {
        tag(el, "lg-pct");
        const box = el.parentElement;
        if (box && box.offsetHeight <= h + 12 && box.offsetWidth < 260) tag(box, "lg-discount");
      } else if (ba > 0 && h && h < 48 && ((br === 204 && bgG === 204 && bb === 204) ||
                 (br === 103 && bgG === 193 && bb === 245) || (br === 163 && bgG === 186 && bb === 211))) {
        tag(el, "lg-btn");
      } else if (ba > 0 && h && h < 48 && br === 26 && bgG === 159 && bb === 255) {
        tag(el, "lg-btn-primary");
      } else if (el.firstChild && BLUES.has(`${r},${g},${b}`)) {
        tag(el, "lg-blue");
      } else if (el.firstChild && r === 190 && g === 238 && b === 17) {
        tag(el, "lg-lime");
      }
    }
    function scan(rootEl) {
      classify(rootEl);
      if (rootEl.querySelectorAll) for (const el of rootEl.querySelectorAll("a, span, div, h2, h3, button")) classify(el);
    }
    let queue = [document.body], scheduled = 0;
    const flush = () => { scheduled = 0; const q = queue; queue = []; q.forEach((n) => n.isConnected && scan(n)); };
    const schedule = () => { if (!scheduled) scheduled = requestIdleCallback(flush, { timeout: 800 }); };
    schedule();
    const mo = new MutationObserver((records) => {
      for (const r of records) for (const n of r.addedNodes) if (n.nodeType === 1 && n.id !== "lg-ambient" && !n.classList.contains("lg-ripple")) queue.push(n);
      if (queue.length) schedule();
    });
    mo.observe(document.body, { childList: true, subtree: true });
    cleanups.push(() => {
      mo.disconnect();
      if (scheduled) cancelIdleCallback(scheduled);
      tagged.forEach((el) => el.classList.remove(...TAGS));
    });

    /* springy ripple on buttons */
    const onDown = (e) => {
      if (!CONFIG.motion) return;
      const host = e.target.closest && e.target.closest(RIPPLE);
      if (!host) return;
      const r = host.getBoundingClientRect();
      const dot = document.createElement("span");
      dot.className = "lg-ripple";
      dot.style.setProperty("--lg-r", `${Math.max(r.width, r.height) * 2.2}px`);
      dot.style.setProperty("--lg-rx", `${e.clientX - r.left}px`);
      dot.style.setProperty("--lg-ry", `${e.clientY - r.top}px`);
      if (getComputedStyle(host).position === "static") host.style.position = "relative";
      host.appendChild(dot);
      setTimeout(() => dot.remove(), 650);
    };
    document.addEventListener("pointerdown", onDown, true);
    cleanups.push(() => document.removeEventListener("pointerdown", onDown, true));
  });

  return `web theme ${VERSION} applied`;
})
