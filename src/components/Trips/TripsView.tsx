import { useCallback, useEffect, useMemo, useState } from 'react';
import { BarChart3, Download, FileText, Plus, Printer, Search } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { Panneau, Provenance, Puce, ReferentielVide, SansDonnees } from '../ui/Panneau';
import { SANS_SITE } from '../ui/referentiels';
import { formatNombre } from '../Dashboard/indicateurs';
import { buildCSV } from '../../lib/exports';
import { ETATS, PHASES, estEtat, phaseDe, tonnageVoyage, type Phase } from './cycle';
import { chargerTonnages, type TonnageVoyage } from '../../lib/tonnage';
import { COLONNES_VOYAGE, type Voyage } from './types';
import { NouveauVoyage, type Option } from './NouveauVoyage';
import { RapportsVoyages } from './RapportsVoyages';
import { adresseCanonique, ecrireRoute, naviguer, routeDetail, routeListe, routeNouveau, useRoute } from '../ui/routeur';
import { FenetreEnPage } from '../ui/Fenetre';
import { FilAriane } from '../ui/PageDetail';
import { arianeModule } from '../ui/pages';
import { STATUTS_ADMIN, estStatutAdmin, motifsStatut, type StatutAdmin, type StatutRotation } from './statutAdministratif';
import { DetailVoyage } from '../Operations/DetailVoyage';
import { ActionVoyage } from '../Operations/ActionVoyage';
import { avecContexte, contexteDepuisRequete, correspondRessources } from '../Operations/journal';
import { BandeauContexte } from '../Operations/BandeauContexte';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { ImpressionFiche } from '../Fiches/socle/ImpressionFiche';
import { EcartsATraiter, ImpressionFicheEcartVoyage } from './EcartsRotation';
import { LienFiche } from '../Fiches/socle/LienFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';

// Voyages & Rotations (etape 2 de la reprise, CDC 12). Les voyages du jour
// choisi, par phase du cycle ; chaque changement d'etat passe par la fiche
// du voyage et la fonction serveur avancer_voyage.

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

interface Vehicule { id: string; registration: string; vehicle_type: string; status: string }
interface Chauffeur { id: string; name: string; status: string | null }
interface Shift { id: string; display_name: string }

// Aiguillage (D-088, pages D-090) : registre par etat, fiche operationnelle
// du voyage (#/trips/<id>) et ses actions (#/trips/<id>/<action>).
export const TripsView = () => {
  const route = useRoute();
  // Geste 3 du socle des fiches (D-138) : #/trips/fiche/saisir?numero=...
  if (route.vue === 'trips' && route.mode === 'action' && route.id === 'fiche' && route.action === 'saisir') {
    return <SaisieFiche vue="trips" numeroInitial={route.requete.numero ?? ''} />;
  }
  // D-179 : FER vierge (voyage, camion et chauffeur notes a la main) ; preremplie depuis la fiche du voyage.
  if (route.vue === 'trips' && route.mode === 'action' && route.id === 'fiche' && route.action === 'imprimer') {
    return (
      <ImpressionFiche type="ecart_rotation" module="trips" vue="trips" titre="Imprimer une fiche d'écart de rotation (FER)"
        description="Feuille vierge : l'agent note la référence du voyage, le camion, le chauffeur et chaque écart constaté ; le chef d'exploitation vise. Depuis la fiche d'un voyage, « Signaler un écart (FER) » imprime la feuille préremplie."
        libelleAgent="Agent qui constate" />
    );
  }
  if (route.vue === 'trips' && route.mode === 'action' && route.id && route.action === 'ecart') return <ImpressionFicheEcartVoyage tripId={route.id} />;
  if (route.vue === 'trips' && route.mode === 'detail' && route.id) return <DetailVoyage id={route.id} />;
  if (route.vue === 'trips' && route.mode === 'action' && route.id && route.action) return <ActionVoyage id={route.id} action={route.action} />;
  return <RegistreVoyages />;
};

const RegistreVoyages = () => {
  const route = useRoute();
  const contexte = contexteDepuisRequete(route.requete);
  const { hasPermission } = useAuth();
  const { siteId, sites, aucunSite } = useSite();
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const [date, setDate] = useState(() => (/^\d{4}-\d{2}-\d{2}$/.test(contexte.date ?? '') ? contexte.date as string : aujourdhui()));
  const [phase, setPhase] = useState<Phase | 'toutes'>('toutes');
  const [recherche, setRecherche] = useState('');
  const [voyages, setVoyages] = useState<Voyage[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [vehicules, setVehicules] = useState<Vehicule[]>([]);
  const [chauffeurs, setChauffeurs] = useState<Chauffeur[]>([]);
  const [shifts, setShifts] = useState<Shift[]>([]);
  // Creation de voyage en page dediee (lot T4) : /operations/voyages/nouveau.
  const creation = route.vue === 'trips' && route.mode === 'nouveau';
  const [rapports, setRapports] = useState(false);
  const [fiches, setFiches] = useState<Map<string, { fiche_id: string; numero: string; etat: string }>>(new Map());
  // Statut administratif calcule (lot T3, v_rotations_statut) ; filtre porte par l'adresse (?statut=).
  const [statuts, setStatuts] = useState<Map<string, StatutRotation>>(new Map());
  const [erreurStatuts, setErreurStatuts] = useState('');
  const filtreStatut: StatutAdmin | '' = estStatutAdmin(route.requete.statut) ? route.requete.statut : '';
  const choisirStatut = (statut: string) =>
    naviguer(ecrireRoute({ vue: 'trips', mode: 'liste', requete: { ...route.requete, statut } }), { remplacer: true });

  useEffect(() => {
    Promise.all([
      supabase.from('vehicles').select('id, registration, vehicle_type, status').order('registration'),
      supabase.from('drivers').select('id, name, status').order('name'),
      supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order'),
    ]).then(([v, c, s]) => {
      setVehicules((v.data ?? []) as Vehicule[]);
      setChauffeurs((c.data ?? []) as Chauffeur[]);
      setShifts((s.data ?? []) as Shift[]);
    });
  }, []);

  const charger = useCallback(async () => {
    let requete = supabase.from('trips').select(COLONNES_VOYAGE).eq('planned_date', date).order('reference');
    if (siteId) requete = requete.or(`departure_site_id.eq.${siteId},arrival_site_id.eq.${siteId}`);
    const { data, error } = await requete;
    if (error) {
      setErreur('Voyages indisponibles : ' + error.message);
      setVoyages([]);
    } else {
      setErreur('');
      const lus = (data ?? []) as Voyage[];
      // Tonnage des voyages livres lu a la source unique (D-192).
      let tonnages = new Map<string, TonnageVoyage>();
      try { tonnages = await chargerTonnages(lus.map((v) => v.id)); } catch { /* repli sur les colonnes du voyage */ }
      setVoyages(lus.map((v) => (tonnages.has(v.id) ? { ...v, tonnage_source: tonnages.get(v.id)! } : v)));
      // Fiche FR de chaque voyage (D-138) : lien vers la fiche d'origine.
      const ids = ((data ?? []) as Voyage[]).map((v) => v.id);
      const rf = ids.length ? await supabase.from('v_voyages_fiches').select('trip_id, fiche_id, numero, etat').in('trip_id', ids) : null;
      setFiches(new Map(((rf?.data ?? []) as { trip_id: string; fiche_id: string; numero: string; etat: string }[]).map((x) => [x.trip_id, x])));
      const rs = ids.length
        ? await supabase.from('v_rotations_statut').select('trip_id, statut_administratif, pieces_manquantes, controles_ouverts, cloture_possible').in('trip_id', ids)
        : null;
      setErreurStatuts(rs?.error ? `Statut administratif indisponible : ${rs.error.message}` : '');
      setStatuts(new Map(((rs?.data ?? []) as StatutRotation[]).map((x) => [x.trip_id, x])));
    }
    setHeure(new Date());
  }, [date, siteId]);

  useEffect(() => {
    charger();
    const minuterie = window.setInterval(charger, 60_000);
    return () => window.clearInterval(minuterie);
  }, [charger]);

  const noms = useMemo(() => ({
    vehicule: new Map(vehicules.map((v) => [v.id, v.registration])),
    chauffeur: new Map(chauffeurs.map((c) => [c.id, c.name])),
    site: new Map(sites.map((s) => [s.id, s.name])),
    shift: new Map(shifts.map((s) => [s.id, s.display_name])),
  }), [vehicules, chauffeurs, sites, shifts]);
  const nom = (carte: Map<string, string>, id: string | null) => (id ? carte.get(id) ?? '—' : '—');

  const parPhase = useMemo(() => {
    const compte: Record<Phase, number> = { prevu: 0, chargement: 0, route: 0, dechargement: 0, livre: 0, exception: 0 };
    let tonnesLivrees = 0;
    for (const v of voyages ?? []) {
      const p = phaseDe(v.etat);
      compte[p] += 1;
      if (p === 'livre') tonnesLivrees += tonnageVoyage(v)?.valeur ?? 0;
    }
    return { compte, tonnesLivrees };
  }, [voyages]);

  const visibles = useMemo(() => {
    const filtre = recherche.trim().toLowerCase();
    return (voyages ?? []).filter((v) => {
      if (phase !== 'toutes' && phaseDe(v.etat) !== phase) return false;
      if (filtreStatut && statuts.get(v.id)?.statut_administratif !== filtreStatut) return false;
      if (!correspondRessources({ camion: contexte.camion, chauffeur: contexte.chauffeur })(v)) return false;
      if (!filtre) return true;
      return [v.reference, nom(noms.vehicule, v.vehicle_id), nom(noms.chauffeur, v.driver_id)]
        .some((t) => t.toLowerCase().includes(filtre));
    });
  }, [voyages, phase, recherche, noms, contexte.camion, contexte.chauffeur, filtreStatut, statuts]);

  const exporter = () => {
    const lignes = visibles.map((v) => {
      const t = tonnageVoyage(v);
      return {
        Reference: v.reference,
        Date: v.planned_date,
        Etat: estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat ?? '',
        Statut_administratif: (() => { const st = statuts.get(v.id)?.statut_administratif; return estStatutAdmin(st) ? STATUTS_ADMIN[st].libelle : ''; })(),
        Pieces_et_controles: motifsStatut(statuts.get(v.id)),
        Camion: nom(noms.vehicule, v.vehicle_id),
        Chauffeur: nom(noms.chauffeur, v.driver_id),
        Chargeuse: nom(noms.vehicule, v.loader_vehicle_id),
        Origine: nom(noms.site, v.departure_site_id),
        Destination: nom(noms.site, v.arrival_site_id),
        Tonnage: t ? t.valeur : '',
        Nature_tonnage: t ? t.nature : '',
      };
    });
    const lien = document.createElement('a');
    lien.href = URL.createObjectURL(new Blob(['﻿' + buildCSV(lignes)], { type: 'text/csv;charset=utf-8' }));
    lien.download = `voyages-${date}.csv`;
    lien.click();
    URL.revokeObjectURL(lien.href);
  };

  const options = (liste: Vehicule[], types: string[]): Option[] =>
    liste.filter((v) => types.includes(v.vehicle_type) && v.status === 'active').map((v) => ({ id: v.id, libelle: v.registration }));

  if (creation) {
    return (
      <div className="space-y-5">
        <FilAriane elements={arianeModule('trips', 'Voyages et rotations', { libelle: 'Nouveau voyage' })} />
        <FenetreEnPage>
          <NouveauVoyage
            date={date}
            sites={sites}
            camions={options(vehicules, ['tipper', 'flatbed', 'tanker'])}
            chauffeurs={chauffeurs.filter((c) => c.status === 'active').map((c) => ({ id: c.id, libelle: c.name }))}
            chargeuses={options(vehicules, ['loader', 'excavator'])}
            shifts={shifts.map((s) => ({ id: s.id, libelle: s.display_name }))}
            onFermer={() => naviguer(routeListe('trips'))}
            onCree={(id) => naviguer(routeDetail('trips', id), { remplacer: true, forcer: true })}
          />
        </FenetreEnPage>
      </div>
    );
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h2 className="text-2xl font-black text-stone-900">Voyages & Rotations</h2>
          <p className="text-stone-500">Cycle de chaque voyage, de l'affectation à l'acceptation des tonnes</p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <input
            type="date"
            value={date}
            onChange={(e) => setDate(e.target.value)}
            className="rounded-xl border border-stone-200 bg-white px-3 py-2 text-sm font-medium shadow-sm"
            aria-label="Date des voyages"
          />
          <button onClick={exporter} disabled={visibles.length === 0} className="flex items-center gap-2 rounded-xl border border-stone-200 bg-white px-3 py-2 text-sm font-medium shadow-sm hover:bg-stone-50 disabled:opacity-50">
            <Download className="h-4 w-4" /> Exporter
          </button>
          <button onClick={() => setRapports(!rapports)} aria-pressed={rapports} className={`flex items-center gap-2 rounded-xl border px-3 py-2 text-sm font-medium shadow-sm ${rapports ? 'border-orange-400 bg-orange-50 text-orange-800' : 'border-stone-200 bg-white hover:bg-stone-50'}`}>
            <BarChart3 className="h-4 w-4" /> Rapports par axe
          </button>
          {peutEcrire && (
            <a href={adresseCanonique('#/trips/fiche/imprimer')} className="flex items-center gap-2 rounded-xl border border-stone-200 bg-white px-3 py-2 text-sm font-medium shadow-sm hover:bg-stone-50">
              <Printer className="h-4 w-4" /> Imprimer une fiche d'écart
            </a>
          )}
          {peutEcrire && (
            <a href={routeSaisieFiche('trips')} className="flex items-center gap-2 rounded-xl border border-stone-200 bg-white px-3 py-2 text-sm font-medium shadow-sm hover:bg-stone-50">
              <FileText className="h-4 w-4" /> Saisir une fiche
            </a>
          )}
          {peutEcrire && (
            <button onClick={() => naviguer(avecContexte(routeNouveau('trips'), contexte))} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow">
              <Plus className="h-4 w-4" /> Nouveau voyage
            </button>
          )}
        </div>
      </div>

      {aucunSite && <ReferentielVide>{SANS_SITE} Un voyage relie un site de chargement à un site de déchargement.</ReferentielVide>}

      {rapports && <RapportsVoyages />}

      <EcartsATraiter peutEcrire={peutEcrire} />

      <BandeauContexte nomCamion={(id) => nom(noms.vehicule, id)} nomChauffeur={(id) => nom(noms.chauffeur, id)} />

      <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-7">
        <button
          onClick={() => setPhase('toutes')}
          className={`rounded-2xl border p-4 text-left shadow-carte transition ${phase === 'toutes' ? 'border-orange-400 bg-orange-50' : 'border-stone-200 bg-white hover:border-orange-200'}`}
        >
          <p className="text-sm text-stone-500">Tous</p>
          <p className="text-2xl font-black text-stone-900">{voyages?.length ?? '—'}</p>
        </button>
        {(Object.keys(PHASES) as Phase[]).map((p) => (
          <button
            key={p}
            onClick={() => setPhase(p)}
            className={`rounded-2xl border p-4 text-left shadow-carte transition ${phase === p ? 'border-orange-400 bg-orange-50' : 'border-stone-200 bg-white hover:border-orange-200'}`}
          >
            <p className="text-sm text-stone-500">{PHASES[p].libelle}</p>
            <p className="text-2xl font-black text-stone-900">{voyages ? parPhase.compte[p] : '—'}</p>
            {p === 'livre' && voyages && <p className="text-xs text-stone-500">{formatNombre(parPhase.tonnesLivrees)} t</p>}
          </button>
        ))}
      </div>

      <Panneau
        titre={phase === 'toutes' ? 'Voyages du jour' : PHASES[phase].libelle}
        action={
          <div className="flex flex-wrap items-center gap-2">
          <select value={filtreStatut} onChange={(e) => choisirStatut(e.target.value)} aria-label="Statut administratif"
            className="rounded-xl border border-stone-200 bg-white px-3 py-2 text-sm">
            <option value="">Tous les statuts administratifs</option>
            {(Object.keys(STATUTS_ADMIN) as StatutAdmin[]).map((k) => <option key={k} value={k}>{STATUTS_ADMIN[k].libelle}</option>)}
          </select>
          <label className="relative">
            <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-stone-400" />
            <input
              value={recherche}
              onChange={(e) => setRecherche(e.target.value)}
              placeholder="Référence, camion, chauffeur"
              className="w-64 rounded-xl border border-stone-200 py-2 pl-9 pr-3 text-sm"
            />
          </label>
          </div>
        }
      >
        {erreur && <p className="mb-3 rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
        {erreurStatuts && <p role="alert" className="mb-3 rounded-lg bg-amber-50 p-3 text-sm text-amber-800">{erreurStatuts}</p>}
        {voyages === null ? (
          <div className="flex h-32 items-center justify-center"><div className="h-8 w-8 animate-spin rounded-full border-4 border-orange-200 border-t-orange-600" /></div>
        ) : visibles.length === 0 ? (
          <SansDonnees message="Aucun voyage" detail={voyages.length === 0 ? 'Aucun voyage prévu à cette date pour ce périmètre.' : 'Aucun voyage ne correspond au filtre.'} />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="border-b border-stone-200 text-left text-stone-500">
                  <th className="py-2 pr-3 font-medium">Voyage</th>
                  <th className="py-2 pr-3 font-medium">Camion</th>
                  <th className="py-2 pr-3 font-medium">Chauffeur</th>
                  <th className="py-2 pr-3 font-medium">Chargeuse</th>
                  <th className="py-2 pr-3 font-medium">Origine → Destination</th>
                  <th className="py-2 pr-3 text-right font-medium">Tonnage</th>
                  <th className="py-2 pr-3 font-medium">État</th>
                  <th className="py-2 pr-3 font-medium">Statut administratif</th>
                  <th className="py-2 pr-3 font-medium">Fiche</th>
                  <th className="py-2 font-medium">Mis à jour</th>
                </tr>
              </thead>
              <tbody>
                {visibles.map((v) => {
                  const p = PHASES[phaseDe(v.etat)];
                  const t = tonnageVoyage(v);
                  return (
                    <tr key={v.id} onClick={() => naviguer(avecContexte(routeDetail('trips', v.id), { ...contexte, date }))} className="cursor-pointer border-b border-stone-100 last:border-0 hover:bg-orange-50/50">
                      <td className="py-2.5 pr-3 font-semibold text-stone-900">{v.reference}</td>
                      <td className="py-2.5 pr-3 text-stone-700">{nom(noms.vehicule, v.vehicle_id)}</td>
                      <td className="py-2.5 pr-3 text-stone-700">{nom(noms.chauffeur, v.driver_id)}</td>
                      <td className="py-2.5 pr-3 text-stone-700">{nom(noms.vehicule, v.loader_vehicle_id)}</td>
                      <td className="py-2.5 pr-3 text-stone-700">{nom(noms.site, v.departure_site_id)} → {nom(noms.site, v.arrival_site_id)}</td>
                      <td className="py-2.5 pr-3 text-right">
                        {t ? <><b className="text-stone-900">{formatNombre(t.valeur, 1)} t</b> <span className="text-xs text-stone-400">{t.nature}</span></> : <span className="text-stone-400">—</span>}
                      </td>
                      <td className="py-2.5 pr-3"><Puce teinte={p.teinte}>{estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat}</Puce></td>
                      <td className="py-2.5 pr-3">{(() => {
                        const st = statuts.get(v.id);
                        if (!st || !estStatutAdmin(st.statut_administratif)) return <span className="text-stone-400">—</span>;
                        const motifs = motifsStatut(st);
                        return <span title={motifs || undefined}><Puce teinte={STATUTS_ADMIN[st.statut_administratif].teinte}>{STATUTS_ADMIN[st.statut_administratif].libelle}</Puce>
                          {motifs && <span className="block max-w-[16rem] truncate text-xs text-stone-500">{motifs}</span>}</span>;
                      })()}</td>
                      <td className="py-2.5 pr-3"><LienFiche ficheId={fiches.get(v.id)?.fiche_id} numero={fiches.get(v.id)?.numero} etat={fiches.get(v.id)?.etat ?? null} peutEcrire={peutEcrire} /></td>
                      <td className="py-2.5 text-stone-500">
                        {v.etat_modifie_le ? new Date(v.etat_modifie_le).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : '—'}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="voyages de la date choisie, journal des événements ; statut administratif calculé (v_rotations_statut, selon vos droits)" heure={heure} />
      </Panneau>


    </div>
  );
};
