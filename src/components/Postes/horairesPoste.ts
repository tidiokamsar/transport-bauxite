import type { Poste } from './postes';

// Horaires et comptes des postes pour la vue d'ensemble (maquette D-286).

export interface ShiftPoste { id: string; libelle: string; debut: string | null; fin: string | null }
export interface EvenementPoste { id: string; poste_id: string; survenu_le: string; categorie: string; description: string }
export interface ComptesPoste { chauffeurs: number; engins: number; cycles: number | null }

/** Un shift est de nuit s'il commence apres 17 h ou avant 5 h. */
export const estNuit = (s?: ShiftPoste | null): boolean => {
  const h = s?.debut ? Number(s.debut.slice(0, 2)) : NaN;
  return Number.isFinite(h) ? h >= 17 || h < 5 : /nuit/i.test(s?.libelle ?? '');
};

/** Fin prevue : date du poste a l'heure de fin du shift, le lendemain si la fin precede le debut. */
export const finPrevue = (p: Poste, s?: ShiftPoste | null): Date | null => {
  if (!s?.fin) return null;
  const fin = new Date(`${p.date_poste}T${s.fin.slice(0, 5)}:00`);
  if (s.debut && s.fin.slice(0, 5) <= s.debut.slice(0, 5)) fin.setDate(fin.getDate() + 1);
  return fin;
};

export const duree = (debut: string, fin: Date | null): string | null => {
  if (!fin) return null;
  const min = Math.round((fin.getTime() - new Date(debut).getTime()) / 60000);
  if (!Number.isFinite(min) || min < 0) return null;
  return `${Math.floor(min / 60)} h ${String(min % 60).padStart(2, '0')}`;
};

