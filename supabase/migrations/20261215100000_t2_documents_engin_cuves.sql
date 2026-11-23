/*
  # T2 (suite) : documents d'engin et cuves de carburant par fonctions serveur
  (tickets T2-07 et T2-09 ; decision proposee D-200)

  1. Documents d'engin (`vehicle_documents`, droit `vehicles` ou
     administrateur, engin dans le perimetre : `vehicule_permis`) :
     - `definir_document_vehicule(p_id, p_donnees, p_motif)` : creation a
       l'etat actif (auteur pose par le serveur) ou modification motivee d'un
       document non archive ; l'engin d'origine et l'engin cible doivent etre
       permis ; echeance posterieure a l'emission, cout positif ;
     - `archiver_document_vehicule(p_id, p_motif)` : archivage motive (jamais
       de suppression).
     La piece jointe passe par `enregistrer_piece_jointe` (D-083) ; aucun
     parametrage n'exige aujourd'hui une piece par type de document : pas de
     controle invente ici.
  2. Cuves de carburant (`stockages_carburant`, droit `fuel`, site permis,
     comme les politiques existantes) :
     - `definir_stockage_carburant(p_id, p_donnees, p_motif)` : creation
       (code, libelle, type, site, capacite, seuil ; auteur pose par le
       serveur) ou modification motivee (libelle, capacite, seuil : code, type
       et site sont figes apres la creation) ;
     - `changer_statut_stockage_carburant(p_id, p_actif, p_motif)` :
       desactivation refusee tant que le solde calcule n'est pas nul
       (`solde_stockage_carburant`), motif obligatoire.
  Journal : `journal_referentiels` (lecture bornee au perimetre, migration
  20261215090000). Additive et idempotente.
*/

-- ---------------------------------------------------------------------------
-- 1. Documents d'engin
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_document_vehicule(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.vehicle_documents;
  n public.vehicle_documents;
BEGIN
  IF NOT (public.has_module_write('vehicles') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la flotte requis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['vehicle_id', 'document_type', 'document_name', 'reference_number',
    'issue_date', 'expiry_date', 'provider', 'cost', 'notes']);

  IF p_id IS NOT NULL THEN
    SELECT * INTO v_avant FROM public.vehicle_documents WHERE id = p_id FOR UPDATE;
    IF NOT FOUND OR NOT public.vehicule_permis(v_avant.vehicle_id) THEN
      RAISE EXCEPTION 'Document introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    IF v_avant.status = 'archived' THEN
      RAISE EXCEPTION 'Document archive : il ne se modifie plus' USING ERRCODE = '22023';
    END IF;
    PERFORM public.motif_obligatoire(p_motif, 'modifier un document d''engin enregistre');
    n := jsonb_populate_record(v_avant, p_donnees);
  ELSE
    n := jsonb_populate_record(NULL::public.vehicle_documents, p_donnees);
  END IF;

  IF n.vehicle_id IS NULL OR NOT public.vehicule_permis(n.vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin a choisir dans votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF nullif(btrim(coalesce(n.document_name, '')), '') IS NULL OR n.document_type IS NULL THEN
    RAISE EXCEPTION 'Type et nom du document requis' USING ERRCODE = '22023';
  END IF;
  IF n.issue_date IS NOT NULL AND n.expiry_date IS NOT NULL AND n.expiry_date < n.issue_date THEN
    RAISE EXCEPTION 'Echeance anterieure a la date d''emission' USING ERRCODE = '22023';
  END IF;
  IF n.cost IS NOT NULL AND n.cost < 0 THEN
    RAISE EXCEPTION 'Cout negatif refuse' USING ERRCODE = '22023';
  END IF;

  IF p_id IS NULL THEN
    INSERT INTO public.vehicle_documents (vehicle_id, document_type, document_name, reference_number, issue_date,
      expiry_date, provider, cost, notes, status, uploaded_by)
    VALUES (n.vehicle_id, n.document_type, btrim(n.document_name), n.reference_number, n.issue_date, n.expiry_date,
      n.provider, n.cost, n.notes, 'active', auth.uid())
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('vehicle_documents', 'vehicles', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  UPDATE public.vehicle_documents SET
    vehicle_id = n.vehicle_id, document_type = n.document_type, document_name = btrim(n.document_name),
    reference_number = n.reference_number, issue_date = n.issue_date, expiry_date = n.expiry_date,
    provider = n.provider, cost = n.cost, notes = n.notes, updated_at = now()
  WHERE id = p_id
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('vehicle_documents', 'vehicles', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_document_vehicule(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_document_vehicule(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.archiver_document_vehicule(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.vehicle_documents;
  n public.vehicle_documents;
  v_motif text;
BEGIN
  IF NOT (public.has_module_write('vehicles') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la flotte requis' USING ERRCODE = '42501';
  END IF;
  v_motif := public.motif_obligatoire(p_motif, 'archiver un document d''engin');
  SELECT * INTO v_avant FROM public.vehicle_documents WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.vehicule_permis(v_avant.vehicle_id) THEN
    RAISE EXCEPTION 'Document introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF v_avant.status = 'archived' THEN
    RAISE EXCEPTION 'Document deja archive' USING ERRCODE = '22023';
  END IF;
  UPDATE public.vehicle_documents SET status = 'archived', updated_at = now() WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('vehicle_documents', 'vehicles', p_id::text, 'archivage', to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.archiver_document_vehicule(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.archiver_document_vehicule(uuid, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Cuves de carburant
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_stockage_carburant(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.stockages_carburant;
  n public.stockages_carburant;
BEGIN
  IF NOT public.has_module_write('fuel') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le carburant requis' USING ERRCODE = '42501';
  END IF;

  IF p_id IS NULL THEN
    PERFORM public.champs_saisie(p_donnees, ARRAY['code', 'libelle', 'type', 'site_id', 'capacite_litres', 'seuil_alerte_litres']);
    n := jsonb_populate_record(NULL::public.stockages_carburant, p_donnees);
    IF n.site_id IS NULL OR NOT public.site_permis(n.site_id) THEN
      RAISE EXCEPTION 'Hors perimetre : stockage a creer sur un site permis' USING ERRCODE = '42501';
    END IF;
    INSERT INTO public.stockages_carburant (code, libelle, type, site_id, capacite_litres, seuil_alerte_litres, actif, cree_par)
    VALUES (btrim(n.code), btrim(n.libelle), n.type, n.site_id, n.capacite_litres, n.seuil_alerte_litres, true, auth.uid())
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('stockages_carburant', 'fuel', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  -- Code, type et site figes apres la creation (le registre s'y rattache).
  PERFORM public.champs_saisie(p_donnees, ARRAY['libelle', 'capacite_litres', 'seuil_alerte_litres']);
  SELECT * INTO v_avant FROM public.stockages_carburant WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(v_avant.site_id) THEN
    RAISE EXCEPTION 'Stockage introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un stockage de carburant');
  n := jsonb_populate_record(v_avant, p_donnees);
  UPDATE public.stockages_carburant SET
    libelle = btrim(n.libelle), capacite_litres = n.capacite_litres, seuil_alerte_litres = n.seuil_alerte_litres
  WHERE id = p_id
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('stockages_carburant', 'fuel', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_stockage_carburant(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_stockage_carburant(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_statut_stockage_carburant(p_id uuid, p_actif boolean, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.stockages_carburant;
  n public.stockages_carburant;
  v_motif text;
  v_solde numeric;
BEGIN
  IF NOT public.has_module_write('fuel') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le carburant requis' USING ERRCODE = '42501';
  END IF;
  IF p_actif IS NULL THEN
    RAISE EXCEPTION 'Statut attendu : actif ou inactif' USING ERRCODE = '22023';
  END IF;
  v_motif := public.motif_obligatoire(p_motif, CASE WHEN p_actif THEN 'reactiver un stockage' ELSE 'desactiver un stockage' END);
  SELECT * INTO v_avant FROM public.stockages_carburant WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(v_avant.site_id) THEN
    RAISE EXCEPTION 'Stockage introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF v_avant.actif = p_actif THEN
    RAISE EXCEPTION 'Stockage deja %', CASE WHEN p_actif THEN 'actif' ELSE 'inactif' END USING ERRCODE = '22023';
  END IF;
  IF NOT p_actif THEN
    v_solde := public.solde_stockage_carburant(p_id);
    IF coalesce(v_solde, 0) <> 0 THEN
      RAISE EXCEPTION 'Stockage % : solde calcule de % L, a ramener a zero (transfert ou inventaire) avant de le desactiver',
        v_avant.code, v_solde USING ERRCODE = '22023';
    END IF;
  END IF;
  UPDATE public.stockages_carburant SET actif = p_actif WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('stockages_carburant', 'fuel', p_id::text,
    CASE WHEN p_actif THEN 'reactivation' ELSE 'desactivation' END, to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_statut_stockage_carburant(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_stockage_carburant(uuid, boolean, text) TO authenticated, service_role;
