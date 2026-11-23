/*
  # T1 restes : clauses chiffrees a la version de leur periode (D-193)

  `calculer_clauses` (derniere definition : 20261121120000 l. 524) prenait la
  version de plus grand numero en vigueur a la fin de la periode du rapport.
  Desormais :

  1. la version est lue par `version_contrat_applicable` (D-192 : date d'effet
     la plus recente, puis numero) ;
  2. si la version en vigueur au debut de la periode differe de celle de la
     fin (avenant en cours de periode, ou contrat sans version au debut), le
     calcul est REFUSE avec un message explicite : les engagements du rapport
     fige sont mesures sur toute la periode, la mesure ne se ventile pas par
     version. Le rapport se regenere sur deux periodes coupees a la date
     d'effet (`generer_rapport_performance` accepte toute periode).

  Sans avenant sur la periode, resultat identique. Droits inchanges.
  Retour arriere : reappliquer la definition de 20261121120000.
*/

CREATE OR REPLACE FUNCTION public.calculer_clauses(p_rapport uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.rapports_performance; c public.contrats; v_version uuid; cl public.contrat_clauses; e jsonb;
  v_conforme boolean; v_decl boolean; v_assiette numeric(18,2); v_source text; v_calc numeric(18,2); v_prop numeric(18,2);
  v_raison text; n integer := 0; v_couvert record; v_version_debut uuid; v_avenants text;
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
  -- T1 restes (D-193) : version du contrat a la date de l'operation
  -- (version_contrat_applicable, D-192). Les engagements du rapport sont
  -- mesures sur toute sa periode : une periode qui chevauche un avenant ne se
  -- ventile pas (la mesure n'est pas separable par version). Le calcul est
  -- refuse explicitement ; le rapport se regenere sur des periodes coupees a
  -- la date d'effet de l'avenant. Jamais de version supposee.
  v_version := public.version_contrat_applicable(c.id, r.periode_fin);
  IF v_version IS NULL THEN RAISE EXCEPTION 'Aucune version du contrat en vigueur sur la periode' USING ERRCODE = '22023'; END IF;
  v_version_debut := public.version_contrat_applicable(c.id, r.periode_debut);
  IF v_version_debut IS DISTINCT FROM v_version THEN
    SELECT string_agg('version ' || v.numero || ' au ' || to_char(v.date_effet, 'DD/MM/YYYY'), ', ' ORDER BY v.date_effet, v.numero)
      INTO v_avenants
      FROM public.contrat_versions v
     WHERE v.contrat_id = c.id AND v.date_effet > r.periode_debut AND v.date_effet <= r.periode_fin;
    RAISE EXCEPTION 'Periode du % au % a cheval sur un avenant ou sur le debut du contrat (%) : clauses non calculees, regenerer le rapport sur des periodes coupees a la date d''effet',
      to_char(r.periode_debut, 'DD/MM/YYYY'), to_char(r.periode_fin, 'DD/MM/YYYY'), coalesce(v_avenants, 'aucune version au debut de la periode')
      USING ERRCODE = '22023';
  END IF;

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
