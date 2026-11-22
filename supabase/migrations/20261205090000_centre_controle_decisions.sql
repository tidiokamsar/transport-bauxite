/*
  Centre de controle : decisions du proprietaire du 2026-11-22 (D-161),
  sur le socle D-160 (20261203120000_centre_controle.sql, deploye).

  Decisions confirmees :
  1. Delais de prise en charge : critique 15 min, elevee 30 min, moyenne
     60 min, information sans delai ; sans prise en charge : rappel a
     l'echeance, puis escalade a la direction apres le meme delai.
  2. Validation par une autre personne que celle qui resout : exigee pour
     critique et elevee ; cloture directe pour moyenne et information.
  3. Responsable d'exploitation (escalades) = director ; dispatch =
     operations_manager et fleet_manager.
  4. Courriel actif pour les dossiers critiques et eleves et pour les
     escalades, vers les comptes actifs des roles concernes (adresse du
     compte) ; moyenne et information : application seulement.

  Contenu :
  A. `centre_controle_priorites` : reglage par priorite (delai, escalade,
     validation par un tiers, courriel), plancher applique a chaque dossier
     (declencheur `dossiers_controle_exigences` : a l'ouverture et a chaque
     changement de priorite, jamais d'abaissement). Les regles encore
     `a_confirmer` recoivent les valeurs de leur priorite et sont
     confirmees (journal `regles_controle_journal`, motif D-161) ; les
     capacites par role sont confirmees. Aucun dossier existant n'est
     modifie par la migration.
  B. Courriel : canal active (parametres techniques dans
     `canaux_notification.parametres`), `centre_notifier` ne prepare un
     courriel que pour les priorites concernees et les escalades, avec le
     lien du dossier ; expediteur `deploy/vps/envoyer-courriels.sh` par
     `courriels_a_envoyer` (reservation FOR UPDATE SKIP LOCKED) et
     `marquer_courriel` (envoye, reprise avec delai, abandon) ; reservees
     au service.
  C. `enregistrer_regle_controle` : desactivation motivee, motif au
     journal (ecran #/alerts/regles).
  D. `resoudre_alerte` (D-068) : pour un dossier qui exige une validation,
     la resolution passe le dossier en « resolu, a valider » ; l'alerte
     n'est resolue qu'a la validation par un tiers (valider_dossier).

  Additive et idempotente (appliquee deux fois au rejeu). Fonctions
  reprises de leur derniere definition : centre_notifier, centre_relancer,
  enregistrer_regle_controle (20261203120000), resoudre_alerte
  (20261121150000).
*/

-- A. Reglage par priorite ------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.centre_controle_priorites (
  priorite text PRIMARY KEY CHECK (priorite IN ('critique', 'elevee', 'moyenne', 'information')),
  delai_prise_en_charge_minutes integer CHECK (delai_prise_en_charge_minutes IS NULL OR delai_prise_en_charge_minutes > 0),
  escalade_roles text[] NOT NULL DEFAULT '{}',
  escalade_delai_minutes integer CHECK (escalade_delai_minutes IS NULL OR escalade_delai_minutes > 0),
  validation_tiers boolean NOT NULL,
  courriel boolean NOT NULL,
  decision text NOT NULL DEFAULT 'D-161',
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz NOT NULL DEFAULT now(),
  CHECK ((escalade_delai_minutes IS NULL) = (cardinality(escalade_roles) = 0))
);
COMMENT ON TABLE public.centre_controle_priorites IS 'D-161 : reglage par priorite (decisions du proprietaire du 2026-11-22) ; plancher de chaque dossier (delai, validation par un tiers), escalade par defaut, courriel ; ecriture par definir_priorite_controle.';
ALTER TABLE public.centre_controle_priorites ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.centre_controle_priorites FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.centre_controle_priorites TO authenticated;
GRANT ALL ON public.centre_controle_priorites TO service_role;
DROP POLICY IF EXISTS lecture ON public.centre_controle_priorites;
CREATE POLICY lecture ON public.centre_controle_priorites FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);
INSERT INTO public.centre_controle_priorites (priorite, delai_prise_en_charge_minutes, escalade_roles, escalade_delai_minutes, validation_tiers, courriel) VALUES
  ('critique', 15, ARRAY['director'], 15, true, true),
  ('elevee', 30, ARRAY['director'], 30, true, true),
  ('moyenne', 60, ARRAY['director'], 60, false, false),
  ('information', NULL, '{}', NULL, false, false)
ON CONFLICT (priorite) DO NOTHING;

CREATE OR REPLACE FUNCTION public.definir_priorite_controle(p_priorite text, p_reglage jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_esc text[];
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Configuration reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_reglage IS NULL OR jsonb_typeof(p_reglage) <> 'object' THEN
    RAISE EXCEPTION 'Reglage attendu sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  v_esc := ARRAY(SELECT jsonb_array_elements_text(coalesce(p_reglage -> 'escalade_roles', '[]'::jsonb)));
  IF NOT public.centre_roles_valides(v_esc) THEN
    RAISE EXCEPTION 'Role d''escalade inconnu' USING ERRCODE = '22023';
  END IF;
  UPDATE public.centre_controle_priorites SET
    delai_prise_en_charge_minutes = (p_reglage ->> 'delai_prise_en_charge_minutes')::integer,
    escalade_roles = v_esc, escalade_delai_minutes = (p_reglage ->> 'escalade_delai_minutes')::integer,
    validation_tiers = coalesce((p_reglage ->> 'validation_tiers')::boolean, validation_tiers),
    courriel = coalesce((p_reglage ->> 'courriel')::boolean, courriel),
    decision = coalesce(nullif(btrim(coalesce(p_reglage ->> 'decision', '')), ''), decision),
    modifie_par = auth.uid(), modifie_le = now()
   WHERE priorite = p_priorite;
  IF NOT FOUND THEN RAISE EXCEPTION 'Priorite inconnue : %', p_priorite USING ERRCODE = '22023'; END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_priorite_controle(text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_priorite_controle(text, jsonb) TO authenticated;

-- Plancher par priorite : delai de prise en charge (le plus court de la regle
-- et de la priorite) et validation par un tiers ; jamais d'abaissement.
-- A l'ouverture et quand la priorite change (qualification, changement
-- motive) ; un dossier deja pris en charge garde son echeance.
CREATE OR REPLACE FUNCTION public.dossiers_controle_exigences()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE p public.centre_controle_priorites;
BEGIN
  SELECT * INTO p FROM public.centre_controle_priorites WHERE priorite = NEW.priorite;
  IF NOT FOUND THEN RETURN NEW; END IF;
  NEW.validation_requise := NEW.validation_requise OR p.validation_tiers;
  NEW.separation_requise := NEW.separation_requise OR p.validation_tiers;
  IF p.delai_prise_en_charge_minutes IS NOT NULL AND NEW.acquitte_le IS NULL AND NEW.etat IN ('a_qualifier', 'ouvert') THEN
    NEW.echeance_prise_en_charge := LEAST(NEW.echeance_prise_en_charge, NEW.ouvert_le + make_interval(mins => p.delai_prise_en_charge_minutes));
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dossiers_controle_exigences() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS dossiers_controle_exigences ON public.dossiers_controle;
CREATE TRIGGER dossiers_controle_exigences BEFORE INSERT OR UPDATE OF priorite ON public.dossiers_controle
  FOR EACH ROW EXECUTE FUNCTION public.dossiers_controle_exigences();

-- Regles par defaut encore a confirmer : valeurs de leur priorite, confirmees.
ALTER TABLE public.regles_controle_journal ADD COLUMN IF NOT EXISTS motif text;
DO $$
DECLARE r public.regles_controle; p public.centre_controle_priorites;
BEGIN
  FOR r IN SELECT * FROM public.regles_controle WHERE a_confirmer AND decision = 'D-160' ORDER BY code FOR UPDATE LOOP
    SELECT * INTO p FROM public.centre_controle_priorites WHERE priorite = r.priorite;
    UPDATE public.regles_controle SET delai_prise_en_charge_minutes = p.delai_prise_en_charge_minutes,
           escalade_roles = p.escalade_roles, escalade_delai_minutes = p.escalade_delai_minutes,
           validation_requise = p.validation_tiers, separation_resolution_validation = p.validation_tiers,
           a_confirmer = false, decision = 'D-161', modifie_le = now()
     WHERE id = r.id;
    INSERT INTO public.regles_controle_journal (regle_id, avant, apres, auteur, motif)
    SELECT r.id, to_jsonb(r), to_jsonb(x), NULL, 'D-161 : decisions du proprietaire du 2026-11-22 (delais, escalade a la direction, validation par un tiers pour critique et elevee)'
      FROM public.regles_controle x WHERE x.id = r.id;
  END LOOP;
END;
$$;
COMMENT ON TABLE public.regles_controle IS 'D-160, D-161 : regles du centre de controle (CDC directeur 5.4, 11.3) ; type_evenement = type d''evenement operationnel (y compris types a venir) ou regle d''alerte D-068 ; valeurs par defaut confirmees par D-161 ; ecriture par enregistrer_regle_controle.';

-- Decision 3 : correspondance des roles confirmee (dispatch = operations_manager
-- et fleet_manager ; responsable d'exploitation = director).
UPDATE public.centre_controle_capacites SET a_confirmer = false, modifie_le = now() WHERE a_confirmer;

-- B. Courriel --------------------------------------------------------------------------------------
ALTER TABLE public.canaux_notification ADD COLUMN IF NOT EXISTS parametres jsonb NOT NULL DEFAULT '{}'::jsonb;
COMMENT ON COLUMN public.canaux_notification.parametres IS 'D-161 : parametres techniques du canal (courriel : url_application, tentatives_max, delai_reprise_minutes, peremption_heures, courriel_escalade).';
UPDATE public.canaux_notification
   SET parametres = '{"url_application": "https://sigtb.infranetgn.com", "tentatives_max": 5, "delai_reprise_minutes": 5, "peremption_heures": 24, "courriel_escalade": true}'::jsonb || parametres
 WHERE canal = 'courriel';
-- Decision 4 : activation (une seule fois ; une desactivation ulterieure par
-- l'administrateur n'est pas annulee par un rejeu).
UPDATE public.canaux_notification
   SET actif = true, modifie_le = now(),
       note = 'Actif (D-161, decision du proprietaire du 2026-11-22) : dossiers critiques et eleves et escalades, vers l''adresse du compte ; envoi par deploy/vps/envoyer-courriels.sh (SMTP de la pile).'
 WHERE canal = 'courriel' AND note NOT LIKE '%D-161%';

UPDATE public.gabarits_notification
   SET sujet = '[SIGTB] {titre}',
       corps = E'Bonjour,\n\n{titre}\n{message}\n\nOuvrir le dossier dans SIGTB : {lien}\n\nCe message est envoye automatiquement par SIGTB. Il ne remplace pas la prise en charge du dossier dans l''application.'
 WHERE code = 'dossier_controle' AND canal = 'courriel' AND corps NOT LIKE '%{lien}%';
COMMENT ON TABLE public.gabarits_notification IS 'D-160, D-161 : gabarits des notifications ; variables {titre}, {message}, {niveau}, {lien} (adresse du dossier).';

ALTER TABLE public.notifications_sortie ADD COLUMN IF NOT EXISTS prochain_essai_le timestamptz;
ALTER TABLE public.notifications_sortie ADD COLUMN IF NOT EXISTS verrouille_jusqua timestamptz;
COMMENT ON COLUMN public.notifications_sortie.verrouille_jusqua IS 'D-161 : reservation par courriels_a_envoyer ; un verrou expire sans compte rendu = resultat inconnu, ligne abandonnee (jamais renvoyee : une notification = un courriel au plus).';
CREATE INDEX IF NOT EXISTS notifications_sortie_attente_idx ON public.notifications_sortie (canal, cree_le) WHERE statut IN ('en_attente', 'echec');

-- Notification dans l'application (anti-doublon par cle) et, si le canal
-- courriel est actif ET que le dossier est d'une priorite a courriel ou que
-- la notification est une escalade (D-161), ligne de sortie au gabarit avec
-- le lien du dossier. L'auteur de l'action n'est pas notifie de son geste.
CREATE OR REPLACE FUNCTION public.centre_notifier(p_dossier uuid, p_destinataires uuid[], p_cle text, p_niveau text, p_titre text, p_message text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE n integer := 0; c public.canaux_notification; v_courriel boolean; v_lien text;
BEGIN
  SELECT * INTO c FROM public.canaux_notification WHERE canal = 'courriel';
  v_courriel := coalesce(c.actif, false) AND (
    (p_niveau = 'escalade' AND coalesce((c.parametres ->> 'courriel_escalade')::boolean, true))
    OR EXISTS (SELECT 1 FROM public.dossiers_controle d JOIN public.centre_controle_priorites p ON p.priorite = d.priorite
                WHERE d.id = p_dossier AND p.courriel));
  v_lien := rtrim(coalesce(c.parametres ->> 'url_application', 'https://sigtb.infranetgn.com'), '/') || '/#/alerts/' || p_dossier::text;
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
           replace(replace(replace(replace(g.sujet, '{titre}', p_titre), '{niveau}', p_niveau), '{message}', coalesce(p_message, '')), '{lien}', v_lien),
           replace(replace(replace(replace(g.corps, '{titre}', p_titre), '{niveau}', p_niveau), '{message}', coalesce(p_message, '')), '{lien}', v_lien)
      FROM ins JOIN public.gabarits_notification g ON g.code = 'dossier_controle' AND g.canal = 'courriel'
     WHERE v_courriel
    ON CONFLICT (notification_id, canal) DO NOTHING
    RETURNING 1
  )
  SELECT count(*) INTO n FROM ins;
  IF n > 0 THEN
    PERFORM public.dossier_journaliser(p_dossier, CASE WHEN p_niveau IN ('rappel', 'escalade') THEN p_niveau ELSE 'notification' END,
      NULL, NULL, NULL, jsonb_build_object('niveau', p_niveau, 'cle', p_cle, 'destinataires', n, 'courriel', v_courriel));
  END IF;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.centre_notifier(uuid, uuid[], text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.centre_notifier(uuid, uuid[], text, text, text, text) TO service_role;

-- Rappel puis escalade (reprise de 20261203120000) : escalade de la regle,
-- a defaut celle de la priorite du dossier (D-161) ; delai d'escalade le
-- plus court des deux.
CREATE OR REPLACE FUNCTION public.centre_relancer(p_instant timestamptz)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.dossiers_controle; r public.regles_controle; p public.centre_controle_priorites;
  v_rappels integer := 0; v_escalades integer := 0; v_roles text[]; v_esc_roles text[]; v_esc_delai integer;
BEGIN
  FOR d IN SELECT x.* FROM public.dossiers_controle x
            WHERE x.etat IN ('a_qualifier', 'ouvert') AND x.acquitte_le IS NULL
              AND x.echeance_prise_en_charge IS NOT NULL AND x.echeance_prise_en_charge <= p_instant AND x.escalade_niveau < 2
            ORDER BY x.echeance_prise_en_charge FOR UPDATE SKIP LOCKED LOOP
    r := NULL; p := NULL;
    SELECT * INTO r FROM public.regles_controle WHERE id = d.regle_id;
    SELECT * INTO p FROM public.centre_controle_priorites WHERE priorite = d.priorite;
    v_roles := CASE WHEN r.id IS NULL THEN ARRAY['operations_manager'] ELSE r.roles_destinataires END;
    v_esc_roles := CASE WHEN cardinality(coalesce(r.escalade_roles, '{}')) > 0 THEN r.escalade_roles ELSE coalesce(p.escalade_roles, '{}') END;
    v_esc_delai := LEAST(r.escalade_delai_minutes, p.escalade_delai_minutes);
    IF d.escalade_niveau = 0 THEN
      UPDATE public.dossiers_controle SET escalade_niveau = 1, derniere_relance_le = p_instant WHERE id = d.id;
      PERFORM public.centre_notifier(d.id, public.centre_destinataires(v_roles, d.site_id), 'dossier:' || d.id || ':rappel', 'rappel',
        'Rappel ' || public.centre_libelle_priorite(d.priorite) || ' : ' || d.titre, 'Delai de prise en charge depasse (' || d.numero || ').');
      v_rappels := v_rappels + 1;
    ELSIF v_esc_delai IS NOT NULL AND cardinality(v_esc_roles) > 0
          AND d.echeance_prise_en_charge + make_interval(mins => v_esc_delai) <= p_instant THEN
      UPDATE public.dossiers_controle SET escalade_niveau = 2, derniere_relance_le = p_instant WHERE id = d.id;
      PERFORM public.centre_notifier(d.id, public.centre_destinataires(v_esc_roles, d.site_id), 'dossier:' || d.id || ':escalade', 'escalade',
        'Escalade ' || public.centre_libelle_priorite(d.priorite) || ' : ' || d.titre, 'Non pris en charge apres rappel (' || d.numero || ').');
      v_escalades := v_escalades + 1;
    END IF;
    -- Relance sans destinataire : tracee quand meme, jamais silencieuse.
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

-- Expediteur (deploy/vps/envoyer-courriels.sh) : reservation des courriels a
-- envoyer. Avant : abandon des envois interrompus (verrou expire, resultat
-- inconnu, pas de renvoi), des lignes perimees et des comptes sans adresse
-- ou inactifs (aucune adresse inventee). Canal desactive : rien n'est rendu.
CREATE OR REPLACE FUNCTION public.courriels_a_envoyer(p_limite integer DEFAULT 20)
RETURNS TABLE (sortie_id uuid, destinataire text, objet text, texte text, tentative integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE c public.canaux_notification; v_max integer; v_peremption integer;
BEGIN
  SELECT * INTO c FROM public.canaux_notification WHERE canal = 'courriel';
  v_max := greatest(1, coalesce((c.parametres ->> 'tentatives_max')::integer, 5));
  v_peremption := greatest(1, coalesce((c.parametres ->> 'peremption_heures')::integer, 24));
  UPDATE public.notifications_sortie s SET statut = 'abandonne', verrouille_jusqua = NULL, traite_le = now(),
         erreur = 'Envoi interrompu, resultat inconnu : pas de renvoi (une notification, un courriel au plus)'
   WHERE s.canal = 'courriel' AND s.statut IN ('en_attente', 'echec') AND s.verrouille_jusqua IS NOT NULL AND s.verrouille_jusqua < now();
  UPDATE public.notifications_sortie s SET statut = 'abandonne', traite_le = now(),
         erreur = 'Perime : non envoye dans les ' || v_peremption || ' h'
   WHERE s.canal = 'courriel' AND s.statut IN ('en_attente', 'echec') AND s.verrouille_jusqua IS NULL
     AND s.cree_le < now() - make_interval(hours => v_peremption);
  IF NOT coalesce(c.actif, false) THEN RETURN; END IF;
  UPDATE public.notifications_sortie s SET statut = 'abandonne', traite_le = now(), erreur = 'Aucune adresse de courriel ou compte inactif'
   WHERE s.canal = 'courriel' AND s.statut IN ('en_attente', 'echec') AND s.verrouille_jusqua IS NULL
     AND NOT EXISTS (SELECT 1 FROM auth.users u JOIN public.profiles pr ON pr.id = u.id
                      WHERE u.id = s.user_id AND pr.status = 'active' AND u.email ~ '^[^@[:space:]]+@[^@[:space:]]+$');
  RETURN QUERY
  WITH choisis AS (
    SELECT s.id FROM public.notifications_sortie s
     WHERE s.canal = 'courriel' AND s.statut IN ('en_attente', 'echec') AND s.verrouille_jusqua IS NULL
       AND (s.prochain_essai_le IS NULL OR s.prochain_essai_le <= now()) AND s.tentatives < v_max
     ORDER BY s.cree_le
     LIMIT greatest(1, least(coalesce(p_limite, 20), 100))
     FOR UPDATE SKIP LOCKED
  ), pris AS (
    UPDATE public.notifications_sortie s SET verrouille_jusqua = now() + interval '10 minutes', tentatives = s.tentatives + 1
      FROM choisis WHERE s.id = choisis.id
    RETURNING s.id, s.user_id, s.sujet, s.corps, s.tentatives
  )
  SELECT pris.id, u.email::text, pris.sujet, pris.corps, pris.tentatives
    FROM pris JOIN auth.users u ON u.id = pris.user_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.courriels_a_envoyer(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.courriels_a_envoyer(integer) TO service_role;

-- Compte rendu d'un envoi : envoye ; sinon echec avec reprise apres un delai
-- croissant, abandon apres tentatives_max. Erreur tronquee, sur une ligne
-- (l'expediteur n'y met ni identifiant ni mot de passe).
CREATE OR REPLACE FUNCTION public.marquer_courriel(p_sortie uuid, p_envoye boolean, p_erreur text DEFAULT NULL)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE s public.notifications_sortie; c public.canaux_notification; v_max integer; v_delai integer; v_err text;
BEGIN
  SELECT * INTO s FROM public.notifications_sortie WHERE id = p_sortie FOR UPDATE;
  IF NOT FOUND OR s.canal <> 'courriel' THEN RAISE EXCEPTION 'Ligne de sortie introuvable' USING ERRCODE = 'P0002'; END IF;
  IF s.statut NOT IN ('en_attente', 'echec') OR s.verrouille_jusqua IS NULL OR p_envoye IS NULL THEN
    RAISE EXCEPTION 'Ligne non reservee pour envoi (statut %)', s.statut USING ERRCODE = '22023';
  END IF;
  IF p_envoye THEN
    UPDATE public.notifications_sortie SET statut = 'envoye', traite_le = now(), verrouille_jusqua = NULL, prochain_essai_le = NULL, erreur = NULL
     WHERE id = s.id;
    RETURN 'envoye';
  END IF;
  SELECT * INTO c FROM public.canaux_notification WHERE canal = 'courriel';
  v_max := greatest(1, coalesce((c.parametres ->> 'tentatives_max')::integer, 5));
  v_delai := greatest(1, coalesce((c.parametres ->> 'delai_reprise_minutes')::integer, 5));
  v_err := left(btrim(regexp_replace(coalesce(nullif(btrim(p_erreur), ''), 'Erreur non precisee'), '[[:cntrl:]]+', ' ', 'g')), 300);
  IF s.tentatives >= v_max THEN
    UPDATE public.notifications_sortie SET statut = 'abandonne', traite_le = now(), verrouille_jusqua = NULL, prochain_essai_le = NULL,
           erreur = v_err || ' (abandon apres ' || s.tentatives || ' essais)'
     WHERE id = s.id;
    RETURN 'abandonne';
  END IF;
  UPDATE public.notifications_sortie SET statut = 'echec', verrouille_jusqua = NULL, erreur = v_err,
         prochain_essai_le = now() + make_interval(mins => v_delai * s.tentatives)
   WHERE id = s.id;
  RETURN 'echec';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.marquer_courriel(uuid, boolean, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.marquer_courriel(uuid, boolean, text) TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_admin') THEN
    GRANT EXECUTE ON FUNCTION public.courriels_a_envoyer(integer) TO supabase_admin;
    GRANT EXECUTE ON FUNCTION public.marquer_courriel(uuid, boolean, text) TO supabase_admin;
  END IF;
END;
$$;

-- C. Enregistrement d'une regle (reprise de 20261203120000) : desactivation
-- motivee, motif au journal ; enregistrer depuis l'ecran confirme la regle.
CREATE OR REPLACE FUNCTION public.enregistrer_regle_controle(p_regle jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  avant public.regles_controle; v_id uuid; v_code text := lower(btrim(coalesce(p_regle ->> 'code', '')));
  v_dest text[]; v_esc text[]; v_actif boolean; v_motif text := nullif(btrim(coalesce(p_regle ->> 'motif', '')), '');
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
  v_actif := coalesce((p_regle ->> 'actif')::boolean, true);
  IF avant.id IS NOT NULL AND avant.actif AND NOT v_actif THEN
    v_motif := public.centre_motif(v_motif, 'Motif de desactivation');
  END IF;
  INSERT INTO public.regles_controle AS r (code, libelle, origine, type_evenement, source, conditions, seuil, unite_seuil, duree_minutes,
    site_id, priorite, ouvrir_dossier, roles_destinataires, delai_prise_en_charge_minutes, escalade_roles, escalade_delai_minutes,
    validation_requise, separation_resolution_validation, actif, a_confirmer, decision, modifie_par, modifie_le)
  VALUES (v_code, btrim(coalesce(p_regle ->> 'libelle', '')), p_regle ->> 'origine', p_regle ->> 'type_evenement',
    nullif(btrim(coalesce(p_regle ->> 'source', '')), ''), coalesce(p_regle -> 'conditions', '{}'::jsonb),
    (p_regle ->> 'seuil')::numeric, nullif(btrim(coalesce(p_regle ->> 'unite_seuil', '')), ''), (p_regle ->> 'duree_minutes')::integer,
    (p_regle ->> 'site_id')::uuid, p_regle ->> 'priorite', coalesce((p_regle ->> 'ouvrir_dossier')::boolean, true), v_dest,
    (p_regle ->> 'delai_prise_en_charge_minutes')::integer, v_esc, (p_regle ->> 'escalade_delai_minutes')::integer,
    coalesce((p_regle ->> 'validation_requise')::boolean, true), coalesce((p_regle ->> 'separation_resolution_validation')::boolean, true),
    v_actif, coalesce((p_regle ->> 'a_confirmer')::boolean, false),
    coalesce(nullif(btrim(coalesce(p_regle ->> 'decision', '')), ''), 'D-161'), auth.uid(), now())
  ON CONFLICT (code) DO UPDATE SET libelle = EXCLUDED.libelle, origine = EXCLUDED.origine, type_evenement = EXCLUDED.type_evenement,
    source = EXCLUDED.source, conditions = EXCLUDED.conditions, seuil = EXCLUDED.seuil, unite_seuil = EXCLUDED.unite_seuil,
    duree_minutes = EXCLUDED.duree_minutes, site_id = EXCLUDED.site_id, priorite = EXCLUDED.priorite, ouvrir_dossier = EXCLUDED.ouvrir_dossier,
    roles_destinataires = EXCLUDED.roles_destinataires, delai_prise_en_charge_minutes = EXCLUDED.delai_prise_en_charge_minutes,
    escalade_roles = EXCLUDED.escalade_roles, escalade_delai_minutes = EXCLUDED.escalade_delai_minutes,
    validation_requise = EXCLUDED.validation_requise, separation_resolution_validation = EXCLUDED.separation_resolution_validation,
    actif = EXCLUDED.actif, a_confirmer = EXCLUDED.a_confirmer, decision = EXCLUDED.decision, modifie_par = EXCLUDED.modifie_par, modifie_le = now()
  RETURNING r.id INTO v_id;
  INSERT INTO public.regles_controle_journal (regle_id, avant, apres, auteur, motif)
  SELECT v_id, CASE WHEN avant.id IS NULL THEN NULL ELSE to_jsonb(avant) END, to_jsonb(r), auth.uid(), v_motif FROM public.regles_controle r WHERE r.id = v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_regle_controle(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_regle_controle(jsonb) TO authenticated;

-- D. Resolution d'une alerte D-068 (reprise de 20261121150000) : si son
-- dossier exige une validation (critique, elevee : D-161), le dossier passe
-- en « resolu, a valider » et l'alerte reste prise en compte ; elle ne sera
-- resolue qu'a la validation par une autre personne (valider_dossier).
CREATE OR REPLACE FUNCTION public.resoudre_alerte(p_alerte uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE a public.alerts; d public.dossiers_controle; v_motif text;
BEGIN
  a := public.alerte_traitable(p_alerte);
  v_motif := public.texte_requis(p_motif, 'Motif de resolution');
  SELECT * INTO d FROM public.dossiers_controle WHERE alerte_id = a.id FOR UPDATE;
  IF FOUND AND d.etat NOT IN ('cloture', 'rejete') AND d.validation_requise THEN
    IF d.etat = 'resolu' THEN
      RAISE EXCEPTION 'Resolution deja proposee (dossier %) : en attente de validation par une autre personne', d.numero USING ERRCODE = '22023';
    END IF;
    v_motif := public.centre_motif(v_motif, 'Motif de resolution');
    UPDATE public.dossiers_controle SET etat = 'resolu', resolu_par = auth.uid(), resolu_le = now(), resolution = v_motif,
           acquitte_par = coalesce(acquitte_par, auth.uid()), acquitte_le = coalesce(acquitte_le, now())
     WHERE id = d.id;
    PERFORM public.dossier_journaliser(d.id, 'resolution', d.etat, 'resolu', v_motif, jsonb_build_object('via', 'resoudre_alerte'));
    UPDATE public.alerts SET status = 'acknowledged', acknowledged_by = coalesce(acknowledged_by, auth.uid()),
           acknowledged_at = coalesce(acknowledged_at, now())
     WHERE id = a.id AND status = 'active';
    PERFORM public.centre_notifier(d.id,
      public.centre_destinataires(ARRAY(SELECT x.role FROM public.centre_controle_capacites x WHERE x.capacite = 'valider' AND x.accorde), d.site_id),
      'dossier:' || d.id || ':validation:' || extract(epoch FROM clock_timestamp())::text,
      'validation', 'Resolution a valider : ' || d.titre, 'Dossier ' || d.numero || ' resolu, en attente de validation.');
    RETURN;
  END IF;
  UPDATE public.alerts SET status = 'resolved', resolue_par = auth.uid(), resolue_le = now(),
         motif_resolution = v_motif,
         acknowledged_by = coalesce(acknowledged_by, auth.uid()), acknowledged_at = coalesce(acknowledged_at, now())
   WHERE id = a.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.resoudre_alerte(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resoudre_alerte(uuid, text) TO authenticated;
