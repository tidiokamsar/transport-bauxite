import { useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { routeDetail, routeListe } from '../ui/routeur';
import { lire, type Lecture } from '../ui/lecture';
import { PageEtiquettes, type Etiquette } from '../Scan/EtiquettesQr';
import { contenuQr } from '../Scan/codesScan';
import { TYPES_VEHICULE, VUE_VEHICULES } from './flotte';

// Etiquettes QR des engins (D-233, sur le modele D-219) : etiquette unitaire
// depuis la fiche (?engin=<id>) ou planche A4 des engins du registre (hors
// reformes). Le QR porte l'adresse stable de la fiche de l'engin ;
// l'immatriculation est imprimee en clair et se saisit a la main si la
// camera manque. Le pompiste la scanne a la distribution de carburant.

interface LigneEngin { id: string; registration: string; brand_model: string | null; vehicle_type: string | null; statut_admin: string | null }

const COLONNES = 'id, registration, brand_model, vehicle_type, statut_admin';

export const EtiquettesEngins = ({ engin }: { engin?: string }) => {
  const [l, setL] = useState<Lecture<LigneEngin>>({ lignes: null, erreur: '' });
  useEffect(() => {
    let actif = true;
    setL({ lignes: null, erreur: '' });
    lire<LigneEngin>(engin
      ? supabase.from('vehicles').select(COLONNES).eq('id', engin)
      : supabase.from('vehicles').select(COLONNES).order('registration'), 'engins').then((r) => { if (actif) setL(r); });
    return () => { actif = false; };
  }, [engin]);
  const origine = window.location.origin;
  const candidats = useMemo<Etiquette[] | null>(() => {
    if (!l.lignes) return null;
    // Reponse verifiee : l'etiquette unitaire ne porte que l'engin demande ; la planche exclut les reformes.
    const lignes = engin ? l.lignes.filter((e) => e.id === engin) : l.lignes.filter((e) => e.statut_admin !== 'reforme');
    return lignes.filter((e) => e.registration?.trim()).map((e) => ({
      id: e.id, contenu: contenuQr(origine, 'engin', e.id), code: e.registration.trim(),
      lignes: [e.vehicle_type ? TYPES_VEHICULE[e.vehicle_type] ?? e.vehicle_type : '', e.brand_model ?? ''].filter(Boolean),
    }));
  }, [l.lignes, engin, origine]);

  return (
    <PageEtiquettes
      titre={engin ? 'Étiquette QR de l’engin' : 'Étiquettes QR des engins'}
      description="Le QR ouvre la fiche de l’engin dans SIGTB ; à la pompe, il présélectionne le camion de la distribution. L’immatriculation imprimée en clair se saisit à la main si la caméra manque."
      retour={engin ? { vers: routeDetail(VUE_VEHICULES, engin), libelle: 'Retour à la fiche' } : { vers: routeListe(VUE_VEHICULES), libelle: 'Retour au registre' }}
      candidats={candidats} erreur={l.erreur || undefined} unitaire={Boolean(engin)}
      vide={engin ? 'Engin introuvable dans vos sites autorisés.' : 'Aucun engin du registre dans vos sites autorisés.'}
    />
  );
};
