-- La migration est atomique avec les RPC et conserve tous les evenements
-- historiques. Le jeton existant reste valable et ne peut pas etre reserve.
ALTER TABLE public.transmissions_facture DROP CONSTRAINT transmissions_facture_statut_check;
ALTER TABLE public.transmissions_facture ADD CONSTRAINT transmissions_facture_statut_check
 CHECK (statut IN ('prepared','queued','sending','sent','destination_server','delivered','acknowledged','failed'));
WITH encours AS (
 UPDATE public.transmissions_facture SET statut='sending'
 WHERE statut='queued' AND tentative IS NOT NULL RETURNING id,tentative
)
INSERT INTO public.evenements_transmission(transmission_id,tentative,statut,preuve)
 SELECT id,tentative,'sending','Migration de tentative deja reservee' FROM encours;
CREATE OR REPLACE FUNCTION public.reserver_transmission_facture(p_id uuid)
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
  UPDATE public.transmissions_facture SET statut='sending',tentative=v WHERE id=p_id;
  INSERT INTO public.evenements_transmission(transmission_id,statut,tentative,preuve)
    VALUES(p_id,'sending',v,'Tentative reservee');
  RETURN v;
END;
$$;

CREATE OR REPLACE FUNCTION public.constater_transmission_facture(
  p_id uuid,p_tentative uuid,p_statut text,p_preuve text,p_reprise_autorisee boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF (length(p_preuve)<=1000 AND p_preuve ~ '[^[:space:]]'
    AND (NOT p_reprise_autorisee OR p_statut='failed')) IS NOT TRUE THEN
    RAISE invalid_parameter_value;
  END IF;
  UPDATE public.transmissions_facture SET statut=p_statut,reprise_autorisee=p_reprise_autorisee
    WHERE id=p_id AND tentative=p_tentative AND (
      (statut='sending' AND p_statut IN ('sent','failed'))
      OR (statut='sent' AND p_statut IN ('destination_server','delivered','failed') AND NOT p_reprise_autorisee)
      OR (statut='destination_server' AND p_statut IN ('delivered','failed') AND NOT p_reprise_autorisee)
      OR (statut='delivered' AND p_statut='acknowledged'));
  IF NOT FOUND THEN RAISE EXCEPTION 'Transition ou tentative invalide'; END IF;
  INSERT INTO public.evenements_transmission(transmission_id,tentative,statut,preuve,reprise_autorisee)
    VALUES(p_id,p_tentative,p_statut,p_preuve,p_reprise_autorisee);
END;
$$;


