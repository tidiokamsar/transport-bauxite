// Parametres generaux (D-061) : seules les cles de `settings` reellement
// lues par les fonctions serveur sont proposees, avec leur effet et le
// comportement applique quand la cle est absente. Le format est controle
// par le declencheur `valider_reglage` (migration 20261118180000).

export type TypeReglage = 'booleen' | 'nombre' | 'entier';

export interface Reglage {
  cle: string;
  libelle: string;
  type: TypeReglage;
  /** Effet reel, tel que code dans la fonction serveur qui lit la cle. */
  effet: string;
  /** Comportement du serveur quand la cle est absente. */
  siAbsent: string;
  /** Lecteur cote serveur (fonction SQL) et decision de reference. */
  lecteur: string;
  unite?: string;
  /** Ecran dedie qui gere deja ce reglage (lecture seule ici). */
  ecran?: { vue: string; libelle: string };
}

export const REGLAGES: Reglage[] = [
  {
    cle: 'mfa_exige', libelle: 'Double authentification exigée', type: 'booleen',
    effet: 'Les droits par utilisateur, les rectifications de tickets et la signature de facture exigent une session à double authentification (aal2).',
    siAbsent: 'Non exigée.', lecteur: 'garde_aal2 (D-040)',
    ecran: { vue: 'securite-compte', libelle: 'Menu du compte > Sécurité du compte' },
  },
  {
    cle: 'carburant_validation_separee', libelle: 'Carburant : validation par une autre personne', type: 'booleen',
    effet: 'Un mouvement ou un inventaire de carburant est validé par une autre personne que son auteur.',
    siAbsent: 'Exigée.', lecteur: 'validation_carburant_separee (D-041)',
  },
  {
    cle: 'kilometrage_validation_separee', libelle: 'Distances : validation par une autre personne', type: 'booleen',
    effet: 'La distance d\'un voyage est validée par une autre personne que l\'auteur des relevés compteur.',
    siAbsent: 'Exigée.', lecteur: 'valider_distance_voyage (D-043)',
  },
  {
    cle: 'achats_validation_separee', libelle: 'Achats : approbation par une autre personne', type: 'booleen',
    effet: 'Le demandeur d\'un bon de commande ne peut pas l\'approuver.',
    siAbsent: 'Exigée.', lecteur: 'decider_bon_commande (D-053)',
  },
  {
    cle: 'paiements_validation_separee', libelle: 'Paiements : approbation par une autre personne', type: 'booleen',
    effet: 'Le proposant d\'un paiement fournisseur ne peut pas l\'approuver.',
    siAbsent: 'Exigée.', lecteur: 'decider_paiement (D-055)',
  },
  {
    cle: 'planification_cloture_separee', libelle: 'Planification : clôture par une autre personne', type: 'booleen',
    effet: 'La clôture de planification d\'une journée et d\'un site revient à une autre personne que l\'auteur des objectifs en vigueur.',
    siAbsent: 'Non exigée.', lecteur: 'cloturer_planification (D-063)',
  },
  {
    cle: 'clauses_renonciation_separee', libelle: 'Clauses : renonciation par une autre personne', type: 'booleen',
    effet: 'Écarter une pénalité, un bonus ou une retenue calculé revient à une personne qui a le droit d\'approbation des contrats et qui n\'a pas calculé la proposition. L\'application d\'une clause reste soumise à la signature de la facture par le Directeur Général.',
    siAbsent: 'Exigée.', lecteur: 'decider_clause (D-065)',
  },
  {
    cle: 'controle_depart_exige', libelle: 'Contrôle avant départ exigé', type: 'booleen',
    effet: 'Un camion ne passe au chargement qu\'avec un contrôle avant départ du jour qui n\'est pas non conforme.',
    siAbsent: 'Non exigé.', lecteur: 'garde_controle_depart sur trip_events (D-054)',
    ecran: { vue: 'controles-depart', libelle: 'RH & Sécurité > Contrôles avant départ' },
  },
  {
    cle: 'prise_poste_hse_exigee', libelle: 'Prise de poste HSE exigée au départ', type: 'booleen',
    effet: 'Un chauffeur ne part au chargement qu’avec une prise de poste HSE (HSEC 1) du jour et du quart du voyage. Un chauffeur déclaré inapte est refusé dans tous les cas.',
    siAbsent: 'Non exigée : seule l’inaptitude déclarée bloque.', lecteur: 'garde_depart_ressources sur trip_events (D-279)',
    ecran: { vue: 'prises-poste', libelle: 'RH & Sécurité > Prises de poste HSE' },
  },
  {
    cle: 'tolerance_poids_cbg_t', libelle: 'Tolérance de poids CBG', type: 'nombre', unite: 't',
    effet: 'Écart de poids net accepté entre le relevé CBG et le ticket SIGTB avant de signaler un écart de poids.',
    siAbsent: '0 t : tout écart est signalé.', lecteur: 'rapprocher_releve_cbg (D-050)',
  },
  {
    cle: 'tolerance_controle_loueur_pct', libelle: 'Tolérance du contrôle des factures du loueur', type: 'nombre', unite: '%',
    effet: 'Un écart positif inférieur à ce pourcentage du montant attendu reste affiché mais n’est pas réclamé au loueur.',
    siAbsent: 'Tout écart positif est réclamé.', lecteur: 'controler_facture_fournisseur (D-192)',
  },
  {
    cle: 'pneu_profondeur_min_mm', libelle: 'Pneus : profondeur minimale', type: 'nombre', unite: 'mm',
    effet: 'Un pneu dont la dernière profondeur mesurée est inférieure apparaît dans les pneus à surveiller.',
    siAbsent: 'Aucune alerte de profondeur.', lecteur: 'seuil_pneus, v_pneus_a_surveiller (D-052)',
    ecran: { vue: 'admin-pneus', libelle: 'Administration > Pneus' },
  },
  {
    cle: 'pneu_inspection_max_jours', libelle: 'Pneus : délai maximal entre inspections', type: 'nombre', unite: 'jours',
    effet: 'Un pneu dont la dernière inspection est plus ancienne apparaît dans les pneus à surveiller.',
    siAbsent: 'Aucune alerte d\'inspection.', lecteur: 'seuil_pneus, v_pneus_a_surveiller (D-052)',
    ecran: { vue: 'admin-pneus', libelle: 'Administration > Pneus' },
  },
  {
    cle: 'pneu_reforme_precoce_km', libelle: 'Pneus : seuil de réforme précoce', type: 'nombre', unite: 'km',
    effet: 'Un pneu réformé avec moins de km parcourus compte comme réforme précoce dans la performance par marque et modèle.',
    siAbsent: 'Taux de réforme précoce sans données.', lecteur: 'seuil_pneus, v_pneus_performance (D-067)',
    ecran: { vue: 'admin-pneus', libelle: 'Administration > Pneus' },
  },
  {
    cle: 'fournisseurs_alerte_documents_jours', libelle: 'Fournisseurs : alerte avant expiration des documents', type: 'entier', unite: 'jours',
    effet: 'Un document administratif de fournisseur apparaît « à renouveler » quand il expire dans ce délai (aucun blocage automatique).',
    siAbsent: '30 jours.', lecteur: 'reglage_entier, v_documents_fournisseurs_echeance (D-059)',
  },
  {
    cle: 'consultation_offres_minimum', libelle: 'Consultations : nombre minimal d\'offres', type: 'entier', unite: 'offres',
    effet: 'Une offre ne peut être retenue qu\'après réception de ce nombre d\'offres actives dans la consultation.',
    siAbsent: '1 offre : aucune mise en concurrence imposée.', lecteur: 'reglage_entier, selectionner_offre (D-059)',
  },
  {
    cle: 'contrats_alerte_echeance_jours', libelle: 'Contrats : alerte avant échéance', type: 'entier', unite: 'jours',
    effet: 'Une échéance de contrat (limite de préavis, puis date de fin) apparaît dans Mes validations ce nombre de jours avant la date clé (aucun blocage, aucun renouvellement automatique).',
    siAbsent: '0 jour : alerte à la date clé seulement.', lecteur: 'delai_alerte_echeances_contrats, v_echeances_contrats (D-065)',
  },
  // Regles d'alerte du centre des decisions (D-068) : une regle a seuil ne
  // s'active pas sans seuil saisi ; une regle sans seuil est active sauf false.
  {
    cle: 'alerte_immobilisation_longue_h', libelle: 'Alerte : immobilisation longue', type: 'nombre', unite: 'h',
    effet: 'Une immobilisation ouverte depuis plus longtemps que ce seuil crée une alerte (maintenance).',
    siAbsent: 'Règle inactive : aucune alerte.', lecteur: 'seuil_regle_alerte, actualiser_alertes (D-068)',
    ecran: { vue: 'alerts', libelle: 'Exploitation > Centre des décisions' },
  },
  {
    cle: 'alerte_ecart_carburant_l', libelle: 'Alerte : écart d\'inventaire carburant', type: 'nombre', unite: 'L',
    effet: 'Un dernier inventaire de cuve dont l\'écart au solde théorique dépasse ce seuil crée une alerte (carburant).',
    siAbsent: 'Règle inactive : aucune alerte.', lecteur: 'seuil_regle_alerte, actualiser_alertes (D-068)',
  },
  {
    cle: 'alerte_voyage_sans_ticket_h', libelle: 'Alerte : voyage livré sans ticket CBG', type: 'nombre', unite: 'h',
    effet: 'Un voyage livré depuis plus longtemps que ce seuil sans ticket de pesée CBG crée une alerte (seuil strictement positif).',
    siAbsent: 'Règle inactive : aucune alerte.', lecteur: 'seuil_regle_alerte, actualiser_alertes (D-068)',
  },
  {
    cle: 'alerte_intervention_retard_active', libelle: 'Alerte : intervention Neemba en retard', type: 'booleen',
    effet: 'Une intervention demandée et non prise en charge au-delà du délai contractuel saisi crée une alerte critique.',
    siAbsent: 'Active.', lecteur: 'regle_alerte_en_service, actualiser_alertes (D-068)',
  },
  {
    cle: 'alerte_controle_non_conforme_active', libelle: 'Alerte : contrôle avant départ non conforme', type: 'booleen',
    effet: 'Un camion dont le dernier contrôle avant départ est non conforme crée une alerte critique.',
    siAbsent: 'Active.', lecteur: 'regle_alerte_en_service, actualiser_alertes (D-068)',
  },
  {
    cle: 'alerte_document_expire_active', libelle: 'Alerte : document ou habilitation expiré', type: 'booleen',
    effet: 'Un document d\'engin ou une habilitation de chauffeur expiré et non renouvelé crée une alerte.',
    siAbsent: 'Active.', lecteur: 'regle_alerte_en_service, actualiser_alertes (D-068)',
  },
  {
    cle: 'alerte_action_corrective_retard_active', libelle: 'Alerte : action corrective en retard', type: 'booleen',
    effet: 'Une action corrective ouverte dont l\'échéance est dépassée crée une alerte.',
    siAbsent: 'Active.', lecteur: 'regle_alerte_en_service, actualiser_alertes (D-068)',
  },
  {
    cle: 'alerte_epi_echu_active', libelle: 'Alerte : EPI à renouveler', type: 'booleen',
    effet: 'Un équipement de protection remis dont l\'échéance de renouvellement est atteinte crée une alerte.',
    siAbsent: 'Active.', lecteur: 'regle_alerte_en_service, actualiser_alertes (D-068)',
  },
  {
    cle: 'alerte_inspection_retard_active', libelle: 'Alerte : inspection en retard', type: 'booleen',
    effet: 'Une inspection planifiée non réalisée à la date prévue crée une alerte.',
    siAbsent: 'Active.', lecteur: 'regle_alerte_en_service, actualiser_alertes (D-068)',
  },
  // Geolocalisation (D-151, D-156) : lus par gps_parametre ; entier >= 1.
  {
    cle: 'gps_fraicheur_recente_secondes', libelle: 'GPS : position récente', type: 'entier', unite: 's',
    effet: 'Une position capturée depuis moins de ce délai est « récente » (vert ou orange sur la carte) ; au-delà elle est « ancienne » (gris), jamais présentée comme actuelle.',
    siAbsent: '120 s.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_fraicheur_hors_ligne_secondes', libelle: 'GPS : terminal hors ligne', type: 'entier', unite: 's',
    effet: 'Au-delà de ce délai depuis la dernière capture, le camion est affiché « hors ligne ».',
    siAbsent: '900 s.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_precision_imprecise_m', libelle: 'GPS : seuil de précision', type: 'entier', unite: 'm',
    effet: 'Une position de précision absente ou supérieure est qualifiée « imprécise ».',
    siAbsent: '50 m.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_precision_aberrante_m', libelle: 'GPS : précision aberrante', type: 'entier', unite: 'm',
    effet: 'Une position de précision supérieure est qualifiée « aberrante » (anomalie).',
    siAbsent: '500 m.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_vitesse_max_kmh', libelle: 'GPS : vitesse maximale plausible', type: 'entier', unite: 'km/h',
    effet: 'Un déplacement plus rapide depuis la position précédente du même appareil est un saut impossible : position « aberrante ».',
    siAbsent: '150 km/h.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_tolerance_futur_secondes', libelle: 'GPS : tolérance d’horloge', type: 'entier', unite: 's',
    effet: 'Une heure de capture plus avancée que la réception de ce délai est « aberrante » (capture dans le futur).',
    siAbsent: '120 s.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_retard_ancienne_minutes', libelle: 'GPS : transmission en différé', type: 'entier', unite: 'min',
    effet: 'Une position reçue plus tard que ce délai après sa capture est qualifiée « transmise en différé ».',
    siAbsent: '60 min.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_service_tolerance_minutes', libelle: 'GPS : tolérance de fin de poste', type: 'entier', unite: 'min',
    effet: 'Un service de tablette reste valable ce délai après la fin prévue du poste.',
    siAbsent: '30 min.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_conservation_mois', libelle: 'GPS : conservation des positions brutes', type: 'entier', unite: 'mois',
    effet: 'La purge planifiée (gps_purger_positions) supprime les positions plus anciennes, après calcul des agrégats journaliers (D-151).',
    siAbsent: '12 mois.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'gps_bruts_conservation_jours', libelle: 'GPS : conservation du journal des passerelles', type: 'entier', unite: 'jours',
    effet: 'La purge planifiée (gps_purger_messages_bruts) supprime les messages reçus des passerelles (Traccar, fichier de test) plus anciens ; chaque purge est journalisée.',
    siAbsent: '30 jours.', lecteur: 'gps_purger_messages_bruts (R5, D-282)',
  },
  // Lots 6 et 7 (D-158) : etats de flotte, trajets, evenements geographiques.
  {
    cle: 'gps_immobilisation_prolongee_minutes', libelle: 'Flotte : immobilisation prolongée', type: 'entier', unite: 'min',
    effet: 'Un camion immobile (positions qualifiées) depuis plus longtemps est en « immobilisation prolongée » (Intelligence flotte).',
    siAbsent: '30 min.', lecteur: 'v_etats_flotte (D-158)',
  },
  {
    cle: 'gps_rayon_arret_m', libelle: 'Flotte : rayon d’immobilité', type: 'entier', unite: 'm',
    effet: 'Un déplacement inférieur à ce rayon depuis la dernière position ne compte pas comme un mouvement.',
    siAbsent: '50 m.', lecteur: 'v_etats_flotte (D-158)',
  },
  {
    cle: 'gps_trajet_coupure_minutes', libelle: 'Trajets : coupure', type: 'entier', unite: 'min',
    effet: 'Au-delà de cet écart entre deux positions qualifiées, le trajet est coupé en deux segments (aucune interpolation).',
    siAbsent: '10 min.', lecteur: 'trajet_positions (D-158)',
  },
  {
    cle: 'gps_arret_minimum_minutes', libelle: 'Trajets : arrêt minimal', type: 'entier', unite: 'min',
    effet: 'Des positions immobiles consécutives sur au moins cette durée forment un arrêt.',
    siAbsent: '3 min.', lecteur: 'trajet_positions (D-158)',
  },
  {
    cle: 'gps_trajet_periode_max_jours', libelle: 'Trajets : période maximale', type: 'entier', unite: 'jours',
    effet: 'Période la plus longue lisible en une requête d’historique.',
    siAbsent: '7 jours.', lecteur: 'trajet_positions (D-158)',
  },
  {
    cle: 'gps_hysteresis_positions', libelle: 'Géorepérage : confirmation', type: 'entier', unite: 'positions',
    effet: 'Nombre de positions qualifiées consécutives qui confirment une entrée ou une sortie de zone (évite les doublons).',
    siAbsent: '2 positions.', lecteur: 'calculer_evenements_geographiques (D-158)',
  },
  {
    cle: 'gps_hysteresis_m', libelle: 'Géorepérage : marge de sortie', type: 'entier', unite: 'm',
    effet: 'Une position hors de la zone mais à moins de cette distance ne confirme pas une sortie.',
    siAbsent: '20 m.', lecteur: 'calculer_evenements_geographiques (D-158)',
  },
  {
    cle: 'chauffeur_code_essais_max', libelle: 'Code chauffeur : échecs tolérés', type: 'entier', unite: 'essais',
    effet: 'Au-delà de ce nombre d’échecs dans la fenêtre, l’ouverture de service est refusée temporairement (par chauffeur ou par tablette).',
    siAbsent: '5 essais.', lecteur: 'gps_parametre (D-156)',
  },
  {
    cle: 'chauffeur_code_blocage_minutes', libelle: 'Code chauffeur : fenêtre de blocage', type: 'entier', unite: 'min',
    effet: 'Fenêtre de décompte des échecs et durée du refus temporaire.',
    siAbsent: '15 min.', lecteur: 'gps_parametre (D-156)',
  },
];

export const CLES_REGLAGES = REGLAGES.map((r) => r.cle);

/** Valeur stockee (settings.value.value) lisible pour l'ecran. */
export const valeurAffichee = (r: Reglage, brute: string | undefined): string => {
  if (brute === undefined) return `Absent : ${r.siAbsent}`;
  if (r.type === 'booleen') return brute === 'true' ? 'Oui' : brute === 'false' ? 'Non' : `Valeur invalide (${brute})`;
  return r.unite ? `${brute} ${r.unite}` : brute;
};

/** Meme regle que valider_reglage cote serveur. */
export const valeurValide = (r: Reglage, saisie: string): boolean =>
  r.type === 'booleen' ? saisie === 'true' || saisie === 'false'
    : r.type === 'entier' ? /^\d+$/.test(saisie.trim())
      && ((r.cle !== 'consultation_offres_minimum' && !r.cle.startsWith('gps_') && !r.cle.startsWith('chauffeur_code_')) || Number(saisie) >= 1)
    : /^\d+(\.\d+)?$/.test(saisie.trim()) && (!r.cle.startsWith('alerte_') || Number(saisie) > 0);
