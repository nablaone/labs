/*
 * Cartridge, case and (fictional) powder data.
 * Dimensions are nominal/approximate, for illustration only.
 * Capacities are in grains of water to the case mouth.
 * MAP = maximum average pressure (SAAMI-style), psi.
 */
(function (root) {
  'use strict';

  const CALIBERS = [
    {
      id: '9mm', name: '9mm Luger', type: 'handgun',
      bulletDia: 0.355, caseLen: 0.754, caseDia: 0.391, rimDia: 0.394, coal: 1.169,
      capacity: 13.3, map: 35000, primer: 'Small Pistol', primerGr: 0.16,
      bullets: [115, 124, 147], defBullet: 124,
      barrel: { min: 2, max: 18, def: 4.5 },
      gunLb: 1.8, load: { s: 0.12, gr: 5.0 },
      engraveMPa: 9, frictionMPa: 3.5, engraveIn: 0.12, twist: 10,
    },
    {
      id: '45acp', name: '.45 ACP', type: 'handgun',
      bulletDia: 0.452, caseLen: 0.898, caseDia: 0.476, rimDia: 0.480, coal: 1.275,
      capacity: 25.0, map: 21000, primer: 'Large Pistol', primerGr: 0.2,
      bullets: [185, 200, 230], defBullet: 230,
      barrel: { min: 3, max: 16, def: 5 },
      gunLb: 2.4, load: { s: 0.12, gr: 5.3 },
      engraveMPa: 6, frictionMPa: 2.5, engraveIn: 0.12, twist: 16,
    },
    {
      id: '357mag', name: '.357 Magnum', type: 'handgun',
      bulletDia: 0.357, caseLen: 1.290, caseDia: 0.379, rimDia: 0.440, coal: 1.590,
      capacity: 26.2, map: 35000, primer: 'Small Pistol Magnum', primerGr: 0.2,
      bullets: [125, 158, 180], defBullet: 158,
      barrel: { min: 2, max: 20, def: 4 },
      gunLb: 2.5, load: { s: 0.36, gr: 13.8 },
      engraveMPa: 9, frictionMPa: 3.5, engraveIn: 0.12, twist: 18.75,
    },
    {
      id: '44mag', name: '.44 Remington Magnum', type: 'handgun',
      bulletDia: 0.429, caseLen: 1.285, caseDia: 0.457, rimDia: 0.514, coal: 1.610,
      capacity: 37.6, map: 36000, primer: 'Large Pistol Magnum', primerGr: 0.24,
      bullets: [200, 240, 300], defBullet: 240,
      barrel: { min: 3, max: 20, def: 6.5 },
      gunLb: 3.0, load: { s: 0.38, gr: 20.0 },
      engraveMPa: 9, frictionMPa: 3.5, engraveIn: 0.12, twist: 20,
    },
    {
      id: '223', name: '.223 Remington', type: 'rifle',
      bulletDia: 0.224, caseLen: 1.760, caseDia: 0.376, rimDia: 0.378, coal: 2.260,
      capacity: 28.8, map: 55000, primer: 'Small Rifle', primerGr: 0.22,
      bullets: [55, 62, 77], defBullet: 55,
      barrel: { min: 7, max: 30, def: 20 },
      gunLb: 7.5, load: { s: 0.58, gr: 23.0 },
      engraveMPa: 24, frictionMPa: 7, engraveIn: 0.15, twist: 8,
    },
    {
      id: '65cm', name: '6.5 Creedmoor', type: 'rifle',
      bulletDia: 0.264, caseLen: 1.920, caseDia: 0.470, rimDia: 0.473, coal: 2.825,
      capacity: 52.5, map: 62000, primer: 'Large Rifle', primerGr: 0.28,
      bullets: [120, 140, 147], defBullet: 140,
      barrel: { min: 12, max: 30, def: 24 },
      gunLb: 9, load: { s: 0.72, gr: 40.0 },
      engraveMPa: 24, frictionMPa: 7, engraveIn: 0.15, twist: 8,
    },
    {
      id: '308', name: '.308 Winchester', type: 'rifle',
      bulletDia: 0.308, caseLen: 2.015, caseDia: 0.470, rimDia: 0.473, coal: 2.800,
      capacity: 56.0, map: 62000, primer: 'Large Rifle', primerGr: 0.28,
      bullets: [150, 168, 175], defBullet: 150,
      barrel: { min: 10, max: 30, def: 22 },
      gunLb: 8.5, load: { s: 0.62, gr: 45.0 },
      engraveMPa: 24, frictionMPa: 7, engraveIn: 0.15, twist: 10,
    },
    {
      id: '3006', name: '.30-06 Springfield', type: 'rifle',
      bulletDia: 0.308, caseLen: 2.494, caseDia: 0.470, rimDia: 0.473, coal: 3.340,
      capacity: 68.0, map: 60000, primer: 'Large Rifle', primerGr: 0.28,
      bullets: [150, 165, 180], defBullet: 165,
      barrel: { min: 12, max: 30, def: 24 },
      gunLb: 8.5, load: { s: 0.72, gr: 54.0 },
      engraveMPa: 24, frictionMPa: 7, engraveIn: 0.15, twist: 10,
    },
    {
      id: '300wm', name: '.300 Winchester Magnum', type: 'rifle',
      bulletDia: 0.308, caseLen: 2.620, caseDia: 0.513, rimDia: 0.532, coal: 3.340,
      capacity: 93.0, map: 64000, primer: 'Large Rifle Magnum', primerGr: 0.32,
      bullets: [165, 180, 200], defBullet: 180,
      barrel: { min: 16, max: 32, def: 26 },
      gunLb: 9, load: { s: 0.84, gr: 71.0 },
      engraveMPa: 24, frictionMPa: 7, engraveIn: 0.15, twist: 10,
    },
  ];

  const CASES = [
    { id: 'brass', name: 'Brass (commercial)', capFactor: 1.0, strength: 1.0, color: '#d7a74a', shade: '#9c7128' },
    { id: 'brass-mil', name: 'Brass, military (thicker web & walls)', capFactor: 0.955, strength: 1.08, color: '#c99a3e', shade: '#8a6322' },
    { id: 'nickel', name: 'Nickel-plated brass', capFactor: 1.0, strength: 0.98, color: '#c9ccd1', shade: '#80858c' },
    { id: 'steel', name: 'Lacquered steel (Berdan)', capFactor: 0.97, strength: 0.9, color: '#6f7a5a', shade: '#454c37' },
    { id: 'alu', name: 'Aluminum (single-use)', capFactor: 1.03, strength: 0.75, color: '#a7b0bb', shade: '#68717c' },
  ];

  // Fictional powders laid out on the burn-rate spectrum (0 = fastest, 1 = slowest).
  const POWDER_MARKS = [
    { s: 0.00, name: 'Flash-1',   kind: 'Very fast flake — target pistol, shotgun' },
    { s: 0.12, name: 'Flash-4',   kind: 'Fast flake — standard pistol' },
    { s: 0.25, name: 'Pistol-7',  kind: 'Medium pistol — +P loads' },
    { s: 0.37, name: 'Magnum-9',  kind: 'Slow ball — magnum revolver' },
    { s: 0.50, name: 'Rifle-30',  kind: 'Fast rifle — small cases, short barrels' },
    { s: 0.62, name: 'Rifle-45',  kind: 'Medium rifle — standard rifle cartridges' },
    { s: 0.74, name: 'Rifle-60',  kind: 'Medium-slow — heavy bullets, long barrels' },
    { s: 0.86, name: 'Mag-80',    kind: 'Slow — magnum rifle cases' },
    { s: 1.00, name: 'Mag-99',    kind: 'Very slow — overbore magnums' },
  ];

  function powderLabel(s) {
    let best = POWDER_MARKS[0];
    for (const p of POWDER_MARKS) if (Math.abs(p.s - s) < Math.abs(best.s - s)) best = p;
    const exact = Math.abs(best.s - s) < 0.015;
    return { name: exact ? best.name : best.name + (s > best.s ? '+' : '−'), kind: best.kind };
  }

  root.PEData = { CALIBERS, CASES, POWDER_MARKS, powderLabel };
  if (typeof module !== 'undefined' && module.exports) module.exports = root.PEData;
})(typeof window !== 'undefined' ? window : globalThis);
