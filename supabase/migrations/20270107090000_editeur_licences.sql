/*
  # SIGTB ENTERPRISE — Lots 3-4 : Publisher Center (socle) et moteur de licences

  Programme SIGTB ENTERPRISE. Ce lot cree le socle commercial :

  1. Catalogue : `modules_catalogue` (codes reels de production), `formules_editeur`
     (DEMO, ESSENTIAL, PROFESSIONAL, ENTERPRISE, DEDICATED), `formule_modules`.
     Les compositions sont modifiables par l'editeur sans toucher au code.
  2. Commercial : `contrats_editeur` (contrat par organisation cliente),
     `licences` (perimetre modules, limites, validite, statut, periode de grace
     configurable par licence), `activations_licence`, `journal_licences`
     (append-only), `coffre_licences` (cle HMAC serveur, invisible de l'API),
     `comptes_editeur` (comptes de l'editeur, gouverne `est_editeur()`).
  3. Signature : chaque licence porte un payload jsonb signe HMAC-SHA256 avec la
     cle du coffre ; toute mutation re-signifie. Une ligne modifiee hors des
     fonctions officielles sort `signature_invalide` a la verification.
  4. Moteur : `verifier_licence(organisation, module)` rend l'un des etats
     `permis | grace | sans_licence | module_non_souscrit | suspendue | revoquee |
     expiree | signature_invalide` ; `licence_module_permis` rend vrai pour toute
     organisation SANS licence (comportement historique conserve) et pour l'etat
     `permis`/`grace` sinon. Niveau 1 du controle (licence) integre dans
     `has_module_view`, redefinie EN PLACE (meme OID : les politiques RLS
     existantes continuent de la pointer) avec le corps historique intact
     ET la porte licence.
  5. Gardes : les operations editeur exigent `est_editeur()` (comptes de
     `comptes_editeur`, a peupler par le proprietaire). Les fonctions de lecture
     client rendent l'etat de la licence de SA propre organisation.
  Aucune donnee existante n'est modifiee. KOGON n'a pas encore de licence :
  son acces reste donc exactement celui d'aujourd'hui (Lot 5 creera KOGON-001).
*/

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- ─── 1. Catalogue ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.modules_catalogue (
  code text PRIMARY KEY,
  libelle text NOT NULL,
  dependances text[] NOT NULL DEFAULT '{}',
  commercialisable boolean NOT NULL DEFAULT true,
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.formules_editeur (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text UNIQUE NOT NULL,
  libelle text NOT NULL,
  actif boolean NOT NULL DEFAULT true,
  note text,
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.formule_modules (
  formule uuid NOT NULL REFERENCES public.formules_editeur (id) ON DELETE CASCADE,
  module text NOT NULL REFERENCES public.modules_catalogue (code),
  PRIMARY KEY (formule, module)
);

INSERT INTO public.modules_catalogue (code, libelle) VALUES
  ('dashboard', 'Tableau de bord et Centre de pilotage'),
  ('planning', 'Planification et postes de travail'),
  ('trips', 'Dispatch, voyages et rotations, kilometrage, pesee CBG, fiches terrain'),
  ('vehicles', 'Vehicules et engins, documents du parc'),
  ('drivers', 'Chauffeurs et habilitations'),
  ('maintenance', 'Immobilisations, interventions, ordres de travail, preventif'),
  ('fuel', 'Carburant : livraisons, cuves, distribution, analyse'),
  ('stock', 'Stocks et moyens generaux'),
  ('purchases', 'Achats et fournisseurs'),
  ('contracts', 'Dossier contractuel, engagements, comites'),
  ('invoices', 'Facturation, recouvrement, rapprochements'),
  ('costs', 'Couts et budgets'),
  ('hr', 'Employes et presences'),
  ('reports', 'Rapports figes et analyses'),
  ('settings', 'Administration et referentiels'),
  ('gps_tracking', 'Suivi GPS, intelligence flotte, historique, georeperage'),
  ('geofencing', 'Zones et evenements geographiques'),
  ('client_portal', 'Portail client'),
  ('ai_analytics', 'Analyses augmentees (a venir)'),
  ('iot', 'Capteurs IoT (a venir, materiel requis)'),
  ('esg', 'Environnement (non repris a ce jour)'),
  ('editeur', 'Publisher Center (reserve editeur)')
ON CONFLICT (code) DO NOTHING;

UPDATE public.modules_catalogue SET commercialisable = false
 WHERE code IN ('iot', 'esg', 'ai_analytics', 'client_portal');

INSERT INTO public.formules_editeur (code, libelle, note) VALUES
  ('DEMO', 'Demonstration', 'Prenom du produit, donnees d''exemple, volume limite'),
  ('ESSENTIAL', 'Essentiel', 'La chaine de la recette : planning, dispatch, voyages, pesee'),
  ('PROFESSIONAL', 'Professionnel', 'Recette complete plus flotte, maintenance, carburant, stocks'),
  ('ENTERPRISE', 'Enterprise', 'Tout le catalogue commercial, multi-sites, GPS'),
  ('DEDICATED', 'Dedie', 'Enterprise sur infrastructure dediee')
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.formule_modules (formule, module)
SELECT f.id, m.code
  FROM public.formules_editeur f
  JOIN (VALUES
    ('DEMO', ARRAY['dashboard', 'trips', 'reports']),
    ('ESSENTIAL', ARRAY['dashboard', 'planning', 'trips', 'vehicles', 'drivers', 'reports', 'settings']),
    ('PROFESSIONAL', ARRAY['dashboard', 'planning', 'trips', 'vehicles', 'drivers', 'maintenance',
                           'fuel', 'stock', 'purchases', 'reports', 'settings']),
    ('ENTERPRISE', ARRAY['dashboard', 'planning', 'trips', 'vehicles', 'drivers', 'maintenance',
                         'fuel', 'stock', 'purchases', 'contracts', 'invoices', 'costs', 'hr',
                         'reports', 'settings', 'gps_tracking', 'geofencing']),
    ('DEDICATED', ARRAY['dashboard', 'planning', 'trips', 'vehicles', 'drivers', 'maintenance',
                        'fuel', 'stock', 'purchases', 'contracts', 'invoices', 'costs', 'hr',
                        'reports', 'settings', 'gps_tracking', 'geofencing'])
  ) comp(code_formule, modules) ON comp.code_formule = f.code
  JOIN unnest(comp.modules) AS m(code) ON true
ON CONFLICT DO NOTHING;

-- ─── 2. Commercial et licences ───────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.contrats_editeur (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organisation uuid NOT NULL UNIQUE REFERENCES public.organisations (id),
  numero text NOT NULL UNIQUE,
  formule uuid REFERENCES public.formules_editeur (id),
  debut date NOT NULL,
  fin date,
  montant numeric(14, 2),
  devise text NOT NULL DEFAULT 'GNF',
  statut text NOT NULL DEFAULT 'actif',
  notes text,
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.licences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text UNIQUE NOT NULL,
  organisation uuid NOT NULL REFERENCES public.organisations (id),
  contrat uuid REFERENCES public.contrats_editeur (id),
  formule uuid REFERENCES public.formules_editeur (id),
  modules text[] NOT NULL DEFAULT '{}',
  max_utilisateurs integer,
  max_vehicules integer,
  max_sites integer,
  max_installations integer,
  valide_du date NOT NULL DEFAULT current_date,
  valide_au date NOT NULL,
  grace_jours integer NOT NULL DEFAULT 7,
  statut text NOT NULL DEFAULT 'brouillon',
  payload jsonb,
  signature text,
  cle_version integer NOT NULL DEFAULT 1,
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  cree_par uuid REFERENCES auth.users (id)
);

CREATE TABLE IF NOT EXISTS public.activations_licence (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  licence uuid NOT NULL REFERENCES public.licences (id) ON DELETE CASCADE,
  installation text NOT NULL,
  empreinte text,
  active boolean NOT NULL DEFAULT true,
  active_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  derniere_verification timestamptz,
  UNIQUE (licence, installation)
);

CREATE TABLE IF NOT EXISTS public.journal_licences (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  licence uuid NOT NULL REFERENCES public.licences (id) ON DELETE CASCADE,
  evenement text NOT NULL,
  fait_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  fait_par uuid,
  details jsonb
);

CREATE TABLE IF NOT EXISTS public.coffre_licences (
  cle_version integer PRIMARY KEY,
  cle_hmac text NOT NULL,
  active boolean NOT NULL DEFAULT true,
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.comptes_editeur (
  profil uuid PRIMARY KEY REFERENCES public.profiles (id) ON DELETE CASCADE,
  fonction text,
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp()
);

INSERT INTO public.coffre_licences (cle_version, cle_hmac)
SELECT 1, encode(extensions.digest(gen_random_uuid()::text || clock_timestamp()::text, 'sha256'), 'hex')
 WHERE NOT EXISTS (SELECT 1 FROM public.coffre_licences WHERE cle_version = 1);

-- ─── 3. Identite editeur ─────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.est_editeur()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.comptes_editeur ce
      JOIN public.profiles pr ON pr.id = ce.profil
     WHERE pr.id = auth.uid() AND pr.status = 'active'
  );
$$;
REVOKE EXECUTE ON FUNCTION public.est_editeur() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.est_editeur() TO authenticated, service_role;

-- RLS : lecture editeur ou client sur sa propre ligne ; ecritures par fonctions.
ALTER TABLE public.modules_catalogue ENABLE ROW LEVEL SECURITY;
CREATE POLICY modules_catalogue_lecture ON public.modules_catalogue
  FOR SELECT TO authenticated USING (true);
ALTER TABLE public.formules_editeur ENABLE ROW LEVEL SECURITY;
CREATE POLICY formules_lecture ON public.formules_editeur
  FOR SELECT TO authenticated USING (true);
ALTER TABLE public.formule_modules ENABLE ROW LEVEL SECURITY;
CREATE POLICY formule_modules_lecture ON public.formule_modules
  FOR SELECT TO authenticated USING (true);

ALTER TABLE public.contrats_editeur ENABLE ROW LEVEL SECURITY;
CREATE POLICY contrats_lecture ON public.contrats_editeur
  FOR SELECT TO authenticated
  USING (public.est_editeur() OR organisation = public.organisation_utilisateur());

ALTER TABLE public.licences ENABLE ROW LEVEL SECURITY;
CREATE POLICY licences_lecture ON public.licences
  FOR SELECT TO authenticated
  USING (public.est_editeur() OR organisation = public.organisation_utilisateur());

ALTER TABLE public.activations_licence ENABLE ROW LEVEL SECURITY;
CREATE POLICY activations_lecture ON public.activations_licence
  FOR SELECT TO authenticated
  USING (public.est_editeur()
         OR EXISTS (SELECT 1 FROM public.licences l
                     WHERE l.id = activations_licence.licence
                       AND l.organisation = public.organisation_utilisateur()));

ALTER TABLE public.journal_licences ENABLE ROW LEVEL SECURITY;
CREATE POLICY journal_licences_lecture ON public.journal_licences
  FOR SELECT TO authenticated
  USING (public.est_editeur()
         OR EXISTS (SELECT 1 FROM public.licences l
                     WHERE l.id = journal_licences.licence
                       AND l.organisation = public.organisation_utilisateur()));

-- Le coffre : RLS active, politique qui n'accorde rien (invisible de l'API,
-- lisible seulement par le proprietaire et les fonctions SECURITY DEFINER).
ALTER TABLE public.coffre_licences ENABLE ROW LEVEL SECURITY;
CREATE POLICY coffre_ferme ON public.coffre_licences
  FOR SELECT TO authenticated USING (false);

ALTER TABLE public.comptes_editeur ENABLE ROW LEVEL SECURITY;
CREATE POLICY comptes_editeur_lecture ON public.comptes_editeur
  FOR SELECT TO authenticated
  USING (public.est_editeur() OR public.is_admin());

-- Garde append-only du journal des licences
CREATE OR REPLACE FUNCTION public.garde_journal_licences()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'journal_licences est append-only : modification refusee';
END;
$$;
CREATE TRIGGER journal_licences_append_only
  BEFORE UPDATE OR DELETE ON public.journal_licences
  FOR EACH ROW EXECUTE FUNCTION public.garde_journal_licences();
REVOKE EXECUTE ON FUNCTION public.garde_journal_licences() FROM PUBLIC, anon, authenticated;

-- ─── 4. Signature et moteur ──────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.payload_licence(l public.licences)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
           'code', l.code, 'organisation', l.organisation, 'contrat', l.contrat,
           'formule', l.formule, 'modules', l.modules,
           'max_utilisateurs', l.max_utilisateurs, 'max_vehicules', l.max_vehicules,
           'max_sites', l.max_sites, 'max_installations', l.max_installations,
           'valide_du', l.valide_du, 'valide_au', l.valide_au,
           'grace_jours', l.grace_jours, 'statut', l.statut)
    FROM (SELECT l) AS x;
$$;
REVOKE EXECUTE ON FUNCTION public.payload_licence(public.licences) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.signer_licence(p_licence uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cle text;
  v_payload jsonb;
BEGIN
  SELECT cle_hmac INTO v_cle FROM public.coffre_licences
   WHERE active ORDER BY cle_version DESC LIMIT 1;
  IF v_cle IS NULL THEN
    RAISE EXCEPTION 'coffre_licences : aucune cle active';
  END IF;
  SELECT public.payload_licence(l) INTO v_payload
    FROM public.licences l WHERE l.id = p_licence;
  UPDATE public.licences l
     SET payload = v_payload,
         signature = encode(extensions.hmac(v_payload::text, v_cle, 'sha256'), 'hex')
   WHERE l.id = p_licence;
END;
$$;

CREATE OR REPLACE FUNCTION public.verifier_licence(p_org uuid, p_module text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_licence public.licences%ROWTYPE;
  v_cle text;
  v_attendue text;
BEGIN
  SELECT * INTO v_licence
    FROM public.licences
   WHERE organisation = p_org
   ORDER BY (statut = 'active') DESC, cree_le DESC
   LIMIT 1;
  IF NOT FOUND THEN
    RETURN 'sans_licence';
  END IF;

  SELECT cle_hmac INTO v_cle FROM public.coffre_licences
   WHERE active ORDER BY cle_version DESC LIMIT 1;
  v_attendue := encode(extensions.hmac(public.payload_licence(v_licence)::text, v_cle, 'sha256'), 'hex');
  IF v_licence.signature IS DISTINCT FROM v_attendue THEN
    RETURN 'signature_invalide';
  END IF;

  IF v_licence.statut = 'revoquee' THEN RETURN 'revoquee'; END IF;
  IF v_licence.statut = 'suspendue' THEN RETURN 'suspendue'; END IF;

  IF current_date > v_licence.valide_au THEN
    IF current_date <= v_licence.valide_au + v_licence.grace_jours THEN
      IF v_licence.statut <> 'active' THEN RETURN v_licence.statut; END IF;
      RETURN 'grace';
    END IF;
    RETURN 'expiree';
  END IF;

  IF v_licence.statut <> 'active' THEN RETURN v_licence.statut; END IF;

  IF p_module IS NOT NULL
     AND NOT (p_module = ANY (v_licence.modules)
              OR EXISTS (SELECT 1 FROM public.formule_modules fm
                          WHERE fm.formule = v_licence.formule AND fm.module = p_module)) THEN
    RETURN 'module_non_souscrit';
  END IF;

  RETURN 'permis';
END;
$$;

CREATE OR REPLACE FUNCTION public.licence_module_permis(p_org uuid, p_module text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p_org IS NULL
     OR (SELECT statut_actuel = 'sans_licence'
           FROM (SELECT public.verifier_licence(p_org, p_module) AS statut_actuel) q)
     OR (SELECT statut_actuel IN ('permis', 'grace')
           FROM (SELECT public.verifier_licence(p_org, p_module) AS statut_actuel) q);
$$;

REVOKE EXECUTE ON FUNCTION public.verifier_licence(uuid, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.licence_module_permis(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verifier_licence(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.licence_module_permis(uuid, text) TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.signer_licence(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 5. Operations editeur ───────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.journaliser_licence(p_licence uuid, p_evenement text, p_details jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.journal_licences (licence, evenement, fait_par, details)
  VALUES (p_licence, p_evenement, auth.uid(), p_details);
END;
$$;

CREATE OR REPLACE FUNCTION public.creer_licence(
  p_organisation uuid, p_formule uuid, p_modules text[],
  p_max_utilisateurs integer, p_max_vehicules integer, p_max_sites integer,
  p_valide_du date, p_valide_au date, p_contrat uuid DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; v_code text;
BEGIN
  IF NOT public.est_editeur() THEN
    RAISE EXCEPTION 'creer_licence : reserve a l''editeur' USING ERRCODE = '42501';
  END IF;
  v_code := 'LIC-' || to_char(now(), 'YYYY') || '-' ||
            upper(substring(encode(extensions.digest(gen_random_uuid()::text, 'sha256'), 'hex') FROM 1 FOR 8));
  INSERT INTO public.licences (code, organisation, contrat, formule, modules,
                               max_utilisateurs, max_vehicules, max_sites,
                               valide_du, valide_au, statut, cree_par)
  VALUES (v_code, p_organisation, p_contrat, p_formule,
          coalesce(p_modules, ARRAY[]::text[]),
          p_max_utilisateurs, p_max_vehicules, p_max_sites,
          coalesce(p_valide_du, current_date), p_valide_au, 'brouillon', auth.uid())
  RETURNING id INTO v_id;
  UPDATE public.licences SET modules = coalesce(
      (SELECT ARRAY(SELECT DISTINCT unnest(modules)
                     UNION SELECT fm.module FROM public.formule_modules fm
                     WHERE fm.formule = licences.formule)),
      modules)
   WHERE id = v_id;
  PERFORM public.signer_licence(v_id);
  PERFORM public.journaliser_licence(v_id, 'CREATION', jsonb_build_object('code', v_code));
  RETURN v_code;
END;
$$;

CREATE OR REPLACE FUNCTION public.mutation_licence(p_code text, p_evenement text, p_statut text, p_details jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT public.est_editeur() THEN
    RAISE EXCEPTION 'operation reservee a l''editeur' USING ERRCODE = '42501';
  END IF;
  UPDATE public.licences SET statut = coalesce(p_statut, statut)
   WHERE code = p_code RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'licence inconnue : %', p_code USING ERRCODE = '23503';
  END IF;
  PERFORM public.signer_licence(v_id);
  PERFORM public.journaliser_licence(v_id, p_evenement, p_details);
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.activer_licence(p_code text, p_installation text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  v_id := public.mutation_licence(p_code, 'ACTIVATION', 'active', jsonb_build_object('installation', p_installation));
  IF p_installation IS NOT NULL THEN
    INSERT INTO public.activations_licence (licence, installation, active)
    VALUES (v_id, p_installation, true)
    ON CONFLICT (licence, installation) DO UPDATE SET active = true, active_le = clock_timestamp();
  END IF;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.suspendre_licence(p_code text, p_motif text)
RETURNS uuid
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.mutation_licence(p_code, 'SUSPENSION', 'suspendue', jsonb_build_object('motif', p_motif));
$$;

CREATE OR REPLACE FUNCTION public.reactiver_licence(p_code text, p_motif text)
RETURNS uuid
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.mutation_licence(p_code, 'REACTIVATION', 'active', jsonb_build_object('motif', p_motif));
$$;

CREATE OR REPLACE FUNCTION public.revoquer_licence(p_code text, p_motif text)
RETURNS uuid
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.mutation_licence(p_code, 'REVOCATION', 'revoquee', jsonb_build_object('motif', p_motif));
$$;

CREATE OR REPLACE FUNCTION public.renouveler_licence(p_code text, p_valide_au date, p_motif text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT public.est_editeur() THEN
    RAISE EXCEPTION 'operation reservee a l''editeur' USING ERRCODE = '42501';
  END IF;
  UPDATE public.licences SET valide_au = p_valide_au, statut = 'active'
   WHERE code = p_code RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'licence inconnue : %', p_code USING ERRCODE = '23503';
  END IF;
  PERFORM public.signer_licence(v_id);
  PERFORM public.journaliser_licence(v_id, 'RENOUVELLEMENT', jsonb_build_object('valide_au', p_valide_au, 'motif', p_motif));
  RETURN v_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.journaliser_licence(uuid, text, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.creer_licence(uuid, uuid, text[], integer, integer, integer, date, date, uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.mutation_licence(text, text, text, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.activer_licence(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.suspendre_licence(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.reactiver_licence(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.revoquer_licence(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.renouveler_licence(text, date, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.creer_licence(uuid, uuid, text[], integer, integer, integer, date, date, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.activer_licence(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.suspendre_licence(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reactiver_licence(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoquer_licence(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.renouveler_licence(text, date, text) TO authenticated;

-- ─── 6. Porte licence dans has_module_view (meme OID, corps historique intact) ──
CREATE OR REPLACE FUNCTION public.has_module_view(p_module text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT (
    (EXISTS (SELECT 1 FROM public.profiles pr
              WHERE pr.id = auth.uid() AND pr.status = 'active')
     AND COALESCE(
       (SELECT d.niveau IN ('lecture', 'ecriture')
          FROM public.droits_utilisateur d
         WHERE d.utilisateur = auth.uid() AND d.module = p_module),
       EXISTS (
         SELECT 1
         FROM public.profiles pr
         JOIN public.role_permissions rp ON rp.role::text = pr.role::text
         WHERE pr.id = auth.uid()
           AND pr.status = 'active'
           AND rp.module = p_module
           AND rp.can_view)
     ))
    OR (EXISTS (SELECT 1 FROM public.delegations_droits g
                 WHERE g.delegue = auth.uid() AND g.module = p_module AND g.revoquee_le IS NULL
                   AND g.debut <= now() AND now() < g.fin)
        AND public.delegation_en_vigueur(auth.uid(), p_module, NULL))
    )
    -- Niveau 1 (licence) : une organisation SANS licence garde le comportement
    -- historique ; une organisation licenciee doit couvrir le module. La porte
    -- couvre l'ENSEMBLE (parentheses) : droits, matrice de role et delegations.
    AND (auth.uid() IS NULL
         OR public.licence_module_permis(public.organisation_utilisateur(), p_module));
$$;
