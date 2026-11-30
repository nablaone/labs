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
- **Rules**: ten animated, step-by-step scenes: forward pass, knock-on,
  tackle, ruck and offside, maul, lineout, offside at kicks (the 10-metre
  law), kick-off, penalty options and advantage, and try and conversion. Each step has a caption and a
  legal/infringement verdict. Ground overlays show passer lines, offside lines
  and the conversion line.

Polish / English UI: the PL | EN switch sits top-right. The choice is saved in
localStorage; the first visit follows the browser language. UI strings are in
`js/i18n.js` and Polish content is in `js/lang-pl.js`, overlaid by id on the
English data.

Deep links: `#lang=pl`, `#rule=ruck&step=3`, `#zone=twentytwo`, `#f=scrum`, `#f=lineout&p=2`,
`#f=overview&opp=1&g=backrow`, `#v=top`.

## Layout

| file | |
|---|---|
| `js/engine.js` | camera, projection, clipping, pointer/touch controls |
| `js/pitch.js` | pitch geometry, line markings, zone content |
| `js/players.js` | positions, groups, formations, player rendering |
| `js/rules.js` | rule scenes (actors, steps, ball, overlays) and playback |
| `js/i18n.js` | UI strings, language switching |
| `js/lang-pl.js` | Polish content (zones, positions, groups, formations, rules) |
| `js/main.js` | render loop and UI |

## TODO rules

These are listed in the app as "Planned". Numbers are World Rugby law numbers.

- [ ] Scrum (19): engage sequence, feed, hooking, collapsing and wheeling
- [ ] Foul play & cards (9): high, tip, no-arms and late tackles, obstruction,
      yellow card / sin bin, red card
- [ ] In-goal & drop-outs (21, 12): held up, touchdown, touch-in-goal, 22 m and
      goal-line drop-outs (check the current law text first)
- [ ] Mark (17)
- [ ] Touch & quick throw-in (18): when the ball or carrier is in touch
- [ ] Free kick vs penalty (20)
- [ ] Players on the ground (13)
- [ ] Offside in open play (10): in front of a teammate, accidental offside
- [ ] Drop goal & penalty try (8)
- [ ] Ball, team, time, officials (2–6): text-only reference card
