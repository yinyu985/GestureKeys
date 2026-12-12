// The distant stars stay fixed in sky.webp. Only the three meteors move.
function createSky(canvas, motion) {
  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  // One reusable halo, instead of applying a blur to each moving point.
  const glow = document.createElement('canvas');
  glow.width = glow.height = 48;
  const brush = glow.getContext('2d');
  const halo = brush.createRadialGradient(24, 24, 0, 24, 24, 24);
  halo.addColorStop(0, '#efffff');
  halo.addColorStop(.10, '#a8ffffbb');
  halo.addColorStop(.32, '#39bcff4d');
  halo.addColorStop(1, '#118cf900');
  brush.fillStyle = halo;
  brush.fillRect(0, 0, 48, 48);

  let w, h, frame, last, time = 0;
  let visible = false, pulseAge = Infinity;
  let bandWidth, bandLeft;
  const narrow = matchMedia('(max-width: 800px)');

  // Same curve as the luminous band in sky.webp, including its mobile crop.
  function heightAt(x) {
    const u = (x - bandLeft) / bandWidth - .394;
    return (.743 - 1.88*u*u - .32*u*u*u) * h;
  }

  function sweep(phase, offset, strength) {
    const length = Math.min(w * .15, 190) * strength;
    const x = (phase % 1) * (w + length + 48) - 24;
    const y = heightAt(x) + offset * h;
    const tail = ctx.createLinearGradient(x - length, 0, x, 0);
    tail.addColorStop(0, '#60f2df00');
    tail.addColorStop(.78, '#60f2df88');
    tail.addColorStop(1, '#eaffff');
    ctx.globalAlpha = strength;
    ctx.fillStyle = tail;
    // Trace both edges along the same arc, tapering to zero at the back.
    ctx.beginPath();
    for (let i = -12; i <= 12; i++) {
      const t = Math.abs(i) / 12;
      const px = x - length * (1 - t);
      ctx.lineTo(px, heightAt(px) + offset * h + Math.sign(i) * t);
    }
    ctx.closePath();
    ctx.fill();
    const size = 36 * strength;
    ctx.drawImage(glow, x-size/2, y-size/2, size, size);
  }

  function draw(now) {
    frame = requestAnimationFrame(draw);
    const elapsed = now - last;
    if (elapsed < 1000/30 - 1) return;
    last = now;
    const dt = Math.min(.065, elapsed / 1000);
    pulseAge += dt;
    const boost = (1 - Math.exp(-pulseAge * 18)) * Math.exp(-pulseAge * 3);
    time += dt * (1 + boost) / 8;
    ctx.clearRect(0, 0, w, h);
    sweep(time + .24, 0, .98);
    sweep(time + .74, -.032, .68);
    sweep(time + .08, .022, .53);
  }

  function update() {
    cancelAnimationFrame(frame);
    if (motion.matches) ctx.clearRect(0, 0, w, h);
    if (!visible || document.hidden || motion.matches) return;
    last = performance.now();
    frame = requestAnimationFrame(draw);
  }
  new ResizeObserver(([{ contentRect }]) => {
    w = contentRect.width;
    h = contentRect.height;
    const dpr = Math.min(devicePixelRatio, 1.5, Math.sqrt(3000000 / (w*h)));
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    bandWidth = narrow.matches ? w * 1.65 : w;
    bandLeft = (w - bandWidth) * .40;
    update();
  }).observe(canvas);
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    update();
  }).observe(canvas);
  document.addEventListener('visibilitychange', update);
  motion.addEventListener('change', update);
  return {
    pulse() { if (!motion.matches) pulseAge = 0; }
  };
}
