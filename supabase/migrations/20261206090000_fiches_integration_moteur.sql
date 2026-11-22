/*
  # Integration des lots de fiches, partie 1 : corrections du moteur (D-176)

  Migration additive et idempotente, rejouee AVANT les lots D-171 a D-175
  (qui lisent l'en-tete par fiche_entete_generique). Fonctions reprises de
  leur derniere definition, 20261204090000 (D-170) ; seul le point indique
  change.

  1. En-tete d'une fiche generique : colonne dediee fiches_terrain.entete.
     D-170 l'ajoutait a fiches_terrain.contenu, qui est une LISTE (defaut
     '[]', journal de l'ancienne saisie) : l'objet etait ajoute en element et
     jamais relu (constat du lot D-172). fiche_entete_generique lit la
     colonne, a defaut l'ancien emplacement (objet ou dernier element de la
     liste portant un en-tete).
  2. saisir_fiche_generique ecrit l'en-tete dans la colonne.
  3. fiche_feuille relit l'en-tete par fiche_entete_generique.
  4. controler_fiche : l'ancienne branche du pointage (D-089) ne s'applique
     plus a une FP saisie au gabarit (constat du lot D-171 : alerte « engin
     sans pointage » a tort, controles du type jamais appeles).
*/

ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS entete jsonb;

CREATE OR REPLACE FUNCTION public.fiche_entete_generique(p_fiche public.fiches_terrain)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT coalesce(p_fiche.entete, CASE jsonb_typeof(p_fiche.contenu)
    WHEN 'object' THEN p_fiche.contenu -> 'entete'
    WHEN 'array' THEN (SELECT e -> 'entete' FROM jsonb_array_elements(p_fiche.contenu) WITH ORDINALITY AS x(e, n)
                        WHERE jsonb_typeof(e) = 'object' AND e ? 'entete' ORDER BY n DESC LIMIT 1) END, '{}'::jsonb);
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_entete_generique(public.fiches_terrain) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_entete_generique(public.fiches_terrain) TO authenticated, service_role;

-- saisir_fiche_generique : reprise de 20261204090000 ; en-tete dans sa colonne.
CREATE OR REPLACE FUNCTION public.saisir_fiche_generique(
  p_fiche_id uuid, p_entete jsonb, p_lignes jsonb, p_observations text DEFAULT NULL, p_motif text DEFAULT NULL,
  p_version integer DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_fiche_id, NULL, p_version);
  g jsonb := public.fiche_gabarit(f.type);
  x jsonb; v_rang integer; v_rangs integer[] := '{}'; v_ecarts integer;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_entete jsonb := coalesce(p_entete, '{}'::jsonb);
BEGIN
  IF NOT public.fiche_est_generique(f.type) THEN
    RAISE EXCEPTION 'Fiche % : type % non saisi au moteur generique (utiliser la saisie de son module)', f.numero, f.type
      USING ERRCODE = '22023';
  END IF;
  IF f.etat IN ('saisie_terminee', 'a_controler') THEN
    RAISE EXCEPTION 'Fiche % deja saisie, en attente de validation : le valideur la renvoie a corriger si besoin', f.numero
      USING ERRCODE = '22023';
  END IF;
  IF f.etat IN ('validee', 'archivee', 'annulee') THEN
    RAISE EXCEPTION 'Fiche % (%) : protegee, aucune saisie', f.numero, public.fiche_etat_visible(f.etat) USING ERRCODE = '22023';
  END IF;
  IF f.etat IN ('a_preparer', 'a_imprimer') THEN
    RAISE EXCEPTION 'Fiche % non imprimee : imprimer la feuille avant de la saisir', f.numero USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(v_entete) <> 'object' THEN
    RAISE EXCEPTION 'En-tete attendu sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(p_lignes) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Lignes attendues sous forme de liste' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_lignes) = 0 THEN
    RAISE EXCEPTION 'Au moins une ligne a saisir (recopier la feuille)' USING ERRCODE = '22023';
  END IF;
  IF f.etat = 'a_corriger' AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Fiche % renvoyee a corriger : motif de la correction obligatoire', f.numero USING ERRCODE = '22023';
  END IF;
  -- La saisie vaut retour de la feuille.
  IF f.etat IN ('preparee', 'imprimee', 'a_remettre', 'remise_agent', 'en_utilisation') THEN
    PERFORM public.suivre_fiche(p_fiche_id, 'retournee', NULL, now());
  END IF;
  PERFORM public.fiche_marquer_saisie(p_fiche_id, 'saisie_fiche_generique',
    jsonb_build_object('lignes', jsonb_array_length(p_lignes), 'modele', g ->> 'code', 'modele_version', (g ->> 'version')::integer));
  IF v_entete IS DISTINCT FROM public.fiche_entete_generique(f) THEN
    UPDATE public.fiches_terrain SET entete = v_entete WHERE id = p_fiche_id;
  END IF;
  FOR x IN SELECT e FROM jsonb_array_elements(p_lignes) AS q(e) LOOP
    IF jsonb_typeof(x) <> 'object' THEN
      RAISE EXCEPTION 'Ligne attendue sous forme d''objet' USING ERRCODE = '22023';
    END IF;
    IF coalesce(x ->> 'rang', '') !~ '^\d+$' OR (x ->> 'rang')::integer <= 0 THEN
      RAISE EXCEPTION 'Numero de ligne entier positif requis' USING ERRCODE = '22023';
    END IF;
    v_rang := (x ->> 'rang')::integer;
    IF v_rang = ANY (v_rangs) THEN
      RAISE EXCEPTION 'Ligne % en double sur la saisie', v_rang USING ERRCODE = '22023';
    END IF;
    v_rangs := v_rangs || v_rang;
    PERFORM public.fiche_ranger_ligne_generique(f, v_rang, x - 'rang', v_motif);
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.fiches_lignes_generiques y WHERE y.fiche_id = p_fiche_id AND y.rang <> ALL (v_rangs)) THEN
    RAISE EXCEPTION 'Une ligne deja saisie manque a la saisie : la corriger, elle ne se supprime pas' USING ERRCODE = '22023';
  END IF;
  PERFORM public.terminer_saisie_fiche(p_fiche_id, p_observations);
  PERFORM public.soumettre_fiche_controle(p_fiche_id, NULL);
  v_ecarts := public.controler_fiche(p_fiche_id);
  RETURN jsonb_build_object('fiche_id', p_fiche_id, 'numero', f.numero, 'etat_visible', 'saisie', 'ecarts', v_ecarts,
    'lignes', cardinality(v_rangs));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_fiche_generique(uuid, jsonb, jsonb, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_fiche_generique(uuid, jsonb, jsonb, text, text, integer) TO authenticated;

-- controler_fiche : reprise de 20261204090000 ; branche du pointage restreinte.
CREATE OR REPLACE FUNCTION public.controler_fiche(p_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_id, NULL, NULL);
  v_no integer; n integer; l record; t public.trips; v_ticket text; v_km numeric; p record; a jsonb; i record;
  v_du timestamptz; v_au timestamptz; v_periode numeric; v_dispo numeric; e record; v_solde numeric; c record;
BEGIN
  IF f.etat <> 'a_controler' THEN
    RAISE EXCEPTION 'Fiche % a l''etat % : seule une fiche soumise se controle', f.numero, f.etat USING ERRCODE = '22023';
  END IF;
  v_no := f.controle_no + 1;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.ecarts_fiche (code text, gravite text, libelle text, objet text, attendu text, constate text)
    ON COMMIT DROP;
  DELETE FROM pg_temp.ecarts_fiche;

  IF f.type = 'rotations' THEN
    FOR l IN SELECT * FROM public.fiches_rotations_lignes WHERE fiche_id = f.id ORDER BY rang LOOP
      IF l.trip_id IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('rotation_sans_voyage', 'alerte', 'Rotation declaree sans voyage SIGTB',
          'ligne ' || l.rang, NULL, NULL);
        CONTINUE;
      END IF;
      SELECT * INTO t FROM public.trips WHERE id = l.trip_id;
      IF t.planned_date IS DISTINCT FROM f.date_fiche THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_autre_date', 'alerte', 'Voyage date d''un autre jour que la fiche',
          t.reference, f.date_fiche::text, t.planned_date::text);
      END IF;
      IF coalesce(l.driver_id, f.driver_id) IS NOT NULL AND t.driver_id IS DISTINCT FROM coalesce(l.driver_id, f.driver_id) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('chauffeur_different', 'alerte', 'Chauffeur de la fiche different du voyage',
          t.reference, t.driver_id::text, coalesce(l.driver_id, f.driver_id)::text);
      END IF;
      IF t.etat NOT IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'REJECTED', 'DISPUTED', 'CANCELLED') THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_non_termine', 'alerte', 'Voyage SIGTB non termine',
          t.reference, 'DELIVERED', t.etat);
      END IF;
      IF l.chargement_site_id IS NOT NULL AND l.chargement_site_id IS DISTINCT FROM t.departure_site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('site_chargement_different', 'alerte', 'Lieu de chargement different du voyage',
          t.reference, t.departure_site_id::text, l.chargement_site_id::text);
      END IF;
      IF l.destination_site_id IS NOT NULL AND l.destination_site_id IS DISTINCT FROM t.arrival_site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('destination_differente', 'alerte', 'Destination differente du voyage',
          t.reference, t.arrival_site_id::text, l.destination_site_id::text);
      END IF;
      -- D-138 : ligne au gabarit unique (FR v3) : ticket et compteurs ne sont
      -- appliques qu'a la validation ; on confronte a ce que SIGTB connait.
      IF public.fiche_ligne_socle(l.etapes) THEN
        PERFORM public.fiche_rotation_ecarts_socle(f.id, l.id);
      ELSE
        SELECT k.ticket INTO v_ticket FROM public.tickets_pesee_cbg k WHERE k.trip_id = t.id;
        IF l.ticket_cbg IS NOT NULL AND v_ticket IS NULL THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_absent_sigtb', 'alerte', 'Ticket CBG note sur la fiche, non integre a SIGTB',
            t.reference, NULL, l.ticket_cbg);
        ELSIF l.ticket_cbg IS NOT NULL AND upper(btrim(l.ticket_cbg)) <> upper(btrim(v_ticket)) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_different', 'alerte', 'Ticket CBG de la fiche different du ticket integre',
            t.reference, v_ticket, l.ticket_cbg);
        ELSIF l.ticket_cbg IS NULL AND v_ticket IS NOT NULL THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_non_reporte', 'info', 'Ticket CBG integre mais non reporte sur la fiche',
            t.reference, v_ticket, NULL);
        END IF;
        IF l.km_depart IS NOT NULL THEN
          SELECT r.valeur_km INTO v_km FROM public.v_releves_compteur r
           WHERE r.trip_id = t.id AND r.moment = 'depart_charge' ORDER BY r.releve_le DESC LIMIT 1;
          IF v_km IS NULL THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('releve_km_absent', 'info', 'Releve kilometrique de depart absent de SIGTB',
              t.reference, NULL, l.km_depart::text);
          ELSIF v_km <> l.km_depart THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('km_depart_different', 'alerte', 'Compteur de depart different du releve SIGTB',
              t.reference, v_km::text, l.km_depart::text);
          END IF;
        END IF;
        IF l.km_arrivee IS NOT NULL THEN
          v_km := NULL;
          SELECT r.valeur_km INTO v_km FROM public.v_releves_compteur r
           WHERE r.trip_id = t.id AND r.moment = 'arrivee_depot' ORDER BY r.releve_le DESC LIMIT 1;
          IF v_km IS NULL THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('releve_km_absent', 'info', 'Releve kilometrique d''arrivee absent de SIGTB',
              t.reference, NULL, l.km_arrivee::text);
          ELSIF v_km <> l.km_arrivee THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('km_arrivee_different', 'alerte', 'Compteur d''arrivee different du releve SIGTB',
              t.reference, v_km::text, l.km_arrivee::text);
          END IF;
        END IF;
      END IF;
    END LOOP;
    -- Voyages du camion, du jour (et du shift) absents de la fiche.
    FOR t IN SELECT * FROM public.trips x
      WHERE x.vehicle_id = f.vehicle_id AND x.planned_date = f.date_fiche AND x.etat <> 'CANCELLED'
        AND (f.shift_id IS NULL OR x.shift_id = f.shift_id)
        AND NOT EXISTS (SELECT 1 FROM public.fiches_rotations_lignes y WHERE y.fiche_id = f.id AND y.trip_id = x.id)
        AND NOT EXISTS (SELECT 1 FROM public.trip_events ev WHERE ev.trip_id = x.id AND ev.donnees ->> 'fiche' = f.numero)
      ORDER BY x.reference LOOP
      INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_sans_ligne', 'alerte', 'Voyage SIGTB du camion absent de la fiche',
        t.reference, t.etat, NULL);
    END LOOP;

  ELSIF f.type = 'pointage_engins'
        AND NOT EXISTS (SELECT 1 FROM public.fiches_lignes_generiques g0 WHERE g0.fiche_id = f.id) THEN
    -- D-176 : ancienne saisie du pointage seulement ; une FP saisie au
    -- gabarit (D-171) passe par la branche generique.
    IF f.vehicle_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pointages_engins WHERE fiche_id = f.id AND vehicle_id = f.vehicle_id) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pointage_absent', 'alerte', 'Engin de la fiche sans pointage', f.vehicle_id::text, NULL, NULL);
    END IF;
    FOR p IN SELECT * FROM public.pointages_engins WHERE fiche_id = f.id LOOP
      IF p.heures_productives IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_absentes', 'info',
          'Heures productives non renseignees (heures moteur seules)', p.vehicle_id::text, NULL, p.heures_marche::text);
      END IF;
      SELECT max(pe.index_fin) INTO v_km FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
       WHERE pe.vehicle_id = p.vehicle_id AND pe.fiche_id <> f.id AND fi.etat <> 'annulee' AND fi.date_fiche < f.date_fiche;
      IF v_km IS NOT NULL AND p.index_debut < v_km THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_regression', 'alerte',
          'Index de debut inferieur au dernier index connu', p.vehicle_id::text, v_km::text, p.index_debut::text);
      ELSIF v_km IS NOT NULL AND p.index_debut > v_km THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_saut', 'info',
          'Index de debut superieur au dernier index connu (heures hors fiche)', p.vehicle_id::text, v_km::text, p.index_debut::text);
      END IF;
      FOR a IN SELECT x FROM jsonb_array_elements(p.arrets) AS q(x) LOOP
        IF NOT EXISTS (SELECT 1 FROM public.immobilisations im
                        WHERE im.vehicle_id = p.vehicle_id AND im.statut <> 'annulee'
                          AND im.debut < (a ->> 'fin')::timestamptz AND coalesce(im.fin, now()) > (a ->> 'debut')::timestamptz) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_sans_immobilisation', 'alerte',
            'Arret releve sur la fiche sans immobilisation declaree', p.vehicle_id::text, NULL,
            (a ->> 'debut') || ' / ' || (a ->> 'fin') || ' (' || (a ->> 'cause') || ')');
        END IF;
      END LOOP;
      v_du := coalesce(p.periode_debut, f.periode_debut, f.date_fiche::timestamptz);
      v_au := coalesce(p.periode_fin, f.periode_fin, (f.date_fiche + 1)::timestamptz);
      FOR i IN SELECT * FROM public.immobilisations im
        WHERE im.vehicle_id = p.vehicle_id AND im.statut <> 'annulee' AND im.debut < v_au AND coalesce(im.fin, now()) > v_du
          AND im.description NOT LIKE '%(fiche ' || f.numero || ')%' LOOP
        IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p.arrets) q(x)
                        WHERE (x ->> 'debut')::timestamptz < coalesce(i.fin, now()) AND (x ->> 'fin')::timestamptz > i.debut) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_sans_arret', 'alerte',
            'Immobilisation SIGTB sur la periode sans arret porte sur la fiche', p.vehicle_id::text,
            i.debut::text || ' / ' || coalesce(i.fin::text, 'en cours'), NULL);
        END IF;
      END LOOP;
      -- Engagement de disponibilite du contrat de l'engin (D-031, D-033).
      FOR e IN SELECT ce.* FROM public.contrat_tarifs ct
          JOIN public.contrat_versions cv ON cv.id = ct.version_id
          JOIN public.contrats co ON co.id = cv.contrat_id AND co.statut = 'actif'
          JOIN public.contrat_engagements ce ON ce.version_id = cv.id
         WHERE ct.engin = p.vehicle_id AND ce.indicateur = 'disponibilite' AND ce.periodicite IN ('jour', 'shift')
           AND cv.id = (SELECT v2.id FROM public.contrat_versions v2 WHERE v2.contrat_id = co.id AND v2.date_effet <= f.date_fiche
                         ORDER BY v2.date_effet DESC, v2.numero DESC LIMIT 1) LOOP
        IF p.periode_debut IS NULL OR p.periode_fin IS NULL OR lower(e.unite) NOT IN ('%', 'pct', 'pourcent', 'pourcentage') THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('engagement_non_evaluable', 'info',
            'Engagement « ' || e.libelle || ' » non evaluable (periode ou unite)', p.vehicle_id::text, e.seuil::text || ' ' || e.unite, NULL);
        ELSE
          v_periode := extract(epoch FROM p.periode_fin - p.periode_debut) / 3600.0;
          v_dispo := round(100 * (v_periode - coalesce(p.heures_arret, 0)) / v_periode, 1);
          IF (e.sens = 'minimum' AND v_dispo < e.seuil) OR (e.sens = 'maximum' AND v_dispo > e.seuil) THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('engagement_disponibilite', 'alerte',
              'Disponibilite hors engagement « ' || e.libelle || ' »', p.vehicle_id::text, e.sens || ' ' || e.seuil::text, v_dispo::text);
          END IF;
        END IF;
      END LOOP;
    END LOOP;

  ELSIF f.type = 'retour_atelier' THEN
    -- D-143 : FRET au gabarit unique : immobilisation, intervention Neemba,
    -- compteur, essais, signature et visa confrontes ; rien n'est corrige.
    PERFORM public.fiche_remise_service_ecarts_socle(f.id);

  ELSIF f.type = 'collecte_tickets' AND f.pesee_gabarit_version IS NOT NULL THEN
    -- D-145 : releve de pesee de l'agent KOGON : coherence des poids, ticket,
    -- camion, rotation, signature et visa ; rien n'est corrige.
    PERFORM public.fiche_pesee_agent_ecarts_socle(f.id);

  ELSIF public.fiche_est_generique(f.type) THEN
    -- D-170 : moteur generique : ecarts communs (champs obligatoires du
    -- gabarit, engin inconnu) puis ecarts propres au type ; rien n'est corrige.
    PERFORM public.fiche_generique_ecarts(f.id);

  ELSE
    -- D-140 : lignes FC au gabarit unique (v3) : index de la pompe, engin,
    -- compteur, reservoir et signature confrontes par fiche_carburant_ecarts_socle ;
    -- les lignes anterieures gardent les controles d'origine.
    IF EXISTS (SELECT 1 FROM public.fiches_carburant_lignes x WHERE x.fiche_id = f.id AND x.gabarit_version IS NOT NULL) THEN
      PERFORM public.fiche_carburant_ecarts_socle(f.id);
    END IF;
    FOR l IN SELECT x.*, v.site_id AS site_engin FROM public.fiches_carburant_lignes x
               JOIN public.vehicles v ON v.id = x.vehicle_id
              WHERE x.fiche_id = f.id AND x.gabarit_version IS NULL ORDER BY x.rang LOOP
      IF l.stockage_id IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_cuve', 'alerte', 'Distribution sans cuve source (hors registre)',
          'ligne ' || l.rang, NULL, NULL);
      END IF;
      IF NOT l.destinataire_confirme THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('destinataire_non_confirme', 'alerte', 'Reception non confirmee par le destinataire',
          'ligne ' || l.rang, NULL, NULL);
      END IF;
      IF l.index_pompe_debut IS NOT NULL AND l.index_pompe_fin IS NOT NULL
         AND abs((l.index_pompe_fin - l.index_pompe_debut) - l.litres) > 0.5 THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('index_pompe_ecart', 'alerte', 'Litres differents de l''ecart d''index de la pompe',
          'ligne ' || l.rang, (l.index_pompe_fin - l.index_pompe_debut)::text, l.litres::text);
      END IF;
      IF l.distribue_le IS NOT NULL AND (l.distribue_le AT TIME ZONE 'UTC')::date <> f.date_fiche THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('date_distribution', 'alerte', 'Distribution datee d''un autre jour que la fiche',
          'ligne ' || l.rang, f.date_fiche::text, l.distribue_le::text);
      END IF;
      IF l.site_engin IS NOT NULL AND l.site_engin <> f.site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_hors_site', 'info', 'Engin rattache a un autre site', 'ligne ' || l.rang,
          f.site_id::text, l.site_engin::text);
      END IF;
    END LOOP;
    FOR c IN SELECT x.stockage_id, sc.code, sum(x.litres) AS litres FROM public.fiches_carburant_lignes x
               JOIN public.stockages_carburant sc ON sc.id = x.stockage_id
              WHERE x.fiche_id = f.id AND x.fuel_transaction_id IS NULL GROUP BY 1, 2 LOOP
      v_solde := public.solde_stockage_carburant(c.stockage_id);
      IF v_solde IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_sans_donnees', 'info', 'Solde de la cuve inconnu (aucun inventaire valide)',
          c.code, NULL, c.litres::text);
      ELSIF v_solde < c.litres THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_insuffisant', 'alerte', 'Litres distribues superieurs au solde valide de la cuve',
          c.code, v_solde::text, c.litres::text);
      END IF;
    END LOOP;
  END IF;

  INSERT INTO public.fiches_ecarts (fiche_id, controle_no, code, gravite, libelle, objet, attendu, constate)
  SELECT f.id, v_no, x.code, x.gravite, x.libelle, x.objet, x.attendu, x.constate FROM pg_temp.ecarts_fiche x;
  GET DIAGNOSTICS n = ROW_COUNT;
  UPDATE public.fiches_terrain SET controle_no = v_no, controle_par = auth.uid(), controle_le = clock_timestamp(), nb_ecarts = n
   WHERE id = p_id;
  PERFORM public.fiche_journaliser(p_id, 'controle', f.etat, NULL,
    jsonb_build_object('controle_no', v_no, 'ecarts', n,
      'alertes', (SELECT count(*) FROM pg_temp.ecarts_fiche x WHERE x.gravite = 'alerte')));
  RETURN n;
END;
$$;

-- fiche_feuille : reprise de 20261204090000 ; en-tete relu par fiche_entete_generique.
CREATE OR REPLACE FUNCTION public.fiche_feuille(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE f public.fiches_terrain; v_module text; v_auteurs uuid[];
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_id;
  IF NOT FOUND OR NOT public.site_permis(f.site_id)
     OR NOT (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Fiche introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  v_module := public.fiche_module(f.type);
  SELECT array_agg(DISTINCT j.auteur) INTO v_auteurs FROM public.fiches_journal j
   WHERE j.fiche_id = f.id AND j.auteur IS NOT NULL
     AND j.action IN ('saisie', 'saisie_anticipee', 'correction', 'brouillon', 'fin_saisie', 'debut_saisie');
  RETURN jsonb_build_object(
    'fiche', jsonb_build_object(
      'id', f.id, 'numero', f.numero, 'type', f.type, 'module', v_module, 'date_fiche', f.date_fiche,
      'etat', f.etat, 'etat_visible', public.fiche_etat_visible(f.etat), 'version', f.version,
      'site_id', f.site_id, 'site', (SELECT s.name FROM public.sites s WHERE s.id = f.site_id),
      'shift_id', f.shift_id, 'shift', (SELECT w.display_name FROM public.work_shifts w WHERE w.id = f.shift_id),
      'shift_debut', (SELECT w.start_time FROM public.work_shifts w WHERE w.id = f.shift_id),
      'poste_id', f.poste_id, 'poste_date', (SELECT p.date_poste FROM public.postes p WHERE p.id = f.poste_id),
      'vehicle_id', f.vehicle_id, 'engin', (SELECT v.registration FROM public.vehicles v WHERE v.id = f.vehicle_id),
      'driver_id', f.driver_id, 'chauffeur', (SELECT d.name FROM public.drivers d WHERE d.id = f.driver_id),
      'agent', f.agent, 'nb_impressions', f.nb_impressions, 'imprime_le', f.imprime_le, 'note', f.note,
      'nb_ecarts', f.nb_ecarts, 'saisie_le', f.saisie_le, 'valide_le', f.valide_le,
      'motif_renvoi', (SELECT j.motif FROM public.fiches_journal j WHERE j.fiche_id = f.id AND j.action = 'renvoi_correction'
                        ORDER BY j.survenu_le DESC LIMIT 1),
      'saisie_par_moi', coalesce(auth.uid() = ANY (coalesce(v_auteurs, '{}'::uuid[])) OR f.saisie_par = auth.uid(), false),
      'peut_ecrire', public.has_module_write(v_module),
      -- D-140 : cuve source et index de la pompe (FC).
      'stockage_id', f.stockage_id,
      'cuve', (SELECT st.code || ' · ' || st.libelle FROM public.stockages_carburant st WHERE st.id = f.stockage_id),
      'index_pompe_debut', f.index_pompe_debut, 'index_pompe_fin', f.index_pompe_fin,
      -- D-143 : immobilisation d'origine et intervention Neemba liee (FRET).
      'immobilisation_id', f.immobilisation_id,
      'immobilisation_debut', (SELECT im.debut FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_cause', (SELECT im.cause FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_statut', (SELECT im.statut FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_description', (SELECT im.description FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'intervention_numero', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT concat_ws(' · ', x.numero, x.reference_demande) FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END,
      'intervention_travaux', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT concat_ws(' · ', x.description, x.rapport) FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END,
      'intervention_statut', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT x.statut FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END,
      -- D-145 : signatures relevees sur la feuille de pesee de l'agent (FCBG).
      'pesee_agent_signe', f.pesee_agent_signe, 'pesee_chef_poste', f.pesee_chef_poste, 'pesee_visa_chef', f.pesee_visa_chef,
      'pesee_gabarit_version', f.pesee_gabarit_version, 'brouillon_le', f.brouillon_le),
    -- D-145 : brouillon serveur reprenable (FCBG).
    'brouillon', CASE WHEN f.type = 'collecte_tickets' THEN f.brouillon END,
    -- D-143 : saisie de la remise en service (FRET).
    'remise', (SELECT to_jsonb(r) - ARRAY['id', 'fiche_id', 'saisi_par', 'modifie_par', 'visa_par']
                 FROM public.fiches_remise_service r WHERE r.fiche_id = f.id),
    'societe', public.document_societe(),
    'gabarit', public.fiche_gabarit(f.type),
    'generique', CASE WHEN public.fiche_est_generique(f.type) THEN jsonb_build_object(
      'entete', public.fiche_entete_generique(f),
      'lignes', coalesce((SELECT jsonb_agg(l.donnees || jsonb_build_object('rang', l.rang, 'id', l.id, 'objet_id', l.objet_id,
                  'appliquee', l.appliquee_le IS NOT NULL) ORDER BY l.rang)
                  FROM public.fiches_lignes_generiques l WHERE l.fiche_id = f.id), '[]'::jsonb)) END,
    'prevues', CASE WHEN f.type = 'rotations' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('trip_id', t.id, 'reference', t.reference, 'etat', t.etat,
               'origine', (SELECT s.name FROM public.sites s WHERE s.id = t.departure_site_id),
               'destination', (SELECT s.name FROM public.sites s WHERE s.id = t.arrival_site_id),
               'chauffeur', (SELECT d.name FROM public.drivers d WHERE d.id = t.driver_id))
             ORDER BY t.shift_sequence NULLS LAST, t.reference)
        FROM public.trips t
       WHERE t.vehicle_id = f.vehicle_id AND t.planned_date = f.date_fiche AND t.etat <> 'CANCELLED'
         AND (f.shift_id IS NULL OR t.shift_id IS NULL OR t.shift_id = f.shift_id)), '[]'::jsonb) ELSE '[]'::jsonb END,
    'lignes', CASE WHEN f.type = 'rotations' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'rang', l.rang, 'trip_id', l.trip_id,
               'reference', (SELECT t.reference FROM public.trips t WHERE t.id = l.trip_id),
               'etapes', l.etapes, 'km_depart', l.km_depart, 'km_arrivee', l.km_arrivee,
               'ticket_cbg', l.ticket_cbg, 'observations', l.observations, 'socle', public.fiche_ligne_socle(l.etapes))
             ORDER BY l.rang)
        FROM public.fiches_rotations_lignes l WHERE l.fiche_id = f.id), '[]'::jsonb)
      -- D-140 : lignes FC aux cles du gabarit (heure dans etapes, comme la FR).
      WHEN f.type = 'carburant' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'rang', l.rang, 'vehicle_id', l.vehicle_id,
               'etapes', CASE WHEN l.distribue_le IS NULL THEN '[]'::jsonb
                              ELSE jsonb_build_array(jsonb_build_object('cle', 'heure', 'quand', l.distribue_le)) END,
               'engin', coalesce(v.registration, l.engin_saisi),
               'beneficiaire', coalesce(l.destinataire_nom, d.name),
               'compteur', coalesce(l.compteur_km, l.horametre), 'litres', l.litres,
               'signature', CASE WHEN l.destinataire_confirme THEN 'oui' ELSE '' END,
               'observations', l.observations, 'socle', l.gabarit_version IS NOT NULL,
               'comptabilisee', l.fuel_transaction_id IS NOT NULL)
             ORDER BY l.rang)
        FROM public.fiches_carburant_lignes l
        LEFT JOIN public.vehicles v ON v.id = l.vehicle_id
        LEFT JOIN public.drivers d ON d.id = l.driver_id
       WHERE l.fiche_id = f.id), '[]'::jsonb)
      -- D-145 : pesees relevees par l'agent (heure dans etapes, comme la FC).
      WHEN f.type = 'collecte_tickets' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'rang', l.rang, 'vehicle_id', l.vehicle_id,
               'etapes', jsonb_build_array(jsonb_build_object('cle', 'heure', 'quand', l.pese_le)),
               'immatriculation', l.immatriculation, 'chauffeur', l.chauffeur, 'ticket', l.ticket,
               'brut', l.brut, 'tare', l.tare, 'net', l.net, 'observation', l.observation, 'anomalie', l.anomalie,
               'observations', l.observation, 'socle', true, 'releve_kogon_id', l.releve_kogon_id, 'trip_id', l.trip_id,
               'reference', (SELECT t.reference FROM public.trips t WHERE t.id = l.trip_id), 'rotation_par', l.rotation_par)
             ORDER BY l.rang)
        FROM public.fiches_pesee_lignes l WHERE l.fiche_id = f.id), '[]'::jsonb) ELSE '[]'::jsonb END,
    -- D-140 : engins du site de la fiche (aide a la saisie de l'immatriculation).
    'engins', CASE WHEN (f.type IN ('carburant', 'collecte_tickets') OR public.fiche_est_generique(f.type)) THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', v.id, 'registration', v.registration) ORDER BY v.registration)
        FROM public.vehicles v
       WHERE (v.site_id = f.site_id OR v.site_id IS NULL) AND v.status::text <> 'sold'), '[]'::jsonb) ELSE '[]'::jsonb END,
    'ecarts', coalesce((SELECT jsonb_agg(jsonb_build_object('code', e.code, 'gravite', e.gravite, 'libelle', e.libelle,
                 'objet', e.objet, 'attendu', e.attendu, 'constate', e.constate) ORDER BY e.gravite, e.code)
        FROM public.fiches_ecarts e WHERE e.fiche_id = f.id AND e.controle_no = f.controle_no), '[]'::jsonb));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_feuille(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_feuille(uuid) TO authenticated;
