/* UI wiring: controls → simulation → animation, numbers and charts. */
(function () {
  'use strict';
  const D = window.PEData, M = window.PEModel, U = window.Units, C = window.Charts;
  const $ = id => document.getElementById(id);
  const F = window.bulletFlight;
  const RUN_COLOR = '#3987e5';
  const PRE_REAL = 0.9;      // seconds of playback for the firing-pin pre-roll
  const FLIGHT_M = 100;      // follow the bullet this far past the muzzle (m)
  const RAMP_TAU = 1.5;      // after muzzle exit the clock speeds up by e every RAMP_TAU real seconds
  const CSS_PX_PER_MM = 96 / 25.4;

  const state = {
    sel: null,
    current: null,
    playing: false,
    playT: 0,          // playback clock, real seconds
    rate: 1e-4,        // simulated seconds per real second
    lastFrame: null,
    // camera: zoom 1 = real physical size on screen
    zoom: 1, left: null, panY: 0, follow: true,
    pxPerMm: +localStorage.getItem('pewedu.pxPerMm') || CSS_PX_PER_MM,
  };

  /* ---------------- controls ---------------- */
  const calSel = $('caliber'), bulletSel = $('bullet');
  const powderIn = $('powder'), chargeIn = $('charge'), barrelIn = $('barrel');

  D.CALIBERS.forEach(c => calSel.add(new Option(`${c.name}  (${c.type})`, c.id)));

  function setCaliber(id) {
    const cal = D.CALIBERS.find(c => c.id === id);
    state.sel = {
      caliber: id,
      case: 'brass',
      bullet: cal.defBullet,
      powder: cal.load.s,
      charge: cal.load.gr,
      barrel: cal.barrel.def,
    };
    bulletSel.innerHTML = '';
    cal.bullets.forEach(b => bulletSel.add(new Option(U.grFull(b, 0), b)));
    syncControls();
  }

  function syncControls() {
    const s = state.sel, cal = D.CALIBERS.find(c => c.id === s.caliber);
    calSel.value = s.caliber; bulletSel.value = s.bullet;
    // rebuild bullet labels (units may have changed)
    [...bulletSel.options].forEach(o => { o.text = U.grFull(+o.value, 0); });
    powderIn.value = s.powder;
    barrelIn.min = cal.barrel.min; barrelIn.max = Math.max(cal.barrel.max, s.barrel); barrelIn.value = s.barrel;
    const maxC = M.maxCharge(s);
    chargeIn.max = (Math.ceil(maxC * 10) / 10).toFixed(1);
    if (s.charge > maxC) s.charge = Math.floor(maxC * 10) / 10;
    chargeIn.value = s.charge;
    labels();
  }

  function labels() {
    const s = state.sel, cal = D.CALIBERS.find(c => c.id === s.caliber);
    const pl = D.powderLabel(s.powder);
    $('powderName').textContent = pl.name;
    $('powderName').title = pl.kind;
    $('chargeVal').textContent = U.grFull(s.charge);
    $('barrelVal').textContent = U.lenIn(s.barrel);
    const d = M.derive(s);
    const ld = d.loadDensity;
    $('paramInfo').textContent = [
      `${pl.name}: ${pl.kind}`,
      s.charge <= 0 ? 'Empty case — primer only' : `Load density ${Math.round(ld * 100)}%${ld > 1 ? ' (compressed)' : ''} of ${U.cap(d.usable / (M.GR / 1000))}`,
      `Bullet Ø ${U.system === 'imperial' ? '.' + String(Math.round(cal.bulletDia * 1000)).padStart(3, '0') + ' in' : U.num(cal.bulletDia * 25.4, 2) + ' mm'}`,
      `travel ${U.l(d.travel)}`,
      `twist 1:${cal.twist} in`,
      `MAP ${U.p(cal.map * 6894.757, true)}`,
    ].join(' · ');
  }

  calSel.onchange = () => { setCaliber(calSel.value); rerun(true); };
  bulletSel.onchange = () => { state.sel.bullet = +bulletSel.value; rerun(true); };
  powderIn.oninput = () => { state.sel.powder = +powderIn.value; syncControls(); rerunSoon(); };
  chargeIn.oninput = () => { state.sel.charge = +chargeIn.value; labels(); rerunSoon(); };
  barrelIn.oninput = () => { state.sel.barrel = +barrelIn.value; labels(); rerunSoon(); };

  /* ---------------- units ---------------- */
  document.querySelectorAll('#units button').forEach(b => b.onclick = () => {
    U.system = b.dataset.u;
    document.querySelectorAll('#units button').forEach(x => x.classList.toggle('on', x === b));
    // event callouts embed formatted numbers: rebuild caches
    state.renderer.cache = new WeakMap();
    syncControls(); updateStats(); updateCharts(); drawFrame();
  });

  /* ---------------- running ---------------- */
  let pending = null;
  function rerunSoon() { clearTimeout(pending); pending = setTimeout(() => rerun(true), 120); }

  function rerun(restart) {
    state.current = M.run(Object.assign({}, state.sel));
    if (restart) { state.playT = 0; state.playing = true; state.follow = true; $('follow').checked = true; }
    updateStats(); updateCharts();
    updateScrubRange();
    drawFrame();
  }

  function title(run) {
    const s = run.sel, cal = run.d.cal;
    return `${cal.name} · ${U.gr(s.bullet, 0)} · ${D.powderLabel(s.powder).name} ${U.gr(s.charge)} · ${U.lenIn(s.barrel)} barrel`;
  }

  function lanes() {
    return [{ run: state.current, color: RUN_COLOR, title: title(state.current), name: '' }];
  }

  /* ---------------- stats table ---------------- */
  function updateStats() {
    const ls = lanes();
    const rows = [
      ['Status', r => `<span class="badge l${r.status.level}">${r.status.label}</span>`],
      ['Peak chamber pressure', r => U.p(r.stats.peakPa, true)],
      ['… share of MAP', r => Math.round(r.stats.peakPsi / r.stats.mapPsi * 100) + '%'],
      ['Muzzle velocity', r => r.res.squib ? '—' : U.v(r.stats.mv)],
      ['Muzzle energy', r => r.res.squib ? '—' : U.e(r.stats.me)],
      ['Time in barrel', r => U.time(r.stats.timeInBarrel)],
      ['Time to peak pressure', r => U.time(r.res.events.tPeak)],
      ['Powder burnt at muzzle', r => Math.round(r.stats.burntAtMuzzle * 100) + '%'],
      ['Pressure at muzzle', r => r.res.squib ? '—' : U.p(r.stats.muzzlePa, true)],
      ['Peak gas temperature', r => U.t(r.stats.peakT)],
      ['Peak bullet acceleration', r => U.num(r.stats.peakG) + ' g'],
      ['Bullet spin at muzzle', r => r.res.squib ? '—' : U.num(r.stats.rpm) + ' rpm'],
      ['Efficiency (bullet KE ÷ powder energy)', r => r.res.squib ? '—' : Math.round(r.stats.efficiency * 100) + '%'],
      ['Load density', r => Math.round(r.stats.loadDensity * 100) + '%'],
      ['Free recoil energy', r => r.res.squib ? '—' : U.e(r.stats.recoilJ) + ` (${U.num(r.d.cal.gunLb, 1)} lb gun)`],
    ];
    let html = '<tbody>';
    for (const [label, f] of rows) html += `<tr><th>${label}</th>${ls.map(l => `<td>${f(l.run)}</td>`).join('')}</tr>`;
    html += '</tbody>';
    $('stats').innerHTML = html;
    const r = state.current;
    $('statusBox').className = 'status-box l' + r.status.level;
    $('statusBox').innerHTML = `<b>${r.status.label}.</b> ${r.status.desc}` +
      (r.status.level >= 3 ? ' <i>(The pressure curve shown assumes the gun holds together, so you can see how far past the limit it goes.)</i>' : '');
    const mapPa = r.d.cal.map * 6894.757;
    $('mapMark').style.left = (Math.pow(1 / 1.25, 0.7) * 100) + '%';
    $('mapMark').title = 'MAP ' + U.p(mapPa);
  }

  /* ---------------- charts ---------------- */
  const tFmt = v => U.num(v * 1000, v < 0.002 ? 2 : 1);
  const charts = {
    pt: new C.LineChart($('cPT'), { xLabel: 'time (ms)', xFmt: v => U.num(v, 2), xFmtTip: v => U.num(v * 1000) + ' µs', yFmt: v => U.num(v), refMaxStretch: 1.5 }),
    vt: new C.LineChart($('cVT'), { xLabel: 'time (ms)', xFmt: v => U.num(v, 2), xFmtTip: v => U.num(v * 1000) + ' µs', yFmt: v => U.num(v) }),
    px: new C.LineChart($('cPX'), { yFmt: v => U.num(v), refMaxStretch: 1.5 }),
    zt: new C.LineChart($('cZT'), { xLabel: 'time (ms)', xFmt: v => U.num(v, 2), xFmtTip: v => U.num(v * 1000) + ' µs', yFmt: v => U.num(v) + '%' }),
    vb: new C.LineChart($('cVB'), { yFmt: v => U.num(v), yMin: null }),
  };
  const energy = new C.StackBars($('cE'));

  function thin(arr, max) { if (arr.length <= max) return arr; const k = arr.length / max; const o = []; for (let i = 0; i < max; i++) o.push(arr[Math.floor(i * k)]); o.push(arr[arr.length - 1]); return o; }

  function updateCharts() {
    const ls = lanes();
    const pU = U.pUnit(), vU = U.vUnit(), lU = U.lUnit();
    const tEnd = r => (r.res.events.tExit != null ? r.res.events.tExit * 1.15 : r.res.tEnd);
    const tMax = Math.max(...ls.map(l => tEnd(l.run))) * 1000;
    const ser = (f, xf) => ls.map(l => {
      const pts = thin(l.run.res.samples, 900).filter(s => s.t * 1000 <= tMax).map(s => [xf(s), f(s, l.run)]);
      return { color: l.color, label: l.name, points: pts };
    });
    const maps = [...new Set(ls.map(l => l.run.d.cal.map))];
    const refs = maps.map(m => ({ y: U.pVal(m * 6894.757), label: 'MAP ' + U.p(m * 6894.757), color: '#d03b3b' }));

    charts.pt.set(ser(s => U.pVal(s.Pb), s => s.t * 1000), refs, { yLabel: 'pressure (' + pU + ')', xMax: tMax, xMin: 0 });
    charts.vt.set(ser(s => U.vVal(s.v), s => s.t * 1000), [], { yLabel: 'velocity (' + vU + ')', xMax: tMax, xMin: 0 });
    charts.zt.set(ser(s => s.z * 100, s => s.t * 1000), [], { yLabel: 'burnt (%)', xMax: tMax, xMin: 0 });

    // pressure vs travel (only in the barrel)
    const pxS = ls.map(l => ({
      color: l.color, label: l.name,
      points: thin(l.run.res.samples.filter(s => l.run.res.events.tExit == null || s.t <= l.run.res.events.tExit), 900).map(s => [U.lVal(s.x), U.pVal(s.Pbase)]),
    }));
    pxS.forEach((s, i) => { const p = s.points[s.points.length - 1]; if (p && !ls[i].run.res.squib) s.marker = p; });
    charts.px.set(pxS, refs, { xLabel: 'bullet travel (' + lU + ')', xFmt: v => U.num(v, U.system === 'imperial' ? 0 : 0), xFmtTip: v => U.num(v, 1) + ' ' + lU, yLabel: 'base pressure (' + pU + ')', xMin: 0 });

    // velocity vs barrel length
    const vb = ls.map(l => {
      const pts = l.run.sweep.map(s => [U.system === 'imperial' ? s.barrelIn : s.barrelIn * 25.4, U.vVal(s.v)]);
      const at = l.run.res.squib ? null : [U.system === 'imperial' ? l.run.sel.barrel : l.run.sel.barrel * 25.4, U.vVal(l.run.stats.mv)];
      return { color: l.color, label: l.name, points: pts, marker: at };
    });
    charts.vb.set(vb, [], { xLabel: 'barrel length (' + lU + ')', xFmt: v => U.num(v), xFmtTip: v => U.num(v, U.system === 'imperial' ? 1 : 0) + ' ' + lU + ' barrel', yLabel: 'muzzle velocity (' + vU + ')' });

    // energy budget
    const cats = [
      { key: 'ke', label: 'Bullet kinetic energy', color: '#9085e9' },
      { key: 'gke', label: 'Moving gas & powder', color: '#d55181' },
      { key: 'fric', label: 'Friction / engraving', color: '#e66767' },
      { key: 'heat', label: 'Heat into case & barrel', color: '#a3a29a' },
      { key: 'gas', label: 'Still in the hot gas (blast)', color: '#66655f' },
      { key: 'unb', label: 'Unburnt powder', color: '#3b3b37', pattern: 'repeating-linear-gradient(45deg, transparent 0 4px, rgba(255,255,255,.14) 4px 6px)' },
    ];
    energy.set(ls.map(l => {
      const e = l.run.res.energy;
      return { label: l.name, color: l.color, values: { ke: e.bulletKE, gke: e.gasKE, fric: e.friction, heat: e.heat, gas: e.gasAtExit, unb: e.unburnt } };
    }), cats);
  }

  function updateChartCursor(simT) {
    const ls = lanes();
    const tx = ls.map(l => (simT >= 0 ? Math.min(simT, l.run.res.tEnd) * 1000 : null));
    charts.pt.setCursor(tx); charts.vt.setCursor(tx); charts.zt.setCursor(tx);
    charts.px.setCursor(ls.map(l => {
      if (simT < 0) return null;
      const s = window.sampleAt(l.run.res.samples, Math.min(simT, l.run.res.events.tExit || l.run.res.tEnd));
      return U.lVal(s.x);
    }));
  }

  /* ---------------- playback ----------------
   * playT is real (wall-clock) seconds since "Fire". Until the bullet leaves the
   * muzzle, sim time runs at a constant slow-motion rate; afterwards the clock
   * speeds up exponentially so the bullet's flight fits in a few seconds.
   */
  state.renderer = new window.GunRenderer($('sim'));
  const run = () => state.current;
  const tExit = () => run().res.events.tExit;
  const flightEnd = () => F.flightTime(run(), FLIGHT_M);
  const inBarrelReal = () => (tExit() != null ? tExit() : run().res.tEnd) / state.rate;

  function simFromPlay(p) {
    const u = p - PRE_REAL;
    if (u < 0 || tExit() == null || u <= inBarrelReal()) return u * state.rate;
    const ramp = state.rate * RAMP_TAU * (Math.exp((u - inBarrelReal()) / RAMP_TAU) - 1);
    return tExit() + Math.min(ramp, flightEnd());
  }
  function playFromSim(t) {
    if (t < 0 || tExit() == null || t <= tExit()) return PRE_REAL + t / state.rate;
    return PRE_REAL + inBarrelReal() + RAMP_TAU * Math.log(1 + (t - tExit()) / (state.rate * RAMP_TAU));
  }
  const playMax = () => tExit() == null ? PRE_REAL + run().res.tEnd / state.rate + 1.2 : playFromSim(tExit() + flightEnd()) + 1.0;
  const simTime = () => simFromPlay(state.playT);

  function updateScrubRange() { if (state.renderer) applyRate(); }

  function computeRate() {
    const v = $('rate').value;
    if (v !== 'auto') return +v;
    // pick a slow-motion factor so the in-barrel part plays in about 10 seconds
    const tb = tExit() != null ? tExit() * 1.3 : run().res.tEnd;
    return Math.max(2e-5, Math.min(1e-3, tb / 10));
  }
  function applyRate() {
    const t = simTime();
    state.rate = computeRate();
    if (t >= 0) state.playT = playFromSim(t);
    updateSlowmo();
  }
  $('rate').onchange = applyRate;
  $('play').onclick = togglePlay;
  $('restart').onclick = () => { state.playT = 0; state.playing = true; };
  const stepSim = dir => {
    state.playing = false;
    const t = simTime();
    if (tExit() != null && t + dir * 5e-6 > tExit()) state.playT = Math.max(0, Math.min(playMax(), state.playT + dir * 0.15));
    else state.playT = playFromSim(Math.max(0, Math.max(-1e-9, t) + dir * 5e-6));
    drawFrame();
  };
  $('back').onclick = () => stepSim(-1);
  $('fwd').onclick = () => stepSim(1);
  $('scrub').oninput = () => { state.playing = false; state.playT = (+$('scrub').value / 1000) * playMax(); drawFrame(); };
  document.addEventListener('keydown', e => {
    if (e.target.tagName === 'INPUT' && e.target.type !== 'range' || e.target.tagName === 'SELECT') return;
    if (e.code === 'Space') { e.preventDefault(); togglePlay(); }
    if (e.code === 'ArrowRight' && e.target.type !== 'range') stepSim(1);
    if (e.code === 'ArrowLeft' && e.target.type !== 'range') stepSim(-1);
  });
  function togglePlay() {
    if (!state.playing && state.playT >= playMax() - 0.01) state.playT = 0;
    state.playing = !state.playing;
  }
  function updateSlowmo() {
    const t = simTime();
    const p = state.playT - PRE_REAL - inBarrelReal();
    const r = tExit() != null && t > tExit() && p > 0 ? state.rate * Math.exp(p / RAMP_TAU) : state.rate;
    $('slowmo').textContent = r >= 0.5 ? 'real time' : `slowed ${U.num(1 / r)}×`;
  }

  /* ---------------- camera: zoom, pan, follow ---------------- */
  const canvas = $('sim');
  const ZMIN = -2.8, ZMAX = 1;                        // log10 zoom range
  const pxPerIn = () => state.pxPerMm * 25.4 * state.zoom;
  const viewIn = () => canvas.clientWidth / pxPerIn();
  const homeLeft = () => -1.6;                          // bolt face a little in from the left edge

  function setZoom(z, anchorX) {
    z = Math.pow(10, Math.max(ZMIN, Math.min(ZMAX, Math.log10(z))));
    const ax = anchorX != null ? anchorX : canvas.clientWidth / 2;
    const worldAtAnchor = camLeft() + ax / pxPerIn();
    const oldPx = pxPerIn();
    state.zoom = z;
    state.left = worldAtAnchor - ax / pxPerIn();
    state.panY *= pxPerIn() / oldPx;
    zoomUi(); drawFrame();
  }
  function zoomUi() {
    $('zoom').value = Math.log10(state.zoom);
    const z = state.zoom;
    $('zoomLabel').textContent = Math.abs(z - 1) < 0.005 ? '1 : 1 real' : z > 1 ? `${U.num(z, z < 10 ? 1 : 0)} : 1` : `1 : ${U.num(1 / z, 1 / z < 10 ? 1 : 0)}`;
  }
  function camLeft() {
    if (state.left == null) state.left = homeLeft();
    if (state.follow && state.current) {
      // keep the bullet tip in view, at ~70% across, without scrolling back past the breech
      const tip = state.renderer.tipAt(run(), Math.max(0, simTime()));
      state.left = Math.max(homeLeft(), tip - viewIn() * 0.7);
    }
    return state.left;
  }
  function fitTo(worldIn) {
    state.follow = true; $('follow').checked = true; state.panY = 0;
    state.left = homeLeft();
    setZoom((canvas.clientWidth - 40) / (worldIn - homeLeft()) / (state.pxPerMm * 25.4), 0);
  }
  $('zoom').oninput = () => setZoom(Math.pow(10, +$('zoom').value));
  $('zoomIn').onclick = () => setZoom(state.zoom * 1.6);
  $('zoomOut').onclick = () => setZoom(state.zoom / 1.6);
  $('zoomReal').onclick = () => { state.panY = 0; setZoom(1); };
  $('zoomBarrel').onclick = () => fitTo(state.current.sel.barrel + 2);
  $('zoomFlight').onclick = () => fitTo(state.current.sel.barrel + FLIGHT_M / 0.0254 * 1.05);
  $('follow').onchange = () => { state.follow = $('follow').checked; drawFrame(); };

  canvas.addEventListener('wheel', e => {
    e.preventDefault();
    const rect = canvas.getBoundingClientRect();
    if (!e.ctrlKey && Math.abs(e.deltaX) > Math.abs(e.deltaY)) {
      state.follow = false; $('follow').checked = false;
      state.left = camLeft() + e.deltaX / pxPerIn(); drawFrame(); return;
    }
    setZoom(state.zoom * Math.exp(-e.deltaY * (e.ctrlKey ? 0.01 : 0.002)), e.clientX - rect.left);
  }, { passive: false });
  let drag = null;
  canvas.addEventListener('pointerdown', e => {
    drag = { x: e.clientX, y: e.clientY, left: camLeft(), panY: state.panY, moved: false };
    canvas.setPointerCapture(e.pointerId); canvas.classList.add('dragging');
  });
  canvas.addEventListener('pointermove', e => {
    if (!drag) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!drag.moved && Math.hypot(dx, dy) < 3) return;
    drag.moved = true;
    state.follow = false; $('follow').checked = false;
    state.left = drag.left - dx / pxPerIn();
    state.panY = drag.panY + dy;
    drawFrame();
  });
  canvas.addEventListener('pointerup', () => { drag = null; canvas.classList.remove('dragging'); });

  /* ---------------- screen calibration ---------------- */
  const dlg = $('calDialog'), card = $('calCard'), calSlider = $('calSlider');
  function calUi() {
    card.style.width = (85.6 * state.pxPerMm) + 'px';
    card.style.height = (53.98 * state.pxPerMm) + 'px';
    calSlider.value = state.pxPerMm;
    $('calInfo').textContent = `${U.num(state.pxPerMm * 25.4, 1)} px per inch`;
  }
  $('calibrate').onclick = () => { calUi(); dlg.showModal(); };
  calSlider.oninput = () => { state.pxPerMm = +calSlider.value; calUi(); drawFrame(); };
  $('calReset').onclick = () => { state.pxPerMm = CSS_PX_PER_MM; calUi(); drawFrame(); };
  $('calDone').onclick = () => { localStorage.setItem('pewedu.pxPerMm', state.pxPerMm); dlg.close(); drawFrame(); };

  /* ---------------- narration ---------------- */
  function phase(run, t) {
    const ev = run.res.events, st = run.stats;
    const lvl = run.crossings.reduce((a, tc, k) => (tc != null && t >= tc ? k + 1 : a), 0);
    if (t < 0) return ['Trigger', 'The sear releases the striker. The firing pin flies forward — this "lock time" takes a few milliseconds, far longer than the whole shot, so it is not to scale.'];
    if (lvl >= 4) return ['Catastrophic failure', `Chamber pressure passed ${U.p(run.thresholds[3])}. Neither the brass nor the steel is designed for this — the case ruptures and the action/barrel can fail. This is why load data and powder identity matter.`];
    if (lvl === 3) return ['Case failure', 'Pressure is beyond what the brass can contain. The primer blows out or the case head lets go, and gas at thousands of degrees jets backward into the action — toward the shooter\'s face.'];
    if (t < 3e-5) return ['Primer ignition', 'The firing pin crushes the priming compound. It flashes, sending a jet of hot gas and glowing particles through the flash hole into the powder.'];
    if (ev.tShotStart == null || t < ev.tShotStart) {
      if (run.sel.charge <= 0) return ['Primer gas only', 'There is no powder. The only gas is the primer\'s tiny puff — it may be just enough to unseat the bullet.'];
      return ['Pressure builds', 'Flame spreads over the grain surfaces. Gas is trapped in a fixed volume, so pressure climbs steeply. The case swells against the chamber walls and seals the gas in. The bullet hasn\'t moved yet.'];
    }
    if (ev.tEngraved != null && t < ev.tEngraved) return ['Shot start & engraving', 'Pressure finally beats the neck tension: the bullet jumps forward into the rifling. The lands cut grooves into the jacket — the biggest resistance of the whole trip — and start the bullet spinning.'];
    if (ev.tStop != null && t >= ev.tStop - 3e-4) return ['SQUIB — bullet stuck', `Friction won. The gas ran out of push and the bullet stopped ${U.l(run.res.finalX)} into the bore. A shooter hears a weak "pop". Firing again would slam the next bullet into this plug.`];
    if (ev.tExit != null && t >= ev.tExit + 1.5e-3) {
      const b = F.bulletAt(run, t);
      return ['Free flight', `The bullet is ${F.fmtDist(b.past)} past the muzzle, still doing ${U.v(b.v)}. Nothing pushes it any more: air drag slowly bleeds off speed and gravity has already pulled it ${U.system === 'imperial' ? U.num(b.drop / 0.0254, 2) + ' in' : U.num(b.drop * 1000, 1) + ' mm'} below the bore line.`];
    }
    if (ev.tExit != null && t >= ev.tExit) {
      const unb = 1 - st.burntAtMuzzle;
      return ['Muzzle exit', `The bullet leaves at ${U.v(st.mv)}. Gas still at ${U.p(st.muzzlePa)} bursts out behind it — the muzzle blast. ` +
        (unb > 0.03 ? `${Math.round(unb * 100)}% of the powder never burnt in the barrel; it ignites in the air as a big fireball (flash).` : 'The powder was fully burnt inside the barrel, so the flash is mostly hot gas meeting air.')];
    }
    if (t < ev.tPeak) return ['Accelerating, pressure rising', `Powder is producing gas faster than the moving bullet makes room. Burn rate rises with pressure — a feedback loop. Peak will be ${U.p(run.res.peakPb)}.`];
    if (ev.tBurnout == null || t < ev.tBurnout) return ['Past peak — still burning', 'The bullet is now fast enough that the volume behind it grows faster than gas is made. Pressure falls but keeps pushing. ' + (ev.tExit != null && (ev.tBurnout == null || ev.tBurnout > ev.tExit) ? 'This powder will not finish burning before the muzzle.' : '')];
    return ['All powder burnt — expansion', 'No new gas now. The trapped gas expands and cools like a spring unwinding, still accelerating the bullet, but less with every inch.'];
  }

  const PHASE_ORDER = ['Trigger', 'Primer ignition', 'Pressure builds', 'Shot start & engraving', 'Accelerating, pressure rising', 'Past peak — still burning', 'All powder burnt — expansion', 'Muzzle exit', 'Free flight'];

  /* ---------------- frame loop ---------------- */
  function drawFrame() {
    const ls = lanes();
    const t = simTime();
    state.renderer.draw(ls[0], t, { rate: state.rate, preSim: PRE_REAL * state.rate, cam: { scale: pxPerIn(), left: camLeft(), panY: state.panY }, flightM: FLIGHT_M });
    const [ttl, txt] = phase(state.current, t);
    $('phaseTitle').textContent = ttl;
    $('phaseText').textContent = txt;
    const idx = PHASE_ORDER.indexOf(ttl);
    $('phaseStep').textContent = idx >= 0 ? idx + 1 : '!';
    $('phaseStep').classList.toggle('bad', idx < 0);
    $('clock').textContent = t < 0 ? 'T − lock time' : 't = ' + U.time(t);
    $('scrub').value = Math.round(state.playT / playMax() * 1000);
    $('play').textContent = state.playing ? '❚❚ Pause' : '▶ Fire';
    updateSlowmo();
    updateChartCursor(t);
  }

  function loop(ts) {
    if (state.lastFrame != null && state.playing) {
      const dt = Math.min(0.05, (ts - state.lastFrame) / 1000);
      state.playT += dt;
      if (state.playT >= playMax()) {
        if ($('loop').checked) state.playT = 0;
        else { state.playT = playMax(); state.playing = false; }
      }
      drawFrame();
    }
    state.lastFrame = ts;
    requestAnimationFrame(loop);
  }

  window.addEventListener('resize', drawFrame);

  // heat legend gradient
  const stops = [];
  for (let i = 0; i <= 10; i++) { const c = window.heatColor(i / 10); stops.push(`rgb(${c}) ${i * 10}%`); }
  $('heatBar').style.background = `linear-gradient(90deg, ${stops.join(',')})`;

  // boot
  zoomUi();
  setCaliber('308');
  rerun(false);
  state.playing = false;
  drawFrame();
  requestAnimationFrame(loop);
})();
