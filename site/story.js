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

  // The camera. Each stop frames a box of the scene (centre, width, height) inside a share of the screen.
  const WIDE = [
    [640, 500, 800, 800, .72, .55, .46, .76],
    [470, 500, 1130, 880, .37, .53, .62, .84],
    [640, 500, 800, 800, .68, .53, .5, .8],
    [1310, 500, 560, 760, .69, .53, .44, .84],
    [1310, 500, 560, 760, .69, .53, .44, .84],
    [800, 500, 1540, 860, .665, .53, .67, .8],
  ];
  const NARROW = [
    [640, 500, 800, 800, .5, .54, .8, .36],
    [470, 500, 1130, 880, .5, .35, .96, .5],
    [640, 500, 800, 800, .5, .35, .84, .5],
    [1310, 500, 560, 760, .5, .35, .84, .54],
    [1310, 500, 560, 760, .5, .35, .84, .54],
    [800, 500, 1540, 860, .5, .35, .96, .5],
  ];
  const frame = ([cx, cy, fw, fh, ax, ay, sw, sh]) => {
    const w = view.clientWidth, h = view.clientHeight, k = Math.min(w * sw / fw, h * sh / fh);
    return { k, x: w * ax - cx * k, y: h * ay - cy * k };
  };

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
    const stops = (narrow.matches ? NARROW : WIDE).map(frame);
    const i = Math.min(LAST - 1, Math.floor(pos)), t = ease(clamp((pos - i - .22) / .56));   // hold at each stop, travel between them
    const a = stops[i], b = stops[i + 1], k = a.k * (b.k / a.k) ** t, u = Math.abs(b.k - a.k) < 1e-4 ? t : (k - a.k) / (b.k - a.k);
    stage.style.transform = `translate(${mix(a.x, b.x, u)}px,${mix(a.y, b.y, u)}px) scale(${k})`;
    scene();
    const n = Math.round(pos);
    if (n !== at) { at = n; view.dataset.at = n; for (const c of chapters) c.classList.toggle('on', +c.dataset.chapter === n); }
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

  addEventListener('scroll', scrolled, { passive: true });
  addEventListener('resize', () => { scrolled(); camera(); });
  scrolled();
  pos = goal;
  camera();
}
