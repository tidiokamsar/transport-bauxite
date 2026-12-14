import { useCallback, useEffect, useMemo, useState } from 'react';
import { AlertTriangle, ClipboardCheck, Download, Layers, Plus, Printer, ScanLine, Warehouse } from 'lucide-react';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { exportToCSV } from '../../lib/exports';
import { formatNombre } from '../Dashboard/indicateurs';
import { PageListe } from '../ui/PageListe';
import { AvisLimite } from '../ui/AvisLimite';
import { Relation } from '../ui/PageDetail';
import { Provenance, Puce } from '../ui/Panneau';
import { adresseCanonique, routeDetail, routeNouveau, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { ParcoursCarburant } from './ParcoursCarburant';
import { LIBELLE_STATUT_DECISION, VUE_STOCKS, idRoute, lireIdRoute } from './carburant';
import { alerteStockage, LIBELLE_MOUVEMENT, LIBELLE_TYPE_STOCKAGE, type Stock } from './stocks';
import { ActionStockage, FicheStockage, FormulaireStockage } from './PagesStockage';
import { ActionInventaire, ActionMouvement, FicheInventaire, FicheMouvement } from './PagesMouvement';
import { COLONNES_INVENTAIRE, COLONNES_MOUVEMENT, litres, type Inventaire, type Mouvement } from './registre';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { MentionFiche, RenvoiFiche } from '../Fiches/socle/RenvoiFiche';
import { ImpressionFicheCuve } from './ImpressionFicheCuve';
import { FICHES_CUVE, TEXTE_FICHES_CUVE, routeImpressionFicheCuve, routeSaisieFicheCuve, type CodeFicheCuve } from './fichesCuve';
import { AideEcran } from '../ui/AideEcran';

// Registre des mouvements de carburant (D-041) au standard des pages
// (D-090) : le stock est la somme des mouvements valides. Toute saisie
// (reception, transfert, inventaire, distribution par fiche ou plein)
// attend la decision d'une autre personne ; une erreur se corrige par
// annulation (contre-mouvement), jamais par modification ou suppression.
// Une vue, trois objets : stockage (identifiant brut), mouvement et
// inventaire (identifiants prefixes, voir carburant.ts). D-173 : fiches de
// cuve FCL (reception CBG), FJC (inventaire) et FTC (transfert) imprimees et
// saisies ici ; elles n'entrent au registre qu'a leur validation. D-180 :
// plus de reception, transfert ni inventaire en saisie directe ; la
// validation de la fiche vaut decision du registre quand la cuve est ouverte.

/** Anciennes adresses des saisies directes (#/carburant-stocks/nouveau?objet=...). */
const RENVOIS: Record<string, { code: CodeFicheCuve; titre: string }> = {
  reception: { code: 'FCL', titre: 'Réception CBG en cuve' },
  transfert: { code: 'FTC', titre: 'Transfert entre cuves' },
  inventaire: { code: 'FJC', titre: 'Inventaire de cuve' },
};

export const StocksCarburantView = () => {
  const route = useRoute();
  if (route.vue === VUE_STOCKS && route.mode === 'action' && route.id === 'fiche' && route.action === 'saisir') {
    return <SaisieFiche vue={VUE_STOCKS} numeroInitial={route.requete.numero ?? ''} />;
  }
  if (route.vue === VUE_STOCKS && route.mode === 'action' && route.id === 'fiche' && route.action === 'imprimer') {
    const code = (route.requete.type ?? '') in FICHES_CUVE ? route.requete.type as CodeFicheCuve : 'FCL';
    return <ImpressionFicheCuve key={code} code={code} cuveInitiale={route.requete.cuve ?? ''} />;
  }
  if (route.vue !== VUE_STOCKS || route.mode === 'liste') return <ListeStockages />;
  if (route.mode === 'nouveau') {
    const renvoi = RENVOIS[route.requete.objet ?? ''];
    if (renvoi) {
      return (
        <RenvoiFiche titre={renvoi.titre} texte={TEXTE_FICHES_CUVE}
          imprimer={{ libelle: FICHES_CUVE[renvoi.code].titre, vers: routeImpressionFicheCuve(renvoi.code, route.requete.stockage) }}
          saisir={routeSaisieFicheCuve()} retour={{ libelle: 'Réceptions, cuves et inventaires', vers: adresseCanonique(`#/${VUE_STOCKS}`) }} />
      );
    }
    return <FormulaireStockage />;
  }
  const { objet, id } = lireIdRoute(route.id ?? '', ['mouvement', 'inventaire']);
  if (objet === 'mouvement') return route.mode === 'action' && route.action ? <ActionMouvement id={id} action={route.action} /> : <FicheMouvement id={id} />;
  if (objet === 'inventaire') return route.mode === 'action' && route.action ? <ActionInventaire id={id} action={route.action} /> : <FicheInventaire id={id} />;
  if (route.mode === 'modifier') return <FormulaireStockage id={id} />;
  if (route.mode === 'action' && route.action) return <ActionStockage id={id} action={route.action} />;
  return <FicheStockage id={id} />;
};

/** Etat du CMUP d'une cuve (cmup_carburant_cuves, D-237, D-238). */
interface CmupCuve {
  stockage_id: string; cmup: number | null; devise: string | null; motif: string | null;
  hypothese_stock_initial: boolean; litres_hypothese: number; hypothese: string | null;
}

interface AValider { cle: string; vers: string; libelle: string; stockage: string; quantite: string; date: string; detail: string }

const BOUTON = 'flex items-center gap-2 rounded-xl border border-bordure-forte bg-surface px-3 py-2 text-sm font-semibold text-texte-2 shadow-sm';

const ListeStockages = () => {
  const { hasPermission } = useAuth();
  const { sites } = useSite();
  const peutEcrire = hasPermission('fuel', 'create') || hasPermission('fuel', 'edit');
  const [stocks, setStocks] = useState<Stock[] | null>(null);
  const [mouvements, setMouvements] = useState<Mouvement[] | null>(null);
  const [inventaires, setInventaires] = useState<Inventaire[] | null>(null);
  const [cmup, setCmup] = useState<Map<string, CmupCuve> | null>(null);
  const [erreur, setErreur] = useState('');
  const [erreurRegistre, setErreurRegistre] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const [s, m, i, c] = await Promise.all([
      supabase.from('v_stocks_carburant').select('*').order('code'),
      supabase.from('mouvements_carburant').select(COLONNES_MOUVEMENT).order('numero', { ascending: false }).limit(300),
      supabase.from('inventaires_carburant').select(COLONNES_INVENTAIRE).order('date_mesure', { ascending: false }).limit(100),
      supabase.rpc('cmup_carburant_cuves'),
    ]);
    setCmup(c.error ? null : new Map(((c.data ?? []) as CmupCuve[]).map((x) => [x.stockage_id, x])));
    setErreur(s.error ? `Stockages indisponibles : ${s.error.message}` : '');
    setStocks(s.error ? null : ((s.data ?? []) as Stock[]));
    setErreurRegistre(m.error ? `Registre indisponible : ${m.error.message}` : i.error ? `Inventaires indisponibles : ${i.error.message}` : '');
    setMouvements(m.error ? null : ((m.data ?? []) as Mouvement[]));
    setInventaires(i.error ? null : ((i.data ?? []) as Inventaire[]));
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const nomSite = useMemo(() => new Map(sites.map((s) => [s.id, s.name])), [sites]);
  const code = useMemo(() => new Map((stocks ?? []).map((s) => [s.id, s.code])), [stocks]);

  const aValider: AValider[] | null = mouvements && inventaires ? [
    ...inventaires.filter((i) => i.statut === 'a_valider').map((i) => ({
      cle: `i-${i.id}`, vers: routeDetail(VUE_STOCKS, idRoute('inventaire', i.id)), libelle: 'Inventaire', stockage: code.get(i.stockage_id) ?? '—',
      quantite: `mesuré ${litres(i.volume_mesure)} · écart ${litres(i.ecart)}`, date: i.date_mesure,
      detail: i.solde_theorique === null ? 'Ouverture (sans solde théorique)' : `théorique ${litres(i.solde_theorique)}`,
    })),
    ...mouvements.filter((m, idx, t) => m.statut === 'a_valider' && (!m.transfert_id || t.findIndex((x) => x.transfert_id === m.transfert_id && x.statut === 'a_valider') === idx)).map((m) => ({
      cle: `m-${m.id}`, vers: routeDetail(VUE_STOCKS, idRoute('mouvement', m.id)), libelle: `n° ${m.numero} · ${LIBELLE_MOUVEMENT[m.type]}${m.transfert_id ? ' (sortie et entrée)' : ''}`,
      stockage: code.get(m.stockage_id) ?? '—', quantite: `${formatNombre(Number(m.variation), 0)} L`, date: m.date_mouvement,
      detail: [m.reference_piece, m.note].filter(Boolean).join(' · '),
    })),
  ] : null;

  const colonnes = useMemo<ColonneListe<Stock>[]>(() => [
    { id: 'code', libelle: 'Code', valeur: (s) => s.code, rendu: (s) => <><span className="font-mono font-semibold">{s.code}</span> <span className="text-texte-3">{s.libelle}</span></> },
    { id: 'libelle', libelle: 'Libellé', valeur: (s) => s.libelle, masquee: true },
    { id: 'type', libelle: 'Type', valeur: (s) => LIBELLE_TYPE_STOCKAGE[s.type] },
    { id: 'site', libelle: 'Site', valeur: (s) => nomSite.get(s.site_id) ?? null },
    { id: 'solde', libelle: 'Stock validé', valeur: (s) => s.solde_litres, alignement: 'droite',
      rendu: (s) => (s.solde_litres === null ? <span className="text-texte-3">sans données</span> : <b>{litres(s.solde_litres)}</b>) },
    { id: 'attente', libelle: 'En attente', valeur: (s) => Number(s.en_attente_litres), alignement: 'droite',
      rendu: (s) => (s.mouvements_en_attente ? `${formatNombre(Number(s.en_attente_litres), 0)} L (${s.mouvements_en_attente})` : '—') },
    { id: 'capacite', libelle: 'Capacité', valeur: (s) => Number(s.capacite_litres), rendu: (s) => litres(s.capacite_litres), alignement: 'droite' },
    { id: 'cmup', libelle: 'Prix moyen du carburant (TTC / L)', valeur: (s) => cmup?.get(s.id)?.cmup ?? null, alignement: 'droite',
      rendu: (s) => {
        const c = cmup?.get(s.id);
        if (!c) return <span className="text-texte-3">sans données</span>;
        if (c.cmup === null) return <span className="text-texte-3" title={c.motif ?? undefined}>inconnu</span>;
        return <>{formatNombre(Number(c.cmup), 2)} {c.devise}{c.hypothese_stock_initial && (
          <span className="block" title={c.hypothese ?? undefined}><Puce teinte="orange">Stock initial valorisé par hypothèse (1re livraison) : {formatNombre(Number(c.litres_hypothese), 0)} L</Puce></span>)}</>;
      } },
    { id: 'inventaire', libelle: 'Dernier inventaire', valeur: (s) => s.dernier_inventaire,
      rendu: (s) => (s.dernier_inventaire ? `${new Date(s.dernier_inventaire).toLocaleDateString('fr-FR')} (écart ${litres(s.dernier_ecart_inventaire)})` : '—') },
    { id: 'alerte', libelle: 'Alerte', valeur: (s) => alerteStockage(s)?.texte ?? null,
      rendu: (s) => { const a = alerteStockage(s); return a && <Puce teinte={a.teinte}>{a.texte}</Puce>; } },
  ], [nomSite, cmup]);
  const filtres = useMemo<FiltreListe<Stock>[]>(() => [
    { id: 'type', libelle: 'Type', options: Object.entries(LIBELLE_TYPE_STOCKAGE).map(([valeur, libelle]) => ({ valeur, libelle })), correspond: (s, v) => s.type === v },
    { id: 'actif', libelle: 'État', options: [{ valeur: 'oui', libelle: 'Actifs' }, { valeur: 'non', libelle: 'Inactifs' }], correspond: (s, v) => s.actif === (v === 'oui') },
  ], []);

  const exporterRegistre = () => exportToCSV((mouvements ?? []).map((m) => ({
    numero: m.numero, date: m.date_mouvement, stockage: code.get(m.stockage_id) ?? '', type: LIBELLE_MOUVEMENT[m.type],
    variation_litres: m.variation, piece: m.reference_piece ?? '', statut: m.statut, note: m.note ?? '', motif_decision: m.motif_decision ?? '',
  })), 'registre-carburant');

  const syntheseStock = useMemo(() => {
    const actifs = (stocks ?? []).filter((x) => x.actif);
    const comptes = actifs.filter((x) => x.solde_litres !== null);
    return {
      actifs: actifs.length,
      sansInventaire: actifs.length - comptes.length,
      total: comptes.length ? comptes.reduce((t, x) => t + Number(x.solde_litres), 0) : null,
      capacite: actifs.reduce((t, x) => t + Number(x.capacite_litres), 0),
      alertes: actifs.filter((x) => { const a = alerteStockage(x); return a !== null && a.teinte !== 'gris'; }).length,
      attente: actifs.reduce((t, x) => t + Number(x.mouvements_en_attente ?? 0), 0),
      attenteLitres: actifs.reduce((t, x) => t + Number(x.en_attente_litres ?? 0), 0),
    };
  }, [stocks]);
  // Provenance (CDC 8) en infobulle et pour les lecteurs d'ecran : la tuile garde la ligne de la maquette (D-286).
  const piedStock = (texte: string, source: string) => {
    const prov = `${source}${heure ? ` · lu à ${heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : ''}`;
    return <span title={prov}>{texte}<span className="sr-only"> · Source : {prov}</span></span>;
  };

  return (
    <div className="space-y-5">
      <PageListe
        synthese={<div className="space-y-4"><ParcoursCarburant vue={VUE_STOCKS} />
          <section className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4" aria-label="Synthèse des stockages">
            <TuileIndicateur libelle="Stock en cuve" teinte="ambre" icone={<Layers className="h-5 w-5" />}
              valeur={stocks === null ? (erreur ? null : undefined) : syntheseStock.total === null ? null : `${formatNombre(syntheseStock.total)} L`}
              detail={piedStock(syntheseStock.sansInventaire > 0 ? `${syntheseStock.sansInventaire} stockage(s) sans inventaire d'ouverture, hors total` : 'Somme des mouvements validés', 'v_stocks_carburant')} />
            <TuileIndicateur libelle="Stockages actifs" teinte="bleu" icone={<Warehouse className="h-5 w-5" />}
              valeur={stocks === null ? (erreur ? null : undefined) : String(syntheseStock.actifs)}
              detail={piedStock(syntheseStock.capacite > 0 ? `Capacité ${formatNombre(syntheseStock.capacite)} L` : 'Cuves fixes et citernes mobiles', 'stockages déclarés')} />
            <TuileIndicateur libelle="Stockages en alerte" teinte="rouge" icone={<AlertTriangle className="h-5 w-5" />}
              valeur={stocks === null ? (erreur ? null : undefined) : String(syntheseStock.alertes)}
              detail={piedStock('Sous le seuil, solde négatif ou au-delà de la capacité', 'seuils saisis')} />
            <TuileIndicateur libelle="Mouvements à valider" teinte="violet" icone={<ClipboardCheck className="h-5 w-5" />}
              valeur={stocks === null ? (erreur ? null : undefined) : String(syntheseStock.attente)}
              detail={piedStock(syntheseStock.attenteLitres !== 0 ? `${formatNombre(syntheseStock.attenteLitres)} L en attente, hors stock` : 'Validation par une autre personne', 'mouvements_carburant')} />
          </section>
          <MentionFiche texte={TEXTE_FICHES_CUVE} /></div>}
        vue={VUE_STOCKS}
        titre="Réceptions, cuves et inventaires"
        sousTitre="Stock calculé depuis les mouvements validés. Aucun solde ne se saisit ni ne se modifie."
        aide={<AideEcran vue="fuel-stocks" />}
        lignes={stocks}
        erreur={erreur}
        colonnes={colonnes}
        filtres={filtres}
        placeholderRecherche="Rechercher un stockage..."
        cle={(s) => s.id}
        libelleOuverture={(s) => `Fiche ${s.code}`}
        actions={<>
          {peutEcrire && <>
            <a href={routeNouveau(VUE_STOCKS)} className={BOUTON}><Plus className="h-4 w-4" /> Stockage</a>
            {(Object.keys(FICHES_CUVE) as CodeFicheCuve[]).map((c) => (
              <a key={c} href={routeImpressionFicheCuve(c)} className={BOUTON}><Printer className="h-4 w-4" /> Imprimer une fiche de {FICHES_CUVE[c].nom}</a>
            ))}
          </>}
          <a href={routeSaisieFicheCuve()} className={BOUTON}><ScanLine className="h-4 w-4" /> Saisir une fiche</a>
          <button type="button" onClick={exporterRegistre} disabled={!mouvements?.length} className={`${BOUTON} disabled:opacity-50`}><Download className="h-4 w-4" /> Exporter le registre</button>
        </>}
        nomExport="stockages-carburant"
        vide={{ message: 'Aucun stockage déclaré', detail: 'Déclarez chaque cuve fixe ou citerne mobile, puis son inventaire d\'ouverture (fiche FJC).' }}
        onActualiser={charger}
        provenance={<Provenance source="v_stocks_carburant (somme des mouvements validés) ; cmup_carburant_cuves (coût moyen pondéré TTC par cuve et par devise, D-237, D-238)" heure={heure} />}
      />
      {/* Les elements a valider et l'export portent sur les 300 derniers mouvements et 100 derniers inventaires (T2-17). */}
      <AvisLimite nombre={mouvements?.length} limite={300} quoi="mouvements" />
      <AvisLimite nombre={inventaires?.length} limite={100} quoi="inventaires" />
      <Relation
        titre="À valider"
        lignes={aValider}
        erreur={erreurRegistre}
        cle={(a) => a.cle}
        lien={(a) => a.vers}
        vide="Aucune saisie en attente de décision"
        colonnes={[
          { libelle: 'Saisie', valeur: (a) => a.libelle },
          { libelle: 'Stockage', valeur: (a) => a.stockage },
          { libelle: 'Quantité', valeur: (a) => a.quantite },
          { libelle: 'Date', valeur: (a) => new Date(a.date).toLocaleString('fr-FR') },
          { libelle: 'Détail', valeur: (a) => a.detail || '—' },
        ]}
        note="La décision revient à une autre personne que l'auteur de la saisie (contrôle serveur) ; elle se prend depuis la fiche."
      />
      <Relation
        titre="Derniers mouvements du registre"
        lignes={mouvements && mouvements.slice(0, 50)}
        erreur={erreurRegistre}
        cle={(m) => m.id}
        lien={(m) => routeDetail(VUE_STOCKS, idRoute('mouvement', m.id))}
        vide="Aucun mouvement"
        colonnes={[
          { libelle: 'N°', valeur: (m) => `n° ${m.numero}` },
          { libelle: 'Date', valeur: (m) => new Date(m.date_mouvement).toLocaleString('fr-FR') },
          { libelle: 'Stockage', valeur: (m) => code.get(m.stockage_id) ?? '—' },
          { libelle: 'Type', valeur: (m) => LIBELLE_MOUVEMENT[m.type] },
          { libelle: 'Variation', valeur: (m) => <span className={`font-semibold ${Number(m.variation) < 0 ? 'text-danger-texte' : 'text-succes-texte'}`}>{Number(m.variation) > 0 ? '+' : ''}{formatNombre(Number(m.variation), 0)} L</span> },
          { libelle: 'Pièce', valeur: (m) => m.reference_piece ?? '—' },
          { libelle: 'État', valeur: (m) => <Puce teinte={LIBELLE_STATUT_DECISION[m.statut].teinte}>{LIBELLE_STATUT_DECISION[m.statut].libelle}</Puce> },
        ]}
        note="50 derniers mouvements ; le registre complet d'un stockage est dans sa fiche, l'export reprend les 300 derniers."
      />
    </div>
  );
};
