/*
  # T2 (suite) : points de controle avant depart, reglages serveur, fiche
  societe, profils et connexion par fonctions serveur
  (tickets T2-12, T2-13, T2-14 ; decision proposee D-200)

  1. Points de controle avant depart (`points_controle_depart`,
     administrateur comme la politique existante) :
     `definir_point_controle_depart(p_id, p_donnees, p_motif)` et
     `changer_statut_point_controle_depart(p_id, p_actif, p_motif)` (motif
     obligatoire pour retirer ou reactiver un point).
  2. Reglages serveur (`settings`, administrateur) :
     `definir_reglage(p_cle, p_valeur, p_motif)` : liste blanche des cles
     generiques lues par le serveur (`reglage_generique`), motif obligatoire,
     valeur controlee par les declencheurs existants `valider_reglage`,
     journal avant et apres. Les reglages des pneus et des delais de fiches
     gardent leurs fonctions (`definir_reglage_pneu`, `definir_delai_fiche`).
     `mfa_exige` (KD-17) : porte d'ecriture seulement. Son activation reste
     une decision du proprietaire ; la fonction l'accepte de
     l'administrateur, motivee, et seulement depuis une session deja
     verifiee en deux etapes (aal2), pour qu'un administrateur ne se retire
     pas l'acces aux operations sensibles. Une fois l'exigence active, toute
     ecriture de la cle (levee comprise) exige aussi aal2 : sinon une
     session aal1 leverait l'exigence pour contourner la garde aal2
     (constat de relecture). Facteur perdu : remise a false par le role de
     service (psql ou cle service_role, hors API des comptes), consignee au
     journal d'exploitation. Aucune migration ne l'active.
     `carte_tuiles_url` (fond de carte, D-156) admise dans la liste blanche ;
     `carte_couleurs` (objet jsonb) et `geoloc_note_version_en_vigueur`
     (note D-151) ne s'ecrivent plus par l'API : migration ou role de service.
  3. Fiche societe (`societe`, droit `settings` ou administrateur) :
     `definir_societe(p_donnees, p_motif)` : mentions imprimees sur les
     factures, motif obligatoire, journal avant et apres.
  4. Comptes (administrateur) :
     - `modifier_profil_utilisateur(p_utilisateur, p_donnees, p_motif)` :
       nom, telephone, service, photo ; motif obligatoire ; `journal_comptes`
       (action `profil`) ne garde que les noms des champs modifies ;
     - `changer_role_compte(p_utilisateur, p_role, p_motif)` : jamais son
       propre role (la garde `garde_comptes` ne voit pas l'appelant sous
       SECURITY DEFINER : controle explicite ici), dernier administrateur
       protege par `garde_comptes`, motif obligatoire, `journal_comptes`
       (action `role`, garde aal2 existante sur ses insertions).
     Statut et site restent `desactiver_compte`, `reactiver_compte`,
     `definir_site_compte` ; droits par module `definir_droit_module`.
  5. `marquer_connexion()` : met `last_login` de l'appelant seulement
     (jusqu'ici l'ecriture directe echouait sans bruit pour tout compte non
     administrateur, faute de politique).

  Additive et idempotente.
*/

-- ---------------------------------------------------------------------------
-- 1. Points de controle avant depart
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_point_controle_depart(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.points_controle_depart;
  n public.points_controle_depart;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Liste des points de controle reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['libelle', 'categorie', 'bloquant', 'ordre']);

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.points_controle_depart, p_donnees);
    IF n.bloquant IS NULL THEN
      RAISE EXCEPTION 'Point bloquant ou non : a preciser' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.points_controle_depart (libelle, categorie, bloquant, ordre, actif, cree_par)
    VALUES (btrim(n.libelle), n.categorie, n.bloquant,
      coalesce(n.ordre, (SELECT coalesce(max(p.ordre), 0) + 1 FROM public.points_controle_depart p)), true, auth.uid())
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('points_controle_depart', 'settings', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  SELECT * INTO v_avant FROM public.points_controle_depart WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Point de controle introuvable' USING ERRCODE = 'P0002';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un point de controle');
  n := jsonb_populate_record(v_avant, p_donnees);
  UPDATE public.points_controle_depart SET libelle = btrim(n.libelle), categorie = n.categorie, bloquant = n.bloquant, ordre = n.ordre
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('points_controle_depart', 'settings', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_point_controle_depart(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_point_controle_depart(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_statut_point_controle_depart(p_id uuid, p_actif boolean, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.points_controle_depart;
  n public.points_controle_depart;
  v_motif text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Liste des points de controle reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_actif IS NULL THEN
    RAISE EXCEPTION 'Statut attendu : actif ou retire' USING ERRCODE = '22023';
  END IF;
  v_motif := public.motif_obligatoire(p_motif, CASE WHEN p_actif THEN 'reactiver un point de controle' ELSE 'retirer un point de controle' END);
  SELECT * INTO v_avant FROM public.points_controle_depart WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Point de controle introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_avant.actif = p_actif THEN
    RAISE EXCEPTION 'Point deja %', CASE WHEN p_actif THEN 'actif' ELSE 'retire' END USING ERRCODE = '22023';
  END IF;
  UPDATE public.points_controle_depart SET actif = p_actif WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('points_controle_depart', 'settings', p_id::text,
    CASE WHEN p_actif THEN 'reactivation' ELSE 'desactivation' END, to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_statut_point_controle_depart(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_point_controle_depart(uuid, boolean, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Reglages serveur
-- ---------------------------------------------------------------------------

-- Cles generiques modifiables par definir_reglage : celles que lisent les
-- fonctions serveur et que controle valider_reglage (hors pneus et delais
-- de fiches, qui ont leur fonction).
CREATE OR REPLACE FUNCTION public.reglage_generique(p_cle text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT p_cle IN (
      'mfa_exige', 'carburant_validation_separee', 'kilometrage_validation_separee', 'achats_validation_separee',
      'paiements_validation_separee', 'controle_depart_exige', 'planification_cloture_separee',
      'clauses_renonciation_separee', 'alerte_intervention_retard_active', 'alerte_controle_non_conforme_active',
      'alerte_document_expire_active', 'alerte_action_corrective_retard_active', 'alerte_epi_echu_active',
      'alerte_inspection_retard_active', 'alerte_immobilisation_longue_h', 'alerte_ecart_carburant_l',
      'alerte_voyage_sans_ticket_h', 'tolerance_poids_cbg_t', 'tolerance_controle_loueur_pct',
      'fournisseurs_alerte_documents_jours', 'consultation_offres_minimum', 'contrats_alerte_echeance_jours',
      'chauffeur_code_essais_max', 'chauffeur_code_blocage_minutes', 'carte_tuiles_url')
    OR coalesce(p_cle ~ '^gps_[a-z_]+$', false);
$$;
REVOKE EXECUTE ON FUNCTION public.reglage_generique(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reglage_generique(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.definir_reglage(p_cle text, p_valeur text, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant jsonb;
  v_apres jsonb;
  v_motif text;
  v_val text := btrim(coalesce(p_valeur, ''));
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Reglages serveur reserves a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_cle IS NULL OR NOT public.reglage_generique(p_cle) THEN
    RAISE EXCEPTION 'Reglage % : cle non modifiable par cette fonction', coalesce(p_cle, '(vide)') USING ERRCODE = '42501';
  END IF;
  v_motif := public.motif_obligatoire(p_motif, 'modifier un reglage serveur');
  SELECT to_jsonb(s) INTO v_avant FROM public.settings s WHERE s.key = p_cle FOR UPDATE;
  -- KD-17 : l'activation de la double authentification reste une decision du
  -- proprietaire ; elle n'est acceptee que d'une session deja aal2, et une
  -- exigence active ne se leve (ni ne se reecrit) qu'en aal2.
  IF p_cle = 'mfa_exige' AND (v_val = 'true' OR (v_avant -> 'value' ->> 'value') = 'true')
     AND coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '') <> 'aal2' THEN
    RAISE EXCEPTION 'Double authentification : connectez-vous d''abord avec votre second facteur (session aal2)'
      USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.settings (key, value, category, description, updated_by)
  VALUES (p_cle, jsonb_build_object('value', v_val),
    CASE p_cle WHEN 'mfa_exige' THEN 'securite' WHEN 'controle_depart_exige' THEN 'hse' ELSE 'serveur' END,
    CASE p_cle WHEN 'mfa_exige' THEN 'Exiger aal2 pour les operations sensibles (D-040)'
               WHEN 'controle_depart_exige' THEN 'Controle avant depart exige au cycle voyage (D-054)'
               ELSE 'Reglage lu par le serveur (D-061)' END,
    auth.uid())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by;
  SELECT to_jsonb(s) INTO v_apres FROM public.settings s WHERE s.key = p_cle;
  PERFORM public.journaliser_referentiel('settings', 'settings', p_cle,
    CASE WHEN v_avant IS NULL THEN 'creation' ELSE 'modification' END, v_avant, v_apres, v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_reglage(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_reglage(text, text, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Fiche societe
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_societe(p_donnees jsonb, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.societe;
  n public.societe;
  v_motif text;
BEGIN
  IF NOT (public.has_module_write('settings') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Fiche societe : droit d''ecriture sur les parametres requis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['raison_sociale', 'rccm', 'nif', 'adresse', 'ville', 'pays', 'telephone',
    'email', 'signataire_nom', 'signataire_fonction']);
  v_motif := public.motif_obligatoire(p_motif, 'modifier la fiche societe (mentions des factures)');
  SELECT * INTO v_avant FROM public.societe WHERE id = 1 FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Fiche societe absente' USING ERRCODE = 'P0002';
  END IF;
  n := jsonb_populate_record(v_avant, p_donnees);
  IF nullif(btrim(coalesce(n.raison_sociale, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Raison sociale requise' USING ERRCODE = '22023';
  END IF;
  UPDATE public.societe SET
    raison_sociale = btrim(n.raison_sociale), rccm = n.rccm, nif = n.nif, adresse = n.adresse, ville = n.ville,
    pays = n.pays, telephone = n.telephone, email = n.email, signataire_nom = n.signataire_nom,
    signataire_fonction = n.signataire_fonction, modifie_le = now(), modifie_par = auth.uid()
  WHERE id = 1
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('societe', 'settings', '1', 'modification', to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_societe(jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_societe(jsonb, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Comptes : profil et role
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.modifier_profil_utilisateur(p_utilisateur uuid, p_donnees jsonb, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.profiles;
  n public.profiles;
  v_motif text;
  v_champs text[];
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Comptes reserves a l''administrateur' USING ERRCODE = '42501';
  END IF;
  -- Role, statut, site et droits : fonctions dediees (motif, journal, aal2).
  PERFORM public.champs_saisie(p_donnees, ARRAY['full_name', 'phone', 'department', 'photo_url']);
  v_motif := public.motif_obligatoire(p_motif, 'modifier un compte');
  SELECT * INTO v_avant FROM public.profiles WHERE id = p_utilisateur FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Compte introuvable' USING ERRCODE = 'P0002';
  END IF;
  n := jsonb_populate_record(v_avant, p_donnees);
  IF nullif(btrim(coalesce(n.full_name, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Nom complet requis' USING ERRCODE = '22023';
  END IF;
  SELECT array_agg(k ORDER BY k) INTO v_champs
    FROM unnest(ARRAY['full_name', 'phone', 'department', 'photo_url']) k
   WHERE to_jsonb(v_avant) -> k IS DISTINCT FROM to_jsonb(n) -> k;
  IF v_champs IS NULL THEN
    RETURN;  -- rien a enregistrer
  END IF;
  UPDATE public.profiles SET full_name = btrim(n.full_name), phone = n.phone, department = n.department,
    photo_url = n.photo_url, updated_at = now(), updated_by = auth.uid()
   WHERE id = p_utilisateur;
  -- Donnees personnelles hors journal : seuls les noms des champs modifies.
  INSERT INTO public.journal_comptes (utilisateur, action, motif, auteur, apres)
  VALUES (p_utilisateur, 'profil', v_motif, auth.uid(), jsonb_build_object('champs_modifies', to_jsonb(v_champs)));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.modifier_profil_utilisateur(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.modifier_profil_utilisateur(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_role_compte(p_utilisateur uuid, p_role text, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.profiles;
  v_role public.user_role;
  v_motif text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Comptes reserves a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_utilisateur IS NOT DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Votre propre role ne se modifie pas : un autre administrateur le fait' USING ERRCODE = '42501';
  END IF;
  BEGIN
    v_role := p_role::public.user_role;
  EXCEPTION WHEN invalid_text_representation THEN
    RAISE EXCEPTION 'Role inconnu : %', coalesce(p_role, '(vide)') USING ERRCODE = '22023';
  END;
  IF v_role IS NULL THEN
    RAISE EXCEPTION 'Role requis' USING ERRCODE = '22023';
  END IF;
  v_motif := public.motif_obligatoire(p_motif, 'changer le role d''un compte');
  SELECT * INTO v_avant FROM public.profiles WHERE id = p_utilisateur FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Compte introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_avant.role = v_role THEN
    RAISE EXCEPTION 'Le compte a deja le role %', v_role USING ERRCODE = '22023';
  END IF;
  -- garde_comptes : le dernier administrateur actif garde son role.
  UPDATE public.profiles SET role = v_role, updated_at = now(), updated_by = auth.uid() WHERE id = p_utilisateur;
  INSERT INTO public.journal_comptes (utilisateur, action, motif, auteur, avant, apres)
  VALUES (p_utilisateur, 'role', v_motif, auth.uid(),
    jsonb_build_object('role', v_avant.role), jsonb_build_object('role', v_role));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_role_compte(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_role_compte(uuid, text, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. Derniere connexion
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.marquer_connexion()
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  UPDATE public.profiles SET last_login = now() WHERE id = auth.uid();
$$;
REVOKE EXECUTE ON FUNCTION public.marquer_connexion() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.marquer_connexion() TO authenticated, service_role;
