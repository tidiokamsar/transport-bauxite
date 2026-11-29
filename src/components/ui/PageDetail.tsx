import { useEffect, useState, type ReactNode } from 'react';
import { ArrowLeft } from 'lucide-react';
import type { ObjetPiece } from '../../lib/piecesJointes';
import { ListePieces } from './PiecesJointes';
import { Puce, SansDonnees, type TeintePuce } from './Panneau';
import { AvisLimite } from './AvisLimite';
import { effacerAnnonce, lireAnnonce, naviguer, routeListe, useRoute } from './routeur';
import { arianeModule } from './pages';
import { Bandeau, Chargement, MessageErreur } from './Etats';
import { EnTetePage, FilAriane } from './EnTetePage';
import { CELLULE, CONTENEUR_TABLEAU_LIBRE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from './tableau';
import { classesBouton } from './classesBouton';

// Fil d'Ariane deplace dans EnTetePage (refonte visuelle) ; export conserve.
export { FilAriane };

// Page detail standard (D-090, remplace la fiche en fenetre modale) :
// fil d'Ariane, en-tete avec reference, statut et actions autorisees (droits
// et etat calcules par le module), onglets Informations, Relations,
// Historique et Pieces jointes. L'onglet ouvert est dans l'adresse.

export interface ActionPage {
  id: string;
  libelle: string;
  icone?: ReactNode;
  /** Calcule par le module : droit (hasPermission) et etat de l'objet. */
  visible: boolean;
  ton?: 'principal' | 'secondaire' | 'danger';
  /** Route ouverte par l'action (page de formulaire ou d'action). */
  vers: string;
}

export interface OngletPage {
  id: string;
  libelle: string;
  compte?: number | null;
  contenu: ReactNode;
}

const TONS = {
  principal: classesBouton('principal'),
  secondaire: classesBouton('secondaire'),
  danger: classesBouton('danger-contour'),
} as const;

export const PageDetail = ({
  vue, module, reference, titre, statut, resume, actions = [], onglets, chargement, erreur, introuvable,
}: {
  vue: string;
  /** Libelle du module dans le fil d'Ariane. */
  module: string;
  reference: string;
  titre?: ReactNode;
  statut?: { libelle: string; teinte: TeintePuce } | null;
  resume?: ReactNode;
  actions?: ActionPage[];
  onglets: OngletPage[];
  chargement: boolean;
  erreur?: string;
  introuvable?: boolean;
}) => {
  const route = useRoute();
  const [annonce] = useState(lireAnnonce);
  useEffect(() => { effacerAnnonce(); }, []);
  const actif = onglets.find((o) => o.id === route.requete.onglet) ?? onglets[0];
  const choisir = (id: string) => naviguer({ vue, mode: 'detail', id: route.id ?? '', requete: id === onglets[0]?.id ? {} : { onglet: id } }, { remplacer: true });

  const retour = (
    <button type="button" onClick={() => naviguer(routeListe(vue))} className="cible-tactile-sm inline-flex items-center gap-1 rounded-md text-sm font-medium text-texte-2 hover:text-texte">
      <ArrowLeft className="h-4 w-4" /> Retour à la liste
    </button>
  );

  if (chargement || erreur || introuvable) {
    return (
      <div className="space-y-4">
        <FilAriane elements={arianeModule(vue, module, { libelle: reference })} />
        {retour}
        {erreur ? <MessageErreur>{erreur}</MessageErreur>
          : introuvable ? <SansDonnees message="Fiche introuvable" detail="Cet élément n'existe pas ou n'est pas visible avec vos droits (sites autorisés)." />
            : <Chargement />}
      </div>
    );
  }

  const visibles = actions.filter((a) => a.visible);
  return (
    <article aria-label={`Fiche ${reference}`} className="space-y-5">
      <EnTetePage
        ariane={arianeModule(vue, module, { libelle: reference })}
        avant={retour}
        titre={titre ?? reference}
        statut={statut && <Puce teinte={statut.teinte}>{statut.libelle}</Puce>}
        sousTitre={resume}
        actions={visibles.length > 0 && (
          <div role="group" aria-label="Actions" className="flex flex-wrap gap-2">
            {visibles.map((a) => (
              <a key={a.id} href={a.vers} className={TONS[a.ton ?? 'secondaire']}>
                {a.icone}{a.libelle}
              </a>
            ))}
          </div>
        )}
      />
      {annonce && <Bandeau niveau="succes">{annonce}</Bandeau>}

      <div role="tablist" aria-label="Sections de la fiche" className="-mx-4 flex gap-1 overflow-x-auto px-4 sm:mx-0 sm:flex-wrap sm:overflow-visible sm:px-0">
        {onglets.map((o) => (
          <button key={o.id} type="button" role="tab" aria-selected={o.id === actif?.id} aria-controls={`onglet-${o.id}`} id={`tab-${o.id}`}
            onClick={() => choisir(o.id)}
            className={`cible-tactile inline-flex shrink-0 items-center whitespace-nowrap rounded-lg px-3.5 py-2 text-sm font-semibold transition-colors ${o.id === actif?.id ? 'bg-surface text-texte shadow-carte ring-1 ring-bordure' : 'text-texte-3 hover:bg-surface/70 hover:text-texte'}`}>
            {o.libelle}{o.compte != null && <span className="ml-1.5 rounded-full bg-fond px-1.5 text-xs tabular-nums text-texte-2">{o.compte}</span>}
          </button>
        ))}
      </div>
      {actif && <div role="tabpanel" id={`onglet-${actif.id}`} aria-labelledby={`tab-${actif.id}`}>{actif.contenu}</div>}
    </article>
  );
};

/** Liste de definitions de l'onglet Informations ; valeur absente = « Non renseigné ». */
export const Informations = ({ groupes }: { groupes: { titre: string; champs: [string, ReactNode][] }[] }) => (
  <div className="grid gap-4 lg:grid-cols-2">
    {groupes.map((g) => (
      <section key={g.titre} aria-label={g.titre} className="rounded-xl border border-bordure bg-surface shadow-carte">
        <h2 className="border-b border-bordure px-4 py-3 text-sm font-semibold uppercase tracking-wide text-texte-2 sm:px-5">{g.titre}</h2>
        <dl className="grid grid-cols-[minmax(0,2fr)_minmax(0,3fr)] gap-x-3 gap-y-2.5 px-4 py-4 text-sm sm:px-5">
          {g.champs.map(([libelle, valeur]) => (
            <div key={libelle} className="contents">
              <dt className="text-texte-3">{libelle}</dt>
              <dd className="break-words font-medium text-texte">{valeur === null || valeur === undefined || valeur === '' ? <span className="font-normal text-texte-3">Non renseigné</span> : valeur}</dd>
            </div>
          ))}
        </dl>
      </section>
    ))}
  </div>
);

export interface ColonneRelation<T> { libelle: string; valeur: (l: T) => ReactNode }

/** Bloc de l'onglet Relations : lignes liees lues en base, lien vers leur page detail quand elle existe. */
export const Relation = <T,>({ titre, lignes, erreur, colonnes, vide, lien, cle, note, limite }: {
  titre: string;
  /** null = chargement. */
  lignes: T[] | null;
  erreur?: string;
  colonnes: ColonneRelation<T>[];
  vide: string;
  cle: (l: T) => string;
  lien?: (l: T) => string;
  note?: ReactNode;
  /** Limite de la lecture (.limit) : atteinte, elle est annoncee (T2-17, jamais de troncature silencieuse). */
  limite?: number;
}) => (
  <section aria-label={titre} className="rounded-xl border border-bordure bg-surface p-4 shadow-carte sm:p-5">
    <h2 className="mb-3 font-semibold text-texte">{titre}{lignes && lignes.length > 0 && <span className="ml-2 text-sm font-normal text-texte-3">({lignes.length})</span>}</h2>
    {erreur ? <MessageErreur>{erreur}</MessageErreur>
      : lignes === null ? <Chargement className="justify-start" />
        : lignes.length === 0 ? <SansDonnees message={vide} />
          : (
            <div className={CONTENEUR_TABLEAU_LIBRE}>
              <table className={TABLEAU}>
                <thead><tr>{colonnes.map((c) => <th key={c.libelle} className={ENTETE_COLONNE}>{c.libelle}</th>)}</tr></thead>
                <tbody>
                  {lignes.map((l) => (
                    <tr key={cle(l)} className={LIGNE_TABLEAU}>
                      {colonnes.map((c, i) => (
                        <td key={c.libelle} className={CELLULE}>
                          {i === 0 && lien ? <a href={lien(l)} className="font-semibold text-lien hover:underline">{c.valeur(l)}</a> : c.valeur(l)}
                        </td>
                      ))}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
    {limite !== undefined && !erreur && <div className="mt-3"><AvisLimite nombre={lignes?.length} limite={limite} /></div>}
    {note && <p className="mt-3 text-xs text-texte-3">{note}</p>}
  </section>
);

/** Onglet Pieces jointes : composant D-083 quand l'objet est pris en charge, sinon l'ecart est dit. */
export const OngletPieces = ({ objetType, objetId, peutDeposer, libelleObjet }: {
  objetType: ObjetPiece | null;
  objetId: string;
  peutDeposer: boolean;
  libelleObjet: string;
}) => objetType
  ? <ListePieces objetType={objetType} objetId={objetId} peutDeposer={peutDeposer} />
  : (
    <SansDonnees
      message={`Pièces jointes non prises en charge pour ${libelleObjet}`}
      detail="Le stockage des pièces (D-083) couvre notamment les voyages, tickets CBG, relevés, livraisons carburant, fiches, pneus, factures CBG et du loueur, paiements fournisseur et ordres de travail. L'étendre à cet objet demande une évolution serveur (lot suivant)."
    />
  );
