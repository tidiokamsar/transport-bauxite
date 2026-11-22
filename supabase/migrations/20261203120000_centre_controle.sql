/*
  Centre de controle (lot 9 du cahier directeur, D-160). Specification :
  docs/SIGTB_CONTROL_CENTER_SPEC.md.

  Le « Centre des decisions » (D-068) devient le poste de commandement :
  une file unique de dossiers a traiter, sans second module.

  Existant verifie avant creation : `evenements_operationnels` et son
  journal (D-159, qualification), `alerts` (registre D-068 ecrit par
  actualiser_alertes), `notifications` (D-056, lecture personnelle,
  marquer_notifications_lues), `mes_validations` (D-056, derniere
  definition : 20261121150000_decisions_hse.sql). Aucun ne porte le
  traitement (acquittement, affectation, intervention, resolution,
  validation, cloture) : un dossier est cree en aval de chaque evenement a
  traiter et de chaque alerte, sans modifier ces objets sauf par leurs
  colonnes de traitement deja prevues (qualification et rattachement de
  l'evenement, statut de l'alerte).

  1. `regles_controle` : regles configurables (type, source, conditions,
     seuil, duree, perimetre site, priorite, destinataires par role, delai
     de prise en charge, escalade, conditions de cloture). Valeurs par
     defaut du CDC directeur 11.3 marquees `a_confirmer`. Ecriture par
     `enregistrer_regle_controle` (administrateur), journal append-only.
     Les types geographiques (lot 7, `20261203100000`) et les types a venir
     (incident HSE grave, danger immediat, retard, incoherence de rotation,
     depart) ont leur regle sans dependre de leur migration : le type est
     un texte, la regle s'applique des que le type existe.
  2. `centre_controle_capacites` : capacites par role (CDC 11.4), lues par
     `centre_capacite` ; l'administrateur a toutes les capacites.
  3. `dossiers_controle` (un par evenement ou par alerte), journal
     append-only `dossiers_controle_journal`, objets crees
     `dossiers_controle_objets`. Cycle : a_qualifier -> ouvert -> acquitte
     -> affecte -> en_intervention -> resolu -> cloture (ou rejete a la
     qualification, ou cloture sans action motivee). Aucune suppression ;
     un dossier clos ou rejete ne change plus.
  4. Ouverture par declencheur (insertion d'un evenement ou d'une alerte),
     synchronisation de rattrapage `centre_synchroniser`, rappel et
     escalade `verifier_delais_controle` (tache du serveur, pg_cron
     inactif) et `actualiser_file_controle` (appelee par l'ecran).
  5. Notifications dans l'application (`notifications` : cle d'unicite
     anti-doublon, niveau), canaux `canaux_notification` (courriel
     desactive, SMS et push Android non activables), gabarits, table de
     sortie `notifications_sortie` (alimentee seulement si le courriel est
     active par l'administrateur).
  6. Transitions par fonctions serveur, separation resolution et
     validation, motif obligatoire pour rejeter ou clore sans action ;
     actions metier par les fonctions existantes (declarer_immobilisation,
     declarer_incident, demander_intervention_loueur) ou rattachement a un
     voyage, lien conserve.
  7. Lecture : vue `v_file_controle` (security_barrier, perimetre de
     l'objet source, position masquee hors D-151) ; `mes_validations`
     reprise de 20261121150000 avec les dossiers affectes et les
     resolutions a valider.

  Additive et idempotente (appliquee deux fois au rejeu).
*/

-- 0. Utilitaires -------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.centre_rang_priorite(p_priorite text)
RETURNS integer LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p_priorite WHEN 'critique' THEN 1 WHEN 'elevee' THEN 2 WHEN 'moyenne' THEN 3 WHEN 'information' THEN 4 ELSE 5 END;
$$;
GRANT EXECUTE ON FUNCTION public.centre_rang_priorite(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.centre_mon_role()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT pr.role::text FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active';
$$;
REVOKE EXECUTE ON FUNCTION public.centre_mon_role() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.centre_mon_role() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.centre_journal_immuable()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'Journal du centre de controle immuable : aucune modification ni suppression' USING ERRCODE = '42501';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.centre_journal_immuable() FROM PUBLIC, anon, authenticated;

-- Roles valides de l'enum, hors chauffeur (le chauffeur declare par la tablette).
CREATE OR REPLACE FUNCTION public.centre_roles_valides(p_roles text[])
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT coalesce(bool_and(r IN (SELECT e.enumlabel::text FROM pg_enum e WHERE e.enumtypid = 'public.user_role'::regtype) AND r <> 'driver'), true)
    FROM unnest(coalesce(p_roles, '{}')) r;
$$;
REVOKE EXECUTE ON FUNCTION public.centre_roles_valides(text[]) FROM PUBLIC, anon, authenticated;

-- 1. Capacites par role (CDC 11.4) ---------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.centre_controle_capacites (
  role text NOT NULL,
  capacite text NOT NULL CHECK (capacite IN ('qualifier', 'acquitter', 'affecter', 'intervenir', 'valider', 'cloturer')),
  accorde boolean NOT NULL DEFAULT true,
  a_confirmer boolean NOT NULL DEFAULT true,
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (role, capacite)
);
COMMENT ON TABLE public.centre_controle_capacites IS 'D-160 : capacites du centre de controle par role (CDC 11.4) ; l''administrateur les a toutes ; ecriture par definir_capacite_centre.';
ALTER TABLE public.centre_controle_capacites ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.centre_controle_capacites FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.centre_controle_capacites TO authenticated;
GRANT ALL ON public.centre_controle_capacites TO service_role;
DROP POLICY IF EXISTS lecture ON public.centre_controle_capacites;
CREATE POLICY lecture ON public.centre_controle_capacites FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);

-- Centre de controle = exploitation (operations_manager) ; dispatch =
-- operations_manager et fleet_manager (D-012) ; maintenance =
-- maintenance_chief ; responsable d'exploitation = director (supervision,
-- validation) ; chauffeur : declaration par la tablette seulement.
INSERT INTO public.centre_controle_capacites (role, capacite) VALUES
  ('operations_manager', 'qualifier'), ('operations_manager', 'acquitter'), ('operations_manager', 'affecter'),
  ('operations_manager', 'intervenir'), ('operations_manager', 'valider'), ('operations_manager', 'cloturer'),
  ('fleet_manager', 'acquitter'), ('fleet_manager', 'affecter'), ('fleet_manager', 'intervenir'),
  ('maintenance_chief', 'acquitter'), ('maintenance_chief', 'intervenir'),
  ('director', 'acquitter'), ('director', 'affecter'), ('director', 'valider'), ('director', 'cloturer')
ON CONFLICT (role, capacite) DO NOTHING;

CREATE OR REPLACE FUNCTION public.centre_capacite(p_capacite text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.is_admin() OR EXISTS (
    SELECT 1 FROM public.profiles pr JOIN public.centre_controle_capacites c ON c.role = pr.role::text
     WHERE pr.id = auth.uid() AND pr.status = 'active' AND c.capacite = p_capacite AND c.accorde);
$$;
REVOKE EXECUTE ON FUNCTION public.centre_capacite(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.centre_capacite(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.mes_capacites_centre()
RETURNS text[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(array_agg(c ORDER BY c), '{}')
    FROM unnest(ARRAY['qualifier', 'acquitter', 'affecter', 'intervenir', 'valider', 'cloturer']) c
   WHERE public.centre_capacite(c);
$$;
REVOKE EXECUTE ON FUNCTION public.mes_capacites_centre() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mes_capacites_centre() TO authenticated;

CREATE OR REPLACE FUNCTION public.definir_capacite_centre(p_role text, p_capacite text, p_accorde boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Configuration reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_role IS NULL OR NOT public.centre_roles_valides(ARRAY[p_role]) OR p_role = 'admin' THEN
    RAISE EXCEPTION 'Role inconnu ou non configurable : %', p_role USING ERRCODE = '22023';
  END IF;
  IF p_capacite NOT IN ('qualifier', 'acquitter', 'affecter', 'intervenir', 'valider', 'cloturer') OR p_accorde IS NULL THEN
    RAISE EXCEPTION 'Capacite inconnue : %', p_capacite USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.centre_controle_capacites (role, capacite, accorde, a_confirmer, modifie_par, modifie_le)
  VALUES (p_role, p_capacite, p_accorde, false, auth.uid(), now())
  ON CONFLICT (role, capacite) DO UPDATE SET accorde = EXCLUDED.accorde, a_confirmer = false, modifie_par = EXCLUDED.modifie_par, modifie_le = now();
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_capacite_centre(text, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_capacite_centre(text, text, boolean) TO authenticated;

-- 2. Regles configurables ------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.regles_controle (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE CHECK (code ~ '^[a-z0-9_]{3,60}$'),
  libelle text NOT NULL CHECK (char_length(btrim(libelle)) BETWEEN 3 AND 200),
  origine text NOT NULL CHECK (origine IN ('evenement', 'alerte')),
  type_evenement text NOT NULL CHECK (type_evenement ~ '^[a-z_]{3,60}$'),
  source text CHECK (source IS NULL OR source ~ '^[a-z_]{3,40}$'),
  conditions jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(conditions) = 'object'),
  seuil numeric CHECK (seuil IS NULL OR seuil > 0),
  unite_seuil text,
  duree_minutes integer CHECK (duree_minutes IS NULL OR duree_minutes > 0),
  site_id uuid REFERENCES public.sites(id),
  priorite text NOT NULL CHECK (priorite IN ('critique', 'elevee', 'moyenne', 'information')),
  ouvrir_dossier boolean NOT NULL DEFAULT true,
  roles_destinataires text[] NOT NULL DEFAULT '{}',
  delai_prise_en_charge_minutes integer CHECK (delai_prise_en_charge_minutes IS NULL OR delai_prise_en_charge_minutes > 0),
  escalade_roles text[] NOT NULL DEFAULT '{}',
  escalade_delai_minutes integer CHECK (escalade_delai_minutes IS NULL OR escalade_delai_minutes > 0),
  validation_requise boolean NOT NULL DEFAULT true,
  separation_resolution_validation boolean NOT NULL DEFAULT true,
  actif boolean NOT NULL DEFAULT true,
  a_confirmer boolean NOT NULL DEFAULT true,
  decision text NOT NULL DEFAULT 'D-160',
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT separation_resolution_validation OR validation_requise)
);
COMMENT ON TABLE public.regles_controle IS 'D-160 : regles du centre de controle (CDC directeur 5.4, 11.3) ; type_evenement = type d''evenement operationnel (y compris types a venir) ou regle d''alerte D-068 ; valeurs par defaut a_confirmer ; ecriture par enregistrer_regle_controle.';
COMMENT ON COLUMN public.regles_controle.conditions IS 'Conditions supplementaires ; reconnue : {"gravites": [...]} (gravite de l''evenement). Les seuils de detection GPS restent les reglages gps_* (D-159).';
COMMENT ON COLUMN public.regles_controle.seuil IS 'Seuil documentaire de la regle (unite_seuil) ; la detection elle-meme est faite par la source (D-068, D-159).';
CREATE INDEX IF NOT EXISTS regles_controle_type_idx ON public.regles_controle (origine, type_evenement) WHERE actif;
ALTER TABLE public.regles_controle ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.regles_controle FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.regles_controle TO authenticated;
GRANT ALL ON public.regles_controle TO service_role;
DROP POLICY IF EXISTS lecture ON public.regles_controle;
CREATE POLICY lecture ON public.regles_controle FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);

CREATE TABLE IF NOT EXISTS public.regles_controle_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  regle_id uuid NOT NULL REFERENCES public.regles_controle(id),
  avant jsonb,
  apres jsonb NOT NULL,
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.regles_controle_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.regles_controle_journal FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.regles_controle_journal TO authenticated;
GRANT ALL ON public.regles_controle_journal TO service_role;
DROP POLICY IF EXISTS lecture ON public.regles_controle_journal;
CREATE POLICY lecture ON public.regles_controle_journal FOR SELECT TO authenticated USING (public.is_admin());
DROP TRIGGER IF EXISTS regles_controle_journal_immuable ON public.regles_controle_journal;
CREATE TRIGGER regles_controle_journal_immuable BEFORE UPDATE OR DELETE ON public.regles_controle_journal
  FOR EACH ROW EXECUTE FUNCTION public.centre_journal_immuable();

-- Valeurs par defaut du CDC directeur 11.3, a confirmer par le proprietaire.
-- Delais de prise en charge et d'escalade : propositions (critique 15 min,
-- elevee 30 min, moyenne 60 min), jamais presentees comme confirmees.
INSERT INTO public.regles_controle (code, libelle, origine, type_evenement, source, priorite, ouvrir_dossier, roles_destinataires,
  delai_prise_en_charge_minutes, escalade_roles, escalade_delai_minutes, validation_requise, separation_resolution_validation) VALUES
  ('accident', 'Accident', 'evenement', 'accident', NULL, 'critique', true, ARRAY['operations_manager', 'director'], 15, ARRAY['director'], 15, true, true),
  ('incident_hse_grave', 'Incident HSE grave', 'evenement', 'incident_hse_grave', NULL, 'critique', true, ARRAY['operations_manager', 'director'], 15, ARRAY['director'], 15, true, true),
  ('danger_immediat', 'Danger immediat', 'evenement', 'danger_immediat', NULL, 'critique', true, ARRAY['operations_manager', 'director'], 15, ARRAY['director'], 15, true, true),
  ('panne', 'Panne', 'evenement', 'panne', NULL, 'elevee', true, ARRAY['operations_manager', 'maintenance_chief'], 30, ARRAY['director'], 30, true, true),
  ('immobilisation_anormale', 'Immobilisation anormale', 'alerte', 'immobilisation_longue', NULL, 'elevee', true, ARRAY['operations_manager', 'maintenance_chief'], 30, ARRAY['director'], 30, true, true),
  ('sortie_zone_sensible', 'Sortie de zone sensible', 'evenement', 'sortie_zone_sensible', 'georeperage', 'elevee', true, ARRAY['operations_manager', 'fleet_manager'], 30, ARRAY['director'], 30, true, true),
  ('arret_prolonge', 'Arret prolonge', 'evenement', 'arret_prolonge', NULL, 'moyenne', true, ARRAY['operations_manager', 'fleet_manager'], 60, ARRAY['director'], 60, false, false),
  ('perte_communication', 'Perte de communication', 'evenement', 'perte_communication', NULL, 'moyenne', true, ARRAY['operations_manager', 'fleet_manager'], 60, ARRAY['director'], 60, false, false),
  ('retard', 'Retard', 'evenement', 'retard', NULL, 'moyenne', true, ARRAY['operations_manager', 'fleet_manager'], 60, ARRAY['director'], 60, false, false),
  ('incoherence_rotation', 'Incoherence de rotation', 'evenement', 'incoherence_rotation', NULL, 'moyenne', true, ARRAY['operations_manager', 'fleet_manager'], 60, ARRAY['director'], 60, false, false),
  ('anomalie', 'Anomalie declaree', 'evenement', 'anomalie', NULL, 'moyenne', true, ARRAY['operations_manager'], 60, ARRAY['director'], 60, false, false),
  ('probleme_chargement', 'Probleme de chargement', 'evenement', 'probleme_chargement', NULL, 'moyenne', true, ARRAY['operations_manager', 'fleet_manager'], 60, ARRAY['director'], 60, false, false),
  ('observation', 'Observation', 'evenement', 'observation', NULL, 'information', true, ARRAY['operations_manager'], NULL, '{}', NULL, false, false),
  ('arrivee', 'Arrivee', 'evenement', 'arrivee_declaree', NULL, 'information', false, ARRAY['operations_manager'], NULL, '{}', NULL, false, false),
  ('depart', 'Depart', 'evenement', 'depart_declare', NULL, 'information', false, ARRAY['operations_manager'], NULL, '{}', NULL, false, false),
  ('reprise_gps', 'Reprise GPS', 'evenement', 'reprise_communication', NULL, 'information', false, ARRAY['operations_manager'], NULL, '{}', NULL, false, false),
  ('pause_debut', 'Debut de pause', 'evenement', 'pause_debut', NULL, 'information', false, ARRAY['operations_manager'], NULL, '{}', NULL, false, false),
  ('pause_fin', 'Fin de pause', 'evenement', 'pause_fin', NULL, 'information', false, ARRAY['operations_manager'], NULL, '{}', NULL, false, false)
ON CONFLICT (code) DO NOTHING;

CREATE OR REPLACE FUNCTION public.regle_controle_pour(p_origine text, p_type text, p_source text, p_site uuid, p_gravite text)
RETURNS public.regles_controle LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT r.* FROM public.regles_controle r
   WHERE r.actif AND r.origine = p_origine AND r.type_evenement = p_type
     AND (r.source IS NULL OR r.source = p_source)
     AND (r.site_id IS NULL OR r.site_id = p_site)
     AND (NOT (r.conditions ? 'gravites') OR (p_gravite IS NOT NULL AND r.conditions -> 'gravites' ? p_gravite))
   ORDER BY (r.site_id IS NOT NULL) DESC, (r.source IS NOT NULL) DESC, (r.conditions <> '{}'::jsonb) DESC, r.code
   LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.regle_controle_pour(text, text, text, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.regle_controle_pour(text, text, text, uuid, text) TO service_role;

CREATE OR REPLACE FUNCTION public.enregistrer_regle_controle(p_regle jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  avant public.regles_controle; v_id uuid; v_code text := lower(btrim(coalesce(p_regle ->> 'code', '')));
  v_dest text[]; v_esc text[];
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Configuration reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_regle IS NULL OR jsonb_typeof(p_regle) <> 'object' THEN
    RAISE EXCEPTION 'Regle attendue sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  v_dest := ARRAY(SELECT jsonb_array_elements_text(coalesce(p_regle -> 'roles_destinataires', '[]'::jsonb)));
  v_esc := ARRAY(SELECT jsonb_array_elements_text(coalesce(p_regle -> 'escalade_roles', '[]'::jsonb)));
  IF NOT public.centre_roles_valides(v_dest) OR NOT public.centre_roles_valides(v_esc) THEN
    RAISE EXCEPTION 'Role destinataire inconnu (roles de l''application, hors chauffeur)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO avant FROM public.regles_controle WHERE code = v_code FOR UPDATE;
  INSERT INTO public.regles_controle AS r (code, libelle, origine, type_evenement, source, conditions, seuil, unite_seuil, duree_minutes,
    site_id, priorite, ouvrir_dossier, roles_destinataires, delai_prise_en_charge_minutes, escalade_roles, escalade_delai_minutes,
    validation_requise, separation_resolution_validation, actif, a_confirmer, decision, modifie_par, modifie_le)
  VALUES (v_code, btrim(coalesce(p_regle ->> 'libelle', '')), p_regle ->> 'origine', p_regle ->> 'type_evenement',
    nullif(btrim(coalesce(p_regle ->> 'source', '')), ''), coalesce(p_regle -> 'conditions', '{}'::jsonb),
    (p_regle ->> 'seuil')::numeric, nullif(btrim(coalesce(p_regle ->> 'unite_seuil', '')), ''), (p_regle ->> 'duree_minutes')::integer,
    (p_regle ->> 'site_id')::uuid, p_regle ->> 'priorite', coalesce((p_regle ->> 'ouvrir_dossier')::boolean, true), v_dest,
    (p_regle ->> 'delai_prise_en_charge_minutes')::integer, v_esc, (p_regle ->> 'escalade_delai_minutes')::integer,
    coalesce((p_regle ->> 'validation_requise')::boolean, true), coalesce((p_regle ->> 'separation_resolution_validation')::boolean, true),
    coalesce((p_regle ->> 'actif')::boolean, true), coalesce((p_regle ->> 'a_confirmer')::boolean, false),
    coalesce(nullif(btrim(coalesce(p_regle ->> 'decision', '')), ''), 'D-160'), auth.uid(), now())
  ON CONFLICT (code) DO UPDATE SET libelle = EXCLUDED.libelle, origine = EXCLUDED.origine, type_evenement = EXCLUDED.type_evenement,
    source = EXCLUDED.source, conditions = EXCLUDED.conditions, seuil = EXCLUDED.seuil, unite_seuil = EXCLUDED.unite_seuil,
    duree_minutes = EXCLUDED.duree_minutes, site_id = EXCLUDED.site_id, priorite = EXCLUDED.priorite, ouvrir_dossier = EXCLUDED.ouvrir_dossier,
    roles_destinataires = EXCLUDED.roles_destinataires, delai_prise_en_charge_minutes = EXCLUDED.delai_prise_en_charge_minutes,
    escalade_roles = EXCLUDED.escalade_roles, escalade_delai_minutes = EXCLUDED.escalade_delai_minutes,
    validation_requise = EXCLUDED.validation_requise, separation_resolution_validation = EXCLUDED.separation_resolution_validation,
    actif = EXCLUDED.actif, a_confirmer = EXCLUDED.a_confirmer, decision = EXCLUDED.decision, modifie_par = EXCLUDED.modifie_par, modifie_le = now()
  RETURNING r.id INTO v_id;
  INSERT INTO public.regles_controle_journal (regle_id, avant, apres, auteur)
  SELECT v_id, CASE WHEN avant.id IS NULL THEN NULL ELSE to_jsonb(avant) END, to_jsonb(r), auth.uid() FROM public.regles_controle r WHERE r.id = v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_regle_controle(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_regle_controle(jsonb) TO authenticated;

-- 3. Canaux, gabarits et sortie des notifications --------------------------------------------
CREATE TABLE IF NOT EXISTS public.canaux_notification (
  canal text PRIMARY KEY CHECK (canal IN ('application', 'courriel', 'sms', 'push_android')),
  actif boolean NOT NULL DEFAULT false,
  note text NOT NULL,
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz NOT NULL DEFAULT now(),
  -- SMS (payant, arret D-069) et push Android (Firebase externe) : jamais
  -- actifs sans developpement et decision du proprietaire.
  CHECK (canal NOT IN ('sms', 'push_android') OR NOT actif),
  CHECK (canal <> 'application' OR actif)
);
COMMENT ON TABLE public.canaux_notification IS 'D-160 : canaux de notification ; application actif ; courriel prepare et desactive (decision du proprietaire) ; SMS et push Android non activables.';
ALTER TABLE public.canaux_notification ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.canaux_notification FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.canaux_notification TO authenticated;
GRANT ALL ON public.canaux_notification TO service_role;
DROP POLICY IF EXISTS lecture ON public.canaux_notification;
CREATE POLICY lecture ON public.canaux_notification FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);
INSERT INTO public.canaux_notification (canal, actif, note) VALUES
  ('application', true, 'Notifications dans l''application (table notifications, accuse de lecture).'),
  ('courriel', false, 'Prepare (gabarit, table de sortie) ; activation par l''administrateur sur decision du proprietaire ; envoi par le SMTP de la pile (tache a installer).'),
  ('sms', false, 'Non disponible : service payant (arret D-069), a activer par decision du proprietaire et developpement.'),
  ('push_android', false, 'Non disponible : Firebase Cloud Messaging externe, a activer par decision du proprietaire et developpement.')
ON CONFLICT (canal) DO NOTHING;

CREATE OR REPLACE FUNCTION public.definir_canal_notification(p_canal text, p_actif boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Configuration reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_canal IS DISTINCT FROM 'courriel' OR p_actif IS NULL THEN
    RAISE EXCEPTION 'Seul le canal courriel se regle ici ; SMS et push Android demandent une decision du proprietaire et un developpement' USING ERRCODE = '22023';
  END IF;
  UPDATE public.canaux_notification SET actif = p_actif, modifie_par = auth.uid(), modifie_le = now() WHERE canal = p_canal;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_canal_notification(text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_canal_notification(text, boolean) TO authenticated;

CREATE TABLE IF NOT EXISTS public.gabarits_notification (
  code text NOT NULL,
  canal text NOT NULL REFERENCES public.canaux_notification(canal),
  sujet text NOT NULL,
  corps text NOT NULL,
  PRIMARY KEY (code, canal)
);
COMMENT ON TABLE public.gabarits_notification IS 'D-160 : gabarits des notifications ; variables {titre}, {message}, {niveau}.';
ALTER TABLE public.gabarits_notification ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gabarits_notification FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.gabarits_notification TO authenticated;
GRANT ALL ON public.gabarits_notification TO service_role;
DROP POLICY IF EXISTS lecture ON public.gabarits_notification;
CREATE POLICY lecture ON public.gabarits_notification FOR SELECT TO authenticated USING (public.is_admin());
INSERT INTO public.gabarits_notification (code, canal, sujet, corps) VALUES
  ('dossier_controle', 'courriel', '[SIGTB] {niveau} : {titre}',
   E'Bonjour,\n\n{message}\n\nOuvrir le Centre des decisions dans SIGTB pour traiter ce dossier.\nCe message est envoye par SIGTB ; une notification envoyee n''est pas un evenement traite.')
ON CONFLICT (code, canal) DO NOTHING;

ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS cle_unicite text;
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS niveau text;
COMMENT ON COLUMN public.notifications.cle_unicite IS 'D-160 : anti-doublon (une notification par destinataire et par cle).';
CREATE UNIQUE INDEX IF NOT EXISTS notifications_cle_uq ON public.notifications (user_id, cle_unicite) WHERE cle_unicite IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.notifications_sortie (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notification_id uuid NOT NULL REFERENCES public.notifications(id),
  canal text NOT NULL REFERENCES public.canaux_notification(canal),
  user_id uuid NOT NULL REFERENCES auth.users(id),
  gabarit text NOT NULL,
  sujet text NOT NULL,
  corps text NOT NULL,
  statut text NOT NULL DEFAULT 'en_attente' CHECK (statut IN ('en_attente', 'envoye', 'echec', 'abandonne')),
  tentatives integer NOT NULL DEFAULT 0,
  cree_le timestamptz NOT NULL DEFAULT now(),
  traite_le timestamptz,
  erreur text,
  UNIQUE (notification_id, canal)
);
COMMENT ON TABLE public.notifications_sortie IS 'D-160 : file de sortie des canaux externes (courriel) ; alimentee seulement si le canal est actif ; l''adresse est lue a l''envoi (auth.users), jamais recopiee.';
ALTER TABLE public.notifications_sortie ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notifications_sortie FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.notifications_sortie TO authenticated;
GRANT ALL ON public.notifications_sortie TO service_role;
DROP POLICY IF EXISTS lecture ON public.notifications_sortie;
CREATE POLICY lecture ON public.notifications_sortie FOR SELECT TO authenticated USING (public.is_admin());

-- 4. Dossiers ------------------------------------------------------------------------------
CREATE SEQUENCE IF NOT EXISTS public.dossiers_controle_numero_seq;
REVOKE ALL ON SEQUENCE public.dossiers_controle_numero_seq FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.dossiers_controle (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  numero text NOT NULL UNIQUE,
  origine text NOT NULL CHECK (origine IN ('evenement', 'alerte')),
  evenement_id uuid UNIQUE REFERENCES public.evenements_operationnels(id),
  alerte_id uuid UNIQUE REFERENCES public.alerts(id),
  type text NOT NULL,
  source text NOT NULL,
  module text NOT NULL,
  regle_id uuid REFERENCES public.regles_controle(id),
  priorite text NOT NULL CHECK (priorite IN ('critique', 'elevee', 'moyenne', 'information')),
  titre text NOT NULL,
  site_id uuid REFERENCES public.sites(id),
  vehicle_id uuid REFERENCES public.vehicles(id),
  driver_id uuid REFERENCES public.drivers(id),
  trip_id uuid REFERENCES public.trips(id),
  detecte_le timestamptz,
  ouvert_le timestamptz NOT NULL DEFAULT now(),
  etat text NOT NULL CHECK (etat IN ('a_qualifier', 'ouvert', 'acquitte', 'affecte', 'en_intervention', 'resolu', 'cloture', 'rejete')),
  echeance_prise_en_charge timestamptz,
  validation_requise boolean NOT NULL,
  separation_requise boolean NOT NULL,
  qualifie_par uuid REFERENCES auth.users(id), qualifie_le timestamptz,
  acquitte_par uuid REFERENCES auth.users(id), acquitte_le timestamptz,
  affecte_a uuid REFERENCES auth.users(id), affecte_role text, affecte_par uuid REFERENCES auth.users(id), affecte_le timestamptz,
  consigne text CHECK (consigne IS NULL OR char_length(consigne) <= 2000),
  intervention_par uuid REFERENCES auth.users(id), intervention_le timestamptz,
  resolu_par uuid REFERENCES auth.users(id), resolu_le timestamptz,
  resolution text CHECK (resolution IS NULL OR char_length(resolution) <= 4000),
  valide_par uuid REFERENCES auth.users(id), valide_le timestamptz,
  cloture_par uuid REFERENCES auth.users(id), cloture_le timestamptz,
  motif_cloture text CHECK (motif_cloture IS NULL OR char_length(motif_cloture) <= 2000),
  sans_action boolean NOT NULL DEFAULT false,
  escalade_niveau smallint NOT NULL DEFAULT 0 CHECK (escalade_niveau BETWEEN 0 AND 2),
  derniere_relance_le timestamptz,
  CHECK ((origine = 'evenement') = (evenement_id IS NOT NULL)),
  CHECK ((origine = 'alerte') = (alerte_id IS NOT NULL)),
  CHECK (affecte_a IS NULL OR affecte_role IS NULL),
  CHECK (etat <> 'affecte' OR affecte_a IS NOT NULL OR affecte_role IS NOT NULL),
  CHECK (etat <> 'rejete' OR char_length(btrim(coalesce(motif_cloture, ''))) >= 5),
  CHECK (etat NOT IN ('resolu', 'cloture') OR sans_action OR char_length(btrim(coalesce(resolution, ''))) >= 5),
  CHECK (NOT sans_action OR (etat = 'cloture' AND char_length(btrim(coalesce(motif_cloture, ''))) >= 5)),
  CHECK (etat NOT IN ('cloture', 'rejete') OR cloture_le IS NOT NULL),
  CHECK (NOT separation_requise OR valide_par IS NULL OR valide_par IS DISTINCT FROM resolu_par)
);
COMMENT ON TABLE public.dossiers_controle IS 'D-160 : file unique du centre de controle (un dossier par evenement operationnel a traiter ou par alerte D-068) ; transitions par fonctions serveur ; jamais de suppression ; un dossier clos ou rejete ne change plus.';
CREATE INDEX IF NOT EXISTS dossiers_controle_ouverts_idx ON public.dossiers_controle (etat, priorite, ouvert_le) WHERE etat NOT IN ('cloture', 'rejete');
CREATE INDEX IF NOT EXISTS dossiers_controle_affecte_idx ON public.dossiers_controle (affecte_a) WHERE affecte_a IS NOT NULL;
CREATE INDEX IF NOT EXISTS dossiers_controle_site_idx ON public.dossiers_controle (site_id);

CREATE TABLE IF NOT EXISTS public.dossiers_controle_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  dossier_id uuid NOT NULL REFERENCES public.dossiers_controle(id),
  action text NOT NULL CHECK (action IN ('ouverture', 'qualification', 'rejet', 'doublon', 'priorite', 'notification', 'rappel', 'escalade',
    'acquittement', 'affectation', 'intervention', 'action_metier', 'resolution', 'refus_resolution', 'validation', 'cloture', 'cloture_sans_action')),
  etat_avant text,
  etat_apres text,
  motif text,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT clock_timestamp()
);
COMMENT ON TABLE public.dossiers_controle_journal IS 'D-160 : chronologie append-only d''un dossier (ouverture, qualification, notifications, acquittement, affectation, intervention, actions, resolution, validation, cloture).';
CREATE INDEX IF NOT EXISTS dossiers_controle_journal_idx ON public.dossiers_controle_journal (dossier_id, le);
DROP TRIGGER IF EXISTS dossiers_controle_journal_immuable ON public.dossiers_controle_journal;
CREATE TRIGGER dossiers_controle_journal_immuable BEFORE UPDATE OR DELETE ON public.dossiers_controle_journal
  FOR EACH ROW EXECUTE FUNCTION public.centre_journal_immuable();
DROP TRIGGER IF EXISTS dossiers_controle_journal_immuable_vidage ON public.dossiers_controle_journal;
CREATE TRIGGER dossiers_controle_journal_immuable_vidage BEFORE TRUNCATE ON public.dossiers_controle_journal
  FOR EACH STATEMENT EXECUTE FUNCTION public.centre_journal_immuable();

CREATE TABLE IF NOT EXISTS public.dossiers_controle_objets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  dossier_id uuid NOT NULL REFERENCES public.dossiers_controle(id),
  objet_type text NOT NULL CHECK (objet_type IN ('immobilisation', 'incident', 'intervention_loueur', 'voyage')),
  objet_id uuid NOT NULL,
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  UNIQUE (dossier_id, objet_type, objet_id)
);
COMMENT ON TABLE public.dossiers_controle_objets IS 'D-160 : objets metier crees ou rattaches depuis un dossier, par decision humaine et par les fonctions metier existantes ; append-only.';
DROP TRIGGER IF EXISTS dossiers_controle_objets_immuable ON public.dossiers_controle_objets;
CREATE TRIGGER dossiers_controle_objets_immuable BEFORE UPDATE OR DELETE ON public.dossiers_controle_objets
  FOR EACH ROW EXECUTE FUNCTION public.centre_journal_immuable();

CREATE OR REPLACE FUNCTION public.dossiers_controle_garde()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_fixes constant text[] := ARRAY['id', 'numero', 'origine', 'evenement_id', 'alerte_id', 'type', 'source', 'module', 'ouvert_le', 'detecte_le'];
BEGIN
  IF TG_OP IN ('DELETE', 'TRUNCATE') THEN
    RAISE EXCEPTION 'Un dossier du centre de controle ne se supprime pas : rejet ou cloture motives' USING ERRCODE = '42501';
  END IF;
  IF OLD.etat IN ('cloture', 'rejete') THEN
    RAISE EXCEPTION 'Dossier % : decision definitive', OLD.etat USING ERRCODE = '42501';
  END IF;
  IF (SELECT jsonb_object_agg(k, to_jsonb(NEW) -> k) FROM unnest(v_fixes) k)
     IS DISTINCT FROM (SELECT jsonb_object_agg(k, to_jsonb(OLD) -> k) FROM unnest(v_fixes) k) THEN
    RAISE EXCEPTION 'Origine d''un dossier immuable' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dossiers_controle_garde() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS dossiers_controle_garde ON public.dossiers_controle;
CREATE TRIGGER dossiers_controle_garde BEFORE UPDATE OR DELETE ON public.dossiers_controle
  FOR EACH ROW EXECUTE FUNCTION public.dossiers_controle_garde();
DROP TRIGGER IF EXISTS dossiers_controle_garde_vidage ON public.dossiers_controle;
CREATE TRIGGER dossiers_controle_garde_vidage BEFORE TRUNCATE ON public.dossiers_controle
  FOR EACH STATEMENT EXECUTE FUNCTION public.dossiers_controle_garde();

-- Lecture : perimetre de l'objet source (evenement D-159, alerte D-068), ou
-- dossier affecte au lecteur (personne ou role) dans son perimetre site.
CREATE OR REPLACE FUNCTION public.dossier_lisible(p_origine text, p_evenement uuid, p_alerte uuid, p_site uuid, p_affecte_a uuid, p_affecte_role text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT (p_origine = 'evenement' AND public.evenement_id_lisible(p_evenement))
      OR (p_origine = 'alerte' AND EXISTS (
            SELECT 1 FROM public.alerts a WHERE a.id = p_alerte
               AND (public.is_admin() OR public.has_module_view(coalesce(a.module, 'dashboard')))
               AND public.alerte_objet_permis(a.reference_type, a.reference_id, a.vehicle_id, a.site_id)))
      OR ((p_affecte_a = auth.uid() OR (p_affecte_role IS NOT NULL AND p_affecte_role = public.centre_mon_role()))
          AND public.site_permis(p_site));
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_lisible(text, uuid, uuid, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.dossier_lisible(text, uuid, uuid, uuid, uuid, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.dossier_id_lisible(p_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.dossiers_controle d WHERE d.id = p_id
                    AND public.dossier_lisible(d.origine, d.evenement_id, d.alerte_id, d.site_id, d.affecte_a, d.affecte_role));
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_id_lisible(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.dossier_id_lisible(uuid) TO authenticated, service_role;

ALTER TABLE public.dossiers_controle ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dossiers_controle_journal ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dossiers_controle_objets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dossiers_controle, public.dossiers_controle_journal, public.dossiers_controle_objets FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.dossiers_controle, public.dossiers_controle_journal, public.dossiers_controle_objets TO authenticated;
GRANT ALL ON public.dossiers_controle, public.dossiers_controle_journal, public.dossiers_controle_objets TO service_role;
DROP POLICY IF EXISTS lecture ON public.dossiers_controle;
CREATE POLICY lecture ON public.dossiers_controle FOR SELECT TO authenticated
  USING (public.dossier_lisible(origine, evenement_id, alerte_id, site_id, affecte_a, affecte_role));
DROP POLICY IF EXISTS lecture ON public.dossiers_controle_journal;
CREATE POLICY lecture ON public.dossiers_controle_journal FOR SELECT TO authenticated USING (public.dossier_id_lisible(dossier_id));
DROP POLICY IF EXISTS lecture ON public.dossiers_controle_objets;
CREATE POLICY lecture ON public.dossiers_controle_objets FOR SELECT TO authenticated USING (public.dossier_id_lisible(dossier_id));

-- 5. Journal et notifications internes -----------------------------------------------------
CREATE OR REPLACE FUNCTION public.dossier_journaliser(p_dossier uuid, p_action text, p_avant text, p_apres text, p_motif text, p_details jsonb DEFAULT '{}'::jsonb)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  INSERT INTO public.dossiers_controle_journal (dossier_id, action, etat_avant, etat_apres, motif, details, auteur)
  VALUES (p_dossier, p_action, p_avant, p_apres, nullif(btrim(coalesce(p_motif, '')), ''), coalesce(p_details, '{}'::jsonb), auth.uid());
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_journaliser(uuid, text, text, text, text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.dossier_journaliser(uuid, text, text, text, text, jsonb) TO service_role;

-- Comptes actifs des roles, dans le perimetre du site (meme regle que site_permis).
CREATE OR REPLACE FUNCTION public.centre_destinataires(p_roles text[], p_site uuid)
RETURNS uuid[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(array_agg(pr.id ORDER BY pr.id), '{}')
    FROM public.profiles pr
   WHERE pr.status = 'active' AND pr.role::text = ANY (coalesce(p_roles, '{}'))
     AND (pr.site_id = p_site OR (pr.site_id IS NULL AND NOT pr.perimetre_affecte)
          OR (pr.perimetre_affecte AND p_site IS NOT NULL AND public.affectation_en_cours(pr.id, p_site)));
$$;
REVOKE EXECUTE ON FUNCTION public.centre_destinataires(text[], uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.centre_destinataires(text[], uuid) TO service_role;

-- Notification dans l'application (anti-doublon par cle) et, si le canal
-- courriel est actif, ligne de sortie au gabarit. L'auteur de l'action
-- n'est pas notifie de son propre geste.
CREATE OR REPLACE FUNCTION public.centre_notifier(p_dossier uuid, p_destinataires uuid[], p_cle text, p_niveau text, p_titre text, p_message text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE n integer := 0;
BEGIN
  WITH ins AS (
    INSERT INTO public.notifications (user_id, notification_type, title, message, reference_type, reference_id, cle_unicite, niveau)
    SELECT DISTINCT u, 'centre_controle', p_titre, coalesce(p_message, ''), 'dossier_controle', p_dossier, p_cle, p_niveau
      FROM unnest(coalesce(p_destinataires, '{}')) u
     WHERE u IS NOT NULL AND u IS DISTINCT FROM auth.uid() AND EXISTS (SELECT 1 FROM auth.users x WHERE x.id = u)
    ON CONFLICT (user_id, cle_unicite) WHERE cle_unicite IS NOT NULL DO NOTHING
    RETURNING id, user_id
  ), sortie AS (
    INSERT INTO public.notifications_sortie (notification_id, canal, user_id, gabarit, sujet, corps)
    SELECT ins.id, 'courriel', ins.user_id, g.code,
           replace(replace(replace(g.sujet, '{titre}', p_titre), '{niveau}', p_niveau), '{message}', coalesce(p_message, '')),
           replace(replace(replace(g.corps, '{titre}', p_titre), '{niveau}', p_niveau), '{message}', coalesce(p_message, ''))
      FROM ins JOIN public.gabarits_notification g ON g.code = 'dossier_controle' AND g.canal = 'courriel'
     WHERE EXISTS (SELECT 1 FROM public.canaux_notification c WHERE c.canal = 'courriel' AND c.actif)
    RETURNING 1
  )
  SELECT count(*) INTO n FROM ins;
  IF n > 0 THEN
    PERFORM public.dossier_journaliser(p_dossier, CASE WHEN p_niveau IN ('rappel', 'escalade') THEN p_niveau ELSE 'notification' END,
      NULL, NULL, NULL, jsonb_build_object('niveau', p_niveau, 'cle', p_cle, 'destinataires', n,
        'courriel', EXISTS (SELECT 1 FROM public.canaux_notification c WHERE c.canal = 'courriel' AND c.actif)));
  END IF;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.centre_notifier(uuid, uuid[], text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.centre_notifier(uuid, uuid[], text, text, text, text) TO service_role;

CREATE OR REPLACE FUNCTION public.centre_libelle_priorite(p text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p WHEN 'critique' THEN 'Critique' WHEN 'elevee' THEN 'Elevee' WHEN 'moyenne' THEN 'Moyenne' ELSE 'Information' END;
$$;

-- 6. Ouverture des dossiers -----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.dossier_inserer(
  p_origine text, p_evenement uuid, p_alerte uuid, p_type text, p_source text, p_module text, r public.regles_controle,
  p_priorite text, p_titre text, p_site uuid, p_vehicle uuid, p_driver uuid, p_trip uuid, p_detecte timestamptz, p_etat text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid; v_roles text[]; v_valid boolean; v_sep boolean;
BEGIN
  v_roles := CASE WHEN r.id IS NULL THEN ARRAY['operations_manager'] ELSE r.roles_destinataires END;
  -- Sans regle : validation et separation pour le critique et l'eleve.
  v_valid := coalesce(r.validation_requise, p_priorite IN ('critique', 'elevee'));
  v_sep := coalesce(r.separation_resolution_validation, p_priorite IN ('critique', 'elevee'));
  INSERT INTO public.dossiers_controle (numero, origine, evenement_id, alerte_id, type, source, module, regle_id, priorite, titre,
    site_id, vehicle_id, driver_id, trip_id, detecte_le, etat, echeance_prise_en_charge, validation_requise, separation_requise,
    acquitte_le)
  VALUES ('CC-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.dossiers_controle_numero_seq')::text, 6, '0'),
    p_origine, p_evenement, p_alerte, p_type, p_source, p_module, r.id, p_priorite, p_titre, p_site, p_vehicle, p_driver, p_trip, p_detecte,
    p_etat, CASE WHEN r.delai_prise_en_charge_minutes IS NOT NULL THEN now() + make_interval(mins => r.delai_prise_en_charge_minutes) END,
    v_valid, v_sep, CASE WHEN p_etat = 'acquitte' THEN now() END)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  PERFORM public.dossier_journaliser(v_id, 'ouverture', NULL, p_etat, NULL,
    jsonb_build_object('regle', r.code, 'priorite', p_priorite, 'regle_a_confirmer', r.a_confirmer));
  PERFORM public.centre_notifier(v_id, public.centre_destinataires(v_roles, p_site), 'dossier:' || v_id || ':ouverture', 'initiale',
    public.centre_libelle_priorite(p_priorite) || ' : ' || p_titre,
    CASE WHEN p_etat = 'a_qualifier' THEN 'Nouvel evenement a qualifier au centre de controle.' ELSE 'Nouvelle alerte a prendre en charge au centre de controle.' END);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_inserer(text, uuid, uuid, text, text, text, public.regles_controle, text, text, uuid, uuid, uuid, uuid, timestamptz, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.dossier_ouvrir_evenement(e public.evenements_operationnels)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r public.regles_controle; v_priorite text; v_libelle text;
BEGIN
  IF e.id IS NULL OR e.statut IN ('rejete', 'doublon') OR EXISTS (SELECT 1 FROM public.dossiers_controle d WHERE d.evenement_id = e.id) THEN
    RETURN NULL;
  END IF;
  r := public.regle_controle_pour('evenement', e.type, e.source, e.site_id, e.gravite);
  -- Evenement d'information sans qualification : dossier seulement si la regle le demande.
  IF e.statut = 'non_requise' AND NOT coalesce(r.ouvrir_dossier, false) THEN RETURN NULL; END IF;
  -- Jamais une gravite declaree abaissee par la regle : la plus severe des deux.
  v_priorite := CASE WHEN r.id IS NULL OR public.centre_rang_priorite(e.gravite) < public.centre_rang_priorite(r.priorite) THEN e.gravite ELSE r.priorite END;
  SELECT t.libelle INTO v_libelle FROM public.evenements_types t WHERE t.type = e.type;
  RETURN public.dossier_inserer('evenement', e.id, NULL, e.type, e.source, e.module, r, v_priorite,
    coalesce(v_libelle, e.type) || coalesce(' · ' || (SELECT v.registration FROM public.vehicles v WHERE v.id = e.vehicle_id), ''),
    e.site_id, e.vehicle_id, e.driver_id, e.trip_id, e.capture_le,
    CASE WHEN e.statut = 'a_qualifier' THEN 'a_qualifier' ELSE 'ouvert' END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_ouvrir_evenement(public.evenements_operationnels) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.dossier_ouvrir_alerte(a public.alerts)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r public.regles_controle; v_priorite text; v_site uuid;
BEGIN
  IF a.id IS NULL OR a.regle IS NULL OR a.status = 'resolved' OR EXISTS (SELECT 1 FROM public.dossiers_controle d WHERE d.alerte_id = a.id) THEN
    RETURN NULL;
  END IF;
  v_site := coalesce(a.site_id, (SELECT v.site_id FROM public.vehicles v WHERE v.id = a.vehicle_id));
  r := public.regle_controle_pour('alerte', a.regle, 'alerte', v_site, NULL);
  -- Sans regle propre : gravite D-068 (critical, warning, info).
  v_priorite := coalesce(r.priorite, CASE a.severity WHEN 'critical' THEN 'critique' WHEN 'warning' THEN 'moyenne' ELSE 'information' END);
  RETURN public.dossier_inserer('alerte', NULL, a.id, a.regle, 'alerte', coalesce(a.module, 'dashboard'), r, v_priorite, a.title,
    v_site, a.vehicle_id, a.driver_id, CASE WHEN a.reference_type = 'trip' THEN a.reference_id END, coalesce(a.survenu_le, a.created_at),
    CASE WHEN a.status = 'acknowledged' THEN 'acquitte' ELSE 'ouvert' END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_ouvrir_alerte(public.alerts) FROM PUBLIC, anon, authenticated;

-- Declencheurs : ouverture a l'insertion ; suivi des decisions prises par les
-- fonctions D-159 et D-068 appelees directement (le dossier suit, jamais
-- l'inverse : les fonctions du centre mettent le dossier a jour d'abord).
CREATE OR REPLACE FUNCTION public.centre_suivre_evenement()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle;
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM public.dossier_ouvrir_evenement(NEW);
    RETURN NULL;
  END IF;
  SELECT * INTO d FROM public.dossiers_controle WHERE evenement_id = NEW.id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.dossier_ouvrir_evenement(NEW);
    RETURN NULL;
  END IF;
  IF d.etat = 'a_qualifier' AND NEW.statut IN ('rejete', 'doublon') THEN
    UPDATE public.dossiers_controle SET etat = 'rejete', cloture_par = auth.uid(), cloture_le = now(),
           motif_cloture = coalesce(NEW.motif_rejet, 'Doublon de l''evenement ' || NEW.doublon_de::text)
     WHERE id = d.id;
    PERFORM public.dossier_journaliser(d.id, CASE WHEN NEW.statut = 'doublon' THEN 'doublon' ELSE 'rejet' END, d.etat, 'rejete',
      coalesce(NEW.motif_rejet, NEW.commentaire_qualification), jsonb_build_object('via', 'evenement'));
  ELSIF d.etat = 'a_qualifier' AND NEW.statut = 'qualifie' THEN
    UPDATE public.dossiers_controle SET etat = 'ouvert', qualifie_par = auth.uid(), qualifie_le = now() WHERE id = d.id;
    PERFORM public.dossier_journaliser(d.id, 'qualification', d.etat, 'ouvert', NEW.commentaire_qualification, jsonb_build_object('via', 'evenement'));
  END IF;
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.centre_suivre_evenement() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS centre_suivre_evenement ON public.evenements_operationnels;
CREATE TRIGGER centre_suivre_evenement AFTER INSERT ON public.evenements_operationnels
  FOR EACH ROW EXECUTE FUNCTION public.centre_suivre_evenement();
DROP TRIGGER IF EXISTS centre_suivre_evenement_statut ON public.evenements_operationnels;
CREATE TRIGGER centre_suivre_evenement_statut AFTER UPDATE OF statut ON public.evenements_operationnels
  FOR EACH ROW WHEN (OLD.statut IS DISTINCT FROM NEW.statut) EXECUTE FUNCTION public.centre_suivre_evenement();

CREATE OR REPLACE FUNCTION public.centre_suivre_alerte()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle;
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM public.dossier_ouvrir_alerte(NEW);
    RETURN NULL;
  END IF;
  SELECT * INTO d FROM public.dossiers_controle WHERE alerte_id = NEW.id FOR UPDATE;
  IF NOT FOUND OR d.etat IN ('cloture', 'rejete') THEN RETURN NULL; END IF;
  IF NEW.status = 'acknowledged' AND d.etat = 'ouvert' THEN
    UPDATE public.dossiers_controle SET etat = 'acquitte', acquitte_par = NEW.acknowledged_by, acquitte_le = coalesce(NEW.acknowledged_at, now())
     WHERE id = d.id;
    PERFORM public.dossier_journaliser(d.id, 'acquittement', d.etat, 'acquitte', NULL, jsonb_build_object('via', 'prendre_en_compte_alerte'));
  ELSIF NEW.status = 'resolved' THEN
    -- Resolution motivee par resoudre_alerte (D-068) : traitement trace, dossier clos.
    UPDATE public.dossiers_controle SET etat = 'cloture', resolu_par = NEW.resolue_par, resolu_le = NEW.resolue_le,
           resolution = coalesce(NEW.motif_resolution, 'Alerte resolue'), cloture_par = NEW.resolue_par, cloture_le = coalesce(NEW.resolue_le, now()),
           acquitte_par = coalesce(acquitte_par, NEW.acknowledged_by), acquitte_le = coalesce(acquitte_le, NEW.acknowledged_at, now())
     WHERE id = d.id;
    PERFORM public.dossier_journaliser(d.id, 'cloture', d.etat, 'cloture', NEW.motif_resolution, jsonb_build_object('via', 'resoudre_alerte'));
  END IF;
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.centre_suivre_alerte() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS centre_suivre_alerte ON public.alerts;
CREATE TRIGGER centre_suivre_alerte AFTER INSERT ON public.alerts
  FOR EACH ROW EXECUTE FUNCTION public.centre_suivre_alerte();
DROP TRIGGER IF EXISTS centre_suivre_alerte_statut ON public.alerts;
CREATE TRIGGER centre_suivre_alerte_statut AFTER UPDATE OF status ON public.alerts
  FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status) EXECUTE FUNCTION public.centre_suivre_alerte();

-- Rattrapage : evenements et alertes sans dossier (anterieurs au lot 9).
CREATE OR REPLACE FUNCTION public.centre_synchroniser()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE e public.evenements_operationnels; a public.alerts; n integer := 0;
BEGIN
  FOR e IN SELECT x.* FROM public.evenements_operationnels x
            WHERE x.statut IN ('a_qualifier', 'qualifie', 'non_requise')
              AND NOT EXISTS (SELECT 1 FROM public.dossiers_controle d WHERE d.evenement_id = x.id)
            ORDER BY x.recu_le LOOP
    IF public.dossier_ouvrir_evenement(e) IS NOT NULL THEN n := n + 1; END IF;
  END LOOP;
  FOR a IN SELECT x.* FROM public.alerts x
            WHERE x.regle IS NOT NULL AND x.status <> 'resolved'
              AND NOT EXISTS (SELECT 1 FROM public.dossiers_controle d WHERE d.alerte_id = x.id)
            ORDER BY x.created_at LOOP
    IF public.dossier_ouvrir_alerte(a) IS NOT NULL THEN n := n + 1; END IF;
  END LOOP;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.centre_synchroniser() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.centre_synchroniser() TO service_role;

-- Rappel puis escalade quand le delai de prise en charge est depasse sans
-- acquittement : rappel aux destinataires de la regle (niveau 1), escalade
-- aux roles d'escalade apres le delai d'escalade (niveau 2). Anti-doublon
-- par cle ; chaque relance est journalisee.
CREATE OR REPLACE FUNCTION public.centre_relancer(p_instant timestamptz)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle; r public.regles_controle; v_rappels integer := 0; v_escalades integer := 0; v_roles text[];
BEGIN
  FOR d IN SELECT x.* FROM public.dossiers_controle x
            WHERE x.etat IN ('a_qualifier', 'ouvert') AND x.acquitte_le IS NULL
              AND x.echeance_prise_en_charge IS NOT NULL AND x.echeance_prise_en_charge <= p_instant AND x.escalade_niveau < 2
            ORDER BY x.echeance_prise_en_charge FOR UPDATE SKIP LOCKED LOOP
    SELECT * INTO r FROM public.regles_controle WHERE id = d.regle_id;
    v_roles := CASE WHEN r.id IS NULL THEN ARRAY['operations_manager'] ELSE r.roles_destinataires END;
    IF d.escalade_niveau = 0 THEN
      UPDATE public.dossiers_controle SET escalade_niveau = 1, derniere_relance_le = p_instant WHERE id = d.id;
      PERFORM public.centre_notifier(d.id, public.centre_destinataires(v_roles, d.site_id), 'dossier:' || d.id || ':rappel', 'rappel',
        'Rappel ' || public.centre_libelle_priorite(d.priorite) || ' : ' || d.titre, 'Delai de prise en charge depasse (' || d.numero || ').');
      v_rappels := v_rappels + 1;
    ELSIF r.escalade_delai_minutes IS NOT NULL AND cardinality(r.escalade_roles) > 0
          AND d.echeance_prise_en_charge + make_interval(mins => r.escalade_delai_minutes) <= p_instant THEN
      UPDATE public.dossiers_controle SET escalade_niveau = 2, derniere_relance_le = p_instant WHERE id = d.id;
      PERFORM public.centre_notifier(d.id, public.centre_destinataires(r.escalade_roles, d.site_id), 'dossier:' || d.id || ':escalade', 'escalade',
        'Escalade ' || public.centre_libelle_priorite(d.priorite) || ' : ' || d.titre, 'Non pris en charge apres rappel (' || d.numero || ').');
      v_escalades := v_escalades + 1;
    END IF;
    -- Relance sans destinataire (aucun compte du role dans le perimetre) :
    -- tracee quand meme, jamais silencieuse.
    IF NOT EXISTS (SELECT 1 FROM public.dossiers_controle_journal j WHERE j.dossier_id = d.id
                     AND j.action = CASE WHEN d.escalade_niveau = 0 THEN 'rappel' ELSE 'escalade' END)
       AND (SELECT x.escalade_niveau FROM public.dossiers_controle x WHERE x.id = d.id) > d.escalade_niveau THEN
      PERFORM public.dossier_journaliser(d.id, CASE WHEN d.escalade_niveau = 0 THEN 'rappel' ELSE 'escalade' END, d.etat, d.etat, NULL,
        jsonb_build_object('destinataires', 0, 'motif', 'aucun compte actif des roles dans le perimetre'));
    END IF;
  END LOOP;
  RETURN jsonb_build_object('rappels', v_rappels, 'escalades', v_escalades, 'instant', p_instant);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.centre_relancer(timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.centre_relancer(timestamptz) TO service_role;

-- Tache du serveur (pg_cron inactif) : chaque minute, comme
-- detecter_evenements_gps (docs/SIGTB_CONTROL_CENTER_SPEC.md).
CREATE OR REPLACE FUNCTION public.verifier_delais_controle(p_instant timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_ouverts integer; v jsonb;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('sigtb.centre_controle')) THEN
    RETURN jsonb_build_object('occupe', true);
  END IF;
  v_ouverts := public.centre_synchroniser();
  v := public.centre_relancer(coalesce(p_instant, now()));
  RETURN v || jsonb_build_object('dossiers_ouverts', v_ouverts);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.verifier_delais_controle(timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verifier_delais_controle(timestamptz) TO service_role;

-- Appelee par l'ecran avant lecture : alertes D-068, rattrapage, relances.
-- Ne renvoie rien (comme actualiser_alertes : aucun compte tous sites).
CREATE OR REPLACE FUNCTION public.actualiser_file_controle()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Profil actif requis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.actualiser_alertes(false);
  IF pg_try_advisory_xact_lock(hashtext('sigtb.centre_controle')) THEN
    PERFORM public.centre_synchroniser();
    PERFORM public.centre_relancer(now());
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.actualiser_file_controle() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.actualiser_file_controle() TO authenticated;

-- 7. Transitions -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.dossier_pour_moi(d public.dossiers_controle)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid() IS NOT NULL AND (d.affecte_a = auth.uid() OR (d.affecte_role IS NOT NULL AND d.affecte_role = public.centre_mon_role()));
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_pour_moi(public.dossiers_controle) FROM PUBLIC, anon, authenticated;

-- Verrou, lecture (message unique hors perimetre, D-075), etat non terminal,
-- capacite (ou dossier affecte au demandeur pour intervenir).
CREATE OR REPLACE FUNCTION public.dossier_traitable(p_id uuid, p_capacite text)
RETURNS public.dossiers_controle LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Profil actif requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.dossiers_controle WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.dossier_lisible(d.origine, d.evenement_id, d.alerte_id, d.site_id, d.affecte_a, d.affecte_role) THEN
    RAISE EXCEPTION 'Dossier introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT (public.centre_capacite(p_capacite) OR (p_capacite IN ('acquitter', 'intervenir') AND public.dossier_pour_moi(d))) THEN
    RAISE EXCEPTION 'Capacite « % » du centre de controle requise', p_capacite USING ERRCODE = '42501';
  END IF;
  IF d.etat IN ('cloture', 'rejete') THEN
    RAISE EXCEPTION 'Dossier deja % : decision definitive', d.etat USING ERRCODE = '22023';
  END IF;
  RETURN d;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_traitable(uuid, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.centre_motif(p_motif text, p_libelle text)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
BEGIN
  IF char_length(btrim(coalesce(p_motif, ''))) < 5 THEN
    RAISE EXCEPTION '% obligatoire (5 caracteres au moins)', p_libelle USING ERRCODE = '22023';
  END IF;
  RETURN btrim(p_motif);
END;
$$;

-- Cloture de l'alerte D-068 portee par le dossier (motif obligatoire, auteur).
CREATE OR REPLACE FUNCTION public.dossier_clore_alerte(d public.dossiers_controle, p_motif text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  UPDATE public.alerts SET status = 'resolved', resolue_par = auth.uid(), resolue_le = now(), motif_resolution = p_motif,
         acknowledged_by = coalesce(acknowledged_by, auth.uid()), acknowledged_at = coalesce(acknowledged_at, now())
   WHERE id = d.alerte_id AND status <> 'resolved';
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_clore_alerte(public.dossiers_controle, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.qualifier_dossier(p_id uuid, p_priorite text DEFAULT NULL, p_commentaire text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'qualifier'); e public.evenements_operationnels;
  v_priorite text := coalesce(nullif(lower(btrim(coalesce(p_priorite, ''))), ''), d.priorite);
  v_commentaire text := nullif(btrim(coalesce(p_commentaire, '')), '');
BEGIN
  IF d.etat <> 'a_qualifier' THEN RAISE EXCEPTION 'Dossier deja qualifie' USING ERRCODE = '22023'; END IF;
  IF v_priorite NOT IN ('critique', 'elevee', 'moyenne', 'information') THEN
    RAISE EXCEPTION 'Priorite inconnue : %', p_priorite USING ERRCODE = '22023';
  END IF;
  UPDATE public.dossiers_controle SET etat = 'ouvert', priorite = v_priorite, qualifie_par = auth.uid(), qualifie_le = now() WHERE id = d.id;
  SELECT * INTO e FROM public.evenements_operationnels WHERE id = d.evenement_id FOR UPDATE;
  IF e.statut IN ('a_qualifier', 'non_requise') THEN
    UPDATE public.evenements_operationnels SET statut = 'qualifie', gravite = v_priorite, commentaire_qualification = v_commentaire,
           qualifie_par = auth.uid(), qualifie_le = now() WHERE id = e.id;
    PERFORM public.evenement_journaliser(e.id, 'qualification', jsonb_build_object('statut', e.statut, 'gravite', e.gravite),
      jsonb_build_object('statut', 'qualifie', 'gravite', v_priorite, 'dossier', d.numero), v_commentaire);
  END IF;
  PERFORM public.dossier_journaliser(d.id, 'qualification', d.etat, 'ouvert', v_commentaire,
    jsonb_build_object('priorite_avant', d.priorite, 'priorite', v_priorite));
END;
$$;

CREATE OR REPLACE FUNCTION public.rejeter_dossier(p_id uuid, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'qualifier'); e public.evenements_operationnels;
  v_motif text := public.centre_motif(p_motif, 'Motif de rejet');
BEGIN
  IF d.etat <> 'a_qualifier' THEN RAISE EXCEPTION 'Seul un dossier a qualifier se rejette ; sinon cloture sans action motivee' USING ERRCODE = '22023'; END IF;
  SELECT * INTO e FROM public.evenements_operationnels WHERE id = d.evenement_id FOR UPDATE;
  IF e.objet_id IS NOT NULL THEN RAISE EXCEPTION 'Evenement rattache a un objet metier : rejet impossible' USING ERRCODE = '22023'; END IF;
  UPDATE public.dossiers_controle SET etat = 'rejete', motif_cloture = v_motif, cloture_par = auth.uid(), cloture_le = now(),
         qualifie_par = auth.uid(), qualifie_le = now() WHERE id = d.id;
  UPDATE public.evenements_operationnels SET statut = 'rejete', motif_rejet = v_motif, qualifie_par = auth.uid(), qualifie_le = now() WHERE id = e.id;
  PERFORM public.evenement_journaliser(e.id, 'rejet', jsonb_build_object('statut', e.statut), jsonb_build_object('statut', 'rejete', 'dossier', d.numero), v_motif);
  PERFORM public.dossier_journaliser(d.id, 'rejet', d.etat, 'rejete', v_motif);
END;
$$;

CREATE OR REPLACE FUNCTION public.marquer_doublon_dossier(p_id uuid, p_original uuid, p_motif text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'qualifier'); o public.dossiers_controle; e public.evenements_operationnels;
  v_motif text;
BEGIN
  IF d.etat <> 'a_qualifier' THEN RAISE EXCEPTION 'Seul un dossier a qualifier se marque doublon' USING ERRCODE = '22023'; END IF;
  SELECT * INTO o FROM public.dossiers_controle WHERE id = p_original;
  IF NOT FOUND OR o.id = d.id OR o.origine <> 'evenement' OR o.etat = 'rejete'
     OR NOT public.dossier_lisible(o.origine, o.evenement_id, o.alerte_id, o.site_id, o.affecte_a, o.affecte_role) THEN
    RAISE EXCEPTION 'Dossier d''origine introuvable (evenement, non rejete)' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO e FROM public.evenements_operationnels WHERE id = d.evenement_id FOR UPDATE;
  IF e.objet_id IS NOT NULL THEN RAISE EXCEPTION 'Evenement rattache a un objet metier : doublon impossible' USING ERRCODE = '22023'; END IF;
  v_motif := 'Doublon de ' || o.numero || coalesce(' : ' || nullif(btrim(coalesce(p_motif, '')), ''), '');
  UPDATE public.dossiers_controle SET etat = 'rejete', motif_cloture = v_motif, cloture_par = auth.uid(), cloture_le = now(),
         qualifie_par = auth.uid(), qualifie_le = now() WHERE id = d.id;
  UPDATE public.evenements_operationnels SET statut = 'doublon', doublon_de = o.evenement_id, commentaire_qualification = v_motif,
         qualifie_par = auth.uid(), qualifie_le = now() WHERE id = e.id;
  PERFORM public.evenement_journaliser(e.id, 'doublon', jsonb_build_object('statut', e.statut),
    jsonb_build_object('statut', 'doublon', 'doublon_de', o.evenement_id, 'dossier', d.numero), v_motif);
  PERFORM public.dossier_journaliser(d.id, 'doublon', d.etat, 'rejete', v_motif, jsonb_build_object('original', o.id));
END;
$$;

CREATE OR REPLACE FUNCTION public.changer_priorite_dossier(p_id uuid, p_priorite text, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'qualifier'); v_motif text := public.centre_motif(p_motif, 'Motif du changement de priorite');
BEGIN
  IF p_priorite IS NULL OR p_priorite NOT IN ('critique', 'elevee', 'moyenne', 'information') THEN
    RAISE EXCEPTION 'Priorite inconnue : %', p_priorite USING ERRCODE = '22023';
  END IF;
  IF p_priorite = d.priorite THEN RETURN; END IF;
  UPDATE public.dossiers_controle SET priorite = p_priorite WHERE id = d.id;
  PERFORM public.dossier_journaliser(d.id, 'priorite', d.etat, d.etat, v_motif, jsonb_build_object('avant', d.priorite, 'apres', p_priorite));
END;
$$;

CREATE OR REPLACE FUNCTION public.acquitter_dossier(p_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'acquitter');
BEGIN
  IF d.etat <> 'ouvert' THEN
    RAISE EXCEPTION 'Acquittement possible sur un dossier ouvert (etat : %)', d.etat USING ERRCODE = '22023';
  END IF;
  UPDATE public.dossiers_controle SET etat = 'acquitte', acquitte_par = auth.uid(), acquitte_le = now() WHERE id = d.id;
  UPDATE public.alerts SET status = 'acknowledged', acknowledged_by = auth.uid(), acknowledged_at = now()
   WHERE id = d.alerte_id AND status = 'active';
  PERFORM public.dossier_journaliser(d.id, 'acquittement', d.etat, 'acquitte', NULL);
END;
$$;

CREATE OR REPLACE FUNCTION public.affecter_dossier(p_id uuid, p_utilisateur uuid DEFAULT NULL, p_role text DEFAULT NULL, p_consigne text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'affecter'); v_dest uuid[]; v_role text := nullif(btrim(coalesce(p_role, '')), '');
  v_consigne text := nullif(btrim(coalesce(p_consigne, '')), '');
BEGIN
  IF d.etat NOT IN ('ouvert', 'acquitte', 'affecte', 'en_intervention') THEN
    RAISE EXCEPTION 'Affectation impossible a l''etat %', d.etat USING ERRCODE = '22023';
  END IF;
  IF (p_utilisateur IS NULL) = (v_role IS NULL) THEN
    RAISE EXCEPTION 'Affecter a une personne ou a un role (un seul des deux)' USING ERRCODE = '22023';
  END IF;
  IF p_utilisateur IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = p_utilisateur AND pr.status = 'active' AND pr.role::text <> 'driver'
                     AND p_utilisateur = ANY (public.centre_destinataires(ARRAY[pr.role::text], d.site_id))) THEN
      RAISE EXCEPTION 'Personne introuvable, inactive ou hors du perimetre du dossier' USING ERRCODE = '22023';
    END IF;
    v_dest := ARRAY[p_utilisateur];
  ELSE
    IF NOT public.centre_roles_valides(ARRAY[v_role]) THEN
      RAISE EXCEPTION 'Role inconnu : %', v_role USING ERRCODE = '22023';
    END IF;
    v_dest := public.centre_destinataires(ARRAY[v_role], d.site_id);
  END IF;
  UPDATE public.dossiers_controle SET etat = 'affecte', affecte_a = p_utilisateur, affecte_role = v_role, affecte_par = auth.uid(), affecte_le = now(),
         consigne = v_consigne, acquitte_par = coalesce(acquitte_par, auth.uid()), acquitte_le = coalesce(acquitte_le, now())
   WHERE id = d.id;
  UPDATE public.alerts SET status = 'acknowledged', acknowledged_by = auth.uid(), acknowledged_at = now()
   WHERE id = d.alerte_id AND status = 'active';
  PERFORM public.dossier_journaliser(d.id, 'affectation', d.etat, 'affecte', v_consigne,
    jsonb_build_object('affecte_a', p_utilisateur, 'affecte_role', v_role, 'precedent_a', d.affecte_a, 'precedent_role', d.affecte_role));
  PERFORM public.centre_notifier(d.id, v_dest, 'dossier:' || d.id || ':affectation:' || extract(epoch FROM clock_timestamp())::text, 'affectation',
    'Dossier affecte : ' || d.titre, coalesce(v_consigne, 'Dossier ' || d.numero || ' a traiter.'));
END;
$$;

CREATE OR REPLACE FUNCTION public.demarrer_intervention_dossier(p_id uuid, p_commentaire text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'intervenir');
BEGIN
  IF d.etat NOT IN ('acquitte', 'affecte') THEN
    RAISE EXCEPTION 'Intervention possible apres acquittement ou affectation (etat : %)', d.etat USING ERRCODE = '22023';
  END IF;
  UPDATE public.dossiers_controle SET etat = 'en_intervention', intervention_par = auth.uid(), intervention_le = now() WHERE id = d.id;
  PERFORM public.dossier_journaliser(d.id, 'intervention', d.etat, 'en_intervention', p_commentaire);
END;
$$;

CREATE OR REPLACE FUNCTION public.resoudre_dossier(p_id uuid, p_resolution text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'intervenir'); v_texte text := public.centre_motif(p_resolution, 'Description de la resolution');
  v_validateurs uuid[];
BEGIN
  IF d.etat NOT IN ('acquitte', 'affecte', 'en_intervention') THEN
    RAISE EXCEPTION 'Resolution possible apres prise en charge (etat : %)', d.etat USING ERRCODE = '22023';
  END IF;
  IF d.validation_requise THEN
    UPDATE public.dossiers_controle SET etat = 'resolu', resolu_par = auth.uid(), resolu_le = now(), resolution = v_texte WHERE id = d.id;
    PERFORM public.dossier_journaliser(d.id, 'resolution', d.etat, 'resolu', v_texte);
    v_validateurs := public.centre_destinataires(
      ARRAY(SELECT c.role FROM public.centre_controle_capacites c WHERE c.capacite = 'valider' AND c.accorde), d.site_id);
    PERFORM public.centre_notifier(d.id, v_validateurs, 'dossier:' || d.id || ':validation:' || extract(epoch FROM clock_timestamp())::text,
      'validation', 'Resolution a valider : ' || d.titre, 'Dossier ' || d.numero || ' resolu, en attente de validation.');
  ELSE
    UPDATE public.dossiers_controle SET etat = 'cloture', resolu_par = auth.uid(), resolu_le = now(), resolution = v_texte,
           cloture_par = auth.uid(), cloture_le = now() WHERE id = d.id;
    PERFORM public.dossier_journaliser(d.id, 'resolution', d.etat, 'resolu', v_texte);
    PERFORM public.dossier_journaliser(d.id, 'cloture', 'resolu', 'cloture', NULL, jsonb_build_object('validation_requise', false));
    PERFORM public.dossier_clore_alerte(d, v_texte);
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.valider_dossier(p_id uuid, p_commentaire text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'valider');
BEGIN
  IF d.etat <> 'resolu' THEN RAISE EXCEPTION 'Validation possible sur un dossier resolu (etat : %)', d.etat USING ERRCODE = '22023'; END IF;
  IF d.separation_requise AND d.resolu_par = auth.uid() THEN
    RAISE EXCEPTION 'Separation des taches : celui qui resout ne valide pas ce dossier' USING ERRCODE = '42501';
  END IF;
  UPDATE public.dossiers_controle SET etat = 'cloture', valide_par = auth.uid(), valide_le = now(), cloture_par = auth.uid(), cloture_le = now()
   WHERE id = d.id;
  PERFORM public.dossier_journaliser(d.id, 'validation', d.etat, 'resolu', p_commentaire);
  PERFORM public.dossier_journaliser(d.id, 'cloture', 'resolu', 'cloture', NULL);
  PERFORM public.dossier_clore_alerte(d, d.resolution);
END;
$$;

CREATE OR REPLACE FUNCTION public.refuser_resolution_dossier(p_id uuid, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'valider'); v_motif text := public.centre_motif(p_motif, 'Motif du refus');
BEGIN
  IF d.etat <> 'resolu' THEN RAISE EXCEPTION 'Refus possible sur un dossier resolu (etat : %)', d.etat USING ERRCODE = '22023'; END IF;
  UPDATE public.dossiers_controle SET etat = 'en_intervention', resolu_par = NULL, resolu_le = NULL, resolution = NULL,
         intervention_par = coalesce(intervention_par, d.resolu_par), intervention_le = coalesce(intervention_le, d.resolu_le)
   WHERE id = d.id;
  PERFORM public.dossier_journaliser(d.id, 'refus_resolution', d.etat, 'en_intervention', v_motif,
    jsonb_build_object('resolu_par', d.resolu_par, 'resolution', d.resolution));
  PERFORM public.centre_notifier(d.id, ARRAY[d.resolu_par], 'dossier:' || d.id || ':refus:' || extract(epoch FROM clock_timestamp())::text,
    'refus', 'Resolution refusee : ' || d.titre, v_motif);
END;
$$;

CREATE OR REPLACE FUNCTION public.cloturer_dossier_sans_action(p_id uuid, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'cloturer'); v_motif text := public.centre_motif(p_motif, 'Motif de cloture sans action');
BEGIN
  IF d.etat = 'a_qualifier' THEN
    RAISE EXCEPTION 'Un dossier a qualifier se qualifie ou se rejette avec un motif' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.dossiers_controle_objets o WHERE o.dossier_id = d.id) THEN
    RAISE EXCEPTION 'Des actions ont ete engagees : resoudre le dossier au lieu de le clore sans action' USING ERRCODE = '22023';
  END IF;
  UPDATE public.dossiers_controle SET etat = 'cloture', sans_action = true, motif_cloture = v_motif, cloture_par = auth.uid(), cloture_le = now(),
         acquitte_par = coalesce(acquitte_par, auth.uid()), acquitte_le = coalesce(acquitte_le, now())
   WHERE id = d.id;
  PERFORM public.dossier_journaliser(d.id, 'cloture_sans_action', d.etat, 'cloture', v_motif);
  PERFORM public.dossier_clore_alerte(d, 'Cloture sans action : ' || v_motif);
END;
$$;

-- 8. Actions metier depuis un dossier --------------------------------------------------------
-- Par decision humaine, par les fonctions metier existantes (leurs droits et
-- controles s'appliquent : maintenance pour l'immobilisation et la demande
-- au loueur, exploitation pour l'incident HSE). Le lien est conserve dans
-- dossiers_controle_objets et, la premiere fois, sur l'evenement (D-159).
CREATE OR REPLACE FUNCTION public.executer_action_dossier(p_id uuid, p_action text, p_parametres jsonb DEFAULT '{}'::jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle := public.dossier_traitable(p_id, 'intervenir'); p jsonb := coalesce(p_parametres, '{}'::jsonb);
  v_objet uuid; v_type text; v_imm uuid; e public.evenements_operationnels; v_etat text;
BEGIN
  IF d.etat NOT IN ('ouvert', 'acquitte', 'affecte', 'en_intervention') THEN
    RAISE EXCEPTION 'Action impossible a l''etat % (qualifier d''abord ; un dossier resolu se valide)', d.etat USING ERRCODE = '22023';
  END IF;
  CASE p_action
    WHEN 'immobilisation' THEN
      v_type := 'immobilisation';
      v_objet := public.declarer_immobilisation(coalesce((p ->> 'vehicle_id')::uuid, d.vehicle_id),
        coalesce((p ->> 'debut')::timestamptz, d.detecte_le, now()), p ->> 'cause', p ->> 'imputation', p ->> 'description', p ->> 'reference_loueur');
    WHEN 'incident' THEN
      v_type := 'incident';
      v_objet := public.declarer_incident(p ->> 'type', (p ->> 'gravite')::public.incident_severity, p ->> 'description',
        coalesce((p ->> 'survenu_le')::timestamptz, d.detecte_le, now()), coalesce((p ->> 'vehicle_id')::uuid, d.vehicle_id), d.driver_id,
        d.trip_id, d.site_id, p ->> 'lieu');
    WHEN 'intervention_loueur' THEN
      v_type := 'intervention_loueur';
      v_imm := coalesce((p ->> 'immobilisation_id')::uuid,
        (SELECT o.objet_id FROM public.dossiers_controle_objets o WHERE o.dossier_id = d.id AND o.objet_type = 'immobilisation' ORDER BY o.cree_le DESC LIMIT 1));
      IF v_imm IS NULL THEN
        RAISE EXCEPTION 'Declarer d''abord l''immobilisation (ou la designer) avant la demande au loueur' USING ERRCODE = '22023';
      END IF;
      v_objet := public.demander_intervention_loueur(v_imm, coalesce((p ->> 'quand')::timestamptz, now()), p ->> 'canal', p ->> 'description',
        p ->> 'reference', (p ->> 'delai_contractuel_heures')::numeric);
    WHEN 'voyage' THEN
      v_type := 'voyage';
      v_objet := (p ->> 'trip_id')::uuid;
      IF v_objet IS NULL OR NOT EXISTS (SELECT 1 FROM public.trips t WHERE t.id = v_objet) OR NOT public.voyage_permis(v_objet) THEN
        RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002';
      END IF;
    ELSE
      RAISE EXCEPTION 'Action inconnue : % (immobilisation, incident, intervention_loueur, voyage)', p_action USING ERRCODE = '22023';
  END CASE;
  INSERT INTO public.dossiers_controle_objets (dossier_id, objet_type, objet_id, cree_par) VALUES (d.id, v_type, v_objet, auth.uid())
  ON CONFLICT (dossier_id, objet_type, objet_id) DO NOTHING;
  IF d.origine = 'evenement' THEN
    SELECT * INTO e FROM public.evenements_operationnels WHERE id = d.evenement_id FOR UPDATE;
    IF e.objet_id IS NULL THEN
      UPDATE public.evenements_operationnels SET objet_type = v_type, objet_id = v_objet, rattache_par = auth.uid(), rattache_le = now() WHERE id = e.id;
      PERFORM public.evenement_journaliser(e.id, 'rattachement', jsonb_build_object('statut', e.statut),
        jsonb_build_object('objet_type', v_type, 'objet_id', v_objet, 'dossier', d.numero), NULL);
    END IF;
  END IF;
  v_etat := CASE WHEN d.etat IN ('ouvert', 'acquitte', 'affecte') THEN 'en_intervention' ELSE d.etat END;
  UPDATE public.dossiers_controle SET etat = v_etat, acquitte_par = coalesce(acquitte_par, auth.uid()), acquitte_le = coalesce(acquitte_le, now()),
         intervention_par = coalesce(intervention_par, auth.uid()), intervention_le = coalesce(intervention_le, now())
   WHERE id = d.id;
  UPDATE public.alerts SET status = 'acknowledged', acknowledged_by = auth.uid(), acknowledged_at = now()
   WHERE id = d.alerte_id AND status = 'active';
  PERFORM public.dossier_journaliser(d.id, 'action_metier', d.etat, v_etat, NULL, jsonb_build_object('action', p_action, 'objet_id', v_objet));
  RETURN v_objet;
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.qualifier_dossier(uuid, text, text)', 'public.rejeter_dossier(uuid, text)',
    'public.marquer_doublon_dossier(uuid, uuid, text)', 'public.changer_priorite_dossier(uuid, text, text)',
    'public.acquitter_dossier(uuid)', 'public.affecter_dossier(uuid, uuid, text, text)',
    'public.demarrer_intervention_dossier(uuid, text)', 'public.resoudre_dossier(uuid, text)', 'public.valider_dossier(uuid, text)',
    'public.refuser_resolution_dossier(uuid, text)', 'public.cloturer_dossier_sans_action(uuid, text)',
    'public.executer_action_dossier(uuid, text, jsonb)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', f);
  END LOOP;
END $$;
REVOKE EXECUTE ON FUNCTION public.centre_motif(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.centre_libelle_priorite(text) FROM PUBLIC, anon;

-- 9. Lecture -----------------------------------------------------------------------------------
-- File unique : perimetre de l'objet source evalue avant les conditions de
-- l'appelant (security_barrier) ; position seulement pour les lecteurs D-151.
CREATE OR REPLACE VIEW public.v_file_controle WITH (security_barrier = true) AS
SELECT d.id, d.numero, d.origine, d.evenement_id, d.alerte_id, d.type,
       coalesce(t.libelle, c.libelle, d.type) AS type_libelle, d.source, d.module, d.priorite,
       public.centre_rang_priorite(d.priorite) AS priorite_rang, d.titre, d.etat,
       d.regle_id, r.code AS regle_code, r.libelle AS regle_libelle, r.a_confirmer AS regle_a_confirmer,
       d.site_id, si.name AS site_nom, d.vehicle_id, v.registration AS immatriculation, d.driver_id, dr.name AS chauffeur_nom,
       d.trip_id, tr.reference AS trip_reference,
       d.detecte_le, d.ouvert_le, d.echeance_prise_en_charge,
       (d.etat IN ('a_qualifier', 'ouvert') AND d.acquitte_le IS NULL AND d.echeance_prise_en_charge IS NOT NULL
        AND d.echeance_prise_en_charge < now()) AS delai_depasse,
       d.validation_requise, d.separation_requise, d.escalade_niveau, d.derniere_relance_le,
       d.qualifie_par, d.qualifie_le, d.acquitte_par, d.acquitte_le,
       d.affecte_a, pa.full_name AS affecte_nom, d.affecte_role, d.affecte_par, d.affecte_le, d.consigne,
       d.intervention_par, d.intervention_le, d.resolu_par, pr.full_name AS resolu_nom, d.resolu_le, d.resolution,
       d.valide_par, d.valide_le, d.cloture_par, d.cloture_le, d.motif_cloture, d.sans_action,
       (d.affecte_a = auth.uid() OR (d.affecte_role IS NOT NULL AND d.affecte_role = public.centre_mon_role())) AS pour_moi,
       coalesce(e.description, a.message) AS description,
       e.statut AS evenement_statut, coalesce(e.condition_levee_le, a.condition_levee_le) AS condition_levee_le, e.motif_levee,
       a.ecran AS alerte_ecran,
       CASE WHEN public.positions_lisibles() THEN e.latitude END AS latitude,
       CASE WHEN public.positions_lisibles() THEN e.longitude END AS longitude,
       CASE WHEN public.positions_lisibles() THEN e.precision_m END AS precision_m,
       CASE WHEN public.positions_lisibles() THEN e.position_capture_le END AS position_capture_le,
       coalesce(e.latitude IS NOT NULL, false) AS position_fournie,
       e.recu_le,
       (SELECT count(*) FROM public.pieces_jointes pj
         WHERE pj.objet_type = 'evenement_operationnel' AND pj.objet_id = d.evenement_id AND pj.statut = 'deposee' AND pj.annule_le IS NULL)::int AS nb_pieces,
       (SELECT count(*) FROM public.dossiers_controle_objets o WHERE o.dossier_id = d.id)::int AS nb_objets
  FROM public.dossiers_controle d
  LEFT JOIN public.evenements_operationnels e ON e.id = d.evenement_id
  LEFT JOIN public.evenements_types t ON t.type = d.type AND d.origine = 'evenement'
  LEFT JOIN public.alerts a ON a.id = d.alerte_id
  LEFT JOIN public.catalogue_regles_alertes() c ON c.regle = d.type AND d.origine = 'alerte'
  LEFT JOIN public.regles_controle r ON r.id = d.regle_id
  LEFT JOIN public.sites si ON si.id = d.site_id
  LEFT JOIN public.vehicles v ON v.id = d.vehicle_id
  LEFT JOIN public.drivers dr ON dr.id = d.driver_id
  LEFT JOIN public.trips tr ON tr.id = d.trip_id
  LEFT JOIN public.profiles pa ON pa.id = d.affecte_a
  LEFT JOIN public.profiles pr ON pr.id = d.resolu_par
 WHERE public.dossier_lisible(d.origine, d.evenement_id, d.alerte_id, d.site_id, d.affecte_a, d.affecte_role);
COMMENT ON VIEW public.v_file_controle IS 'D-160 : file du centre de controle (dossiers lisibles : perimetre de l''evenement ou de l''alerte, ou dossier affecte au lecteur) ; position masquee hors lecteurs D-151.';
REVOKE ALL ON public.v_file_controle FROM PUBLIC, anon;
GRANT SELECT ON public.v_file_controle TO authenticated, service_role;

-- Personnes a qui affecter un dossier : comptes actifs du perimetre du dossier.
CREATE OR REPLACE FUNCTION public.personnes_affectables_dossier(p_id uuid)
RETURNS TABLE (id uuid, nom text, role text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle;
BEGIN
  SELECT * INTO d FROM public.dossiers_controle x WHERE x.id = p_id;
  IF NOT FOUND OR NOT public.dossier_lisible(d.origine, d.evenement_id, d.alerte_id, d.site_id, d.affecte_a, d.affecte_role)
     OR NOT public.centre_capacite('affecter') THEN
    RETURN;
  END IF;
  RETURN QUERY
  SELECT pr.id, coalesce(pr.full_name, 'Compte sans nom')::text, pr.role::text
    FROM public.profiles pr
   WHERE pr.status = 'active' AND pr.role::text <> 'driver'
     AND pr.id = ANY (public.centre_destinataires(ARRAY[pr.role::text], d.site_id))
   ORDER BY pr.role::text, pr.full_name;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.personnes_affectables_dossier(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.personnes_affectables_dossier(uuid) TO authenticated;

-- 10. Mes validations : reprise de 20261121150000 (D-068) + dossiers -----------------------------
CREATE OR REPLACE FUNCTION public.mes_validations()
RETURNS TABLE (categorie text, objet text, reference text, detail text, depuis timestamptz, ecran text, objet_id uuid)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH moi AS (
    SELECT auth.uid() AS id,
           (SELECT pr.role::text FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') AS role,
           public.is_admin() AS admin
  )
  SELECT 'Achats', 'Bon de commande à approuver', po.po_number::text, coalesce(po.total_amount::text || ' GNF', ''), coalesce(po.soumis_le, po.created_at), 'purchases', po.id
    FROM public.purchase_orders po, moi
   WHERE po.status = 'submitted' AND (public.has_module_approve('purchases') OR moi.admin)
     AND moi.id IS DISTINCT FROM po.requested_by AND moi.id IS DISTINCT FROM po.soumis_par
  UNION ALL
  SELECT 'Achats', 'Bon de commande à réceptionner', po.po_number::text, CASE WHEN po.status = 'partially_received' THEN 'Reçu en partie' ELSE 'Approuvé' END,
         coalesce(po.approved_at, po.updated_at), 'purchases', po.id
    FROM public.purchase_orders po, moi
   WHERE po.status IN ('approved', 'partially_received') AND (public.has_module_write('stock') OR moi.admin)
  UNION ALL
  SELECT 'Paiements', 'Paiement à approuver', p.numero::text, p.beneficiaire || ' · ' || p.montant_propose::text || ' ' || p.devise, p.propose_le, 'paiements', p.id
    FROM public.paiements_fournisseur p, moi
   WHERE p.statut = 'propose' AND (public.has_module_approve('invoices') OR moi.admin) AND moi.id IS DISTINCT FROM p.propose_par
  UNION ALL
  SELECT 'Paiements', 'Paiement approuvé : exécution à saisir', p.numero::text, p.beneficiaire || ' · ' || p.montant_propose::text || ' ' || p.devise, p.decide_le, 'paiements', p.id
    FROM public.paiements_fournisseur p, moi
   WHERE p.statut = 'approuve' AND (public.has_module_write('invoices') OR moi.admin)
  UNION ALL
  SELECT 'Paiements', 'Paiement à contrôler a posteriori', p.numero::text, p.beneficiaire || ' · ' || p.montant_execute::text || ' ' || p.devise,
         p.execute_saisi_le, 'paiements', p.id
    FROM public.paiements_fournisseur p, moi
   WHERE p.statut = 'execute' AND p.controle_resultat IS NULL AND (public.has_module_approve('invoices') OR moi.admin)
     AND moi.id IS DISTINCT FROM p.propose_par AND moi.id IS DISTINCT FROM p.execute_par
  UNION ALL
  SELECT 'Carburant', 'Mouvement de carburant à valider', m.numero::text, m.type::text || ' · ' || m.variation::text || ' L', m.saisi_le, 'fuel-stocks', m.id
    FROM public.mouvements_carburant m, moi
   WHERE m.statut = 'a_valider' AND (public.has_module_write('fuel') OR moi.admin) AND moi.id IS DISTINCT FROM m.saisi_par
  UNION ALL
  SELECT 'Carburant', 'Inventaire de cuve à valider', NULL::text, i.volume_mesure::text || ' L mesurés', i.cree_le, 'fuel-stocks', i.id
    FROM public.inventaires_carburant i, moi
   WHERE i.statut = 'a_valider' AND (public.has_module_write('fuel') OR moi.admin) AND moi.id IS DISTINCT FROM i.cree_par
  UNION ALL
  SELECT 'Exploitation', 'Clôture de poste à valider', to_char(p.date_poste, 'DD/MM/YYYY'), NULL::text, p.cloture_le, 'postes', p.id
    FROM public.postes p, moi
   WHERE p.statut = 'cloture' AND (public.has_module_write('planning') OR moi.admin) AND moi.id IS DISTINCT FROM p.cloture_par
  UNION ALL
  SELECT 'Maintenance', 'Remise en service à valider', i.numero::text, i.description::text, i.fin_le, 'interventions-loueur', i.id
    FROM public.interventions_loueur i, moi
   WHERE i.statut = 'terminee' AND (public.has_module_write('maintenance') OR moi.admin) AND moi.id IS DISTINCT FROM i.fin_saisie_par
  UNION ALL
  SELECT 'Tickets CBG', 'Écart de relevé à décider', r.reference::text, e.nature || coalesce(' · ' || e.detail, ''), r.importe_le, 'tickets-cbg', e.id
    FROM public.ecarts_releve_cbg e JOIN public.releves_cbg r ON r.id = e.releve_id, moi
   WHERE e.decision IS NULL AND e.nature <> 'concordant' AND (public.has_module_write('trips') OR moi.admin)
  UNION ALL
  SELECT 'Facturation', 'Facture à signer', f.numero::text, f.montant_ttc::text || ' ' || f.devise, f.soumise_le, 'invoices', f.id
    FROM public.factures f, moi
   WHERE f.statut = 'a_signer' AND moi.role = 'director'
  UNION ALL
  SELECT 'HSE', 'Action corrective en retard', coalesce(i.numero, s.numero)::text, a.libelle || ' · ' || a.responsable, a.echeance::timestamptz,
         CASE WHEN a.inspection_id IS NOT NULL THEN 'hse-prevention' ELSE 'incidents' END, a.id
    FROM public.actions_correctives a
    LEFT JOIN public.incidents i ON i.id = a.incident_id
    LEFT JOIN public.inspections s ON s.id = a.inspection_id, moi
   WHERE a.statut = 'ouverte' AND a.echeance < current_date AND (public.has_module_write('trips') OR moi.admin)
  UNION ALL
  SELECT 'HSE', 'Plan de prévention à signer', p.numero || ' v' || p.version, p.intervenant || ' · ' || p.perimetre, p.redige_le, 'hse-prevention', p.id
    FROM public.plans_prevention p, moi
   WHERE p.statut = 'brouillon' AND p.valide_au >= current_date AND (public.has_module_approve('trips') OR moi.admin)
     AND moi.id IS DISTINCT FROM p.redige_par AND NOT (moi.id = ANY (p.contributeurs))
  UNION ALL
  SELECT 'Contrats',
         CASE WHEN e.echu THEN 'Contrat échu : renouvellement ou clôture à décider'
              WHEN e.nature_echeance = 'limite_preavis' THEN 'Préavis de contrat à décider'
              ELSE 'Échéance de contrat' END,
         e.reference::text,
         e.contrepartie || ' · ' || CASE WHEN e.nature_echeance = 'limite_preavis' THEN 'préavis jusqu''au ' ELSE 'fin le ' END
           || to_char(e.date_cle, 'DD/MM/YYYY') || CASE WHEN e.denonce_le IS NOT NULL THEN ' · dénoncé' ELSE '' END,
         e.date_alerte::timestamptz, 'contrats', NULL::uuid
    FROM public.v_echeances_contrats e, moi
   WHERE e.a_signaler AND (public.has_module_write('contracts') OR moi.admin)
  UNION ALL
  SELECT 'Contrats', 'Clause contractuelle à décider', k.libelle,
         k.montant_propose_ht::text || ' ' || k.devise || ' HT · ' || to_char(k.periode_debut, 'MM/YYYY'),
         k.calcule_le, 'engagements', k.id
    FROM public.calculs_clauses k, moi
   WHERE k.statut = 'propose'
     AND ((public.has_module_write('contracts') AND public.has_module_write('invoices')) OR public.has_module_approve('contracts') OR moi.admin)
  UNION ALL
  SELECT 'Budgets', 'Budget dépassé', b.numero, b.nature || coalesce(' · ' || b.site, '') || ' · ' || b.consommation_pct::text || ' % consommé',
         b.cree_le, 'budgets', NULL::uuid
    FROM public.v_suivi_budgets b, moi
   WHERE b.depassement AND (public.has_module_write('costs') OR moi.admin)
  UNION ALL
  -- D-160 : dossiers du centre de controle affectes a moi (personne ou role).
  SELECT 'Centre de contrôle', 'Dossier affecté à traiter', d.numero, d.titre, coalesce(d.affecte_le, d.ouvert_le), 'alerts', d.id
    FROM public.dossiers_controle d, moi
   WHERE d.etat IN ('affecte', 'en_intervention')
     AND (d.affecte_a = moi.id OR (d.affecte_role IS NOT NULL AND d.affecte_role = moi.role))
  UNION ALL
  -- D-160 : resolutions a valider (capacite valider, separation respectee).
  SELECT 'Centre de contrôle', 'Résolution à valider', d.numero, d.titre, d.resolu_le, 'alerts', d.id
    FROM public.dossiers_controle d, moi
   WHERE d.etat = 'resolu' AND public.centre_capacite('valider')
     AND NOT (d.separation_requise AND d.resolu_par IS NOT DISTINCT FROM moi.id);
$$;
REVOKE EXECUTE ON FUNCTION public.mes_validations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mes_validations() TO authenticated;

-- 11. Rattrapage des evenements et alertes existants ---------------------------------------------
SELECT public.centre_synchroniser();
