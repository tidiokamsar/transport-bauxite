// Outil de dessin sur la carte (D-206 proposee) : sommets [lat, lng] poses
// au clic, deplaces ou retires, avec annulation et retablissement. Etat pur
// (teste par vitest) ; aucune coordonnee n'est completee ni lissee.

export type Sommet = [number, number];

export interface EtatDessin {
  sommets: Sommet[];
  passe: Sommet[][];
  futur: Sommet[][];
}

export type ActionDessin =
  | { type: 'ajouter'; sommet: Sommet }
  | { type: 'deplacer'; index: number; sommet: Sommet }
  | { type: 'retirer'; index: number }
  | { type: 'inserer'; index: number; sommet: Sommet }
  | { type: 'effacer' }
  | { type: 'annuler' }
  | { type: 'retablir' }
  | { type: 'charger'; sommets: Sommet[] };

export const dessinVide = (sommets: Sommet[] = []): EtatDessin => ({ sommets, passe: [], futur: [] });

const avec = (e: EtatDessin, sommets: Sommet[]): EtatDessin => ({ sommets, passe: [...e.passe, e.sommets], futur: [] });

export const reduireDessin = (e: EtatDessin, a: ActionDessin): EtatDessin => {
  switch (a.type) {
    case 'ajouter':
      return avec(e, [...e.sommets, a.sommet]);
    case 'deplacer':
      if (a.index < 0 || a.index >= e.sommets.length) return e;
      return avec(e, e.sommets.map((s, i) => (i === a.index ? a.sommet : s)));
    case 'retirer':
      if (a.index < 0 || a.index >= e.sommets.length) return e;
      return avec(e, e.sommets.filter((_, i) => i !== a.index));
    case 'inserer':
      if (a.index < 0 || a.index > e.sommets.length) return e;
      return avec(e, [...e.sommets.slice(0, a.index), a.sommet, ...e.sommets.slice(a.index)]);
    case 'effacer':
      return e.sommets.length ? avec(e, []) : e;
    case 'annuler':
      if (!e.passe.length) return e;
      return { sommets: e.passe[e.passe.length - 1], passe: e.passe.slice(0, -1), futur: [e.sommets, ...e.futur] };
    case 'retablir':
      if (!e.futur.length) return e;
      return { sommets: e.futur[0], passe: [...e.passe, e.sommets], futur: e.futur.slice(1) };
    case 'charger':
      return dessinVide(a.sommets);
    default:
      return e;
  }
};

/** Texte « latitude, longitude » par ligne (format de saisie du Georeperage). */
export const sommetsVersTexte = (sommets: Sommet[]): string =>
  sommets.map(([lat, lng]) => `${Number(lat.toFixed(7))}, ${Number(lng.toFixed(7))}`).join('\n');

/** Lecture tolerante du texte de saisie (lignes illisibles ignorees pour le dessin, le serveur reste juge). */
export const texteVersSommets = (texte: string): Sommet[] =>
  texte.split(/\r?\n/).map((l) => l.trim()).filter(Boolean)
    .map((l) => l.match(/^(-?\d+(?:\.\d+)?)\s*[,; \t]\s*(-?\d+(?:\.\d+)?)$/))
    .filter((m): m is RegExpMatchArray => !!m)
    .map((m) => [Number(m[1]), Number(m[2])] as Sommet)
    .filter(([lat, lng]) => Math.abs(lat) <= 90 && Math.abs(lng) <= 180);

/** Polygone ferme sans doublon de fermeture pour l'edition (le serveur ferme l'anneau). */
export const sansFermeture = (sommets: Sommet[]): Sommet[] =>
  sommets.length > 1 && sommets[0][0] === sommets[sommets.length - 1][0] && sommets[0][1] === sommets[sommets.length - 1][1]
    ? sommets.slice(0, -1) : sommets;
