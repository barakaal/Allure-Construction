// Allège brut_salon.glb et prépare les sols : node pack.mjs <cuisson> <textures> <dist>
import fs from "node:fs";
import path from "node:path";
import { NodeIO } from "@gltf-transform/core";
import { ALL_EXTENSIONS } from "@gltf-transform/extensions";
import { dedup, meshopt, prune, textureCompress, weld } from "@gltf-transform/functions";
import { MeshoptEncoder } from "meshoptimizer";
import sharp from "sharp";

const [bake, textures, dist] = process.argv.slice(2);
fs.mkdirSync(dist, { recursive: true });
await MeshoptEncoder.ready;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ "meshopt.encoder": MeshoptEncoder });
const doc = await io.read(path.join(bake, "brut_salon.glb"));

// Le sol, la peinture et la rugosité des tissus viennent de la visionneuse.
for (const m of doc.getRoot().listMaterials()) {
  if (m.getName() === "sol") {
    m.setBaseColorTexture(null).setNormalTexture(null).setMetallicRoughnessTexture(null);
  }
  for (const e of m.listExtensions()) m.setExtension(e.extensionName, null);
}
await doc.transform(
  prune({ keepAttributes: true }),
  dedup({ keepUniqueNames: true }), // quatre murs identiques restent quatre peintures
  weld(),
  textureCompress({ encoder: sharp, targetFormat: "webp", resize: [1024, 1024], quality: 84 }),
  // 16 bits : une carte de lumière de 2048 pixels demande cette finesse.
  meshopt({ encoder: MeshoptEncoder, level: "medium", quantizeTexcoord: 16, quantizePosition: 16 }),
);
await io.write(path.join(dist, "salon.glb"), doc);

for (const floor of ["oak", "walnut", "tile"]) {
  for (const tag of ["color", "normal", "rough"]) {
    await sharp(path.join(textures, `${floor}_${tag}.png`))
      .resize(tag === "color" ? 2048 : 1024)
      .webp({ quality: tag === "normal" ? 88 : 82 })
      .toFile(path.join(dist, `${floor}_${tag}.webp`));
  }
}
for (const f of ["lumiere_jour.webp", "lumiere_lampe.webp", "reflets_jour.webp", "reflets_lampe.webp", "paysage.webp"]) {
  fs.copyFileSync(path.join(bake, f), path.join(dist, f));
}
const light = ["piece", "panoramas"].map((f) => JSON.parse(fs.readFileSync(path.join(bake, `${f}.json`))));
fs.writeFileSync(path.join(dist, "light.json"), JSON.stringify(Object.assign({}, ...light)));
const sizes = fs.readdirSync(dist).map((f) => [f, fs.statSync(path.join(dist, f)).size]);
console.table(Object.fromEntries(sizes.map(([f, s]) => [f, `${(s / 1024).toFixed(0)} ko`])));
console.log("total", (sizes.reduce((t, x) => t + x[1], 0) / 1048576).toFixed(2), "Mo");
