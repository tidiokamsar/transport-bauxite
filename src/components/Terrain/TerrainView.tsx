import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import { supabase } from '../../lib/supabase';
import { saisirHorsLigne } from '../../lib/offline';
import { formaterDateCopie } from '../../lib/copiesLecture';
import { useAuth } from '../../contexts/AuthContext';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { classesBouton } from '../ui/classesBouton';
import { Panneau, Provenance } from '../ui/Panneau';
import { BoutonPieces } from '../ui/PiecesJointes';
import { useCopieLecture, useEnLigne } from '../ui/horsConnexion';
import { BoutonScanner, type Trouve } from '../Scan/Scanner';
import { messageIntrouvable, type PlanScan } from '../Scan/codesScan';
import type { ResultatRecherche } from '../Scan/rechercheScan';
import type { SuiviArticle } from '../Stock/stock';
import {
  FONCTION_TERRAIN, LIBELLE_GESTE, MESSAGE_EN_FILE, METHODES_MESURE, argsInventaire, argsMouvement, argsPneu, argsReception, argsTransfert,
  chercherDansCopie, erreursInventaire, erreursMouvement, erreursPneu, erreursReception, erreursTransfert, fonctionGeste, gestesPossibles,
  maintenantLocal, type GestePneu, type SaisieInventaire, type SaisieMouvement, type SaisiePneu, type SaisieReception,
  type SaisieTransfert, type SensMouvement,
} from './terrain';

// Saisies terrain sur telephone (lot M8, D-241) : une colonne, cibles de
// 48 px, ouvertes depuis les espaces Carburant, Magasin et Pneus de « Mon
// travail ». Chaque envoi passe par saisirHorsLigne : ecrit tout de suite si
// le serveur repond, sinon garde sur le poste et synchronise plus tard ; une
// saisie en file n'est jamais presentee comme enregistree. Les listes
// (cuves, articles, pneus...) sont lues en ligne et copiees sur le poste
// (copies de lecture datees, D-210) pour rester utilisables sans reseau.

const CHAMP = `${CHAMP_FENETRE} min-h-[48px] text-base`;
const BOUTON_ENVOI = `${classesBouton('principal', 'lg')} min-h-[48px] w-full`;

type Etat = { lignes: unknown[] | null; erreur: string };

/** Liste lue en ligne, ou sa copie datee hors connexion (jamais presentee comme actuelle). */
function useListe<T>(vue: string, fabrique: () => PromiseLike<{ data: unknown; error: { message: string } | null }>, cles: unknown[] = []) {
  const enLigne = useEnLigne();
  const [etat, setEtat] = useState<Etat>({ lignes: null, erreur: '' });
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const f = useCallback(fabrique, cles);
  const [version, setVersion] = useState(0);
  useEffect(() => {
    if (!enLigne) { setEtat({ lignes: null, erreur: '' }); return undefined; }
    let actif = true;
    Promise.resolve(f()).then(({ data, error }) => {
      if (!actif) return;
      setEtat(error ? { lignes: null, erreur: error.message } : { lignes: Array.isArray(data) ? data : [], erreur: '' });
    }, (e: unknown) => { if (actif) setEtat({ lignes: null, erreur: e instanceof Error ? e.message : 'lecture impossible' }); });
    return () => { actif = false; };
  }, [f, enLigne, version]);
  const copie = useCopieLecture<T>(vue, etat.lignes as T[] | null);
  return {
    lignes: (etat.lignes as T[] | null) ?? copie?.lignes ?? null,
    copieLe: etat.lignes ? null : copie?.copieLe ?? null,
    erreur: etat.erreur,
    recharger: () => setVersion((v) => v + 1),
  };
}

const nouvelleCle = () => crypto.randomUUID();

/** Envoi d'un geste terrain : cle client gardee tant que le geste n'est pas parti (renvoi sans doublon). */
function useEnvoi() {
  const [cle, setCle] = useState(nouvelleCle);
  const [occupe, setOccupe] = useState(false);
  const [message, setMessage] = useState<{ ton: 'ok' | 'file' | 'erreur'; texte: string } | null>(null);
  const envoyer = async (fonction: string, args: Record<string, unknown>, succes: string): Promise<'ok' | 'file' | 'erreur'> => {
    setOccupe(true); setMessage(null);
    try {
      const r = await saisirHorsLigne(fonction, args);
      if (r.file) { setMessage({ ton: 'file', texte: `${MESSAGE_EN_FILE} ${r.error?.message ?? ''}`.trim() }); setCle(nouvelleCle()); return 'file'; }
      if (r.error) { setMessage({ ton: 'erreur', texte: r.error.message }); return 'erreur'; }
      setMessage({ ton: 'ok', texte: succes }); setCle(nouvelleCle());
      return 'ok';
    } catch (e) {
      setMessage({ ton: 'erreur', texte: e instanceof Error ? e.message : 'Envoi impossible.' });
      return 'erreur';
    } finally {
      setOccupe(false);
    }
  };
  return { cle, occupe, message, envoyer, effacer: () => setMessage(null) };
}

const TON: Record<'ok' | 'file' | 'erreur', string> = {
  ok: 'border-succes/40 bg-succes/10 text-texte',
  file: 'border-attention/40 bg-attention/10 text-texte',
  erreur: 'border-danger/40 bg-danger/10 text-texte',
};

const Message = ({ m }: { m: { ton: 'ok' | 'file' | 'erreur'; texte: string } | null }) =>
  m ? <p role={m.ton === 'erreur' ? 'alert' : 'status'} className={`rounded-lg border p-3 text-sm ${TON[m.ton]}`}>{m.texte}</p> : null;

const Erreurs = ({ liste }: { liste: string[] }) => liste.length === 0 ? null : (
  <ul className="list-disc space-y-1 pl-5 text-sm text-danger" aria-label="À compléter avant l'envoi">{liste.map((e) => <li key={e}>{e}</li>)}</ul>
);

const Champ = ({ libelle, children, aide }: { libelle: string; children: ReactNode; aide?: string }) => (
  <label className="block space-y-1">
    <span className="block text-sm font-semibold text-texte-2">{libelle}</span>
    {children}
    {aide && <span className="block text-xs text-texte-3">{aide}</span>}
  </label>
);

const AvisCopie = ({ copieLe, erreur, quoi }: { copieLe: number | null; erreur: string; quoi: string }) => {
  if (erreur) return <p role="alert" className="text-sm text-danger">Lecture impossible ({quoi}) : {erreur}</p>;
  if (copieLe) return <p role="status" className="text-xs text-attention">Hors connexion, {quoi} du {formaterDateCopie(copieLe)} : ce n'est pas un affichage en direct.</p>;
  return null;
};

const Onglets = <T extends string>({ valeurs, actif, choisir }: { valeurs: { id: T; libelle: string }[]; actif: T; choisir: (v: T) => void }) => (
  <nav aria-label="Choisir la saisie" className="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1">
    {valeurs.map((v) => (
      <button key={v.id} type="button" onClick={() => choisir(v.id)} aria-pressed={v.id === actif}
        className={`min-h-[48px] shrink-0 rounded-full border px-4 text-sm font-semibold ${v.id === actif ? 'border-action bg-action text-action-texte' : 'border-bordure bg-surface text-texte-2 hover:bg-surface-2'}`}>
        {v.libelle}
      </button>
    ))}
  </nav>
);

const Page = ({ titre, description, children }: { titre: string; description: string; children: ReactNode }) => (
  <div className="mx-auto max-w-xl space-y-4 px-1 pb-8">
    <header className="space-y-1">
      <h1 className="text-xl font-black text-texte">{titre}</h1>
      <p className="text-sm text-texte-3">{description}</p>
    </header>
    {children}
  </div>
);

/** Resultat d'une recherche dans une copie, au format du scanner. */
const resultatLocal = <T extends { id: string }>(plan: PlanScan, lignes: T[] | null, champs: (keyof T)[], objet: 'article' | 'pneu' | 'engin'): ResultatRecherche => {
  if (!lignes) return { message: 'Hors connexion et aucune copie de la liste sur ce téléphone : reconnectez-vous une fois pour la charger.' };
  const t = chercherDansCopie(plan, lignes, champs);
  if (t) return { id: t.id };
  return { message: plan.action === 'chercher' ? messageIntrouvable(objet, plan.code) : 'Étiquette inconnue dans la copie de ce téléphone.' };
};

// ==================================================================== carburant

interface Cuve { id: string; code: string; libelle: string; site_id: string; capacite_litres: number }
interface Livraison { id: string; reference: string; date_livraison: string; site_id: string; volume_litres: number; recue: boolean }

type OngletCarburant = 'reception' | 'inventaire' | 'transfert';

export const TerrainCarburantView = () => {
  const { hasPermission } = useAuth();
  const ecrire = hasPermission('fuel', 'create');
  const enLigne = useEnLigne();
  const [onglet, setOnglet] = useState<OngletCarburant>('reception');
  const cuves = useListe<Cuve>('terrain-cuves', () => supabase.from('stockages_carburant')
    .select('id, code, libelle, site_id, capacite_litres').eq('actif', true).order('code'));
  const livraisons = useListe<Livraison>('terrain-livraisons', async () => {
    const l = await supabase.from('livraisons_carburant_cbg').select('id, reference, date_livraison, site_id, volume_litres')
      .order('date_livraison', { ascending: false }).limit(200);
    if (l.error) return { data: null, error: l.error };
    const ids = (l.data ?? []).map((x) => x.id as string);
    const r = ids.length ? await supabase.from('receptions_carburant').select('livraison_id').in('livraison_id', ids) : { data: [], error: null };
    if (r.error) return { data: null, error: r.error };
    const recues = new Set((r.data ?? []).map((x) => x.livraison_id as string));
    return { data: (l.data ?? []).map((x) => ({ ...x, recue: recues.has(x.id as string) })), error: null };
  });
  const envoi = useEnvoi();
  const [rec, setRec] = useState<SaisieReception>({ livraison: '', cuve: '', quand: maintenantLocal(), mesure: '', accepte: '', methode: 'jauge', motif: '' });
  const [inv, setInv] = useState<SaisieInventaire>({ cuve: '', quand: maintenantLocal(), mesure: '', methode: 'jauge', note: '' });
  const [tr, setTr] = useState<SaisieTransfert>({ source: '', destination: '', litres: '', quand: maintenantLocal(), reference: '', note: '' });

  const aRecevoir = (livraisons.lignes ?? []).filter((l) => !l.recue);
  const livraison = aRecevoir.find((l) => l.id === rec.livraison) ?? null;
  const cuvesReception = (cuves.lignes ?? []).filter((c) => !livraison || c.site_id === livraison.site_id);
  const cuveInv = (cuves.lignes ?? []).find((c) => c.id === inv.cuve) ?? null;
  const erreurs = onglet === 'reception' ? erreursReception(rec, livraison ? Number(livraison.volume_litres) : null)
    : onglet === 'inventaire' ? erreursInventaire(inv, cuveInv ? Number(cuveInv.capacite_litres) : null) : erreursTransfert(tr);
  const optionCuve = (c: Cuve) => <option key={c.id} value={c.id}>{c.code} · {c.libelle}</option>;

  const soumettre = async () => {
    if (!ecrire || erreurs.length) return;
    if (onglet === 'reception') {
      const r = await envoi.envoyer(FONCTION_TERRAIN.reception, argsReception(envoi.cle, rec), `Réception de ${livraison?.reference ?? 'la livraison'} enregistrée (entrée en stock à valider selon la règle de la cuve).`);
      if (r !== 'erreur') { setRec({ ...rec, livraison: r === 'ok' ? rec.livraison : '', mesure: '', accepte: '', motif: '' }); livraisons.recharger(); }
    } else if (onglet === 'inventaire') {
      const r = await envoi.envoyer(FONCTION_TERRAIN.inventaire, argsInventaire(envoi.cle, inv), 'Inventaire enregistré : il attend la décision d\'une autre personne.');
      if (r !== 'erreur') setInv({ ...inv, mesure: '', note: '', quand: maintenantLocal() });
    } else {
      const r = await envoi.envoyer(FONCTION_TERRAIN.transfert, argsTransfert(envoi.cle, tr), 'Transfert enregistré.');
      if (r !== 'erreur') setTr({ ...tr, litres: '', reference: '', note: '', quand: maintenantLocal() });
    }
  };

  return (
    <Page titre="Carburant sur le terrain" description="Réception d'une livraison CBG en cuve, inventaire de cuve, transfert entre cuves. Fonctionne sans réseau : la saisie part dès le retour de la connexion.">
      {!ecrire && <p role="alert" className="text-sm text-danger">Droit d'écriture sur le carburant requis pour ces saisies.</p>}
      <Onglets valeurs={[{ id: 'reception', libelle: 'Réception CBG' }, { id: 'inventaire', libelle: 'Inventaire de cuve' }, { id: 'transfert', libelle: 'Transfert' }]}
        actif={onglet} choisir={(v) => { setOnglet(v); envoi.effacer(); }} />
      <AvisCopie copieLe={cuves.copieLe} erreur={cuves.erreur} quoi="liste des cuves" />
      <Panneau>
        <form className="space-y-4" onSubmit={(e) => { e.preventDefault(); void soumettre(); }}>
          {onglet === 'reception' && (
            <>
              <AvisCopie copieLe={livraisons.copieLe} erreur={livraisons.erreur} quoi="livraisons à réceptionner" />
              <Champ libelle="Livraison CBG (bon)" aide={livraison ? `Volume du bon : ${livraison.volume_litres} L, livré le ${new Date(livraison.date_livraison).toLocaleDateString('fr-FR')}` : 'Livraisons enregistrées et pas encore réceptionnées.'}>
                <select className={CHAMP} value={rec.livraison} onChange={(e) => setRec({ ...rec, livraison: e.target.value, cuve: '' })}>
                  <option value="">Choisir…</option>
                  {aRecevoir.map((l) => <option key={l.id} value={l.id}>{l.reference} · {l.volume_litres} L</option>)}
                </select>
              </Champ>
              <Champ libelle="Cuve de réception">
                <select className={CHAMP} value={rec.cuve} onChange={(e) => setRec({ ...rec, cuve: e.target.value })}>
                  <option value="">Choisir…</option>{cuvesReception.map(optionCuve)}
                </select>
              </Champ>
              <Champ libelle="Date et heure de réception"><input type="datetime-local" className={CHAMP} value={rec.quand} onChange={(e) => setRec({ ...rec, quand: e.target.value })} /></Champ>
              <Champ libelle="Volume mesuré (L)"><input inputMode="decimal" className={CHAMP} value={rec.mesure} onChange={(e) => setRec({ ...rec, mesure: e.target.value })} /></Champ>
              <Champ libelle="Volume accepté (L)" aide="Au plus égal au volume mesuré."><input inputMode="decimal" className={CHAMP} value={rec.accepte} onChange={(e) => setRec({ ...rec, accepte: e.target.value })} /></Champ>
              <Champ libelle="Méthode de mesure">
                <select className={CHAMP} value={rec.methode} onChange={(e) => setRec({ ...rec, methode: e.target.value })}>{METHODES_MESURE.map((m) => <option key={m.valeur} value={m.valeur}>{m.libelle}</option>)}</select>
              </Champ>
              <Champ libelle="Motif de l'écart" aide="Exigé si les volumes diffèrent du bon CBG."><input className={CHAMP} value={rec.motif} onChange={(e) => setRec({ ...rec, motif: e.target.value })} /></Champ>
              <div className="rounded-lg border border-bordure bg-surface-2 p-3 text-sm text-texte-2">
                Photo du bon CBG : jointe à la livraison, avec le réseau seulement (la file hors ligne ne transporte pas de fichier).
                {livraison && enLigne && <span className="ml-2 inline-block"><BoutonPieces objetType="livraison_carburant_cbg" objetId={livraison.id} titre={`bon ${livraison.reference}`} peutDeposer={ecrire} /></span>}
                {livraison && !enLigne && <span className="block text-xs text-texte-3">Hors connexion : joignez la photo depuis la fiche de la livraison au retour du réseau.</span>}
              </div>
            </>
          )}
          {onglet === 'inventaire' && (
            <>
              <Champ libelle="Cuve" aide={cuveInv ? `Capacité : ${cuveInv.capacite_litres} L` : undefined}>
                <select className={CHAMP} value={inv.cuve} onChange={(e) => setInv({ ...inv, cuve: e.target.value })}><option value="">Choisir…</option>{(cuves.lignes ?? []).map(optionCuve)}</select>
              </Champ>
              <Champ libelle="Date et heure de la mesure"><input type="datetime-local" className={CHAMP} value={inv.quand} onChange={(e) => setInv({ ...inv, quand: e.target.value })} /></Champ>
              <Champ libelle="Volume mesuré (L)"><input inputMode="decimal" className={CHAMP} value={inv.mesure} onChange={(e) => setInv({ ...inv, mesure: e.target.value })} /></Champ>
              <Champ libelle="Méthode de mesure">
                <select className={CHAMP} value={inv.methode} onChange={(e) => setInv({ ...inv, methode: e.target.value })}>{METHODES_MESURE.map((m) => <option key={m.valeur} value={m.valeur}>{m.libelle}</option>)}</select>
              </Champ>
              <Champ libelle="Note (facultatif)"><input className={CHAMP} value={inv.note} onChange={(e) => setInv({ ...inv, note: e.target.value })} /></Champ>
            </>
          )}
          {onglet === 'transfert' && (
            <>
              <Champ libelle="Cuve source"><select className={CHAMP} value={tr.source} onChange={(e) => setTr({ ...tr, source: e.target.value })}><option value="">Choisir…</option>{(cuves.lignes ?? []).map(optionCuve)}</select></Champ>
              <Champ libelle="Cuve destination"><select className={CHAMP} value={tr.destination} onChange={(e) => setTr({ ...tr, destination: e.target.value })}><option value="">Choisir…</option>{(cuves.lignes ?? []).filter((c) => c.id !== tr.source).map(optionCuve)}</select></Champ>
              <Champ libelle="Quantité (L)"><input inputMode="decimal" className={CHAMP} value={tr.litres} onChange={(e) => setTr({ ...tr, litres: e.target.value })} /></Champ>
              <Champ libelle="Date et heure"><input type="datetime-local" className={CHAMP} value={tr.quand} onChange={(e) => setTr({ ...tr, quand: e.target.value })} /></Champ>
              <Champ libelle="Référence du bon (facultatif)"><input className={CHAMP} value={tr.reference} onChange={(e) => setTr({ ...tr, reference: e.target.value })} /></Champ>
              <Champ libelle="Note (facultatif)"><input className={CHAMP} value={tr.note} onChange={(e) => setTr({ ...tr, note: e.target.value })} /></Champ>
            </>
          )}
          <Erreurs liste={erreurs} />
          <Message m={envoi.message} />
          <button type="submit" className={BOUTON_ENVOI} disabled={!ecrire || envoi.occupe || erreurs.length > 0}>{envoi.occupe ? 'Envoi…' : 'Enregistrer'}</button>
        </form>
        <Provenance source="stockages_carburant, livraisons_carburant_cbg, receptions_carburant ; écriture par receptionner_livraison_cbg, saisir_inventaire_carburant, transferer_carburant (cle client D-241)" />
      </Panneau>
    </Page>
  );
};

// ==================================================================== magasin

interface Article { id: string; item_code: string; name: string; unit_of_measure: string; code_barres_fabricant: string | null; suivi: SuiviArticle | null }
interface Depot { id: string; code: string; name: string }
interface Engin { id: string; registration: string; vehicle_type: string | null; brand_model: string | null }
interface Ordre { id: string; work_order_number: string | null; vehicle_id: string | null; description: string }

const CHAMPS_ARTICLE: (keyof Article)[] = ['item_code', 'code_barres_fabricant'];
const CHAMPS_ENGIN: (keyof Engin)[] = ['registration'];

const useEngins = () => useListe<Engin>('terrain-engins', () => supabase.from('vehicles')
  .select('id, registration, vehicle_type, brand_model').neq('status', 'sold').order('registration').limit(2000));

export const TerrainMagasinView = () => {
  const { hasPermission } = useAuth();
  const ecrire = hasPermission('stock', 'create');
  const articles = useListe<Article>('terrain-articles', () => supabase.from('stock_items')
    .select('id, item_code, name, unit_of_measure, code_barres_fabricant, suivi').eq('active', true).order('item_code').limit(2000));
  const depots = useListe<Depot>('terrain-depots', () => supabase.from('warehouses').select('id, code, name').eq('active', true).order('code'));
  const engins = useEngins();
  const ordres = useListe<Ordre>('terrain-ordres', () => supabase.from('maintenance_orders')
    .select('id, work_order_number, vehicle_id, description').in('status', ['open', 'in_progress']).order('request_date', { ascending: false }).limit(300));
  const envoi = useEnvoi();
  const vide = (sens: SensMouvement): SaisieMouvement => ({ sens, article: '', depot: '', quantite: '', motif: '', quand: maintenantLocal(), engin: '', ordre: '', reference: '', prix: '', lots: '' });
  const [f, setF] = useState<SaisieMouvement>(() => vide('exit'));
  const [horsServeur, setHorsServeur] = useState(false);
  const article = (articles.lignes ?? []).find((a) => a.id === f.article) ?? null;
  const engin = (engins.lignes ?? []).find((e) => e.id === f.engin) ?? null;
  const suivi = article?.suivi ?? null;
  const erreurs = erreursMouvement(f, suivi);
  const localArticle = useCallback((p: PlanScan) => resultatLocal(p, articles.lignes, CHAMPS_ARTICLE, 'article'), [articles.lignes]);
  const localEngin = useCallback((p: PlanScan) => resultatLocal(p, engins.lignes, CHAMPS_ENGIN, 'engin'), [engins.lignes]);
  const ordresEngin = (ordres.lignes ?? []).filter((o) => !f.engin || o.vehicle_id === f.engin);

  const surArticle = (t: Trouve) => { setF((x) => ({ ...x, article: t.id, lots: '' })); setHorsServeur(!navigator.onLine); envoi.effacer(); };
  const soumettre = async () => {
    if (!ecrire || erreurs.length) return;
    const libelle = article ? `${article.item_code} · ${f.quantite} ${article.unit_of_measure}` : '';
    const r = await envoi.envoyer(FONCTION_TERRAIN.mouvement, argsMouvement(envoi.cle, f, suivi),
      f.sens === 'exit' ? `Sortie enregistrée : ${libelle}${engin ? ` vers ${engin.registration}` : ''}.` : `Entrée enregistrée : ${libelle}.`);
    if (r !== 'erreur') { setF({ ...vide(f.sens), depot: f.depot }); setHorsServeur(false); }
  };

  return (
    <Page titre="Magasin sur le terrain" description="Scannez l'article (étiquette QR SIGTB ou code-barres du fabricant), puis saisissez la sortie vers un engin ou un ordre de travail, ou l'entrée en stock. Fonctionne sans réseau.">
      {!ecrire && <p role="alert" className="text-sm text-danger">Droit d'écriture sur les stocks requis pour ces saisies.</p>}
      <Onglets valeurs={[{ id: 'exit' as SensMouvement, libelle: 'Sortie' }, { id: 'entry' as SensMouvement, libelle: 'Entrée en stock' }]}
        actif={f.sens} choisir={(v) => { setF({ ...vide(v), article: f.article, depot: f.depot }); envoi.effacer(); }} />
      <AvisCopie copieLe={articles.copieLe} erreur={articles.erreur} quoi="liste des articles" />
      <Panneau>
        <form className="space-y-4" onSubmit={(e) => { e.preventDefault(); void soumettre(); }}>
          <div className="space-y-2">
            <span className="block text-sm font-semibold text-texte-2">Article</span>
            <div className="flex flex-wrap items-center gap-3">
              <BoutonScanner libelle="Scanner l'article" contexte="article" acceptes={['article']} surTrouve={surArticle} rechercheLocale={localArticle} />
              {article ? <span className="text-base font-bold text-texte">{article.item_code} · {article.name}</span> : <span className="text-sm text-texte-3">Aucun article scanné.</span>}
            </div>
            {article && horsServeur && <p className="text-xs text-attention">Article trouvé dans la copie de ce téléphone (hors connexion) : le serveur le vérifiera à la synchronisation.</p>}
          </div>
          <Champ libelle={f.sens === 'exit' ? 'Dépôt de sortie' : 'Dépôt de réception'}>
            <select className={CHAMP} value={f.depot} onChange={(e) => setF({ ...f, depot: e.target.value })}>
              <option value="">Choisir…</option>{(depots.lignes ?? []).map((d) => <option key={d.id} value={d.id}>{d.code} · {d.name}</option>)}
            </select>
          </Champ>
          <Champ libelle={`Quantité${article ? ` (${article.unit_of_measure})` : ''}`}><input inputMode="numeric" className={CHAMP} value={f.quantite} onChange={(e) => setF({ ...f, quantite: e.target.value })} /></Champ>
          {suivi && suivi !== 'aucun' && (
            <Champ libelle={suivi === 'serie' ? 'Numéros de série' : 'Lots'} aide={suivi === 'serie' ? 'Un numéro par ligne, autant que la quantité.' : 'Une ligne par lot : CODE QUANTITE.'}>
              <textarea rows={3} className={CHAMP} value={f.lots} onChange={(e) => setF({ ...f, lots: e.target.value })} />
            </Champ>
          )}
          {f.sens === 'exit' && (
            <>
              <div className="space-y-2">
                <span className="block text-sm font-semibold text-texte-2">Engin destinataire</span>
                <div className="flex flex-wrap items-center gap-3">
                  <BoutonScanner libelle="Scanner le camion" contexte="engin" acceptes={['engin']} rechercheLocale={localEngin}
                    surTrouve={(t) => setF((x) => ({ ...x, engin: t.id, ordre: '' }))} />
                  <select className={`${CHAMP} flex-1`} aria-label="Engin" value={f.engin} onChange={(e) => setF({ ...f, engin: e.target.value, ordre: '' })}>
                    <option value="">Aucun engin</option>{(engins.lignes ?? []).map((e) => <option key={e.id} value={e.id}>{e.registration}</option>)}
                  </select>
                </div>
              </div>
              <Champ libelle="Ordre de travail (facultatif si l'engin est choisi)">
                <select className={CHAMP} value={f.ordre} onChange={(e) => setF({ ...f, ordre: e.target.value })}>
                  <option value="">Aucun ordre</option>{ordresEngin.map((o) => <option key={o.id} value={o.id}>{o.work_order_number ?? 'OT'} · {o.description.slice(0, 60)}</option>)}
                </select>
              </Champ>
            </>
          )}
          {f.sens === 'entry' && (
            <>
              <Champ libelle="Référence du bon de livraison (facultatif)"><input className={CHAMP} value={f.reference} onChange={(e) => setF({ ...f, reference: e.target.value })} /></Champ>
              <Champ libelle="Prix unitaire (GNF, facultatif)" aide="Sans prix, l'entrée ne valorise pas le coût moyen."><input inputMode="numeric" className={CHAMP} value={f.prix} onChange={(e) => setF({ ...f, prix: e.target.value })} /></Champ>
            </>
          )}
          <Champ libelle="Motif"><input className={CHAMP} value={f.motif} onChange={(e) => setF({ ...f, motif: e.target.value })} placeholder={f.sens === 'exit' ? 'Vidange, remplacement…' : 'Livraison fournisseur…'} /></Champ>
          <Champ libelle="Date et heure"><input type="datetime-local" className={CHAMP} value={f.quand} onChange={(e) => setF({ ...f, quand: e.target.value })} /></Champ>
          <Erreurs liste={erreurs} />
          <Message m={envoi.message} />
          <button type="submit" className={BOUTON_ENVOI} disabled={!ecrire || envoi.occupe || erreurs.length > 0}>{envoi.occupe ? 'Envoi…' : 'Enregistrer'}</button>
        </form>
        <Provenance source="stock_items (item_code, code-barres fabricant), warehouses, vehicles, maintenance_orders ; écriture par mouvement_stock (cle client D-241)" />
      </Panneau>
    </Page>
  );
};

// ==================================================================== pneus

interface Pneu { id: string; code_sigtb: string | null; numero_serie: string | null; tire_number: string | null; status: string; vehicle_id: string | null; position: string | null; dimension: string | null }
interface PositionEngin { vehicle_id: string; position: string; libelle: string | null; tire_id: string | null; code_sigtb: string | null }
interface Site { id: string; name: string }

const CHAMPS_PNEU: (keyof Pneu)[] = ['code_sigtb', 'numero_serie', 'tire_number'];
const LIBELLE_STATUT: Record<string, string> = { active: 'monté', stored: 'en stock', damaged: 'à décider', retired: 'réformé', en_intervention: 'en intervention' };

export const TerrainPneusView = () => {
  const { hasPermission } = useAuth();
  const ecrire = hasPermission('vehicles', 'create');
  const pneus = useListe<Pneu>('terrain-pneus', () => supabase.from('tires')
    .select('id, code_sigtb, numero_serie, tire_number, status, vehicle_id, position, dimension').in('status', ['active', 'stored']).limit(2000));
  const positions = useListe<PositionEngin>('terrain-positions', () => supabase.from('v_pneus_positions_engins')
    .select('vehicle_id, position, libelle, tire_id, code_sigtb').order('ordre').limit(2000));
  const engins = useEngins();
  const sites = useListe<Site>('terrain-sites', () => supabase.from('sites').select('id, name').order('name'));
  const envoi = useEnvoi();
  const vide = (pneu = ''): SaisiePneu => ({ geste: 'montage', pneu, engin: '', position: '', quand: maintenantLocal(), km: '', profondeur: '', motif: '', etat: 'stored', site: '' });
  const [f, setF] = useState<SaisiePneu>(() => vide());
  const [horsServeur, setHorsServeur] = useState(false);
  const pneu = (pneus.lignes ?? []).find((p) => p.id === f.pneu) ?? null;
  const gestes = gestesPossibles(pneu?.status ?? null);
  const enginGeste = f.geste === 'montage' ? f.engin : pneu?.vehicle_id ?? '';
  const engin = (engins.lignes ?? []).find((e) => e.id === enginGeste) ?? null;
  const positionsEngin = useMemo(() => (positions.lignes ?? []).filter((p) => p.vehicle_id === enginGeste), [positions.lignes, enginGeste]);
  const erreurs = [...(pneu && !gestes.includes(f.geste) ? [`Pneu ${LIBELLE_STATUT[pneu.status] ?? pneu.status} : ${f.geste === 'montage' ? 'seul un pneu en stock se monte' : 'seul un pneu monté se démonte ou se permute'}.`] : []), ...erreursPneu(f)];
  const localPneu = useCallback((p: PlanScan) => resultatLocal(p, pneus.lignes, CHAMPS_PNEU, 'pneu'), [pneus.lignes]);
  const localEngin = useCallback((p: PlanScan) => resultatLocal(p, engins.lignes, CHAMPS_ENGIN, 'engin'), [engins.lignes]);

  const surPneu = (t: Trouve) => {
    const p = (pneus.lignes ?? []).find((x) => x.id === t.id);
    const g: GestePneu = p ? gestesPossibles(p.status)[0] ?? 'montage' : 'montage';
    setF({ ...vide(t.id), geste: g });
    setHorsServeur(!navigator.onLine);
    envoi.effacer();
  };
  const soumettre = async () => {
    if (!ecrire || erreurs.length) return;
    const code = pneu?.code_sigtb ?? pneu?.numero_serie ?? 'le pneu';
    const r = await envoi.envoyer(fonctionGeste(f.geste), argsPneu(envoi.cle, f),
      f.geste === 'montage' ? `${code} monté en ${f.position}${engin ? ` sur ${engin.registration}` : ''}.` : f.geste === 'demontage' ? `${code} démonté.` : `${code} permuté en ${f.position}.`);
    if (r !== 'erreur') { setF(vide()); setHorsServeur(false); pneus.recharger(); positions.recharger(); }
  };

  return (
    <Page titre="Pneus sur le terrain" description="Scannez le pneu, puis montez-le (scan du QR du camion et choix de la position), démontez-le ou permutez-le. Fonctionne sans réseau ; le serveur contrôle l'état réel à la synchronisation.">
      {!ecrire && <p role="alert" className="text-sm text-danger">Droit d'écriture sur la flotte requis pour ces gestes.</p>}
      <AvisCopie copieLe={pneus.copieLe} erreur={pneus.erreur} quoi="registre des pneus" />
      <Panneau>
        <form className="space-y-4" onSubmit={(e) => { e.preventDefault(); void soumettre(); }}>
          <div className="space-y-2">
            <span className="block text-sm font-semibold text-texte-2">Pneu</span>
            <div className="flex flex-wrap items-center gap-3">
              <BoutonScanner libelle="Scanner le pneu" contexte="pneu" acceptes={['pneu']} surTrouve={surPneu} rechercheLocale={localPneu} />
              {pneu ? (
                <span className="text-base font-bold text-texte">
                  {pneu.code_sigtb ?? pneu.numero_serie ?? pneu.tire_number} · {LIBELLE_STATUT[pneu.status] ?? pneu.status}
                  {pneu.status === 'active' && pneu.position ? ` en ${pneu.position}` : ''}
                </span>
              ) : f.pneu ? <span className="text-sm text-attention">Pneu ni monté ni en stock dans la liste : aucun geste terrain possible.</span>
                : <span className="text-sm text-texte-3">Aucun pneu scanné.</span>}
            </div>
            {pneu && horsServeur && <p className="text-xs text-attention">État lu dans la copie de ce téléphone (hors connexion) : il a pu changer depuis.</p>}
          </div>
          {pneu && gestes.length > 0 && (
            <>
              <Onglets valeurs={gestes.map((g) => ({ id: g, libelle: LIBELLE_GESTE[g] }))} actif={f.geste} choisir={(g) => setF({ ...vide(f.pneu), geste: g })} />
              {f.geste === 'montage' && (
                <div className="space-y-2">
                  <span className="block text-sm font-semibold text-texte-2">Engin</span>
                  <div className="flex flex-wrap items-center gap-3">
                    <BoutonScanner libelle="Scanner le camion" contexte="engin" acceptes={['engin']} rechercheLocale={localEngin}
                      surTrouve={(t) => setF((x) => ({ ...x, engin: t.id, position: '' }))} />
                    {engin ? <span className="text-base font-bold text-texte">{engin.registration}</span> : <span className="text-sm text-texte-3">Aucun engin scanné.</span>}
                  </div>
                </div>
              )}
              {(f.geste === 'montage' || f.geste === 'permutation') && enginGeste && (
                positionsEngin.length > 0 ? (
                  <Champ libelle={f.geste === 'montage' ? 'Position (libres seulement)' : 'Nouvelle position'} aide={f.geste === 'permutation' ? 'Une position occupée échange les deux pneus.' : undefined}>
                    <select className={CHAMP} value={f.position} onChange={(e) => setF({ ...f, position: e.target.value })}>
                      <option value="">Choisir…</option>
                      {positionsEngin.filter((p) => (f.geste === 'montage' ? !p.tire_id : p.position !== pneu.position)).map((p) => (
                        <option key={p.position} value={p.position}>{p.position}{p.libelle ? ` · ${p.libelle}` : ''}{p.tire_id ? ` (occupée : ${p.code_sigtb ?? 'pneu'})` : ''}</option>
                      ))}
                    </select>
                  </Champ>
                ) : (
                  <Champ libelle="Position" aide="Aucune configuration de positions pour le modèle de cet engin : saisissez le code de la position (le serveur peut refuser si une configuration est exigée).">
                    <input className={CHAMP} value={f.position} onChange={(e) => setF({ ...f, position: e.target.value })} />
                  </Champ>
                )
              )}
              {f.geste === 'demontage' && (
                <>
                  <Champ libelle="Motif du démontage"><input className={CHAMP} value={f.motif} onChange={(e) => setF({ ...f, motif: e.target.value })} /></Champ>
                  <Champ libelle="État au démontage">
                    <select className={CHAMP} value={f.etat} onChange={(e) => setF({ ...f, etat: e.target.value })}>
                      <option value="stored">Réutilisable (en stock)</option><option value="damaged">Endommagé, à décider</option>
                    </select>
                  </Champ>
                  <Champ libelle="Site de stockage du pneu">
                    <select className={CHAMP} value={f.site} onChange={(e) => setF({ ...f, site: e.target.value })}><option value="">Choisir…</option>{(sites.lignes ?? []).map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select>
                  </Champ>
                </>
              )}
              {f.geste === 'permutation' && <Champ libelle="Motif (facultatif)"><input className={CHAMP} value={f.motif} onChange={(e) => setF({ ...f, motif: e.target.value })} /></Champ>}
              <Champ libelle="Compteur de l'engin (facultatif)"><input inputMode="decimal" className={CHAMP} value={f.km} onChange={(e) => setF({ ...f, km: e.target.value })} /></Champ>
              {f.geste !== 'permutation' && <Champ libelle="Profondeur de sculpture, mm (facultatif)"><input inputMode="decimal" className={CHAMP} value={f.profondeur} onChange={(e) => setF({ ...f, profondeur: e.target.value })} /></Champ>}
              <Champ libelle="Date et heure"><input type="datetime-local" className={CHAMP} value={f.quand} onChange={(e) => setF({ ...f, quand: e.target.value })} /></Champ>
              <Erreurs liste={erreurs} />
              <button type="submit" className={BOUTON_ENVOI} disabled={!ecrire || envoi.occupe || erreurs.length > 0}>{envoi.occupe ? 'Envoi…' : LIBELLE_GESTE[f.geste]}</button>
            </>
          )}
          <Message m={envoi.message} />
        </form>
        <Provenance source={`tires, v_pneus_positions_engins, vehicles, sites ; écriture par monter_pneu, demonter_pneu, permuter_pneu (cle client D-241)`} />
      </Panneau>
    </Page>
  );
};
