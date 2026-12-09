import { Suspense, lazy, useEffect, useMemo, useState, type ReactNode } from 'react';
import { ArrowRight } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { adresseCanonique } from '../ui/routeur';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { CarteIndicateur } from '../ui/CarteIndicateur';
import { TexteErreur } from '../ui/Etats';
import { TonnageVerite } from '../ui/Verite';
import { CELLULE, ENTETE_COLONNE, LIGNE_OUVRABLE, LIGNE_TABLEAU, TABLEAU, ligneOuvrable } from '../ui/tableau';
import type { PositionAffichee } from '../Dashboard/CarteFlotte';
import { Anneau } from '../Dashboard/Graphiques';
import { ETATS, PHASES, estEtat, phaseDe, tonnageVoyage } from './cycle';
import { STATUTS_ADMIN, motifsStatut, type StatutRotation } from './statutAdministratif';
import { chaineTonnages, estLivre } from './chaineTonnages';
import { parLots, useSourcesChaine } from './sourcesChaine';
import type { Voyage } from './types';

const CarteFlotte = lazy(() => import('../Dashboard/CarteFlotte').then((m) => ({ default: m.CarteFlotte })));
const TendanceTonnage = lazy(() => import('../Dashboard/TendanceTonnage'));

// Vue d'ensemble du centre de suivi (R7-2) : phases du jour, derniers voyages,
// exceptions, chaine des tonnages et positions des camions en cours. Chaque
// chiffre porte sa periode, sa source et son heure ; une position n'est jamais
// presentee comme en direct (CDC 15) : sa fraicheur est calculee par le serveur.

const tonnes = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 1 });
const dateCourte = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR');
/** Jour AAAA-MM-JJ decale de `n` jours (n negatif : avant). */
const decaler = (jour: string, n: number) => {
  const d = new Date(`${jour}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
};

const couverture = (voyages: number, livres: number) => `${voyages} voyage${voyages > 1 ? 's' : ''} sur ${livres}`;
const valeurTonnes = (t: number | null) => (t === null ? null : tonnes.format(t));

const ChaineDuJour = ({ voyages, date, vers, relu }: { voyages: Voyage[]; date: string; vers: string; relu: Date | null }) => {
  const livres = useMemo(() => voyages.filter((v) => estLivre(v.etat)).map((v) => v.id).sort(), [voyages]);
  const enLitige = useMemo(() => voyages.filter((v) => v.etat === 'DISPUTED').length, [voyages]);
  const { sources, erreur: erreurLecture, heure } = useSourcesChaine(livres, relu);
  const chaine = useMemo(() => (sources ? chaineTonnages(livres, sources) : null), [sources, livres]);
  const erreur = erreurLecture ? `Chaîne des tonnages indisponible : ${erreurLecture}` : '';
  const periode = `Voyages du ${dateCourte(date)}`;
  return (
    <Panneau titre="Chaîne des tonnages du jour"
      action={<a href={vers} className="inline-flex items-center gap-1 text-sm font-semibold text-action hover:underline">Tickets CBG <ArrowRight className="h-4 w-4" /></a>}>
      <p className="mb-3 text-sm text-texte-2">
        Quatre tonnages distincts, jamais additionnés entre eux. Le relevé officiel CBG fait foi ; le relevé KOGON et le ticket saisi par l'agent ne sont qu'un contrôle. Le facturé se lit sur la facture.
        {livres.length > 0 && ` Base : ${livres.length} voyage${livres.length > 1 ? 's' : ''} livré${livres.length > 1 ? 's' : ''}, accepté${livres.length > 1 ? 's' : ''}, clôturé${livres.length > 1 ? 's' : ''} ou en litige${enLitige ? ` (dont ${enLitige} en litige, comptés en Exceptions dans les phases)` : ''}.`}
      </p>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {livres.length === 0 ? (
        <SansDonnees message="Aucun voyage livré à cette date" detail="La chaîne des tonnages porte sur les voyages livrés, acceptés, clôturés ou en litige." />
      ) : (
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-5">
          <CarteIndicateur testId="chaine-declare" libelle="Déclaré (relevé KOGON)" unite="t" periode={periode} heure={heure}
            valeur={chaine ? valeurTonnes(chaine.declare.tonnes) : null} fiabilite="provisoire" libelleFiabilite="Contrôle"
            source="v_releves_terrain_kogon_effectifs : relevé terrain le plus récent de chaque voyage livré"
            detail={chaine ? couverture(chaine.declare.voyages, chaine.livres) : undefined} />
          <CarteIndicateur testId="chaine-net-cbg" libelle="Net officiel CBG" unite="t" periode={periode} heure={heure}
            valeur={chaine ? valeurTonnes(chaine.netCbg.tonnes) : null} fiabilite="officiel"
            source="v_rapprochements_pesee_courants : ligne du relevé officiel CBG (relevé non annulé, dernière passe) ; un numéro de ticket présent sur plusieurs voyages n'est compté pour aucun"
            detail={chaine ? [
              couverture(chaine.netCbg.voyages, chaine.livres),
              chaine.ticketSaisi.voyages > 0 ? `relevé CBG non reçu pour ${chaine.ticketSaisi.voyages} voyage${chaine.ticketSaisi.voyages > 1 ? 's' : ''} : ${tonnes.format(chaine.ticketSaisi.tonnes ?? 0)} t au ticket saisi par KOGON, provisoire, non compté` : '',
              chaine.ticketsEnDouble ? `${chaine.ticketsEnDouble} voyage${chaine.ticketsEnDouble > 1 ? 's' : ''} au ticket en double, non compté${chaine.ticketsEnDouble > 1 ? 's' : ''}` : '',
            ].filter(Boolean).join(' ; ') : undefined} />
          <CarteIndicateur testId="chaine-rapproche" libelle="Rapproché" unite="t" periode={periode} heure={heure}
            valeur={chaine ? valeurTonnes(chaine.rapproche.tonnes) : null} fiabilite="calcule" libelleFiabilite="Concordant"
            source="v_rapprochements_pesee_courants : dernière passe, toutes classes « concordant » (même règle que la pesée CBG)"
            detail={chaine ? couverture(chaine.rapproche.voyages, chaine.livres) : undefined} />
          <CarteIndicateur testId="chaine-admissible" libelle="Admissible facturation" unite="t" periode={periode} heure={heure}
            valeur={chaine?.admissible ? valeurTonnes(chaine.admissible.tonnes) : null} fiabilite="calcule" libelleFiabilite="Retenu"
            source="v_tonnage_voyages : ligne de réconciliation facturable (D-192)"
            detail={chaine ? (chaine.admissible ? couverture(chaine.admissible.voyages, chaine.livres) : 'Réconciliation non lisible avec vos droits') : undefined} />
          <CarteIndicateur testId="chaine-non-rapproches" libelle="À rapprocher" periode={periode} heure={heure}
            valeur={chaine ? String(chaine.nonRapproches) : null} accent={chaine && chaine.nonRapproches > 0 ? 'attention' : 'aucun'}
            source="voyages de la chaîne sans rapprochement concordant (relevé CBG non reçu, écart, doublon, ligne non concordante)"
            detail={chaine ? `sur ${chaine.livres}` : undefined} vers={vers} />
        </div>
      )}
    </Panneau>
  );
};

interface Position {
  vehicle_id: string; immatriculation: string | null; latitude: number | null; longitude: number | null;
  capture_le: string | null; vitesse_kmh: number | null; fraicheur: 'recente' | 'ancienne' | 'hors_ligne'; etat_gps: string | null;
}
const COULEUR_MOUVEMENT = '#16a34a';
const COULEUR_ARRET = '#eab308';
const COULEUR_ANCIENNE = '#a8a29e';
const COULEUR_NON_QUALIFIEE = '#dc2626';
const FRAICHEUR = { recente: 'récente', ancienne: 'ancienne', hors_ligne: 'hors ligne' } as const;
/** Heure de capture ; avec la date des que la position n'est pas recente ou date d'un autre jour. */
const momentCapture = (capture: string, fraicheur: Position['fraicheur']) => {
  const d = new Date(capture);
  const heureSeule = d.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });
  return fraicheur === 'recente' && d.toDateString() === new Date().toDateString()
    ? `à ${heureSeule}` : `le ${d.toLocaleDateString('fr-FR')} à ${heureSeule}`;
};

/** Positions des camions des voyages en cours, lues dans v_dernieres_positions (droits du lecteur). */
const PositionsCamions = ({ camions, nomVehicule, relu }: { camions: string[]; nomVehicule: (id: string | null) => string; relu: Date | null }) => {
  const cle = camions.join(',');
  const tic = relu ? relu.getTime() : 0;
  const [positions, setPositions] = useState<Position[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  useEffect(() => {
    let actif = true;
    const ids = cle ? cle.split(',') : [];
    if (ids.length === 0) { setPositions([]); setHeure(new Date()); return; }
    void parLots<Position>(ids, (l) => supabase.from('v_dernieres_positions')
      .select('vehicle_id, immatriculation, latitude, longitude, capture_le, vitesse_kmh, fraicheur, etat_gps').in('vehicle_id', l))
      .then((p) => { if (actif) { setPositions(p); setErreur(''); setHeure(new Date()); } })
      .catch((e: unknown) => { if (actif) { setPositions(null); setErreur(`Positions indisponibles : ${e instanceof Error ? e.message : String(e)}`); setHeure(null); } });
    return () => { actif = false; };
  }, [cle, tic]);

  const affichees: PositionAffichee[] = (positions ?? [])
    .filter((p) => p.latitude !== null && p.longitude !== null && p.capture_le && p.fraicheur !== 'hors_ligne')
    .map((p) => {
      const ancienne = p.fraicheur !== 'recente';
      return {
        vehiculeId: p.vehicle_id, immatriculation: p.immatriculation ?? nomVehicule(p.vehicle_id),
        latitude: Number(p.latitude), longitude: Number(p.longitude), horodatage: p.capture_le as string, vitesse: p.vitesse_kmh, ancienne,
        couleur: ancienne ? COULEUR_ANCIENNE : p.etat_gps === 'mouvement' ? COULEUR_MOUVEMENT : p.etat_gps === 'arret' ? COULEUR_ARRET : COULEUR_NON_QUALIFIEE,
      };
    });
  const sansPosition = camions.length - (positions ?? []).filter((p) => p.capture_le).length;
  return (
    <Panneau titre="Positions des camions en cours">
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {positions === null ? (erreur ? null : <p className="text-sm text-texte-3">Lecture…</p>)
        : camions.length === 0 ? <SansDonnees message="Aucun camion en cours de rotation" />
          : affichees.length === 0 ? (
            <SansDonnees message="Aucune position GPS récente lisible"
              detail="La carte n'affiche que des positions GPS réelles, avec leur heure de capture. Sans boîtier raccordé ou sans droit de lecture des positions, elle reste vide." />
          ) : (
            <>
              <div className="h-72" aria-label="Carte des camions en cours">
                <Suspense fallback={null}><CarteFlotte positions={affichees} /></Suspense>
              </div>
              <ul className="mt-3 space-y-1 text-sm text-texte-2">
                {(positions ?? []).filter((p) => p.capture_le).map((p) => (
                  <li key={p.vehicle_id}>
                    <span className="font-semibold text-texte">{p.immatriculation ?? nomVehicule(p.vehicle_id)}</span>
                    {' '}: position {FRAICHEUR[p.fraicheur]}, capturée {momentCapture(p.capture_le as string, p.fraicheur)}
                  </li>
                ))}
              </ul>
            </>
          )}
      {positions !== null && camions.length > 0 && sansPosition > 0 && (
        <p className="mt-2 text-xs text-texte-3">{sansPosition} camion(s) en cours sans position lisible.</p>
      )}
      <Provenance source="v_dernieres_positions (heure de capture ; fraîcheur calculée par le serveur ; une position ancienne est grisée, une position hors ligne n'est pas placée)" heure={heure} />
    </Panneau>
  );
};

export const VueEnsembleVoyages = ({
  date, site, voyages, statuts, erreurStatuts, heure, cartesPhases, actionsRapides, nomVehicule, nomChauffeur, nomSite, adresseOnglet, ouvrir,
}: {
  date: string;
  /** Site choisi ('' : tous les sites du perimetre) : borne la tendance. */
  site: string;
  /** Raccourcis de la page (nouveau voyage, fiche, impression), selon les droits. */
  actionsRapides: ReactNode;
  voyages: Voyage[] | null;
  statuts: Map<string, StatutRotation>;
  /** Lecture du statut administratif en echec : « aucune rotation a controler » ne peut pas etre affirme. */
  erreurStatuts: string;
  heure: Date | null;
  cartesPhases: ReactNode;
  nomVehicule: (id: string | null) => string;
  nomChauffeur: (id: string | null) => string;
  nomSite: (id: string | null) => string;
  adresseOnglet: (id: string, extra?: Record<string, string>) => string;
  ouvrir: (v: Voyage) => void;
}) => {
  const derniers = useMemo(() => [...(voyages ?? [])]
    .sort((a, b) => (b.etat_modifie_le ?? '').localeCompare(a.etat_modifie_le ?? '') || a.reference.localeCompare(b.reference))
    .slice(0, 5), [voyages]);
  const exceptions = useMemo(() => (voyages ?? []).filter((v) => phaseDe(v.etat) === 'exception'), [voyages]);
  const aControler = useMemo(() => (voyages ?? []).filter((v) => statuts.get(v.id)?.statut_administratif === 'a_controler'), [voyages, statuts]);
  // Realisation du jour : voyages de la chaine (livres, acceptes, clotures ou
  // en litige) sur les voyages prevus, hors annules.
  const realisation = useMemo(() => {
    const prevus = (voyages ?? []).filter((v) => v.etat !== 'CANCELLED').length;
    const livres = (voyages ?? []).filter((v) => estLivre(v.etat)).length;
    return { prevus, livres, taux: prevus > 0 ? (livres / prevus) * 100 : null };
  }, [voyages]);
  const chiffres = useMemo(() => {
    const t = (voyages ?? []).filter((v) => estLivre(v.etat)).map(tonnageVoyage).filter((x): x is { valeur: number; nature: string } => x !== null);
    return { voyages: t.length, tonnes: t.reduce((a, x) => a + x.valeur, 0) };
  }, [voyages]);
  const enCours = useMemo(() => [...new Set((voyages ?? [])
    .filter((v) => ['chargement', 'route', 'dechargement'].includes(phaseDe(v.etat)) && v.vehicle_id)
    .map((v) => v.vehicle_id as string))].sort(), [voyages]);

  return (
    <div className="space-y-6">
      {cartesPhases}

      <div className="grid grid-cols-1 gap-6 xl:grid-cols-12">
        <Panneau className="xl:col-span-5" titre={`Derniers voyages du jour${voyages ? ` (${voyages.length})` : ''}`}
          action={<a href={adresseOnglet('voyages')} className="inline-flex items-center gap-1 text-sm font-semibold text-action hover:underline">Tout voir <ArrowRight className="h-4 w-4" /></a>}>
          {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : derniers.length === 0 ? (
            <SansDonnees message="Aucun voyage" detail="Aucun voyage prévu à cette date pour ce périmètre." />
          ) : (
            <div className="overflow-x-auto">
              <table className={`${TABLEAU} whitespace-nowrap text-xs`} aria-label="Derniers voyages du jour">
                <thead>
                  <tr className="border-b border-bordure text-left text-texte-3">
                    <th className={ENTETE_COLONNE}>Voyage</th>
                    <th className={ENTETE_COLONNE}>Camion</th>
                    <th className={ENTETE_COLONNE}>Chauffeur</th>
                    <th className={ENTETE_COLONNE}>Origine → Destination</th>
                    <th className={ENTETE_COLONNE}>État</th>
                    <th className={`${ENTETE_COLONNE} text-right`}>Tonnage</th>
                  </tr>
                </thead>
                <tbody>
                  {derniers.map((v) => {
                    const t = tonnageVoyage(v);
                    return (
                      <tr key={v.id} {...ligneOuvrable(() => ouvrir(v))} className={`${LIGNE_TABLEAU} ${LIGNE_OUVRABLE}`}>
                        <td className={`${CELLULE} font-semibold text-texte`}>{v.reference}</td>
                        <td className={`${CELLULE} text-texte-2`}>{nomVehicule(v.vehicle_id)}</td>
                        <td className={`${CELLULE} text-texte-2`}>{nomChauffeur(v.driver_id)}</td>
                        <td className={`${CELLULE} text-texte-2`}>{nomSite(v.departure_site_id)} → {nomSite(v.arrival_site_id)}</td>
                        <td className={CELLULE}><Puce teinte={PHASES[phaseDe(v.etat)].teinte}>{estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat}</Puce></td>
                        <td className={`${CELLULE} text-right`}>{t ? <TonnageVerite valeur={t.valeur} nature={t.nature} /> : <span className="text-texte-3">—</span>}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
          <Provenance source="voyages de la date choisie, triés par dernier changement d'état" heure={heure} />
        </Panneau>

        <div className="xl:col-span-4">
          {voyages !== null && <PositionsCamions camions={enCours} nomVehicule={nomVehicule} relu={heure} />}
        </div>

        <div className="space-y-6 xl:col-span-3">
        <Panneau titre="Alertes et exceptions"
          action={<a href={adresseOnglet('ecarts')} className="inline-flex items-center gap-1 text-sm font-semibold text-action hover:underline">Écarts et contrôles <ArrowRight className="h-4 w-4" /></a>}>
          {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : exceptions.length === 0 && aControler.length === 0 ? (
            erreurStatuts
              ? <SansDonnees message="Aucune exception d'état" detail="Les rotations à contrôler ne sont pas connues : le statut administratif n'a pas pu être lu." />
              : <SansDonnees message="Aucune exception ni rotation à contrôler" detail="Voyages annulés, interrompus, en litige ou rejetés, et rotations dont un contrôle est ouvert." />
          ) : (
            <ul className="space-y-2" aria-label="Alertes et exceptions">
              {exceptions.slice(0, 5).map((v) => (
                <li key={`e-${v.id}`}>
                  <button type="button" onClick={() => ouvrir(v)} className="w-full rounded-lg border border-bordure bg-danger-doux p-3 text-left text-sm hover:border-bordure-forte">
                    <span className="font-semibold text-danger-texte">{v.reference}</span>
                    <span className="ml-2"><Puce teinte="rouge">{estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat}</Puce></span>
                    <span className="block text-xs text-texte-2">{nomVehicule(v.vehicle_id)} · {nomChauffeur(v.driver_id)}</span>
                  </button>
                </li>
              ))}
              {aControler.slice(0, 5).map((v) => (
                <li key={`c-${v.id}`}>
                  <button type="button" onClick={() => ouvrir(v)} className="w-full rounded-lg border border-bordure bg-attention-doux p-3 text-left text-sm hover:border-bordure-forte">
                    <span className="font-semibold text-attention-texte">{v.reference}</span>
                    <span className="ml-2"><Puce teinte={STATUTS_ADMIN.a_controler.teinte}>{STATUTS_ADMIN.a_controler.libelle}</Puce></span>
                    <span className="block text-xs text-texte-2">{motifsStatut(statuts.get(v.id)) || 'Contrôle ouvert'}</span>
                  </button>
                </li>
              ))}
              {(exceptions.length > 5 || aControler.length > 5) && (
                <li className="text-xs text-texte-3">{exceptions.length} exception(s) et {aControler.length} rotation(s) à contrôler au total.</li>
              )}
            </ul>
          )}
          <Provenance source="état des voyages ; statut administratif calculé (v_rotations_statut, selon vos droits)" heure={heure} />
        </Panneau>
        {actionsRapides}
        </div>
      </div>

      {voyages !== null && <ChaineDuJour voyages={voyages} date={date} vers={adresseOnglet('tickets')} relu={heure} />}

      <div className="grid grid-cols-1 gap-6 xl:grid-cols-3">
        <Panneau titre="Performance des rotations">
          {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : realisation.prevus === 0 ? (
            <SansDonnees message="Aucun voyage prévu" detail="Le taux se calcule sur les voyages du jour, hors annulés." />
          ) : (
            <div className="flex items-center gap-4" data-testid="realisation-jour">
              <Anneau pourcentage={realisation.taux} legende="livrés" />
              <p className="text-sm text-texte-2">
                <span className="text-2xl font-black text-texte">{realisation.livres}</span> voyage{realisation.livres > 1 ? 's' : ''} livré{realisation.livres > 1 ? 's' : ''} sur {realisation.prevus} prévu{realisation.prevus > 1 ? 's' : ''} (hors annulés).
                <a href={adresseCanonique('#/cycles')} className="mt-2 block font-semibold text-action hover:underline">Temps de cycle et files d'attente</a>
              </p>
            </div>
          )}
          <Provenance source={`voyages du ${dateCourte(date)} : livrés, acceptés, clôturés ou en litige, sur les voyages non annulés`} heure={heure} />
        </Panneau>
        <Panneau titre="Chiffres clés du jour">
          {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : (
            <dl className="divide-y divide-bordure text-sm" data-testid="chiffres-cles-voyages">
              {([
                ['Rotations réalisées', realisation.prevus > 0 ? `${realisation.livres} / ${realisation.prevus}` : null],
                ['Voyages en cours', String(enCours.length)],
                ['Exceptions', String(exceptions.length)],
                ['Rotations à contrôler', erreurStatuts ? null : String(aControler.length)],
                ['Tonnage des voyages livrés', chiffres.voyages > 0 ? `${tonnes.format(chiffres.tonnes)} t` : null],
              ] as [string, string | null][]).map(([l, v]) => (
                <div key={l} className="flex items-center justify-between py-2">
                  <dt className="text-texte-2">{l}</dt>
                  <dd className={v === null ? 'text-texte-3' : 'font-bold tabular-nums text-texte'}>{v ?? 'Sans données'}</dd>
                </div>
              ))}
            </dl>
          )}
          <Provenance source={`voyages du ${dateCourte(date)} ; tonnage : retenu, accepté ou reçu selon la source unique (D-192), sur ${chiffres.voyages} voyage(s) livré(s) qui en portent un`} heure={heure} />
        </Panneau>
        <Panneau titre="Évolution du tonnage (7 derniers jours)">
          <Suspense fallback={<div className="h-48 animate-pulse rounded-xl bg-surface-2" aria-label="Chargement de la tendance" />}>
            <TendanceTonnage debut={decaler(date, -6)} fin={date} site={site} engin="" objectifJour={null} />
          </Suspense>
        </Panneau>
      </div>
    </div>
  );
};
