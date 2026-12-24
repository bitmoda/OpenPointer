(() => {
  const root = document.documentElement;
  const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
  const darkQuery = window.matchMedia("(prefers-color-scheme: dark)");
  const desktopPointer = window.matchMedia("(hover: hover) and (pointer: fine)");

  /* ---- Theme management (system-first, with optional Auto / Light / Dark cycle) ---- */
  const themeBtn = document.getElementById("theme-toggle");
  const themeLabel = themeBtn ? themeBtn.querySelector(".theme-label") : null;
  const themeOrder = ["auto", "light", "dark"];
  let themeMode = "auto";

  function applyPictures() {
    document.querySelectorAll(".screen-pic").forEach((pic) => {
      const source = pic.querySelector("source");
      const img = pic.querySelector("img");
      const light = pic.dataset.light;
      const dark = pic.dataset.dark;
      if (!img || !light || !dark) return;

      if (themeMode === "auto") {
        if (source) {
          source.media = "(prefers-color-scheme: dark)";
          source.srcset = dark;
        }
        img.src = light;
      } else if (themeMode === "dark") {
        if (source) {
          source.media = "all";
          source.srcset = dark;
        }
        img.src = dark;
      } else {
        if (source) {
          source.media = "not all";
          source.srcset = dark;
        }
        img.src = light;
      }
    });
  }

  function setTheme(mode) {
    themeMode = mode;
    if (mode === "auto") {
      root.removeAttribute("data-theme");
      if (themeLabel) themeLabel.textContent = "Auto";
    } else {
      root.setAttribute("data-theme", mode);
      if (themeLabel) themeLabel.textContent = mode === "dark" ? "Dark" : "Light";
    }
    applyPictures();
  }

  if (themeBtn) {
    themeBtn.addEventListener("click", () => {
      const next = themeOrder[(themeOrder.indexOf(themeMode) + 1) % themeOrder.length];
      setTheme(next);
    });
  }

  darkQuery.addEventListener("change", () => {
    if (themeMode === "auto") applyPictures();
  });

  /* ---- Quiet scroll-spy for topbar navigation ---- */
  const navLinks = [...document.querySelectorAll(".topnav a[href^='#']")];
  const spySections = navLinks
    .map((link) => ({ link, el: document.querySelector(link.getAttribute("href")) }))
    .filter((entry) => entry.el);

  function updateScrollSpy() {
    if (!spySections.length) return;
    const probe = window.scrollY + 180;
    let active = null;
    for (const entry of spySections) {
      if (entry.el.offsetTop <= probe) active = entry;
    }
    spySections.forEach((entry) => {
      entry.link.classList.toggle("is-current", entry === active);
    });
  }

  window.addEventListener("scroll", updateScrollSpy, { passive: true });
  updateScrollSpy();

  /* ---- Portal / White-Lab Hero Synchronized Animation ---- */
  const labStage = document.getElementById("lab-stage");
  const labSvg = document.getElementById("lab-svg");
  const labRig = document.getElementById("lab-rig");
  const labAimTip = document.getElementById("lab-aim-tip");
  const labShadow = document.getElementById("lab-shadow");
  const labSheen = document.getElementById("lab-sheen");
  const labTouch = document.getElementById("lab-touch");
  const labCursor = document.getElementById("lab-cursor");
  const labBeam = document.getElementById("lab-beam");
  const labBeamGlow = document.getElementById("lab-beam-glow");
  const labBeamOrigin = document.getElementById("lab-beam-origin");
  const labBeamGroup = document.getElementById("lab-beam-group");
  const labRipple = document.getElementById("lab-ripple");
  const labCard1 = document.getElementById("lab-card-1");
  const labCard1Meter = document.getElementById("lab-card-1-meter");
  const labCard2 = document.getElementById("lab-card-2");
  const labLens = document.getElementById("lab-lens");
  const labLensGlass = document.getElementById("lab-lens-glass");
  const labLensOuterRim = document.getElementById("lab-lens-outer-rim");
  const labLensRing = document.getElementById("lab-lens-ring");
  const labLensAimRim = document.getElementById("lab-lens-aim-rim");
  const labLensAim = document.getElementById("lab-lens-aim");
  const labLensClipCircle = document.getElementById("lab-lens-clip-circle");
  const labLensZoomed = document.getElementById("lab-lens-zoomed");
  const labScrollContent = document.getElementById("lab-scroll-content");
  const labScrollThumb = document.getElementById("lab-scrollbar-thumb");
  const labModeLabel = document.getElementById("lab-mode-label");
  const labGlyphs = {
    air: document.getElementById("lab-glyph-air"),
    click: document.getElementById("lab-glyph-click"),
    zoom: document.getElementById("lab-glyph-zoom"),
    scroll: document.getElementById("lab-glyph-scroll"),
  };

  if (labStage && labSvg && labRig && labCursor) {
    const CYCLE = 9600;
    const clamp01 = (v) => Math.max(0, Math.min(1, v));
    const lerp = (a, b, t) => a + (b - a) * t;
    const ease = (t) => {
      const c = clamp01(t);
      return c < 0.5 ? 4 * c * c * c : 1 - Math.pow(-2 * c + 2, 3) / 2;
    };
    const easeOut = (t) => 1 - Math.pow(1 - clamp01(t), 3);

    function setActiveGlyph(key, label) {
      if (labModeLabel && labModeLabel.textContent !== label) {
        labModeLabel.textContent = label;
      }
      Object.entries(labGlyphs).forEach(([k, el]) => {
        if (el) el.classList.toggle("is-active", k === key);
      });
    }

    function getBeamOrigin() {
      const svgRect = labSvg.getBoundingClientRect();
      const tipRect = (labAimTip || labRig).getBoundingClientRect();
      if (!svgRect.width || !svgRect.height || !tipRect) {
        return { x: 330, y: 290 };
      }
      const scaleX = 660 / svgRect.width;
      const scaleY = 460 / svgRect.height;
      return {
        x: (tipRect.left + tipRect.width * 0.5 - svgRect.left) * scaleX,
        y: (tipRect.top + tipRect.height * 0.5 - svgRect.top) * scaleY,
      };
    }

    function renderLabFrame(elapsedMs) {
      const t = (elapsedMs % CYCLE) / 1000; // 0 .. 9.6s

      let cx = 330;
      let cy = 176;
      let touchOn = true;
      let touchX = 50;
      let touchY = 48.5;
      let touchScale = 1;
      let beamAlpha = 1;
      let card1Focus = false;
      let card1Selected = false;
      let card2Focus = false;
      let rippleR = 0;
      let rippleAlpha = 0;
      let lensAlpha = 0;
      let lensX = 204;
      let lensY = 216;
      let scrollPx = 0;

      if (t < 2.6) {
        /* Beat 1: Air mouse. Point top of phone up-left toward Target 01 */
        setActiveGlyph("air", "01 AIR MOUSE");
        const p = ease((t - 0.25) / 1.55);
        cx = lerp(336, 198, p);
        cy = lerp(186, 143, p);
        touchOn = t > 0.15;
        touchX = 50;
        touchY = 48.5;
        touchScale = t > 0.15 && t < 0.45 ? lerp(1.25, 0.92, easeOut((t - 0.15) / 0.3)) : 0.92;
        beamAlpha = t > 0.15 ? clamp01((t - 0.15) / 0.28) : 0;
        card1Focus = p > 0.72;
      } else if (t < 4.1) {
        /* Beat 2: Tap to click Target 01 */
        setActiveGlyph("click", "02 CLICK");
        cx = 198;
        cy = 143;
        card1Focus = true;
        const dt = t - 2.6;
        touchOn = dt < 0.55;
        touchX = 50;
        touchY = 48.5;
        touchScale = dt < 0.22 ? lerp(1.0, 0.74, dt / 0.22) : lerp(0.74, 1.15, (dt - 0.22) / 0.33);
        beamAlpha = 0.92;
        if (dt > 0.16) {
          card1Selected = true;
          const rp = clamp01((dt - 0.16) / 0.65);
          rippleR = lerp(5, 26, easeOut(rp));
          rippleAlpha = 1 - rp;
        }
      } else if (t < 7.0) {
        /* Beat 3: Aim at Target 02 + Hold Zoom Lens (2.4x circular magnifier) */
        setActiveGlyph("zoom", "03 ZOOM LENS");
        card1Selected = true;
        const dt = t - 4.1;
        if (dt < 0.85) {
          const p = ease(dt / 0.85);
          cx = lerp(198, 122, p);
          cy = lerp(143, 232, p);
          touchOn = true;
          touchX = lerp(50, 49.8, p);
          touchY = lerp(48.5, 91.6, p);
          touchScale = 0.95;
          beamAlpha = 0.92;
          card2Focus = p > 0.65;
        } else {
          card2Focus = true;
          const zp = ease((dt - 0.95) / 1.35);
          cx = lerp(122, 144, zp);
          cy = lerp(232, 214, zp);
          lensX = cx;
          lensY = cy;
          const open = clamp01((dt - 0.85) / 0.22);
          const close = dt > 2.52 ? 1 - clamp01((dt - 2.52) / 0.28) : 1;
          lensAlpha = open * close;
          touchOn = dt < 2.65;
          touchX = 49.8;
          touchY = 91.6;
          touchScale = 0.86;
          beamAlpha = 0.95;
        }
      } else {
        /* Beat 4: Aim right to Index + scroll via right-edge scroll track */
        setActiveGlyph("scroll", "04 SCROLL");
        card1Selected = true;
        const dt = t - 7.0;
        if (dt < 0.65) {
          const p = ease(dt / 0.65);
          cx = lerp(144, 444, p);
          cy = lerp(214, 176, p);
          touchOn = true;
          touchX = lerp(49.8, 91.7, p);
          touchY = lerp(91.6, 65.5, p);
          beamAlpha = lerp(0.92, 0.55, p);
        } else if (dt < 2.0) {
          cx = 444;
          cy = 176;
          const sp = ease((dt - 0.65) / 1.15);
          scrollPx = lerp(0, 62, sp);
          touchOn = true;
          touchX = 91.7;
          touchY = lerp(65.5, 83.5, sp);
          touchScale = 0.88;
          beamAlpha = 0.45;
        } else {
          const rp = ease((dt - 2.0) / 0.6);
          cx = lerp(444, 336, rp);
          cy = lerp(176, 186, rp);
          scrollPx = lerp(62, 0, rp);
          touchOn = false;
          beamAlpha = lerp(0.45, 0, rp);
        }
      }

      /* First-person remote pointing: phone pitched forward (~46deg) toward monitor,
         pivoting from the lower grip so the top edge sweeps directly at the cursor */
      const aimX = (cx - 330) / 210; // -1 (left) .. +1 (right)
      const aimY = (cy - 178) / 90;  // -1 (high) .. +1 (low)
      const rz = aimX * 21;          // top edge sweeps left/right toward cursor
      const rx = 46 + aimY * 9;      // pitched forward into the monitor like a remote
      const ry = aimX * -8;          // natural wrist roll
      const bobY = Math.sin((elapsedMs / CYCLE) * Math.PI * 2) * 2.4;

      labRig.style.transform =
        `translateY(${bobY.toFixed(2)}px) rotateZ(${rz.toFixed(2)}deg) rotateX(${rx.toFixed(2)}deg) rotateY(${ry.toFixed(2)}deg)`;

      if (labSheen) {
        const deg = 132 - rz * 1.1;
        const pos = Math.max(12, Math.min(46, 26 - aimX * 10 + aimY * 6));
        labSheen.style.setProperty("--sheen-deg", `${deg.toFixed(1)}deg`);
        labSheen.style.setProperty("--sheen-pos", `${pos.toFixed(1)}%`);
      }

      if (labShadow) {
        labShadow.style.setProperty("--sh-x", (aimX * 18).toFixed(1));
        labShadow.style.setProperty("--sh-y", (34 + aimY * 6).toFixed(1));
      }

      /* Touch indicator aligned to exact real app UI coordinates */
      if (labTouch) {
        labTouch.classList.toggle("is-on", touchOn);
        labTouch.style.left = `${touchX.toFixed(1)}%`;
        labTouch.style.top = `${touchY.toFixed(1)}%`;
        labTouch.style.transform = `translate(-50%, -50%) scale(${touchScale.toFixed(2)})`;
      }

      /* Desktop cursor (hide extra cursor halo while real ScreenLens aim ring is active) */
      labCursor.setAttribute("transform", `translate(${cx.toFixed(1)}, ${cy.toFixed(1)})`);
      labCursor.classList.toggle("is-zooming", lensAlpha > 0.2);

      /* Optical Portal-blue aiming ray from projected top-center tip of pitched phone to cursor */
      if (labBeam && labBeamGlow && labBeamOrigin && labBeamGroup) {
        const o = getBeamOrigin();
        labBeam.setAttribute("x1", o.x.toFixed(1));
        labBeam.setAttribute("y1", o.y.toFixed(1));
        labBeam.setAttribute("x2", cx.toFixed(1));
        labBeam.setAttribute("y2", cy.toFixed(1));
        labBeamGlow.setAttribute("x1", o.x.toFixed(1));
        labBeamGlow.setAttribute("y1", o.y.toFixed(1));
        labBeamGlow.setAttribute("x2", cx.toFixed(1));
        labBeamGlow.setAttribute("y2", cy.toFixed(1));
        labBeamOrigin.setAttribute("cx", o.x.toFixed(1));
        labBeamOrigin.setAttribute("cy", o.y.toFixed(1));
        labBeam.style.strokeDashoffset = `${(-(elapsedMs * 0.025) % 100).toFixed(1)}`;
        labBeamGroup.style.opacity = beamAlpha.toFixed(2);
      }

      /* Card states + meter */
      if (labCard1) {
        labCard1.classList.toggle("is-focus", card1Focus);
        labCard1.classList.toggle("is-selected", card1Selected);
      }
      if (labCard1Meter) {
        labCard1Meter.setAttribute("width", card1Selected ? "118" : card1Focus ? "70" : "34");
      }
      if (labCard2) {
        labCard2.classList.toggle("is-focus", card2Focus);
      }

      /* Click ripple */
      if (labRipple) {
        labRipple.setAttribute("cx", cx.toFixed(1));
        labRipple.setAttribute("cy", cy.toFixed(1));
        labRipple.setAttribute("r", rippleR.toFixed(1));
        labRipple.setAttribute("opacity", rippleAlpha.toFixed(2));
      }

      /* Real OpenPointer Circular Zoom Lens (2.4x magnification, white ring + tiny inner aim circle) */
      if (labLens && labLensGlass && labLensRing && labLensClipCircle && labLensZoomed) {
        labLens.setAttribute("opacity", lensAlpha.toFixed(2));
        if (lensAlpha > 0.01) {
          const z = 2.4;
          const xStr = lensX.toFixed(1);
          const yStr = lensY.toFixed(1);
          labLensGlass.setAttribute("cx", xStr);
          labLensGlass.setAttribute("cy", yStr);
          labLensRing.setAttribute("cx", xStr);
          labLensRing.setAttribute("cy", yStr);
          if (labLensOuterRim) {
            labLensOuterRim.setAttribute("cx", xStr);
            labLensOuterRim.setAttribute("cy", yStr);
          }
          if (labLensAim) {
            labLensAim.setAttribute("cx", xStr);
            labLensAim.setAttribute("cy", yStr);
          }
          if (labLensAimRim) {
            labLensAimRim.setAttribute("cx", xStr);
            labLensAimRim.setAttribute("cy", yStr);
          }
          labLensClipCircle.setAttribute("cx", xStr);
          labLensClipCircle.setAttribute("cy", yStr);
          const tx = lensX * (1 - z);
          const ty = lensY * (1 - z);
          labLensZoomed.setAttribute("transform", `translate(${tx.toFixed(1)}, ${ty.toFixed(1)}) scale(${z})`);
        }
      }

      /* Window B scroll sync */
      if (labScrollContent && labScrollThumb) {
        labScrollContent.setAttribute("transform", `translate(0, ${(-scrollPx).toFixed(1)})`);
        labScrollThumb.setAttribute("y", (116 + (scrollPx / 62) * 104).toFixed(1));
      }
    }

    let labRaf = 0;
    let startTime = 0;

    function tickLab(now) {
      if (!startTime) startTime = now;
      renderLabFrame(now - startTime);
      labRaf = requestAnimationFrame(tickLab);
    }

    function syncLabAnimation() {
      cancelAnimationFrame(labRaf);
      labRaf = 0;
      if (reducedMotion.matches) {
        renderLabFrame(2950); // Crisp static Beat 2 keyframe with beam + selected card
      } else {
        startTime = 0;
        labRaf = requestAnimationFrame(tickLab);
      }
    }

    syncLabAnimation();
    reducedMotion.addEventListener("change", syncLabAnimation);
  }

  /* ---- Landscape hardware live optical tilt ---- */
  const landStage = document.getElementById("land-stage");
  const landRig = document.getElementById("land-rig");
  const landShadow = document.getElementById("land-shadow");
  const landSheen = landRig ? landRig.querySelector(".phone-sheen") : null;

  if (landStage && landRig) {
    landStage.addEventListener("pointermove", (e) => {
      if (reducedMotion.matches || e.pointerType === "touch") return;
      const rect = landStage.getBoundingClientRect();
      const nx = ((e.clientX - rect.left) / rect.width - 0.5) * 2;
      const ny = ((e.clientY - rect.top) / rect.height - 0.5) * 2;
      const ry = nx * 13;
      const rx = -ny * 9 + 6;
      landRig.style.transform = `rotateX(${rx.toFixed(2)}deg) rotateY(${ry.toFixed(2)}deg) rotateZ(${(nx * -0.8).toFixed(2)}deg)`;

      if (landSheen) {
        landSheen.style.setProperty("--sheen-deg", `${(118 - ry * 0.8).toFixed(1)}deg`);
        landSheen.style.setProperty("--sheen-pos", `${Math.max(8, Math.min(42, 22 - ry * 0.45 + rx * 0.45)).toFixed(1)}%`);
      }
      if (landShadow) {
        landShadow.style.setProperty("--sh-x", (12 - ry * 1.1).toFixed(1));
        landShadow.style.setProperty("--sh-y", (34 + rx * 0.9).toFixed(1));
      }
    });

    landStage.addEventListener("pointerleave", () => {
      landRig.style.transform = "";
      if (landSheen) {
        landSheen.style.removeProperty("--sheen-deg");
        landSheen.style.removeProperty("--sheen-pos");
      }
      if (landShadow) {
        landShadow.style.removeProperty("--sh-x");
        landShadow.style.removeProperty("--sh-y");
      }
    });
  }

  /* ---- Controls ledger <-> Sticky 3D Help specimen (dual reticles) ---- */
  const controlItems = [...document.querySelectorAll(".control-item")];
  const helpReticle = document.getElementById("help-reticle");
  const helpReticle2 = document.getElementById("help-reticle-2");
  const helpCaption = document.getElementById("help-caption");
  const defaultCaption = helpCaption ? helpCaption.textContent : "";

  /* Coordinates matched to 1206x2622 help-portrait-light/dark.png */
  const regions = {
    air: {
      primary: { left: 4, top: 15.8, width: 92, height: 7.4 },
    },
    touch: {
      primary: { left: 4, top: 23, width: 92, height: 22.8 },
      secondary: { left: 73, top: 61, width: 23, height: 27.5 },
    },
    dictate: {
      primary: { left: 10.5, top: 82.5, width: 26.5, height: 14.5 },
      secondary: { left: 49.5, top: 83.2, width: 13.5, height: 12 },
    },
    keyboard: {
      primary: { left: 4, top: 61, width: 32, height: 5.5 },
      secondary: { left: 53.5, top: 71.5, width: 15, height: 12.2 },
    },
    zoom: {
      primary: { left: 37, top: 83, width: 13.5, height: 12.2 },
    },
    apps: {
      primary: { left: 75, top: 83, width: 14.2, height: 12.2 },
      secondary: { left: 4, top: 66.5, width: 26, height: 5.5 },
    },
    switcher: {
      primary: { left: 20, top: 71.5, width: 34, height: 12.2 },
    },
  };

  let pinnedItem = null;

  function canInspectControls() {
    return desktopPointer.matches;
  }

  function placeReticle(el, box) {
    if (!el) return;
    if (!box) {
      el.classList.remove("is-visible");
      return;
    }
    el.style.left = `${box.left}%`;
    el.style.top = `${box.top}%`;
    el.style.width = `${box.width}%`;
    el.style.height = `${box.height}%`;
    el.classList.add("is-visible");
  }

  function showRegion(item) {
    if (!helpReticle || !helpCaption) return;
    if (!canInspectControls() || !item) {
      placeReticle(helpReticle, null);
      placeReticle(helpReticle2, null);
      helpCaption.textContent = defaultCaption;
      controlItems.forEach((el) => el.classList.remove("is-active"));
      return;
    }

    const spec = regions[item.dataset.region];
    if (!spec) return;

    controlItems.forEach((el) => el.classList.toggle("is-active", el === item));
    placeReticle(helpReticle, spec.primary);
    placeReticle(helpReticle2, spec.secondary || null);
    helpCaption.textContent = item.dataset.note || defaultCaption;
  }

  function syncControlInspectability() {
    controlItems.forEach((item) => {
      if (canInspectControls()) item.setAttribute("tabindex", "0");
      else item.removeAttribute("tabindex");
    });
    if (!canInspectControls()) {
      pinnedItem = null;
      showRegion(null);
    }
  }

  controlItems.forEach((item) => {
    item.addEventListener("pointerenter", () => {
      if (canInspectControls()) showRegion(item);
    });
    item.addEventListener("focus", () => {
      if (canInspectControls()) showRegion(item);
    });
    item.addEventListener("click", () => {
      if (!canInspectControls()) return;
      pinnedItem = pinnedItem === item ? null : item;
      showRegion(pinnedItem);
    });
    item.addEventListener("keydown", (e) => {
      if (!canInspectControls()) return;
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        pinnedItem = pinnedItem === item ? null : item;
        showRegion(pinnedItem);
      }
    });
  });

  const controlsIndex = document.querySelector(".controls-index");
  if (controlsIndex) {
    controlsIndex.addEventListener("pointerleave", () => {
      if (canInspectControls()) showRegion(pinnedItem);
    });
  }

  syncControlInspectability();
  desktopPointer.addEventListener("change", syncControlInspectability);
})();
