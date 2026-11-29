import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { ReferentielVide, SansDonnees } from '../ui/Panneau';
import { lire, trouver } from '../ui/lecture';
import { useSaisie } from '../ui/pages';
import { SectionMotif } from '../ui/SectionMotif';
import { erreurMotif } from '../ui/motifModification';
import { ecrireRoute, poserAnnonce, routeDetail } from '../ui/routeur';
import {
  COLONNES_ARTICLE, COLONNES_DEPOT, LIBELLE_SUIVI, MODULE_STOCK, TITRE_SAISIE_STOCK, TYPES_DEPOT, VUE_STOCK,
  entierSaisi, erreursMouvement, estSaisieStock, idRouteStock,
  type ArticleStock, type DepotStock, type SuiviArticle,
} from './stock';
import { RenvoiFiche } from '../Fiches/socle/RenvoiFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { FICHES_STOCK, routeImpressionFicheStock, type TypeFicheStock } from './typesFichesStock';

// Saisies du registre des stocks en pleine page (D-044, D-067, D-090) :
// reservation par sa fonction serveur ; article et depot par
// definir_article_stock et definir_depot (lot T2, D-200 proposee : droit
// stock, site permis pour un depot, motif obligatoire pour modifier un
// article, journal). D-180 : les mouvements et l'inventaire ne se
// saisissent plus ici mais par les fiches du magasin (RenvoiMagasin).

interface Lib { id: string; libelle: string }
const listeOnglet = (onglet: string) => ecrireRoute({ vue: VUE_STOCK, mode: 'liste', requete: { onglet } });

export const FormulaireStock = ({ objet, id, requete }: { objet: string | undefined; id?: string; requete: Record<string, string> }) => {
  if (id) {
    if (objet === 'article') return <FormulaireArticle id={id} />;
    return <SansDonnees message="Modification impossible" detail="Seuls les articles se modifient ; un mouvement se corrige par annulation, une réservation par levée." />;
  }
  if (!estSaisieStock(objet)) return <SansDonnees message="Saisie inconnue" detail={`« ${objet ?? ''} » n'est pas une saisie du registre des stocks.`} />;
  if (objet === 'article') return <FormulaireArticle />;
  if (objet === 'depot') return <FormulaireDepot />;
  if (objet === 'reservation') return <FormulaireReservation requete={requete} />;
  return <RenvoiMagasin type={objet} />;
};

const useDroitStock = () => {
  const { hasPermission } = useAuth();
  return hasPermission('stock', 'create') || hasPermission('stock', 'edit');
};

const FormulaireArticle = ({ id }: { id?: string }) => {
  const peutEcrire = useDroitStock();
  const [article, setArticle] = useState<ArticleStock | null>(null);
  const [erreurChargement, setErreurChargement] = useState('');
  const [motif, setMotif] = useState('');
  const { valeurs: f, poser, modifie, initialiser } = useSaisie({ code: '', nom: '', unite: 'piece', prix: '', seuil: '', suivi: 'aucun' as SuiviArticle, codeBarres: '' });

  useEffect(() => {
    if (!id) return;
    lire<ArticleStock>(supabase.from('stock_items').select(COLONNES_ARTICLE).eq('id', id), 'article').then((r) => {
      const a = trouver(r.lignes, id);
      setArticle(a);
      if (!a) { setErreurChargement(r.erreur || 'Article introuvable ou non visible avec vos droits.'); return; }
      initialiser({ code: a.item_code, nom: a.name, unite: a.unit_of_measure, prix: a.unit_price?.toString() ?? '', seuil: a.minimum_threshold?.toString() ?? '', suivi: a.suivi ?? 'aucun', codeBarres: a.code_barres_fabricant ?? '' });
    });
  }, [id, initialiser]);

  const erreurs = [
    ...(!peutEcrire ? ['Droit d\'écriture sur les stocks requis.'] : []),
    ...(article && article.active === false ? ['Article archivé : il ne se modifie plus.'] : []),
    ...(!f.code.trim() ? ['Code requis.'] : []),
    ...(!f.nom.trim() ? ['Désignation requise.'] : []),
    ...(f.prix.trim() && entierSaisi(f.prix) === null ? ['Prix de référence : entier en GNF.'] : []),
    ...(f.seuil.trim() && entierSaisi(f.seuil) === null ? ['Seuil : entier positif.'] : []),
    ...(f.codeBarres.trim().length > 64 ? ['Code-barres : 64 caractères au plus.'] : []),
    ...erreurMotif(Boolean(id), motif),
  ];

  const soumettre = async (): Promise<{ erreur: string } | { vers: string }> => {
    const valeurs = { item_code: f.code.trim(), name: f.nom.trim(), unit_of_measure: f.unite.trim() || 'piece',
      unit_price: f.prix.trim() ? entierSaisi(f.prix) : null, minimum_threshold: f.seuil.trim() ? entierSaisi(f.seuil) : 0, suivi: f.suivi || 'aucun',
      code_barres_fabricant: f.codeBarres.trim() || null };
    const { data, error } = await supabase.rpc('definir_article_stock', { p_id: id ?? null, p_donnees: valeurs, p_motif: id ? motif.trim() : null });
    if (error) return { erreur: error.message };
    if (id) {
      poserAnnonce('Article modifié.');
      return { vers: routeDetail(VUE_STOCK, idRouteStock('article', id)) };
    }
    poserAnnonce('Article créé. Son stock se constitue par une fiche de réception (FRE) ou d\'inventaire (FINV).');
    const nouveau = typeof data === 'string' ? data : null;
    return { vers: nouveau ? routeDetail(VUE_STOCK, idRouteStock('article', nouveau)) : listeOnglet('articles') };
  };

  return (
    <PageFormulaire
      vue={VUE_STOCK} module={MODULE_STOCK}
      titre={id ? 'Modifier l\'article' : TITRE_SAISIE_STOCK.article}
      reference={article?.item_code} id={id ? idRouteStock('article', id) : undefined}
      description="Le prix de référence n'entre pas dans la valorisation (coût moyen pondéré des entrées). Le suivi par lot ou numéro de série ne change que lorsque l'article n'a plus de stock (contrôle serveur)."
      modifie={modifie} erreurs={erreurs} onSoumettre={soumettre} libelleSoumettre="Enregistrer"
      chargement={Boolean(id) && !article && !erreurChargement} erreurChargement={erreurChargement}
    >
      <SectionFormulaire titre="Article">
        <ChampPage libelle="Code *"><input value={f.code} onChange={(e) => poser('code', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Désignation *"><input value={f.nom} onChange={(e) => poser('nom', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Code-barres du fabricant (facultatif)">
          <input value={f.codeBarres} onChange={(e) => poser('codeBarres', e.target.value)} className={CHAMP_FENETRE} maxLength={64}
            placeholder="EAN ou code imprimé sur l'emballage" aria-describedby="aide-code-barres" />
          <span id="aide-code-barres" className="mt-1 block text-xs text-texte-3">Lu par le scanner du magasin ; un code désigne un seul article. Laisser vide s'il n'est pas imprimé.</span>
        </ChampPage>
        <ChampPage libelle="Unité"><input value={f.unite} onChange={(e) => poser('unite', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Prix unitaire de référence (GNF)"><input inputMode="numeric" value={f.prix} onChange={(e) => poser('prix', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Seuil minimum"><input inputMode="numeric" value={f.seuil} onChange={(e) => poser('seuil', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Suivi">
          <select value={f.suivi} onChange={(e) => poser('suivi', e.target.value as SuiviArticle)} className={CHAMP_FENETRE}>
            {Object.entries(LIBELLE_SUIVI).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
          </select>
        </ChampPage>
      </SectionFormulaire>
      {id && <SectionMotif valeur={motif} onChange={setMotif} />}
    </PageFormulaire>
  );
};

const FormulaireDepot = () => {
  const peutEcrire = useDroitStock();
  const [sites, setSites] = useState<Lib[] | null>(null);
  const [erreurChargement, setErreurChargement] = useState('');
  const { valeurs: f, poser, modifie } = useSaisie({ code: '', nom: '', type: 'main', site: '' });
  useEffect(() => {
    supabase.from('sites').select('id, name').order('name').then(({ data, error }) => {
      if (error) setErreurChargement(`Sites indisponibles : ${error.message}`);
      setSites((data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    });
  }, []);
  const erreurs = [
    ...(!peutEcrire ? ['Droit d\'écriture sur les stocks requis.'] : []),
    ...(!f.code.trim() ? ['Code requis.'] : []),
    ...(!f.nom.trim() ? ['Nom requis.'] : []),
  ];
  const soumettre = async (): Promise<{ erreur: string } | { vers: string }> => {
    const { data, error } = await supabase.rpc('definir_depot', {
      p_id: null, p_donnees: { code: f.code.trim(), name: f.nom.trim(), warehouse_type: f.type || 'main', site_id: f.site || null },
    });
    if (error) return { erreur: error.message };
    poserAnnonce('Dépôt créé.');
    const nouveau = typeof data === 'string' ? data : null;
    return { vers: nouveau ? routeDetail(VUE_STOCK, idRouteStock('depot', nouveau)) : listeOnglet('depots') };
  };
  return (
    <PageFormulaire vue={VUE_STOCK} module={MODULE_STOCK} titre={TITRE_SAISIE_STOCK.depot} modifie={modifie} erreurs={erreurs} onSoumettre={soumettre}
      libelleSoumettre="Créer le dépôt" chargement={sites === null} erreurChargement={erreurChargement}>
      <SectionFormulaire titre="Dépôt">
        <ChampPage libelle="Code *"><input value={f.code} onChange={(e) => poser('code', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Nom *"><input value={f.nom} onChange={(e) => poser('nom', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Type">
          <select value={f.type} onChange={(e) => poser('type', e.target.value)} className={CHAMP_FENETRE}>{Object.entries(TYPES_DEPOT).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select>
        </ChampPage>
        <ChampPage libelle="Site">
          <select value={f.site} onChange={(e) => poser('site', e.target.value)} className={CHAMP_FENETRE}>
            <option value="">Tous sites</option>{(sites ?? []).map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}
          </select>
        </ChampPage>
      </SectionFormulaire>
    </PageFormulaire>
  );
};

// D-180 : entree, sortie, transfert, retour et inventaire se saisissent par
// les fiches du magasin (FRE, FST, FTR, FRS, FINV) ; seule la reservation
// (sans equivalent fiche) reste une saisie directe.
const RENVOIS_MAGASIN: Record<'entry' | 'exit' | 'transfer' | 'return' | 'inventaire', TypeFicheStock> = {
  entry: 'entree_magasin', exit: 'sortie_magasin', transfer: 'transfert_magasin', return: 'retour_stock', inventaire: 'inventaire',
};

const RenvoiMagasin = ({ type }: { type: keyof typeof RENVOIS_MAGASIN }) => {
  const fiche = FICHES_STOCK[RENVOIS_MAGASIN[type]];
  return (
    <RenvoiFiche titre={TITRE_SAISIE_STOCK[type]} saisir={routeSaisieFiche(VUE_STOCK)}
      texte={`${TITRE_SAISIE_STOCK[type]} : se saisit par la fiche de ${fiche.titre.toLowerCase()} (${fiche.code}) : Imprimer, puis Saisir une fiche. Rien n'est inscrit au registre avant la validation par une autre personne.`}
      imprimer={{ libelle: `Imprimer une fiche de ${fiche.titre.toLowerCase()} (${fiche.code})`, vers: routeImpressionFicheStock(RENVOIS_MAGASIN[type]) }}
      retour={{ libelle: 'Stocks magasin', vers: listeOnglet('articles') }} />
  );
};

const FormulaireReservation = ({ requete }: { requete: Record<string, string> }) => {
  const type = 'reservation' as const;
  const peutEcrire = useDroitStock();
  const [articles, setArticles] = useState<ArticleStock[] | null>(null);
  const [depots, setDepots] = useState<DepotStock[] | null>(null);
  const [ordres, setOrdres] = useState<Lib[]>([]);
  const [engins, setEngins] = useState<Lib[]>([]);
  const [erreurChargement, setErreurChargement] = useState('');
  const { valeurs: c, poser, modifie } = useSaisie({
    article: requete.article ?? '', source: '', destination: '', depot: requete.depot ?? '', quantite: requete.quantite ?? '', lots: '',
    quand: '', prix: '', piece: '', note: '', reservation: '', compte: '', code: '', motif: '', ordre: '', engin: '', affectation: '',
  });

  useEffect(() => {
    Promise.all([
      supabase.from('stock_items').select(COLONNES_ARTICLE).order('item_code'),
      supabase.from('warehouses').select(COLONNES_DEPOT).order('code'),
      supabase.from('maintenance_orders').select('id, work_order_number, status').in('status', ['open', 'in_progress']).order('work_order_number'),
      supabase.from('vehicles').select('id, registration').order('registration'),
    ]).then(([a, d, o, v]) => {
      setErreurChargement([a, d, o, v].map((x) => x.error?.message).find(Boolean) ?? '');
      setArticles((a.data ?? []) as ArticleStock[]);
      setDepots((d.data ?? []) as DepotStock[]);
      setOrdres((o.data ?? []).map((x) => ({ id: x.id as string, libelle: (x.work_order_number as string | null) ?? 'OT sans numéro' })));
      setEngins((v.data ?? []).map((x) => ({ id: x.id as string, libelle: x.registration as string })));
    });
  }, []);

  const choisi = (articles ?? []).find((a) => a.id === c.article);
  const suivi: SuiviArticle = choisi?.suivi ?? 'aucun';
  const qte = entierSaisi(c.quantite);
  const actifs = (depots ?? []).filter((d) => d.active !== false);
  const erreurs = [...(!peutEcrire ? ['Droit d\'écriture sur les stocks requis.'] : []), ...erreursMouvement(type, c, suivi)];

  const soumettre = async (): Promise<{ erreur: string } | { vers: string }> => {
    const { data, error } = await supabase.rpc('reserver_stock', {
      p_article: c.article, p_depot: c.depot, p_quantite: qte, p_ordre_maintenance: c.ordre || null,
      p_vehicle_id: c.engin || null, p_affectation: c.affectation.trim() || null, p_note: c.note.trim() || null,
    });
    if (error) return { erreur: error.message };
    poserAnnonce('Réservation enregistrée : la quantité est déduite du stock libre.');
    return { vers: typeof data === 'string' && data ? routeDetail(VUE_STOCK, idRouteStock('reservation', data)) : listeOnglet('reservations') };
  };

  const selectArticle = (
    <ChampPage libelle="Article *">
      <select value={c.article} onChange={(e) => poser('article', e.target.value)} className={CHAMP_FENETRE}>
        <option value="">Choisir</option>{(articles ?? []).filter((a) => a.active !== false).map((a) => <option key={a.id} value={a.id}>{a.item_code} · {a.name}</option>)}
      </select>
    </ChampPage>
  );

  return (
    <PageFormulaire vue={VUE_STOCK} module={MODULE_STOCK} titre={TITRE_SAISIE_STOCK[type]} modifie={modifie} erreurs={erreurs} onSoumettre={soumettre}
      libelleSoumettre="Enregistrer" chargement={articles === null || depots === null} erreurChargement={erreurChargement}
      description="La réservation ne dépasse jamais le stock libre (stock moins réservations) ; elle se consomme par une sortie (fiche de sortie de stock, FST) qui la cite ou se lève avec un motif.">
      {articles?.length === 0 && <ReferentielVide>Aucun article : créez d'abord l'article (onglet Articles).</ReferentielVide>}
      {depots?.length === 0 && <ReferentielVide>Aucun dépôt : créez d'abord le dépôt (onglet Dépôts).</ReferentielVide>}
      <SectionFormulaire titre={TITRE_SAISIE_STOCK[type]}>
        {selectArticle}
        <>
          <ChampPage libelle="Dépôt *">
            <select value={c.depot} onChange={(e) => poser('depot', e.target.value)} className={CHAMP_FENETRE}>
              <option value="">Choisir</option>{actifs.map((d) => <option key={d.id} value={d.id}>{d.code} · {d.name}</option>)}
            </select>
          </ChampPage>
          <ChampPage libelle="Quantité *"><input inputMode="numeric" value={c.quantite} onChange={(e) => poser('quantite', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
          <ChampPage libelle="Ordre de travail">
            <select value={c.ordre} onChange={(e) => poser('ordre', e.target.value)} className={CHAMP_FENETRE}><option value="">Aucun</option>{ordres.map((o) => <option key={o.id} value={o.id}>{o.libelle}</option>)}</select>
          </ChampPage>
          <ChampPage libelle="Engin">
            <select value={c.engin} onChange={(e) => poser('engin', e.target.value)} className={CHAMP_FENETRE}><option value="">Aucun</option>{engins.map((x) => <option key={x.id} value={x.id}>{x.libelle}</option>)}</select>
          </ChampPage>
          <ChampPage libelle="Affectation (chantier, équipe)"><input value={c.affectation} onChange={(e) => poser('affectation', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
          <ChampPage libelle="Note" className="sm:col-span-2"><input value={c.note} onChange={(e) => poser('note', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        </>
      </SectionFormulaire>
    </PageFormulaire>
  );
};
