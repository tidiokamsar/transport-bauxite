import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Polygon, Polyline } from 'react-leaflet';
import { PenLine, Plus, RefreshCw, Redo2, Undo2, Upload } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { CarteCommune } from '../Carte/CarteCommune';
import { CoucheZones, type ZoneCarte } from '../Carte/CoucheZones';
import { CoucheDessin } from '../Carte/CoucheDessin';
import { longueurM } from '../Carte/calage';
import { dessinVide, reduireDessin, sansFermeture, sommetsVersTexte, texteVersSommets, type ActionDessin, type EtatDessin } from '../Carte/dessin';
import {
  COULEURS_DEFAUT, LIBELLES_TYPES_ZONE, coordonneesVersGeoJSON, formaterDuree, formaterHeure, geoJSONVersTexte, lireGeoJSON, pointsDe, urlTuiles, type Geometrie,
} from '../Carte/carte';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { AvisLimite } from '../ui/AvisLimite';
import { routeDetail } from '../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Georeperage (D-158, lot 7) : un seul referentiel geographique, celui des
// Sites et infrastructures (v_zones_site). Zones et voies saisies par liste
// de coordonnees, import GeoJSON ou dessin sur la carte (outil maison
// D-206 : sommets au clic, deplacement, insertion, annulation), ecrites
// par enregistrer_zone_site et changer_statut_zone_site (jamais
// d'ecriture directe), historisees. Evenements d'entree et de sortie
// calcules par le serveur sur les positions qualifiees, a l'heure de
// capture : des indices, jamais la preuve d'un chargement ou d'un
// dechargement (CDC 10).

interface Zone extends ZoneCarte {
  site_id: string | null; site_nom: string | null; en_vigueur: boolean; valide_du: string | null; valide_au: string | null;
  capacite: number | null; unite_capacite: string | null; description: string | null; surface_m2: number | null; longueur_m: number | null;
  presence_max_minutes: number | null; geofence_zone_id: string | null;
}
interface Evenement {
  id: string; immatriculation: string; zone_id: string; zone_code: string; zone_libelle: string; type: 'entree' | 'sortie'; survenu_le: string;
  chauffeur_nom: string | null; duree_presence_s: number | null; entree_le: string | null; incertitude_s: number | null; sous_alerte: boolean; trip_id: string | null;
}
interface Presence { vehicle_id: string; immatriculation: string; zone_id: string; zone_libelle: string; entree_le: string; duree_s: number }
interface Lib { id: string; libelle: string }
interface Importee { id: string; site_id: string; code: string; type: string; libelle: string }

const CHAMP = 'mt-1 w-full rounded border border-bordure-forte px-3 py-2';
const TYPES_GEOREPERAGE = ['zone_attente', 'depot_engins', 'zone_interdite', 'zone_temporaire', 'perimetre_site', 'poste_controle',
  'point_chargement', 'depot_reception', 'pont_bascule', 'station_carburant', 'atelier', 'zone_securite', 'route', 'troncon'];
const estVoie = (t: string) => t === 'route' || t === 'troncon';
const versLocal = (iso: string | null) => { if (!iso) return ''; const x = new Date(iso); x.setMinutes(x.getMinutes() - x.getTimezoneOffset()); return x.toISOString().slice(0, 16); };
const iso = (local: string) => (local ? new Date(local).toISOString() : null);

export default function GeofencingView() {
  const { hasPermission, profile } = useAuth();
  const peutEcrire = hasPermission('settings', 'edit') || hasPermission('trips', 'edit') || profile?.role === 'admin';
  const [zones, setZones] = useState<Zone[] | null>(null);
  const [evenements, setEvenements] = useState<Evenement[]>([]);
  const [presences, setPresences] = useState<Presence[]>([]);
  const [sites, setSites] = useState<Lib[]>([]);
  const [selection, setSelection] = useState<string | null>(null);
  const [champs, setChamps] = useState<Record<string, string> | null>(null);
  const [filtres, setFiltres] = useState({ zone: '', type: '', camion: '', jours: '7' });
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [luLe, setLuLe] = useState<Date | null>(null);
  const [tuilesServeur, setTuilesServeur] = useState<string | null>(null);
  const [importees, setImportees] = useState<Importee[]>([]);
  const [dessin, setDessin] = useState<EtatDessin>(dessinVide());
  const [dessinActif, setDessinActif] = useState(false);
  const refCarte = useRef<HTMLDivElement>(null);

  const charger = useCallback(async () => {
    const depuis = new Date(Date.now() - Number(filtres.jours) * 86400 * 1000).toISOString();
    let requete = supabase.from('v_evenements_geographiques')
      .select('id, immatriculation, zone_id, zone_code, zone_libelle, type, survenu_le, chauffeur_nom, duree_presence_s, entree_le, incertitude_s, sous_alerte, trip_id')
      .gte('survenu_le', depuis).order('survenu_le', { ascending: false }).limit(500);
    if (filtres.zone) requete = requete.eq('zone_id', filtres.zone);
    if (filtres.type) requete = requete.eq('type', filtres.type);
    if (filtres.camion.trim()) requete = requete.ilike('immatriculation', `%${filtres.camion.trim()}%`);
    const [z, e, p, s, g, im] = await Promise.all([
      supabase.from('v_zones_site').select('*').order('code'),
      requete,
      supabase.from('v_presences_zones').select('vehicle_id, immatriculation, zone_id, zone_libelle, entree_le, duree_s').order('entree_le'),
      supabase.from('sites').select('id, name').order('name'),
      supabase.rpc('gps_parametres'),
      // Noms de zones importes a valider (D-206) : forme a dessiner ici.
      supabase.from('zones_a_valider').select('id, site_id, code, type, libelle').eq('statut', 'a_valider').order('code'),
    ]);
    const err = z.error ?? e.error ?? p.error ?? s.error;
    setErreur(err?.message ?? '');
    setZones((z.data ?? []) as Zone[]);
    setEvenements((e.data ?? []) as Evenement[]);
    setPresences((p.data ?? []) as Presence[]);
    setSites((s.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    setTuilesServeur((g.data as { tuiles_url?: string | null } | null)?.tuiles_url ?? null);
    setImportees((im.data ?? []) as Importee[]);
    setLuLe(new Date());
  }, [filtres]);
  useEffect(() => { charger(); }, [charger]);

  const c = (k: string) => champs?.[k] ?? '';
  const poser = (k: string, v: string) => setChamps((x) => ({ ...(x ?? {}), [k]: v }));
  // Une geometrie importee ou existante (multi-parties, trous, point) est
  // conservee telle quelle tant que le texte n'est pas modifie.
  const apercu = useMemo(() => (!champs ? null
    : c('geojson') && c('coordonnees') === c('geojson_texte') ? { geometrie: JSON.parse(c('geojson')) as Geometrie }
      : coordonneesVersGeoJSON(c('coordonnees'), estVoie(c('type')) ? 'ligne' : 'polygone')),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [champs]);
  const geoZones = (zones ?? []).filter((z) => z.geometrie);
  const couche: ZoneCarte[] = useMemo(() => {
    const base = geoZones.filter((z) => z.id !== c('id'));
    return apercu?.geometrie && !dessinActif
      ? [...base, { id: 'apercu', code: c('code') || 'Aperçu', libelle: c('libelle') || 'nouvelle forme', type: c('type'), categorie: estVoie(c('type')) ? 'voie' : 'zone',
        statut: 'en_service', couleur: '#2563eb', geometrie: apercu.geometrie, alerte_entree: false, alerte_sortie: false, modifie_le: c('coordonnees') }]
      : base;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [zones, apercu, champs, dessinActif]);
  const cadrage = useMemo(() => couche.flatMap((z) => pointsDe(z.geometrie)), [couche]);
  const choisie = (zones ?? []).find((z) => z.id === selection) ?? null;

  const agir = (a: ActionDessin) => {
    const n = reduireDessin(dessin, a);
    setDessin(n);
    poser('coordonnees', sommetsVersTexte(n.sommets));
  };
  const basculerDessin = () => {
    if (!dessinActif) setDessin(dessinVide(sansFermeture(texteVersSommets(c('coordonnees')))));
    setDessinActif(!dessinActif);
  };
  const fermer = () => { setChamps(null); setDessinActif(false); setDessin(dessinVide()); };
  const depuisImport = (id: string) => {
    const l = importees.find((x) => x.id === id);
    setChamps((x) => ({ ...(x ?? {}), import: id, ...(l ? { site: l.site_id, type: l.type, code: l.code, libelle: l.libelle } : {}) }));
  };

  // Nouvelle zone : mode dessin actif d'emblee et carte ramenee a l'ecran ;
  // les sommets peuvent toujours etre saisis ou importes dans le formulaire.
  const ouvrir = (z?: Zone) => { setDessinActif(!z); setDessin(dessinVide()); refCarte.current?.scrollIntoView({ behavior: 'smooth', block: 'start' }); setChamps(z ? {
    id: z.id, site: z.site_id ?? '', type: z.type, code: z.code, libelle: z.libelle, coordonnees: geoJSONVersTexte(z.geometrie),
    geojson: z.geometrie ? JSON.stringify(z.geometrie) : '', geojson_texte: geoJSONVersTexte(z.geometrie),
    valide_du: versLocal(z.valide_du), valide_au: versLocal(z.valide_au), alerte_entree: String(z.alerte_entree), alerte_sortie: String(z.alerte_sortie),
    couleur: z.couleur ?? '', description: z.description ?? '', capacite: z.capacite === null ? '' : String(z.capacite), unite: z.unite_capacite ?? '',
    presence: z.presence_max_minutes === null ? '' : String(z.presence_max_minutes), motif: '',
  } : { type: 'zone_attente', alerte_entree: '', alerte_sortie: 'false', coordonnees: '' }); };

  const importer = async (fichier: File | undefined) => {
    if (!fichier) return;
    const r = lireGeoJSON(await fichier.text());
    if (r.erreur) { setErreur(r.erreur); return; }
    setErreur('');
    const texte = geoJSONVersTexte(r.geometrie as Geometrie);
    setChamps((x) => ({ ...(x ?? {}), coordonnees: texte, geojson: JSON.stringify(r.geometrie), geojson_texte: texte }));
  };

  const executer = async (action: () => PromiseLike<{ error: { message: string } | null }>, succes: string) => {
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await action();
    setBusy(false);
    if (error) { setErreur(error.message); return false; }
    setMessage(succes); await charger();
    return true;
  };

  const enregistrer = async () => {
    // Forme vide : le serveur l'exige pour une zone ou une voie, pas pour un ouvrage.
    const saisie = c('coordonnees').trim();
    if (saisie && !apercu?.geometrie) { setErreur(apercu?.erreur ?? 'Forme illisible'); return; }
    const details = {
      valide_du: iso(c('valide_du')), valide_au: iso(c('valide_au')),
      alerte_entree: c('alerte_entree') === '' ? null : c('alerte_entree') === 'true', alerte_sortie: c('alerte_sortie') === 'true',
      couleur: c('couleur') || null, description: c('description').trim() || null,
      capacite: c('capacite') ? Number(c('capacite').replace(',', '.')) : null, unite_capacite: c('capacite') ? c('unite').trim() : null,
      presence_max_minutes: c('presence') ? Number(c('presence')) : null,
    };
    const ok = c('import') && !c('id')
      ? await executer(() => supabase.rpc('creer_zone_depuis_import', {
        p_id: c('import'), p_geometrie: apercu?.geometrie ?? null, p_details: details, p_libelle: c('libelle').trim(),
      }), 'Zone créée depuis la liste importée.')
      : await executer(() => supabase.rpc('enregistrer_zone_site', {
      p_id: c('id') || null, p_site: c('site') || null, p_type: c('id') ? null : c('type'), p_code: c('id') ? null : c('code').trim(),
      p_libelle: c('libelle').trim(), p_geometrie: apercu?.geometrie ?? null, p_details: details, p_motif: c('motif').trim() || null,
    }), c('id') ? 'Objet modifié (nouvelle version à l’historique).' : 'Objet créé.');
    if (ok) fermer();
  };

  const changerStatut = (z: Zone, statut: 'en_service' | 'suspendue' | 'archivee') => {
    const motif = window.prompt(statut === 'archivee' ? `Archiver ${z.code} (définitif) : motif` : `Motif (${statut === 'suspendue' ? 'suspension' : 'remise en service'})`);
    if (!motif?.trim()) return;
    executer(() => supabase.rpc('changer_statut_zone_site', { p_id: z.id, p_statut: statut, p_motif: motif.trim() }), 'Statut modifié.');
  };
  const recalculer = () => executer(() => supabase.rpc('actualiser_evenements_geographiques'), 'Événements recalculés à partir des positions reçues.');

  const pret = champs && c('libelle').trim() && (c('id') || (c('type') && c('code').trim())) && (!c('id') || c('motif').trim())
    && (!c('capacite') || (Number(c('capacite').replace(',', '.')) > 0 && c('unite').trim()))
    && (c('type') !== 'zone_temporaire' || c('valide_au'));

  return (
    <div className="space-y-4">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-texte">Géorepérage</h1>
          <p className="text-sm text-texte-3">Zones et voies du référentiel des sites ; entrées et sorties calculées par le serveur sur les positions qualifiées, à l’heure de capture. Un événement est un indice, jamais la preuve d’un chargement ou d’un déchargement.</p>
        </div>
        <div className="flex flex-wrap gap-2">
          {peutEcrire && <button onClick={() => ouvrir()} className="inline-flex items-center gap-1 rounded-lg bg-action px-3 py-2 text-sm font-bold text-action-texte"><Plus className="h-4 w-4" /> Zone ou voie</button>}
          <button onClick={recalculer} disabled={busy} className="inline-flex items-center gap-1 rounded-lg border border-bordure-forte px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Recalculer les événements</button>
        </div>
      </header>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <AvisLimite nombre={evenements.length} limite={500} quoi="passages de zone" />
      {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

      <div className="grid gap-4 xl:grid-cols-3">
        <div ref={refCarte} className="flex flex-col gap-2 xl:col-span-2">
          {champs && (
            <div className="flex flex-wrap items-center gap-2 rounded-lg border border-action/30 bg-action-doux p-2 text-sm" aria-label="Outil de dessin">
              <button type="button" onClick={basculerDessin} aria-pressed={dessinActif}
                className={`inline-flex items-center gap-1 rounded-lg px-3 py-1.5 font-semibold ${dessinActif ? 'bg-action text-action-texte' : 'border border-orange-700 bg-surface text-action-doux-texte'}`}>
                <PenLine className="h-4 w-4" /> {dessinActif ? 'Terminer le dessin' : 'Dessiner sur la carte'}</button>
              {dessinActif && <>
                <button type="button" onClick={() => agir({ type: 'annuler' })} disabled={!dessin.passe.length} className="inline-flex items-center gap-1 rounded border border-bordure-forte bg-surface px-2 py-1.5 disabled:opacity-50"><Undo2 className="h-4 w-4" /> Annuler</button>
                <button type="button" onClick={() => agir({ type: 'retablir' })} disabled={!dessin.futur.length} className="inline-flex items-center gap-1 rounded border border-bordure-forte bg-surface px-2 py-1.5 disabled:opacity-50"><Redo2 className="h-4 w-4" /> Rétablir</button>
                <button type="button" onClick={() => agir({ type: 'effacer' })} disabled={!dessin.sommets.length} className="rounded border border-bordure-forte bg-surface px-2 py-1.5 disabled:opacity-50">Effacer</button>
                <span className="text-action-doux-texte">
                  {dessin.sommets.length === 0 ? 'Cliquez sur la carte pour poser le premier point.'
                    : `${dessin.sommets.length} point(s) posé(s)${!estVoie(c('type')) && dessin.sommets.length < 3 ? ' : au moins 3 pour une zone' : ''}.`}
                  {estVoie(c('type')) && dessin.sommets.length > 1 && ` Longueur estimée ${(longueurM(dessin.sommets) / 1000).toLocaleString('fr-FR', { maximumFractionDigits: 3 })} km (référence calculée par PostGIS).`}
                </span>
              </>}
              {!dessinActif && <span className="text-action-doux-texte">Tracez la forme sur la carte, ou saisissez ou importez les sommets dans le formulaire ci-dessous.</span>}
            </div>
          )}
          {champs && dessinActif && <p className="text-xs text-texte-3">Glissez un point pour le déplacer, clic droit pour le retirer, cliquez un petit rond entre deux points pour en insérer un.</p>}
          <div className="h-[460px]">
          <CarteCommune positions={[]} couleurs={COULEURS_DEFAUT} tuilesUrl={urlTuiles(tuilesServeur, import.meta.env.VITE_CARTE_TUILES_URL as string | undefined)}
            cadrage={cadrage}>
            {/* Pendant le dessin, les zones existantes sont affichees sans interaction :
                un clic a l'interieur d'une zone pose un point au lieu de la selectionner. */}
            {champs && dessinActif
              ? couche.map((z) => {
                  const pts = pointsDe(z.geometrie);
                  return z.categorie === 'voie'
                    ? <Polyline key={z.id} positions={pts} pathOptions={{ color: '#78716c', weight: 2 }} interactive={false} />
                    : <Polygon key={z.id} positions={pts} pathOptions={{ color: '#78716c', weight: 1, fillOpacity: 0.08 }} interactive={false} />;
                })
              : <CoucheZones zones={couche} selection={selection} onSelection={setSelection} />}
            {champs && dessinActif && <CoucheDessin sommets={dessin.sommets} nature={estVoie(c('type')) ? 'ligne' : 'polygone'} actif onAction={agir} />}
          </CarteCommune>
          </div>
        </div>
        <Panneau titre={choisie ? `${choisie.code} · ${choisie.libelle}` : 'Objet sélectionné'}>
          {!choisie ? <SansDonnees message="Cliquez une zone sur la carte ou dans la liste" /> : (
            <div className="space-y-2 text-sm">
              <p>{LIBELLES_TYPES_ZONE[choisie.type] ?? choisie.type} · {choisie.site_nom ?? 'sans site'}</p>
              <p><Puce teinte={choisie.en_vigueur ? 'vert' : 'gris'}>{choisie.en_vigueur ? 'En vigueur' : choisie.statut}</Puce>
                {choisie.alerte_entree && <> <Puce teinte="rouge">Alerte à l’entrée</Puce></>}{choisie.alerte_sortie && <> <Puce teinte="orange">Alerte à la sortie</Puce></>}</p>
              <p className="text-texte-2">{choisie.surface_m2 !== null ? `Surface ${(Number(choisie.surface_m2) / 10000).toLocaleString('fr-FR', { maximumFractionDigits: 2 })} ha` : choisie.longueur_m !== null ? `Longueur ${(Number(choisie.longueur_m) / 1000).toLocaleString('fr-FR', { maximumFractionDigits: 2 })} km` : 'Sans géométrie'}</p>
              <p className="text-xs text-texte-3">Validité : {choisie.valide_du ? formaterHeure(choisie.valide_du) : 'sans début'} → {choisie.valide_au ? formaterHeure(choisie.valide_au) : 'sans fin'}</p>
              {choisie.geofence_zone_id && <p className="text-xs text-texte-3">Zone reprise de l’ancienne liste des zones (ligne d’origine conservée).</p>}
              {peutEcrire && choisie.statut !== 'archivee' && (
                <div className="flex flex-wrap gap-2 pt-2">
                  <button onClick={() => ouvrir(choisie)} className="rounded border border-bordure-forte px-2 py-1 text-xs">Modifier</button>
                  {choisie.statut === 'en_service'
                    ? <button onClick={() => changerStatut(choisie, 'suspendue')} className="rounded border border-bordure-forte px-2 py-1 text-xs">Suspendre</button>
                    : <button onClick={() => changerStatut(choisie, 'en_service')} className="rounded border border-bordure-forte px-2 py-1 text-xs">Remettre en service</button>}
                  <button onClick={() => changerStatut(choisie, 'archivee')} className="rounded border border-danger-point/50 px-2 py-1 text-xs text-danger-texte">Archiver</button>
                </div>
              )}
            </div>
          )}
        </Panneau>
      </div>

      {champs && (
        <Panneau titre={c('id') ? `Modifier ${c('code')}` : 'Nouvelle zone ou voie'}>
          <div role="form" aria-label="Saisie de zone" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
            {!c('id') && importees.length > 0 && (
              <label className="text-sm sm:col-span-2 xl:col-span-3">Depuis la liste importée (à valider)<select value={c('import')} onChange={(e) => (e.target.value ? depuisImport(e.target.value) : poser('import', ''))} className={CHAMP}>
                <option value="">Aucune : saisie libre</option>{importees.map((l) => <option key={l.id} value={l.id}>{l.code} · {l.libelle} ({LIBELLES_TYPES_ZONE[l.type] ?? l.type})</option>)}</select></label>
            )}
            <label className="text-sm">Site{estVoie(c('type')) || c('type').startsWith('zone_') ? '' : ' *'}<select disabled={!!c('id') || !!c('import')} value={c('site')} onChange={(e) => poser('site', e.target.value)} className={CHAMP}>
              <option value="">Sans site (périmètre global)</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
            <label className="text-sm">Type *<select disabled={!!c('id') || !!c('import')} value={c('type')} onChange={(e) => poser('type', e.target.value)} className={CHAMP}>
              {TYPES_GEOREPERAGE.map((t) => <option key={t} value={t}>{LIBELLES_TYPES_ZONE[t]}</option>)}</select></label>
            <label className="text-sm">Code *<input disabled={!!c('id') || !!c('import')} value={c('code')} onChange={(e) => poser('code', e.target.value)} className={CHAMP} /></label>
            <label className="text-sm">Libellé *<input value={c('libelle')} onChange={(e) => poser('libelle', e.target.value)} className={CHAMP} /></label>
            <label className="text-sm">Valide du<input type="datetime-local" value={c('valide_du')} onChange={(e) => poser('valide_du', e.target.value)} className={CHAMP} /></label>
            <label className="text-sm">Valide au{c('type') === 'zone_temporaire' ? ' *' : ''}<input type="datetime-local" value={c('valide_au')} onChange={(e) => poser('valide_au', e.target.value)} className={CHAMP} /></label>
            <label className="text-sm">Alerte à l’entrée<select value={c('alerte_entree')} onChange={(e) => poser('alerte_entree', e.target.value)} className={CHAMP}>
              {!c('id') && <option value="">Par défaut (oui pour une zone interdite)</option>}<option value="true">Oui</option><option value="false">Non</option></select></label>
            <label className="text-sm">Alerte à la sortie<select value={c('alerte_sortie')} onChange={(e) => poser('alerte_sortie', e.target.value)} className={CHAMP}>
              <option value="false">Non</option><option value="true">Oui (zone sensible)</option></select></label>
            <label className="text-sm">Couleur<input type="text" placeholder="#rrggbb (facultatif)" value={c('couleur')} onChange={(e) => poser('couleur', e.target.value)} className={CHAMP} /></label>
            <label className="text-sm">Capacité (si connue)<input inputMode="decimal" value={c('capacite')} onChange={(e) => poser('capacite', e.target.value)} className={CHAMP} /></label>
            <label className="text-sm">Unité de la capacité{c('capacite') ? ' *' : ''}<input value={c('unite')} onChange={(e) => poser('unite', e.target.value)} placeholder="camions, tonnes…" className={CHAMP} /></label>
            <label className="text-sm">Durée de présence de référence (min)<input inputMode="numeric" value={c('presence')} onChange={(e) => poser('presence', e.target.value)} className={CHAMP} /></label>
            <label className="text-sm sm:col-span-2 xl:col-span-2">{estVoie(c('type')) ? 'Points de la ligne' : 'Sommets du polygone'} : un par ligne, « latitude, longitude »
              <textarea rows={6} value={c('coordonnees')} onChange={(e) => poser('coordonnees', e.target.value)} className={`${CHAMP} font-mono text-xs`} placeholder={'7.6125, -8.4210\n7.6131, -8.4188\n7.6102, -8.4179'} /></label>
            <div className="text-sm">
              <span>Import GeoJSON (une entité)</span>
              <label className="mt-1 flex cursor-pointer items-center gap-2 rounded border border-dashed border-bordure-forte px-3 py-2 text-texte-2">
                <Upload className="h-4 w-4" /> Choisir un fichier
                <input type="file" accept=".geojson,.json,application/geo+json,application/json" className="hidden" onChange={(e) => importer(e.target.files?.[0])} />
              </label>
              <p className="mt-2 text-xs text-texte-3">{apercu?.geometrie ? (dessinActif ? 'Forme dessinée sur la carte.' : 'Aperçu en bleu sur la carte.') : apercu?.erreur ?? ''}</p>
              <p className="mt-2 text-xs text-texte-3">Dessin : barre orange au-dessus de la carte.</p>
            </div>
            <label className="text-sm sm:col-span-2 xl:col-span-3">Description<input value={c('description')} onChange={(e) => poser('description', e.target.value)} className={CHAMP} /></label>
            {c('id') && <label className="text-sm sm:col-span-2 xl:col-span-3">Motif de la modification *<input value={c('motif')} onChange={(e) => poser('motif', e.target.value)} className={CHAMP} /></label>}
          </div>
          <div className="mt-3 flex gap-2">
            <button disabled={busy || !pret} onClick={enregistrer} className="rounded-lg bg-action px-4 py-2 text-sm font-bold text-action-texte disabled:opacity-50">Enregistrer</button>
            <button onClick={fermer} className="rounded-lg border border-bordure-forte px-4 py-2 text-sm">Annuler</button>
          </div>
        </Panneau>
      )}

      <Panneau titre={`Zones et voies (${geoZones.length} géolocalisées sur ${zones?.length ?? 0})`}>
        {zones === null ? <p role="status">Chargement…</p> : zones.length === 0 ? <SansDonnees message="Aucun objet au référentiel" detail="Créez les zones (attente, dépôt, interdite…) et les voies de chaque site." /> : (
          <div className="overflow-x-auto"><table className={TABLEAU}>
            <thead><tr className="border-b text-left text-texte-3"><th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Type</th><th className={ENTETE_COLONNE}>Site</th><th className={ENTETE_COLONNE}>Forme</th><th className={ENTETE_COLONNE}>État</th><th className={ENTETE_COLONNE}>Règles</th></tr></thead>
            <tbody>{zones.map((z) => (
              <tr key={z.id} onClick={() => setSelection(z.id)} className={`cursor-pointer border-b border-bordure ${z.id === selection ? 'bg-info-doux' : ''} ${z.statut === 'archivee' ? 'text-texte-3' : ''}`}>
                <td className={CELLULE}><span className="font-mono font-semibold">{z.code}</span> {z.libelle}</td>
                <td className={CELLULE}>{LIBELLES_TYPES_ZONE[z.type] ?? z.type}</td><td className={CELLULE}>{z.site_nom ?? 'sans site'}</td>
                <td className={`${CELLULE} text-xs`}>{z.geometrie ? z.categorie === 'voie' && z.longueur_m !== null ? `Ligne, ${(Number(z.longueur_m) / 1000).toFixed(2)} km` : z.surface_m2 !== null ? `Polygone, ${(Number(z.surface_m2) / 10000).toFixed(2)} ha` : 'Point' : <span className="text-texte-3">sans géométrie</span>}</td>
                <td className={CELLULE}><Puce teinte={z.en_vigueur ? 'vert' : z.statut === 'suspendue' ? 'orange' : 'gris'}>{z.en_vigueur ? 'En vigueur' : z.statut === 'en_service' ? 'Hors validité' : z.statut}</Puce></td>
                <td className={`${CELLULE} text-xs`}>{[z.alerte_entree && 'alerte entrée', z.alerte_sortie && 'alerte sortie'].filter(Boolean).join(', ') || '—'}</td>
              </tr>))}
            </tbody>
          </table></div>
        )}
      </Panneau>

      <Panneau titre={`Présences en cours (${presences.length})`}>
        {presences.length === 0 ? <SansDonnees message="Aucune présence en cours" detail="Seule une entrée observée ouvre une présence ; positions réservées à l’exploitation, la direction et l’administrateur (D-151)." /> : (
          <ul className="divide-y divide-bordure text-sm">{presences.map((p) => (
            <li key={`${p.vehicle_id}-${p.zone_id}`} className="flex justify-between py-2"><span><b>{p.immatriculation}</b> dans {p.zone_libelle}</span>
              <span className="text-xs text-texte-3">depuis {formaterHeure(p.entree_le)} ({formaterDuree(p.duree_s)})</span></li>))}
          </ul>
        )}
      </Panneau>

      <Panneau titre={`Événements géographiques (${evenements.length})`} action={
        <div className="flex flex-wrap gap-2 text-sm">
          <select aria-label="Filtre zone" value={filtres.zone} onChange={(e) => setFiltres({ ...filtres, zone: e.target.value })} className="rounded border border-bordure-forte px-2 py-1">
            <option value="">Toutes les zones</option>{geoZones.map((z) => <option key={z.id} value={z.id}>{z.code}</option>)}</select>
          <select aria-label="Filtre type" value={filtres.type} onChange={(e) => setFiltres({ ...filtres, type: e.target.value })} className="rounded border border-bordure-forte px-2 py-1">
            <option value="">Entrées et sorties</option><option value="entree">Entrées</option><option value="sortie">Sorties</option></select>
          <input aria-label="Filtre camion" placeholder="Camion" value={filtres.camion} onChange={(e) => setFiltres({ ...filtres, camion: e.target.value })} className="w-28 rounded border border-bordure-forte px-2 py-1" />
          <select aria-label="Filtre periode" value={filtres.jours} onChange={(e) => setFiltres({ ...filtres, jours: e.target.value })} className="rounded border border-bordure-forte px-2 py-1">
            <option value="1">24 h</option><option value="7">7 jours</option><option value="31">31 jours</option></select>
        </div>}>
        {evenements.length === 0 ? <SansDonnees message="Sans données" detail="Aucun événement sur la période, ou positions non visibles pour votre rôle (D-151)." /> : (
          <div className="overflow-x-auto"><table className={TABLEAU}>
            <thead><tr className="border-b text-left text-texte-3"><th className={ENTETE_COLONNE}>Capture</th><th className={ENTETE_COLONNE}>Camion</th><th className={ENTETE_COLONNE}>Zone</th><th className={ENTETE_COLONNE}>Événement</th><th className={ENTETE_COLONNE}>Présence</th><th className={ENTETE_COLONNE}>Voyage</th></tr></thead>
            <tbody>{evenements.map((e) => (
              <tr key={e.id} className={LIGNE_TABLEAU}>
                <td className={`${CELLULE} text-xs`}>{formaterHeure(e.survenu_le)}{e.incertitude_s !== null && <span className="block text-texte-3">à {formaterDuree(e.incertitude_s)} près</span>}</td>
                <td className={CELLULE}>{e.immatriculation}{e.chauffeur_nom && <span className="block text-xs text-texte-3">{e.chauffeur_nom}</span>}</td>
                <td className={CELLULE}>{e.zone_code} · {e.zone_libelle}</td>
                <td className={CELLULE}><Puce teinte={e.type === 'entree' ? 'bleu' : 'violet'}>{e.type === 'entree' ? 'Entrée' : 'Sortie'}</Puce>{e.sous_alerte && <> <Puce teinte="rouge">Alerte</Puce></>}</td>
                <td className={`${CELLULE} text-xs`}>{e.type === 'sortie' ? (e.entree_le ? formaterDuree(e.duree_presence_s) : 'entrée non observée') : '—'}</td>
                <td className={`${CELLULE} text-xs`}>{e.trip_id ? <a className="text-info-texte underline" href={routeDetail('trips', e.trip_id)}>voir</a> : '—'}</td>
              </tr>))}
            </tbody>
          </table></div>
        )}
        <Provenance source="v_evenements_geographiques (calcul serveur sur positions_gps qualifiées, hystérésis gps_hysteresis_*) ; v_zones_site" heure={luLe} />
      </Panneau>
    </div>
  );
}
