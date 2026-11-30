// UI strings and language switching. Content data (pitch zones, positions,
// groups, formations) is written in English in pitch.js / players.js;
// other languages overlay it by id (see lang-pl.js).
(function () {
  'use strict';

  const UI = {
    en: {
      docTitle: 'Rugby Union — a 3D guide',
      title: 'Rugby Union', subtitle: '3D guide',
      hint: 'Drag to orbit · right-drag / shift-drag to pan · scroll or pinch to zoom · click a player',
      opposition: 'Opposition', labels: 'Labels', numbers: 'Numbers', names: 'Names', none: 'None',
      lineNames: 'Line names', togglePanel: 'Toggle panel',
      views: { broadcast: 'Broadcast', top: 'Top', posts: 'Behind posts', low: 'Pitch level' },
      tabs: { pitch: 'Pitch', players: 'Players', rules: 'Rules', tactics: 'Tactics', soon: 'soon' },
      forwards: 'Forwards', backs: 'Backs',
      facts: { scrum: 'Scrum', lineout: 'Lineout', open: 'Open play', build: 'Build' },
      pickHint: 'Pick a position below or click a player on the pitch.',
      team: ['blue', 'red'],
      lines: { deadball: 'Dead-ball', tryline: 'Try line', halfway: 'Halfway' },
      rules: {
        ok: 'Legal', foul: 'Infringement', key: 'Key moment', risk: 'Risk', steps: 'Steps',
        play: 'Play', pause: 'Pause', prev: 'Previous step', next: 'Next step', replay: 'Replay',
        planned: 'Planned', todo: 'TODO', law: 'Law',
        refBadge: 'R', arBadge: 'AR', ref: 'Referee',
        signals: {
          penalty: 'penalty', try: 'try', advantage: 'advantage', scrum: 'scrum', knockon: 'knock-on',
          forwardpass: 'forward pass', notstraight: 'throw not straight', whistle: 'whistle',
          freekick: 'free kick', yellowcard: 'yellow card', redcard: 'red card', flag: 'flag',
          penaltytry: 'penalty try', lineout: 'lineout', dropout: '22 m drop-out', notreleasing: 'not releasing',
        },
      },
    },
    pl: {
      docTitle: 'Rugby Union — przewodnik 3D',
      title: 'Rugby Union', subtitle: 'przewodnik 3D',
      hint: 'Przeciągnij, by obracać · prawy przycisk / shift, by przesuwać · kółko lub szczypanie, by przybliżać · kliknij zawodnika',
      opposition: 'Przeciwnicy', labels: 'Etykiety', numbers: 'Numery', names: 'Nazwy', none: 'Brak',
      lineNames: 'Nazwy linii', togglePanel: 'Pokaż/ukryj panel',
      views: { broadcast: 'Telewizyjny', top: 'Z góry', posts: 'Zza słupów', low: 'Z murawy' },
      tabs: { pitch: 'Boisko', players: 'Zawodnicy', rules: 'Przepisy', tactics: 'Taktyka', soon: 'wkrótce' },
      forwards: 'Młyn', backs: 'Atak',
      facts: { scrum: 'Młyn', lineout: 'Aut', open: 'Gra otwarta', build: 'Budowa' },
      pickHint: 'Wybierz pozycję poniżej lub kliknij zawodnika na boisku.',
      team: ['niebiescy', 'czerwoni'],
      lines: { deadball: 'Linia końcowa', tryline: 'Linia bramkowa', halfway: 'Środek' },
      rules: {
        ok: 'Zgodnie z przepisami', foul: 'Przewinienie', key: 'Kluczowy moment', risk: 'Ryzyko', steps: 'Kroki',
        play: 'Odtwórz', pause: 'Pauza', prev: 'Poprzedni krok', next: 'Następny krok', replay: 'Od początku',
        planned: 'W planach', todo: 'do zrobienia', law: 'Przepis',
        refBadge: 'S', arBadge: 'SA', ref: 'Sędzia',
        signals: {
          penalty: 'kopnięcie karne', try: 'przyłożenie', advantage: 'korzyść', scrum: 'młyn', knockon: 'wybicie do przodu',
          forwardpass: 'podanie do przodu', notstraight: 'wrzut nieprosty', whistle: 'gwizdek',
          freekick: 'kopnięcie wolne', yellowcard: 'żółta kartka', redcard: 'czerwona kartka', flag: 'chorągiewka',
          penaltytry: 'przyłożenie karne', lineout: 'aut', dropout: 'wznowienie z 22 m', notreleasing: 'nieoddanie piłki',
        },
      },
    },
  };

  const LANGS = Object.keys(UI);
  const KEY = 'rugby-rules.lang';

  function initial() {
    const h = new URLSearchParams(location.hash.slice(1)).get('lang');
    if (LANGS.includes(h)) return h;
    try { const s = localStorage.getItem(KEY); if (LANGS.includes(s)) return s; } catch (e) { /* file:// may block */ }
    return (navigator.language || '').toLowerCase().startsWith('pl') ? 'pl' : 'en';
  }

  let lang = initial();
  const listeners = [];

  const get = (obj, path) => path.split('.').reduce((o, k) => (o == null ? o : o[k]), obj);

  function t(path) {
    const v = get(UI[lang], path);
    return v === undefined ? get(UI.en, path) : v;
  }

  // Overlay translated fields onto an English content item.
  function overlay(kind, item, id) {
    if (lang === 'en') return item;
    const tr = get(window.CONTENT || {}, `${lang}.${kind}`);
    return tr && tr[id] ? Object.assign({}, item, tr[id]) : item;
  }

  window.I18N = {
    LANGS,
    get lang() { return lang; },
    setLang(l) {
      if (!LANGS.includes(l) || l === lang) return;
      lang = l;
      try { localStorage.setItem(KEY, l); } catch (e) { /* ignore */ }
      listeners.forEach((fn) => fn(l));
    },
    onChange(fn) { listeners.push(fn); },
    t,
    zone: (z) => overlay('zones', z, z.id),
    pos: (n) => overlay('positions', Players.POSITIONS[n - 1], n),
    group: (g) => overlay('groups', g, g.id),
    formation: (f) => overlay('formations', f, f.id),
    rule: (r) => overlay(r.kind || 'rules', r, r.id),
  };
})();
