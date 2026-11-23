/*
  # T1-10 : heures productives exigees sur la FP des engins factures a l'heure (D-193)

  `pointages_engins.heures_productives` restait facultatif. Il est exige a la
  saisie (`saisir_pointage_fiche`, ancienne saisie et synchronisation mobile)
  et a la validation d'une FP au moteur generique (`fiche_ligne_pointage_engins`),
  qui passent toutes deux par `pointage_engin_verifier`, quand le tarif
  applicable a l'engin a la date de la fiche est a l'heure. Le controle de la
  FP (`fiche_ecarts_pointage_engins`) le signale en alerte avant validation.
  Le refus « heures productives > heures de marche (index fin - index
  debut) » existait deja dans `pointage_engin_verifier` ; il est conserve.

  Tarif applicable (`heures_productives_exigees(engin, date)`), meme priorite
  que le controle du loueur (D-033, 20261209140000) :
  1. tarif propre a l'engin (`contrat_tarifs.engin`) dans la version en
     vigueur a la date (`version_contrat_applicable`) d'un contrat actif,
     limite au contrat de l'engin (`vehicles.contrat_id`) s'il est renseigne :
     exige si l'un d'eux est a l'heure ;
  2. sinon, contrat actif de l'engin (`vehicles.contrat_id`) : tarif general
     de la version, retenu seulement s'il est seul (aucun choix arbitraire ;
     deux tarifs generaux : non exige) ;
  3. un tarif par categorie de materiel ne se rattache pas a un engin (la
     categorie est portee par la ligne de facture du loueur) : non pris en
     compte ; le controle du loueur rend alors la ligne « a completer ».
  Sans tarif determinable, le champ reste facultatif (comportement anterieur).

  Fonctions reprises de leur derniere definition (20261206100000), seules les
  lignes marquees T1-10 changent. Retour arriere : reappliquer ces
  definitions ; la fonction ajoutee reste sans appelant.
*/

CREATE OR REPLACE FUNCTION public.heures_productives_exigees(p_vehicle_id uuid, p_date date)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE WHEN p_vehicle_id IS NULL OR p_date IS NULL THEN false ELSE coalesce(
    (SELECT bool_or(t.unite = 'heure')
       FROM public.contrat_tarifs t
       JOIN public.contrat_versions cv ON cv.id = t.version_id
       JOIN public.contrats co ON co.id = cv.contrat_id AND co.statut = 'actif'
       JOIN public.vehicles ve ON ve.id = p_vehicle_id
      WHERE t.engin = p_vehicle_id AND cv.id = public.version_contrat_applicable(co.id, p_date)
        AND (ve.contrat_id IS NULL OR ve.contrat_id = co.id)),
    (SELECT CASE WHEN count(*) = 1 THEN bool_and(t.unite = 'heure') END
       FROM public.vehicles ve
       JOIN public.contrats co ON co.id = ve.contrat_id AND co.statut = 'actif'
       JOIN public.contrat_tarifs t ON t.version_id = public.version_contrat_applicable(co.id, p_date)
                                   AND t.engin IS NULL AND t.categorie_materiel IS NULL
      WHERE ve.id = p_vehicle_id),
    false) END;
$$;
COMMENT ON FUNCTION public.heures_productives_exigees(uuid, date) IS
  'T1-10 (D-193) : vrai si le tarif applicable a l''engin a la date est a l''heure (tarif de l''engin, sinon tarif general unique du contrat de l''engin).';
REVOKE EXECUTE ON FUNCTION public.heures_productives_exigees(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.heures_productives_exigees(uuid, date) TO authenticated, service_role;

-- Gardes du pointage : reprise de 20261206100000, plus la regle T1-10.
CREATE OR REPLACE FUNCTION public.pointage_engin_verifier(
  f public.fiches_terrain, p_vehicle_id uuid, p_index_debut numeric, p_index_fin numeric,
  p_heures_productives numeric, p_periode_debut timestamptz, p_periode_fin timestamptz, p_arrets jsonb
) RETURNS numeric LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE a jsonb; v_arret numeric := 0; v_arrets jsonb := coalesce(p_arrets, '[]'::jsonb); v_deb timestamptz; v_fin timestamptz;
BEGIN
  IF p_vehicle_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle_id) THEN
    RAISE EXCEPTION 'Engin introuvable' USING ERRCODE = '22023';
  END IF;
  IF f.vehicle_id IS NOT NULL AND f.vehicle_id <> p_vehicle_id THEN
    RAISE EXCEPTION 'Mauvais engin : la fiche % porte sur un autre engin', f.numero USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(p_vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501';
  END IF;
  IF p_index_debut IS NULL OR p_index_fin IS NULL OR p_index_debut < 0 OR p_index_fin < p_index_debut THEN
    RAISE EXCEPTION 'Index d''horametre incoherents (fin inferieure au debut)' USING ERRCODE = '22023';
  END IF;
  IF p_heures_productives IS NOT NULL AND (p_heures_productives < 0 OR p_heures_productives > p_index_fin - p_index_debut) THEN
    RAISE EXCEPTION 'Heures productives (%) superieures aux heures moteur (%)', p_heures_productives, p_index_fin - p_index_debut
      USING ERRCODE = '22023';
  END IF;
  -- T1-10 (D-193) : engin dont le tarif applicable a la date du pointage est a
  -- l'heure (D-033) : heures productives exigees, jamais deduites des heures
  -- moteur.
  IF p_heures_productives IS NULL AND public.heures_productives_exigees(p_vehicle_id, f.date_fiche) THEN
    RAISE EXCEPTION 'Heures productives requises : le tarif applicable a cet engin au % est a l''heure (D-033)',
      to_char(f.date_fiche, 'DD/MM/YYYY') USING ERRCODE = '22023';
  END IF;
  v_deb := coalesce(p_periode_debut, f.periode_debut); v_fin := coalesce(p_periode_fin, f.periode_fin);
  IF v_deb IS NOT NULL AND v_fin IS NOT NULL AND v_fin <= v_deb THEN
    RAISE EXCEPTION 'Periode incoherente (fin avant le debut)' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(v_arrets) <> 'array' THEN
    RAISE EXCEPTION 'Arrets attendus sous forme de liste' USING ERRCODE = '22023';
  END IF;
  FOR a IN SELECT x FROM jsonb_array_elements(v_arrets) AS t(x) LOOP
    IF nullif(a ->> 'debut', '') IS NULL OR nullif(a ->> 'fin', '') IS NULL
       OR (a ->> 'fin')::timestamptz <= (a ->> 'debut')::timestamptz OR nullif(btrim(coalesce(a ->> 'cause', '')), '') IS NULL THEN
      RAISE EXCEPTION 'Arret : debut, fin posterieure et cause requis' USING ERRCODE = '22023';
    END IF;
    v_arret := v_arret + extract(epoch FROM (a ->> 'fin')::timestamptz - (a ->> 'debut')::timestamptz) / 3600.0;
  END LOOP;
  IF v_deb IS NOT NULL AND v_fin IS NOT NULL AND p_heures_productives IS NOT NULL
     AND p_heures_productives + v_arret > extract(epoch FROM v_fin - v_deb) / 3600.0 + 0.01 THEN
    RAISE EXCEPTION 'Heures productives et arrets superieurs a la duree de la periode' USING ERRCODE = '22023';
  END IF;
  RETURN v_arret;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.pointage_engin_verifier(public.fiches_terrain, uuid, numeric, numeric, numeric, timestamptz, timestamptz, jsonb)
  FROM PUBLIC, anon, authenticated;

-- Controle de la FP : reprise de 20261206100000, seule la branche T1-10 change.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_pointage_engins(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; x record; i record; w public.work_shifts; n integer := 0; v_index jsonb; v_ligne text;
  v_deb numeric; v_fin numeric; v_hp numeric; v_dernier numeric; a_deb timestamptz; a_fin timestamptz;
  v_arrets jsonb := '[]'::jsonb; v_du timestamptz; v_au timestamptz;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  IF f.vehicle_id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('fiche_sans_engin', 'alerte', 'Fiche sans engin : la validation sera refusee', f.numero, NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.pointages_engins pe WHERE pe.fiche_id = f.id) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('pointage_ancienne_saisie', 'alerte',
      'Pointage deja ecrit par l''ancienne saisie : la validation sera refusee', f.numero, NULL, NULL);
  END IF;
  FOR x IN SELECT y.rang, y.donnees FROM public.fiches_lignes_generiques y WHERE y.fiche_id = f.id ORDER BY y.rang LOOP
    v_ligne := 'ligne ' || x.rang;
    IF public.fiche_val_texte(x.donnees, 'index_debut') IS NOT NULL OR public.fiche_val_texte(x.donnees, 'index_fin') IS NOT NULL THEN
      n := n + 1; v_index := x.donnees;
    END IF;
    IF public.fiche_val_texte(x.donnees, 'arret_debut') IS NOT NULL OR public.fiche_val_texte(x.donnees, 'arret_fin') IS NOT NULL
       OR public.fiche_val_texte(x.donnees, 'arret_cause') IS NOT NULL THEN
      BEGIN
        a_deb := public.fiche_instant_poste(f, x.donnees, 'arret_debut');
        a_fin := public.fiche_instant_poste(f, x.donnees, 'arret_fin');
      EXCEPTION WHEN others THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure d''arret illisible (HH:MM)', v_ligne, NULL,
          concat_ws(' / ', x.donnees ->> 'arret_debut', x.donnees ->> 'arret_fin'));
        CONTINUE;
      END;
      IF a_deb IS NULL OR a_fin IS NULL OR public.fiche_val_texte(x.donnees, 'arret_cause') IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_incomplet', 'alerte', 'Arret sans debut, fin ou cause : la validation sera refusee',
          v_ligne, NULL, NULL);
      ELSIF a_fin <= a_deb THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_incoherent', 'alerte', 'Fin d''arret anterieure au debut : la validation sera refusee',
          v_ligne, NULL, (x.donnees ->> 'arret_debut') || ' / ' || (x.donnees ->> 'arret_fin'));
      ELSE
        v_arrets := v_arrets || jsonb_build_array(jsonb_build_object('debut', a_deb, 'fin', a_fin));
        IF f.vehicle_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.immobilisations im
             WHERE im.vehicle_id = f.vehicle_id AND im.statut <> 'annulee' AND im.debut < a_fin AND coalesce(im.fin, now()) > a_deb) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_sans_immobilisation', 'alerte',
            'Arret releve sur la fiche sans immobilisation declaree', v_ligne, NULL,
            (x.donnees ->> 'arret_debut') || ' / ' || (x.donnees ->> 'arret_fin') || ' (' || (x.donnees ->> 'arret_cause') || ')');
        END IF;
      END IF;
    ELSIF public.fiche_val_texte(x.donnees, 'index_debut') IS NULL AND public.fiche_val_texte(x.donnees, 'index_fin') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ligne_sans_objet', 'info', 'Ligne sans index ni arret', v_ligne, NULL, NULL);
    END IF;
  END LOOP;
  IF n = 0 THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('index_absents', 'alerte', 'Index de l''horametre non saisis : la validation sera refusee',
      f.numero, NULL, NULL);
    RETURN;
  ELSIF n > 1 THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('index_plusieurs_lignes', 'alerte',
      'Index portes sur plusieurs lignes : un seul pointage par feuille, la validation sera refusee', f.numero, '1', n::text);
    RETURN;
  END IF;
  BEGIN
    v_deb := public.fiche_val_num(v_index, 'index_debut');
    v_fin := public.fiche_val_num(v_index, 'index_fin');
    v_hp := public.fiche_val_num(v_index, 'heures_productives');
  EXCEPTION WHEN others THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('valeur_illisible', 'alerte', 'Index ou heures illisibles : la validation sera refusee',
      f.numero, NULL, concat_ws(' / ', v_index ->> 'index_debut', v_index ->> 'index_fin', v_index ->> 'heures_productives'));
    RETURN;
  END;
  IF v_deb IS NULL OR v_fin IS NULL OR v_fin < v_deb THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_incoherent', 'alerte',
      'Index de debut et de fin requis, fin superieure ou egale au debut : la validation sera refusee', f.numero, NULL,
      concat_ws(' / ', v_deb::text, v_fin::text));
    RETURN;
  END IF;
  IF v_hp IS NULL AND public.heures_productives_exigees(f.vehicle_id, f.date_fiche) THEN
    -- T1-10 (D-193) : la validation appliquera pointage_engin_verifier, qui refuse.
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_requises', 'alerte',
      'Heures productives requises (tarif a l''heure de l''engin, D-033) : la validation sera refusee', f.numero, NULL, (v_fin - v_deb)::text);
  ELSIF v_hp = 0 AND v_fin > v_deb AND public.heures_productives_exigees(f.vehicle_id, f.date_fiche) THEN
    -- T1-10 (D-193, revue) : zero heure productive avec des heures moteur sur
    -- un engin facture a l'heure : accepte, mais signale (rien n'est facture).
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_nulles', 'alerte',
      'Zero heure productive pour des heures moteur sur un engin facture a l''heure : a confirmer', f.numero, NULL, (v_fin - v_deb)::text);
  ELSIF v_hp IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_absentes', 'info',
      'Heures productives non renseignees (heures moteur seules)', f.numero, NULL, (v_fin - v_deb)::text);
  ELSIF v_hp > v_fin - v_deb THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_excessives', 'alerte',
      'Heures productives superieures aux heures moteur : la validation sera refusee', f.numero, (v_fin - v_deb)::text, v_hp::text);
  END IF;
  -- Dernier index connu de l'engin (fiches anterieures non annulees).
  SELECT max(pe.index_fin) INTO v_dernier FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
   WHERE pe.vehicle_id = f.vehicle_id AND pe.fiche_id <> f.id AND fi.etat <> 'annulee' AND fi.date_fiche <= f.date_fiche;
  IF v_dernier IS NOT NULL AND v_deb < v_dernier THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_regression', 'alerte',
      'Index de debut inferieur au dernier index connu', f.numero, v_dernier::text, v_deb::text);
  ELSIF v_dernier IS NOT NULL AND v_deb > v_dernier THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_saut', 'info',
      'Index de debut superieur au dernier index connu (heures hors fiche)', f.numero, v_dernier::text, v_deb::text);
  END IF;
  -- Immobilisations SIGTB sur le poste (ou le jour) sans arret porte sur la fiche.
  IF f.shift_id IS NOT NULL THEN
    SELECT * INTO w FROM public.work_shifts WHERE id = f.shift_id;
    v_du := (f.date_fiche + w.start_time) AT TIME ZONE 'UTC';
    v_au := ((CASE WHEN w.end_time <= w.start_time THEN f.date_fiche + 1 ELSE f.date_fiche END) + w.end_time) AT TIME ZONE 'UTC';
  ELSE
    v_du := f.date_fiche::timestamptz; v_au := (f.date_fiche + 1)::timestamptz;
  END IF;
  FOR i IN SELECT * FROM public.immobilisations im
    WHERE im.vehicle_id = f.vehicle_id AND im.statut <> 'annulee' AND im.debut < v_au AND coalesce(im.fin, now()) > v_du LOOP
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_arrets) q(a)
                    WHERE (a ->> 'debut')::timestamptz < coalesce(i.fin, now()) AND (a ->> 'fin')::timestamptz > i.debut) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_sans_arret', 'alerte',
        'Immobilisation SIGTB sur le poste sans arret porte sur la fiche', f.numero,
        i.debut::text || ' / ' || coalesce(i.fin::text, 'en cours'), NULL);
    END IF;
  END LOOP;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.fiche_ecarts_pointage_engins(uuid) FROM PUBLIC, anon, authenticated;
