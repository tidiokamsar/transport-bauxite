/*
  # T1-08 : version de contrat applicable a la date de l'operation (D-192)

  `generer_facture` prenait la derniere version du contrat en vigueur a la fin
  de la periode et l'appliquait a tout le tonnage : un avenant signe en cours
  de periode s'appliquait a tort aux voyages anterieurs. Chaque voyage suit
  desormais la version en vigueur a sa date (`reconciliation_lignes.date_voyage`) :
  une ligne de facture par (version, tarif a la tonne). Sans avenant sur la
  periode, la facture est identique a l'existant (memes lignes, memes libelles).

  1. `version_contrat_applicable(contrat, date)` : version dont la date d'effet
     est la plus recente sans depasser la date (puis le numero le plus eleve).
  2. `facture_lignes.contrat_version_id` (additif) : version appliquee par ligne.
  3. Refus explicite si un voyage facturable n'a aucune version en vigueur a sa
     date, ou si une version appliquee n'a aucun tarif a la tonne : jamais de
     prix suppose.

  Retour arriere : reappliquer la definition de 20261111120000 ; la colonne
  ajoutee reste (additive).
*/

CREATE OR REPLACE FUNCTION public.version_contrat_applicable(p_contrat uuid, p_date date)
RETURNS uuid
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT v.id FROM public.contrat_versions v
   WHERE v.contrat_id = p_contrat AND v.date_effet <= p_date
   ORDER BY v.date_effet DESC, v.numero DESC
   LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.version_contrat_applicable(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.version_contrat_applicable(uuid, date) TO authenticated, service_role;

ALTER TABLE public.facture_lignes ADD COLUMN IF NOT EXISTS contrat_version_id uuid REFERENCES public.contrat_versions(id);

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
  v_sans_tarif text;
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

  -- Lignes facturables et version applicable a la date de chaque voyage.
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.facture_ventilation (
    version_id uuid, tonnage numeric, voyages integer) ON COMMIT DROP;
  DELETE FROM pg_temp.facture_ventilation;
  INSERT INTO pg_temp.facture_ventilation (version_id, tonnage, voyages)
  SELECT public.version_contrat_applicable(c.id, l.date_voyage), sum(l.tonnage_base), count(*)::integer
    FROM public.reconciliation_lignes l
   WHERE l.reconciliation_id = r.id AND public.statut_ligne(l.decision, l.anomalies) = 'facturable'
   GROUP BY 1;

  SELECT coalesce(sum(voyages), 0) INTO v_sans_version FROM pg_temp.facture_ventilation WHERE version_id IS NULL;
  IF v_sans_version > 0 THEN
    RAISE EXCEPTION '% voyage(s) facturable(s) sans version du contrat en vigueur a leur date', v_sans_version
      USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_temp.facture_ventilation) THEN
    -- Aucune ligne facturable : meme regle qu'avant, version de fin de periode.
    INSERT INTO pg_temp.facture_ventilation (version_id, tonnage, voyages)
    SELECT public.version_contrat_applicable(c.id, r.periode_fin), 0, 0;
    IF (SELECT version_id FROM pg_temp.facture_ventilation LIMIT 1) IS NULL THEN
      RAISE EXCEPTION 'Aucune version du contrat en vigueur sur la periode' USING ERRCODE = '22023';
    END IF;
  END IF;
  SELECT string_agg(DISTINCT cv.numero::text, ', ') INTO v_sans_tarif
    FROM pg_temp.facture_ventilation fv JOIN public.contrat_versions cv ON cv.id = fv.version_id
   WHERE NOT EXISTS (SELECT 1 FROM public.contrat_tarifs t WHERE t.version_id = fv.version_id AND t.unite = 'tonne');
  IF v_sans_tarif IS NOT NULL THEN
    RAISE EXCEPTION 'Aucun tarif a la tonne dans la version % du contrat', v_sans_tarif USING ERRCODE = '22023';
  END IF;
  SELECT count(*) INTO v_nb_versions FROM pg_temp.facture_ventilation;

  INSERT INTO public.factures (type, contrat_id, reconciliation_id, objet, periode_debut, periode_fin, devise,
    taux_taxe_pct, delai_paiement_jours, prepare_par)
  VALUES ('facture', c.id, r.id,
    coalesce(nullif(btrim(coalesce(p_objet, '')), ''), c.intitule || ' du ' || to_char(r.periode_debut, 'DD/MM/YYYY')
      || ' au ' || to_char(r.periode_fin, 'DD/MM/YYYY')),
    r.periode_debut, r.periode_fin, c.devise, p_taux_taxe, c.delai_paiement_jours, auth.uid())
  RETURNING id INTO v_id;

  INSERT INTO public.facture_lignes (facture_id, ordre, libelle, quantite, unite, prix_unitaire, montant, contrat_version_id)
  SELECT v_id,
         CASE WHEN v_nb_versions = 1 THEN t.ordre
              ELSE (row_number() OVER (ORDER BY cv.date_effet, cv.numero, t.ordre))::integer END,
         t.libelle || ' (' || fv.voyages || ' voyages'
           || CASE WHEN v_nb_versions > 1 THEN ', version ' || cv.numero || ' du ' || to_char(cv.date_effet, 'DD/MM/YYYY') ELSE '' END
           || ')',
         fv.tonnage, 'tonne', t.prix, round(fv.tonnage * t.prix, 2), fv.version_id
    FROM pg_temp.facture_ventilation fv
    JOIN public.contrat_versions cv ON cv.id = fv.version_id
    JOIN public.contrat_tarifs t ON t.version_id = fv.version_id AND t.unite = 'tonne';
  PERFORM public.recalculer_facture(v_id);
  PERFORM public.journaliser_facture(v_id, 'generation');
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_facture(uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_facture(uuid, numeric, text) TO authenticated;
