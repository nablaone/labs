/*
 * Turns the user's selection (imperial/grains, like a reloading manual) into
 * an SI configuration for the physics engine, runs it, and grades the result.
 */
(function (root) {
  'use strict';
  const B = root.Ballistics || require('./physics.js');
  const D = root.PEData || require('./data.js');

  const GR = 6.479891e-5;   // kg per grain
  const IN = 0.0254;        // m per inch
  const PSI = 6894.757;     // Pa per psi
  const BULLET_DENSITY = 10500; // kg/m³ — jacketed lead average

  function derive(sel) {
    const cal = D.CALIBERS.find(c => c.id === sel.caliber);
    const cs = D.CASES.find(c => c.id === sel.case) || D.CASES[0];
    const powder = B.powderFromSpectrum(sel.powder);
    const dia = cal.bulletDia * IN;
    const area = Math.PI * dia * dia / 4;
    const mass = sel.bullet * GR;
    // bullet length from weight (form factor ~0.8 for pointed rifle bullets, 0.9 for pistol)
    const form = cal.type === 'rifle' ? 0.78 : 0.9;
    const bulletLen = mass / BULLET_DENSITY / (area * form);
    const exposed = (cal.coal - cal.caseLen) * IN;
    const seatDepth = Math.max(0.12 * bulletLen, bulletLen - exposed);
    const capacity = cal.capacity * GR / 1000 * cs.capFactor; // m³ (1 gr water = GR kg → GR/1000 m³)
    const usable = Math.max(capacity * 0.25, capacity - area * seatDepth);
    const charge = sel.charge * GR;
    const powderBulkVol = charge / powder.bulkDensity;
    const loadDensity = powderBulkVol / usable;
    const travel = Math.max(0.01, sel.barrel * IN - (cal.caseLen * IN - seatDepth));
    const caseWallArea = Math.PI * cal.caseDia * IN * cal.caseLen * IN;
    return { cal, cs, powder, dia, area, mass, bulletLen, seatDepth, capacity, usable, charge,
      powderBulkVol, loadDensity, travel, caseWallArea };
  }

  function makeCfg(d, sel, overrides) {
    return Object.assign({
      bulletMass: d.mass,
      charge: d.charge,
      primerMass: d.cal.primerGr * GR,
      boreArea: d.area,
      boreDia: d.dia,
      caseVolume: d.usable,
      travel: d.travel,
      powder: d.powder,
      engravePa: d.cal.engraveMPa * 1e6,
      frictionPa: d.cal.frictionMPa * 1e6,
      engraveLen: d.cal.engraveIn * IN,
      caseWallArea: d.caseWallArea,
    }, overrides || {});
  }

  /** Max charge (grains) that physically fits, allowing a compressed load. */
  function maxCharge(sel) {
    const d = derive(Object.assign({}, sel, { charge: 0 }));
    return d.usable * d.powder.bulkDensity * 1.2 / GR;
  }

  function grade(peakPsi, map, strength) {
    const r = peakPsi / (map * strength);
    const rel = peakPsi / map;
    if (r <= 1.0) return { level: 0, ratio: rel, label: 'Within MAP', desc: 'Peak chamber pressure is within the maximum average pressure for this cartridge.' };
    if (r <= 1.15) return { level: 1, ratio: rel, label: 'Above MAP', desc: 'Over the pressure limit. Expect flattened primers and sticky extraction. Brass life shortens.' };
    if (r <= 1.4) return { level: 2, ratio: rel, label: 'Proof-load territory', desc: 'Proof-test pressures — guns are tested once at this level. Cratered or pierced primers, ejector marks, case-head expansion.' };
    if (r <= 1.8) return { level: 3, ratio: rel, label: 'Case failure', desc: 'The case cannot contain this: blown primer, case-head separation, hot gas venting into the action.' };
    return { level: 4, ratio: rel, label: 'Catastrophic failure', desc: 'Pressure far beyond what the steel is designed for. The action or barrel can rupture — a "kaboom".' };
  }

  // the thresholds as absolute pressures (Pa), for drawing and events
  function failThresholds(map, strength) {
    return [1.0, 1.15, 1.4, 1.8].map(k => k * map * strength * PSI);
  }

  function run(sel) {
    const d = derive(sel);
    const res = B.simulate(makeCfg(d, sel));
    // velocity vs barrel length sweep: same load, long barrel, no venting
    const sweepMaxIn = Math.max(d.cal.barrel.max, sel.barrel) + 2;
    const sweepTravel = sweepMaxIn * IN - (d.cal.caseLen * IN - d.seatDepth);
    const sw = B.simulate(makeCfg(d, sel, { travel: sweepTravel, record: false, sweep: true, stopAtExit: true }));
    const offset = d.cal.caseLen * IN - d.seatDepth;
    const sweep = sw.sweep.map(([x, v, p, z]) => ({ barrelIn: (x + offset) / IN, v, p, z }))
      .filter(s => s.barrelIn >= Math.max(1, d.cal.barrel.min * 0.5));

    const peakPsi = res.peakPb / PSI;
    const g = grade(peakPsi, d.cal.map, d.cs.strength);
    const thresholds = failThresholds(d.cal.map, d.cs.strength);
    // when (if ever) the chamber pressure crossed each failure threshold
    const crossings = thresholds.map(th => {
      const s = res.samples.find(p => p.Pb >= th);
      return s ? s.t : null;
    });

    let status = g;
    if (res.squib) {
      const lodged = res.finalX / IN;
      status = {
        level: -1, ratio: g.ratio, label: res.finalX < 0.002 ? 'Squib — bullet did not move' : 'SQUIB — bullet stuck in the bore',
        desc: res.finalX < 0.002
          ? 'Not enough pressure to push the bullet into the rifling. It stays in the case/throat.'
          : `The gas ran out of push before the muzzle. The bullet is lodged ${lodged.toFixed(1)} in (${(res.finalX * 1000).toFixed(0)} mm) up the barrel. Firing another round behind it can burst the barrel.`,
      };
    }

    const mv = res.exit ? res.exit.v : 0;
    // free recoil: bullet momentum + gas jet (~1.5× its mass at muzzle velocity, simplified)
    const gunKg = d.cal.gunLb * 0.45359237;
    const impulse = d.mass * mv + d.charge * mv * 1.5;
    const recoilV = impulse / gunKg;
    return {
      sel, d, res, sweep, status, thresholds, crossings,
      stats: {
        peakPsi, peakPa: res.peakPb,
        mapPsi: d.cal.map,
        mv, me: res.exit ? res.exit.ek : 0,
        muzzlePa: res.exit ? res.exit.Pbase : 0,
        burntAtMuzzle: res.exit ? res.exit.z : res.samples[res.samples.length - 1].z,
        timeInBarrel: res.events.tExit,
        peakG: res.peakAcc / 9.80665,
        efficiency: res.exit ? res.exit.ek / res.energy.chemical : 0,
        loadDensity: d.loadDensity,
        recoilJ: 0.5 * gunKg * recoilV * recoilV,
        recoilV,
        peakT: res.peakT,
        rpm: res.exit ? mv / (d.cal.twist * IN) * 60 : 0,
      },
    };
  }

  root.PEModel = { run, derive, maxCharge, grade, GR, IN, PSI };
  if (typeof module !== 'undefined' && module.exports) module.exports = root.PEModel;
})(typeof window !== 'undefined' ? window : globalThis);
