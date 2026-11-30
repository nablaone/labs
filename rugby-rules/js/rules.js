// Rules: short animated scenes. Each rule has actors (blue team 0 attacks +x,
// red team 1), a starting ball, and steps. A step moves actors to new spots
// and poses, moves the ball (held / passed / free flight), shows ground
// overlays, and carries a verdict (ok / foul / info). Captions and overlay
// labels are per language: English here, Polish in lang-pl.js.
(function () {
  'use strict';
  const { fillPoly, strokeSeg, splitLine, groundCircle } = R3;

  // [height, forward lean, lift above ground] in metres
  const POSE = { stand: [1.85, 0, 0], bind: [1.15, 0.5, 0], down: [0.32, 1.6, 0], crouch: [1.45, 0.3, 0], jump: [1.85, 0, 1.2] };
  const C = { white: 'rgba(255,255,255,0.9)', ok: '#22c55e', foul: '#ef4444', blue: '#60a5fa', red: '#f87171', gold: '#ffd60a' };

  // Offside lines for a ruck or maul: blue at x = bx, red at x = rx.
  const off = (bx, rx, z0, z1, lzb, lzr) => [
    { type: 'line', a: [bx, z0], b: [bx, z1], color: C.blue, dash: [1, 0.6], label: 'blueLine', labelAt: [bx, lzb] },
    { type: 'line', a: [rx, z0], b: [rx, z1], color: C.red, dash: [1, 0.6], label: 'redLine', labelAt: [rx, lzr] },
  ];
  const RUCK_LINES = off(-2.0, 2.0, -18, 6, -16, -17.6);
  const MAUL_LINES_1 = off(38.0, 42.3, -35, -21, -33.5, -34.5);
  const MAUL_LINES_2 = off(42.0, 46.3, -35, -21, -33.5, -34.5);

  const NAMED = {
    lines: RUCK_LINES,
    lineout: [
      { type: 'line', a: [0, -35.5], b: [0, -16], color: C.white, dash: [0.8, 0.6], label: 'touch', labelAt: [0, -33.5] },
      { type: 'line', a: [-5, -30], b: [5, -30], color: C.gold, dash: [0.8, 0.5], label: 'five', labelAt: [-5, -30] },
      { type: 'line', a: [-5, -20], b: [5, -20], color: C.gold, dash: [0.8, 0.5], label: 'fifteen', labelAt: [-5, -20] },
    ],
    kickoff: [
      { type: 'line', a: [0, -30], b: [0, 30], color: C.blue, dash: [1, 0.6], label: 'kickers', labelAt: [0, -26] },
      { type: 'line', a: [10, -30], b: [10, 30], color: C.red, dash: [1, 0.6], label: 'receivers', labelAt: [10, -22] },
    ],
  };

  const RULES = [
    {
      id: 'forwardpass',
      title: 'Forward pass', pl: 'Podanie do przodu',
      view: { target: [0, 0, 5.5], yaw: Math.PI / 2, pitch: 0.85, dist: 30 },
      summary: [
        'You may run forward with the ball, but every <b>pass must go sideways or backwards</b> — never towards the opponents’ dead-ball line.',
        'Referees judge the direction the ball leaves the passer’s <b>hands</b>. Because everyone is running, a legal backward pass can still drift forward over the ground.',
      ],
      facts: [['Sanction', 'scrum, opponents put in'], ['Deliberate', 'penalty']],
      labels: { passer: 'passer', scrum: 'Scrum – red put-in' },
      actors: { b10: [0, 10, -6, 0], b12: [0, 12, -8, 5], b13: [0, 13, -10, 10], r10: [1, 10, 6, 1], r12: [1, 12, 6, 6], r13: [1, 13, 6, 11] },
      ball: { holder: 'b10' },
      steps: [
        { dur: 0.3, focus: ['b10'] },
        { dur: 1.4, do: { b10: [-1, 0], b12: [-2.6, 5], b13: [-4.4, 10], r10: [2.5, 1], r12: [2.5, 6], r13: [2.5, 11] } },
        { dur: 0.7, verdict: 'ok', focus: ['b10', 'b12'], ball: { pass: 'b12', arc: 0.4 },
          do: { b10: [0, 0.2], b12: [-1.4, 5], b13: [-3, 10], r10: [1.6, 1], r12: [1.8, 5.8], r13: [2, 10.5] },
          show: [{ type: 'line', a: [0, -2], b: [0, 13], color: C.white, dash: [0.8, 0.6], label: 'passer' }, { type: 'arrow', a: [0, 0.2], b: [-1.4, 5], color: C.ok }] },
        { dur: 1.0, focus: ['b12'], do: { b12: [1.2, 5.4], b13: [3.2, 10], b10: [0.8, 0.5], r10: [1.5, 1.5], r12: [2.6, 4.4], r13: [5, 11] } },
        { dur: 0.6, verdict: 'foul', focus: ['b12', 'b13'], ball: { pass: 'b13', arc: 0.4 }, do: { b12: [1.6, 5.5], b13: [3.8, 10.2] },
          show: [{ type: 'line', a: [1.6, -2], b: [1.6, 13], color: C.white, dash: [0.8, 0.6], label: 'passer' }, { type: 'arrow', a: [1.6, 5.5], b: [3.8, 10.2], color: C.foul }] },
        { dur: 0.6, verdict: 'foul', show: [{ type: 'mark', at: [1.6, 5.5], color: C.foul, label: 'scrum' }] },
      ],
      captions: [
        'Blue 10 has the ball. Support players stand behind and wide.',
        'The attack runs at the defence.',
        'The pass leaves the hands backwards → legal.',
        'Blue 12 carries the ball forward — running with it is always fine.',
        'Blue 12 throws to 13, who is ahead of the passer → forward pass.',
        'Whistle. Scrum to red where the pass was thrown.',
      ],
    },
    {
      id: 'knockon',
      title: 'Knock-on', pl: 'Wybicie do przodu',
      view: { target: [0, 0, -22], yaw: Math.PI / 2, pitch: 0.75, dist: 28 },
      summary: [
        'A <b>knock-on</b> is when a player loses the ball and it goes <b>forward</b> (towards the opponents’ dead-ball line) off their hand or arm, then touches the ground or another player.',
        'It is not a knock-on if the same player catches it again before it touches the ground or anyone else. Charging down an opponent’s kick is not a knock-on either.',
      ],
      facts: [['Sanction', 'scrum, opponents put in'], ['Deliberate', 'penalty, often a yellow card'], ['Advantage', 'the referee may let play run if the other team gains from it']],
      labels: { scrum: 'Scrum – red put-in' },
      actors: { b12: [0, 12, -6, -18], b11: [0, 11, -8, -25], r13: [1, 13, 6, -20], r11: [1, 11, 6, -27] },
      ball: { holder: 'b12' },
      steps: [
        { dur: 0.3, focus: ['b12'] },
        { dur: 1.3, do: { b12: [-1.5, -18.5], b11: [-3.2, -25], r13: [3, -20], r11: [3.5, -26.5] } },
        { dur: 0.7, verdict: 'ok', focus: ['b11'], ball: { pass: 'b11', arc: 0.4 },
          do: { b12: [-0.6, -18.6], b11: [-1.6, -25.2], r13: [2.4, -20.5], r11: [2.6, -26] } },
        { dur: 0.8, verdict: 'foul', focus: ['b11'], ball: { to: [1.8, 0.12, -25.4], arc: 0.6 }, do: { b11: [-0.4, -25.3, 'crouch'], r11: [2.4, -26.2] },
          show: [{ type: 'arrow', a: [-0.1, -25.3], b: [1.8, -25.4], color: C.foul }] },
        { dur: 0.6, verdict: 'foul', do: { b11: [-0.4, -25.3, 'stand'] }, show: [{ type: 'mark', at: [1.8, -25.4], color: C.foul, label: 'scrum' }] },
      ],
      captions: [
        'Blue 12 has the ball near the left touchline.',
        'Blue attack in full flow.',
        'Pass to blue 11 — legal.',
        'The catch is fumbled: the ball goes forward off the hands and hits the ground → knock-on.',
        'Unless red gains an advantage, the referee stops play: scrum, red put-in.',
      ],
    },
    {
      id: 'tackle',
      title: 'Tackle', pl: 'Szarża',
      view: { target: [-0.3, 0.4, 5], yaw: 1.25, pitch: 0.42, dist: 14 },
      summary: [
        'A <b>tackle</b> happens when the ball carrier is held by one or more opponents and brought to ground.',
        'Tackles must be below the line of the shoulders — contact with the head is penalised. Lifting and tipping a player is dangerous play.',
        'Once on the ground the ball must be available quickly: the tackled player releases or places it, and the tackler lets go and rolls away.',
      ],
      facts: [['Tackled player', 'release, place or pass at once'], ['Tackler', 'release and roll away'], ['Arriving players', 'on their feet, through the “gate”'], ['Sanction', 'penalty']],
      labels: {},
      actors: { b8: [0, 8, -6, 5], b4: [0, 4, -9, 3.5], r7: [1, 7, 4, 5.3], r6: [1, 6, 5, 1] },
      ball: { holder: 'b8' },
      steps: [
        { dur: 0.3, focus: ['b8', 'r7'] },
        { dur: 1.1, do: { b8: [-0.5, 5], r7: [0.5, 5.2], b4: [-4, 4], r6: [3, 2.5] } },
        { dur: 0.6, verdict: 'ok', focus: ['b8', 'r7'], do: { b8: [0, 5, 'down'], r7: [0.8, 5.7, 'down'], b4: [-2.5, 4.6], r6: [2.3, 3.4] } },
        { dur: 1.0, verdict: 'ok', focus: ['b8', 'r7'], ball: { to: [-0.5, 0.12, 5], arc: 0.15 }, do: { r7: [1.2, 7.4, 'down'], b4: [-1.9, 4.9], r6: [1.8, 4.2] },
          show: [{ type: 'arrow', a: [0.9, 6], b: [1.2, 7.2], color: C.ok }, { type: 'arrow', a: [0.3, 5], b: [-0.4, 5], color: C.ok }] },
        { dur: 1.0, verdict: 'ok', focus: ['b4', 'r6'], do: { b4: [-1.0, 5.0, 'bind'], r6: [0.1, 4.9, 'bind'] },
          show: [{ type: 'arrow', a: [-3.2, 5], b: [-1.4, 5], color: C.blue }, { type: 'arrow', a: [2.6, 3.6], b: [0.6, 4.7], color: C.red }] },
      ],
      captions: [
        'Blue 8 carries; red 7 lines up the tackle.',
        'Blue 8 runs at red 7.',
        'Tackle below the shoulders — both players go to ground.',
        'The tackled player places the ball back; the tackler releases and rolls away.',
        'Arriving players stay on their feet and come in from their own side, behind the ball (“the gate”). They bind — a ruck forms.',
      ],
    },
    {
      id: 'ruck',
      title: 'Ruck & offside', pl: 'Ruck i spalony',
      view: { target: [-0.5, 0, -5], yaw: 1.4, pitch: 0.8, dist: 30 },
      summary: [
        'A <b>ruck</b> forms when at least one player from each team, on their feet, are in contact over the ball on the ground. No hands in a ruck — the ball is won with the feet.',
        'Each team has an <b>offside line</b> through the hindmost foot of its last player in the ruck, parallel to the try line. Everyone not in the ruck must be behind their line, or get back behind it straight away.',
        'When the ball leaves the ruck, the ruck is over and the offside lines disappear.',
      ],
      facts: [['Hands in the ruck', 'penalty'], ['Offside', 'penalty'], ['Scrum-half', 'may stand at the hindmost foot to play the ball']],
      labels: { blueLine: 'blue offside line', redLine: 'red offside line', pen: 'Penalty – blue' },
      actors: {
        b8: [0, 8, -1.9, 1.1, 'down'], b6: [0, 6, -0.75, 0.35, 'bind'], b7: [0, 7, -0.75, -0.35, 'bind'], b4: [0, 4, -1.6, 0, 'bind'],
        r7: [1, 7, 0.75, 0, 'bind'], r6: [1, 6, 1.6, 0.25, 'bind'],
        b9: [0, 9, -1.7, -1.3], b10: [0, 10, -7, -5], b12: [0, 12, -9, -10],
        r10: [1, 10, 3, -4], r12: [1, 12, 3, -9], r13: [1, 13, 3, -14],
      },
      ball: { at: [-0.9, 0.12, 0] },
      steps: [
        { dur: 0.3 },
        { dur: 0.6, show: 'lines' },
        { dur: 1.0, verdict: 'foul', focus: ['r12'], do: { r12: [1.0, -6] }, show: ['lines', { type: 'mark', at: [1.0, -6], color: C.foul, label: 'pen' }] },
        { dur: 1.0, verdict: 'ok', focus: ['r12'], do: { r12: [2.6, -6.5] }, show: 'lines' },
        { dur: 0.8, verdict: 'ok', focus: ['b9'], ball: { pass: 'b9', arc: 0.2 }, do: { b9: [-2.2, -1.6] } },
        { dur: 1.2, verdict: 'ok', ball: { pass: 'b10', arc: 0.5 }, do: { b10: [-5.5, -6], r10: [0.5, -4.5], r12: [-0.3, -8.5], r13: [0.2, -13.5] },
          show: [{ type: 'arrow', a: [3, -9], b: [0.5, -9], color: C.red }, { type: 'arrow', a: [3, -14], b: [0.6, -14], color: C.red }] },
      ],
      captions: [
        'A ruck: players from both sides, on their feet, bound over the ball on the ground.',
        'Offside lines: through the hindmost foot of each team’s last player in the ruck.',
        'Red 12 creeps in front of red’s offside line without joining the ruck → offside. Penalty to blue.',
        'Done right: red 12 stays behind the line until the ruck is over.',
        'Blue 9 lifts the ball out — the ruck is over and the lines vanish.',
        'Now the red defence may rush up.',
      ],
    },
    {
      id: 'maul',
      title: 'Maul', pl: 'Maul',
      view: { target: [42, 0.6, -28], yaw: 1.95, pitch: 0.6, dist: 17 },
      summary: [
        'A <b>maul</b> forms when the ball carrier is held by one or more opponents and one or more of the carrier’s teammates bind on — at least three players, all on their feet, with the ball off the ground.',
        'The team with the ball may drive forward. Offside lines run through the hindmost foot of each team’s last player in the maul; players joining must come in from behind that foot, not from the side.',
        'If the maul stops, the referee calls “use it” and the ball must be played within 5 seconds.',
      ],
      facts: [['Minimum', '3 players: carrier, opponent, teammate'], ['Joining from the side', 'penalty'], ['Collapsing it', 'penalty'], ['Ball not used', 'scrum to the team not in possession at the start']],
      labels: { blueLine: 'blue offside line', redLine: 'red offside line', pen: 'Penalty – blue' },
      actors: {
        b4: [0, 4, 40, -28], b1: [0, 1, 39.2, -29.2], b3: [0, 3, 39.2, -26.8], b8: [0, 8, 37, -27], b6: [0, 6, 37, -29.5], b9: [0, 9, 36.5, -23],
        r5: [1, 5, 41.6, -28], r4: [1, 4, 42.2, -26.4], r7: [1, 7, 44.5, -31.5],
      },
      ball: { holder: 'b4' },
      steps: [
        { dur: 0.3, focus: ['b4'] },
        { dur: 0.8, verdict: 'ok', focus: ['b4', 'r5', 'b1', 'b3'],
          do: { r5: [40.8, -28, 'bind'], b1: [39.4, -28.6, 'bind'], b3: [39.4, -27.4, 'bind'] } },
        { dur: 0.8, verdict: 'ok', do: { b8: [38.6, -28, 'bind'], b6: [38.6, -29.2, 'bind'], r4: [41.6, -27.3, 'bind'] }, show: [MAUL_LINES_1] },
        { dur: 2.0, verdict: 'ok', focus: ['b8'], ball: { pass: 'b8', arc: 0.1 },
          do: { b4: [44, -28], b1: [43.4, -28.6], b3: [43.4, -27.4], b8: [42.6, -28], b6: [42.6, -29.2], r5: [44.8, -28], r4: [45.6, -27.3], b9: [40.5, -24.5], r7: [47, -31.5] },
          show: [MAUL_LINES_2] },
        { dur: 0.9, verdict: 'foul', focus: ['r7'], do: { r7: [43.6, -29.9, 'bind'] },
          show: [MAUL_LINES_2, { type: 'arrow', a: [46.5, -32.5], b: [44, -30.4], color: C.foul }, { type: 'mark', at: [43.6, -30.6], color: C.foul, label: 'pen' }] },
        { dur: 1.0, verdict: 'ok', focus: ['b9'], ball: { pass: 'b9', arc: 0.3 }, do: { b9: [41, -25.6] } },
      ],
      captions: [
        'Blue 4 has caught the lineout ball near red’s try line.',
        'Red 5 holds the carrier; blue 1 and 3 bind on → a maul.',
        'More players join from behind the hindmost foot. Each team now has an offside line.',
        'The ball is moved to the back and the maul drives forward.',
        'Red 7 joins from the side, in front of the hindmost foot → penalty to blue (the referee may play advantage).',
        'The maul stops: “use it!” — blue 9 takes the ball out within 5 seconds.',
      ],
    },
    {
      id: 'lineout',
      title: 'Lineout', pl: 'Aut',
      view: { target: [-0.5, 1.2, -27.5], yaw: 2.55, pitch: 0.45, dist: 20 },
      summary: [
        'A <b>lineout</b> restarts play after the ball goes into touch. Each team forms a line between the 5 m and 15 m lines, with a 1 m gap down the middle: the <b>line of touch</b>.',
        'The throw must go <b>straight</b> down the line of touch and travel at least 5 m. Jumpers may be lifted and supported, and must be brought back down safely.',
      ],
      facts: [['Not straight', 'opponents choose: lineout or scrum'], ['Throw', 'at least 5 m'], ['Gap between lines', '1 m']],
      labels: { touch: 'line of touch', five: '5 m', fifteen: '15 m', crooked: 'Not straight' },
      actors: {
        b2: [0, 2, 0.3, -35.7], b1: [0, 1, -0.6, -28.4], b4: [0, 4, -0.6, -27.4], b3: [0, 3, -0.6, -26.4], b6: [0, 6, -0.6, -24.4], b8: [0, 8, -0.6, -22.4], b9: [0, 9, -2.6, -19],
        r1: [1, 1, 0.6, -28.4], r4: [1, 4, 0.6, -27.4], r3: [1, 3, 0.6, -26.4], r6: [1, 6, 0.6, -24.4], r8: [1, 8, 0.6, -22.4],
      },
      ball: { holder: 'b2' },
      steps: [
        { dur: 0.3, focus: ['b2'], show: 'lineout' },
        { dur: 0.8, focus: ['b4', 'b1', 'b3'], do: { b4: [-0.6, -27.4, 'jump'], b1: [-0.6, -28.1, 'crouch'], b3: [-0.6, -26.7, 'crouch'] }, show: 'lineout' },
        { dur: 0.9, verdict: 'ok', focus: ['b4'], ball: { pass: 'b4', arc: 1.2 },
          show: ['lineout', { type: 'arrow', a: [0, -34.5], b: [0, -28.2], color: C.ok }] },
        { dur: 0.9, verdict: 'ok', focus: ['b9'], ball: { pass: 'b9', arc: 0.6 }, do: { b4: [-0.6, -27.4, 'stand'], b1: [-0.6, -28.4, 'stand'], b3: [-0.6, -26.4, 'stand'] } },
        { dur: 0.8, focus: ['b2', 'b4'], ball: { holder: 'b2' }, do: { b4: [-0.6, -27.4, 'jump'], b1: [-0.6, -28.1, 'crouch'], b3: [-0.6, -26.7, 'crouch'] }, show: 'lineout' },
        { dur: 1.0, verdict: 'foul', ball: { to: [-2.6, 0.12, -27], arc: 3.2 },
          show: ['lineout', { type: 'arrow', a: [0, -34.5], b: [-2.4, -27.3], color: C.foul }, { type: 'mark', at: [-2.6, -27], color: C.foul, label: 'crooked' }] },
      ],
      captions: [
        'Lines 1 m apart either side of the line of touch, between the 5 m and 15 m lines.',
        'Blue 4 is lifted by teammates 1 and 3.',
        'The throw goes straight down the line of touch and is caught at the top of the jump. Legal.',
        'The jumper is lowered safely and the ball goes to the scrum-half.',
        'Another throw…',
        'It drifts towards blue’s side → not straight. Red chooses: their own lineout throw or a scrum.',
      ],
    },
    {
      id: 'kickoffside',
      title: 'Offside at kicks', pl: 'Spalony przy kopnięciu',
      view: { target: [13, 0, 4], yaw: 1.57, pitch: 0.95, dist: 55 },
      summary: [
        'When a teammate kicks, every player <b>in front of the kicker</b> is offside. They may not move towards the ball or play it until they are put onside.',
        '<b>10-metre law:</b> an offside player within 10 m of where the ball lands (or of the opponent waiting to catch it) must retreat at once.',
        'A player is put onside when the kicker — or a teammate who was level with or behind the kicker — runs past them. Some actions by the opponents also put them onside, e.g. running 5 m with the ball.',
      ],
      facts: [['Sanction', 'penalty to the opponents'], ['Inside the 10 m zone', 'retreat at once'], ['Put onside by', 'the kicker or an onside teammate running past']],
      labels: { kicker: 'kicker', ten: '10 m', pen: 'Penalty – red' },
      actors: {
        b10: [0, 10, -5, 0], b13: [0, 13, 2, 9], b12: [0, 12, -8, 6], b11: [0, 11, -9, -10],
        r15: [1, 15, 34, 2], r14: [1, 14, 26, 22], r11: [1, 11, 26, -18],
      },
      ball: { holder: 'b10' },
      steps: [
        { dur: 0.3, focus: ['b10', 'b13'], show: [{ type: 'line', a: [-5, -14], b: [-5, 18], color: C.blue, dash: [1, 0.6], label: 'kicker', labelAt: [-5, -12] }] },
        { dur: 1.8, focus: ['r15'], ball: { pass: 'r15', arc: 16 }, do: { r15: [32, 3], b10: [-3, 0], b12: [-4, 6], b11: [-5, -10] },
          show: [{ type: 'ring', at: [32, 3], r: 10, color: C.red, label: 'ten' }] },
        { dur: 1.2, verdict: 'foul', focus: ['b13'], do: { b13: [24, 7] },
          show: [{ type: 'ring', at: [32, 3], r: 10, color: C.red, label: 'ten' }, { type: 'mark', at: [24, 7], color: C.foul, label: 'pen' }] },
        { dur: 1.2, verdict: 'ok', focus: ['b13'], do: { b13: [6, 9] }, show: [{ type: 'ring', at: [32, 3], r: 10, color: C.red, label: 'ten' }] },
        { dur: 1.4, verdict: 'ok', focus: ['b12', 'b13'], do: { b12: [9, 7.5], b10: [4, 1] },
          show: [{ type: 'ring', at: [32, 3], r: 10, color: C.red }, { type: 'arrow', a: [-4, 6], b: [9, 7.5], color: C.blue }] },
        { dur: 1.2, verdict: 'ok', focus: ['b13'], do: { b13: [17, 8.5], b12: [15, 6.5], b10: [8, 1] } },
      ],
      captions: [
        'Blue 10 is about to kick. Blue 13 is in front of the kicker.',
        'The kick lands near red 15. Offside players within 10 m of that spot must retreat at once.',
        'Blue 13 chases into the 10 m zone while offside → penalty to red.',
        'Done right: blue 13 stays out of the zone and waits.',
        'Blue 12 started behind the kicker. As 12 runs past, 13 is put onside.',
        'Now blue 13 may chase and pressure the catcher.',
      ],
    },
    {
      id: 'kickoff',
      title: 'Kick-off', pl: 'Rozpoczęcie gry',
      view: { target: [8, 0, 0], yaw: 1.75, pitch: 0.6, dist: 52 },
      summary: [
        'Each half, and play after every score, starts with a <b>kick-off</b>: a drop kick from the centre of the halfway line. After a score, the team that conceded kicks off.',
        'The kicking team must be behind the ball when it is kicked; the receivers must be on or behind their 10 m line. The ball must reach the receivers’ 10 m line, unless they play it first.',
      ],
      facts: [['Kick', 'drop kick from the centre'], ['Too short', 'receivers choose: scrum at the centre or re-kick'], ['Straight into touch', 'lineout at halfway, scrum or re-kick']],
      labels: { kickers: 'kickers behind the ball', receivers: 'receivers behind 10 m', short: 'short of 10 m', options: 'Scrum – red put-in, or re-kick' },
      actors: {
        b10: [0, 10, -1, 0], b4: [0, 4, -3, 7], b5: [0, 5, -3, -7], b6: [0, 6, -4, 16], b7: [0, 7, -4, -16],
        r4: [1, 4, 14, 5], r5: [1, 5, 14, -4], r10: [1, 10, 22, -12], r12: [1, 12, 22, 12], r15: [1, 15, 34, 0],
      },
      ball: { holder: 'b10' },
      steps: [
        { dur: 0.3, focus: ['b10'], show: 'kickoff' },
        { dur: 1.7, verdict: 'ok', focus: ['r4'], ball: { pass: 'r4', arc: 14 },
          do: { r4: [21, 5], b4: [7, 7], b5: [7, -6], b6: [5, 15], b7: [5, -15], b10: [2, 0] }, show: 'kickoff' },
        { dur: 1.2, focus: ['b10'], ball: { holder: 'b10' },
          do: { r4: [14, 5], b4: [-3, 7], b5: [-3, -7], b6: [-4, 16], b7: [-4, -16], b10: [-1, 0] }, show: 'kickoff' },
        { dur: 1.2, verdict: 'foul', ball: { to: [6, 0.12, 3], arc: 5 }, do: { b4: [4, 7], b5: [4, -6], b10: [1, 0] },
          show: ['kickoff', { type: 'mark', at: [6, 3], color: C.foul, label: 'short' }] },
        { dur: 0.6, verdict: 'foul', show: ['kickoff', { type: 'mark', at: [0, 0], color: C.foul, label: 'options' }] },
      ],
      captions: [
        'Blue kicks off. The kickers stay behind the ball; red waits behind its 10 m line.',
        'Drop kick from the centre — the ball travels past the 10 m line. Legal.',
        'Again, with a kick that is too short…',
        'The ball lands before the 10 m line, and no red player touched it.',
        'Red chooses: a scrum at the centre (red put-in) or a re-kick.',
      ],
    },
    {
      id: 'penalty',
      title: 'Penalty & advantage', pl: 'Karny i korzyść',
      view: { target: [37, 1, -14], yaw: 2.3, pitch: 0.5, dist: 50 },
      summary: [
        'After an infringement the referee may play <b>advantage</b>: if the non-offending team could gain from carrying on, play continues. If no real advantage comes, play returns to the mark.',
        'At a <b>penalty</b> the offending team must retreat 10 m towards its own goal line. The non-offending team chooses how to restart.',
      ],
      facts: [['Kick at goal', '3 points'], ['Kick to touch', 'lineout where it goes out, own throw'], ['Tap and go', 'quick restart'], ['Scrum', 'also an option']],
      labels: { pen: 'Penalty – blue', ten: '10 m', three: '+3', lineout: 'Lineout – blue throws in' },
      actors: {
        b10: [0, 10, 28.6, -10], b9: [0, 9, 27, -5], b12: [0, 12, 24, -16],
        r10: [1, 10, 34, -8], r12: [1, 12, 33, -14], r7: [1, 7, 32, -5], r15: [1, 15, 45, 2],
      },
      ball: { holder: 'b10' },
      steps: [
        { dur: 0.3, verdict: 'foul', show: [{ type: 'mark', at: [30, -10], color: C.foul, label: 'pen' }] },
        { dur: 1.1, do: { r10: [40.6, -8], r12: [40.6, -14], r7: [40.6, -4] },
          show: [{ type: 'line', a: [40, -35], b: [40, 20], color: C.red, dash: [1, 0.6], label: 'ten', labelAt: [40, -20] }] },
        { dur: 1.6, verdict: 'ok', focus: ['b10'], ball: { from: [30.3, 0.15, -10], to: [56, 10, 0], arc: 3 }, do: { b10: [29.2, -10.4] },
          show: [{ type: 'label', at: [50, 7, 0], label: 'three' }] },
        { dur: 1.8, verdict: 'ok', focus: ['b10'], ball: { from: [30.3, 0.4, -10], to: [45, 1.5, -36.5], arc: 8 },
          show: [{ type: 'mark', at: [45, -35], color: C.ok, label: 'lineout' }] },
        { dur: 1.0, verdict: 'ok', focus: ['b10'], ball: { from: [30, 0.15, -10], pass: 'b10', arc: 0.4 }, do: { b10: [33, -10] } },
      ],
      captions: [
        'Red infringes. If blue gains no advantage, the referee awards a penalty at the mark.',
        'Red retreats 10 m towards its own goal line.',
        'Option 1 — kick at goal: over the bar → 3 points.',
        'Option 2 — kick to touch: the lineout is where the ball went out, and blue throws in.',
        'Option 3 — tap and go: tap the ball with a foot and run. Blue could also choose a scrum.',
      ],
    },
    {
      id: 'try',
      title: 'Try & conversion', pl: 'Przyłożenie i podwyższenie',
      view: { target: [42, 1.5, 12], yaw: 2.6, pitch: 0.32, dist: 38 },
      summary: [
        'A <b>try</b> (5 points) is scored by grounding the ball in the opponents’ in-goal — the try line itself counts.',
        'The scorers then take a <b>conversion</b> (2 points): a place kick or drop kick from any point on a line through where the ball was grounded, parallel to touch. Scoring nearer the posts makes the kick easier.',
      ],
      facts: [['Try', '5 points'], ['Conversion', '2 points'], ['Kicked from', 'the line through the grounding point'], ['Time allowed', '90 seconds']],
      labels: { try: 'Try +5', convLine: 'conversion line', goal: '+2' },
      actors: { b14: [0, 14, 28, 22], r15: [1, 15, 38, 6], b10: [0, 10, 22, 4] },
      ball: { holder: 'b14' },
      steps: [
        { dur: 0.3, focus: ['b14'] },
        { dur: 1.6, focus: ['b14'], do: { b14: [48.5, 21.5], r15: [47, 16.5], b10: [27, 9] } },
        { dur: 0.6, verdict: 'ok', focus: ['b14'], ball: { to: [52.6, 0.12, 20], arc: 0.3 }, do: { b14: [51.2, 20, 'down'], r15: [50, 18, 'down'] },
          show: [{ type: 'mark', at: [52.6, 20], color: C.ok, label: 'try' }] },
        { dur: 1.6, focus: ['b10'], ball: { to: [35, 0.15, 20], arc: 1.5 }, do: { b14: [46, 23, 'stand'], r15: [49, 13, 'stand'], b10: [33.8, 20.6] },
          show: [{ type: 'line', a: [52.6, 20], b: [20, 20], color: C.gold, dash: [1.2, 0.8], label: 'convLine', labelAt: [26, 20] }] },
        { dur: 1.4, verdict: 'ok', focus: ['b10'], ball: { to: [57, 10, 0], arc: 4 }, do: { b10: [35.4, 20.2] },
          show: [{ type: 'line', a: [52.6, 20], b: [20, 20], color: C.gold, dash: [1.2, 0.8] }, { type: 'label', at: [50, 7, 0], label: 'goal' }] },
      ],
      captions: [
        'Blue 14 breaks clear down the right wing.',
        'Race to the line — red 15 covers across.',
        'Blue 14 grounds the ball in the in-goal → TRY, 5 points.',
        'Conversion: kicked from anywhere on the line through the grounding point, parallel to touch.',
        'Over the crossbar and between the posts → 2 more points. 7 in total.',
      ],
    },
  ];

  // Planned rules, shown greyed out in the list (law = World Rugby law number).
  const TODO = [
    { id: 'scrum', law: '19', title: 'Scrum', pl: 'Młyn' },
    { id: 'foulplay', law: '9', title: 'Foul play & cards', pl: 'Nieczysta gra i kartki' },
    { id: 'ingoal', law: '21, 12', title: 'In-goal & drop-outs', pl: 'Pole punktowe i wykopy' },
    { id: 'mark', law: '17', title: 'Mark', pl: 'Mark' },
    { id: 'touch', law: '18', title: 'Touch & quick throw-in', pl: 'Aut i szybki wrzut' },
    { id: 'freekick', law: '20', title: 'Free kick vs penalty', pl: 'Kopnięcie wolne a karne' },
    { id: 'ground', law: '13', title: 'Players on the ground', pl: 'Zawodnicy na ziemi' },
    { id: 'openoffside', law: '10', title: 'Offside in open play', pl: 'Spalony w grze otwartej' },
    { id: 'dropgoal', law: '8', title: 'Drop goal & penalty try', pl: 'Drop gol i przyłożenie karne' },
    { id: 'basics', law: '2–6', title: 'Ball, team, time, officials', pl: 'Piłka, drużyna, czas, sędziowie' },
  ];

  // ---- precompute end-of-step states --------------------------------------------
  function compile(rule) {
    if (rule.compiled) return rule.compiled;
    const init = {};
    for (const [id, [team, n, x, z, pose = 'stand']] of Object.entries(rule.actors)) {
      init[id] = { team, n, x, z, h: POSE[pose][0], lean: POSE[pose][1], y: POSE[pose][2] };
    }
    const ends = [];
    const balls = [];      // ball spec active during step i
    const ballEnds = [];   // ball position at the end of step i
    let prev = init;
    let mode = rule.ball;
    let ballPos = evalBall(mode, init, init, 1, null);
    const ballStart = ballPos;
    for (const s of rule.steps) {
      const end = {};
      for (const id in prev) end[id] = Object.assign({}, prev[id]);
      for (const [id, [x, z, pose]] of Object.entries(s.do || {})) {
        end[id].x = x; end[id].z = z;
        if (pose) [end[id].h, end[id].lean, end[id].y] = POSE[pose];
      }
      const spec = s.ball || mode;
      const during = Object.assign({ from: ballPos }, spec);
      balls.push(during);
      ballPos = evalBall(during, end, end, 1, ballPos);
      ballEnds.push(ballPos);
      ends.push(end);
      if (spec.pass) mode = { holder: spec.pass };
      else if (spec.to) mode = { at: spec.to };
      else mode = spec;
      prev = end;
    }
    rule.compiled = { init, ends, balls, ballEnds, ballStart };
    return rule.compiled;
  }

  function hand(a) {
    const dir = a.team ? -1 : 1;
    if (a.y > 0.3) return [a.x, a.y + a.h + 0.15, a.z]; // jumper: arms up
    if (a.h < 0.7) return [a.x + dir * 0.4, 0.15, a.z + 0.35];
    return [a.x + dir * 0.35, a.h * 0.55, a.z];
  }

  // spec at progress k; `now` = actors now, `end` = actors at step end
  function evalBall(spec, now, end, k, from) {
    if (spec.holder) return hand(now[spec.holder]);
    if (spec.at) return spec.at;
    const a = spec.from || from;
    const b = spec.pass ? hand(end[spec.pass]) : spec.to;
    const arc = (spec.arc || 0) * 4 * k * (1 - k);
    return [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k + arc, a[2] + (b[2] - a[2]) * k];
  }

  const ease = (t) => (t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2);

  // ---- playback -------------------------------------------------------------
  const run = { rule: null, i: 0, t: 0, playing: false, actors: [], ball: null, listeners: [] };

  function holdFor(i) {
    const cap = I18N.rule(run.rule).captions[i] || '';
    return 1.4 + cap.length / 28;
  }

  function start(id) {
    run.rule = RULES.find((r) => r.id === id) || RULES[0];
    compile(run.rule);
    run.actors = Object.entries(run.rule.actors).map(([id, [team, n]]) => ({ id, team, n, x: 0, z: 0, y: 0, h: 1.85, lean: 0, alpha: 1 }));
    goto(0, true);
  }

  function goto(i, play = true) {
    const last = run.rule.steps.length - 1;
    run.i = Math.max(0, Math.min(last, i));
    run.t = 0;
    run.playing = play;
    emit();
  }

  function emit() { run.listeners.forEach((fn) => fn(run.i)); }

  function update(dt) {
    if (!run.rule) return;
    const s = run.rule.steps[run.i];
    if (run.playing) {
      run.t += dt;
      if (run.t >= s.dur + holdFor(run.i)) {
        if (run.i < run.rule.steps.length - 1) { run.i++; run.t = 0; emit(); }
        else { run.playing = false; run.t = s.dur; emit(); }
      }
    }
    // interpolate
    const c = run.rule.compiled;
    const from = run.i ? c.ends[run.i - 1] : c.init;
    const to = c.ends[run.i];
    const k = s.dur ? Math.min(1, run.t / s.dur) : 1;
    const e = ease(k);
    const now = {};
    for (const a of run.actors) {
      const f = from[a.id], g = to[a.id];
      a.x = f.x + (g.x - f.x) * e;
      a.z = f.z + (g.z - f.z) * e;
      a.h = f.h + (g.h - f.h) * e;
      a.lean = f.lean + (g.lean - f.lean) * e;
      a.y = f.y + (g.y - f.y) * e;
      now[a.id] = a;
    }
    run.ball = evalBall(c.balls[run.i], now, to, e, null);
  }

  function togglePlay() {
    if (!run.rule) return;
    const last = run.rule.steps.length - 1;
    if (!run.playing && run.i === last && run.t >= run.rule.steps[last].dur) { goto(0); return; }
    run.playing = !run.playing;
    emit();
  }

  // ---- drawing ----------------------------------------------------------------
  function overlaysFor(step) {
    let list = step.show || [];
    if (!Array.isArray(list)) list = [list];
    return list.flatMap((o) => (typeof o === 'string' ? NAMED[o] : Array.isArray(o) ? o : [o]));
  }

  function drawOverlays(ctx, cam) {
    labelQueue = [];
    if (!run.rule) return;
    const step = run.rule.steps[run.i];
    const labels = I18N.rule(run.rule).labels || {};
    const alpha = Math.min(1, run.t / 0.35);
    const pulse = 0.5 + 0.5 * Math.sin(performance.now() / 250);
    ctx.save();
    ctx.globalAlpha = alpha;
    for (const o of overlaysFor(step)) {
      ctx.strokeStyle = o.color || C.white;
      ctx.fillStyle = o.color || C.white;
      ctx.lineCap = 'round';
      if (o.type === 'line') {
        for (const [a, b] of splitLine(o.a[0], o.a[1], o.b[0], o.b[1], o.dash)) strokeSeg(ctx, cam, a, b, 0.22, 2);
        if (o.label) label(ctx, cam, [...(o.labelAt ? [o.labelAt[0], 0.1, o.labelAt[1]] : [o.b[0], 0.1, o.b[1]])], labels[o.label] || o.label, o.color);
      } else if (o.type === 'arrow') {
        drawArrow(ctx, cam, o.a, o.b);
      } else if (o.type === 'mark') {
        ctx.globalAlpha = alpha * (0.5 + 0.4 * pulse);
        fillPoly(ctx, cam, groundCircle(o.at[0], o.at[1], 1.2, 24));
        ctx.globalAlpha = alpha;
        label(ctx, cam, [o.at[0], 0, o.at[1]], labels[o.label] || o.label, o.color, 34);
      } else if (o.type === 'ring') {
        const n = 64;
        for (let k = 0; k < n; k += 2) {
          const a0 = (k / n) * Math.PI * 2, a1 = ((k + 1) / n) * Math.PI * 2;
          strokeSeg(ctx, cam, [o.at[0] + Math.cos(a0) * o.r, 0.03, o.at[1] + Math.sin(a0) * o.r],
            [o.at[0] + Math.cos(a1) * o.r, 0.03, o.at[1] + Math.sin(a1) * o.r], 0.22, 2);
        }
        ctx.globalAlpha = alpha * 0.14;
        fillPoly(ctx, cam, groundCircle(o.at[0], o.at[1], o.r, 48));
        ctx.globalAlpha = alpha;
        if (o.label) label(ctx, cam, [o.at[0], 0, o.at[1] - o.r], labels[o.label] || o.label, o.color);
      } else if (o.type === 'label') {
        label(ctx, cam, o.at, labels[o.label] || o.label, C.gold);
      }
    }
    // ball shadow
    if (run.ball) {
      ctx.globalAlpha = 0.35;
      ctx.fillStyle = '#000';
      fillPoly(ctx, cam, groundCircle(run.ball[0], run.ball[2], 0.18, 10));
    }
    ctx.restore();
  }

  function drawArrow(ctx, cam, a, b) {
    const dx = b[0] - a[0], dz = b[1] - a[1];
    const len = Math.hypot(dx, dz) || 1;
    const ux = dx / len, uz = dz / len;
    const head = Math.min(0.9, len * 0.4);
    const bx = b[0] - ux * head, bz = b[1] - uz * head;
    for (const [p, q] of splitLine(a[0], a[1], bx, bz, null, 2)) strokeSeg(ctx, cam, p, q, 0.22, 2);
    const w = head * 0.6;
    fillPoly(ctx, cam, [[b[0], 0.04, b[1]], [bx - uz * w, 0.04, bz + ux * w], [bx + uz * w, 0.04, bz - ux * w]]);
  }

  // dy: screen offset in px (marks put their label below, clear of player badges)
  let labelQueue = [];
  function label(ctx, cam, at, text, color, dy = 0) {
    labelQueue.push([at, text, color, dy, ctx.globalAlpha]);
  }

  function drawLabels(ctx, cam) {
    for (const [at, text, color, dy, alpha] of labelQueue) {
      ctx.globalAlpha = alpha;
      drawLabel(ctx, cam, at, text, color, dy);
    }
    ctx.globalAlpha = 1;
    labelQueue = [];
  }

  function drawLabel(ctx, cam, at, text, color, dy) {
    const q = cam.project(at);
    if (!q || !text) return;
    const p = [q[0], q[1] + dy];
    ctx.font = '600 12px system-ui, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const w = ctx.measureText(text).width + 12;
    ctx.fillStyle = 'rgba(15,23,42,0.85)';
    ctx.beginPath();
    ctx.roundRect ? ctx.roundRect(p[0] - w / 2, p[1] - 10, w, 20, 6) : ctx.rect(p[0] - w / 2, p[1] - 10, w, 20);
    ctx.fill();
    ctx.strokeStyle = color || C.white;
    ctx.lineWidth = 1.5;
    ctx.stroke();
    ctx.fillStyle = '#fff';
    ctx.fillText(text, p[0], p[1] + 0.5);
  }

  function emphasis(a) {
    const s = run.rule && run.rule.steps[run.i];
    return { hi: !!(s && s.focus && s.focus.includes(a.id)), dim: false };
  }

  function drawGround(ctx, cam, t) {
    drawOverlays(ctx, cam);
    Players.drawGroundDecals(ctx, cam, emphasis, t, run.actors);
  }

  function drawables(cam, t, labelMode) {
    const out = Players.drawables(cam, emphasis, t, labelMode, run.actors);
    if (run.ball) {
      const b = Players.ballDrawable(cam, run.ball);
      if (b) out.push(b);
    }
    return out;
  }

  window.Rules = {
    RULES, TODO,
    start, goto, togglePlay, update, drawGround, drawables, drawLabels,
    onStep(fn) { run.listeners.push(fn); },
    get rule() { return run.rule; },
    get step() { return run.i; },
    get playing() { return run.playing; },
    get progress() {
      if (!run.rule) return 0;
      const s = run.rule.steps[run.i];
      return (run.i + Math.min(1, run.t / (s.dur + holdFor(run.i)))) / run.rule.steps.length;
    },
  };
})();
