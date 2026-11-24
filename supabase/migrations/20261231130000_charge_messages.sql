/*
  D-234 : charge par rotation et messages courts du chauffeur (benchmark terrain,
  rangs 8 et 9).

  1. Charge cible par engin : `charges_cibles_engins` (versions datees par
     `applicable_depuis`, jamais modifiees ni supprimees, retrait par annulation
     motivee). Aucune valeur par defaut : sans ligne, la charge cible est absente
     et l'ecart s'affiche « sans donnees ». Ecriture par `definir_charge_cible`
     et `annuler_charge_cible` (droit d'ecriture `vehicles` ou administrateur,
     perimetre `vehicule_permis`). La table est son propre journal.
  2. `v_charge_rotations` (security_invoker) : tonnage d'une rotation livree lu
     dans `v_tonnage_voyages` (D-192, D-256 : retenu seul pour l'ecart et le
     taux ; provisoire dans des colonnes separees, jamais additionne) compare a
     la charge cible en vigueur a la date du voyage.
  3. Messages courts du chauffeur vers le bureau : catalogue
     `messages_courts_chauffeur` (referentiel de travail, parametrable par
     l'administrateur par `definir_message_court`, journal
     `messages_courts_journal`), evenement `message_chauffeur` (information, sans
     qualification ni dossier), declare par `appareil_envoyer_message_court`
     (service_role seul, porte `appareil_synchroniser`, liste blanche emetteur
     appareil, idempotence, camion, chauffeur et voyage derives par le serveur).
  4. Position du pneu : `appareil_declarer_probleme_pneu` cree l'evenement
     `probleme_pneumatique` (D-216, meme type, meme routage) avec la position
     dans `donnees.position_pneu`, verifiee contre le plan d'essieux de l'engin
     (`configuration_pneus_engin`, D-091). `declarer_evenement_terrain` n'est pas
     modifiee (signature lue par les APK en service).
  5. `appareil_listes_terrain` (reprise de 20261231100000, D-232) ajoute
     `messages_courts` et `positions_pneus` sans retirer de champ.

  SECURITY DEFINER, search_path vide. Additive et idempotente.
  Retour arriere : revert ; tables et fonctions neuves inertes sans appel,
  `UPDATE public.sync_operations_autorisees SET actif = false WHERE decision = 'D-234'`.
*/

-- 1. Charge cible par engin ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.charges_cibles_engins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  charge_tonnes numeric(10,2) NOT NULL CHECK (charge_tonnes > 0 AND charge_tonnes < 1000),
  applicable_depuis date NOT NULL,
  motif text NOT NULL CHECK (char_length(btrim(motif)) BETWEEN 5 AND 500),
  definie_par uuid REFERENCES auth.users(id),
  definie_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  annulee_le timestamptz,
  annulee_par uuid REFERENCES auth.users(id),
  motif_annulation text,
  CHECK ((annulee_le IS NULL) = (motif_annulation IS NULL)),
  CHECK (motif_annulation IS NULL OR char_length(btrim(motif_annulation)) >= 5)
);
CREATE INDEX IF NOT EXISTS idx_charges_cibles_engin ON public.charges_cibles_engins (vehicle_id, applicable_depuis DESC, definie_le DESC);
COMMENT ON TABLE public.charges_cibles_engins IS
  'D-234 : charge cible par engin (tonnes par rotation), saisie par le proprietaire ; aucune valeur par defaut ; versions datees, annulation motivee, jamais de suppression.';

CREATE OR REPLACE FUNCTION public.charges_cibles_garde()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_OP IN ('DELETE', 'TRUNCATE') THEN
    RAISE EXCEPTION 'Une charge cible ne se supprime pas : annulation motivee' USING ERRCODE = '42501';
  END IF;
  IF OLD.annulee_le IS NOT NULL
     OR (to_jsonb(NEW) - ARRAY['annulee_le', 'annulee_par', 'motif_annulation']) IS DISTINCT FROM
        (to_jsonb(OLD) - ARRAY['annulee_le', 'annulee_par', 'motif_annulation']) THEN
    RAISE EXCEPTION 'Charge cible immuable : seule une annulation motivee est admise' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.charges_cibles_garde() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS charges_cibles_garde ON public.charges_cibles_engins;
CREATE TRIGGER charges_cibles_garde BEFORE UPDATE OR DELETE ON public.charges_cibles_engins
  FOR EACH ROW EXECUTE FUNCTION public.charges_cibles_garde();
DROP TRIGGER IF EXISTS charges_cibles_garde_vidage ON public.charges_cibles_engins;
CREATE TRIGGER charges_cibles_garde_vidage BEFORE TRUNCATE ON public.charges_cibles_engins
  FOR EACH STATEMENT EXECUTE FUNCTION public.charges_cibles_garde();

ALTER TABLE public.charges_cibles_engins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.charges_cibles_engins FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.charges_cibles_engins TO authenticated;
GRANT ALL ON public.charges_cibles_engins TO service_role;
DROP POLICY IF EXISTS lecture ON public.charges_cibles_engins;
CREATE POLICY lecture ON public.charges_cibles_engins FOR SELECT TO authenticated
  USING (public.has_module_view('vehicles') OR public.has_module_view('trips') OR public.is_admin());

-- Charge cible en vigueur a une date : la version non annulee la plus recente
-- applicable a cette date ; aucune sinon (jamais de valeur par defaut).
CREATE OR REPLACE FUNCTION public.charge_cible_a(p_vehicle uuid, p_jour date)
RETURNS public.charges_cibles_engins
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT c.* FROM public.charges_cibles_engins c
   WHERE c.vehicle_id = p_vehicle AND c.annulee_le IS NULL AND c.applicable_depuis <= p_jour
   ORDER BY c.applicable_depuis DESC, c.definie_le DESC
   LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.charge_cible_a(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.charge_cible_a(uuid, date) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.definir_charge_cible(
  p_vehicle uuid, p_charge_tonnes numeric, p_motif text, p_applicable_depuis date DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid; v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  IF NOT (public.has_module_write('vehicles') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les engins requis' USING ERRCODE = '42501';
  END IF;
  IF p_vehicle IS NULL OR NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle) OR NOT public.vehicule_permis(p_vehicle) THEN
    RAISE EXCEPTION 'Engin introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF p_charge_tonnes IS NULL OR p_charge_tonnes = 'NaN'::numeric OR p_charge_tonnes <= 0 OR p_charge_tonnes >= 1000 THEN
    RAISE EXCEPTION 'Charge cible en tonnes attendue, strictement positive et inferieure a 1000' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_motif) < 5 OR char_length(v_motif) > 500 THEN
    RAISE EXCEPTION 'Motif obligatoire (5 a 500 caracteres) : source de la valeur (contrat, constructeur, essai)' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.charges_cibles_engins (vehicle_id, charge_tonnes, applicable_depuis, motif, definie_par)
  VALUES (p_vehicle, round(p_charge_tonnes, 2), coalesce(p_applicable_depuis, current_date), v_motif, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_charge_cible(uuid, numeric, text, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_charge_cible(uuid, numeric, text, date) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.annuler_charge_cible(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE c public.charges_cibles_engins; v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  IF NOT (public.has_module_write('vehicles') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les engins requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.charges_cibles_engins WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.vehicule_permis(c.vehicle_id) THEN
    RAISE EXCEPTION 'Charge cible introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF c.annulee_le IS NOT NULL THEN
    RAISE EXCEPTION 'Charge cible deja annulee' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_motif) < 5 OR char_length(v_motif) > 500 THEN
    RAISE EXCEPTION 'Motif d''annulation obligatoire (5 a 500 caracteres)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.charges_cibles_engins SET annulee_le = clock_timestamp(), annulee_par = auth.uid(), motif_annulation = v_motif
   WHERE id = p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.annuler_charge_cible(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.annuler_charge_cible(uuid, text) TO authenticated, service_role;

-- 2. Charge par rotation --------------------------------------------------------------------------
-- Une ligne par rotation livree (v_tonnage_voyages). Ecart et taux sur le retenu
-- seul (D-256) ; provisoire et son taux a part, jamais additionnes. Absence de
-- cible ou de tonnage : colonnes NULL et motif explicite.
CREATE OR REPLACE VIEW public.v_charge_rotations WITH (security_invoker = true) AS
SELECT tv.trip_id, tv.reference, tv.jour, tv.etat, tv.vehicle_id, v.registration AS immatriculation, v.vehicle_type,
       tv.driver_id, tv.shift_id, tv.departure_site_id, tv.arrival_site_id,
       tv.retenu_lisible, tv.statut_ligne, tv.source_tonnage,
       tv.tonnes_retenues, tv.tonnes_provisoires,
       cc.id AS charge_cible_id, cc.charge_tonnes AS charge_cible_tonnes, cc.applicable_depuis AS charge_cible_depuis,
       CASE WHEN tv.tonnes_retenues IS NOT NULL AND cc.id IS NOT NULL THEN round(tv.tonnes_retenues - cc.charge_tonnes, 2) END AS ecart_tonnes,
       CASE WHEN tv.tonnes_retenues IS NOT NULL AND cc.id IS NOT NULL THEN round(100.0 * tv.tonnes_retenues / cc.charge_tonnes, 1) END AS taux_pct,
       CASE WHEN tv.tonnes_retenues IS NULL AND tv.tonnes_provisoires IS NOT NULL AND cc.id IS NOT NULL
            THEN round(tv.tonnes_provisoires - cc.charge_tonnes, 2) END AS ecart_provisoire_tonnes,
       CASE WHEN tv.tonnes_retenues IS NULL AND tv.tonnes_provisoires IS NOT NULL AND cc.id IS NOT NULL
            THEN round(100.0 * tv.tonnes_provisoires / cc.charge_tonnes, 1) END AS taux_provisoire_pct,
       CASE WHEN cc.id IS NULL THEN 'Charge cible non saisie pour cet engin a cette date'
            WHEN tv.tonnes_retenues IS NULL AND tv.statut_ligne = 'exclue' THEN 'Rotation exclue de la reconciliation'
            WHEN tv.tonnes_retenues IS NULL AND tv.tonnes_provisoires IS NOT NULL THEN 'Tonnage provisoire seulement : non retenu par une reconciliation'
            WHEN tv.tonnes_retenues IS NULL THEN 'Aucun poids : ticket ou releve CBG absent'
       END AS motif_sans_donnees,
       tv.maj_le
  FROM public.v_tonnage_voyages tv
  LEFT JOIN public.vehicles v ON v.id = tv.vehicle_id
  LEFT JOIN LATERAL public.charge_cible_a(tv.vehicle_id, tv.jour) cc ON cc.id IS NOT NULL;
COMMENT ON VIEW public.v_charge_rotations IS
  'D-234 : charge par rotation livree, tonnage retenu (D-256) compare a la charge cible de l''engin a la date du voyage ; provisoire separe ; sans cible ou sans tonnage = NULL et motif.';
REVOKE ALL ON public.v_charge_rotations FROM PUBLIC, anon;
GRANT SELECT ON public.v_charge_rotations TO authenticated, service_role;

-- 3. Messages courts du chauffeur --------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.messages_courts_chauffeur (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]{1,39}$'),
  libelle text NOT NULL CHECK (char_length(btrim(libelle)) BETWEEN 2 AND 60),
  ordre integer NOT NULL DEFAULT 100 CHECK (ordre BETWEEN 0 AND 9999),
  actif boolean NOT NULL DEFAULT true,
  decision text NOT NULL DEFAULT 'D-234',
  cree_le timestamptz NOT NULL DEFAULT now(),
  modifie_le timestamptz,
  modifie_par uuid REFERENCES auth.users(id)
);
COMMENT ON TABLE public.messages_courts_chauffeur IS
  'D-234 : catalogue des messages courts predefinis du chauffeur vers le bureau ; referentiel de travail parametrable par l''administrateur ; un code ne se supprime pas, il se desactive.';

CREATE TABLE IF NOT EXISTS public.messages_courts_journal (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code text NOT NULL REFERENCES public.messages_courts_chauffeur(code),
  action text NOT NULL CHECK (action IN ('creation', 'modification')),
  avant jsonb, apres jsonb NOT NULL,
  motif text NOT NULL CHECK (char_length(btrim(motif)) >= 5),
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE FUNCTION public.messages_courts_garde()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_TABLE_NAME = 'messages_courts_journal' AND TG_OP <> 'INSERT' THEN
    RAISE EXCEPTION 'Journal des messages courts immuable' USING ERRCODE = '42501';
  END IF;
  IF TG_OP IN ('DELETE', 'TRUNCATE') THEN
    RAISE EXCEPTION 'Un message court ne se supprime pas : le desactiver' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'UPDATE' THEN RETURN NEW; END IF;
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.messages_courts_garde() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS messages_courts_garde ON public.messages_courts_chauffeur;
CREATE TRIGGER messages_courts_garde BEFORE DELETE ON public.messages_courts_chauffeur
  FOR EACH ROW EXECUTE FUNCTION public.messages_courts_garde();
DROP TRIGGER IF EXISTS messages_courts_garde_vidage ON public.messages_courts_chauffeur;
CREATE TRIGGER messages_courts_garde_vidage BEFORE TRUNCATE ON public.messages_courts_chauffeur
  FOR EACH STATEMENT EXECUTE FUNCTION public.messages_courts_garde();
DROP TRIGGER IF EXISTS messages_courts_journal_garde ON public.messages_courts_journal;
CREATE TRIGGER messages_courts_journal_garde BEFORE UPDATE OR DELETE ON public.messages_courts_journal
  FOR EACH ROW EXECUTE FUNCTION public.messages_courts_garde();
DROP TRIGGER IF EXISTS messages_courts_journal_garde_vidage ON public.messages_courts_journal;
CREATE TRIGGER messages_courts_journal_garde_vidage BEFORE TRUNCATE ON public.messages_courts_journal
  FOR EACH STATEMENT EXECUTE FUNCTION public.messages_courts_garde();

ALTER TABLE public.messages_courts_chauffeur ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages_courts_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.messages_courts_chauffeur FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.messages_courts_journal FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.messages_courts_chauffeur, public.messages_courts_journal TO authenticated;
GRANT ALL ON public.messages_courts_chauffeur, public.messages_courts_journal TO service_role;
DROP POLICY IF EXISTS lecture ON public.messages_courts_chauffeur;
CREATE POLICY lecture ON public.messages_courts_chauffeur FOR SELECT TO authenticated
  USING (public.has_module_view('trips') OR public.is_admin());
DROP POLICY IF EXISTS lecture ON public.messages_courts_journal;
CREATE POLICY lecture ON public.messages_courts_journal FOR SELECT TO authenticated
  USING (public.is_admin());

-- Referentiel de travail (D-234) : libelles proposes, a confirmer ou modifier par
-- l'administrateur ; jamais reecrits par une nouvelle application de la migration.
INSERT INTO public.messages_courts_chauffeur (code, libelle, ordre) VALUES
  ('j_arrive', 'J''arrive', 10),
  ('attente_chargement', 'En attente au chargement', 20),
  ('charge_en_route', 'Chargé, en route', 30),
  ('file_pesee', 'File à la pesée', 40),
  ('attente_dechargement', 'En attente au déchargement', 50),
  ('retard_route', 'Retard sur la route', 60)
ON CONFLICT (code) DO NOTHING;

CREATE OR REPLACE FUNCTION public.definir_message_court(
  p_code text, p_libelle text, p_ordre integer, p_actif boolean, p_motif text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_code text := lower(btrim(coalesce(p_code, ''))); v_lib text := btrim(coalesce(p_libelle, ''));
  v_motif text := btrim(coalesce(p_motif, '')); m public.messages_courts_chauffeur; n public.messages_courts_chauffeur;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_code !~ '^[a-z][a-z0-9_]{1,39}$' THEN
    RAISE EXCEPTION 'Code attendu : lettres minuscules, chiffres et _ (2 a 40 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_lib) < 2 OR char_length(v_lib) > 60 THEN
    RAISE EXCEPTION 'Libelle de 2 a 60 caracteres' USING ERRCODE = '22023';
  END IF;
  IF p_ordre IS NULL OR p_ordre < 0 OR p_ordre > 9999 THEN
    RAISE EXCEPTION 'Ordre entre 0 et 9999' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.messages_courts_chauffeur WHERE code = v_code FOR UPDATE;
  IF FOUND THEN
    UPDATE public.messages_courts_chauffeur
       SET libelle = v_lib, ordre = p_ordre, actif = coalesce(p_actif, actif), modifie_le = clock_timestamp(), modifie_par = auth.uid()
     WHERE code = v_code RETURNING * INTO n;
    INSERT INTO public.messages_courts_journal (code, action, avant, apres, motif, auteur)
    VALUES (v_code, 'modification', to_jsonb(m), to_jsonb(n), v_motif, auth.uid());
  ELSE
    INSERT INTO public.messages_courts_chauffeur (code, libelle, ordre, actif, modifie_le, modifie_par)
    VALUES (v_code, v_lib, p_ordre, coalesce(p_actif, true), clock_timestamp(), auth.uid()) RETURNING * INTO n;
    INSERT INTO public.messages_courts_journal (code, action, avant, apres, motif, auteur)
    VALUES (v_code, 'creation', NULL, to_jsonb(n), v_motif, auth.uid());
  END IF;
  RETURN v_code;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_message_court(text, text, integer, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_message_court(text, text, integer, boolean, text) TO authenticated, service_role;

INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision) VALUES
  ('message_chauffeur', 'Message court du chauffeur', ARRAY['chauffeur'], 'trips', 'information', false, true, 'D-234')
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, decision = EXCLUDED.decision;

-- Message court depuis la tablette : code actif du catalogue ; camion = association
-- a l'heure de capture ; chauffeur = service ouvert (non exige) ; voyage engage
-- derive par le serveur, celui envoye conserve s'il differe ; site = depart du
-- voyage engage, sinon aucun. Information : statut non_requise, aucun dossier
-- (dossier_ouvrir_evenement : non_requise sans regle). Libelle fige dans donnees.
CREATE OR REPLACE FUNCTION public.appareil_envoyer_message_court(
  p_client_id uuid, p_capture_le timestamptz, p_code text,
  p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'message_chauffeur');
  v_code text := lower(btrim(coalesce(p_code, '')));
  v_emetteur text := 'appareil:' || d.id::text;
  m public.messages_courts_chauffeur; v_camion uuid; s public.services_appareil; v_trip uuid; v_site uuid;
  v_incoherences jsonb := '[]'::jsonb; v_donnees jsonb;
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.messages_courts_chauffeur WHERE code = v_code AND actif;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'message_inconnu : message court inconnu ou desactive (%)', p_code USING ERRCODE = '22023';
  END IF;
  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  s := public.gps_service_appareil_a(d.id, p_capture_le);
  v_trip := public.terrain_voyage_engage(v_camion, s.driver_id);
  IF v_trip IS NOT NULL THEN
    SELECT departure_site_id INTO v_site FROM public.trips WHERE id = v_trip;
  END IF;
  IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM s.driver_id THEN
    v_incoherences := v_incoherences || to_jsonb(CASE WHEN s.id IS NULL THEN 'aucun_service_a_la_capture' ELSE 'chauffeur_different_du_service' END);
  END IF;
  IF p_trip_id IS NOT NULL AND p_trip_id IS DISTINCT FROM v_trip THEN
    v_incoherences := v_incoherences || to_jsonb('voyage_different_du_voyage_engage'::text);
  END IF;
  v_donnees := jsonb_strip_nulls(jsonb_build_object('code', m.code, 'libelle', m.libelle,
    'chauffeur_declare', CASE WHEN p_driver_id IS DISTINCT FROM s.driver_id THEN p_driver_id END,
    'voyage_declare', CASE WHEN p_trip_id IS DISTINCT FROM v_trip THEN p_trip_id END));
  IF jsonb_array_length(v_incoherences) > 0 THEN
    v_donnees := v_donnees || jsonb_build_object('incoherences', v_incoherences);
  END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, capture_le, auteur, emetteur, client_id, statut)
  VALUES ('message_chauffeur', 'chauffeur', 'information', 'trips', v_camion, s.driver_id, v_trip, s.id, d.id,
    v_site, NULL, v_donnees, p_capture_le, NULL, v_emetteur, p_client_id::text, 'non_requise')
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RETURN public.terrain_saisie_existante(p_client_id, 'message_chauffeur');
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', 'message_chauffeur', 'code', m.code, 'appareil_id', d.id, 'vehicle_id', v_camion,
                       'trip_id', v_trip, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;

-- 4. Probleme pneumatique avec position ----------------------------------------------------------
-- Positions du plan d'essieux de l'engin (D-091) ; liste vide et note si aucune configuration.
CREATE OR REPLACE FUNCTION public.terrain_positions_pneus(p_camion uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_conf uuid := public.configuration_pneus_engin(p_camion); c public.pneus_configurations;
BEGIN
  IF v_conf IS NULL THEN
    RETURN jsonb_build_object('configuration', NULL, 'a_verifier', NULL, 'positions', '[]'::jsonb,
      'note', 'Aucun plan d''essieux pour le modele de cet engin : position facultative, non verifiee.');
  END IF;
  SELECT * INTO c FROM public.pneus_configurations WHERE id = v_conf;
  RETURN jsonb_build_object('configuration', c.code, 'a_verifier', c.a_verifier,
    'positions', coalesce((SELECT jsonb_agg(jsonb_build_object('code', p.code, 'libelle', p.libelle, 'essieu', p.essieu,
                                                               'cote', p.cote, 'rang', p.rang, 'secours', p.secours)
                                            ORDER BY p.secours, p.ordre NULLS LAST, p.essieu NULLS LAST, p.code)
                             FROM public.pneus_configuration_positions p
                            WHERE p.configuration_id = v_conf AND p.actif), '[]'::jsonb),
    'note', NULL);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_positions_pneus(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_positions_pneus(uuid) TO service_role;

-- Meme regle que declarer_evenement_terrain (D-216) pour le type probleme_pneumatique
-- (camion, site du camion, chauffeur du service, voyage du camion, idempotence),
-- plus la position : code du plan d'essieux de l'engin s'il existe (sinon refus),
-- conservee telle quelle et marquee non verifiee si l'engin n'a pas de plan.
CREATE OR REPLACE FUNCTION public.appareil_declarer_probleme_pneu(
  p_client_id uuid, p_capture_le timestamptz, p_position text DEFAULT NULL, p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'probleme_pneumatique');
  v_emetteur text := 'appareil:' || d.id::text;
  t public.evenements_types; v_camion uuid; v_site uuid; s public.services_appareil; v_trip uuid;
  v_pos text := public.normaliser_position_pneu(p_position); v_conf uuid; c public.pneus_configurations;
  p public.pneus_configuration_positions; v_pos_json jsonb;
  v_donnees jsonb := '{}'::jsonb; v_incoherences text[] := '{}';
  v_desc text := nullif(btrim(coalesce(p_description, '')), '');
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  SELECT * INTO t FROM public.evenements_types WHERE type = 'probleme_pneumatique' AND declarable_terrain;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'corps_invalide : type non declarable (probleme_pneumatique)' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_desc IS NOT NULL AND char_length(v_desc) > 2000 THEN
    RAISE EXCEPTION 'corps_invalide : description de 2000 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF v_pos IS NOT NULL AND char_length(v_pos) > 40 THEN
    RAISE EXCEPTION 'corps_invalide : position de 40 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR abs(p_latitude) > 90 OR abs(p_longitude) > 180 THEN
    RAISE EXCEPTION 'coordonnees_invalides : latitude et longitude ensemble, dans leurs bornes' USING ERRCODE = '22023';
  END IF;
  IF p_latitude IS NOT NULL AND p_position_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture de la position requise avec la position' USING ERRCODE = '22023';
  END IF;
  IF NOT public.terrain_nombre_fini(p_precision_m) OR (p_precision_m IS NOT NULL AND p_precision_m < 0) THEN
    RAISE EXCEPTION 'corps_invalide : precision finie et positive requise' USING ERRCODE = '22023';
  END IF;

  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  IF v_pos IS NOT NULL THEN
    v_conf := public.configuration_pneus_engin(v_camion);
    IF v_conf IS NULL THEN
      v_pos_json := jsonb_build_object('code', v_pos, 'verifiee', false);
    ELSE
      SELECT * INTO c FROM public.pneus_configurations WHERE id = v_conf;
      SELECT * INTO p FROM public.pneus_configuration_positions x WHERE x.configuration_id = v_conf AND x.code = v_pos AND x.actif;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'position_inconnue : position % absente du plan d''essieux de ce camion', v_pos USING ERRCODE = '22023';
      END IF;
      v_pos_json := jsonb_strip_nulls(jsonb_build_object('code', p.code, 'libelle', p.libelle, 'essieu', p.essieu, 'cote', p.cote,
        'rang', p.rang, 'secours', p.secours, 'configuration', c.code, 'verifiee', true));
    END IF;
    v_donnees := v_donnees || jsonb_build_object('position_pneu', v_pos_json);
  END IF;

  SELECT site_id INTO v_site FROM public.vehicles WHERE id = v_camion;
  s := public.gps_service_appareil_a(d.id, p_capture_le);
  IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM s.driver_id THEN
    v_donnees := v_donnees || jsonb_build_object('chauffeur_declare', p_driver_id);
    v_incoherences := array_append(v_incoherences, CASE WHEN s.id IS NULL THEN 'aucun_service_a_la_capture' ELSE 'chauffeur_different_du_service' END);
  END IF;
  IF p_trip_id IS NOT NULL THEN
    SELECT tr.id INTO v_trip FROM public.trips tr WHERE tr.id = p_trip_id AND tr.vehicle_id = v_camion;
    IF v_trip IS NULL THEN
      v_donnees := v_donnees || jsonb_build_object('voyage_declare', p_trip_id);
      v_incoherences := array_append(v_incoherences, 'voyage_hors_camion');
    END IF;
  END IF;
  IF cardinality(v_incoherences) > 0 THEN v_donnees := v_donnees || jsonb_build_object('incoherences', to_jsonb(v_incoherences)); END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, latitude, longitude, precision_m, position_capture_le, capture_le, auteur, emetteur, client_id, statut)
  VALUES ('probleme_pneumatique', 'chauffeur', t.gravite_defaut, t.module, v_camion, s.driver_id, v_trip, s.id, d.id,
    v_site, v_desc, v_donnees, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, p_capture_le, NULL, v_emetteur, p_client_id::text,
    CASE WHEN t.qualification_requise THEN 'a_qualifier' ELSE 'non_requise' END)
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RETURN public.terrain_saisie_existante(p_client_id, 'probleme_pneumatique');
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', 'probleme_pneumatique', 'source', 'chauffeur', 'appareil_id', d.id, 'vehicle_id', v_camion,
                       'position_pneu', v_pos_json, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;

-- Aucun appel RPC direct : seulement par appareil_synchroniser.
REVOKE EXECUTE ON FUNCTION public.appareil_envoyer_message_court(uuid, timestamptz, text, uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_envoyer_message_court(uuid, timestamptz, text, uuid, uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.appareil_declarer_probleme_pneu(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_declarer_probleme_pneu(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)
  TO service_role;
COMMENT ON FUNCTION public.appareil_envoyer_message_court(uuid, timestamptz, text, uuid, uuid) IS
  'D-234 : message court predefini du chauffeur vers le bureau (jeton X-SIGTB-Jeton, porte appareil_synchroniser) ; evenement d''information, idempotent.';
COMMENT ON FUNCTION public.appareil_declarer_probleme_pneu(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid) IS
  'D-234 : probleme pneumatique (D-216) avec position du pneu verifiee contre le plan d''essieux de l''engin ; evenement a qualifier, idempotent.';

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('appareil_envoyer_message_court', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Message court predefini du chauffeur vers le bureau depuis la tablette', 'D-234', ARRAY['appareil']),
  ('appareil_declarer_probleme_pneu', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Probleme pneumatique avec position du pneu depuis la tablette : evenement a qualifier', 'D-234', ARRAY['appareil'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- 5. Listes de la tablette : reprise de 20261231100000 (D-232), deux champs ajoutes, aucun retire --------
CREATE OR REPLACE FUNCTION public.appareil_listes_terrain()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  v public.vehicles;
BEGIN
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = v_camion;
  RETURN jsonb_build_object(
    'serveur_le', now(),
    'vehicule', jsonb_build_object('id', v.id, 'immatriculation', v.registration, 'type', v.vehicle_type),
    'causes_immobilisation', (SELECT jsonb_agg(jsonb_build_object('code', c.code, 'libelle', c.libelle))
                                FROM public.terrain_causes_immobilisation() c),
    'unites_compteur', jsonb_build_array(jsonb_build_object('code', 'km', 'libelle', 'Kilometres'),
                                         jsonb_build_object('code', 'heure', 'libelle', 'Heures moteur')),
    'moments_releve', jsonb_build_array(jsonb_build_object('code', 'prise_de_poste', 'libelle', 'Prise de poste'),
                                        jsonb_build_object('code', 'fin_de_poste', 'libelle', 'Fin de poste'),
                                        jsonb_build_object('code', 'plein_carburant', 'libelle', 'Plein de carburant'),
                                        jsonb_build_object('code', 'autre', 'libelle', 'Autre')),
    'unites_poids', jsonb_build_array(jsonb_build_object('code', 't', 'libelle', 'Tonnes'),
                                      jsonb_build_object('code', 'kg', 'libelle', 'Kilogrammes')),
    'voyages', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.id, 'reference', x.reference, 'etat', x.etat,
                                                             'date_prevue', x.planned_date) ORDER BY x.created_at DESC)
                           FROM (SELECT tr.id, tr.reference, tr.etat, tr.planned_date, tr.created_at
                                   FROM public.trips tr
                                  WHERE tr.vehicle_id = v_camion AND tr.planned_date >= current_date - 1
                                  ORDER BY tr.created_at DESC NULLS LAST LIMIT 20) x), '[]'::jsonb),
    -- D-217 : controle avant depart hors ligne.
    'points_controle_depart', public.terrain_points_controle_depart(v_camion),
    'controle_depart_exige', public.terrain_controle_depart_exige(),
    -- D-232 : defauts ouverts, derniere releve de passation (declarative), niveaux de carburant.
    'defauts_ouverts', public.terrain_defauts_ouverts(v_camion),
    'derniere_releve', public.terrain_derniere_releve(v_camion),
    'niveaux_carburant', public.terrain_niveaux_carburant(),
    -- D-234 : messages courts actifs et positions de pneus du camion.
    'messages_courts', coalesce((SELECT jsonb_agg(jsonb_build_object('code', m.code, 'libelle', m.libelle) ORDER BY m.ordre, m.code)
                                   FROM public.messages_courts_chauffeur m WHERE m.actif), '[]'::jsonb),
    'positions_pneus', public.terrain_positions_pneus(v_camion));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_listes_terrain() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_listes_terrain() TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_listes_terrain() IS
  'D-221, D-217, D-232, D-234 : listes de choix de la tablette (causes d''immobilisation, unites, moments, voyages recents, points de controle avant depart, exigence au depart, defauts ouverts, derniere releve, niveaux de carburant, messages courts actifs, positions de pneus du camion), avec l''heure du serveur ; jeton exige.';
