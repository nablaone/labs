// Rugby union pitch (World Rugby Law 1): geometry, rendering and the
// "Pitch" guide content. x: -60..60 (dead-ball to dead-ball), z: -35..35.
(function () {
  'use strict';
  const { fillPoly, strokeSeg, splitLine } = R3;

  const L = 50;        // half length of field of play (try line at ±50)
  const W = 35;        // half width (touchline at ±35)
  const IG = 10;       // in-goal depth shown (law: 6–22 m)
  const D = L + IG;    // dead-ball line at ±60
  const M22 = L - 22;  // 22 m line at ±28
  const POST = 2.8;    // half of 5.6 m between uprights
  const BAR = 3.0;     // crossbar height
  const POST_H = 16;   // upright height (law minimum 3.4 m; stadiums ~13–17 m)

  // ---- painted lines ------------------------------------------------------
  const LINE_W = 0.12;
  const lines = [];
  const add = (x0, z0, x1, z1, dash) => lines.push(...splitLine(x0, z0, x1, z1, dash));

  for (const s of [-1, 1]) {
    add(-D, s * W, D, s * W);               // touchline + touch-in-goal line
    add(s * D, -W, s * D, W);               // dead-ball line
    add(s * L, -W, s * L, W);               // try line
    add(s * M22, -W, s * M22, W);           // 22 m line
    add(s * 10, -W, s * 10, W, [2, 1.5]);   // 10 m line (dashed)
    add(s * (L - 5), -W, s * (L - 5), W, [1.5, 3.5]); // 5 m from try line
    add(-(L - 5), s * (W - 5), L - 5, s * (W - 5), [1, 4]);   // 5 m from touch
    add(-(L - 5), s * (W - 15), L - 5, s * (W - 15), [1, 4]); // 15 m from touch
  }
  add(0, -W, 0, W);                          // halfway line
  add(-0.5, 0, 0.5, 0);                      // centre mark

  // ---- zones for the guide --------------------------------------------------
  const rect = (x0, z0, x1, z1) => ({ x0, z0, x1, z1 });
  const both = (f) => [f(1), f(-1)];

  const ZONES = [
    {
      id: 'overview',
      title: 'The pitch at a glance',
      pl: 'Boisko',
      areas: [rect(-L, -W, L, W)],
      view: { target: [0, 0, 0], yaw: Math.PI / 2, pitch: 0.75, dist: 140 },
      body: [
        'A rugby union pitch is a grass rectangle: the <b>field of play</b> (up to 100 m × 70 m) plus an <b>in-goal</b> area behind each try line. H-shaped posts stand in the middle of each try line.',
        'Lines split it into areas that drive the game: where you kick off, where set pieces may be formed, where a kick to touch gains ground, and where tries are scored.',
      ],
      facts: [
        ['Field of play', 'max 100 m × 70 m'],
        ['In-goal depth', '6–22 m (10 m shown)'],
        ['Whole surface', 'up to 144 m × 70 m'],
        ['Posts', '5.6 m apart, crossbar 3.0 m'],
        ['Players', '15 per side + replacements'],
        ['Match', '2 × 40 minutes'],
      ],
    },
    {
      id: 'field',
      title: 'Field of play',
      pl: 'Pole gry',
      areas: [rect(-L, -W, L, W)],
      view: { target: [0, 0, 0], yaw: 1.2, pitch: 0.6, dist: 120 },
      body: [
        'Everything between the two <b>try lines</b> and the two <b>touchlines</b>. Normal play happens here.',
        'The boundary lines themselves are <i>not</i> part of the field of play: a ball or ball carrier touching a touchline is already “in touch”.',
      ],
      facts: [['Length', 'up to 100 m'], ['Width', 'up to 70 m']],
    },
    {
      id: 'ingoal',
      title: 'In-goal',
      pl: 'Pole punktowe',
      areas: both((s) => rect(s * L, -W, s * D, W)),
      view: { target: [48, 0, 0], yaw: 0.35, pitch: 0.5, dist: 55 },
      body: [
        'The area behind each try line, up to the dead-ball line. It <b>includes the try line</b>, but not the dead-ball or touch-in-goal lines.',
        'An attacker who grounds the ball here scores a <b>try</b>. If a defender grounds it after the attackers put it there, or the ball is held up, the defending team restarts play with a drop-out.',
      ],
      facts: [['Depth', '6–22 m'], ['Try', '5 points']],
    },
    {
      id: 'tryline',
      title: 'Try line (goal line)',
      pl: 'Linia bramkowa',
      lines: both((s) => [s * L, -W, s * L, W]),
      view: { target: [50, 0, 0], yaw: 0.9, pitch: 0.35, dist: 45 },
      body: [
        'The line the attacking team is trying to reach. It belongs to the in-goal, so pressing the ball down <b>on the line itself</b> is a try.',
        'Grounding means downward pressure with the hands or arms, or with the front of the body between waist and neck.',
        'After a try the scoring team attempts a <b>conversion</b> from a spot level with where the ball was grounded — so touching down nearer the posts makes the kick easier.',
      ],
      facts: [['Try', '5 points'], ['Conversion', '+2 points'], ['Penalty try', '7 points (no kick)']],
    },
    {
      id: 'deadball',
      title: 'Dead-ball line',
      pl: 'Linia końcowa',
      lines: both((s) => [s * D, -W, s * D, W]),
      view: { target: [58, 0, 0], yaw: 0.2, pitch: 0.55, dist: 50 },
      body: [
        'The far end of each in-goal. The line itself is out: once the ball touches it or goes beyond, the ball is <b>dead</b> and play restarts (usually a drop-out, or a scrum, depending on who put it there).',
      ],
      facts: [['Distance from try line', '6–22 m']],
    },
    {
      id: 'touch',
      title: 'Touchlines & touch-in-goal',
      pl: 'Linie autowe',
      lines: both((s) => [-L, s * W, L, s * W]).concat(
        [[L, W, D, W], [L, -W, D, -W], [-L, W, -D, W], [-L, -W, -D, -W]]
      ),
      view: { target: [0, 0, 35], yaw: 2.4, pitch: 0.35, dist: 70 },
      body: [
        'The side boundaries. The touchline is “in touch” — a ball or ball carrier touching it is out, and play restarts with a <b>lineout</b> to the team that did not put it out.',
        'Kicking straight into touch from outside your own 22 gives the lineout level with where you kicked — no ground gained. A <b>penalty kick</b> to touch is the exception: the lineout is where the ball went out, and the kicking team throws in.',
        '<b>50:22</b> — kick from your own half, the ball bounces in the field and rolls into touch inside the opponents’ 22: your team throws in.',
        'Beyond the try lines, the side boundaries are called <b>touch-in-goal</b> lines.',
      ],
      facts: [['Restart', 'lineout'], ['50:22', 'kicking team throws in']],
    },
    {
      id: 'halfway',
      title: 'Halfway line',
      pl: 'Linia środkowa',
      lines: [[0, -W, 0, W]],
      view: { target: [0, 0, 0], yaw: 1.9, pitch: 0.45, dist: 70 },
      body: [
        'Splits the pitch into two halves. Each half starts with a <b>kick-off</b>: a drop kick from the centre of this line. The kicking team must be behind the ball.',
        'After a score, the team that <b>conceded</b> kicks off to the scorers.',
      ],
      facts: [['Kick-off type', 'drop kick'], ['Taken from', 'centre of halfway line']],
    },
    {
      id: 'ten',
      title: '10-metre lines',
      pl: 'Linie 10 m',
      lines: both((s) => [s * 10, -W, s * 10, W]),
      areas: both((s) => rect(0, -W, s * 10, W)),
      view: { target: [0, 0, 0], yaw: 2.0, pitch: 0.55, dist: 75 },
      body: [
        'Dashed lines 10 m either side of halfway. The receiving team must stand on or behind its 10 m line until the ball is kicked off.',
        'A kick-off must reach the opponents’ 10 m line (unless they play it first). If it doesn’t, the receivers choose: a re-kick or a scrum at the centre. If it goes straight into touch they may also pick a lineout at halfway.',
      ],
      facts: [['Distance from halfway', '10 m']],
    },
    {
      id: 'twentytwo',
      title: '22-metre lines & the 22',
      pl: 'Linie 22 m',
      lines: both((s) => [s * M22, -W, s * M22, W]),
      areas: both((s) => rect(s * M22, -W, s * L, W)),
      view: { target: [-38, 0, 0], yaw: 2.7, pitch: 0.55, dist: 70 },
      body: [
        'The “22” is the area between the 22 m line and the try line; the line belongs to it. It is the defending team’s safety zone.',
        '<b>Kick to touch:</b> from inside your own 22 you may kick straight out and still gain ground — the lineout is where the ball crosses touch. If your own team carried or passed the ball back into the 22, that privilege is lost.',
        '<b>Mark (fair catch):</b> catch an opponent’s kick cleanly inside your own 22 (or in-goal) and call “Mark!” to win a free kick.',
        '<b>22 drop-out:</b> restarts such as after a missed penalty goal that goes dead are taken from anywhere on or behind this line.',
      ],
      facts: [['From try line', '22 m'], ['Restart', '22 drop-out']],
    },
    {
      id: 'five',
      title: '5-metre lines (from the try line)',
      pl: 'Linie 5 m',
      lines: both((s) => [s * (L - 5), -W, s * (L - 5), W]),
      areas: both((s) => rect(s * (L - 5), -W, s * L, W)),
      view: { target: [44, 0, 0], yaw: 0.8, pitch: 0.45, dist: 50 },
      body: [
        'Dashed lines 5 m in front of each try line. A <b>scrum</b> can never be set closer to the try line than this — if an infringement happens nearer, the scrum mark moves out to 5 m.',
        'This is why so many attacking scrums and close-range battles happen right on this line.',
      ],
      facts: [['Minimum scrum distance', '5 m from try line']],
    },
    {
      id: 'lineoutlines',
      title: '5 m & 15 m lines (from touch)',
      pl: 'Linie 5 m i 15 m',
      lines: [-1, 1].flatMap((s) => [[-(L - 5), s * (W - 5), L - 5, s * (W - 5)], [-(L - 5), s * (W - 15), L - 5, s * (W - 15)]]),
      areas: both((s) => rect(-(L - 5), s * (W - 5), L - 5, s * (W - 15))),
      view: { target: [0, 0, -26], yaw: 1.95, pitch: 0.55, dist: 55 },
      body: [
        'Dashed lines running the length of the pitch, 5 m and 15 m in from each touchline.',
        '<b>Lineout:</b> players forming the lineout stand between the 5 m and 15 m lines, 1 m apart from the opposing line. The hooker throws in straight down the middle.',
        'A <b>scrum</b> mark must be at least 5 m from touch.',
      ],
      facts: [['Lineout zone', '5 m – 15 m from touch'], ['Gap between teams', '1 m']],
    },
    {
      id: 'posts',
      title: 'Goalposts & scoring',
      pl: 'Słupy (bramka)',
      lines: both((s) => [s * L, -POST, s * L, POST]),
      view: { target: [50, 5, 0], yaw: 0.0, pitch: 0.15, dist: 32 },
      body: [
        'H-shaped posts on the middle of each try line. A <b>goal</b> is kicked over the crossbar and between the uprights (or their imaginary extension upwards).',
        'Points: <b>try 5</b>, <b>conversion 2</b>, <b>penalty goal 3</b>, <b>drop goal 3</b>, <b>penalty try 7</b>.',
        'The base of each upright is wrapped in protective padding.',
      ],
      facts: [['Between uprights', '5.6 m'], ['Crossbar height', '3.0 m'], ['Upright height', '≥ 3.4 m']],
    },
  ];

  // ---- rendering ------------------------------------------------------------
  const GRASS_A = '#3f8f3a', GRASS_B = '#46993f', APRON = '#356f31', OUTER = '#2c5a2a';

  function drawGround(ctx, cam) {
    ctx.fillStyle = OUTER;
    fillPoly(ctx, cam, [[-600, 0, -600], [600, 0, -600], [600, 0, 600], [-600, 0, 600]]);
    ctx.fillStyle = APRON;
    fillPoly(ctx, cam, [[-D - 8, 0, -W - 8], [D + 8, 0, -W - 8], [D + 8, 0, W + 8], [-D - 8, 0, W + 8]]);
    // mowing stripes, 5 m wide
    for (let x = -D, i = 0; x < D; x += 5, i++) {
      ctx.fillStyle = i % 2 ? GRASS_A : GRASS_B;
      fillPoly(ctx, cam, [[x, 0, -W], [x + 5, 0, -W], [x + 5, 0, W], [x, 0, W]]);
    }
  }

  function drawLines(ctx, cam) {
    ctx.strokeStyle = 'rgba(255,255,255,0.92)';
    ctx.lineCap = 'butt';
    for (const [a, b] of lines) strokeSeg(ctx, cam, a, b, LINE_W, 1);
  }

  function drawZoneHighlight(ctx, cam, zone, t) {
    if (!zone) return;
    const pulse = 0.5 + 0.5 * Math.sin(t * 3);
    ctx.fillStyle = `rgba(255, 214, 10, ${0.16 + 0.12 * pulse})`;
    for (const r of zone.areas || []) {
      fillPoly(ctx, cam, [[r.x0, 0.03, r.z0], [r.x1, 0.03, r.z0], [r.x1, 0.03, r.z1], [r.x0, 0.03, r.z1]]);
    }
    ctx.strokeStyle = `rgba(255, 214, 10, ${0.55 + 0.4 * pulse})`;
    ctx.lineCap = 'round';
    for (const l of zone.lines || []) {
      for (const [a, b] of splitLine(l[0], l[1], l[2], l[3])) strokeSeg(ctx, cam, a, b, 0.55, 3);
    }
  }

  // Attack direction arrow painted on the apron (blue team attacks +x).
  function drawAttackArrow(ctx, cam) {
    const z = W + 4.5;
    ctx.fillStyle = 'rgba(59, 130, 246, 0.8)';
    fillPoly(ctx, cam, [[-14, 0.02, z - 0.6], [8, 0.02, z - 0.6], [8, 0.02, z - 2], [14, 0.02, z], [8, 0.02, z + 2], [8, 0.02, z + 0.6], [-14, 0.02, z + 0.6]]);
    ctx.fillStyle = 'rgba(239, 68, 68, 0.8)';
    const zb = -W - 4.5;
    fillPoly(ctx, cam, [[14, 0.02, zb - 0.6], [-8, 0.02, zb - 0.6], [-8, 0.02, zb - 2], [-14, 0.02, zb], [-8, 0.02, zb + 2], [-8, 0.02, zb + 0.6], [14, 0.02, zb + 0.6]]);
  }

  // Posts are depth-sorted together with players, so they are drawables.
  function postDrawables(cam) {
    const out = [];
    for (const s of [-1, 1]) {
      for (const pz of [-POST, POST]) {
        const base = [s * L, 0, pz];
        const c = cam.toCam(base);
        out.push({
          depth: c[2],
          draw(ctx) {
            ctx.lineCap = 'butt';
            ctx.strokeStyle = '#f4f4f0';
            strokeSeg(ctx, cam, [s * L, 0, pz], [s * L, POST_H, pz], 0.18, 1.5);
            ctx.strokeStyle = s > 0 ? '#dc2626' : '#2563eb';
            strokeSeg(ctx, cam, [s * L, 0, pz], [s * L, 2, pz], 0.6, 3);
          },
        });
      }
      const mid = cam.toCam([s * L, BAR, 0]);
      out.push({
        depth: mid[2] + 0.01,
        draw(ctx) {
          ctx.strokeStyle = '#f4f4f0';
          ctx.lineCap = 'butt';
          strokeSeg(ctx, cam, [s * L, BAR, -POST], [s * L, BAR, POST], 0.16, 1.5);
        },
      });
    }
    return out;
  }

  // Line names painted next to the touchline closest to the camera.
  // strings are looked up in I18N (lines.*); numbers are drawn as-is
  const LABELS = [
    [-D, 'deadball'], [-L, 'tryline'], [-(L - 5), 5], [-M22, 22], [-10, 10], [0, 'halfway'],
    [10, 10], [M22, 22], [L - 5, 5], [L, 'tryline'], [D, 'deadball'],
  ];

  function drawLineLabels(ctx, cam) {
    const z = cam.pos[2] >= 0 ? W + 1.8 : -W - 1.8;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    for (const [x, key] of LABELS) {
      const txt = typeof key === 'number' ? String(key) : I18N.t('lines.' + key);
      const p = cam.project([x, 0.05, z]);
      if (!p) continue;
      const size = Math.max(9, Math.min(15, 1.4 * cam.f / p[2]));
      ctx.font = `600 ${size}px system-ui, sans-serif`;
      ctx.fillStyle = 'rgba(255,255,255,0.85)';
      ctx.strokeStyle = 'rgba(0,0,0,0.35)';
      ctx.lineWidth = 3;
      ctx.strokeText(txt, p[0], p[1]);
      ctx.fillText(txt, p[0], p[1]);
    }
  }

  window.Pitch = {
    dims: { L, W, IG, D, M22, POST, BAR, POST_H },
    ZONES,
    drawGround, drawLines, drawZoneHighlight, drawAttackArrow, postDrawables, drawLineLabels,
  };
})();
