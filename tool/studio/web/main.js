// Interface : relie les commandes au moteur (scene.js) et au catalogue.
import * as THREE from "three";
import { FLOORS, PAINTS, ROOM, SHEENS, VIEWS, WALLS } from "./catalog.js";
import { RoomScene } from "./scene.js";

const $ = (id) => document.getElementById(id);
const canvas = $("view");
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: "high-performance" });
renderer.toneMapping = THREE.AgXToneMapping;
const camera = new THREE.PerspectiveCamera(60, 1, 0.03, 60);
camera.rotation.order = "YXZ";
const room = new RoomScene(renderer);

// ---- État --------------------------------------------------------------
const plain = () => Object.fromEntries(Object.keys(WALLS).map((w) => [w, { hex: PAINTS[0].hex, sheen: 1 }]));
let paint = plain();
const before = plain();
const past = [];
let target = null;
let floor = "oak";
let day = 1;
let lamp = 0;
let cut = null;

// ---- Rendu à la demande, résolution adaptée -----------------------------
let dirty = true;
let glide = null;
let ratio = 1;
let slow = 0;
let lastMove = 0;
const stats = { frames: 0, cpuMs: 0, ratio: 1 };
window.salon = { room, stats, renderer, camera };
const top = () => Math.min(window.devicePixelRatio || 1, 2);

function apply(p) {
  for (const w in WALLS) room.paint(w, p[w].hex, SHEENS[p[w].sheen].rough);
}

function resize() {
  const w = innerWidth;
  const h = innerHeight;
  renderer.setPixelRatio(ratio);
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  dirty = true;
}

function frame(t) {
  requestAnimationFrame(frame);
  if (glide) {
    const k = Math.min(1, (t - glide.t) / glide.ms);
    const e = k * k * (3 - 2 * k);
    camera.position.lerpVectors(glide.from, glide.to, e);
    camera.rotation.y = glide.y0 + (glide.y1 - glide.y0) * e;
    camera.rotation.x = glide.x0 + (glide.x1 - glide.x0) * e;
    lastMove = t;
    dirty = true;
    if (k === 1) glide = null;
  }
  // À l'arrêt, une dernière image à pleine finesse.
  if (!dirty && ratio < top() && t - lastMove > 220) {
    ratio = top();
    slow = 0;
    resize();
  }
  if (!dirty) {
    frame.last = 0;
    return;
  }
  dirty = false;
  const gap = frame.last ? t - frame.last : 16;
  frame.last = t;
  // Deux images lentes de suite pendant un mouvement : on allège.
  slow = gap > 24 && t - lastMove < 100 ? slow + 1 : 0;
  if (slow > 2 && ratio > 0.8) {
    ratio = Math.max(0.8, ratio * 0.8);
    slow = 0;
    resize();
    dirty = false;
  }
  // Champ constant sur le petit côté : un téléphone voit aussi la pièce.
  camera.fov = camera.aspect > 1.2 ? zoom : 2 * THREE.MathUtils.radToDeg(Math.atan(Math.tan(THREE.MathUtils.degToRad(zoom / 2)) * Math.min(1.35, 1.2 / camera.aspect)));
  camera.updateProjectionMatrix();
  room.sky.position.set(camera.position.x, 1.35, camera.position.z - 2);
  const t0 = performance.now();
  if (cut === null) {
    renderer.render(room.scene, camera);
  } else {
    const x = Math.round(innerWidth * cut);
    renderer.setScissorTest(true);
    apply(before);
    renderer.setScissor(0, 0, x, innerHeight);
    renderer.render(room.scene, camera);
    apply(paint);
    renderer.setScissor(x, 0, innerWidth - x, innerHeight);
    renderer.render(room.scene, camera);
    renderer.setScissorTest(false);
  }
  stats.cpuMs = performance.now() - t0;
  stats.frames++;
  stats.ratio = ratio;
  stats.calls = renderer.info.render.calls;
  stats.triangles = renderer.info.render.triangles;
  stats.textures = renderer.info.memory.textures;
  if (!$("stats").hidden && !$("stats").dataset.done) $("stats").textContent = `${(1000 / gap).toFixed(0)} i/s   finesse ${ratio.toFixed(2)}\n${stats.calls} appels   ${(stats.triangles / 1000).toFixed(0)} k triangles`;
}

// ---- Regard, zoom, déplacement ------------------------------------------
let zoom = 60;
const fingers = new Map();
let pinch = 0;
let moved = 0;

canvas.addEventListener("pointerdown", (e) => {
  canvas.setPointerCapture(e.pointerId);
  fingers.set(e.pointerId, [e.clientX, e.clientY]);
  if (fingers.size === 1) moved = 0;
  pinch = 0;
  glide = null;
});
canvas.addEventListener("pointermove", (e) => {
  const p = fingers.get(e.pointerId);
  if (!p) return;
  const dx = e.clientX - p[0];
  const dy = e.clientY - p[1];
  fingers.set(e.pointerId, [e.clientX, e.clientY]);
  moved += Math.hypot(dx, dy);
  if (fingers.size === 2) {
    const [a, b] = [...fingers.values()];
    const d = Math.hypot(a[0] - b[0], a[1] - b[1]);
    if (pinch) zoom = THREE.MathUtils.clamp((zoom * pinch) / d, 22, 78);
    pinch = d;
  } else {
    // La pièce suit le doigt.
    const k = THREE.MathUtils.degToRad(camera.fov) / innerHeight;
    camera.rotation.y += dx * k;
    camera.rotation.x = THREE.MathUtils.clamp(camera.rotation.x + dy * k, -1.2, 1.2);
  }
  lastMove = performance.now();
  dirty = true;
});
const lift = (e) => {
  const one = fingers.size === 1;
  fingers.delete(e.pointerId);
  pinch = 0;
  if (e.type === "pointerup" && one && moved < 8) tap(e);
};
canvas.addEventListener("pointerup", lift);
canvas.addEventListener("pointercancel", lift);
canvas.addEventListener("wheel", (e) => {
  e.preventDefault();
  zoom = THREE.MathUtils.clamp(zoom * Math.exp(e.deltaY * 0.001), 22, 78);
  dirty = true;
}, { passive: false });
canvas.addEventListener("keydown", (e) => {
  const step = { ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [1, 0], ArrowRight: [-1, 0] }[e.key];
  if (!step) return;
  e.preventDefault();
  camera.rotation.y += step[0] * 0.06;
  if (step[1]) {
    const f = new THREE.Vector3(Math.sin(camera.rotation.y), 0, Math.cos(camera.rotation.y));
    camera.position.addScaledVector(f, step[1] * 0.15);
    stay(camera.position);
  }
  lastMove = performance.now();
  dirty = true;
});

// Meubles : on ne traverse ni la table, ni le canapé, ni la bibliothèque.
const SOLID = [[2.65, 3.65, -3.35, -1.95], [4.05, 5.2, -4.0, -1.45], [0, 0.55, -3.3, -1.6]];
function stay(p) {
  p.x = THREE.MathUtils.clamp(p.x, 0.4, ROOM.x[1] - 0.4);
  p.z = THREE.MathUtils.clamp(p.z, ROOM.z[0] + 0.45, -0.35);
  for (const [x0, x1, z0, z1] of SOLID) {
    if (p.x <= x0 || p.x >= x1 || p.z <= z0 || p.z >= z1) continue;
    const out = [[p.x - x0, "x", x0], [x1 - p.x, "x", x1], [p.z - z0, "z", z0], [z1 - p.z, "z", z1]].sort((a, b) => a[0] - b[0]);
    const free = out.find(([, k, v]) => (k === "x" ? v > 0.4 && v < 4.8 : v > -3.95 && v < -0.35));
    p[free[1]] = free[2];
  }
  return p;
}

function tap(e) {
  const at = new THREE.Vector2((e.clientX / innerWidth) * 2 - 1, 1 - (e.clientY / innerHeight) * 2);
  const ray = new THREE.Raycaster();
  ray.setFromCamera(at, camera);
  const hit = ray.intersectObject(room.root, true).find((h) => h.object.material.name !== "vitre");
  if (!hit) return;
  const name = hit.object.material.name;
  if (name.startsWith("peinture.")) {
    aim(name.slice(9));
    tab("t-paint");
  } else if (name === "sol" || name.startsWith("tapis")) {
    go(stay(new THREE.Vector3(hit.point.x, camera.position.y, hit.point.z)), camera.rotation.y, camera.rotation.x);
  }
}

function go(to, y, x) {
  const y0 = camera.rotation.y;
  y = y0 + Math.atan2(Math.sin(y - y0), Math.cos(y - y0));
  const ms = matchMedia("(prefers-reduced-motion: reduce)").matches ? 1 : 700;
  glide = { from: camera.position.clone(), to, y0, y1: y, x0: camera.rotation.x, x1: x, t: performance.now(), ms };
}

function view(v, now) {
  const d = new THREE.Vector3(...v.to).sub(new THREE.Vector3(...v.at));
  const y = Math.atan2(-d.x, -d.z);
  const x = Math.atan2(d.y, Math.hypot(d.x, d.z));
  zoom = 60;
  if (now) {
    camera.position.set(...v.at);
    camera.rotation.set(x, y, 0);
    dirty = true;
  } else go(new THREE.Vector3(...v.at), y, x);
}

// ---- Commandes -----------------------------------------------------------
function press(list, on) {
  for (const b of list) b.setAttribute("aria-pressed", String(on(b)));
}
function tab(id) {
  for (const s of document.querySelectorAll("section")) s.hidden = s.id !== id;
  press(document.querySelectorAll("nav button"), (b) => b.dataset.tab === id);
}
function aim(wall) {
  target = wall;
  $("wall").textContent = wall ? WALLS[wall] : "Tous les murs";
  $("all").hidden = !wall;
  show();
}
function show() {
  const one = paint[target ?? "est"];
  press($("paints").querySelectorAll("button"), (b) => b.dataset.hex.toLowerCase() === one.hex.toLowerCase());
  $("custom").value = one.hex.toLowerCase();
  $("sheen").value = one.sheen;
  $("sheen-name").textContent = SHEENS[one.sheen].name;
  press($("floors").querySelectorAll("button"), (b) => b.dataset.id === floor);
  $("undo").disabled = !past.length;
}
function change(edit) {
  past.push(structuredClone(paint));
  for (const w in WALLS) if (!target || w === target) Object.assign(paint[w], edit);
  apply(paint);
  show();
  dirty = true;
}
let due = 0;
function light(d, l) {
  day = d;
  lamp = l;
  $("sun").value = d * 100;
  $("lamp").value = l * 100;
  $("sun-v").textContent = `${Math.round(d * 100)} %`;
  $("lamp-v").textContent = `${Math.round(l * 100)} %`;
  if (due) return;
  due = requestAnimationFrame(() => {
    due = 0;
    room.light(day, lamp);
    dirty = true;
  });
}

$("views").append(...VIEWS.map((v) => Object.assign(document.createElement("button"), { textContent: v.name, onclick: () => view(v) })));
for (const p of PAINTS) {
  const b = document.createElement("button");
  b.className = "chip";
  b.dataset.hex = p.hex;
  b.innerHTML = `<i style="background:${p.hex}"></i>${p.name}`;
  b.onclick = () => change({ hex: p.hex });
  $("paints").append(b);
}
$("paints").insertAdjacentHTML("beforeend", '<span class="pick"><input id="custom" type="color" title="Autre couleur" aria-label="Autre couleur"></span>');
$("custom").onchange = (e) => change({ hex: e.target.value });
$("sheen").onchange = (e) => change({ sheen: +e.target.value });
$("all").onclick = () => aim(null);
$("undo").onclick = () => {
  paint = past.pop() ?? paint;
  apply(paint);
  show();
  dirty = true;
};
for (const f of FLOORS) {
  const b = document.createElement("button");
  b.className = "chip";
  b.dataset.id = f.id;
  b.innerHTML = `<i style="background:${f.swatch}"></i>${f.name}`;
  b.onclick = async () => {
    floor = f.id;
    show();
    await room.setFloor(f);
    dirty = true;
  };
  $("floors").append(b);
}
for (const b of document.querySelectorAll("nav button")) b.onclick = () => {
  // Retoucher l'onglet ouvert replie le panneau.
  const open = b.getAttribute("aria-pressed") === "true";
  tab(open ? "" : b.dataset.tab);
};
$("sun").oninput = (e) => light(e.target.value / 100, lamp);
$("lamp").oninput = (e) => light(day, e.target.value / 100);
$("day").onclick = () => light(1, 0);
$("dusk").onclick = () => light(0.35, 0.8);
$("night").onclick = () => light(0, 1);

function slide(x) {
  cut = THREE.MathUtils.clamp(x, 0.04, 0.96);
  $("split").style.left = `${cut * 100}%`;
  $("split").setAttribute("aria-valuenow", Math.round(cut * 100));
  dirty = true;
}
$("compare").onclick = () => {
  const on = cut === null;
  $("split").hidden = !on;
  $("compare").setAttribute("aria-pressed", String(on));
  if (on) slide(0.5);
  else {
    cut = null;
    dirty = true;
  }
};
$("split").onpointerdown = (e) => $("split").setPointerCapture(e.pointerId);
$("split").onpointermove = (e) => e.buttons && slide(e.clientX / innerWidth);
$("split").onkeydown = (e) => {
  if (e.key === "ArrowLeft") slide(cut - 0.03);
  if (e.key === "ArrowRight") slide(cut + 0.03);
};
// Fluidité réelle de l'appareil : la pièce tourne seule pendant 5 secondes.
$("meter").onclick = () => {
  const on = $("stats").hidden;
  $("stats").hidden = !on;
  $("meter").setAttribute("aria-pressed", String(on));
  if (!on) return;
  const start = performance.now();
  const from = camera.rotation.y;
  const n = stats.frames;
  let worst = 0;
  let last = start;
  const spin = (t) => {
    const s = Math.min(5, (t - start) / 1000);
    worst = Math.max(worst, t - last);
    last = t;
    camera.rotation.y = from + Math.sin((s / 5) * Math.PI * 2) * 0.6;
    lastMove = t;
    dirty = true;
    if (s < 5 && !$("stats").hidden) return requestAnimationFrame(spin);
    stats.test = { fps: (stats.frames - n) / s, worst };
    $("stats").textContent = `Moyenne sur 5 s : ${stats.test.fps.toFixed(0)} images/s\nPire image : ${worst.toFixed(0)} ms\n${stats.calls} appels   ${(stats.triangles / 1000).toFixed(0)} k triangles`;
    $("stats").dataset.done = "1";
  };
  delete $("stats").dataset.done;
  requestAnimationFrame(spin);
};
addEventListener("resize", resize);

// ---- Départ ----------------------------------------------------------------
THREE.DefaultLoadingManager.onProgress = (_, n, all) => {
  $("bar").max = all;
  $("bar").value = n;
};
try {
  await room.load();
  await room.setFloor(FLOORS[0]);
  apply(paint);
  light(1, 0);
  room.light(1, 0);
  ratio = top();
  resize();
  view(VIEWS[0], true);
  show();
  requestAnimationFrame(frame);
  THREE.DefaultLoadingManager.onProgress = undefined;
  $("wait").remove();
  window.salon.ready = true;
} catch (err) {
  $("step").textContent = "La pièce n'a pas pu s'ouvrir. Rechargez la page; un navigateur avec WebGL 2 est nécessaire.";
  $("bar").remove();
  console.error(err);
}
