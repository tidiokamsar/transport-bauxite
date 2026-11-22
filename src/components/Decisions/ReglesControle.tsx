import { useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { useAuth } from '../../contexts/AuthContext';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { FilAriane, Relation } from '../ui/PageDetail';
import { PageAction } from '../ui/PageAction';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { arianeModule, useSaisie } from '../ui/pages';
import { prendreAnnonce, type RouteApp } from '../ui/routeur';
import { PRIORITES_CENTRE, ROLES_CENTRE, VUE_CENTRE, type Priorite } from './centreControle';
import {
  ACTIONS_REGLES, erreursRegle, regleVersSaisie, routeRegles, saisieVersRegle, SAISIE_VIDE, type Regle, type SaisieRegle,
} from './reglesCentre';

// Regles du centre de controle (D-160, D-161), pages standard D-090 :
//   #/alerts/regles                         liste (recherche, filtres, export)
//   #/alerts/regles/nouvelle                creation
//   #/alerts/regles/modifier?code=<code>    modification (reactivation comprise)
//   #/alerts/regles/desactiver?code=<code>  desactivation motivee
// Ecriture par enregistrer_regle_controle (administrateur, journalisee) ;
// le serveur reste seul juge des droits et des valeurs.

const MODULE = 'Centre des décisions';
const REFERENCE = 'Règles et notifications';
const priorite = (p: Priorite) => PRIORITES_CENTRE[p] ?? { libelle: p, teinte: 'gris' as const };
const roles = (r: string[]) => (r.length ? r.map((x) => ROLES_CENTRE[x] ?? x).join(', ') : '—');
const ROLES_CHOIX = Object.keys(ROLES_CENTRE).filter((r) => r !== 'admin');

interface Canal { canal: string; actif: boolean; note: string }
interface ReglagePriorite {
  priorite: Priorite; delai_prise_en_charge_minutes: number | null; escalade_roles: string[]; escalade_delai_minutes: number | null;
  validation_tiers: boolean; courriel: boolean; decision: string;
}
interface Site { id: string; name: string }

const useRegles = () => {
  const [regles, setRegles] = useState<Regle[] | null>(null);
  const [erreur, setErreur] = useState('');
  useEffect(() => {
    supabase.from('regles_controle').select('*').order('code').then(({ data, error }) => {
      setErreur(error ? `Règles indisponibles : ${error.message}` : '');
      setRegles(error ? null : ((data ?? []) as Regle[]));
    });
  }, []);
  return { regles, erreur };
};

export const PagesRegles = ({ route }: { route: RouteApp }) => {
  if (route.mode === 'action' && route.action === ACTIONS_REGLES.nouvelle) return <FormulaireRegle code={null} />;
  if (route.mode === 'action' && route.action === ACTIONS_REGLES.modifier) return <FormulaireRegle code={route.requete.code ?? ''} />;
  if (route.mode === 'action' && route.action === ACTIONS_REGLES.desactiver) return <DesactiverRegle code={route.requete.code ?? ''} />;
  return <ListeRegles />;
};

// Liste ------------------------------------------------------------------------------------------
const ListeRegles = () => {
  const { profile } = useAuth();
  const admin = profile?.role === 'admin';
  const { regles, erreur } = useRegles();
  const [canaux, setCanaux] = useState<Canal[]>([]);
  const [priorites, setPriorites] = useState<ReglagePriorite[]>([]);
  const [texte, setTexte] = useState('');
  const [filtrePriorite, setFiltrePriorite] = useState('');
  const [filtreEtat, setFiltreEtat] = useState('');
  const [annonce] = useState(() => prendreAnnonce());
  useEffect(() => {
    supabase.from('canaux_notification').select('canal, actif, note').then(({ data }) => setCanaux((data ?? []) as Canal[]));
    supabase.from('centre_controle_priorites').select('*').then(({ data }) => setPriorites((data ?? []) as ReglagePriorite[]));
  }, []);

  const lignes = useMemo(() => {
    if (!regles) return null;
    const t = texte.trim().toLowerCase();
    return regles
      .filter((r) => !t || [r.code, r.libelle, r.type_evenement, r.source].some((x) => (x ?? '').toLowerCase().includes(t)))
      .filter((r) => !filtrePriorite || r.priorite === filtrePriorite)
      .filter((r) => !filtreEtat || (filtreEtat === 'inactive' ? !r.actif : filtreEtat === 'a_confirmer' ? r.actif && r.a_confirmer : r.actif && !r.a_confirmer))
      .sort((a, b) => Number(b.actif) - Number(a.actif) || Object.keys(PRIORITES_CENTRE).indexOf(a.priorite) - Object.keys(PRIORITES_CENTRE).indexOf(b.priorite)
        || a.code.localeCompare(b.code));
  }, [regles, texte, filtrePriorite, filtreEtat]);

  const exporter = () => exportToCSV((lignes ?? []).map((r) => ({
    code: r.code, libelle: r.libelle, origine: r.origine, type: r.type_evenement, source: r.source ?? '', priorite: r.priorite,
    destinataires: r.roles_destinataires.join(' '), delai_min: r.delai_prise_en_charge_minutes ?? '', escalade: r.escalade_roles.join(' '),
    escalade_min: r.escalade_delai_minutes ?? '', validation: r.validation_requise, tiers: r.separation_resolution_validation, actif: r.actif,
    a_confirmer: r.a_confirmer, decision: r.decision,
  })), 'regles-centre-controle');

  return (
    <div className="space-y-5">
      <FilAriane elements={arianeModule(VUE_CENTRE, MODULE, { libelle: REFERENCE })} />
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h1 className="text-2xl font-black text-stone-900">Règles et notifications du centre de contrôle</h1>
          <p className="mt-1 text-sm text-stone-600">Délais, escalade, clôture et courriel par priorité : décisions du propriétaire du 2026-11-22 (D-161).
            Chaque enregistrement est journalisé ; une règle ne se supprime pas, elle se désactive avec un motif.</p>
        </div>
        <div className="flex gap-2">
          <button type="button" onClick={exporter} disabled={!lignes?.length} className="rounded-lg border border-stone-300 bg-white px-3 py-2 text-sm font-medium text-stone-700 disabled:opacity-50">Exporter</button>
          {admin && <a href={routeRegles(ACTIONS_REGLES.nouvelle)} className="rounded-lg bg-orange-600 px-3 py-2 text-sm font-bold text-white">Nouvelle règle</a>}
        </div>
      </div>
      {annonce && <p role="status" className="rounded-lg bg-green-50 p-3 text-sm text-green-800">{annonce}</p>}
      {!admin && <p className="text-sm text-stone-500">Lecture seule : la saisie des règles est réservée à l'administrateur.</p>}

      <div className="flex flex-col gap-2 sm:flex-row">
        <input aria-label="Rechercher une règle" placeholder="Rechercher une règle, un type, une source" value={texte} onChange={(e) => setTexte(e.target.value)} className={CHAMP_FENETRE} />
        <select aria-label="Priorité" value={filtrePriorite} onChange={(e) => setFiltrePriorite(e.target.value)} className={`${CHAMP_FENETRE} sm:w-48`}>
          <option value="">Toutes priorités</option>
          {Object.entries(PRIORITES_CENTRE).map(([v, p]) => <option key={v} value={v}>{p.libelle}</option>)}
        </select>
        <select aria-label="État" value={filtreEtat} onChange={(e) => setFiltreEtat(e.target.value)} className={`${CHAMP_FENETRE} sm:w-48`}>
          <option value="">Tous états</option>
          <option value="confirmee">Confirmées</option>
          <option value="a_confirmer">À confirmer</option>
          <option value="inactive">Inactives</option>
        </select>
      </div>

      <Relation titre="Règles" lignes={lignes} erreur={erreur} cle={(r) => r.id} vide="Aucune règle pour ces critères"
        lien={admin ? (r) => routeRegles(ACTIONS_REGLES.modifier, r.code) : undefined}
        colonnes={[
          { libelle: 'Règle', valeur: (r) => <span><b>{r.libelle}</b><span className="block text-xs text-stone-500">{r.code} · {r.origine === 'alerte' ? 'Alerte' : 'Événement'} {r.type_evenement}{r.source ? ` · ${r.source}` : ''}</span></span> },
          { libelle: 'Priorité', valeur: (r) => <Puce teinte={priorite(r.priorite).teinte}>{priorite(r.priorite).libelle}</Puce> },
          { libelle: 'Destinataires', valeur: (r) => (r.ouvrir_dossier ? roles(r.roles_destinataires) : 'Pas de dossier') },
          { libelle: 'Prise en charge', valeur: (r) => (r.delai_prise_en_charge_minutes ? `${r.delai_prise_en_charge_minutes} min` : 'Sans délai') },
          { libelle: 'Escalade', valeur: (r) => (r.escalade_delai_minutes ? `${roles(r.escalade_roles)} après ${r.escalade_delai_minutes} min` : '—') },
          { libelle: 'Clôture', valeur: (r) => (r.validation_requise ? (r.separation_resolution_validation ? 'Validation par un tiers' : 'Validation') : 'Directe') },
          { libelle: 'État', valeur: (r) => <Puce teinte={!r.actif ? 'gris' : r.a_confirmer ? 'orange' : 'vert'}>{!r.actif ? 'Inactive' : r.a_confirmer ? 'À confirmer' : 'Confirmée'}</Puce> },
          { libelle: 'Actions', valeur: (r) => (admin && r.actif
            ? <a href={routeRegles(ACTIONS_REGLES.desactiver, r.code)} className="text-sm text-red-700 underline">Désactiver</a> : '—') },
        ]} />

      <Panneau titre="Plancher par priorité (D-161)">
        {priorites.length === 0 ? <SansDonnees message="Réglage par priorité indisponible" /> : (
          <ul className="divide-y divide-stone-100 text-sm">{[...priorites].sort((a, b) => Object.keys(PRIORITES_CENTRE).indexOf(a.priorite) - Object.keys(PRIORITES_CENTRE).indexOf(b.priorite)).map((p) => (
            <li key={p.priorite} className="flex flex-wrap items-center justify-between gap-2 py-2">
              <Puce teinte={priorite(p.priorite).teinte}>{priorite(p.priorite).libelle}</Puce>
              <span className="text-stone-600">
                {p.delai_prise_en_charge_minutes ? `Prise en charge ${p.delai_prise_en_charge_minutes} min` : 'Sans délai'}
                {p.escalade_delai_minutes ? ` · escalade ${roles(p.escalade_roles)} après ${p.escalade_delai_minutes} min` : ''}
                {` · ${p.validation_tiers ? 'validation par un tiers' : 'clôture directe'} · ${p.courriel ? 'courriel' : 'application seulement'}`}
              </span>
            </li>))}</ul>)}
        <p className="mt-2 text-xs text-stone-500">Appliqué à chaque dossier quelle que soit sa règle : délai le plus court, validation jamais abaissée ; les escalades partent aussi par courriel.</p>
      </Panneau>

      <Panneau titre="Canaux de notification">
        <ul className="divide-y divide-stone-100 text-sm">{canaux.map((c) => (
          <li key={c.canal} className="flex flex-wrap justify-between gap-2 py-2"><span><b>{c.canal}</b> <span className="text-xs text-stone-500">{c.note}</span></span>
            <Puce teinte={c.actif ? 'vert' : 'gris'}>{c.actif ? 'Actif' : 'Désactivé'}</Puce></li>))}</ul>
      </Panneau>
    </div>
  );
};

// Creation et modification ------------------------------------------------------------------------
const CaseRoles = ({ libelle, valeur, onChange }: { libelle: string; valeur: string[]; onChange: (v: string[]) => void }) => (
  <fieldset className="sm:col-span-2">
    <legend className="mb-1 text-sm font-medium text-stone-700">{libelle}</legend>
    <div className="flex flex-wrap gap-3">{ROLES_CHOIX.map((r) => (
      <label key={r} className="flex items-center gap-2 text-sm">
        <input type="checkbox" checked={valeur.includes(r)} onChange={(e) => onChange(e.target.checked ? [...valeur, r] : valeur.filter((x) => x !== r))} />
        {ROLES_CENTRE[r]}
      </label>))}</div>
  </fieldset>
);

const FormulaireRegle = ({ code }: { code: string | null }) => {
  const creation = code === null;
  const { regles, erreur } = useRegles();
  const [sites, setSites] = useState<Site[]>([]);
  const { valeurs, poser, modifie, initialiser } = useSaisie<SaisieRegle>(SAISIE_VIDE);
  const existante = !creation && regles ? regles.find((r) => r.code === code) ?? null : null;
  useEffect(() => { supabase.from('sites').select('id, name').order('name').then(({ data }) => setSites((data ?? []) as Site[])); }, []);
  useEffect(() => { if (existante) initialiser(regleVersSaisie(existante)); }, [existante, initialiser]);

  const erreurs = erreursRegle(valeurs, creation ? (regles ?? []).map((r) => r.code) : []);
  const erreurChargement = erreur || (!creation && regles && !existante ? `Règle « ${code} » introuvable.` : '');
  const champ = (cle: keyof SaisieRegle) => ({
    value: String(valeurs[cle] ?? ''),
    onChange: (e: { target: { value: string } }) => poser(cle, e.target.value as never),
    className: CHAMP_FENETRE,
  });
  const coche = (cle: keyof SaisieRegle, libelle: string) => (
    <label className="flex items-center gap-2 text-sm">
      <input type="checkbox" checked={Boolean(valeurs[cle])} onChange={(e) => poser(cle, e.target.checked as never)} />{libelle}
    </label>
  );

  return (
    <PageFormulaire vue={VUE_CENTRE} module={MODULE} id="regles" reference={REFERENCE}
      titre={creation ? 'Nouvelle règle du centre de contrôle' : `Modifier la règle ${existante?.libelle ?? code}`}
      description="Enregistrée par la fonction serveur enregistrer_regle_controle (administrateur), journalisée ; l'enregistrement confirme la règle."
      modifie={modifie} erreurs={erreurs} chargement={!creation && regles === null && !erreur} erreurChargement={erreurChargement || undefined}
      libelleSoumettre="Enregistrer la règle"
      onSoumettre={async () => {
        const { error } = await supabase.rpc('enregistrer_regle_controle', { p_regle: saisieVersRegle(valeurs, existante) });
        return error ? { erreur: error.message } : { vers: routeRegles() };
      }}>
      <SectionFormulaire titre="Déclenchement">
        <ChampPage libelle="Code" aide="Minuscules, chiffres et _ ; non modifiable après création.">
          <input {...champ('code')} disabled={!creation} />
        </ChampPage>
        <ChampPage libelle="Libellé"><input {...champ('libelle')} /></ChampPage>
        <ChampPage libelle="Origine">
          <select {...champ('origine')}><option value="evenement">Événement terrain</option><option value="alerte">Alerte (règle D-068)</option></select>
        </ChampPage>
        <ChampPage libelle="Type" aide="Type d'événement opérationnel, ou code de la règle d'alerte."><input {...champ('type_evenement')} /></ChampPage>
        <ChampPage libelle="Source" aide="Vide = toute source (chauffeur, gps, georeperage...)."><input {...champ('source')} /></ChampPage>
        <ChampPage libelle="Site" aide="Vide = tous les sites.">
          <select {...champ('site_id')}><option value="">Tous les sites</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select>
        </ChampPage>
        <ChampPage libelle="Seuil (documentaire)"><input {...champ('seuil')} inputMode="decimal" /></ChampPage>
        <ChampPage libelle="Unité du seuil"><input {...champ('unite_seuil')} /></ChampPage>
        <ChampPage libelle="Durée (minutes)"><input {...champ('duree_minutes')} inputMode="numeric" /></ChampPage>
      </SectionFormulaire>
      <SectionFormulaire titre="Traitement">
        <ChampPage libelle="Priorité">
          <select {...champ('priorite')}>{Object.entries(PRIORITES_CENTRE).map(([v, p]) => <option key={v} value={v}>{p.libelle}</option>)}</select>
        </ChampPage>
        <div className="flex flex-col justify-end gap-2">{coche('ouvrir_dossier', 'Ouvrir un dossier au centre de contrôle')}{!creation && !existante?.actif && coche('actif', 'Réactiver la règle')}</div>
        <CaseRoles libelle="Destinataires (comptes actifs de ces rôles dans le site)" valeur={valeurs.roles_destinataires} onChange={(v) => poser('roles_destinataires', v)} />
        <ChampPage libelle="Délai de prise en charge (minutes)" aide="Vide = sans délai ; le plancher de la priorité s'applique toujours."><input {...champ('delai_prise_en_charge_minutes')} inputMode="numeric" /></ChampPage>
        <ChampPage libelle="Délai d'escalade après le rappel (minutes)"><input {...champ('escalade_delai_minutes')} inputMode="numeric" /></ChampPage>
        <CaseRoles libelle="Escalade vers" valeur={valeurs.escalade_roles} onChange={(v) => poser('escalade_roles', v)} />
        <div className="flex flex-col gap-2 sm:col-span-2">
          {coche('validation_requise', 'Validation requise avant clôture')}
          {coche('separation_resolution_validation', 'Validation par une autre personne que celle qui résout')}
          <p className="text-xs text-stone-500">Critique et élevée : validation par un tiers exigée quoi qu'il soit coché ici (D-161).</p>
        </div>
      </SectionFormulaire>
    </PageFormulaire>
  );
};

// Desactivation motivee -----------------------------------------------------------------------------
const DesactiverRegle = ({ code }: { code: string }) => {
  const { regles, erreur } = useRegles();
  const r = regles ? regles.find((x) => x.code === code) ?? null : null;
  return (
    <PageAction vue={VUE_CENTRE} module={MODULE} reference={REFERENCE} id="regles" titre={`Désactiver la règle ${r?.libelle ?? code}`}
      description="La règle cesse de s'appliquer aux nouveaux dossiers ; les dossiers ouverts gardent leur traitement. Elle reste au journal et peut être réactivée."
      motif="obligatoire" motifMinimum={5} libelleConfirmer="Désactiver" danger
      chargement={regles === null && !erreur} erreurChargement={erreur || (regles && !r ? `Règle « ${code} » introuvable.` : undefined)}
      interdit={r && !r.actif ? 'Règle déjà inactive.' : null}
      versApres={routeRegles()} messageSucces="Règle désactivée."
      onExecuter={async (motif) => {
        if (!r) return 'Règle introuvable';
        const { error } = await supabase.rpc('enregistrer_regle_controle', { p_regle: { ...saisieVersRegle(regleVersSaisie(r), r), actif: false, motif } });
        return error ? error.message : null;
      }} />
  );
};
