/*
  # Toutes les familles de fiches (D-134)

  Les onze familles du catalogue encore en cible deviennent des fiches du
  cycle, chacune reliee a sa fonction metier existante :

  - FAV  controle avant depart  -> enregistrer_controle_depart (vehicules)
  - FCB-L livraison carburant   -> enregistrer_livraison_cbg (carburant)
  - FCBG collecte tickets CBG   -> rattacher_ticket_cbg (voyages)
  - FCS  cloture de poste       -> cloturer_poste (planification)
  - FDEM demande d'achat        -> enregistrer_bon_commande + soumission (achats)
  - FINV inventaire             -> saisir_inventaire_carburant / inventorier_stock
  - FKM  releve kilometrique    -> saisir_releve_compteur (voyages)
  - FPN  intervention pneu      -> inspecter_pneu_detail (maintenance)
  - FRE  entree magasin         -> mouvement_stock type entree
  - FST  sortie magasin         -> mouvement_stock type sortie
  - FTR  transfert magasin      -> mouvement_stock type transfert

  Aucune table metier nouvelle ; les ecritures passent par les fonctions
  existantes, avec leurs gardes, journaux et separations des taches.
*/
ALTER TABLE public.fiches_terrain DROP CONSTRAINT IF EXISTS fiches_terrain_type_check;
ALTER TABLE public.fiches_terrain ADD CONSTRAINT fiches_terrain_type_check CHECK (type IN (
  'rotations', 'pointage_engins', 'carburant',
  'immobilisation', 'retour_atelier', 'intervention_loueur',
  'securite', 'accident', 'incident', 'environnement',
  'controle_avant_depart', 'livraison_carburant', 'collecte_tickets',
  'cloture_poste', 'demande_approvisionnement', 'inventaire',
  'releve_kilometrique', 'intervention_pneumatique',
  'entree_magasin', 'sortie_magasin', 'transfert_magasin'));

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
  END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_numero_suivant(p_type text, p_date date)
RETURNS text LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_prefixe text; v_suite integer;
BEGIN
  v_prefixe := CASE p_type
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
    WHEN 'livraison_carburant' THEN 'FCB-L'
    WHEN 'collecte_tickets' THEN 'FCBG'
    WHEN 'cloture_poste' THEN 'FCS'
    WHEN 'demande_approvisionnement' THEN 'FDEM'
    WHEN 'inventaire' THEN 'FINV'
    WHEN 'releve_kilometrique' THEN 'FKM'
    WHEN 'intervention_pneumatique' THEN 'FPN'
    WHEN 'entree_magasin' THEN 'FRE'
    WHEN 'sortie_magasin' THEN 'FST'
    WHEN 'transfert_magasin' THEN 'FTR'
  END || '-' || to_char(p_date, 'YYMMDD') || '-';
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.fiche.' || v_prefixe));
  SELECT coalesce(max(substring(numero FROM '-(\d+)$')::int), 0) + 1 INTO v_suite
    FROM public.fiches_terrain WHERE numero LIKE v_prefixe || '%';
  RETURN v_prefixe || lpad(v_suite::text, 3, '0');
END;
$$;

CREATE OR REPLACE FUNCTION public.creer_fiche_metier(
  p_type text, p_date date, p_site_id uuid, p_vehicle_id uuid DEFAULT NULL,
  p_driver_id uuid DEFAULT NULL, p_agent text DEFAULT NULL, p_note text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid; v_numero text;
BEGIN
  IF p_type IN ('rotations', 'pointage_engins', 'carburant') THEN
    RAISE EXCEPTION 'Utiliser creer_fiche pour ce type' USING ERRCODE = '22023';
  END IF;
  IF public.fiche_module(p_type) IS NULL THEN
    RAISE EXCEPTION 'Type de fiche inconnu : %', p_type USING ERRCODE = '22023';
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

CREATE OR REPLACE FUNCTION public.saisir_ligne_fiche(
  p_fiche_id uuid, p_rang integer, p_ligne jsonb, p_motif_correction text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain;
  v_id uuid;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Fiche introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF f.etat NOT IN ('preparee', 'a_saisir', 'saisie_en_cours', 'a_corriger', 'retournee') THEN
    RAISE EXCEPTION 'Fiche % a l''etat % : non saisissable', f.numero, f.etat USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(public.fiche_module(f.type)) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis pour ce type de fiche' USING ERRCODE = '42501';
  END IF;
  IF NOT public.site_permis(f.site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site de la fiche non autorise' USING ERRCODE = '42501';
  END IF;

  CASE f.type
    WHEN 'immobilisation' THEN
      v_id := public.declarer_immobilisation(
        (p_ligne ->> 'vehicle_id')::uuid,
        (p_ligne ->> 'debut')::timestamptz,
        p_ligne ->> 'cause',
        p_ligne ->> 'imputation',
        coalesce(p_ligne ->> 'description', 'Fiche ' || f.numero),
        p_ligne ->> 'reference_loueur');
    WHEN 'retour_atelier' THEN
      PERFORM public.cloturer_immobilisation(
        (p_ligne ->> 'immobilisation_id')::uuid,
        (p_ligne ->> 'fin')::timestamptz,
        coalesce(p_ligne ->> 'note', 'Retour atelier, fiche ' || f.numero));
      v_id := (p_ligne ->> 'immobilisation_id')::uuid;
    WHEN 'intervention_loueur' THEN
      v_id := public.demander_intervention_loueur(
        (p_ligne ->> 'immobilisation_id')::uuid,
        (p_ligne ->> 'quand')::timestamptz,
        coalesce(p_ligne ->> 'canal', 'telephone'),
        p_ligne ->> 'description',
        p_ligne ->> 'reference',
        (p_ligne ->> 'delai_contractuel_heures')::numeric);
    WHEN 'securite' THEN
      v_id := public.declarer_incident('securite', (p_ligne ->> 'gravite')::public.incident_severity, p_ligne ->> 'description',
        (p_ligne ->> 'survenu_le')::timestamptz,
        (p_ligne ->> 'vehicle_id')::uuid, (p_ligne ->> 'driver_id')::uuid, NULL, f.site_id,
        p_ligne ->> 'lieu');
    WHEN 'accident' THEN
      v_id := public.declarer_incident('accident', (p_ligne ->> 'gravite')::public.incident_severity, p_ligne ->> 'description',
        (p_ligne ->> 'survenu_le')::timestamptz,
        (p_ligne ->> 'vehicle_id')::uuid, (p_ligne ->> 'driver_id')::uuid, NULL, f.site_id,
        p_ligne ->> 'lieu');
    WHEN 'incident' THEN
      v_id := public.declarer_incident('materiel', (p_ligne ->> 'gravite')::public.incident_severity, p_ligne ->> 'description',
        (p_ligne ->> 'survenu_le')::timestamptz,
        (p_ligne ->> 'vehicle_id')::uuid, (p_ligne ->> 'driver_id')::uuid, NULL, f.site_id,
        p_ligne ->> 'lieu');
    WHEN 'environnement' THEN
      v_id := public.declarer_incident('environnement', (p_ligne ->> 'gravite')::public.incident_severity, p_ligne ->> 'description',
        (p_ligne ->> 'survenu_le')::timestamptz,
        (p_ligne ->> 'vehicle_id')::uuid, (p_ligne ->> 'driver_id')::uuid, NULL, f.site_id,
        p_ligne ->> 'lieu');
    WHEN 'controle_avant_depart' THEN
      v_id := public.enregistrer_controle_depart(
        coalesce((p_ligne ->> 'vehicle_id')::uuid, f.vehicle_id),
        coalesce(p_ligne -> 'points', '[]'::jsonb),
        (p_ligne ->> 'driver_id')::uuid,
        (p_ligne ->> 'trip_id')::uuid,
        coalesce((p_ligne ->> 'date')::timestamptz, f.date_fiche::timestamptz),
        (p_ligne ->> 'km')::numeric,
        coalesce(p_ligne ->> 'note', 'Fiche ' || f.numero));
    WHEN 'livraison_carburant' THEN
      v_id := public.enregistrer_livraison_cbg(
        p_ligne ->> 'reference',
        coalesce((p_ligne ->> 'date')::date, f.date_fiche),
        f.site_id,
        (p_ligne ->> 'volume_litres')::numeric,
        (p_ligne ->> 'prix_litre')::numeric,
        p_ligne ->> 'document_ref',
        p_ligne ->> 'note');
    WHEN 'collecte_tickets' THEN
      v_id := public.rattacher_ticket_cbg(
        coalesce((p_ligne ->> 'trip_id')::uuid, f.trip_id),
        p_ligne ->> 'ticket',
        (p_ligne ->> 'brut')::numeric,
        (p_ligne ->> 'tare')::numeric,
        coalesce((p_ligne ->> 'mesure_le')::timestamptz, f.date_fiche::timestamptz),
        p_ligne ->> 'document_ref',
        p_ligne ->> 'motif');
    WHEN 'cloture_poste' THEN
      PERFORM public.cloturer_poste(
        (p_ligne ->> 'poste_id')::uuid,
        p_ligne ->> 'consignes_sortie',
        p_ligne ->> 'rapport');
      v_id := (p_ligne ->> 'poste_id')::uuid;
    WHEN 'demande_approvisionnement' THEN
      v_id := public.enregistrer_bon_commande(
        (p_ligne ->> 'fournisseur_id')::uuid,
        (p_ligne ->> 'depot_id')::uuid,
        coalesce(p_ligne -> 'lignes', '[]'::jsonb),
        NULL,
        (p_ligne ->> 'livraison_prevue')::date,
        coalesce((p_ligne ->> 'taxes')::bigint, 0),
        p_ligne ->> 'note');
      PERFORM public.soumettre_bon_commande(v_id);
    WHEN 'inventaire' THEN
      IF p_ligne ? 'stockage_id' THEN
        v_id := public.saisir_inventaire_carburant(
          (p_ligne ->> 'stockage_id')::uuid,
          coalesce((p_ligne ->> 'date')::timestamptz, f.date_fiche::timestamptz),
          (p_ligne ->> 'volume_mesure')::numeric,
          coalesce(p_ligne ->> 'methode', 'jauge'),
          p_ligne ->> 'note');
      ELSE
        PERFORM public.inventorier_stock(
          (p_ligne ->> 'article_id')::uuid,
          (p_ligne ->> 'depot_id')::uuid,
          (p_ligne ->> 'quantite_comptee')::integer,
          p_ligne ->> 'motif');
        v_id := NULL;
      END IF;
    WHEN 'releve_kilometrique' THEN
      v_id := public.saisir_releve_compteur(
        coalesce((p_ligne ->> 'vehicle_id')::uuid, f.vehicle_id),
        (p_ligne ->> 'trip_id')::uuid,
        coalesce(p_ligne ->> 'moment', 'autre'),
        (p_ligne ->> 'valeur')::numeric,
        coalesce((p_ligne ->> 'quand')::timestamptz, f.date_fiche::timestamptz),
        coalesce(p_ligne ->> 'source', 'fiche'),
        p_ligne ->> 'reference');
    WHEN 'intervention_pneumatique' THEN
      v_id := public.inspecter_pneu_detail(
        (p_ligne ->> 'tire_id')::uuid,
        coalesce((p_ligne ->> 'inspecte_le')::timestamptz, f.date_fiche::timestamptz),
        coalesce(p_ligne ->> 'nature', 'controle'),
        coalesce(p_ligne -> 'mesures', '{}'::jsonb),
        (p_ligne ->> 'pression_bar')::numeric,
        (p_ligne ->> 'temperature_c')::numeric,
        coalesce(p_ligne -> 'constats', '[]'::jsonb),
        p_ligne ->> 'recommandation',
        (p_ligne ->> 'km')::numeric,
        p_ligne ->> 'note',
        p_ligne ->> 'cle_client');
    WHEN 'entree_magasin' THEN
      v_id := public.mouvement_stock(
        (p_ligne ->> 'article_id')::uuid, 'entree', (p_ligne ->> 'quantite')::integer,
        NULL, (p_ligne ->> 'depot_id')::uuid,
        coalesce((p_ligne ->> 'date')::timestamptz, f.date_fiche::timestamptz),
        (p_ligne ->> 'prix_unitaire')::bigint, p_ligne ->> 'reference',
        (p_ligne ->> 'vehicle_id')::uuid, NULL, p_ligne ->> 'note',
        coalesce(p_ligne -> 'lots', '[]'::jsonb), NULL);
    WHEN 'sortie_magasin' THEN
      v_id := public.mouvement_stock(
        (p_ligne ->> 'article_id')::uuid, 'sortie', (p_ligne ->> 'quantite')::integer,
        (p_ligne ->> 'depot_id')::uuid, NULL,
        coalesce((p_ligne ->> 'date')::timestamptz, f.date_fiche::timestamptz),
        (p_ligne ->> 'prix_unitaire')::bigint, p_ligne ->> 'reference',
        (p_ligne ->> 'vehicle_id')::uuid, NULL, p_ligne ->> 'note',
        coalesce(p_ligne -> 'lots', '[]'::jsonb), NULL);
    WHEN 'transfert_magasin' THEN
      v_id := public.mouvement_stock(
        (p_ligne ->> 'article_id')::uuid, 'transfert', (p_ligne ->> 'quantite')::integer,
        (p_ligne ->> 'depot_source')::uuid, (p_ligne ->> 'depot_destination')::uuid,
        coalesce((p_ligne ->> 'date')::timestamptz, f.date_fiche::timestamptz),
        (p_ligne ->> 'prix_unitaire')::bigint, p_ligne ->> 'reference',
        (p_ligne ->> 'vehicle_id')::uuid, NULL, p_ligne ->> 'note',
        coalesce(p_ligne -> 'lots', '[]'::jsonb), NULL);
    ELSE
      RAISE EXCEPTION 'Saisie non prevue pour le type % : utiliser la fonction dediee', f.type USING ERRCODE = '22023';
  END CASE;

  -- Drapeau de transition du cycle, puis avancement d'etat si requis.
  PERFORM set_config('sigtb.transition_fiche', 'on', true);
  -- Trace de la ligne dans le contenu de la fiche (journal du cycle).
  UPDATE public.fiches_terrain
     SET contenu = contenu || jsonb_build_object(
           'rang', p_rang, 'ligne', p_ligne, 'objet_id', v_id,
           'saisi_le', now(), 'saisi_par', auth.uid())
   WHERE id = p_fiche_id;
  INSERT INTO public.fiches_journal (fiche_id, action, etat_avant, etat_apres, auteur)
  VALUES (p_fiche_id, 'saisie_ligne', f.etat, f.etat, auth.uid());
  IF f.etat IN ('preparee', 'a_saisir') THEN
    UPDATE public.fiches_terrain SET etat = 'saisie_en_cours' WHERE id = p_fiche_id;
  END IF;
  PERFORM set_config('sigtb.transition_fiche', 'off', true);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_ligne_fiche(uuid, integer, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_ligne_fiche(uuid, integer, jsonb, text) TO authenticated, service_role;

-- Les onze familles passent deployees.
UPDATE public.fiches_catalogue SET statut = 'deployee'
 WHERE code IN ('FAV','FCB-L','FCBG','FCS','FDEM','FINV','FKM','FPN','FRE','FST','FTR') AND version = 1;

-- Modeles documentaires correspondants (document vierge et prerempli).
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif)
SELECT c.code, 1, c.nom, 'collecte', c.module_proprietaire, 'portrait', c.objectif
  FROM public.fiches_catalogue c
 WHERE c.statut = 'deployee' AND c.active
   AND c.code IN ('FAV','FCB-L','FCBG','FCS','FDEM','FINV','FKM','FPN','FRE','FST','FTR')
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, role_requis, libelle, type_etape, cachet_requis)
SELECT m.code, m.version, 1, 'operations_manager', 'Visa du chef d''exploitation', 'visa', false
  FROM public.documents_modeles m
 WHERE m.code IN ('FAV','FCB-L','FCBG','FCS','FDEM','FINV','FKM','FPN','FRE','FST','FTR')
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;