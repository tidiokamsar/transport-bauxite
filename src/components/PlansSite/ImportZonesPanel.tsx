import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { LIBELLES_TYPES_ZONE, formaterHeure } from '../Carte/carte';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { classesBouton } from '../ui/classesBouton';
import { routeListe } from '../ui/routeur';
import { lireCsvZones } from './importZones';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Import d'une liste de noms de zones a valider (D-206 proposee) : CSV
// « code ; type ; libelle ». Rien n'est cree au referentiel : chaque ligne
// reste « a valider » jusqu'a ce que sa forme soit dessinee dans le
// Georeperage (bouton « Depuis la liste importee »), ou qu'elle soit rejetee.

interface Lib { id: string; libelle: string }
interface Importee {
  id: string; site_id: string; code: string; type: string; libelle: string; source: string; statut: 'a_valider' | 'creee' | 'rejetee';
  importe_le: string; traite_le: string | null; motif_rejet: string | null;
}

const CHAMP = 'mt-1 w-full rounded border border-bordure px-2 py-1 text-sm';

export const ImportZonesPanel = ({ sites, peutEcrire }: { sites: Lib[]; peutEcrire: boolean }) => {
  const [site, setSite] = useState('');
  const [source, setSource] = useState('');
  const [texte, setTexte] = useState('');
  const [lignes, setLignes] = useState<Importee[] | null>(null);
  const [retour, setRetour] = useState<{ importees: number; ignorees: { rang: number; code: string; motif: string }[] } | null>(null);
  const [motifs, setMotifs] = useState<Record<string, string>>({});
  const [erreur, setErreur] = useState('');
  const [busy, setBusy] = useState(false);
  const [luLe, setLuLe] = useState<Date | null>(null);
  const lecture = useMemo(() => lireCsvZones(texte), [texte]);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('zones_a_valider')
      .select('id, site_id, code, type, libelle, source, statut, importe_le, traite_le, motif_rejet').order('importe_le', { ascending: false }).limit(500);
    setErreur(error?.message ?? '');
    setLignes((data ?? []) as Importee[]);
    setLuLe(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const lireFichier = async (f: File | undefined) => {
    if (!f) return;
    if (f.size > 1024 * 1024) { setErreur('Fichier trop volumineux pour une liste de noms (1 Mo au plus).'); return; }
    setTexte(await f.text());
    if (!source.trim()) setSource(f.name);
  };

  const importer = async () => {
    setBusy(true); setErreur(''); setRetour(null);
    const { data, error } = await supabase.rpc('importer_zones_a_valider', {
      p_site: site, p_lignes: lecture.lignes.map(({ code, type, libelle }) => ({ code, type, libelle })), p_source: source.trim(),
    });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setRetour(data as typeof retour);
    setTexte('');
    await charger();
  };

  const rejeter = async (l: Importee) => {
    setBusy(true); setErreur('');
    const { error } = await supabase.rpc('rejeter_zone_importee', { p_id: l.id, p_motif: (motifs[l.id] ?? '').trim() });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    await charger();
  };

  const nomSite = (id: string) => sites.find((s) => s.id === id)?.libelle ?? '—';

  return (
    <div className="space-y-4">
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {peutEcrire && (
        <Panneau titre="Importer une liste de zones à valider">
          <p className="mb-3 text-sm text-texte-2">Une ligne par zone : <code>code;type;libellé</code> (point-virgule, virgule ou tabulation ; en-tête facultatif). Le type est un code
            ({Object.keys(LIBELLES_TYPES_ZONE).slice(0, 4).join(', ')}…) ou son libellé. Rien n’est créé au référentiel : chaque zone reste « à valider » jusqu’au dessin de sa forme.</p>
          <div role="form" aria-label="Import de zones" className="grid gap-3 sm:grid-cols-3">
            <label className="text-sm">Site *<select value={site} onChange={(e) => setSite(e.target.value)} className={CHAMP}>
              <option value="">Choisir</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
            <label className="text-sm">Source de la liste *<input value={source} onChange={(e) => setSource(e.target.value)} placeholder="Fichier, document, auteur" className={CHAMP} /></label>
            <label className="text-sm">Fichier CSV<input aria-label="Fichier CSV des zones" type="file" accept=".csv,.txt,text/csv,text/plain" onChange={(e) => lireFichier(e.target.files?.[0])} className="mt-1 block text-xs" /></label>
            <label className="text-sm sm:col-span-3">Ou coller la liste<textarea aria-label="Liste des zones" rows={5} value={texte} onChange={(e) => setTexte(e.target.value)}
              className={`${CHAMP} font-mono text-xs`} /></label>
          </div>
          {texte.trim() && (
            <div className="mt-3 text-sm">
              <p><b>{lecture.lignes.length}</b> ligne(s) lisible(s), <b>{lecture.refusees.length}</b> refusée(s) à la lecture.</p>
              {lecture.refusees.length > 0 && <ul className="mt-1 list-disc pl-5 text-xs text-danger-texte">{lecture.refusees.map((r) => <li key={r.rang}>Ligne {r.rang} : {r.motif}</li>)}</ul>}
            </div>
          )}
          <button type="button" onClick={importer} disabled={busy || !site || source.trim().length < 2 || lecture.lignes.length === 0} className={`mt-3 ${classesBouton('principal')}`}>
            Importer {lecture.lignes.length || ''} zone(s) à valider</button>
          {retour && <p role="status" className="mt-2 text-sm">{retour.importees} zone(s) enregistrée(s) à valider{retour.ignorees.length ? `, ${retour.ignorees.length} écartée(s) par le serveur : ${retour.ignorees.map((x) => `${x.code || `ligne ${x.rang}`} (${x.motif})`).join(' ; ')}` : ''}.</p>}
        </Panneau>
      )}

      <Panneau titre={`Zones importées (${lignes?.filter((l) => l.statut === 'a_valider').length ?? 0} à valider)`}>
        <p className="mb-3 text-xs text-texte-2">Pour créer une zone, ouvrez le <a className="text-lien underline" href={routeListe('geofencing')}>Géorepérage</a>, « Zone ou voie », choisissez la ligne dans « Depuis la liste importée » et dessinez sa forme sur la carte.</p>
        {lignes === null ? <p role="status">Chargement…</p> : lignes.length === 0 ? <SansDonnees message="Aucune zone importée" /> : (
          <div className="overflow-x-auto"><table className={TABLEAU}>
            <thead><tr className="border-b text-left text-texte-2"><th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Type</th><th className={ENTETE_COLONNE}>Site</th><th className={ENTETE_COLONNE}>Source</th><th className={ENTETE_COLONNE}>État</th><th className={ENTETE_COLONNE} /></tr></thead>
            <tbody>{lignes.map((l) => (
              <tr key={l.id} className={LIGNE_TABLEAU}>
                <td className={CELLULE}><span className="font-mono font-semibold">{l.code}</span> {l.libelle}</td>
                <td className={CELLULE}>{LIBELLES_TYPES_ZONE[l.type] ?? l.type}</td>
                <td className={CELLULE}>{nomSite(l.site_id)}</td>
                <td className={`${CELLULE} text-xs`}>{l.source}<br />{formaterHeure(l.importe_le)}</td>
                <td className={CELLULE}><Puce teinte={l.statut === 'a_valider' ? 'orange' : l.statut === 'creee' ? 'vert' : 'gris'}>{l.statut === 'a_valider' ? 'À valider' : l.statut === 'creee' ? 'Créée' : 'Rejetée'}</Puce>
                  {l.motif_rejet && <span className="block text-xs text-texte-2">{l.motif_rejet}</span>}</td>
                <td className={`${CELLULE} text-xs`}>{peutEcrire && l.statut === 'a_valider' && (
                  <div className="flex items-center gap-1">
                    <input aria-label={`Motif de rejet ${l.code}`} placeholder="Motif" value={motifs[l.id] ?? ''} onChange={(e) => setMotifs({ ...motifs, [l.id]: e.target.value })} className="w-32 rounded border border-bordure px-2 py-1" />
                    <button type="button" disabled={busy || (motifs[l.id] ?? '').trim().length < 3} onClick={() => rejeter(l)} className={classesBouton('secondaire', 'sm')}>Rejeter</button>
                  </div>)}</td>
              </tr>))}
            </tbody>
          </table></div>
        )}
        <Provenance source="zones_a_valider (import, jamais créées comme valides)" heure={luLe} />
      </Panneau>
    </div>
  );
};
