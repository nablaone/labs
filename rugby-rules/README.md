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

Polish / English UI: the PL | EN switch sits top-right. The choice is saved in
localStorage; the first visit follows the browser language. UI strings are in
`js/i18n.js` and Polish content is in `js/lang-pl.js`, overlaid by id on the
English data.

Deep links: `#lang=pl`, `#zone=twentytwo`, `#f=scrum`, `#f=lineout&p=2`,
`#f=overview&opp=1&g=backrow`, `#v=top`.

## Layout

| file | |
|---|---|
| `js/engine.js` | camera, projection, clipping, pointer/touch controls |
| `js/pitch.js` | pitch geometry, line markings, zone content |
| `js/players.js` | positions, groups, formations, player rendering |
| `js/i18n.js` | UI strings, language switching |
| `js/lang-pl.js` | Polish content (zones, positions, groups, formations) |
| `js/main.js` | render loop and UI |

Next: rules (tackle/ruck/maul, offside, knock-on and forward pass, scoring
sequences).
