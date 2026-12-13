-- Le resultat SMTP atteste une soumission uniquement. Les preuves ulterieures
-- doivent venir d'une source verifiee par le service.
CREATE TABLE public.transmissions_facture (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facture_id uuid NOT NULL REFERENCES public.factures(id),
  document_id uuid NOT NULL REFERENCES public.documents_pdf(document_id),
  hash_final text NOT NULL,
  sha256 text NOT NULL,
  chemin text NOT NULL,
  canal text NOT NULL CHECK (canal = 'email'),
  destinataire text NOT NULL CHECK (length(destinataire)<=254 AND
    destinataire ~ '^[a-zA-Z0-9_.+%-]+@[a-zA-Z0-9.-]+[.][a-zA-Z]{2,63}$'),
  statut text NOT NULL DEFAULT 'prepared' CHECK
    (statut IN ('prepared','queued','sent','delivered','acknowledged','failed')),
  tentative uuid,
  reprise_autorisee boolean NOT NULL DEFAULT false,
  cree_par uuid NOT NULL DEFAULT auth.uid(),
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE UNIQUE INDEX transmission_unique ON public.transmissions_facture(document_id,canal,lower(destinataire));
CREATE INDEX transmission_facture ON public.transmissions_facture(facture_id);
CREATE INDEX transmission_file ON public.transmissions_facture(cree_le)
  WHERE statut='queued' AND tentative IS NULL;

CREATE TABLE public.evenements_transmission (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  transmission_id uuid NOT NULL REFERENCES public.transmissions_facture(id),
  tentative uuid,
  statut text NOT NULL,
  preuve text,
  reprise_autorisee boolean NOT NULL DEFAULT false,
  auteur uuid DEFAULT auth.uid(),
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX transmission_historique ON public.evenements_transmission(transmission_id,id);
ALTER TABLE public.transmissions_facture ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.evenements_transmission ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.transmissions_facture,public.evenements_transmission FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE public.evenements_transmission_id_seq FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.transmissions_facture,public.evenements_transmission TO authenticated,service_role;
CREATE POLICY lecture ON public.transmissions_facture FOR SELECT TO authenticated USING
  (public.has_module_view('invoices') AND public.facture_site_permise(facture_id) AND public.document_permis(document_id));
CREATE POLICY lecture ON public.evenements_transmission FOR SELECT TO authenticated USING
  (EXISTS (SELECT FROM public.transmissions_facture t WHERE t.id=transmission_id));

CREATE FUNCTION public.original_transmission(p_document uuid)
RETURNS TABLE(facture uuid,empreinte text,sha text,fichier text)
LANGUAGE sql SET search_path='' AS $$
  SELECT f.id,d.hash_final,p.sha256,j.chemin
  FROM public.documents d
  JOIN public.factures f ON f.id=d.reference_id AND f.statut='emise' AND f.type='facture'
  JOIN public.documents_pdf p ON p.document_id=d.id AND p.hash_final=d.hash_final
  JOIN public.pieces_jointes j ON j.id=p.piece_id
  WHERE d.id=p_document AND d.reference_type='facture' AND d.modele_code='FACT-CBG'
    AND public.document_pdf_eligible(d.statut)
  FOR SHARE OF f,d,j;
$$;

CREATE FUNCTION public.preparer_transmission_facture(p_document_id uuid,p_canal text,p_destinataire text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE o record; v uuid;
BEGIN
  IF (auth.uid() IS NOT NULL AND public.has_module_write('invoices') AND public.document_permis(p_document_id)) IS NOT TRUE THEN
    RAISE insufficient_privilege;
  END IF;
  SELECT * INTO o FROM public.original_transmission(p_document_id);
  IF NOT FOUND THEN RAISE EXCEPTION 'Original FACT-CBG archive et facture emise requis'; END IF;
  PERFORM public.exiger_perimetre_piece(public.facture_site_permise(o.facture));
  INSERT INTO public.transmissions_facture(facture_id,document_id,hash_final,sha256,chemin,canal,destinataire)
    VALUES(o.facture,p_document_id,o.empreinte,o.sha,o.fichier,p_canal,btrim(p_destinataire))
    ON CONFLICT(document_id,canal,lower(destinataire)) DO NOTHING RETURNING id INTO v;
  IF FOUND THEN
    INSERT INTO public.evenements_transmission(transmission_id,statut) VALUES(v,'prepared');
  ELSE
    SELECT id INTO STRICT v FROM public.transmissions_facture
      WHERE document_id=p_document_id AND canal=p_canal AND lower(destinataire)=lower(btrim(p_destinataire))
        AND (facture_id,hash_final,sha256,chemin)=(o.facture,o.empreinte,o.sha,o.fichier);
  END IF;
  RETURN v;
END;
$$;

CREATE FUNCTION public.avancer_transmission_facture(p_id uuid,p_statut text,p_preuve text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE t public.transmissions_facture;
BEGIN
  IF (auth.uid() IS NOT NULL AND public.has_module_write('invoices') AND p_statut='queued' AND p_preuve IS NULL) IS NOT TRUE THEN
    RAISE insufficient_privilege;
  END IF;
  SELECT * INTO t FROM public.transmissions_facture WHERE id=p_id
    AND public.facture_site_permise(facture_id) AND public.document_permis(document_id) FOR UPDATE;
  IF NOT FOUND THEN RAISE insufficient_privilege; END IF;
  IF t.statut='queued' THEN RETURN; END IF;
  IF t.statut<>'prepared' AND NOT (t.statut='failed' AND t.reprise_autorisee) THEN
    RAISE EXCEPTION 'Reprise interdite';
  END IF;
  IF NOT EXISTS (SELECT FROM public.original_transmission(t.document_id) o
    WHERE (o.facture,o.empreinte,o.sha,o.fichier)=(t.facture_id,t.hash_final,t.sha256,t.chemin)) THEN
    RAISE EXCEPTION 'Original indisponible';
  END IF;
  UPDATE public.transmissions_facture SET statut='queued',tentative=NULL,reprise_autorisee=false WHERE id=p_id;
  INSERT INTO public.evenements_transmission(transmission_id,statut) VALUES(p_id,'queued');
END;
$$;

-- Aucune expiration du jeton. Une interruption exige une reconciliation.
CREATE FUNCTION public.reserver_transmission_facture(p_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v uuid := gen_random_uuid(); t public.transmissions_facture;
BEGIN
  SELECT * INTO t FROM public.transmissions_facture WHERE id=p_id AND statut='queued' AND tentative IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Transmission indisponible'; END IF;
  IF NOT EXISTS (SELECT FROM public.original_transmission(t.document_id) o
    WHERE (o.facture,o.empreinte,o.sha,o.fichier)=(t.facture_id,t.hash_final,t.sha256,t.chemin)) THEN
    UPDATE public.transmissions_facture SET statut='failed' WHERE id=p_id;
    INSERT INTO public.evenements_transmission(transmission_id,statut,preuve)
      VALUES(p_id,'failed','Original indisponible');
    RETURN NULL;
  END IF;
  UPDATE public.transmissions_facture SET tentative=v WHERE id=p_id;
  INSERT INTO public.evenements_transmission(transmission_id,statut,tentative,preuve)
    VALUES(p_id,'queued',v,'Tentative reservee');
  RETURN v;
END;
$$;

CREATE FUNCTION public.constater_transmission_facture(
  p_id uuid,p_tentative uuid,p_statut text,p_preuve text,p_reprise_autorisee boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF (length(p_preuve)<=1000 AND p_preuve ~ '[^[:space:]]'
    AND (NOT p_reprise_autorisee OR p_statut='failed')) IS NOT TRUE THEN
    RAISE invalid_parameter_value;
  END IF;
  UPDATE public.transmissions_facture SET statut=p_statut,reprise_autorisee=p_reprise_autorisee
    WHERE id=p_id AND tentative=p_tentative AND (
      (statut='queued' AND p_statut IN ('sent','failed'))
      OR (statut='sent' AND p_statut IN ('delivered','failed') AND NOT p_reprise_autorisee)
      OR (statut='delivered' AND p_statut='acknowledged'));
  IF NOT FOUND THEN RAISE EXCEPTION 'Transition ou tentative invalide'; END IF;
  INSERT INTO public.evenements_transmission(transmission_id,tentative,statut,preuve,reprise_autorisee)
    VALUES(p_id,p_tentative,p_statut,p_preuve,p_reprise_autorisee);
END;
$$;

REVOKE ALL ON FUNCTION public.original_transmission(uuid),
  public.preparer_transmission_facture(uuid,text,text), public.avancer_transmission_facture(uuid,text,text),
  public.reserver_transmission_facture(uuid), public.constater_transmission_facture(uuid,uuid,text,text,boolean)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.preparer_transmission_facture(uuid,text,text),
  public.avancer_transmission_facture(uuid,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reserver_transmission_facture(uuid),
  public.constater_transmission_facture(uuid,uuid,text,text,boolean) TO service_role;
