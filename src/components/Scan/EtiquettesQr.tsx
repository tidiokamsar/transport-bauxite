import { useEffect, useMemo, useState } from 'react';
import { ArrowLeft, Printer } from 'lucide-react';
import { classesBouton } from '../ui/classesBouton';
import { MARGE_QR, cheminSvgQr, matriceQr } from './qr';
import { TexteErreur } from '../ui/Etats';

// Etiquettes QR (D-219) : planche A4 de 24 etiquettes (3 x 8, 62 x 34 mm,
// marges d'impression 12 mm de la feuille commune .zone-impression) ou
// etiquette unitaire. Chaque etiquette porte le QR (adresse de la fiche) et,
// en clair, le code a saisir a la main quand la camera manque.

export interface Etiquette {
  id: string;
  /** Contenu encode dans le QR (adresse de la fiche). */
  contenu: string;
  /** Code lisible imprime en gros (code_sigtb, item_code). */
  code: string;
  /** Lignes de detail (numero de serie, designation, dimension). */
  lignes: string[];
}

export const ETIQUETTES_PAR_PAGE = 24;

const decouper = <T,>(liste: T[], n: number): T[][] => {
  const pages: T[][] = [];
  for (let i = 0; i < liste.length; i += n) pages.push(liste.slice(i, i + n));
  return pages;
};

export const SvgQr = ({ contenu, tailleMm }: { contenu: string; tailleMm: number }) => {
  const rendu = useMemo(() => {
    try {
      const m = matriceQr(contenu);
      return { chemin: cheminSvgQr(m), cote: m.taille + 2 * MARGE_QR, erreur: '' };
    } catch (e) {
      return { chemin: '', cote: 1, erreur: e instanceof Error ? e.message : String(e) };
    }
  }, [contenu]);
  if (rendu.erreur) return <span role="alert" className="text-xs text-red-700">QR impossible : {rendu.erreur}</span>;
  return (
    <svg role="img" aria-label={`QR code ${contenu}`} viewBox={`0 0 ${rendu.cote} ${rendu.cote}`} shapeRendering="crispEdges"
      style={{ width: `${tailleMm}mm`, height: `${tailleMm}mm`, flex: 'none' }}>
      <rect width={rendu.cote} height={rendu.cote} fill="#fff" />
      <path d={rendu.chemin} fill="#000" />
    </svg>
  );
};

const CarteEtiquette = ({ e }: { e: Etiquette }) => (
  <div data-etiquette={e.code} className="flex items-center gap-[2mm] overflow-hidden border border-dashed border-stone-300 bg-white px-[2mm] text-black"
    style={{ width: '62mm', height: '34mm', breakInside: 'avoid' }}>
    <SvgQr contenu={e.contenu} tailleMm={28} />
    <div className="min-w-0 leading-tight">
      <p className="font-mono text-[11pt] font-bold">{e.code}</p>
      {e.lignes.filter(Boolean).slice(0, 3).map((l) => <p key={l} className="truncate text-[7pt]">{l}</p>)}
      <p className="mt-[1mm] text-[6pt] uppercase tracking-wide">SIGTB</p>
    </div>
  </div>
);

interface Props {
  titre: string;
  description: string;
  retour: { vers: string; libelle: string };
  /** Etiquettes possibles (null pendant le chargement). */
  candidats: Etiquette[] | null;
  erreur?: string;
  /** Etiquette unitaire : pas de selection. */
  unitaire?: boolean;
  /** Message quand aucune etiquette n'est possible. */
  vide: string;
}

export const PageEtiquettes = ({ titre, description, retour, candidats, erreur, unitaire, vide }: Props) => {
  const [coches, setCoches] = useState<Set<string> | null>(null);
  useEffect(() => { if (candidats) setCoches(new Set(candidats.map((c) => c.id))); }, [candidats]);
  const choisies = (candidats ?? []).filter((c) => coches?.has(c.id));
  const basculer = (id: string) => setCoches((s) => {
    const n = new Set(s ?? []);
    if (n.has(id)) n.delete(id); else n.add(id);
    return n;
  });

  return (
    <div className="space-y-4">
      <div className="pas-imprime flex flex-wrap items-end justify-between gap-3">
        <div>
          <a href={retour.vers} className={classesBouton('lien')}><ArrowLeft className="h-4 w-4" aria-hidden /> {retour.libelle}</a>
          <h1 className="mt-1 text-2xl font-black text-stone-900">{titre}</h1>
          <p className="text-stone-500">{description}</p>
        </div>
        <button type="button" onClick={() => window.print()} disabled={!choisies.length} className={classesBouton('principal')}>
          <Printer className="h-4 w-4" aria-hidden /> Imprimer {choisies.length > 1 ? `${choisies.length} étiquettes` : 'l’étiquette'}
        </button>
      </div>

      {erreur && <p role="alert" className="pas-imprime rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      {!candidats && !erreur && <p role="status" className="pas-imprime py-8 text-center text-sm text-stone-500">Chargement…</p>}
      {candidats && !candidats.length && <p role="status" className="pas-imprime rounded-lg bg-stone-50 p-4 text-sm text-stone-600">{vide}</p>}

      {candidats && candidats.length > 0 && !unitaire && (
        <fieldset className="pas-imprime rounded-xl border border-stone-200 bg-white p-3">
          <legend className="px-1 text-sm font-semibold text-stone-700">Étiquettes à imprimer ({choisies.length} / {candidats.length})</legend>
          <div className="mb-2 flex flex-wrap gap-2">
            <button type="button" className={classesBouton('secondaire', 'sm')} onClick={() => setCoches(new Set(candidats.map((c) => c.id)))}>Tout cocher</button>
            <button type="button" className={classesBouton('secondaire', 'sm')} onClick={() => setCoches(new Set())}>Tout décocher</button>
          </div>
          <div className="grid max-h-60 gap-1 overflow-y-auto sm:grid-cols-2 lg:grid-cols-3">
            {candidats.map((c) => (
              <label key={c.id} className="flex items-center gap-2 text-sm">
                <input type="checkbox" checked={coches?.has(c.id) ?? false} onChange={() => basculer(c.id)} />
                <span className="font-mono">{c.code}</span>
                <span className="truncate text-stone-500">{c.lignes[0]}</span>
              </label>
            ))}
          </div>
          <p className="mt-2 text-xs text-stone-500">Planche A4 : 24 étiquettes de 62 × 34 mm par page (3 colonnes, 8 lignes), marges de 12 mm.</p>
        </fieldset>
      )}

      {choisies.length > 0 && (
        <section aria-label="Aperçu des étiquettes" className="zone-impression overflow-x-auto">
          {decouper(choisies, ETIQUETTES_PAR_PAGE).map((page, i, toutes) => (
            <div key={page[0].id} className={`grid w-max grid-cols-3 ${i < toutes.length - 1 ? 'saut-page' : ''}`}>
              {page.map((e) => <CarteEtiquette key={e.id} e={e} />)}
            </div>
          ))}
        </section>
      )}
    </div>
  );
};
