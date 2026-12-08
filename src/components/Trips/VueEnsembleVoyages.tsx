import { Suspense, lazy, useEffect, useMemo, useState, type ReactNode } from 'react';
import { ArrowRight } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { CarteIndicateur } from '../ui/CarteIndicateur';
import { TexteErreur } from '../ui/Etats';
import { TonnageVerite } from '../ui/Verite';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import type { PositionAffichee } from '../Dashboard/CarteFlotte';
import { ETATS, PHASES, estEtat, phaseDe, tonnageVoyage } from './cycle';
import { STATUTS_ADMIN, motifsStatut, type StatutRotation } from './statutAdministratif';
import { chaineTonnages, estLivre } from './chaineTonnages';
import { parLots, useSourcesChaine } from './sourcesChaine';
import type { Voyage } from './types';

const CarteFlotte = lazy(() => import('../Dashboard/CarteFlotte').then((m) => ({ default: m.CarteFlotte })));

// Vue d'ensemble du centre de suivi (R7-2) : phases du jour, derniers voyages,
// exceptions, chaine des tonnages et positions des camions en cours. Chaque
// chiffre porte sa periode, sa source et son heure ; une position n'est jamais
// presentee comme en direct (CDC 15) : sa fraicheur est calculee par le serveur.

const tonnes = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 1 });
const dateCourte = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR');

const couverture = (voyages: number, livres: number) => `${voyages} voyage${voyages > 1 ? 's' : ''} sur ${livres} livré${livres > 1 ? 's' : ''}`;
const valeurTonnes = (t: number | null) => (t === null ? null : tonnes.format(t));

const ChaineDuJour = ({ voyages, date, vers }: { voyages: Voyage[]; date: string; vers: string }) => {
  const livres = useMemo(() => voyages.filter((v) => estLivre(v.etat)).map((v) => v.id).sort(), [voyages]);
  const { sources, erreur: erreurLecture, heure } = useSourcesChaine(livres);
  const chaine = useMemo(() => (sources ? chaineTonnages(livres, sources) : null), [sources, livres]);
  const erreur = erreurLecture ? `Chaîne des tonnages indisponible : ${erreurLecture}` : '';
  const periode = `Voyages du ${dateCourte(date)}`;
  return (
    <Panneau titre="Chaîne des tonnages du jour"
      action={<a href={vers} className="inline-flex items-center gap-1 text-sm font-semibold text-action hover:underline">Tickets CBG <ArrowRight className="h-4 w-4" /></a>}>
      <p className="mb-3 text-sm text-texte-2">Quatre tonnages distincts, jamais additionnés entre eux. Le ticket CBG fait foi ; le relevé KOGON n'est qu'un contrôle. Le facturé se lit sur la facture.</p>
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
            source="v_rapprochements_pesee_courants (relevé CBG non annulé), sinon v_tickets_pesee_cbg_effectifs ; un ticket compte une fois"
            detail={chaine ? `${couverture(chaine.netCbg.voyages, chaine.livres)}${chaine.ticketsEnDouble ? ` ; ${chaine.ticketsEnDouble} ticket(s) en double non recomptés` : ''}` : undefined} />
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
            source="voyages livrés sans rapprochement concordant (ticket absent, écart, doublon, relevé non rapproché)"
            detail={chaine ? `sur ${chaine.livres} voyage${chaine.livres > 1 ? 's' : ''} livré${chaine.livres > 1 ? 's' : ''}` : undefined} vers={vers} />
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

/** Positions des camions des voyages en cours, lues dans v_dernieres_positions (droits du lecteur). */
const PositionsCamions = ({ camions, nomVehicule }: { camions: string[]; nomVehicule: (id: string | null) => string }) => {
  const cle = camions.join(',');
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
      .catch((e: unknown) => { if (actif) { setPositions([]); setErreur(`Positions indisponibles : ${e instanceof Error ? e.message : String(e)}`); setHeure(new Date()); } });
    return () => { actif = false; };
  }, [cle]);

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
      {positions === null ? <p className="text-sm text-texte-3">Lecture…</p>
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
                    {' '}: position {FRAICHEUR[p.fraicheur]}, capturée à {new Date(p.capture_le as string).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}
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
  date, voyages, statuts, heure, cartesPhases, nomVehicule, nomChauffeur, nomSite, adresseOnglet, ouvrir,
}: {
  date: string;
  voyages: Voyage[] | null;
  statuts: Map<string, StatutRotation>;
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
  const enCours = useMemo(() => [...new Set((voyages ?? [])
    .filter((v) => ['chargement', 'route', 'dechargement'].includes(phaseDe(v.etat)) && v.vehicle_id)
    .map((v) => v.vehicle_id as string))].sort(), [voyages]);

  return (
    <div className="space-y-6">
      {cartesPhases}

      <div className="grid grid-cols-1 gap-6 xl:grid-cols-3">
        <Panneau className="xl:col-span-2" titre={`Derniers voyages du jour${voyages ? ` (${voyages.length})` : ''}`}
          action={<a href={adresseOnglet('voyages')} className="inline-flex items-center gap-1 text-sm font-semibold text-action hover:underline">Tout voir <ArrowRight className="h-4 w-4" /></a>}>
          {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : derniers.length === 0 ? (
            <SansDonnees message="Aucun voyage" detail="Aucun voyage prévu à cette date pour ce périmètre." />
          ) : (
            <div className="overflow-x-auto">
              <table className={TABLEAU} aria-label="Derniers voyages du jour">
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
                      <tr key={v.id} onClick={() => ouvrir(v)} className={`${LIGNE_TABLEAU} cursor-pointer`}>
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

        <Panneau titre="Alertes et exceptions"
          action={<a href={adresseOnglet('ecarts')} className="inline-flex items-center gap-1 text-sm font-semibold text-action hover:underline">Écarts et contrôles <ArrowRight className="h-4 w-4" /></a>}>
          {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : exceptions.length === 0 && aControler.length === 0 ? (
            <SansDonnees message="Aucune exception ni rotation à contrôler" detail="Voyages annulés, interrompus, en litige ou rejetés, et rotations dont un contrôle est ouvert." />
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
      </div>

      {voyages !== null && <ChaineDuJour voyages={voyages} date={date} vers={adresseOnglet('tickets')} />}

      {voyages !== null && <PositionsCamions camions={enCours} nomVehicule={nomVehicule} />}
    </div>
  );
};
