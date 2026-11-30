// App wiring: render loop, UI panels, picking, language switching.
(function () {
  'use strict';
  const canvas = document.getElementById('scene');
  const ctx = canvas.getContext('2d');
  const cam = new R3.Camera();
  const $ = (s) => document.querySelector(s);
  const $$ = (s) => [...document.querySelectorAll(s)];
  const t = I18N.t;

  const state = {
    tab: 'pitch',
    zone: 'overview',
    player: null,   // selected position number (1–15)
    group: 'all',
    labels: 'numbers',
    lineLabels: true,
  };

  // ---- canvas sizing --------------------------------------------------------
  let W = 0, H = 0, dpr = 1;
  function resize() {
    const r = canvas.getBoundingClientRect();
    dpr = Math.min(2, window.devicePixelRatio || 1);
    W = r.width; H = r.height;
    canvas.width = Math.round(W * dpr);
    canvas.height = Math.round(H * dpr);
  }
  window.addEventListener('resize', resize);
  resize();

  // ---- render loop ----------------------------------------------------------
  let last = performance.now();
  function frame(now) {
    const dt = Math.min(0.05, (now - last) / 1000);
    last = now;
    const time = now / 1000;
    cam.tick(dt);
    cam.update(W, H);
    Players.update(dt);

    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    const sky = ctx.createLinearGradient(0, 0, 0, H);
    sky.addColorStop(0, '#0b1d33');
    sky.addColorStop(0.6, '#24476b');
    sky.addColorStop(1, '#3a6a8c');
    ctx.fillStyle = sky;
    ctx.fillRect(0, 0, W, H);

    Pitch.drawGround(ctx, cam);
    Pitch.drawAttackArrow(ctx, cam);
    if (state.tab === 'pitch') {
      Pitch.drawZoneHighlight(ctx, cam, Pitch.ZONES.find((z) => z.id === state.zone), time);
    }
    Pitch.drawLines(ctx, cam);
    if (state.lineLabels) Pitch.drawLineLabels(ctx, cam);
    Players.drawGroundDecals(ctx, cam, emphasis, time);

    const items = Pitch.postDrawables(cam).concat(Players.drawables(cam, emphasis, time, state.labels));
    items.sort((a, b) => b.depth - a.depth);
    for (const it of items) if (it.depth > cam.near) it.draw(ctx);

    requestAnimationFrame(frame);
  }

  function emphasis(p) {
    if (state.tab !== 'players') return { hi: false, dim: false };
    if (state.player) {
      const hi = p.team === 0 && p.n === state.player;
      return { hi, dim: !hi };
    }
    const g = Players.GROUPS.find((x) => x.id === state.group);
    if (!g || !g.nums.length) return { hi: false, dim: false };
    const hi = p.team === 0 && g.nums.includes(p.n);
    return { hi, dim: !hi };
  }

  // Subtitle with the term in the other language.
  const altName = (enName, plName) => (I18N.lang === 'pl' ? `🇬🇧 ${enName}` : `🇵🇱 ${plName}`);

  // ---- controls -------------------------------------------------------------
  const tooltip = $('#tooltip');
  R3.attachControls(canvas, cam, {
    onClick(e) {
      const r = canvas.getBoundingClientRect();
      const p = Players.pick(e.clientX - r.left, e.clientY - r.top);
      if (p) { setTab('players'); selectPlayer(p.n); }
    },
    onHover(e) {
      const r = canvas.getBoundingClientRect();
      const p = Players.pick(e.clientX - r.left, e.clientY - r.top);
      if (p) {
        tooltip.innerHTML = `<b>${p.n}</b> ${I18N.pos(p.n).name} <span>${t('team')[p.team]}</span>`;
        tooltip.style.transform = `translate(${e.clientX - r.left + 14}px, ${e.clientY - r.top + 10}px)`;
        tooltip.hidden = false;
        canvas.style.cursor = 'pointer';
      } else {
        tooltip.hidden = true;
        canvas.style.cursor = '';
      }
    },
  });

  // ---- tabs -----------------------------------------------------------------
  function setTab(tab) {
    state.tab = tab;
    $$('.tabs button[data-tab]').forEach((b) => b.classList.toggle('active', b.dataset.tab === tab));
    $$('.tab').forEach((s) => (s.hidden = s.id !== 'tab-' + tab));
  }
  $$('.tabs button[data-tab]').forEach((b) => b.addEventListener('click', () => {
    setTab(b.dataset.tab);
    if (b.dataset.tab === 'pitch') selectZone(state.zone);
  }));

  // ---- pitch tab --------------------------------------------------------------
  function buildZoneList() {
    const list = $('#zone-list');
    list.innerHTML = '';
    Pitch.ZONES.forEach((z) => {
      const tz = I18N.zone(z);
      const b = document.createElement('button');
      b.className = 'item';
      b.dataset.zone = z.id;
      b.innerHTML = `<span>${tz.title}</span><small>${I18N.lang === 'pl' ? z.title : z.pl}</small>`;
      b.addEventListener('click', () => selectZone(z.id));
      list.appendChild(b);
    });
  }

  function selectZone(id, fly = true) {
    const z = Pitch.ZONES.find((x) => x.id === id);
    const tz = I18N.zone(z);
    state.zone = id;
    $$('#zone-list .item').forEach((b) => b.classList.toggle('active', b.dataset.zone === id));
    $('#zone-card').innerHTML = `
      <h2>${tz.title}</h2>
      <p class="pl">${altName(z.title, z.pl)}</p>
      ${tz.body.map((p) => `<p>${p}</p>`).join('')}
      ${tz.facts ? `<dl class="facts">${tz.facts.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join('')}</dl>` : ''}`;
    if (fly) cam.flyTo(z.view);
  }

  // ---- players tab ------------------------------------------------------------
  function buildGroups() {
    const el = $('#groups');
    el.innerHTML = '';
    Players.GROUPS.forEach((g) => {
      const b = document.createElement('button');
      b.className = 'chip';
      b.dataset.group = g.id;
      b.textContent = I18N.group(g).name;
      b.addEventListener('click', () => selectGroup(g.id));
      el.appendChild(b);
    });
  }

  function buildRoster() {
    const roster = $('#roster');
    roster.innerHTML = '';
    const mkCol = (title, nums) => {
      const col = document.createElement('div');
      col.className = 'col';
      col.innerHTML = `<h3>${title}</h3>`;
      nums.forEach((n) => {
        const b = document.createElement('button');
        b.className = 'item player';
        b.dataset.n = n;
        b.innerHTML = `<i>${n}</i><span>${I18N.pos(n).name}</span>`;
        b.addEventListener('click', () => selectPlayer(state.player === n ? null : n));
        col.appendChild(b);
      });
      roster.appendChild(col);
    };
    mkCol(t('forwards'), [1, 2, 3, 4, 5, 6, 7, 8]);
    mkCol(t('backs'), [9, 10, 11, 12, 13, 14, 15]);
  }

  function selectGroup(id) {
    state.group = id;
    state.player = null;
    const g = Players.GROUPS.find((x) => x.id === id);
    const tg = I18N.group(g);
    $$('#groups .chip').forEach((b) => b.classList.toggle('active', b.dataset.group === id));
    $$('#roster .player').forEach((b) => {
      b.classList.remove('active');
      b.classList.toggle('in-group', g.nums.includes(+b.dataset.n));
    });
    $('#player-card').innerHTML = `<h2>${tg.name}</h2><p>${tg.text}</p>
      <p class="hint">${t('pickHint')}</p>`;
  }

  function renderPlayerCard(n) {
    const en = Players.POSITIONS[n - 1];
    const p = I18N.pos(n);
    $$('#roster .player').forEach((b) => b.classList.toggle('active', +b.dataset.n === n));
    $('#player-card').innerHTML = `
      <div class="phead"><i>${n}</i><div><h2>${p.name}</h2><p class="pl">${altName(en.name, en.pl)} · ${p.unit}</p></div></div>
      <p>${p.role}</p>
      <dl class="facts wide">
        <dt>${t('facts.scrum')}</dt><dd>${p.scrum}</dd>
        <dt>${t('facts.lineout')}</dt><dd>${p.lineout}</dd>
        <dt>${t('facts.open')}</dt><dd>${p.open}</dd>
        <dt>${t('facts.build')}</dt><dd>${p.build}</dd>
      </dl>`;
  }

  function selectPlayer(n) {
    if (!n) { selectGroup(state.group); return; }
    state.player = n;
    renderPlayerCard(n);
    const pl = Players.find(0, n);
    cam.flyTo({ target: [pl.tx, 0.8, pl.tz], dist: Math.min(45, Math.max(14, cam.dist)) }, 700);
  }

  // ---- HUD: formations, opposition, labels, camera ------------------------------
  function buildFormations() {
    const el = $('#formations');
    el.innerHTML = '';
    Players.FORMATIONS.forEach((f) => {
      const b = document.createElement('button');
      b.dataset.f = f.id;
      b.textContent = I18N.formation(f).name;
      b.classList.toggle('active', f === Players.formation);
      b.addEventListener('click', () => setFormation(f.id, true));
      el.appendChild(b);
    });
  }

  function setFormation(id, fly) {
    const opp = id === 'overview' ? $('#opp').checked : true;
    $('#opp').checked = opp;
    Players.setFormation(id, opp);
    const f = Players.formation;
    $$('#formations button').forEach((b) => b.classList.toggle('active', b.dataset.f === id));
    $('#formation-text').innerHTML = I18N.formation(f).text;
    if (fly) cam.flyTo(opp && f.bothView ? f.bothView : f.view);
    if (fly && state.tab === 'pitch') setTab('players');
  }

  $('#opp').addEventListener('change', (e) => Players.setOpposition(e.target.checked));
  $('#labels').addEventListener('change', (e) => (state.labels = e.target.value));
  $('#linelabels').addEventListener('change', (e) => (state.lineLabels = e.target.checked));

  const VIEWS = {
    broadcast: { target: [0, 0, 0], yaw: Math.PI / 2, pitch: 0.55, dist: 120 },
    top: { target: [0, 0, 0], yaw: Math.PI / 2, pitch: 1.5, dist: 175 },
    posts: { target: [0, 2, 0], yaw: Math.PI, pitch: 0.3, dist: 100 },
    low: { target: [-8, 1.5, 0], yaw: 2.2, pitch: 0.12, dist: 40 },
  };
  $$('#views button').forEach((b) => b.addEventListener('click', () => cam.flyTo(VIEWS[b.dataset.v])));

  $('#panel-toggle').addEventListener('click', () => {
    document.body.classList.toggle('panel-collapsed');
    setTimeout(resize, 260);
  });

  // ---- language -----------------------------------------------------------------
  $$('#lang button').forEach((b) => b.addEventListener('click', () => I18N.setLang(b.dataset.lang)));

  function applyLang() {
    document.documentElement.lang = I18N.lang;
    document.title = t('docTitle');
    $$('[data-i18n]').forEach((el) => (el.textContent = t(el.dataset.i18n)));
    $$('[data-i18n-title]').forEach((el) => {
      el.title = t(el.dataset.i18nTitle);
      el.setAttribute('aria-label', el.title);
    });
    $$('#lang button').forEach((b) => b.classList.toggle('active', b.dataset.lang === I18N.lang));

    buildZoneList();
    buildGroups();
    buildRoster();
    buildFormations();
    $('#formation-text').innerHTML = I18N.formation(Players.formation).text;
    selectZone(state.zone, false);
    if (state.player) renderPlayerCard(state.player);
    else selectGroup(state.group);
  }
  I18N.onChange(applyLang);

  // ---- init -----------------------------------------------------------------
  cam.yaw = 1.2; cam.pitch = 1.1; cam.dist = 220;
  applyLang();
  setTab('pitch');
  setFormation('overview', false);
  selectZone('overview');

  // Deep links: #lang=pl | #zone=tryline | #f=scrum&opp=1&p=9 | #g=forwards | #v=top
  function applyHash() {
    const h = new URLSearchParams(location.hash.slice(1));
    if (h.has('lang')) I18N.setLang(h.get('lang'));
    if (h.has('zone')) { setTab('pitch'); selectZone(h.get('zone')); }
    if (h.has('f') || h.has('opp')) {
      setFormation(h.get('f') || Players.formation.id, true);
      if (h.has('opp')) { $('#opp').checked = h.get('opp') === '1'; Players.setOpposition($('#opp').checked); }
    }
    if (h.has('g')) { setTab('players'); selectGroup(h.get('g')); }
    if (h.has('p')) { setTab('players'); selectPlayer(+h.get('p')); }
    if (h.has('v')) cam.flyTo(VIEWS[h.get('v')]);
  }
  window.addEventListener('hashchange', applyHash);
  applyHash();
  requestAnimationFrame(frame);
})();
