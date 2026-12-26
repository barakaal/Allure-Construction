// Essai de la visionneuse : node check.mjs <dist> <captures> [largeur hauteur]
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { chromium } from "playwright-core";

const [dist, out, w = 1280, h = 800] = process.argv.slice(2);
fs.mkdirSync(out, { recursive: true });
const TYPE = { ".html": "text/html", ".js": "text/javascript", ".json": "application/json", ".webp": "image/webp", ".glb": "model/gltf-binary" };
const server = http.createServer((q, r) => {
  const f = path.join(dist, path.basename(q.url === "/" ? "index.html" : q.url));
  if (!fs.existsSync(f)) return r.writeHead(404).end();
  r.writeHead(200, { "content-type": TYPE[path.extname(f)] ?? "application/octet-stream" }).end(fs.readFileSync(f));
}).listen(0, "127.0.0.1");
await new Promise((ok) => server.once("listening", ok));

const browser = await chromium.launch({ executablePath: process.env.CHROMIUM || "/opt/pw-browsers/chromium", args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const page = await browser.newPage({ viewport: { width: +w, height: +h } });
const errors = [];
page.on("console", (m) => m.type() === "error" && !/favicon/.test(m.location().url) && errors.push(m.text()));
page.on("pageerror", (e) => errors.push(String(e)));
const checks = [];
const ok = (name, pass, more = "") => {
  checks.push(pass);
  console.log(pass ? "OK  " : "RATÉ", name, more);
};
const settle = () => page.waitForTimeout(900);
const shot = async (n) => {
  await settle();
  await page.screenshot({ path: path.join(out, `${n}_${w}.jpg`), quality: 82, type: "jpeg" });
};
const wall = (id) => page.evaluate((k) => window.salon.room.walls[k].material.color.getHexString(), id);

const t = Date.now();
await page.goto(`http://127.0.0.1:${server.address().port}/`);
await page.waitForFunction(() => window.salon?.ready || document.getElementById("bar") === null, null, { timeout: 45000 }).catch(() => {});
ok("la pièce s'ouvre", await page.evaluate(() => !!window.salon?.ready), `${Date.now() - t} ms`);
if (!checks[0]) {
  console.log(errors.join("\n").slice(0, 3000));
  process.exit(1);
}
await shot("jour");
await page.getByRole("button", { name: "Sauge" }).click();
ok("peinture sur les quatre murs", (await wall("est")) === "8e9c84" && (await wall("ouest")) === "8e9c84");
await shot("sauge");
await page.click("#undo");
ok("annuler", (await wall("est")) === "ede8df");
await page.mouse.click(w * 0.78, h * 0.4);
const label = await page.textContent("#wall");
ok("toucher un mur le choisit", label !== "Tous les murs", label);
await page.getByRole("button", { name: "Bleu nuit" }).click();
const walls = await Promise.all(["nord", "est", "sud", "ouest"].map(wall));
ok("un seul mur repeint", walls.filter((c) => c === "2f4256").length === 1, walls.join(" "));
await page.locator("#sheen").fill("3");
ok("fini semi-brillant", await page.evaluate(() => Object.values(window.salon.room.walls).some((m) => m.material.roughness === 0.24)));
await page.click("#compare");
await shot("avant_apres");
ok("avant / après affiché", await page.isVisible("#split"));
await page.click("#compare");
for (const [name, id] of [["Noyer", "walnut"], ["Grès", "tile"]]) {
  if (!(await page.isVisible("#t-floor"))) await page.click("[data-tab=t-floor]");
  await page.getByRole("button", { name }).click();
  await shot("sol_" + id);
}
ok("trois sols", (await page.evaluate(() => Object.keys(window.salon.room.floors).length)) === 3);
await page.click("[data-tab=t-light]");
await page.click("#night");
await shot("nuit");
await page.click("#dusk");
await shot("fin_du_jour");
await page.click("#day");
const y0 = await page.evaluate(() => window.salon.camera.rotation.y);
await page.mouse.move(w / 2, h * 0.3);
await page.mouse.down();
await page.mouse.move(w / 2 + 120, h * 0.3, { steps: 4 });
await page.mouse.up();
const y1 = await page.evaluate(() => window.salon.camera.rotation.y);
ok("la pièce suit le doigt", y1 > y0, `${(y1 - y0).toFixed(3)} rad`);
await page.getByRole("button", { name: "Bibliothèque" }).click();
await page.waitForTimeout(900);
await shot("biblio");
await page.getByRole("button", { name: "Canapé" }).click();
await page.waitForTimeout(900);
await shot("canape");
const s = await page.evaluate(() => ({ ...window.salon.stats, webgl: window.salon.renderer.getContext().getParameter(0x1f01) }));
ok("rendu à la demande", await page.evaluate(async () => {
  const n = window.salon.stats.frames;
  await new Promise((r) => setTimeout(r, 1500));
  return window.salon.stats.frames - n <= 1;
}));
ok("pas de défilement de côté", await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
ok("aucune erreur", errors.length === 0, errors.slice(0, 3).join(" | "));
console.log(JSON.stringify(s));
await browser.close();
server.close();
process.exit(checks.every(Boolean) ? 0 : 1);
