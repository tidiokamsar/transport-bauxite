/*
  # Lot R2 du recentrage : HSEC 1 (prise de poste du conducteur) et HSEC 2
  # (inspection pre-operationnelle) conditionnent le Dispatch (D-279)

  Sources : docs/recentrage/07_FICHES_TERRAIN.md (HSEC 1, HSEC 2), decision D3
  du kit (D-266 du registre), D-054, D-217, D-232, D-277. Aucun PDF client
  fourni : gabarits « a confirmer ».

  Existant verifie avant creation (CDC 33) :
  - HSEC 2 existe pour l'essentiel : `points_controle_depart` (types d'engin,
    D-217), `controles_depart` et `controles_depart_points` (append-only,
    D-054), regle commune `controle_depart_creer` (20261230110000), defauts
    `defauts_vehicule` et levee motivee `lever_defaut_vehicule`
    (20261231100000), blocage `blocage_hse` lu par les gardes et les controles
    (20270117090000, D-277). Aucune table d'aptitude du conducteur.
  - Gardes : `garde_dispatch_disponibilite`, `garde_depart_ressources`,
    `controles_avant_affectation` : derniere definition 20270117090000
    (20270117100000 ne les redefinit pas). `valider_reglage` : 20270117090000.
    `reglage_generique` : 20261215120000. `definir_point_controle_depart` :
    20261230110000. `lever_defaut_vehicule` : 20261231100000. Declencheur
    `garde_dispatch_disponibilite` : 20261121210000.
  - Modules : `modules_catalogue`, `formule_modules` et les licences
    (20270107090000) ; les deux licences de production listent 17 modules :
    un module nouveau n'est permis que s'il est couvert par la formule.

  1. Module `hse` (detail confidentiel de la prise de poste) : catalogue des
     modules ; couvert par toute formule qui couvre `trips` (le Dispatch en
     depend, D3) ; ligne de matrice a faux pour chaque role (aucun role ne voit
     le detail ; le droit se donne par compte, `definir_droit_module`, par
     l'administrateur). Aucun droit d'utilisateur n'est donne ici.
  2. HSEC 1 : `hse_prises_poste`, append-only ; une correction est une
     nouvelle ligne qui remplace la courante (motif) ; un inapte n'est leve
     (apte sur le meme chauffeur, jour et quart) que par une autre personne
     que l'auteur de l'inapte, avec motif. Le serveur refuse « apte » si
     l'alcoolemie n'est pas realisee ou est positive, ou si le depistage de
     stupefiants est positif. Effet immediat : un blocage n'attend pas de
     validation (le systeme protege d'abord ; la levee est la decision).
     Lecture du detail : droit `hse` et perimetre du site, sans branche
     administrateur. Le Dispatch ne lit que apte, inapte ou en attente
     (`aptitude_chauffeur`, `aptitudes_chauffeurs`).
  3. Gardes : chauffeur inapte refuse a l'affectation (voyage du jour ou a
     venir) et au depart ; prise de poste absente : refusee au depart
     seulement si le reglage `prise_poste_hse_exigee` vaut true (faux et
     absent par defaut). Controles affiches au Dispatch : `aptitude_hse`
     (bloquant) et `prise_poste_hse` (signal). Les messages disent « inapte »,
     jamais le motif.
  4. HSEC 2 : familles d'inspection (benne, chargeuse et pelle, citerne, liste
     extensible par l'administrateur) ; compteur horaire ; preuve exigee a la
     levee pour les points qui le demandent ; la levee reste au droit
     d'ecriture maintenance ou flotte (D-180). Resultats affiches : conforme =
     apte, reserves = apte avec reserves, non conforme = immobilise (bloque
     HSE). Aucun point de controle cree.
  5. Revue independante du 2026-12-07 (avant fusion) : declencheur du Dispatch
     etendu au jour et au quart ; inaptitude d'un autre quart du jour et du
     jour du depart ; depart saisi apres coup refuse devant une inaptitude qui
     tient encore ; levee interdite a l'auteur d'une inaptitude du jour, tous
     quarts ; aptitude lue sans droit hse : veille et a venir seulement ;
     ecriture hse avec la lecture (porte de licence).

  SECURITY DEFINER, search_path vide. Additive et idempotente.
  Retour arriere : revert de la PR ; CREATE OR REPLACE des fonctions reprises
  depuis leurs fichiers cites ; DROP des fonctions nouvelles. Tables et
  colonnes restent (aucune suppression de donnees).
*/

-- =====================================================================
-- 1. Module hse
-- =====================================================================
INSERT INTO public.modules_catalogue (code, libelle)
VALUES ('hse', 'HSE : prises de poste des conducteurs (detail confidentiel)')
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.formule_modules (formule, module)
SELECT DISTINCT fm.formule, 'hse' FROM public.formule_modules fm WHERE fm.module = 'trips'
ON CONFLICT DO NOTHING;

INSERT INTO public.role_permissions (role, module, can_view, can_create, can_edit, can_delete, can_approve)
SELECT r.role, 'hse', false, false, false, false, false
  FROM (SELECT DISTINCT rp.role FROM public.role_permissions rp) r
 WHERE NOT EXISTS (SELECT 1 FROM public.role_permissions x WHERE x.role = r.role AND x.module = 'hse');

-- =====================================================================
-- 2. Reglage : prise de poste exigee au depart (faux par defaut)
-- =====================================================================
-- Reprise de 20261215120000 : une cle ajoutee.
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
      'chauffeur_code_essais_max', 'chauffeur_code_blocage_minutes', 'carte_tuiles_url',
      'prise_poste_hse_exigee')
    OR coalesce(p_cle ~ '^gps_[a-z_]+$', false);
$$;
REVOKE EXECUTE ON FUNCTION public.reglage_generique(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reglage_generique(text) TO authenticated, service_role;

-- Reprise de 20270117090000 : une cle booleenne ajoutee.
CREATE OR REPLACE FUNCTION public.valider_reglage()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v text := NEW.value ->> 'value'; c record;
BEGIN
  IF NEW.key IN ('mfa_exige', 'carburant_validation_separee', 'kilometrage_validation_separee',
                 'achats_validation_separee', 'paiements_validation_separee', 'controle_depart_exige',
                 'planification_cloture_separee', 'clauses_renonciation_separee',
                 'alerte_intervention_retard_active', 'alerte_controle_non_conforme_active', 'alerte_document_expire_active',
                 'alerte_action_corrective_retard_active', 'alerte_epi_echu_active', 'alerte_inspection_retard_active',
                 'pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif', 'pneu_configuration_exigee',
                 'pneu_blocage_affectation_actif', 'prise_poste_hse_exigee')
     OR NEW.key ~ '^alerte_pneu_[a-z_]+_active$' THEN
    IF v IS NULL OR v NOT IN ('true', 'false') THEN
      RAISE EXCEPTION 'Reglage % : valeur true ou false attendue', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('alerte_immobilisation_longue_h', 'alerte_ecart_carburant_l', 'alerte_voyage_sans_ticket_h') THEN
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' OR v::numeric <= 0 THEN
      RAISE EXCEPTION 'Reglage % : nombre strictement positif attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('tolerance_poids_cbg_t', 'pneu_profondeur_min_mm', 'pneu_inspection_max_jours', 'pneu_reforme_precoce_km') THEN
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' THEN
      RAISE EXCEPTION 'Reglage % : nombre positif attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'tolerance_controle_loueur_pct' THEN
    -- D-192 : pourcentage du montant attendu, de 0 a 100.
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' OR v::numeric > 100 THEN
      RAISE EXCEPTION 'Reglage % : pourcentage de 0 a 100 attendu (point decimal)', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('fournisseurs_alerte_documents_jours', 'consultation_offres_minimum', 'contrats_alerte_echeance_jours') THEN
    IF v IS NULL OR v !~ '^\d+$' OR (NEW.key = 'consultation_offres_minimum' AND v::integer < 1) THEN
      RAISE EXCEPTION 'Reglage % : nombre entier attendu (au moins 1 offre)', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key ~ '^gps_[a-z_]+$' OR NEW.key IN ('chauffeur_code_essais_max', 'chauffeur_code_blocage_minutes') THEN
    -- Lus par gps_parametre (D-156) : entier de 1 a 999999, sinon le defaut s'appliquerait en silence.
    IF v IS NULL OR v !~ '^[0-9]{1,6}$' OR v::integer < 1 THEN
      RAISE EXCEPTION 'Reglage % : nombre entier de 1 a 999999 attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'carte_tuiles_url' THEN
    IF v IS NULL OR v !~ '^https://[^ ]+\{z\}[^ ]*\{x\}[^ ]*\{y\}' THEN
      RAISE EXCEPTION 'Reglage % : adresse https avec {z}, {x} et {y} attendue', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'carte_couleurs' THEN
    IF jsonb_typeof(NEW.value -> 'value') IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'Reglage % : objet {etat: "#rrggbb"} attendu', NEW.key USING ERRCODE = '22023';
    END IF;
    FOR c IN SELECT key, value FROM jsonb_each_text(NEW.value -> 'value') LOOP
      IF c.key NOT IN ('mouvement', 'arret', 'ancienne', 'non_qualifiee', 'anomalie', 'selection') OR c.value !~ '^#[0-9a-fA-F]{6}$' THEN
        RAISE EXCEPTION 'Reglage % : couleur % invalide', NEW.key, c.key USING ERRCODE = '22023';
      END IF;
    END LOOP;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.prise_poste_hse_exigee()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce((SELECT (s.value ->> 'value') = 'true' FROM public.settings s WHERE s.key = 'prise_poste_hse_exigee'), false);
$$;
REVOKE EXECUTE ON FUNCTION public.prise_poste_hse_exigee() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prise_poste_hse_exigee() TO authenticated, service_role;

-- =====================================================================
-- 3. HSEC 1 : prises de poste
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.hse_prises_poste (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  date_poste date NOT NULL,
  shift_id uuid NOT NULL REFERENCES public.work_shifts(id),
  site_id uuid REFERENCES public.sites(id),
  vehicle_id uuid REFERENCES public.vehicles(id),
  effectue_le timestamptz NOT NULL,
  agent_id uuid NOT NULL REFERENCES auth.users(id),
  agent_remplace uuid REFERENCES public.profiles(id),
  epi_casque boolean NOT NULL,
  epi_chaussures boolean NOT NULL,
  epi_haute_visibilite boolean NOT NULL,
  epi_radio boolean NOT NULL,
  alcoolemie text NOT NULL CHECK (alcoolemie IN ('realise_negatif', 'realise_positif', 'non_realise')),
  alcoolemie_resultat text CHECK (alcoolemie_resultat IS NULL OR char_length(alcoolemie_resultat) <= 100),
  stupefiants text NOT NULL CHECK (stupefiants IN ('realise_negatif', 'realise_positif', 'non_realise', 'non_requis')),
  fatigue boolean NOT NULL,
  somnolence boolean NOT NULL,
  vigilance_alteree boolean NOT NULL,
  medicaments_vigilance boolean NOT NULL,
  observation text CHECK (observation IS NULL OR char_length(observation) <= 2000),
  decision text NOT NULL CHECK (decision IN ('apte', 'inapte')),
  motif_inaptitude text,
  chauffeur_remplacant uuid REFERENCES public.drivers(id),
  remplace_id uuid REFERENCES public.hse_prises_poste(id),
  motif_correction text,
  source text NOT NULL DEFAULT 'bureau' CHECK (source IN ('bureau', 'tablette')),
  saisi_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT hse_prises_poste_inapte_motive CHECK (decision = 'apte' OR char_length(btrim(coalesce(motif_inaptitude, ''))) >= 5),
  CONSTRAINT hse_prises_poste_apte_coherent CHECK (decision = 'inapte'
    OR (alcoolemie = 'realise_negatif' AND stupefiants <> 'realise_positif' AND chauffeur_remplacant IS NULL AND motif_inaptitude IS NULL)),
  CONSTRAINT hse_prises_poste_remplacant CHECK (chauffeur_remplacant IS NULL OR chauffeur_remplacant <> driver_id),
  CONSTRAINT hse_prises_poste_correction_motivee CHECK (remplace_id IS NULL OR char_length(btrim(coalesce(motif_correction, ''))) >= 5)
);
COMMENT ON TABLE public.hse_prises_poste IS
  'D-279 (lot R2), HSEC 1 : prise de poste du conducteur par l''agent HSE ; append-only ; la ligne courante d''un chauffeur, d''un jour et d''un quart est celle qu''aucune autre ne remplace. Detail lisible avec le droit hse seulement ; le Dispatch lit apte, inapte ou en attente (aptitude_chauffeur).';
CREATE UNIQUE INDEX IF NOT EXISTS hse_prises_poste_une_racine ON public.hse_prises_poste (driver_id, date_poste, shift_id) WHERE remplace_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS hse_prises_poste_un_successeur ON public.hse_prises_poste (remplace_id) WHERE remplace_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS hse_prises_poste_jour ON public.hse_prises_poste (date_poste, shift_id);

ALTER TABLE public.hse_prises_poste ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.hse_prises_poste FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.hse_prises_poste TO authenticated;
GRANT ALL ON public.hse_prises_poste TO service_role;
DROP POLICY IF EXISTS lecture_hse ON public.hse_prises_poste;
CREATE POLICY lecture_hse ON public.hse_prises_poste FOR SELECT TO authenticated
  USING (public.has_module_view('hse') AND public.site_permis(site_id));

DROP TRIGGER IF EXISTS garde_append_only ON public.hse_prises_poste;
CREATE TRIGGER garde_append_only BEFORE UPDATE OR DELETE ON public.hse_prises_poste
  FOR EACH ROW EXECUTE FUNCTION public.garde_append_only_hse();

-- Aptitude d'un chauffeur pour un jour et un quart, d'apres les prises de poste.
-- Ligne courante : aucune autre ne la remplace. p_a (heure d'un depart) : etat au moment
-- du depart ; NULL = etat actuel.
--   - une inaptitude compte si elle n'etait pas levee a p_a, et si elle etait deja
--     effectuee a p_a OU si elle est toujours courante (un depart saisi apres coup ne
--     passe pas devant une inaptitude qui tient encore, revue R2 point 5) ;
--   - un apte compte s'il etait effectue a p_a et non remplace a p_a.
-- Quart du voyage d'abord ; sans prise de poste sur ce quart, une inaptitude d'un autre
-- quart du meme jour rend inapte (revue R2 point 2) ; p_shift NULL : tous les quarts.
CREATE OR REPLACE FUNCTION public.hse_aptitude_calculee(p_driver uuid, p_date date, p_shift uuid, p_a timestamptz DEFAULT NULL)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH lignes AS (
    SELECT p.shift_id, p.decision, p.effectue_le,
           NOT EXISTS (SELECT 1 FROM public.hse_prises_poste n WHERE n.remplace_id = p.id) AS courante,
           NOT EXISTS (SELECT 1 FROM public.hse_prises_poste n
                        WHERE n.remplace_id = p.id AND (p_a IS NULL OR n.effectue_le <= p_a)) AS courante_a
      FROM public.hse_prises_poste p
     WHERE p.driver_id = p_driver AND p.date_poste = p_date
  ), comptees AS (
    SELECT l.shift_id, l.decision FROM lignes l
     WHERE l.courante_a
       AND ((l.decision = 'inapte' AND (p_a IS NULL OR l.effectue_le <= p_a OR l.courante))
         OR (l.decision = 'apte' AND (p_a IS NULL OR l.effectue_le <= p_a)))
  )
  SELECT CASE WHEN p_driver IS NULL OR p_date IS NULL THEN NULL
              WHEN EXISTS (SELECT 1 FROM comptees c WHERE (p_shift IS NULL OR c.shift_id = p_shift) AND c.decision = 'inapte') THEN 'inapte'
              WHEN EXISTS (SELECT 1 FROM comptees c WHERE (p_shift IS NULL OR c.shift_id = p_shift) AND c.decision = 'apte') THEN 'apte'
              WHEN p_shift IS NOT NULL AND EXISTS (SELECT 1 FROM comptees c WHERE c.decision = 'inapte') THEN 'inapte'
              ELSE 'en_attente' END;
$$;
REVOKE EXECUTE ON FUNCTION public.hse_aptitude_calculee(uuid, date, uuid, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.hse_aptitude_calculee(uuid, date, uuid, timestamptz) TO service_role;
COMMENT ON FUNCTION public.hse_aptitude_calculee(uuid, date, uuid, timestamptz) IS
  'D-279 : aptitude du conducteur (apte, inapte, en_attente) d''apres les prises de poste ; interne, lue par les gardes et les fonctions du Dispatch.';

-- Lecture de l'aptitude hors droit hse : jour courant, veille et a venir seulement (pas
-- d'historique des inaptitudes, revue R2 point 11).
CREATE OR REPLACE FUNCTION public.hse_aptitude_lisible(p_date date)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.has_module_view('hse')
      OR ((public.has_module_view('trips') OR public.has_module_view('planning')) AND p_date >= current_date - 1);
$$;
REVOKE EXECUTE ON FUNCTION public.hse_aptitude_lisible(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.hse_aptitude_lisible(date) TO authenticated, service_role;

-- p_donnees : driver_id, date_poste, shift_id, vehicle_id, effectue_le, agent_remplace, epi_casque,
-- epi_chaussures, epi_haute_visibilite, epi_radio, alcoolemie, alcoolemie_resultat, stupefiants,
-- fatigue, somnolence, vigilance_alteree, medicaments_vigilance, observation, decision,
-- motif_inaptitude, chauffeur_remplacant, motif_correction.
CREATE OR REPLACE FUNCTION public.enregistrer_prise_poste_hse(p_donnees jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n public.hse_prises_poste;
  d public.drivers;
  c public.hse_prises_poste;
  v_id uuid;
BEGIN
  -- Ecriture et lecture (la porte de licence ne porte que sur la lecture, revue R2 point 8).
  IF NOT (public.has_module_write('hse') AND public.has_module_view('hse')) THEN
    RAISE EXCEPTION 'Droit d''ecriture HSE requis (prise de poste)' USING ERRCODE = '42501';
  END IF;
  IF p_donnees IS NULL OR jsonb_typeof(p_donnees) <> 'object' THEN
    RAISE EXCEPTION 'Donnees de la prise de poste requises' USING ERRCODE = '22023';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['driver_id', 'date_poste', 'shift_id', 'vehicle_id', 'effectue_le',
    'agent_remplace', 'epi_casque', 'epi_chaussures', 'epi_haute_visibilite', 'epi_radio', 'alcoolemie',
    'alcoolemie_resultat', 'stupefiants', 'fatigue', 'somnolence', 'vigilance_alteree', 'medicaments_vigilance',
    'observation', 'decision', 'motif_inaptitude', 'chauffeur_remplacant', 'motif_correction']);
  n := jsonb_populate_record(NULL::public.hse_prises_poste, p_donnees);

  SELECT * INTO d FROM public.drivers WHERE id = n.driver_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Chauffeur introuvable' USING ERRCODE = '22023'; END IF;
  IF NOT public.site_permis(d.site_id) THEN
    RAISE EXCEPTION 'Chauffeur hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF n.date_poste IS NULL OR n.shift_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.work_shifts w WHERE w.id = n.shift_id) THEN
    RAISE EXCEPTION 'Jour et quart de la prise de poste requis' USING ERRCODE = '22023';
  END IF;
  IF n.effectue_le IS NULL OR n.effectue_le > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Heure reelle de la prise de poste requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  -- Quart de nuit : la prise de poste peut preceder ou suivre minuit, pas davantage.
  IF n.effectue_le < (n.date_poste - 1)::timestamptz OR n.effectue_le >= (n.date_poste + 2)::timestamptz THEN
    RAISE EXCEPTION 'Heure de la prise de poste eloignee du jour du poste (plus d''un jour d''ecart)' USING ERRCODE = '22023';
  END IF;
  IF n.epi_casque IS NULL OR n.epi_chaussures IS NULL OR n.epi_haute_visibilite IS NULL OR n.epi_radio IS NULL
     OR n.fatigue IS NULL OR n.somnolence IS NULL OR n.vigilance_alteree IS NULL OR n.medicaments_vigilance IS NULL
     OR n.alcoolemie IS NULL OR n.stupefiants IS NULL OR n.decision IS NULL THEN
    RAISE EXCEPTION 'Chaque rubrique de la fiche (EPI, alcoolemie, stupefiants, vigilance, decision) doit etre renseignee'
      USING ERRCODE = '22023';
  END IF;
  -- Regles du serveur (07_FICHES_TERRAIN, HSEC 1) : alcoolemie non realisee = inapte.
  IF n.decision = 'apte' AND n.alcoolemie <> 'realise_negatif' THEN
    RAISE EXCEPTION 'Alcoolemie non realisee ou positive : le chauffeur est inapte' USING ERRCODE = '22023';
  END IF;
  IF n.decision = 'apte' AND n.stupefiants = 'realise_positif' THEN
    RAISE EXCEPTION 'Depistage de stupefiants positif : le chauffeur est inapte' USING ERRCODE = '22023';
  END IF;
  IF n.decision = 'inapte' AND char_length(btrim(coalesce(n.motif_inaptitude, ''))) < 5 THEN
    RAISE EXCEPTION 'Motif d''inaptitude de 5 caracteres au moins requis' USING ERRCODE = '22023';
  END IF;
  IF n.chauffeur_remplacant IS NOT NULL THEN
    IF n.decision <> 'inapte' OR n.chauffeur_remplacant = n.driver_id THEN
      RAISE EXCEPTION 'Chauffeur remplacant : seulement pour un chauffeur inapte, et different de lui' USING ERRCODE = '22023';
    END IF;
    IF NOT public.site_permis((SELECT r.site_id FROM public.drivers r WHERE r.id = n.chauffeur_remplacant)) THEN
      RAISE EXCEPTION 'Chauffeur remplacant hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
  END IF;
  IF n.vehicle_id IS NOT NULL AND NOT public.vehicule_permis(n.vehicle_id) THEN
    RAISE EXCEPTION 'Camion hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF n.agent_remplace IS NOT NULL AND (n.agent_remplace = auth.uid()
     OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = n.agent_remplace)) THEN
    RAISE EXCEPTION 'Agent HSE remplace : un autre compte existant' USING ERRCODE = '22023';
  END IF;

  -- Correction : la nouvelle ligne remplace la courante du meme chauffeur, jour et quart.
  -- Verrou par chauffeur et jour (la regle de levee porte sur tous les quarts du jour).
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.hse_prise_poste.' || n.driver_id::text || '.' || n.date_poste::text, 0));
  SELECT p.* INTO c FROM public.hse_prises_poste p
   WHERE p.driver_id = n.driver_id AND p.date_poste = n.date_poste AND p.shift_id = n.shift_id
     AND NOT EXISTS (SELECT 1 FROM public.hse_prises_poste x WHERE x.remplace_id = p.id);
  IF FOUND THEN
    IF char_length(btrim(coalesce(n.motif_correction, ''))) < 5 THEN
      RAISE EXCEPTION 'Une prise de poste existe deja pour ce chauffeur, ce jour et ce quart : motif de correction de 5 caracteres au moins requis'
        USING ERRCODE = '22023';
    END IF;
  ELSIF n.motif_correction IS NOT NULL THEN
    RAISE EXCEPTION 'Motif de correction sans prise de poste a corriger' USING ERRCODE = '22023';
  END IF;
  -- Un « apte » n'est jamais saisi par l'auteur d'une inaptitude de ce chauffeur et de ce
  -- jour qui tient encore (chaine terminee par une inaptitude), quel que soit le quart :
  -- ni levee directe, ni contournement par un autre quart ou par une correction
  -- intermediaire d'un tiers (revue R2 points 4 et 10).
  IF n.decision = 'apte' AND EXISTS (
       WITH RECURSIVE chaine AS (
         SELECT p.id FROM public.hse_prises_poste p
          WHERE p.driver_id = n.driver_id AND p.date_poste = n.date_poste AND p.decision = 'inapte' AND p.agent_id = auth.uid()
         UNION
         SELECT s.id FROM chaine ch JOIN public.hse_prises_poste s ON s.remplace_id = ch.id
       )
       SELECT 1 FROM chaine ch JOIN public.hse_prises_poste f ON f.id = ch.id
        WHERE f.decision = 'inapte' AND NOT EXISTS (SELECT 1 FROM public.hse_prises_poste x WHERE x.remplace_id = ch.id)) THEN
    RAISE EXCEPTION 'Levee d''une inaptitude : par une autre personne habilitee que l''auteur de l''inaptitude'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.hse_prises_poste (driver_id, date_poste, shift_id, site_id, vehicle_id, effectue_le, agent_id,
    agent_remplace, epi_casque, epi_chaussures, epi_haute_visibilite, epi_radio, alcoolemie, alcoolemie_resultat,
    stupefiants, fatigue, somnolence, vigilance_alteree, medicaments_vigilance, observation, decision,
    motif_inaptitude, chauffeur_remplacant, remplace_id, motif_correction, source)
  VALUES (n.driver_id, n.date_poste, n.shift_id, d.site_id, n.vehicle_id, n.effectue_le, auth.uid(),
    n.agent_remplace, n.epi_casque, n.epi_chaussures, n.epi_haute_visibilite, n.epi_radio, n.alcoolemie,
    nullif(btrim(coalesce(n.alcoolemie_resultat, '')), ''), n.stupefiants, n.fatigue, n.somnolence,
    n.vigilance_alteree, n.medicaments_vigilance, nullif(btrim(coalesce(n.observation, '')), ''), n.decision,
    CASE WHEN n.decision = 'inapte' THEN btrim(n.motif_inaptitude) END, n.chauffeur_remplacant, c.id,
    CASE WHEN c.id IS NOT NULL THEN btrim(n.motif_correction) END, 'bureau')
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_prise_poste_hse(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_prise_poste_hse(jsonb) TO authenticated, service_role;

-- Lecture du Dispatch : apte, inapte ou en attente, rien d'autre. NULL hors droit, hors
-- perimetre ou, sans droit hse, pour un jour anterieur a la veille.
CREATE OR REPLACE FUNCTION public.aptitude_chauffeur(p_driver uuid, p_date date, p_shift uuid DEFAULT NULL)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE WHEN public.hse_aptitude_lisible(p_date)
                   AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = p_driver AND public.site_permis(d.site_id))
              THEN public.hse_aptitude_calculee(p_driver, p_date, p_shift, NULL) END;
$$;
REVOKE EXECUTE ON FUNCTION public.aptitude_chauffeur(uuid, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.aptitude_chauffeur(uuid, date, uuid) TO authenticated, service_role;

-- Liste du Dispatch et de l'agent HSE : chauffeurs actifs du perimetre (nom compris : un
-- agent qui n'a que le droit hse ne lit pas la table des chauffeurs), aptitude du jour et
-- du quart, remplacant propose par l'agent HSE pour un inapte (aucun detail de sante).
CREATE OR REPLACE FUNCTION public.aptitudes_chauffeurs(p_date date, p_shift uuid DEFAULT NULL)
RETURNS TABLE (driver_id uuid, nom text, aptitude text, chauffeur_remplacant uuid)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT d.id, d.name, public.hse_aptitude_calculee(d.id, p_date, p_shift, NULL),
         (SELECT p.chauffeur_remplacant FROM public.hse_prises_poste p
           WHERE p.driver_id = d.id AND p.date_poste = p_date AND (p_shift IS NULL OR p.shift_id = p_shift)
             AND p.decision = 'inapte' AND p.chauffeur_remplacant IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM public.hse_prises_poste x WHERE x.remplace_id = p.id)
           ORDER BY p.effectue_le DESC LIMIT 1)
    FROM public.drivers d
   WHERE p_date IS NOT NULL
     AND public.hse_aptitude_lisible(p_date)
     AND public.site_permis(d.site_id)
     AND d.status = 'active'
   ORDER BY d.name;
$$;
REVOKE EXECUTE ON FUNCTION public.aptitudes_chauffeurs(date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.aptitudes_chauffeurs(date, uuid) TO authenticated, service_role;

-- =====================================================================
-- 4. Gardes et controles du Dispatch
-- =====================================================================
-- Reprise de 20270117090000 : refus d'un chauffeur inapte (voyage du jour ou a venir).
CREATE OR REPLACE FUNCTION public.garde_dispatch_disponibilite()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_cause text; b record;
BEGIN
  IF auth.uid() IS NULL THEN RETURN NEW; END IF;
  IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id) THEN
    SELECT i.cause INTO v_cause FROM public.immobilisations i WHERE i.vehicle_id = NEW.vehicle_id AND i.statut = 'ouverte';
    IF FOUND THEN
      RAISE EXCEPTION 'Camion immobilise (%) : affectation refusee', v_cause USING ERRCODE = '22023';
    END IF;
  END IF;
  IF NEW.loader_vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.loader_vehicle_id IS DISTINCT FROM OLD.loader_vehicle_id)
     AND EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = NEW.loader_vehicle_id AND i.statut = 'ouverte') THEN
    RAISE EXCEPTION 'Engin de chargement immobilise : affectation refusee' USING ERRCODE = '22023';
  END IF;
  -- D-277 : blocage HSE et statut absent, pour un voyage du jour ou a venir ; un voyage
  -- passe saisi apres coup n'est pas juge sur l'etat courant (le depart l'est a son heure).
  IF NEW.planned_date >= current_date THEN
    IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id) THEN
      SELECT * INTO b FROM public.blocage_hse(NEW.vehicle_id);
      IF FOUND THEN
        RAISE EXCEPTION 'Camion bloque HSE (%) : affectation refusee ; lever le defaut ou remettre le pneu en service', b.motif
          USING ERRCODE = '22023';
      END IF;
      IF EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = NEW.vehicle_id AND v.status IS NULL) THEN
        RAISE EXCEPTION 'Etat du camion inconnu (statut_absent) : affectation refusee ; renseigner le statut du camion'
          USING ERRCODE = '22023';
      END IF;
    END IF;
    IF NEW.loader_vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.loader_vehicle_id IS DISTINCT FROM OLD.loader_vehicle_id) THEN
      SELECT * INTO b FROM public.blocage_hse(NEW.loader_vehicle_id);
      IF FOUND THEN
        RAISE EXCEPTION 'Engin de chargement bloque HSE (%) : affectation refusee', b.motif USING ERRCODE = '22023';
      END IF;
    END IF;
    -- D-279 : chauffeur declare inapte a la prise de poste du jour et du quart du voyage,
    -- verifie a chaque ecriture des ressources, du jour ou du quart d'un voyage pas encore
    -- parti (revue R2 points 2 et 9 : changement de quart ou de camion compris).
    IF NEW.driver_id IS NOT NULL AND NEW.etat IN ('DRAFT', 'PLANNED', 'ASSIGNED')
       AND public.hse_aptitude_calculee(NEW.driver_id, NEW.planned_date, NEW.shift_id, NULL) = 'inapte' THEN
      RAISE EXCEPTION 'Chauffeur inapte (prise de poste HSE) : affectation refusee ; choisir un autre chauffeur'
        USING ERRCODE = '22023';
    END IF;
  END IF;
  IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id
                                     OR NEW.driver_id IS DISTINCT FROM OLD.driver_id)
     AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id <> NEW.id AND t.vehicle_id = NEW.vehicle_id
                    AND t.planned_date BETWEEN NEW.planned_date - 1 AND NEW.planned_date + 1
                    AND t.driver_id IS DISTINCT FROM NEW.driver_id
                    AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                   'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) THEN
    RAISE EXCEPTION 'Camion engage sur un autre voyage avec un autre chauffeur' USING ERRCODE = '22023';
  END IF;
  IF NEW.driver_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id
                                    OR NEW.driver_id IS DISTINCT FROM OLD.driver_id)
     AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id <> NEW.id AND t.driver_id = NEW.driver_id
                    AND t.planned_date BETWEEN NEW.planned_date - 1 AND NEW.planned_date + 1
                    AND t.vehicle_id IS DISTINCT FROM NEW.vehicle_id
                    AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                   'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) THEN
    RAISE EXCEPTION 'Chauffeur engage sur un autre voyage avec un autre camion' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

-- Declencheur (20261121210000) : le jour et le quart du voyage s'ajoutent aux colonnes
-- surveillees (un voyage deplace sur un autre quart ou un autre jour est rejuge).
DROP TRIGGER IF EXISTS garde_dispatch_disponibilite ON public.trips;
CREATE TRIGGER garde_dispatch_disponibilite BEFORE INSERT OR UPDATE OF vehicle_id, driver_id, loader_vehicle_id, planned_date, shift_id
  ON public.trips FOR EACH ROW EXECUTE FUNCTION public.garde_dispatch_disponibilite();

-- Reprise de 20270117090000 : au depart, chauffeur inapte refuse ; prise de poste absente
-- refusee si le reglage prise_poste_hse_exigee vaut true.
CREATE OR REPLACE FUNCTION public.garde_depart_ressources()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  t public.trips;
  v public.vehicles;
  d public.drivers;
  v_cause text;
  v_jour date;
  v_manque text;
  v_quoi text := ' : reaffecter le voyage depuis le Dispatch';
  v_aptitude text;
  b record;
BEGIN
  IF auth.uid() IS NULL OR NOT (NEW.etat_avant = 'ASSIGNED' AND NEW.etat_apres = 'AT_LOADING') THEN
    RETURN NEW;
  END IF;
  SELECT * INTO t FROM public.trips WHERE id = NEW.trip_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_jour := coalesce(NEW.survenu_le, now())::date;

  IF t.vehicle_id IS NOT NULL THEN
    SELECT i.cause INTO v_cause FROM public.immobilisations i
     WHERE i.vehicle_id = t.vehicle_id AND i.statut = 'ouverte' LIMIT 1;
    SELECT * INTO v FROM public.vehicles WHERE id = t.vehicle_id;
    IF v_cause IS NOT NULL THEN
      RAISE EXCEPTION 'Depart refuse : camion % immobilise (%)%, ou attendre sa remise en service',
        coalesce(v.registration, '?'), v_cause, v_quoi USING ERRCODE = '22023';
    END IF;
    IF v.status::text IS DISTINCT FROM 'active' THEN
      RAISE EXCEPTION 'Depart refuse : camion % indisponible (statut %)%',
        coalesce(v.registration, '?'), coalesce(v.status::text, 'inconnu'), v_quoi USING ERRCODE = '22023';
    END IF;
    -- D-277 : blocage HSE constate au plus tard a l'heure du depart saisie (saisie apres coup admise).
    SELECT * INTO b FROM public.blocage_hse(t.vehicle_id);
    IF FOUND AND b.depuis <= coalesce(NEW.survenu_le, now()) THEN
      RAISE EXCEPTION 'Depart refuse : camion % bloque HSE (%)%, ou lever le blocage',
        coalesce(v.registration, '?'), b.motif, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;

  IF t.loader_vehicle_id IS NOT NULL THEN
    v_cause := NULL;
    SELECT i.cause INTO v_cause FROM public.immobilisations i
     WHERE i.vehicle_id = t.loader_vehicle_id AND i.statut = 'ouverte' LIMIT 1;
    IF v_cause IS NOT NULL THEN
      SELECT * INTO v FROM public.vehicles WHERE id = t.loader_vehicle_id;
      RAISE EXCEPTION 'Depart refuse : engin de chargement % immobilise (%)%',
        coalesce(v.registration, '?'), v_cause, v_quoi USING ERRCODE = '22023';
    END IF;
    SELECT * INTO b FROM public.blocage_hse(t.loader_vehicle_id);
    IF FOUND AND b.depuis <= coalesce(NEW.survenu_le, now()) THEN
      SELECT * INTO v FROM public.vehicles WHERE id = t.loader_vehicle_id;
      RAISE EXCEPTION 'Depart refuse : engin de chargement % bloque HSE (%)%',
        coalesce(v.registration, '?'), b.motif, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;

  IF t.driver_id IS NOT NULL THEN
    SELECT * INTO d FROM public.drivers WHERE id = t.driver_id;
    IF d.license_expiry IS NOT NULL AND d.license_expiry < v_jour THEN
      RAISE EXCEPTION 'Depart refuse : permis du chauffeur % expire (%)%',
        coalesce(d.name, '?'), to_char(d.license_expiry, 'DD/MM/YYYY'), v_quoi USING ERRCODE = '22023';
    END IF;
    v_manque := public.habilitations_manquantes(t.driver_id, v_jour);
    IF v_manque IS NOT NULL THEN
      RAISE EXCEPTION 'Depart refuse : chauffeur % non habilite le % (% manquant, expire ou retire)%',
        coalesce(d.name, '?'), to_char(v_jour, 'DD/MM/YYYY'), v_manque, v_quoi USING ERRCODE = '22023';
    END IF;
    -- D-279 : prise de poste HSE du jour et du quart du voyage, etat a l'heure du depart ;
    -- une inaptitude du jour du depart (s'il differe du jour du voyage) refuse aussi.
    v_aptitude := public.hse_aptitude_calculee(t.driver_id, t.planned_date, t.shift_id, coalesce(NEW.survenu_le, now()));
    IF v_aptitude = 'inapte'
       OR (v_jour IS DISTINCT FROM t.planned_date
           AND public.hse_aptitude_calculee(t.driver_id, v_jour, NULL, coalesce(NEW.survenu_le, now())) = 'inapte') THEN
      RAISE EXCEPTION 'Depart refuse : chauffeur % inapte (prise de poste HSE)%',
        coalesce(d.name, '?'), v_quoi USING ERRCODE = '22023';
    END IF;
    IF v_aptitude = 'en_attente' AND public.prise_poste_hse_exigee() THEN
      RAISE EXCEPTION 'Depart refuse : prise de poste HSE du chauffeur % absente (reglage prise_poste_hse_exigee)%',
        coalesce(d.name, '?'), v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- Reprise de 20270117090000 : deux controles D-279 (aptitude, prise de poste).
CREATE OR REPLACE FUNCTION public.controles_avant_affectation(
  p_trip uuid,
  p_vehicle uuid,
  p_driver uuid,
  p_loader uuid
)
RETURNS TABLE (code text, libelle text, ok boolean, bloquant boolean, detail text, source text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  WITH contexte AS (
    SELECT t.id, t.planned_date, t.shift_id,
           v.id AS vehicule_id, v.capacity_tonnes, v.contrat_id,
           d.id AS chauffeur_id, d.license_expiry, d.status AS chauffeur_statut,
           c.statut AS contrat_statut, c.date_debut, c.date_fin,
           public.habilitations_manquantes(p_driver, t.planned_date) AS habilitations_manquantes,
           -- Revue R2 point 3 : aptitude lue seulement avec le droit de la lire (trips, planning
           -- ou hse ; sans hse, pas avant la veille) ; sinon les deux controles D-279 sont omis.
           public.hse_aptitude_lisible(t.planned_date) AS aptitude_lisible,
           CASE WHEN public.hse_aptitude_lisible(t.planned_date)
                THEN public.hse_aptitude_calculee(p_driver, t.planned_date, t.shift_id, NULL) END AS aptitude
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = p_vehicle
      LEFT JOIN public.drivers d ON d.id = p_driver
      LEFT JOIN public.contrats c ON c.id = v.contrat_id
     WHERE t.id = p_trip AND public.voyage_permis(t.id)
       -- D-277 (contre-revue) : engin et chargeuse du perimetre de l'appelant, sinon aucun controle.
       AND (p_vehicle IS NULL OR public.site_permis((SELECT x.site_id FROM public.vehicles x WHERE x.id = p_vehicle)))
       AND (p_loader IS NULL OR public.site_permis((SELECT x.site_id FROM public.vehicles x WHERE x.id = p_loader)))
       -- D-279 : chauffeur du perimetre de l'appelant, sinon aucun controle (pas d'aptitude hors perimetre).
       AND (p_driver IS NULL OR public.site_permis((SELECT x.site_id FROM public.drivers x WHERE x.id = p_driver)))
  ), documents AS (
    SELECT x.vehicule_id,
           count(DISTINCT vd.document_type) AS presents
      FROM contexte x
      JOIN public.vehicle_documents vd ON vd.vehicle_id = x.vehicule_id
     WHERE vd.status = 'active'
       AND vd.document_type IN ('insurance', 'registration', 'technical_inspection', 'transport_license')
       AND (vd.expiry_date IS NULL OR vd.expiry_date >= x.planned_date)
     GROUP BY x.vehicule_id
  ), controles AS (
    SELECT 'camion_actif'::text AS code, 'Camion disponible'::text AS libelle,
           (SELECT count(*) > 0 FROM contexte x
              JOIN public.vehicles vv ON vv.id = x.vehicule_id
             WHERE vv.status = 'active' AND vv.vehicle_type::text IN ('tipper','flatbed')) AS ok,
           true AS bloquant,
           'Le camion doit etre actif et adapte au transport'::text AS detail,
           'vehicles'::text AS source
    UNION ALL
    SELECT 'chauffeur_actif', 'Chauffeur disponible',
           (SELECT count(*) > 0 FROM contexte x WHERE x.chauffeur_statut = 'active'),
           true, 'Le chauffeur doit etre actif', 'drivers'
    UNION ALL
    SELECT 'permis_valide', 'Permis valide a la date',
           (SELECT count(*) > 0 FROM contexte x WHERE x.license_expiry >= x.planned_date),
           true, 'Le permis doit couvrir la date du voyage', 'drivers'
    UNION ALL
    SELECT 'habilitations', 'Habilitations du chauffeur',
           (SELECT count(*) > 0 FROM contexte x WHERE x.habilitations_manquantes IS NULL),
           true, 'Habilitations exigibles a la date du voyage', 'habilitations_chauffeur / habilitations_requises'
    UNION ALL
    SELECT 'tare_validee', 'Tare de reference validee',
           (SELECT EXISTS (SELECT 1 FROM contexte x
                             WHERE EXISTS (SELECT 1 FROM public.tare_applicable(x.vehicule_id, x.planned_date)))),
           true, 'Une tare validee applicable doit exister avant affectation (D-095)', 'tare_references'
    UNION ALL
    SELECT 'capacite_renseignee', 'Capacite renseignee',
           (SELECT count(*) > 0 FROM contexte x WHERE x.capacity_tonnes > 0),
           true, 'La capacite du camion doit etre positive', 'vehicles'
    UNION ALL
    SELECT 'immobilisation', 'Aucune immobilisation ouverte',
           NOT EXISTS (SELECT 1 FROM public.immobilisations i
                         WHERE i.vehicle_id IN (p_vehicle, p_loader) AND i.statut = 'ouverte'),
           true, 'Le camion ou l''engin ne doit pas etre immobilise', 'immobilisations'
    UNION ALL
    SELECT 'affectation_concurrente', 'Aucune affectation concurrente',
           NOT EXISTS (SELECT 1 FROM public.trips t
                         WHERE t.id <> p_trip AND t.vehicle_id = p_vehicle
                           AND t.planned_date BETWEEN (SELECT planned_date FROM contexte) - 1 AND (SELECT planned_date FROM contexte) + 1
                           AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                          'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')),
           true, 'Le camion ne doit pas etre en cours de rotation physique (une rotation dechargee qui attend son rapprochement ou la validation de sa FR ne bloque pas, D-138)', 'trips'
    UNION ALL
    SELECT 'contrat_actif', 'Contrat applicable',
           (SELECT count(*) > 0 FROM contexte x
             WHERE x.contrat_id IS NOT NULL AND x.contrat_statut = 'actif'
               AND x.planned_date >= x.date_debut
               AND (x.date_fin IS NULL OR x.planned_date <= x.date_fin)),
           false, 'Contrat renseigne, actif et couvrant la date du voyage', 'contrats / vehicles'
    UNION ALL
    SELECT 'documents_valides', 'Documents du camion a jour',
           (SELECT count(*) = 4 FROM documents),
           false, 'Assurance, immatriculation, visite technique et autorisation de transport', 'vehicle_documents'
    UNION ALL
    SELECT 'hse_bloquant', 'Aucun blocage HSE',
           NOT EXISTS (SELECT 1 FROM unnest(ARRAY[p_vehicle, p_loader]) AS g(id)
                         CROSS JOIN LATERAL public.blocage_hse(g.id) b),
           coalesce((SELECT x.planned_date FROM contexte x) >= current_date, true),
           'Aucun defaut bloquant ouvert du controle avant depart ni, si le reglage l''exige, de defaut critique sur un pneu monte, pour le camion et l''engin de chargement (D-277) ; voyage passe saisi apres coup : signale sans bloquer, le depart est juge a son heure', 'defauts_vehicule / pneus'
    UNION ALL
    SELECT 'etat_connu', 'Etat du camion connu',
           NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle AND v.status IS NULL)
           AND (SELECT count(*) FROM public.trips t WHERE t.vehicle_id = p_vehicle
                   AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) <= 1,
           false, 'Statut du camion renseigne et au plus une rotation physique ouverte ; plusieurs rotations ouvertes signalent une rotation a clore ou a annuler (D-277)', 'vehicles / trips'
    UNION ALL
    SELECT 'arret_ouvert', 'Aucun arret ouvert',
           (SELECT a.id FROM public.arret_ouvert_camion(p_vehicle) a) IS NULL,
           false, 'Un arret declare est ouvert pour ce camion (D-231) : le clore avant de l''engager (D-277)', 'evenements_operationnels'
    UNION ALL
    SELECT 'aptitude_hse', 'Chauffeur non declare inapte',
           coalesce((SELECT x.aptitude FROM contexte x), 'en_attente') <> 'inapte',
           coalesce((SELECT x.planned_date FROM contexte x) >= current_date, true),
           'Chauffeur declare inapte a la prise de poste HSE du jour et du quart du voyage (D-279) : choisir un autre chauffeur', 'prise de poste HSE'
    UNION ALL
    SELECT 'prise_poste_hse', 'Prise de poste HSE faite',
           coalesce((SELECT x.aptitude FROM contexte x), 'en_attente') <> 'en_attente',
           false, 'Aucune prise de poste HSE enregistree pour ce chauffeur, ce jour et ce quart ; le depart est refuse si le reglage prise_poste_hse_exigee est actif (D-279)', 'prise de poste HSE'
  )
  SELECT c.code, c.libelle, c.ok, c.bloquant, c.detail, c.source
    FROM controles c
   WHERE EXISTS (SELECT 1 FROM contexte)
     AND (c.code NOT IN ('aptitude_hse', 'prise_poste_hse') OR coalesce((SELECT x.aptitude_lisible FROM contexte x), false))
   ORDER BY c.bloquant DESC, c.code;
$$;

-- =====================================================================
-- 5. HSEC 2 : familles, compteur horaire, preuve exigee a la levee
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.familles_inspection (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]{1,39}$'),
  libelle text NOT NULL CHECK (btrim(libelle) <> ''),
  types_vehicule text[] NOT NULL CHECK (cardinality(types_vehicule) > 0),
  actif boolean NOT NULL DEFAULT true,
  a_confirmer boolean NOT NULL DEFAULT true,
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.familles_inspection IS
  'D-279, HSEC 2 : familles d''inspection pre-operationnelle (types d''engin regroupes) ; les points de controle restent rattaches aux types (D-217). Familles du kit (benne, chargeuse et pelle, citerne) a confirmer sur les fiches client.';
ALTER TABLE public.familles_inspection ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.familles_inspection FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.familles_inspection TO authenticated;
GRANT ALL ON public.familles_inspection TO service_role;
DROP POLICY IF EXISTS lecture ON public.familles_inspection;
CREATE POLICY lecture ON public.familles_inspection FOR SELECT TO authenticated USING (true);

INSERT INTO public.familles_inspection (code, libelle, types_vehicule) VALUES
  ('benne', 'Benne', ARRAY['tipper']),
  ('chargeuse_pelle', 'Chargeuse et pelle', ARRAY['loader', 'excavator']),
  ('citerne', 'Citerne', ARRAY['tanker'])
ON CONFLICT (code) DO NOTHING;

CREATE OR REPLACE FUNCTION public.definir_famille_inspection(p_code text, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.familles_inspection;
  n public.familles_inspection;
  v_types text[];
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Familles d''inspection reservees a l''administrateur' USING ERRCODE = '42501';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['libelle', 'types_vehicule', 'actif', 'a_confirmer']);
  IF p_donnees ? 'types_vehicule' THEN
    IF jsonb_typeof(p_donnees -> 'types_vehicule') <> 'array' THEN
      RAISE EXCEPTION 'Types d''engin : liste attendue' USING ERRCODE = '22023';
    END IF;
    SELECT array_agg(DISTINCT x ORDER BY x) INTO v_types FROM jsonb_array_elements_text(p_donnees -> 'types_vehicule') x;
    IF v_types IS NULL OR NOT (v_types <@ public.types_vehicule_admis()) THEN
      RAISE EXCEPTION 'Types d''engin : au moins un type connu attendu' USING ERRCODE = '22023';
    END IF;
  END IF;
  SELECT * INTO v_avant FROM public.familles_inspection WHERE code = p_code FOR UPDATE;
  IF NOT FOUND THEN
    IF p_code IS NULL OR p_code !~ '^[a-z][a-z0-9_]{1,39}$' THEN
      RAISE EXCEPTION 'Code de famille : minuscules, chiffres et _ (2 a 40)' USING ERRCODE = '22023';
    END IF;
    IF v_types IS NULL OR btrim(coalesce(p_donnees ->> 'libelle', '')) = '' THEN
      RAISE EXCEPTION 'Libelle et types d''engin requis' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.familles_inspection (code, libelle, types_vehicule, actif, a_confirmer, cree_par)
    VALUES (p_code, btrim(p_donnees ->> 'libelle'), v_types, coalesce((p_donnees ->> 'actif')::boolean, true),
            coalesce((p_donnees ->> 'a_confirmer')::boolean, false), auth.uid())
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('familles_inspection', 'settings', p_code, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN p_code;
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier une famille d''inspection');
  UPDATE public.familles_inspection
     SET libelle = coalesce(nullif(btrim(p_donnees ->> 'libelle'), ''), v_avant.libelle),
         types_vehicule = coalesce(v_types, v_avant.types_vehicule),
         actif = coalesce((p_donnees ->> 'actif')::boolean, v_avant.actif),
         a_confirmer = coalesce((p_donnees ->> 'a_confirmer')::boolean, v_avant.a_confirmer)
   WHERE code = p_code RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('familles_inspection', 'settings', p_code, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_code;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_famille_inspection(text, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_famille_inspection(text, jsonb, text) TO authenticated, service_role;

ALTER TABLE public.points_controle_depart ADD COLUMN IF NOT EXISTS preuve_levee_requise boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.points_controle_depart.preuve_levee_requise IS
  'D-279 : la levee d''un defaut ne de ce point exige une preuve (piece deposee sur le defaut).';

-- Reprise de 20261230110000 : cle preuve_levee_requise acceptee.
CREATE OR REPLACE FUNCTION public.definir_point_controle_depart(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.points_controle_depart;
  n public.points_controle_depart;
  v_types text[];
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Liste des points de controle reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['libelle', 'categorie', 'bloquant', 'ordre', 'types_vehicule', 'preuve_levee_requise']);
  IF p_donnees ? 'types_vehicule' THEN
    IF jsonb_typeof(p_donnees -> 'types_vehicule') NOT IN ('array', 'null') THEN
      RAISE EXCEPTION 'Types d''engin : liste attendue' USING ERRCODE = '22023';
    END IF;
    SELECT array_agg(DISTINCT x ORDER BY x) INTO v_types
      FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(p_donnees -> 'types_vehicule') = 'array' THEN p_donnees -> 'types_vehicule' ELSE '[]'::jsonb END) x;
    IF v_types IS NOT NULL AND NOT (v_types <@ public.types_vehicule_admis()) THEN
      RAISE EXCEPTION 'Type d''engin inconnu : %', array_to_string(ARRAY(SELECT unnest(v_types) EXCEPT SELECT unnest(public.types_vehicule_admis())), ', ')
        USING ERRCODE = '22023';
    END IF;
  END IF;
  IF p_donnees ? 'preuve_levee_requise' AND jsonb_typeof(p_donnees -> 'preuve_levee_requise') <> 'boolean' THEN
    RAISE EXCEPTION 'Preuve exigee a la levee : vrai ou faux' USING ERRCODE = '22023';
  END IF;

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.points_controle_depart, p_donnees - 'types_vehicule');
    IF n.bloquant IS NULL THEN
      RAISE EXCEPTION 'Point bloquant ou non : a preciser' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.points_controle_depart (libelle, categorie, bloquant, ordre, actif, cree_par, types_vehicule, preuve_levee_requise)
    VALUES (btrim(n.libelle), n.categorie, n.bloquant,
      coalesce(n.ordre, (SELECT coalesce(max(p.ordre), 0) + 1 FROM public.points_controle_depart p)), true, auth.uid(), v_types,
      coalesce(n.preuve_levee_requise, false))
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('points_controle_depart', 'settings', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  SELECT * INTO v_avant FROM public.points_controle_depart WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Point de controle introuvable' USING ERRCODE = 'P0002';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un point de controle');
  n := jsonb_populate_record(v_avant, p_donnees - 'types_vehicule');
  UPDATE public.points_controle_depart SET libelle = btrim(n.libelle), categorie = n.categorie, bloquant = n.bloquant, ordre = n.ordre,
         types_vehicule = CASE WHEN p_donnees ? 'types_vehicule' THEN v_types ELSE v_avant.types_vehicule END,
         preuve_levee_requise = coalesce(n.preuve_levee_requise, v_avant.preuve_levee_requise)
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('points_controle_depart', 'settings', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_point_controle_depart(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_point_controle_depart(uuid, jsonb, text) TO authenticated, service_role;

-- Reprise de 20261231100000 : preuve exigee si le point du defaut le demande.
CREATE OR REPLACE FUNCTION public.lever_defaut_vehicule(p_defaut uuid, p_motif text, p_piece uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.defauts_vehicule;
  v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF NOT public.defaut_vehicule_ecriture_permise() THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la maintenance ou la flotte requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.defauts_vehicule WHERE id = p_defaut FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Defaut introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.vehicule_permis(d.vehicle_id) THEN
    RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF d.statut <> 'ouvert' THEN
    RAISE EXCEPTION 'Defaut deja leve le %', to_char(d.leve_le, 'DD/MM/YYYY HH24:MI') USING ERRCODE = '22023';
  END IF;
  IF char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif de levee de 5 caracteres au moins requis' USING ERRCODE = '22023';
  END IF;
  IF p_piece IS NULL AND EXISTS (SELECT 1 FROM public.points_controle_depart p WHERE p.id = d.point_id AND p.preuve_levee_requise) THEN
    RAISE EXCEPTION 'Preuve requise pour lever ce defaut : deposer une piece sur le defaut' USING ERRCODE = '22023';
  END IF;
  IF p_piece IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.pieces_jointes pj
        WHERE pj.id = p_piece AND pj.objet_type = 'defaut_vehicule' AND pj.objet_id = p_defaut
          AND pj.statut = 'deposee' AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Preuve : piece deposee sur ce defaut et non annulee attendue' USING ERRCODE = '22023';
  END IF;
  UPDATE public.defauts_vehicule
     SET statut = 'leve', leve_le = now(), leve_par = auth.uid(), motif_levee = v_motif, piece_levee_id = p_piece
   WHERE id = p_defaut;
  INSERT INTO public.defauts_vehicule_journal (defaut_id, action, donnees, motif, auteur)
  VALUES (p_defaut, 'levee', jsonb_strip_nulls(jsonb_build_object('piece_id', p_piece)), v_motif, auth.uid());
  RETURN p_defaut;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.lever_defaut_vehicule(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.lever_defaut_vehicule(uuid, text, uuid) TO authenticated, service_role;

-- Compteur horaire d'une inspection (engins a l'heure) : piece a part, append-only
-- (controles_depart est append-only et sa signature d'ecriture reste inchangee).
CREATE TABLE IF NOT EXISTS public.controles_depart_compteurs (
  controle_id uuid PRIMARY KEY REFERENCES public.controles_depart(id),
  compteur_heures numeric NOT NULL CHECK (compteur_heures >= 0),
  saisi_par uuid REFERENCES auth.users(id),
  saisi_le timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE public.controles_depart_compteurs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.controles_depart_compteurs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.controles_depart_compteurs TO authenticated;
GRANT ALL ON public.controles_depart_compteurs TO service_role;
DROP POLICY IF EXISTS lecture ON public.controles_depart_compteurs;
CREATE POLICY lecture ON public.controles_depart_compteurs FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.controles_depart c WHERE c.id = controle_id));
DROP TRIGGER IF EXISTS garde_append_only ON public.controles_depart_compteurs;
CREATE TRIGGER garde_append_only BEFORE UPDATE OR DELETE ON public.controles_depart_compteurs
  FOR EACH ROW EXECUTE FUNCTION public.garde_append_only_hse();

-- Inspection pre-operationnelle (HSEC 2) saisie au bureau : meme regle que le controle avant
-- depart (controle_depart_creer), droit d'exploitation ou HSE, compteur horaire facultatif.
CREATE OR REPLACE FUNCTION public.enregistrer_inspection_preoperationnelle(
  p_vehicle uuid, p_points jsonb, p_driver uuid DEFAULT NULL, p_trip uuid DEFAULT NULL,
  p_date timestamptz DEFAULT now(), p_km numeric DEFAULT NULL, p_heures numeric DEFAULT NULL, p_note text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.has_module_write('hse') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation ou la HSE requis' USING ERRCODE = '42501';
  END IF;
  IF p_vehicle IS NULL OR NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle) THEN
    RAISE EXCEPTION 'Engin requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(p_vehicle) THEN RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501'; END IF;
  IF p_driver IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = p_driver) THEN
      RAISE EXCEPTION 'Chauffeur introuvable' USING ERRCODE = '22023';
    END IF;
    IF NOT public.site_permis((SELECT d.site_id FROM public.drivers d WHERE d.id = p_driver)) THEN
      RAISE EXCEPTION 'Chauffeur hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
  END IF;
  IF p_heures IS NOT NULL AND (p_heures < 0 OR p_heures = 'NaN'::numeric OR p_heures = 'Infinity'::numeric) THEN
    RAISE EXCEPTION 'Compteur horaire positif ou nul attendu' USING ERRCODE = '22023';
  END IF;
  v_id := public.controle_depart_creer(p_vehicle, p_points, p_driver, p_trip, p_date, p_km, p_note, auth.uid(), 'bureau', NULL);
  IF p_heures IS NOT NULL THEN
    INSERT INTO public.controles_depart_compteurs (controle_id, compteur_heures, saisi_par) VALUES (v_id, p_heures, auth.uid());
  END IF;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_inspection_preoperationnelle(uuid, jsonb, uuid, uuid, timestamptz, numeric, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_inspection_preoperationnelle(uuid, jsonb, uuid, uuid, timestamptz, numeric, numeric, text) TO authenticated, service_role;
