const stage = document.querySelector('.window');
const reset = document.querySelector('.reset');
const stroke = document.querySelector('#stroke');
const trail = document.querySelector('#trail');
const pointer = document.querySelector('#pointer');
const origin = document.querySelector('#origin');
const result = document.querySelector('#outcome');
const samples = document.querySelector('.samples');
const buttons = [...document.querySelectorAll('[data-shape]')];
const motion = matchMedia('(prefers-reduced-motion: reduce)');
const sky = window.createSky?.(document.querySelector('.sky canvas'), motion);

const paths = {
  up: stroke.getAttribute('d'),
  v: 'M268 401 Q318 487 361 542 Q372 556 384 540 Q443 456 500 395',
  minimize: 'M455 397 L303 549',
  enter: 'M358 396 V550',
  back: 'M424 399 Q345 427 260 463 Q242 472 259 480 Q340 515 424 550'
};

const interval = 4200;
let frame, timer, progress, drawing;
let current = 0;
let visible = true;

function markStart(x, y) {
  origin.setAttribute('cx', x);
  origin.setAttribute('cy', y);
}
function move(x, y) {
  pointer.setAttribute('transform', 'translate(' + x + ' ' + y + ') scale(.86)');
}

function select(index) {
  current = index;
  buttons.forEach((button, i) => button.setAttribute('aria-pressed', String(index === i)));
}
function showResult() {
  const button = buttons[current];
  result.querySelector('strong').textContent = button
    ? button.querySelector('span').firstChild.textContent
    : (document.documentElement.lang.toLowerCase().startsWith('zh') ? '再试试画 V' : 'Try drawing a V again');
  result.querySelectorAll('kbd').forEach(key => key.remove());
  if (button) {
    for (const key of button.querySelectorAll('kbd')) result.append(key.cloneNode(true));
  }
  result.style.opacity = 1;
  result.style.transform = 'translateY(0)';
}

// Keep the hold time and progress line in sync. No queued slides while off screen.
function schedule() {
  clearTimeout(timer);
  progress?.cancel();
  const automatic = !motion.matches && !stage.classList.contains('sketch') &&
    !samples.querySelector(':focus-visible');
  result.setAttribute('aria-live', automatic ? 'off' : 'polite');
  if (!automatic || document.hidden || !visible) return;
  progress = buttons[current].querySelector('.progress').animate(
    [{transform:'scaleX(0)'}, {transform:'scaleX(1)'}],
    {duration:interval, fill:'forwards'}
  );
  timer = setTimeout(() => play((current + 1) % buttons.length), interval);
}

function play(index) {
  cancelAnimationFrame(frame);
  select(index);
  stage.classList.remove('sketch');
  reset.hidden = true;
  stroke.style.stroke = '';
  const shape = buttons[index].dataset.shape;
  stroke.setAttribute('d', paths[shape]);
  const length = stroke.getTotalLength();
  const start = stroke.getPointAtLength(0);
  markStart(start.x, start.y);
  // A vertical stroke has no bounding-box width. Use viewport coordinates.
  const end = stroke.getPointAtLength(length);
  trail.setAttribute('gradientUnits', 'userSpaceOnUse');
  trail.setAttribute('x1', start.x);
  trail.setAttribute('y1', start.y);
  trail.setAttribute('x2', end.x);
  trail.setAttribute('y2', end.y);
  result.style.opacity = 0;
  result.style.transform = 'translateY(5px)';
  stroke.style.strokeDasharray = length;
  const duration = 970;
  const then = performance.now();
  function draw(now) {
    const t = motion.matches ? 1 : Math.min(1, (now - then) / duration);
    const distance = length * (1 - Math.cos(t * Math.PI)) / 2;
    const point = stroke.getPointAtLength(distance);
    stroke.style.strokeDashoffset = length - distance;
    move(point.x, point.y);
    if (t < 1) frame = requestAnimationFrame(draw);
    else showResult();
  }
  draw(then);
  schedule();
}

buttons.forEach((button, index) => {
  const line = document.createElement('i');
  line.className = 'progress';
  button.append(line);
  button.addEventListener('click', () => {
    if (drawing) return;
    play(index);
  });
});
reset.addEventListener('click', () => play(0));
samples.addEventListener('focusin', schedule);
samples.addEventListener('focusout', schedule);
motion.addEventListener('change', schedule);
document.addEventListener('visibilitychange', schedule);
new IntersectionObserver(([entry]) => {
  if (visible !== entry.isIntersecting) {
    visible = entry.isIntersecting;
    schedule();
  }
}).observe(stage);

// Compare the turning point and endpoints in normalized drawing coordinates.
// The demo only displays shortcuts. It never dispatches them to the browser.
function recognize(points) {
  const xs = points.map(p => p.x);
  const ys = points.map(p => p.y);
  const left = Math.min(...xs), right = Math.max(...xs);
  const top = Math.min(...ys), bottom = Math.max(...ys);
  const w = right - left, h = bottom - top;
  const a = points[0], b = points[points.length - 1];
  if (h < 25) return null;
  if (b.y - a.y > .8*h && w < .30*h) return 'enter';
  if (w < 25) return null;
  if (a.x - b.x > .75*w && b.y - a.y > .75*h && w/h > .35 && w/h < 2.5) {
    return 'minimize';
  }
  const corner = points[ys.indexOf(bottom)];
  if (Math.max(a.y, b.y) < top + .4*h && Math.abs(b.x-a.x) > .6*w &&
      corner.x > left + .12*w && corner.x < right - .12*w) return 'v';
  if (Math.abs(b.y - a.y) > .65*h) {
    const turn = x => Math.abs(points[xs.indexOf(x)].y - (top + bottom)/2) < .34*h;
    if (Math.min(a.x,b.x) > right - .4*w && turn(left)) return 'back';
  }
  if (b.x - a.x > .65*w && a.y - b.y > .5*h) return 'up';
  return null;
}
function addPoint(event) {
  const rect = stage.getBoundingClientRect();
  const x = Math.max(0, Math.min(850, (event.clientX - rect.left) * 850 / rect.width));
  const y = Math.max(0, Math.min(608, (event.clientY - rect.top) * 608 / rect.height));
  const last = drawing.points[drawing.points.length - 1];
  if (drawing.points.length >= 4096) return;
  if (last && Math.hypot(last.x - x, last.y - y) < 3) return;
  if (!last) markStart(x, y);
  drawing.points.push({ x, y });
  drawing.path += (last ? 'L' : 'M') + Math.round(x) + ' ' + Math.round(y);
  stroke.setAttribute('d', drawing.path);
  move(x, y);
}
stage.addEventListener('contextmenu', e => e.preventDefault());
stage.addEventListener('pointerdown', e => {
  if (!e.isPrimary || drawing || (e.button !== 0 && e.button !== 2)) return;
  cancelAnimationFrame(frame);
  stage.classList.add('sketch', 'drawing');
  select(-1);
  schedule();
  stage.setPointerCapture(e.pointerId);
  stroke.style.stroke = '#0abab5';
  drawing = { id: e.pointerId, points: [], path: '' };
  reset.hidden = true;
  stroke.style.strokeDasharray = 'none';
  result.style.opacity = 0;
  result.style.transform = 'translateY(5px)';
  addPoint(e);
});
stage.addEventListener('pointermove', e => {
  if (drawing?.id === e.pointerId) addPoint(e);
});
stage.addEventListener('pointerup', e => {
  if (drawing?.id === e.pointerId) addPoint(e);
});
stage.addEventListener('lostpointercapture', e => {
  if (drawing?.id !== e.pointerId) return;
  const points = drawing.points;
  drawing = null;
  stage.classList.remove('drawing');
  if (points.length < 2) play(0);
  else {
    const shape = recognize(points);
    if (shape) sky?.pulse();
    select(buttons.findIndex(b => b.dataset.shape === shape));
    showResult();
    reset.hidden = false;
  }
});
play(0);

const viewer = document.querySelector('#viewer');
const preview = viewer.querySelector('img');
viewer.addEventListener('click', event => {
  if (event.target !== preview) viewer.close();
});

const panels = document.querySelectorAll('.choices details');
for (const panel of panels) {
  panel.querySelector('summary').addEventListener('click', event => {
    event.preventDefault();
    if (panel.open) return;
    for (const other of panels) other.open = other === panel;
    if (panel.getBoundingClientRect().top < 0) panel.scrollIntoView();
  });
  panel.querySelector('a').addEventListener('click', event => {
    if (!viewer.showModal || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    const image = panel.querySelector('img');
    preview.src = image.src;
    preview.alt = image.alt;
    viewer.showModal();
  });
}
