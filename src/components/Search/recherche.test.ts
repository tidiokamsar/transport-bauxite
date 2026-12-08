import { describe, expect, it } from 'vitest';
import { SOURCES_RECHERCHE, filtreOu, motifRecherche, presenter } from './recherche';
import { REGLAGES, valeurAffichee, valeurValide } from '../Settings/reglages';
import { lirePolygone } from '../Geofencing/zones';

describe('recherche globale (D-061)', () => {
  it('une source par type de resultat, colonnes reelles', () => {
    expect(SOURCES_RECHERCHE.map((s) => s.type)).toEqual(['vehicule', 'chauffeur', 'voyage', 'ordre', 'facture', 'site']);
    expect(new Set(SOURCES_RECHERCHE.map((s) => s.table)).size).toBe(SOURCES_RECHERCHE.length);
    for (const s of SOURCES_RECHERCHE) for (const f of s.filtres) expect(s.colonnes).toContain(f);
  });
  it('motif neutralise les caracteres speciaux du filtre', () => {
    expect(motifRecherche('a')).toBeNull();
    expect(motifRecherche('AB,(x)%')).toBe('AB x');
    expect(filtreOu(SOURCES_RECHERCHE[0], 'RC 12')).toBe('registration.ilike.*RC 12*,brand_model.ilike.*RC 12*');
  });
  it('libelles depuis les colonnes reelles', () => {
    expect(presenter('chauffeur', { name: 'Mamadou', license_number: 'P1', phone: null, status: 'active' }))
      .toEqual({ titre: 'Mamadou', detail: 'Permis P1 · active' });
    expect(presenter('facture', { numero: null, objet: 'Transport', statut: 'brouillon', montant_ttc: null }).titre).toBe('Brouillon sans numéro');
  });
});

describe('parametres lus par le serveur (D-061)', () => {
  it('liste fermee des cles lues par les fonctions SQL', () => {
    expect(REGLAGES.map((r) => r.cle).sort()).toEqual([
      'achats_validation_separee',
      'alerte_action_corrective_retard_active', 'alerte_controle_non_conforme_active', 'alerte_document_expire_active',
      'alerte_ecart_carburant_l', 'alerte_epi_echu_active', 'alerte_immobilisation_longue_h', 'alerte_inspection_retard_active',
      'alerte_intervention_retard_active', 'alerte_voyage_sans_ticket_h',
      'carburant_validation_separee', 'chauffeur_code_blocage_minutes', 'chauffeur_code_essais_max', 'clauses_renonciation_separee', 'consultation_offres_minimum', 'contrats_alerte_echeance_jours', 'controle_depart_exige',
      'fournisseurs_alerte_documents_jours',
      'gps_arret_minimum_minutes', 'gps_bruts_conservation_jours', 'gps_conservation_mois', 'gps_fraicheur_hors_ligne_secondes', 'gps_fraicheur_recente_secondes',
      'gps_hysteresis_m', 'gps_hysteresis_positions', 'gps_immobilisation_prolongee_minutes', 'gps_precision_aberrante_m',
      'gps_precision_imprecise_m', 'gps_rayon_arret_m', 'gps_retard_ancienne_minutes', 'gps_service_tolerance_minutes', 'gps_tolerance_futur_secondes',
      'gps_trajet_coupure_minutes', 'gps_trajet_periode_max_jours', 'gps_vitesse_max_kmh',
      'kilometrage_validation_separee', 'mfa_exige', 'paiements_validation_separee',
      'planification_cloture_separee', 'pneu_inspection_max_jours', 'pneu_profondeur_min_mm', 'pneu_reforme_precoce_km', 'prise_poste_hse_exigee',
      'tolerance_controle_loueur_pct', 'tolerance_poids_cbg_t',
    ]);
  });
  it('format controle comme valider_reglage', () => {
    const tol = REGLAGES.find((r) => r.cle === 'tolerance_poids_cbg_t')!;
    const mfa = REGLAGES.find((r) => r.cle === 'mfa_exige')!;
    expect(valeurValide(tol, '0.5')).toBe(true);
    expect(valeurValide(tol, '-1')).toBe(false);
    expect(valeurValide(mfa, 'oui')).toBe(false);
    expect(valeurAffichee(tol, undefined)).toBe('Absent : 0 t : tout écart est signalé.');
    expect(valeurAffichee(mfa, 'false')).toBe('Non');
    const offres = REGLAGES.find((r) => r.cle === 'consultation_offres_minimum')!;
    expect(valeurValide(offres, '2')).toBe(true);
    expect(valeurValide(offres, '1.5')).toBe(false);
    expect(valeurValide(offres, '0')).toBe(false);
    const gps = REGLAGES.find((r) => r.cle === 'gps_conservation_mois')!;
    expect(valeurValide(gps, '12')).toBe(true);
    expect(valeurValide(gps, '0')).toBe(false);
  });
});

describe('zone de georeperage (D-061)', () => {
  it('polygone : au moins trois sommets valides', () => {
    expect(lirePolygone('10, -13\n10.1, -13\n10.1, -13.1')).toEqual([[10, -13], [10.1, -13], [10.1, -13.1]]);
    expect(lirePolygone('10, -13\n10.1, -13')).toBeNull();
    expect(lirePolygone('10, -13\n10.1, -13\n95, 0')).toBeNull();
  });
});
