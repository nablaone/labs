// Players: the 15 positions, groups, formations and 3D rendering.
// Blue team attacks towards +x. Facing +x, a player's left is -z.
(function () {
  'use strict';
  const { fillPoly, groundCircle } = R3;

  const POSITIONS = [
    { n: 1, name: 'Loosehead prop', pl: 'Filar (lewy)', unit: 'Front row',
      role: 'Left pillar of the scrum. Their head is on the outside of the opposing front row — “loose” — which gives a little freedom to attack the opposing tighthead.',
      scrum: 'Anchors the left side and keeps the hooker stable while the ball is struck.',
      lineout: 'Lifter — usually at the front pod, hoisting the jumper.',
      open: 'Short, hard carries near the ruck, clearing out, tackling.',
      build: 'Very strong neck, shoulders and core; low centre of gravity.' },
    { n: 2, name: 'Hooker', pl: 'Młynarz', unit: 'Front row',
      role: 'Centre of the front row and the pack’s set-piece specialist.',
      scrum: 'Bound between both props, “hooks” the ball back with a foot once the scrum-half feeds it in.',
      lineout: 'Throws the ball in from touch — accuracy here wins or loses lineouts.',
      open: 'Often the most mobile front-rower: carries, tackles, and frequently scores from the back of a driving maul.',
      build: 'Strong but more mobile than the props.' },
    { n: 3, name: 'Tighthead prop', pl: 'Filar (prawy)', unit: 'Front row',
      role: 'Right pillar of the scrum and its cornerstone. The head goes “tight” between the opposing hooker and loosehead.',
      scrum: 'Takes pressure from both opponents; a dominant tighthead can wreck the other team’s scrum.',
      lineout: 'Lifter, typically at the front or middle pod.',
      open: 'Carries, cleans rucks, tackles around the fringes.',
      build: 'Often the heaviest player on the field.' },
    { n: 4, name: 'Lock', pl: 'Wspieracz (druga linia)', unit: 'Second row',
      role: 'The engine room. Locks bind behind the front row and provide most of the forward push.',
      scrum: 'Shoulders behind the props and hooker, driving the scrum forward.',
      lineout: 'Main jumper — lifted high to catch or deflect the throw.',
      open: 'Catches restart kicks, carries, rucks, tackles a lot.',
      build: 'The tallest players in the team, often 1.95–2.10 m.' },
    { n: 5, name: 'Lock', pl: 'Wspieracz (druga linia)', unit: 'Second row',
      role: 'The second lock. Same job as #4; one of the pair is often the lineout caller.',
      scrum: 'Pushes behind the tighthead and hooker.',
      lineout: 'Jumper, often the middle or back target.',
      open: 'Restart catcher, ruck clearer, tackler.',
      build: 'Tall and heavy.' },
    { n: 6, name: 'Blindside flanker', pl: 'Rwacz (blindside)', unit: 'Back row',
      role: 'Binds on the side of the scrum covering the narrow (“blind”) side of the field.',
      scrum: 'Pushes on the flank and is first to break away to defend the short side.',
      lineout: 'Often a jumper at the back.',
      open: 'Big hits in defence, strong carries, workhorse at rucks.',
      build: 'Tall, powerful, enduring.' },
    { n: 7, name: 'Openside flanker', pl: 'Rwacz (openside)', unit: 'Back row',
      role: 'Binds on the side of the scrum facing the wide (“open”) side. Hunts the ball.',
      scrum: 'Breaks off fast to tackle the opposing fly-half or scrum-half.',
      lineout: 'Usually at the back, ready to join the play.',
      open: 'First to the breakdown — “jackals” to steal the ball at the tackle. Huge tackle counts.',
      build: 'Fast, low, hard to shift off the ball.' },
    { n: 8, name: 'Number 8', pl: 'Wiązacz', unit: 'Back row',
      role: 'The only position known by its number. Packs down at the back of the scrum and links pack with backs.',
      scrum: 'Controls the ball at the base with the feet; may pick it up and run from the back.',
      lineout: 'Jumper or lifter at the back of the line.',
      open: 'Powerful ball carrier who gets the team over the gain line.',
      build: 'Big, mobile, good hands.' },
    { n: 9, name: 'Scrum-half', pl: 'Łącznik młyna', unit: 'Half-backs',
      role: 'The link between forwards and backs. Touches the ball more than anyone.',
      scrum: 'Feeds (rolls) the ball into the scrum and collects it at the base.',
      lineout: 'Stands as receiver, catching tap-downs and passing away.',
      open: 'Passes from every ruck, box kicks, snipes around the fringes, directs the forwards.',
      build: 'Often the smallest player; quick, sharp passer, vocal.' },
    { n: 10, name: 'Fly-half', pl: 'Łącznik ataku', unit: 'Half-backs',
      role: 'The playmaker. Usually first to receive from the scrum-half and decides: run, pass or kick.',
      scrum: 'Stands deep and wide to launch the backline.',
      lineout: 'Receives from the scrum-half and starts the backs’ move.',
      open: 'Tactical kicking for territory, often the goal-kicker too.',
      build: 'Composed decision-maker with a strong kicking game.' },
    { n: 11, name: 'Left wing', pl: 'Skrzydłowy (lewy)', unit: 'Back three',
      role: 'Finisher on the left touchline. Gets the ball in space and scores in the corner.',
      scrum: 'Wide on the left in the backline, or on the blind side.',
      lineout: 'At the end of the backline, or tucked in on the short side.',
      open: 'Chases kicks, covers the backfield with the fullback, defends the widest channel.',
      build: 'Usually the fastest players in the team.' },
    { n: 12, name: 'Inside centre', pl: 'Środkowy (wewnętrzny)', unit: 'Centres',
      role: 'Midfield second playmaker — passes and kicks like a fly-half, or crashes into the line to make a ruck.',
      scrum: 'Next to the fly-half in the backline.',
      lineout: 'Same: the first runner off 10.',
      open: 'Strong carrier and organiser of the midfield defence.',
      build: 'Strong and solid with good distribution.' },
    { n: 13, name: 'Outside centre', pl: 'Środkowy (zewnętrzny)', unit: 'Centres',
      role: 'Midfield runner who hits gaps and creates space for the wings.',
      scrum: 'Outside the inside centre.',
      lineout: 'Same.',
      open: 'Defends the widest midfield channel — often called the hardest place to defend on the pitch.',
      build: 'Fast with good footwork and timing.' },
    { n: 14, name: 'Right wing', pl: 'Skrzydłowy (prawy)', unit: 'Back three',
      role: 'Finisher on the right touchline — mirror of the left wing.',
      scrum: 'Wide on the right.',
      lineout: 'At the end of the backline, or on the short side.',
      open: 'Finishes moves, chases kicks, covers the backfield.',
      build: 'Pace, pace, pace — and a strong fend.' },
    { n: 15, name: 'Fullback', pl: 'Obrońca', unit: 'Back three',
      role: 'The last line of defence, sitting deep behind everyone.',
      scrum: 'Deep behind the backline, ready to cover a kick or join as an extra runner.',
      lineout: 'Deep cover.',
      open: 'Catches high kicks, counter-attacks, kicks for territory, makes try-saving tackles.',
      build: 'Brave under the high ball, good kicker, quick.' },
  ];

  const GROUPS = [
    { id: 'all', name: 'All 15', nums: [], text: 'Fifteen players: eight <b>forwards</b> (1–8, “the pack”) who win the ball, and seven <b>backs</b> (9–15) who use it. Numbers are fixed to positions, not to people.' },
    { id: 'forwards', name: 'Forwards', nums: [1, 2, 3, 4, 5, 6, 7, 8], text: '<b>Forwards (1–8)</b> — the pack. Bigger and stronger, they contest possession: scrums, lineouts, rucks and mauls. Numbers 1–5 are called the <b>tight five</b>.' },
    { id: 'backs', name: 'Backs', nums: [9, 10, 11, 12, 13, 14, 15], text: '<b>Backs (9–15)</b> — faster and more agile; they turn possession into points with running, passing and kicking.' },
    { id: 'front', name: 'Front row', nums: [1, 2, 3], text: '<b>Front row (1–3)</b> — two props and a hooker. They meet the opposing front row in the scrum; specialist and safety-critical positions.' },
    { id: 'second', name: 'Second row', nums: [4, 5], text: '<b>Second row (4–5)</b> — the locks. Tallest players; power in the scrum, jumpers in the lineout.' },
    { id: 'backrow', name: 'Back row', nums: [6, 7, 8], text: '<b>Back row (6–8)</b> — the loose forwards: two flankers and the Number 8. The most mobile forwards, first to tackles and breakdowns.' },
    { id: 'halves', name: 'Half-backs', nums: [9, 10], text: '<b>Half-backs (9–10)</b> — scrum-half and fly-half. The decision-makers that link the pack to the backline.' },
    { id: 'centres', name: 'Centres', nums: [12, 13], text: '<b>Centres (12–13)</b> — midfield. Break the defensive line in attack, stop the opposing centres in defence.' },
    { id: 'back3', name: 'Back three', nums: [11, 14, 15], text: '<b>Back three (11, 14, 15)</b> — two wings and the fullback. Pace, finishing and covering kicks into the backfield.' },
  ];

  // Positions for the blue team. Red team = transform of these, plus overrides.
  const FORMATIONS = [
    {
      id: 'overview', name: 'Positions',
      text: 'The textbook shape: forwards in their scrum order (front row, locks and flankers, Number 8), and the backline fanning out diagonally behind the scrum-half. Blue attacks left → right.',
      a: { 1: [-2, -2.4], 2: [-2, 0], 3: [-2, 2.4], 4: [-5, -1.2], 5: [-5, 1.2], 6: [-4.6, -3.8], 7: [-4.6, 3.8], 8: [-8, 0],
           9: [-10, -4], 10: [-14, -9], 12: [-17, -15], 13: [-20, -21], 11: [-23, -29], 14: [-16, 27], 15: [-28, 2] },
      mirror: 'xz', ball: { team: 0, n: 9, h: 1.0 },
      view: { target: [-12, 0, -2], yaw: 1.75, pitch: 0.8, dist: 78 },
      bothView: { target: [0, 0, 0], yaw: 1.75, pitch: 0.8, dist: 100 },
    },
    {
      id: 'scrum', name: 'Scrum',
      text: 'Eight forwards per side bind 3–4–1 and push. The scrum-half feeds the ball into the tunnel, the hooker strikes it back to the Number 8. Backs must stay 5 m behind the hindmost feet.',
      a: { 1: [-0.65, -0.6], 2: [-0.65, 0], 3: [-0.65, 0.6], 4: [-1.55, -0.3], 5: [-1.55, 0.3], 6: [-1.45, -1.0], 7: [-1.45, 1.0], 8: [-2.45, 0],
           9: [-0.2, -1.5], 10: [-9, -6], 12: [-11, -12], 13: [-13, -18], 11: [-15, -26], 14: [-12, 22], 15: [-22, 0] },
      mirror: 'xz', bOverride: { 9: [0.9, -1.45] }, bound: [1, 2, 3, 4, 5, 6, 7, 8],
      ball: { team: 0, n: 9, h: 0.45, fwd: 0.35 },
      view: { target: [-1, 0.6, -1], yaw: 1.05, pitch: 0.42, dist: 17 },
    },
    {
      id: 'lineout', name: 'Lineout',
      text: 'Restart after the ball goes into touch. Forwards line up between the 5 m and 15 m lines, 1 m apart. The hooker throws straight down the middle; jumpers are lifted to catch. Backs wait 10 m back.',
      a: { 2: [-0.3, -35.6], 1: [-0.6, -29.8], 4: [-0.6, -28.2], 3: [-0.6, -26.6], 6: [-0.6, -25.0], 5: [-0.6, -23.4], 8: [-0.6, -21.8], 7: [-0.6, -20.2],
           9: [-2, -18], 10: [-11, -14], 12: [-13, -8], 13: [-15, -2], 14: [-17, 6], 11: [-11, -31], 15: [-25, -4] },
      mirror: 'x', bOverride: { 2: [2, -33], 9: [2, -18] },
      ball: { team: 0, n: 2, h: 2.15 },
      view: { target: [-3, 0, -26], yaw: 1.85, pitch: 0.5, dist: 42 },
    },
  ];

  // blue, red, referee
  const JERSEY = ['#2563eb', '#dc2626', '#1f2937'];
  const JERSEY_DARK = ['#1e3a8a', '#7f1d1d', '#0b0f19'];

  // ---- state ----------------------------------------------------------------
  const players = [];
  for (let team = 0; team < 2; team++) {
    for (const p of POSITIONS) {
      players.push({ team, n: p.n, x: team ? 30 : -30, z: (p.n - 8) * 3, tx: 0, tz: 0, h: 1.85, th: 1.85, lean: 0, tlean: 0, alpha: team ? 0 : 1, talpha: 1, badge: null });
    }
  }

  let formation = FORMATIONS[0];
  let showOpp = false;
  let hidden = false;  // formation players fade out while the Rules tab plays scenes

  function targetsFor(f) {
    const out = {};
    for (const p of players) {
      let [x, z] = f.a[p.n];
      if (p.team === 1) {
        if (f.bOverride && f.bOverride[p.n]) [x, z] = f.bOverride[p.n];
        else { x = -x; if (f.mirror === 'xz') z = -z; }
      }
      out[p.team + ':' + p.n] = [x, z];
    }
    return out;
  }

  function setFormation(id, opp) {
    formation = FORMATIONS.find((f) => f.id === id) || FORMATIONS[0];
    if (opp !== undefined) showOpp = opp;
    const t = targetsFor(formation);
    for (const p of players) {
      [p.tx, p.tz] = t[p.team + ':' + p.n];
      const bound = formation.bound && formation.bound.includes(p.n);
      p.th = bound ? 1.15 : 1.85;
      p.tlean = bound ? 0.5 : 0;
      p.talpha = hidden ? 0 : (p.team === 0 || showOpp ? 1 : 0);
    }
  }

  function setOpposition(on) { setFormation(formation.id, on); }
  function setHidden(h) { hidden = h; setFormation(formation.id); }

  function update(dt) {
    const k = 1 - Math.exp(-dt * 3.5);
    for (const p of players) {
      p.x += (p.tx - p.x) * k;
      p.z += (p.tz - p.z) * k;
      p.h += (p.th - p.h) * k;
      p.lean += (p.tlean - p.lean) * k;
      p.alpha += (p.talpha - p.alpha) * Math.min(1, dt * 5);
    }
  }

  // ---- rendering --------------------------------------------------------------
  // emphasis(p) -> { hi: bool, dim: bool }
  function drawables(cam, emphasis, t, labelMode, list = players) {
    const out = [];
    for (const p of list) {
      if (p.alpha < 0.02) { p.badge = null; continue; }
      const c = cam.toCam([p.x, 0, p.z]);
      if (c[2] < cam.near) { p.badge = null; continue; }
      out.push({ depth: c[2], draw: (ctx) => drawPlayer(ctx, cam, p, emphasis(p), t, labelMode) });
    }
    if (list !== players) return out;
    // ball
    const b = formation.ball;
    const carrier = players.find((p) => p.team === b.team && p.n === b.n);
    if (carrier && carrier.alpha > 0.5) {
      const dir = carrier.team ? -1 : 1;
      const pos = [carrier.x + dir * (b.fwd || 0.3), b.h * (carrier.h / carrier.th), carrier.z];
      const c = cam.toCam(pos);
      if (c[2] > cam.near) out.push({ depth: c[2] - 0.4, draw: (ctx) => drawBall(ctx, cam, pos) });
    }
    return out;
  }

  function ballDrawable(cam, pos) {
    const c = cam.toCam(pos);
    return c[2] > cam.near ? { depth: c[2] - 0.4, draw: (ctx) => drawBall(ctx, cam, pos) } : null;
  }

  // Ground decals (shadow, team ring, highlight) for all players are drawn in
  // one pass before any bodies, so rings never cover a neighbour's legs.
  function drawGroundDecals(ctx, cam, emphasis, t, list = players) {
    for (const p of list) {
      if (p.alpha < 0.02) continue;
      const em = emphasis(p);
      ctx.globalAlpha = p.alpha * (em.dim ? 0.3 : 1);
      ctx.fillStyle = 'rgba(0,0,0,0.28)';
      fillPoly(ctx, cam, groundCircle(p.x + 0.12, p.z + 0.08, 0.34, 12));
      if (em.hi) {
        const pulse = 0.5 + 0.5 * Math.sin(t * 4);
        ctx.fillStyle = `rgba(255,214,10,${0.35 + 0.35 * pulse})`;
        fillPoly(ctx, cam, groundCircle(p.x, p.z, 0.9 + 0.2 * pulse, 20));
      }
      ctx.fillStyle = JERSEY[p.team];
      fillPoly(ctx, cam, groundCircle(p.x, p.z, 0.4, 16));
      ctx.fillStyle = '#e8efe6';
      fillPoly(ctx, cam, groundCircle(p.x, p.z, 0.3, 16));
    }
    ctx.globalAlpha = 1;
  }

  function drawPlayer(ctx, cam, p, em, t, labelMode) {
    const dir = p.team ? -1 : 1;
    const y0 = p.y || 0; // lifted jumpers stand above the ground
    const base = cam.project([p.x, y0, p.z]);
    const top = cam.project([p.x + dir * p.lean, y0 + p.h, p.z]);
    if (!base || !top) return;
    const s = cam.f / base[2]; // px per metre
    const alpha = p.alpha * (em.dim ? 0.3 : 1);
    ctx.globalAlpha = alpha;

    const at = (k) => [base[0] + (top[0] - base[0]) * k, base[1] + (top[1] - base[1]) * k];
    const seg = (k0, k1, w, col) => {
      const a = at(k0), b = at(k1);
      ctx.strokeStyle = col;
      ctx.lineWidth = Math.max(1.5, w * s);
      ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke();
    };
    ctx.lineCap = 'round';
    seg(0.04, 0.3, 0.26, JERSEY_DARK[p.team]);  // socks / legs
    seg(0.3, 0.48, 0.36, '#111827');            // shorts
    seg(0.5, 0.8, 0.46, JERSEY[p.team]);        // jersey
    if (p.arms) drawArms(ctx, cam, p, s);
    const head = at(0.92);
    ctx.fillStyle = '#e0b48c';
    ctx.beginPath(); ctx.arc(head[0], head[1], Math.max(1.5, 0.12 * s), 0, Math.PI * 2); ctx.fill();

    // screen-space badge with the number
    const r = em.hi ? 13 : 10;
    const bx = top[0], by = Math.min(top[1], base[1]) - Math.max(8, 0.25 * s) - r;
    p.badge = { x: bx, y: by, r: r + 3 };
    if (labelMode !== 'none') {
      ctx.globalAlpha = alpha;
      ctx.fillStyle = JERSEY[p.team];
      ctx.strokeStyle = em.hi ? '#ffd60a' : 'rgba(255,255,255,0.9)';
      ctx.lineWidth = em.hi ? 3 : 1.5;
      ctx.beginPath(); ctx.arc(bx, by, r, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
      ctx.fillStyle = '#fff';
      ctx.font = `700 ${em.hi ? 13 : 11}px system-ui, sans-serif`;
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(String(p.label || p.n), bx, by + 0.5);
      if ((labelMode === 'names' || em.hi) && p.team === 0) {
        const name = I18N.pos(p.n).name;
        ctx.font = '600 11px system-ui, sans-serif';
        const w = ctx.measureText(name).width + 10;
        ctx.fillStyle = 'rgba(15,23,42,0.8)';
        roundRect(ctx, bx - w / 2, by - r - 20, w, 16, 5); ctx.fill();
        ctx.fillStyle = '#fff';
        ctx.fillText(name, bx, by - r - 12);
      }
    }
    ctx.globalAlpha = 1;
  }

  // Arms as world-space [shoulder, elbow, hand] chains (used by the referee).
  function drawArms(ctx, cam, p, s) {
    ctx.lineCap = 'round';
    for (const chain of p.arms) {
      const pts = chain.map((q) => cam.project(q));
      if (pts.some((q) => !q)) continue;
      const w = Math.max(2.5, 0.14 * s);
      const path = () => {
        ctx.beginPath();
        ctx.moveTo(pts[0][0], pts[0][1]);
        ctx.lineTo(pts[1][0], pts[1][1]);
        ctx.lineTo(pts[2][0], pts[2][1]);
      };
      // light halo so the signal reads against grass and bodies
      ctx.strokeStyle = 'rgba(255,255,255,0.85)';
      ctx.lineWidth = w + 2.5;
      path(); ctx.stroke();
      ctx.strokeStyle = JERSEY[p.team];
      ctx.lineWidth = w;
      path(); ctx.stroke();
      ctx.fillStyle = '#e0b48c';
      ctx.beginPath();
      ctx.arc(pts[2][0], pts[2][1], Math.max(2, 0.07 * s), 0, Math.PI * 2);
      ctx.fill();
    }
    // card or flag in the higher hand
    if (p.prop) {
      const hands = p.arms.map((c) => cam.project(c[2])).filter(Boolean);
      if (!hands.length) return;
      const h = hands.reduce((a, b) => (b[1] < a[1] ? b : a));
      const w = Math.max(5, 0.16 * s), hh = Math.max(7, 0.22 * s);
      ctx.fillStyle = p.prop;
      ctx.strokeStyle = '#111827';
      ctx.lineWidth = 1;
      ctx.fillRect(h[0] - w / 2, h[1] - hh, w, hh);
      ctx.strokeRect(h[0] - w / 2, h[1] - hh, w, hh);
    }
  }

  function drawBall(ctx, cam, pos) {
    const p = cam.project(pos);
    if (!p) return;
    const s = cam.f / p[2];
    const rx = Math.max(3, 0.15 * s), ry = Math.max(2, 0.1 * s);
    ctx.fillStyle = '#f5f0e1';
    ctx.strokeStyle = '#7c5a2b';
    ctx.lineWidth = 1;
    ctx.beginPath(); ctx.ellipse(p[0], p[1], rx, ry, -0.3, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
  }

  function roundRect(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.arcTo(x + w, y, x + w, y + h, r);
    ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r);
    ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  }

  function pick(mx, my) {
    let best = null, bd = Infinity;
    for (const p of players) {
      if (!p.badge || p.alpha < 0.5) continue;
      const d = Math.hypot(mx - p.badge.x, my - p.badge.y);
      if (d < p.badge.r && d < bd) { bd = d; best = p; }
    }
    return best;
  }

  window.Players = {
    POSITIONS, GROUPS, FORMATIONS, JERSEY,
    players, setFormation, setOpposition, setHidden, update, drawables, drawGroundDecals, ballDrawable, pick,
    get formation() { return formation; },
    get showOpp() { return showOpp; },
    find: (team, n) => players.find((p) => p.team === team && p.n === n),
  };
})();
