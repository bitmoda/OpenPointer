(() => {
  const root = document.documentElement;
  const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
  const darkQuery = window.matchMedia("(prefers-color-scheme: dark)");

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
    speak: document.getElementById("lab-glyph-speak"),
    apps: document.getElementById("lab-glyph-apps"),
  };
  const labScrollClipGroup = labScrollContent ? labScrollContent.parentNode : null;
  const labDictate = document.getElementById("lab-dictate");
  const labDictateText = document.getElementById("lab-dictate-text");
  const labDictateCaret = document.getElementById("lab-dictate-caret");
  const labDictateMode = document.getElementById("lab-dictate-mode");
  const labSpeakHelp = document.getElementById("lab-speak-help");
  const labSpeakRecent = document.getElementById("lab-speak-recent");
  const labSpeakSlot = document.getElementById("lab-speak-slot");
  const labSpeakCircle = document.getElementById("lab-speak-circle");
  const labSpeakMic = document.getElementById("lab-speak-mic");
  const labSpeakSend = document.getElementById("lab-speak-send");
  const labNote = document.getElementById("lab-note");
  const labNoteText = document.getElementById("lab-note-text");
  const labNoteCaret = document.getElementById("lab-note-caret");
  const DICTATION = "See you at noon.";
  const labSwitchApp = document.getElementById("lab-switch-app");
  const labApps = document.getElementById("lab-apps");
  const labAppsChips = labApps ? [...labApps.querySelectorAll(".lab-apps-chip")] : [];
  const labAppsNotes = labAppsChips[0] || null;
  const labAppsSafari = labAppsChips[1] || null;
  const labAppsCover = document.getElementById("lab-apps-cover");
  const labAppsStrip = labApps ? labApps.querySelector(".lab-apps-strip") : null;
  const labAppsHelp = document.getElementById("lab-apps-help");

  if (labStage && labSvg && labRig && labCursor) {
    const CYCLE = 18550; // 6 beats: air mouse, click, zoom lens, scroll, speak (Send held active), apps (Recent Apps switcher)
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
      const t = (elapsedMs % CYCLE) / 1000; // 0 .. 18.55s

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
      let cursorAlpha = 1;
      let held = false;
      // Speak beat state
      let dictateAlpha = 0;
      let dictateChars = 0;
      let dictateListening = true;
      // Speak screen: lifted coral Insert circle, hidden idle controls, Send button
      let circleLift = 0;
      let circleOn = 0;
      let helpHide = 0;
      let recentHide = 0;
      let micLit = 0;
      let sendReady = 0;
      let speakTouchHide = false;
      let noteAlpha = 0;
      let noteChars = 0;
      let rowsAlpha = 1;
      // Apps beat state (Recent Apps switcher)
      let appsAlpha = 0;
      let appsPicked = false;
      let switchAlpha = 0;
      let switchShift = 0;
      let barHideSafe = 0;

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
      } else if (t < 9.6) {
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
          touchY = lerp(91.6, 60.0, p);
          beamAlpha = lerp(0.92, 0.55, p);
        } else if (dt < 2.0) {
          cx = 444;
          cy = 176;
          const sp = ease((dt - 0.65) / 1.15);
          scrollPx = lerp(0, 62, sp);
          touchOn = true;
          touchX = 91.7;
          touchY = lerp(60.0, 77.5, sp);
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
      } else if (t < 14.85) {
        /* Beat 5: Speak. Cursor lands in the index, hold Insert to dictate,
           the live preview fills in on the phone, Send inserts it on the computer */
        setActiveGlyph("speak", "05 SPEAK");
        card1Selected = true;
        const dt = t - 9.6;
        beamAlpha = 0;
        scrollPx = 0;
        if (dt < 0.5) {
          const p = ease(dt / 0.5);
          cx = lerp(336, 342, p);
          cy = lerp(186, 160, p);
          touchOn = true;
          touchX = lerp(91.7, 24.3, p);
          touchY = lerp(77.5, 92.0, p);
          touchScale = 1;
        } else {
          cx = 342;
          cy = 160;
          touchOn = true;
          touchX = 24.3;
          touchY = 92.0;
          touchScale = 0.92;
        }
        // Hold Insert (0.5s .. 1.95s)
        held = dt >= 0.5 && dt < 1.95;
        if (held) touchScale = 0.84;
        dictateAlpha = clamp01((dt - 0.55) / 0.25) * (dt > 4.90 ? 1 - clamp01((dt - 4.90) / 0.25) : 1);
        dictateListening = dt < 1.95;
        dictateChars = Math.round(DICTATION.length * clamp01((dt - 0.7) / 1.1));
        // Insert lifts out of the bar into the large coral circle (follows the finger up),
        // then springs back into its slot on release
        const liftIn = ease((dt - 0.5) / 0.34);
        const liftOut = dt > 1.95 ? ease((dt - 1.95) / 0.3) : 0;
        circleLift = liftIn * (1 - liftOut);
        circleOn = clamp01((dt - 0.5) / 0.05) * (dt > 2.2 ? 1 - clamp01((dt - 2.2) / 0.06) : 1);
        // Help hides for the hold and while the circle returns; recent apps hide while the preview is up
        helpHide = clamp01((dt - 0.5) / 0.12) * (dt > 2.22 ? 1 - clamp01((dt - 2.22) / 0.15) : 1);
        recentHide = clamp01((dt - 0.5) / 0.15) * (dt > 4.90 ? 1 - clamp01((dt - 4.90) / 0.15) : 1);
        micLit = clamp01((dt - 0.52) / 0.12) * (dt > 1.95 ? 1 - clamp01((dt - 1.95) / 0.15) : 1);
        // Released preview is editable: Return turns into Send until it is tapped
        // Send tap happens at dt = 3.50, so the blue Send button holds active for ~1.2s before the press
        const sendTap = 3.5;
        sendReady = clamp01((dt - 2.2) / 0.12) * (dt > sendTap + 0.12 ? 1 - clamp01((dt - (sendTap + 0.12)) / 0.14) : 1);
        speakTouchHide = dt >= 0.5 && dt < 2.3;
        // Release, slide to Send (2.12s .. 2.62s), rest on the active blue Send, then tap Send at 3.5s
        if (dt >= 2.12 && dt < sendTap + 0.32) {
          const sp = clamp01((dt - 2.12) / 0.5);
          touchX = lerp(24.3, 62.9, ease(sp));
          touchY = 92.0;
          const tap = dt - sendTap;
          touchScale = tap < 0 ? 0.95 : tap < 0.1 ? lerp(0.95, 0.72, tap / 0.1) : lerp(0.72, 1.0, clamp01((tap - 0.1) / 0.14));
        }
        if (dt >= sendTap + 0.32) {
          touchOn = dt < sendTap + 0.5;
          touchX = 62.9;
          touchY = 92.0;
        }
        // Sent text appears in the index on the computer
        noteAlpha = clamp01((dt - 3.58) / 0.18);
        rowsAlpha = 1 - 0.92 * clamp01((dt - 3.54) / 0.2);
        noteChars = Math.round(DICTATION.length * easeOut((dt - 3.62) / 0.36));
        cursorAlpha = 1 - clamp01((dt - 0.1) / 0.3);
      } else {
        /* Beat 6: Apps. Tap the Apps (grid) button, the Recent Apps switcher replaces the Speak bar,
           tap Safari, the switcher closes and Safari comes forward on the computer */
        setActiveGlyph("apps", "06 APPS");
        card1Selected = true;
        const dt = t - 14.85;
        beamAlpha = 0;
        scrollPx = 0;
        // Preview on the phone clears (14.85 .. 15.10); the sent note stays on the computer
        dictateAlpha = 1 - clamp01(dt / 0.25);
        dictateChars = DICTATION.length;
        helpHide = 0;
        recentHide = 1 - clamp01(dt / 0.15);
        noteAlpha = 1;
        noteChars = DICTATION.length;
        rowsAlpha = 0.08;
        cursorAlpha = clamp01((dt - 0.05) / 0.22);

        // Speak bar -> Recent Apps crossfade (real app: 0.11s ease-in out, 0.11s ease-out in)
        const openTap = 0.95;
        const pickTap = 2.25;
        const fadeOut1 = clamp01((dt - (openTap + 0.06)) / 0.11);
        const fadeIn1 = clamp01((dt - (openTap + 0.17)) / 0.11);
        const fadeOut2 = clamp01((dt - (pickTap + 0.06)) / 0.11);
        const fadeIn2 = clamp01((dt - (pickTap + 0.17)) / 0.11);
        const barHide = fadeOut1 * (1 - fadeIn2);      // idle Speak bar covered
        barHideSafe = barHide;
        appsAlpha = fadeIn1 * (1 - fadeOut2);          // switcher visible
        recentHide = Math.max(recentHide, barHide);
        // Picked chip stays highlighted while the switcher fades away, like the real pinned highlight
        appsPicked = dt >= pickTap + 0.02;

        // Finger: from Send across to the Apps button, tap, then up to the Safari chip and tap
        const APPS_X = 75.66, BAR_Y = 91.97, SAFARI_X = 34.328;
        if (dt < 0.3) {
          touchOn = false;
          touchX = 62.9;
          touchY = 92.0;
        } else if (dt < 1.2) {
          const p = ease((dt - 0.3) / 0.55);
          touchOn = true;
          touchX = lerp(62.9, APPS_X, p);
          touchY = lerp(92.0, BAR_Y, p);
          const tap = dt - openTap;
          touchScale = tap < 0 ? 0.95 : tap < 0.1 ? lerp(0.95, 0.72, tap / 0.1) : lerp(0.72, 1.0, clamp01((tap - 0.1) / 0.14));
        } else if (dt < 1.3) {
          touchOn = true;
          touchX = APPS_X;
          touchY = BAR_Y;
        } else if (dt < 1.5) {
          touchOn = false;
          touchX = APPS_X;
          touchY = BAR_Y;
        } else if (dt < pickTap + 0.3) {
          const p = ease((dt - 1.5) / 0.6);
          touchOn = true;
          touchX = lerp(APPS_X, SAFARI_X, p);
          touchY = BAR_Y;
          const tap = dt - pickTap;
          touchScale = tap < 0 ? 0.95 : tap < 0.1 ? lerp(0.95, 0.72, tap / 0.1) : lerp(0.72, 1.0, clamp01((tap - 0.1) / 0.14));
        } else {
          touchOn = false;
          touchX = SAFARI_X;
          touchY = BAR_Y;
        }

        // Safari comes forward on the computer just after it is picked
        switchAlpha = ease(clamp01((dt - (pickTap + 0.14)) / 0.42));
        switchShift = 10 * (1 - easeOut(clamp01((dt - (pickTap + 0.14)) / 0.5)));
        // Loop reset: dissolve the browser away before the cycle restarts on the empty workspace
        const reset = ease(clamp01((dt - 3.12) / 0.46));
        switchAlpha *= 1 - reset;
        noteAlpha = 1 - reset;
        rowsAlpha = lerp(0.08, 1, reset);
      }

      /* First-person remote pointing: phone pitched forward (~46deg) toward monitor,
         pivoting from the lower grip so the top edge sweeps directly at the cursor */
      const aimX = (cx - 330) / 210; // -1 (left) .. +1 (right)
      const aimY = (cy - 178) / 90;  // -1 (high) .. +1 (low)
      const rz = aimX * 21;          // top edge sweeps left/right toward cursor
      const rx = 46 + aimY * 9;      // pitched forward into the monitor like a remote
      const ry = aimX * -8;          // natural wrist roll
      const bobY = Math.sin(((elapsedMs % CYCLE) / CYCLE) * Math.PI * 2) * 2.4;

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
        labTouch.classList.toggle("is-on", touchOn && !speakTouchHide);
        labTouch.classList.toggle("is-held", held);
        labTouch.style.left = `${touchX.toFixed(1)}%`;
        labTouch.style.top = `${touchY.toFixed(1)}%`;
        labTouch.style.transform = `translate(-50%, -50%) scale(${touchScale.toFixed(2)})`;
      }

      /* Desktop cursor (hide extra cursor halo while real ScreenLens aim ring is active) */
      labCursor.setAttribute("transform", `translate(${cx.toFixed(1)}, ${cy.toFixed(1)})`);
      labCursor.classList.toggle("is-zooming", lensAlpha > 0.2);
      labCursor.style.opacity = cursorAlpha.toFixed(2);

      /* Speak: real app Speak screen (Insert label + live text, lifted coral Aa circle), then the note on the computer */
      if (labDictate) {
        const shown = DICTATION.slice(0, dictateChars);
        if (labDictateText && labDictateText.textContent !== shown) labDictateText.textContent = shown;
        if (labDictateText) labDictateText.style.opacity = (dictateAlpha * (dictateChars > 0 ? 1 : 0)).toFixed(3);
        if (labDictateMode) labDictateMode.style.opacity = dictateAlpha.toFixed(3);
        if (labSpeakHelp) labSpeakHelp.style.opacity = helpHide.toFixed(3);
        if (labSpeakRecent) labSpeakRecent.style.opacity = recentHide.toFixed(3);
        if (labSpeakSlot) labSpeakSlot.style.opacity = circleOn.toFixed(3);
        if (labSpeakMic) labSpeakMic.style.opacity = micLit.toFixed(3);
        if (labSpeakSend) labSpeakSend.style.opacity = sendReady.toFixed(3);
        if (labSpeakCircle) {
          const cxp = lerp(24.3, 41.51, circleLift);
          const cyp = lerp(92.0, 78.91, circleLift);
          const cscale = lerp(0.3333, 1, circleLift);
          labSpeakCircle.style.left = cxp.toFixed(2) + "%";
          labSpeakCircle.style.top = cyp.toFixed(2) + "%";
          labSpeakCircle.style.transform = "translate(-50%, -50%) scale(" + cscale.toFixed(4) + ")";
          labSpeakCircle.style.opacity = circleOn.toFixed(3);
        }
      }
      if (labNote) {
        labNote.setAttribute("opacity", noteAlpha.toFixed(3));
        const noteShown = DICTATION.slice(0, noteChars);
        if (labNoteText && labNoteText.textContent !== noteShown) labNoteText.textContent = noteShown;
        if (labNoteCaret && labNoteText) {
          const w = noteShown ? labNoteText.getComputedTextLength() : 0;
          labNoteCaret.setAttribute("x", (342 + w + 1.5).toFixed(1));
          labNoteCaret.setAttribute("opacity", noteChars >= DICTATION.length ? "0.9" : "1");
        }
      }
      if (labScrollClipGroup) labScrollClipGroup.setAttribute("opacity", rowsAlpha.toFixed(3));

      /* Apps: Recent Apps switcher on the phone, Safari window brought forward on the computer */
      if (labApps) {
        labApps.style.opacity = "1";
        if (labAppsStrip) labAppsStrip.style.opacity = appsAlpha.toFixed(3);
        if (labAppsCover) labAppsCover.style.opacity = barHideSafe.toFixed(3);
        if (labAppsHelp) labAppsHelp.style.opacity = appsAlpha.toFixed(3);
        if (labAppsSafari) labAppsSafari.classList.toggle("is-picked", appsPicked);
        if (labAppsNotes) labAppsNotes.classList.toggle("is-picked-other", appsPicked);
      }
      if (labSwitchApp) {
        labSwitchApp.setAttribute("opacity", switchAlpha.toFixed(3));
        labSwitchApp.setAttribute("transform", "translate(" + switchShift.toFixed(2) + ", 0)");
      }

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
})();
