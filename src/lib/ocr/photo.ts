// Depot de la photo du ticket comme piece jointe du voyage (D-083, D-243),
// avec le circuit commun : enregistrer_piece_jointe, envoi au bucket prive,
// confirmer_piece_jointe. La photo est la preuve de la lecture : aucune
// confirmation OCR sans elle (controle serveur).
import { supabase } from '../supabase';
import { controlerFichier, empreinteSha256, typeDuFichier } from '../piecesJointes';

export const deposerPhotoVoyage = async (tripId: string, fichier: File): Promise<{ id: string } | { erreur: string }> => {
  const refus = controlerFichier('voyage', fichier.name, fichier.size);
  if (refus) return { erreur: refus };
  const type = typeDuFichier('voyage', fichier.name);
  if (!type || !type.startsWith('image/')) return { erreur: 'Photo attendue (jpeg, png ou webp).' };
  const contenu = await fichier.arrayBuffer();
  const sha = await empreinteSha256(contenu);
  const { data, error } = await supabase.rpc('enregistrer_piece_jointe', {
    p_objet_type: 'voyage', p_objet_id: tripId, p_nom: fichier.name,
    p_type_mime: type, p_taille: fichier.size, p_sha256: sha,
  });
  if (error) return { erreur: `Photo non enregistrée : ${error.message}` };
  const { id, chemin } = data as { id: string; chemin: string };
  const envoi = await supabase.storage.from('pieces').upload(chemin, contenu, { contentType: type, upsert: false });
  if (envoi.error) return { erreur: `Photo non reçue par le stockage (${envoi.error.message}) : annuler la pièce inachevée dans les pièces du voyage, puis recommencer.` };
  const conf = await supabase.rpc('confirmer_piece_jointe', { p_id: id });
  if (conf.error) return { erreur: `Photo reçue mais non confirmée : ${conf.error.message}` };
  return { id };
};
