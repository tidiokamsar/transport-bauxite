import { useEffect, useState, type ReactNode } from 'react';
import { QrCode } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { EtatOperationnelDetaille } from '../Carte/EtatOperationnel';
import { LIBELLES_STATUT_FLOTTE, formaterDepuis, libelleMotifEtat, type EtatCalcule } from '../Carte/carte';
import { VUE_APPAREILS, libelleType, statutAppareil } from '../Appareils/appareils';
import { STATUTS_ORDRE, TEINTE_STATUT_ORDRE, TYPES_ORDRE, VUE_ORDRES } from '../Maintenance/ordres';
import { SvgQr } from '../Scan/EtiquettesQr';
import { cheminFichePneu, contenuQr, routeEtiquettesEngins } from '../Scan/codesScan';
import { Chargement, MessageErreur } from '../ui/Etats';
import { Relation } from '../ui/PageDetail';
import { Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { lireAvecDroit, type Lecture } from '../ui/lecture';
import { routeDetail } from '../ui/routeur';
import { VUE_VEHICULES } from './flotte';

// Dossier d'un engin (lot R1, D-277) : etat operationnel calcule par le
// serveur (etat_operationnel_engin), pneus montes, tare de reference
// validee, traceur GPS associe, ordres de travail recents et etiquette QR
// (D-219, D-233). Lectures seules par le client Supabase (RLS du serveur) ;
// chaque section a ses etats de chargement, d'erreur (droit refuse = « Pas de
// droit de lecture ») et vide (« Sans données »). Une donnee absente est
// affichee « non renseigné », jamais devinee. Limite : une politique RLS qui
// filtre rend une liste vide, affichee « Sans données ».

interface PneuMonte { id: string; vehicle_id: string | null; status: string; code_sigtb: string | null; numero_serie: string | null; tire_number: string | null; position: string | null; dimension: string | null }
interface Tare { id: string; vehicle_id: string; tare_tonnes: number | string; tracteur_id: string | null; remorque_id: string | null; statut: string; valide_le: string | null }
interface Association { id: string; appareil_id: string; vehicle_id: string; type_appareil: string | null; debut: string; fin: string | null }
interface Appareil { id: string; device_id: string | null; type_appareil: string | null; statut: string | null; derniere_communication: string | null }
interface Ordre { id: string; vehicle_id: string | null; work_order_number: string | null; title: string | null; maintenance_type: string | null; status: string; request_date: string | null; completion_date: string | null }

const LIMITE_PNEUS = 100;
const LIMITE_ORDRES = 10;
const NR = 'non renseigné';
const attente = <T,>(): Lecture<T> => ({ lignes: null, erreur: '' });
const jour = (d: string | null) => (d ? new Date(d.length === 10 ? `${d}T00:00:00` : d).toLocaleDateString('fr-FR') : 'non renseignée');

/** Ce que fait l'utilisateur quand l'etat calcule bloque (messages des gardes D-277). */
const QUE_FAIRE: Record<string, string> = {
  bloque_hse: 'Affectation (voyage du jour ou à venir) et départ refusés par le serveur : lever le défaut bloquant (section « Défauts ouverts ») ou remettre le pneu en service.',
  statut_absent: 'Affectation refusée par le serveur (voyage du jour ou à venir) : renseigner le statut de flotte du camion.',
  rotations_multiples: 'Plusieurs rotations ouvertes : clore ou annuler celle qui est restée ouverte. L’affectation n’est pas refusée par le serveur, mais le Dispatch ne recommande pas ce camion.',
  en_attente: 'Un arrêt déclaré est ouvert : le clore avant d’engager l’engin.',
};
const queFaire = (e: EtatCalcule) => (e.motif && QUE_FAIRE[e.motif]) || (e.etat && QUE_FAIRE[e.etat]) || null;

/** Section du dossier : chargement, erreur, vide, puis contenu. */
const Bloc = <T,>({ titre, lecture, vide, source, heure, action, children }: {
  titre: string; lecture: Lecture<T>; vide: string; source: string; heure: Date | null; action?: ReactNode; children: (lignes: T[]) => ReactNode;
}) => (
  <section aria-label={titre} className="rounded-xl border border-bordure bg-surface p-4 shadow-carte sm:p-5">
    <header className="mb-3 flex flex-wrap items-center justify-between gap-2"><h2 className="font-semibold text-texte">{titre}</h2>{action}</header>
    {lecture.erreur ? <MessageErreur>{lecture.erreur}</MessageErreur>
      : lecture.lignes === null ? <Chargement className="justify-start py-2" />
        : lecture.lignes.length === 0 ? <SansDonnees message="Sans données" detail={vide} />
          : children(lecture.lignes)}
    <Provenance source={source} heure={heure} />
  </section>
);

const Champ = ({ libelle, children }: { libelle: string; children: ReactNode }) => (
  <div><dt className="text-texte-3">{libelle}</dt><dd className="mt-0.5 font-medium text-texte">{children}</dd></div>
);

/** Etat operationnel calcule (D-277), en tete de la fiche, distinct du statut administratif. */
export const EtatOperationnelEngin = ({ vehicleId, statutFlotte }: { vehicleId: string; statutFlotte: string | null }) => {
  const [l, setL] = useState<Lecture<EtatCalcule>>(attente);
  const [heure, setHeure] = useState<Date | null>(null);
  useEffect(() => {
    let actif = true;
    setL(attente());
    lireAvecDroit<EtatCalcule>(supabase.rpc('etat_operationnel_engin', { p_vehicle: vehicleId }), 'état opérationnel').then((r) => {
      if (!actif) return;
      setL(r);
      setHeure(new Date());
    });
    return () => { actif = false; };
  }, [vehicleId]);

  return (
    <Bloc titre="État opérationnel" lecture={l} heure={heure}
      vide="Le serveur ne rend aucun état pour cet engin : hors de votre périmètre de site, ou compte sans droit de lecture des engins."
      source="etat_operationnel_engin (D-277) : immobilisations, défauts bloquants, pneus critiques si le réglage l’exige, arrêts, rotations, postes, voyages affectés, statut de flotte ; aucune donnée GPS">
      {([e]) => (
        <>
          <p className="mb-3 text-xs text-texte-3">Calculé par le serveur à chaque lecture. Ce n’est pas le statut administratif de la flotte, affiché à part.</p>
          <dl className="grid gap-3 text-sm sm:grid-cols-2 lg:grid-cols-4">
            <Champ libelle="État calculé"><EtatOperationnelDetaille etat={e.etat} /></Champ>
            <Champ libelle="Motif">{libelleMotifEtat(e.motif) ?? (e.etat === 'disponible' ? 'aucun (disponible)' : 'non fourni')}</Champ>
            <Champ libelle="Depuis">{formaterDepuis(e.depuis)}</Champ>
            <Champ libelle="Statut administratif (flotte)">{statutFlotte ? LIBELLES_STATUT_FLOTTE[statutFlotte] ?? statutFlotte : NR}</Champ>
          </dl>
          {queFaire(e) && <p role="note" className="mt-3 rounded-lg bg-attention-doux p-2 text-xs text-attention-texte">{queFaire(e)}</p>}
        </>
      )}
    </Bloc>
  );
};

/** Pneus montes, tare validee, traceur, maintenance et etiquette QR de l'engin. */
export const DossierEngin = ({ vehicleId, immatriculation, reforme }: { vehicleId: string; immatriculation: string | null; reforme: boolean }) => {
  const [pneus, setPneus] = useState<Lecture<PneuMonte>>(attente);
  const [tares, setTares] = useState<Lecture<Tare>>(attente);
  const [immats, setImmats] = useState<Map<string, string>>(new Map());
  const [associations, setAssociations] = useState<Lecture<Association>>(attente);
  const [appareils, setAppareils] = useState<Lecture<Appareil>>(attente);
  const [ordres, setOrdres] = useState<Lecture<Ordre>>(attente);
  const [heure, setHeure] = useState<Date | null>(null);

  useEffect(() => {
    let actif = true;
    // Reponse reverifiee ligne a ligne (engin, statut) : jamais une ligne d'un autre engin.
    const garder = <T,>(r: Lecture<T>, f: (x: T) => boolean): Lecture<T> => ({ lignes: r.lignes && r.lignes.filter(f), erreur: r.erreur });
    lireAvecDroit<PneuMonte>(supabase.from('tires').select('id, vehicle_id, status, code_sigtb, numero_serie, tire_number, position, dimension')
      .eq('vehicle_id', vehicleId).eq('status', 'active').order('position').limit(LIMITE_PNEUS), 'pneus montés')
      .then((r) => { if (actif) setPneus(garder(r, (p) => p.vehicle_id === vehicleId && p.status === 'active')); });
    lireAvecDroit<Tare>(supabase.from('tare_references').select('id, vehicle_id, tare_tonnes, tracteur_id, remorque_id, statut, valide_le')
      .eq('vehicle_id', vehicleId).eq('statut', 'validee'), 'tare de référence').then(async (r) => {
      const t = garder(r, (x) => x.vehicle_id === vehicleId && x.statut === 'validee');
      if (!actif) return;
      setTares(t);
      const ids = [...new Set((t.lignes ?? []).flatMap((x) => [x.tracteur_id, x.remorque_id]).filter((x): x is string => Boolean(x)))];
      if (!ids.length) return;
      const { data } = await supabase.from('vehicles').select('id, registration').in('id', ids);
      if (actif) setImmats(new Map(((data ?? []) as { id: string; registration: string }[]).map((x) => [x.id, x.registration])));
    });
    lireAvecDroit<Association>(supabase.from('appareils_associations').select('id, appareil_id, vehicle_id, type_appareil, debut, fin')
      .eq('vehicle_id', vehicleId).is('fin', null), 'traceur associé').then(async (r) => {
      const a = garder(r, (x) => x.vehicle_id === vehicleId && x.fin === null);
      if (!actif) return;
      setAssociations(a);
      const ids = [...new Set((a.lignes ?? []).map((x) => x.appareil_id))];
      // Colonnes accordees de iot_devices seulement (jamais de colonne secrete).
      const d = ids.length ? await lireAvecDroit<Appareil>(supabase.from('iot_devices')
        .select('id, device_id, type_appareil, statut, derniere_communication').in('id', ids), 'appareils') : { lignes: [], erreur: '' };
      if (actif) setAppareils(d);
    });
    lireAvecDroit<Ordre>(supabase.from('maintenance_orders').select('id, vehicle_id, work_order_number, title, maintenance_type, status, request_date, completion_date')
      .eq('vehicle_id', vehicleId).order('request_date', { ascending: false }).limit(LIMITE_ORDRES), 'ordres de travail').then((r) => {
      if (!actif) return;
      setOrdres(garder(r, (o) => o.vehicle_id === vehicleId));
      setHeure(new Date());
    });
    return () => { actif = false; };
  }, [vehicleId]);

  const adresse = immatriculation?.trim() ? contenuQr(window.location.origin, 'engin', vehicleId) : null;

  return (
    <div className="grid gap-4 lg:grid-cols-2">
      <Relation titre="Pneus montés" lignes={pneus.lignes} erreur={pneus.erreur} cle={(p) => p.id} lien={(p) => cheminFichePneu(p.id)}
        vide="Sans données : aucun pneu monté enregistré sur cet engin" limite={LIMITE_PNEUS} note="Source : tires (pneus au statut monté) ; montage et démontage dans Pneus."
        colonnes={[{ libelle: 'Code SIGTB', valeur: (p) => p.code_sigtb ?? NR }, { libelle: 'Position', valeur: (p) => p.position ?? NR },
          { libelle: 'N° de série', valeur: (p) => p.numero_serie ?? NR }, { libelle: 'N° pneu', valeur: (p) => p.tire_number ?? NR },
          { libelle: 'Dimension', valeur: (p) => p.dimension ?? NR }]} />

      <Bloc titre="Tare de référence" lecture={tares} heure={heure} source="tare_references (statut validée, D-095)"
        vide="Aucune tare validée : la proposer puis la faire valider dans l’onglet « Tare de référence »."
        action={<a href={routeDetail(VUE_VEHICULES, vehicleId, 'tare')} className="text-sm text-info-texte underline">Onglet Tare de référence</a>}>
        {(lignes) => (
          <ul className="space-y-2 text-sm">{lignes.map((t) => (
            <li key={t.id}>
              <span className="text-lg font-black text-texte">{Number(t.tare_tonnes).toLocaleString('fr-FR', { maximumFractionDigits: 3 })} t</span>
              <span className="block text-xs text-texte-3">Validée le {formaterDepuis(t.valide_le)}</span>
              {t.tracteur_id && <span className="block text-xs text-texte-2">Tracteur : {immats.get(t.tracteur_id) ?? 'immatriculation non lisible'}</span>}
              {t.remorque_id && <span className="block text-xs text-texte-2">Remorque : {immats.get(t.remorque_id) ?? 'immatriculation non lisible'}</span>}
            </li>))}
          </ul>
        )}
      </Bloc>

      <Bloc titre="Traceur GPS" lecture={associations} heure={heure} source="appareils_associations (association ouverte) et iot_devices (identifiant, type, dernière communication)"
        vide="Aucun traceur ni boîtier associé à cet engin (association dans Appareils).">
        {(lignes) => (
          <>
            {appareils.erreur && <MessageErreur className="mb-2">{appareils.erreur}</MessageErreur>}
            <ul className="divide-y divide-bordure text-sm">{lignes.map((a) => {
              const d = appareils.lignes?.find((x) => x.id === a.appareil_id) ?? null;
              const type = d?.type_appareil ?? a.type_appareil;
              return (
                <li key={a.id} className="py-2">
                  <dl className="grid gap-2 sm:grid-cols-2">
                    <Champ libelle="Identifiant"><a href={routeDetail(VUE_APPAREILS, a.appareil_id)} className="text-info-texte underline">{d?.device_id ?? NR}</a></Champ>
                    <Champ libelle="Type">{type ? libelleType(type) : NR}</Champ>
                    <Champ libelle="Associé depuis">{formaterDepuis(a.debut)}</Champ>
                    <Champ libelle="Dernière communication">{d?.derniere_communication ? formaterDepuis(d.derniere_communication) : NR}</Champ>
                    <Champ libelle="Statut de l’appareil">{d?.statut ? statutAppareil(d.statut).libelle : NR}</Champ>
                  </dl>
                </li>
              );
            })}</ul>
          </>
        )}
      </Bloc>

      <Relation titre="Maintenance (ordres de travail récents)" lignes={ordres.lignes} erreur={ordres.erreur} cle={(o) => o.id} lien={(o) => routeDetail(VUE_ORDRES, o.id)}
        vide="Sans données : aucun ordre de travail pour cet engin" limite={LIMITE_ORDRES} note="Source : maintenance_orders (les plus récents par date de demande)."
        colonnes={[{ libelle: 'Ordre', valeur: (o) => o.work_order_number ?? 'sans numéro' }, { libelle: 'Titre', valeur: (o) => o.title ?? NR },
          { libelle: 'Type', valeur: (o) => (o.maintenance_type ? TYPES_ORDRE[o.maintenance_type] ?? o.maintenance_type : NR) },
          { libelle: 'Statut', valeur: (o) => <Puce teinte={TEINTE_STATUT_ORDRE[o.status] ?? 'gris'}>{STATUTS_ORDRE[o.status] ?? o.status}</Puce> },
          { libelle: 'Demandé le', valeur: (o) => jour(o.request_date) }, { libelle: 'Terminé le', valeur: (o) => jour(o.completion_date) }]} />

      <section aria-label="Étiquette QR" className="rounded-xl border border-bordure bg-surface p-4 shadow-carte sm:p-5">
        <h2 className="mb-3 font-semibold text-texte">Étiquette QR</h2>
        {!adresse ? <SansDonnees message="Sans données" detail="Engin sans immatriculation : aucune étiquette." /> : (
          <div className="flex flex-wrap items-center gap-4">
            <SvgQr contenu={adresse} tailleMm={24} />
            <div className="min-w-0 space-y-1">
              <p className="font-mono text-lg font-bold text-texte">{immatriculation}</p>
              <p className="break-all text-xs text-texte-3">{adresse}</p>
              {reforme ? <p className="text-xs text-texte-3">Engin réformé : aucune étiquette à imprimer.</p>
                : <a href={routeEtiquettesEngins(vehicleId)} className="inline-flex items-center gap-1 text-sm font-semibold text-info-texte underline"><QrCode className="h-4 w-4" aria-hidden="true" /> Imprimer l’étiquette QR</a>}
            </div>
          </div>
        )}
        <Provenance source="adresse stable de la fiche de l’engin (D-219, D-233) et immatriculation du registre" />
      </section>
    </div>
  );
};
