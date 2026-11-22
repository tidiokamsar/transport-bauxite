/*
  # Catalogue de reference des fiches (D-144)

  Applique en base le catalogue valide par le proprietaire le 2026-11-22.
  Migration additive et idempotente : aucune migration existante modifiee,
  aucune ligne de fiche ni de document modifiee, aucune suppression.

  1. `fiches_catalogue` : colonnes niveau (T terrain, D double controle),
     domaine, etat_integration (etat REEL : configuration_seule,
     formulaire_non_connecte, connecte_incomplet, operationnel), note,
     remplace_par. Les 17 codes conserves passent en version 2 (libelle,
     module et niveau de D-144 ; la version 1 reste, inactive) ; 8 codes
     crees en version 1 (FER, FPR, FCL, FJC, FTC, FPM, FEV, FRS) : 25 fiches
     actives. 4 codes desactives avec note (FCB-L -> FCL ; FSEC, FINC,
     FENV -> FEV). FCBG maintenue et renommee « Releve de pesee de l'agent
     KOGON » (erratum D-144 du 2026-11-22, correction du proprietaire) ;
     son gabarit, sa saisie et son rapprochement : lot dedie.
  2. Types de fiche : 7 types nouveaux acceptes (fiches_terrain_type_check,
     fiche_module, fiche_numero_suivant) ; les anciens restent valides pour
     l'historique. Numerotation : la livraison carburant prend le prefixe
     FCL. `creer_fiche_metier` refuse un type dont le code n'a plus de
     version active (FSEC, FINC, FENV) ; une fiche deja creee reste
     saisissable et consultable.
  3. `documents_modeles` : un modele version 1 par nouveau code (collecte
     si T, controle si D), circuit par module (D-137) ; modeles des codes
     desactives marques inactifs (toutes versions, aucune suppression).
     Le modele FR n'est pas touche (lot dedie) ; FRET non plus (lot D-143).
  4. Documents officiels de D-144 absents : modele version 1 INACTIF et
     marque « a brancher » (aucune source de donnees creee), circuit de
     D-144. Existants conserves : ETAT-CBG (etat de rapprochement CBG).
  5. Cachets electroniques internes des services (D-141) : nouveaux codes
     ajoutes par module, codes desactives retires ; modification journalisee
     par le declencheur existant (motif). Direction generale non touchee.

  Correspondance module D-144 -> module SIGTB : Voyages et Kilometrage =
  trips ; Postes = planning ; Flotte = vehicles ; Carburant = fuel ; Pneus et
  Maintenance = maintenance ; HSE = reports ; Achats = purchases ; Stocks =
  stock.
*/

-- =====================================================================
-- 1. Catalogue
-- =====================================================================
ALTER TABLE public.fiches_catalogue ADD COLUMN IF NOT EXISTS niveau text;
ALTER TABLE public.fiches_catalogue ADD COLUMN IF NOT EXISTS domaine text;
ALTER TABLE public.fiches_catalogue ADD COLUMN IF NOT EXISTS etat_integration text NOT NULL DEFAULT 'configuration_seule';
ALTER TABLE public.fiches_catalogue ADD COLUMN IF NOT EXISTS note text;
ALTER TABLE public.fiches_catalogue ADD COLUMN IF NOT EXISTS remplace_par text;
ALTER TABLE public.fiches_catalogue DROP CONSTRAINT IF EXISTS fiches_catalogue_niveau_check;
ALTER TABLE public.fiches_catalogue ADD CONSTRAINT fiches_catalogue_niveau_check
  CHECK (niveau IS NULL OR niveau IN ('T', 'D'));
ALTER TABLE public.fiches_catalogue DROP CONSTRAINT IF EXISTS fiches_catalogue_etat_integration_check;
ALTER TABLE public.fiches_catalogue ADD CONSTRAINT fiches_catalogue_etat_integration_check
  CHECK (etat_integration IN ('configuration_seule', 'formulaire_non_connecte', 'connecte_incomplet', 'operationnel'));

-- La vue expose les nouvelles colonnes (ajoutees en fin de liste).
CREATE OR REPLACE VIEW public.v_fiches_catalogue_actives
WITH (security_invoker = true) AS
SELECT DISTINCT ON (code) *
  FROM public.fiches_catalogue
 WHERE active
 ORDER BY code, version DESC;
GRANT SELECT ON public.v_fiches_catalogue_actives TO authenticated;

-- 1.1 Codes conserves : version 2 (libelle, module, niveau, etat reel).
-- Etat reel constate dans le code au 2026-11-22 :
--  operationnel       : FR (D-138), FC (D-140), saisie en un geste,
--                       controle, validation, rien ne compte avant ;
--  connecte_incomplet : saisie raccordee a la fonction du module
--                       (saisir_ligne_fiche ou cycle D-089) sans le pilote
--                       des quatre gestes ; FRET : lot D-143 en cours, non
--                       verifiable ici ; FCBG : saisie actuelle raccordee a
--                       rattacher_ticket_cbg, releve par pesee a construire.
INSERT INTO public.fiches_catalogue
  (code, version, nom, objectif, module_proprietaire, modules_consommateurs, profils, pieces, champs,
   regles_validation, relations_metier, regles_sync, regles_audit, statut, active,
   niveau, domaine, etat_integration)
SELECT c.code, 2, x.nom, coalesce(x.objectif, c.objectif), x.module, c.modules_consommateurs, c.profils, c.pieces,
       coalesce(x.champs::jsonb, c.champs), c.regles_validation, c.relations_metier, c.regles_sync, c.regles_audit,
       'deployee', true, x.niveau, x.domaine, x.etat
  FROM (VALUES
    ('FR', 'Rotation camion', 'trips', 'T', 'Production et transport', 'operationnel',
     'Consigner chaque rotation d''un camion : etapes horodatees du voyage (sections de la fiche, jamais des fiches), compteurs, numero du ticket CBG.',
     '[{"champ":"voyage","obligatoire":true,"regle":"voyage du camion pour le poste, prerempli depuis le Dispatch"},{"champ":"etapes du voyage","obligatoire":true,"regle":"sections de la FR, heures lues, jamais deduites"},{"champ":"km_depart / km_arrivee","obligatoire":true,"regle":"releve compteur, jamais estime"},{"champ":"numero du ticket CBG","obligatoire":true,"regle":"numero seulement ; le poids officiel vient du releve CBG (source 1), le releve de l''agent KOGON est la FCBG (source 2, D-081)"}]'),
    ('FCBG', 'Releve de pesee de l''agent KOGON', 'trips', 'T', 'Production et transport', 'connecte_incomplet',
     'Relever au depot, a chaque pesee officielle CBG, le numero du ticket, l''heure, le camion, le brut, la tare et le net : source 2 du rapprochement (D-081), le releve officiel CBG restant la source 1. Une feuille par agent, par site et par poste ; une ligne par pesee. Remplie par l''agent KOGON du depot, visee par le chef de poste, validee par le chef d''exploitation.',
     '[{"champ":"agent / site / poste","obligatoire":true,"regle":"une feuille par agent, par site et par poste"},{"champ":"numero du ticket CBG","obligatoire":true,"regle":"une ligne par pesee"},{"champ":"heure","obligatoire":true,"regle":"lue, jamais deduite"},{"champ":"camion","obligatoire":true},{"champ":"brut / tare / net","obligatoire":true,"regle":"lus sur le ticket CBG, jamais recalcules"}]'),
    ('FCS', 'Cloture et passation de poste', 'planning', 'T', 'Production et transport', 'connecte_incomplet', NULL, NULL),
    ('FP', 'Pointage des engins', 'vehicles', 'T', 'Engins et ressources', 'connecte_incomplet', NULL, NULL),
    ('FKM', 'Releve kilometrique hors rotation', 'trips', 'T', 'Engins et ressources', 'connecte_incomplet', NULL, NULL),
    ('FC', 'Distribution aux engins', 'fuel', 'D', 'Engins et ressources', 'operationnel', NULL, NULL),
    ('FAV', 'Controle avant utilisation', 'vehicles', 'T', 'Securite et maintenance', 'connecte_incomplet', NULL, NULL),
    ('FPN', 'Inspection pneumatique', 'maintenance', 'T', 'Securite et maintenance', 'connecte_incomplet', NULL, NULL),
    ('FIMM', 'Immobilisation', 'maintenance', 'T', 'Securite et maintenance', 'connecte_incomplet', NULL, NULL),
    ('FM', 'Demande d''intervention a Neemba', 'maintenance', 'D', 'Securite et maintenance', 'connecte_incomplet', NULL, NULL),
    ('FRET', 'Remise en service', 'maintenance', 'D', 'Securite et maintenance', 'connecte_incomplet', NULL, NULL),
    ('FACC', 'Rapport d''accident', 'reports', 'D', 'Securite et maintenance', 'connecte_incomplet', NULL, NULL),
    ('FDEM', 'Demande de materiel ou d''approvisionnement', 'purchases', 'T', 'Stocks et approvisionnement', 'connecte_incomplet', NULL, NULL),
    ('FRE', 'Reception de commande', 'stock', 'D', 'Stocks et approvisionnement', 'connecte_incomplet', NULL, NULL),
    ('FST', 'Sortie de stock', 'stock', 'D', 'Stocks et approvisionnement', 'connecte_incomplet', NULL, NULL),
    ('FTR', 'Transfert entre magasins', 'stock', 'D', 'Stocks et approvisionnement', 'connecte_incomplet', NULL, NULL),
    ('FINV', 'Inventaire de magasin', 'stock', 'D', 'Stocks et approvisionnement', 'connecte_incomplet',
     'Compter le stock reel d''un magasin et constater l''ecart avec le registre (la cuve : FJC).',
     '[{"champ":"magasin","obligatoire":true},{"champ":"article / quantite comptee","obligatoire":true,"regle":"comptage physique"}]')
  ) AS x(code, nom, module, niveau, domaine, etat, objectif, champs)
  JOIN public.fiches_catalogue c ON c.code = x.code AND c.version = 1
ON CONFLICT (code, version) DO NOTHING;

UPDATE public.fiches_catalogue c SET active = false
 WHERE c.version = 1 AND c.active
   AND EXISTS (SELECT 1 FROM public.fiches_catalogue n WHERE n.code = c.code AND n.version = 2);

-- 1.2 Codes crees (version 1). Etat reel : configuration seule (catalogue,
-- type, numerotation et modele ; aucune saisie raccordee).
INSERT INTO public.fiches_catalogue
  (code, version, nom, objectif, module_proprietaire, modules_consommateurs, profils, pieces, champs,
   regles_validation, relations_metier, statut, active, niveau, domaine, etat_integration, note)
VALUES
('FER', 1, 'Ecart de rotation',
 'Consigner un ecart constate sur une rotation (temps, kilometrage, pesee, trajet) et le soumettre a un second controle avant qu''il compte.',
 'trips', ARRAY['trips','dispatch','contracts','invoices'], ARRAY['agent terrain','exploitation'],
 ARRAY['aucune'],
 '[{"champ":"voyage","obligatoire":true,"regle":"rotation de la FR concernee"},{"champ":"nature de l''ecart","obligatoire":true,"regle":"temps, kilometrage, pesee, trajet ou autre"},{"champ":"constat","obligatoire":true,"regle":"valeurs lues, jamais estimees"},{"champ":"decision","obligatoire":true,"regle":"prise au controle par une autre personne que le saisisseur"}]',
 '["ecart jamais corrige en place : decision motivee tracee","double controle : le saisisseur ne valide pas"]',
 '[{"objet":"trip","liaison":"rotation concernee"},{"objet":"fiche FR","liaison":"ligne de rotation"}]',
 'cible', true, 'D', 'Production et transport', 'configuration_seule', NULL),
('FPR', 1, 'Feuille de presence du poste',
 'Consigner les personnes presentes sur le poste : chauffeurs, operateurs, agents, arrivees, departs et remplacements.',
 'planning', ARRAY['planning','hr','dispatch'], ARRAY['superviseur','exploitation'],
 ARRAY['feuille signee par le chef de poste'],
 '[{"champ":"poste","obligatoire":true,"regle":"prerempli depuis le planning"},{"champ":"personne / fonction","obligatoire":true},{"champ":"heure d''arrivee / de depart","obligatoire":true,"regle":"lues sur la feuille, jamais deduites"},{"champ":"absence / remplacement","obligatoire":false}]',
 '["presence lue sur la feuille signee, jamais deduite des affectations"]',
 '[{"objet":"postes de travail","liaison":"D-048"},{"objet":"affectations","liaison":"dispatch"}]',
 'cible', true, 'T', 'Production et transport', 'configuration_seule', NULL),
('FCL', 1, 'Livraison CBG et reception en cuve',
 'Consigner la reception d''une livraison de carburant CBG en cuve : volume mesure, prix du justificatif.',
 'fuel', ARRAY['fuel','purchases','invoices','stock'], ARRAY['agent terrain','exploitation','comptable'],
 ARRAY['bon de livraison CBG','facture CBG'],
 '[{"champ":"cuve / livraison","obligatoire":true},{"champ":"litres mesures","obligatoire":true,"regle":"jauge ou compteur, jamais deduits du bon"},{"champ":"prix litre","obligatoire":true,"regle":"saisi du justificatif, jamais deduit"}]',
 '["reception mesuree puis acceptee (D-041)","ecart avec le bon signale"]',
 '[{"objet":"livraisons_carburant_cbg","liaison":"D-034"},{"objet":"mouvement stockage","liaison":"registre D-041"}]',
 'deployee', true, 'D', 'Engins et ressources', 'connecte_incomplet',
 'Remplace FCB-L (D-144) : meme type de fiche (livraison_carburant), saisie raccordee a enregistrer_livraison_cbg.'),
('FJC', 1, 'Inventaire de cuve',
 'Mesurer le volume reel d''une cuve et constater l''ecart avec le registre carburant.',
 'fuel', ARRAY['fuel','costs'], ARRAY['agent terrain','exploitation','logisticien'],
 ARRAY['feuille de jaugeage signee'],
 '[{"champ":"cuve","obligatoire":true},{"champ":"methode","obligatoire":true,"regle":"jauge ou compteur"},{"champ":"volume mesure","obligatoire":true},{"champ":"moment","obligatoire":true}]',
 '["ecart constate, jamais ajuste sans decision","contre-mouvement requis pour corriger (D-041)"]',
 '[{"objet":"inventaire carburant","liaison":"registre D-041"}]',
 'cible', true, 'D', 'Engins et ressources', 'configuration_seule', NULL),
('FTC', 1, 'Transfert entre cuves',
 'Consigner un transfert de carburant d''une cuve vers une autre.',
 'fuel', ARRAY['fuel'], ARRAY['agent terrain','logisticien'],
 ARRAY['aucune'],
 '[{"champ":"cuve source / cuve destination","obligatoire":true},{"champ":"litres","obligatoire":true,"regle":"jamais negatif"},{"champ":"index pompe","obligatoire":false}]',
 '["transfert jamais compte comme consommation","stock de la cuve source suffisant requis"]',
 '[{"objet":"mouvements carburant","liaison":"sortie + entree, registre D-041"}]',
 'cible', true, 'D', 'Engins et ressources', 'configuration_seule', NULL),
('FPM', 1, 'Mouvement de pneu',
 'Consigner un mouvement de pneumatique : montage, demontage, permutation, envoi au rechapage, mise au rebut.',
 'maintenance', ARRAY['maintenance','vehicles','stock','costs'], ARRAY['mecanicien','chef de maintenance'],
 ARRAY['reference du pneu'],
 '[{"champ":"pneu","obligatoire":true,"regle":"identite individuelle (D-052)"},{"champ":"mouvement","obligatoire":true,"regle":"montage, demontage, permutation, rechapage ou rebut"},{"champ":"engin / position","obligatoire":false},{"champ":"km ou horametre","obligatoire":false,"regle":"releve, jamais estime"}]',
 '["position deja occupee refusee","mouvement valide par un second controle"]',
 '[{"objet":"cycle de vie du pneu","liaison":"D-052"}]',
 'cible', true, 'D', 'Securite et maintenance', 'configuration_seule', NULL),
('FEV', 1, 'Constat d''evenement',
 'Consigner un evenement de terrain, categorie securite, incident, environnement ou observation.',
 'reports', ARRAY['vehicles','drivers','esg'], ARRAY['agent terrain','superviseur','HSE'],
 ARRAY['photo si disponible'],
 '[{"champ":"categorie","obligatoire":true,"regle":"securite, incident, environnement ou observation"},{"champ":"lieu / moment","obligatoire":true},{"champ":"description","obligatoire":true},{"champ":"gravite","obligatoire":false,"regle":"selon la categorie, aucune valeur par defaut"},{"champ":"engin / chauffeur","obligatoire":false}]',
 '["constat jamais modifie, complete par action corrective (D-054)"]',
 '[{"objet":"incidents HSE","liaison":"D-054"}]',
 'cible', true, 'T', 'Securite et maintenance', 'configuration_seule',
 'Remplace FSEC, FINC et FENV (D-144).'),
('FRS', 1, 'Retour en stock',
 'Consigner le retour en magasin d''un article sorti et non consomme.',
 'stock', ARRAY['stock','maintenance','costs'], ARRAY['magasinier','mecanicien'],
 ARRAY['aucune'],
 '[{"champ":"article / quantite","obligatoire":true},{"champ":"sortie d''origine","obligatoire":true,"regle":"engin, intervention ou bon de sortie"},{"champ":"etat de l''article","obligatoire":true}]',
 '["retour rattache a la sortie d''origine","article hors d''usage non remis en stock disponible"]',
 '[{"objet":"mouvements de stock","liaison":"registre magasin D-044"}]',
 'cible', true, 'D', 'Stocks et approvisionnement', 'configuration_seule', NULL)
ON CONFLICT (code, version) DO NOTHING;

-- 1.3 Codes desactives : jamais supprimes, note de remplacement.
UPDATE public.fiches_catalogue c
   SET active = false, remplace_par = x.remplace_par, note = x.note,
       etat_integration = 'connecte_incomplet'
  FROM (VALUES
    ('FCB-L', 'FCL', 'Desactivee par D-144 : remplacee par FCL (livraison CBG et reception en cuve).'),
    ('FSEC', 'FEV', 'Desactivee par D-144 : fusionnee dans FEV (categorie securite).'),
    ('FINC', 'FEV', 'Desactivee par D-144 : fusionnee dans FEV (categorie incident).'),
    ('FENV', 'FEV', 'Desactivee par D-144 : fusionnee dans FEV (categorie environnement).')
  ) AS x(code, remplace_par, note)
 WHERE c.code = x.code AND (c.active OR c.note IS DISTINCT FROM x.note);

-- =====================================================================
-- 2. Types de fiche
-- =====================================================================
ALTER TABLE public.fiches_terrain DROP CONSTRAINT IF EXISTS fiches_terrain_type_check;
ALTER TABLE public.fiches_terrain ADD CONSTRAINT fiches_terrain_type_check CHECK (type IN (
  'rotations', 'pointage_engins', 'carburant',
  'immobilisation', 'retour_atelier', 'intervention_loueur',
  'securite', 'accident', 'incident', 'environnement',
  'controle_avant_depart', 'livraison_carburant', 'collecte_tickets',
  'cloture_poste', 'demande_approvisionnement', 'inventaire',
  'releve_kilometrique', 'intervention_pneumatique',
  'entree_magasin', 'sortie_magasin', 'transfert_magasin',
  'ecart_rotation', 'presence_poste', 'inventaire_cuve', 'transfert_cuves',
  'mouvement_pneu', 'evenement', 'retour_stock'));

CREATE OR REPLACE FUNCTION public.fiche_module(p_type text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p_type
    WHEN 'rotations' THEN 'trips'
    WHEN 'pointage_engins' THEN 'maintenance'
    WHEN 'carburant' THEN 'fuel'
    WHEN 'immobilisation' THEN 'maintenance'
    WHEN 'retour_atelier' THEN 'maintenance'
    WHEN 'intervention_loueur' THEN 'maintenance'
    WHEN 'securite' THEN 'reports'
    WHEN 'accident' THEN 'reports'
    WHEN 'incident' THEN 'reports'
    WHEN 'environnement' THEN 'reports'
    WHEN 'controle_avant_depart' THEN 'vehicles'
    WHEN 'livraison_carburant' THEN 'fuel'
    WHEN 'collecte_tickets' THEN 'trips'
    WHEN 'cloture_poste' THEN 'planning'
    WHEN 'demande_approvisionnement' THEN 'purchases'
    WHEN 'inventaire' THEN 'stock'
    WHEN 'releve_kilometrique' THEN 'trips'
    WHEN 'intervention_pneumatique' THEN 'maintenance'
    WHEN 'entree_magasin' THEN 'stock'
    WHEN 'sortie_magasin' THEN 'stock'
    WHEN 'transfert_magasin' THEN 'stock'
    WHEN 'ecart_rotation' THEN 'trips'
    WHEN 'presence_poste' THEN 'planning'
    WHEN 'inventaire_cuve' THEN 'fuel'
    WHEN 'transfert_cuves' THEN 'fuel'
    WHEN 'mouvement_pneu' THEN 'maintenance'
    WHEN 'evenement' THEN 'reports'
    WHEN 'retour_stock' THEN 'stock'
  END;
$$;

-- Code catalogue du type de fiche (prefixe de numerotation).
CREATE OR REPLACE FUNCTION public.fiche_code(p_type text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p_type
    WHEN 'rotations' THEN 'FR'
    WHEN 'pointage_engins' THEN 'FP'
    WHEN 'carburant' THEN 'FC'
    WHEN 'immobilisation' THEN 'FIMM'
    WHEN 'retour_atelier' THEN 'FRET'
    WHEN 'intervention_loueur' THEN 'FM'
    WHEN 'securite' THEN 'FSEC'
    WHEN 'accident' THEN 'FACC'
    WHEN 'incident' THEN 'FINC'
    WHEN 'environnement' THEN 'FENV'
    WHEN 'controle_avant_depart' THEN 'FAV'
    WHEN 'livraison_carburant' THEN 'FCL'
    WHEN 'collecte_tickets' THEN 'FCBG'
    WHEN 'cloture_poste' THEN 'FCS'
    WHEN 'demande_approvisionnement' THEN 'FDEM'
    WHEN 'inventaire' THEN 'FINV'
    WHEN 'releve_kilometrique' THEN 'FKM'
    WHEN 'intervention_pneumatique' THEN 'FPN'
    WHEN 'entree_magasin' THEN 'FRE'
    WHEN 'sortie_magasin' THEN 'FST'
    WHEN 'transfert_magasin' THEN 'FTR'
    WHEN 'ecart_rotation' THEN 'FER'
    WHEN 'presence_poste' THEN 'FPR'
    WHEN 'inventaire_cuve' THEN 'FJC'
    WHEN 'transfert_cuves' THEN 'FTC'
    WHEN 'mouvement_pneu' THEN 'FPM'
    WHEN 'evenement' THEN 'FEV'
    WHEN 'retour_stock' THEN 'FRS'
  END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_code(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_code(text) TO authenticated, service_role;

-- Reprise de 20261129130000 : prefixe lu de fiche_code (FCB-L devient FCL ;
-- les numeros deja attribues ne changent pas).
CREATE OR REPLACE FUNCTION public.fiche_numero_suivant(p_type text, p_date date)
RETURNS text LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_prefixe text; v_suite integer;
BEGIN
  v_prefixe := public.fiche_code(p_type) || '-' || to_char(p_date, 'YYMMDD') || '-';
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.fiche.' || v_prefixe));
  SELECT coalesce(max(substring(numero FROM '-(\d+)$')::int), 0) + 1 INTO v_suite
    FROM public.fiches_terrain WHERE numero LIKE v_prefixe || '%';
  RETURN v_prefixe || lpad(v_suite::text, 3, '0');
END;
$$;

-- Reprise de 20261129130000 : refus d'un type dont le code est desactive.
CREATE OR REPLACE FUNCTION public.creer_fiche_metier(
  p_type text, p_date date, p_site_id uuid, p_vehicle_id uuid DEFAULT NULL,
  p_driver_id uuid DEFAULT NULL, p_agent text DEFAULT NULL, p_note text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid; v_numero text; v_note text;
BEGIN
  IF p_type IN ('rotations', 'pointage_engins', 'carburant') THEN
    RAISE EXCEPTION 'Utiliser creer_fiche pour ce type' USING ERRCODE = '22023';
  END IF;
  IF public.fiche_module(p_type) IS NULL THEN
    RAISE EXCEPTION 'Type de fiche inconnu : %', p_type USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fiches_catalogue c WHERE c.code = public.fiche_code(p_type) AND c.active) THEN
    SELECT c.note INTO v_note FROM public.fiches_catalogue c
     WHERE c.code = public.fiche_code(p_type) ORDER BY c.version DESC LIMIT 1;
    RAISE EXCEPTION 'Fiche % desactivee : %', public.fiche_code(p_type), coalesce(v_note, 'hors catalogue')
      USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(public.fiche_module(p_type)) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis sur %', public.fiche_module(p_type) USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_site_id IS NULL THEN
    RAISE EXCEPTION 'Date et site requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  IF p_vehicle_id IS NOT NULL AND NOT public.vehicule_permis(p_vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501';
  END IF;
  v_numero := public.fiche_numero_suivant(p_type, p_date);
  INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, vehicle_id, driver_id, agent, note, origine, etat)
  VALUES (v_numero, p_type, p_date, p_site_id, p_vehicle_id, p_driver_id,
          nullif(btrim(coalesce(p_agent, '')), ''), nullif(btrim(coalesce(p_note, '')), ''), 'creation', 'preparee')
  RETURNING id INTO v_id;
  INSERT INTO public.fiches_journal (fiche_id, action, etat_apres, auteur)
  VALUES (v_id, 'creation', 'preparee', auth.uid());
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.creer_fiche_metier(text, date, uuid, uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.creer_fiche_metier(text, date, uuid, uuid, uuid, text, text) TO authenticated, service_role;

-- =====================================================================
-- 3. Modeles des fiches
-- =====================================================================
-- 3.1 Nouveaux codes : version 1, gabarit depuis le catalogue (structure).
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT c.code, 1, c.nom, CASE c.niveau WHEN 'D' THEN 'controle' ELSE 'collecte' END, c.module_proprietaire,
       'portrait', c.objectif,
       jsonb_build_array(
         jsonb_build_object('type', 'entete',
           'champs', jsonb_build_array('reference', 'fiche', 'date', 'site', 'poste', 'engin', 'chauffeur', 'agent')),
         jsonb_build_object('type', 'champs', 'source', 'fiches_catalogue', 'champs', c.champs),
         jsonb_build_object('type', 'regles', 'liste', c.regles_validation),
         jsonb_build_object('type', 'pieces', 'liste', to_jsonb(c.pieces)),
         jsonb_build_object('type', 'observations'),
         jsonb_build_object('type', 'signatures', 'source', 'circuit')),
       false, x.type_fiche, NULL, NULL, false,
       jsonb_build_object('fiche', CASE c.niveau
         WHEN 'D' THEN '["saisie_terminee","a_controler","validee","archivee"]'::jsonb
         ELSE '["a_preparer","preparee","a_imprimer","imprimee","a_remettre","remise_agent","en_utilisation","retournee","a_saisir","saisie_en_cours","a_corriger","saisie_terminee","a_controler","validee","archivee"]'::jsonb END)
  FROM (VALUES ('FER', 'ecart_rotation'), ('FPR', 'presence_poste'), ('FCL', 'livraison_carburant'),
               ('FJC', 'inventaire_cuve'), ('FTC', 'transfert_cuves'), ('FPM', 'mouvement_pneu'),
               ('FEV', 'evenement'), ('FRS', 'retour_stock')) AS x(code, type_fiche)
  JOIN public.fiches_catalogue c ON c.code = x.code AND c.version = 1
ON CONFLICT (code, version) DO NOTHING;

-- 3.2 Circuit par module (D-137) : visa du responsable du module.
INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT m.code, m.version, 1, 1, r.role, r.libelle, 'visa', false, 'aucun', true
  FROM public.documents_modeles m
  JOIN (VALUES
    ('trips', 'operations_manager', 'Visa du chef d''exploitation'),
    ('planning', 'operations_manager', 'Visa du chef d''exploitation'),
    ('reports', 'operations_manager', 'Visa du chef d''exploitation'),
    ('vehicles', 'fleet_manager', 'Visa du responsable du parc'),
    ('maintenance', 'maintenance_chief', 'Visa du chef de maintenance'),
    ('fuel', 'logistician', 'Visa du logisticien'),
    ('stock', 'logistician', 'Visa du logisticien'),
    ('purchases', 'logistician', 'Visa du logisticien')
  ) AS r(module, role, libelle) ON r.module = m.module
 WHERE m.version = 1 AND m.code IN ('FER', 'FPR', 'FCL', 'FJC', 'FTC', 'FPM', 'FEV', 'FRS')
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- 3.3 Codes desactives : toutes les versions de leurs modeles inactives.
-- Les documents deja emis restent lisibles sur leur version.
UPDATE public.documents_modeles SET actif = false
 WHERE code IN ('FCB-L', 'FSEC', 'FINC', 'FENV') AND actif;

-- =====================================================================
-- 4. Documents officiels de D-144 : modele et circuit, A BRANCHER
-- =====================================================================
-- Inactifs tant que leur source de donnees n'existe pas (lots suivants) :
-- aucune generation possible, aucune valeur. Existant conserve :
-- ETAT-CBG (etat de rapprochement CBG, chef d'exploitation puis DG avec
-- cachet physique).
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source, actif)
SELECT x.code, 1, x.nom, 'officiel', x.module, x.orientation,
       x.objectif || ' A brancher : source de donnees a construire (D-144, lot suivant).',
       jsonb_build_array(
         jsonb_build_object('type', 'entete', 'champs', jsonb_build_array('reference', 'periode', 'site')),
         jsonb_build_object('type', 'a_brancher', 'texte', 'Contenu a definir avec sa source de donnees (D-144).'),
         jsonb_build_object('type', 'observations'),
         jsonb_build_object('type', 'signatures', 'source', 'circuit')),
       x.cachet, NULL, NULL, NULL, x.periodique, '{}'::jsonb, false
  FROM (VALUES
    ('RAPPORT-JOUR', 'Rapport journalier de production', 'reports', 'portrait', true, false,
     'Production du jour : rotations, tonnes, engins, evenements.'),
    ('ETAT-PROD-MOIS', 'Etat mensuel de production', 'reports', 'paysage', true, true,
     'Production du mois par camion, engin et site.'),
    ('FACT-CBG', 'Facture CBG', 'invoices', 'portrait', false, true,
     'Facture adressee a CBG, chaque ligne remontant a ses rotations, releves et tickets.'),
    ('PV-INV', 'Proces-verbal d''inventaire magasin ou cuve', 'stock', 'portrait', true, false,
     'Resultat d''un inventaire de magasin (FINV) ou de cuve (FJC) et ecarts constates.'),
    ('BON-CMD', 'Bon de commande', 'purchases', 'portrait', false, false,
     'Commande adressee a un fournisseur.'),
    ('ORDRE-PAIE', 'Ordre de paiement', 'purchases', 'portrait', false, false,
     'Ordre de payer une facture fournisseur rapprochee de sa commande et de sa reception.'),
    ('ETAT-NEEMBA', 'Etat contradictoire Neemba', 'maintenance', 'paysage', true, false,
     'Etat contradictoire des heures, immobilisations et interventions du loueur sur la periode.')
  ) AS x(code, nom, module, orientation, periodique, cachet, objectif)
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT x.code, 1, x.ordre, x.ordre, x.role, x.libelle, x.type_etape, x.cachet <> 'aucun', x.cachet, true
  FROM (VALUES
    ('RAPPORT-JOUR', 1, 'operations_manager', 'Visa du chef d''exploitation', 'visa', 'aucun'),
    ('RAPPORT-JOUR', 2, 'director', 'Signature du directeur general', 'signature', 'aucun'),
    ('ETAT-PROD-MOIS', 1, 'operations_manager', 'Visa du chef d''exploitation', 'visa', 'aucun'),
    ('ETAT-PROD-MOIS', 2, 'director', 'Signature du directeur general', 'signature', 'physique'),
    ('FACT-CBG', 1, 'accountant', 'Visa du comptable', 'visa', 'aucun'),
    ('FACT-CBG', 2, 'director', 'Signature du directeur general', 'signature', 'physique'),
    ('PV-INV', 1, 'logistician', 'Visa du logisticien', 'visa', 'aucun'),
    ('PV-INV', 2, 'accountant', 'Visa du comptable', 'visa', 'aucun'),
    ('BON-CMD', 1, 'logistician', 'Visa du logisticien', 'visa', 'aucun'),
    ('BON-CMD', 2, 'accountant', 'Visa du comptable', 'visa', 'aucun'),
    ('BON-CMD', 3, 'director', 'Signature du directeur general', 'signature', 'aucun'),
    ('ORDRE-PAIE', 1, 'logistician', 'Visa du logisticien', 'visa', 'aucun'),
    ('ORDRE-PAIE', 2, 'accountant', 'Visa du comptable', 'visa', 'aucun'),
    ('ORDRE-PAIE', 3, 'director', 'Signature du directeur general', 'signature', 'aucun'),
    ('ETAT-NEEMBA', 1, 'maintenance_chief', 'Visa du chef de maintenance', 'visa', 'aucun'),
    ('ETAT-NEEMBA', 2, 'director', 'Signature du directeur general', 'signature', 'aucun')
  ) AS x(code, ordre, role, libelle, type_etape, cachet)
  JOIN public.documents_modeles m ON m.code = x.code AND m.version = 1
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- =====================================================================
-- 5. Cachets electroniques internes des services (D-141)
-- =====================================================================
DO $$
DECLARE
  r record; v_types text[];
BEGIN
  FOR r IN
    SELECT c.id, c.types_documents, s.modules
      FROM public.documents_cachets c
      JOIN (VALUES
        ('exploitation', ARRAY['trips', 'planning', 'reports']),
        ('parc', ARRAY['vehicles']),
        ('maintenance', ARRAY['maintenance']),
        ('logistique', ARRAY['fuel', 'stock', 'purchases'])
      ) AS s(service, modules) ON s.service = lower(c.service)
     WHERE c.type_cachet = 'electronique_interne' AND c.retire_le IS NULL
  LOOP
    SELECT coalesce(array_agg(DISTINCT x ORDER BY x), '{}'::text[]) INTO v_types
      FROM (SELECT unnest(coalesce(r.types_documents, '{}'::text[])) AS x
            UNION
            SELECT m.code FROM public.documents_modeles m
             WHERE m.version = 1 AND m.module = ANY (r.modules)
               AND m.code IN ('FER', 'FPR', 'FCL', 'FJC', 'FTC', 'FPM', 'FEV', 'FRS',
                              'RAPPORT-JOUR', 'ETAT-PROD-MOIS', 'PV-INV', 'BON-CMD', 'ORDRE-PAIE', 'ETAT-NEEMBA')) t
     WHERE x NOT IN ('FCB-L', 'FSEC', 'FINC', 'FENV');
    IF v_types IS DISTINCT FROM (SELECT coalesce(array_agg(DISTINCT x ORDER BY x), '{}'::text[])
                                   FROM unnest(coalesce(r.types_documents, '{}'::text[])) x) THEN
      PERFORM set_config('sigtb.motif_cachet', 'Catalogue de reference D-144 (migration 20261201140000)', true);
      UPDATE public.documents_cachets SET types_documents = v_types WHERE id = r.id;
    END IF;
  END LOOP;
  PERFORM set_config('sigtb.motif_cachet', '', true);
END $$;
