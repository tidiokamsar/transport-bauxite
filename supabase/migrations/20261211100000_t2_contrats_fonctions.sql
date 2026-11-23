/*
  # T2 : dossier contractuel et comites par fonctions serveur (T2-02, T2-03)

  Remplace les ecritures directes du navigateur sur `contrats`,
  `contrat_versions`, `contrat_tarifs`, `contrat_engagements`,
  `comites_contrat` et `comite_actions`.

  - `definir_contrat(p_id, p_donnees, p_motif)` : creation (toujours en
    brouillon) ou modification ; motif obligatoire pour modifier un contrat
    qui n'est plus brouillon.
  - `changer_statut_contrat(p_contrat, p_statut, p_motif)` : motif
    obligatoire ; les gardes existantes (retour en brouillon interdit, pas
    d'activation sans tarif) s'appliquent.
  - `definir_version_contrat`, `definir_tarif_contrat`,
    `definir_engagement_contrat` : saisie de la grille. Les gardes D-079
    (version en vigueur figee sur un contrat engage, version creee par avenant
    seulement) s'appliquent a l'identique grace a `appel_api()` ; motif
    obligatoire des que le contrat n'est plus brouillon. Les avenants restent
    `creer_avenant` et `modifier_tarif_par_avenant` (inchanges).
  - `definir_comite`, `definir_action_comite`, `changer_statut_action_comite` :
    un comite nait prevu ; motif obligatoire pour modifier un comite tenu ou
    annule, y ajouter une action, abandonner ou rouvrir une action.
    Hors brouillon, devise, nature, contrepartie et date de debut d'un contrat
    sont figees (avenant).

  Droit : module `contracts` en ecriture ou administrateur (meme regle que
  les politiques existantes). Journal : `journal_contrats` (declencheur
  existant pour la grille, ligne explicite pour les comites), avec le motif.
  SECURITY DEFINER, search_path vide, EXECUTE retire a PUBLIC et anon.
  Additive et idempotente ; aucune politique retiree (T2-15).
*/

CREATE OR REPLACE FUNCTION public.exiger_ecriture_contrats()
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.has_module_write('contracts') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Ecriture reservee au module contrats' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.exiger_ecriture_contrats() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.exiger_ecriture_contrats() TO service_role;

-- ---------------------------------------------------------------------------
-- 1. Contrat
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_contrat(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.contrats;
  n public.contrats;
  v_id uuid;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  PERFORM public.champs_saisie(p_donnees, ARRAY['reference', 'intitule', 'nature', 'contrepartie', 'devise', 'date_debut',
    'date_fin', 'delai_paiement_jours', 'description', 'preavis_jours', 'renouvellement', 'renouvellement_duree_mois']);
  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.contrats, p_donnees);
    PERFORM public.ouvrir_ecriture_api(p_motif);
    INSERT INTO public.contrats (reference, intitule, nature, contrepartie, devise, date_debut, date_fin, statut,
      delai_paiement_jours, description, preavis_jours, renouvellement, renouvellement_duree_mois, cree_par)
    VALUES (n.reference, n.intitule, n.nature, n.contrepartie, n.devise, n.date_debut, n.date_fin, 'brouillon',
      n.delai_paiement_jours, n.description, n.preavis_jours, n.renouvellement, n.renouvellement_duree_mois, auth.uid())
    RETURNING id INTO v_id;
    PERFORM public.fermer_ecriture_api();
    RETURN v_id;
  END IF;

  SELECT * INTO v_avant FROM public.contrats WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Contrat introuvable' USING ERRCODE = 'P0002';
  END IF;
  n := jsonb_populate_record(v_avant, p_donnees);
  IF v_avant.statut <> 'brouillon' THEN
    PERFORM public.motif_obligatoire(p_motif, 'modifier un contrat ' || v_avant.statut);
    -- Termes economiques figes hors brouillon : ils changent par avenant.
    IF n.devise IS DISTINCT FROM v_avant.devise OR n.nature IS DISTINCT FROM v_avant.nature
       OR n.contrepartie IS DISTINCT FROM v_avant.contrepartie OR n.date_debut IS DISTINCT FROM v_avant.date_debut THEN
      RAISE EXCEPTION 'Contrat %, devise, nature, contrepartie et date de debut figees : creez un avenant', v_avant.statut
        USING ERRCODE = '22023';
    END IF;
  END IF;
  PERFORM public.ouvrir_ecriture_api(p_motif);
  UPDATE public.contrats SET
    reference = n.reference, intitule = n.intitule, nature = n.nature, contrepartie = n.contrepartie,
    devise = n.devise, date_debut = n.date_debut, date_fin = n.date_fin,
    delai_paiement_jours = n.delai_paiement_jours, description = n.description, preavis_jours = n.preavis_jours,
    renouvellement = n.renouvellement, renouvellement_duree_mois = n.renouvellement_duree_mois
  WHERE id = p_id;
  PERFORM public.fermer_ecriture_api();
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_contrat(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_contrat(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_statut_contrat(p_contrat uuid, p_statut text, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_statut text;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  PERFORM public.motif_obligatoire(p_motif, 'changer le statut d''un contrat');
  SELECT statut INTO v_statut FROM public.contrats WHERE id = p_contrat FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Contrat introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_statut = p_statut THEN
    RAISE EXCEPTION 'Le contrat est deja au statut %', p_statut USING ERRCODE = '22023';
  END IF;
  PERFORM public.ouvrir_ecriture_api(p_motif);
  UPDATE public.contrats SET statut = p_statut WHERE id = p_contrat;
  PERFORM public.fermer_ecriture_api();
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_statut_contrat(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_contrat(uuid, text, text) TO authenticated, service_role;

-- Statut du contrat d'une version (motif exige hors brouillon).
CREATE OR REPLACE FUNCTION public.statut_contrat_de_version(p_version uuid)
RETURNS text
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT c.statut FROM public.contrat_versions v JOIN public.contrats c ON c.id = v.contrat_id WHERE v.id = p_version;
$$;
REVOKE EXECUTE ON FUNCTION public.statut_contrat_de_version(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.statut_contrat_de_version(uuid) TO service_role;

-- ---------------------------------------------------------------------------
-- 2. Versions, tarifs, engagements
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_version_contrat(p_id uuid, p_contrat uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.contrat_versions;
  n public.contrat_versions;
  v_statut text;
  v_id uuid;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  PERFORM public.champs_saisie(p_donnees, ARRAY['numero', 'intitule', 'date_effet', 'date_signature', 'resume', 'document_ref']);
  IF p_id IS NULL THEN
    SELECT statut INTO v_statut FROM public.contrats WHERE id = p_contrat;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Contrat introuvable' USING ERRCODE = 'P0002';
    END IF;
    n := jsonb_populate_record(NULL::public.contrat_versions, p_donnees);
    PERFORM public.ouvrir_ecriture_api(p_motif);
    INSERT INTO public.contrat_versions (contrat_id, numero, intitule, date_effet, date_signature, resume, document_ref, cree_par)
    VALUES (p_contrat, n.numero, n.intitule, n.date_effet, n.date_signature, n.resume, n.document_ref, auth.uid())
    RETURNING id INTO v_id;
    PERFORM public.fermer_ecriture_api();
    RETURN v_id;
  END IF;

  SELECT * INTO v_avant FROM public.contrat_versions WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Version introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF p_contrat IS NOT NULL AND p_contrat <> v_avant.contrat_id THEN
    RAISE EXCEPTION 'Une version ne change pas de contrat' USING ERRCODE = '22023';
  END IF;
  v_statut := public.statut_contrat_de_version(p_id);
  IF v_statut <> 'brouillon' THEN
    PERFORM public.motif_obligatoire(p_motif, 'modifier une version d''un contrat ' || v_statut);
  END IF;
  n := jsonb_populate_record(v_avant, p_donnees);
  PERFORM public.ouvrir_ecriture_api(p_motif);
  UPDATE public.contrat_versions SET
    numero = n.numero, intitule = n.intitule, date_effet = n.date_effet, date_signature = n.date_signature,
    resume = n.resume, document_ref = n.document_ref
  WHERE id = p_id;
  PERFORM public.fermer_ecriture_api();
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_version_contrat(uuid, uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_version_contrat(uuid, uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.definir_tarif_contrat(p_id uuid, p_version uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.contrat_tarifs;
  n public.contrat_tarifs;
  v_version uuid;
  v_statut text;
  v_id uuid;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  PERFORM public.champs_saisie(p_donnees, ARRAY['libelle', 'unite', 'prix', 'categorie_materiel', 'conditions', 'ordre',
    'engin', 'km_retour_vide_facturable']);
  IF p_id IS NOT NULL THEN
    SELECT * INTO v_avant FROM public.contrat_tarifs WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Tarif introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF p_version IS NOT NULL AND p_version <> v_avant.version_id THEN
      RAISE EXCEPTION 'Un tarif ne change pas de version' USING ERRCODE = '22023';
    END IF;
    v_version := v_avant.version_id;
  ELSE
    v_version := p_version;
  END IF;
  v_statut := public.statut_contrat_de_version(v_version);
  IF v_statut IS NULL THEN
    RAISE EXCEPTION 'Version du contrat introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_statut <> 'brouillon' THEN
    PERFORM public.motif_obligatoire(p_motif, 'saisir un tarif d''un contrat ' || v_statut);
  END IF;

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.contrat_tarifs, p_donnees);
    PERFORM public.ouvrir_ecriture_api(p_motif);
    INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, categorie_materiel, conditions, ordre, engin,
      km_retour_vide_facturable)
    VALUES (v_version, n.libelle, n.unite, n.prix, n.categorie_materiel, n.conditions, coalesce(n.ordre, 0), n.engin,
      n.km_retour_vide_facturable)
    RETURNING id INTO v_id;
    PERFORM public.fermer_ecriture_api();
    RETURN v_id;
  END IF;

  n := jsonb_populate_record(v_avant, p_donnees);
  PERFORM public.ouvrir_ecriture_api(p_motif);
  UPDATE public.contrat_tarifs SET
    libelle = n.libelle, unite = n.unite, prix = n.prix, categorie_materiel = n.categorie_materiel,
    conditions = n.conditions, ordre = coalesce(n.ordre, 0), engin = n.engin,
    km_retour_vide_facturable = n.km_retour_vide_facturable
  WHERE id = p_id;
  PERFORM public.fermer_ecriture_api();
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_tarif_contrat(uuid, uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_tarif_contrat(uuid, uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.definir_engagement_contrat(p_id uuid, p_version uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.contrat_engagements;
  n public.contrat_engagements;
  v_version uuid;
  v_statut text;
  v_id uuid;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  PERFORM public.champs_saisie(p_donnees, ARRAY['indicateur', 'libelle', 'seuil', 'unite', 'sens', 'periodicite',
    'consequence', 'ordre']);
  IF p_id IS NOT NULL THEN
    SELECT * INTO v_avant FROM public.contrat_engagements WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Engagement introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF p_version IS NOT NULL AND p_version <> v_avant.version_id THEN
      RAISE EXCEPTION 'Un engagement ne change pas de version' USING ERRCODE = '22023';
    END IF;
    v_version := v_avant.version_id;
  ELSE
    v_version := p_version;
  END IF;
  v_statut := public.statut_contrat_de_version(v_version);
  IF v_statut IS NULL THEN
    RAISE EXCEPTION 'Version du contrat introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_statut <> 'brouillon' THEN
    PERFORM public.motif_obligatoire(p_motif, 'saisir un engagement d''un contrat ' || v_statut);
  END IF;

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.contrat_engagements, p_donnees);
    PERFORM public.ouvrir_ecriture_api(p_motif);
    INSERT INTO public.contrat_engagements (version_id, indicateur, libelle, seuil, unite, sens, periodicite, consequence, ordre)
    VALUES (v_version, n.indicateur, n.libelle, n.seuil, n.unite, n.sens, n.periodicite, n.consequence, coalesce(n.ordre, 0))
    RETURNING id INTO v_id;
    PERFORM public.fermer_ecriture_api();
    RETURN v_id;
  END IF;

  n := jsonb_populate_record(v_avant, p_donnees);
  PERFORM public.ouvrir_ecriture_api(p_motif);
  UPDATE public.contrat_engagements SET
    indicateur = n.indicateur, libelle = n.libelle, seuil = n.seuil, unite = n.unite, sens = n.sens,
    periodicite = n.periodicite, consequence = n.consequence, ordre = coalesce(n.ordre, 0)
  WHERE id = p_id;
  PERFORM public.fermer_ecriture_api();
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_engagement_contrat(uuid, uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_engagement_contrat(uuid, uuid, jsonb, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Comites de contrat et actions
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_comite(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.comites_contrat;
  n public.comites_contrat;
  v_id uuid;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  PERFORM public.champs_saisie(p_donnees, ARRAY['contrat_id', 'date_comite', 'objet', 'ordre_du_jour', 'participants',
    'proces_verbal', 'statut']);
  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.comites_contrat, p_donnees);
    IF NOT EXISTS (SELECT 1 FROM public.contrats c WHERE c.id = n.contrat_id) THEN
      RAISE EXCEPTION 'Contrat du comite introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF coalesce(n.statut, 'prevu') <> 'prevu' THEN
      RAISE EXCEPTION 'Un comite se cree prevu ; il passe tenu ou annule par modification motivee' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.comites_contrat (contrat_id, date_comite, objet, ordre_du_jour, participants, proces_verbal, statut, cree_par)
    VALUES (n.contrat_id, n.date_comite, n.objet, n.ordre_du_jour, n.participants, n.proces_verbal, coalesce(n.statut, 'prevu'),
      auth.uid())
    RETURNING * INTO n;
    INSERT INTO public.journal_contrats (table_cible, ligne_id, contrat_id, action, avant, apres, auteur, motif)
    VALUES ('comites_contrat', n.id, n.contrat_id, 'INSERT', NULL, to_jsonb(n), auth.uid(), nullif(btrim(coalesce(p_motif, '')), ''));
    RETURN n.id;
  END IF;

  SELECT * INTO v_avant FROM public.comites_contrat WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Comite introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_avant.statut <> 'prevu' THEN
    PERFORM public.motif_obligatoire(p_motif, 'modifier un comite ' || v_avant.statut);
  END IF;
  n := jsonb_populate_record(v_avant, p_donnees);
  IF n.contrat_id <> v_avant.contrat_id THEN
    RAISE EXCEPTION 'Un comite ne change pas de contrat' USING ERRCODE = '22023';
  END IF;
  UPDATE public.comites_contrat SET
    date_comite = n.date_comite, objet = n.objet, ordre_du_jour = n.ordre_du_jour, participants = n.participants,
    proces_verbal = n.proces_verbal, statut = n.statut
  WHERE id = p_id
  RETURNING * INTO n;
  INSERT INTO public.journal_contrats (table_cible, ligne_id, contrat_id, action, avant, apres, auteur, motif)
  VALUES ('comites_contrat', p_id, n.contrat_id, 'UPDATE', to_jsonb(v_avant), to_jsonb(n), auth.uid(),
    nullif(btrim(coalesce(p_motif, '')), ''));
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_comite(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_comite(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.definir_action_comite(p_comite uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n public.comite_actions;
  v_contrat uuid;
  v_statut text;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  PERFORM public.champs_saisie(p_donnees, ARRAY['libelle', 'responsable', 'echeance', 'note']);
  SELECT contrat_id, statut INTO v_contrat, v_statut FROM public.comites_contrat WHERE id = p_comite;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Comite introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_statut <> 'prevu' THEN
    PERFORM public.motif_obligatoire(p_motif, 'ajouter une action a un comite ' || v_statut);
  END IF;
  n := jsonb_populate_record(NULL::public.comite_actions, p_donnees);
  IF nullif(btrim(coalesce(n.libelle, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Libelle de l''action obligatoire' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.comite_actions (comite_id, libelle, responsable, echeance, note)
  VALUES (p_comite, btrim(n.libelle), n.responsable, n.echeance, n.note)
  RETURNING * INTO n;
  INSERT INTO public.journal_contrats (table_cible, ligne_id, contrat_id, action, avant, apres, auteur, motif)
  VALUES ('comite_actions', n.id, v_contrat, 'INSERT', NULL, to_jsonb(n), auth.uid(), nullif(btrim(coalesce(p_motif, '')), ''));
  RETURN n.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_action_comite(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_action_comite(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_statut_action_comite(p_id uuid, p_statut text, p_motif text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.comite_actions;
  n public.comite_actions;
  v_contrat uuid;
BEGIN
  PERFORM public.exiger_ecriture_contrats();
  SELECT * INTO v_avant FROM public.comite_actions WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Action introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF p_statut = 'abandonnee' OR v_avant.statut <> 'ouverte' THEN
    PERFORM public.motif_obligatoire(p_motif, 'abandonner ou rouvrir une action de comite');
  END IF;
  UPDATE public.comite_actions SET statut = p_statut WHERE id = p_id RETURNING * INTO n;
  SELECT contrat_id INTO v_contrat FROM public.comites_contrat WHERE id = v_avant.comite_id;
  INSERT INTO public.journal_contrats (table_cible, ligne_id, contrat_id, action, avant, apres, auteur, motif)
  VALUES ('comite_actions', p_id, v_contrat, 'UPDATE', to_jsonb(v_avant), to_jsonb(n), auth.uid(),
    nullif(btrim(coalesce(p_motif, '')), ''));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_statut_action_comite(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_action_comite(uuid, text, text) TO authenticated, service_role;
