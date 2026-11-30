# rugby-rules

An interactive 3D guide to rugby union in the browser. It is static files only:
vanilla JS and CSS, no libraries and no build step. The 3D view is a small
renderer written on Canvas 2D (`js/engine.js`) with an orbit camera,
near-plane clipping and depth-sorted sprites.

Open `index.html` directly, or serve the folder:

```sh
python3 -m http.server 8000   # then http://localhost:8000
```

## What's in it

- **Pitch** (World Rugby Law 1): the field of play, in-goal, try, dead-ball and
  touch lines, halfway, the 10 m and 22 m lines, the 5 m lines from the try
  line, the 5 m and 15 m lines from touch, and the posts. Each item highlights
  its area on the pitch and explains which laws use it.
- **Players**: the 15 positions with roles in the scrum, lineout and open play.
  Groups (forwards/backs, front row, back row, half-backs, centres, back three)
  highlight on the pitch.
- **Formations**: positions overview, scrum, lineout, with an optional
  opposition side and animated transitions.
- **Rules**: twenty animated, step-by-step scenes: forward pass, knock-on,
  tackle, ruck and offside, maul, lineout, offside at kicks (the 10-metre
  law), kick-off, penalty options and advantage, try and conversion, scrum,
  foul play and cards, in-goal and drop-outs, the mark, touch and quick
  throw-in, free kick vs penalty, players on the ground, offside in open play,
  drop goal and penalty try, and ball/team/time/officials. Each step has a
  caption and a legal/infringement verdict. Ground overlays show passer lines,
  offside lines and the conversion line.
- **Tactics**: animated plays in the same scene format: draw and pass (2 v 1),
  wraparound (loop), cross-field kick, box kick, blitz vs drift defence. Steps
  are tagged "key moment" or "risk".
- **Referee**: in every scene, following play and making the official signals
  with animated arms (penalty, free kick, advantage, scrum, lineout, try,
  penalty try, knock-on, forward pass, throw not straight, not releasing,
  22 m drop-out, whistle, yellow card). Assistant referees raise their flags.
  The caption names the current signal. Run `Rules.checkPasses()` in the
  console to list any pass that goes forward outside a step marked as a foul.

Polish / English UI: the PL | EN switch sits top-right. The choice is saved in
localStorage; the first visit follows the browser language. UI strings are in
`js/i18n.js` and Polish content is in `js/lang-pl.js`, overlaid by id on the
English data.

Deep links: `#lang=pl`, `#rule=ruck&step=3`, `#tactic=loop`, `#zone=twentytwo`, `#f=scrum`, `#f=lineout&p=2`,
`#f=overview&opp=1&g=backrow`, `#v=top`.

## Layout

| file | |
|---|---|
| `js/engine.js` | camera, projection, clipping, pointer/touch controls |
| `js/pitch.js` | pitch geometry, line markings, zone content |
| `js/players.js` | positions, groups, formations, player rendering |
| `js/rules.js` | rule scenes (actors, steps, ball, overlays) and playback |
| `js/tactics.js` | tactic scenes, played by the same engine |
| `js/i18n.js` | UI strings, language switching |
| `js/lang-pl.js` | Polish content (zones, positions, groups, formations, rules) |
| `js/main.js` | render loop and UI |
