/*
 * Cross-section animation of the cartridge, chamber and barrel.
 * Drawn to scale (same px-per-inch on both axes) through a pannable, zoomable camera.
 * After muzzle exit the bullet keeps flying with air drag and gravity.
 */
(function (root) {
  'use strict';
  const IN = 0.0254;
  const HUD_H = 48, RULER_H = 26;
  function fmtDist(m) {
    const U = root.Units;
    if (U.system === 'imperial') return m < 0.9144 ? U.num(m / IN, 1) + ' in' : U.num(m / 0.9144, m < 9.144 ? 2 : 1) + ' yd';
    return m < 1 ? U.num(m * 100, 1) + ' cm' : U.num(m, m < 10 ? 2 : 1) + ' m';
  }

  // pressure → colour (cool dark → violet → red → orange → yellow → white-hot)
  const STOPS = [
    [0.00, [40, 44, 70]], [0.08, [80, 46, 120]], [0.25, [150, 40, 110]], [0.45, [205, 45, 45]],
    [0.65, [240, 120, 30]], [0.85, [255, 210, 70]], [1.00, [255, 250, 225]],
  ];
  function heat(u) {
    u = Math.max(0, Math.min(1, u));
    for (let i = 0; i < STOPS.length - 1; i++) {
      const [a, ca] = STOPS[i], [b, cb] = STOPS[i + 1];
      if (u <= b) {
        const k = (u - a) / (b - a);
        return [0, 1, 2].map(j => Math.round(ca[j] + (cb[j] - ca[j]) * k));
      }
    }
    return STOPS[STOPS.length - 1][1];
  }
  const rgba = (c, a) => `rgba(${c[0]},${c[1]},${c[2]},${a})`;

  function sampleAt(samples, t) {
    if (t <= samples[0].t) return samples[0];
    const last = samples[samples.length - 1];
    if (t >= last.t) return last;
    let lo = 0, hi = samples.length - 1;
    while (hi - lo > 1) { const m = (lo + hi) >> 1; if (samples[m].t <= t) lo = m; else hi = m; }
    const a = samples[lo], b = samples[hi], k = (t - a.t) / (b.t - a.t);
    const o = {};
    for (const key in a) o[key] = a[key] + (b[key] - a[key]) * k;
    return o;
  }

  // deterministic RNG so grains / fragments don't jump between frames
  function rng(seed) { let s = seed >>> 0 || 1; return () => ((s = (s * 1664525 + 1013904223) >>> 0) / 4294967296); }

  /* ---------- geometry (inches, axial position from the case head) ---------- */
  function geometry(run) {
    const cal = run.d.cal;
    const rifle = cal.type === 'rifle';
    const rimmed = cal.rimDia - cal.caseDia > 0.03;
    const L = cal.caseLen;
    const bodyR = cal.caseDia / 2, rimR = cal.rimDia / 2;
    const neckR = cal.bulletDia / 2 + 0.012;
    const boreR = cal.bulletDia / 2;
    const head = rifle ? 0.2 : 0.13;      // solid case head / web thickness
    const wall = rifle ? 0.02 : 0.016;
    const shoulder0 = L * 0.79, neck0 = L * 0.86;
    const seat = run.d.seatDepth / IN;
    const bulletLen = run.d.bulletLen / IN;
    const barrel = run.sel.barrel;

    function outer(a) {
      if (a < 0.055) return rimR;
      if (!rimmed && a < 0.1) return rimR * 0.84;
      if (!rifle) return bodyR - (bodyR * 0.02) * (a / L);
      if (a < shoulder0) return bodyR - (bodyR * 0.03) * (a / shoulder0);
      if (a < neck0) { const k = (a - shoulder0) / (neck0 - shoulder0); return bodyR * 0.97 + (neckR - bodyR * 0.97) * k; }
      return neckR;
    }
    function inner(a) {
      if (a < head) return 0;
      if (a >= L) return boreR;
      if (rifle && a >= neck0) return boreR;
      return Math.max(boreR, outer(a) - wall);
    }
    function chamberR(a) {
      if (a < 0) return 0;
      if (a <= L) return outer(a) + 0.004;
      if (a < L + 0.06) return boreR + 0.012 * (1 - (a - L) / 0.06); // throat / leade
      return boreR;
    }
    const steelR0 = bodyR * (rifle ? 1.85 : 1.6);
    const steelR1 = Math.max(boreR * (rifle ? 2.0 : 2.3), bodyR * (rifle ? 0.9 : 1.25));
    function steel(a) {
      const c = L + 0.6;
      if (a <= c) return steelR0;
      return steelR0 + (steelR1 - steelR0) * Math.min(1, (a - c) / Math.max(0.5, Math.min(6, barrel - c)));
    }
    // bullet radius profile, u = 0 (base) .. 1 (tip)
    function bulletR(u) {
      if (rifle) {
        if (u < 0.06) return boreR * (0.9 + 0.1 * u / 0.06);   // boat-tail
        if (u < 0.5) return boreR;
        const k = (u - 0.5) / 0.5;
        return Math.max(boreR * 0.12, boreR * Math.sqrt(1 - k * k * 0.98));
      }
      if (u < 0.55) return boreR;
      const k = (u - 0.55) / 0.45;
      return Math.max(boreR * 0.35, boreR * Math.sqrt(1 - k * k * 0.88));
    }
    return { rifle, L, bodyR, rimR, neckR, boreR, head, seat, bulletLen, barrel, outer, inner, chamberR, steel, bulletR,
      maxR: steelR0, baseStart: L - seat };
  }

  /* ---------- free flight after the muzzle (drag + gravity) ---------- */
  const RHO_AIR = 1.2, G = 9.81;
  function flight(run, dt) {
    const v0 = run.stats.mv;
    const cd = run.d.cal.type === 'rifle' ? 0.3 : 0.45;
    const k = 0.5 * RHO_AIR * cd * run.d.area / run.d.mass;   // 1/m
    dt = Math.max(0, dt);
    return { x: Math.log(1 + k * v0 * dt) / k, v: v0 / (1 + k * v0 * dt), drop: 0.5 * G * dt * dt };
  }
  /** Time after muzzle exit until the bullet is `dist` metres past the muzzle. */
  function flightTime(run, dist) {
    const v0 = run.stats.mv;
    const cd = run.d.cal.type === 'rifle' ? 0.3 : 0.45;
    const k = 0.5 * RHO_AIR * cd * run.d.area / run.d.mass;
    return (Math.exp(k * dist) - 1) / (k * v0);
  }
  /** Bullet state at sim time t: travel from its seated position (m), speed, drop below the bore axis. */
  function bulletAt(run, t) {
    const res = run.res, tx = res.events.tExit;
    if (tx != null && t >= tx) {
      const f = flight(run, t - tx);
      return { travel: run.d.travel + f.x, v: f.v, drop: f.drop, past: f.x, flying: true };
    }
    const s = t < 0 ? res.samples[0] : sampleAt(res.samples, Math.min(t, res.tEnd));
    return { travel: s.x, v: s.v, drop: 0, past: 0, flying: false };
  }

  class GunRenderer {
    constructor(canvas) {
      this.canvas = canvas;
      this.ctx = canvas.getContext('2d');
      this.cache = new WeakMap();
      this.height = 320;
    }

    prep(run) {
      let c = this.cache.get(run);
      if (c) return c;
      const g = geometry(run);
      const r = rng(Math.round(run.sel.charge * 977 + run.sel.powder * 7919 + run.sel.barrel * 131 + 7));
      const ld = Math.min(1, run.d.loadDensity);
      const N = Math.round(Math.min(1.2, run.d.loadDensity) * 150);
      const grains = [];
      for (let i = 0; i < N; i++) {
        grains.push({
          f: r(),
          yf: 1 - 2 * ld * Math.pow(r(), 0.8), // lie at the bottom of the case
          d: r() * 0.35,                       // ignition / burn offset
          s: 0.7 + r() * 0.6,
          spin: r() * 6.28,
          drift: (r() - 0.5),
        });
      }
      const frags = [];
      for (let i = 0; i < 26; i++) frags.push({ ang: r() * Math.PI * 2, sp: 0.5 + r() * 1.2, sz: 0.03 + r() * 0.08, rot: (r() - 0.5) * 30, sides: 3 + Math.floor(r() * 3), seed: r() });
      const smoke = [];
      for (let i = 0; i < 9; i++) smoke.push({ dx: r(), dy: r() - 0.5, sz: 0.5 + r(), delay: r() * 0.4 });
      // event callouts
      const ev = run.res.events;
      const calls = [];
      const fmtP = pa => root.Units.p(pa);
      calls.push({ t: 0, text: 'Primer ignites', a: 0.05 });
      if (ev.tShotStart != null) calls.push({ t: ev.tShotStart, text: 'Shot start — bullet moves', a: g.baseStart + g.bulletLen });
      if (ev.tEngraved != null) calls.push({ t: ev.tEngraved, text: 'Engraved into rifling', a: null });
      if (run.res.peakPb > 5e6) calls.push({ t: ev.tPeak, text: 'Peak pressure ' + fmtP(run.res.peakPb), a: null });
      if (ev.tBurnout != null && (ev.tExit == null || ev.tBurnout < ev.tExit)) calls.push({ t: ev.tBurnout, text: 'All powder burnt', a: null });
      if (ev.tExit != null) calls.push({ t: ev.tExit, text: 'Muzzle exit ' + root.Units.v(run.stats.mv) + (run.stats.burntAtMuzzle < 0.97 ? ` · ${Math.round((1 - run.stats.burntAtMuzzle) * 100)}% powder unburnt` : ''), a: g.barrel, right: true });
      if (ev.tStop != null) calls.push({ t: ev.tStop - 3e-4, text: 'Bullet stopped — SQUIB', a: null, bad: true });
      const failTxt = ['Above MAP — flattened primer', 'Proof pressure — primer cratering', 'Case failure — gas venting!', 'CATASTROPHIC FAILURE'];
      run.crossings.forEach((tc, k) => { if (tc != null) calls.push({ t: tc, text: failTxt[k], a: 0.1, bad: true }); });
      c = { g, grains, frags, smoke, calls };
      this.cache.set(run, c);
      return c;
    }

    /** World position (inches from the breech face) of the bullet tip at sim time t. */
    tipAt(run, t) {
      const g = this.prep(run).g;
      return g.baseStart + bulletAt(run, t).travel / IN + g.bulletLen;
    }
    geometry(run) { return this.prep(run).g; }

    resize() {
      const dpr = window.devicePixelRatio || 1;
      const w = this.canvas.parentElement.clientWidth;
      const h = this.height;
      if (this.canvas.width !== Math.round(w * dpr) || this.canvas.height !== Math.round(h * dpr)) {
        this.canvas.width = Math.round(w * dpr); this.canvas.height = Math.round(h * dpr);
        this.canvas.style.width = w + 'px'; this.canvas.style.height = h + 'px';
      }
      return { w, h, dpr };
    }

    /**
     * cam: { scale: px per inch (same both axes — the drawing is proportional),
     *        left: world inch at the left edge, panY: px offset of the bore axis }
     */
    draw(lane, simT, opts) {
      const ctx = this.ctx;
      const S = this.resize();
      ctx.setTransform(S.dpr, 0, 0, S.dpr, 0, 0);
      ctx.clearRect(0, 0, S.w, S.h);
      const P = this.prep(lane.run);
      const cam = opts.cam;
      ctx.save();
      ctx.beginPath(); ctx.rect(0, 0, S.w, S.h); ctx.clip();
      this.drawLane(lane, P, simT, { ...opts, top: 0, w: S.w, h: S.h, hs: cam.scale, vs: cam.scale,
        x0: -cam.left * cam.scale, cy: (HUD_H + S.h - RULER_H) / 2 + cam.panY });
      ctx.restore();
      this.ruler(S.w, S.h, cam, P.g);
    }

    /** Distance scale along the bottom, measured from the breech face. */
    ruler(w, h, cam, g) {
      const ctx = this.ctx, U = root.Units;
      const y0 = h - RULER_H;
      ctx.fillStyle = 'rgba(20,20,19,0.88)'; ctx.fillRect(0, y0, w, RULER_H);
      ctx.strokeStyle = '#55554f'; ctx.beginPath(); ctx.moveTo(0, y0 + 0.5); ctx.lineTo(w, y0 + 0.5); ctx.stroke();
      // pick a step (in inches) that gives ≥ 70 px between labels
      // the label unit follows the tick step, so one ruler never mixes units
      let steps, unitFor;
      if (U.system === 'metric') {
        steps = []; for (let e = -1; e <= 6; e++) for (const m of [1, 2, 5]) steps.push(m * Math.pow(10, e) / 25.4);
        unitFor = st => st * 25.4 >= 999 ? [1000 / 25.4, ' m'] : st * 25.4 >= 9.99 ? [10 / 25.4, ' cm'] : [1 / 25.4, ' mm'];
      } else {
        steps = [0.05, 0.1, 0.25, 0.5, 1, 2, 3, 6, 12, 24, 36, 72, 180, 360, 900, 1800, 3600, 9000, 18000, 36000];
        unitFor = st => st >= 36 ? [36, ' yd'] : st >= 12 ? [12, ' ft'] : [1, '″'];
      }
      const step = steps.find(s => s * cam.scale >= 70) || steps[steps.length - 1];
      const minor = step / 5;
      const [unit, suffix] = unitFor(step);
      const fmt = inch => { const v = inch / unit; return U.num(v, Math.abs(v - Math.round(v)) < 1e-6 ? 0 : 2).replace(/(\.\d*?)0+$/, '$1').replace(/\.$/, '') + suffix; };
      const a0 = Math.floor(cam.left / minor) * minor, a1 = cam.left + w / cam.scale;
      ctx.font = '11px ui-monospace, SFMono-Regular, Menlo, monospace';
      ctx.fillStyle = '#c3c2b7'; ctx.textBaseline = 'top'; ctx.textAlign = 'center';
      ctx.strokeStyle = '#8f8e86'; ctx.lineWidth = 1;
      for (let i = 0, a = a0; a <= a1 && i < 2000; i++, a = a0 + i * minor) {
        const x = Math.round((a - cam.left) * cam.scale) + 0.5;
        const major = Math.abs(a / step - Math.round(a / step)) < 1e-6;
        ctx.beginPath(); ctx.moveTo(x, y0); ctx.lineTo(x, y0 + (major ? 8 : 4)); ctx.stroke();
        if (major) ctx.fillText(fmt(Math.round(a / step) * step), x, y0 + 10);
      }
      // muzzle marker
      const mx = (g.barrel - cam.left) * cam.scale;
      if (mx > 0 && mx < w) { ctx.fillStyle = '#ec835a'; ctx.beginPath(); ctx.moveTo(mx, y0 + 1); ctx.lineTo(mx - 5, y0 - 6); ctx.lineTo(mx + 5, y0 - 6); ctx.fill(); }
    }

    drawLane(lane, P, simT, o) {
      const ctx = this.ctx;
      const run = lane.run, g = P.g, res = run.res, ev = res.events;
      const cy = o.cy;
      const tLocal = Math.min(simT, res.tEnd);
      const s = simT < 0 ? res.samples[0] : sampleAt(res.samples, tLocal);
      const B = bulletAt(run, simT);

      // failure level reached so far
      let lvl = 0;
      run.crossings.forEach((tc, k) => { if (tc != null && simT >= tc) lvl = k + 1; });
      const t4 = run.crossings[3];
      // shake on catastrophic failure
      let shakeX = 0, shakeY = 0;
      if (t4 != null && simT >= t4) {
        const k = Math.exp(-(simT - t4) / 2e-4) * 6;
        shakeX = Math.sin(simT * 2.1e5) * k; shakeY = Math.cos(simT * 1.7e5) * k;
      }
      const X = a => o.x0 + a * o.hs + shakeX;
      const Y = r => cy + r * o.vs + shakeY;

      // lane background
      ctx.fillStyle = lvl >= 4 ? '#2a1514' : '#1a1a19';
      ctx.fillRect(0, o.top, o.w, o.h);

      // ----- bolt / breech face & firing pin -----
      const boltR = g.maxR * 1.02, boltA = -1.4;
      ctx.fillStyle = '#3d3f43';
      ctx.fillRect(X(boltA), Y(-boltR), X(0) - X(boltA), boltR * 2 * o.vs);
      ctx.fillStyle = '#4d5055';
      ctx.fillRect(X(-0.06), Y(-boltR), 0.05 * o.hs, boltR * 2 * o.vs);
      // firing pin channel
      ctx.fillStyle = '#17181a';
      ctx.fillRect(X(boltA + 0.05), Y(-0.035), X(0) - X(boltA + 0.05), 0.07 * o.vs);
      let pinA;
      if (simT < 0) {
        const p = Math.max(0, 1 + simT / o.preSim);
        pinA = -0.01 - (1 - p * p * p) * 0.25;
      } else pinA = 0.02;
      ctx.fillStyle = '#b9bcc2';
      ctx.fillRect(X(boltA + 0.08), Y(-0.022), X(pinA) - X(boltA + 0.08), Math.max(1, 0.044 * o.vs));

      // ----- barrel steel -----
      const muzzleA = g.barrel;
      const steps = 80;
      ctx.beginPath();
      for (let k = 0; k <= steps; k++) { const a = muzzleA * k / steps; ctx.lineTo(X(a), Y(-g.steel(a))); }
      for (let k = steps; k >= 0; k--) { const a = muzzleA * k / steps; ctx.lineTo(X(a), Y(g.steel(a))); }
      ctx.closePath();
      const sg = ctx.createLinearGradient(0, Y(-g.maxR), 0, Y(g.maxR));
      sg.addColorStop(0, '#5b5f66'); sg.addColorStop(0.45, '#8a8f97'); sg.addColorStop(0.55, '#7a7f87'); sg.addColorStop(1, '#3f4247');
      ctx.fillStyle = sg; ctx.fill();
      // heat tint of the steel (barrel warms where the hot gas has been)
      if (s.q > 0 && simT > 0) {
        const heatA = Math.min(0.22, s.q / 9000);
        ctx.fillStyle = `rgba(255,90,40,${heatA})`; ctx.fill();
      }
      // zoomed far out the gun is thinner than a pixel: keep a visible silhouette
      if (g.maxR * 2 * o.vs < 3) {
        ctx.fillStyle = '#8a8f97';
        ctx.fillRect(X(-1.4), Y(0) - 1.5, Math.max(2, X(muzzleA) - X(-1.4)), 3);
      }
      // chamber + bore cavity
      const cavity = () => {
        ctx.beginPath();
        const pts = [];
        for (let k = 0; k <= 60; k++) { const a = g.L * 1.02 * k / 60; pts.push([a, g.chamberR(a)]); }
        pts.push([g.L + 0.06, g.boreR], [muzzleA + 0.001, g.boreR]);
        pts.forEach(([a, r], k) => k ? ctx.lineTo(X(a), Y(-r)) : ctx.moveTo(X(a), Y(-r)));
        for (let k = pts.length - 1; k >= 0; k--) ctx.lineTo(X(pts[k][0]), Y(pts[k][1]));
        ctx.closePath();
      };
      cavity(); ctx.fillStyle = '#0b0b0c'; ctx.fill();
      // rifling hint inside the bore
      ctx.save(); cavity(); ctx.clip();
      ctx.strokeStyle = 'rgba(255,255,255,0.05)'; ctx.lineWidth = 1;
      const twistPx = run.d.cal.twist * o.hs;
      const bh = g.boreR * 2 * o.vs;
      for (let a = X(g.L + 0.06); a < X(muzzleA); a += Math.max(6, twistPx / 6)) {
        ctx.beginPath(); ctx.moveTo(a, Y(-g.boreR)); ctx.lineTo(a + Math.max(3, bh * 0.6), Y(g.boreR)); ctx.stroke();
      }
      ctx.restore();

      // ----- gas column -----
      const baseA = g.baseStart + B.travel / IN;         // bullet base, inches from case head
      const dropA = B.drop / IN;                         // gravity drop after the muzzle
      const exited = ev.tExit != null && simT >= ev.tExit;
      const gasEnd = Math.min(baseA, muzzleA);
      if (simT >= 0 && (s.zp > 0.02 || s.z > 0)) {
        const map = run.d.cal.map * 6894.757;
        const scaleP = map * 1.25;
        const uB = Math.pow(s.Pb / scaleP, 0.7), uF = Math.pow(s.Pbase / scaleP, 0.7);
        ctx.save(); cavity(); ctx.clip();
        ctx.beginPath();
        const n = 70;
        for (let k = 0; k <= n; k++) { const a = g.head + (gasEnd - g.head) * k / n; ctx.lineTo(X(a), Y(-g.inner(a))); }
        for (let k = n; k >= 0; k--) { const a = g.head + (gasEnd - g.head) * k / n; ctx.lineTo(X(a), Y(g.inner(a))); }
        ctx.closePath();
        const gg = ctx.createLinearGradient(X(g.head), 0, X(gasEnd), 0);
        const alpha = Math.min(1, 0.25 + s.Pb / (map * 0.25));
        gg.addColorStop(0, rgba(heat(uB), alpha));
        gg.addColorStop(1, rgba(heat(uF), alpha));
        ctx.fillStyle = gg; ctx.fill();
        // glow
        ctx.shadowColor = rgba(heat(uB), 0.8); ctx.shadowBlur = Math.min(24, 4 + uB * 20);
        ctx.fill(); ctx.shadowBlur = 0;
        ctx.restore();
      }

      // ----- primer flash -----
      if (simT >= 0 && simT < 90e-6) {
        const k = 1 - simT / 90e-6;
        const len = (g.L - g.head) * Math.min(1, simT / 25e-6 + 0.2);
        const fg = ctx.createLinearGradient(X(g.head), 0, X(g.head + len), 0);
        fg.addColorStop(0, `rgba(255,255,220,${0.95 * k})`); fg.addColorStop(1, 'rgba(255,170,40,0)');
        ctx.fillStyle = fg;
        ctx.beginPath(); ctx.moveTo(X(g.head - 0.03), Y(-0.03)); ctx.lineTo(X(g.head + len), Y(-g.inner(g.head + 0.05) * 0.85));
        ctx.lineTo(X(g.head + len), Y(g.inner(g.head + 0.05) * 0.85)); ctx.lineTo(X(g.head - 0.03), Y(0.03)); ctx.fill();
      }

      // ----- powder grains -----
      const sinceExit = exited ? simT - ev.tExit : 0;
      const colEnd = exited ? muzzleA + Math.min(sinceExit, 4e-4) * s.v / IN * 0.55 : baseA;
      const zNow = simT < 0 ? 0 : s.z;
      for (const gr of P.grains) {
        if (exited && sinceExit > 1e-3 && gr.f * (colEnd - g.head) + g.head > muzzleA) continue;
        const zi = Math.max(0, Math.min(1, (zNow - gr.d * (1 - zNow)) / (1 - gr.d * 0.5)));
        const left = 1 - zi;
        if (left <= 0.01) continue;
        const a = g.head + 0.02 + gr.f * (colEnd - g.head - 0.04);
        const rIn = a > muzzleA ? g.boreR * (1 + (a - muzzleA) * 0.5) : g.inner(a);
        // grains lift off the bottom and swirl once gas is moving
        const stir = Math.min(1, (simT > 0 ? s.x / IN : 0) * 3 + zNow * 2);
        const yf = gr.yf * (1 - stir) + gr.drift * 1.6 * stir;
        const px = X(a), py = Y(Math.max(-0.95, Math.min(0.95, yf)) * rIn * 0.92);
        const rad = Math.max(0.6, gr.s * 0.018 * o.hs * Math.cbrt(left)); // ≈ 1 mm grains
        const burning = zi > 0 && simT > 0;
        ctx.fillStyle = burning ? (a > muzzleA ? '#ffd35a' : '#ff9d2e') : '#4f5a3d';
        ctx.beginPath(); ctx.arc(px, py, rad, 0, 6.283); ctx.fill();
      }

      // ----- the case -----
      const caseCol = run.d.cs;
      const torn = lvl >= 4;
      ctx.beginPath();
      const cn = 60;
      for (let k = 0; k <= cn; k++) { const a = g.L * k / cn; ctx.lineTo(X(a), Y(-g.outer(a))); }
      for (let k = cn; k >= 0; k--) { const a = g.L * k / cn; ctx.lineTo(X(a), Y(-g.inner(a) || 0)); }
      ctx.closePath();
      const caseFill = ctx.createLinearGradient(0, Y(-g.bodyR), 0, Y(g.bodyR));
      caseFill.addColorStop(0, caseCol.shade); caseFill.addColorStop(0.5, caseCol.color); caseFill.addColorStop(1, caseCol.shade);
      ctx.fillStyle = caseFill; ctx.fill();
      ctx.beginPath();
      for (let k = 0; k <= cn; k++) { const a = g.L * k / cn; ctx.lineTo(X(a), Y(g.outer(a))); }
      for (let k = cn; k >= 0; k--) { const a = g.L * k / cn; ctx.lineTo(X(a), Y(g.inner(a) || 0)); }
      ctx.closePath(); ctx.fill();
      // flash hole
      ctx.fillStyle = '#0b0b0c';
      ctx.fillRect(X(0.06), Y(-0.022), (g.head - 0.06) * o.hs + 1, 0.044 * o.vs);
      if (lvl >= 2) { ctx.fillStyle = 'rgba(255,60,40,0.35)'; ctx.fillRect(X(0), Y(-g.rimR), g.head * o.hs * 1.4, g.rimR * 2 * o.vs); }
      if (lvl >= 3) {
        // case-head crack
        ctx.strokeStyle = '#ffeaa0'; ctx.lineWidth = 1.5;
        ctx.beginPath(); ctx.moveTo(X(g.head * 1.2), Y(-g.bodyR)); ctx.lineTo(X(g.head * 1.5), Y(-g.bodyR * 0.75)); ctx.lineTo(X(g.head * 1.3), Y(-g.bodyR * 0.55)); ctx.stroke();
      }

      // ----- primer cup -----
      const primerR = g.rifle ? 0.105 : 0.088;
      const bulge = lvl >= 1 ? Math.min(0.03, 0.012 * lvl) : 0;
      if (lvl < 3) {
        ctx.fillStyle = '#c9b07a';
        ctx.fillRect(X(-bulge), Y(-primerR), (0.06 + bulge) * o.hs, primerR * 2 * o.vs);
        ctx.fillStyle = '#e8e2c5';
        if (simT >= 0) { ctx.fillStyle = simT < 40e-6 ? '#fff3b0' : '#6f6650'; }
        ctx.fillRect(X(0.012), Y(-primerR * 0.75), 0.04 * o.hs, primerR * 1.5 * o.vs);
      }
      // case failure: gas jet back into the action
      if (lvl >= 3) {
        const tc = run.crossings[2];
        const strength = Math.min(1.2, s.Pb / (run.thresholds[2] || 1));
        const flick = 0.75 + 0.25 * Math.sin(simT * 3e5);
        const len = 1.4 * o.hs * strength * flick * Math.min(1, (simT - tc) / 2e-5);
        const jg = ctx.createLinearGradient(X(0), 0, X(0) - len, 0);
        jg.addColorStop(0, 'rgba(255,255,230,0.95)'); jg.addColorStop(0.4, 'rgba(255,190,60,0.7)'); jg.addColorStop(1, 'rgba(255,80,20,0)');
        ctx.fillStyle = jg;
        ctx.beginPath(); ctx.moveTo(X(0.02), Y(-primerR)); ctx.lineTo(X(0) - len, Y(-g.maxR * 1.3)); ctx.lineTo(X(0) - len, Y(g.maxR * 1.3)); ctx.lineTo(X(0.02), Y(primerR)); ctx.fill();
      }

      // ----- trajectory: bore line (where the barrel points) and the bullet's path -----
      if (ev.tExit != null && o.flightM) {
        const a0 = Math.max(muzzleA, (0 - o.x0) / o.hs), a1 = Math.min(muzzleA + o.flightM / IN, (o.w - o.x0) / o.hs);
        if (a1 > a0) {
          // line of bore, extended
          ctx.strokeStyle = 'rgba(195,194,183,0.35)'; ctx.lineWidth = 1; ctx.setLineDash([2, 4]);
          ctx.beginPath(); ctx.moveTo(X(a0), Y(0)); ctx.lineTo(X(a1), Y(0)); ctx.stroke();
          // path: x past the muzzle → time of flight → gravity drop
          const pastA = exited ? muzzleA + B.past / IN : muzzleA;
          const pt = a => { const x = (a - muzzleA) * IN; const t = flightTime(run, x); return [X(a), Y(0.5 * G * t * t / IN)]; };
          const seg = (from, to) => {
            if (to <= from) return;
            ctx.beginPath();
            for (let k = 0; k <= 200; k++) { const [px, py] = pt(from + (to - from) * k / 200); k ? ctx.lineTo(px, py) : ctx.moveTo(px, py); }
            ctx.stroke();
          };
          ctx.lineWidth = 1.5;
          ctx.strokeStyle = 'rgba(224,154,94,0.35)'; ctx.setLineDash([6, 5]);
          seg(Math.max(a0, pastA), a1);                         // still to come
          ctx.strokeStyle = 'rgba(224,154,94,0.9)'; ctx.setLineDash([]);
          seg(a0, Math.min(a1, pastA));                         // already flown
          ctx.setLineDash([]);
        }
      }

      // ----- bullet -----
      const tipA = baseA + g.bulletLen;
      const bn = 40;
      const drawBullet = () => {
        ctx.beginPath();
        for (let k = 0; k <= bn; k++) { const u = k / bn; ctx.lineTo(X(baseA + u * g.bulletLen), Y(dropA - g.bulletR(u))); }
        for (let k = bn; k >= 0; k--) { const u = k / bn; ctx.lineTo(X(baseA + u * g.bulletLen), Y(dropA + g.bulletR(u))); }
        ctx.closePath();
      };
      const bulletVisible = X(baseA) < o.w + 20 && X(tipA) > -20;
      if (bulletVisible) {
        drawBullet();
        const bg = ctx.createLinearGradient(0, Y(dropA - g.boreR), 0, Y(dropA + g.boreR));
        bg.addColorStop(0, '#8a4a22'); bg.addColorStop(0.35, '#e09a5e'); bg.addColorStop(0.6, '#c27a42'); bg.addColorStop(1, '#6b3818');
        ctx.fillStyle = bg; ctx.fill();
        // engraving marks + spin (stripes move with the real rotation: one turn per twist length)
        if (B.travel / IN > run.d.cal.engraveIn * 0.6) {
          ctx.save(); drawBullet(); ctx.clip();
          const revs = B.travel / IN / run.d.cal.twist;
          const h = g.boreR * 2 * o.vs;
          const nGroove = 6;
          ctx.strokeStyle = 'rgba(60,25,8,0.6)'; ctx.lineWidth = Math.max(1, h / 14);
          for (let k = 0; k < nGroove; k++) {
            const ph = ((k / nGroove + revs) % 1 + 1) % 1;
            if (ph > 0.5) continue; // only the visible half
            const yy = Y(dropA - g.boreR) + h * (0.5 - 0.5 * Math.cos(ph * 2 * Math.PI));
            ctx.beginPath(); ctx.moveTo(X(baseA), yy); ctx.lineTo(X(baseA + g.bulletLen * 0.55), yy); ctx.stroke();
          }
          ctx.restore();
        }
        // a bullet smaller than a few pixels gets a marker so it can still be found
        const lenPx = g.bulletLen * o.hs;
        if (lenPx < 6) {
          ctx.strokeStyle = '#e09a5e'; ctx.lineWidth = 1.5;
          ctx.beginPath(); ctx.arc(X(tipA), Y(dropA), 7, 0, 6.283); ctx.stroke();
        }
      }
      // squib marker
      const stuck = res.squib && ev.tStop != null && simT >= ev.tStop - 3e-4;
      if (stuck) {
        ctx.strokeStyle = '#d03b3b'; ctx.setLineDash([4, 3]); ctx.lineWidth = 2;
        ctx.strokeRect(X(baseA) - 4, Y(-g.boreR * 2.4), g.bulletLen * o.hs + 8, g.boreR * 4.8 * o.vs);
        ctx.setLineDash([]);
        this.tag(X(baseA) + g.bulletLen * o.hs / 2, Y(g.boreR * 2.4) + 12, 'BULLET LODGED · ' + root.Units.lenIn(s.x / IN) + ' in the bore', '#d03b3b', 'center');
      }

      // ----- muzzle effects -----
      if (exited) {
        const st = simT - ev.tExit;
        const mx = X(muzzleA), my = Y(0);
        const Pm = run.stats.muzzlePa;
        const unb = 1 - run.stats.burntAtMuzzle;
        const I0 = Math.max(0.15, Math.min(2.5, Pm / 40e6));
        // smoke
        for (const sm of P.smoke) {
          const tt = st - sm.delay * 3e-4;
          if (tt <= 0) continue;
          const life = tt / 1.4e-3;
          const rr = (0.4 + 2.6 * Math.sqrt(life)) * sm.sz * Math.sqrt(I0) * o.hs;
          const al = Math.max(0, 0.14 * (1 - life * 0.6));
          ctx.fillStyle = `rgba(150,150,145,${al})`;
          ctx.beginPath(); ctx.arc(mx + rr * (0.4 + sm.dx * 1.4), my + sm.dy * rr * 0.9, rr, 0, 6.283); ctx.fill();
        }
        // shock wave
        const ring = st * 520 / IN * o.hs;
        if (ring < o.w * 2 && st < 6e-4) {
          ctx.strokeStyle = `rgba(220,230,255,${Math.max(0, 0.45 - st / 6e-4)})`; ctx.lineWidth = 1.5;
          ctx.beginPath(); ctx.arc(mx, my, ring, -1.3, 1.3); ctx.stroke();
        }
        // primary flash (hot gas meeting air)
        const env = (x, tau) => (x / tau) * Math.exp(1 - x / tau);
        const R1 = 1.6 * o.hs * Math.sqrt(I0) * env(st + 4e-6, 30e-6);
        if (R1 > 1) {
          const fg = ctx.createRadialGradient(mx + R1 * 0.5, my, 0, mx + R1 * 0.5, my, R1);
          fg.addColorStop(0, 'rgba(255,255,235,0.95)'); fg.addColorStop(0.4, 'rgba(255,200,90,0.7)'); fg.addColorStop(1, 'rgba(255,110,30,0)');
          ctx.fillStyle = fg; ctx.beginPath(); ctx.ellipse(mx + R1 * 0.5, my, R1, R1 * 0.7, 0, 0, 6.283); ctx.fill();
        }
        // secondary fireball: unburnt powder + fuel-rich gas re-igniting in air
        const R2 = 3.2 * o.hs * Math.sqrt(Math.min(1.5, unb * 4 + 0.08 * I0)) * env(st + 1e-6, 160e-6);
        if (R2 > 1) {
          const cx2 = mx + R2 * 0.9;
          const fg = ctx.createRadialGradient(cx2, my, 0, cx2, my, R2);
          fg.addColorStop(0, 'rgba(255,220,120,0.75)'); fg.addColorStop(0.5, 'rgba(255,120,30,0.45)'); fg.addColorStop(1, 'rgba(200,50,10,0)');
          ctx.fillStyle = fg; ctx.beginPath(); ctx.ellipse(cx2, my, R2 * 1.1, R2 * 0.75, 0, 0, 6.283); ctx.fill();
        }
      }

      // ----- catastrophic failure -----
      if (t4 != null && simT >= t4) {
        const st = simT - t4;
        const cx = X(g.L * 0.5), cyy = Y(0);
        const fl = Math.exp(-st / 6e-5);
        const rg = ctx.createRadialGradient(cx, cyy, 0, cx, cyy, 5 * o.hs);
        rg.addColorStop(0, `rgba(255,255,230,${0.95 * fl})`); rg.addColorStop(0.3, `rgba(255,160,60,${0.6 * fl})`); rg.addColorStop(1, 'rgba(255,60,20,0)');
        ctx.fillStyle = rg; ctx.fillRect(0, o.top, o.w, o.h);
        // cracks in the chamber
        ctx.strokeStyle = '#1a0d0a'; ctx.lineWidth = 2;
        for (let k = 0; k < 5; k++) {
          const a0 = g.L * (0.2 + k * 0.15);
          ctx.beginPath(); ctx.moveTo(X(a0), Y(-g.maxR)); ctx.lineTo(X(a0 + 0.08), Y(-g.maxR * 0.6)); ctx.lineTo(X(a0 - 0.04), Y(-g.maxR * 0.35)); ctx.stroke();
          ctx.beginPath(); ctx.moveTo(X(a0 + 0.05), Y(g.maxR)); ctx.lineTo(X(a0 - 0.05), Y(g.maxR * 0.55)); ctx.stroke();
        }
        // fragments
        const pxPerS = 2.5 * o.hs / 3.5e-4;
        for (const f of P.frags) {
          const d = f.sp * pxPerS * st;
          const fx = cx + Math.cos(f.ang) * d, fy = cyy + Math.sin(f.ang) * d * 0.8;
          ctx.save(); ctx.translate(fx, fy); ctx.rotate(f.rot * st * 1e3);
          ctx.fillStyle = f.seed > 0.55 ? '#7d8188' : caseCol.color;
          ctx.beginPath();
          const fs = Math.max(2, f.sz * o.hs);
          for (let k = 0; k < f.sides; k++) { const an = k / f.sides * 6.283; ctx.lineTo(Math.cos(an) * fs * (0.6 + 0.4 * ((k * 7 + f.seed * 10) % 1)), Math.sin(an) * fs * 0.7); }
          ctx.closePath(); ctx.fill(); ctx.restore();
        }
      }

      // ----- HUD -----
      ctx.font = '600 13px ui-sans-serif, system-ui, sans-serif';
      ctx.textBaseline = 'top'; ctx.textAlign = 'left';
      ctx.fillStyle = lane.color;
      ctx.beginPath(); ctx.arc(14, o.top + 16, 5, 0, 6.283); ctx.fill();
      ctx.fillStyle = '#f0efec';
      ctx.fillText(lane.title, 26, o.top + 9);
      ctx.font = '12px ui-monospace, SFMono-Regular, Menlo, monospace';
      ctx.fillStyle = '#c3c2b7';
      const U = root.Units;
      const live = simT < 0
        ? 'Striker released — firing pin travelling (lock time, not to scale)'
        : B.flying
          ? `In flight   v ${U.v(B.v).padStart(9)}   past the muzzle ${fmtDist(B.past)}   drop ${U.system === 'imperial' ? U.num(B.drop / IN, 2) + ' in' : U.num(B.drop * 1000, 1) + ' mm'}   chamber P ${U.p(s.Pb)}`
          : `P ${U.p(s.Pb).padStart(11)}   v ${U.v(B.v).padStart(9)}   travel ${U.l(B.travel, U.system === 'imperial' ? 2 : 0).padStart(8)}   burnt ${String(Math.round(s.z * 100)).padStart(3)}%   gas ${U.t(Math.max(300, s.T))}`;
      ctx.fillText(live, 26, o.top + 28);

      // status badge
      const badge = this.badgeFor(run, simT, lvl, stuck);
      if (badge) {
        ctx.font = '600 12px ui-sans-serif, system-ui, sans-serif';
        const tw = ctx.measureText(badge.text).width + 18;
        ctx.fillStyle = badge.color;
        this.roundRect(o.w - tw - 10, o.top + 8, tw, 22, 11); ctx.fill();
        ctx.fillStyle = badge.ink; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
        ctx.fillText(badge.text, o.w - tw / 2 - 10, o.top + 19.5);
      }

      // off-screen bullet arrow
      if (!bulletVisible && simT > 0 && !res.squib) {
        const right = X(baseA) >= o.w;
        const ay = Math.max(HUD_H + 10, Math.min(o.h - RULER_H - 10, Y(dropA)));
        const ax = right ? o.w - 12 : 12;
        ctx.fillStyle = '#e09a5e';
        ctx.beginPath(); ctx.moveTo(ax + (right ? 8 : -8), ay); ctx.lineTo(ax - (right ? 4 : -4), ay - 7); ctx.lineTo(ax - (right ? 4 : -4), ay + 7); ctx.fill();
        ctx.font = '500 11.5px ui-sans-serif, system-ui, sans-serif'; ctx.textBaseline = 'middle'; ctx.textAlign = right ? 'right' : 'left';
        ctx.fillText('bullet', ax + (right ? -8 : 8), ay);
      }

      // event callouts (shown for ~1 s of playback after they happen)
      const hold = o.rate * 1.1;
      let row = 0;
      const active = P.calls.filter(c => simT >= c.t && simT <= c.t + hold).slice(-2).reverse();
      for (const c of active) {
        const fade = Math.min(1, (c.t + hold - simT) / (hold * 0.3));
        const ax = c.a != null ? X(c.a) : X(Math.min(muzzleA, baseA + g.bulletLen * 0.5));
        const yy = o.top + o.h - RULER_H - 16 - row * 20;
        row++;
        ctx.globalAlpha = fade;
        this.tag(Math.min(o.w - 8, Math.max(8, ax)), yy, c.text, c.bad ? '#d03b3b' : '#3a3a36', c.right ? 'right' : 'center', true);
        ctx.globalAlpha = 1;
      }
    }

    badgeFor(run, simT, lvl, stuck) {
      if (stuck) return { text: 'SQUIB', color: '#d03b3b', ink: '#fff' };
      if (lvl >= 4) return { text: '💥 Catastrophic', color: '#d03b3b', ink: '#fff' };
      if (lvl === 3) return { text: '⚠ Case failure', color: '#d03b3b', ink: '#fff' };
      if (lvl === 2) return { text: '⚠ Proof pressure', color: '#ec835a', ink: '#1a1a19' };
      if (lvl === 1) return { text: '⚠ Above MAP', color: '#fab219', ink: '#1a1a19' };
      if (run.res.events.tExit != null && simT >= run.res.events.tExit) return { text: '✓ ' + root.Units.v(run.stats.mv), color: '#0ca30c', ink: '#fff' };
      return null;
    }

    tag(x, y, text, bg, align, small) {
      const ctx = this.ctx;
      ctx.font = (small ? '500 11.5px' : '600 12px') + ' ui-sans-serif, system-ui, sans-serif';
      const tw = ctx.measureText(text).width + 12;
      let lx = align === 'center' ? x - tw / 2 : align === 'right' ? x - tw : x;
      lx = Math.max(4, Math.min(this.canvas.width / (window.devicePixelRatio || 1) - tw - 4, lx));
      ctx.fillStyle = bg;
      this.roundRect(lx, y - 9, tw, 18, 5); ctx.fill();
      ctx.fillStyle = '#f0efec'; ctx.textAlign = 'left'; ctx.textBaseline = 'middle';
      ctx.fillText(text, lx + 6, y + 0.5);
    }
    roundRect(x, y, w, h, r) {
      const ctx = this.ctx;
      ctx.beginPath(); ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r);
      ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r); ctx.closePath();
    }
  }

  root.GunRenderer = GunRenderer;
  root.bulletFlight = { flight, flightTime, bulletAt, fmtDist };
  root.heatColor = heat;
  root.sampleAt = sampleAt;
})(window);
