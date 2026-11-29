// Moteur OCR dans le navigateur (D-243) : tesseract.js 7.0.0, charge a la
// demande (import dynamique : rien n'est telecharge tant que personne ne lit
// de ticket). Aucun service OCR externe : la photo ne quitte le poste que
// vers le stockage prive SIGTB (piece jointe D-083).
//
// Fichiers :
// - worker et coeurs WebAssembly : servis par le serveur SIGTB sous /ocr/
//   (copies depuis node_modules par scripts/copier-ocr.mjs) ; le service
//   worker les garde en cache apres la premiere lecture (hors ligne ensuite) ;
// - donnees de langue fra et eng (modeles LSTM 4.0.0_best_int) : CDN
//   jsdelivr (autorise), sauf si VITE_OCR_LANGUES_URL designe une copie sur le
//   serveur SIGTB ; tesseract.js les garde dans IndexedDB apres le premier
//   chargement (hors ligne ensuite). Aucune donnee de l'utilisateur n'est
//   envoyee au CDN : seuls les fichiers de langue sont telecharges.
import type { ChampOcr, MotOcr, ReglesGabarit } from './extraction';
import { CHAMPS_OCR } from './extraction';

export const VERSION_MOTEUR = 'tesseract.js 7.0.0';
export const LANGUES_OCR = 'fra+eng';
export const LIBELLE_MOTEUR = `${VERSION_MOTEUR} (${LANGUES_OCR}, LSTM, navigateur)`;

export type ResultatOcr = {
  texte: string;
  confiance: number | null;
  mots: MotOcr[];
  textesZones: Partial<Record<ChampOcr, string>>;
};

type Mot = { text: string; confidence: number };
type Page = { text: string; confidence: number; blocks: { paragraphs: { lines: { words: Mot[] }[] }[] }[] | null };

const motsDe = (p: Page): MotOcr[] =>
  (p.blocks ?? []).flatMap((b) => b.paragraphs.flatMap((pa) => pa.lines.flatMap((l) => l.words)))
    .map((w) => ({ texte: w.text, confiance: Math.round(w.confidence) }));

const dimensions = async (image: Blob): Promise<{ largeur: number; hauteur: number }> => {
  const bitmap = await createImageBitmap(image);
  const d = { largeur: bitmap.width, hauteur: bitmap.height };
  bitmap.close();
  return d;
};

/** Lit une image : texte entier, mots avec confiance, et texte de chaque zone du gabarit. */
export const lireImage = async (
  image: Blob,
  regles: ReglesGabarit,
  progres?: (etape: string, avancement: number) => void,
): Promise<ResultatOcr> => {
  const mod = await import('tesseract.js');
  const T = (mod as unknown as { default?: typeof mod }).default ?? mod;
  const base = new URL('/ocr/', window.location.origin).href;
  const langues = (import.meta.env.VITE_OCR_LANGUES_URL as string | undefined) || undefined;
  const worker = await T.createWorker(LANGUES_OCR, T.OEM.LSTM_ONLY, {
    workerPath: `${base}worker.min.js`,
    corePath: base,
    workerBlobURL: false,
    ...(langues ? { langPath: langues } : {}),
    logger: (m) => progres?.(m.status, m.progress),
  });
  try {
    const r = await worker.recognize(image, {}, { text: true, blocks: true });
    const page = r.data as unknown as Page;
    const textesZones: Partial<Record<ChampOcr, string>> = {};
    const avecZone = CHAMPS_OCR.filter((c) => regles.champs[c]?.zone);
    if (avecZone.length > 0) {
      const { largeur, hauteur } = await dimensions(image);
      for (const c of avecZone) {
        const z = regles.champs[c]!.zone!;
        const rectangle = {
          left: Math.round(z.gauche * largeur), top: Math.round(z.haut * hauteur),
          width: Math.max(1, Math.round(z.largeur * largeur)), height: Math.max(1, Math.round(z.hauteur * hauteur)),
        };
        const rz = await worker.recognize(image, { rectangle }, { text: true });
        textesZones[c] = rz.data.text;
      }
    }
    return {
      texte: page.text ?? '',
      confiance: Number.isFinite(page.confidence) ? Math.round(page.confidence) : null,
      mots: motsDe(page),
      textesZones,
    };
  } finally {
    await worker.terminate();
  }
};
