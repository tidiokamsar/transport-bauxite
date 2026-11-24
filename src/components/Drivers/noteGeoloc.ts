import { supabase } from '../../lib/supabase';

// Note d'information de geolocalisation (D-151) : lecture partagee par la
// fiche et la liste des chauffeurs. La validite fait foi au serveur
// (chauffeur_note_geoloc_valide) ; la version en vigueur (settings
// geoloc_note_version_en_vigueur) n'est lisible que par un administrateur :
// pour les autres roles elle reste inconnue, sans etre devinee.

export interface NoteGeoloc {
  id: string;
  driver_id: string;
  version_note: string;
  signee_le: string;
  piece_jointe_id: string | null;
  enregistree_le: string;
  annulee_le: string | null;
  motif_annulation: string | null;
}

export type EtatNote = 'signee' | 'perimee' | 'absente';

export const LIBELLES_NOTE: Record<EtatNote, string> = { signee: 'Signée', perimee: 'Périmée', absente: 'Absente' };

export const COLONNES_NOTE = 'id, driver_id, version_note, signee_le, piece_jointe_id, enregistree_le, annulee_le, motif_annulation';

/** Version en vigueur si le reglage est lisible, sinon null (inconnue). */
export const lireVersionEnVigueur = async (): Promise<string | null> => {
  const { data, error } = await supabase.from('settings').select('value').eq('key', 'geoloc_note_version_en_vigueur').maybeSingle();
  if (error || !data) return null;
  const v = (data.value as { value?: unknown } | null)?.value;
  return typeof v === 'string' && v.trim() ? v.trim() : null;
};

/** Note exigee pour ouvrir un service sur tablette (D-151, facultative depuis D-212) ; null si illisible. */
export const lireNoteExigee = async (): Promise<boolean | null> => {
  const { data, error } = await supabase.rpc('geoloc_note_exigee');
  return error ? null : Boolean(data);
};

/** Note active la plus recente d'un chauffeur (non annulee). */
export const noteActive = (notes: NoteGeoloc[], driverId: string): NoteGeoloc | null =>
  notes.filter((n) => n.driver_id === driverId && !n.annulee_le)
    .sort((a, b) => b.enregistree_le.localeCompare(a.enregistree_le))[0] ?? null;

/** Etat affiche ; sans version connue, une note active est retenue (regle du serveur sans reglage). */
export const etatNote = (note: NoteGeoloc | null, version: string | null): EtatNote =>
  !note ? 'absente' : version && note.version_note !== version ? 'perimee' : 'signee';
