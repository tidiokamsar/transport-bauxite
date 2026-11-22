/*
  # Fiches du lot B : pneus et HSE au moteur generique (D-172 ; socle D-138,
  # moteur D-170, catalogue D-144)

  Migration additive et idempotente. Aucune fonction du cycle n'est
  touchee (controler_fiche, valider_fiche, fiche_feuille,
  saisir_fiche_generique, saisir_ligne_fiche) : chaque fiche passe par le
  registre fiches_types_generiques.

  1. FPN (intervention_pneumatique, module maintenance, ecran Pneus) :
     une feuille par engin, une ligne par position (position, numero du
     pneu lu, sculpture exterieure, centre, interieure, pression,
     temperature si mesuree, constat et sa gravite, recommandation) ;
     heure, compteur et inspecteur en tete. Ligne appliquee a la
     validation par inspecter_pneu_detail (20261201100000). Positions de
     la configuration de l'engin preremplies sur la feuille par
     fiche_pneus_positions ; sans configuration, lignes libres ; une
     configuration par defaut (D-141, a verifier) est signalee comme telle.
  2. FPM (mouvement_pneu, nouveau au registre, module maintenance, ecran
     Pneus) : une ligne par mouvement, appliquee par la fonction metier du
     mouvement (20261121230000 et 20261116210000) : monter_pneu,
     demonter_pneu, permuter_pneu, envoyer_pneu_intervention (rechapage),
     reformer_pneu (rebut). Position deja occupee : refusee par
     monter_pneu, signalee au controle.
  3. FEV (evenement) et FACC (accident), module reports, ecran Incidents
     (HSE) : un incident HSE par ligne (FEV) ou par fiche (FACC, formulaire
     a un seul objet) par declarer_incident (20261120102000). Gravite parmi
     incident_severity, sans valeur par defaut. Les evenements
     operationnels D-159 (20261203110000) ne sont ni lus pour ecrire ni
     modifies : le controle signale un evenement tablette proche, a
     rattacher par sa qualification (rattacher_evenement), jamais duplique.
  4. Gabarits : nouvelle version de chaque modele (version max + 1, circuit
     recopie), ancienne version laissee telle quelle.
  5. Catalogue : FPN, FPM, FEV, FACC operationnelles.
*/

-- =====================================================================
-- 1. Aides communes
-- =====================================================================
-- Pneu lu sur la feuille : code SIGTB (PN-NNNNNN), numero de serie ou
-- numero saisi a l'entree. NULL si vide ou inconnu (le controle le dit).
CREATE OR REPLACE FUNCTION public.fiche_pneu_lu(p_valeur text)
RETURNS uuid LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT t.id FROM public.tires t
   WHERE nullif(btrim(coalesce(p_valeur, '')), '') IS NOT NULL
     AND t.tire_number NOT LIKE '%-ANNULE-%'
     AND (t.code_sigtb = upper(btrim(p_valeur))
          OR upper(btrim(t.numero_serie)) = upper(btrim(p_valeur))
          OR upper(btrim(t.tire_number)) = upper(btrim(p_valeur)))
   ORDER BY (t.code_sigtb = upper(btrim(p_valeur))) DESC, (upper(btrim(t.numero_serie)) = upper(btrim(p_valeur))) DESC NULLS LAST
   LIMIT 1;
$$;

-- Meme lecture, a la validation : inconnu = erreur (rien n'est cree).
CREATE OR REPLACE FUNCTION public.fiche_val_pneu(p_ligne jsonb, p_cle text DEFAULT 'pneu')
RETURNS uuid LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE v text := public.fiche_val_texte(p_ligne, p_cle); v_id uuid;
BEGIN
  IF v IS NULL THEN RETURN NULL; END IF;
  v_id := public.fiche_pneu_lu(v);
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'Pneu « % » inconnu de SIGTB (code SIGTB ou numero de serie)', v USING ERRCODE = '22023';
  END IF;
  RETURN v_id;
END;
$$;

-- En-tete saisi au gabarit (section « releves »). saisir_fiche_generique
-- (D-170) l'ajoute a fiches_terrain.contenu, qui vaut une liste ('[]' par
-- defaut) et non un objet : on lit l'objet, sinon le dernier element de la
-- liste qui porte un en-tete.
CREATE OR REPLACE FUNCTION public.fiche_entete_generique(p_fiche public.fiches_terrain)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT coalesce(CASE jsonb_typeof(p_fiche.contenu)
    WHEN 'object' THEN p_fiche.contenu -> 'entete'
    WHEN 'array' THEN (SELECT e -> 'entete' FROM jsonb_array_elements(p_fiche.contenu) WITH ORDINALITY AS x(e, n)
                        WHERE jsonb_typeof(e) = 'object' AND e ? 'entete' ORDER BY n DESC LIMIT 1) END, '{}'::jsonb);
$$;

CREATE OR REPLACE FUNCTION public.fiche_libelle_etat_pneu(p_etat text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p_etat WHEN 'active' THEN 'monte' WHEN 'stored' THEN 'en stock' WHEN 'damaged' THEN 'a decider'
                     WHEN 'retired' THEN 'reforme' WHEN 'en_intervention' THEN 'en intervention' ELSE p_etat END;
$$;

DO $$
DECLARE fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY['fiche_pneu_lu(text)', 'fiche_val_pneu(jsonb, text)', 'fiche_libelle_etat_pneu(text)',
                            'fiche_entete_generique(public.fiches_terrain)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated, service_role', fn);
  END LOOP;
END $$;

-- =====================================================================
-- 2. FPN : inspection pneumatique
-- =====================================================================
-- Positions de la configuration de l'engin de la fiche, pour preremplir la
-- feuille (geste 1). Aucun numero de pneu prerempli : il est lu sur le pneu.
CREATE OR REPLACE FUNCTION public.fiche_pneus_positions(p_fiche_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE f public.fiches_terrain; c public.pneus_configurations; v_conf uuid;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  IF NOT FOUND OR NOT public.site_permis(f.site_id)
     OR NOT (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Fiche introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF f.type <> 'intervention_pneumatique' OR f.vehicle_id IS NULL THEN
    RETURN jsonb_build_object('lignes', '[]'::jsonb, 'note', NULL);
  END IF;
  v_conf := public.configuration_pneus_engin(f.vehicle_id);
  IF v_conf IS NULL THEN
    RETURN jsonb_build_object('lignes', '[]'::jsonb,
      'note', 'Aucune configuration de positions pour le modele de cet engin : positions a ecrire a la main.');
  END IF;
  SELECT * INTO c FROM public.pneus_configurations WHERE id = v_conf;
  RETURN jsonb_build_object(
    'lignes', coalesce((SELECT jsonb_agg(jsonb_build_object('position', p.code) ORDER BY p.ordre NULLS LAST, p.code)
                          FROM public.pneus_configuration_positions p
                         WHERE p.configuration_id = v_conf AND p.actif AND NOT p.secours), '[]'::jsonb),
    'note', 'Positions de la configuration ' || c.code
            || CASE WHEN c.a_verifier THEN ' : configuration par defaut a verifier (D-141), non confirmee par le proprietaire.' ELSE '.' END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_pneus_positions(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_pneus_positions(uuid) TO authenticated;

-- Ligne FPN : une position de l'engin de la fiche. Le pneu est celui lu ;
-- s'il n'est pas lu, celui que SIGTB sait monte a la position.
CREATE OR REPLACE FUNCTION public.fiche_ligne_intervention_pneumatique(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_entete jsonb := public.fiche_entete_generique(p_fiche);
  v_pos text := public.normaliser_position_pneu(l ->> 'position');
  v_tire uuid; v_quand timestamptz; v_mesures jsonb; v_constats jsonb; v_grav text; v_constat text;
  v_pression numeric := public.fiche_val_num(l, 'pression');
  v_temp numeric := public.fiche_val_num(l, 'temperature');
  v_reco text := lower(public.fiche_val_texte(l, 'recommandation'));
BEGIN
  IF p_fiche.vehicle_id IS NULL THEN
    RAISE EXCEPTION 'Fiche d''inspection sans engin : une feuille par engin' USING ERRCODE = '22023';
  END IF;
  v_quand := public.fiche_val_instant(p_fiche.date_fiche, v_entete, 'heure');
  IF v_quand IS NULL THEN
    RAISE EXCEPTION 'Heure de l''inspection non relevee sur la feuille' USING ERRCODE = '22023';
  END IF;
  v_tire := public.fiche_val_pneu(l, 'pneu');
  IF v_tire IS NULL AND v_pos IS NOT NULL THEN
    SELECT t.id INTO v_tire FROM public.tires t
     WHERE t.vehicle_id = p_fiche.vehicle_id AND t."position" = v_pos AND t.status = 'active';
  END IF;
  IF v_tire IS NULL THEN
    RAISE EXCEPTION 'Pneu non identifie (numero non lu, aucun pneu monte connu a la position %)', coalesce(v_pos, '?')
      USING ERRCODE = '22023';
  END IF;
  v_mesures := jsonb_strip_nulls(jsonb_build_object('EXT', public.fiche_val_num(l, 'sculpture_ext'),
    'CENTRE', public.fiche_val_num(l, 'sculpture_centre'), 'INT', public.fiche_val_num(l, 'sculpture_int')));
  IF v_mesures = '{}'::jsonb THEN v_mesures := NULL; END IF;
  v_constat := public.fiche_val_texte(l, 'constat');
  v_grav := lower(public.fiche_val_texte(l, 'gravite_constat'));
  IF v_constat IS NOT NULL THEN
    IF v_grav IS NULL THEN
      RAISE EXCEPTION 'Constat « % » sans gravite (info, majeur ou critique)', v_constat USING ERRCODE = '22023';
    END IF;
    v_constats := jsonb_build_array(jsonb_build_object('code', upper(left(v_constat, 60)), 'gravite', v_grav, 'libelle', v_constat));
  END IF;
  RETURN public.inspecter_pneu_detail(v_tire, v_quand,
    CASE WHEN v_mesures IS NOT NULL OR v_pression IS NOT NULL OR v_temp IS NOT NULL THEN 'mesure' ELSE 'observation' END,
    v_mesures, v_pression, v_temp, v_constats, v_reco, public.fiche_val_num(v_entete, 'compteur'),
    concat_ws(' ; ', 'Fiche ' || p_fiche.numero, 'position ' || v_pos, 'inspecteur ' || public.fiche_val_texte(v_entete, 'inspecteur')),
    p_fiche.numero || '-' || v_tire::text);
END;
$$;

-- Ecarts FPN : confrontes a ce que SIGTB sait des pneus de l'engin ;
-- rien n'est corrige.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_intervention_pneumatique(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_lignes_generiques; t public.tires; m public.tires; p record;
  v_entete jsonb; v_conf uuid; v_pos text; v_lu text; v_tire uuid; v_obj text; v_quand timestamptz;
  v_vus uuid[] := '{}'; v_pos_vues text[] := '{}'; v_min numeric; v_pression numeric; v_temp numeric; v_seuil numeric;
  v_defaut boolean; v_grav text; v_reco text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  v_entete := public.fiche_entete_generique(f);
  IF f.vehicle_id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('fiche_sans_engin', 'alerte',
      'Fiche sans engin (une feuille par engin) : la validation sera refusee', f.numero, NULL, NULL);
  END IF;
  BEGIN
    v_quand := public.fiche_val_instant(f.date_fiche, v_entete, 'heure');
    IF v_quand IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_absente', 'alerte',
        'Heure de l''inspection non relevee : la validation sera refusee', f.numero, NULL, NULL);
    ELSIF v_quand > now() + interval '5 minutes' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_future', 'alerte', 'Heure de l''inspection dans le futur', f.numero, NULL, v_quand::text);
    END IF;
  EXCEPTION WHEN others THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure de l''inspection illisible (HH:MM)', f.numero, NULL, v_entete ->> 'heure');
  END;
  BEGIN
    PERFORM public.fiche_val_num(v_entete, 'compteur');
  EXCEPTION WHEN others THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('compteur_illisible', 'alerte', 'Compteur illisible', f.numero, NULL, v_entete ->> 'compteur');
  END;
  v_conf := CASE WHEN f.vehicle_id IS NOT NULL THEN public.configuration_pneus_engin(f.vehicle_id) END;
  v_defaut := EXISTS (SELECT 1 FROM public.pneus_seuils s WHERE s.actif AND s.a_verifier);
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_obj := 'pneu ' || l.rang;
    v_pos := public.normaliser_position_pneu(l.donnees ->> 'position');
    v_lu := public.fiche_val_texte(l.donnees, 'pneu');
    m := NULL;
    IF v_pos IS NOT NULL AND f.vehicle_id IS NOT NULL THEN
      SELECT * INTO m FROM public.tires x WHERE x.vehicle_id = f.vehicle_id AND x."position" = v_pos AND x.status = 'active' LIMIT 1;
    END IF;
    v_tire := public.fiche_pneu_lu(v_lu);
    IF v_lu IS NOT NULL AND v_tire IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_inconnu', 'alerte', 'Pneu inconnu de SIGTB : la validation sera refusee', v_obj, NULL, v_lu);
    ELSIF v_lu IS NULL AND m.id IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_non_identifie', 'alerte',
        'Numero du pneu non lu et aucun pneu monte connu a cette position : la validation sera refusee', v_obj, NULL, v_pos);
    ELSIF v_lu IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_par_position', 'info',
        'Numero du pneu non lu : pneu pris au montage connu de SIGTB', v_obj, m.code_sigtb, NULL);
    ELSIF m.id IS DISTINCT FROM v_tire THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_position_differente', 'alerte',
        'Pneu lu different du pneu monte connu de SIGTB a cette position', v_obj || ' (' || coalesce(v_pos, 'sans position') || ')',
        coalesce(m.code_sigtb, 'aucun pneu monte'), v_lu);
    END IF;
    v_tire := coalesce(v_tire, CASE WHEN v_lu IS NULL THEN m.id END);
    IF v_tire IS NOT NULL THEN
      IF v_tire = ANY (v_vus) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_en_double', 'alerte', 'Meme pneu inspecte sur deux lignes', v_obj, NULL, v_lu);
      END IF;
      v_vus := v_vus || v_tire;
      SELECT * INTO t FROM public.tires WHERE id = v_tire;
      IF t.status IN ('retired', 'en_intervention') THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_non_inspectable', 'alerte',
          'Pneu reforme ou en intervention : inspection refusee a la validation', v_obj, NULL, public.fiche_libelle_etat_pneu(t.status));
      END IF;
    END IF;
    -- Position absente : signalee par les ecarts communs (champ obligatoire).
    IF v_pos IS NOT NULL THEN
      IF v_pos = ANY (v_pos_vues) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('position_en_double', 'alerte', 'Meme position sur deux lignes', v_obj, NULL, v_pos);
      END IF;
      v_pos_vues := v_pos_vues || v_pos;
      IF v_conf IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pneus_configuration_positions x
                                             WHERE x.configuration_id = v_conf AND x.code = v_pos AND x.actif) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('position_hors_configuration', 'info',
          'Position absente de la configuration de l''engin', v_obj, NULL, v_pos);
      END IF;
    END IF;
    BEGIN
      v_min := least(public.fiche_val_num(l.donnees, 'sculpture_ext'), public.fiche_val_num(l.donnees, 'sculpture_centre'),
                     public.fiche_val_num(l.donnees, 'sculpture_int'));
      v_pression := public.fiche_val_num(l.donnees, 'pression');
      v_temp := public.fiche_val_num(l.donnees, 'temperature');
    EXCEPTION WHEN others THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('valeur_illisible', 'alerte', SQLERRM, v_obj, NULL, NULL);
      CONTINUE;
    END;
    v_grav := lower(public.fiche_val_texte(l.donnees, 'gravite_constat'));
    v_reco := lower(public.fiche_val_texte(l.donnees, 'recommandation'));
    IF v_min IS NULL AND v_pression IS NULL AND v_temp IS NULL AND public.fiche_val_texte(l.donnees, 'constat') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('inspection_vide', 'alerte', 'Ni mesure ni constat : la validation sera refusee', v_obj, NULL, NULL);
    END IF;
    IF v_min IS NOT NULL AND v_min < 0 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('sculpture_negative', 'alerte', 'Profondeur de sculpture negative', v_obj, NULL, v_min::text);
    END IF;
    IF v_pression IS NOT NULL AND v_pression <= 0 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pression_invalide', 'alerte', 'Pression nulle ou negative', v_obj, NULL, v_pression::text);
    END IF;
    IF public.fiche_val_texte(l.donnees, 'constat') IS NOT NULL AND (v_grav IS NULL OR v_grav NOT IN ('info', 'majeur', 'critique')) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('constat_sans_gravite', 'alerte',
        'Constat sans gravite (info, majeur ou critique) : la validation sera refusee', v_obj, NULL, l.donnees ->> 'constat');
    ELSIF v_grav = 'critique' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('defaut_critique', 'info',
        'Defaut critique : une proposition d''immobilisation sera ouverte a la validation (decision humaine)', v_obj, NULL, l.donnees ->> 'constat');
    END IF;
    IF v_reco IS NOT NULL AND v_reco NOT IN ('aucune', 'surveiller', 'permuter', 'demonter', 'reparer', 'rechaper', 'reformer', 'immobiliser') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('recommandation_inconnue', 'alerte', 'Recommandation hors liste', v_obj, NULL, v_reco);
    END IF;
    IF v_tire IS NOT NULL AND v_min IS NOT NULL THEN
      SELECT s.profondeur_min_mm INTO v_seuil FROM public.seuils_pneu(v_tire) s;
      IF v_seuil IS NOT NULL AND v_min < v_seuil THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('sculpture_sous_seuil', 'info',
          'Sculpture sous le seuil de remplacement' || CASE WHEN v_defaut THEN ' (seuil par defaut a verifier, D-141)' ELSE '' END,
          v_obj, '>= ' || v_seuil::text || ' mm', v_min::text || ' mm');
      END IF;
    END IF;
  END LOOP;
  IF v_conf IS NOT NULL THEN
    FOR p IN SELECT x.code FROM public.pneus_configuration_positions x
              WHERE x.configuration_id = v_conf AND x.actif AND NOT x.secours AND x.code <> ALL (v_pos_vues)
              ORDER BY x.ordre NULLS LAST, x.code LOOP
      INSERT INTO pg_temp.ecarts_fiche VALUES ('position_non_inspectee', 'info', 'Position de la configuration non inspectee', p.code, NULL, NULL);
    END LOOP;
  END IF;
END;
$$;

-- =====================================================================
-- 3. FPM : mouvement de pneu
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ligne_mouvement_pneu(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_mvt text := lower(public.fiche_val_texte(l, 'mouvement'));
  v_tire uuid := public.fiche_val_pneu(l, 'pneu');
  v_quand timestamptz := public.fiche_val_instant(p_fiche.date_fiche, l, 'heure');
  v_pos text := public.normaliser_position_pneu(l ->> 'position');
  v_km numeric := public.fiche_val_num(l, 'compteur');
  v_prof numeric := public.fiche_val_num(l, 'sculpture');
  v_motif text := public.fiche_val_texte(l, 'motif');
  v_etat text := lower(public.fiche_val_texte(l, 'etat_demontage'));
  v_engin uuid; t public.tires; v_cle text; v_id uuid;
  v_note text := 'Fiche ' || p_fiche.numero;
BEGIN
  IF v_tire IS NULL THEN RAISE EXCEPTION 'Numero du pneu requis' USING ERRCODE = '22023'; END IF;
  IF v_quand IS NULL THEN RAISE EXCEPTION 'Heure du mouvement requise' USING ERRCODE = '22023'; END IF;
  IF v_mvt IS NULL OR v_mvt NOT IN ('montage', 'demontage', 'permutation', 'rechapage', 'rebut') THEN
    RAISE EXCEPTION 'Mouvement : montage, demontage, permutation, rechapage ou rebut' USING ERRCODE = '22023';
  END IF;
  v_cle := p_fiche.numero || '-' || v_mvt || '-' || v_tire::text || '-' || extract(epoch FROM v_quand)::bigint::text;
  SELECT * INTO t FROM public.tires WHERE id = v_tire;
  -- Engin lu : celui de la ligne, sinon celui de la fiche.
  v_engin := public.fiche_val_engin(p_fiche, l, 'engin');
  IF v_mvt IN ('demontage', 'permutation') AND public.fiche_val_texte(l, 'engin') IS NOT NULL
     AND v_engin IS DISTINCT FROM t.vehicle_id THEN
    RAISE EXCEPTION 'Pneu % monte sur un autre engin que celui de la fiche : renvoyer la fiche a corriger', t.code_sigtb
      USING ERRCODE = '22023';
  END IF;
  IF v_mvt = 'montage' THEN
    IF v_engin IS NULL THEN RAISE EXCEPTION 'Engin du montage requis' USING ERRCODE = '22023'; END IF;
    RETURN public.monter_pneu(v_tire, v_engin, v_pos, v_quand, v_km, v_prof, NULL,
      concat_ws(' ; ', v_note, v_motif), v_cle);
  ELSIF v_mvt = 'demontage' THEN
    RETURN public.demonter_pneu(v_tire, v_motif,
      CASE v_etat WHEN 'reutilisable' THEN 'stored' WHEN 'a_decider' THEN 'damaged' END,
      p_fiche.site_id, v_quand, v_km, v_prof, v_note, v_cle);
  ELSIF v_mvt = 'permutation' THEN
    RETURN public.permuter_pneu(v_tire, v_pos, v_quand, v_km, concat_ws(' ; ', v_motif, v_note));
  ELSIF v_mvt = 'rechapage' THEN
    v_id := public.envoyer_pneu_intervention(v_tire, 'rechapage', public.fiche_val_texte(l, 'prestataire'), v_quand,
      NULL, NULL, NULL, NULL, concat_ws(' ; ', v_note, v_motif), v_cle);
    RETURN (SELECT i.envoi_operation_id FROM public.pneus_interventions i WHERE i.id = v_id);
  END IF;
  RETURN public.reformer_pneu(v_tire, concat_ws(' ; ', v_motif, v_note), v_quand);
END;
$$;

-- Ecarts FPM : chaque ligne est confrontee a l'etat du pneu, tel qu'il
-- resulte de SIGTB et des lignes precedentes de la fiche (ordre des
-- numeros, celui de l'application) ; rien n'est corrige.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_mouvement_pneu(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_lignes_generiques; t public.tires;
  v_obj text; v_mvt text; v_lu text; v_tire uuid; v_quand timestamptz; v_prec timestamptz; v_dernier timestamptz;
  v_engin uuid; v_pos text; v_cle text; v_occupant uuid; v_autre jsonb; v_etat_dem text;
  v_etats jsonb := '{}'::jsonb; v_occ jsonb := '{}'::jsonb; e jsonb;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_obj := 'mouvement ' || l.rang;
    v_mvt := lower(public.fiche_val_texte(l.donnees, 'mouvement'));
    IF v_mvt IS NOT NULL AND v_mvt NOT IN ('montage', 'demontage', 'permutation', 'rechapage', 'rebut') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('mouvement_inconnu', 'alerte', 'Mouvement hors liste', v_obj, NULL, v_mvt);
      CONTINUE;
    END IF;
    v_lu := public.fiche_val_texte(l.donnees, 'pneu');
    v_tire := public.fiche_pneu_lu(v_lu);
    IF v_tire IS NULL THEN
      IF v_lu IS NOT NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_inconnu', 'alerte', 'Pneu inconnu de SIGTB : la validation sera refusee', v_obj, NULL, v_lu);
      END IF;
      CONTINUE;
    END IF;
    BEGIN
      v_quand := public.fiche_val_instant(f.date_fiche, l.donnees, 'heure');
    EXCEPTION WHEN others THEN
      v_quand := NULL;
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure illisible (HH:MM)', v_obj, NULL, l.donnees ->> 'heure');
    END;
    IF v_quand > now() + interval '5 minutes' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_future', 'alerte', 'Heure du mouvement dans le futur', v_obj, NULL, v_quand::text);
    END IF;
    IF v_quand IS NOT NULL AND v_prec IS NOT NULL AND v_quand < v_prec THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ordre_chronologique', 'alerte',
        'Ligne anterieure a la precedente : les lignes sont appliquees dans l''ordre des numeros', v_obj, v_prec::text, v_quand::text);
    END IF;
    v_prec := greatest(v_prec, v_quand);
    IF NOT v_etats ? v_tire::text THEN
      SELECT * INTO t FROM public.tires WHERE id = v_tire;
      SELECT max(o.effectue_le) INTO v_dernier FROM public.v_pneus_operations_effectives o WHERE o.tire_id = v_tire;
      IF v_quand IS NOT NULL AND v_dernier IS NOT NULL AND v_quand < v_dernier THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('anterieur_derniere_operation', 'alerte',
          'Mouvement anterieur a la derniere operation connue du pneu : refuse a la validation', v_obj, v_dernier::text, v_quand::text);
      END IF;
      v_etats := v_etats || jsonb_build_object(v_tire::text, jsonb_build_object('s', t.status, 'v', t.vehicle_id, 'p', t."position", 'c', t.code_sigtb));
    END IF;
    e := v_etats -> v_tire::text;
    BEGIN
      v_engin := public.fiche_val_engin(f, l.donnees, 'engin');
    EXCEPTION WHEN others THEN
      v_engin := NULL;  -- engin inconnu : deja signale par les ecarts communs
    END;
    v_pos := public.normaliser_position_pneu(l.donnees ->> 'position');
    IF v_mvt IN ('demontage', 'permutation') AND e ->> 's' = 'active' AND public.fiche_val_texte(l.donnees, 'engin') IS NOT NULL
       AND v_engin IS DISTINCT FROM (e ->> 'v')::uuid THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_different', 'alerte', 'Pneu monte sur un autre engin que celui ecrit : refuse a la validation',
        v_obj, (SELECT ve.registration FROM public.vehicles ve WHERE ve.id = (e ->> 'v')::uuid), l.donnees ->> 'engin');
    END IF;
    IF v_mvt = 'montage' THEN
      IF e ->> 's' <> 'stored' THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_non_montable', 'alerte', 'Seul un pneu en stock et reutilisable se monte',
          v_obj, 'en stock', public.fiche_libelle_etat_pneu(e ->> 's'));
      END IF;
      IF v_engin IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('montage_sans_engin', 'alerte', 'Engin du montage non ecrit', v_obj, NULL, NULL);
      END IF;
      IF v_pos IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('montage_sans_position', 'alerte', 'Position du montage non ecrite', v_obj, NULL, NULL);
      END IF;
      IF v_engin IS NOT NULL AND v_pos IS NOT NULL THEN
        v_cle := v_engin::text || '|' || v_pos;
        IF v_occ ? v_cle THEN
          v_occupant := nullif(v_occ ->> v_cle, '')::uuid;
        ELSE
          SELECT x.id INTO v_occupant FROM public.tires x WHERE x.vehicle_id = v_engin AND x."position" = v_pos AND x.status = 'active'
             AND NOT v_etats ? x.id::text LIMIT 1;
        END IF;
        IF v_occupant IS NOT NULL AND v_occupant <> v_tire THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('position_occupee', 'alerte',
            'Position deja occupee sur cet engin : le montage sera refuse a la validation', v_obj,
            (SELECT x.code_sigtb FROM public.tires x WHERE x.id = v_occupant), v_pos);
        END IF;
        v_occ := v_occ || jsonb_build_object(v_cle, v_tire::text);
        e := e || jsonb_build_object('s', 'active', 'v', v_engin, 'p', v_pos);
      END IF;
    ELSIF v_mvt = 'demontage' THEN
      v_etat_dem := lower(public.fiche_val_texte(l.donnees, 'etat_demontage'));
      IF e ->> 's' <> 'active' THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_non_monte', 'alerte', 'Pneu non monte : demontage refuse a la validation',
          v_obj, 'monte', public.fiche_libelle_etat_pneu(e ->> 's'));
      END IF;
      IF v_etat_dem IS NULL OR v_etat_dem NOT IN ('reutilisable', 'a_decider') THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('etat_demontage_absent', 'alerte', 'Etat au demontage non coche (reutilisable ou a decider)', v_obj, NULL, v_etat_dem);
      END IF;
      IF public.fiche_val_texte(l.donnees, 'motif') IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('motif_absent', 'alerte', 'Motif du demontage non ecrit', v_obj, NULL, NULL);
      END IF;
      IF e ->> 's' = 'active' THEN
        v_occ := v_occ || jsonb_build_object((e ->> 'v') || '|' || (e ->> 'p'), '');
      END IF;
      e := e || jsonb_build_object('s', CASE WHEN v_etat_dem = 'reutilisable' THEN 'stored' ELSE 'damaged' END, 'v', NULL, 'p', NULL);
    ELSIF v_mvt = 'permutation' THEN
      IF e ->> 's' <> 'active' THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_non_monte', 'alerte', 'Pneu non monte : permutation refusee a la validation',
          v_obj, 'monte', public.fiche_libelle_etat_pneu(e ->> 's'));
      ELSIF v_pos IS NULL OR v_pos = e ->> 'p' THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('nouvelle_position_absente', 'alerte', 'Nouvelle position non ecrite', v_obj, e ->> 'p', v_pos);
      ELSE
        -- Le pneu present a la nouvelle position prend l'ancienne (echange, comme permuter_pneu).
        v_cle := (e ->> 'v') || '|' || v_pos;
        IF v_occ ? v_cle THEN
          v_occupant := nullif(v_occ ->> v_cle, '')::uuid;
        ELSE
          SELECT x.id INTO v_occupant FROM public.tires x WHERE x.vehicle_id = (e ->> 'v')::uuid AND x."position" = v_pos
             AND x.status = 'active' AND NOT v_etats ? x.id::text LIMIT 1;
        END IF;
        v_occ := v_occ || jsonb_build_object((e ->> 'v') || '|' || (e ->> 'p'), coalesce(v_occupant::text, ''), v_cle, v_tire::text);
        IF v_occupant IS NOT NULL THEN
          v_autre := coalesce(v_etats -> v_occupant::text, jsonb_build_object('s', 'active', 'v', e ->> 'v'));
          v_etats := v_etats || jsonb_build_object(v_occupant::text, v_autre || jsonb_build_object('p', e ->> 'p'));
        END IF;
        e := e || jsonb_build_object('p', v_pos);
      END IF;
    ELSIF v_mvt = 'rechapage' THEN
      IF e ->> 's' NOT IN ('stored', 'damaged') THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_non_demonte', 'alerte', 'Seul un pneu demonte part au rechapage',
          v_obj, 'en stock ou a decider', public.fiche_libelle_etat_pneu(e ->> 's'));
      END IF;
      IF public.fiche_val_texte(l.donnees, 'prestataire') IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('prestataire_absent', 'alerte', 'Rechapeur non ecrit', v_obj, NULL, NULL);
      END IF;
      SELECT * INTO t FROM public.tires WHERE id = v_tire;
      IF EXISTS (SELECT 1 FROM public.pneus_criteres_rechapage c
                  WHERE c.actif
                    AND (c.dimension IS NULL OR c.dimension = public.normaliser_dimension_pneu(t.dimension))
                    AND (c.marque IS NULL OR c.marque = public.normaliser_texte_pneu(t.brand))
                    AND (c.modele IS NULL OR c.modele = public.normaliser_texte_pneu(t.model))) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('criteres_rechapage', 'alerte',
          'Criteres d''acceptation du rechapage applicables : non portes par la feuille, l''envoi se fait depuis Pneus (Envoyer en intervention) ; la validation de cette ligne sera refusee',
          v_obj, NULL, NULL);
      END IF;
      e := e || jsonb_build_object('s', 'en_intervention');
    ELSIF v_mvt = 'rebut' THEN
      IF e ->> 's' NOT IN ('stored', 'damaged') THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('pneu_non_demonte', 'alerte', 'Demonter le pneu avant de le mettre au rebut',
          v_obj, 'en stock ou a decider', public.fiche_libelle_etat_pneu(e ->> 's'));
      END IF;
      IF public.fiche_val_texte(l.donnees, 'motif') IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('motif_absent', 'alerte', 'Motif du rebut non ecrit', v_obj, NULL, NULL);
      END IF;
      e := e || jsonb_build_object('s', 'retired');
    END IF;
    v_etats := v_etats || jsonb_build_object(v_tire::text, e);
  END LOOP;
END;
$$;

-- =====================================================================
-- 4. FEV et FACC : incidents HSE
-- =====================================================================
-- Ecarts d'une ligne d'incident (FEV et FACC). Rapprochement avec le
-- registre des incidents et avec les evenements operationnels D-159
-- (lecture seule) : un doublon possible est signale, jamais fusionne.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_ligne_incident(p_fiche public.fiches_terrain, p_objet text, l jsonb, p_cle_quand text)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_quand timestamptz; v_engin uuid; v_site_engin uuid; v_grav text := lower(public.fiche_val_texte(l, 'gravite')); v_num text;
BEGIN
  IF v_grav IS NOT NULL AND NOT (v_grav = ANY (enum_range(NULL::public.incident_severity)::text[])) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('gravite_inconnue', 'alerte', 'Gravite hors liste', p_objet, NULL, v_grav);
  END IF;
  BEGIN
    v_quand := public.fiche_val_instant(p_fiche.date_fiche, l, p_cle_quand);
  EXCEPTION WHEN others THEN
    v_quand := NULL;
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure illisible', p_objet, NULL, l ->> p_cle_quand);
  END;
  IF v_quand > now() + interval '5 minutes' THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_future', 'alerte', 'Heure dans le futur : declaration refusee a la validation', p_objet, NULL, v_quand::text);
  ELSIF v_quand IS NOT NULL AND (v_quand AT TIME ZONE 'UTC')::date <> p_fiche.date_fiche THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('date_differente', 'info', 'Date differente de celle de la fiche', p_objet,
      p_fiche.date_fiche::text, v_quand::text);
  END IF;
  BEGIN
    v_engin := public.fiche_val_engin(p_fiche, l, 'engin');
  EXCEPTION WHEN others THEN
    v_engin := NULL;  -- engin inconnu : deja signale par les ecarts communs
  END;
  IF v_engin IS NOT NULL THEN
    SELECT ve.site_id INTO v_site_engin FROM public.vehicles ve WHERE ve.id = v_engin;
    IF v_site_engin IS NOT NULL AND v_site_engin <> p_fiche.site_id THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_autre_site', 'alerte',
        'Engin rattache a un autre site que la fiche : declaration refusee a la validation', p_objet, NULL, l ->> 'engin');
    END IF;
  END IF;
  IF public.fiche_val_texte(l, 'chauffeur') IS NOT NULL AND public.fiche_val_chauffeur(p_fiche, l, 'chauffeur') IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('chauffeur_non_reconnu', 'info',
      'Chauffeur non reconnu : nom conserve sur la fiche, incident sans chauffeur rattache', p_objet, NULL, l ->> 'chauffeur');
  END IF;
  IF v_engin IS NOT NULL AND v_quand IS NOT NULL THEN
    SELECT i.numero INTO v_num FROM public.incidents i
     WHERE i.vehicle_id = v_engin AND abs(extract(epoch FROM i.incident_time - v_quand)) <= 7200
     ORDER BY abs(extract(epoch FROM i.incident_time - v_quand)) LIMIT 1;
    IF v_num IS NOT NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('incident_proche', 'info',
        'Incident deja declare pour cet engin a moins de deux heures : verifier un doublon', p_objet, v_num, NULL);
    END IF;
    IF EXISTS (SELECT 1 FROM public.evenements_operationnels e
                WHERE e.vehicle_id = v_engin AND e.objet_id IS NULL AND e.statut IN ('a_qualifier', 'qualifie', 'non_requise')
                  AND e.type IN ('accident', 'anomalie', 'panne', 'observation')
                  AND abs(extract(epoch FROM coalesce(e.capture_le, e.recu_le) - v_quand)) <= 7200) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('evenement_terrain_proche', 'info',
        'Evenement declare depuis la tablette pour cet engin : apres validation, le rattacher a l''incident cree lors de sa qualification, sans le redeclarer',
        p_objet, NULL, NULL);
    END IF;
  END IF;
END;
$$;

-- FEV : un incident par ligne. Categories du catalogue (D-144) vers les
-- types d'incident (correspondance D-170 conservee).
CREATE OR REPLACE FUNCTION public.fiche_ligne_evenement(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_cat text := lower(coalesce(public.fiche_val_texte(l, 'categorie'), ''));
  v_grav text := lower(public.fiche_val_texte(l, 'gravite'));
BEGIN
  IF v_cat NOT IN ('securite', 'incident', 'environnement', 'observation') THEN
    RAISE EXCEPTION 'Categorie requise : securite, incident, environnement ou observation' USING ERRCODE = '22023';
  END IF;
  IF v_grav IS NULL THEN RAISE EXCEPTION 'Gravite requise (aucune valeur par defaut)' USING ERRCODE = '22023'; END IF;
  RETURN public.declarer_incident(
    CASE v_cat WHEN 'securite' THEN 'securite' WHEN 'incident' THEN 'materiel' WHEN 'environnement' THEN 'environnement' ELSE 'autre' END,
    v_grav::public.incident_severity,
    concat_ws(E'\n', public.fiche_val_texte(l, 'description'),
      'Mesure immediate : ' || public.fiche_val_texte(l, 'mesure'),
      'Chauffeur ecrit : ' || CASE WHEN public.fiche_val_chauffeur(p_fiche, l, 'chauffeur') IS NULL THEN public.fiche_val_texte(l, 'chauffeur') END,
      '(Fiche ' || p_fiche.numero || ')'),
    public.fiche_val_instant(p_fiche.date_fiche, l, 'heure'),
    public.fiche_val_engin(p_fiche, l, 'engin'), public.fiche_val_chauffeur(p_fiche, l, 'chauffeur'), NULL, p_fiche.site_id,
    public.fiche_val_texte(l, 'lieu'));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_evenement(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE f public.fiches_terrain; l public.fiches_lignes_generiques; v_cat text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_cat := lower(public.fiche_val_texte(l.donnees, 'categorie'));
    IF v_cat IS NOT NULL AND v_cat NOT IN ('securite', 'incident', 'environnement', 'observation') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('categorie_inconnue', 'alerte', 'Categorie hors liste', 'evenement ' || l.rang, NULL, v_cat);
    END IF;
    PERFORM public.fiche_ecarts_ligne_incident(f, 'evenement ' || l.rang, l.donnees, 'heure');
  END LOOP;
END;
$$;

-- FACC : formulaire a un seul objet (ligne 1) ; un incident de type
-- accident, la description reprend chaque rubrique de la feuille.
CREATE OR REPLACE FUNCTION public.fiche_ligne_accident(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_grav text := lower(public.fiche_val_texte(l, 'gravite'));
BEGIN
  IF v_grav IS NULL THEN RAISE EXCEPTION 'Gravite requise (aucune valeur par defaut)' USING ERRCODE = '22023'; END IF;
  RETURN public.declarer_incident('accident', v_grav::public.incident_severity,
    concat_ws(E'\n', coalesce(public.fiche_val_texte(l, 'circonstances'), public.fiche_val_texte(l, 'description')),
      'Tiers impliques : ' || public.fiche_val_texte(l, 'tiers'),
      'Blesses : ' || public.fiche_val_texte(l, 'blesses'),
      'Degats : ' || public.fiche_val_texte(l, 'degats'),
      'Mesures immediates : ' || public.fiche_val_texte(l, 'mesures'),
      'Temoins : ' || public.fiche_val_texte(l, 'temoins'),
      'Chauffeur ecrit : ' || CASE WHEN public.fiche_val_chauffeur(p_fiche, l, 'chauffeur') IS NULL THEN public.fiche_val_texte(l, 'chauffeur') END,
      '(Rapport d''accident, fiche ' || p_fiche.numero || ')'),
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'survenu_le'), public.fiche_val_instant(p_fiche.date_fiche, l, 'heure')),
    public.fiche_val_engin(p_fiche, l, 'engin'), public.fiche_val_chauffeur(p_fiche, l, 'chauffeur'), NULL, p_fiche.site_id,
    public.fiche_val_texte(l, 'lieu'));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_accident(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE f public.fiches_terrain; l public.fiches_lignes_generiques; n integer;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT count(*) INTO n FROM public.fiches_lignes_generiques WHERE fiche_id = f.id;
  IF n > 1 THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('plusieurs_accidents', 'alerte',
      'Un rapport d''accident porte sur un seul accident : une fiche par accident', f.numero, '1', n::text);
  END IF;
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    PERFORM public.fiche_ecarts_ligne_incident(f, 'accident', l.donnees,
      CASE WHEN l.donnees ? 'survenu_le' THEN 'survenu_le' ELSE 'heure' END);
  END LOOP;
END;
$$;

-- Fonctions de ligne et de controle : appelees seulement par le cycle.
DO $$
DECLARE fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'fiche_ligne_intervention_pneumatique(public.fiches_terrain, jsonb)', 'fiche_ligne_mouvement_pneu(public.fiches_terrain, jsonb)',
    'fiche_ligne_evenement(public.fiches_terrain, jsonb)', 'fiche_ligne_accident(public.fiches_terrain, jsonb)',
    'fiche_ecarts_intervention_pneumatique(uuid)', 'fiche_ecarts_mouvement_pneu(uuid)', 'fiche_ecarts_evenement(uuid)',
    'fiche_ecarts_accident(uuid)', 'fiche_ecarts_ligne_incident(public.fiches_terrain, text, jsonb, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', fn);
  END LOOP;
END $$;

-- =====================================================================
-- 5. Registre du moteur generique
-- =====================================================================
INSERT INTO public.fiches_types_generiques (type, fonction_ligne, fonction_ecarts, objet_type, libelle_ligne, actif, note) VALUES
  ('intervention_pneumatique', 'public.fiche_ligne_intervention_pneumatique', 'public.fiche_ecarts_intervention_pneumatique',
   'inspection_pneu', 'pneu', true, 'FPN, inspecter_pneu_detail (D-172)'),
  ('mouvement_pneu', 'public.fiche_ligne_mouvement_pneu', 'public.fiche_ecarts_mouvement_pneu',
   'pneu_operation', 'mouvement', true, 'FPM, monter_pneu, demonter_pneu, permuter_pneu, envoyer_pneu_intervention, reformer_pneu (D-172)'),
  ('evenement', 'public.fiche_ligne_evenement', 'public.fiche_ecarts_evenement', 'incident', 'evenement', true,
   'FEV, declarer_incident (D-144, D-172)'),
  ('accident', 'public.fiche_ligne_accident', 'public.fiche_ecarts_accident', 'incident', 'accident', true,
   'FACC, declarer_incident (D-172)')
ON CONFLICT (type) DO UPDATE SET fonction_ligne = EXCLUDED.fonction_ligne, fonction_ecarts = EXCLUDED.fonction_ecarts,
  objet_type = EXCLUDED.objet_type, libelle_ligne = EXCLUDED.libelle_ligne, actif = EXCLUDED.actif, note = EXCLUDED.note;

-- =====================================================================
-- 6. Gabarits : nouvelle version de chaque modele, circuit recopie
-- =====================================================================
DO $$
DECLARE r record; v_prec integer;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('FPN', 'Inspection pneumatique', 'paysage',
     'Relever, position par position, l''etat des pneus d''un engin : numero lu, sculpture, pression, temperature si mesuree, constats et recommandation ; validee dans SIGTB par une autre personne que le saisisseur.',
     '[{"type":"entete","champs":["fiche","date","site","engin","agent"]},
       {"type":"releves","titre":"Relevés de l''inspection","champs":[
         {"cle":"heure","libelle":"Heure de l''inspection (HH:MM)","type":"heure"},
         {"cle":"compteur","libelle":"Compteur (km) ou horamètre (h) relevé","type":"compteur"},
         {"cle":"inspecteur","libelle":"Inspecteur (nom)","type":"texte"}]},
       {"type":"grille","cle":"pneus","titre":"Pneus inspectés","lignes_libres":4,"colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"position","libelle":"Position","type":"texte","obligatoire":true},
         {"cle":"pneu","libelle":"N° du pneu lu (code SIGTB ou série)","type":"texte"},
         {"cle":"sculpture_ext","libelle":"Sculpture ext. (mm)","type":"compteur"},
         {"cle":"sculpture_centre","libelle":"Sculpture centre (mm)","type":"compteur"},
         {"cle":"sculpture_int","libelle":"Sculpture int. (mm)","type":"compteur"},
         {"cle":"pression","libelle":"Pression (bar)","type":"compteur"},
         {"cle":"temperature","libelle":"Température (°C)","type":"compteur"},
         {"cle":"constat","libelle":"Constat","type":"texte"},
         {"cle":"gravite_constat","libelle":"Gravité du constat","type":"texte","options":[
           {"valeur":"info","libelle":"Info"},{"valeur":"majeur","libelle":"Majeur"},{"valeur":"critique","libelle":"Critique"}]},
         {"cle":"recommandation","libelle":"Recommandation","type":"texte","options":[
           {"valeur":"aucune","libelle":"Aucune"},{"valeur":"surveiller","libelle":"Surveiller"},{"valeur":"permuter","libelle":"Permuter"},
           {"valeur":"demonter","libelle":"Démonter"},{"valeur":"reparer","libelle":"Réparer"},{"valeur":"rechaper","libelle":"Rechaper"},
           {"valeur":"reformer","libelle":"Réformer"},{"valeur":"immobiliser","libelle":"Immobiliser"}]}]},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Une feuille par engin. Lire le numéro sur le pneu (code SIGTB ou numéro de série), ne pas le recopier d''une autre feuille. Mesurer la sculpture à froid ; pression et température seulement si mesurées. Tout constat porte sa gravité. Ne rien effacer : barrer et parapher. Rien ne compte avant la validation dans SIGTB par une autre personne."},
       {"type":"signatures","cases":[{"role":"inspecteur","libelle":"Inspecteur"},{"role":"chef_maintenance","libelle":"Visa du chef de maintenance"}]}]'::jsonb),
    ('FPM', 'Mouvement de pneu', 'paysage',
     'Consigner chaque mouvement de pneu (montage, demontage, permutation, envoi au rechapage, rebut) avec l''engin, la position et le compteur releves ; applique au cycle de vie du pneu a la validation par une autre personne.',
     '[{"type":"entete","champs":["fiche","date","site","engin","agent"]},
       {"type":"grille","cle":"mouvements","titre":"Mouvements","lignes_libres":8,"colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"heure","libelle":"Heure","type":"heure","obligatoire":true},
         {"cle":"pneu","libelle":"N° du pneu lu (code SIGTB ou série)","type":"texte","obligatoire":true},
         {"cle":"mouvement","libelle":"Mouvement","type":"texte","obligatoire":true,"options":[
           {"valeur":"montage","libelle":"Montage"},{"valeur":"demontage","libelle":"Démontage"},{"valeur":"permutation","libelle":"Permutation"},
           {"valeur":"rechapage","libelle":"Envoi au rechapage"},{"valeur":"rebut","libelle":"Rebut"}]},
         {"cle":"engin","libelle":"Engin","type":"engin"},
         {"cle":"position","libelle":"Position (montage : posée ; permutation : nouvelle)","type":"texte"},
         {"cle":"compteur","libelle":"Km ou horamètre relevé","type":"compteur"},
         {"cle":"sculpture","libelle":"Sculpture (mm)","type":"compteur"},
         {"cle":"etat_demontage","libelle":"État au démontage","type":"texte","options":[
           {"valeur":"reutilisable","libelle":"Réutilisable"},{"valeur":"a_decider","libelle":"À décider"}]},
         {"cle":"prestataire","libelle":"Rechapeur","type":"texte"},
         {"cle":"motif","libelle":"Motif","type":"texte"}]},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Une ligne par mouvement, dans l''ordre des heures. Lire le numéro sur le pneu. Démontage : motif et état (réutilisable ou à décider). Rebut : motif. Envoi au rechapage : rechapeur ; si des critères d''acceptation sont paramétrés, l''envoi se fait depuis Pneus. Une position occupée ne reçoit pas de second pneu. Compteur relevé, jamais estimé. Rien ne compte avant la validation dans SIGTB par une autre personne."},
       {"type":"signatures","cases":[{"role":"mecanicien","libelle":"Mécanicien"},{"role":"chef_maintenance","libelle":"Visa du chef de maintenance"}]}]'::jsonb),
    ('FEV', 'Constat d''événement', 'paysage',
     'Consigner les evenements de terrain du poste (securite, incident, environnement, observation) ; chaque ligne devient un incident HSE a la validation par une autre personne.',
     '[{"type":"entete","champs":["fiche","date","site","poste","agent"]},
       {"type":"grille","cle":"evenements","titre":"Événements constatés","lignes_libres":6,"colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"heure","libelle":"Heure","type":"heure","obligatoire":true},
         {"cle":"categorie","libelle":"Catégorie","type":"texte","obligatoire":true,"options":[
           {"valeur":"securite","libelle":"Sécurité"},{"valeur":"incident","libelle":"Incident"},
           {"valeur":"environnement","libelle":"Environnement"},{"valeur":"observation","libelle":"Observation"}]},
         {"cle":"lieu","libelle":"Lieu","type":"texte","obligatoire":true},
         {"cle":"engin","libelle":"Engin","type":"engin"},
         {"cle":"chauffeur","libelle":"Chauffeur (nom)","type":"texte"},
         {"cle":"description","libelle":"Description","type":"texte","obligatoire":true},
         {"cle":"gravite","libelle":"Gravité","type":"texte","obligatoire":true,"options":[
           {"valeur":"minor","libelle":"Mineure"},{"valeur":"moderate","libelle":"Modérée"},
           {"valeur":"severe","libelle":"Grave"},{"valeur":"critical","libelle":"Critique"}]},
         {"cle":"mesure","libelle":"Mesure immédiate prise","type":"texte"}]},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Une ligne par événement. Heure lue, jamais estimée. Cocher une catégorie et une gravité (aucune n''est cochée d''avance). Un accident avec blessé, tiers ou dégâts fait aussi l''objet d''un rapport d''accident (FACC). Ne rien effacer : barrer et parapher. Rien ne compte avant la validation dans SIGTB par une autre personne."},
       {"type":"signatures","cases":[{"role":"agent","libelle":"Agent"},{"role":"chef_poste","libelle":"Visa du chef de poste"}]}]'::jsonb),
    ('FACC', 'Rapport d''accident', 'portrait',
     'Rapporter un accident : circonstances, lieu, heure, engin, chauffeur, tiers, blesses, degats, mesures immediates et temoins ; devient un incident HSE a la validation par une autre personne.',
     '[{"type":"entete","champs":["fiche","date","site","engin","chauffeur","agent"]},
       {"type":"formulaire","titre":"Accident","champs":[
         {"cle":"survenu_le","libelle":"Date et heure de l''accident","type":"date_heure","obligatoire":true},
         {"cle":"lieu","libelle":"Lieu précis","type":"texte","obligatoire":true},
         {"cle":"engin","libelle":"Engin impliqué (immatriculation)","type":"texte"},
         {"cle":"chauffeur","libelle":"Chauffeur (nom)","type":"texte"},
         {"cle":"circonstances","libelle":"Circonstances (déroulé des faits)","type":"texte_long","obligatoire":true},
         {"cle":"tiers","libelle":"Tiers impliqués (nom, véhicule, assurance)","type":"texte_long"},
         {"cle":"blesses","libelle":"Blessés (nombre, noms, nature des blessures)","type":"texte_long"},
         {"cle":"degats","libelle":"Dégâts matériels constatés","type":"texte_long"},
         {"cle":"mesures","libelle":"Mesures immédiates prises","type":"texte_long"},
         {"cle":"temoins","libelle":"Témoins (nom, contact)","type":"texte_long"},
         {"cle":"gravite","libelle":"Gravité","type":"choix","obligatoire":true,"options":[
           {"valeur":"minor","libelle":"Mineure"},{"valeur":"moderate","libelle":"Modérée"},
           {"valeur":"severe","libelle":"Grave"},{"valeur":"critical","libelle":"Critique"}]}]},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Un rapport par accident. Heure réelle de l''accident. Décrire les faits sans interprétation. Aucune gravité n''est cochée d''avance. Joindre les photos et le constat amiable au scan de la fiche. Ne rien effacer : barrer et parapher. Rien ne compte avant la validation dans SIGTB par une autre personne."},
       {"type":"signatures","cases":[{"role":"redacteur","libelle":"Rédacteur"},{"role":"chef_exploitation","libelle":"Visa du chef d''exploitation"}]}]'::jsonb)
  ) AS x(code, nom, orientation, objectif, sections) LOOP
    IF EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = r.code AND m.sections = r.sections) THEN
      CONTINUE;
    END IF;
    SELECT max(m.version) INTO v_prec FROM public.documents_modeles m WHERE m.code = r.code;
    IF v_prec IS NULL THEN
      RAISE EXCEPTION 'Modele % absent : catalogue D-144 non applique', r.code;
    END IF;
    INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
      cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
    SELECT m.code, v_prec + 1, r.nom, m.famille, m.module, r.orientation, r.objectif, r.sections,
           m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
      FROM public.documents_modeles m
     WHERE m.code = r.code AND m.version = v_prec
    ON CONFLICT (code, version) DO NOTHING;
    INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
      type_etape, cachet_requis, cachet, obligatoire)
    SELECT c.modele_code, v_prec + 1, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
      FROM public.documents_circuits c
     WHERE c.modele_code = r.code AND c.modele_version = v_prec AND c.actif
    ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;
  END LOOP;
END $$;

-- =====================================================================
-- 7. Catalogue : impression, saisie, controle et validation en place
-- =====================================================================
UPDATE public.fiches_catalogue SET etat_integration = 'operationnel'
 WHERE code IN ('FPN', 'FPM', 'FEV', 'FACC') AND active AND etat_integration <> 'operationnel';
