/*
  # Facture CBG : un seul tarif par voyage (D-192, defaut signale par la revue)

  `generer_facture` appliquait le tonnage total a chaque tarif « tonne » de la
  version : une version portant deux tarifs a la tonne (un tarif general et un
  tarif propre a un engin, D-033, ou deux tarifs generaux) facturait deux fois
  le meme tonnage. Chaque voyage facturable recoit desormais un seul tarif :

  1. le tarif a la tonne de son engin (`contrat_tarifs.engin` = engin du
     voyage) dans la version en vigueur a sa date ;
  2. sinon le tarif a la tonne general de la version (sans engin ni
     categorie), s'il est unique.

  Un voyage sans tarif applicable, ou une version a plusieurs tarifs generaux
  a la tonne, fait refuser la facture avec un message explicite : jamais de
  choix arbitraire ni de prix suppose. Un tarif par categorie de materiel ne
  s'applique pas aux voyages (l'engin ne porte pas de categorie) : il est
  ignore ici et reste lu par le controle du loueur.

  Un engin portant deux tarifs a la tonne dans la meme version fait aussi
  refuser la facture (revue). Le libelle d'une ligne au tarif d'un engin porte
  son immatriculation. Comportements nouveaux, voulus : une version sans tarif
  general (seulement des tarifs par engin ou par categorie) refuse les voyages
  des engins sans tarif propre.

  Avec un seul tarif general a la tonne par version (cas de toutes les
  donnees saisies a ce jour), la facture est identique a la regle precedente.

  Retour arriere : reappliquer la definition de 20261209130000.
*/

CREATE OR REPLACE FUNCTION public.generer_facture(p_reconciliation_id uuid, p_taux_taxe numeric, p_objet text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.reconciliations;
  c public.contrats;
  v_id uuid;
  v_sans_version integer;
  v_multi text;
  v_sans_tarif integer;
  v_nb_groupes integer;
  v_nb_versions integer;
BEGIN
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.reconciliations WHERE id = p_reconciliation_id;
  IF NOT FOUND OR r.statut <> 'cloturee' THEN
    RAISE EXCEPTION 'La reconciliation doit etre cloturee avant la facturation' USING ERRCODE = '22023';
  END IF;
  IF p_taux_taxe IS NULL OR p_taux_taxe < 0 THEN
    RAISE EXCEPTION 'Taux de taxe requis (0 si exonere)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO c FROM public.contrats WHERE id = r.contrat_id;

  -- Voyages facturables, version en vigueur a leur date.
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.facture_voyages (
    version_id uuid, vehicle_id uuid, tonnage numeric, tarif_id uuid, reel boolean NOT NULL DEFAULT true) ON COMMIT DROP;
  DELETE FROM pg_temp.facture_voyages;
  INSERT INTO pg_temp.facture_voyages (version_id, vehicle_id, tonnage)
  SELECT public.version_contrat_applicable(c.id, l.date_voyage), l.vehicle_id, l.tonnage_base
    FROM public.reconciliation_lignes l
   WHERE l.reconciliation_id = r.id AND public.statut_ligne(l.decision, l.anomalies) = 'facturable';

  SELECT count(*) INTO v_sans_version FROM pg_temp.facture_voyages WHERE version_id IS NULL;
  IF v_sans_version > 0 THEN
    RAISE EXCEPTION '% voyage(s) facturable(s) sans version du contrat en vigueur a leur date', v_sans_version
      USING ERRCODE = '22023';
  END IF;

  -- Plusieurs tarifs generaux a la tonne dans une version utilisee : ambigu.
  SELECT string_agg(DISTINCT cv.numero::text, ', ') INTO v_multi
    FROM (SELECT DISTINCT version_id FROM pg_temp.facture_voyages) u
    JOIN public.contrat_versions cv ON cv.id = u.version_id
   WHERE (SELECT count(*) FROM public.contrat_tarifs t
           WHERE t.version_id = u.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL) > 1;
  IF v_multi IS NOT NULL THEN
    RAISE EXCEPTION 'Version % du contrat : plusieurs tarifs generaux a la tonne, choix impossible sans regle', v_multi
      USING ERRCODE = '22023';
  END IF;

  -- Plusieurs tarifs a la tonne pour un meme engin dans une version : ambigu.
  SELECT string_agg(DISTINCT cv.numero::text || ' (' || coalesce(ve.registration, '?') || ')', ', ') INTO v_multi
    FROM (SELECT DISTINCT version_id, vehicle_id FROM pg_temp.facture_voyages WHERE vehicle_id IS NOT NULL) u
    JOIN public.contrat_versions cv ON cv.id = u.version_id
    LEFT JOIN public.vehicles ve ON ve.id = u.vehicle_id
   WHERE (SELECT count(*) FROM public.contrat_tarifs t
           WHERE t.version_id = u.version_id AND t.unite = 'tonne' AND t.engin = u.vehicle_id) > 1;
  IF v_multi IS NOT NULL THEN
    RAISE EXCEPTION 'Version % du contrat : plusieurs tarifs a la tonne pour le meme engin, choix impossible sans regle', v_multi
      USING ERRCODE = '22023';
  END IF;

  -- Tarif de chaque voyage : engin d'abord, puis tarif general unique.
  UPDATE pg_temp.facture_voyages fv SET tarif_id = coalesce(
    (SELECT t.id FROM public.contrat_tarifs t
      WHERE t.version_id = fv.version_id AND t.unite = 'tonne' AND t.engin IS NOT NULL AND t.engin = fv.vehicle_id),
    (SELECT t.id FROM public.contrat_tarifs t
      WHERE t.version_id = fv.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL));
  SELECT count(*) INTO v_sans_tarif FROM pg_temp.facture_voyages WHERE tarif_id IS NULL;
  IF v_sans_tarif > 0 THEN
    RAISE EXCEPTION '% voyage(s) sans tarif a la tonne applicable (ni tarif de l''engin, ni tarif general de la version)', v_sans_tarif
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_temp.facture_voyages) THEN
    -- Aucune ligne facturable : regle precedente, tarif general de la version de fin de periode.
    INSERT INTO pg_temp.facture_voyages (version_id, vehicle_id, tonnage, tarif_id, reel)
    SELECT v.version_id, NULL, 0,
           (SELECT t.id FROM public.contrat_tarifs t
             WHERE t.version_id = v.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL
             ORDER BY t.ordre LIMIT 1), false
      FROM (SELECT public.version_contrat_applicable(c.id, r.periode_fin) AS version_id) v;
    IF (SELECT version_id FROM pg_temp.facture_voyages LIMIT 1) IS NULL THEN
      RAISE EXCEPTION 'Aucune version du contrat en vigueur sur la periode' USING ERRCODE = '22023';
    END IF;
    IF (SELECT tarif_id FROM pg_temp.facture_voyages LIMIT 1) IS NULL THEN
      RAISE EXCEPTION 'Aucun tarif a la tonne dans la version en vigueur du contrat' USING ERRCODE = '22023';
    END IF;
    IF (SELECT count(*) FROM public.contrat_tarifs t, pg_temp.facture_voyages fv
         WHERE t.version_id = fv.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL) > 1 THEN
      RAISE EXCEPTION 'Plusieurs tarifs generaux a la tonne dans la version en vigueur, choix impossible sans regle' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT count(DISTINCT version_id), count(DISTINCT (version_id, tarif_id)) INTO v_nb_versions, v_nb_groupes
    FROM pg_temp.facture_voyages;

  INSERT INTO public.factures (type, contrat_id, reconciliation_id, objet, periode_debut, periode_fin, devise,
    taux_taxe_pct, delai_paiement_jours, prepare_par)
  VALUES ('facture', c.id, r.id,
    coalesce(nullif(btrim(coalesce(p_objet, '')), ''), c.intitule || ' du ' || to_char(r.periode_debut, 'DD/MM/YYYY')
      || ' au ' || to_char(r.periode_fin, 'DD/MM/YYYY')),
    r.periode_debut, r.periode_fin, c.devise, p_taux_taxe, c.delai_paiement_jours, auth.uid())
  RETURNING id INTO v_id;

  INSERT INTO public.facture_lignes (facture_id, ordre, libelle, quantite, unite, prix_unitaire, montant, contrat_version_id)
  SELECT v_id,
         CASE WHEN v_nb_groupes = 1 THEN g.ordre
              ELSE (row_number() OVER (ORDER BY g.date_effet, g.numero, g.ordre, g.libelle, g.immatriculation))::integer END,
         g.libelle || coalesce(' - ' || g.immatriculation, '') || ' (' || g.voyages || ' voyages'
           || CASE WHEN v_nb_versions > 1 THEN ', version ' || g.numero || ' du ' || to_char(g.date_effet, 'DD/MM/YYYY') ELSE '' END
           || ')',
         g.tonnage, 'tonne', g.prix, round(g.tonnage * g.prix, 2), g.version_id
    FROM (
      SELECT fv.version_id, cv.numero, cv.date_effet, t.ordre, t.libelle, t.prix, ve.registration AS immatriculation,
             sum(fv.tonnage) AS tonnage,
             count(*) FILTER (WHERE fv.reel) AS voyages
        FROM pg_temp.facture_voyages fv
        JOIN public.contrat_versions cv ON cv.id = fv.version_id
        JOIN public.contrat_tarifs t ON t.id = fv.tarif_id
        LEFT JOIN public.vehicles ve ON ve.id = t.engin
       GROUP BY fv.version_id, cv.numero, cv.date_effet, t.id, t.ordre, t.libelle, t.prix, ve.registration
    ) g;
  PERFORM public.recalculer_facture(v_id);
  PERFORM public.journaliser_facture(v_id, 'generation');
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_facture(uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_facture(uuid, numeric, text) TO authenticated;
