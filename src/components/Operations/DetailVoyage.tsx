import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Historique } from '../ui/Historique';
import { Informations, OngletPieces, PageDetail, Relation, type ActionPage } from '../ui/PageDetail';
import { Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { lire, trouver } from '../ui/lecture';
import { adresseCanonique, routeAction, routeDetail, routeListe, useRoute } from '../ui/routeur';
import { AVEC_PESEE, ETATS, LIVRES_SANS_TICKET, PHASES, actionsPossibles, estEtat, phaseDe } from '../Trips/cycle';
import { JustificationsFiche } from './JustificationFiche';
import { VoyageSuivant } from '../Trips/VoyageSuivant';
import { JournalMetier } from './JournalMetier';
import { IndicesGeoVoyage } from './IndicesGeoVoyage';
import { ListePieces } from '../ui/PiecesJointes';
import { formatNombre } from '../Dashboard/indicateurs';
import { TonnageVerite, ValeurVerite } from '../ui/Verite';
import { natureKmDossier, veriteKilometrage } from '../ui/niveauxVerite';
import { IncidentVoyage } from '../Trips/IncidentVoyage';
import { EtapesDeclarees } from '../Trips/EtapesDeclarees';
import { ConsignesChauffeur } from '../Trips/ConsignesChauffeur';
import { MessagesVoyage } from '../Trips/MessagesVoyage';
import { ChargeVoyage } from './ChargeVoyage';
import { DossierRotation } from '../Trips/DossierRotation';
import { StatutAdministratifVoyage } from '../Trips/StatutAdministratifVoyage';
import { EcartsRotationVoyage } from '../Trips/EcartsRotation';
import { DossierTransversal, LienModule } from './DossierTransversal';
import { DocumentsVoyage } from '../Documents/DocumentsVoyage';
import { FichesVoyage } from '../Fiches/FichesVoyage';
import { FichesLiees } from '../Fiches/FichesLiees';
import { LienFiche } from '../Fiches/socle/LienFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { COLONNES_VOYAGE, type Voyage } from '../Trips/types';
import { TexteErreur } from '../ui/Etats';
import { ETATS_ADMIS, routeOperation } from '../OperationsRapides/operationsRapides';
import {
  COLONNES_JOURNAL, FAMILLES, RESULTATS, SOURCES, STATUTS, avecContexte, contexteDepuisRequete, deFamille, estSuspendu,
  estVerifiable, fichesDuJournal, historiqueDepuisJournal, syntheseControles, trierChronologie, type Controle, type LigneJournal,
} from './journal';

// Fiche operationnelle du voyage (D-088) : route #/trips/<id>, ouverte depuis
// Dispatch, Voyages & Rotations, Fiches terrain et le journal des operations.
// Tout est lu dans les tables sources par la vue v_journal_voyage (droits et
// perimetre du lecteur) et par controles_voyage ; aucune copie du voyage.

export const VUE_VOYAGES = 'trips';

// D-149 (I6) : km_start et km_end ne sont plus lus (aucun ecrivain) ; le
// kilometrage vient des releves de compteur (dossier_rotation).
export type VoyageDetail = Voyage & { shift_sequence?: number | null; estimated_distance_km?: number | null };

interface TonnageVoyage { tonnes_provisoires: number | null; tonnes_retenues: number | null; statut_ligne: string | null; retenu_lisible: boolean; source_tonnage: string }
interface Kilometrage { km_parcourus: number | null; source: string; nb_releves: number }
interface DistanceValidee { validee_charge_km: number; validee_retour_km: number | null; valide_le: string }

interface Nom { id: string; libelle: string }

const dt = (v: string | null | undefined) => (v ? new Date(v).toLocaleString('fr-FR') : null);
const num = (v: unknown) => (typeof v === 'number' ? v.toLocaleString('fr-FR') : typeof v === 'string' && v !== '' ? v : '—');

export const StatutEvt = ({ statut }: { statut: string }) => {
  const s = STATUTS[statut];
  return <Puce teinte={s?.teinte ?? 'gris'}>{s?.libelle ?? statut}</Puce>;
};

/** Tableau d'evenements du journal ; lien de verification si permis. */
export const TableJournal = ({ lignes, vide, verifier }: { lignes: LigneJournal[] | null; vide: string; verifier?: (l: LigneJournal) => string | null }) => (
  <Relation<LigneJournal>
    titre="Événements"
    lignes={lignes}
    vide={vide}
    cle={(l) => l.id}
    colonnes={[
      { libelle: 'Événement', valeur: (l) => <span className={l.annule ? 'line-through' : ''}>{l.libelle}</span> },
      { libelle: 'Opération', valeur: (l) => dt(l.date_operation) ?? 'Non renseignée' },
      { libelle: 'Saisie', valeur: (l) => dt(l.date_saisie) },
      { libelle: 'Source', valeur: (l) => SOURCES[l.source] ?? l.source },
      { libelle: 'Justificatif', valeur: (l) => l.justificatif ?? '—' },
      { libelle: 'Statut', valeur: (l) => <StatutEvt statut={l.statut} /> },
      { libelle: 'Corrige', valeur: (l) => (l.corrige_ref ? <code className="text-xs">{l.corrige_ref.split(':')[0]}</code> : '—') },
      { libelle: 'Action', valeur: (l) => { const v = verifier?.(l); return v ? <a href={v} className="text-lien hover:underline">Vérifier</a> : '—'; } },
    ]}
    note="Historique unique du voyage : chaque ligne vient de son enregistrement d'origine, sans recopie. Une correction est une nouvelle ligne qui cite la précédente."
  />
);

export const DetailVoyage = ({ id }: { id: string }) => {
  const { hasPermission } = useAuth();
  const route = useRoute();
  const contexte = contexteDepuisRequete(route.requete);
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const [voyage, setVoyage] = useState<VoyageDetail | null>(null);
  const [erreur, setErreur] = useState('');
  const [chargement, setChargement] = useState(true);
  const [journal, setJournal] = useState<LigneJournal[] | null>(null);
  const [erreurJournal, setErreurJournal] = useState('');
  const [controles, setControles] = useState<Controle[] | null>(null);
  const [erreurControles, setErreurControles] = useState('');
  const [noms, setNoms] = useState<{ vehicule: Nom[]; chauffeur: Nom[]; site: Nom[]; shift: Nom[] }>({ vehicule: [], chauffeur: [], site: [], shift: [] });
  const [ticket, setTicket] = useState<{ id: string; ticket: string; net: number } | null | undefined>(undefined);
  const [fr, setFr] = useState<{ fiche_id: string; numero: string; etat: string } | null>(null);
  const [heure, setHeure] = useState<Date | null>(null);
  const [tonnage, setTonnage] = useState<TonnageVoyage | null | undefined>(undefined);
  const [km, setKm] = useState<Kilometrage | null | undefined>(undefined);
  const [kmValide, setKmValide] = useState<DistanceValidee | null | undefined>(undefined);

  const charger = useCallback(async () => {
    const r = await lire<VoyageDetail>(supabase.from('trips').select(`${COLONNES_VOYAGE}, shift_sequence, estimated_distance_km`).eq('id', id), 'voyage');
    const v = trouver(r.lignes, id);
    setVoyage(v);
    setErreur(r.erreur);
    setChargement(false);
    const j = await lire<LigneJournal>(supabase.from('v_journal_voyage').select(COLONNES_JOURNAL).eq('trip_id', id), 'journal du voyage');
    setJournal(j.lignes ? trierChronologie(j.lignes.filter((l) => l.trip_id === id)) : null);
    setErreurJournal(j.erreur);
    const tk = await supabase.from('v_tickets_pesee_cbg_effectifs').select('id, ticket, net').eq('trip_id', id).maybeSingle();
    setTicket(tk.error ? undefined : tk.data ? { id: tk.data.id as string, ticket: tk.data.ticket as string, net: Number(tk.data.net) } : null);
    const rf = await supabase.from('v_voyages_fiches').select('fiche_id, numero, etat').eq('trip_id', id).maybeSingle();
    setFr(rf.error ? null : (rf.data as { fiche_id: string; numero: string; etat: string } | null));
    const [tg, dr, dv] = await Promise.all([
      supabase.from('v_tonnage_voyages').select('tonnes_provisoires, tonnes_retenues, statut_ligne, retenu_lisible, source_tonnage').eq('trip_id', id).maybeSingle(),
      supabase.rpc('dossier_rotation', { p_trip: id }),
      // Distance validee par une autre personne (D-043), derniere version.
      supabase.from('v_distances_voyage').select('validee_charge_km, validee_retour_km, valide_le').eq('trip_id', id).maybeSingle(),
    ]);
    setKmValide(dv.error ? undefined : ((dv.data ?? null) as DistanceValidee | null));
    setTonnage(tg.error ? undefined : ((tg.data ?? null) as TonnageVoyage | null));
    setKm(dr.error ? undefined : (((dr.data as { kilometrage?: Kilometrage } | null)?.kilometrage) ?? null));
    const c = await supabase.rpc('controles_voyage', { p_trip_id: id });
    setControles(c.error ? null : ((c.data ?? []) as Controle[]));
    setErreurControles(c.error ? `Contrôles indisponibles : ${c.error.message}` : '');
    setHeure(new Date());
  }, [id]);

  useEffect(() => {
    charger();
    Promise.all([
      supabase.from('vehicles').select('id, registration'),
      supabase.from('drivers').select('id, name'),
      supabase.from('sites').select('id, name'),
      supabase.from('work_shifts').select('id, display_name'),
    ]).then(([v, d, s, w]) => setNoms({
      vehicule: ((v.data ?? []) as { id: string; registration: string }[]).map((x) => ({ id: x.id, libelle: x.registration })),
      chauffeur: ((d.data ?? []) as { id: string; name: string }[]).map((x) => ({ id: x.id, libelle: x.name })),
      site: ((s.data ?? []) as { id: string; name: string }[]).map((x) => ({ id: x.id, libelle: x.name })),
      shift: ((w.data ?? []) as { id: string; display_name: string }[]).map((x) => ({ id: x.id, libelle: x.display_name })),
    }));
  }, [charger]);

  const nom = (liste: Nom[], cle: unknown) => (typeof cle === 'string' ? liste.find((n) => n.id === cle)?.libelle ?? null : null);
  // Lien vers la fiche de l'engin ou du chauffeur, seulement avec le droit de lecture du module (D-149).
  const lienEngin = (vue: string, cle: string | null | undefined, libelle: string | null) =>
    (cle && libelle ? <LienModule key={`${vue}-${cle}`} vue={vue} href={routeDetail(vue, cle)}>{libelle}</LienModule> : libelle);
  const lignes = useMemo(() => journal ?? [], [journal]);
  const suspendu = estSuspendu(lignes);
  const etat = voyage?.etat ?? null;
  const termine = !!etat && ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'CANCELLED', 'REJECTED'].includes(etat);
  const verifier = (l: LigneJournal) => (peutEcrire && estVerifiable(l) ? `${routeAction(VUE_VOYAGES, id, 'verifier')}?evenement=${encodeURIComponent(l.id)}` : null);
  const libelles = voyage ? {
    camion: nom(noms.vehicule, voyage.vehicle_id) ?? '—',
    chauffeur: nom(noms.chauffeur, voyage.driver_id) ?? '—',
    chargeuse: nom(noms.vehicule, voyage.loader_vehicle_id) ?? '—',
    origine: nom(noms.site, voyage.departure_site_id) ?? '—',
    destination: nom(noms.site, voyage.arrival_site_id) ?? '—',
    shift: nom(noms.shift, voyage.shift_id) ?? '—',
  } : null;
  const ctx = { ...contexte, date: contexte.date ?? voyage?.planned_date, voyage: id, camion: contexte.camion ?? voyage?.vehicle_id ?? undefined, chauffeur: contexte.chauffeur ?? voyage?.driver_id ?? undefined };

  const actions: ActionPage[] = [
    { id: 'suspendre', libelle: 'Suspendre', visible: peutEcrire && !!voyage && !suspendu && !termine, vers: routeAction(VUE_VOYAGES, id, 'suspendre'), ton: 'danger' },
    { id: 'reprendre', libelle: 'Reprendre', visible: peutEcrire && suspendu, vers: routeAction(VUE_VOYAGES, id, 'reprendre'), ton: 'principal' },
    { id: 'dispatch', libelle: 'Voir dans Dispatch', visible: hasPermission('trips', 'view'), vers: avecContexte(adresseCanonique('#/dispatch'), ctx) },
    // D-179 : FER preremplie depuis le voyage (le voyage n'est jamais corrige par la fiche).
    { id: 'ecart', libelle: 'Signaler un écart (FER)', visible: peutEcrire && !!voyage, vers: routeAction(VUE_VOYAGES, id, 'ecart') },
    { id: 'fiches', libelle: 'Fiches du voyage', visible: hasPermission('trips', 'view'), vers: routeDetail(VUE_VOYAGES, id, 'fiches_metiers') },
  ];
  const possibles = estEtat(etat) ? actionsPossibles(etat) : { normales: [], exceptions: [] };
  // D-138 : aucune pesee KOGON ; le ticket se note sur la FR, le poids vient du releve CBG.
  const etapes = [...possibles.normales.filter((e) => !AVEC_PESEE.includes(e)).map((e) => ({ e, exception: false })),
    ...possibles.exceptions.map((e) => ({ e, exception: true }))];
  const synth = syntheseControles(controles ?? []);
  const ph = etat ? PHASES[phaseDe(etat)] : null;
  const affectations = deFamille(lignes, FAMILLES.affectations);
  const fiches = fichesDuJournal(deFamille(lignes, FAMILLES.fiches));

  return (
    <>
      <PageDetail
        vue={VUE_VOYAGES}
        module="Voyages & Rotations"
        reference={voyage?.reference ?? 'Voyage'}
        titre={voyage ? `Voyage ${voyage.reference}` : undefined}
        statut={voyage && ph ? { libelle: `${estEtat(etat) ? ETATS[etat].libelle : etat}${suspendu ? ' (suspendu)' : ''}`, teinte: suspendu ? 'rouge' : ph.teinte } : null}
        resume={libelles ? <>{libelles.origine} → {libelles.destination} · {voyage?.planned_date} · camion {libelles.camion} · chauffeur {libelles.chauffeur}
          <StatutAdministratifVoyage tripId={id} vehiculeId={voyage?.vehicle_id} ficheId={fr?.fiche_id} /></> : null}
        actions={actions}
        chargement={chargement}
        erreur={erreur}
        introuvable={!chargement && !erreur && !voyage}
        onglets={[
          {
            id: 'synthese', libelle: 'Synthèse', contenu: voyage && libelles && (
              <div className="space-y-4">
                {/* Lot S3 (D-262 proposee) : l'action principale d'abord (audit : a 1,3 ecran sur telephone). */}
                {peutEcrire && !suspendu && etapes.length > 0 && (
                  <section aria-label="Étape suivante" className="rounded-2xl border border-bordure bg-surface p-4 shadow-carte">
                    <h2 className="mb-2 text-sm font-semibold text-texte-2">Étape suivante</h2>
                    <div className="flex flex-wrap gap-2">
                      {etapes.map(({ e, exception }) => (
                        <a key={e} href={`${routeAction(VUE_VOYAGES, id, 'etape')}?vers=${e}`}
                          className={`inline-flex min-h-11 items-center rounded-lg px-3 py-2 text-sm font-semibold ${exception ? 'bg-danger-doux text-danger-texte hover:bg-danger-doux/70' : 'bg-action-doux text-action-doux-texte hover:bg-action-doux/70'}`}>
                          {ETATS[e].action}
                        </a>
                      ))}
                    </div>
                    {/* Lot S3 (D-262 proposee) : toutes les etapes du chargement ou du dechargement, photo comprise, sur un ecran. */}
                    {estEtat(etat) && (['chargement', 'dechargement'] as const).filter((op) => ETATS_ADMIS[op].includes(etat)).map((op) => (
                      <a key={op} href={routeOperation(op, { camion: voyage.vehicle_id, voyage: id })} className="mt-2 inline-flex min-h-11 items-center text-sm font-semibold text-lien underline">
                        {op === 'chargement' ? 'Tout le chargement sur un écran, avec la photo' : 'Tout le déchargement sur un écran, avec la photo du ticket'}
                      </a>
                    ))}
                  </section>
                )}
                {/* D-213 : etapes declarees par la tablette du camion, a confirmer ou rejeter. */}
                <EtapesDeclarees tripId={id} onModifie={charger} masquerSiVide />
                {/* D-215 : consignes du dispatch vers la tablette du camion, lu / non lu. */}
                <ConsignesChauffeur tripId={id} peutEcrire={peutEcrire && !termine} />
                {/* D-234 : messages courts predefinis envoyes par la tablette du camion. */}
                <MessagesVoyage tripId={id} />
                {/* D-234 : charge de la rotation (retenu D-256) contre la charge cible de l'engin. */}
                {estEtat(etat) && ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED'].includes(etat) && <ChargeVoyage tripId={id} />}
                {/* Comment se remplit le bloc Execution (demande du proprietaire, 2026-11-24) : chaque
                    champ vient d'un geste precis, jamais saisi a la main ici. */}
                {estEtat(etat) && !['DELIVERED', 'ACCEPTED', 'CLOSED', 'CANCELLED'].includes(etat) && (
                  <section aria-label="Compléter l'exécution" className="rounded-2xl border border-bordure bg-surface p-4 text-sm shadow-carte">
                    <h2 className="mb-2 text-sm font-semibold text-texte-2">Compléter l'exécution</h2>
                    <ol className="list-decimal space-y-1 pl-5 text-texte-2">
                      <li><b>Départ et arrivée réels</b> : cliquer l'étape suivante ci-dessus à chaque étape (arrivée au chargement, chargement, départ, arrivée, déchargement) ; l'heure est prise au clic.</li>
                      <li><b>Kilométrage mesuré</b> : relevé du compteur au départ chargé, à l'arrivée et en fin de rotation,
                        {' '}<a className="font-semibold text-lien underline" href={routeListe('kilometrage')}>Opérations, Kilométrage</a>.</li>
                      <li><b>Tonnage</b> : numéro du ticket CBG à l'étape « livré » ; le poids retenu vient ensuite du relevé CBG importé,
                        {' '}<a className="font-semibold text-lien underline" href={routeListe('tickets-cbg')}>Opérations, Pesée CBG</a>
                        {etat === 'UNLOADING' && peutEcrire && <> ; ou <a className="font-semibold text-lien underline" href={adresseCanonique(`#/tickets-cbg/ocr?voyage=${encodeURIComponent(id)}`)}>lire le ticket par photo</a> (à confirmer)</>}.</li>
                      <li><b>Kilométrage validé</b> : après la livraison, par le chargé de contrats (autre personne que l'auteur des relevés), même écran Kilométrage.</li>
                    </ol>
                  </section>
                )}
                {suspendu && <p role="status" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">Voyage suspendu : il n'avance plus tant qu'il n'est pas repris.</p>}
                {ticket && (
                  <section aria-label="Ticket CBG" className="rounded-2xl border border-bordure bg-surface p-4 text-sm shadow-carte">
                    <p>Ticket CBG <b>{ticket.ticket}</b> · net {formatNombre(ticket.net, 2)} t</p>
                    <div className="mt-2"><ListePieces objetType="ticket_pesee_cbg" objetId={ticket.id} peutDeposer={peutEcrire} /></div>
                  </section>
                )}
                {ticket === null && estEtat(etat) && LIVRES_SANS_TICKET.includes(etat) && (
                  <section aria-label="Ticket CBG absent" className="rounded-2xl border border-attention-point/40 bg-attention-doux p-4 text-sm text-attention-texte">
                    <p role="status">Aucun ticket CBG : le numéro du ticket se note sur la fiche de rotation (FR) ; il compte à la validation de la fiche, le poids vient du relevé CBG.</p>
                    {peutEcrire && <a href={routeSaisieFiche(VUE_VOYAGES, fr?.numero)} className="mt-2 inline-block rounded-lg bg-surface px-3 py-2 font-semibold text-lien">Saisir la fiche de rotation (FR)</a>}
                    {/* D-243 : lecture du ticket par photo, confirmee par la personne. */}
                    {peutEcrire && <a href={adresseCanonique(`#/tickets-cbg/ocr?voyage=${encodeURIComponent(id)}`)} className="ml-2 mt-2 inline-block rounded-lg bg-surface px-3 py-2 font-semibold text-lien">Lire un ticket (photo)</a>}
                  </section>
                )}
                {peutEcrire && <VoyageSuivant voyage={voyage} onModifie={charger} />}
                <Informations groupes={[
                  { titre: 'Voyage', champs: [['Référence', voyage.reference], ['Fiche FR', <LienFiche key="fr" ficheId={fr?.fiche_id} numero={fr?.numero} etat={fr?.etat ?? null} peutEcrire={peutEcrire} />],
                    ['Date prévue', voyage.planned_date], ['Shift', nom(noms.shift, voyage.shift_id)],
                    ['Rotation du shift', voyage.shift_sequence ?? null], ['Origine', libelles.origine], ['Destination', libelles.destination]] },
                  { titre: 'Affectation courante', champs: [
                    ['Camion', lienEngin('vehicles', voyage.vehicle_id, nom(noms.vehicule, voyage.vehicle_id))],
                    ['Chauffeur', lienEngin('drivers', voyage.driver_id, nom(noms.chauffeur, voyage.driver_id))],
                    ['Chargeuse ou pelle', lienEngin('vehicles', voyage.loader_vehicle_id, nom(noms.vehicule, voyage.loader_vehicle_id))],
                    ['Décisions Dispatch', journal ? affectations.length : null]] },
                  { titre: 'Exécution', champs: [['Départ réel', dt(voyage.actual_departure_time)], ['Arrivée réelle', dt(voyage.actual_arrival_time)],
                    // Lot T4 (D-211 proposee) : chaque kilometrage porte son niveau (mesure non valide,
                    // declare, valide) ; sans releve = « Sans données », jamais 0.
                    ['Kilométrage mesuré', km === undefined ? 'Indisponible'
                      : <span key="km" className="inline-flex flex-wrap items-center gap-1.5">
                        <ValeurVerite valeur={km?.km_parcourus} unite="km" verite={veriteKilometrage(natureKmDossier(km?.source, km?.km_parcourus))} source={km?.source ?? 'dossier_rotation'} />
                        {km && km.km_parcourus !== null && <span className="text-xs text-texte-3">{km.nb_releves} relevé(s) de compteur</span>}
                      </span>],
                    ['Kilométrage validé', kmValide === undefined ? 'Indisponible'
                      : <span key="kmv" className="inline-flex flex-wrap items-center gap-1.5">
                        <ValeurVerite valeur={kmValide?.validee_charge_km} unite="km" source="v_distances_voyage (trajet chargé)"
                          verite={kmValide ? veriteKilometrage('valide') : { niveau: 'absent', libelle: 'Non validé', signification: 'Aucune distance validée pour ce voyage (D-043) : kilomètres non contrôlables' }} />
                        {kmValide && kmValide.validee_retour_km !== null && <span className="text-xs text-texte-3">retour à vide {formatNombre(kmValide.validee_retour_km)} km</span>}
                      </span>],
                    ['Tonnage provisoire (t)', tonnage === undefined ? 'Indisponible' : tonnage === null ? 'Voyage non livré'
                      : <TonnageVerite key="tp" valeur={tonnage.tonnes_provisoires} nature={tonnage.tonnes_provisoires === null ? 'sans_poids' : 'provisoire'} decimales={2} />],
                    ['Tonnage retenu (t)', tonnage === undefined ? 'Indisponible' : tonnage === null ? 'Voyage non livré'
                      : !tonnage.retenu_lisible ? 'Non visible avec vos droits'
                        : <TonnageVerite key="tr" valeur={tonnage.tonnes_retenues} nature={tonnage.statut_ligne === 'exclue' ? 'exclu' : 'retenu'} decimales={2} />],
                    ['Base du tonnage', tonnage ? tonnage.source_tonnage : null]] },
                  { titre: 'Contrôles', champs: controles ? [['Alertes', synth.alertes], ['Sans données', synth.sansDonnees], ['Conformes', synth.conformes]]
                    : [['État', erreurControles || 'Chargement…']] },
                ]} />
              </div>
            ),
          },
          {
            id: 'dossier', libelle: 'Dossier transversal', contenu: (
              <div className="space-y-4">
                <DossierTransversal tripId={id} contexteDispatch={avecContexte(adresseCanonique('#/dispatch'), ctx)} peutEcrire={peutEcrire} />
                <EcartsRotationVoyage tripId={id} peutEcrire={peutEcrire} />
                <DossierRotation tripId={id} />
                <DocumentsVoyage tripId={id} peutEcrire={peutEcrire} />
              </div>
            ),
          },
          {
            id: 'affectations', libelle: 'Affectations', compte: journal ? affectations.length : null, contenu: (
              <Relation<LigneJournal> titre="Affectations (courante et historique)" lignes={journal ? affectations : null} erreur={erreurJournal}
                vide="Aucune décision Dispatch tracée pour ce voyage." cle={(l) => l.id}
                colonnes={[
                  { libelle: 'Décision', valeur: (l) => l.libelle },
                  { libelle: 'Le', valeur: (l) => dt(l.date_saisie) },
                  { libelle: 'Camion', valeur: (l) => nom(noms.vehicule, l.donnees?.vehicle_id) ?? '—' },
                  { libelle: 'Chauffeur', valeur: (l) => nom(noms.chauffeur, l.donnees?.driver_id) ?? '—' },
                  { libelle: 'Motif', valeur: (l) => (typeof l.donnees?.motif === 'string' ? l.donnees.motif : '—') },
                  { libelle: 'Remplace', valeur: (l) => (l.corrige_ref ? 'décision précédente' : '—') },
                ]}
                note="La dernière décision non refusée est l'affectation courante ; les précédentes restent dans l'historique des affectations." />
            ),
          },
          { id: 'etapes', libelle: 'Étapes', compte: journal ? deFamille(lignes, FAMILLES.etapes).length : null,
            contenu: <TableJournal lignes={journal ? deFamille(lignes, FAMILLES.etapes) : null} vide="Aucune étape enregistrée." verifier={verifier} /> },
          { id: 'chronologie', libelle: 'Chronologie', compte: journal?.length ?? null,
            contenu: erreurJournal ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreurJournal}</TexteErreur></p>
              : <TableJournal lignes={journal} vide="Aucun événement enregistré." verifier={verifier} /> },
          { id: 'journal', libelle: 'Journal',
            contenu: <JournalMetier tripId={id} vehiculeIds={[voyage?.vehicle_id, voyage?.loader_vehicle_id]} chauffeurId={voyage?.driver_id} /> },
          {
            id: 'fiches_metiers', libelle: 'Fiches métiers', compte: fiches?.length ?? null, contenu: (
              <div className="space-y-4">
                <FichesVoyage tripId={id} departSiteId={voyage?.departure_site_id ?? null} />
                <FichesLiees titre="Fiches liées au voyage" colonne="trip_id" valeur={id} siteId={voyage?.departure_site_id ?? null} types={['collecte_tickets', 'incident', 'securite', 'accident']} />

                <TableJournal lignes={journal ? deFamille(lignes, FAMILLES.fiches) : null} vide="Aucune rotation déclarée sur une fiche de rotation (FR)." verifier={verifier} />
              </div>
            ),
          },
          {
            id: 'tickets', libelle: 'Tickets CBG', contenu: (
              <div className="space-y-4">
                <Relation<LigneJournal> titre="Relevé officiel CBG" lignes={journal ? deFamille(lignes, FAMILLES.officielCbg) : null} erreur={erreurJournal}
                  vide="Aucune ligne du relevé officiel CBG rapprochée de ce voyage." cle={(l) => l.id}
                  colonnes={[{ libelle: 'Relevé', valeur: (l) => String(l.donnees?.releve ?? '—') }, { libelle: 'Ticket', valeur: (l) => String(l.donnees?.ticket ?? '—') },
                    { libelle: 'Net (t)', valeur: (l) => num(l.donnees?.net) }, { libelle: 'Date', valeur: (l) => l.date_operation?.slice(0, 10) ?? '—' },
                    { libelle: 'Annulé', valeur: (l) => (l.annule ? 'oui' : 'non') }]}
                  note="Valeurs officielles CBG, jamais écrasées." />
                <Relation<LigneJournal> titre="Ticket de réception et rectifications (saisie KOGON)" lignes={journal ? deFamille(lignes, FAMILLES.ticketKogon) : null}
                  erreur={erreurJournal} vide="Aucun ticket CBG saisi pour ce voyage." cle={(l) => l.id}
                  colonnes={[{ libelle: 'Événement', valeur: (l) => l.libelle }, { libelle: 'Net (t)', valeur: (l) => num(l.donnees?.net ?? (l.donnees?.nouveau as Record<string, unknown> | undefined)?.net) },
                    { libelle: 'Saisi le', valeur: (l) => dt(l.date_saisie) }, { libelle: 'Statut', valeur: (l) => <StatutEvt statut={l.statut} /> }]} />
                <Relation<LigneJournal> titre="Relevé terrain KOGON" lignes={journal ? deFamille(lignes, FAMILLES.releveKogon) : null} erreur={erreurJournal}
                  vide="Aucun relevé terrain KOGON relié." cle={(l) => l.id}
                  colonnes={[{ libelle: 'Ticket observé', valeur: (l) => String(l.donnees?.ticket ?? '—') }, { libelle: 'Net (t)', valeur: (l) => num(l.donnees?.net) },
                    { libelle: 'Remplacé', valeur: (l) => (l.annule ? 'oui' : 'non') }]}
                  note="Le relevé KOGON n'est jamais un deuxième ticket officiel." />
                <TableJournal lignes={journal ? deFamille(lignes, FAMILLES.rapprochements) : null} vide="Aucun rapprochement des deux sources." />
              </div>
            ),
          },
          { id: 'pieces', libelle: 'Documents et preuves', contenu: <OngletPieces objetType="voyage" objetId={id} peutDeposer={peutEcrire} libelleObjet="ce voyage" /> },
          { id: 'incidents', libelle: 'Incidents', contenu: voyage && libelles
            ? <IncidentVoyage voyage={voyage} peutEcrire={peutEcrire} libelles={{ camion: libelles.camion, chauffeur: libelles.chauffeur, origine: libelles.origine }} />
            : <SansDonnees message="Voyage non chargé" /> },
          { id: 'anomalies', libelle: 'Anomalies', compte: journal ? deFamille(lignes, FAMILLES.anomalies).length : null,
            contenu: <TableJournal lignes={journal ? deFamille(lignes, FAMILLES.anomalies) : null} vide="Aucune anomalie de pesée sur ce voyage." /> },
          {
            id: 'controles', libelle: 'Contrôles', compte: controles ? synth.alertes : null, contenu: (
              <section aria-label="Contrôles du voyage" className="space-y-2">
                {erreurControles ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreurControles}</TexteErreur></p>
                  : controles === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
                    : (
                      <ul className="divide-y divide-bordure rounded-2xl border border-bordure bg-surface shadow-carte">
                        {controles.map((c) => (
                          <li key={c.code} className="flex flex-wrap items-center justify-between gap-2 p-4 text-sm">
                            <span className="font-semibold text-texte">{c.libelle}</span>
                            <span className="flex items-center gap-2 text-texte-2">{c.detail}<Puce teinte={RESULTATS[c.resultat]?.teinte ?? 'gris'}>{RESULTATS[c.resultat]?.libelle ?? c.resultat}</Puce></span>
                          </li>
                        ))}
                      </ul>
                    )}
                <JustificationsFiche tripId={id} peutEcrire={peutEcrire} alerte={(controles ?? []).some((c) => c.code === 'fiche_presente' && c.resultat === 'alerte')} />
                <Provenance source="controles_voyage (constats calculés par le serveur ; le système signale, l'humain décide)" heure={heure} />
              </section>
            ),
          },
          { id: 'indices-gps', libelle: 'Indices GPS', contenu: <IndicesGeoVoyage tripId={id} /> },
          { id: 'historique', libelle: 'Historique', contenu: <Historique evenements={journal ? historiqueDepuisJournal([...lignes].reverse()) : null} erreur={erreurJournal} source="v_journal_voyage (trip_events, decisions_dispatch, suspensions_voyage, fiches, tickets, relevés, rapprochements, anomalies, pièces, vérifications)" /> },
        ]}
      />
    </>
  );
};
