import { useEffect, useMemo, useState, type MouseEvent } from 'react';
import { CircleMarker, Tooltip, useMapEvents } from 'react-leaflet';
import { supabase } from '../../lib/supabase';
import { empreinteSha256, formaterTaille, TAILLE_MAX } from '../../lib/piecesJointes';
import { CarteCommune } from '../Carte/CarteCommune';
import { CouchePlanSite } from '../Carte/CouchePlan';
import { lireImagePlan } from '../Carte/imagePlan';
import { COULEURS_DEFAUT, formaterHeure, urlTuiles } from '../Carte/carte';
import { calculerCalage, coinsPlan, formaterErreur, lireAffine, type PointCalage } from '../Carte/calage';
import { Panneau, Provenance, Puce } from '../ui/Panneau';
import { classesBouton } from '../ui/classesBouton';
import { CELLULE, ENTETE_COLONNE, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Ecran de calage d'un plan de site (D-206 proposee) : image privee
// (piece jointe D-083), paires de points (clic sur l'image puis clic sur la
// carte, ou coordonnees saisies), transformation affine et erreur
// residuelle par point calculees immediatement dans le navigateur pour
// l'apercu, puis par le serveur (seul juge) a l'enregistrement.

export interface Plan {
  id: string; site_id: string; site_nom: string; nom: string; source_document: string; date_document: string | null; statut: 'brouillon' | 'valide' | 'retire';
  piece_jointe_id: string | null; chemin: string | null; largeur_px: number | null; hauteur_px: number | null;
  points_calage: PointCalage[] | null; transformation: unknown; residus: { rang: number; erreur_m: number }[] | null;
  erreur_max_m: number | null; erreur_rms_m: number | null; seuil_applique_m: number | null; seuil_en_vigueur_m: number | null; opacite_defaut: number;
  cree_par: string; cree_par_nom: string | null; cree_le: string; cale_par: string | null; cale_par_nom: string | null; cale_le: string | null;
  valide_par: string | null; valide_par_nom: string | null; valide_le: string | null; retire_le: string | null; motif_retrait: string | null;
}
interface Journal { id: number; action: string; motif: string | null; auteur: string | null; enregistre_le: string }

type Saisie = { x: string; y: string; lat: string; lng: string; libelle: string };
const TYPES_IMAGE: Record<string, string> = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp' };
const CHAMP = 'w-full rounded border border-bordure px-2 py-1 text-xs';
const nombre = (v: string) => (v.trim() === '' ? NaN : Number(v.replace(',', '.')));
const versSaisie = (p: PointCalage): Saisie => ({ x: String(p.x), y: String(p.y), lat: String(p.lat), lng: String(p.lng), libelle: p.libelle ?? '' });
const versPoint = (s: Saisie): PointCalage => ({ x: nombre(s.x), y: nombre(s.y), lat: nombre(s.lat), lng: nombre(s.lng), libelle: s.libelle.trim() || null });
const complet = (s: Saisie) => [s.x, s.y, s.lat, s.lng].every((v) => Number.isFinite(nombre(v)));

const ClicCarte = ({ onClic }: { onClic: (lat: number, lng: number) => void }) => {
  useMapEvents({ click: (e) => onClic(e.latlng.lat, e.latlng.lng) });
  return null;
};

/** Dimensions de l'image decodee par le navigateur. */
const dimensions = (f: Blob): Promise<{ largeur: number; hauteur: number }> => new Promise((ok, ko) => {
  const u = URL.createObjectURL(f);
  const i = new Image();
  i.onload = () => { ok({ largeur: i.naturalWidth, hauteur: i.naturalHeight }); URL.revokeObjectURL(u); };
  i.onerror = () => { ko(new Error('Image illisible par le navigateur')); URL.revokeObjectURL(u); };
  i.src = u;
});

export const CalagePlan = ({ plan, utilisateur, peutEcrire, tuilesServeur, onChange }: {
  plan: Plan; utilisateur: string | null; peutEcrire: boolean; tuilesServeur: string | null; onChange: () => Promise<void>;
}) => {
  const [url, setUrl] = useState<string | null>(null);
  const [saisies, setSaisies] = useState<Saisie[]>(() => (plan.points_calage ?? []).map(versSaisie));
  const [actif, setActif] = useState<number | null>(null);
  const [opacite, setOpacite] = useState(Number(plan.opacite_defaut));
  const [apercu, setApercu] = useState(true);
  const [motif, setMotif] = useState('');
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [etape, setEtape] = useState('');
  const [journal, setJournal] = useState<Journal[]>([]);
  const brouillon = plan.statut === 'brouillon';
  const editable = peutEcrire && brouillon;

  useEffect(() => { setSaisies((plan.points_calage ?? []).map(versSaisie)); setOpacite(Number(plan.opacite_defaut)); setActif(null); }, [plan]);
  useEffect(() => {
    let annule = false; let adresse: string | null = null;
    setUrl(null);
    if (plan.chemin) {
      lireImagePlan(plan.chemin).then((u) => { adresse = u; if (annule) URL.revokeObjectURL(u); else setUrl(u); })
        .catch((e: Error) => { if (!annule) setErreur(e.message); });
    }
    return () => { annule = true; if (adresse) URL.revokeObjectURL(adresse); };
  }, [plan.chemin]);
  useEffect(() => {
    supabase.from('journal_cartographie').select('id, action, motif, auteur, enregistre_le').eq('objet_type', 'plan_site').eq('objet_id', plan.id)
      .order('id', { ascending: false }).limit(50).then(({ data }) => setJournal((data ?? []) as Journal[]));
  }, [plan]);

  const points = useMemo(() => saisies.filter(complet).map(versPoint), [saisies]);
  const local = useMemo(() => (points.length >= 3 ? calculerCalage(points) : null), [points]);
  const calage = local && !('erreur' in local) ? local : null;
  const serveur = lireAffine(plan.transformation);
  const transformation = calage?.transformation ?? serveur;
  const seuil = plan.seuil_en_vigueur_m === null ? null : Number(plan.seuil_en_vigueur_m);
  const depasse = calage && seuil !== null && calage.erreurMax > seuil;
  const cadrage = useMemo(() => {
    const pts = points.map((p) => [p.lat, p.lng] as [number, number]);
    if (transformation && plan.largeur_px && plan.hauteur_px) pts.push(...coinsPlan(transformation, plan.largeur_px, plan.hauteur_px));
    return pts;
    // Cadrage au chargement du plan, pas a chaque point pose.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [plan.id, serveur === null]);

  const executer = async (texte: string, action: () => PromiseLike<{ error: { message: string } | null }>, succes: string) => {
    setErreur(''); setMessage(''); setEtape(texte);
    const { error } = await action();
    setEtape('');
    if (error) { setErreur(error.message); return false; }
    setMessage(succes); await onChange();
    return true;
  };

  const deposer = async (f: File | undefined) => {
    if (!f) return;
    setErreur(''); setMessage('');
    const ext = (/\.([A-Za-z0-9]+)$/.exec(f.name)?.[1] ?? '').toLowerCase();
    const type = TYPES_IMAGE[ext];
    if (!type) { setErreur('Image jpeg, png ou webp attendue (convertir un PDF en image avant le dépôt).'); return; }
    if (f.size > TAILLE_MAX) { setErreur(`Image trop volumineuse (${formaterTaille(f.size)} ; 10 Mo au plus) : réduire la résolution ou passer en jpeg.`); return; }
    if (plan.piece_jointe_id && motif.trim().length < 3) { setErreur('Motif obligatoire pour remplacer l’image (le calage sera effacé).'); return; }
    try {
      setEtape('Lecture de l’image…');
      const { largeur, hauteur } = await dimensions(f);
      const contenu = await f.arrayBuffer();
      const sha = await empreinteSha256(contenu);
      setEtape('Enregistrement de la pièce…');
      const r = await supabase.rpc('enregistrer_piece_jointe', { p_objet_type: 'plan_site', p_objet_id: plan.id, p_nom: f.name, p_type_mime: type, p_taille: f.size, p_sha256: sha });
      if (r.error) throw new Error(r.error.message);
      const { id, chemin } = r.data as { id: string; chemin: string };
      setEtape('Envoi de l’image…');
      const envoi = await supabase.storage.from('pieces').upload(chemin, contenu, { contentType: type, upsert: false });
      if (envoi.error) throw new Error(`Image non reçue par le stockage (${envoi.error.message}).`);
      const conf = await supabase.rpc('confirmer_piece_jointe', { p_id: id });
      if (conf.error) throw new Error(conf.error.message);
      await executer('Rattachement au plan…', () => supabase.rpc('rattacher_image_plan', {
        p_plan: plan.id, p_piece: id, p_largeur: largeur, p_hauteur: hauteur, p_motif: motif.trim() || null,
      }), `Image déposée (${largeur} × ${hauteur} pixels).`);
      setMotif('');
    } catch (e) {
      setErreur(e instanceof Error ? e.message : 'Dépôt impossible');
    } finally { setEtape(''); }
  };

  const clicImage = (e: MouseEvent<HTMLImageElement>) => {
    if (!editable || actif === null || !plan.largeur_px || !plan.hauteur_px) return;
    const r = e.currentTarget.getBoundingClientRect();
    const x = Math.round(((e.clientX - r.left) / r.width) * plan.largeur_px);
    const y = Math.round(((e.clientY - r.top) / r.height) * plan.hauteur_px);
    setSaisies((s) => s.map((p, i) => (i === actif ? { ...p, x: String(x), y: String(y) } : p)));
  };
  const clicCarte = (lat: number, lng: number) => {
    if (!editable || actif === null) return;
    setSaisies((s) => s.map((p, i) => (i === actif ? { ...p, lat: lat.toFixed(7), lng: lng.toFixed(7) } : p)));
  };
  const poser = (i: number, k: keyof Saisie, v: string) => setSaisies((s) => s.map((p, j) => (j === i ? { ...p, [k]: v } : p)));
  const ajouter = () => { setSaisies((s) => [...s, { x: '', y: '', lat: '', lng: '', libelle: '' }]); setActif(saisies.length); };
  const retirer = (i: number) => { setSaisies((s) => s.filter((_, j) => j !== i)); setActif(null); };

  const enregistrer = () => executer('Calcul du calage par le serveur…', () => supabase.rpc('enregistrer_calage_plan', {
    p_plan: plan.id, p_points: points, p_motif: motif.trim() || null,
  }), 'Calage enregistré : transformation et erreurs calculées par le serveur.');
  const valider = () => executer('Validation…', () => supabase.rpc('valider_plan_site', { p_plan: plan.id, p_motif: motif.trim() || null }), 'Plan validé : il peut être superposé aux cartes.');
  const retirerPlan = () => executer('Retrait…', () => supabase.rpc('retirer_plan_site', { p_plan: plan.id, p_motif: motif.trim() }), 'Plan retiré.');
  const enregistrerOpacite = () => executer('Opacité…', () => supabase.rpc('definir_opacite_plan', { p_plan: plan.id, p_opacite: opacite }), 'Opacité par défaut enregistrée.');

  const incomplets = saisies.length - points.length;
  const memePersonne = utilisateur !== null && (utilisateur === plan.cree_par || utilisateur === plan.cale_par);
  const residuServeur = (i: number) => plan.residus?.find((r) => r.rang === i + 1)?.erreur_m ?? null;
  const pointsModifies = JSON.stringify(points) !== JSON.stringify((plan.points_calage ?? []).map((p) => versPoint(versSaisie(p))));

  return (
    <Panneau titre={`Calage : ${plan.nom}`} action={<Puce teinte={brouillon ? 'orange' : plan.statut === 'valide' ? 'vert' : 'gris'}>{plan.statut}</Puce>}>
      <div className="space-y-3 text-sm">
        <p className="text-texte-2">{plan.site_nom} · source : {plan.source_document}{plan.date_document ? ` (${new Date(plan.date_document).toLocaleDateString('fr-FR')})` : ' (date inconnue)'} · créé par {plan.cree_par_nom ?? 'inconnu'}
          {plan.cale_par_nom && <> · calé par {plan.cale_par_nom}</>}{plan.valide_par_nom && <> · validé par {plan.valide_par_nom}</>}</p>
        {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
        {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-succes-texte">{message}</p>}
        {etape && <p role="status" className="text-texte-2">{etape}</p>}

        {editable && (
          <div className="flex flex-wrap items-end gap-3 rounded-lg border border-dashed border-bordure-forte p-3">
            <label className="text-sm">{plan.piece_jointe_id ? 'Remplacer l’image (efface le calage)' : 'Image du plan (jpeg, png ou webp, 10 Mo au plus)'}
              <input aria-label="Image du plan" type="file" accept="image/jpeg,image/png,image/webp,.jpg,.jpeg,.png,.webp" className="mt-1 block text-xs"
                disabled={!!etape} onChange={(e) => { deposer(e.target.files?.[0]); e.target.value = ''; }} />
            </label>
            <label className="min-w-[16rem] flex-1 text-sm">Motif (remplacement d’image, calage, validation ou retrait)
              <input value={motif} onChange={(e) => setMotif(e.target.value)} className={CHAMP} />
            </label>
          </div>
        )}

        {!plan.piece_jointe_id ? <p className="text-texte-2">Aucune image : déposez le plan pour commencer le calage.</p> : (
          <div className="grid gap-3 xl:grid-cols-2">
            <div>
              <p className="mb-1 text-xs text-texte-2">Image ({plan.largeur_px} × {plan.hauteur_px} px){editable && actif !== null ? ` : cliquez le point ${actif + 1} sur l’image` : ''}</p>
              <div className="relative max-h-[460px] overflow-auto rounded-lg border border-bordure bg-surface-2">
                {url ? (
                  <div className="relative">
                    <img src={url} alt={`Plan ${plan.nom}`} onClick={clicImage} className={`block w-full ${editable && actif !== null ? 'cursor-crosshair' : ''}`} />
                    {saisies.map((s, i) => complet(s) || (Number.isFinite(nombre(s.x)) && Number.isFinite(nombre(s.y))) ? (
                      <span key={i} className={`pointer-events-none absolute -translate-x-1/2 -translate-y-1/2 rounded-full px-1.5 text-xs font-bold text-white ${i === actif ? 'bg-info-point' : 'bg-action'}`}
                        style={{ left: `${(nombre(s.x) / (plan.largeur_px ?? 1)) * 100}%`, top: `${(nombre(s.y) / (plan.hauteur_px ?? 1)) * 100}%` }}>{i + 1}</span>
                    ) : null)}
                  </div>
                ) : <p role="status" className="p-4">Chargement de l’image…</p>}
              </div>
            </div>
            <div>
              <p className="mb-1 text-xs text-texte-2">Carte de fond{editable && actif !== null ? ` : cliquez le même point ${actif + 1} sur la carte` : ''}</p>
              <div className="h-[460px]">
                <CarteCommune positions={[]} couleurs={COULEURS_DEFAUT} plans={false} cadrage={cadrage}
                  tuilesUrl={urlTuiles(tuilesServeur, import.meta.env.VITE_CARTE_TUILES_URL as string | undefined)}>
                  {editable && <ClicCarte onClic={clicCarte} />}
                  {apercu && url && transformation && plan.largeur_px && plan.hauteur_px && (
                    <CouchePlanSite url={url} transformation={transformation} largeur={plan.largeur_px} hauteur={plan.hauteur_px} opacite={opacite} />
                  )}
                  {saisies.map((s, i) => (Number.isFinite(nombre(s.lat)) && Number.isFinite(nombre(s.lng)) ? (
                    <CircleMarker key={i} center={[nombre(s.lat), nombre(s.lng)]} radius={6}
                      pathOptions={{ color: i === actif ? '#2563eb' : '#ad4212', weight: 2, fillOpacity: 0.8 }}>
                      <Tooltip permanent direction="top">{i + 1}{s.libelle ? ` ${s.libelle}` : ''}</Tooltip>
                    </CircleMarker>
                  ) : null))}
                </CarteCommune>
              </div>
              <div className="mt-2 flex flex-wrap items-center gap-3 text-xs">
                <label className="flex items-center gap-1"><input type="checkbox" checked={apercu} onChange={(e) => setApercu(e.target.checked)} /> Aperçu superposé</label>
                <label className="flex items-center gap-2">Opacité {Math.round(opacite * 100)} %
                  <input aria-label="Opacité de l’aperçu" type="range" min={0.1} max={1} step={0.05} value={opacite} onChange={(e) => setOpacite(Number(e.target.value))} /></label>
                {peutEcrire && plan.statut !== 'retire' && Number(plan.opacite_defaut) !== opacite && (
                  <button type="button" onClick={enregistrerOpacite} disabled={!!etape} className={classesBouton('secondaire', 'sm')}>Enregistrer comme opacité par défaut</button>
                )}
              </div>
            </div>
          </div>
        )}

        {plan.piece_jointe_id && (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead><tr className="border-b text-left text-texte-2">
                <th className={ENTETE_COLONNE}>N°</th><th className={ENTETE_COLONNE}>Repère (village, carrefour…)</th><th className={ENTETE_COLONNE}>x (px)</th><th className={ENTETE_COLONNE}>y (px)</th>
                <th className={ENTETE_COLONNE}>Latitude</th><th className={ENTETE_COLONNE}>Longitude</th><th className={ENTETE_COLONNE}>Erreur (aperçu)</th><th className={ENTETE_COLONNE}>Erreur (serveur)</th><th className={ENTETE_COLONNE} />
              </tr></thead>
              <tbody>{saisies.map((s, i) => {
                const k = complet(s) ? saisies.slice(0, i).filter(complet).length : -1;
                const err = calage && k >= 0 ? calage.residus[k] : null;
                return (
                  <tr key={i} className={`border-b border-bordure ${i === actif ? 'bg-info-doux' : ''}`} onClick={() => editable && setActif(i)}>
                    <td className={`${CELLULE} font-bold`}>{i + 1}</td>
                    {(['libelle', 'x', 'y', 'lat', 'lng'] as const).map((c) => (
                      <td key={c} className={CELLULE}><input aria-label={`Point ${i + 1} ${c}`} disabled={!editable} value={s[c]} onChange={(e) => poser(i, c, e.target.value)}
                        inputMode={c === 'libelle' ? 'text' : 'decimal'} className={CHAMP} /></td>
                    ))}
                    <td className={`py-1 pr-2 ${err !== null && seuil !== null && err > seuil ? 'font-bold text-danger-texte' : ''}`}>{complet(s) ? formaterErreur(err) : 'incomplet'}</td>
                    <td className={CELLULE}>{formaterErreur(residuServeur(i))}</td>
                    <td className={CELLULE}>{editable && <button type="button" onClick={(e) => { e.stopPropagation(); retirer(i); }} className={classesBouton('fantome', 'sm')}>Retirer</button>}</td>
                  </tr>
                );
              })}</tbody>
            </table>
            {editable && <button type="button" onClick={ajouter} className={`mt-2 ${classesBouton('secondaire', 'sm')}`}>Ajouter une paire de points</button>}
          </div>
        )}

        {plan.piece_jointe_id && (
          <div className="rounded-lg bg-surface-2 p-3 text-xs">
            {local && 'erreur' in local && <p className="text-danger-texte">{local.erreur}</p>}
            {points.length < 3 && <p>Au moins 3 paires complètes ; 4 ou plus (bien réparties, aux bords du plan) pour mesurer l’erreur.</p>}
            {incomplets > 0 && <p>{incomplets} paire(s) incomplète(s), ignorée(s) par le calcul.</p>}
            {calage && <p>Aperçu : erreur maximale <b>{formaterErreur(calage.erreurMax)}</b>, quadratique moyenne {formaterErreur(calage.erreurRms)}.
              {!calage.controle && ' Avec 3 points, le calage est exact par construction : l’erreur ne contrôle rien, ajoutez un 4e point.'}</p>}
            <p>Seuil d’erreur en vigueur : {seuil === null ? 'aucun (l’erreur est seulement affichée)' : `${formaterErreur(seuil)} (au-delà, le serveur refuse le calage et la validation)`}.
              {depasse && <b className="text-danger-texte"> L’aperçu dépasse le seuil.</b>}</p>
            {plan.cale_le && <p>Calage enregistré le {formaterHeure(plan.cale_le)} : erreur maximale {formaterErreur(plan.erreur_max_m)}, quadratique {formaterErreur(plan.erreur_rms_m)}
              {plan.seuil_applique_m !== null ? `, seuil appliqué ${formaterErreur(plan.seuil_applique_m)}` : ', sans seuil'}.</p>}
          </div>
        )}

        {peutEcrire && plan.statut !== 'retire' && (
          <div className="flex flex-wrap gap-2">
            {editable && plan.piece_jointe_id && (
              <button type="button" onClick={enregistrer} disabled={!!etape || !calage || !!depasse || !pointsModifies} className={classesBouton('principal')}>Enregistrer le calage</button>
            )}
            {editable && plan.cale_le && !pointsModifies && (
              <button type="button" onClick={valider} disabled={!!etape || memePersonne} title={memePersonne ? 'Validation par une autre personne que l’auteur et que la personne qui a calé' : undefined}
                className={classesBouton('secondaire')}>Valider le plan</button>
            )}
            <button type="button" onClick={retirerPlan} disabled={!!etape || motif.trim().length < 3} className={classesBouton('danger')}>Retirer le plan (motif)</button>
            {editable && memePersonne && plan.cale_le && <p className="self-center text-xs text-texte-2">La validation revient à une autre personne (séparation des tâches).</p>}
          </div>
        )}
        {plan.statut === 'retire' && <p className="text-texte-2">Retiré le {formaterHeure(plan.retire_le)} : {plan.motif_retrait}</p>}

        <details className="text-xs">
          <summary className="cursor-pointer font-semibold">Journal du plan ({journal.length})</summary>
          <ul className="mt-2 divide-y divide-bordure">{journal.map((j) => (
            <li key={j.id} className="py-1">{formaterHeure(j.enregistre_le)} · {j.action}{j.motif ? ` : ${j.motif}` : ''}</li>))}</ul>
        </details>
        <Provenance source="v_plans_site (calage calculé par plan_calculer_calage, PostGIS) ; image en pièce jointe privée" heure={null} />
      </div>
    </Panneau>
  );
};
