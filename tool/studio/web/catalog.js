// Catalogue : données seulement, aucune dépendance au moteur de rendu.
export const PAINTS = [
  { id: "blanc", name: "Blanc lin", hex: "#EDE8DF" },
  { id: "sauge", name: "Sauge", hex: "#8E9C84" },
  { id: "nuit", name: "Bleu nuit", hex: "#2F4256" },
];

// Rugosité du film sec; plus elle est basse, plus la peinture reflète.
export const SHEENS = [
  { id: "mat", name: "Mat", rough: 0.75 },
  { id: "velours", name: "Velours", rough: 0.55 },
  { id: "satin", name: "Satiné", rough: 0.38 },
  { id: "semi", name: "Semi-brillant", rough: 0.24 },
  { id: "brillant", name: "Brillant", rough: 0.1 },
];

// size : largeur réelle couverte par la texture, en mètres.
export const FLOORS = [
  { id: "oak", name: "Chêne", size: 2.4, swatch: "#B08A5E" },
  { id: "walnut", name: "Noyer", size: 2.4, swatch: "#5C3C28" },
  { id: "tile", name: "Grès 60 × 60", size: 2.4, swatch: "#C4BDB3" },
];

export const WALLS = { nord: "Mur des fenêtres", est: "Mur du canapé", sud: "Mur sud", ouest: "Mur de la bibliothèque" };

// Mètres, repère glTF : x vers l'est, y vers le haut, z vers le sud.
export const ROOM = { x: [0, 5.2], y: [0, 2.5], z: [-4.4, 0] };
export const VIEWS = [
  { id: "salon", name: "Salon", at: [0.62, 1.35, -0.45], to: [3.75, 0.95, -3.35] },
  { id: "biblio", name: "Bibliothèque", at: [4.2, 1.4, -1.0], to: [0.4, 0.95, -2.7] },
  { id: "canape", name: "Canapé", at: [2.9, 1.05, -1.2], to: [4.6, 0.62, -2.9] },
];
