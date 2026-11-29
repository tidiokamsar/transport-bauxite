import { useEffect, useMemo, useRef, useState, type MouseEvent, type ReactNode } from 'react';
import { ArrowDown, ArrowUp, ArrowUpDown, CheckSquare, Columns, Download, Filter, Rows3, RefreshCw, Search, Table, X } from 'lucide-react';
import { exportToCSV } from '../../lib/exports';
import { Panneau, SansDonnees } from './Panneau';
import {
  TAILLES_PAGE, appliquerListe, basculerValeur, clePreferencesListe, ecrirePreferencesListe, etatDepuisRequete, lignesExport,
  lirePreferencesListe, masqueesInitiales, paginer, requeteDepuisEtat, triSuivant, valeursFiltre,
  type ColonneListe, type DensiteListe, type EtatListe, type FiltreListe,
} from './liste';
import {
  LIMITE_SERVEUR, PLAFOND_EXPORT, appliquerEtatServeur, lireParLots, messageLimite, paginationServeur,
  type DefinitionServeur, type RequetePaginable,
} from './listeServeur';
import { memoriserRequeteListe, naviguer, routeDetail, useRoute } from './routeur';
import { MessageErreur, SqueletteTableau } from './Etats';
import { EnTetePage } from './EnTetePage';
import { CELLULE, CONTENEUR_TABLEAU, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU, TABLEAU_COMPACT } from './tableau';
import { useAuthFacultatif } from '../../contexts/AuthContext';
import { classesBouton } from './classesBouton';
import { useCopieLecture, type ContexteCopie } from './horsConnexion';
import { formaterDateCopie } from '../../lib/copiesLecture';

// Liste standard d'un module (D-090, bibliotheque D-077 « DataTable ») :
// recherche, filtres, tri, pagination, choix des colonnes, export CSV, etats
// vide, chargement et erreur ; l'etat est porte par l'adresse (lien
// partageable, retour avec filtres conserves). Un clic sur une ligne ouvre
// sa page detail. Aucune ecriture ici : les actions passent par les pages.
//
// Table de donnees avancee (D-252) : colonnes affichees et densite gardees
// par utilisateur et par ecran ; filtres a plusieurs valeurs (« ou » dans un
// filtre, « et » entre filtres) avec pastilles retirables ; selection gardee
// d'une page a l'autre, export CSV de la selection ; actions groupees du
// module (seulement celles qu'il declare, chacune adossee a une fonction
// serveur).
//
// Deux modes de chargement (T2-17, R-04) :
// - client (prop `lignes`) : le module charge la liste, filtree et paginee
//   dans le navigateur ; si la lecture atteint `limite` (1 000 par defaut,
//   plafond PostgREST), un avertissement est affiche : jamais de troncature
//   silencieuse ;
// - serveur (prop `serveur`) : PageListe lit la page demandee (.range) avec
//   le compte exact, la recherche, les filtres et le tri traduits en requete.

export interface ActionGroupee<T> {
  id: string;
  libelle: string;
  /** Recoit les lignes selectionnees ; l'ecriture reste une fonction serveur. */
  executer: (lignes: T[]) => void;
}

export interface PageListeProps<T> {
  vue: string;
  titre: ReactNode;
  sousTitre?: ReactNode;
  /** Aide contextuelle sous le titre (ui/AideEcran, lot S2). */
  aide?: ReactNode;
  /** Mode client : null = chargement en cours. Ignore en mode serveur. */
  lignes?: T[] | null;
  /** Limite de la lecture du module (mode client) : atteinte, elle est annoncee. */
  limite?: number;
  /** Mode serveur : PageListe lit elle-meme la page demandee. */
  serveur?: SourceServeur<T>;
  erreur?: string;
  colonnes: ColonneListe<T>[];
  filtres?: FiltreListe<T>[];
  /** Recherche propre au module ; a defaut, dans toutes les colonnes. */
  recherche?: (ligne: T, texte: string) => boolean;
  placeholderRecherche?: string;
  cle: (ligne: T) => string;
  /** Nom accessible du lien d'ouverture de la ligne (ex. « Fiche CAM-01 »). */
  libelleOuverture: (ligne: T) => string;
  /** Destination du clic ; par defaut la page detail #/<vue>/<cle>. */
  ouvrir?: (ligne: T) => void;
  /** Boutons de l'en-tete (creation...), deja filtres par les droits. */
  actions?: ReactNode;
  actionsGroupees?: ActionGroupee<T>[];
  /** Bloc affiche entre l'en-tete et la liste (synthese chiffree). */
  synthese?: ReactNode;
  nomExport: string;
  vide: { message: string; detail?: string };
  provenance?: ReactNode;
  onActualiser?: () => void;
  /**
   * Contexte de la liste (date, site choisi...) quand elle en depend (D-210) :
   * la copie de lecture n'est gardee et relue que pour ce contexte, et son
   * libelle est affiche avec elle.
   */
  contexteCopie?: ContexteCopie;
}

export interface SourceServeur<T> {
  /**
   * Requete de base, construite a chaque lecture :
   * supabase.from(...).select(colonnes, { count: 'exact' }) et ses filtres fixes.
   */
  requete: () => RequetePaginable<T>;
  definition: DefinitionServeur<T>;
  /** Changer cette valeur relit la page (ex. apres une ecriture ou un changement de periode). */
  version?: unknown;
  /** Recoit les lignes de la page lue (pour charger des libelles lies, par exemple). */
  surPage?: (lignes: T[], total: number) => void;
}

interface PageServeur<T> { lignes: T[]; total: number }

/**
 * Lecture paginee cote serveur : relit la page a chaque changement d'etat
 * de la liste (recherche differee de 300 ms), ignore les reponses perimees.
 */
const usePageServeur = <T,>(source: SourceServeur<T> | undefined, etat: EtatListe, recharge: number) => {
  const [donnees, setDonnees] = useState<PageServeur<T> | null>(null);
  const [erreur, setErreur] = useState<{ message: string; code?: string } | null>(null);
  const sourceRef = useRef(source);
  sourceRef.current = source;
  const sequence = useRef(0);
  const derniereRecherche = useRef(etat.recherche);
  const cle = JSON.stringify([etat.recherche, etat.filtres, etat.tri, etat.sens, etat.page, etat.taille]);
  const actif = Boolean(source);

  useEffect(() => {
    const s = sourceRef.current;
    if (!s) return undefined;
    const delai = derniereRecherche.current !== etat.recherche ? 300 : 0;
    derniereRecherche.current = etat.recherche;
    const numero = ++sequence.current;
    const minuterie = setTimeout(async () => {
      const { data, error, count } = await appliquerEtatServeur(s.requete(), etat, s.definition);
      if (numero !== sequence.current) return;
      if (error) { setErreur(error); setDonnees(null); return; }
      const lignes = data ?? [];
      const total = typeof count === 'number' ? count : lignes.length;
      setErreur(null);
      setDonnees({ lignes, total });
      sourceRef.current?.surPage?.(lignes, total);
    }, delai);
    return () => clearTimeout(minuterie);
    // etat est relu depuis l'adresse a chaque rendu : la cle porte ses valeurs.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [actif, cle, source?.version, recharge]);

  return { donnees, erreur };
};

const ETROIT = '(max-width: 639px)';
/** Vrai sous 640 px (telephone) : la liste passe en cartes. */
const useEcranEtroit = () => {
  const [etroit, setEtroit] = useState(() => typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia(ETROIT).matches);
  useEffect(() => {
    if (typeof window.matchMedia !== 'function') return;
    const m = window.matchMedia(ETROIT);
    const suivre = () => setEtroit(m.matches);
    m.addEventListener('change', suivre);
    return () => m.removeEventListener('change', suivre);
  }, []);
  return etroit;
};

const BOUTON_OUTIL = classesBouton('secondaire');
const CHAMP_OUTIL = 'cible-tactile rounded-md border border-bordure-forte bg-surface text-sm text-texte shadow-sm focus:border-focus focus:outline-none focus:ring-2 focus:ring-focus/20';
const BOUTON_PAGE = classesBouton('secondaire', 'sm');
const INTERACTIF = 'button, a, input, select, textarea, label, summary';

export const PageListe = <T,>({
  vue, titre, sousTitre, aide, lignes: lignesModule = null, limite = LIMITE_SERVEUR, serveur, erreur: erreurModule, colonnes, filtres: filtresModule = [],
  recherche, placeholderRecherche = 'Rechercher', cle, libelleOuverture, ouvrir, actions, actionsGroupees, synthese, nomExport, vide, provenance, onActualiser,
  contexteCopie,
}: PageListeProps<T>) => {
  // Hors connexion, liste non lue : derniere copie locale datee (T6-05, D-210 : listes de la doc 22 section 8.2).
  const copie = useCopieLecture(vue, serveur ? undefined : lignesModule, contexteCopie);
  const lignesClient = copie ? copie.lignes : lignesModule;
  const route = useRoute();
  const etat = etatDepuisRequete(route.vue === vue && route.mode === 'liste' ? route.requete : {});
  const auth = useAuthFacultatif();
  const clePrefs = clePreferencesListe(auth?.user?.id, vue);
  const [masquees, setMasquees] = useState<Set<string>>(() => masqueesInitiales(colonnes, lirePreferencesListe(clePrefs)));
  const [densite, setDensite] = useState<DensiteListe>(() => lirePreferencesListe(clePrefs).densite ?? 'confortable');
  // Lignes choisies, gardees d'une page a l'autre (cle -> ligne).
  const [selection, setSelection] = useState<Map<string, T>>(new Map());
  const [modeSelection, setModeSelection] = useState(false);
  const [recharge, setRecharge] = useState(0);
  const [exportEnCours, setExportEnCours] = useState(false);
  const [avisExport, setAvisExport] = useState('');
  const etroit = useEcranEtroit();
  const lecture = usePageServeur(serveur, etat, recharge);
  const def = serveur?.definition;

  const memoriser = (m: Set<string>, d: DensiteListe) => ecrirePreferencesListe(clePrefs, { masquees: [...m], densite: d });
  const basculerColonne = (id: string) => {
    const n = new Set(masquees); if (n.has(id)) n.delete(id); else n.add(id);
    setMasquees(n);
    memoriser(n, densite);
  };
  const reinitialiserColonnes = () => {
    const n = new Set(colonnes.filter((c) => c.masquee).map((c) => c.id));
    setMasquees(n);
    memoriser(n, densite);
  };
  const changerDensite = () => {
    const d: DensiteListe = densite === 'compacte' ? 'confortable' : 'compacte';
    setDensite(d);
    memoriser(masquees, d);
  };

  const changer = (modif: Partial<EtatListe>, garderPage = false) => {
    const suivant = { ...etat, ...modif, page: garderPage ? modif.page ?? etat.page : 1 };
    const requete = requeteDepuisEtat(suivant);
    memoriserRequeteListe(vue, requete);
    naviguer({ vue, mode: 'liste', requete }, { remplacer: true });
  };

  // Mode serveur : seuls les filtres et tris traduits en requete sont proposes.
  const filtres = serveur ? filtresModule.filter((f) => def?.filtres?.some((s) => s.id === f.id)) : filtresModule;
  // Plusieurs valeurs : toujours cote client ; cote serveur, seulement sur un filtre d'egalite de colonne.
  const multiple = (f: FiltreListe<T>) => !serveur || Boolean(def?.filtres?.some((s) => s.id === f.id && s.champ && !s.appliquer));
  const filtresMultiples = filtres.filter((f) => multiple(f) && f.options.length > 1);
  const libelleValeur = (f: FiltreListe<T>, v: string) => f.options.find((o) => o.valeur === v)?.libelle ?? v;
  const pastilles = filtres.flatMap((f) => valeursFiltre(etat.filtres[f.id]).map((v) => ({ f, v })));
  const triable = (c: ColonneListe<T>) => c.triable !== false && (!serveur || Boolean(def?.tri?.[c.id]));
  const lignes = serveur ? (lecture.donnees?.lignes ?? null) : lignesClient;
  const erreur = copie ? '' : erreurModule || (serveur && lecture.erreur ? `Lecture impossible : ${lecture.erreur.message}` : '');

  const visibles = colonnes.filter((c) => !masquees.has(c.id));
  const resultatClient = useMemo(
    () => (lignesClient && !serveur ? appliquerListe(lignesClient, etat, { colonnes, filtres, recherche }) : []),
    // etat est recalcule a chaque rendu depuis l'adresse : dependances sur ses valeurs.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [lignesClient, Boolean(serveur), colonnes, filtres, recherche, etat.recherche, JSON.stringify(etat.filtres), etat.tri, etat.sens],
  );
  const resultat = serveur ? (lignes ?? []) : resultatClient;
  const total = serveur ? (lecture.donnees?.total ?? 0) : resultat.length;
  const pagination = serveur && lecture.donnees ? paginationServeur(total, etat.page, etat.taille, resultat.length) : null;
  const page = pagination ? { lignes: resultat, ...pagination } : paginer(resultat, etat.page, etat.taille);
  const selectionnees = [...selection.values()];
  const avecActionsGroupees = Boolean(actionsGroupees && actionsGroupees.length > 0);
  const selectionVisible = avecActionsGroupees || modeSelection;
  const filtresActifs = Boolean(etat.recherche.trim()) || Object.values(etat.filtres).some(Boolean);
  const avisLimite = serveur ? null : messageLimite(lignesClient?.length, limite);

  // Page au-dela de la fin (lignes retirees, lien ancien) : retour a la derniere page existante.
  const retourPage = !serveur ? 0 : lecture.erreur?.code === 'PGRST103' ? 1 : pagination?.horsLimites ? pagination.pages : 0;
  useEffect(() => {
    if (retourPage) changer({ page: retourPage }, true);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [retourPage]);

  const actualiser = () => {
    if (serveur) setRecharge((n) => n + 1);
    onActualiser?.();
  };

  const exporterSelection = () => exportToCSV(lignesExport(selectionnees, visibles), `${nomExport}_selection`);

  const exporter = async () => {
    setAvisExport('');
    if (!serveur || !def) { exportToCSV(lignesExport(resultat, visibles), nomExport); return; }
    setExportEnCours(true);
    const r = await lireParLots(serveur.requete, etat, def);
    setExportEnCours(false);
    if (r.erreur) { setAvisExport(`Export interrompu : ${r.erreur}`); return; }
    if (r.plafonne) setAvisExport(`Export limité aux ${PLAFOND_EXPORT.toLocaleString('fr-FR')} premières lignes : restreignez les filtres pour exporter le reste.`);
    exportToCSV(lignesExport(r.lignes, visibles), nomExport);
  };

  const ouvrirLigne = (l: T) => {
    memoriserRequeteListe(vue, requeteDepuisEtat(etat));
    if (ouvrir) ouvrir(l); else naviguer(routeDetail(vue, cle(l)));
  };
  const clicLigne = (e: MouseEvent<HTMLTableRowElement>, l: T) => {
    if ((e.target as HTMLElement).closest(INTERACTIF)) return;
    ouvrirLigne(l);
  };
  const basculer = (l: T) => setSelection((s) => { const n = new Map(s); const id = cle(l); if (n.has(id)) n.delete(id); else n.set(id, l); return n; });
  const tousCoches = page.lignes.length > 0 && page.lignes.every((l) => selection.has(cle(l)));
  const basculerPage = () => setSelection((s) => {
    const n = new Map(s);
    page.lignes.forEach((l) => { if (tousCoches) n.delete(cle(l)); else n.set(cle(l), l); });
    return n;
  });

  return (
    <div className="space-y-5">
      <EnTetePage
        titre={titre}
        sousTitre={sousTitre}
        aide={aide}
        actions={<>
          <button type="button" onClick={exporter} disabled={!resultat.length || exportEnCours} className={BOUTON_OUTIL}>
            <Table className="h-4 w-4" /> {exportEnCours ? 'Export en cours…' : 'Exporter CSV'}
          </button>
          {(onActualiser || serveur) && <button type="button" onClick={actualiser} className={BOUTON_OUTIL}><RefreshCw className="h-4 w-4" /> Actualiser</button>}
          {actions}
        </>}
      />

      {erreur && <MessageErreur>{erreur}</MessageErreur>}
      {copie && (
        <p role="status" data-testid="copie-lecture" className="rounded-lg bg-attention-doux p-3 text-sm font-medium text-attention-texte">
          Hors connexion, données du {formaterDateCopie(copie.copieLe)} : copie locale de cette liste{copie.libelleContexte ? ` (${copie.libelleContexte})` : ''}, elle n'est pas actualisée. Ce n'est pas un affichage en direct.
        </p>
      )}
      {avisLimite && <p role="status" className="rounded-lg bg-attention-doux p-3 text-sm font-medium text-attention-texte">{avisLimite}</p>}
      {avisExport && <p role="status" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">{avisExport}</p>}
      {synthese}

      <Panneau titre={lignes ? (serveur
        ? `${total.toLocaleString('fr-FR')} résultat${total > 1 ? 's' : ''}`
        : `${resultat.length} résultat${resultat.length > 1 ? 's' : ''}${filtresActifs ? ` sur ${lignes.length}` : ''}`) : undefined}>
        <div className="mb-4 flex flex-wrap items-center gap-2">
          {(!serveur || Boolean(def?.recherche?.length)) && <div className="relative w-full min-w-0 flex-1 sm:w-auto sm:min-w-[220px]">
            <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-texte-3" />
            <input
              type="search" value={etat.recherche} onChange={(e) => changer({ recherche: e.target.value })}
              placeholder={placeholderRecherche} aria-label="Rechercher"
              className={`${CHAMP_OUTIL} w-full py-2 pl-9 pr-3 placeholder:text-texte-3`}
            />
          </div>}
          {filtres.map((f) => {
            const brut = etat.filtres[f.id] ?? '';
            const vals = valeursFiltre(brut);
            return (
              <select key={f.id} value={brut} aria-label={`Filtrer : ${f.libelle}`}
                onChange={(e) => changer({ filtres: { ...etat.filtres, [f.id]: e.target.value } })}
                className={`${CHAMP_OUTIL} w-full px-3 py-2 sm:w-auto`}>
                <option value="">{f.libelle} : tous</option>
                {vals.length > 1 && <option value={brut}>{f.libelle} : {vals.length} valeurs</option>}
                {f.options.map((o) => <option key={o.valeur} value={o.valeur}>{o.libelle}</option>)}
              </select>
            );
          })}
          {filtresMultiples.length > 0 && (
            <details className="relative">
              <summary className={`${BOUTON_OUTIL} cursor-pointer list-none`}><Filter className="h-4 w-4" /> Filtres multiples</summary>
              <div className="absolute right-0 z-20 mt-1 max-h-[60vh] w-72 space-y-3 overflow-auto rounded-lg border border-bordure bg-surface p-3 text-sm shadow-flottant">
                {filtresMultiples.map((f) => (
                  <fieldset key={f.id} className="space-y-1">
                    <legend className="mb-1 text-xs font-semibold uppercase tracking-wide text-texte-2">{f.libelle} (l'un ou l'autre)</legend>
                    {f.options.map((o) => (
                      <label key={o.valeur} className="cible-telephone flex items-center gap-2 text-texte">
                        <input type="checkbox" checked={valeursFiltre(etat.filtres[f.id]).includes(o.valeur)}
                          onChange={() => changer({ filtres: { ...etat.filtres, [f.id]: basculerValeur(etat.filtres[f.id], o.valeur) } })} />
                        {o.libelle}
                      </label>
                    ))}
                  </fieldset>
                ))}
              </div>
            </details>
          )}
          {filtresActifs && <button type="button" onClick={() => changer({ recherche: '', filtres: {} })} className={classesBouton('fantome')}>Effacer les filtres</button>}
          <details className="relative">
            <summary className={`${BOUTON_OUTIL} cursor-pointer list-none`}><Columns className="h-4 w-4" /> Colonnes</summary>
            <fieldset className="absolute right-0 z-20 mt-1 w-56 space-y-1 rounded-lg border border-bordure bg-surface p-3 text-sm shadow-flottant">
              <legend className="sr-only">Colonnes affichées</legend>
              {colonnes.map((c, i) => (
                <label key={c.id} className="cible-telephone flex items-center gap-2 text-texte">
                  <input type="checkbox" checked={!masquees.has(c.id)} disabled={i === 0} onChange={() => basculerColonne(c.id)} />
                  {c.libelle}
                </label>
              ))}
              <button type="button" onClick={reinitialiserColonnes} className={`${classesBouton('lien')} mt-2`}>Colonnes par défaut</button>
              <p className="text-xs text-texte-3">Choix gardé sur ce poste pour votre compte.</p>
            </fieldset>
          </details>
          {!etroit && (
            <button type="button" onClick={changerDensite} aria-pressed={densite === 'compacte'} className={BOUTON_OUTIL}
              title="Densité des lignes (choix gardé sur ce poste)">
              <Rows3 className="h-4 w-4" /> {densite === 'compacte' ? 'Lignes compactes' : 'Lignes confortables'}
            </button>
          )}
          {!avecActionsGroupees && (
            <button type="button" onClick={() => { if (modeSelection) setSelection(new Map()); setModeSelection(!modeSelection); }}
              aria-pressed={modeSelection} className={BOUTON_OUTIL}>
              <CheckSquare className="h-4 w-4" /> Sélectionner
            </button>
          )}
        </div>

        {pastilles.length > 0 && (
          <ul aria-label="Filtres actifs" className="-mt-2 mb-3 flex flex-wrap gap-2">
            {pastilles.map(({ f, v }) => (
              <li key={`${f.id}-${v}`}>
                <button type="button" onClick={() => changer({ filtres: { ...etat.filtres, [f.id]: basculerValeur(etat.filtres[f.id], v) } })}
                  aria-label={`Retirer le filtre ${f.libelle} : ${libelleValeur(f, v)}`}
                  className="cible-telephone inline-flex items-center gap-1 rounded-full border border-bordure-forte bg-surface-2 px-2.5 py-1 text-xs font-medium text-texte-2 hover:bg-action-doux hover:text-texte">
                  {f.libelle} : {libelleValeur(f, v)} <X className="h-3 w-3" aria-hidden="true" />
                </button>
              </li>
            ))}
          </ul>
        )}

        {selectionVisible && selectionnees.length > 0 && (
          <div role="toolbar" aria-label="Actions groupées" className="mb-3 flex flex-wrap items-center gap-2 rounded-lg bg-action-doux p-2 text-sm">
            <span className="font-semibold text-action-doux-texte">{selectionnees.length} sélectionné{selectionnees.length > 1 ? 's' : ''}</span>
            <button type="button" onClick={exporterSelection} className={classesBouton('secondaire', 'sm')}><Download className="h-4 w-4" /> Exporter la sélection (CSV)</button>
            {actionsGroupees?.map((a) => <button key={a.id} type="button" onClick={() => a.executer(selectionnees)} className="rounded-lg border border-action/40 bg-surface px-3 py-1.5 font-semibold text-lien">{a.libelle}</button>)}
            <button type="button" onClick={() => setSelection(new Map())} className="rounded-lg px-3 py-1.5 text-texte-2 hover:bg-surface">Désélectionner</button>
          </div>
        )}

        {lignes === null ? (
          erreur ? <SansDonnees message="Liste indisponible" detail="La lecture a été refusée ou a échoué : voir le message ci-dessus." />
            : <SqueletteTableau colonnes={Math.min(Math.max(visibles.length, 2), 6)} />
        ) : resultat.length === 0 ? (
          <SansDonnees message={filtresActifs ? 'Aucun résultat' : vide.message} detail={filtresActifs ? 'Aucune ligne ne correspond à la recherche ou aux filtres.' : vide.detail} />
        ) : etroit ? (
          // Telephone : une carte par ligne (libelle : valeur), le tableau a partir de 640 px.
          <ul className="space-y-2" aria-label="Lignes">
            {page.lignes.map((l) => {
              const id = cle(l);
              const [premiere, ...autres] = visibles;
              return (
                <li key={id} className="rounded-lg border border-bordure bg-surface p-3 text-sm shadow-carte">
                  <div className="flex items-start gap-2">
                    {selectionVisible && (
                      <label className="cible-telephone -m-2 shrink-0 justify-center"><input type="checkbox" className="h-5 w-5" aria-label={`Sélectionner ${libelleOuverture(l)}`} checked={selection.has(id)} onChange={() => basculer(l)} /></label>
                    )}
                    <button type="button" onClick={() => ouvrirLigne(l)} aria-label={libelleOuverture(l)} className="cible-telephone min-w-0 flex-1 break-words text-left font-semibold text-lien hover:underline">
                      {premiere ? (premiere.rendu ? premiere.rendu(l) : (premiere.valeur(l) ?? '—')) : libelleOuverture(l)}
                    </button>
                  </div>
                  {autres.length > 0 && (
                    <dl className="mt-2 grid grid-cols-[minmax(0,2fr)_minmax(0,3fr)] gap-x-3 gap-y-1 border-t border-bordure pt-2">
                      {autres.map((c) => (
                        <div key={c.id} className="contents">
                          <dt className="text-texte-3">{c.libelle}</dt>
                          <dd className="min-w-0 break-words text-texte">{c.rendu ? c.rendu(l) : (c.valeur(l) ?? '—')}</dd>
                        </div>
                      ))}
                    </dl>
                  )}
                </li>
              );
            })}
          </ul>
        ) : (
          <div className={CONTENEUR_TABLEAU}>
            <table className={`${TABLEAU} ${densite === 'compacte' ? TABLEAU_COMPACT : ''}`}>
              <thead>
                <tr>
                  {selectionVisible && (
                    <th className={`${ENTETE_COLONNE} w-8`}><input type="checkbox" aria-label="Tout sélectionner sur la page" checked={tousCoches} onChange={basculerPage} /></th>
                  )}
                  {visibles.map((c) => {
                    const actif = etat.tri === c.id;
                    return (
                      <th key={c.id} className={`${ENTETE_COLONNE} ${c.alignement === 'droite' ? 'text-right' : ''}`}
                        aria-sort={actif ? (etat.sens === 'asc' ? 'ascending' : 'descending') : undefined}>
                        {!triable(c) ? c.libelle : (
                          <button type="button" onClick={() => changer(triSuivant(etat, c.id))} className="inline-flex items-center gap-1 uppercase tracking-wide hover:text-texte">
                            {c.libelle}
                            {actif ? (etat.sens === 'asc' ? <ArrowUp className="h-3 w-3" /> : <ArrowDown className="h-3 w-3" />) : <ArrowUpDown className="h-3 w-3 opacity-40" />}
                          </button>
                        )}
                      </th>
                    );
                  })}
                </tr>
              </thead>
              <tbody>
                {page.lignes.map((l) => {
                  const id = cle(l);
                  return (
                    <tr key={id} onClick={(e) => clicLigne(e, l)} className={`cursor-pointer ${LIGNE_TABLEAU} ${selection.has(id) ? '!bg-action-doux' : ''}`}>
                      {selectionVisible && (
                        <td className={CELLULE}><input type="checkbox" aria-label={`Sélectionner ${libelleOuverture(l)}`} checked={selection.has(id)} onChange={() => basculer(l)} /></td>
                      )}
                      {visibles.map((c, i) => {
                        const contenu = c.rendu ? c.rendu(l) : (c.valeur(l) ?? '—');
                        return (
                          <td key={c.id} className={`${CELLULE} ${c.alignement === 'droite' ? 'text-right' : ''}`}>
                            {i === 0 ? (
                              <button type="button" onClick={() => ouvrirLigne(l)} aria-label={libelleOuverture(l)} className="text-left font-semibold text-lien hover:underline">
                                {contenu}
                              </button>
                            ) : contenu}
                          </td>
                        );
                      })}
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}

        {lignes && resultat.length > 0 && (
          <nav aria-label="Pagination" className="mt-4 flex flex-wrap items-center justify-between gap-2 text-sm text-texte-2">
            <span className="tabular-nums">{page.debut.toLocaleString('fr-FR')} à {page.fin.toLocaleString('fr-FR')} sur {total.toLocaleString('fr-FR')}</span>
            <div className="flex flex-wrap items-center gap-2">
              <select value={etat.taille} aria-label="Lignes par page" onChange={(e) => changer({ taille: Number(e.target.value) })} className={`${CHAMP_OUTIL} px-2 py-1`}>
                {TAILLES_PAGE.map((t) => <option key={t} value={t}>{t} par page</option>)}
              </select>
              <button type="button" disabled={page.page <= 1} onClick={() => changer({ page: page.page - 1 }, true)} className={BOUTON_PAGE}>Précédente</button>
              <span className="tabular-nums">Page {page.page} / {page.pages}</span>
              <button type="button" disabled={page.page >= page.pages} onClick={() => changer({ page: page.page + 1 }, true)} className={BOUTON_PAGE}>Suivante</button>
            </div>
          </nav>
        )}
        {provenance}
      </Panneau>
    </div>
  );
};
