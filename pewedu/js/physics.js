/*
 * PewEdu — simplified interior ballistics engine.
 *
 * A "lumped parameter" model (the classic textbook approach):
 *   - Powder burns at a rate that depends on pressure (dz/dt = B · P^n · φ(z)).
 *   - Burnt powder becomes hot gas obeying the Noble-Abel equation of state
 *       P · (V − b·m_gas) = m_gas · R · T
 *   - Energy balance: chemical energy released = gas internal energy
 *       + bullet kinetic energy + gas kinetic energy + friction + heat lost to steel.
 *   - Lagrange gradient: pressure at the breech is higher than at the bullet base.
 *   - After the bullet leaves, gas escapes through the muzzle (choked flow).
 *
 * All internal units are SI (m, kg, s, Pa, J, K).
 * The powders are FICTIONAL. This is an educational toy, not load data.
 */
(function (root) {
  'use strict';

  const GAS = {
    F: 1.0e6,        // powder "force" / impetus, J/kg  (= R·T0)
    T0: 3000,        // adiabatic flame temperature, K
    gamma: 1.24,     // ratio of specific heats of propellant gas
    covolume: 1.0e-3,// Noble-Abel covolume, m³/kg
    rhoSolid: 1600,  // solid density of powder kernels, kg/m³
    Twall: 300,      // barrel steel temperature, K
  };
  GAS.R = GAS.F / GAS.T0;
  GAS.specificEnergy = GAS.F / (GAS.gamma - 1); // J/kg released when burnt

  /**
   * Burn-rate spectrum. s = 0 → fastest flake pistol powder, s = 1 → slowest magnum rifle powder.
   * Returns the physical parameters used by the burn law.
   */
  function powderFromSpectrum(s) {
    s = Math.min(1, Math.max(0, s));
    const T = (typeof globalThis !== 'undefined' && globalThis.TUNE) || {};
    // burn-rate coefficient anchors along the spectrum (log-interpolated), 1/s at 1 MPa^n
    const anchors = T.anchors || [[0, 480], [0.12, 300], [0.36, 105], [0.6, 62], [0.84, 42], [1, 31]];
    let B = anchors[anchors.length - 1][1];
    for (let i = 0; i < anchors.length - 1; i++) {
      const [s0, b0] = anchors[i], [s1, b1] = anchors[i + 1];
      if (s >= s0 && s <= s1) { B = Math.exp(Math.log(b0) + (Math.log(b1) - Math.log(b0)) * (s - s0) / (s1 - s0)); break; }
    }
    if (T.Bfast) B = T.Bfast;
    return {
      s,
      B,
      n: T.n || 0.55,                             // pressure exponent
      theta: T.theta != null ? T.theta : 0.3 - 0.8 * s, // shape: fast = degressive flakes, slow = progressive-ish
      bulkDensity: 700 + 300 * s,                 // kg/m³ (fluffy flakes vs dense extruded/ball)
    };
  }

  /**
   * cfg (SI):
   *  bulletMass, charge, primerMass, boreArea, caseVolume (usable, m³),
   *  travel (bullet travel to muzzle, m), powder (from powderFromSpectrum),
   *  engravePa, engraveLen, frictionPa, boreDia (for wall area), caseWallArea
   *  record (bool) — when false only muzzle numbers are kept
   */
  function simulate(cfg) {
    const g = GAS;
    const m = cfg.bulletMass;
    const c = cfg.charge;
    const cp = cfg.primerMass;
    const A = cfg.boreArea;
    const V0 = cfg.caseVolume;
    const L = cfg.travel;
    const pw = cfg.powder;
    const circumference = Math.PI * cfg.boreDia;
    const maxT = cfg.maxTime || 0.03;
    const recDt = cfg.recordDt || 1e-6;
    const tauPrimer = 25e-6;
    const tune = globalThis.TUNE || {};
    const H0 = tune.h0 || 1.0e4, H1 = tune.h1 || 5.0e4; // convective heat-transfer coefficients, W/m²K

    // state
    let t = 0, x = 0, v = 0;
    let z = 0, zp = 0;               // powder & primer burnt fractions
    let mOut = 0;                    // gas mass that has left through the muzzle
    let U = 0;                       // gas internal energy, J
    // start with air at 1 atm in the case so nothing divides by zero
    const airMass = 1.2 * V0;
    U = 101325 * V0 / (g.gamma - 1);
    let Erel = 0, Wbullet = 0, Wfric = 0, Qheat = 0, Eout = 0;
    let engraved = false, moving = false, exited = false;
    let tShotStart = null, tEngraved = null, tExit = null, tBurnout = null, tStop = null;
    let peakPb = 0, tPeak = 0, peakAcc = 0, peakT = 0;
    let exitState = null;
    let stoppedSince = null;
    const samples = [];
    let nextRec = 0;
    const sweep = cfg.sweep ? [] : null;  // [x, v] pairs (for velocity vs barrel length)
    let nextSweepX = 0;

    function gasMassInBore() { return airMass + c * z + cp * zp - mOut; }

    let steps = 0;
    while (t < maxT && steps < 2e6) {
      steps++;
      const mg = Math.max(1e-9, gasMassInBore());
      const solid = c * (1 - z) / g.rhoSolid;
      const Vfree = Math.max(1e-9, V0 + A * x - solid - g.covolume * (c * z + cp * zp));
      const ctot = c + cp;
      // Gas kinetic energy (Lagrange): moving gas+powder column ~ ctot·v²/6
      const Pmean = Math.max(0, (g.gamma - 1) * U / Vfree);
      const Pbase = Pmean / (1 + ctot / (3 * m));
      const Pbreech = Pbase * (1 + ctot / (2 * m));
      const T = Pmean * Vfree / (mg * g.R);

      // --- rates ---
      const PMPa = Pmean / 1e6;
      let dz = 0;
      if (z < 1 && c > 0) {
        // ignition needs some hot gas: below ~1 MPa nothing burns
        const ign = PMPa > 1 ? 1 : 0;
        const left = Math.max(0, 1 - z);
        // form function: progressive grains speed up as they burn, then the last slivers fade out
        const phi = Math.pow(Math.max(0.03, left), pw.theta) * Math.min(1, left / 0.06 + 0.02);
        dz = ign * pw.B * Math.pow(PMPa, pw.n) * phi;
      }
      const dzp = zp < 1 ? 1 / tauPrimer : 0;

      // resistance: engraving the rifling, then sliding friction
      let resistPa = cfg.frictionPa;
      if (x < cfg.engraveLen) {
        // engraving force rises then falls as the bearing surface enters the rifling
        resistPa = cfg.frictionPa + cfg.engravePa * Math.sin(Math.PI * Math.min(1, x / cfg.engraveLen + 0.15));
      }
      const resist = (exited ? 0 : resistPa) * A;
      const drive = exited ? 0 : Pbase * A;
      let acc = 0;
      if (moving || drive > resist) {
        if (!moving) { moving = true; tShotStart = t; }
        acc = (drive - resist) / m;
      }

      // heat transfer to the barrel / case walls (convective, pressure-driven)
      const wallArea = cfg.caseWallArea + circumference * Math.min(x, L) + 2 * A;
      const h = H0 + H1 * Math.pow(Math.max(0, PMPa) / 100, 0.8);
      const qdot = Math.max(0, h * wallArea * (T - g.Twall));

      // choked outflow after the bullet leaves the muzzle
      let mdotOut = 0;
      if (exited) {
        const crit = Math.pow(2 / (g.gamma + 1), (g.gamma + 1) / (2 * (g.gamma - 1)));
        mdotOut = 0.9 * A * Pmean * Math.sqrt(g.gamma / (g.R * Math.max(T, 200))) * crit;
      }

      // adaptive time step
      let dt = 2e-8;
      if (PMPa < 5 && !moving) dt = 2e-7;
      if (dz > 0) dt = Math.min(dt, 0.002 / dz);
      if (exited) dt = 5e-8;
      dt = Math.max(dt, 5e-9);

      // --- record ---
      if (t >= nextRec) {
        if (cfg.record !== false) {
          samples.push({
            t, x, v, a: acc, Pb: Pbreech, Pbase, Pm: Pmean, z, zp, T,
            ek: 0.5 * m * v * v, erel: Erel, q: Qheat, wf: Wfric, u: U, mg, mout: mOut,
          });
        }
        nextRec = t + recDt;
      }
      if (Pbreech > peakPb) { peakPb = Pbreech; tPeak = t; }
      if (acc > peakAcc) peakAcc = acc;
      if (T > peakT) peakT = T;

      // --- integrate (semi-implicit Euler) ---
      const dzStep = Math.min(dz * dt, 1 - z);
      const dzpStep = Math.min(dzp * dt, 1 - zp);
      const dE = g.specificEnergy * (c * dzStep + cp * dzpStep);
      Erel += dE;

      let vNew = v + acc * dt;
      if (moving && !exited && vNew <= 0) { vNew = 0; }
      const dx = 0.5 * (v + vNew) * dt;
      const workOnBullet = drive * dx;
      const fricWork = resist * dx;
      Wbullet += workOnBullet;
      Wfric += fricWork;
      const gasKEchange = ctot / 6 * (vNew * vNew - v * v);
      const dQ = qdot * dt;
      Qheat += dQ;
      // enthalpy carried away by escaping gas
      const dmOut = Math.min(mdotOut * dt, Math.max(0, mg - airMass * 0.5));
      const dEout = mg > 0 ? (U / mg) * g.gamma * dmOut : 0;
      Eout += dEout;
      mOut += dmOut;

      // expansion work: bullet (incl. friction) + kinetic energy of the moving gas/powder column
      U += dE - (exited ? 0 : workOnBullet + gasKEchange) - dQ - dEout;
      if (U < 0) U = 0;

      z += dzStep; zp += dzpStep;
      if (z > 0.9995 && tBurnout === null && c > 0) tBurnout = t;
      v = vNew; x += dx; t += dt;

      if (moving && !engraved && x >= cfg.engraveLen) { engraved = true; tEngraved = t; }

      // sweep: record velocity at every 1/4 inch of travel
      if (sweep && x >= nextSweepX) { sweep.push([x, v, Pbase, z]); nextSweepX += 0.00635; }

      if (!exited && x >= L) {
        exited = true; tExit = t;
        exitState = { v, Pb: Pbreech, Pm: Pmean, Pbase, z, T, t, ek: 0.5 * m * v * v, erel: Erel, q: Qheat, wf: Wfric, u: U, mg };
        if (cfg.stopAtExit) break;
      }
      if (exited && t > tExit + Math.min(0.6e-3, Math.max(0.25e-3, 0.6 * tExit)) && Pmean < 2e6) break;
      if (exited && t > tExit + 1.2e-3) break;

      // squib / stall detection: bullet stopped (or never started) and pressure no longer rising
      if (!exited) {
        const stalled = (moving && v === 0) || (!moving && zp >= 1);
        if (stalled && (z >= 0.999 || dz * 1e-4 < 1e-4) && Pbase * A <= resist * 1.0001) {
          if (stoppedSince === null) stoppedSince = t;
          if (t - stoppedSince > 3e-4) { tStop = t; break; }
        } else stoppedSince = null;
      }
    }

    // final sample
    if (cfg.record !== false) {
      const mg = Math.max(1e-9, gasMassInBore());
      const Vfree = Math.max(1e-9, V0 + A * x - c * (1 - z) / g.rhoSolid - g.covolume * (c * z + cp * zp));
      const Pm = (g.gamma - 1) * U / Vfree;
      const Pbase = Pm / (1 + (c + cp) / (3 * m));
      samples.push({ t, x, v, a: 0, Pb: Pbase * (1 + (c + cp) / (2 * m)), Pbase, Pm, z, zp, T: Pm * Vfree / (mg * g.R),
        ek: 0.5 * m * v * v, erel: Erel, q: Qheat, wf: Wfric, u: U, mg, mout: mOut });
    }

    const chemTotal = g.specificEnergy * (c + cp);
    return {
      samples, sweep,
      events: { tShotStart, tEngraved, tPeak, tBurnout, tExit, tStop },
      peakPb, peakAcc, peakT,
      exit: exitState,
      squib: !exited,
      finalX: x,
      tEnd: t,
      energy: {
        chemical: chemTotal,
        released: Erel,
        bulletKE: exitState ? exitState.ek : 0.5 * m * v * v,
        heat: exitState ? exitState.q : Qheat,
        friction: exitState ? exitState.wf : Wfric,
        gasAtExit: exitState ? exitState.u : U,
        gasKE: exitState ? (c + cp) / 6 * exitState.v * exitState.v : 0,
        unburnt: exitState ? g.specificEnergy * c * (1 - exitState.z) : g.specificEnergy * c * (1 - z),
      },
    };
  }

  const api = { GAS, powderFromSpectrum, simulate };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.Ballistics = api;
})(typeof window !== 'undefined' ? window : globalThis);
