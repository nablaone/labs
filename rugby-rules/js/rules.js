// Rules: short animated scenes. Each rule has actors (blue team 0 attacks +x,
// red team 1), a starting ball, and steps. A step moves actors to new spots
// and poses, moves the ball (held / passed / free flight), shows ground
// overlays, and carries a verdict (ok / foul / info). Captions and overlay
// labels are per language: English here, Polish in lang-pl.js.
(function () {
  'use strict';
  const { fillPoly, strokeSeg, splitLine, groundCircle } = R3;

  const POSE = { stand: [1.85, 0], bind: [1.15, 0.5], down: [0.32, 1.6], crouch: [1.45, 0.3] };
  const C = { white: 'rgba(255,255,255,0.9)', ok: '#22c55e', foul: '#ef4444', blue: '#60a5fa', red: '#f87171', gold: '#ffd60a' };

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

  // ---- precompute end-of-step states --------------------------------------------
  function compile(rule) {
    if (rule.compiled) return rule.compiled;
    const init = {};
    for (const [id, [team, n, x, z, pose = 'stand']] of Object.entries(rule.actors)) {
      init[id] = { team, n, x, z, h: POSE[pose][0], lean: POSE[pose][1] };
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
        if (pose) { end[id].h = POSE[pose][0]; end[id].lean = POSE[pose][1]; }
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
    run.actors = Object.entries(run.rule.actors).map(([id, [team, n]]) => ({ id, team, n, x: 0, z: 0, h: 1.85, lean: 0, alpha: 1 }));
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
    return list.flatMap((o) => (o === 'lines' ? [
      { type: 'line', a: [-2.0, -18], b: [-2.0, 6], color: C.blue, dash: [1, 0.6], label: 'blueLine', labelAt: [-2.0, -16] },
      { type: 'line', a: [2.0, -18], b: [2.0, 6], color: C.red, dash: [1, 0.6], label: 'redLine', labelAt: [2.0, -17.6] },
    ] : [o]));
  }

  function drawOverlays(ctx, cam) {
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
  function label(ctx, cam, at, text, color, dy = 0) {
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
    RULES,
    start, goto, togglePlay, update, drawGround, drawables,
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
