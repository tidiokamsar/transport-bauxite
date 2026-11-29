import { useMemo } from 'react';
import { supabase } from '../../lib/supabase';
import { routeDetail } from '../ui/routeur';
import { PageEtiquettes, type Etiquette } from '../Scan/EtiquettesQr';
import { contenuQr } from '../Scan/codesScan';
import { VUE_PNEUS, routeEspace, useLecture } from './socle';

// Etiquettes QR des pneus (D-219) : etiquette unitaire depuis la fiche
// (?pneu=<id>) ou planche A4 des pneus du parc (hors reformes). Le QR porte
// l'adresse de la fiche ; le code SIGTB permanent est imprime en clair.

interface LignePneu { id: string; code_sigtb: string; numero_serie: string | null; brand: string | null; model: string | null; dimension: string | null; status: string }

const COLONNES = 'id, code_sigtb, numero_serie, brand, model, dimension, status';

export const EtiquettesPneus = ({ pneu }: { pneu?: string }) => {
  const l = useLecture<LignePneu>(
    () => (pneu ? supabase.from('tires').select(COLONNES).eq('id', pneu) : supabase.from('tires').select(COLONNES).neq('status', 'retired').order('code_sigtb')),
    'pneus', [pneu],
  );
  const origine = window.location.origin;
  const candidats = useMemo<Etiquette[] | null>(() => {
    if (!l.lignes) return null;
    // Reponse verifiee : l'etiquette unitaire ne porte que le pneu demande.
    const lignes = pneu ? l.lignes.filter((p) => p.id === pneu) : l.lignes.filter((p) => p.status !== 'retired');
    return lignes.filter((p) => p.code_sigtb).map((p) => ({
      id: p.id, contenu: contenuQr(origine, 'pneu', p.id), code: p.code_sigtb,
      lignes: [p.numero_serie ? `N° série ${p.numero_serie}` : 'Sans numéro de série', [p.brand, p.model].filter(Boolean).join(' '), p.dimension ?? ''].filter(Boolean),
    }));
  }, [l.lignes, pneu, origine]);

  return (
    <PageEtiquettes
      titre={pneu ? 'Étiquette QR du pneu' : 'Étiquettes QR des pneus'}
      description="Le QR ouvre la fiche du pneu dans SIGTB ; le code SIGTB imprimé en clair se saisit à la main si la caméra manque."
      retour={pneu ? { vers: routeDetail(VUE_PNEUS, pneu), libelle: 'Retour à la fiche' } : { vers: routeEspace('registre'), libelle: 'Retour au registre' }}
      candidats={candidats} erreur={l.erreur || undefined} unitaire={Boolean(pneu)}
      vide={pneu ? 'Pneu introuvable dans vos sites autorisés.' : 'Aucun pneu du parc dans vos sites autorisés.'}
    />
  );
};
