// The story at the top of the page. Everything in the scene is a function of how far you've scrolled,
// so it plays forwards and backwards and never gets out of step. The numbers are an example disk.
{
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  const narrow = matchMedia('(max-width: 760px)');
  const el = (id) => document.getElementById(id);
  const svg = (name, attrs) => { const n = document.createElementNS('http://www.w3.org/2000/svg', name); for (const k in attrs) n.setAttribute(k, attrs[k]); return n; };
  const story = el('story'), view = el('view'), stage = el('stage');
  const chapters = [...view.querySelectorAll('[data-chapter]')];
  const LAST = chapters.length - 1;

  const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
  const mix = (a, b, t) => a + (b - a) * t;
  const ease = (t) => t * t * t * (t * (6 * t - 15) + 10);
  let pos = 0, goal = 0, running = false, at = -1;
  const span = (from, to) => clamp((pos - from) / (to - from));

  // The camera. Each stop is a box of the scene (centre, width, height). The box is fitted into whatever room
  // the words for that chapter leave free, so the two can't end up on top of each other at any window size.
  const FRAMES = [[640, 500, 860, 860], [470, 500, 1130, 880], [640, 500, 800, 800], [1310, 500, 560, 760], [1310, 500, 560, 760], [800, 500, 1540, 860]];
  const lens = el('lens'), nav = document.querySelector('.nav');
  // Where the words sit inside the view, from layout alone, so an entrance animation in progress can't skew it.
  const within = (nodes) => {
    const o = { l: 1e9, t: 1e9, r: -1e9, b: -1e9 };
    for (const n of nodes) {
      let x = 0, y = 0;
      for (let e = n; e && e !== view; e = e.offsetParent) { x += e.offsetLeft; y += e.offsetTop; }
      o.l = Math.min(o.l, x); o.t = Math.min(o.t, y); o.r = Math.max(o.r, x + n.offsetWidth); o.b = Math.max(o.b, y + n.offsetHeight);
    }
    return o;
  };
  let stops = [], fade = 40, shown = {};
  function measure() {
    document.documentElement.style.setProperty('--nav', nav.offsetTop + nav.offsetHeight + 'px');
    const w = view.clientWidth, h = view.clientHeight, pad = Math.max(16, Math.min(w, h) * .035), gap = Math.max(26, w * .034), top = nav.offsetHeight + pad * .6;
    fade = gap * .8;
    const all = { l: -fade, r: w + fade, t: -fade, b: h + fade };     // where the scene may show; the edge beside the words fades out
    stops = chapters.map((c, i) => {
      let room, show = { ...all };
      if (i === 0) {
        const h1 = within([c.querySelector('h1')]), side = within([c.querySelector('.side')]);
        if (narrow.matches) room = { l: pad, r: w - pad, t: h1.b + pad, b: side.t - pad }; else { room = { l: Math.max(h1.r, side.r) + gap, r: w - pad, t: top, b: h - pad }; show.l = room.l; }
      } else {
        const words = within([c]);
        if (narrow.matches) { room = { l: pad, r: w - pad, t: top, b: words.t - gap }; show.b = words.t - gap; }
        else if (c.classList.contains('right')) { room = { l: pad, r: words.l - gap, t: top, b: h - pad }; show.r = words.l - gap; }
        else { room = { l: words.r + gap, r: w - pad, t: top, b: h - pad }; show.l = words.r + gap; }
      }
      const [cx, cy, fw, fh] = FRAMES[i], k = Math.min(Math.max(40, room.r - room.l) / fw, Math.max(40, room.b - room.t) / fh, 1.5);
      return { k, x: (room.l + room.r) / 2 - cx * k, y: (room.t + room.b) / 2 - cy * k, show };
    });
  }

  // The disk: 494.3 GB round the ring, starting at 200 degrees. First what can go, then everything else, then free space.
  const DISK = 494.3, CAN = 124.3, REST = 213.4, FREE = 156.6, SAFE = 61.3, START = 200, GAP = 1.1;
  const KINDS = [['Git worktrees', 45.4, 815], ['Dependencies', 49.7, 628], ['Xcode', 14.6, 486], ['Package caches', 10.4, 420], ['App caches', 4.2, 356]];
  const arc = (node, from, size) => { node.setAttribute('stroke-dasharray', `${Math.max(0, size - GAP)} ${DISK - Math.max(0, size - GAP)}`); node.setAttribute('stroke-dashoffset', -from); };
  const point = (gb, r) => { const a = (START + gb / DISK * 360) * Math.PI / 180; return [640 + r * Math.sin(a), 500 - r * Math.cos(a)]; };
  arc(el('d-rest'), CAN, REST); arc(el('d-safe'), 0, SAFE); arc(el('d-review'), SAFE, CAN - SAFE);
  let from = 0;
  const kinds = KINDS.map(([name, size, y]) => {
    const ring = svg('circle', { class: 'kind', cx: 640, cy: 500, r: 330, pathLength: DISK });
    arc(ring, from, size); el('d-kinds').append(ring);
    const [px, py] = point(from + size / 2, 392), lead = svg('path', { d: `M${px} ${py}L${Math.min(px - 20, 262)} ${y}H224` });
    el('d-leads').append(lead);
    const label = document.createElement('div'), b = document.createElement('b');
    b.textContent = name; label.append(b, `${size} GB`); label.style.top = y + 'px'; el('s-labels').append(label);
    from += size;
    return { ring, lead, label };
  });
  const [lx, ly] = point(SAFE / 2, 1), out = [lx - 640, ly - 500];   // the way the safe slice lifts out

  // A few of the 34 items. The first kind is "safe", and those get ticked.
  const ITEMS = [
    ['feat/checkout-redesign', 'safe', 'Worktree, merged', '6.2 GB'],
    ['node_modules', 'safe', 'old-landing, untouched for 4 months', '9.8 GB'],
    ['Build cache', 'safe', 'Docker, unused', '12.4 GB'],
    ['release/2.4', 'review', 'Worktree, recently used', '7.9 GB'],
    ['DerivedData', 'safe', 'Xcode, rebuilds itself', '14.6 GB'],
    ['spike/search-ranking', 'work', 'Worktree, 3 uncommitted', '4.4 GB'],
    ['feat/offline-sync', 'work', 'Worktree, not pushed', '3.9 GB'],
  ];
  let order = 0;
  const rows = ITEMS.map(([name, kind, state, size]) => {
    const row = document.createElement('div'), put = (tag, cls, text) => { const n = document.createElement(tag); n.className = cls; n.textContent = text; row.append(n); return n; };
    row.className = kind === 'work' ? 's-row kept' : 's-row';
    put('i', 'box', ''); put('b', '', name); put('span', 'size', size);
    const line = put('span', 'state', ''), dot = document.createElement('i');
    dot.className = kind === 'safe' ? 'dot' : `dot ${kind}`; line.append(dot, state);
    el('s-rows').append(row);
    return { row, safe: kind === 'safe', n: kind === 'safe' ? order++ : -1 };
  });
  const cursor = el('s-cursor'), go = el('s-go');

  function scene() {
    // What filled the disk lights up one kind at a time, each with its name.
    const named = 1 - span(1.42, 1.6), split = span(2.55, 2.9);
    kinds.forEach((k, i) => {
      const lit = span(.42 + i * .09, .62 + i * .09);
      k.ring.style.opacity = mix(.3, 1, lit);
      k.label.style.opacity = k.lead.style.opacity = Math.min(lit, named);
      k.label.style.transform = `translate(${mix(-24, 0, ease(lit))}px,-50%)`;
    });

    // The scan: a hand goes once round, and the total climbs with it.
    const scan = span(1.55, 2.35), turn = START + scan * 360;
    el('d-hand').setAttribute('transform', `rotate(${turn} 640 500)`);
    el('d-hand').style.opacity = el('s-sweep').style.opacity = Math.min(span(1.5, 1.6), 1 - span(2.35, 2.47));
    el('s-sweep').style.transform = `rotate(${turn}deg)`;

    // Then the kinds give way to what matters: safe, and worth a look.
    el('d-kinds').style.opacity = 1 - split;
    el('d-review').style.opacity = split;
    const lift = ease(span(4.5, 4.8)), back = ease(span(4.72, 5));
    el('d-safe').style.opacity = split * (1 - span(4.72, 4.92));
    el('d-lift').setAttribute('transform', `translate(${out[0] * 84 * lift} ${out[1] * 84 * lift})`);
    arc(el('d-free'), CAN + REST, FREE + SAFE * back);

    const big = el('s-big'), small = el('s-small');
    if (pos < 1.5) { big.textContent = `${FREE} GB`; small.textContent = `free of ${DISK} GB`; }
    else if (pos < 4.6) { big.textContent = `${(CAN * scan).toFixed(1)} GB`; small.textContent = scan < 1 ? 'found so far' : 'can be freed'; }
    else { big.textContent = `${(FREE + SAFE * back).toFixed(1)} GB`; small.textContent = `free of ${DISK} GB`; }

    // The list slides in, its rows arrive, the safe ones get ticked, and one click takes them away.
    const shown = ease(span(2.4, 2.75)), gone = ease(span(4.5, 4.78));
    el('s-list').style.opacity = shown;
    el('s-list').style.transform = `translateX(${(1 - shown) * 90}px)`;
    let ticked = 0;
    rows.forEach((r, i) => {
      const here = ease(span(2.55 + i * .04, 2.73 + i * .04)), on = r.safe && pos > 3.55 + r.n * .13;
      if (on) ticked += 1;
      r.row.classList.toggle('ticked', on);
      r.row.style.opacity = here * (r.safe ? 1 - gone : 1);
      r.row.style.transform = `translateY(${(1 - here) * 18}px)`;
      r.row.style.height = r.safe ? 74 * (1 - gone) + 'px' : '';
    });
    const size = (SAFE * ticked / 4).toFixed(1), done = pos >= 4.5;
    el('s-sel').textContent = done ? `${SAFE} GB freed` : ticked ? `${size} GB selected` : 'Nothing selected';
    el('s-of').textContent = done ? 'What\'s left has work in it or needs a look' : `${Math.round(17 * ticked / 4)} of 34 items`;
    go.textContent = done ? 'Scan Again' : ticked ? `Free Up ${size} GB…` : 'Free Up Space…';
    go.classList.toggle('idle', done || !ticked);
    go.classList.toggle('hot', pos > 4.3 && pos < 4.5);

    const glide = ease(span(4, 4.32));
    cursor.style.opacity = Math.min(span(3.95, 4.05), 1 - span(4.52, 4.62));
    cursor.style.transform = `translate(${mix(1210, 1440, glide)}px,${mix(560, 806, glide) - 50 * Math.sin(glide * Math.PI)}px)`;
  }

  function camera() {
    const i = Math.min(LAST - 1, Math.floor(pos)), t = ease(clamp((pos - i - .22) / .56));   // hold at each stop, travel between them
    const a = stops[i], b = stops[i + 1], k = a.k * (b.k / a.k) ** t, u = Math.abs(b.k - a.k) < 1e-4 ? t : (k - a.k) / (b.k - a.k);
    stage.style.transform = `translate(${mix(a.x, b.x, u)}px,${mix(a.y, b.y, u)}px) scale(${k})`;
    // The soft edge beside the words holds until they have gone; only then does the whole scene show.
    const near = Math.round(pos), up = 1 - clamp((Math.abs(pos - near) - .24) / .1), w = view.clientWidth, h = view.clientHeight;
    const open = { l: -fade, r: w + fade, t: -fade, b: h + fade }, m = (side) => mix(open[side], stops[near].show[side], up);
    shown = { l: m('l'), r: m('r'), t: m('t'), b: m('b'), fade };
    lens.style.maskImage = lens.style.webkitMaskImage = `linear-gradient(90deg,#0000 ${m('l') - fade}px,#000 ${m('l')}px,#000 ${m('r')}px,#0000 ${m('r') + fade}px),linear-gradient(#0000 ${m('t') - fade}px,#000 ${m('t')}px,#000 ${m('b')}px,#0000 ${m('b') + fade}px)`;
    scene();
    // Words are only up while the camera is still, and are gone before it moves.
    chapters.forEach((c, n) => {
      const o = 1 - clamp((Math.abs(pos - n) - .13) / .1);
      c.style.opacity = o; c.classList.toggle('on', o > .02);
    });
    const n = Math.round(pos);
    if (n !== at) { at = n; view.dataset.at = n; }
  }

  function step() {     // follow the scroll with a little weight, and stop when settled
    pos += (goal - pos) * .14;
    if (Math.abs(goal - pos) < .0008) { pos = goal; running = false; } else requestAnimationFrame(step);
    camera();
  }
  function scrolled() {
    const r = story.getBoundingClientRect();
    view.classList.toggle('left-behind', r.bottom < innerHeight * .85);
    goal = clamp(-r.top / (r.height - innerHeight)) * LAST;
    if (calm.matches) { pos = Math.round(goal); return camera(); }
    if (!running && goal !== pos) { running = true; requestAnimationFrame(step); }
  }
  const settle = () => { measure(); scrolled(); camera(); };
  window.storyAt = (p) => { pos = goal = p; camera(); return shown; };     // for checking a moment of the story by hand

  addEventListener('scroll', scrolled, { passive: true });
  addEventListener('resize', settle);
  addEventListener('load', settle);
  document.fonts?.ready.then(settle);
  measure();
  scrolled();
  pos = goal;
  camera();
}
