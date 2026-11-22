/*
  D-141 (2026-11-22, demandes du proprietaire) : cachets electroniques
  internes par service et parametrage des pneus avec valeurs par defaut.
  Migration additive et idempotente : aucune migration existante modifiee ;
  aucune ligne existante modifiee hors contraintes elargies.

  A. Cachets (D-137 conserve) :
     - documents_cachets : image_svg (generee par cachet_svg pour les
       cachets electroniques internes), couleur, note ;
     - documents_cachets_journal : journal append-only de toute creation ou
       modification d'un cachet (declencheur), lu par l'administrateur ;
     - modifier_cachet (responsable, types, validite, motif) ; retirer_cachet
       inchange (journalise par le declencheur) ;
     - cachets_apposes_document : empreinte des cachets apposes sur un
       document lisible (mention d'apposition : date et reference) ;
     - cinq cachets electroniques internes, un par service, responsable
       retrouve par adresse au moment de la migration (sinon INACTIF, note).
       Direction generale : seulement les modeles dont une etape demande un
       cachet electronique (liste vide s'il n'y en a aucun). Un cachet
       electronique ne leve jamais l'exigence d'un cachet physique.
  B. Pneus (D-091 etendu) :
     - a_verifier sur configurations, seuils et criteres ; confirmation
       journalisee (confirmer_parametre_pneu) ;
     - seuil generique explicite (pneus_seuils.generique) ;
     - reglages pneus ecrits par definir_reglage_pneu (administrateur ou
       approbateur maintenance global), journalises ;
     - troisieme blocage pneu_blocage_proposition_immobilisation_actif :
       proposition d'immobilisation aussi sous le seuil de remplacement ou
       sur recommandation « immobiliser » ;
     - valeurs par defaut a verifier, inserees seulement si rien n'existe.
*/

-- =====================================================================
-- A. Cachets electroniques internes
-- =====================================================================

ALTER TABLE public.documents_cachets ADD COLUMN IF NOT EXISTS image_svg text;
ALTER TABLE public.documents_cachets ADD COLUMN IF NOT EXISTS couleur text;
ALTER TABLE public.documents_cachets ADD COLUMN IF NOT EXISTS note text;
ALTER TABLE public.documents_cachets DROP CONSTRAINT IF EXISTS documents_cachets_couleur_check;
ALTER TABLE public.documents_cachets ADD CONSTRAINT documents_cachets_couleur_check
  CHECK (couleur IS NULL OR couleur ~ '^#[0-9a-fA-F]{6}$');

CREATE TABLE IF NOT EXISTS public.documents_cachets_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cachet_id uuid NOT NULL,
  action text NOT NULL CHECK (action IN ('creation', 'modification', 'retrait')),
  avant jsonb,
  apres jsonb,
  motif text,
  auteur uuid,
  le timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS ix_documents_cachets_journal_cachet ON public.documents_cachets_journal (cachet_id, le);
DROP TRIGGER IF EXISTS documents_cachets_journal_immuable ON public.documents_cachets_journal;
CREATE TRIGGER documents_cachets_journal_immuable BEFORE UPDATE OR DELETE ON public.documents_cachets_journal
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();
ALTER TABLE public.documents_cachets_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.documents_cachets_journal FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.documents_cachets_journal TO authenticated;
GRANT ALL ON public.documents_cachets_journal TO service_role;
DROP POLICY IF EXISTS documents_cachets_journal_lecture ON public.documents_cachets_journal;
CREATE POLICY documents_cachets_journal_lecture ON public.documents_cachets_journal FOR SELECT TO authenticated
  USING (public.is_admin());

-- Echappement XML d'un texte insere dans le SVG.
CREATE OR REPLACE FUNCTION public.cachet_xml(p text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT replace(replace(replace(replace(replace(coalesce(p, ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&apos;');
$$;
REVOKE EXECUTE ON FUNCTION public.cachet_xml(text) FROM PUBLIC, anon, authenticated;

-- Cachet rond, sobre : couronne (raison sociale en haut, « CACHET
-- ELECTRONIQUE INTERNE » en bas), centre (service, « Cachet electronique
-- interne », « SIGTB », mention d'apposition facultative). Aucune mention
-- juridique, aucune imitation d'un cachet d'une autre organisation.
CREATE OR REPLACE FUNCTION public.cachet_svg(p_organisation text, p_service text, p_couleur text, p_mention text DEFAULT NULL)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
DECLARE
  c text := CASE WHEN p_couleur ~ '^#[0-9a-fA-F]{6}$' THEN p_couleur ELSE '#1f2937' END;
  v_org text := upper(coalesce(nullif(btrim(p_organisation), ''), 'KOGON MINING SARL'));
  v_srv text := upper(coalesce(nullif(btrim(p_service), ''), 'SERVICE'));
  t_srv integer := greatest(8, least(15, 190 / greatest(length(v_srv), 1)));
  t_org integer := greatest(9, least(14, 330 / greatest(length(v_org), 1)));
  v_mention text := nullif(btrim(coalesce(p_mention, '')), '');
BEGIN
  RETURN '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200" width="200" height="200" role="img" aria-label="Cachet electronique interne">'
    || '<defs><path id="haut" d="M 24,100 a 76,76 0 1,1 152,0"/><path id="bas" d="M 16,100 a 84,84 0 0,0 168,0"/></defs>'
    || '<g fill="none" stroke="' || c || '"><circle cx="100" cy="100" r="95" stroke-width="4"/><circle cx="100" cy="100" r="64" stroke-width="2"/></g>'
    || '<g fill="' || c || '" font-family="Arial, Helvetica, sans-serif" text-anchor="middle">'
    || '<text font-size="' || t_org || '" font-weight="700" letter-spacing="1"><textPath href="#haut" startOffset="50%">'
    || public.cachet_xml(v_org) || '</textPath></text>'
    || '<text font-size="9" font-weight="700" letter-spacing="1"><textPath href="#bas" startOffset="50%">CACHET ELECTRONIQUE INTERNE</textPath></text>'
    || '<text x="100" y="' || CASE WHEN v_mention IS NULL THEN '98' ELSE '90' END || '" font-size="' || t_srv || '" font-weight="700">'
    || public.cachet_xml(v_srv) || '</text>'
    || '<text x="100" y="' || CASE WHEN v_mention IS NULL THEN '116' ELSE '106' END || '" font-size="8">Cachet electronique interne</text>'
    || '<text x="100" y="' || CASE WHEN v_mention IS NULL THEN '128' ELSE '117' END || '" font-size="8" font-weight="700">SIGTB</text>'
    || CASE WHEN v_mention IS NULL THEN ''
         ELSE '<text x="100" y="134" font-size="6.5">' || public.cachet_xml(left(v_mention, 40)) || '</text>' END
    || '</g></svg>';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cachet_svg(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cachet_svg(text, text, text, text) TO authenticated, service_role;

-- Image recalculee a chaque ecriture d'un cachet electronique interne.
CREATE OR REPLACE FUNCTION public.documents_cachets_image()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF NEW.type_cachet = 'electronique_interne' THEN
    NEW.image_svg := public.cachet_svg(NEW.organisation, NEW.service, NEW.couleur);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.documents_cachets_image() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS documents_cachets_image ON public.documents_cachets;
CREATE TRIGGER documents_cachets_image BEFORE INSERT OR UPDATE ON public.documents_cachets
  FOR EACH ROW EXECUTE FUNCTION public.documents_cachets_image();

-- Journal de toute creation ou modification (motif : celui du retrait,
-- sinon celui pose par la fonction appelante dans sigtb.motif_cachet).
CREATE OR REPLACE FUNCTION public.documents_cachets_journaliser()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_action text; v_motif text := nullif(current_setting('sigtb.motif_cachet', true), '');
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_action := 'creation';
  ELSIF OLD.actif AND NOT NEW.actif AND NEW.retire_le IS NOT NULL THEN
    v_action := 'retrait'; v_motif := coalesce(NEW.motif_retrait, v_motif);
  ELSE
    v_action := 'modification';
  END IF;
  INSERT INTO public.documents_cachets_journal (cachet_id, action, avant, apres, motif, auteur)
  VALUES (NEW.id, v_action,
    CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) - 'image_svg' END, to_jsonb(NEW) - 'image_svg', v_motif, auth.uid());
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.documents_cachets_journaliser() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS documents_cachets_journal ON public.documents_cachets;
CREATE TRIGGER documents_cachets_journal AFTER INSERT OR UPDATE ON public.documents_cachets
  FOR EACH ROW EXECUTE FUNCTION public.documents_cachets_journaliser();

-- Modification par l'administrateur : responsable, types, validite, couleur.
-- Un cachet retire ne revit pas (en enregistrer un nouveau). Un cachet cree
-- sans responsable (inactif, jamais retire) devient actif quand on lui en
-- designe un. Liste de types vide admise : cachet sans usage possible.
CREATE OR REPLACE FUNCTION public.modifier_cachet(
  p_cachet uuid, p_responsable uuid, p_types text[], p_valide_du date, p_valide_au date, p_motif text,
  p_couleur text DEFAULT NULL
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  c public.documents_cachets;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_inconnu text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Registre des cachets reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL THEN RAISE EXCEPTION 'Motif de la modification obligatoire' USING ERRCODE = '22023'; END IF;
  SELECT * INTO c FROM public.documents_cachets WHERE id = p_cachet FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cachet introuvable' USING ERRCODE = '22023'; END IF;
  IF c.retire_le IS NOT NULL THEN
    RAISE EXCEPTION 'Cachet retire : enregistrer un nouveau cachet' USING ERRCODE = '22023';
  END IF;
  IF p_responsable IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = p_responsable AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Responsable habilite actif obligatoire' USING ERRCODE = '22023';
  END IF;
  SELECT string_agg(x, ', ') INTO v_inconnu FROM unnest(coalesce(p_types, '{}'::text[])) x
   WHERE NOT EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = x);
  IF v_inconnu IS NOT NULL THEN
    RAISE EXCEPTION 'Modele(s) documentaire(s) inconnu(s) : %', v_inconnu USING ERRCODE = '22023';
  END IF;
  IF p_valide_du IS NULL THEN RAISE EXCEPTION 'Date de debut de validite obligatoire' USING ERRCODE = '22023'; END IF;
  IF p_valide_au IS NOT NULL AND p_valide_au < p_valide_du THEN
    RAISE EXCEPTION 'Periode de validite inversee' USING ERRCODE = '22023';
  END IF;
  IF p_couleur IS NOT NULL AND p_couleur !~ '^#[0-9a-fA-F]{6}$' THEN
    RAISE EXCEPTION 'Couleur attendue au format #RRGGBB' USING ERRCODE = '22023';
  END IF;
  PERFORM set_config('sigtb.motif_cachet', v_motif, true);
  UPDATE public.documents_cachets
     SET responsable = p_responsable,
         types_documents = (SELECT coalesce(array_agg(DISTINCT x ORDER BY x), '{}'::text[]) FROM unnest(coalesce(p_types, '{}'::text[])) x),
         valide_du = p_valide_du, valide_au = p_valide_au,
         couleur = coalesce(p_couleur, couleur),
         actif = true,
         note = CASE WHEN c.responsable IS NULL THEN NULL ELSE note END
   WHERE id = p_cachet;
  PERFORM set_config('sigtb.motif_cachet', '', true);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.modifier_cachet(uuid, uuid, text[], date, date, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.modifier_cachet(uuid, uuid, text[], date, date, text, text) TO authenticated;

-- Empreinte des cachets apposes sur un document que le lecteur peut lire.
-- L'image nue du cachet reste lisible par le responsable, son delegataire et
-- l'administrateur seulement (RLS de documents_cachets) ; l'empreinte
-- apposee porte la date et la reference du document.
CREATE OR REPLACE FUNCTION public.cachets_apposes_document(p_document uuid)
RETURNS TABLE (ordre integer, cachet_id uuid, libelle text, service text, type_cachet text, le timestamptz, image_svg text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT u.ordre, c.id, c.libelle, c.service, coalesce(u.type_cachet, c.type_cachet), u.le,
         CASE WHEN coalesce(u.type_cachet, c.type_cachet) = 'electronique_interne'
              THEN public.cachet_svg(c.organisation, c.service, c.couleur,
                     'Appose le ' || to_char(u.le AT TIME ZONE 'UTC', 'DD/MM/YYYY') || ' - ' || coalesce(d.document_number, ''))
         END
    FROM public.documents_cachets_utilisation u
    JOIN public.documents_cachets c ON c.id = u.cachet_id
    JOIN public.documents d ON d.id = u.document_id
   WHERE u.document_id = p_document AND public.document_permis(p_document)
   ORDER BY u.ordre NULLS LAST, u.le;
$$;
REVOKE EXECUTE ON FUNCTION public.cachets_apposes_document(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cachets_apposes_document(uuid) TO authenticated;

-- Cinq cachets electroniques internes (un par service). Responsable
-- retrouve par adresse ; absent : cachet INACTIF, sans responsable, note.
DO $$
DECLARE
  r record; v_resp uuid; v_role text; v_types text[]; v_note text;
  v_org text := coalesce((SELECT nullif(btrim(s.raison_sociale), '') FROM public.societe s ORDER BY s.modifie_le DESC NULLS LAST LIMIT 1),
                         'KOGON MINING SARL');
BEGIN
  PERFORM set_config('sigtb.motif_cachet', 'creation initiale D-141', true);
  FOR r IN SELECT * FROM (VALUES
      (1, 'Direction generale', 'dg@sigtb.infranetgn.com', 'director', '#1e3a8a', NULL::text[]),
      (2, 'Exploitation', 'chef.exploitation@sigtb.infranetgn.com', 'operations_manager', '#9a3412', ARRAY['trips', 'planning', 'reports']),
      (3, 'Parc', 'chef.parc@sigtb.infranetgn.com', 'fleet_manager', '#166534', ARRAY['vehicles']),
      (4, 'Maintenance', 'chef.maintenance@sigtb.infranetgn.com', 'maintenance_chief', '#6b21a8', ARRAY['maintenance']),
      (5, 'Logistique', 'logisticien@sigtb.infranetgn.com', 'logistician', '#0f766e', ARRAY['fuel', 'stock', 'purchases'])
    ) AS x(rang, service, adresse, role_attendu, couleur, modules) ORDER BY rang
  LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM public.documents_cachets c
                           WHERE c.type_cachet = 'electronique_interne' AND lower(c.service) = lower(r.service));
    v_resp := NULL; v_role := NULL; v_note := NULL;
    SELECT p.id, p.role::text INTO v_resp, v_role
      FROM auth.users u JOIN public.profiles p ON p.id = u.id
     WHERE lower(u.email) = lower(r.adresse) AND p.status = 'active'
     LIMIT 1;
    IF r.modules IS NULL THEN
      -- Direction generale : seulement les modeles dont une etape demande un
      -- cachet electronique interne (les officiels gardent le cachet physique).
      SELECT coalesce(array_agg(DISTINCT m.code ORDER BY m.code), '{}'::text[]) INTO v_types
        FROM public.v_documents_modeles_courants m
       WHERE EXISTS (SELECT 1 FROM public.documents_circuits ci
                      WHERE ci.modele_code = m.code AND ci.modele_version = m.version
                        AND ci.actif AND ci.cachet = 'electronique_interne');
    ELSE
      SELECT coalesce(array_agg(DISTINCT m.code ORDER BY m.code), '{}'::text[]) INTO v_types
        FROM public.v_documents_modeles_courants m WHERE m.module = ANY (r.modules);
    END IF;
    IF v_resp IS NULL THEN
      v_note := 'Compte ' || r.adresse || ' introuvable ou inactif lors de la migration D-141 : cachet inactif, '
             || 'designer le responsable dans Parametres pour l''activer.';
    ELSIF v_role IS DISTINCT FROM r.role_attendu THEN
      v_note := 'Responsable de role ' || v_role || ' (attendu : ' || r.role_attendu || ') : a verifier.';
    END IF;
    IF cardinality(v_types) = 0 THEN
      v_note := concat_ws(' ', v_note, 'Aucun modele autorise : aucune etape de circuit ne demande ce cachet ; sans usage possible tant que la liste est vide.');
    END IF;
    INSERT INTO public.documents_cachets (libelle, organisation, service, responsable, types_documents, valide_du, valide_au,
                                          actif, type_cachet, couleur, note)
    VALUES ('Cachet electronique interne - ' || r.service, v_org, r.service, v_resp, v_types, current_date, NULL,
            v_resp IS NOT NULL, 'electronique_interne', r.couleur, v_note);
  END LOOP;
  PERFORM set_config('sigtb.motif_cachet', '', true);
END $$;

-- =====================================================================
-- B. Parametrage des pneus
-- =====================================================================

ALTER TABLE public.pneus_configurations ADD COLUMN IF NOT EXISTS a_verifier boolean NOT NULL DEFAULT false;
ALTER TABLE public.pneus_seuils ADD COLUMN IF NOT EXISTS a_verifier boolean NOT NULL DEFAULT false;
ALTER TABLE public.pneus_criteres_rechapage ADD COLUMN IF NOT EXISTS a_verifier boolean NOT NULL DEFAULT false;
ALTER TABLE public.pneus_seuils ADD COLUMN IF NOT EXISTS generique boolean NOT NULL DEFAULT false;

-- Portee : au moins un critere, ou portee generique explicite (D-141 : leve
-- l'interdiction des seuils universels de D-091 pour les valeurs par defaut
-- demandees par le proprietaire ; une saisie sans portee ni drapeau reste
-- refusee).
DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pneus_seuils'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) ~ 'num_nonnulls' AND pg_get_constraintdef(oid) !~ 'generique' LOOP
    EXECUTE format('ALTER TABLE public.pneus_seuils DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pneus_seuils DROP CONSTRAINT IF EXISTS pneus_seuils_portee_check;
ALTER TABLE public.pneus_seuils ADD CONSTRAINT pneus_seuils_portee_check CHECK (
  (generique AND num_nonnulls(dimension, marque, modele, application) = 0)
  OR (NOT generique AND num_nonnulls(dimension, marque, modele, application) >= 1));

-- Journal du parametrage : objet « reglage » (objet_id = settings.id).
DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pneus_parametres_journal'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) ~ 'objet' AND pg_get_constraintdef(oid) !~ 'reglage' LOOP
    EXECUTE format('ALTER TABLE public.pneus_parametres_journal DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pneus_parametres_journal DROP CONSTRAINT IF EXISTS pneus_parametres_journal_objet_d141;
ALTER TABLE public.pneus_parametres_journal ADD CONSTRAINT pneus_parametres_journal_objet_d141
  CHECK (objet IN ('configuration', 'seuil', 'critere', 'reglage'));

-- Une modification par les ecrans vaut verification : la mention tombe.
CREATE OR REPLACE FUNCTION public.pneus_parametre_verifie()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF OLD.a_verifier AND NEW.a_verifier THEN NEW.a_verifier := false; END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.pneus_parametre_verifie() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS pneus_parametre_verifie ON public.pneus_configurations;
CREATE TRIGGER pneus_parametre_verifie BEFORE UPDATE ON public.pneus_configurations
  FOR EACH ROW EXECUTE FUNCTION public.pneus_parametre_verifie();
DROP TRIGGER IF EXISTS pneus_parametre_verifie ON public.pneus_criteres_rechapage;
CREATE TRIGGER pneus_parametre_verifie BEFORE UPDATE ON public.pneus_criteres_rechapage
  FOR EACH ROW EXECUTE FUNCTION public.pneus_parametre_verifie();

-- Reprise de 20261121230000 : troisieme cle de blocage.
CREATE OR REPLACE FUNCTION public.reglage_pneu_actif(p_cle text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce((SELECT (s.value ->> 'value') = 'true' FROM public.settings s
                    WHERE s.key = p_cle AND p_cle IN ('pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif',
                                                      'pneu_configuration_exigee', 'pneu_blocage_proposition_immobilisation_actif')), false);
$$;
REVOKE EXECUTE ON FUNCTION public.reglage_pneu_actif(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reglage_pneu_actif(text) TO authenticated, service_role;

-- Reprise de 20261121230000 : portee generique explicite (« generique »: true).
CREATE OR REPLACE FUNCTION public.definir_seuils_pneus(p_valeurs jsonb, p_motif text, p_remplace uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; v_avant jsonb; v jsonb := coalesce(p_valeurs, '{}'::jsonb);
        v_gen boolean := coalesce((v ->> 'generique')::boolean, false);
BEGIN
  IF NOT public.pneus_parametrage_permis() THEN
    RAISE EXCEPTION 'Parametrage des pneus reserve a l''administrateur ou a un approbateur de la maintenance a perimetre global'
      USING ERRCODE = '42501';
  END IF;
  PERFORM public.texte_requis(p_motif, 'Motif');
  IF v_gen AND num_nonnulls(public.normaliser_dimension_pneu(v ->> 'dimension'), public.normaliser_texte_pneu(v ->> 'marque'),
                            public.normaliser_texte_pneu(v ->> 'modele'), public.normaliser_texte_pneu(v ->> 'application')) > 0 THEN
    RAISE EXCEPTION 'Portee generique : sans dimension, marque, modele ni application' USING ERRCODE = '22023';
  END IF;
  IF p_remplace IS NOT NULL THEN
    SELECT to_jsonb(s) INTO v_avant FROM public.pneus_seuils s WHERE s.id = p_remplace AND s.actif FOR UPDATE;
    IF v_avant IS NULL THEN RAISE EXCEPTION 'Seuils a remplacer introuvables ou inactifs' USING ERRCODE = '22023'; END IF;
    UPDATE public.pneus_seuils SET actif = false WHERE id = p_remplace;
  END IF;
  INSERT INTO public.pneus_seuils (dimension, marque, modele, application, profondeur_min_mm, ecart_usure_max_mm,
    degradation_max_mm_1000km, pression_min_bar, pression_max_bar, inspection_max_jours, duree_max_jours,
    intervention_max_jours, garantie_preavis_jours, cout_km_max, mesures_min_projection, rechapages_max, motif, cree_par, generique)
  VALUES (public.normaliser_dimension_pneu(v ->> 'dimension'), public.normaliser_texte_pneu(v ->> 'marque'),
    public.normaliser_texte_pneu(v ->> 'modele'), public.normaliser_texte_pneu(v ->> 'application'),
    public.pneu_nombre(v ->> 'profondeur_min_mm', 'Profondeur minimale'), public.pneu_nombre(v ->> 'ecart_usure_max_mm', 'Ecart d''usure'),
    public.pneu_nombre(v ->> 'degradation_max_mm_1000km', 'Degradation'), public.pneu_nombre(v ->> 'pression_min_bar', 'Pression minimale'),
    public.pneu_nombre(v ->> 'pression_max_bar', 'Pression maximale'), public.pneu_nombre(v ->> 'inspection_max_jours', 'Inspection')::integer,
    public.pneu_nombre(v ->> 'duree_max_jours', 'Duree')::integer, public.pneu_nombre(v ->> 'intervention_max_jours', 'Intervention')::integer,
    public.pneu_nombre(v ->> 'garantie_preavis_jours', 'Preavis de garantie')::integer, public.pneu_nombre(v ->> 'cout_km_max', 'Cout au km'),
    public.pneu_nombre(v ->> 'mesures_min_projection', 'Mesures minimales')::integer, public.pneu_nombre(v ->> 'rechapages_max', 'Rechapages')::integer,
    btrim(p_motif), auth.uid(), v_gen)
  RETURNING id INTO v_id;
  IF NOT EXISTS (SELECT 1 FROM public.pneus_seuils s WHERE s.id = v_id
                  AND num_nonnulls(s.profondeur_min_mm, s.ecart_usure_max_mm, s.degradation_max_mm_1000km, s.pression_min_bar,
                                   s.pression_max_bar, s.inspection_max_jours, s.duree_max_jours, s.intervention_max_jours,
                                   s.garantie_preavis_jours, s.cout_km_max, s.mesures_min_projection, s.rechapages_max) > 0) THEN
    RAISE EXCEPTION 'Au moins un seuil requis' USING ERRCODE = '22023';
  END IF;
  PERFORM public.journaliser_parametre_pneu('seuil', v_id, CASE WHEN p_remplace IS NULL THEN 'creation' ELSE 'remplacement' END,
                                            v_avant, (SELECT to_jsonb(s) FROM public.pneus_seuils s WHERE s.id = v_id), p_motif);
  RETURN v_id;
END;
$$;

-- Reglages pneus : liste fermee, ecrits par le parametrage pneus (pas
-- seulement l'administrateur), journalises. Format controle aussi par
-- valider_reglage.
CREATE OR REPLACE FUNCTION public.definir_reglage_pneu(p_cle text, p_valeur text, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_avant jsonb; v_id uuid; v_val text := btrim(coalesce(p_valeur, ''));
BEGIN
  IF NOT public.pneus_parametrage_permis() THEN
    RAISE EXCEPTION 'Parametrage des pneus reserve a l''administrateur ou a un approbateur de la maintenance a perimetre global'
      USING ERRCODE = '42501';
  END IF;
  PERFORM public.texte_requis(p_motif, 'Motif');
  IF p_cle IN ('pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif', 'pneu_configuration_exigee',
               'pneu_blocage_proposition_immobilisation_actif') THEN
    IF v_val NOT IN ('true', 'false') THEN RAISE EXCEPTION 'Reglage % : true ou false attendu', p_cle USING ERRCODE = '22023'; END IF;
  ELSIF p_cle IN ('pneu_profondeur_min_mm', 'pneu_inspection_max_jours', 'pneu_reforme_precoce_km') THEN
    IF v_val !~ '^\d+(\.\d+)?$' THEN RAISE EXCEPTION 'Reglage % : nombre positif attendu', p_cle USING ERRCODE = '22023'; END IF;
  ELSE
    RAISE EXCEPTION 'Reglage % hors du parametrage des pneus', p_cle USING ERRCODE = '22023';
  END IF;
  SELECT to_jsonb(s) INTO v_avant FROM public.settings s WHERE s.key = p_cle FOR UPDATE;
  INSERT INTO public.settings (key, value, category, description, updated_by)
  VALUES (p_cle, jsonb_build_object('value', v_val), 'pneus', 'Parametrage des pneus (D-091, D-141)', auth.uid())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by
  RETURNING id INTO v_id;
  PERFORM public.journaliser_parametre_pneu('reglage', v_id, CASE WHEN v_avant IS NULL THEN 'creation' ELSE 'modification' END,
                                            v_avant, (SELECT to_jsonb(s) FROM public.settings s WHERE s.id = v_id), p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_reglage_pneu(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_reglage_pneu(text, text, text) TO authenticated;

-- Confirmation d'une valeur par defaut : retire la mention « a verifier »,
-- journalisee. La valeur n'est pas modifiee.
CREATE OR REPLACE FUNCTION public.confirmer_parametre_pneu(p_objet text, p_id uuid, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_avant jsonb; v_apres jsonb;
BEGIN
  IF NOT public.pneus_parametrage_permis() THEN
    RAISE EXCEPTION 'Parametrage des pneus reserve a l''administrateur ou a un approbateur de la maintenance a perimetre global'
      USING ERRCODE = '42501';
  END IF;
  PERFORM public.texte_requis(p_motif, 'Motif');
  IF p_objet = 'configuration' THEN
    SELECT to_jsonb(x) INTO v_avant FROM public.pneus_configurations x WHERE x.id = p_id AND x.a_verifier FOR UPDATE;
    UPDATE public.pneus_configurations SET a_verifier = false WHERE id = p_id AND a_verifier;
    SELECT to_jsonb(x) INTO v_apres FROM public.pneus_configurations x WHERE x.id = p_id;
  ELSIF p_objet = 'seuil' THEN
    SELECT to_jsonb(x) INTO v_avant FROM public.pneus_seuils x WHERE x.id = p_id AND x.a_verifier AND x.actif FOR UPDATE;
    UPDATE public.pneus_seuils SET a_verifier = false WHERE id = p_id AND a_verifier AND actif;
    SELECT to_jsonb(x) INTO v_apres FROM public.pneus_seuils x WHERE x.id = p_id;
  ELSIF p_objet = 'critere' THEN
    SELECT to_jsonb(x) INTO v_avant FROM public.pneus_criteres_rechapage x WHERE x.id = p_id AND x.a_verifier FOR UPDATE;
    UPDATE public.pneus_criteres_rechapage SET a_verifier = false WHERE id = p_id AND a_verifier;
    SELECT to_jsonb(x) INTO v_apres FROM public.pneus_criteres_rechapage x WHERE x.id = p_id;
  ELSIF p_objet = 'reglage' THEN
    SELECT to_jsonb(x) INTO v_avant FROM public.settings x
     WHERE x.id = p_id AND x.key LIKE 'pneu\_%' AND coalesce((x.value ->> 'a_verifier')::boolean, false) FOR UPDATE;
    IF v_avant IS NOT NULL THEN
      UPDATE public.settings SET value = value - 'a_verifier', updated_by = auth.uid() WHERE id = p_id;
    END IF;
    SELECT to_jsonb(x) INTO v_apres FROM public.settings x WHERE x.id = p_id;
  ELSE
    RAISE EXCEPTION 'Objet : configuration, seuil, critere ou reglage' USING ERRCODE = '22023';
  END IF;
  IF v_avant IS NULL THEN
    RAISE EXCEPTION 'Aucune valeur par defaut a verifier pour cet objet' USING ERRCODE = '22023';
  END IF;
  PERFORM public.journaliser_parametre_pneu(p_objet, p_id, 'confirmation', v_avant, v_apres, p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.confirmer_parametre_pneu(text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirmer_parametre_pneu(text, uuid, text) TO authenticated;

-- Reprise de 20261121230000 : proposition d'immobilisation elargie quand
-- pneu_blocage_proposition_immobilisation_actif vaut true (profondeur
-- minimale mesuree sous le seuil de remplacement, ou recommandation
-- « immobiliser »). Le defaut critique propose toujours. Jamais
-- d'immobilisation automatique : decision humaine.
CREATE OR REPLACE FUNCTION public.inspecter_pneu_detail(
  p_tire uuid, p_inspecte_le timestamptz, p_nature text, p_mesures jsonb DEFAULT NULL, p_pression_bar numeric DEFAULT NULL,
  p_temperature_c numeric DEFAULT NULL, p_constats jsonb DEFAULT NULL, p_recommandation text DEFAULT NULL,
  p_km numeric DEFAULT NULL, p_note text DEFAULT NULL, p_cle_client text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  t public.tires; v_op uuid; v_id uuid; v_prec uuid; v_min numeric; v_max numeric; v_nb integer := 0; z record; c jsonb;
  v_critique boolean := false; v_nb_constats integer := 0; v_mesures jsonb := '{}'::jsonb;
BEGIN
  v_prec := public.pneu_requete_rejouee(p_cle_client, 'inspecter_pneu_detail');
  IF v_prec IS NOT NULL THEN RETURN v_prec; END IF;
  IF p_nature IS NULL OR p_nature NOT IN ('mesure', 'observation', 'declaration', 'import') THEN
    RAISE EXCEPTION 'Nature : mesure, observation, declaration ou import' USING ERRCODE = '22023';
  END IF;
  t := public.pneu_pour_operation(p_tire, p_inspecte_le);
  IF t.status IN ('retired', 'en_intervention') THEN
    RAISE EXCEPTION 'Pneu reforme ou en intervention : inspection refusee' USING ERRCODE = '22023';
  END IF;
  IF p_mesures IS NOT NULL THEN
    IF jsonb_typeof(p_mesures) <> 'object' THEN RAISE EXCEPTION 'Mesures : objet {zone: profondeur mm}' USING ERRCODE = '22023'; END IF;
    FOR z IN SELECT key, value FROM jsonb_each_text(p_mesures) LOOP
      IF public.normaliser_texte_pneu(z.key) IS NULL THEN RAISE EXCEPTION 'Zone de mesure sans nom' USING ERRCODE = '22023'; END IF;
      v_mesures := v_mesures || jsonb_build_object(public.normaliser_texte_pneu(z.key), public.pneu_nombre(z.value, 'Profondeur ' || z.key));
      v_nb := v_nb + 1;
    END LOOP;
    SELECT min(value::numeric), max(value::numeric) INTO v_min, v_max FROM jsonb_each_text(v_mesures);
  END IF;
  IF p_pression_bar IS NOT NULL AND p_pression_bar <= 0 THEN RAISE EXCEPTION 'Pression strictement positive ou absente' USING ERRCODE = '22023'; END IF;
  IF p_constats IS NOT NULL THEN
    IF jsonb_typeof(p_constats) <> 'array' THEN RAISE EXCEPTION 'Constats : liste' USING ERRCODE = '22023'; END IF;
    FOR c IN SELECT * FROM jsonb_array_elements(p_constats) LOOP
      PERFORM public.texte_requis(c ->> 'code', 'Code du constat');
      IF coalesce(c ->> 'gravite', '') NOT IN ('info', 'majeur', 'critique') THEN
        RAISE EXCEPTION 'Gravite du constat : info, majeur ou critique' USING ERRCODE = '22023';
      END IF;
      v_critique := v_critique OR c ->> 'gravite' = 'critique';
      v_nb_constats := v_nb_constats + 1;
    END LOOP;
  END IF;
  IF p_nature = 'mesure' AND v_nb = 0 AND p_pression_bar IS NULL AND p_temperature_c IS NULL THEN
    RAISE EXCEPTION 'Inspection de nature mesure : au moins une mesure (profondeur, pression ou temperature)' USING ERRCODE = '22023';
  END IF;
  IF v_nb = 0 AND p_pression_bar IS NULL AND p_temperature_c IS NULL AND v_nb_constats = 0 THEN
    RAISE EXCEPTION 'Inspection vide : mesure ou constat requis' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.pneus_operations (tire_id, type, effectue_le, vehicle_id, "position", site_id, compteur_km,
                                       profondeur_mm, pression_bar, note, cle_client, saisi_par)
  VALUES (p_tire, 'inspection', p_inspecte_le, t.vehicle_id, t."position", t.site_id, p_km, v_min, p_pression_bar,
          nullif(btrim(coalesce(p_note, '')), ''), nullif(btrim(coalesce(p_cle_client, '')), ''), auth.uid())
  RETURNING id INTO v_op;
  INSERT INTO public.pneus_inspections (operation_id, tire_id, nature, inspecte_le, mesures, profondeur_min_mm, ecart_mm,
                                        pression_bar, temperature_c, constats, defaut_critique, recommandation, inspecteur)
  VALUES (v_op, p_tire, p_nature, p_inspecte_le, CASE WHEN v_nb > 0 THEN v_mesures END, v_min,
          CASE WHEN v_nb >= 2 THEN v_max - v_min END, p_pression_bar, p_temperature_c, p_constats, v_critique,
          p_recommandation, auth.uid())
  RETURNING id INTO v_id;
  PERFORM public.recalculer_pneu(p_tire);
  -- Defaut critique sur un pneu monte : proposition, jamais d'immobilisation automatique.
  IF v_critique AND t.status = 'active' THEN
    PERFORM public.proposer_immobilisation_pneu(p_tire, 'Defaut critique constate a l''inspection du '
      || to_char(p_inspecte_le, 'DD/MM/YYYY HH24:MI'), v_op);
  ELSIF t.status = 'active' AND public.reglage_pneu_actif('pneu_blocage_proposition_immobilisation_actif')
        AND (p_recommandation = 'immobiliser'
             OR (v_min IS NOT NULL AND v_min < (SELECT s.profondeur_min_mm FROM public.seuils_pneu(p_tire) s))) THEN
    PERFORM public.proposer_immobilisation_pneu(p_tire, CASE WHEN p_recommandation = 'immobiliser'
      THEN 'Immobilisation recommandee a l''inspection du ' ELSE 'Profondeur sous le seuil de remplacement a l''inspection du ' END
      || to_char(p_inspecte_le, 'DD/MM/YYYY HH24:MI'), v_op);
  END IF;
  PERFORM public.pneu_requete_memoriser(p_cle_client, 'inspecter_pneu_detail', v_id);
  RETURN v_id;
END;
$$;

-- Valeurs par defaut (demande du proprietaire du 2026-11-22), marquees « a
-- verifier », inserees seulement si rien n'existe. Valeurs usuelles de
-- reference, pas des donnees du fabricant : a confirmer avec le fournisseur
-- de pneus et le constructeur. Aucune pression. Blocages desactives.
DO $$
DECLARE v_id uuid; v_motif text := 'Valeur par defaut a verifier (D-141, demande du proprietaire du 2026-11-22)';
        v_note text := 'Configuration type, valeur par defaut a verifier (D-141) : a rattacher a un modele reel d''engin '
                       || '(champ modele) ; roue de secours non geree ; toute dimension admise.';
        r record;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.pneus_configurations) THEN
    FOR r IN SELECT * FROM (VALUES
        ('TYPE-TRACTEUR-6X4', 'Tracteur routier 6x4', 'A RATTACHER - TRACTEUR ROUTIER 6X4', jsonb_build_array(
          jsonb_build_object('code', 'E1-G', 'libelle', 'Essieu directeur gauche', 'essieu', 1, 'cote', 'gauche', 'rang', 'simple', 'ordre', 1),
          jsonb_build_object('code', 'E1-D', 'libelle', 'Essieu directeur droite', 'essieu', 1, 'cote', 'droite', 'rang', 'simple', 'ordre', 2),
          jsonb_build_object('code', 'E2-G-EXT', 'libelle', 'Essieu moteur 1 gauche exterieure', 'essieu', 2, 'cote', 'gauche', 'rang', 'exterieure', 'ordre', 3),
          jsonb_build_object('code', 'E2-G-INT', 'libelle', 'Essieu moteur 1 gauche interieure', 'essieu', 2, 'cote', 'gauche', 'rang', 'interieure', 'ordre', 4),
          jsonb_build_object('code', 'E2-D-INT', 'libelle', 'Essieu moteur 1 droite interieure', 'essieu', 2, 'cote', 'droite', 'rang', 'interieure', 'ordre', 5),
          jsonb_build_object('code', 'E2-D-EXT', 'libelle', 'Essieu moteur 1 droite exterieure', 'essieu', 2, 'cote', 'droite', 'rang', 'exterieure', 'ordre', 6),
          jsonb_build_object('code', 'E3-G-EXT', 'libelle', 'Essieu moteur 2 gauche exterieure', 'essieu', 3, 'cote', 'gauche', 'rang', 'exterieure', 'ordre', 7),
          jsonb_build_object('code', 'E3-G-INT', 'libelle', 'Essieu moteur 2 gauche interieure', 'essieu', 3, 'cote', 'gauche', 'rang', 'interieure', 'ordre', 8),
          jsonb_build_object('code', 'E3-D-INT', 'libelle', 'Essieu moteur 2 droite interieure', 'essieu', 3, 'cote', 'droite', 'rang', 'interieure', 'ordre', 9),
          jsonb_build_object('code', 'E3-D-EXT', 'libelle', 'Essieu moteur 2 droite exterieure', 'essieu', 3, 'cote', 'droite', 'rang', 'exterieure', 'ordre', 10))),
        ('TYPE-SEMI-3-ESSIEUX', 'Semi-remorque 3 essieux', 'A RATTACHER - SEMI-REMORQUE 3 ESSIEUX', (
          SELECT jsonb_agg(jsonb_build_object('code', format('E%s-%s-%s', e, s.c, s.r), 'libelle',
                   format('Essieu %s %s %s', e, s.cote, s.rang), 'essieu', e, 'cote', s.cote, 'rang', s.rang,
                   'ordre', (e - 1) * 4 + s.o) ORDER BY e, s.o)
            FROM generate_series(1, 3) e,
                 (VALUES ('G', 'EXT', 'gauche', 'exterieure', 1), ('G', 'INT', 'gauche', 'interieure', 2),
                         ('D', 'INT', 'droite', 'interieure', 3), ('D', 'EXT', 'droite', 'exterieure', 4)) s(c, r, cote, rang, o))),
        ('TYPE-CHARGEUSE', 'Chargeuse sur pneus', 'A RATTACHER - CHARGEUSE SUR PNEUS', jsonb_build_array(
          jsonb_build_object('code', 'E1-G', 'libelle', 'Essieu avant gauche', 'essieu', 1, 'cote', 'gauche', 'rang', 'simple', 'ordre', 1),
          jsonb_build_object('code', 'E1-D', 'libelle', 'Essieu avant droite', 'essieu', 1, 'cote', 'droite', 'rang', 'simple', 'ordre', 2),
          jsonb_build_object('code', 'E2-G', 'libelle', 'Essieu arriere gauche', 'essieu', 2, 'cote', 'gauche', 'rang', 'simple', 'ordre', 3),
          jsonb_build_object('code', 'E2-D', 'libelle', 'Essieu arriere droite', 'essieu', 2, 'cote', 'droite', 'rang', 'simple', 'ordre', 4)))
      ) AS x(code, libelle, modele, positions)
    LOOP
      INSERT INTO public.pneus_configurations (code, libelle, modele_engin, notes, a_verifier)
      VALUES (r.code, r.libelle, r.modele, v_note, true) RETURNING id INTO v_id;
      INSERT INTO public.pneus_configuration_positions (configuration_id, code, libelle, essieu, cote, rang, secours, dimensions_admises, ordre)
      SELECT v_id, p ->> 'code', p ->> 'libelle', (p ->> 'essieu')::integer, p ->> 'cote', p ->> 'rang', false, '{}', (p ->> 'ordre')::integer
        FROM jsonb_array_elements(r.positions) p;
      PERFORM public.journaliser_parametre_pneu('configuration', v_id, 'creation', NULL, public.etat_configuration_pneus(v_id), v_motif);
    END LOOP;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.pneus_seuils) THEN
    INSERT INTO public.pneus_seuils (generique, profondeur_min_mm, ecart_usure_max_mm, inspection_max_jours, intervention_max_jours,
                                     garantie_preavis_jours, mesures_min_projection, rechapages_max, motif, a_verifier)
    VALUES (true, 3, 2, 30, 15, 30, 3, 2, v_motif, true) RETURNING id INTO v_id;
    PERFORM public.journaliser_parametre_pneu('seuil', v_id, 'creation', NULL,
      (SELECT to_jsonb(s) FROM public.pneus_seuils s WHERE s.id = v_id), v_motif);
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.pneus_criteres_rechapage) THEN
    FOR r IN SELECT * FROM (VALUES
        ('SANS-COUPURE-TRAVERSANTE', 'Carcasse sans coupure traversante'),
        ('SANS-SEPARATION-NAPPES', 'Carcasse sans separation des nappes'),
        ('FLANCS-SANS-HERNIE', 'Flancs sans hernie'),
        ('CONTROLE-RECHAPEUR', 'Carcasse controlee et acceptee par le rechapeur')) AS x(code, libelle)
    LOOP
      INSERT INTO public.pneus_criteres_rechapage (code, libelle, bloquant, actif, a_verifier)
      VALUES (r.code, r.libelle, true, true, true) RETURNING id INTO v_id;
      PERFORM public.journaliser_parametre_pneu('critere', v_id, 'creation', NULL,
        (SELECT to_jsonb(c) FROM public.pneus_criteres_rechapage c WHERE c.id = v_id), v_motif);
    END LOOP;
  END IF;

  -- Reglages : blocages et exigence desactives ; surveillance de profondeur
  -- (pneus a surveiller) a 5 mm et delai d'inspection a 30 jours.
  FOR r IN SELECT * FROM (VALUES
      ('pneu_blocage_montage_actif', 'false'), ('pneu_blocage_remise_service_actif', 'false'),
      ('pneu_blocage_proposition_immobilisation_actif', 'false'), ('pneu_configuration_exigee', 'false'),
      ('pneu_profondeur_min_mm', '5'), ('pneu_inspection_max_jours', '30')) AS x(cle, valeur)
  LOOP
    INSERT INTO public.settings (key, value, category, description)
    VALUES (r.cle, jsonb_build_object('value', r.valeur, 'a_verifier', true), 'pneus', v_motif)
    ON CONFLICT (key) DO NOTHING
    RETURNING id INTO v_id;
    IF v_id IS NOT NULL THEN
      PERFORM public.journaliser_parametre_pneu('reglage', v_id, 'creation', NULL,
        (SELECT to_jsonb(s) FROM public.settings s WHERE s.id = v_id), v_motif);
    END IF;
    v_id := NULL;
  END LOOP;
END $$;
