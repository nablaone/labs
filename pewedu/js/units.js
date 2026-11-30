/* Unit conversion & formatting. Grains are always shown for bullet & powder weight. */
(function (root) {
  'use strict';
  const PSI = 6894.757, FT = 0.3048, IN = 0.0254, FTLBF = 1.3558179, GR = 6.479891e-5;

  const U = {
    system: 'metric',
    num(v, d = 0) {
      if (v == null || !isFinite(v)) return '—';
      return v.toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d });
    },
    // --- pressure ---
    pVal(pa) { return U.system === 'imperial' ? pa / PSI : pa / 1e6; },
    pUnit() { return U.system === 'imperial' ? 'psi' : 'MPa'; },
    p(pa, withAlt) {
      if (U.system === 'imperial') return U.num(Math.round(pa / PSI / 100) * 100) + ' psi';
      const s = U.num(pa / 1e6, 0) + ' MPa';
      return withAlt ? s + ' (' + U.num(pa / 1e5, 0) + ' bar)' : s;
    },
    // --- velocity ---
    vVal(ms) { return U.system === 'imperial' ? ms / FT : ms; },
    vUnit() { return U.system === 'imperial' ? 'fps' : 'm/s'; },
    v(ms) { return U.num(U.vVal(ms)) + ' ' + U.vUnit(); },
    // --- energy ---
    eVal(j) { return U.system === 'imperial' ? j / FTLBF : j; },
    eUnit() { return U.system === 'imperial' ? 'ft·lbf' : 'J'; },
    e(j) { return U.num(U.eVal(j)) + ' ' + U.eUnit(); },
    // --- length ---
    lVal(m) { return U.system === 'imperial' ? m / IN : m * 1000; },
    lUnit() { return U.system === 'imperial' ? 'in' : 'mm'; },
    l(m, d) { return U.num(U.lVal(m), d != null ? d : (U.system === 'imperial' ? 1 : 0)) + ' ' + U.lUnit(); },
    lenIn(inches, d) { return U.system === 'imperial' ? U.num(inches, d != null ? d : 1) + ' in' : U.num(inches * 25.4, 0) + ' mm'; },
    // --- mass (grains always) ---
    gr(grains, d = 1) { return U.num(grains, d) + ' gr'; },
    grFull(grains, d = 1) { return U.num(grains, d) + ' gr · ' + U.num(grains * GR * 1000, grains < 20 ? 2 : 1) + ' g'; },
    // --- temperature ---
    t(k) { return U.system === 'imperial' ? U.num((k - 273.15) * 9 / 5 + 32) + ' °F' : U.num(k - 273.15) + ' °C'; },
    // --- time (always SI: it's microseconds either way) ---
    time(s) {
      if (s == null) return '—';
      if (Math.abs(s) < 1e-3) return U.num(s * 1e6, 0) + ' µs';
      return U.num(s * 1e3, 3) + ' ms';
    },
    timeVal(s) { return s * 1e3; },
    // --- volume (case capacity) ---
    cap(grH2O) {
      const cc = grH2O * GR * 1000;
      return U.system === 'imperial' ? U.num(grH2O, 1) + ' gr H₂O' : U.num(cc, 2) + ' cm³';
    },
  };
  root.Units = U;
})(window);
