/*
  D-243 : lecture OCR des tickets de pesee CBG (declencheur de la section 9
  leve par le proprietaire le 2026-11-29 : « je n'ai pas de ticket :
  concevoir et prevoir tout »). Specification :
  docs/specs/SIGTB_OCR_TICKETS_CBG.md.

  Principe : l'OCR propose, l'humain confirme. La reconnaissance tourne dans
  le navigateur (tesseract.js) ; le serveur ne recoit que la proposition
  (texte brut, champs extraits, confiance, gabarit) et la photo, deposee
  comme piece jointe du voyage (D-083). Aucune valeur lue n'est ecrite comme
  reelle : seule `confirmer_lecture_ocr`, avec les valeurs saisies ou
  corrigees par la personne, cree le ticket, et toujours par la fonction
  existante `rattacher_ticket_cbg` (aucune ecriture directe dans
  tickets_pesee_cbg). Le releve CBG importe reste la source officielle
  (D-081, D-145) : un ticket confirme depuis une photo est une observation
  KOGON, rapprochee comme les autres.

  Objets :
  - `ocr_gabarits` : gabarits de lecture versionnes (expressions et zones
    par champ, par modele de ticket), ecrits par `definir_gabarit_ocr`
    (administration ou droit d'ecriture « settings ») ; jamais modifies ni
    supprimes, une nouvelle version remplace l'ancienne. Le gabarit fourni
    (`essai-generique`) est un gabarit d'essai, non calibre sur un vrai
    ticket CBG.
  - `lectures_ocr_tickets` : une lecture par photo, statut propose, confirme
    ou rejete ; les valeurs proposees et confirmees sont gardees cote a cote,
    avec la liste des champs corriges et les controles.
  - `controler_lecture_ocr` (interne) : net = brut - tare, immatriculation
    connue et conforme au voyage, ticket deja connu, ecart avec le releve CBG.
  - `enregistrer_lecture_ocr`, `confirmer_lecture_ocr`,
    `rejeter_lecture_ocr` : droits et perimetre de rattacher_ticket_cbg
    (ecriture « trips », voyage_permis).

  Idempotent : IF NOT EXISTS, CREATE OR REPLACE, DROP ... IF EXISTS.
*/

-- ===================================================================
-- 1. Gabarits de lecture
-- ===================================================================

CREATE TABLE IF NOT EXISTS public.ocr_gabarits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL CHECK (code ~ '^[a-z0-9][a-z0-9_-]{1,40}$'),
  version integer NOT NULL CHECK (version >= 1),
  libelle text NOT NULL CHECK (char_length(btrim(libelle)) BETWEEN 3 AND 120),
  etat text NOT NULL CHECK (etat IN ('essai', 'calibre', 'retire')),
  regles jsonb NOT NULL CHECK (jsonb_typeof(regles) = 'object'),
  notes text,
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  UNIQUE (code, version)
);
ALTER TABLE public.ocr_gabarits ENABLE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.ocr_gabarits FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.ocr_gabarits TO authenticated;

DROP POLICY IF EXISTS ocr_gabarits_lecture ON public.ocr_gabarits;
CREATE POLICY ocr_gabarits_lecture ON public.ocr_gabarits FOR SELECT TO authenticated
  USING (public.has_module_view('trips') OR public.has_module_view('settings') OR public.is_admin());

-- Derniere version de chaque gabarit non retire.
CREATE OR REPLACE VIEW public.v_ocr_gabarits_actifs WITH (security_invoker = true) AS
SELECT g.*
  FROM public.ocr_gabarits g
 WHERE g.version = (SELECT max(x.version) FROM public.ocr_gabarits x WHERE x.code = g.code)
   AND g.etat <> 'retire';
GRANT SELECT ON public.v_ocr_gabarits_actifs TO authenticated;

-- Immuabilite (gabarits et lectures decidees) : aucune suppression ; une
-- lecture ne change qu'une fois, de « propose » vers sa decision.
CREATE OR REPLACE FUNCTION public.ocr_refuser_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Suppression interdite (%), tracer une nouvelle version ou un rejet', TG_TABLE_NAME USING ERRCODE = '42501';
  END IF;
  IF TG_TABLE_NAME = 'ocr_gabarits' THEN
    RAISE EXCEPTION 'Gabarit OCR immuable : definir une nouvelle version' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut <> 'propose' THEN
    RAISE EXCEPTION 'Lecture OCR deja decidee (%)', OLD.statut USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.ocr_refuser_mutation() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS ocr_gabarits_immuables ON public.ocr_gabarits;
CREATE TRIGGER ocr_gabarits_immuables BEFORE UPDATE OR DELETE ON public.ocr_gabarits
  FOR EACH ROW EXECUTE FUNCTION public.ocr_refuser_mutation();

-- Champs reconnus par un gabarit (et par une lecture).
CREATE OR REPLACE FUNCTION public.ocr_champs_admis()
RETURNS text[] LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT ARRAY['ticket', 'date', 'heure', 'immatriculation', 'brut', 'tare', 'net', 'unite', 'site']
$$;
GRANT EXECUTE ON FUNCTION public.ocr_champs_admis() TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.ocr_champs_admis() FROM PUBLIC, anon;

CREATE OR REPLACE FUNCTION public.definir_gabarit_ocr(
  p_code text, p_libelle text, p_regles jsonb, p_etat text DEFAULT 'essai', p_notes text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_code text := lower(btrim(coalesce(p_code, '')));
  v_champ text; v_def jsonb; v_zone jsonb; v_cle text;
  v_version integer; v_id uuid;
BEGIN
  IF NOT (public.is_admin() OR public.has_module_write('settings')) THEN
    RAISE EXCEPTION 'Parametrage des gabarits OCR reserve a l''administration' USING ERRCODE = '42501';
  END IF;
  IF v_code !~ '^[a-z0-9][a-z0-9_-]{1,40}$' THEN
    RAISE EXCEPTION 'Code de gabarit invalide (minuscules, chiffres, tiret)' USING ERRCODE = '22023';
  END IF;
  IF coalesce(p_etat, '') NOT IN ('essai', 'calibre', 'retire') THEN
    RAISE EXCEPTION 'Etat de gabarit inconnu : %', p_etat USING ERRCODE = '22023';
  END IF;
  IF p_regles IS NULL OR jsonb_typeof(p_regles) <> 'object' OR jsonb_typeof(p_regles -> 'champs') IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Regles attendues : objet avec « champs »' USING ERRCODE = '22023';
  END IF;
  FOR v_champ, v_def IN SELECT key, value FROM jsonb_each(p_regles -> 'champs') LOOP
    IF NOT v_champ = ANY (public.ocr_champs_admis()) THEN
      RAISE EXCEPTION 'Champ OCR inconnu : %', v_champ USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_def) <> 'object' THEN
      RAISE EXCEPTION 'Regle du champ % : objet attendu', v_champ USING ERRCODE = '22023';
    END IF;
    IF v_def ? 'regex' AND (jsonb_typeof(v_def -> 'regex') <> 'string' OR char_length(v_def ->> 'regex') NOT BETWEEN 1 AND 500) THEN
      RAISE EXCEPTION 'Regle du champ % : expression de 1 a 500 caracteres', v_champ USING ERRCODE = '22023';
    END IF;
    IF v_def ? 'drapeaux' AND coalesce(v_def ->> 'drapeaux', '') !~ '^[imsu]{0,4}$' THEN
      RAISE EXCEPTION 'Regle du champ % : drapeaux admis i, m, s, u', v_champ USING ERRCODE = '22023';
    END IF;
    IF v_def ? 'zone' THEN
      v_zone := v_def -> 'zone';
      IF jsonb_typeof(v_zone) <> 'object' THEN
        RAISE EXCEPTION 'Zone du champ % : objet attendu', v_champ USING ERRCODE = '22023';
      END IF;
      FOREACH v_cle IN ARRAY ARRAY['gauche', 'haut', 'largeur', 'hauteur'] LOOP
        IF jsonb_typeof(v_zone -> v_cle) IS DISTINCT FROM 'number'
           OR (v_zone ->> v_cle)::numeric < 0 OR (v_zone ->> v_cle)::numeric > 1 THEN
          RAISE EXCEPTION 'Zone du champ % : % entre 0 et 1 (fraction de l''image)', v_champ, v_cle USING ERRCODE = '22023';
        END IF;
      END LOOP;
    END IF;
  END LOOP;
  PERFORM pg_advisory_xact_lock(hashtextextended('ocr_gabarit:' || v_code, 0));
  SELECT coalesce(max(version), 0) + 1 INTO v_version FROM public.ocr_gabarits WHERE code = v_code;
  INSERT INTO public.ocr_gabarits (code, version, libelle, etat, regles, notes, cree_par)
  VALUES (v_code, v_version, btrim(coalesce(p_libelle, '')), p_etat, p_regles, nullif(btrim(coalesce(p_notes, '')), ''), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_gabarit_ocr(text, text, jsonb, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_gabarit_ocr(text, text, jsonb, text, text) TO authenticated;

-- Gabarit d'essai fourni (expressions JavaScript appliquees par le
-- navigateur). Ce n'est pas un modele de ticket CBG : il cherche des
-- libelles usuels (TICKET, BRUT, TARE, NET...). A remplacer par un gabarit
-- calibre sur de vrais tickets (procedure : specification, section 6).
INSERT INTO public.ocr_gabarits (code, version, libelle, etat, regles, notes)
VALUES ('essai-generique', 1, 'Gabarit d''essai generique (non calibre)', 'essai',
  jsonb_build_object(
    'separateur_decimal', ',',
    'champs', jsonb_build_object(
      'ticket', jsonb_build_object('regex', '(?:TICKET|BON|PESEE|PESAGE)\s*(?:N\s*[°ºO0]\.?|NO\.?|NUM(?:ERO)?\.?)\s*[:#]?\s*([A-Z0-9][A-Z0-9/-]{2,19})', 'drapeaux', 'i'),
      'date', jsonb_build_object('regex', '\b(\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4})\b', 'drapeaux', ''),
      'heure', jsonb_build_object('regex', '\b(\d{1,2}[:hH]\d{2}(?::\d{2})?)\b', 'drapeaux', ''),
      'immatriculation', jsonb_build_object('regex', '(?:IMMAT(?:RICULATION)?|CAMION|VEHICULE|V[EÉ]HICULE|PLAQUE)\s*[:.]?\s*([A-Z0-9][A-Z0-9 -]{3,14}[A-Z0-9])', 'drapeaux', 'i'),
      'brut', jsonb_build_object('regex', '(?:BRUT|GROSS|POIDS\s*1)\s*[:.]?\s*(\d[\d .,]*\d|\d)', 'drapeaux', 'i'),
      'tare', jsonb_build_object('regex', '(?:TARE|POIDS\s*2)\s*[:.]?\s*(\d[\d .,]*\d|\d)', 'drapeaux', 'i'),
      'net', jsonb_build_object('regex', '(?:NET)\s*[:.]?\s*(\d[\d .,]*\d|\d)', 'drapeaux', 'i'),
      'unite', jsonb_build_object('regex', '\b(KG|TONNES?|T)\b', 'drapeaux', 'i'),
      'site', jsonb_build_object('regex', '(?:PONT|BASCULE|SITE)\s*[:.]?\s*([A-Z0-9][A-Z0-9 -]{1,30}[A-Z0-9])', 'drapeaux', 'i')
    )),
  'Gabarit d''essai, pas un vrai ticket CBG : expressions generiques a calibrer des reception des premiers tickets reels (D-243).')
ON CONFLICT (code, version) DO NOTHING;

-- ===================================================================
-- 2. Lectures OCR
-- ===================================================================

CREATE TABLE IF NOT EXISTS public.lectures_ocr_tickets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES public.trips(id),
  gabarit_id uuid REFERENCES public.ocr_gabarits(id),
  piece_jointe_id uuid REFERENCES public.pieces_jointes(id),
  moteur text NOT NULL CHECK (char_length(btrim(moteur)) BETWEEN 3 AND 120),
  texte_brut text CHECK (char_length(texte_brut) <= 20000),
  confiance numeric CHECK (confiance IS NULL OR (confiance >= 0 AND confiance <= 100)),
  champs_proposes jsonb NOT NULL CHECK (jsonb_typeof(champs_proposes) = 'object'),
  controles_proposes jsonb NOT NULL DEFAULT '[]'::jsonb,
  statut text NOT NULL DEFAULT 'propose' CHECK (statut IN ('propose', 'confirme', 'rejete')),
  valeurs_confirmees jsonb,
  champs_corriges text[],
  controles_confirmes jsonb,
  ticket_pesee_id uuid REFERENCES public.tickets_pesee_cbg(id),
  motif text,
  cree_par uuid NOT NULL REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  decide_par uuid REFERENCES auth.users(id),
  decide_le timestamptz,
  CHECK ((statut = 'propose') = (decide_le IS NULL AND decide_par IS NULL)),
  CHECK (statut <> 'confirme' OR (valeurs_confirmees IS NOT NULL AND ticket_pesee_id IS NOT NULL)),
  CHECK (statut <> 'rejete' OR char_length(btrim(coalesce(motif, ''))) >= 5)
);
CREATE INDEX IF NOT EXISTS idx_lectures_ocr_trip ON public.lectures_ocr_tickets (trip_id, cree_le DESC);
CREATE UNIQUE INDEX IF NOT EXISTS lectures_ocr_ticket_uq ON public.lectures_ocr_tickets (ticket_pesee_id)
  WHERE ticket_pesee_id IS NOT NULL;
ALTER TABLE public.lectures_ocr_tickets ENABLE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.lectures_ocr_tickets FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.lectures_ocr_tickets TO authenticated;

DROP POLICY IF EXISTS lectures_ocr_lecture ON public.lectures_ocr_tickets;
CREATE POLICY lectures_ocr_lecture ON public.lectures_ocr_tickets FOR SELECT TO authenticated
  USING ((public.has_module_view('trips') OR public.is_admin()) AND public.voyage_permis(trip_id));

DROP TRIGGER IF EXISTS lectures_ocr_immuables ON public.lectures_ocr_tickets;
CREATE TRIGGER lectures_ocr_immuables BEFORE UPDATE OR DELETE ON public.lectures_ocr_tickets
  FOR EACH ROW EXECUTE FUNCTION public.ocr_refuser_mutation();

-- ===================================================================
-- 3. Controles (internes)
-- ===================================================================

-- Nombre lu dans une valeur texte ou numerique (virgule decimale admise,
-- espaces de milliers retires) ; NULL si illisible.
CREATE OR REPLACE FUNCTION public.ocr_nombre(p jsonb)
RETURNS numeric LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
DECLARE v text;
BEGIN
  IF p IS NULL OR jsonb_typeof(p) = 'null' THEN RETURN NULL; END IF;
  IF jsonb_typeof(p) = 'number' THEN RETURN (p #>> '{}')::numeric; END IF;
  v := replace(replace(btrim(p #>> '{}'), ' ', ''), ',', '.');
  IF v ~ '^\d+(\.\d+)?$' THEN RETURN v::numeric; END IF;
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.ocr_nombre(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ocr_nombre(jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.ocr_immat(p text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT nullif(regexp_replace(upper(coalesce(p, '')), '[^A-Z0-9]', '', 'g'), '')
$$;
REVOKE EXECUTE ON FUNCTION public.ocr_immat(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ocr_immat(text) TO authenticated, service_role;

-- p_valeurs : {ticket, mesure_le, immatriculation, brut, tare, net, unite}.
-- Rend une liste de controles {code, niveau ok|attention|bloquant, detail}.
-- Poids compares en tonnes (unite « kg » convertie).
CREATE OR REPLACE FUNCTION public.controler_lecture_ocr(p_trip_id uuid, p_valeurs jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v public.trips;
  d jsonb := coalesce(p_valeurs, '{}'::jsonb);
  r jsonb := '[]'::jsonb;
  v_unite text := lower(btrim(coalesce(d ->> 'unite', '')));
  v_div numeric;
  v_brut numeric; v_tare numeric; v_net numeric;
  v_ticket text := upper(btrim(coalesce(d ->> 'ticket', '')));
  v_immat text := public.ocr_immat(d ->> 'immatriculation');
  v_immat_voyage text; v_autre text;
  l record;
BEGIN
  SELECT * INTO v FROM public.trips WHERE id = p_trip_id;
  v_div := CASE WHEN v_unite IN ('kg', 'kilogramme', 'kilogrammes') THEN 1000 ELSE 1 END;
  v_brut := public.ocr_nombre(d -> 'brut') / v_div;
  v_tare := public.ocr_nombre(d -> 'tare') / v_div;
  v_net := public.ocr_nombre(d -> 'net') / v_div;

  -- Unite
  IF v_unite = '' THEN
    r := r || jsonb_build_object('code', 'unite', 'niveau', 'attention', 'detail', 'Unite non lue : preciser t ou kg');
  ELSIF v_unite NOT IN ('t', 'tonne', 'tonnes', 'kg', 'kilogramme', 'kilogrammes') THEN
    r := r || jsonb_build_object('code', 'unite', 'niveau', 'bloquant', 'detail', 'Unite inconnue : ' || v_unite);
  END IF;

  -- Coherence des poids
  IF v_brut IS NULL OR v_tare IS NULL THEN
    r := r || jsonb_build_object('code', 'net_coherent', 'niveau', 'attention', 'detail', 'Brut ou tare non lu');
  ELSIF v_brut <= v_tare THEN
    r := r || jsonb_build_object('code', 'net_coherent', 'niveau', 'bloquant', 'detail', 'Brut inferieur ou egal a la tare');
  ELSIF v_net IS NOT NULL AND abs(v_net - (v_brut - v_tare)) > 0.01 THEN
    r := r || jsonb_build_object('code', 'net_coherent', 'niveau', 'bloquant',
      'detail', format('Net lu %s t different de brut - tare = %s t', round(v_net, 3), round(v_brut - v_tare, 3)));
  ELSE
    r := r || jsonb_build_object('code', 'net_coherent', 'niveau', 'ok', 'detail', format('Net = %s t', round(v_brut - v_tare, 3)));
  END IF;
  IF v_brut IS NOT NULL AND v_tare IS NOT NULL AND v_brut > v_tare AND v_div = 1 AND v_brut > 1000 THEN
    r := r || jsonb_build_object('code', 'unite', 'niveau', 'attention', 'detail', 'Poids superieur a 1000 t : unite kg probable');
  END IF;

  -- Immatriculation
  SELECT public.ocr_immat(x.registration) INTO v_immat_voyage FROM public.vehicles x WHERE x.id = v.vehicle_id;
  IF v_immat IS NULL THEN
    r := r || jsonb_build_object('code', 'immatriculation', 'niveau', 'attention', 'detail', 'Immatriculation non lue');
  ELSIF v_immat = v_immat_voyage THEN
    r := r || jsonb_build_object('code', 'immatriculation', 'niveau', 'ok', 'detail', 'Camion du voyage');
  ELSE
    SELECT x.registration INTO v_autre FROM public.vehicles x WHERE public.ocr_immat(x.registration) = v_immat LIMIT 1;
    r := r || jsonb_build_object('code', 'immatriculation', 'niveau', 'attention',
      'detail', CASE WHEN v_autre IS NOT NULL THEN 'Camion different de celui du voyage : ' || v_autre
                     ELSE 'Immatriculation inconnue du parc' END);
  END IF;

  -- Ticket deja connu
  IF v_ticket = '' THEN
    r := r || jsonb_build_object('code', 'ticket', 'niveau', 'attention', 'detail', 'Numero de ticket non lu');
  ELSIF EXISTS (SELECT 1 FROM public.tickets_pesee_cbg t WHERE t.trip_id = p_trip_id) THEN
    r := r || jsonb_build_object('code', 'ticket', 'niveau', 'bloquant', 'detail', 'Ce voyage a deja un ticket CBG (rectification motivee)');
  ELSIF EXISTS (SELECT 1 FROM public.v_tickets_pesee_cbg_effectifs x WHERE upper(btrim(x.ticket)) = v_ticket AND x.trip_id <> p_trip_id)
     OR EXISTS (SELECT 1 FROM public.tickets_pesee_cbg x WHERE upper(btrim(x.ticket)) = v_ticket AND x.trip_id <> p_trip_id) THEN
    r := r || jsonb_build_object('code', 'ticket', 'niveau', 'bloquant', 'detail', 'Ticket deja rattache a un autre voyage');
  ELSE
    r := r || jsonb_build_object('code', 'ticket', 'niveau', 'ok', 'detail', 'Ticket nouveau');
  END IF;

  -- Ecart avec le releve CBG importe (source officielle)
  IF v_ticket <> '' THEN
    SELECT li.brut, li.tare, coalesce(li.net, li.brut - li.tare) AS net, li.immatriculation, rc.reference
      INTO l
      FROM public.releves_cbg_lignes li JOIN public.releves_cbg rc ON rc.id = li.releve_id
     WHERE upper(btrim(li.ticket)) = v_ticket AND rc.annule_le IS NULL
     ORDER BY rc.importe_le DESC NULLS LAST LIMIT 1;
    IF NOT FOUND THEN
      r := r || jsonb_build_object('code', 'releve_cbg', 'niveau', 'attention',
        'detail', 'Ticket absent des releves CBG importes : comparaison au rapprochement');
    ELSIF l.net IS NOT NULL AND v_brut IS NOT NULL AND v_tare IS NOT NULL AND abs(l.net - (v_brut - v_tare)) > 0.01 THEN
      r := r || jsonb_build_object('code', 'releve_cbg', 'niveau', 'attention', 'ecart_net', round((v_brut - v_tare) - l.net, 3),
        'detail', format('Releve %s : net officiel %s t, lu %s t (le releve CBG fait foi)', l.reference, round(l.net, 3), round(v_brut - v_tare, 3)));
    ELSE
      r := r || jsonb_build_object('code', 'releve_cbg', 'niveau', 'ok', 'detail', 'Concordant avec le releve ' || l.reference);
    END IF;
    IF FOUND AND l.immatriculation IS NOT NULL AND v_immat IS NOT NULL AND public.ocr_immat(l.immatriculation) <> v_immat THEN
      r := r || jsonb_build_object('code', 'releve_cbg_immatriculation', 'niveau', 'attention',
        'detail', 'Immatriculation du releve CBG : ' || l.immatriculation);
    END IF;
  END IF;
  RETURN r;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.controler_lecture_ocr(uuid, jsonb) FROM PUBLIC, anon, authenticated;

-- Valeurs texte d'une proposition : {champ: {valeur, confiance}} -> {champ: valeur}.
CREATE OR REPLACE FUNCTION public.ocr_valeurs_proposees(p_champs jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT coalesce(jsonb_object_agg(key, value -> 'valeur') FILTER (WHERE jsonb_typeof(value -> 'valeur') = 'string'), '{}'::jsonb)
    FROM jsonb_each(coalesce(p_champs, '{}'::jsonb))
$$;
REVOKE EXECUTE ON FUNCTION public.ocr_valeurs_proposees(jsonb) FROM PUBLIC, anon, authenticated;

-- ===================================================================
-- 4. Ecriture : enregistrer, confirmer, rejeter
-- ===================================================================

CREATE OR REPLACE FUNCTION public.ocr_voyage_ecrivable(p_trip_id uuid)
RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.trips WHERE id = p_trip_id) OR NOT public.voyage_permis(p_trip_id) THEN
    RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.ocr_voyage_ecrivable(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.enregistrer_lecture_ocr(
  p_trip_id uuid, p_gabarit_id uuid, p_piece_jointe_id uuid, p_moteur text,
  p_texte_brut text, p_confiance numeric, p_champs jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  c jsonb := coalesce(p_champs, '{}'::jsonb);
  v_champ text; v_def jsonb; v_controles jsonb; v_id uuid;
BEGIN
  PERFORM public.ocr_voyage_ecrivable(p_trip_id);
  IF p_gabarit_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.ocr_gabarits WHERE id = p_gabarit_id) THEN
    RAISE EXCEPTION 'Gabarit OCR introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF p_piece_jointe_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.pieces_jointes pj
        WHERE pj.id = p_piece_jointe_id AND pj.objet_type = 'voyage' AND pj.objet_id = p_trip_id
          AND pj.statut = 'deposee' AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Photo du ticket : piece deposee du meme voyage attendue' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(c) <> 'object' THEN
    RAISE EXCEPTION 'Champs proposes attendus sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  FOR v_champ, v_def IN SELECT key, value FROM jsonb_each(c) LOOP
    IF NOT v_champ = ANY (public.ocr_champs_admis()) THEN
      RAISE EXCEPTION 'Champ OCR inconnu : %', v_champ USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_def) <> 'object'
       OR jsonb_typeof(v_def -> 'valeur') NOT IN ('string', 'null')
       OR (v_def ? 'confiance' AND jsonb_typeof(v_def -> 'confiance') NOT IN ('number', 'null'))
       OR char_length(coalesce(v_def ->> 'valeur', '')) > 200 THEN
      RAISE EXCEPTION 'Champ % : {valeur texte ou null, confiance nombre ou null} attendu', v_champ USING ERRCODE = '22023';
    END IF;
  END LOOP;
  v_controles := public.controler_lecture_ocr(p_trip_id, public.ocr_valeurs_proposees(c));
  INSERT INTO public.lectures_ocr_tickets
    (trip_id, gabarit_id, piece_jointe_id, moteur, texte_brut, confiance, champs_proposes, controles_proposes, cree_par)
  VALUES (p_trip_id, p_gabarit_id, p_piece_jointe_id, btrim(coalesce(p_moteur, '')), p_texte_brut, p_confiance, c, v_controles, auth.uid())
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('id', v_id, 'controles', v_controles);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_lecture_ocr(uuid, uuid, uuid, text, text, numeric, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_lecture_ocr(uuid, uuid, uuid, text, text, numeric, jsonb) TO authenticated;

-- p_valeurs : valeurs saisies ou corrigees par la personne
-- {ticket, mesure_le (horodatage ISO), brut, tare, net?, unite (t|kg),
--  immatriculation?, site?}. Aucune valeur n'est reprise d'office de la
-- proposition : ce qui n'est pas dans p_valeurs n'est pas ecrit.
CREATE OR REPLACE FUNCTION public.confirmer_lecture_ocr(p_lecture_id uuid, p_valeurs jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  x public.lectures_ocr_tickets;
  d jsonb := coalesce(p_valeurs, '{}'::jsonb);
  v_unite text := lower(btrim(coalesce(d ->> 'unite', '')));
  v_div numeric; v_brut numeric; v_tare numeric; v_quand timestamptz;
  v_ticket text := nullif(btrim(coalesce(d ->> 'ticket', '')), '');
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_controles jsonb; v_bloquant text; v_corriges text[]; v_proposees jsonb;
  v_ticket_id uuid;
BEGIN
  SELECT * INTO x FROM public.lectures_ocr_tickets WHERE id = p_lecture_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Lecture OCR introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.ocr_voyage_ecrivable(x.trip_id);
  IF x.statut <> 'propose' THEN
    RAISE EXCEPTION 'Lecture OCR deja decidee (%)', x.statut USING ERRCODE = '22023';
  END IF;
  IF x.piece_jointe_id IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.pieces_jointes pj WHERE pj.id = x.piece_jointe_id AND pj.statut = 'deposee' AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Confirmation impossible sans la photo du ticket deposee (piece jointe)' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(d) <> 'object' THEN
    RAISE EXCEPTION 'Valeurs confirmees attendues sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  IF v_unite NOT IN ('t', 'kg') THEN
    RAISE EXCEPTION 'Unite des poids a confirmer : t ou kg' USING ERRCODE = '22023';
  END IF;
  v_div := CASE WHEN v_unite = 'kg' THEN 1000 ELSE 1 END;
  v_brut := round(public.ocr_nombre(d -> 'brut') / v_div, 3);
  v_tare := round(public.ocr_nombre(d -> 'tare') / v_div, 3);
  BEGIN
    v_quand := nullif(btrim(coalesce(d ->> 'mesure_le', '')), '')::timestamptz;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'Date et heure de pesee illisibles' USING ERRCODE = '22023';
  END;
  IF v_ticket IS NULL OR v_brut IS NULL OR v_tare IS NULL OR v_quand IS NULL THEN
    RAISE EXCEPTION 'Ticket, date et heure, brut et tare confirmes requis' USING ERRCODE = '22023';
  END IF;
  v_controles := public.controler_lecture_ocr(x.trip_id, d);
  SELECT string_agg(e ->> 'detail', ' ; ') INTO v_bloquant
    FROM jsonb_array_elements(v_controles) e WHERE e ->> 'niveau' = 'bloquant';
  IF v_bloquant IS NOT NULL THEN
    RAISE EXCEPTION 'Controle bloquant : %', v_bloquant USING ERRCODE = '22023';
  END IF;
  IF v_motif IS NULL AND EXISTS (SELECT 1 FROM jsonb_array_elements(v_controles) e
                                  WHERE e ->> 'code' = 'immatriculation' AND e ->> 'niveau' <> 'ok'
                                    AND public.ocr_immat(d ->> 'immatriculation') IS NOT NULL) THEN
    RAISE EXCEPTION 'Immatriculation differente du camion du voyage : motif obligatoire' USING ERRCODE = '22023';
  END IF;
  -- Champs corriges par la personne (valeur confirmee differente de la proposition).
  v_proposees := public.ocr_valeurs_proposees(x.champs_proposes);
  SELECT coalesce(array_agg(k ORDER BY k), '{}') INTO v_corriges
    FROM unnest(public.ocr_champs_admis()) k
   WHERE d ? k AND upper(btrim(coalesce(d ->> k, ''))) IS DISTINCT FROM upper(btrim(coalesce(v_proposees ->> k, '')));
  -- Ecriture par la fonction existante (droits, perimetre, etat du voyage,
  -- numero libre, reconciliation cloturee : ses controles s'appliquent).
  v_ticket_id := public.rattacher_ticket_cbg(x.trip_id, v_ticket, v_brut, v_tare, v_quand,
    'Lecture OCR ' || x.id::text || ' (photo ' || x.piece_jointe_id::text || ')', v_motif);
  UPDATE public.lectures_ocr_tickets
     SET statut = 'confirme', valeurs_confirmees = d, champs_corriges = v_corriges, controles_confirmes = v_controles,
         ticket_pesee_id = v_ticket_id, motif = v_motif, decide_par = auth.uid(), decide_le = now()
   WHERE id = x.id;
  RETURN v_ticket_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.confirmer_lecture_ocr(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirmer_lecture_ocr(uuid, jsonb, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.rejeter_lecture_ocr(p_lecture_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE x public.lectures_ocr_tickets;
BEGIN
  SELECT * INTO x FROM public.lectures_ocr_tickets WHERE id = p_lecture_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Lecture OCR introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.ocr_voyage_ecrivable(x.trip_id);
  IF x.statut <> 'propose' THEN
    RAISE EXCEPTION 'Lecture OCR deja decidee (%)', x.statut USING ERRCODE = '22023';
  END IF;
  IF char_length(btrim(coalesce(p_motif, ''))) < 5 THEN
    RAISE EXCEPTION 'Motif du rejet obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.lectures_ocr_tickets
     SET statut = 'rejete', motif = btrim(p_motif), decide_par = auth.uid(), decide_le = now()
   WHERE id = x.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rejeter_lecture_ocr(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rejeter_lecture_ocr(uuid, text) TO authenticated;
