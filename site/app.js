// A small working copy of Prune's worktree list. The projects are made up.
const START = [
  { name: 'release/2.4', repo: 'storefront', kind: 'review', state: 'Recently used', size: 7.9 },
  { name: 'feat/checkout-redesign', repo: 'storefront', kind: 'safe', state: 'Merged', size: 6.2 },
  { name: 'ui-polish', repo: 'mobile-app', kind: 'safe', state: 'Merged', size: 5.8 },
  { name: 'fix/cart-rounding', repo: 'storefront', kind: 'safe', state: 'Merged', size: 5.1 },
  { name: 'spike/search-ranking', repo: 'storefront', kind: 'work', state: '3 uncommitted', size: 4.4 },
  { name: 'feat/offline-sync', repo: 'mobile-app', kind: 'work', state: 'Not pushed', size: 3.9 },
  { name: 'chore/upgrade-node', repo: 'api', kind: 'safe', state: 'Merged', size: 2.6 },
  { name: 'retry-logic', repo: 'api', kind: 'review', state: 'Has .env files', size: 2.1 },
  { name: 'content/new-guides', repo: 'docs-site', kind: 'safe', state: 'Merged', size: 0.9 },
];
const REST = 213.4;   // everything else on the disk
const FREE = 156.6;   // free before any clean-up
const DISK = REST + FREE + START.reduce((sum, item) => sum + item.size, 0);

const $ = (id) => document.getElementById(id);
const list = $('items'), tell = $('tell'), go = $('go'), no = $('no');
const gb = (n) => (n < 1 ? `${Math.round(n * 1000)} MB` : `${n.toFixed(1)} GB`);

let items = [];
let freed = 0;
let asking = false;

function reset() {
  items = START.map((item) => ({ ...item, ticked: item.kind === 'safe' }));
  freed = 0;
  asking = false;
  list.replaceChildren(...items.map(row));
  paint();
}

function row(item) {
  const label = document.createElement('label');
  label.className = item.kind === 'work' ? 'item kept' : 'item';
  const box = document.createElement('input');
  box.type = 'checkbox';
  box.checked = item.ticked;
  box.disabled = item.kind === 'work';
  if (box.disabled) label.title = 'Has work in it, so Prune keeps it.';
  box.addEventListener('change', () => { item.ticked = box.checked; asking = false; paint(); });
  const cell = (cls, text) => { const span = document.createElement('span'); span.className = cls; span.textContent = text; return span; };
  const state = cell('state', '');
  const dot = document.createElement('i');
  dot.className = item.kind === 'safe' ? 'dot' : `dot ${item.kind}`;
  dot.setAttribute('aria-hidden', 'true');
  state.append(dot, item.state);
  label.append(box, cell('name', item.name), cell('repo', item.repo), state, cell('size', gb(item.size)));
  item.el = label;
  item.box = box;
  return label;
}

function paint() {
  const here = items.filter((item) => !item.gone);
  const ticked = here.filter((item) => item.ticked);
  const size = ticked.reduce((sum, item) => sum + item.size, 0);
  const left = here.reduce((sum, item) => sum + item.size, 0);
  const things = (n) => `${n} ${n === 1 ? 'worktree' : 'worktrees'}`;

  $('found').textContent = `${gb(left)}  ·  ${here.length} found`;
  $('can').textContent = gb(left);
  $('free').textContent = gb(FREE + freed);
  $('bar-a').style.width = `${(left / DISK) * 100}%`;
  $('bar-b').style.width = `${(REST / DISK) * 100}%`;
  for (const item of here) item.box.disabled = asking || item.kind === 'work';

  no.hidden = !asking;
  go.disabled = false;
  if (asking) {
    tell.innerHTML = `<b>Delete ${things(ticked.length)}?</b><span>Your branches and commits stay. The folders go.</span>`;
    go.textContent = 'Cancel';
  } else if (freed && !ticked.length) {
    tell.innerHTML = `<b>${gb(freed)} freed</b><span>What's left has work in it or needs a look.</span>`;
    go.textContent = 'Scan Again';
  } else {
    tell.innerHTML = `<b>${ticked.length ? gb(size) + ' selected' : 'Nothing selected'}</b><span>${ticked.length} of ${here.length} items here</span>`;
    go.textContent = ticked.length ? `Free Up ${gb(size)}…` : 'Free Up Space…';
    go.disabled = !ticked.length;
  }
}

// As in the app, Cancel is the default button and Delete is the quiet one.
go.addEventListener('click', () => {
  if (asking) { asking = false; paint(); return; }
  if (freed && !items.some((item) => !item.gone && item.ticked)) { reset(); return; }
  asking = true;
  paint();
});

no.addEventListener('click', () => {
  asking = false;
  for (const item of items) {
    if (item.gone || !item.ticked) continue;
    item.gone = true;
    item.ticked = false;
    freed += item.size;
    item.el.classList.add('gone');
    item.box.tabIndex = -1;
    item.el.setAttribute('aria-hidden', 'true');
  }
  paint();
  go.focus();
});

reset();
