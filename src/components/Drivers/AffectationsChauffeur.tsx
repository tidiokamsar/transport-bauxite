import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useSite } from '../../contexts/SiteContext';
import { LIBELLE_STATUT_POSTE, VUE_POSTES } from '../Postes/postes';
import { Relation } from '../ui/PageDetail';
import { SansDonnees } from '../ui/Panneau';
import { lireAvecDroit, type Lecture } from '../ui/lecture';
import { routeDetail } from '../ui/routeur';

// Historique d'affectation d'un chauffeur (lot R1) : equipes de poste
// (postes_equipe, driver_id) avec la date, le statut et le site du poste
// (postes), le shift (work_shifts.display_name) et l'immatriculation de
// l'engin. Lectures seules, droits du serveur ; un poste, un shift ou un
// engin illisible est dit tel, jamais devine. Aptitude du shift (HSEC 1) :
// lot R2, rien n'est affiche tant que la donnee n'existe pas.

interface Membre { id: string; poste_id: string; driver_id: string | null; vehicle_id: string | null; present: boolean | null; ajoute_le: string }
interface Poste { id: string; date_poste: string; shift_id: string | null; site_id: string | null; statut: string }
interface Ligne {
  id: string; poste_id: string; date_poste: string | null; statut: string | null; poste_visible: boolean; site_id: string | null; shift: string;
  engin: string; presence: string; ajoute_le: string;
}

const LIMITE = 50;
const unique = (l: (string | null | undefined)[]) => [...new Set(l.filter((x): x is string => Boolean(x)))];
const jour = (d: string | null) => (d ? new Date(`${d.slice(0, 10)}T00:00:00`).toLocaleDateString('fr-FR') : 'poste non visible');
const PRESENCE = (p: boolean | null) => (p === true ? 'présent' : p === false ? 'absent' : 'non pointé');

export const HistoriqueAffectation = ({ chauffeurId }: { chauffeurId: string }) => {
  const { sites } = useSite();
  const [l, setL] = useState<Lecture<Ligne>>({ lignes: null, erreur: '' });

  useEffect(() => {
    let actif = true;
    setL({ lignes: null, erreur: '' });
    (async () => {
      const m = await lireAvecDroit<Membre>(supabase.from('postes_equipe').select('id, poste_id, driver_id, vehicle_id, present, ajoute_le')
        .eq('driver_id', chauffeurId).order('ajoute_le', { ascending: false }).limit(LIMITE), 'équipes de poste');
      if (!actif) return;
      if (!m.lignes) { setL({ lignes: null, erreur: m.erreur }); return; }
      const membres = m.lignes.filter((x) => x.driver_id === chauffeurId);
      const ids = unique(membres.map((x) => x.poste_id));
      const engins = unique(membres.map((x) => x.vehicle_id));
      const vide = { lignes: [], erreur: '' };
      const [p, v] = await Promise.all([
        ids.length ? lireAvecDroit<Poste>(supabase.from('postes').select('id, date_poste, shift_id, site_id, statut').in('id', ids), 'postes') : vide,
        engins.length ? lireAvecDroit<{ id: string; registration: string }>(supabase.from('vehicles').select('id, registration').in('id', engins), 'engins') : vide,
      ]);
      if (!actif) return;
      if (!p.lignes) { setL({ lignes: null, erreur: p.erreur }); return; }
      const shifts = unique(p.lignes.map((x) => x.shift_id));
      const s = shifts.length ? await lireAvecDroit<{ id: string; display_name: string }>(supabase.from('work_shifts').select('id, display_name').in('id', shifts), 'shifts') : vide;
      if (!actif) return;
      const postes = new Map(p.lignes.map((x) => [x.id, x]));
      const immat = new Map<string, string>((v.lignes ?? []).map((x): [string, string] => [x.id, x.registration]));
      const nomShift = new Map<string, string>((s.lignes ?? []).map((x): [string, string] => [x.id, x.display_name]));
      const lignes: Ligne[] = membres.map((x) => {
        const po = postes.get(x.poste_id) ?? null;
        return {
          id: x.id, poste_id: x.poste_id, date_poste: po?.date_poste ?? null, statut: po?.statut ?? null, ajoute_le: x.ajoute_le,
          poste_visible: Boolean(po), site_id: po?.site_id ?? null,
          shift: !po ? 'poste non visible' : po.shift_id ? nomShift.get(po.shift_id) ?? (s.erreur ? 'shift non lisible' : 'shift non visible') : 'non renseigné',
          engin: !x.vehicle_id ? 'aucun engin' : immat.get(x.vehicle_id) ?? (v.erreur ? 'immatriculation non lisible' : 'engin non visible'),
          presence: PRESENCE(x.present),
        };
      }).sort((a, b) => (b.date_poste ?? '').localeCompare(a.date_poste ?? '') || b.ajoute_le.localeCompare(a.ajoute_le));
      setL({ lignes, erreur: '' });
    })();
    return () => { actif = false; };
  }, [chauffeurId]);

  return (
    <Relation titre="Historique d'affectation" lignes={l.lignes} erreur={l.erreur} cle={(x) => x.id} lien={(x) => routeDetail(VUE_POSTES, x.poste_id)}
      vide="Sans données : ce chauffeur n'a été inscrit dans l'équipe d'aucun poste" limite={LIMITE}
      note="Source : postes_equipe (équipe de poste), postes (date, statut, site), work_shifts (shift), vehicles (immatriculation). Inscription dans Postes de travail."
      colonnes={[{ libelle: 'Date du poste', valeur: (x) => jour(x.date_poste) }, { libelle: 'Shift', valeur: (x) => x.shift },
        { libelle: 'Site', valeur: (x) => (!x.poste_visible ? 'poste non visible' : x.site_id ? sites.find((si) => si.id === x.site_id)?.name ?? 'site non visible' : 'non renseigné') }, { libelle: 'Statut du poste', valeur: (x) => (x.statut ? LIBELLE_STATUT_POSTE[x.statut as keyof typeof LIBELLE_STATUT_POSTE] ?? x.statut : 'non renseigné') },
        { libelle: 'Engin', valeur: (x) => x.engin }, { libelle: 'Présence', valeur: (x) => x.presence }]} />
  );
};

/** Aptitude du shift (HSEC 1) : donnee du lot R2, absente aujourd'hui. */
export const AptitudeShift = () => (
  <section aria-label="Aptitude du shift (HSEC 1)" className="rounded-xl border border-bordure bg-surface p-4 shadow-carte sm:p-5">
    <h2 className="mb-3 font-semibold text-texte">Aptitude du shift (HSEC 1)</h2>
    <SansDonnees message="Sans données : arrive avec le lot R2" />
  </section>
);
