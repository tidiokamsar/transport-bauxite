-- Pilote FKM-VOYAGE. Le reçu relie la version publiée à l'écriture métier.
CREATE TABLE public.recus_fiche_fkm_voyage (
  auteur uuid NOT NULL,
  client_id uuid NOT NULL,
  code text NOT NULL DEFAULT 'FKM-VOYAGE' CHECK (code = 'FKM-VOYAGE'),
  version integer NOT NULL CHECK (version > 0),
  donnees jsonb NOT NULL,
  releve_id uuid NOT NULL UNIQUE REFERENCES public.releves_compteur(id),
  recu_le timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (auteur, client_id),
  FOREIGN KEY (code, version) REFERENCES public.definitions_fiches(code, version)
);

ALTER TABLE public.recus_fiche_fkm_voyage ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.recus_fiche_fkm_voyage FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.versions_fkm_compatibles() RETURNS SETOF integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    SELECT d.version FROM public.definitions_fiches d
    WHERE d.code = 'FKM-VOYAGE' AND d.version > 0 AND auth.uid() IS NOT NULL AND public.has_module_write('trips')
      AND jsonb_array_length(d.champs) = 5
      AND (
        SELECT count(DISTINCT champ->>'id')
        FROM jsonb_array_elements(d.champs) AS c(champ)
        WHERE (champ->>'id', champ->>'type') IN (
          ('vehicle_id', 'texte'), ('trip_id', 'texte'), ('moment', 'choix'),
          ('valeur_km', 'kilometres'), ('quand', 'dateHeure')
        )
        AND champ->'obligatoire' = 'true'::jsonb
        AND NOT (champ ? 'afficherSi')
        AND coalesce(champ->>'valeurDefaut', '') = ''
        AND (champ->>'id' <> 'moment' OR champ->>'options' = E'depart_charge\narrivee_depot\nfin_rotation')
      ) = 5
  ORDER BY d.version DESC;
$$;
REVOKE ALL ON FUNCTION public.versions_fkm_compatibles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.versions_fkm_compatibles() TO authenticated;

CREATE FUNCTION public.soumettre_fiche_fkm_voyage(
  p_version integer, p_client_id uuid, p_vehicle_id uuid, p_trip_id uuid,
  p_moment text, p_valeur numeric, p_quand timestamptz
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  auteur_courant uuid := auth.uid();
  engin public.vehicles;
  voyage public.trips;
  recu public.recus_fiche_fkm_voyage;
  donnees_courantes jsonb;
  releve uuid;
BEGIN
  IF auteur_courant IS NULL OR NOT coalesce(public.has_module_write('trips'), false) THEN
    RAISE EXCEPTION 'Droit d''écriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF (p_version IS NULL OR p_version <= 0) OR p_client_id IS NULL OR p_vehicle_id IS NULL OR p_trip_id IS NULL
    OR p_moment IS NULL OR p_moment NOT IN ('depart_charge', 'arrivee_depot', 'fin_rotation')
    OR p_valeur IS NULL OR p_valeur < 0 OR p_valeur >= 'Infinity'::numeric
    OR p_quand IS NULL OR NOT isfinite(p_quand) THEN
    RAISE EXCEPTION 'Saisie FKM-VOYAGE invalide' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('fkm_voyage:' || auteur_courant || ':' || p_client_id, 0));
  -- Même ordre de verrouillage que saisir_releve_compteur.
  SELECT * INTO engin FROM public.vehicles WHERE id = p_vehicle_id FOR NO KEY UPDATE;
  SELECT * INTO voyage FROM public.trips WHERE id = p_trip_id FOR NO KEY UPDATE;
  IF voyage.vehicle_id IS DISTINCT FROM p_vehicle_id OR engin.id IS NULL THEN
    RAISE EXCEPTION 'Voyage introuvable ou affecté à un autre engin' USING ERRCODE = '22023';
  END IF;
  IF NOT coalesce(public.site_permis(engin.site_id), false)
    OR NOT coalesce(public.site_permis(voyage.departure_site_id) OR public.site_permis(voyage.arrival_site_id), false) THEN
    RAISE EXCEPTION 'Le voyage ou l''engin est hors périmètre' USING ERRCODE = '42501';
  END IF;

  donnees_courantes := jsonb_build_object('vehicle_id', p_vehicle_id, 'trip_id', p_trip_id,
    'moment', p_moment, 'valeur_km', p_valeur, 'epoch', extract(epoch FROM p_quand));
  SELECT * INTO recu FROM public.recus_fiche_fkm_voyage
    WHERE auteur = auteur_courant AND client_id = p_client_id;
  IF FOUND THEN
    IF recu.version <> p_version OR recu.donnees <> donnees_courantes THEN
      RAISE EXCEPTION 'Cette clé client appartient à une autre saisie' USING ERRCODE = '23505';
    END IF;
    RETURN recu.releve_id;
  END IF;

  -- Une définition arbitraire publiée sous le même code ne suffit pas.
  IF NOT EXISTS (
    SELECT 1 FROM public.versions_fkm_compatibles() AS v(numero) WHERE v.numero = p_version
  ) THEN
    RAISE EXCEPTION 'Définition FKM-VOYAGE publiée et compatible requise' USING ERRCODE = '22023';
  END IF;

  releve := public.saisir_releve_compteur(p_vehicle_id, p_trip_id, p_moment, p_valeur, p_quand,
    'fiche', 'FKM-VOYAGE/' || p_version || '/' || p_client_id);
  INSERT INTO public.recus_fiche_fkm_voyage (auteur, client_id, version, donnees, releve_id)
  VALUES (auteur_courant, p_client_id, p_version, donnees_courantes, releve);
  RETURN releve;
END;
$$;

REVOKE ALL ON FUNCTION public.soumettre_fiche_fkm_voyage(integer, uuid, uuid, uuid, text, numeric, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.soumettre_fiche_fkm_voyage(integer, uuid, uuid, uuid, text, numeric, timestamptz) TO authenticated;

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs)
VALUES
  ('soumettre_fiche_fkm_voyage', 'declaration_terrain', 'arbitrage', ARRAY['22023','23505','23503','40001'],
   'Relevé kilométrique versionné avec reçu idempotent', 'Forms Engine FKM', ARRAY['compte'])
ON CONFLICT (fonction) DO NOTHING;
