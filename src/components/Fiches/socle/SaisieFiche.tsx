import { useCallback, useEffect, useMemo, useState } from 'react';
import { Plus, Save, ScanLine } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { offlineManager, saisirHorsLigne } from '../../../lib/offline';
import { CHAMP_FENETRE } from '../../ui/Fenetre';
import { Panneau, SansDonnees } from '../../ui/Panneau';
import { ListePieces } from '../../ui/PiecesJointes';
import { EtatFiche } from './LienFiche';
import {
  champsFormulaire, champsSection, dateFr, grilleDe, heureEtape, heureVersIso, isoVersHeure, lireFeuille, sectionDe, totalLitres, trouverFiche,
  type ColonneGabarit, type Feuille,
} from './socle';
import { adresseCanonique } from '../../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../../ui/tableau';
import { BoutonScanner, type Trouve } from '../../Scan/Scanner';
import { TexteErreur } from '../../ui/Etats';
import {
  LIBELLE_UNITE, etatCompteur, messageCompteurManquant, placerEngin, rangsSansCompteur, uniteCompteur, type UniteCompteur,
} from '../../Fuel/compteurCarburant';
import { TitreModule } from '../../ui/TitreModule';

/** Camion scanne sur une ligne FC (D-233) : dernier compteur connu lu au serveur. */
interface EnginScanne {
  vehicle_id: string; registration: string; unite: UniteCompteur;
  /** undefined : en lecture ; null : aucun releve connu. */
  precedent?: { valeur: number; source: string; releve_le: string | null } | null;
  erreur?: string;
}

// « Saisir une fiche » (D-138, gestes 3 et 4), meme page dans chaque module :
// le numero est tape ou scanne (douchette : numero puis Entree) ; l'ecran
// reprend EXACTEMENT le gabarit du papier (memes cases, meme ordre, memes
// libelles) ; le scan se joint a la fiche ; la validation revient a une autre
// personne. Avant validation, rien ne compte (regle serveur).
// Pilotes : FR (saisir_fiche_rotation, D-138), FC (saisir_fiche_carburant,
// D-140 : index de la pompe, engin lu sur la feuille, signature, aucun prix),
// FRET (saisir_fiche_remise_service, D-143 : section « formulaire », un seul
// objet ; l'immobilisation n'est cloturee qu'a la validation par le chef
// d'exploitation), FCBG (saisir_fiche_pesee_agent, D-145 : l'agent KOGON
// releve les pesees CBG ; brouillon serveur reprenable ; chaque ligne ne
// devient un releve de la source 2 qu'a la validation). Moteur generique
// (D-170, D-171) : toute fiche inscrite au registre serveur ; une grille
// parametree (points de controle de la FAV) reprend les lignes imprimees.
// D-233 : sur la FC, « Scanner le camion » (etiquette QR de l'engin ou
// immatriculation exacte) preselectionne l'engin d'une ligne ; le compteur
// (km ou heures) est exige pour chaque nouvelle distribution, ici et par la
// garde serveur ; un compteur inferieur au dernier releve est signale.

/** Types de fiche saisis au gabarit unique, avec leur fonction serveur. */
const SAISIES: Record<string, { rpc: string; ajout: string; vide: string; note: string; validee: string }> = {
  rotations: {
    rpc: 'saisir_fiche_rotation', ajout: 'Ajouter une rotation', vide: 'Aucune rotation remplie : recopier la feuille ligne par ligne.',
    note: 'Aucun poids sur la fiche : le poids officiel vient du relevé CBG. Les heures et le compteur ne modifient pas le suivi en direct du voyage.',
    validee: 'compteurs et ticket appliqués au voyage',
  },
  carburant: {
    rpc: 'saisir_fiche_carburant', ajout: 'Ajouter une distribution', vide: 'Aucune distribution remplie : recopier la feuille ligne par ligne.',
    note: "Aucun prix sur la fiche : les prix viennent des bons de livraison CBG. Les pleins ne sortent de la cuve qu'à la validation.",
    validee: 'distributions inscrites au registre carburant',
  },
  retour_atelier: {
    rpc: 'saisir_fiche_remise_service', ajout: '', vide: 'Fin des travaux et décision à recopier depuis la feuille.',
    note: "Rien n'est appliqué avant validation : l'immobilisation n'est clôturée, et l'engin remis à disposition, qu'à la validation par le chef d'exploitation (ni le saisisseur ni le chef de maintenance viseur). « Inapte » : l'immobilisation reste ouverte.",
    validee: 'remise en service appliquée selon la décision',
  },
  collecte_tickets: {
    rpc: 'saisir_fiche_pesee_agent', ajout: 'Ajouter une pesée', vide: 'Aucune pesée remplie : recopier la feuille ligne par ligne.',
    note: "L'agent KOGON relève la pesée CBG, il ne pèse pas : sa fiche ne devient jamais un ticket officiel. Chaque ligne ne devient un relevé (source 2) qu'à la validation par le chef d'exploitation, puis elle est rapprochée du relevé officiel CBG et de la rotation.",
    validee: "relevés de l'agent enregistrés (source 2) et rattachés aux rotations retrouvées",
  },
};

/** Moteur generique (D-170) : toute fiche inscrite au registre serveur. */
const GENERIQUE = {
  rpc: 'saisir_fiche_generique', ajout: 'Ajouter une ligne', vide: 'Aucune ligne remplie : recopier la feuille ligne par ligne.',
  note: "Rien n'est appliqué avant la validation par une autre personne : chaque ligne passe alors par la fonction métier du module, avec ses contrôles.",
  validee: 'lignes appliquées au module',
};

/** Types de fiche dont la grille porte une seule heure par ligne, a plat. */
const HEURE_A_PLAT = ['carburant', 'collecte_tickets'];

/** Instant ISO vers la valeur d'un champ datetime-local (heure locale). */
const isoVersLocal = (iso: string) => {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
};

type Ligne = Record<string, string>;

const ligneVide = (rang: number, tripId = ''): Ligne => ({ rang: String(rang), trip_id: tripId });

const texte = (v: unknown) => (v === null || v === undefined ? '' : typeof v === 'boolean' ? (v ? 'oui' : '') : String(v));

const lignesInitiales = (f: Feuille, colonnes: ColonneGabarit[]): Ligne[] => {
  if (f.generique) {
    if (f.generique.lignes.length) {
      return f.generique.lignes.map((l) => ({ rang: String(l.rang), trip_id: texte(l.trip_id), ...Object.fromEntries(colonnes.map((c) => [c.cle, texte(l[c.cle])])) }));
    }
    // D-171 : lignes imprimees depuis le parametrage (points de controle de la FAV), dans le meme ordre.
    if (f.lignes_parametrees?.length) return f.lignes_parametrees.map((l, i) => ({ ...ligneVide(i + 1), ...l }));
    // D-172 : feuille preremplie (FPN : positions de l'engin), memes lignes que le papier.
    if (f.preremplies?.length) {
      return f.preremplies.map((l, i) => ({ ...ligneVide(i + 1), ...Object.fromEntries(colonnes.map((c) => [c.cle, texte(l[c.cle])])) }));
    }
    return [1, 2, 3].map((r) => ligneVide(r));
  }
  if ((f.lignes ?? []).length) {
    return f.lignes.map((l) => {
      const x: Ligne = { rang: String(l.rang), trip_id: l.trip_id ?? '' };
      colonnes.forEach((c) => {
        if (c.type === 'heure') x[c.cle] = isoVersHeure(heureEtape(l, c.cle));
        else if (!['rang', 'voyage'].includes(c.type)) {
          const v = (l as unknown as Record<string, unknown>)[c.cle];
          x[c.cle] = v === null || v === undefined ? '' : String(v);
        }
      });
      return x;
    });
  }
  if (f.brouillon?.lignes?.length) return f.brouillon.lignes.map((l, i) => ({ ...l, rang: l.rang || String(i + 1) }));
  if (f.prevues.length) return f.prevues.map((p, i) => ligneVide(i + 1, p.trip_id));
  return HEURE_A_PLAT.includes(f.fiche.type) ? [1, 2, 3].map((r) => ligneVide(r)) : [ligneVide(1)];
};

export const SaisieFiche = ({ vue, numeroInitial = '' }: { vue: string; numeroInitial?: string }) => {
  const [numero, setNumero] = useState(numeroInitial);
  const [feuille, setFeuille] = useState<Feuille | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [lignes, setLignes] = useState<Ligne[]>([]);
  const [observations, setObservations] = useState('');
  const [entete, setEntete] = useState<Record<string, string>>({});
  const [motif, setMotif] = useState('');
  const [remise, setRemise] = useState<Record<string, string | boolean>>({});
  const [occupe, setOccupe] = useState(false);
  const [scans, setScans] = useState<Record<string, EnginScanne>>({});

  const colonnes = useMemo(() => grilleDe(feuille?.gabarit)?.colonnes ?? [], [feuille]);

  // garderMessage : relecture apres une saisie, une validation ou un renvoi ;
  // le message de confirmation qui vient d'etre pose reste affiche (D-178).
  const ouvrir = useCallback(async (n: string, garderMessage = false) => {
    if (!n.trim()) return;
    setErreur('');
    if (!garderMessage) setMessage('');
    const r = await trouverFiche(n);
    if (!r.id) { setFeuille(null); setErreur(r.erreur); return; }
    const l = await lireFeuille(r.id);
    setFeuille(l.feuille);
    setErreur(l.erreur);
    setScans({});
    if (l.feuille) {
      setLignes(lignesInitiales(l.feuille, grilleDe(l.feuille.gabarit)?.colonnes ?? []));
      setObservations(l.feuille.brouillon?.observations ?? l.feuille.fiche.note ?? '');
      const fx = l.feuille.fiche as unknown as Record<string, unknown>;
      const enteteBrouillon = l.feuille.generique
        ? Object.fromEntries(Object.entries(l.feuille.generique.entete).map(([k, v]) => [k, texte(v)]))
        : (l.feuille.lignes ?? []).length ? {} : l.feuille.brouillon?.entete ?? {};
      setEntete({ ...Object.fromEntries(champsSection(sectionDe(l.feuille.gabarit, 'releves')).map((c) => [c.cle, fx[c.cle] == null ? '' : c.type === 'signature' ? (fx[c.cle] ? 'oui' : '') : String(fx[c.cle])])), ...enteteBrouillon });
      setMotif('');
      const r: Record<string, unknown> = l.feuille.generique ? (l.feuille.generique.lignes[0] ?? {}) : l.feuille.remise ?? {};
      // D-173 : tout champ date et heure du formulaire se reprend en heure locale.
      const datesHeures = new Set(champsFormulaire(sectionDe(l.feuille.gabarit, 'formulaire')).filter((c) => c.type === 'date_heure').map((c) => c.cle));
      setRemise(Object.fromEntries(Object.entries(r).filter(([, v]) => v !== null && v !== undefined)
        .map(([k, v]) => [k, typeof v === 'boolean' ? v : k === 'fin_travaux' || datesHeures.has(k) ? isoVersLocal(String(v)) : String(v)])));
    }
  }, []);
  useEffect(() => { if (numeroInitial) ouvrir(numeroInitial); }, [numeroInitial, ouvrir]);

  const recharger = async () => { if (feuille) await ouvrir(feuille.fiche.numero, true); };
  const f = feuille?.fiche;
  const saisissable = !!f && f.peut_ecrire && (f.etat_visible === 'imprimee' || f.etat_visible === 'a_corriger' || f.etat === 'saisie_en_cours');
  const correction = f?.etat_visible === 'a_corriger';

  // Engin retape a la main : l'engin scanne (identifiant) ne vaut plus pour la ligne.
  const maj = (i: number, cle: string, v: string) => setLignes((ls) => ls.map((l, k) => {
    if (k !== i) return l;
    if (cle === 'engin' && l.vehicle_id) {
      const { vehicle_id: _retire, ...reste } = l;
      void _retire;
      setScans((x) => { const n = { ...x }; delete n[l.rang]; return n; });
      return { ...reste, engin: v };
    }
    return { ...l, [cle]: v };
  }));

  // D-233 : camion scanne place sur une ligne, puis dernier compteur connu (avertissement, jamais une valeur proposee).
  const camionScanne = async (t: Trouve) => {
    if (!t.engin) return;
    const { lignes: ls, index } = placerEngin(lignes, { id: t.id, registration: t.engin.registration });
    const rang = ls[index].rang;
    setLignes(ls);
    setErreur('');
    const unite = uniteCompteur(t.engin.vehicle_type);
    setScans((x) => ({ ...x, [rang]: { vehicle_id: t.id, registration: t.engin!.registration, unite } }));
    setMessage(`Camion ${t.engin.registration} placé ligne ${rang} : relevez son ${LIBELLE_UNITE[unite]} au tableau de bord.`);
    const { data, error } = await supabase.rpc('dernier_compteur_engin', { p_vehicle_id: t.id });
    const d = data as { valeur: number | null; source: string | null; releve_le: string | null } | null;
    setScans((x) => (x[rang]?.vehicle_id !== t.id ? x : {
      ...x,
      [rang]: { ...x[rang], ...(error ? { erreur: error.message } : { precedent: d && d.valeur !== null ? { valeur: Number(d.valeur), source: d.source ?? '', releve_le: d.releve_le } : null }) },
    }));
  };
  const generique = !!feuille?.generique;
  const saisie = f ? SAISIES[f.type] ?? (generique ? GENERIQUE : undefined) : undefined;
  const releves = sectionDe(feuille?.gabarit, 'releves');
  const formulaire = sectionDe(feuille?.gabarit, 'formulaire');
  const champsRemise = champsFormulaire(formulaire);
  const totaux = champsSection(sectionDe(feuille?.gabarit, 'totaux'));
  const valeurTotal = (cle: string): string => {
    if (cle === 'total_litres') return String(totalLitres(lignes.map((l) => l.litres)) ?? '—');
    if (cle === 'nombre_pesees') return String(lignes.filter((l) => (l.ticket ?? '').trim() || (l.net ?? '').trim() || (l.brut ?? '').trim()).length);
    if (cle === 'total_net') return String(totalLitres(lignes.map((l) => l.net)) ?? '—');
    const d = totalLitres([entete.index_pompe_debut]);
    const fin = totalLitres([entete.index_pompe_fin]);
    if (cle === 'ecart_index') return d !== null && fin !== null ? String(Math.round((fin - d) * 100) / 100) : '—';
    return '—';
  };

  const envoyer = async () => {
    if (!f || !feuille) return;
    if (!saisie) return;
    const p_entete = Object.fromEntries(champsSection(releves).map((c) => [c.cle, c.type === 'signature' ? entete[c.cle] === 'oui' : (entete[c.cle] ?? '').trim()]));
    // D-170 : fiche a un seul objet au moteur generique : le formulaire est la ligne 1.
    if (formulaire && generique) {
      const manquant = champsRemise.find((c) => c.obligatoire && (remise[c.cle] === undefined || remise[c.cle] === ''));
      if (manquant) { setErreur(`Champ obligatoire : ${manquant.libelle}.`); return; }
      const ligne: Record<string, unknown> = { rang: 1 };
      champsRemise.forEach((c) => {
        const v = remise[c.cle];
        if (c.observation && remise[c.observation]) ligne[c.observation] = remise[c.observation];
        if (v === undefined || v === '') return;
        ligne[c.cle] = c.type === 'date_heure' && typeof v === 'string' ? new Date(v).toISOString() : v;
      });
      setOccupe(true); setErreur('');
      const { data, error } = await supabase.rpc(saisie.rpc, {
        p_fiche_id: f.id, p_entete, p_lignes: [ligne], p_observations: observations.trim() || null, p_motif: motif.trim() || null, p_version: f.version,
      });
      setOccupe(false);
      if (error) { setErreur(error.message); return; }
      setMessage(`Fiche ${f.numero} saisie : ${(data as { ecarts: number }).ecarts} écart(s) au contrôle. Elle ne compte qu'après validation par une autre personne.`);
      await recharger();
      return;
    }
    if (formulaire) {
      const fin = typeof remise.fin_travaux === 'string' && remise.fin_travaux ? new Date(remise.fin_travaux) : null;
      if (!fin || Number.isNaN(fin.getTime()) || !remise.decision) { setErreur(saisie.vide); return; }
      const p_remise: Record<string, unknown> = { ...remise, fin_travaux: fin.toISOString() };
      setOccupe(true); setErreur('');
      const { data, error } = await supabase.rpc(saisie.rpc, {
        p_fiche_id: f.id, p_remise, p_observations: observations.trim() || null, p_motif: motif.trim() || null, p_version: f.version,
      });
      setOccupe(false);
      if (error) { setErreur(error.message); return; }
      setMessage(`Fiche ${f.numero} saisie : ${(data as { ecarts: number }).ecarts} écart(s) au contrôle. Rien n'est appliqué avant validation par le chef d'exploitation.`);
      await recharger();
      return;
    }
    // D-172 : une ligne preremplie (position seule) laissee vide n'est pas une ligne saisie.
    const prerempli = (l: Ligne, cle: string) => !feuille.generique?.lignes.length
      && texte(feuille.preremplies?.[Number(l.rang) - 1]?.[cle]) === (l[cle] ?? '').trim();
    const remplies = lignes.filter((l) => colonnes.some((c) => !['rang', 'voyage'].includes(c.type) && (l[c.cle] ?? '').trim() !== '' && !prerempli(l, c.cle)));
    if (!remplies.length) { setErreur(saisie.vide); return; }
    const p_lignes = remplies.map((l) => {
      const etapes: Record<string, string> = {};
      const o: Record<string, unknown> = { rang: Number(l.rang), etapes };
      if (l.trip_id) o.trip_id = l.trip_id;
      // D-170 : moteur generique : valeurs telles que lues (heure HH:MM a plat).
      if (generique) {
        colonnes.forEach((c) => {
          const v = (l[c.cle] ?? '').trim();
          if (!v || ['rang', 'voyage'].includes(c.type)) return;
          o[c.cle] = c.type === 'signature' || c.type === 'case' ? v === 'oui' : v;
        });
        delete o.etapes;
        return o;
      }
      colonnes.forEach((c) => {
        const v = (l[c.cle] ?? '').trim();
        if (!v || ['rang', 'voyage'].includes(c.type)) return;
        if (c.type === 'heure') {
          const iso = heureVersIso(f.date_fiche, v, f.shift_debut);
          if (iso) etapes[c.cle] = iso;
        } else if (c.type === 'signature') o[c.cle] = v === 'oui';
        else o[c.cle] = v;
      });
      // FC, FCBG : une seule heure par ligne, a plat (pas d'etapes).
      if (HEURE_A_PLAT.includes(f.type)) { Object.assign(o, etapes); delete o.etapes; }
      // D-233 : camion scanne, identifiant verifie au scan.
      if (f.type === 'carburant' && l.vehicle_id) o.vehicle_id = l.vehicle_id;
      return o;
    });
    const obligatoire = colonnes.find((c) => c.obligatoire && remplies.some((l) => !(l[c.cle] ?? '').trim()));
    if (generique && obligatoire) { setErreur(`Colonne obligatoire non remplie : ${obligatoire.libelle}.`); return; }
    if (f.type === 'carburant') {
      const sans = rangsSansCompteur(remplies, (feuille.lignes ?? []).map((x) => Number(x.rang)));
      if (sans.length) { setErreur(messageCompteurManquant(sans)); return; }
    }
    const illisible = !generique && remplies.some((l) => colonnes.some((c) => c.type === 'heure' && (l[c.cle] ?? '').trim() && !heureVersIso(f.date_fiche, l[c.cle], f.shift_debut)));
    if (illisible) { setErreur('Heure illisible : format HH:MM.'); return; }
    setOccupe(true); setErreur('');
    const args = {
      p_fiche_id: f.id, p_lignes, p_observations: observations.trim() || null, p_motif: motif.trim() || null, p_version: f.version,
      ...(f.type === 'carburant' ? { p_entete: entete } : {}),
      ...(generique ? { p_entete } : {}),
      ...(f.type === 'collecte_tickets' ? { p_entete } : {}),
    };
    // D-230 : FR, FCBG et fiches du moteur generique passent par la file hors ligne
    // (liste blanche serveur) ; en file, la saisie n'est jamais presentee comme recue.
    if (offlineManager.estAutorisee(saisie.rpc)) {
      const r = await saisirHorsLigne(saisie.rpc, args);
      setOccupe(false);
      if (r.file) { setMessage(`Fiche ${f.numero} : ${r.error?.message ?? 'en attente de synchronisation'} Suivi : Mon compte, Saisies hors connexion.`); return; }
      if (r.error) { setErreur(r.error.message); return; }
      const ecarts = (r.data as { ecarts: number }).ecarts;
      setMessage(`Fiche ${f.numero} saisie : ${ecarts} écart(s) au contrôle. Elle ne compte qu'après validation par une autre personne.`);
      await recharger();
      return;
    }
    const { data, error } = await supabase.rpc(saisie.rpc, args);
    setOccupe(false);
    if (error) { setErreur(error.message); return; }
    const n = (data as { ecarts: number }).ecarts;
    setMessage(`Fiche ${f.numero} saisie : ${n} écart(s) au contrôle. Elle ne compte qu'après validation par une autre personne.`);
    await recharger();
  };

  // FCBG : brouillon serveur (socle enregistrer_brouillon_fiche), reprenable sur un autre poste.
  const enregistrerBrouillon = async () => {
    if (!f) return;
    setOccupe(true); setErreur('');
    const { error } = await supabase.rpc('enregistrer_brouillon_pesee_agent', {
      p_fiche_id: f.id, p_brouillon: { lignes, entete, observations }, p_version: f.version,
    });
    setOccupe(false);
    if (error) { setErreur(error.message); return; }
    setMessage(`Brouillon de la fiche ${f.numero} enregistré sur le serveur : il se reprend en rouvrant ce numéro. Rien ne compte avant la saisie et la validation.`);
    await recharger();
  };

  const decider = async (valider: boolean) => {
    if (!f) return;
    setOccupe(true); setErreur('');
    const { error } = valider
      ? await supabase.rpc('valider_fiche', { p_id: f.id, p_motif: motif.trim() || null, p_version: f.version })
      : await supabase.rpc('renvoyer_fiche_correction', { p_id: f.id, p_motif: motif.trim() });
    setOccupe(false);
    if (error) { setErreur(error.message); return; }
    setMessage(valider ? `Fiche ${f.numero} validée : ${saisie?.validee ?? 'données appliquées'}.` : `Fiche ${f.numero} renvoyée à corriger.`);
    await recharger();
  };

  const observationsSection = sectionDe(feuille?.gabarit, 'observations');

  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre="Saisir une fiche" sousTitre={<>Taper ou scanner le numéro imprimé sur la feuille. L'écran reprend les cases du papier.</>} />
        <a href={adresseCanonique(`#/${vue}`)} className="text-sm font-medium text-texte-2 hover:underline">Retour au module</a>
      </div>
      <form onSubmit={(e) => { e.preventDefault(); ouvrir(numero); }} className="flex flex-wrap items-end gap-2">
        <label className="flex flex-col text-sm font-medium text-texte-2">
          Numéro de la fiche
          <span className="relative">
            <ScanLine className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-texte-3" />
            <input autoFocus value={numero} onChange={(e) => setNumero(e.target.value)} placeholder="Numéro imprimé, ex. FR-AAMMJJ-NNN"
              className={`${CHAMP_FENETRE} w-64 pl-9 font-mono`} aria-label="Numéro de la fiche" />
          </span>
        </label>
        <button type="submit" className="rounded-lg bg-action-survol px-4 py-2 text-sm font-semibold text-action-texte">Ouvrir</button>
      </form>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

      {feuille && f && (
        !saisie ? (
          <SansDonnees message={`Fiche ${f.numero}`} detail="Ce type de fiche n'a pas encore de saisie au gabarit unique." />
        ) : (
          <>
            <Panneau titre={<span className="flex flex-wrap items-center gap-2">{feuille.gabarit?.nom ?? 'Fiche'} n° <span className="font-mono">{f.numero}</span> <EtatFiche etat={f.etat} /></span>}>
              <p className="mb-3 text-sm text-texte-2">
                {[dateFr(f.date_fiche), f.site, f.cuve && `cuve ${f.cuve}`, f.immobilisation_debut && `immobilisation du ${new Date(f.immobilisation_debut).toLocaleString('fr-FR')}`,
                  f.intervention_numero && `intervention ${f.intervention_numero}`, f.shift && `shift ${f.shift}`, f.engin && `camion ${f.engin}`, f.chauffeur && `chauffeur ${f.chauffeur}`, f.agent && `${f.type === 'carburant' ? 'pompiste' : 'agent'} ${f.agent}`].filter(Boolean).join(' · ')}
                {' · '}modèle {feuille.gabarit?.code} v{feuille.gabarit?.version}
              </p>
              {correction && f.motif_renvoi && <p className="mb-3 rounded-lg bg-danger-doux p-2 text-sm text-danger-texte">À corriger : {f.motif_renvoi}</p>}
              {releves && (
                <fieldset className="mb-3 flex flex-wrap gap-3">
                  <legend className="mb-1 text-sm font-semibold text-texte-2">{releves.titre}</legend>
                  {champsSection(releves).map((c) => c.type === 'signature' ? (
                    <label key={c.cle} className="flex items-center gap-2 self-end text-sm text-texte-2">
                      <input type="checkbox" checked={entete[c.cle] === 'oui'} disabled={!saisissable} onChange={(e) => setEntete((x) => ({ ...x, [c.cle]: e.target.checked ? 'oui' : '' }))} aria-label={c.libelle} />
                      {c.libelle} (présente sur la feuille)
                    </label>
                  ) : (
                    <label key={c.cle} className="flex flex-col text-sm text-texte-2">{c.libelle}
                      <input value={entete[c.cle] ?? ''} disabled={!saisissable} inputMode={c.type === 'texte' ? undefined : 'decimal'} onChange={(e) => setEntete((x) => ({ ...x, [c.cle]: e.target.value }))}
                        className={`${CHAMP_FENETRE} ${c.type === 'texte' ? 'w-56' : 'w-40'}`} aria-label={c.libelle} />
                    </label>
                  ))}
                </fieldset>
              )}
              {feuille.engins && feuille.engins.length > 0 && (
                <datalist id={`engins-${f.id}`}>{feuille.engins.map((e) => <option key={e.id} value={e.registration} />)}</datalist>
              )}
              {formulaire && (
                <fieldset className="mb-3 grid gap-3 sm:grid-cols-2" aria-label={formulaire.titre ?? 'Formulaire'}>
                  {champsRemise.map((c) => {
                    const val = remise[c.cle];
                    const poser = (v: string | boolean) => setRemise((x) => ({ ...x, [c.cle]: v }));
                    if (c.type === 'choix') {
                      return (
                        <div key={c.cle} role="radiogroup" aria-label={c.libelle} className="text-sm text-texte-2 sm:col-span-2">
                          <p className="mb-1 font-medium">{c.libelle} *</p>
                          <div className="flex flex-wrap gap-4">{(c.options ?? []).map((o) => (
                            <label key={o.valeur} className="flex items-center gap-1">
                              <input type="radio" name={`${f.id}-${c.cle}`} checked={val === o.valeur} disabled={!saisissable} onChange={() => poser(o.valeur)} /> {o.libelle}
                            </label>
                          ))}</div>
                        </div>
                      );
                    }
                    if (c.type === 'case' || c.type === 'signature') {
                      const obs = c.observation;
                      return (
                        <div key={c.cle} className="text-sm text-texte-2">
                          <label className="flex items-center gap-2 font-medium">
                            <input type="checkbox" checked={val === true} disabled={!saisissable} onChange={(e) => poser(e.target.checked)} aria-label={c.libelle} />
                            {c.libelle}{c.type === 'signature' ? ' (présente sur la feuille)' : ''}
                          </label>
                          {obs && (
                            <input value={String(remise[obs] ?? '')} disabled={!saisissable} placeholder="Observation"
                              onChange={(e) => setRemise((x) => ({ ...x, [obs]: e.target.value }))}
                              aria-label={`${c.libelle} : observation`} className={`${CHAMP_FENETRE} mt-1`} />
                          )}
                        </div>
                      );
                    }
                    return (
                      <label key={c.cle} className={`flex flex-col text-sm font-medium text-texte-2 ${c.type === 'texte_long' ? 'sm:col-span-2' : ''}`}>
                        {c.libelle}{c.type === 'date_heure' || c.obligatoire ? ' *' : ''}
                        {c.type === 'texte_long' ? (
                          <textarea value={String(val ?? '')} rows={2} disabled={!saisissable} onChange={(e) => poser(e.target.value)} className={CHAMP_FENETRE} />
                        ) : (
                          <input value={String(val ?? '')} disabled={!saisissable} onChange={(e) => poser(e.target.value)}
                            type={c.type === 'date_heure' ? 'datetime-local' : 'text'} inputMode={c.type === 'compteur' ? 'decimal' : undefined}
                            className={CHAMP_FENETRE} />
                        )}
                      </label>
                    );
                  })}
                </fieldset>
              )}
              {!formulaire && <div className="overflow-x-auto">
                <table className={TABLEAU}>
                  <thead><tr className="border-b border-bordure text-left text-texte-3">
                    {colonnes.map((c) => <th key={c.cle} className={ENTETE_COLONNE}>{c.libelle}</th>)}
                  </tr></thead>
                  <tbody>{lignes.map((l, i) => (
                    <tr key={i} className={`${LIGNE_TABLEAU} align-top`}>
                      {colonnes.map((c) => (
                        <td key={c.cle} className={CELLULE}>
                          {c.type === 'rang' ? <span className="font-semibold">{l.rang}</span>
                            : c.type === 'voyage' ? (
                              <select value={l.trip_id} disabled={!saisissable} onChange={(e) => maj(i, 'trip_id', e.target.value)} className={`${CHAMP_FENETRE} min-w-32`} aria-label={`${c.libelle} ligne ${l.rang}`}>
                                <option value="">Hors SIGTB</option>
                                {feuille.prevues.map((p) => <option key={p.trip_id} value={p.trip_id}>{p.reference}</option>)}
                              </select>
                            ) : c.options?.length ? (
                              <select value={l[c.cle] ?? ''} disabled={!saisissable} onChange={(e) => maj(i, c.cle, e.target.value)} className={`${CHAMP_FENETRE} min-w-28`} aria-label={`${c.libelle} ligne ${l.rang}`}>
                                <option value="">—</option>
                                {c.options.map((o) => <option key={o.valeur} value={o.valeur}>{o.libelle}</option>)}
                              </select>
                            ) : c.type === 'signature' || c.type === 'case' ? (
                              <label className="flex items-center gap-1 text-xs text-texte-2">
                                <input type="checkbox" checked={l[c.cle] === 'oui'} disabled={!saisissable} onChange={(e) => maj(i, c.cle, e.target.checked ? 'oui' : '')}
                                  aria-label={`${c.libelle} ligne ${l.rang}`} /> {c.type === 'case' ? 'oui' : 'signée'}
                              </label>
                            ) : (
                              <input value={l[c.cle] ?? ''} disabled={!saisissable} onChange={(e) => maj(i, c.cle, e.target.value)}
                                list={c.type === 'engin' ? `engins-${f.id}` : undefined}
                                type={c.type === 'heure' ? 'time' : 'text'} inputMode={['km', 'compteur', 'litres', 'poids'].includes(c.type) ? 'decimal' : undefined}
                                aria-label={`${c.libelle} ligne ${l.rang}`}
                                className={`${CHAMP_FENETRE} ${c.type === 'texte' ? 'min-w-40' : c.type === 'heure' ? 'w-28' : 'w-28'}`} />
                            )}
                        </td>
                      ))}
                    </tr>
                  ))}</tbody>
                </table>
              </div>}
              {f.type === 'carburant' && Object.keys(scans).length > 0 && (
                <ul className="mt-2 space-y-1 text-sm" aria-label="Camions scannés">
                  {Object.entries(scans).map(([rang, e]) => {
                    const ligne = lignes.find((l) => l.rang === rang);
                    const etat = etatCompteur(ligne?.compteur, e.precedent?.valeur ?? null);
                    return (
                      <li key={rang} className="text-texte-2">
                        Ligne {rang} · <span className="font-mono">{e.registration}</span> · {LIBELLE_UNITE[e.unite]} :{' '}
                        {e.erreur ? `dernier relevé illisible (${e.erreur})`
                          : e.precedent === undefined ? 'lecture du dernier relevé…'
                            : e.precedent === null ? 'aucun relevé connu'
                              : `dernier relevé ${e.precedent.valeur} (${e.precedent.source}${e.precedent.releve_le ? `, ${new Date(e.precedent.releve_le).toLocaleDateString('fr-FR')}` : ''})`}
                        {etat === 'absent' && <span className="ml-1 font-semibold text-danger-texte">compteur à saisir</span>}
                        {etat === 'illisible' && <span className="ml-1 font-semibold text-danger-texte">compteur illisible</span>}
                        {etat === 'recul' && <span role="alert" className="ml-1 font-semibold text-attention-texte">inférieur au dernier relevé : sera signalé comme écart au contrôle, jamais corrigé</span>}
                      </li>
                    );
                  })}
                </ul>
              )}
              {saisissable && !formulaire && f.type === 'carburant' && (
                <div className="mt-2">
                  <BoutonScanner contexte="engin" acceptes={['engin']} libelle="Scanner le camion" surTrouve={camionScanne} />
                </div>
              )}
              {saisissable && !formulaire && (
                <button type="button" onClick={() => setLignes((ls) => [...ls, ligneVide(ls.length + 1)])} className="mt-2 flex items-center gap-1 text-sm font-semibold text-action-doux-texte">
                  <Plus className="h-4 w-4" /> {saisie.ajout}
                </button>
              )}
              {observationsSection && (
                <label className="mt-3 block text-sm font-medium text-texte-2">{observationsSection.libelle ?? 'Observations'}
                  <textarea value={observations} disabled={!saisissable} onChange={(e) => setObservations(e.target.value)} rows={2} className={CHAMP_FENETRE} />
                </label>
              )}
              {totaux.length > 0 && (
                <dl className="mt-3 flex flex-wrap gap-x-6 gap-y-1 text-sm" aria-label="Totaux">
                  {totaux.map((c) => <div key={c.cle}><dt className="inline text-texte-3">{c.libelle} : </dt><dd className="inline font-semibold text-texte">{valeurTotal(c.cle)}</dd></div>)}
                </dl>
              )}
              {feuille.notePreremplissage && !feuille.generique?.lignes.length && <p className="mt-2 text-xs text-texte-3">{feuille.notePreremplissage}</p>}
              <p className="mt-2 text-xs text-texte-3">{saisie.note}</p>
            </Panneau>

            <Panneau titre={f.type === 'collecte_tickets' ? 'Photos de la feuille et des tickets CBG' : 'Scan ou photo de la feuille'}>
              {f.type === 'collecte_tickets' && <p className="mb-2 text-xs text-texte-3">Joindre la photo de la feuille signée et celle de chaque ticket CBG relevé. Les photos restent attachées à la fiche, sans extraction automatique.</p>}
              <ListePieces objetType="fiche" objetId={f.id} peutDeposer={f.peut_ecrire} />
            </Panneau>

            {saisissable && (
              <Panneau>
                {correction && (
                  <label className="mb-3 block text-sm font-medium text-texte-2">Motif de la correction *
                    <textarea value={motif} onChange={(e) => setMotif(e.target.value)} rows={2} className={CHAMP_FENETRE} />
                  </label>
                )}
                <div className="flex flex-wrap gap-2">
                  <button onClick={envoyer} disabled={occupe || (correction && motif.trim().length < 3)} className="rounded-lg bg-action hover:bg-action-survol px-5 py-2 text-sm font-bold text-white disabled:opacity-50">
                    Enregistrer la saisie
                  </button>
                  {f.type === 'collecte_tickets' && (
                    <button type="button" onClick={enregistrerBrouillon} disabled={occupe} className="flex items-center gap-1 rounded-lg border border-bordure-forte bg-surface px-4 py-2 text-sm font-semibold text-texte-2 disabled:opacity-50">
                      <Save className="h-4 w-4" /> Enregistrer le brouillon
                    </button>
                  )}
                </div>
                {f.brouillon_le && <p className="mt-2 text-xs text-texte-3">Brouillon serveur du {new Date(f.brouillon_le).toLocaleString('fr-FR')}.</p>}
              </Panneau>
            )}

            {f.etat_visible === 'saisie' && f.etat !== 'saisie_en_cours' && (
              <Panneau titre={`Contrôle : ${feuille.ecarts.length} écart(s) avec ce que SIGTB connaît`}>
                {feuille.ecarts.length === 0 ? <p className="text-sm text-texte-2">Aucun écart.</p> : (
                  <ul className="mb-3 divide-y divide-bordure text-sm">
                    {feuille.ecarts.map((e, i) => (
                      <li key={i} className="py-1.5">
                        <span className={e.gravite === 'alerte' ? 'font-semibold text-danger-texte' : 'text-texte-2'}>{e.libelle}</span>
                        <span className="text-texte-3">{[e.objet, e.attendu && `SIGTB : ${e.attendu}`, e.constate && `fiche : ${e.constate}`].filter(Boolean).map((x) => ` · ${x}`).join('')}</span>
                      </li>
                    ))}
                  </ul>
                )}
                <p className="mb-3 text-xs text-texte-3">Les écarts sont signalés, jamais corrigés d'office. En attente de validation, les données de la fiche ne comptent pas.</p>
                {f.saisie_par_moi ? (
                  <p role="status" className="text-sm text-texte-2">Vous avez saisi cette fiche : la validation revient à une autre personne.</p>
                ) : f.peut_ecrire && (
                  <>
                    <label className="mb-3 block text-sm font-medium text-texte-2">Motif {feuille.ecarts.length ? '(obligatoire : écarts au contrôle)' : '(obligatoire pour renvoyer)'}
                      <textarea value={motif} onChange={(e) => setMotif(e.target.value)} rows={2} className={CHAMP_FENETRE} />
                    </label>
                    <div className="flex flex-wrap gap-2">
                      <button onClick={() => decider(true)} disabled={occupe} className="rounded-lg bg-green-700 px-5 py-2 text-sm font-bold text-white disabled:opacity-50">Valider</button>
                      <button onClick={() => decider(false)} disabled={occupe || motif.trim().length < 3} className="rounded-lg bg-danger px-5 py-2 text-sm font-bold text-white disabled:opacity-50">Renvoyer à corriger</button>
                    </div>
                  </>
                )}
              </Panneau>
            )}
          </>
        )
      )}
    </div>
  );
};
