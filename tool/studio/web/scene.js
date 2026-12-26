// Moteur : charge la pièce cuite et l'éclaire. Ne connaît pas l'interface.
import * as THREE from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { MeshoptDecoder } from "three/addons/libs/meshopt_decoder.module.js";
import { ROOM } from "./catalog.js";

const DECODE = "vec3 cube( vec3 c ) { return c * c * c; }";

export class RoomScene {
  constructor(renderer, base = "./") {
    this.renderer = renderer;
    this.base = base;
    this.scene = new THREE.Scene();
    this.walls = {};
    this.floors = {};
    // Partagés par tous les matériaux : bouger un gradateur ne recompile rien.
    this.u = {
      lightDay: { value: null },
      lightLamp: { value: null },
      gainDay: { value: new THREE.Color() },
      gainLamp: { value: new THREE.Color() },
      roomMin: { value: new THREE.Vector3(ROOM.x[0], ROOM.y[0], ROOM.z[0]) },
      roomMax: { value: new THREE.Vector3(ROOM.x[1], ROOM.y[1], ROOM.z[1]) },
      eye: { value: new THREE.Vector3(2.1, 1.25, -1.7) },
    };
    this.pmrem = new THREE.PMREMGenerator(renderer);
  }

  async load() {
    const tex = new THREE.TextureLoader().setPath(this.base);
    this.tex = tex;
    const map = (f, flip) =>
      tex.loadAsync(f).then((t) => {
        t.flipY = flip;
        t.generateMipmaps = false;
        t.minFilter = THREE.LinearFilter;
        return t;
      });
    const [info, day, lamp, envDay, envLamp, land, gltf] = await Promise.all([
      fetch(this.base + "light.json").then((r) => r.json()),
      map("lumiere_jour.webp", false),
      map("lumiere_lampe.webp", false),
      map("reflets_jour.webp", true),
      map("reflets_lampe.webp", true),
      map("paysage.webp", true),
      new GLTFLoader().setMeshoptDecoder(MeshoptDecoder).loadAsync(this.base + "salon.glb"),
    ]);
    this.info = info;
    this.u.lightDay.value = day;
    this.u.lightLamp.value = lamp;
    this.meanDay = mean(envDay.image, info.reflets_jour);
    this.meanLamp = mean(envLamp.image, info.reflets_lampe);

    const env = new THREE.WebGLRenderTarget(768, 384, { type: THREE.HalfFloatType, depthBuffer: false });
    env.texture.mapping = THREE.EquirectangularReflectionMapping;
    this.env = env;
    this.mix = new THREE.ShaderMaterial({
      uniforms: { a: { value: envDay }, b: { value: envLamp }, ga: { value: new THREE.Color() }, gb: { value: new THREE.Color() } },
      vertexShader: "varying vec2 vUv; void main() { vUv = uv; gl_Position = vec4( position.xy, 0., 1. ); }",
      fragmentShader: `${DECODE} varying vec2 vUv; uniform sampler2D a, b; uniform vec3 ga, gb;
        void main() { gl_FragColor = vec4( cube( texture2D( a, vUv ).rgb ) * ga + cube( texture2D( b, vUv ).rgb ) * gb, 1. ); }`,
      depthTest: false,
    });
    this.quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), this.mix);
    this.quad.frustumCulled = false;
    this.flat = new THREE.Scene().add(this.quad);
    this.flatCam = new THREE.Camera();

    const sky = new THREE.ShaderMaterial({
      uniforms: { map: { value: land }, gain: { value: new THREE.Color() } },
      side: THREE.BackSide,
      depthWrite: false,
      vertexShader: "varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4( position, 1. ); }",
      fragmentShader: `${DECODE} varying vec2 vUv; uniform sampler2D map; uniform vec3 gain;
        void main() { gl_FragColor = vec4( cube( texture2D( map, vUv ).rgb ) * gain, 1. );
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
        }`,
    });
    this.sky = new THREE.Mesh(new THREE.SphereGeometry(30, 48, 24), sky);
    // Même sens que les panoramas équirectangulaires de three.
    this.sky.scale.z = -1;
    this.sky.position.set(2.6, 1.35, -5.4);
    this.sky.renderOrder = -1;
    this.scene.add(this.sky);

    this.root = gltf.scene;
    this.scene.add(this.root);
    const aniso = Math.min(8, this.renderer.capabilities.getMaxAnisotropy());
    this.aniso = aniso;
    this.root.traverse((o) => {
      if (!o.isMesh) return;
      const old = o.material;
      const name = old.name;
      if (name === "vitre") {
        o.material = new THREE.MeshStandardMaterial({ name, color: 0, roughness: 0.02, transparent: true, opacity: 0.08, depthWrite: false });
        this.patch(o.material, false);
        return;
      }
      const m = new THREE.MeshStandardMaterial({
        name,
        color: old.color,
        map: old.map,
        normalMap: old.normalMap,
        normalScale: old.normalScale,
        roughness: old.roughness,
        roughnessMap: old.roughnessMap,
        metalness: old.metalness,
        side: /rideau|feuille|abat-jour/.test(name) ? THREE.DoubleSide : THREE.FrontSide,
      });
      for (const t of [m.map, m.normalMap, m.roughnessMap]) if (t) t.anisotropy = aniso;
      this.patch(m, true);
      o.material = m;
      if (name.startsWith("peinture.")) this.walls[name.slice(9)] = o;
      if (name === "sol") this.floor = o;
      if (name === "opale") this.globe = m;
      if (name === "abat-jour") this.shades = m;
    });
  }

  /** Lumière cuite double + reflets recalés sur les murs de la pièce. */
  patch(m, baked) {
    m.onBeforeCompile = (s) => {
      Object.assign(s.uniforms, this.u);
      s.vertexShader = s.vertexShader
        .replace("#include <common>", `#include <common>\nvarying vec3 vRoom;\n${baked ? "attribute vec2 uv1; varying vec2 vBake;" : ""}`)
        .replace("#include <project_vertex>", `#include <project_vertex>\nvRoom = ( modelMatrix * vec4( transformed, 1. ) ).xyz;\n${baked ? "vBake = uv1;" : ""}`);
      const box = `reflectVec = transformDirectionByInverseViewMatrix( reflectVec, viewMatrix );
        vec3 hit = ( mix( roomMin, roomMax, step( 0., reflectVec ) ) - vRoom ) / ( reflectVec + 1e-5 * step( abs( reflectVec ), vec3( 1e-5 ) ) );
        float far = min( min( abs( hit.x ), abs( hit.y ) ), abs( hit.z ) );
        reflectVec = normalize( vRoom + reflectVec * far - eye );`;
      const env = THREE.ShaderChunk.envmap_physical_pars_fragment.replace(
        "reflectVec = transformDirectionByInverseViewMatrix( reflectVec, viewMatrix );",
        box,
      );
      const maps = THREE.ShaderChunk.lights_fragment_maps.replace(
        "irradiance += getIBLIrradiance( geometryNormal );",
        baked
          ? "irradiance += PI * ( cube( texture2D( lightDay, vBake ).rgb ) * gainDay + cube( texture2D( lightLamp, vBake ).rgb ) * gainLamp );"
          : "",
      );
      s.fragmentShader = s.fragmentShader
        .replace("#include <common>", `#include <common>\n${DECODE}\nvarying vec3 vRoom;\n${baked ? "varying vec2 vBake;" : ""}
          uniform sampler2D lightDay, lightLamp; uniform vec3 gainDay, gainLamp, roomMin, roomMax, eye;`)
        .replace("#include <envmap_physical_pars_fragment>", env)
        .replace("#include <lights_fragment_maps>", maps);
    };
    m.customProgramCacheKey = () => "salon" + baked;
  }

  /** day et lamp de 0 à 1 : la lumière s'additionne, l'œil s'adapte. */
  light(day, lamp) {
    // Nuit : un clair de lune faible et bleuté reste aux fenêtres.
    const d = new THREE.Color(1, 1, 1).multiplyScalar(day * day);
    d.r += 0.0025; d.g += 0.004; d.b += 0.009;
    const l = lamp * lamp;
    const c = this.meanDay.clone().multiply(d).add(this.meanLamp.clone().multiplyScalar(l));
    const lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
    // Balance des blancs partielle : l'ambiance reste chaude le soir.
    const white = ["r", "g", "b"].map((k) => (lum / Math.max(c[k], 1e-6)) ** 0.62);
    const w = new THREE.Color(...white);
    const i = this.info;
    const D = d.clone().multiply(w);
    const L = new THREE.Color(l, l, l).multiply(w);
    this.u.gainDay.value.copy(D).multiplyScalar(i.carte_jour);
    this.u.gainLamp.value.copy(L).multiplyScalar(i.carte_lampe);
    this.sky.material.uniforms.gain.value.copy(D).multiplyScalar(i.paysage);
    this.mix.uniforms.ga.value.copy(D).multiplyScalar(i.reflets_jour);
    this.mix.uniforms.gb.value.copy(L).multiplyScalar(i.reflets_lampe);
    if (this.globe) this.globe.emissive.set(1, 0.397, 0.095).multiply(w).multiplyScalar(l * 4);
    const adapt = Math.max(lum, this.meanLamp.g * 0.03);
    this.renderer.toneMappingExposure = 0.42 / adapt ** 0.88;

    const r = this.renderer;
    const tone = r.toneMapping;
    r.toneMapping = THREE.NoToneMapping;
    r.setRenderTarget(this.env);
    r.render(this.flat, this.flatCam);
    r.setRenderTarget(null);
    r.toneMapping = tone;
    this.last = this.pmrem.fromEquirectangular(this.env.texture, this.last);
    this.scene.environment = this.last.texture;
  }

  paint(wall, hex, rough) {
    const m = this.walls[wall].material;
    m.color.set(hex);
    m.roughness = rough;
  }

  async setFloor(f) {
    if (!this.floors[f.id]) {
      const load = async (tag) => {
        const t = await this.tex.loadAsync(`${f.id}_${tag}.webp`);
        t.wrapS = t.wrapT = THREE.RepeatWrapping;
        t.flipY = false;
        t.anisotropy = this.aniso;
        if (tag === "color") t.colorSpace = THREE.SRGBColorSpace;
        return t;
      };
      this.floors[f.id] = await Promise.all(["color", "normal", "rough"].map(load));
    }
    const m = this.floor.material;
    [m.map, m.normalMap, m.roughnessMap] = this.floors[f.id];
    m.color.set(0xffffff);
    m.roughness = 1;
    m.needsUpdate = true;
  }
}

/** Couleur moyenne d'un panorama, pondérée par l'angle solide. */
function mean(image, scale) {
  const c = document.createElement("canvas");
  c.width = 64;
  c.height = 32;
  const g = c.getContext("2d", { willReadFrequently: true });
  g.drawImage(image, 0, 0, 64, 32);
  const p = g.getImageData(0, 0, 64, 32).data;
  const out = [0, 0, 0];
  let sum = 0;
  for (let y = 0; y < 32; y++) {
    const w = Math.sin(((y + 0.5) / 32) * Math.PI);
    for (let x = 0; x < 64; x++) {
      for (let k = 0; k < 3; k++) out[k] += w * (p[(y * 64 + x) * 4 + k] / 255) ** 3;
      sum += w;
    }
  }
  return new THREE.Color(...out.map((v) => (v / sum) * scale));
}
