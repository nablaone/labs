# PewEdu — Inside the Shot

An educational, slowed-down simulation of what happens inside a rifle or handgun in the
first millisecond after the trigger breaks: primer ignition, pressure build-up, shot start,
engraving, peak pressure, powder burnout, muzzle exit and blast. It also shows squibs and overpressure.

Vanilla HTML/CSS/JS, with no build step and no dependencies. Open `index.html` in a browser.

## What you can change
- **Caliber**: 9mm Luger, .45 ACP, .357 Mag, .44 Mag, .223 Rem, 6.5 CM, .308 Win, .30-06, .300 Win Mag
- **Bullet weight** (grains)
- **Powder**: a *fictional* fast→slow burn-rate spectrum
- **Charge** (grains)
- **Barrel length**
- **Units**: imperial or metric. Bullet and powder weights are always shown in grains, with grams next to them.

## Features
- Cross-section animation drawn to scale (same scale on both axes). Default zoom is real physical size on screen (calibrate with a bank card); zoom/pan with the wheel or by dragging
- After muzzle exit the bullet keeps flying (air drag + gravity) for 100 m; the clock speeds up and the camera follows it
- Slow-motion playback, scrubbing and frame stepping
- Gas coloured by pressure, powder grains that burn away, bullet spin that follows the real twist rate, muzzle flash and fireball from unburnt powder, shock ring, smoke
- Squib (bullet lodged in the bore) and overpressure stages: above MAP, proof pressure, case failure, catastrophic failure
- Charts: chamber pressure vs time, velocity vs time, pressure vs travel, powder burnt vs time,
  muzzle velocity vs barrel length, and an energy budget

## Model (`js/physics.js`)
A lumped-parameter interior-ballistics model: pressure-dependent burn rate with a fast/slow form function,
Noble-Abel equation of state, energy balance (bullet and gas kinetic energy, friction and engraving, convective heat loss),
Lagrange pressure gradient, and choked outflow after muzzle exit. It is calibrated so that typical loads land at
realistic pressures and velocities.

**This is not load data.** The powders are made up, and real pressures depend on many factors this model leaves out.
