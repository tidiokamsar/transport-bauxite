import { useCallback, useEffect, useMemo, useState } from 'react';
import { Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageListe } from '../ui/PageListe';
import { BarresTableauDeBord } from '../ui/BarresTableauDeBord';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { adresseCanonique, routeAction, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { formatNombre } from '../Dashboard/indicateurs';
import {
  CAUSES, IMPUTATIONS, IMPUTATIONS_ORDRE, STATUTS_IMMOBILISATION, VUE_IMMOBILISATIONS, bornesMois, disponibilite, formatDuree, heuresArretParEngin, heuresDansPeriode,
  heuresParEngin, libelleImputation, teinteImputation, totalParImputation, type Cause, type Immobilisation, type Imputation,
} from './immobilisations';
import { MentionFiche, RenvoiFiche } from '../Fiches/socle/RenvoiFiche';
import { DetailImmobilisation } from './DetailImmobilisation';
import { ActionImmobilisationVue } from './ActionImmobilisation';
import { ImpressionFicheRemise } from './RemiseService';
import { routeSaisieRemise } from './fret';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { ImpressionFiche } from '../Fiches/socle/ImpressionFiche';
import { ImpressionFicheDemandeNeemba } from './DemandeNeemba';
import { DocumentOfficielPeriode } from '../Documents/DocumentOfficielPeriode';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { AideEcran } from '../ui/AideEcran';

// Immobilisations des engins loues (D-022, D-025) aux pages standard
// (D-090) : liste du mois (arrets, duree, imputation), synthese, fiche avec
// journal et interventions du loueur, declaration en pleine page,
// correction et annulation en pages d'action. Remise en service : fiche FRET
// (D-143) imprimee depuis l'immobilisation, saisie ici (« Saisir une fiche »),
// validee par le chef d'exploitation ; plus de cloture directe. D-173 :
// fiche d'immobilisation FIMM (une feuille par arret d'engin) imprimee et
// saisie ici ; demande d'intervention Neemba FM imprimee depuis
// l'immobilisation ouverte. Rien ne compte avant la validation. D-180 :
// plus de declaration directe, la FIMM est la seule saisie d'un arret.

export const ImmobilisationsView = () => {
  const route = useRoute();
  if (route.vue === VUE_IMMOBILISATIONS && route.mode === 'action' && route.id === 'fiche' && route.action === 'saisir') {
    return <SaisieFiche vue={VUE_IMMOBILISATIONS} numeroInitial={route.requete.numero ?? ''} />;
  }
  if (route.vue === VUE_IMMOBILISATIONS && route.mode === 'action' && route.id === 'fiche' && route.action === 'imprimer') {
    return (
      <ImpressionFiche type="immobilisation" module="maintenance" vue={VUE_IMMOBILISATIONS} engin="obligatoire" enginInitial={route.requete.engin ?? ''}
        titre="Imprimer une fiche d'immobilisation (FIMM)" libelleAgent="Conducteur ou opérateur"
        description="Une feuille par arrêt d'engin : début, cause, imputation et constat, signée par le conducteur et visée par le chef de maintenance. L'engin n'est déclaré immobilisé qu'à la validation dans SIGTB par une autre personne que le saisisseur." />
    );
  }
  if (route.vue === VUE_IMMOBILISATIONS && route.mode === 'action' && route.action === 'demande-neemba') {
    return <ImpressionFicheDemandeNeemba immobilisationId={route.id ?? ''} />;
  }
  if (route.vue === VUE_IMMOBILISATIONS && route.mode === 'action' && route.action === 'remise-service') {
    return <ImpressionFicheRemise immobilisationId={route.id ?? ''} />;
  }
  if (route.vue === VUE_IMMOBILISATIONS && route.mode === 'detail' && route.id === ID_ETAT_NEEMBA) return <EtatNeemba />;
  if (route.vue !== VUE_IMMOBILISATIONS || route.mode === 'liste') return <ListeImmobilisations />;
  if (route.mode === 'nouveau') return <RenvoiImmobilisation />;
  if (route.mode === 'action' && route.action) return <ActionImmobilisationVue id={route.id ?? ''} action={route.action} />;
  // Pas de modification libre : la correction (motif obligatoire) est une action.
  if (route.mode === 'modifier') return <ActionImmobilisationVue id={route.id ?? ''} action="corriger" />;
  return <DetailImmobilisation id={route.id ?? ''} />;
};

interface Engin { id: string; registration: string; status: string }

// Etat contradictoire Neemba (D-175) : document officiel de periode du module
// Maintenance, ouvert a #/immobilisations/etat-neemba.
const ID_ETAT_NEEMBA = 'etat-neemba';
const EtatNeemba = () => {
  const { hasPermission } = useAuth();
  return (
    <div className="space-y-4">
      <a href={adresseCanonique(`#/${VUE_IMMOBILISATIONS}`)} className="text-sm font-semibold text-action-doux-texte hover:underline">← Immobilisations</a>
      <DocumentOfficielPeriode modele="ETAT-NEEMBA" titre="État contradictoire Neemba" unJour={false} siteObligatoire={false}
        peutGenerer={hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit')}
        description="Heures de marche des fiches validées, immobilisations par imputation, interventions demandées au loueur et factures du loueur contrôlées, engin par engin (engins loués du registre Flotte). Visa du chef de maintenance, puis signature du directeur général avec cachet physique." />
    </div>
  );
};

// D-180 : la declaration se fait par la fiche FIMM ; ancienne adresse de la
// declaration directe (#/immobilisations/nouveau) renvoyee vers la fiche.
const TEXTE_FIMM = "Les immobilisations se déclarent par la fiche d'immobilisation (FIMM) : Imprimer, puis Saisir une fiche. L'engin n'est arrêté qu'à la validation par une autre personne.";
const RenvoiImmobilisation = () => (
  <RenvoiFiche titre="Déclarer une immobilisation" texte={TEXTE_FIMM} saisir={routeSaisieRemise()}
    imprimer={{ libelle: 'Imprimer une fiche d\'immobilisation (FIMM)', vers: routeAction(VUE_IMMOBILISATIONS, 'fiche', 'imprimer') }}
    retour={{ libelle: 'Immobilisations', vers: adresseCanonique(`#/${VUE_IMMOBILISATIONS}`) }} />
);

// D-278 : une tuile par imputation ; les heures CBG et partagees ne sont jamais des heures du loueur.
const TUILES_IMPUTATION: Record<Imputation, string> = {
  loueur: 'Heures à la charge du loueur',
  exploitant: 'Heures à la charge de l\'exploitant',
  cbg: 'Heures imputables à CBG',
  partagee: 'Heures partagées (part à arbitrer au rapprochement)',
  a_determiner: 'Heures à imputer',
};

const moisCourant = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`;
};
const horodatage = (iso: string) =>
  new Date(iso).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' });

const ListeImmobilisations = () => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit');
  const [mois, setMois] = useState(moisCourant);
  const [engins, setEngins] = useState<Engin[] | null>(null);
  const [arretsOuverts, setArretsOuverts] = useState<string[] | null>(null);
  const [liste, setListe] = useState<Immobilisation[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const { du, au } = useMemo(() => bornesMois(mois), [mois]);

  const charger = useCallback(async () => {
    const [rE, rI, rO] = await Promise.all([
      supabase.from('vehicles').select('id, registration, status').order('registration'),
      supabase.from('immobilisations')
        .select('id, vehicle_id, debut, fin, cause, imputation, description, reference_loueur, statut')
        .neq('statut', 'annulee')
        .lt('debut', au.toISOString())
        .or(`fin.is.null,fin.gt.${du.toISOString()}`)
        .order('debut', { ascending: false }),
      supabase.from('immobilisations').select('vehicle_id').eq('statut', 'ouverte').lte('debut', new Date().toISOString()),
    ]);
    setEngins(rE.error ? null : ((rE.data ?? []) as Engin[]));
    setArretsOuverts(rO.error ? null : (rO.data ?? []).map((a) => a.vehicle_id as string));
    const problemes = [
      rE.error && `Parc indisponible : ${rE.error.message}`,
      rI.error && `Immobilisations indisponibles : ${rI.error.message}`,
      rO.error && `Arrêts en cours indisponibles : ${rO.error.message}`,
    ];
    setErreur(problemes.filter(Boolean).join(' · '));
    setListe(rI.error ? null : ((rI.data ?? []) as Immobilisation[]).filter((i) => i.statut !== 'annulee'));
    setHeure(new Date());
  }, [du, au]);

  useEffect(() => {
    charger();
    const minuterie = window.setInterval(charger, 60_000);
    return () => window.clearInterval(minuterie);
  }, [charger]);

  const maintenant = useMemo(() => heure ?? new Date(), [heure]);
  const immat = useMemo(() => new Map((engins ?? []).map((e) => [e.id, e.registration])), [engins]);
  const flotte = new Set((engins ?? []).filter((e) => e.status !== 'sold').map((e) => e.id));
  const nbArretes = new Set((arretsOuverts ?? []).filter((id) => flotte.has(id))).size;
  const heuresPhysiques = useMemo(() => heuresArretParEngin(liste ?? [], du, au, maintenant), [liste, du, au, maintenant]);
  const totaux = totalParImputation(liste ?? [], du, au, maintenant);
  const arretsParJour = Array.from({ length: new Date(du.getFullYear(), du.getMonth() + 1, 0).getDate() }, (_, index) => {
    const debut = new Date(du.getFullYear(), du.getMonth(), index + 1);
    const fin = new Date(du.getFullYear(), du.getMonth(), index + 2);
    const valeurs = heuresArretParEngin(liste ?? [], debut, fin, maintenant);
    return { libelle: new Intl.DateTimeFormat('fr-FR', { day: 'numeric', month: 'short' }).format(debut),
      valeur: [...valeurs.values()].reduce((total, heures) => total + heures, 0) };
  }).filter(({ valeur }) => valeur > 0);
  // D-278 : toutes les heures d'arret (CBG et partagees comprises) reduisent la disponibilite.
  const arretParc = [...flotte].reduce((total, id) => total + (heuresPhysiques.get(id) ?? 0), 0);
  const dispo = liste && engins ? disponibilite(arretParc, flotte.size, du, au, maintenant) : null;

  const parEngin = useMemo(
    () => [...heuresParEngin(liste ?? [], du, au, maintenant).entries()].sort((a, b) => (immat.get(a[0]) ?? '').localeCompare(immat.get(b[0]) ?? '')),
    [liste, du, au, maintenant, immat],
  );

  const colonnes = useMemo<ColonneListe<Immobilisation>[]>(() => [
    { id: 'engin', libelle: 'Engin', valeur: (i) => immat.get(i.vehicle_id) ?? 'Engin' },
    { id: 'debut', libelle: 'Début', valeur: (i) => i.debut, rendu: (i) => horodatage(i.debut) },
    { id: 'fin', libelle: 'Fin', valeur: (i) => i.fin, rendu: (i) => (i.fin ? horodatage(i.fin) : <span className="font-medium text-danger-texte">en cours</span>) },
    { id: 'duree', libelle: 'Durée (mois)', alignement: 'droite', valeur: (i) => Number(heuresDansPeriode(i, du, au, maintenant).toFixed(2)),
      rendu: (i) => formatDuree(heuresDansPeriode(i, du, au, maintenant)) },
    { id: 'cause', libelle: 'Cause', valeur: (i) => CAUSES[i.cause] ?? i.cause },
    { id: 'imputation', libelle: 'Imputation', valeur: (i) => libelleImputation(i.imputation, 'court'),
      rendu: (i) => <Puce teinte={teinteImputation(i.imputation)}>{libelleImputation(i.imputation, 'court')}</Puce> },
    { id: 'statut', libelle: 'Statut', valeur: (i) => STATUTS_IMMOBILISATION[i.statut]?.libelle ?? i.statut,
      rendu: (i) => <Puce teinte={STATUTS_IMMOBILISATION[i.statut]?.teinte ?? 'gris'}>{STATUTS_IMMOBILISATION[i.statut]?.libelle ?? i.statut}</Puce> },
    { id: 'description', libelle: 'Description', valeur: (i) => `${i.description}${i.reference_loueur ? ` · réf. ${i.reference_loueur}` : ''}` },
  ], [immat, du, au, maintenant]);

  const filtres = useMemo<FiltreListe<Immobilisation>[]>(() => [
    { id: 'statut', libelle: 'Statut', options: [{ valeur: 'ouverte', libelle: 'En cours' }, { valeur: 'cloturee', libelle: 'Clôturée' }], correspond: (i, v) => i.statut === v },
    { id: 'imputation', libelle: 'Imputation', options: IMPUTATIONS_ORDRE.map((k) => ({ valeur: k, libelle: IMPUTATIONS[k].libelle })), correspond: (i, v) => i.imputation === v },
    { id: 'cause', libelle: 'Cause', options: (Object.keys(CAUSES) as Cause[]).map((k) => ({ valeur: k, libelle: CAUSES[k] })), correspond: (i, v) => i.cause === v },
  ], []);

  const synthese = (
    <div className="space-y-4">
      <MentionFiche texte={TEXTE_FIMM} />
      <label className="flex items-center gap-2 text-sm font-medium text-texte-2">
        Mois
        <input type="month" value={mois} onChange={(e) => e.target.value && setMois(e.target.value)} aria-label="Mois" className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm" />
      </label>
      <section className="grid grid-cols-2 gap-3 lg:grid-cols-4" aria-label="Synthèse du mois">
        {[
          ['Engins arrêtés / parc visible', engins && arretsOuverts && flotte.size ? `${nbArretes} / ${flotte.size}` : '—'],
          ['Disponibilité du mois', dispo === null ? '—' : `${formatNombre(dispo, 1)} %`],
          ...IMPUTATIONS_ORDRE.map((k) => [TUILES_IMPUTATION[k], liste ? `${formatNombre(totaux[k], 1)} h` : '—']),
        ].map(([l, v]) => (
          <div key={l} className="rounded-2xl border border-bordure bg-surface p-4 shadow-carte">
            <p className="text-sm text-texte-3">{l}</p>
            <p className="text-2xl font-black text-texte">{v}</p>
          </div>
        ))}
      </section>
      {totaux.a_determiner > 0 && (
        <p className="rounded-lg bg-action-doux p-3 text-sm text-action-doux-texte">
          {formatNombre(totaux.a_determiner, 1)} h restent à imputer : à trancher avant le rapprochement des heures avec le loueur.
        </p>
      )}
      {totaux.partagee > 0 && (
        <p className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
          {formatNombre(totaux.partagee, 1)} h d'arrêt à imputation partagée : jamais comptées au loueur ; la part de chacun se décide au rapprochement des heures avec Neemba.
        </p>
      )}
      <div className="grid gap-3 xl:grid-cols-3">
      <BarresTableauDeBord titre="Répartition des heures déclarées" unite="h" anneau
        valeurs={liste?.length ? IMPUTATIONS_ORDRE.map((k) => ({ libelle: IMPUTATIONS[k].court, valeur: totaux[k] })) : []} />
      <BarresTableauDeBord titre="Évolution des heures d’immobilisation" unite="h" valeurs={arretsParJour} />
      <Panneau titre="Causes d’immobilisation du mois">
        <p className="mb-2 text-xs text-texte-3">Un même arrêt peut relever de plusieurs causes.</p>
        {!liste?.length ? <SansDonnees message="Aucune durée disponible" /> : (
          <ul className="divide-y divide-bordure">
            {Object.entries(CAUSES).map(([cause, libelle]) => {
              const heures = [...heuresArretParEngin(liste.filter((i) => i.cause === cause), du, au, maintenant).values()]
                .reduce((total, duree) => total + duree, 0);
              return <li key={cause} className="flex justify-between gap-3 py-2 text-sm">
                <span>{libelle}</span><strong className="whitespace-nowrap">{formatNombre(heures, 1)} h</strong>
              </li>;
            })}
          </ul>
        )}
      </Panneau>
      </div>
      <Panneau titre="Heures par engin">
        <p className="mb-2 text-xs text-texte-3">La durée physique compte les chevauchements une seule fois. Les colonnes d’imputation détaillent les heures déclarées par dossier.</p>
        {parEngin.length === 0 ? <SansDonnees message="Sans données" /> : (
          <table className={TABLEAU}>
            <thead>
              <tr className="border-b border-bordure text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Engin</th>
                <th className={`${ENTETE_COLONNE} text-right`}>Arrêt physique</th>
                {IMPUTATIONS_ORDRE.map((k) => <th key={k} className={`${ENTETE_COLONNE} text-right`}>{IMPUTATIONS[k].court}</th>)}
              </tr>
            </thead>
            <tbody>
              {parEngin.map(([id, l]) => (
                <tr key={id} className={LIGNE_TABLEAU}>
                  <td className={`${CELLULE} font-semibold text-texte`}>{immat.get(id) ?? '—'}</td>
                  <td className={`${CELLULE} text-right`}>{formatNombre(heuresPhysiques.get(id) ?? 0, 1)} h</td>
                  {IMPUTATIONS_ORDRE.map((k) => <td key={k} className={`${CELLULE} text-right`}>{formatNombre(l[k], 1)} h</td>)}
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Panneau>
    </div>
  );

  return (
    <PageListe
      vue={VUE_IMMOBILISATIONS}
      titre="Immobilisations"
      sousTitre="Engins loués à Neemba : arrêts, durée et imputation (loueur, exploitant, CBG, partagée ou à déterminer)"
      aide={<AideEcran vue="immobilisations" />}
      lignes={liste}
      erreur={erreur}
      colonnes={colonnes}
      filtres={filtres}
      placeholderRecherche="Rechercher un engin, une description, une référence..."
      cle={(i) => i.id}
      libelleOuverture={(i) => `Fiche ${immat.get(i.vehicle_id) ?? 'engin'} du ${horodatage(i.debut)}`}
      synthese={synthese}
      actions={peutEcrire && (
        <div className="flex flex-wrap gap-2">
          <a href={routeAction(VUE_IMMOBILISATIONS, 'fiche', 'imprimer')} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-4 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2">
            <Printer className="h-4 w-4" /> Imprimer une fiche d'immobilisation
          </a>
          <a href={adresseCanonique(`#/${VUE_IMMOBILISATIONS}/${ID_ETAT_NEEMBA}`)} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-4 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2">
            État contradictoire Neemba
          </a>
          <a href={routeSaisieRemise()} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-4 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2">
            Saisir une fiche
          </a>
        </div>
      )}
      nomExport={`immobilisations-${mois}`}
      vide={{ message: 'Aucun arrêt ce mois-ci', detail: 'Aucune immobilisation visible sur la période.' }}
      onActualiser={charger}
      provenance={<Provenance source="Registre des engins visibles hors réformés et immobilisations déclarées. Disponibilité = 1 − heures d’arrêt physique sans chevauchement / (parc visible × heures écoulées du mois)." heure={heure} />}
    />
  );
};
