-- Identité de soumission facultative pour les encaissements historiques.
ALTER TABLE public.encaissements ADD COLUMN cle_client uuid;
CREATE UNIQUE INDEX encaissements_cle_client_unique
  ON public.encaissements (saisi_par, cle_client) WHERE cle_client IS NOT NULL;

CREATE FUNCTION public.enregistrer_encaissement_idempotent(
  p_cle_client uuid, p_facture_id uuid, p_date date, p_montant numeric, p_mode text,
  p_reference text DEFAULT NULL, p_note text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_auteur uuid := auth.uid();
  v_precedent public.encaissements;
  v_id uuid;
BEGIN
  IF v_auteur IS NULL OR NOT coalesce(public.has_module_write('invoices'), false) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.exiger_perimetre_piece(public.facture_site_permise(p_facture_id));
  IF p_cle_client IS NULL THEN
    RAISE EXCEPTION 'Identifiant client obligatoire' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('encaissement:' || v_auteur || ':' || p_cle_client, 0));
  SELECT * INTO v_precedent FROM public.encaissements
    WHERE saisi_par = v_auteur AND cle_client = p_cle_client;
  IF FOUND THEN
    IF (v_precedent.facture_id, v_precedent.date_encaissement, v_precedent.montant, v_precedent.mode,
        v_precedent.reference, v_precedent.note) IS DISTINCT FROM
       (p_facture_id, p_date, p_montant, p_mode, nullif(btrim(p_reference), ''), nullif(btrim(p_note), '')) THEN
      RAISE EXCEPTION 'Cet identifiant correspond à un autre encaissement' USING ERRCODE = '23505';
    END IF;
    RETURN v_precedent.id;
  END IF;
  v_id := public.enregistrer_encaissement(p_facture_id, p_date, p_montant, p_mode, p_reference, p_note);
  UPDATE public.encaissements SET cle_client = p_cle_client WHERE id = v_id;
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.enregistrer_encaissement_idempotent(uuid, uuid, date, numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_encaissement_idempotent(uuid, uuid, date, numeric, text, text, text) TO authenticated;
