/*
  # T1-09, T1-11 : controle de la facture du loueur (D-192)

  1. Version du contrat : la periode facturee est decoupee par version en
     vigueur (`version_contrat_applicable`) ; chaque segment est controle au
     tarif de sa version (avant : version de fin de periode pour toute la
     periode). Sans avenant, resultat identique.
  2. Engins factures a l'heure : la quantite attendue est la somme des heures
     productives des fiches validees (D-033 : heure productive eligible), et
     non plus des heures de marche. Un pointage valide sans heures
     productives rend la ligne "a completer" (quantite et montant attendus
     NULL), jamais estimee.
  3. Tolerance `tolerance_controle_loueur_pct` (pourcentage du montant
     attendu, a parametrer) : un ecart positif dans la tolerance reste
     affiche mais n'est pas reclame. Sans valeur, tout ecart positif est
     reclame (aucun defaut suppose).

  Retour arriere : reappliquer la definition de 20261201170000.
*/

CREATE OR REPLACE FUNCTION public.controler_facture_fournisseur(p_id uuid)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.factures_fournisseur;
  v_version uuid;
  l public.factures_fournisseur_lignes;
  v_quantite numeric;
  v_unite text;
  v_taux numeric;
  v_arret numeric;
  v_constat text;
  v_unite_facturee text;
  v_retour boolean;
  v_livres integer;
  v_valides integer;
  v_charge numeric;
  v_retour_km numeric;
  v_sans_retour integer;
  v_hors numeric;
  -- T1-09, T1-11 (D-192) : ventilation par version du contrat en vigueur.
  s record;
  v_q_seg numeric;
  v_montant numeric;
  v_taux_ref numeric;
  v_taux_varie boolean;
  v_unite_ref text;
  v_unite_varie boolean;
  v_seg integer;
  v_sans_hp integer;
  v_tol numeric;
  v_pointe boolean;
  v_livres_total integer;
BEGIN
  IF NOT public.has_module_write('contracts') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO f FROM public.factures_fournisseur WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR f.statut NOT IN ('saisie', 'controlee') THEN
    RAISE EXCEPTION 'Facture introuvable ou deja notifiee' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.factures_fournisseur_lignes WHERE facture_id = p_id) THEN
    RAISE EXCEPTION 'Saisir les lignes de la facture avant le controle' USING ERRCODE = '22023';
  END IF;
  -- Tolerance d'ecart (pourcentage du montant attendu) : sans valeur valide,
  -- tout ecart non nul reste reclame (aucune valeur supposee).
  SELECT CASE WHEN (s2.value ->> 'value') ~ '^\d+(\.\d+)?$' THEN (s2.value ->> 'value')::numeric END
    INTO v_tol FROM public.settings s2 WHERE s2.key = 'tolerance_controle_loueur_pct';

  FOR l IN SELECT * FROM public.factures_fournisseur_lignes WHERE facture_id = p_id LOOP
    v_constat := NULL;
    v_quantite := NULL;
    v_unite := NULL;
    v_taux := NULL;
    v_arret := NULL;
    v_retour := NULL;
    -- Lignes v1 : quantite non renseignee mais heures presentes = heures.
    v_unite_facturee := coalesce(l.unite_facturee,
                                 CASE WHEN l.quantite_facturee IS NOT NULL THEN NULL ELSE 'heure' END);
    IF l.vehicle_id IS NULL THEN
      v_constat := 'Ligne sans engin : non controlee';
    ELSE
      -- Segments de la periode par version du contrat en vigueur (T1-09) :
      -- chaque jour suit la version dont la date d'effet est la plus recente.
      v_quantite := NULL; v_montant := NULL; v_taux_ref := NULL; v_taux_varie := false;
      v_unite_ref := NULL; v_unite_varie := false; v_seg := 0; v_hors := NULL; v_arret := NULL; v_pointe := false; v_livres_total := 0;
      FOR s IN
        WITH jours AS (
          SELECT d::date AS jour, public.version_contrat_applicable(f.contrat_id, d::date) AS version_id
            FROM generate_series(f.periode_debut::timestamp, f.periode_fin::timestamp, interval '1 day') d
        )
        SELECT version_id, min(jour) AS debut, max(jour) AS fin FROM jours GROUP BY version_id ORDER BY min(jour)
      LOOP
        v_seg := v_seg + 1;
        v_taux := NULL; v_unite := NULL; v_retour := NULL; v_q_seg := NULL;
        IF s.version_id IS NULL THEN
          -- Revue : un segment sans version ne bloque la ligne que s'il porte
          -- une activite de l'engin (pointage ou voyage livre) ; sinon il
          -- compte pour 0 et reste signale.
          IF EXISTS (SELECT 1 FROM public.pointages_engins p JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
                      WHERE p.vehicle_id = l.vehicle_id AND fi.date_fiche BETWEEN s.debut AND s.fin)
             OR EXISTS (SELECT 1 FROM public.trips t WHERE t.vehicle_id = l.vehicle_id
                         AND t.planned_date BETWEEN s.debut AND s.fin
                         AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('Activite sans version du contrat en vigueur du %s au %s : non verifiable', to_char(s.debut, 'DD/MM/YYYY'), to_char(s.fin, 'DD/MM/YYYY')));
            v_montant := NULL; v_quantite := NULL; v_taux_ref := NULL;
            EXIT;
          END IF;
          v_constat := concat_ws(' ; ', v_constat,
            format('Aucune version du contrat du %s au %s (aucune activite de l''engin)', to_char(s.debut, 'DD/MM/YYYY'), to_char(s.fin, 'DD/MM/YYYY')));
          CONTINUE;
        END IF;
        -- Tarif de l'engin : par engin d'abord, puis categorie (D-033).
        SELECT t.prix, t.unite, t.km_retour_vide_facturable INTO v_taux, v_unite, v_retour
          FROM public.contrat_tarifs t
         WHERE t.version_id = s.version_id
           AND (t.engin = l.vehicle_id
                OR (t.engin IS NULL AND t.categorie_materiel IS NOT NULL
                    AND l.categorie_materiel IS NOT NULL
                    AND lower(t.categorie_materiel) = lower(l.categorie_materiel)))
         ORDER BY (t.engin IS NOT DISTINCT FROM l.vehicle_id) DESC, t.ordre
         LIMIT 1;
        IF v_taux IS NULL THEN
          -- Tarif unique de la version (sans engin ni categorie) : retenu
          -- seulement s'il est seul, pour ne pas choisir arbitrairement.
          SELECT CASE WHEN count(*) = 1 THEN max(prix) END,
                 CASE WHEN count(*) = 1 THEN max(unite) END,
                 CASE WHEN count(*) = 1 THEN bool_and(km_retour_vide_facturable) END
            INTO v_taux, v_unite, v_retour
            FROM public.contrat_tarifs
           WHERE version_id = s.version_id AND engin IS NULL AND categorie_materiel IS NULL;
        END IF;
        IF v_taux IS NULL THEN
          v_constat := concat_ws(' ; ', v_constat, 'Tarif du contrat introuvable pour cet engin');
          v_montant := NULL; v_quantite := NULL; v_taux_ref := NULL;
          EXIT;
        END IF;
        IF v_unite_ref IS NULL THEN v_unite_ref := v_unite; ELSIF v_unite_ref <> v_unite THEN v_unite_varie := true; END IF;
        IF v_taux_ref IS NULL THEN v_taux_ref := v_taux; ELSIF v_taux_ref <> v_taux THEN v_taux_varie := true; END IF;

        IF v_unite = 'heure' THEN
          -- T1-11 : heures productives des fiches validees (D-033 : heure
          -- productive eligible), plus les heures de marche. Un pointage
          -- valide sans heures productives rend la quantite non verifiable.
          SELECT sum(p.heures_productives) FILTER (WHERE fi.etat IN ('validee', 'archivee')),
                 (count(*) FILTER (WHERE fi.etat IN ('validee', 'archivee') AND p.heures_productives IS NULL))::integer,
                 sum(p.heures_marche) FILTER (WHERE fi.etat NOT IN ('validee', 'archivee'))
            INTO v_q_seg, v_sans_hp, v_hors
            FROM public.pointages_engins p
            JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
           WHERE p.vehicle_id = l.vehicle_id AND fi.date_fiche BETWEEN s.debut AND s.fin;
          v_arret := coalesce(v_arret, 0) + coalesce((SELECT sum(heures) FROM public.heures_immobilisation(s.debut::timestamptz, (s.fin + 1)::timestamptz) h
            WHERE h.vehicle_id = l.vehicle_id AND h.imputation = 'loueur'), 0);
          IF v_sans_hp > 0 THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s pointage(s) valide(s) sans heures productives : a completer, heures non verifiables', v_sans_hp));
            v_q_seg := NULL;
          ELSIF v_q_seg IS NULL THEN
            v_q_seg := 0;  -- segment sans pointage valide ; constat global apres la boucle
          ELSE
            v_pointe := true;
          END IF;
          IF v_hors IS NOT NULL THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s h pointees sur des fiches non validees ou annulees : non comptees', round(v_hors, 2)));
          END IF;
        ELSIF v_unite = 'km' THEN
          -- Distances facturables des voyages livres (D-043) : rien n'est
          -- estime si une distance validee ou la regle du retour manque.
          SELECT count(*)::integer, count(d.trip_id)::integer, sum(d.validee_charge_km), sum(d.validee_retour_km),
                 (count(*) FILTER (WHERE d.trip_id IS NOT NULL AND d.validee_retour_km IS NULL))::integer
            INTO v_livres, v_valides, v_charge, v_retour_km, v_sans_retour
            FROM public.trips t LEFT JOIN public.v_distances_voyage d ON d.trip_id = t.id
           WHERE t.vehicle_id = l.vehicle_id AND t.planned_date BETWEEN s.debut AND s.fin
             AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED');
          v_livres_total := v_livres_total + v_livres;
          IF v_livres = 0 THEN
            v_q_seg := 0;
          ELSIF v_valides < v_livres THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s voyage(s) livre(s) sans distance validee : kilometres non verifiables', v_livres - v_valides));
          ELSIF v_retour IS NULL THEN
            v_constat := concat_ws(' ; ', v_constat, 'Regle du retour a vide non renseignee au tarif : kilometres non verifiables');
          ELSIF v_retour AND v_sans_retour > 0 THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s voyage(s) sans distance de retour validee : kilometres non verifiables', v_sans_retour));
          ELSE
            v_q_seg := v_charge + CASE WHEN v_retour THEN coalesce(v_retour_km, 0) ELSE 0 END;
          END IF;
        ELSE
          v_constat := concat_ws(' ; ', v_constat,
            format('Unite %s du tarif : controle automatique non prevu', v_unite));
        END IF;

        IF v_q_seg IS NULL THEN
          v_quantite := NULL; v_montant := NULL;
          EXIT;
        END IF;
        v_quantite := coalesce(v_quantite, 0) + v_q_seg;
        v_montant := coalesce(v_montant, 0) + v_q_seg * v_taux;
      END LOOP;

      IF v_unite_varie THEN
        v_constat := concat_ws(' ; ', v_constat, 'Unite du tarif differente selon la version : quantites non additionnables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      IF v_unite_ref = 'heure' AND v_quantite IS NOT NULL AND NOT v_pointe THEN
        v_constat := concat_ws(' ; ', v_constat, 'Aucun pointage valide sur la periode : heures non verifiables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      IF v_unite_ref = 'km' AND v_livres_total = 0 AND v_quantite IS NOT NULL THEN
        v_constat := concat_ws(' ; ', v_constat, 'Aucun voyage livre sur la periode : kilometres non verifiables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      v_unite := v_unite_ref;
      v_taux := CASE WHEN v_taux_varie THEN NULL ELSE v_taux_ref END;
      IF v_taux_varie AND v_montant IS NOT NULL THEN
        v_constat := concat_ws(' ; ', v_constat,
          format('Tarif ventile sur %s versions du contrat : montant attendu par periode de version', v_seg));
      END IF;

      IF v_unite_facturee IS NOT NULL AND v_unite IS NOT NULL AND v_unite_facturee <> v_unite THEN
        v_constat := concat_ws(' ; ', v_constat,
          format('Facturee en %s, contrat en %s : quantites non comparables', v_unite_facturee, v_unite));
      END IF;
    END IF;

    UPDATE public.factures_fournisseur_lignes SET
      quantite_attendue = round(v_quantite, 2),
      unite_attendue = v_unite,
      heures_attendues = CASE WHEN v_unite = 'heure' THEN round(v_quantite, 2) END,
      taux_attendu = v_taux, heures_arret_loueur = round(v_arret, 2),
      montant_attendu = round(v_montant, 2),
      ecart = CASE WHEN v_montant IS NOT NULL THEN round(l.montant_facture - v_montant, 2) END,
      constat = v_constat
    WHERE id = l.id;
  END LOOP;

  UPDATE public.factures_fournisseur SET
    statut = 'controlee', controle_le = now(), controle_par = auth.uid(),
    montant_attendu = (SELECT sum(montant_attendu) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id),
    ecart_total = (SELECT sum(ecart) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id),
    -- Ecart dans la tolerance parametree : signale, non reclame (T1-11).
    montant_reclame = (SELECT coalesce(sum(ecart) FILTER (WHERE ecart > 0
                         AND (v_tol IS NULL OR ecart > v_tol / 100 * montant_attendu)), 0)
                         FROM public.factures_fournisseur_lignes WHERE facture_id = p_id)
  WHERE id = p_id;
  RETURN (SELECT montant_reclame FROM public.factures_fournisseur WHERE id = p_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.controler_facture_fournisseur(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.controler_facture_fournisseur(uuid) TO authenticated;

-- Revue : le reglage de tolerance est valide par le serveur (0 a 100).
CREATE OR REPLACE FUNCTION public.valider_reglage()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v text := NEW.value ->> 'value'; c record;
BEGIN
  IF NEW.key IN ('mfa_exige', 'carburant_validation_separee', 'kilometrage_validation_separee',
                 'achats_validation_separee', 'paiements_validation_separee', 'controle_depart_exige',
                 'planification_cloture_separee', 'clauses_renonciation_separee',
                 'alerte_intervention_retard_active', 'alerte_controle_non_conforme_active', 'alerte_document_expire_active',
                 'alerte_action_corrective_retard_active', 'alerte_epi_echu_active', 'alerte_inspection_retard_active',
                 'pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif', 'pneu_configuration_exigee')
     OR NEW.key ~ '^alerte_pneu_[a-z_]+_active$' THEN
    IF v IS NULL OR v NOT IN ('true', 'false') THEN
      RAISE EXCEPTION 'Reglage % : valeur true ou false attendue', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('alerte_immobilisation_longue_h', 'alerte_ecart_carburant_l', 'alerte_voyage_sans_ticket_h') THEN
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' OR v::numeric <= 0 THEN
      RAISE EXCEPTION 'Reglage % : nombre strictement positif attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('tolerance_poids_cbg_t', 'pneu_profondeur_min_mm', 'pneu_inspection_max_jours', 'pneu_reforme_precoce_km') THEN
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' THEN
      RAISE EXCEPTION 'Reglage % : nombre positif attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'tolerance_controle_loueur_pct' THEN
    -- D-192 : pourcentage du montant attendu, de 0 a 100.
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' OR v::numeric > 100 THEN
      RAISE EXCEPTION 'Reglage % : pourcentage de 0 a 100 attendu (point decimal)', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('fournisseurs_alerte_documents_jours', 'consultation_offres_minimum', 'contrats_alerte_echeance_jours') THEN
    IF v IS NULL OR v !~ '^\d+$' OR (NEW.key = 'consultation_offres_minimum' AND v::integer < 1) THEN
      RAISE EXCEPTION 'Reglage % : nombre entier attendu (au moins 1 offre)', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key ~ '^gps_[a-z_]+$' OR NEW.key IN ('chauffeur_code_essais_max', 'chauffeur_code_blocage_minutes') THEN
    -- Lus par gps_parametre (D-156) : entier de 1 a 999999, sinon le defaut s'appliquerait en silence.
    IF v IS NULL OR v !~ '^[0-9]{1,6}$' OR v::integer < 1 THEN
      RAISE EXCEPTION 'Reglage % : nombre entier de 1 a 999999 attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'carte_tuiles_url' THEN
    IF v IS NULL OR v !~ '^https://[^ ]+\{z\}[^ ]*\{x\}[^ ]*\{y\}' THEN
      RAISE EXCEPTION 'Reglage % : adresse https avec {z}, {x} et {y} attendue', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'carte_couleurs' THEN
    IF jsonb_typeof(NEW.value -> 'value') IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'Reglage % : objet {etat: "#rrggbb"} attendu', NEW.key USING ERRCODE = '22023';
    END IF;
    FOR c IN SELECT key, value FROM jsonb_each_text(NEW.value -> 'value') LOOP
      IF c.key NOT IN ('mouvement', 'arret', 'ancienne', 'non_qualifiee', 'anomalie', 'selection') OR c.value !~ '^#[0-9a-fA-F]{6}$' THEN
        RAISE EXCEPTION 'Reglage % : couleur % invalide', NEW.key, c.key USING ERRCODE = '22023';
      END IF;
    END LOOP;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;
