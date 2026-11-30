// Tactics: attacking moves, kicking and defensive systems. Same scene format
// as rules.js (actors, steps, ball, overlays), played by the Rules engine.
// Step verdicts here are 'key' (the decisive moment) or 'risk'.
// English text here, Polish overlay in lang-pl.js (CONTENT.pl.tactics).
(function () {
  'use strict';
  const C = { white: 'rgba(255,255,255,0.9)', run: '#93c5fd', red: '#f87171', gold: '#ffd60a', ok: '#22c55e' };
  const run = (a, b) => ({ type: 'arrow', a, b, color: C.run });
  const redRun = (a, b) => ({ type: 'arrow', a, b, color: C.red });

  const LIST = [
    {
      id: 'drawpass', kind: 'tactics',
      title: 'Draw and pass (2 v 1)', pl: 'Ściągnięcie i podanie (2 na 1)',
      view: { target: [1, 0, 2], yaw: Math.PI / 2, pitch: 0.85, dist: 26 },
      summary: [
        'The most basic attacking skill: two attackers against one defender. The ball carrier runs <b>straight at the defender</b> to “fix” them, then passes just before contact.',
        'If the carrier drifts sideways, the defender can cover both attackers. Running straight forces a choice — and either choice is wrong.',
      ],
      facts: [['When', 'any overlap, often out wide'], ['Key skill', 'running straight, timing of the pass'], ['Risk', 'passing too early lets the defender drift']],
      labels: { fix: 'fix the defender' },
      actors: { b12: [0, 12, -8, -2], b13: [0, 13, -9, 4], r13: [1, 13, 6, 1] },
      ball: { holder: 'b12' },
      steps: [
        { dur: 0.3, focus: ['b12', 'b13', 'r13'] },
        { dur: 1.4, focus: ['b12'], do: { b12: [-1.2, -0.6], b13: [-2.8, 4.4], r13: [2, 0.6] },
          show: [run([-8, -2], [-1.6, -0.7]), { type: 'mark', at: [2, 0.6], color: C.gold, label: 'fix' }] },
        { dur: 0.6, verdict: 'key', focus: ['b12', 'b13'], ball: { pass: 'b13', arc: 0.4 }, do: { b12: [-0.2, -0.4], r13: [0.4, -0.2], b13: [-1.6, 4.6] } },
        { dur: 1.4, focus: ['b13'], do: { b13: [12, 5.2], r13: [0.8, 1.2], b12: [0.6, 0] }, show: [run([-1.6, 4.6], [11, 5.2])] },
      ],
      captions: [
        'Two attackers against one defender — an overlap.',
        'Blue 12 runs straight at red 13’s inside shoulder, fixing the defender. Blue 13 stays wide and slightly behind.',
        'Red 13 must commit to the carrier. Just before contact, 12 passes.',
        'Blue 13 is through — line break.',
      ],
    },
    {
      id: 'loop', kind: 'tactics',
      title: 'Wraparound (loop)', pl: 'Pętla (wraparound)',
      view: { target: [-1, 0, 10], yaw: 1.65, pitch: 0.9, dist: 38 },
      summary: [
        'The fly-half passes to the inside centre, then <b>loops around behind</b> and takes the ball back further out.',
        'The defenders are marking one-to-one, so the looping player arrives as an <b>extra attacker</b> — creating an overlap where there was none.',
      ],
      facts: [['When', 'evenly matched lines, first phase'], ['Key skill', 'depth and timing of the loop'], ['Risk', 'a drifting defence can absorb the extra man']],
      labels: { extra: 'extra attacker' },
      actors: {
        b10: [0, 10, -6, -2], b12: [0, 12, -8, 3], b13: [0, 13, -10, 8], b11: [0, 11, -12, 14],
        r10: [1, 10, 6, -1], r12: [1, 12, 6, 4], r13: [1, 13, 6, 9], r11: [1, 11, 6, 14],
      },
      ball: { holder: 'b10' },
      // Every pass goes backwards: the receiver is always deeper (smaller x) than
      // the passer when the ball leaves the hands. Runs and passes are separate
      // steps, because a pass flies to where the receiver is at the end of its step.
      steps: [
        { dur: 0.3, focus: ['b10'] },
        { dur: 1.0, do: { b10: [-3, -2], b12: [-5, 3], b13: [-7, 8], b11: [-9, 14], r10: [3.5, -1], r12: [3.5, 4], r13: [3.5, 9], r11: [3.5, 14] } },
        { dur: 0.6, focus: ['b10', 'b12'], ball: { pass: 'b12', arc: 0.4 }, do: { b12: [-4.4, 3], b10: [-2.8, -1.2] } },
        { dur: 0.9, focus: ['b10'], do: { b10: [-5.6, 2.2], b12: [-3.6, 3.2], r12: [2.4, 3.6] }, show: [run([-2.8, -1.2], [-5.4, 2])] },
        { dur: 0.8, focus: ['b10'], do: { b10: [-4.4, 6], b12: [-3, 3.4], b13: [-6.6, 9.2], r12: [1.6, 3.4] }, show: [run([-5.6, 2.2], [-4.5, 5.8])] },
        { dur: 0.6, verdict: 'key', focus: ['b10', 'b12'], ball: { pass: 'b10', arc: 0.3 }, do: { b10: [-3.6, 6.6], r13: [2.6, 8.4] },
          show: [{ type: 'mark', at: [-3.6, 6.6], color: C.gold, label: 'extra' }] },
        { dur: 1.0, focus: ['b10', 'r13'], do: { b10: [-1, 7], r13: [0.4, 7.6], b13: [-2.4, 10.4], b11: [-3.6, 15], r11: [2.4, 13.4], r12: [1, 3.6] } },
        { dur: 0.5, focus: ['b13'], ball: { pass: 'b13', arc: 0.3 }, do: { b10: [-0.6, 7.2], b13: [-1.8, 10.6], b11: [-2.6, 15.2] } },
        { dur: 0.9, focus: ['b13', 'r11'], do: { b13: [0.4, 11], r11: [1.4, 12.2], b11: [-1.2, 15.4], r13: [0.2, 8.6] } },
        { dur: 0.5, verdict: 'key', focus: ['b11'], ball: { pass: 'b11', arc: 0.3 }, do: { b11: [-0.4, 15.8] } },
        { dur: 1.3, focus: ['b11'], do: { b11: [10, 16.5], b13: [1.4, 11.6], r11: [1, 12.6] }, show: [run([-0.4, 15.8], [9.6, 16.5])] },
      ],
      captions: [
        'Four attackers against four defenders, all marked one-to-one.',
        'The line attacks, each player a little deeper than the one inside.',
        'Blue 10 passes back to 12…',
        '…and runs around behind 12 — the “loop”.',
        'Red is still marking man-to-man; nobody picks up the looping 10.',
        '12 gives the ball back: blue 10 arrives as an extra attacker.',
        '10 runs at red 13 and draws the tackle…',
        '…then passes to 13, who is deeper and wider. Red 11 now faces two attackers.',
        '13 runs at red 11, who has to commit…',
        '…and 13 passes to 11 just before contact.',
        'Blue 11 goes down the touchline — the overlap paid off.',
      ],
    },
    {
      id: 'crosskick', kind: 'tactics',
      title: 'Cross-field kick', pl: 'Kopnięcie przez boisko',
      view: { target: [6, 0, 14], yaw: 1.85, pitch: 0.8, dist: 56 },
      summary: [
        'When the defence rushes up flat and narrow, the space is <b>behind it, on the far wing</b>. The fly-half kicks across the field for the winger to catch on the run.',
        'It skips every defender at once. It works best near the opponents’ line, against a defence whose back three are out of position.',
      ],
      facts: [['When', 'flat, narrow defence; wing unmarked'], ['Key players', 'fly-half (kicker), far winger'], ['Risk', 'a poor kick hands possession back']],
      labels: { space: 'space' },
      actors: {
        b10: [0, 10, -4, -8], b12: [0, 12, -6, -3], b13: [0, 13, -7, 3], b14: [0, 14, -3, 29],
        r10: [1, 10, 4, -7], r12: [1, 12, 4, -1], r13: [1, 13, 4, 5], r11: [1, 11, 4, 14], r15: [1, 15, 26, -4],
      },
      ball: { holder: 'b10' },
      steps: [
        { dur: 0.3, focus: ['b10', 'b14'], show: [{ type: 'ring', at: [14, 28], r: 6, color: C.gold, label: 'space' }] },
        { dur: 1.7, verdict: 'key', focus: ['b14'], ball: { pass: 'b14', arc: 11, kick: true }, do: { b14: [12, 29], r11: [7, 20], r10: [1, -7], r12: [1, -1], r13: [1, 5], r15: [24, 4] },
          show: [run([-3, 29], [11, 29]), { type: 'ring', at: [14, 28], r: 6, color: C.gold }] },
        { dur: 1.4, focus: ['b14'], do: { b14: [24, 29.5], r15: [21, 18], r11: [12, 23] }, show: [run([12, 29], [24, 29.5]), redRun([24, 4], [21, 17])] },
      ],
      captions: [
        'Red’s line is up flat and narrow, and red 15 is covering the left. The space is on blue’s right wing.',
        'Blue 10 kicks across the field; blue 14 catches it on the run.',
        'The defence has to turn and chase — blue 14 is clear.',
      ],
    },
    {
      id: 'boxkick', kind: 'tactics',
      title: 'Box kick', pl: 'Box kick',
      view: { target: [-20, 1, -24], yaw: 2.2, pitch: 0.45, dist: 34 },
      summary: [
        'From the base of a ruck in their own half, the scrum-half kicks <b>high over the ruck</b> towards the touchline. Chasers race to compete for the ball in the air.',
        'It trades possession for <b>territory</b>: either blue wins the ball back, or red catches it deep in their own half under pressure.',
      ],
      facts: [['When', 'exiting your own half'], ['Key players', 'scrum-half (kicker), chasing winger'], ['Risk', 'a long or flat kick gives a counter-attack']],
      labels: { contest: 'contest' },
      actors: {
        b9: [0, 9, -32, -23], b4: [0, 4, -30.8, -22.4, 'bind'], b8: [0, 8, -31.4, -21.4, 'down'], r6: [1, 6, -29.6, -22.4, 'bind'],
        b11: [0, 11, -31, -31], r11: [1, 11, -6, -30], r15: [1, 15, -4, -10],
      },
      ball: { holder: 'b9' },
      steps: [
        { dur: 0.3, focus: ['b9'] },
        { dur: 2.0, verdict: 'key', focus: ['b11', 'r11'], ball: { pass: 'b11', arc: 18, kick: true }, do: { b11: [-12, -27.5, 'jump'], r11: [-11.2, -28.4, 'jump'], r15: [-8, -20] },
          show: [run([-31, -31], [-12.6, -27.8]), { type: 'mark', at: [-12, -27.5], color: C.gold, label: 'contest' }] },
        { dur: 0.8, focus: ['b11'], do: { b11: [-12, -27.5, 'stand'], r11: [-11.2, -28.4, 'stand'] } },
      ],
      captions: [
        'Ruck in blue’s own half. Blue 9 is at the base, blue 11 ready to chase.',
        'Blue 9 kicks high towards the touchline. Blue 11 chases and jumps to compete with red 11.',
        'Blue wins it back — and even if red had caught it, they would be deep in their own half: territory gained.',
      ],
    },
    {
      id: 'defence', kind: 'tactics',
      title: 'Blitz vs drift defence', pl: 'Obrona blitz i dryf',
      view: { target: [-3, 0, 22], yaw: 1.57, pitch: 0.9, dist: 38 },
      summary: [
        '<b>Blitz:</b> the defensive line rushes up together, fast. It cuts the attack’s time and space and drives them backwards — but if one defender is slow, or the attack kicks over the top, there is a hole behind.',
        '<b>Drift:</b> defenders advance more steadily and slide across, each covering the next attacker out, pushing the attack towards the touchline, which acts as an extra defender. Safer, but concedes some ground.',
      ],
      facts: [['Blitz', 'aggressive, wins collisions, risky'], ['Drift', 'patient, uses the touchline, gives ground'], ['Both need', 'a connected line and good communication']],
      labels: { gain: 'gain line', touch: 'touchline helps' },
      actors: {
        b10: [0, 10, -8, 12], b12: [0, 12, -10, 17], b13: [0, 13, -12, 22], b11: [0, 11, -14, 27],
        r10: [1, 10, 4, 12], r12: [1, 12, 4, 17], r13: [1, 13, 4, 22], r11: [1, 11, 4, 27],
      },
      ball: { holder: 'b10' },
      steps: [
        { dur: 0.3, show: [{ type: 'line', a: [-8, 8], b: [-8, 34], color: C.white, dash: [0.8, 0.6], label: 'gain', labelAt: [-8, 9] }] },
        { dur: 1.1, verdict: 'key', focus: ['r10', 'r12', 'r13', 'r11'],
          do: { r10: [-4, 11.8], r12: [-4.4, 16.8], r13: [-4.6, 21.8], r11: [-4.8, 26.6], b10: [-7, 12], b12: [-8.6, 17], b13: [-10.4, 22], b11: [-12, 27] },
          show: [redRun([4, 17], [-3.8, 16.8]), redRun([4, 22], [-4, 21.8]), { type: 'line', a: [-8, 8], b: [-8, 34], color: C.white, dash: [0.8, 0.6] }] },
        { dur: 0.7, ball: { pass: 'b12', arc: 0.4 }, do: { b12: [-8.4, 17], r12: [-7.8, 17] }, show: [{ type: 'line', a: [-8, 8], b: [-8, 34], color: C.white, dash: [0.8, 0.6] }] },
        { dur: 0.6, verdict: 'risk', focus: ['r13'], do: { r13: [-3.4, 22.6] } },
        { dur: 1.0, ball: { holder: 'b10' },
          do: { b10: [-8, 12], b12: [-10, 17], b13: [-12, 22], b11: [-14, 27], r10: [4, 12], r12: [4, 17], r13: [4, 22], r11: [4, 27] } },
        { dur: 1.2, verdict: 'key', focus: ['r10', 'r12', 'r13', 'r11'], ball: { pass: 'b12', arc: 0.4 },
          do: { b10: [-6, 12], b12: [-8.2, 17], b13: [-9.4, 22], b11: [-10.5, 27], r10: [0.5, 15], r12: [0.5, 19.5], r13: [0.5, 24], r11: [0.5, 29] },
          show: [redRun([4, 12], [0.6, 14.8]), redRun([4, 22], [0.6, 23.8])] },
        { dur: 1.2, ball: { pass: 'b13', arc: 0.4 },
          do: { b12: [-6.5, 17.4], b13: [-8.6, 23], b11: [-9, 29], r10: [-1, 17], r12: [-1.4, 21.4], r13: [-1.8, 25.6], r11: [-2, 30.4] },
          show: [{ type: 'line', a: [-20, 35], b: [10, 35], color: C.gold, dash: [1, 0.6], label: 'touch', labelAt: [7, 35] }] },
      ],
      captions: [
        'Four attackers against four defenders. The dashed line is the gain line.',
        'Blitz: red’s line rushes up together, fast.',
        'Blue 12 is caught behind the gain line before getting going.',
        'The risk: if one defender (red 13) is slow, a gap opens in the line.',
        'Now the same attack against a drift defence…',
        'Drift: red advances steadily and slides outwards, each defender covering the next attacker.',
        'The attack is pushed towards the touchline, which acts as an extra defender.',
      ],
    },
  ];

  window.Tactics = { LIST };
})();
