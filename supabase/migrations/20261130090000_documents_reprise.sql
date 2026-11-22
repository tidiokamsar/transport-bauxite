/*
  # Reprise du moteur documentaire (D-137)

  Corrige, sans le reecrire, le moteur deploye par les migrations
  20261129090000 a 20261129140000 (D-131 a D-135). Additive et idempotente :
  aucune table ni colonne retiree, aucun des documents existants modifie.

  1. Trois familles reelles par une VERSION 2 des modeles (la version 1 reste
     intacte et porte les documents deja emis) : collecte, controle, officiel.
     Gabarit `sections` construit depuis `fiches_catalogue.champs`.
  2. Circuits parametrables (`definir_circuit_modele`, `retirer_etape_circuit`,
     journal append-only) : groupes successifs, etapes paralleles dans un meme
     groupe, etape facultative, cachet (aucun, electronique interne, physique),
     delai, role ET module requis. Le circuit est fige sur chaque document a
     son emission (`documents_etapes`).
  3. Numerotation par serie de modele `<CODE>-<AAAA>-<NNNNN>`, sous verrou.
  4. Fiche vierge = impression journalisee (`tracer_impression_vierge`), pas un
     document : aucun numero, aucune notification, rien a signer.
  5. Document prerempli : droit d'ECRITURE du module, perimetre de site, etat
     coherent de la source, donnees figees et empreinte SHA-256.
  6. Documents de periode sur donnees reelles (`generer_document_periode`) ;
     periode vide = refus.
  7. Machine a etats sans impasse : genere, en_signature, signe,
     attente_retour, retourne, controle, archive, a_corriger, remplace, annule.
     `corriger_document` cree la version suivante, `annuler_document` annule.
  8. Preuves distinguees ; plus aucun contournement administrateur pour
     signer, signer son propre document ou utiliser un cachet.
  9. Reimpression = copie identifiee du meme document.

  Le document n'est jamais une seconde source de verite : aucune fonction
  ci-dessous n'ecrit dans une table metier, et une signature ne declenche
  aucune operation metier.
*/

-- =====================================================================
-- 1. Schema
-- =====================================================================

-- 1.1 Modeles : source des donnees et etats admis de la source.
ALTER TABLE public.documents_modeles ADD COLUMN IF NOT EXISTS type_fiche text;
ALTER TABLE public.documents_modeles ADD COLUMN IF NOT EXISTS objet_type text;
ALTER TABLE public.documents_modeles ADD COLUMN IF NOT EXISTS jeu_donnees text;
ALTER TABLE public.documents_modeles ADD COLUMN IF NOT EXISTS periodique boolean NOT NULL DEFAULT false;
ALTER TABLE public.documents_modeles ADD COLUMN IF NOT EXISTS etats_source jsonb NOT NULL DEFAULT '{}'::jsonb;

-- 1.2 Circuits : groupe (meme groupe = signatures paralleles), cachet,
-- module requis, criteres de cachet, retrait trace (jamais de suppression).
ALTER TABLE public.documents_circuits ADD COLUMN IF NOT EXISTS groupe integer;
ALTER TABLE public.documents_circuits ADD COLUMN IF NOT EXISTS cachet text NOT NULL DEFAULT 'aucun';
ALTER TABLE public.documents_circuits ADD COLUMN IF NOT EXISTS module_requis text;
ALTER TABLE public.documents_circuits ADD COLUMN IF NOT EXISTS cachet_organisation text;
ALTER TABLE public.documents_circuits ADD COLUMN IF NOT EXISTS cachet_service text;
ALTER TABLE public.documents_circuits ADD COLUMN IF NOT EXISTS actif boolean NOT NULL DEFAULT true;
ALTER TABLE public.documents_circuits ADD COLUMN IF NOT EXISTS modifie_par uuid;
ALTER TABLE public.documents_circuits ADD COLUMN IF NOT EXISTS modifie_le timestamptz;
-- Valeurs derivees des colonnes d'origine : le sens des circuits v1 ne change pas.
UPDATE public.documents_circuits SET groupe = ordre WHERE groupe IS NULL;
UPDATE public.documents_circuits SET cachet = 'physique' WHERE cachet_requis AND cachet = 'aucun';
ALTER TABLE public.documents_circuits ALTER COLUMN groupe SET NOT NULL;
ALTER TABLE public.documents_circuits DROP CONSTRAINT IF EXISTS documents_circuits_cachet_check;
ALTER TABLE public.documents_circuits ADD CONSTRAINT documents_circuits_cachet_check
  CHECK (cachet IN ('aucun', 'electronique_interne', 'physique') AND cachet_requis = (cachet <> 'aucun'));
ALTER TABLE public.documents_circuits DROP CONSTRAINT IF EXISTS documents_circuits_groupe_check;
ALTER TABLE public.documents_circuits ADD CONSTRAINT documents_circuits_groupe_check CHECK (groupe > 0);

CREATE TABLE IF NOT EXISTS public.documents_circuits_journal (
  id bigserial PRIMARY KEY,
  modele_code text NOT NULL,
  modele_version integer NOT NULL,
  ordre integer NOT NULL,
  action text NOT NULL CHECK (action IN ('definir', 'retirer')),
  avant jsonb,
  apres jsonb,
  motif text NOT NULL,
  auteur uuid,
  le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS documents_circuits_journal_modele_idx
  ON public.documents_circuits_journal(modele_code, modele_version, le);

-- 1.3 Etapes figees sur le document a son emission : modifier un circuit
-- ne change jamais un document deja emis.
CREATE TABLE IF NOT EXISTS public.documents_etapes (
  document_id uuid NOT NULL REFERENCES public.documents(id),
  ordre integer NOT NULL CHECK (ordre > 0),
  groupe integer NOT NULL CHECK (groupe > 0),
  role_requis text NOT NULL,
  module_requis text NOT NULL,
  libelle text NOT NULL,
  type_etape text NOT NULL CHECK (type_etape IN ('visa', 'signature')),
  cachet text NOT NULL DEFAULT 'aucun' CHECK (cachet IN ('aucun', 'electronique_interne', 'physique')),
  cachet_organisation text,
  cachet_service text,
  obligatoire boolean NOT NULL DEFAULT true,
  delai_heures integer,
  PRIMARY KEY (document_id, ordre)
);

-- 1.4 Documents : version, periode, retour, controle, annulation.
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS reference_base text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS version_document integer NOT NULL DEFAULT 1;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS periode_du date;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS periode_au date;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS retour_piece uuid REFERENCES public.pieces_jointes(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS retour_sha256 text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS retour_par uuid REFERENCES public.profiles(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS retour_le timestamptz;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS controle_par uuid REFERENCES public.profiles(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS controle_le timestamptz;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS annule_par uuid REFERENCES public.profiles(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS annule_le timestamptz;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS motif_annulation text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS remplace_par uuid REFERENCES public.documents(id);

ALTER TABLE public.documents DROP CONSTRAINT IF EXISTS documents_statut_check;
ALTER TABLE public.documents ADD CONSTRAINT documents_statut_check CHECK (statut IN (
  'genere', 'en_signature', 'signe', 'attente_retour', 'retourne', 'controle',
  'archive', 'a_corriger', 'remplace', 'annule'));
CREATE INDEX IF NOT EXISTS documents_modele_statut_idx ON public.documents(modele_code, statut);
CREATE INDEX IF NOT EXISTS documents_site_idx ON public.documents(site_id);
CREATE INDEX IF NOT EXISTS documents_reference_base_idx ON public.documents(reference_base);

-- 1.5 Signatures : delegation tracee, une seule signature par etape et par
-- personne, garde MFA (D-040) sur les documents officiels.
ALTER TABLE public.documents_signatures ADD COLUMN IF NOT EXISTS delegation_id uuid REFERENCES public.documents_delegations(id);
ALTER TABLE public.documents_signatures ADD COLUMN IF NOT EXISTS pour_le_compte_de uuid REFERENCES public.profiles(id);
ALTER TABLE public.documents_signatures ADD COLUMN IF NOT EXISTS officiel boolean NOT NULL DEFAULT false;
CREATE UNIQUE INDEX IF NOT EXISTS documents_signatures_etape_uq
  ON public.documents_signatures(document_id, ordre) WHERE action = 'signe';
CREATE UNIQUE INDEX IF NOT EXISTS documents_signatures_signataire_uq
  ON public.documents_signatures(document_id, signataire) WHERE action = 'signe';
DO $$
BEGIN
  IF to_regprocedure('public.garde_aal2()') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS documents_signatures_aal2 ON public.documents_signatures;
    CREATE TRIGGER documents_signatures_aal2 BEFORE INSERT ON public.documents_signatures
      FOR EACH ROW WHEN (NEW.officiel AND NEW.action = 'signe')
      EXECUTE FUNCTION public.garde_aal2();
  END IF;
END $$;

-- 1.6 Cachets : type (physique ou electronique interne) et trace d'usage.
ALTER TABLE public.documents_cachets ADD COLUMN IF NOT EXISTS type_cachet text NOT NULL DEFAULT 'physique';
ALTER TABLE public.documents_cachets DROP CONSTRAINT IF EXISTS documents_cachets_type_check;
ALTER TABLE public.documents_cachets ADD CONSTRAINT documents_cachets_type_check
  CHECK (type_cachet IN ('physique', 'electronique_interne'));
ALTER TABLE public.documents_cachets_utilisation ADD COLUMN IF NOT EXISTS ordre integer;
ALTER TABLE public.documents_cachets_utilisation ADD COLUMN IF NOT EXISTS type_cachet text;
ALTER TABLE public.documents_cachets_utilisation ADD COLUMN IF NOT EXISTS pour_le_compte_de uuid;

-- 1.7 Impressions : copie numerotee et fiche vierge (sans document).
ALTER TABLE public.documents_impressions ALTER COLUMN document_id DROP NOT NULL;
ALTER TABLE public.documents_impressions ADD COLUMN IF NOT EXISTS modele_code text;
ALTER TABLE public.documents_impressions ADD COLUMN IF NOT EXISTS modele_version integer;
ALTER TABLE public.documents_impressions ADD COLUMN IF NOT EXISTS site_id uuid REFERENCES public.sites(id);
ALTER TABLE public.documents_impressions ADD COLUMN IF NOT EXISTS nombre integer NOT NULL DEFAULT 1;
ALTER TABLE public.documents_impressions ADD COLUMN IF NOT EXISTS copie_no integer;
ALTER TABLE public.documents_impressions ADD COLUMN IF NOT EXISTS motif text;
ALTER TABLE public.documents_impressions DROP CONSTRAINT IF EXISTS documents_impressions_action_check;
ALTER TABLE public.documents_impressions ADD CONSTRAINT documents_impressions_action_check
  CHECK (action IN ('impression', 'telechargement', 'reimpression', 'impression_vierge'));
ALTER TABLE public.documents_impressions DROP CONSTRAINT IF EXISTS documents_impressions_objet_check;
ALTER TABLE public.documents_impressions ADD CONSTRAINT documents_impressions_objet_check CHECK (
  (action = 'impression_vierge' AND document_id IS NULL AND modele_code IS NOT NULL AND modele_version IS NOT NULL)
  OR (action <> 'impression_vierge' AND document_id IS NOT NULL));
ALTER TABLE public.documents_impressions DROP CONSTRAINT IF EXISTS documents_impressions_nombre_check;
ALTER TABLE public.documents_impressions ADD CONSTRAINT documents_impressions_nombre_check CHECK (nombre BETWEEN 1 AND 500);
ALTER TABLE public.documents_impressions DROP CONSTRAINT IF EXISTS documents_impressions_modele_fk;
ALTER TABLE public.documents_impressions ADD CONSTRAINT documents_impressions_modele_fk
  FOREIGN KEY (modele_code, modele_version) REFERENCES public.documents_modeles(code, version);

-- 1.8 Immuabilite, RLS et droits des nouvelles tables.
DROP TRIGGER IF EXISTS documents_etapes_immuable ON public.documents_etapes;
CREATE TRIGGER documents_etapes_immuable BEFORE UPDATE OR DELETE ON public.documents_etapes
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();
DROP TRIGGER IF EXISTS documents_circuits_journal_immuable ON public.documents_circuits_journal;
CREATE TRIGGER documents_circuits_journal_immuable BEFORE UPDATE OR DELETE ON public.documents_circuits_journal
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();

ALTER TABLE public.documents_etapes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents_circuits_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.documents_etapes, public.documents_circuits_journal FROM PUBLIC, anon, authenticated;
REVOKE ALL ON SEQUENCE public.documents_circuits_journal_id_seq FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.documents_etapes, public.documents_circuits_journal TO authenticated;
GRANT ALL ON public.documents_etapes, public.documents_circuits_journal TO service_role;

DROP POLICY IF EXISTS documents_etapes_lecture ON public.documents_etapes;
CREATE POLICY documents_etapes_lecture ON public.documents_etapes FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.documents d WHERE d.id = document_id));
DROP POLICY IF EXISTS documents_circuits_journal_lecture ON public.documents_circuits_journal;
CREATE POLICY documents_circuits_journal_lecture ON public.documents_circuits_journal FOR SELECT TO authenticated
  USING (public.is_admin());

DROP POLICY IF EXISTS documents_impressions_lecture ON public.documents_impressions;
CREATE POLICY documents_impressions_lecture ON public.documents_impressions FOR SELECT TO authenticated
  USING ((document_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.documents d WHERE d.id = document_id))
      OR (document_id IS NULL
          AND (site_id IS NULL OR public.site_permis(site_id))
          AND EXISTS (SELECT 1 FROM public.documents_modeles m
                       WHERE m.code = modele_code AND m.version = modele_version
                         AND public.has_module_view(m.module))));

-- Cachet : le responsable habilite, son delegataire en cours et
-- l'administrateur (registre). L'image reste reservee au responsable et a
-- l'administrateur (piece_objet_lisible, plus bas).
DROP POLICY IF EXISTS documents_cachets_lecture ON public.documents_cachets;
CREATE POLICY documents_cachets_lecture ON public.documents_cachets FOR SELECT TO authenticated
  USING (public.is_admin() OR responsable = auth.uid()
      OR EXISTS (SELECT 1 FROM public.documents_delegations dl
                  WHERE dl.delegant = responsable AND dl.delegataire = auth.uid() AND dl.actif
                    AND current_date BETWEEN dl.du AND coalesce(dl.au, dl.du)));

-- =====================================================================
-- 2. Fonctions internes
-- =====================================================================

-- Numerotation par serie de modele, sous verrou de ligne, sans trou : le
-- compteur vit dans la transaction qui cree le document.
CREATE OR REPLACE FUNCTION public.document_reference(p_serie text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_annee integer := extract(year FROM (now() AT TIME ZONE 'UTC'))::integer;
  v_serie text := nullif(btrim(coalesce(p_serie, '')), '');
  v_n integer;
BEGIN
  IF v_serie IS NULL THEN
    RAISE EXCEPTION 'Serie de numerotation obligatoire' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.documents_numerotation(annee, serie, dernier) VALUES (v_annee, v_serie, 0)
  ON CONFLICT (annee, serie) DO NOTHING;
  UPDATE public.documents_numerotation SET dernier = dernier + 1
   WHERE annee = v_annee AND serie = v_serie RETURNING dernier INTO v_n;
  RETURN v_serie || '-' || v_annee || '-' || lpad(v_n::text, 5, '0');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_reference(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_reference(text) TO service_role;

-- Acteur d'une etape : le role (ou une delegation en cours du titulaire),
-- le droit de lecture du module et le site dans le perimetre. Aucun
-- contournement administrateur.
CREATE OR REPLACE FUNCTION public.document_acteur(
  p_role text, p_module text, p_site uuid,
  OUT permis boolean, OUT delegation uuid, OUT delegant uuid)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text;
BEGIN
  permis := false; delegation := NULL; delegant := NULL;
  SELECT pr.role::text INTO v_role FROM public.profiles pr
   WHERE pr.id = auth.uid() AND pr.status = 'active';
  IF NOT FOUND THEN RETURN; END IF;
  IF NOT public.has_module_view(p_module) THEN RETURN; END IF;
  IF p_site IS NOT NULL AND NOT public.site_permis(p_site) THEN RETURN; END IF;
  IF v_role = p_role THEN
    permis := true;
    RETURN;
  END IF;
  SELECT dl.id, dl.delegant INTO delegation, delegant
    FROM public.documents_delegations dl
    JOIN public.profiles t ON t.id = dl.delegant
   WHERE dl.delegataire = auth.uid() AND dl.actif AND dl.role_delegue = p_role
     AND t.role::text = p_role AND t.status = 'active'
     AND current_date BETWEEN dl.du AND coalesce(dl.au, dl.du)
   ORDER BY dl.cree_le DESC LIMIT 1;
  permis := FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_acteur(text, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_acteur(text, text, uuid) TO service_role;

-- Retour du papier exige : modele a cachet physique, etape a cachet
-- physique, ou signature declaree sur papier (manuscrite, cachet, image).
CREATE OR REPLACE FUNCTION public.document_retour_requis(p_document uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce((SELECT m.cachet_physique_requis
                     FROM public.documents d
                     JOIN public.documents_modeles m ON m.code = d.modele_code AND m.version = d.modele_version
                    WHERE d.id = p_document), false)
      OR EXISTS (SELECT 1 FROM public.documents_etapes e
                  WHERE e.document_id = p_document AND e.cachet = 'physique')
      OR EXISTS (SELECT 1 FROM public.documents_signatures s
                  WHERE s.document_id = p_document AND s.action = 'signe'
                    AND s.type_preuve IN ('signature_manuscrite_papier', 'cachet_physique', 'image_signature'));
$$;
REVOKE EXECUTE ON FUNCTION public.document_retour_requis(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_retour_requis(uuid) TO service_role;

-- Droit d'ecriture du module et perimetre de site du document.
CREATE OR REPLACE FUNCTION public.document_ecriture_permise(p_module text, p_site uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.has_module_write(p_module) AND (p_site IS NULL OR public.site_permis(p_site));
$$;
REVOKE EXECUTE ON FUNCTION public.document_ecriture_permise(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_ecriture_permise(text, uuid) TO service_role;

-- Colonnes d'un tableau du gabarit (section de type tableau).
CREATE OR REPLACE FUNCTION public.document_colonnes(p_sections jsonb, p_cle text)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT coalesce((SELECT s -> 'colonnes' FROM jsonb_array_elements(coalesce(p_sections, '[]'::jsonb)) s
                    WHERE s ->> 'type' = 'tableau' AND s ->> 'cle' = p_cle LIMIT 1), '[]'::jsonb);
$$;
REVOKE EXECUTE ON FUNCTION public.document_colonnes(jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_colonnes(jsonb, text) TO service_role;

-- Notification des titulaires (et delegataires) des etapes ouvertes.
CREATE OR REPLACE FUNCTION public.document_notifier(p_document uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; v_groupe integer;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND OR d.statut NOT IN ('genere', 'en_signature') THEN RETURN; END IF;
  SELECT min(e.groupe) INTO v_groupe FROM public.documents_etapes e
   WHERE e.document_id = d.id AND e.obligatoire
     AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                      WHERE s.document_id = d.id AND s.ordre = e.ordre AND s.action = 'signe');
  IF v_groupe IS NULL THEN RETURN; END IF;
  INSERT INTO public.notifications(user_id, notification_type, title, message, reference_type, reference_id)
  SELECT DISTINCT pr.id, 'document', 'Document a viser ou a signer',
         'Le document ' || d.document_number || ' (' || d.title || ') attend : ' || e.libelle || '.',
         'document', d.id
    FROM public.documents_etapes e
    JOIN public.profiles pr ON pr.status = 'active'
     AND (pr.site_id IS NULL OR d.site_id IS NULL OR pr.site_id = d.site_id)
     AND (pr.role::text = e.role_requis
          OR EXISTS (SELECT 1 FROM public.documents_delegations dl
                      WHERE dl.delegataire = pr.id AND dl.actif AND dl.role_delegue = e.role_requis
                        AND current_date BETWEEN dl.du AND coalesce(dl.au, dl.du)))
   WHERE e.document_id = d.id AND e.groupe = v_groupe
     AND pr.id IS DISTINCT FROM d.genere_par
     AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                      WHERE s.document_id = d.id AND s.ordre = e.ordre AND s.action = 'signe');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_notifier(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_notifier(uuid) TO service_role;

-- Donnees figees du document, lues dans le module proprietaire. Aucune
-- valeur calculee ici ne remplace une donnee metier ; une source absente
-- donne une valeur nulle, jamais une valeur inventee.
CREATE OR REPLACE FUNCTION public.document_donnees(
  p_code text, p_version integer, p_fiche uuid, p_objet_type text, p_objet_id uuid,
  p_site uuid, p_du date, p_au date,
  OUT o_donnees jsonb, OUT o_site uuid, OUT o_source text, OUT o_etat text, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  f public.fiches_terrain;
  v_corps jsonb;
  v_lignes jsonb;
  v_tot jsonb;
  v_r record;
BEGIN
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_code AND version = p_version;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  o_nb := 1; o_etat := NULL; o_site := NULL;

  IF m.periodique THEN
    o_source := 'periode'; o_site := p_site;
    IF p_du IS NULL OR p_au IS NULL OR p_du > p_au THEN
      RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
    END IF;
    IF m.jeu_donnees = 'etat_tickets_cbg' THEN
      -- Tickets du releve CBG rapproches (derniere passe, releve non annule) ;
      -- tonnage retenu = base de la reconciliation du voyage quand elle existe.
      SELECT coalesce(jsonb_agg(l.j ORDER BY l.date_cbg, l.ticket), '[]'::jsonb), count(*)::integer,
             jsonb_build_object(
               'tickets', count(*),
               'tickets_concordants', count(*) FILTER (WHERE l.concordant),
               'tickets_avec_ecart', count(*) FILTER (WHERE NOT l.concordant),
               'net_cbg', sum(l.net_cbg), 'net_kogon', sum(l.net_kogon), 'ecart_t', sum(l.ecart_t),
               'tonnage_retenu', sum(l.tonnage_base) FILTER (WHERE l.decision IS DISTINCT FROM 'exclue'),
               'tonnage_exclu', sum(l.tonnage_base) FILTER (WHERE l.decision = 'exclue'),
               'tickets_sans_reconciliation', count(*) FILTER (WHERE l.sans_reconciliation))
        INTO v_lignes, o_nb, v_tot
        FROM (
          SELECT rp.date_cbg, rp.ticket, rp.net_cbg, rp.net_kogon, rp.ecart_t, rl.tonnage_base, rl.decision,
                 (rp.classes && ARRAY['concordant', 'concordant_avec_reserve']) AS concordant,
                 (rl.trip_id IS NULL) AS sans_reconciliation,
                 jsonb_build_object(
                   'date_cbg', rp.date_cbg, 'ticket', rp.ticket, 'immatriculation', rp.immatriculation_cbg,
                   'voyage', t.reference, 'net_cbg', rp.net_cbg, 'net_kogon', rp.net_kogon,
                   'ecart_t', rp.ecart_t, 'ecart_pct', rp.ecart_pct,
                   'classes', array_to_string(rp.classes, ', '),
                   'tonnage_retenu', rl.tonnage_base, 'decision', rl.decision) AS j
            FROM public.v_rapprochements_pesee_courants rp
            JOIN public.releves_cbg r ON r.id = rp.releve_id AND r.annule_le IS NULL
            LEFT JOIN public.trips t ON t.id = rp.trip_id
            LEFT JOIN LATERAL (
              SELECT x.trip_id, x.tonnage_base, x.decision
                FROM public.reconciliation_lignes x
               WHERE x.trip_id = rp.trip_id
               ORDER BY x.decide_le DESC NULLS LAST, x.id LIMIT 1) rl ON true
           WHERE rp.ligne_id IS NOT NULL
             AND rp.date_cbg BETWEEN p_du AND p_au
             AND (p_site IS NULL OR rp.site_id = p_site)) l;
      v_corps := jsonb_build_object(
        'tableaux', jsonb_build_array(jsonb_build_object(
          'cle', 'tickets', 'titre', 'Tickets CBG rapproches',
          'colonnes', public.document_colonnes(m.sections, 'tickets'), 'lignes', v_lignes)),
        'totaux', v_tot,
        'sources', jsonb_build_array('v_rapprochements_pesee_courants', 'releves_cbg', 'reconciliation_lignes'));
    ELSIF m.jeu_donnees = 'rapport_production' THEN
      -- Consolidation du lot 5 (D-123) : memes regles, memes sources.
      SELECT jsonb_build_object(
               'camion', coalesce(jsonb_agg(x.j ORDER BY x.libelle) FILTER (WHERE x.dimension = 'camion'), '[]'::jsonb),
               'chauffeur', coalesce(jsonb_agg(x.j ORDER BY x.libelle) FILTER (WHERE x.dimension = 'chauffeur'), '[]'::jsonb),
               'site', coalesce(jsonb_agg(x.j ORDER BY x.libelle) FILTER (WHERE x.dimension = 'site'), '[]'::jsonb)),
             (jsonb_agg(x.j) FILTER (WHERE x.dimension = 'total')) -> 0
        INTO v_lignes, v_tot
        FROM (
          SELECT c.dimension, c.libelle,
                 jsonb_build_object(
                   'libelle', c.libelle, 'voyages', c.voyages, 'voyages_valides', c.voyages_valides,
                   'voyages_sans_poids', c.voyages_sans_poids, 'tonnes_livrees', c.tonnes_livrees,
                   'tonnes_validees', c.tonnes_validees, 'tonnes_provisoires', c.tonnes_provisoires,
                   'fiabilite', c.fiabilite) AS j
            FROM public.consolidation_production(p_du, p_au, p_site) c
           WHERE c.dimension IN ('camion', 'chauffeur', 'site', 'total')) x;
      o_nb := coalesce((v_tot ->> 'voyages')::integer, 0);
      v_corps := jsonb_build_object(
        'tableaux', jsonb_build_array(
          jsonb_build_object('cle', 'camion', 'titre', 'Par camion',
            'colonnes', public.document_colonnes(m.sections, 'camion'), 'lignes', v_lignes -> 'camion'),
          jsonb_build_object('cle', 'chauffeur', 'titre', 'Par chauffeur',
            'colonnes', public.document_colonnes(m.sections, 'chauffeur'), 'lignes', v_lignes -> 'chauffeur'),
          jsonb_build_object('cle', 'site', 'titre', 'Par site de depart',
            'colonnes', public.document_colonnes(m.sections, 'site'), 'lignes', v_lignes -> 'site')),
        'totaux', v_tot,
        'sources', jsonb_build_array('consolidation_production (D-123)'));
    ELSE
      RAISE EXCEPTION 'Jeu de donnees de periode non pris en charge pour le modele %', m.code USING ERRCODE = '22023';
    END IF;
    v_corps := v_corps || jsonb_build_object(
      'periode', jsonb_build_object('debut', p_du, 'fin', p_au),
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Periode du', 'valeur', to_char(p_du, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'au', 'valeur', to_char(p_au, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Site', 'valeur',
          coalesce((SELECT s.name FROM public.sites s WHERE s.id = p_site), 'Tous les sites'))));

  ELSIF p_fiche IS NOT NULL THEN
    SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Fiche introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF m.type_fiche IS NULL OR m.type_fiche <> f.type THEN
      RAISE EXCEPTION 'Le modele % ne correspond pas a une fiche de type %', m.code, f.type USING ERRCODE = '22023';
    END IF;
    o_source := 'fiche'; o_site := f.site_id; o_etat := f.etat;
    v_lignes := CASE f.type
      WHEN 'rotations' THEN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
                 'rang', l.rang, 'trip_reference', t.reference, 'depart_le', l.depart_le, 'arrivee_le', l.arrivee_le,
                 'km_depart', l.km_depart, 'km_arrivee', l.km_arrivee, 'ticket_cbg', l.ticket_cbg,
                 'observations', l.observations) ORDER BY l.rang), '[]'::jsonb)
          FROM public.fiches_rotations_lignes l LEFT JOIN public.trips t ON t.id = l.trip_id
         WHERE l.fiche_id = f.id)
      WHEN 'carburant' THEN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
                 'rang', l.rang, 'engin', v.registration, 'litres', l.litres,
                 'index_pompe_debut', l.index_pompe_debut, 'index_pompe_fin', l.index_pompe_fin,
                 'compteur_km', l.compteur_km, 'horametre', l.horametre,
                 'destinataire', l.destinataire_nom, 'observations', l.observations) ORDER BY l.rang), '[]'::jsonb)
          FROM public.fiches_carburant_lignes l LEFT JOIN public.vehicles v ON v.id = l.vehicle_id
         WHERE l.fiche_id = f.id)
      WHEN 'pointage_engins' THEN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
                 'engin', v.registration, 'operateur', p.operateur, 'index_debut', p.index_debut,
                 'index_fin', p.index_fin, 'heures_marche', p.heures_marche, 'heures_arret', p.heures_arret,
                 'observations', p.observations) ORDER BY p.saisi_le, p.id), '[]'::jsonb)
          FROM public.pointages_engins p LEFT JOIN public.vehicles v ON v.id = p.vehicle_id
         WHERE p.fiche_id = f.id)
      ELSE '[]'::jsonb END;
    v_corps := jsonb_build_object(
      'voyage', NULL,
      'fiche', jsonb_build_object(
        'id', f.id, 'numero', f.numero, 'type', f.type, 'date_fiche', f.date_fiche,
        'etat', f.etat, 'agent', f.agent, 'note', f.note,
        'site', (SELECT s.name FROM public.sites s WHERE s.id = f.site_id),
        'shift', (SELECT w.display_name FROM public.work_shifts w WHERE w.id = f.shift_id),
        'camion', (SELECT v.registration FROM public.vehicles v WHERE v.id = f.vehicle_id),
        'chauffeur', (SELECT dr.name FROM public.drivers dr WHERE dr.id = f.driver_id),
        'contenu', f.contenu, 'lignes', v_lignes));

  ELSIF p_objet_type = 'voyage' AND p_objet_id IS NOT NULL AND m.jeu_donnees IN ('voyage', 'pesee_voyage') THEN
    SELECT t.departure_site_id, t.etat INTO o_site, o_etat FROM public.trips t WHERE t.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.voyage_permis(p_objet_id) THEN
      RAISE EXCEPTION 'Voyage hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    o_source := 'voyage';
    SELECT jsonb_build_object(
             'id', t.id, 'reference', t.reference, 'date', t.planned_date, 'etat', t.etat,
             'camion', v.registration, 'chauffeur', dr.name, 'depart', sd.name, 'arrivee', sa.name,
             'net', coalesce(t.net_weight_reception, t.net_weight, t.load_weight),
             'tonnes_acceptees', t.accepted_tonnage, 'tare', t.tare_reference_tonnes,
             'ticket', k.ticket, 'ticket_net', k.net, 'ticket_brut', k.brut, 'ticket_tare', k.tare)
      INTO v_lignes
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers dr ON dr.id = t.driver_id
      LEFT JOIN public.sites sd ON sd.id = t.departure_site_id
      LEFT JOIN public.sites sa ON sa.id = t.arrival_site_id
      LEFT JOIN LATERAL (
        SELECT e.ticket, e.net, e.brut, e.tare FROM public.v_tickets_pesee_cbg_effectifs e
         WHERE e.trip_id = t.id ORDER BY e.mesure_le DESC NULLS LAST, e.cree_le DESC LIMIT 1) k ON true
     WHERE t.id = p_objet_id;
    v_corps := jsonb_build_object('fiche', NULL, 'voyage', v_lignes);
    IF m.jeu_donnees = 'pesee_voyage' THEN
      IF (v_lignes ->> 'ticket') IS NULL THEN
        RAISE EXCEPTION 'Aucune pesee CBG rattachee a ce voyage : rien a controler' USING ERRCODE = '22023';
      END IF;
      v_corps := v_corps || jsonb_build_object('pesee', public.dossier_pesee(p_objet_id));
    END IF;

  ELSIF p_objet_type = 'livraison_carburant_cbg' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'livraison_carburant' THEN
    SELECT l.*, s.name AS site_nom INTO v_r
      FROM public.livraisons_carburant_cbg l JOIN public.sites s ON s.id = l.site_id
     WHERE l.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Livraison de carburant introuvable' USING ERRCODE = 'P0002';
    END IF;
    o_source := 'livraison_carburant_cbg'; o_site := v_r.site_id;
    v_corps := jsonb_build_object(
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Livraison', 'valeur', v_r.reference),
        jsonb_build_object('libelle', 'Date', 'valeur', to_char(v_r.date_livraison, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Site', 'valeur', v_r.site_nom),
        jsonb_build_object('libelle', 'Justificatif du fournisseur', 'valeur', v_r.document_ref)),
      'tableaux', jsonb_build_array(jsonb_build_object(
        'cle', 'livraison', 'titre', 'Carburant recu',
        'colonnes', public.document_colonnes(m.sections, 'livraison'),
        'lignes', jsonb_build_array(jsonb_build_object(
          'reference', v_r.reference, 'volume_litres', v_r.volume_litres,
          'prix_litre', v_r.prix_litre, 'montant', v_r.montant)))),
      'observations', v_r.note,
      'pieces_source', (SELECT count(*) FROM public.pieces_jointes pj
                         WHERE pj.objet_type = 'livraison_carburant_cbg' AND pj.objet_id = v_r.id AND pj.annule_le IS NULL),
      'sources', jsonb_build_array('livraisons_carburant_cbg'));

  ELSIF p_objet_type = 'intervention_loueur' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'intervention_loueur' THEN
    SELECT i.*, v.registration, v.site_id AS engin_site, im.cause, im.imputation, im.debut AS immobilise_le
      INTO v_r
      FROM public.interventions_loueur i
      JOIN public.vehicles v ON v.id = i.vehicle_id
      JOIN public.immobilisations im ON im.id = i.immobilisation_id
     WHERE i.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Intervention du loueur introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.vehicule_permis(v_r.vehicle_id) THEN
      RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    o_source := 'intervention_loueur'; o_site := v_r.engin_site; o_etat := v_r.statut;
    v_corps := jsonb_build_object(
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Demande', 'valeur', v_r.numero),
        jsonb_build_object('libelle', 'Engin', 'valeur', v_r.registration),
        jsonb_build_object('libelle', 'Demandee le', 'valeur', to_char(v_r.demande_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI "UTC"')),
        jsonb_build_object('libelle', 'Canal', 'valeur', v_r.canal),
        jsonb_build_object('libelle', 'Reference de la demande', 'valeur', v_r.reference_demande),
        jsonb_build_object('libelle', 'Delai contractuel (h)', 'valeur', v_r.delai_contractuel_heures),
        jsonb_build_object('libelle', 'Immobilisation depuis', 'valeur', to_char(v_r.immobilise_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI "UTC"')),
        jsonb_build_object('libelle', 'Cause', 'valeur', v_r.cause),
        jsonb_build_object('libelle', 'Imputation', 'valeur', v_r.imputation),
        jsonb_build_object('libelle', 'Etat de la demande', 'valeur', v_r.statut)),
      'description', v_r.description,
      'sources', jsonb_build_array('interventions_loueur', 'immobilisations'));

  ELSIF p_objet_type = 'bon_commande' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'bon_commande' THEN
    SELECT po.*, su.company_name, w.name AS depot, w.site_id AS depot_site INTO v_r
      FROM public.purchase_orders po
      JOIN public.suppliers su ON su.id = po.supplier_id
      LEFT JOIN public.warehouses w ON w.id = po.warehouse_id
     WHERE po.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Bon de commande introuvable' USING ERRCODE = 'P0002';
    END IF;
    o_source := 'bon_commande'; o_site := v_r.depot_site; o_etat := v_r.status;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'designation', it.item_description, 'quantite', it.quantity,
             'prix_unitaire', it.unit_price, 'montant', it.total_price) ORDER BY it.created_at, it.id), '[]'::jsonb),
           count(*)::integer
      INTO v_lignes, o_nb
      FROM public.purchase_order_items it WHERE it.purchase_order_id = v_r.id;
    v_corps := jsonb_build_object(
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Demande', 'valeur', v_r.po_number),
        jsonb_build_object('libelle', 'Date', 'valeur', to_char(v_r.po_date, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Fournisseur', 'valeur', v_r.company_name),
        jsonb_build_object('libelle', 'Depot', 'valeur', v_r.depot),
        jsonb_build_object('libelle', 'Livraison prevue', 'valeur', to_char(v_r.expected_delivery_date, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Etat', 'valeur', v_r.status)),
      'tableaux', jsonb_build_array(jsonb_build_object(
        'cle', 'articles', 'titre', 'Articles demandes',
        'colonnes', public.document_colonnes(m.sections, 'articles'), 'lignes', v_lignes)),
      'totaux', jsonb_build_object('sous_total', v_r.subtotal, 'taxes', v_r.tax_amount, 'total', v_r.total_amount),
      'observations', v_r.notes,
      'sources', jsonb_build_array('purchase_orders', 'purchase_order_items'));

  ELSIF p_objet_type = 'poste' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'poste' THEN
    SELECT p.*, w.display_name AS shift, s.name AS site_nom, pr.full_name AS responsable INTO v_r
      FROM public.postes p
      JOIN public.work_shifts w ON w.id = p.shift_id
      JOIN public.sites s ON s.id = p.site_id
      LEFT JOIN public.profiles pr ON pr.id = p.responsable_id
     WHERE p.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Poste introuvable' USING ERRCODE = 'P0002';
    END IF;
    o_source := 'poste'; o_site := v_r.site_id; o_etat := v_r.statut;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'survenu_le', to_char(ev.survenu_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
             'categorie', ev.categorie, 'description', ev.description,
             'engin', (SELECT v.registration FROM public.vehicles v WHERE v.id = ev.vehicle_id))
             ORDER BY ev.survenu_le, ev.id), '[]'::jsonb)
      INTO v_lignes
      FROM public.postes_evenements ev WHERE ev.poste_id = v_r.id;
    v_corps := jsonb_build_object(
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Poste du', 'valeur', to_char(v_r.date_poste, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Shift', 'valeur', v_r.shift),
        jsonb_build_object('libelle', 'Site', 'valeur', v_r.site_nom),
        jsonb_build_object('libelle', 'Responsable', 'valeur', v_r.responsable),
        jsonb_build_object('libelle', 'Etat', 'valeur', v_r.statut),
        jsonb_build_object('libelle', 'Cloture le', 'valeur', to_char(v_r.cloture_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI "UTC"'))),
      'tableaux', jsonb_build_array(jsonb_build_object(
        'cle', 'evenements', 'titre', 'Evenements du poste',
        'colonnes', public.document_colonnes(m.sections, 'evenements'), 'lignes', v_lignes)),
      'bilan', v_r.bilan,
      'consignes_recues', v_r.consignes_recues,
      'consignes_sortie', v_r.consignes_sortie,
      'observations', v_r.rapport,
      'sources', jsonb_build_array('postes', 'postes_evenements'));

  ELSE
    RAISE EXCEPTION 'Source non prise en charge par le modele % : %', m.code,
      coalesce(p_objet_type, 'aucune source') USING ERRCODE = '22023';
  END IF;

  o_donnees := jsonb_build_object(
    'societe', public.document_societe(),
    'vierge', false,
    'modele', jsonb_build_object('code', m.code, 'version', m.version, 'nom', m.nom, 'famille', m.famille),
    'source', jsonb_build_object('type', o_source, 'id', coalesce(p_fiche, p_objet_id), 'etat', o_etat)
  ) || v_corps;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_donnees(text, integer, uuid, text, uuid, uuid, date, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_donnees(text, integer, uuid, text, uuid, uuid, date, date) TO service_role;

-- Emission : numero de la serie du modele, donnees figees, empreinte,
-- circuit fige, journal, notification du premier groupe.
CREATE OR REPLACE FUNCTION public.document_emettre(
  p_code text, p_version integer, p_donnees jsonb, p_site uuid, p_fiche uuid,
  p_objet_type text, p_objet_id uuid, p_du date, p_au date, p_motif text,
  p_base text DEFAULT NULL, p_version_document integer DEFAULT 1, p_original uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  v_base text; v_ref text; v_id uuid; v_hash text; v_etapes integer;
BEGIN
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_code AND version = p_version;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.documents_circuits c
                  WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.actif AND c.obligatoire) THEN
    RAISE EXCEPTION 'Circuit de visa non defini pour le modele % : definir_circuit_modele', m.code USING ERRCODE = '55000';
  END IF;
  v_base := coalesce(p_base, public.document_reference(m.code));
  v_ref := v_base || CASE WHEN p_version_document > 1 THEN '-V' || p_version_document ELSE '' END;
  v_hash := public.document_hash(p_donnees);

  INSERT INTO public.documents (document_number, document_type, title, reference_type, reference_id,
    modele_code, modele_version, famille, module, site_id, fiche_id, orientation, donnees, hash_contenu,
    genere_par, motif, reference_base, version_document, original_id, periode_du, periode_au)
  VALUES (v_ref, m.code, m.nom, p_objet_type, p_objet_id,
    m.code, m.version, m.famille, m.module, p_site, p_fiche, m.orientation, p_donnees, v_hash,
    auth.uid(), nullif(btrim(coalesce(p_motif, '')), ''), v_base, p_version_document, p_original, p_du, p_au)
  RETURNING id INTO v_id;

  INSERT INTO public.documents_etapes (document_id, ordre, groupe, role_requis, module_requis, libelle,
    type_etape, cachet, cachet_organisation, cachet_service, obligatoire, delai_heures)
  SELECT v_id, c.ordre, c.groupe, c.role_requis, coalesce(c.module_requis, m.module), c.libelle,
         c.type_etape, c.cachet, c.cachet_organisation, c.cachet_service, c.obligatoire, c.delai_heures
    FROM public.documents_circuits c
   WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.actif;
  GET DIAGNOSTICS v_etapes = ROW_COUNT;

  INSERT INTO public.documents_journal(document_id, action, apres, motif, auteur)
  VALUES (v_id, CASE WHEN p_original IS NULL THEN 'genere' ELSE 'corrige' END,
    jsonb_build_object('reference', v_ref, 'modele', m.code, 'version_modele', m.version, 'famille', m.famille,
      'version_document', p_version_document, 'original', p_original, 'etapes', v_etapes, 'hash', v_hash),
    p_motif, auth.uid());

  PERFORM public.document_notifier(v_id);

  RETURN jsonb_build_object('id', v_id, 'reference', v_ref, 'statut', 'genere', 'hash', v_hash,
    'version', p_version_document, 'famille', m.famille);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_emettre(text, integer, jsonb, uuid, uuid, text, uuid, date, date, text, text, integer, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_emettre(text, integer, jsonb, uuid, uuid, text, uuid, date, date, text, text, integer, uuid) TO service_role;

-- Etat de la source admis par le modele (parametre `etats_source`).
CREATE OR REPLACE FUNCTION public.document_verifier_etat_source(p_code text, p_version integer, p_source text, p_etat text)
RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE m public.documents_modeles; v_admis jsonb;
BEGIN
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_code AND version = p_version;
  v_admis := m.etats_source -> p_source;
  IF v_admis IS NOT NULL AND jsonb_typeof(v_admis) = 'array' AND NOT (v_admis ? coalesce(p_etat, '')) THEN
    RAISE EXCEPTION 'Source (%) a l''etat « % » : le document % (%) n''est pas autorise ; etats admis : %',
      p_source, coalesce(p_etat, 'inconnu'), m.code, m.famille,
      (SELECT string_agg(x, ', ') FROM jsonb_array_elements_text(v_admis) x) USING ERRCODE = '22023';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_verifier_etat_source(text, integer, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_verifier_etat_source(text, integer, text, text) TO service_role;

-- =====================================================================
-- 3. Generation
-- =====================================================================

-- Signature conservee pour le front. `p_vierge = true` est refuse : une
-- fiche vierge n'est pas un document.
CREATE OR REPLACE FUNCTION public.generer_document(
  p_modele text, p_fiche uuid DEFAULT NULL, p_objet_type text DEFAULT NULL,
  p_objet_id uuid DEFAULT NULL, p_motif text DEFAULT NULL, p_vierge boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  r record;
  v_type text; v_objet uuid; v_hash text; v_existant text;
BEGIN
  IF coalesce(p_vierge, false) THEN
    RAISE EXCEPTION 'Une fiche vierge n''est pas un document : imprimer la fiche numerotee du cycle (creer_fiche puis enregistrer_impression_fiches) ; gabarit de secours non numerote : tracer_impression_vierge'
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.has_module_write(m.module) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le module % requis pour generer ce document', m.module USING ERRCODE = '42501';
  END IF;
  IF m.periodique THEN
    RAISE EXCEPTION 'Le document % porte sur une periode : utiliser generer_document_periode', m.code USING ERRCODE = '22023';
  END IF;

  IF p_fiche IS NOT NULL THEN
    IF m.type_fiche IS NULL THEN
      RAISE EXCEPTION 'Le modele % ne se genere pas depuis une fiche', m.code USING ERRCODE = '22023';
    END IF;
    v_type := NULL; v_objet := NULL;
  ELSIF p_objet_type IS NOT NULL AND p_objet_id IS NOT NULL THEN
    IF m.objet_type IS NULL OR m.objet_type <> p_objet_type THEN
      RAISE EXCEPTION 'Le modele % ne se genere pas depuis un objet de type %', m.code, p_objet_type USING ERRCODE = '22023';
    END IF;
    v_type := p_objet_type; v_objet := p_objet_id;
  ELSE
    RAISE EXCEPTION 'Document sans source : indiquer la fiche ou l''objet du module (fiche vierge : fiche numerotee du cycle, enregistrer_impression_fiches)'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO r FROM public.document_donnees(m.code, m.version, p_fiche, v_type, v_objet, NULL, NULL, NULL);
  IF r.o_site IS NOT NULL AND NOT public.site_permis(r.o_site) THEN
    RAISE EXCEPTION 'Source hors de votre perimetre de site' USING ERRCODE = '42501';
  END IF;
  IF r.o_source = 'fiche' AND NOT public.has_module_view(public.fiche_module(m.type_fiche)) THEN
    RAISE EXCEPTION 'Droit de lecture sur le module de la fiche requis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.document_verifier_etat_source(m.code, m.version, r.o_source, r.o_etat);

  v_hash := public.document_hash(r.o_donnees);
  SELECT x.document_number INTO v_existant FROM public.documents x
   WHERE x.modele_code = m.code AND x.hash_contenu = v_hash AND x.statut NOT IN ('annule', 'remplace')
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Document identique deja emis (%) : reimprimer_document pour une copie, corriger_document pour une nouvelle version', v_existant
      USING ERRCODE = '23505';
  END IF;

  RETURN public.document_emettre(m.code, m.version, r.o_donnees, r.o_site, p_fiche, v_type, v_objet,
    NULL, NULL, p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text, boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.generer_document_periode(
  p_modele text, p_site uuid, p_du date, p_au date, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  r record;
  v_hash text; v_existant text;
BEGIN
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF NOT m.periodique THEN
    RAISE EXCEPTION 'Le document % ne porte pas sur une periode : utiliser generer_document', m.code USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(m.module) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le module % requis pour generer ce document', m.module USING ERRCODE = '42501';
  END IF;
  -- Sans site : reserve aux profils sans affectation de site (site_permis(NULL)).
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_du IS NULL OR p_au IS NULL OR p_du > p_au THEN
    RAISE EXCEPTION 'Periode invalide : dates de debut et de fin requises, dans l''ordre' USING ERRCODE = '22023';
  END IF;
  IF p_au > current_date THEN
    RAISE EXCEPTION 'Periode non echue : la date de fin depasse la date du jour' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO r FROM public.document_donnees(m.code, m.version, NULL, NULL, NULL, p_site, p_du, p_au);
  IF coalesce(r.o_nb, 0) = 0 THEN
    RAISE EXCEPTION 'Aucune donnee sur la periode du % au % : document % non genere',
      to_char(p_du, 'DD/MM/YYYY'), to_char(p_au, 'DD/MM/YYYY'), m.code USING ERRCODE = 'P0002';
  END IF;

  v_hash := public.document_hash(r.o_donnees);
  SELECT x.document_number INTO v_existant FROM public.documents x
   WHERE x.modele_code = m.code AND x.hash_contenu = v_hash AND x.statut NOT IN ('annule', 'remplace')
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Document identique deja emis (%) : reimprimer_document pour une copie', v_existant
      USING ERRCODE = '23505';
  END IF;

  RETURN public.document_emettre(m.code, m.version, r.o_donnees, p_site, NULL, 'periode', NULL,
    p_du, p_au, p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_document_periode(text, uuid, date, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_document_periode(text, uuid, date, date, text) TO authenticated;

-- Gabarit de secours, non numerote. La fiche vierge normale est une fiche
-- NUMEROTEE du cycle (D-089 : creer_fiche, enregistrer_impression_fiches).
-- Ici : impression journalisee, aucun numero, aucune ligne dans
-- `documents`, aucune notification, rien a signer.
CREATE OR REPLACE FUNCTION public.tracer_impression_vierge(
  p_modele text, p_site uuid DEFAULT NULL, p_nombre integer DEFAULT 1, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  v_id bigint;
  v_nombre integer := coalesce(p_nombre, 1);
BEGIN
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF m.famille = 'officiel' OR m.periodique THEN
    RAISE EXCEPTION 'Le document % ne s''imprime pas vierge : il se genere depuis les donnees du module', m.code
      USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(m.module) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le module % requis', m.module USING ERRCODE = '42501';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF v_nombre < 1 OR v_nombre > 500 THEN
    RAISE EXCEPTION 'Nombre d''exemplaires entre 1 et 500' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.documents_impressions(document_id, action, par, empreinte, modele_code, modele_version,
    site_id, nombre, motif)
  VALUES (NULL, 'impression_vierge', auth.uid(),
    public.document_hash(jsonb_build_object('modele', m.code, 'version', m.version, 'site', p_site,
      'nombre', v_nombre, 'par', auth.uid(), 'le', now())),
    m.code, m.version, p_site, v_nombre, nullif(btrim(coalesce(p_motif, '')), ''))
  RETURNING id INTO v_id;

  -- Meme forme que document_payload, pour le rendu imprimable.
  RETURN jsonb_build_object(
    'id', NULL, 'impression', v_id, 'reference', NULL, 'statut', 'vierge', 'famille', m.famille,
    'orientation', m.orientation, 'hash_contenu', NULL, 'hash_final', NULL, 'genere_le', now(),
    'nombre', v_nombre,
    'modele', jsonb_build_object('code', m.code, 'version', m.version, 'nom', m.nom,
      'objectif', m.objectif, 'sections', m.sections, 'type_fiche', m.type_fiche),
    'donnees', jsonb_build_object('vierge', true, 'societe', public.document_societe(), 'fiche', NULL, 'voyage', NULL,
      'site', (SELECT s.name FROM public.sites s WHERE s.id = p_site)),
    'circuit', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'ordre', c.ordre, 'groupe', c.groupe, 'libelle', c.libelle, 'role', c.role_requis,
        'type', c.type_etape, 'cachet', c.cachet, 'cachet_requis', c.cachet <> 'aucun',
        'obligatoire', c.obligatoire, 'etat', 'en_attente') ORDER BY c.groupe, c.ordre)
      FROM public.documents_circuits c
     WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.actif), '[]'::jsonb),
    'signatures', '[]'::jsonb, 'pieces', '[]'::jsonb);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.tracer_impression_vierge(text, uuid, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tracer_impression_vierge(text, uuid, integer, text) TO authenticated;

-- =====================================================================
-- 4. Lecture
-- =====================================================================

CREATE OR REPLACE FUNCTION public.document_payload(p_document uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE r jsonb;
BEGIN
  IF p_document IS NULL OR NOT public.document_permis(p_document) THEN
    RETURN NULL;
  END IF;
  SELECT jsonb_build_object(
    'id', d.id, 'reference', d.document_number, 'statut', d.statut, 'famille', d.famille,
    'reference_base', coalesce(d.reference_base, d.document_number), 'version', d.version_document,
    'original_id', d.original_id, 'remplace_par', d.remplace_par,
    'orientation', d.orientation, 'hash_contenu', d.hash_contenu, 'hash_final', d.hash_final,
    'motif', d.motif, 'genere_le', d.genere_le, 'module', d.module, 'site_id', d.site_id,
    'periode', CASE WHEN d.periode_du IS NULL THEN NULL
                    ELSE jsonb_build_object('debut', d.periode_du, 'fin', d.periode_au) END,
    'retour', CASE WHEN d.retour_le IS NULL THEN NULL
                   ELSE jsonb_build_object('piece', d.retour_piece, 'sha256', d.retour_sha256, 'le', d.retour_le,
                          'controle_le', d.controle_le) END,
    'annulation', CASE WHEN d.annule_le IS NULL THEN NULL
                       ELSE jsonb_build_object('le', d.annule_le, 'motif', d.motif_annulation) END,
    'copies', (SELECT count(*) FROM public.documents_impressions i
                WHERE i.document_id = d.id AND i.action = 'reimpression'),
    'modele', jsonb_build_object('code', d.modele_code, 'version', d.modele_version,
      'nom', m.nom, 'objectif', m.objectif, 'sections', m.sections, 'type_fiche', m.type_fiche),
    'donnees', d.donnees,
    'circuit', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'ordre', e.ordre, 'groupe', e.groupe, 'libelle', e.libelle, 'role', e.role_requis,
        'module', e.module_requis, 'type', e.type_etape, 'cachet', e.cachet,
        'cachet_requis', e.cachet <> 'aucun', 'obligatoire', e.obligatoire, 'delai_heures', e.delai_heures,
        'etat', coalesce((SELECT s.action FROM public.documents_signatures s
                           WHERE s.document_id = d.id AND s.ordre = e.ordre
                           ORDER BY s.le DESC, s.id LIMIT 1), 'en_attente'))
      ORDER BY e.groupe, e.ordre) FROM public.documents_etapes e
      WHERE e.document_id = d.id), '[]'::jsonb),
    'signatures', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'ordre', s.ordre, 'action', s.action, 'type_preuve', s.type_preuve,
        'signataire', pr.full_name, 'fonction', s.fonction, 'motif', s.motif,
        'cachet', s.cachet_id, 'par_delegation', s.delegation_id IS NOT NULL,
        'pour_le_compte_de', (SELECT t.full_name FROM public.profiles t WHERE t.id = s.pour_le_compte_de),
        'le', s.le) ORDER BY s.le)
      FROM public.documents_signatures s LEFT JOIN public.profiles pr ON pr.id = s.signataire
      WHERE s.document_id = d.id), '[]'::jsonb),
    'pieces', coalesce((SELECT jsonb_agg(jsonb_build_object('id', pj.id, 'nom', pj.nom, 'depose_le', pj.depose_le,
          'sha256', pj.sha256, 'retour', pj.id = d.retour_piece)
        ORDER BY pj.depose_le) FROM public.pieces_jointes pj
      WHERE pj.objet_type = 'document' AND pj.objet_id = d.id AND pj.annule_le IS NULL), '[]'::jsonb)
  ) INTO r
  FROM public.documents d
  JOIN public.documents_modeles m ON m.code = d.modele_code AND m.version = d.modele_version
  WHERE d.id = p_document;
  RETURN r;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_payload(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_payload(uuid) TO authenticated;

-- Recherche documentaire : une ligne par document, avec l'etape attendue.
CREATE OR REPLACE VIEW public.v_documents WITH (security_invoker = true) AS
SELECT d.id,
       d.document_number AS reference,
       coalesce(d.reference_base, d.document_number) AS reference_base,
       d.version_document,
       d.modele_code, d.modele_version, m.nom AS modele_nom,
       d.famille, d.module, d.site_id, s.name AS site,
       d.statut,
       d.reference_type AS objet_type, d.reference_id AS objet_id,
       d.fiche_id, f.numero AS fiche_numero,
       d.periode_du, d.periode_au,
       d.genere_le, d.genere_par, d.maj_le, d.retour_le, d.controle_le, d.archive_le, d.annule_le,
       d.original_id, d.remplace_par, d.hash_contenu, d.hash_final,
       e.ordre AS etape_ordre, e.libelle AS etape_en_attente, e.type_etape AS etape_type,
       e.role_requis AS role_attendu, e.cachet AS cachet_attendu
  FROM public.documents d
  LEFT JOIN public.documents_modeles m ON m.code = d.modele_code AND m.version = d.modele_version
  LEFT JOIN public.sites s ON s.id = d.site_id
  LEFT JOIN public.fiches_terrain f ON f.id = d.fiche_id
  LEFT JOIN LATERAL (
    SELECT x.ordre, x.libelle, x.type_etape, x.role_requis, x.cachet
      FROM public.documents_etapes x
     WHERE x.document_id = d.id AND d.statut IN ('genere', 'en_signature') AND x.obligatoire
       AND NOT EXISTS (SELECT 1 FROM public.documents_signatures sg
                        WHERE sg.document_id = d.id AND sg.ordre = x.ordre AND sg.action = 'signe')
     ORDER BY x.groupe, x.ordre LIMIT 1) e ON true;
REVOKE ALL ON public.v_documents FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_documents TO authenticated;
GRANT ALL ON public.v_documents TO service_role;

-- Version courante de chaque modele (la plus recente active).
CREATE OR REPLACE VIEW public.v_documents_modeles_courants WITH (security_invoker = true) AS
SELECT DISTINCT ON (m.code)
       m.code, m.version, m.nom, m.famille, m.module, m.orientation, m.objectif, m.sections,
       m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.actif
 ORDER BY m.code, m.version DESC;
REVOKE ALL ON public.v_documents_modeles_courants FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_documents_modeles_courants TO authenticated;
GRANT ALL ON public.v_documents_modeles_courants TO service_role;

-- =====================================================================
-- 5. Signature, visa, refus
-- =====================================================================

DROP FUNCTION IF EXISTS public.signer_document(uuid, text, text, text, uuid);
CREATE OR REPLACE FUNCTION public.signer_document(
  p_document uuid, p_action text DEFAULT 'signe', p_type_preuve text DEFAULT 'visa_interne',
  p_motif text DEFAULT NULL, p_cachet uuid DEFAULT NULL, p_preuve_piece uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents;
  e public.documents_etapes;
  p public.profiles;
  v_cachet public.documents_cachets;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_groupe integer; v_groupe_apres integer;
  v_trouve boolean := false; v_ok boolean;
  v_delegation uuid; v_delegant uuid;
  v_attendus text; v_hash text; v_statut text;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  SELECT * INTO p FROM public.profiles WHERE id = auth.uid() AND status = 'active';
  IF NOT FOUND THEN RAISE EXCEPTION 'Profil inconnu ou inactif' USING ERRCODE = '42501'; END IF;
  IF NOT public.document_permis(d.id) THEN
    RAISE EXCEPTION 'Document hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_action IS NULL OR p_action NOT IN ('signe', 'refuse', 'retour_correction') THEN
    RAISE EXCEPTION 'Action inconnue : signe, refuse ou retour_correction' USING ERRCODE = '22023';
  END IF;
  IF d.statut NOT IN ('genere', 'en_signature') THEN
    RAISE EXCEPTION 'Document non signable dans son etat %', d.statut USING ERRCODE = '22023';
  END IF;
  IF coalesce(d.donnees ->> 'vierge', 'false') = 'true' THEN
    RAISE EXCEPTION 'Fiche vierge : ce document ne se signe pas (annuler_document pour le retirer)' USING ERRCODE = '22023';
  END IF;

  -- Groupe en cours : le premier qui garde une etape obligatoire non signee.
  SELECT min(x.groupe) INTO v_groupe FROM public.documents_etapes x
   WHERE x.document_id = d.id AND x.obligatoire
     AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                      WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe');
  IF v_groupe IS NULL THEN
    RAISE EXCEPTION 'Aucune etape de signature en attente' USING ERRCODE = '22023';
  END IF;

  -- Etape ouverte que l'appelant peut tenir : role (ou delegation), droit de
  -- lecture du module, site. Les etapes d'un meme groupe sont paralleles.
  FOR e IN
    SELECT x.* FROM public.documents_etapes x
     WHERE x.document_id = d.id AND x.groupe <= v_groupe
       AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                        WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe')
     ORDER BY x.groupe, x.ordre
  LOOP
    SELECT a.permis, a.delegation, a.delegant INTO v_ok, v_delegation, v_delegant
      FROM public.document_acteur(e.role_requis, e.module_requis, d.site_id) a;
    IF v_ok THEN v_trouve := true; EXIT; END IF;
  END LOOP;
  IF NOT v_trouve THEN
    SELECT string_agg(DISTINCT x.role_requis, ', ') INTO v_attendus FROM public.documents_etapes x
     WHERE x.document_id = d.id AND x.groupe = v_groupe
       AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                        WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe');
    RAISE EXCEPTION 'Etape reservee au role % (role ou delegation en cours, droit de lecture du module et site requis)', v_attendus
      USING ERRCODE = '42501';
  END IF;

  IF p_action IN ('refuse', 'retour_correction') THEN
    IF v_motif IS NULL THEN
      RAISE EXCEPTION 'Motif obligatoire pour refuser ou renvoyer' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.documents_signatures(document_id, ordre, role_attendu, type_etape, action,
      type_preuve, signataire, fonction, motif, delegation_id, pour_le_compte_de)
    VALUES (d.id, e.ordre, e.role_requis, e.type_etape, p_action, 'visa_interne', p.id, p.role::text, v_motif,
      v_delegation, v_delegant);
    UPDATE public.documents SET statut = 'a_corriger', maj_le = now() WHERE id = d.id;
    INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
    VALUES (d.id, p_action, jsonb_build_object('statut', d.statut),
      jsonb_build_object('statut', 'a_corriger', 'etape', e.ordre, 'role', e.role_requis), v_motif, p.id);
    RETURN public.document_payload(d.id);
  END IF;

  -- Separation des taches, sans exception pour l'administrateur.
  IF d.genere_par = p.id THEN
    RAISE EXCEPTION 'Separation des taches : l''auteur du document ne le signe pas' USING ERRCODE = '42501';
  END IF;
  IF v_delegant IS NOT NULL AND v_delegant = d.genere_par THEN
    RAISE EXCEPTION 'Separation des taches : le delegant est l''auteur du document' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM public.documents_signatures s
              WHERE s.document_id = d.id AND s.action = 'signe'
                AND (s.signataire IN (p.id, v_delegant) OR s.pour_le_compte_de IN (p.id, v_delegant))) THEN
    RAISE EXCEPTION 'Separation des taches : une meme personne ne tient pas deux etapes du meme document' USING ERRCODE = '42501';
  END IF;

  -- Type de preuve : chaque nature reste distincte.
  IF p_type_preuve = 'signature_electronique_qualifiee' THEN
    RAISE EXCEPTION 'Signature electronique qualifiee indisponible : aucun prestataire integre' USING ERRCODE = '0A000';
  END IF;
  IF p_type_preuve IS NULL OR p_type_preuve NOT IN ('visa_interne', 'signature_electronique_interne',
      'signature_manuscrite_papier', 'cachet_physique', 'cachet_electronique', 'image_signature') THEN
    RAISE EXCEPTION 'Type de preuve inconnu' USING ERRCODE = '22023';
  END IF;
  IF e.type_etape = 'visa' AND p_type_preuve NOT IN ('visa_interne', 'signature_manuscrite_papier',
      'cachet_physique', 'cachet_electronique') THEN
    RAISE EXCEPTION 'Preuve % non admise pour un visa', p_type_preuve USING ERRCODE = '22023';
  END IF;
  IF e.type_etape = 'signature' AND p_type_preuve NOT IN ('signature_electronique_interne',
      'signature_manuscrite_papier', 'image_signature') THEN
    RAISE EXCEPTION 'Une etape de signature exige une signature electronique interne, une signature manuscrite sur papier ou une image de signature : un visa ou un cachet seul ne signe pas'
      USING ERRCODE = '22023';
  END IF;
  IF p_type_preuve = 'image_signature' AND d.famille = 'officiel' THEN
    RAISE EXCEPTION 'Une image de signature ne signe pas un document officiel' USING ERRCODE = '22023';
  END IF;
  IF p_type_preuve = 'image_signature' AND p_preuve_piece IS NULL THEN
    RAISE EXCEPTION 'Image de signature : piece jointe au document requise' USING ERRCODE = '22023';
  END IF;
  IF p_preuve_piece IS NOT NULL AND p_type_preuve IN ('visa_interne', 'signature_electronique_interne', 'cachet_electronique') THEN
    RAISE EXCEPTION 'Une image ou un scan n''est jamais enregistre comme signature ou cachet electronique' USING ERRCODE = '22023';
  END IF;
  IF p_preuve_piece IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pieces_jointes pj
      WHERE pj.id = p_preuve_piece AND pj.objet_type = 'document' AND pj.objet_id = d.id AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Piece de preuve absente de ce document' USING ERRCODE = '22023';
  END IF;
  IF (p_type_preuve = 'cachet_physique' AND e.cachet <> 'physique')
     OR (p_type_preuve = 'cachet_electronique' AND e.cachet <> 'electronique_interne') THEN
    RAISE EXCEPTION 'Cette etape ne prevoit pas ce type de cachet' USING ERRCODE = '22023';
  END IF;

  -- Cachet : registre, type, responsable habilite (ou son delegataire),
  -- validite, types de documents, organisation et service.
  IF e.cachet = 'aucun' THEN
    IF p_cachet IS NOT NULL THEN
      RAISE EXCEPTION 'Aucun cachet prevu a cette etape' USING ERRCODE = '22023';
    END IF;
  ELSE
    IF p_cachet IS NULL THEN
      RAISE EXCEPTION 'Cachet obligatoire pour cette etape' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_cachet FROM public.documents_cachets WHERE id = p_cachet AND actif;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Cachet inactif ou inconnu' USING ERRCODE = '22023';
    END IF;
    IF v_cachet.type_cachet <> e.cachet THEN
      RAISE EXCEPTION 'Cachet de type % attendu a cette etape', e.cachet USING ERRCODE = '22023';
    END IF;
    IF v_cachet.responsable IS DISTINCT FROM p.id
       AND NOT (v_delegant IS NOT NULL AND v_cachet.responsable = v_delegant) THEN
      RAISE EXCEPTION 'Cachet reserve a son responsable habilite ou a son delegataire' USING ERRCODE = '42501';
    END IF;
    IF v_cachet.valide_du > current_date OR (v_cachet.valide_au IS NOT NULL AND v_cachet.valide_au < current_date) THEN
      RAISE EXCEPTION 'Cachet hors periode de validite' USING ERRCODE = '22023';
    END IF;
    IF NOT (d.modele_code = ANY (v_cachet.types_documents)) THEN
      RAISE EXCEPTION 'Cachet non autorise pour ce type de document' USING ERRCODE = '42501';
    END IF;
    IF e.cachet_organisation IS NOT NULL
       AND lower(btrim(v_cachet.organisation)) <> lower(btrim(e.cachet_organisation)) THEN
      RAISE EXCEPTION 'Cachet d''une autre organisation que celle attendue a cette etape' USING ERRCODE = '42501';
    END IF;
    IF e.cachet_service IS NOT NULL
       AND lower(btrim(coalesce(v_cachet.service, ''))) <> lower(btrim(e.cachet_service)) THEN
      RAISE EXCEPTION 'Cachet d''un autre service que celui attendu a cette etape' USING ERRCODE = '42501';
    END IF;
    INSERT INTO public.documents_cachets_utilisation(cachet_id, document_id, utilise_par, empreinte, ordre,
      type_cachet, pour_le_compte_de)
    VALUES (v_cachet.id, d.id, p.id,
      public.document_hash(jsonb_build_object('document', d.id, 'cachet', v_cachet.id, 'par', p.id, 'le', now())),
      e.ordre, v_cachet.type_cachet, v_delegant);
  END IF;

  -- Preuve interne : compte authentifie, horodatage, empreinte du contenu.
  v_hash := public.document_hash(jsonb_build_object('document', d.id, 'ordre', e.ordre,
    'hash_contenu', d.hash_contenu, 'signataire', p.id, 'pour_le_compte_de', v_delegant,
    'type_preuve', p_type_preuve, 'action', 'signe', 'le', now()));
  INSERT INTO public.documents_signatures(document_id, ordre, role_attendu, type_etape, action,
    type_preuve, signataire, fonction, motif, cachet_id, preuve_piece, hash, delegation_id, pour_le_compte_de, officiel)
  VALUES (d.id, e.ordre, e.role_requis, e.type_etape, 'signe', p_type_preuve, p.id, p.role::text, v_motif,
    CASE WHEN e.cachet = 'aucun' THEN NULL ELSE p_cachet END, p_preuve_piece, v_hash,
    v_delegation, v_delegant, d.famille = 'officiel');

  SELECT min(x.groupe) INTO v_groupe_apres FROM public.documents_etapes x
   WHERE x.document_id = d.id AND x.obligatoire
     AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                      WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe');
  IF v_groupe_apres IS NULL THEN
    v_statut := CASE WHEN public.document_retour_requis(d.id) THEN 'attente_retour' ELSE 'signe' END;
    UPDATE public.documents
       SET statut = v_statut,
           hash_final = public.document_hash(jsonb_build_object('hash_contenu', d.hash_contenu,
             'signatures', (SELECT jsonb_agg(jsonb_build_object('ordre', s.ordre, 'hash', s.hash) ORDER BY s.ordre)
                              FROM public.documents_signatures s
                             WHERE s.document_id = d.id AND s.action = 'signe'))),
           maj_le = now()
     WHERE id = d.id;
  ELSE
    v_statut := 'en_signature';
    UPDATE public.documents SET statut = v_statut, maj_le = now() WHERE id = d.id;
    IF v_groupe_apres > v_groupe THEN
      PERFORM public.document_notifier(d.id);
    END IF;
  END IF;

  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'signature', jsonb_build_object('statut', d.statut),
    jsonb_build_object('statut', v_statut, 'etape', e.ordre, 'role', e.role_requis, 'type_preuve', p_type_preuve,
      'delegation', v_delegation, 'cachet', CASE WHEN e.cachet = 'aucun' THEN NULL ELSE p_cachet END),
    v_motif, p.id);

  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.signer_document(uuid, text, text, text, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.signer_document(uuid, text, text, text, uuid, uuid) TO authenticated;

-- =====================================================================
-- 6. Retour, controle, archivage, correction, annulation, copie
-- =====================================================================

CREATE OR REPLACE FUNCTION public.rattacher_document_signe(p_document uuid, p_piece uuid, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; pj public.pieces_jointes;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.document_ecriture_permise(d.module, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  IF d.statut NOT IN ('attente_retour', 'signe') THEN
    RAISE EXCEPTION 'Le retour ne se rattache qu''a un document signe ou en attente de retour (etat actuel : %)', d.statut
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO pj FROM public.pieces_jointes
   WHERE id = p_piece AND objet_type = 'document' AND objet_id = d.id AND annule_le IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Piece jointe au document requise' USING ERRCODE = '22023';
  END IF;
  IF pj.statut <> 'deposee' THEN
    RAISE EXCEPTION 'Fichier non confirme par le stockage : deposer puis confirmer la piece' USING ERRCODE = '22023';
  END IF;
  IF pj.sha256 IS NULL THEN
    RAISE EXCEPTION 'Empreinte SHA-256 de la piece requise' USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents
     SET statut = 'retourne', retour_piece = pj.id, retour_sha256 = pj.sha256,
         retour_par = auth.uid(), retour_le = now(), maj_le = now()
   WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'retour_recu', jsonb_build_object('statut', d.statut),
    jsonb_build_object('statut', 'retourne', 'piece', pj.id, 'sha256', pj.sha256, 'hash_final', d.hash_final),
    p_motif, auth.uid());
  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rattacher_document_signe(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rattacher_document_signe(uuid, uuid, text) TO authenticated;

-- Controle du retour : droit d'ecriture du module et site ; celui qui a
-- rattache le retour ne le controle pas. Aucun role en dur.
CREATE OR REPLACE FUNCTION public.controler_document_retourne(p_document uuid, p_conforme boolean, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; v_motif text := nullif(btrim(coalesce(p_motif, '')), ''); v_vers text;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.document_ecriture_permise(d.module, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  IF d.statut <> 'retourne' THEN
    RAISE EXCEPTION 'Seul un document retourne se controle (etat actuel : %)', d.statut USING ERRCODE = '22023';
  END IF;
  IF p_conforme IS NULL THEN
    RAISE EXCEPTION 'Resultat du controle obligatoire' USING ERRCODE = '22023';
  END IF;
  IF d.retour_par = auth.uid() THEN
    RAISE EXCEPTION 'Separation des taches : celui qui rattache le retour ne le controle pas' USING ERRCODE = '42501';
  END IF;
  IF NOT p_conforme AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif obligatoire si le retour est non conforme' USING ERRCODE = '22023';
  END IF;
  v_vers := CASE WHEN p_conforme THEN 'controle' ELSE 'a_corriger' END;
  UPDATE public.documents
     SET statut = v_vers, controle_par = auth.uid(), controle_le = now(), maj_le = now()
   WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, CASE WHEN p_conforme THEN 'controle_conforme' ELSE 'controle_refuse' END,
    jsonb_build_object('statut', 'retourne'), jsonb_build_object('statut', v_vers, 'piece', d.retour_piece),
    v_motif, auth.uid());
  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.controler_document_retourne(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.controler_document_retourne(uuid, boolean, text) TO authenticated;

-- Archivage : document controle, ou document signe quand aucun retour de
-- papier n'est exige. Jamais avant le retour signe, cachete et controle.
CREATE OR REPLACE FUNCTION public.archiver_document(p_document uuid, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.document_ecriture_permise(d.module, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  IF d.statut = 'attente_retour' THEN
    RAISE EXCEPTION 'Retour du document signe et cachete requis avant archivage' USING ERRCODE = '22023';
  ELSIF d.statut = 'retourne' THEN
    RAISE EXCEPTION 'Document retourne non controle : controle conforme requis avant archivage' USING ERRCODE = '22023';
  ELSIF d.statut = 'signe' THEN
    IF public.document_retour_requis(d.id) THEN
      RAISE EXCEPTION 'Retour du document signe et cachete requis avant archivage' USING ERRCODE = '22023';
    END IF;
  ELSIF d.statut <> 'controle' THEN
    RAISE EXCEPTION 'Un document a l''etat % ne s''archive pas', d.statut USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents SET statut = 'archive', archive_par = auth.uid(), archive_le = now(), maj_le = now()
   WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'archive', jsonb_build_object('statut', d.statut),
    jsonb_build_object('statut', 'archive', 'hash_contenu', d.hash_contenu, 'hash_final', d.hash_final,
      'retour_sha256', d.retour_sha256), p_motif, auth.uid());
  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.archiver_document(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.archiver_document(uuid, text) TO authenticated;

-- Sortie de l'etat a_corriger : version suivante (meme reference, suffixe
-- -Vn), donnees relues dans le module, circuit repris au debut. L'ancienne
-- version passe « remplace » ; ses signatures et son empreinte restent.
CREATE OR REPLACE FUNCTION public.corriger_document(p_document uuid, p_motif text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents;
  m public.documents_modeles;
  r record;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_nouveau jsonb;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.document_ecriture_permise(d.module, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  IF d.statut <> 'a_corriger' THEN
    RAISE EXCEPTION 'Seul un document a corriger recoit une nouvelle version (etat actuel : %)', d.statut USING ERRCODE = '22023';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif de correction obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = d.modele_code AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inactif : annuler_document' USING ERRCODE = '22023';
  END IF;
  IF NOT m.periodique AND d.fiche_id IS NULL AND d.reference_id IS NULL THEN
    RAISE EXCEPTION 'Document sans source : il ne se corrige pas, il s''annule (annuler_document)' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO r FROM public.document_donnees(m.code, m.version, d.fiche_id,
    CASE WHEN d.fiche_id IS NULL AND NOT m.periodique THEN d.reference_type END,
    CASE WHEN d.fiche_id IS NULL AND NOT m.periodique THEN d.reference_id END,
    d.site_id, d.periode_du, d.periode_au);
  IF coalesce(r.o_nb, 0) = 0 AND m.periodique THEN
    RAISE EXCEPTION 'Aucune donnee sur la periode : document non regenere' USING ERRCODE = 'P0002';
  END IF;
  PERFORM public.document_verifier_etat_source(m.code, m.version, r.o_source, r.o_etat);

  v_nouveau := public.document_emettre(m.code, m.version, r.o_donnees, d.site_id, d.fiche_id,
    d.reference_type, d.reference_id, d.periode_du, d.periode_au, v_motif,
    coalesce(d.reference_base, d.document_number), d.version_document + 1, d.id);

  UPDATE public.documents SET statut = 'remplace', remplace_par = (v_nouveau ->> 'id')::uuid, maj_le = now()
   WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'remplace', jsonb_build_object('statut', 'a_corriger'),
    jsonb_build_object('statut', 'remplace', 'par', v_nouveau ->> 'id', 'reference', v_nouveau ->> 'reference'),
    v_motif, auth.uid());
  RETURN v_nouveau || jsonb_build_object('original_id', d.id, 'remplace', d.document_number);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.corriger_document(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.corriger_document(uuid, text) TO authenticated;

-- Annulation motivee. Avant toute signature : droit d'ecriture du module.
-- Des qu'une etape est signee : seul le titulaire (ou delegataire) de la
-- derniere etape du circuit annule. La ligne et ses traces restent.
CREATE OR REPLACE FUNCTION public.annuler_document(p_document uuid, p_motif text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents;
  e public.documents_etapes;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_ok boolean := false;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF d.statut IN ('archive', 'remplace', 'annule') THEN
    RAISE EXCEPTION 'Un document a l''etat % ne s''annule pas', d.statut USING ERRCODE = '22023';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif d''annulation obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.documents_signatures s WHERE s.document_id = d.id AND s.action = 'signe') THEN
    FOR e IN SELECT x.* FROM public.documents_etapes x
              WHERE x.document_id = d.id
                AND x.groupe = (SELECT max(y.groupe) FROM public.documents_etapes y WHERE y.document_id = d.id)
    LOOP
      SELECT a.permis INTO v_ok FROM public.document_acteur(e.role_requis, e.module_requis, d.site_id) a;
      EXIT WHEN v_ok;
    END LOOP;
    IF NOT coalesce(v_ok, false) THEN
      RAISE EXCEPTION 'Document deja signe : annulation reservee au titulaire de la derniere etape du circuit' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.document_ecriture_permise(d.module, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  UPDATE public.documents
     SET statut = 'annule', annule_par = auth.uid(), annule_le = now(), motif_annulation = v_motif, maj_le = now()
   WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'annule', jsonb_build_object('statut', d.statut), jsonb_build_object('statut', 'annule'), v_motif, auth.uid());
  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.annuler_document(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.annuler_document(uuid, text) TO authenticated;

-- Reimpression : copie identifiee du MEME document (meme reference,
-- « COPIE n° x », motif obligatoire). Aucun nouveau document, rien a signer.
CREATE OR REPLACE FUNCTION public.reimprimer_document(p_document uuid, p_motif text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; v_motif text := nullif(btrim(coalesce(p_motif, '')), ''); v_no integer;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.document_ecriture_permise(d.module, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  IF d.statut IN ('annule', 'remplace') THEN
    RAISE EXCEPTION 'Un document a l''etat % ne se reimprime pas', d.statut USING ERRCODE = '22023';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif de reimpression obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  SELECT coalesce(max(i.copie_no), 0) + 1 INTO v_no FROM public.documents_impressions i
   WHERE i.document_id = d.id AND i.action = 'reimpression';
  INSERT INTO public.documents_impressions(document_id, action, par, empreinte, modele_code, modele_version,
    site_id, copie_no, motif)
  VALUES (d.id, 'reimpression', auth.uid(),
    public.document_hash(jsonb_build_object('document', d.id, 'copie', v_no, 'hash', coalesce(d.hash_final, d.hash_contenu),
      'par', auth.uid(), 'le', now())),
    d.modele_code, d.modele_version, d.site_id, v_no, v_motif);
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'reimpression', jsonb_build_object('statut', d.statut),
    jsonb_build_object('copie', v_no, 'reference', d.document_number), v_motif, auth.uid());
  RETURN jsonb_build_object('id', d.id, 'reference', d.document_number, 'statut', d.statut,
    'copie', v_no, 'mention', 'COPIE n° ' || v_no);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.reimprimer_document(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reimprimer_document(uuid, text) TO authenticated;

-- Journal des impressions et des telechargements de l'original.
CREATE OR REPLACE FUNCTION public.journaliser_document(p_document uuid, p_action text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents;
BEGIN
  IF p_action IS NULL OR p_action NOT IN ('impression', 'telechargement') THEN
    RAISE EXCEPTION 'Action inconnue : impression ou telechargement' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND OR NOT public.document_permis(p_document) THEN
    RAISE EXCEPTION 'Document hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.documents_impressions(document_id, action, par, empreinte, modele_code, modele_version, site_id)
  VALUES (d.id, p_action, auth.uid(),
    public.document_hash(jsonb_build_object('document', d.id, 'action', p_action, 'statut', d.statut,
      'hash', coalesce(d.hash_final, d.hash_contenu), 'par', auth.uid(), 'le', now())),
    d.modele_code, d.modele_version, d.site_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.journaliser_document(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.journaliser_document(uuid, text) TO authenticated;

-- =====================================================================
-- 7. Circuits parametrables
-- =====================================================================

CREATE OR REPLACE FUNCTION public.definir_circuit_modele(
  p_modele text, p_ordre integer, p_role text, p_libelle text, p_type_etape text, p_motif text,
  p_groupe integer DEFAULT NULL, p_obligatoire boolean DEFAULT true, p_cachet text DEFAULT 'aucun',
  p_delai_heures integer DEFAULT NULL, p_module_requis text DEFAULT NULL,
  p_cachet_organisation text DEFAULT NULL, p_cachet_service text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  v_avant jsonb; v_apres jsonb;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_libelle text := nullif(btrim(coalesce(p_libelle, '')), '');
  v_cachet text := coalesce(p_cachet, 'aucun');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Parametrage des circuits reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF p_ordre IS NULL OR p_ordre < 1 OR coalesce(p_groupe, p_ordre) < 1 THEN
    RAISE EXCEPTION 'Ordre et groupe strictement positifs' USING ERRCODE = '22023';
  END IF;
  IF p_role IS NULL OR NOT (p_role = ANY (enum_range(NULL::public.user_role)::text[])) THEN
    RAISE EXCEPTION 'Role inconnu : %', coalesce(p_role, 'aucun') USING ERRCODE = '22023';
  END IF;
  IF v_libelle IS NULL THEN
    RAISE EXCEPTION 'Libelle de l''etape obligatoire' USING ERRCODE = '22023';
  END IF;
  IF p_type_etape IS NULL OR p_type_etape NOT IN ('visa', 'signature') THEN
    RAISE EXCEPTION 'Type d''etape : visa ou signature' USING ERRCODE = '22023';
  END IF;
  IF v_cachet NOT IN ('aucun', 'electronique_interne', 'physique') THEN
    RAISE EXCEPTION 'Cachet : aucun, electronique_interne ou physique' USING ERRCODE = '22023';
  END IF;
  IF p_delai_heures IS NOT NULL AND p_delai_heures < 1 THEN
    RAISE EXCEPTION 'Delai en heures strictement positif' USING ERRCODE = '22023';
  END IF;
  IF p_module_requis IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.role_permissions rp WHERE rp.module = p_module_requis) THEN
    RAISE EXCEPTION 'Module inconnu : %', p_module_requis USING ERRCODE = '22023';
  END IF;

  SELECT to_jsonb(c) INTO v_avant FROM public.documents_circuits c
   WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.ordre = p_ordre;

  INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
    type_etape, cachet_requis, cachet, obligatoire, delai_heures, module_requis, cachet_organisation,
    cachet_service, actif, modifie_par, modifie_le)
  VALUES (m.code, m.version, p_ordre, coalesce(p_groupe, p_ordre), p_role, v_libelle,
    p_type_etape, v_cachet <> 'aucun', v_cachet, coalesce(p_obligatoire, true), p_delai_heures, p_module_requis,
    nullif(btrim(coalesce(p_cachet_organisation, '')), ''), nullif(btrim(coalesce(p_cachet_service, '')), ''),
    true, auth.uid(), now())
  ON CONFLICT (modele_code, modele_version, ordre) DO UPDATE
    SET groupe = EXCLUDED.groupe, role_requis = EXCLUDED.role_requis, libelle = EXCLUDED.libelle,
        type_etape = EXCLUDED.type_etape, cachet_requis = EXCLUDED.cachet_requis, cachet = EXCLUDED.cachet,
        obligatoire = EXCLUDED.obligatoire, delai_heures = EXCLUDED.delai_heures,
        module_requis = EXCLUDED.module_requis, cachet_organisation = EXCLUDED.cachet_organisation,
        cachet_service = EXCLUDED.cachet_service, actif = true,
        modifie_par = EXCLUDED.modifie_par, modifie_le = EXCLUDED.modifie_le;

  IF NOT EXISTS (SELECT 1 FROM public.documents_circuits c
                  WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.actif AND c.obligatoire) THEN
    RAISE EXCEPTION 'Un circuit garde au moins une etape obligatoire' USING ERRCODE = '22023';
  END IF;

  SELECT to_jsonb(c) INTO v_apres FROM public.documents_circuits c
   WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.ordre = p_ordre;
  INSERT INTO public.documents_circuits_journal(modele_code, modele_version, ordre, action, avant, apres, motif, auteur)
  VALUES (m.code, m.version, p_ordre, 'definir', v_avant, v_apres, v_motif, auth.uid());
  RETURN v_apres;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_circuit_modele(text, integer, text, text, text, text, integer, boolean, text, integer, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_circuit_modele(text, integer, text, text, text, text, integer, boolean, text, integer, text, text, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.retirer_etape_circuit(p_modele text, p_ordre integer, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  v_avant jsonb;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Parametrage des circuits reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  SELECT to_jsonb(c) INTO v_avant FROM public.documents_circuits c
   WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.ordre = p_ordre AND c.actif;
  IF v_avant IS NULL THEN
    RAISE EXCEPTION 'Etape inconnue ou deja retiree' USING ERRCODE = 'P0002';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.documents_circuits c
                  WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.actif AND c.obligatoire
                    AND c.ordre <> p_ordre) THEN
    RAISE EXCEPTION 'Un circuit garde au moins une etape obligatoire' USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents_circuits SET actif = false, modifie_par = auth.uid(), modifie_le = now()
   WHERE modele_code = m.code AND modele_version = m.version AND ordre = p_ordre;
  INSERT INTO public.documents_circuits_journal(modele_code, modele_version, ordre, action, avant, apres, motif, auteur)
  VALUES (m.code, m.version, p_ordre, 'retirer', v_avant, v_avant || jsonb_build_object('actif', false), v_motif, auth.uid());
END;
$$;
REVOKE EXECUTE ON FUNCTION public.retirer_etape_circuit(text, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.retirer_etape_circuit(text, integer, text) TO authenticated;

-- =====================================================================
-- 8. Cachets et delegations
-- =====================================================================

DROP FUNCTION IF EXISTS public.enregistrer_cachet(text, text, uuid, text[], date, date, uuid, text);
CREATE OR REPLACE FUNCTION public.enregistrer_cachet(
  p_libelle text, p_service text, p_responsable uuid, p_types text[] DEFAULT '{}',
  p_valide_du date DEFAULT current_date, p_valide_au date DEFAULT NULL,
  p_piece uuid DEFAULT NULL, p_empreinte text DEFAULT NULL,
  p_organisation text DEFAULT NULL, p_type text DEFAULT 'physique'
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id uuid;
  v_libelle text := nullif(btrim(coalesce(p_libelle, '')), '');
  v_organisation text := nullif(btrim(coalesce(p_organisation, '')), '');
  v_inconnu text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Registre des cachets reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_libelle IS NULL THEN
    RAISE EXCEPTION 'Libelle du cachet obligatoire' USING ERRCODE = '22023';
  END IF;
  IF p_responsable IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = p_responsable AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Responsable habilite actif obligatoire' USING ERRCODE = '22023';
  END IF;
  IF coalesce(p_type, 'physique') NOT IN ('physique', 'electronique_interne') THEN
    RAISE EXCEPTION 'Type de cachet : physique ou electronique_interne' USING ERRCODE = '22023';
  END IF;
  IF coalesce(cardinality(p_types), 0) = 0 THEN
    RAISE EXCEPTION 'Types de documents autorises obligatoires (codes de modeles)' USING ERRCODE = '22023';
  END IF;
  SELECT string_agg(x, ', ') INTO v_inconnu FROM unnest(p_types) x
   WHERE NOT EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = x);
  IF v_inconnu IS NOT NULL THEN
    RAISE EXCEPTION 'Modele(s) documentaire(s) inconnu(s) : %', v_inconnu USING ERRCODE = '22023';
  END IF;
  IF p_valide_au IS NOT NULL AND p_valide_au < coalesce(p_valide_du, current_date) THEN
    RAISE EXCEPTION 'Periode de validite inversee' USING ERRCODE = '22023';
  END IF;
  -- Organisation : celle saisie, sinon la raison sociale de la fiche societe.
  v_organisation := coalesce(v_organisation,
    (SELECT s.raison_sociale FROM public.societe s ORDER BY s.modifie_le DESC NULLS LAST LIMIT 1));
  IF v_organisation IS NULL THEN
    RAISE EXCEPTION 'Organisation du cachet obligatoire (fiche societe non renseignee)' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.documents_cachets(libelle, organisation, service, responsable, types_documents,
    valide_du, valide_au, piece_id, empreinte, cree_par, type_cachet)
  VALUES (v_libelle, v_organisation, nullif(btrim(coalesce(p_service, '')), ''), p_responsable, p_types,
    coalesce(p_valide_du, current_date), p_valide_au, p_piece, p_empreinte, auth.uid(), coalesce(p_type, 'physique'))
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_cachet(text, text, uuid, text[], date, date, uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_cachet(text, text, uuid, text[], date, date, uuid, text, text, text) TO authenticated;

-- Delegation : creee par l'administrateur, jamais a son propre profit ; le
-- delegant est le titulaire designe (ou le seul titulaire actif du role).
DROP FUNCTION IF EXISTS public.deleguer_signature(uuid, text, date, date, text);
CREATE OR REPLACE FUNCTION public.deleguer_signature(
  p_delegataire uuid, p_role text, p_du date, p_au date, p_motif text, p_delegant uuid DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id uuid; v_delegant uuid; v_nb integer;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Delegation reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_delegataire = auth.uid() THEN
    RAISE EXCEPTION 'Separation des taches : on ne se delegue pas une signature a soi-meme' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL OR p_au IS NULL OR p_du IS NULL THEN
    RAISE EXCEPTION 'Motif, date de debut et date de fin obligatoires' USING ERRCODE = '22023';
  END IF;
  IF p_du > p_au THEN
    RAISE EXCEPTION 'Periode de delegation inversee' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_delegataire AND status = 'active') THEN
    RAISE EXCEPTION 'Delegataire inconnu ou inactif' USING ERRCODE = '22023';
  END IF;
  IF p_delegant IS NOT NULL THEN
    SELECT pr.id INTO v_delegant FROM public.profiles pr
     WHERE pr.id = p_delegant AND pr.role::text = p_role AND pr.status = 'active';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Le delegant designe n''est pas un titulaire actif du role %', p_role USING ERRCODE = '22023';
    END IF;
  ELSE
    SELECT count(*), min(pr.id::text)::uuid INTO v_nb, v_delegant FROM public.profiles pr
     WHERE pr.role::text = p_role AND pr.status = 'active';
    IF v_nb = 0 THEN
      RAISE EXCEPTION 'Aucun titulaire actif pour ce role' USING ERRCODE = '22023';
    ELSIF v_nb > 1 THEN
      RAISE EXCEPTION 'Plusieurs titulaires actifs du role % : designer le delegant', p_role USING ERRCODE = '22023';
    END IF;
  END IF;
  IF v_delegant = p_delegataire THEN
    RAISE EXCEPTION 'Le delegataire est deja titulaire du role' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.documents_delegations(delegant, delegataire, role_delegue, du, au, motif, cree_par)
  VALUES (v_delegant, p_delegataire, p_role, p_du, p_au, v_motif, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.deleguer_signature(uuid, text, date, date, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.deleguer_signature(uuid, text, date, date, text, uuid) TO authenticated;

-- Image du cachet : lisible par son responsable habilite et par
-- l'administrateur seulement (reprise a l'identique des autres types).
CREATE OR REPLACE FUNCTION public.piece_objet_lisible(p_objet_type text, p_objet_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF p_objet_type = 'voyage' THEN
    RETURN (public.has_module_view('trips') OR public.is_admin()) AND public.voyage_permis(p_objet_id)
       AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id = p_objet_id);
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.tickets_pesee_cbg k WHERE k.id = p_objet_id AND public.voyage_permis(k.trip_id));
  ELSIF p_objet_type = 'releve_compteur' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('contracts'))
       AND EXISTS (SELECT 1 FROM public.releves_compteur r WHERE r.id = p_objet_id AND public.vehicule_permis(r.vehicle_id));
  ELSIF p_objet_type = 'releve_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.releves_cbg r WHERE r.id = p_objet_id AND public.site_permis(r.site_id));
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    RETURN (public.has_module_view('fuel') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id AND public.site_permis(l.site_id));
  ELSIF p_objet_type = 'document' THEN
    RETURN public.document_permis(p_objet_id);
  ELSIF p_objet_type = 'pneu' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.tires t WHERE t.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_inspection' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_inspections d JOIN public.tires t ON t.id = d.tire_id
                    WHERE d.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_intervention' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_interventions i JOIN public.tires t ON t.id = i.tire_id
                    WHERE i.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'cachet' THEN
    RETURN public.is_admin()
        OR EXISTS (SELECT 1 FROM public.documents_cachets c WHERE c.id = p_objet_id AND c.responsable = auth.uid());
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;

-- =====================================================================
-- 9. Modeles version 2 et circuits initiaux
-- =====================================================================
-- Valeurs initiales A CONFIRMER par le proprietaire (D-137) : elles se
-- modifient par definir_circuit_modele / retirer_etape_circuit. La version 1
-- n'est pas touchee ; les documents deja emis restent sur elle.

-- 9.1 Fiches du catalogue : famille reelle et gabarit depuis le catalogue.
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT c.code, 2, c.nom, x.famille, c.module_proprietaire,
       CASE WHEN x.grille IS NOT NULL THEN 'paysage' ELSE coalesce(m1.orientation, 'portrait') END,
       c.objectif,
       jsonb_build_array(
         jsonb_build_object('type', 'entete',
           'champs', jsonb_build_array('reference', 'fiche', 'date', 'site', 'poste', 'engin', 'chauffeur', 'agent')),
         jsonb_build_object('type', 'champs', 'source', 'fiches_catalogue', 'champs', c.champs))
       || CASE WHEN x.grille IS NULL THEN '[]'::jsonb
               ELSE jsonb_build_array(jsonb_build_object('type', 'grille', 'colonnes', x.grille::jsonb)) END
       || jsonb_build_array(
         jsonb_build_object('type', 'regles', 'liste', c.regles_validation),
         jsonb_build_object('type', 'pieces', 'liste', to_jsonb(c.pieces)),
         jsonb_build_object('type', 'observations'),
         jsonb_build_object('type', 'signatures', 'source', 'circuit')),
       false, x.type_fiche, x.objet_type, x.jeu_donnees, false,
       jsonb_build_object('fiche', CASE x.famille
         WHEN 'controle' THEN '["saisie_terminee","a_controler","validee","archivee"]'::jsonb
         ELSE '["a_preparer","preparee","a_imprimer","imprimee","a_remettre","remise_agent","en_utilisation","retournee","a_saisir","saisie_en_cours","a_corriger","saisie_terminee","a_controler","validee","archivee"]'::jsonb END)
       || CASE WHEN x.objet_type = 'voyage'
               THEN '{"voyage":["PLANNED","ASSIGNED","AT_LOADING","LOADING","LOADED","WEIGHED_OUT","IN_TRANSIT","AT_DESTINATION","UNLOADING","WEIGHED_IN","DELIVERED","ACCEPTED","CLOSED","DISPUTED","REJECTED","INTERRUPTED"]}'::jsonb
               ELSE '{}'::jsonb END
  FROM (VALUES
    ('FR', 'collecte', 'rotations', 'voyage', 'voyage',
     '[{"cle":"rang","libelle":"N°"},{"cle":"trip_reference","libelle":"Voyage"},{"cle":"depart_le","libelle":"Depart"},{"cle":"arrivee_le","libelle":"Arrivee"},{"cle":"km_depart","libelle":"Km depart"},{"cle":"km_arrivee","libelle":"Km arrivee"},{"cle":"ticket_cbg","libelle":"Ticket CBG"},{"cle":"observations","libelle":"Observations"}]'),
    ('FP', 'collecte', 'pointage_engins', NULL, NULL,
     '[{"cle":"engin","libelle":"Engin"},{"cle":"operateur","libelle":"Operateur"},{"cle":"index_debut","libelle":"Index debut"},{"cle":"index_fin","libelle":"Index fin"},{"cle":"heures_marche","libelle":"Heures de marche"},{"cle":"heures_arret","libelle":"Heures d''arret"},{"cle":"observations","libelle":"Observations"}]'),
    ('FC', 'collecte', 'carburant', NULL, NULL,
     '[{"cle":"rang","libelle":"N°"},{"cle":"engin","libelle":"Engin"},{"cle":"litres","libelle":"Litres"},{"cle":"index_pompe_debut","libelle":"Index pompe debut"},{"cle":"index_pompe_fin","libelle":"Index pompe fin"},{"cle":"compteur_km","libelle":"Compteur km"},{"cle":"horametre","libelle":"Horametre"},{"cle":"destinataire","libelle":"Destinataire"},{"cle":"observations","libelle":"Observations"}]'),
    ('FKM', 'collecte', 'releve_kilometrique', NULL, NULL, NULL),
    ('FCBG', 'collecte', 'collecte_tickets', NULL, NULL, NULL),
    ('FCB-L', 'collecte', 'livraison_carburant', NULL, NULL, NULL),
    ('FPN', 'collecte', 'intervention_pneumatique', NULL, NULL, NULL),
    ('FM', 'collecte', 'intervention_loueur', NULL, NULL, NULL),
    ('FIMM', 'collecte', 'immobilisation', NULL, NULL, NULL),
    ('FRET', 'collecte', 'retour_atelier', NULL, NULL, NULL),
    ('FSEC', 'collecte', 'securite', NULL, NULL, NULL),
    ('FACC', 'collecte', 'accident', NULL, NULL, NULL),
    ('FINC', 'collecte', 'incident', NULL, NULL, NULL),
    ('FENV', 'collecte', 'environnement', NULL, NULL, NULL),
    ('FRE', 'collecte', 'entree_magasin', NULL, NULL, NULL),
    ('FST', 'collecte', 'sortie_magasin', NULL, NULL, NULL),
    ('FTR', 'collecte', 'transfert_magasin', NULL, NULL, NULL),
    ('FDEM', 'collecte', 'demande_approvisionnement', NULL, NULL, NULL),
    ('FAV', 'controle', 'controle_avant_depart', NULL, NULL, NULL),
    ('FINV', 'controle', 'inventaire', NULL, NULL, NULL),
    ('FCS', 'controle', 'cloture_poste', NULL, NULL, NULL)
  ) AS x(code, famille, type_fiche, objet_type, jeu_donnees, grille)
  JOIN public.v_fiches_catalogue_actives c ON c.code = x.code
  LEFT JOIN public.documents_modeles m1 ON m1.code = c.code AND m1.version = 1
ON CONFLICT (code, version) DO NOTHING;

-- 9.2 Documents de controle et documents officiels alimentes par un module.
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
VALUES
 ('ETAT-CBG', 2, 'Etat des tickets CBG rapproches', 'officiel', 'trips', 'paysage',
  'Etat periodique des tickets CBG rapproches : tonnages CBG et KOGON, ecarts, tonnage retenu.',
  '[{"type":"entete","champs":["reference","periode","site"]},
    {"type":"tableau","cle":"tickets","titre":"Tickets CBG rapproches","colonnes":[
      {"cle":"date_cbg","libelle":"Date CBG"},{"cle":"ticket","libelle":"Ticket"},
      {"cle":"immatriculation","libelle":"Immatriculation"},{"cle":"voyage","libelle":"Voyage"},
      {"cle":"net_cbg","libelle":"Net CBG (t)"},{"cle":"net_kogon","libelle":"Net KOGON (t)"},
      {"cle":"ecart_t","libelle":"Ecart (t)"},{"cle":"ecart_pct","libelle":"Ecart (%)"},
      {"cle":"classes","libelle":"Classement"},{"cle":"tonnage_retenu","libelle":"Tonnage retenu (t)"},
      {"cle":"decision","libelle":"Decision"}]},
    {"type":"totaux","champs":[
      {"cle":"tickets","libelle":"Tickets"},{"cle":"tickets_concordants","libelle":"Concordants"},
      {"cle":"tickets_avec_ecart","libelle":"Avec ecart ou reserve"},{"cle":"net_cbg","libelle":"Net CBG (t)"},
      {"cle":"net_kogon","libelle":"Net KOGON (t)"},{"cle":"ecart_t","libelle":"Ecart (t)"},
      {"cle":"tonnage_retenu","libelle":"Tonnage retenu, hors lignes exclues (t)"},
      {"cle":"tonnage_exclu","libelle":"Tonnage exclu (t)"},
      {"cle":"tickets_sans_reconciliation","libelle":"Tickets sans reconciliation"}]},
    {"type":"observations"},{"type":"signatures","source":"circuit"}]'::jsonb,
  true, NULL, NULL, 'etat_tickets_cbg', true, '{}'::jsonb),
 ('RAPPORT-PROD', 2, 'Rapport de production', 'officiel', 'reports', 'portrait',
  'Rotations et tonnes par camion, chauffeur et site sur une periode (consolidation D-123).',
  '[{"type":"entete","champs":["reference","periode","site"]},
    {"type":"tableau","cle":"camion","titre":"Par camion","colonnes":[
      {"cle":"libelle","libelle":"Camion"},{"cle":"voyages","libelle":"Rotations"},
      {"cle":"voyages_valides","libelle":"Rotations validees"},{"cle":"tonnes_livrees","libelle":"Tonnes livrees"},
      {"cle":"tonnes_validees","libelle":"Tonnes acceptees"},{"cle":"tonnes_provisoires","libelle":"Tonnes provisoires"},
      {"cle":"voyages_sans_poids","libelle":"Sans poids"},{"cle":"fiabilite","libelle":"Fiabilite"}]},
    {"type":"tableau","cle":"chauffeur","titre":"Par chauffeur","colonnes":[
      {"cle":"libelle","libelle":"Chauffeur"},{"cle":"voyages","libelle":"Rotations"},
      {"cle":"voyages_valides","libelle":"Rotations validees"},{"cle":"tonnes_livrees","libelle":"Tonnes livrees"},
      {"cle":"tonnes_validees","libelle":"Tonnes acceptees"},{"cle":"tonnes_provisoires","libelle":"Tonnes provisoires"},
      {"cle":"voyages_sans_poids","libelle":"Sans poids"},{"cle":"fiabilite","libelle":"Fiabilite"}]},
    {"type":"tableau","cle":"site","titre":"Par site de depart","colonnes":[
      {"cle":"libelle","libelle":"Site"},{"cle":"voyages","libelle":"Rotations"},
      {"cle":"voyages_valides","libelle":"Rotations validees"},{"cle":"tonnes_livrees","libelle":"Tonnes livrees"},
      {"cle":"tonnes_validees","libelle":"Tonnes acceptees"},{"cle":"tonnes_provisoires","libelle":"Tonnes provisoires"},
      {"cle":"voyages_sans_poids","libelle":"Sans poids"},{"cle":"fiabilite","libelle":"Fiabilite"}]},
    {"type":"totaux","champs":[
      {"cle":"voyages","libelle":"Rotations"},{"cle":"voyages_valides","libelle":"Rotations validees"},
      {"cle":"tonnes_livrees","libelle":"Tonnes livrees"},{"cle":"tonnes_validees","libelle":"Tonnes acceptees"},
      {"cle":"tonnes_provisoires","libelle":"Tonnes provisoires"},{"cle":"fiabilite","libelle":"Fiabilite"}]},
    {"type":"observations"},{"type":"signatures","source":"circuit"}]'::jsonb,
  true, NULL, NULL, 'rapport_production', true, '{}'::jsonb),
 ('CONTROLE-PESEE', 2, 'Controle de pesee et de rapprochement', 'controle', 'trips', 'paysage',
  'Controle contradictoire de la pesee d''un voyage avant validation (dossier de pesee D-122).',
  '[{"type":"entete","champs":["reference","voyage","date","camion","chauffeur","depart","arrivee"]},
    {"type":"bloc","cle":"pesee","titre":"Dossier de pesee","source":"dossier_pesee"},
    {"type":"observations"},{"type":"signatures","source":"circuit"}]'::jsonb,
  false, NULL, 'voyage', 'pesee_voyage', false,
  '{"voyage":["WEIGHED_IN","DELIVERED","ACCEPTED","CLOSED","DISPUTED","REJECTED"]}'::jsonb),
 ('BR-CARB', 2, 'Bon de reception de carburant', 'controle', 'fuel', 'portrait',
  'Reception d''une livraison de carburant CBG : volume et prix du justificatif.',
  '[{"type":"entete","champs":["reference","livraison","date","site","justificatif"]},
    {"type":"tableau","cle":"livraison","titre":"Carburant recu","colonnes":[
      {"cle":"reference","libelle":"Livraison"},{"cle":"volume_litres","libelle":"Volume (L)"},
      {"cle":"prix_litre","libelle":"Prix du litre"},{"cle":"montant","libelle":"Montant"}]},
    {"type":"observations"},{"type":"signatures","source":"circuit"}]'::jsonb,
  false, NULL, 'livraison_carburant_cbg', 'livraison_carburant', false, '{}'::jsonb),
 ('DEM-INTERV', 2, 'Demande d''intervention au loueur', 'officiel', 'maintenance', 'portrait',
  'Demande d''intervention adressee au loueur pour un engin immobilise.',
  '[{"type":"entete","champs":["reference","demande","engin","demandee_le","canal","delai_contractuel","immobilisation","cause","imputation"]},
    {"type":"bloc","cle":"description","titre":"Description de la demande"},
    {"type":"observations"},{"type":"signatures","source":"circuit"}]'::jsonb,
  true, NULL, 'intervention_loueur', 'intervention_loueur', false, '{}'::jsonb),
 ('DEM-APPRO', 2, 'Demande d''approvisionnement', 'controle', 'purchases', 'portrait',
  'Demande d''achat soumise : articles, quantites et montants du bon de commande.',
  '[{"type":"entete","champs":["reference","demande","date","fournisseur","depot","livraison_prevue","etat"]},
    {"type":"tableau","cle":"articles","titre":"Articles demandes","colonnes":[
      {"cle":"designation","libelle":"Designation"},{"cle":"quantite","libelle":"Quantite"},
      {"cle":"prix_unitaire","libelle":"Prix unitaire"},{"cle":"montant","libelle":"Montant"}]},
    {"type":"totaux","champs":[
      {"cle":"sous_total","libelle":"Sous-total"},{"cle":"taxes","libelle":"Taxes"},{"cle":"total","libelle":"Total"}]},
    {"type":"observations"},{"type":"signatures","source":"circuit"}]'::jsonb,
  false, NULL, 'bon_commande', 'bon_commande', false,
  '{"bon_commande":["submitted","approved","partially_received","received","closed"]}'::jsonb),
 ('PV-POSTE', 2, 'Proces-verbal de cloture de poste', 'controle', 'planning', 'portrait',
  'Cloture d''un poste : bilan lu du systeme, evenements, consignes de passation.',
  '[{"type":"entete","champs":["reference","poste","shift","site","responsable","etat","cloture_le"]},
    {"type":"bloc","cle":"bilan","titre":"Bilan du poste","source":"postes.bilan"},
    {"type":"tableau","cle":"evenements","titre":"Evenements du poste","colonnes":[
      {"cle":"survenu_le","libelle":"Heure (UTC)"},{"cle":"categorie","libelle":"Categorie"},
      {"cle":"description","libelle":"Description"},{"cle":"engin","libelle":"Engin"}]},
    {"type":"bloc","cle":"consignes_sortie","titre":"Consignes de sortie"},
    {"type":"observations"},{"type":"signatures","source":"circuit"}]'::jsonb,
  false, NULL, 'poste', 'poste', false, '{"poste":["cloture","valide"]}'::jsonb)
ON CONFLICT (code, version) DO NOTHING;

-- 9.3 Circuits initiaux de la version 2 : visa du responsable du module ;
-- documents officiels : puis signature du directeur avec cachet physique.
INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT m.code, m.version, 1, 1, r.role, r.libelle, 'visa', false, 'aucun', true
  FROM public.documents_modeles m
  JOIN (VALUES
    ('trips', 'operations_manager', 'Visa du chef d''exploitation'),
    ('planning', 'operations_manager', 'Visa du chef d''exploitation'),
    ('reports', 'operations_manager', 'Visa du chef d''exploitation'),
    ('vehicles', 'fleet_manager', 'Visa du responsable du parc'),
    ('maintenance', 'maintenance_chief', 'Visa du chef de maintenance'),
    ('fuel', 'logistician', 'Visa du logisticien'),
    ('stock', 'logistician', 'Visa du logisticien'),
    ('purchases', 'logistician', 'Visa du logisticien'),
    ('invoices', 'accountant', 'Visa du comptable')
  ) AS r(module, role, libelle) ON r.module = m.module
 WHERE m.version = 2
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT m.code, m.version, 2, 2, 'director', 'Signature du directeur general', 'signature', true, 'physique', true
  FROM public.documents_modeles m
 WHERE m.version = 2 AND m.famille = 'officiel'
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- 9.4 Documents deja emis : leurs etapes sont figees depuis le circuit de
-- leur version de modele. Les lignes de `documents` ne sont pas modifiees.
INSERT INTO public.documents_etapes (document_id, ordre, groupe, role_requis, module_requis, libelle,
  type_etape, cachet, cachet_organisation, cachet_service, obligatoire, delai_heures)
SELECT d.id, c.ordre, c.groupe, c.role_requis, coalesce(c.module_requis, d.module, m.module), c.libelle,
       c.type_etape, c.cachet, c.cachet_organisation, c.cachet_service, c.obligatoire, c.delai_heures
  FROM public.documents d
  JOIN public.documents_modeles m ON m.code = d.modele_code AND m.version = d.modele_version
  JOIN public.documents_circuits c ON c.modele_code = d.modele_code AND c.modele_version = d.modele_version AND c.actif
 WHERE NOT EXISTS (SELECT 1 FROM public.documents_etapes e WHERE e.document_id = d.id)
ON CONFLICT (document_id, ordre) DO NOTHING;

-- 9.5 Droits : les fonctions de gestion deja presentes restent fermees a
-- anon ; aucune execution inutile n'est laissee ouverte.
REVOKE EXECUTE ON FUNCTION public.document_permis(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.document_societe() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.document_hash(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_hash(jsonb) TO authenticated, service_role;

-- =====================================================================
-- 10. Origine d'une fiche (affichage dans les modules)
-- =====================================================================
-- Lecture seule, pour afficher dans un module d'ou vient une donnee saisie
-- depuis une fiche papier : numero, impression, remise, saisie, validation
-- et objet metier lie. L'objet d'origine (engin, voyage, cuve, poste) est
-- deja porte par fiches_terrain ; l'auteur et la date de chaque impression
-- sont dans fiches_journal. Ce n'est pas un registre transversal.
CREATE OR REPLACE VIEW public.v_fiches_origine WITH (security_invoker = true) AS
SELECT f.id AS fiche_id, f.numero, f.type, public.fiche_module(f.type) AS module,
       f.site_id, s.name AS site, f.date_fiche, f.etat, f.origine,
       f.nb_impressions,
       imp.auteur AS imprimee_par, pi.full_name AS imprimee_par_nom, imp.survenu_le AS imprimee_le,
       f.imprime_le AS derniere_impression_le,
       coalesce(rm.agent, f.agent) AS remise_a, rm.agent_profile_id AS remise_a_profil,
       rm.responsable AS remise_par, coalesce(rm.remise_le, f.remise_le) AS remise_le,
       f.retournee_le,
       f.saisie_par, ps.full_name AS saisie_par_nom, f.saisie_le,
       f.controle_par, f.controle_le,
       f.valide_par, pv.full_name AS valide_par_nom, f.valide_le,
       CASE WHEN f.trip_id IS NOT NULL THEN 'voyage'
            WHEN f.poste_id IS NOT NULL THEN 'poste'
            WHEN f.stockage_id IS NOT NULL THEN 'cuve'
            WHEN f.vehicle_id IS NOT NULL THEN 'engin' END AS objet_type,
       coalesce(f.trip_id, f.poste_id, f.stockage_id, f.vehicle_id) AS objet_id,
       f.vehicle_id, v.registration AS engin,
       f.driver_id, dr.name AS chauffeur,
       f.trip_id, t.reference AS voyage,
       f.stockage_id, st.libelle AS cuve,
       f.poste_id, po.date_poste AS poste_date
  FROM public.fiches_terrain f
  LEFT JOIN public.sites s ON s.id = f.site_id
  LEFT JOIN LATERAL (
    SELECT j.auteur, j.survenu_le FROM public.fiches_journal j
     WHERE j.fiche_id = f.id AND (j.action IN ('impression', 'reimpression') OR j.etat_apres = 'imprimee')
     ORDER BY j.survenu_le, j.id LIMIT 1) imp ON true
  LEFT JOIN public.fiches_remises rm ON rm.id = f.derniere_remise_id
  LEFT JOIN public.profiles pi ON pi.id = imp.auteur
  LEFT JOIN public.profiles ps ON ps.id = f.saisie_par
  LEFT JOIN public.profiles pv ON pv.id = f.valide_par
  LEFT JOIN public.vehicles v ON v.id = f.vehicle_id
  LEFT JOIN public.drivers dr ON dr.id = f.driver_id
  LEFT JOIN public.trips t ON t.id = f.trip_id
  LEFT JOIN public.stockages_carburant st ON st.id = f.stockage_id
  LEFT JOIN public.postes po ON po.id = f.poste_id;
REVOKE ALL ON public.v_fiches_origine FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_fiches_origine TO authenticated;
GRANT ALL ON public.v_fiches_origine TO service_role;
