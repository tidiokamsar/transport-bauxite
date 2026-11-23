/*
  # T1 restes : clauses chiffrees a la version de leur periode (D-193)

  Les engagements d'un rapport de performance fige sont mesures sur toute sa
  periode : la mesure ne se ventile pas par version du contrat. Un rapport ne
  couvre donc qu'une seule version, garanti a chaque porte :

  1. `decoupe_periode_versions(contrat, du, au)` : NULL si une seule version
     est en vigueur du debut a la fin (`version_contrat_applicable`, D-192) ;
     sinon le message exact de la coupure a faire (periodes a generer).
     Une periode qui commence avant la premiere version (contrat entrant en
     vigueur en cours de mois) se coupe aussi : aucun rapport avant la date
     d'effet de la premiere version.
  2. `generer_rapport_performance` refuse une periode a cheval. Un brouillon
     de meme debut se regenere avec une fin plus courte (comportement
     existant), puis la seconde periode commence a la date d'effet.
  3. `marquer_rapport_remis` refuse un brouillon a cheval (genere avant cette
     garde).
  4. `controler_date_avenant` refuse un avenant dont la date d'effet tombe
     a l'interieur d'un rapport deja remis (meme regle que les periodes
     facturees).
  5. `calculer_clauses` lit la version par `version_contrat_applicable` et
     refuse un rapport remis a cheval (seulement possible avant ces gardes ;
     aucun en production, D-076) : jamais de version supposee.

  Sans avenant sur la periode, resultat identique. Droits inchanges.
  Retour arriere : reappliquer les definitions de 20261121120000 et de
  20261121170000 ; la fonction ajoutee reste sans appelant.
*/

CREATE OR REPLACE FUNCTION public.decoupe_periode_versions(p_contrat uuid, p_du date, p_au date)
RETURNS text
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_debut uuid := public.version_contrat_applicable(p_contrat, p_du);
  v_avenants text;
  v_periodes text;
BEGIN
  IF p_contrat IS NULL OR p_du IS NULL OR p_au IS NULL OR p_au < p_du
     OR v_debut IS NOT DISTINCT FROM public.version_contrat_applicable(p_contrat, p_au) THEN
    RETURN NULL;
  END IF;
  -- Coupures : dates d'effet des versions entrant en vigueur dans ]du, au].
  WITH c AS (
    SELECT v.numero, v.date_effet FROM public.contrat_versions v
     WHERE v.contrat_id = p_contrat AND v.date_effet > p_du AND v.date_effet <= p_au
  ), bornes AS (
    SELECT DISTINCT date_effet AS d FROM c
  ), seg AS (
    SELECT d AS debut, coalesce(lead(d) OVER (ORDER BY d) - 1, p_au) AS fin FROM bornes
    UNION ALL
    SELECT p_du, (SELECT min(d) FROM bornes) - 1 WHERE v_debut IS NOT NULL
  )
  SELECT (SELECT string_agg('version ' || numero || ' au ' || to_char(date_effet, 'DD/MM/YYYY'), ', ' ORDER BY date_effet, numero) FROM c),
         (SELECT string_agg('du ' || to_char(debut, 'DD/MM/YYYY') || ' au ' || to_char(fin, 'DD/MM/YYYY'), ', ' ORDER BY debut) FROM seg)
    INTO v_avenants, v_periodes;
  RETURN format('Periode du %s au %s a cheval sur %s%s : un rapport par version, generer les periodes %s',
    to_char(p_du, 'DD/MM/YYYY'), to_char(p_au, 'DD/MM/YYYY'), v_avenants,
    CASE WHEN v_debut IS NULL THEN ' (aucune version avant, pas de rapport avant cette date)' ELSE '' END,
    v_periodes);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.decoupe_periode_versions(uuid, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decoupe_periode_versions(uuid, date, date) TO authenticated, service_role;

-- calculer_clauses : reprise de 20261121120000 (l. 524).
CREATE OR REPLACE FUNCTION public.calculer_clauses(p_rapport uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.rapports_performance; c public.contrats; v_version uuid; cl public.contrat_clauses; e jsonb;
  v_conforme boolean; v_decl boolean; v_assiette numeric(18,2); v_source text; v_calc numeric(18,2); v_prop numeric(18,2);
  v_raison text; n integer := 0; v_couvert record; v_decoupe text;
BEGIN
  IF NOT (public.has_module_write('contracts') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  -- Verrou du rapport : deux calculs simultanes ne se chevauchent pas.
  SELECT * INTO r FROM public.rapports_performance WHERE id = p_rapport FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Rapport introuvable' USING ERRCODE = '22023'; END IF;
  IF r.statut <> 'remis' THEN
    RAISE EXCEPTION 'Rapport non remis : les clauses se calculent sur un rapport fige et remis' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO c FROM public.contrats WHERE id = r.contrat_id;
  -- Contrat non signe : aucune somme due. Suspendu ou clos : un mois ecoule
  -- avant la suspension ou la cloture reste calculable.
  IF c.statut = 'brouillon' THEN
    RAISE EXCEPTION 'Contrat en brouillon (non signe) : aucune clause ne se calcule' USING ERRCODE = '22023';
  END IF;
  IF c.devise IS NULL OR c.devise !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'Devise du contrat non renseignee : aucun montant ne se calcule' USING ERRCODE = '22023';
  END IF;
  -- T1 restes (D-193) : version a la date de l'operation (D-192). Un rapport
  -- ne couvre qu'une version (generer_rapport_performance et
  -- marquer_rapport_remis le garantissent) ; un rapport a cheval, anterieur a
  -- ces gardes, n'est jamais calcule par supposition.
  v_decoupe := public.decoupe_periode_versions(c.id, r.periode_debut, r.periode_fin);
  IF v_decoupe IS NOT NULL THEN
    RAISE EXCEPTION 'Rapport remis : %. Clauses non calculees : la mesure d''un rapport fige ne se ventile pas par version (D-193)', v_decoupe
      USING ERRCODE = '22023';
  END IF;
  v_version := public.version_contrat_applicable(c.id, r.periode_fin);
  IF v_version IS NULL THEN RAISE EXCEPTION 'Aucune version du contrat en vigueur sur la periode' USING ERRCODE = '22023'; END IF;

  FOR cl IN SELECT * FROM public.contrat_clauses k WHERE k.version_id = v_version AND k.actif
             AND NOT EXISTS (SELECT 1 FROM public.calculs_clauses x WHERE x.clause_id = k.id AND x.rapport_id = r.id)
             ORDER BY k.ordre, k.libelle FOR UPDATE OF k LOOP
    e := NULL;
    SELECT x.valeur INTO e FROM jsonb_array_elements(coalesce(r.contenu -> 'engagements', '[]'::jsonb)) AS x(valeur)
     WHERE x.valeur ->> 'engagement_id' = cl.engagement_id::text LIMIT 1;
    v_conforme := CASE WHEN e IS NULL OR jsonb_typeof(e -> 'conforme') IS DISTINCT FROM 'boolean' THEN NULL ELSE (e ->> 'conforme')::boolean END;
    v_decl := CASE WHEN v_conforme IS NULL THEN NULL
                   WHEN cl.declenchement = 'non_tenu' THEN NOT v_conforme ELSE v_conforme END;
    v_assiette := NULL; v_source := NULL; v_calc := NULL; v_prop := NULL; v_raison := NULL;
    -- Rapports dont les periodes se chevauchent : une clause n'est proposee
    -- qu'une fois pour une meme periode. Seul un calcul propose ou applique
    -- couvre la periode : un calcul sans objet (clause non declenchee ou
    -- periode deja couverte) ou ecarte ne bloque pas un rapport suivant.
    SELECT x.periode_debut, x.periode_fin INTO v_couvert FROM public.calculs_clauses x
     WHERE x.clause_id = cl.id AND x.rapport_id <> r.id AND x.statut IN ('propose', 'applique')
       AND x.periode_debut <= r.periode_fin AND x.periode_fin >= r.periode_debut
     ORDER BY x.calcule_le LIMIT 1;
    IF FOUND THEN
      v_raison := 'Periode deja couverte par le calcul du ' || to_char(v_couvert.periode_debut, 'DD/MM/YYYY')
                  || ' au ' || to_char(v_couvert.periode_fin, 'DD/MM/YYYY');
    ELSIF e IS NULL THEN
      v_raison := 'Engagement absent du rapport fige';
    ELSIF v_decl IS NULL THEN
      v_raison := 'Engagement non mesurable sur la periode';
    ELSIF NOT v_decl THEN
      v_raison := CASE WHEN v_conforme THEN 'Engagement tenu : clause non declenchee' ELSE 'Engagement non tenu : clause non declenchee' END;
    ELSE
      IF cl.base = 'montant' THEN
        v_calc := round(cl.valeur, 2);
      ELSE
        IF c.nature = 'client' THEN
          SELECT sum(f.montant_ht - coalesce((SELECT sum(l.montant) FROM public.facture_lignes l
                                               WHERE l.facture_id = f.id AND l.calcul_clause_id IS NOT NULL), 0)),
                 'factures et avoirs emis de la periode (HT, hors lignes de clauses)'
            INTO v_assiette, v_source
            FROM public.factures f
           WHERE f.contrat_id = c.id AND f.statut = 'emise' AND f.devise = c.devise
             AND f.periode_debut >= r.periode_debut AND f.periode_fin <= r.periode_fin;
        ELSIF c.nature = 'location' THEN
          SELECT sum(f.montant_ht_facture), 'factures du loueur controlees de la periode (HT facture)' INTO v_assiette, v_source
            FROM public.factures_fournisseur f
           WHERE f.contrat_id = c.id AND f.statut <> 'saisie' AND f.devise = c.devise
             AND f.periode_debut >= r.periode_debut AND f.periode_fin <= r.periode_fin;
        END IF;
        IF c.nature NOT IN ('client', 'location') THEN
          v_raison := 'Assiette non definie pour un contrat de cette nature';
        ELSIF v_assiette IS NULL OR v_assiette <= 0 THEN
          v_raison := 'Assiette absente : aucune facture de la periode dans la devise du contrat';
          v_assiette := NULL;
        ELSE
          v_calc := round(v_assiette * cl.valeur / 100, 2);
        END IF;
      END IF;
      IF v_calc IS NOT NULL THEN
        v_prop := CASE WHEN cl.plafond_ht IS NOT NULL THEN least(v_calc, cl.plafond_ht) ELSE v_calc END;
        IF cl.plafond_ht IS NOT NULL AND v_calc > cl.plafond_ht THEN v_raison := 'Montant ramene au plafond'; END IF;
        IF v_prop <= 0 THEN v_raison := 'Montant arrondi nul'; END IF;
      END IF;
    END IF;
    INSERT INTO public.calculs_clauses (clause_id, rapport_id, contrat_id, periode_debut, periode_fin, type_clause, libelle, base, valeur,
      plafond_ht, engagement_id, indicateur, seuil, sens, unite, realise, echantillon, conforme, declenchee, assiette_ht, assiette_source,
      montant_calcule_ht, montant_propose_ht, devise, raison, statut, calcule_par)
    VALUES (cl.id, r.id, c.id, r.periode_debut, r.periode_fin, cl.type_clause, cl.libelle, cl.base, cl.valeur, cl.plafond_ht,
      cl.engagement_id, e ->> 'indicateur', (e ->> 'seuil')::numeric, e ->> 'sens', e ->> 'unite', (e ->> 'realise')::numeric,
      (e ->> 'echantillon')::integer, v_conforme, v_decl, v_assiette, v_source, v_calc, v_prop, c.devise, v_raison,
      CASE WHEN v_prop > 0 THEN 'propose' ELSE 'sans_objet' END, auth.uid());
    n := n + 1;
  END LOOP;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.calculer_clauses(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.calculer_clauses(uuid) TO authenticated;

-- generer_rapport_performance : reprise de 20261121120000 (l. 1894).
CREATE OR REPLACE FUNCTION public.generer_rapport_performance(p_contrat_id uuid, p_du date, p_au date)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_existant public.rapports_performance;
  v_contenu jsonb;
  v_id uuid;
BEGIN
  IF NOT public.has_module_write('contracts') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.contrats WHERE id = p_contrat_id) OR p_du IS NULL OR p_au IS NULL OR p_au < p_du THEN
    RAISE EXCEPTION 'Contrat et periode requis' USING ERRCODE = '22023';
  END IF;
  IF (SELECT statut FROM public.contrats WHERE id = p_contrat_id) = 'brouillon' THEN
    RAISE EXCEPTION 'Contrat en brouillon (non signe) : aucun rapport de performance' USING ERRCODE = '22023';
  END IF;
  -- T1 restes (D-193) : un rapport ne couvre qu'une version du contrat.
  IF public.decoupe_periode_versions(p_contrat_id, p_du, p_au) IS NOT NULL THEN
    RAISE EXCEPTION '%', public.decoupe_periode_versions(p_contrat_id, p_du, p_au) USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_existant FROM public.rapports_performance WHERE contrat_id = p_contrat_id AND periode_debut = p_du FOR UPDATE;
  IF v_existant.statut = 'remis' THEN
    RAISE EXCEPTION 'Rapport deja remis le % : il ne change plus', v_existant.remis_le USING ERRCODE = '22023';
  END IF;

  v_contenu := jsonb_build_object(
    'genere_le', now(),
    'engagements', coalesce((SELECT jsonb_agg(to_jsonb(c)) FROM public.comparer_engagements(p_contrat_id, p_du, p_au) c), '[]'::jsonb),
    'mesures', (SELECT to_jsonb(r) FROM public.realise_engagements(p_du, p_au) r),
    'reconciliations', coalesce((SELECT jsonb_agg(jsonb_build_object('debut', periode_debut, 'fin', periode_fin, 'statut', statut,
        'tonnage_facturable', tonnage_facturable, 'voyages_facturables', voyages_facturables) ORDER BY periode_debut)
      FROM public.reconciliations WHERE contrat_id = p_contrat_id AND periode_debut <= p_au AND periode_fin >= p_du), '[]'::jsonb),
    'factures', coalesce((SELECT jsonb_agg(jsonb_build_object('numero', numero, 'type', type, 'statut', statut,
        'montant_ttc', montant_ttc, 'devise', devise) ORDER BY prepare_le)
      FROM public.factures WHERE contrat_id = p_contrat_id AND periode_debut <= p_au AND periode_fin >= p_du AND statut <> 'annulee'), '[]'::jsonb)
  );

  IF v_existant.id IS NOT NULL THEN
    UPDATE public.rapports_performance SET contenu = v_contenu, periode_fin = p_au, genere_par = auth.uid(), genere_le = now()
    WHERE id = v_existant.id RETURNING id INTO v_id;
  ELSE
    INSERT INTO public.rapports_performance (contrat_id, periode_debut, periode_fin, contenu, genere_par)
    VALUES (p_contrat_id, p_du, p_au, v_contenu, auth.uid()) RETURNING id INTO v_id;
  END IF;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_rapport_performance(uuid, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_rapport_performance(uuid, date, date) TO authenticated;

-- marquer_rapport_remis : reprise de 20261121120000 (l. 1942).
CREATE OR REPLACE FUNCTION public.marquer_rapport_remis(p_id uuid, p_date date, p_destinataire text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.has_module_write('contracts') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_date > current_date OR nullif(btrim(coalesce(p_destinataire, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Date de remise (non future) et destinataire requis' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.rapports_performance r JOIN public.contrats c ON c.id = r.contrat_id
              WHERE r.id = p_id AND c.statut = 'brouillon') THEN
    RAISE EXCEPTION 'Contrat en brouillon (non signe) : le rapport ne se remet pas' USING ERRCODE = '22023';
  END IF;
  -- T1 restes (D-193) : un brouillon a cheval (genere avant cette garde) se
  -- regenere avec la meme date de debut et une fin plus courte avant remise.
  IF EXISTS (SELECT 1 FROM public.rapports_performance r WHERE r.id = p_id
              AND public.decoupe_periode_versions(r.contrat_id, r.periode_debut, r.periode_fin) IS NOT NULL) THEN
    RAISE EXCEPTION '%', (SELECT public.decoupe_periode_versions(r.contrat_id, r.periode_debut, r.periode_fin)
                            FROM public.rapports_performance r WHERE r.id = p_id) USING ERRCODE = '22023';
  END IF;
  UPDATE public.rapports_performance SET statut = 'remis', remis_le = p_date, remis_a = btrim(p_destinataire), remis_par = auth.uid()
  WHERE id = p_id AND statut = 'brouillon';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rapport introuvable ou deja remis' USING ERRCODE = '22023';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.marquer_rapport_remis(uuid, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.marquer_rapport_remis(uuid, date, text) TO authenticated;

-- controler_date_avenant : reprise de 20261121170000 (l. 634).
CREATE OR REPLACE FUNCTION public.controler_date_avenant(p_contrat uuid, p_date_effet date)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_max_effet date;
  v_facture date;
BEGIN
  SELECT max(x.date_effet) INTO v_max_effet FROM public.contrat_versions x WHERE x.contrat_id = p_contrat;
  IF v_max_effet IS NOT NULL AND p_date_effet <= v_max_effet THEN
    RAISE EXCEPTION 'La date d''effet de l''avenant doit suivre celle de toute version du contrat (%)', to_char(v_max_effet, 'DD/MM/YYYY')
      USING ERRCODE = '22023';
  END IF;
  SELECT max(d) INTO v_facture FROM (
    SELECT f.periode_fin AS d FROM public.factures f
     WHERE f.contrat_id = p_contrat AND f.statut IN ('a_signer', 'signee', 'emise')
    UNION ALL
    SELECT ff.periode_fin FROM public.factures_fournisseur ff
     WHERE ff.contrat_id = p_contrat AND ff.statut <> 'saisie'
  ) x;
  IF v_facture IS NOT NULL AND p_date_effet <= v_facture THEN
    RAISE EXCEPTION 'Periode deja facturee ou controlee jusqu''au % : l''avenant prend effet apres', to_char(v_facture, 'DD/MM/YYYY')
      USING ERRCODE = '22023';
  END IF;
  -- T1 restes (D-193) : un avenant ne coupe pas un rapport de performance
  -- remis (fige) : ses clauses ne pourraient plus etre calculees.
  SELECT max(r.periode_fin) INTO v_facture FROM public.rapports_performance r
   WHERE r.contrat_id = p_contrat AND r.statut = 'remis' AND r.periode_debut < p_date_effet AND r.periode_fin >= p_date_effet;
  IF v_facture IS NOT NULL THEN
    RAISE EXCEPTION 'Rapport de performance remis jusqu''au % : l''avenant prend effet apres', to_char(v_facture, 'DD/MM/YYYY')
      USING ERRCODE = '22023';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.controler_date_avenant(uuid, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.controler_date_avenant(uuid, date) TO service_role;
