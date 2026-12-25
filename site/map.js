// Names and sizes are fictional. Leaves are files, measured in GB.
const studio = {
  Projects: {
    Orchard: { node_modules: { "engine.wasm": 20, "assets.bin": 16 }, "source.zip": 10 },
    Beacon: { target: { "debug.bin": 6, "release.bin": 6 }, "source.zip": 4 },
    Lantern: { ".next": { "cache.pack": 6, "build.pack": 4 }, "design.psd": 4 },
    "Mesa.zip": 8
  },
  Movies: { "Field notes.mov": 26, "Trailer.mov": 18, "Waves.mov": 10 },
  Pictures: { Studio: { "April.zip": 10, "June.zip": 7 }, "Portraits.zip": 13, "Lakes.zip": 6 },
  Library: { Caches: { "pnpm.zip": 11, "previews.db": 5 }, "Samples.dmg": 10 },
  Archive: { "Type.zip": 9, "Blender.dmg": 7 },
  Music: { "Foley.wav": 10, "Rain.wav": 4 },
  Docs: { "Guides.zip": 6, "Notes.zip": 4 }
};

const map = document.querySelector('#map');
const path = document.querySelector('#path');
const up = document.querySelector('#up');
const detail = document.querySelector('#detail');
const stack = [{name: 'Studio', data: studio}];

function size(data) {
  return typeof data === 'number' ? data : Object.values(data).reduce((sum, item) => sum + size(item), 0);
}

// Bisect along the long axis, keeping each side close to half the total size.
function layout(items, x, y, width, height) {
  if (items.length === 1) {
    Object.assign(items[0].style, {left: x+'px', top: y+'px', width: width+'px', height: height+'px'});
    return;
  }
  const total = items.reduce((sum, item) => sum + Number(item.dataset.size), 0);
  let split = 1;
  let left = Number(items[0].dataset.size);
  while (left + Number(items[split].dataset.size) / 2 < total / 2) {
    left += Number(items[split++].dataset.size);
  }
  const cut = Math.round(Math.max(width, height) * left / total);
  if (width >= height) {
    layout(items.slice(0, split), x, y, cut, height);
    layout(items.slice(split), x + cut, y, width - cut, height);
  } else {
    layout(items.slice(0, split), x, y, width, cut);
    layout(items.slice(split), x, y + cut, width, height - cut);
  }
}

function resize() {
  layout([...map.children], 0, 0, map.clientWidth, map.clientHeight);
}

function showFolder(depth, focus = true) {
  const previous = stack[depth + 1]?.name;
  stack.length = depth + 1;
  const {name, data} = stack[depth];
  const total = size(data);
  up.disabled = depth === 0;
  path.replaceChildren();
  stack.forEach((folder, i) => {
    const part = document.createElement(i === depth ? 'span' : 'button');
    part.textContent = folder.name;
    if (i !== depth) part.onclick = () => showFolder(i);
    path.append(part);
  });
  path.scrollLeft = path.scrollWidth;
  document.querySelector('#total').textContent = total + ' GB';
  map.setAttribute('aria-label', name + ', ' + total + ' GB');
  map.replaceChildren();
  const items = Object.entries(data).sort((a, b) => size(b[1]) - size(a[1]));
  detail.textContent = items.some(([, item]) => typeof item === 'object')
    ? 'Open a folder. Bigger tiles mean more data.'
    : 'Select a file to see its share of this folder.';
  let target;
  for (const [label, item] of items) {
    const folder = typeof item === 'object';
    const gb = size(item);
    const button = document.createElement('button');
    button.dataset.size = gb;
    button.title = label + ' · ' + gb + ' GB';
    if (!folder) button.setAttribute('aria-pressed', 'false');
    button.setAttribute('aria-label', label + (folder ? ', folder, ' : ', file, ') + gb + ' GB');
    button.innerHTML = `
      <span class="tile">
        <span class="liquid" aria-hidden="true"></span>
        <span class="label"><svg aria-hidden="true"><use href="#${folder ? 'folder' : 'file'}"/></svg><span>${label}</span></span>
        <span class="size">${gb} <small>GB</small></span>
      </span>`;
    button.onclick = () => {
      if (folder) {
        stack.push({name: label, data: item});
        showFolder(depth + 1);
      } else {
        for (const other of map.querySelectorAll('[aria-pressed]')) other.setAttribute('aria-pressed', 'false');
        button.setAttribute('aria-pressed', 'true');
        detail.textContent = label + ' · ' + gb + ' GB · ' + Math.round(gb / total * 100) + '% of ' + name;
      }
    };
    map.append(button);
    if (label === previous) target = button;
  }
  resize();
  if (focus) (target || map.firstElementChild).focus({preventScroll: true});
}

up.onclick = () => showFolder(stack.length - 2);
document.querySelector('#demo').onkeydown = event => {
  if (event.key === 'Escape' && !up.disabled) up.click();
};
showFolder(0, false);
new ResizeObserver(resize).observe(map);

const brew = document.querySelector('#brew');
const feedback = document.querySelector('#feedback');
let reset;
brew.onclick = async () => {
  const command = document.querySelector('#command');
  clearTimeout(reset);
  try {
    await navigator.clipboard.writeText(command.textContent);
    feedback.textContent = 'Copied!';
    brew.querySelector('use').setAttribute('href', '#check');
  } catch {
    const selection = window.getSelection();
    selection.selectAllChildren(command);
    feedback.textContent = 'Select and copy the command';
  }
  reset = setTimeout(() => {
    feedback.textContent = '';
    brew.querySelector('use').setAttribute('href', '#copy');
  }, 2400);
};
