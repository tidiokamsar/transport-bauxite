import { useCallback, useEffect, useMemo, useState } from 'react';
import { Camera, CheckCircle2, XCircle } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import {
  CHAMPS_OCR, LIBELLES_CHAMPS, controlerPoids, dateHeureLocale, extraireChamps, lireRegles, niveauConfiance,
  type ChampOcr, type Controle, type Proposition,
} from '../../lib/ocr/extraction';
import { LIBELLE_MOTEUR, lireImage } from '../../lib/ocr/moteur';
import { deposerPhotoVoyage } from '../../lib/ocr/photo';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage } from '../ui/PageFormulaire';
import { Puce, SansDonnees } from '../ui/Panneau';
import { dateHeure, type VoyageRef } from './peseeContexte';
import { TexteErreur } from '../ui/Etats';

// Lecture d'un ticket CBG par photo (D-243) : l'OCR propose, la personne
// confirme. Etapes : voyage, gabarit, photo ; lecture dans le navigateur ;
// la photo est deposee en piece du voyage et la proposition brute
// enregistree (enregistrer_lecture_ocr) ; la personne corrige puis confirme
// (confirmer_lecture_ocr, qui passe par rattacher_ticket_cbg) ou rejette.
// Un champ non lu reste vide ; rien n'est ecrit comme reel sans confirmation.

const ETATS_TICKET = ['UNLOADING', 'WEIGHED_IN', 'DELIVERED', 'ACCEPTED', 'DISPUTED', 'CLOSED'];

type Gabarit = { id: string; code: string; version: number; libelle: string; etat: string; regles: unknown };
type Lecture = { id: string; statut: string; cree_le: string; confiance: number | null; motif: string | null; champs_corriges: string[] | null };
type Valeurs = Record<'ticket' | 'quand' | 'brut' | 'tare' | 'net' | 'unite' | 'immatriculation' | 'site', string>;

const VIDES: Valeurs = { ticket: '', quand: '', brut: '', tare: '', net: '', unite: '', immatriculation: '', site: '' };
const TEINTE_CONFIANCE = { eleve: 'vert', moyen: 'orange', faible: 'rouge', inconnu: 'gris' } as const;
const TEINTE_CONTROLE = { ok: 'vert', attention: 'orange', bloquant: 'rouge' } as const;
const TEINTE_STATUT: Record<string, 'bleu' | 'vert' | 'gris'> = { propose: 'bleu', confirme: 'vert', rejete: 'gris' };

const BadgeConfiance = ({ c }: { c: number | null }) => {
  const n = niveauConfiance(c);
  return <Puce teinte={TEINTE_CONFIANCE[n]}>{c === null ? 'confiance inconnue' : `confiance ${c} %`}</Puce>;
};

const ListeControles = ({ titre, controles }: { titre: string; controles: Controle[] }) => (
  <section aria-label={titre} className="rounded-xl border border-bordure bg-surface p-3 text-sm">
    <h3 className="mb-2 font-semibold text-texte-2">{titre}</h3>
    <ul className="space-y-1">{controles.map((c, i) => (
      <li key={`${c.code}-${i}`} className="flex flex-wrap items-center gap-2"><Puce teinte={TEINTE_CONTROLE[c.niveau]}>{c.niveau}</Puce><span>{c.detail}</span></li>
    ))}</ul>
  </section>
);

export const LectureTicketOcr = ({ voyages, engins, peutEcrire, voyageInitial }: {
  voyages: VoyageRef[]; engins: Map<string, string>; peutEcrire: boolean; voyageInitial: string | null;
}) => {
  const candidats = useMemo(() => voyages.filter((v) => ETATS_TICKET.includes(v.etat) || v.id === voyageInitial), [voyages, voyageInitial]);
  const [voyage, setVoyage] = useState(voyageInitial ?? '');
  const [gabarits, setGabarits] = useState<Gabarit[] | null>(null);
  const [gabaritId, setGabaritId] = useState('');
  const [fichier, setFichier] = useState<File | null>(null);
  const [apercu, setApercu] = useState<string | null>(null);
  const [etape, setEtape] = useState('');
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [proposition, setProposition] = useState<Proposition | null>(null);
  const [texte, setTexte] = useState('');
  const [lectureId, setLectureId] = useState<string | null>(null);
  const [controlesServeur, setControlesServeur] = useState<Controle[]>([]);
  const [valeurs, setValeurs] = useState<Valeurs>(VIDES);
  const [motif, setMotif] = useState('');
  const [historique, setHistorique] = useState<Lecture[] | null>(null);

  useEffect(() => {
    supabase.from('v_ocr_gabarits_actifs').select('id, code, version, libelle, etat, regles').order('code').then(({ data, error }) => {
      if (error) { setErreur(`Gabarits illisibles : ${error.message}`); setGabarits([]); return; }
      const g = (data ?? []) as Gabarit[];
      setGabarits(g);
      setGabaritId((x) => x || (g[0]?.id ?? ''));
    });
  }, []);

  const chargerHistorique = useCallback(async () => {
    if (!voyage) { setHistorique(null); return; }
    const { data, error } = await supabase.from('lectures_ocr_tickets')
      .select('id, statut, cree_le, confiance, motif, champs_corriges').eq('trip_id', voyage).order('cree_le', { ascending: false });
    setHistorique(error ? [] : (data ?? []) as Lecture[]);
  }, [voyage]);
  useEffect(() => { chargerHistorique(); }, [chargerHistorique]);

  useEffect(() => {
    if (!fichier) { setApercu(null); return; }
    const url = URL.createObjectURL(fichier);
    setApercu(url);
    return () => URL.revokeObjectURL(url);
  }, [fichier]);

  const gabarit = gabarits?.find((g) => g.id === gabaritId) ?? null;
  const v = candidats.find((x) => x.id === voyage) ?? null;

  const recommencer = () => {
    setProposition(null); setLectureId(null); setControlesServeur([]); setValeurs(VIDES); setMotif(''); setTexte('');
  };

  const lire = async () => {
    if (!fichier || !voyage || !gabarit) return;
    setErreur(''); setMessage(''); recommencer();
    try {
      const regles = lireRegles(gabarit.regles);
      setEtape('Lecture de la photo (première fois : chargement du moteur et des langues)…');
      const r = await lireImage(fichier, regles, (s, p) => setEtape(`Lecture : ${s} ${Math.round(p * 100)} %`));
      const p = extraireChamps(r.texte, regles, r.mots, r.textesZones);
      setTexte(r.texte);
      setEtape('Dépôt de la photo en pièce du voyage…');
      const photo = await deposerPhotoVoyage(voyage, fichier);
      if ('erreur' in photo) { setErreur(photo.erreur); return; }
      setEtape('Enregistrement de la proposition…');
      const champs = Object.fromEntries(CHAMPS_OCR.map((c) => [c, p[c]]));
      const { data, error } = await supabase.rpc('enregistrer_lecture_ocr', {
        p_trip_id: voyage, p_gabarit_id: gabarit.id, p_piece_jointe_id: photo.id, p_moteur: LIBELLE_MOTEUR,
        p_texte_brut: r.texte.slice(0, 20000), p_confiance: r.confiance, p_champs: champs,
      });
      if (error) { setErreur(error.message); return; }
      const res = data as { id: string; controles: Controle[] };
      setProposition(p);
      setLectureId(res.id);
      setControlesServeur(res.controles ?? []);
      // Pre-remplissage par les seules valeurs lues ; un champ non lu reste vide.
      setValeurs({
        ticket: p.ticket.valeur ?? '', quand: dateHeureLocale(p.date.valeur, p.heure.valeur) ?? '',
        brut: p.brut.valeur ?? '', tare: p.tare.valeur ?? '', net: p.net.valeur ?? '', unite: p.unite.valeur ?? '',
        immatriculation: p.immatriculation.valeur ?? '', site: p.site.valeur ?? '',
      });
      await chargerHistorique();
    } catch (e) {
      setErreur(e instanceof Error ? `Lecture impossible : ${e.message}` : 'Lecture impossible');
    } finally {
      setEtape('');
    }
  };

  const confirmer = async () => {
    if (!lectureId) return;
    setErreur(''); setMessage('');
    const quand = valeurs.quand && !Number.isNaN(Date.parse(valeurs.quand)) ? new Date(valeurs.quand).toISOString() : '';
    const { error } = await supabase.rpc('confirmer_lecture_ocr', {
      p_lecture_id: lectureId,
      p_valeurs: {
        ticket: valeurs.ticket.trim(), mesure_le: quand, brut: valeurs.brut.trim(), tare: valeurs.tare.trim(),
        net: valeurs.net.trim() || null, unite: valeurs.unite, immatriculation: valeurs.immatriculation.trim() || null,
        site: valeurs.site.trim() || null,
      },
      p_motif: motif.trim() || null,
    });
    if (error) { setErreur(error.message); return; }
    setMessage('Ticket confirmé et rattaché au voyage. Le relevé CBG importé reste la source officielle au rapprochement.');
    recommencer(); setFichier(null);
    await chargerHistorique();
  };

  const rejeter = async () => {
    if (!lectureId) return;
    setErreur(''); setMessage('');
    const { error } = await supabase.rpc('rejeter_lecture_ocr', { p_lecture_id: lectureId, p_motif: motif.trim() });
    if (error) { setErreur(error.message); return; }
    setMessage('Lecture rejetée ; la photo reste dans les pièces du voyage.');
    recommencer(); setFichier(null);
    await chargerHistorique();
  };

  const poids = controlerPoids(valeurs);
  const pret = !!lectureId && valeurs.ticket.trim() !== '' && valeurs.quand !== '' && (valeurs.unite === 't' || valeurs.unite === 'kg')
    && poids.niveau !== 'bloquant' && valeurs.brut.trim() !== '' && valeurs.tare.trim() !== '';
  const maj = (k: keyof Valeurs) => (e: { target: { value: string } }) => setValeurs((x) => ({ ...x, [k]: e.target.value }));
  const indice = (c: ChampOcr) => proposition ? <BadgeConfiance c={proposition[c].confiance} /> : null;

  if (!peutEcrire) return <SansDonnees message="Droit d'écriture sur les voyages requis" detail="La lecture d'un ticket rattache un ticket au voyage." />;

  return <div className="space-y-4">
    <p role="note" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
      L'OCR propose, vous confirmez : aucune valeur lue n'est enregistrée comme réelle sans votre confirmation. Les gabarits ne sont pas encore calibrés sur de vrais tickets CBG : vérifiez chaque champ sur la photo.
    </p>
    <div className="grid grid-cols-1 gap-3 md:grid-cols-3">
      <ChampPage libelle="Voyage *">
        <select value={voyage} onChange={(e) => { setVoyage(e.target.value); recommencer(); }} className={CHAMP_FENETRE}>
          <option value="">Choisir…</option>
          {candidats.map((x) => <option key={x.id} value={x.id}>{x.reference} · {x.planned_date} · {engins.get(x.vehicle_id ?? '') ?? 'camion ?'} · {x.etat}</option>)}
        </select>
      </ChampPage>
      <ChampPage libelle="Gabarit de lecture *" aide={gabarit ? `${gabarit.code} v${gabarit.version} (${gabarit.etat === 'essai' ? 'essai, non calibré' : gabarit.etat})` : undefined}>
        <select value={gabaritId} onChange={(e) => setGabaritId(e.target.value)} className={CHAMP_FENETRE}>
          {gabarits === null && <option>Chargement…</option>}
          {gabarits?.length === 0 && <option value="">Aucun gabarit actif</option>}
          {gabarits?.map((g) => <option key={g.id} value={g.id}>{g.libelle}</option>)}
        </select>
      </ChampPage>
      <ChampPage libelle="Photo du ticket *" aide="jpeg, png ou webp, 10 Mo au plus">
        <input type="file" accept="image/jpeg,image/png,image/webp" capture="environment" className={CHAMP_FENETRE}
          onChange={(e) => { setFichier(e.target.files?.[0] ?? null); recommencer(); }} />
      </ChampPage>
    </div>
    <div className="flex flex-wrap items-center gap-3">
      <button type="button" disabled={!fichier || !voyage || !gabarit || !!etape} onClick={lire}
        className="flex items-center gap-2 rounded-lg bg-action px-3 py-2 text-sm font-semibold text-action-texte disabled:opacity-50">
        <Camera className="h-4 w-4" /> Lire le ticket (photo)
      </button>
      {etape && <span role="status" className="text-sm text-texte-3">{etape}</span>}
    </div>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

    <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
      {apercu && <figure className="rounded-xl border border-bordure bg-surface p-2">
        <img src={apercu} alt="Photo du ticket à lire" className="max-h-[480px] w-full object-contain" />
        <figcaption className="mt-1 text-xs text-texte-3">Aperçu local ; la photo est déposée en pièce du voyage à la lecture.</figcaption>
      </figure>}
      {proposition && lectureId && <section aria-label="Champs proposés" className="space-y-3">
        <h3 className="font-semibold text-texte-2">Champs proposés, à vérifier et corriger</h3>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <ChampPage libelle={`${LIBELLES_CHAMPS.ticket} *`} aide={indice('ticket')}><input value={valeurs.ticket} onChange={maj('ticket')} className={CHAMP_FENETRE} /></ChampPage>
          <ChampPage libelle="Date et heure de pesée *" aide={<>{indice('date')} {indice('heure')}</>}>
            <input type="datetime-local" value={valeurs.quand} onChange={maj('quand')} className={CHAMP_FENETRE} /></ChampPage>
          <ChampPage libelle={`${LIBELLES_CHAMPS.brut} *`} aide={indice('brut')}><input inputMode="decimal" value={valeurs.brut} onChange={maj('brut')} className={CHAMP_FENETRE} /></ChampPage>
          <ChampPage libelle={`${LIBELLES_CHAMPS.tare} *`} aide={indice('tare')}><input inputMode="decimal" value={valeurs.tare} onChange={maj('tare')} className={CHAMP_FENETRE} /></ChampPage>
          <ChampPage libelle={LIBELLES_CHAMPS.net} aide={indice('net')} erreur={poids.niveau === 'bloquant' ? poids.detail : null}>
            <input inputMode="decimal" value={valeurs.net} onChange={maj('net')} className={CHAMP_FENETRE} /></ChampPage>
          <ChampPage libelle={`${LIBELLES_CHAMPS.unite} *`} aide={indice('unite')}>
            <select value={valeurs.unite} onChange={maj('unite')} className={CHAMP_FENETRE}>
              <option value="">Non lue : choisir</option><option value="t">tonnes (t)</option><option value="kg">kilogrammes (kg)</option>
            </select></ChampPage>
          <ChampPage libelle={LIBELLES_CHAMPS.immatriculation} aide={indice('immatriculation')}><input value={valeurs.immatriculation} onChange={maj('immatriculation')} className={CHAMP_FENETRE} /></ChampPage>
          <ChampPage libelle={LIBELLES_CHAMPS.site} aide={indice('site')}><input value={valeurs.site} onChange={maj('site')} className={CHAMP_FENETRE} /></ChampPage>
        </div>
        <ChampPage libelle="Motif" aide="Obligatoire pour un voyage déjà livré, un camion différent ou un rejet (5 caractères au moins pour un rejet).">
          <input value={motif} onChange={(e) => setMotif(e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ListeControles titre="Contrôles du serveur sur la proposition" controles={controlesServeur} />
        <p className="text-xs text-texte-3">Les contrôles sont refaits par le serveur sur les valeurs confirmées (cohérence net, camion, ticket déjà connu, relevé CBG).</p>
        <div className="flex flex-wrap gap-2">
          <button type="button" disabled={!pret} onClick={confirmer} className="flex items-center gap-2 rounded-lg bg-action px-3 py-2 text-sm font-semibold text-action-texte disabled:opacity-50">
            <CheckCircle2 className="h-4 w-4" /> Confirmer et rattacher le ticket</button>
          <button type="button" disabled={motif.trim().length < 5} onClick={rejeter} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm font-semibold text-danger-texte disabled:opacity-50">
            <XCircle className="h-4 w-4" /> Rejeter la lecture</button>
        </div>
        <details className="text-xs text-texte-3"><summary>Texte brut reconnu ({LIBELLE_MOTEUR})</summary><pre className="mt-1 whitespace-pre-wrap">{texte || '(vide)'}</pre></details>
      </section>}
    </div>

    {v && <section aria-label="Lectures du voyage" className="rounded-xl border border-bordure bg-surface p-3 text-sm">
      <h3 className="mb-2 font-semibold text-texte-2">Lectures OCR du voyage {v.reference}</h3>
      {historique === null ? <p className="text-texte-3">Chargement…</p> : historique.length === 0 ? <p className="text-texte-3">Aucune lecture.</p> :
        <ul className="space-y-1">{historique.map((l) => <li key={l.id} className="flex flex-wrap items-center gap-2">
          <Puce teinte={TEINTE_STATUT[l.statut] ?? 'gris'}>{l.statut}</Puce>
          <span>{dateHeure(l.cree_le)}</span>
          {l.confiance !== null && <span>confiance {l.confiance} %</span>}
          {l.champs_corriges && l.champs_corriges.length > 0 && <span>corrigés : {l.champs_corriges.join(', ')}</span>}
          {l.motif && <span>motif : {l.motif}</span>}
        </li>)}</ul>}
    </section>}
  </div>;
};
