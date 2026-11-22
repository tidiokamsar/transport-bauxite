/*
  # Socle commun des fiches : les quatre gestes (D-138), pilote FR

  Decision du proprietaire du 2026-11-22 (revue fonctionnelle, changements
  n° 2, 3, 4, 5, 6 et 8) et demande complementaire du meme jour : le cycle
  physique du camion est separe de la validation administrative des tonnes.

  1. Quatre etats visibles (imprimee, saisie, validee, annulee, plus
     « a corriger ») : `fiche_etat_visible`, table de correspondance
     `v_fiches_etats_visibles`. Les seize etats D-089 restent en base ;
     aucune ligne existante n'est modifiee.
  2. Un seul gabarit par fiche, pour l'impression ET la saisie : la derniere
     version active de `documents_modeles` du type de fiche
     (`fiche_gabarit`, `v_fiches_gabarits`). `fiches_catalogue.champs`
     reste descriptif et n'est plus lu par l'impression ni par la saisie.
     FR passe en version 3 (etapes horodatees, compteurs, numero du ticket
     CBG, observations, signatures ; aucun poids).
  3. Une feuille imprimee = une fiche numerotee du cycle : `imprimer_fiche`
     (creation ou reprise de la fiche existante, puis trace),
     `imprimer_fiches_rotation_poste` (lot du poste depuis le Dispatch),
     `tracer_impression_fiche` (qui, quand, pour quel agent, depuis quel
     objet ; reimpression = copie identifiee, meme numero). Contenu imprime
     et saisi : `fiche_feuille` ; numero tape ou scanne : `trouver_fiche`.
  4. Scan joint a la fiche : type de piece `fiche` (D-083).
  5. Saisie FR en un geste : `saisir_fiche_rotation` (retour, lignes,
     fin de saisie, soumission, controle). Rien ne compte avant validation :
     `valider_fiche` applique alors les compteurs (`saisir_releve_compteur`)
     et le numero de ticket (`saisir_releve_terrain_kogon`, source B sans
     poids) par les fonctions metier existantes ; le controle liste les
     ecarts avec ce que SIGTB connait, sans rien corriger ; le refus reste
     `renvoyer_fiche_correction` (motif).
  6. Cycle physique separe : la FR n'avance jamais l'etat du voyage (le
     suivi en direct reste `avancer_voyage`) ; ses heures sont confrontees au
     journal du voyage. `controles_avant_affectation` ne compte comme
     concurrente qu'une rotation physiquement en cours.
  7. Aucune seconde pesee KOGON : la saisie FR refuse tout poids ;
     `rapprocher_pesees` ne classe plus « donnees incompletes » un ticket
     venu d'une FR validee ; `actualiser_reconciliation` retient le numero
     de ticket de la FR validee et le poids du releve CBG.
  8. `v_fiches_origine` completee (etat visible, agent destinataire, objet
     d'origine, scans, motif du renvoi) ; `v_voyages_fiches` (voyage -> FR).

  Additive et idempotente : CREATE OR REPLACE, IF NOT EXISTS, ON CONFLICT.
  Fonctions reprises de leur derniere definition : controler_fiche et
  valider_fiche (20261121215000), rapprocher_pesees et
  actualiser_reconciliation (20261121180000), controles_avant_affectation
  (20261127000000), piece_resoudre_objet (20261129110000),
  piece_objet_lisible et v_fiches_origine (20261130090000).
*/

-- =====================================================================
-- 1. Quatre etats visibles
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_etat_visible(p_etat text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE
    WHEN p_etat IN ('a_preparer', 'preparee', 'a_imprimer', 'imprimee', 'a_remettre', 'remise_agent',
                    'en_utilisation', 'retournee', 'a_saisir') THEN 'imprimee'
    WHEN p_etat IN ('saisie_en_cours', 'saisie_terminee', 'a_controler') THEN 'saisie'
    WHEN p_etat = 'a_corriger' THEN 'a_corriger'
    WHEN p_etat IN ('validee', 'archivee') THEN 'validee'
    WHEN p_etat = 'annulee' THEN 'annulee'
  END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_etat_visible(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_etat_visible(text) TO authenticated, service_role;

CREATE OR REPLACE VIEW public.v_fiches_etats_visibles WITH (security_invoker = true) AS
SELECT x.etat, public.fiche_etat_visible(x.etat) AS etat_visible, x.ordre
  FROM (VALUES ('a_preparer', 1), ('preparee', 2), ('a_imprimer', 3), ('imprimee', 4), ('a_remettre', 5),
               ('remise_agent', 6), ('en_utilisation', 7), ('retournee', 8), ('a_saisir', 9), ('saisie_en_cours', 10),
               ('saisie_terminee', 11), ('a_controler', 12), ('a_corriger', 13), ('validee', 14), ('archivee', 15),
               ('annulee', 16)) AS x(etat, ordre);
REVOKE ALL ON public.v_fiches_etats_visibles FROM PUBLIC, anon;
GRANT SELECT ON public.v_fiches_etats_visibles TO authenticated, service_role;

-- =====================================================================
-- 2. Gabarit unique : derniere version active du modele du type de fiche
-- =====================================================================
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, 3, m.nom, m.famille, m.module, 'paysage', m.objectif,
  '[{"type":"entete","champs":["fiche","date","site","poste","engin","chauffeur","agent"]},
    {"type":"grille","cle":"rotations","titre":"Rotations du camion","lignes_libres":3,"colonnes":[
      {"cle":"rang","libelle":"N°","type":"rang"},
      {"cle":"voyage","libelle":"Voyage","type":"voyage"},
      {"cle":"depart_vide","libelle":"Départ à vide","type":"heure"},
      {"cle":"arrivee_chargement","libelle":"Arrivée chargement","type":"heure","etat_voyage":"AT_LOADING"},
      {"cle":"depart_charge","libelle":"Départ chargé","type":"heure","etat_voyage":"IN_TRANSIT"},
      {"cle":"arrivee_depot","libelle":"Arrivée dépôt","type":"heure","etat_voyage":"AT_DESTINATION"},
      {"cle":"dechargement","libelle":"Déchargement","type":"heure","etat_voyage":"DELIVERED"},
      {"cle":"km_depart","libelle":"Compteur départ (km)","type":"km","moment":"depart_charge","heure":"depart_charge"},
      {"cle":"km_arrivee","libelle":"Compteur arrivée (km)","type":"km","moment":"arrivee_depot","heure":"arrivee_depot"},
      {"cle":"ticket_cbg","libelle":"N° ticket CBG","type":"ticket"},
      {"cle":"observations","libelle":"Observations","type":"texte"}]},
    {"type":"observations","libelle":"Observations générales"},
    {"type":"consignes","texte":"Heures au format HH:MM. Ne rien effacer : barrer et parapher. Noter le numéro du ticket CBG, pas le poids : le poids officiel vient du relevé CBG."},
    {"type":"signatures","cases":[{"role":"agent","libelle":"Agent de terrain ou chauffeur"},{"role":"chef_poste","libelle":"Visa du chef de poste"}]}]'::jsonb,
  m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.code = 'FR' AND m.version = 2
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT c.modele_code, 3, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
  FROM public.documents_circuits c
 WHERE c.modele_code = 'FR' AND c.modele_version = 2 AND c.actif
   AND EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = 'FR' AND m.version = 3)
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

CREATE OR REPLACE VIEW public.v_fiches_gabarits WITH (security_invoker = true) AS
SELECT DISTINCT ON (m.type_fiche) m.type_fiche, m.code, m.version, m.nom, m.orientation, m.objectif, m.sections
  FROM public.documents_modeles m
 WHERE m.actif AND m.type_fiche IS NOT NULL
 ORDER BY m.type_fiche, m.version DESC;
REVOKE ALL ON public.v_fiches_gabarits FROM PUBLIC, anon;
GRANT SELECT ON public.v_fiches_gabarits TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.fiche_gabarit(p_type text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('code', m.code, 'version', m.version, 'nom', m.nom, 'orientation', m.orientation,
                            'objectif', m.objectif, 'sections', m.sections)
    FROM public.documents_modeles m
   WHERE m.actif AND m.type_fiche = p_type
   ORDER BY m.version DESC LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_gabarit(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_gabarit(text) TO authenticated, service_role;

-- Colonnes de la grille du gabarit, dans l'ordre du papier (nature : heure, km...).
CREATE OR REPLACE FUNCTION public.fiche_gabarit_colonnes(p_type text, p_nature text DEFAULT NULL)
RETURNS SETOF jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT x.c FROM jsonb_array_elements(coalesce(public.fiche_gabarit(p_type) -> 'sections', '[]'::jsonb)) AS s(sec)
         CROSS JOIN LATERAL jsonb_array_elements(coalesce(s.sec -> 'colonnes', '[]'::jsonb)) WITH ORDINALITY AS x(c, n)
   WHERE s.sec ->> 'type' = 'grille' AND (p_nature IS NULL OR x.c ->> 'type' = p_nature)
   ORDER BY x.n;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_gabarit_colonnes(text, text) FROM PUBLIC, anon, authenticated;

-- Ligne FR au gabarit unique : ses etapes portent le marqueur du gabarit.
CREATE OR REPLACE FUNCTION public.fiche_ligne_socle(p_etapes jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT coalesce(jsonb_typeof(p_etapes) = 'array'
     AND EXISTS (SELECT 1 FROM jsonb_array_elements(p_etapes) e WHERE jsonb_typeof(e) = 'object' AND e ? 'gabarit'), false);
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_socle(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_ligne_socle(jsonb) TO authenticated, service_role;

-- Heure d'une etape d'une ligne au gabarit unique.
CREATE OR REPLACE FUNCTION public.fiche_ligne_heure(p_etapes jsonb, p_cle text)
RETURNS timestamptz LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT (e ->> 'quand')::timestamptz FROM jsonb_array_elements(
           CASE WHEN jsonb_typeof(p_etapes) = 'array' THEN p_etapes ELSE '[]'::jsonb END) e
   WHERE jsonb_typeof(e) = 'object' AND e ->> 'cle' = p_cle LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_heure(jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_ligne_heure(jsonb, text) TO authenticated, service_role;

-- Releve KOGON ecrit par la validation d'une FR (identifiant = ligne de fiche).
CREATE OR REPLACE FUNCTION public.releve_kogon_de_fiche(p_client_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.fiches_rotations_lignes l WHERE l.id = p_client_id);
$$;
REVOKE EXECUTE ON FUNCTION public.releve_kogon_de_fiche(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 3. Impression : une feuille = une fiche numerotee, impression tracee
-- =====================================================================
CREATE OR REPLACE FUNCTION public.tracer_impression_fiche(
  p_id uuid, p_agent text DEFAULT NULL, p_agent_profile_id uuid DEFAULT NULL,
  p_objet_type text DEFAULT NULL, p_objet_id uuid DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_id, NULL, NULL);
  v_agent text := nullif(btrim(coalesce(p_agent, '')), '');
  v_copie integer; v_donnees jsonb; v_gabarit jsonb := public.fiche_gabarit(f.type);
BEGIN
  IF f.etat IN ('annulee', 'a_preparer') THEN
    RAISE EXCEPTION 'Fiche % (%) : impression impossible', f.numero, f.etat USING ERRCODE = '22023';
  END IF;
  IF p_objet_type IS NOT NULL AND p_objet_type NOT IN ('voyage', 'poste', 'engin', 'cuve', 'dispatch', 'fiche') THEN
    RAISE EXCEPTION 'Objet d''origine inconnu : %', p_objet_type USING ERRCODE = '22023';
  END IF;
  IF v_agent IS NULL AND p_agent_profile_id IS NOT NULL THEN
    SELECT nullif(btrim(coalesce(full_name, '')), '') INTO v_agent FROM public.profiles WHERE id = p_agent_profile_id;
  END IF;
  -- Agent destinataire : modifiable tant que la feuille n'est pas remise.
  IF v_agent IS NOT NULL AND f.etat IN ('preparee', 'a_imprimer', 'imprimee', 'a_remettre')
     AND (f.agent IS DISTINCT FROM v_agent OR f.agent_profile_id IS DISTINCT FROM coalesce(p_agent_profile_id, f.agent_profile_id)) THEN
    UPDATE public.fiches_terrain SET agent = v_agent, agent_profile_id = coalesce(p_agent_profile_id, agent_profile_id) WHERE id = p_id;
  END IF;
  v_copie := f.nb_impressions + 1;
  UPDATE public.fiches_terrain SET nb_impressions = v_copie, imprime_le = now() WHERE id = p_id;
  v_donnees := jsonb_strip_nulls(jsonb_build_object('exemplaire', v_copie, 'copie_no', CASE WHEN v_copie > 1 THEN v_copie - 1 END,
    'agent', coalesce(v_agent, f.agent), 'agent_profile_id', coalesce(p_agent_profile_id, f.agent_profile_id),
    'objet_type', p_objet_type, 'objet_id', p_objet_id,
    'modele', v_gabarit ->> 'code', 'modele_version', (v_gabarit ->> 'version')::integer));
  IF v_copie = 1 AND f.etat IN ('preparee', 'a_imprimer') THEN
    PERFORM public.fiche_passer(p_id, 'imprimee', 'impression', p_motif, v_donnees);
  ELSE
    PERFORM public.fiche_journaliser(p_id, CASE WHEN v_copie = 1 THEN 'impression' ELSE 'reimpression' END, f.etat,
      coalesce(nullif(btrim(coalesce(p_motif, '')), ''), CASE WHEN v_copie > 1 THEN 'Copie n° ' || (v_copie - 1) END), v_donnees);
  END IF;
  RETURN v_copie;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.tracer_impression_fiche(uuid, text, uuid, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tracer_impression_fiche(uuid, text, uuid, text, uuid, text) TO authenticated;

-- Impression depuis un module : reprend la fiche active de l'objet (meme
-- type, engin ou cuve, jour, shift recouvrant), sinon la cree, puis trace.
-- FR depuis un voyage : camion, date, site de depart et shift du voyage.
CREATE OR REPLACE FUNCTION public.imprimer_fiche(
  p_type text, p_date date DEFAULT NULL, p_site_id uuid DEFAULT NULL, p_shift_id uuid DEFAULT NULL,
  p_vehicle_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL, p_stockage_id uuid DEFAULT NULL,
  p_poste_id uuid DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_agent text DEFAULT NULL,
  p_agent_profile_id uuid DEFAULT NULL, p_objet_type text DEFAULT NULL, p_objet_id uuid DEFAULT NULL,
  p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  t public.trips; v_date date := p_date; v_site uuid := p_site_id; v_shift uuid := p_shift_id;
  v_engin uuid := p_vehicle_id; v_chauffeur uuid := p_driver_id; v_poste uuid := p_poste_id;
  v_id uuid; v_numero text; v_creee boolean := false; v_copie integer;
  v_objet text := p_objet_type; v_objet_id uuid := p_objet_id;
BEGIN
  IF public.fiche_module(p_type) IS NULL THEN
    RAISE EXCEPTION 'Type de fiche inconnu : %', p_type USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(public.fiche_module(p_type)) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis sur %', public.fiche_module(p_type) USING ERRCODE = '42501';
  END IF;
  IF p_trip_id IS NOT NULL THEN
    IF NOT public.voyage_permis(p_trip_id) THEN
      RAISE EXCEPTION 'Voyage hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO t FROM public.trips WHERE id = p_trip_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002'; END IF;
    IF t.vehicle_id IS NULL THEN
      RAISE EXCEPTION 'Voyage % sans camion : l''affecter avant d''imprimer sa fiche', t.reference USING ERRCODE = '22023';
    END IF;
    v_date := coalesce(v_date, t.planned_date); v_site := coalesce(v_site, t.departure_site_id);
    v_shift := coalesce(v_shift, t.shift_id); v_engin := coalesce(v_engin, t.vehicle_id);
    v_chauffeur := coalesce(v_chauffeur, t.driver_id);
    v_objet := coalesce(v_objet, 'voyage'); v_objet_id := coalesce(v_objet_id, t.id);
  END IF;
  IF v_date IS NULL OR v_site IS NULL THEN
    RAISE EXCEPTION 'Date et site requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  IF v_poste IS NULL AND v_shift IS NOT NULL THEN
    SELECT p.id INTO v_poste FROM public.postes p WHERE p.date_poste = v_date AND p.site_id = v_site AND p.shift_id = v_shift;
  END IF;
  -- Fiche active de l'objet : reimpression (copie identifiee, meme numero).
  SELECT f.id, f.numero INTO v_id, v_numero FROM public.fiches_terrain f
   WHERE f.type = p_type AND f.date_fiche = v_date AND f.etat <> 'annulee'
     AND ((v_engin IS NOT NULL AND f.vehicle_id = v_engin)
          OR (v_engin IS NULL AND p_stockage_id IS NOT NULL AND f.stockage_id = p_stockage_id))
     AND (f.shift_id IS NULL OR v_shift IS NULL OR f.shift_id = v_shift)
   ORDER BY f.numero LIMIT 1;
  IF v_id IS NULL THEN
    IF p_type IN ('rotations', 'pointage_engins', 'carburant') THEN
      v_id := public.creer_fiche(p_type, v_date, v_site, v_shift, v_engin, v_chauffeur, p_stockage_id, v_poste,
        p_trip_id, p_agent, '{}'::jsonb, NULL, false, NULL, NULL);
    ELSE
      v_id := public.creer_fiche_metier(p_type, v_date, v_site, v_engin, v_chauffeur, p_agent, NULL);
    END IF;
    v_creee := true;
    SELECT f.numero INTO v_numero FROM public.fiches_terrain f WHERE f.id = v_id;
  END IF;
  v_copie := public.tracer_impression_fiche(v_id, p_agent, p_agent_profile_id,
    coalesce(v_objet, CASE WHEN v_poste IS NOT NULL THEN 'poste' WHEN v_engin IS NOT NULL THEN 'engin'
                           WHEN p_stockage_id IS NOT NULL THEN 'cuve' END),
    coalesce(v_objet_id, v_poste, v_engin, p_stockage_id), p_motif);
  RETURN jsonb_build_object('fiche_id', v_id, 'numero', v_numero, 'exemplaire', v_copie, 'creee', v_creee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.imprimer_fiche(text, date, uuid, uuid, uuid, uuid, uuid, uuid, uuid, text, uuid, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.imprimer_fiche(text, date, uuid, uuid, uuid, uuid, uuid, uuid, uuid, text, uuid, text, uuid, text) TO authenticated;

-- Lot du poste depuis le Dispatch : une FR par camion affecte (generation
-- idempotente D-089), chaque feuille tracee depuis le poste.
CREATE OR REPLACE FUNCTION public.imprimer_fiches_rotation_poste(
  p_date date, p_site_id uuid, p_shift_id uuid, p_agent text DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS TABLE (fiche_id uuid, numero text, vehicle_id uuid, exemplaire integer, creee boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
#variable_conflict use_column
DECLARE g record; v_poste uuid;
BEGIN
  IF p_shift_id IS NULL THEN
    RAISE EXCEPTION 'Shift requis : le lot de feuilles est celui d''un poste' USING ERRCODE = '22023';
  END IF;
  SELECT p.id INTO v_poste FROM public.postes p WHERE p.date_poste = p_date AND p.site_id = p_site_id AND p.shift_id = p_shift_id;
  FOR g IN SELECT * FROM public.generer_fiches_rotation(p_date, p_site_id, p_shift_id, 'camion_shift', p_agent) LOOP
    fiche_id := g.fiche_id; numero := g.numero; vehicle_id := g.vehicle_id; creee := g.creee;
    exemplaire := public.tracer_impression_fiche(g.fiche_id, p_agent, NULL,
      CASE WHEN v_poste IS NOT NULL THEN 'poste' ELSE 'dispatch' END, v_poste, p_motif);
    RETURN NEXT;
  END LOOP;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.imprimer_fiches_rotation_poste(date, uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.imprimer_fiches_rotation_poste(date, uuid, uuid, text, text) TO authenticated;

-- Contenu d'une feuille : en-tete, gabarit, lignes prevues et saisies,
-- ecarts du dernier controle. Meme objet pour l'impression et la saisie.
CREATE OR REPLACE FUNCTION public.fiche_feuille(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE f public.fiches_terrain; v_module text; v_auteurs uuid[];
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_id;
  IF NOT FOUND OR NOT public.site_permis(f.site_id)
     OR NOT (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Fiche introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  v_module := public.fiche_module(f.type);
  SELECT array_agg(DISTINCT j.auteur) INTO v_auteurs FROM public.fiches_journal j
   WHERE j.fiche_id = f.id AND j.auteur IS NOT NULL
     AND j.action IN ('saisie', 'saisie_anticipee', 'correction', 'brouillon', 'fin_saisie', 'debut_saisie');
  RETURN jsonb_build_object(
    'fiche', jsonb_build_object(
      'id', f.id, 'numero', f.numero, 'type', f.type, 'module', v_module, 'date_fiche', f.date_fiche,
      'etat', f.etat, 'etat_visible', public.fiche_etat_visible(f.etat), 'version', f.version,
      'site_id', f.site_id, 'site', (SELECT s.name FROM public.sites s WHERE s.id = f.site_id),
      'shift_id', f.shift_id, 'shift', (SELECT w.display_name FROM public.work_shifts w WHERE w.id = f.shift_id),
      'shift_debut', (SELECT w.start_time FROM public.work_shifts w WHERE w.id = f.shift_id),
      'poste_id', f.poste_id, 'poste_date', (SELECT p.date_poste FROM public.postes p WHERE p.id = f.poste_id),
      'vehicle_id', f.vehicle_id, 'engin', (SELECT v.registration FROM public.vehicles v WHERE v.id = f.vehicle_id),
      'driver_id', f.driver_id, 'chauffeur', (SELECT d.name FROM public.drivers d WHERE d.id = f.driver_id),
      'agent', f.agent, 'nb_impressions', f.nb_impressions, 'imprime_le', f.imprime_le, 'note', f.note,
      'nb_ecarts', f.nb_ecarts, 'saisie_le', f.saisie_le, 'valide_le', f.valide_le,
      'motif_renvoi', (SELECT j.motif FROM public.fiches_journal j WHERE j.fiche_id = f.id AND j.action = 'renvoi_correction'
                        ORDER BY j.survenu_le DESC LIMIT 1),
      'saisie_par_moi', coalesce(auth.uid() = ANY (coalesce(v_auteurs, '{}'::uuid[])) OR f.saisie_par = auth.uid(), false),
      'peut_ecrire', public.has_module_write(v_module)),
    'societe', public.document_societe(),
    'gabarit', public.fiche_gabarit(f.type),
    'prevues', CASE WHEN f.type = 'rotations' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('trip_id', t.id, 'reference', t.reference, 'etat', t.etat,
               'origine', (SELECT s.name FROM public.sites s WHERE s.id = t.departure_site_id),
               'destination', (SELECT s.name FROM public.sites s WHERE s.id = t.arrival_site_id),
               'chauffeur', (SELECT d.name FROM public.drivers d WHERE d.id = t.driver_id))
             ORDER BY t.shift_sequence NULLS LAST, t.reference)
        FROM public.trips t
       WHERE t.vehicle_id = f.vehicle_id AND t.planned_date = f.date_fiche AND t.etat <> 'CANCELLED'
         AND (f.shift_id IS NULL OR t.shift_id IS NULL OR t.shift_id = f.shift_id)), '[]'::jsonb) ELSE '[]'::jsonb END,
    'lignes', CASE WHEN f.type = 'rotations' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'rang', l.rang, 'trip_id', l.trip_id,
               'reference', (SELECT t.reference FROM public.trips t WHERE t.id = l.trip_id),
               'etapes', l.etapes, 'km_depart', l.km_depart, 'km_arrivee', l.km_arrivee,
               'ticket_cbg', l.ticket_cbg, 'observations', l.observations, 'socle', public.fiche_ligne_socle(l.etapes))
             ORDER BY l.rang)
        FROM public.fiches_rotations_lignes l WHERE l.fiche_id = f.id), '[]'::jsonb) ELSE '[]'::jsonb END,
    'ecarts', coalesce((SELECT jsonb_agg(jsonb_build_object('code', e.code, 'gravite', e.gravite, 'libelle', e.libelle,
                 'objet', e.objet, 'attendu', e.attendu, 'constate', e.constate) ORDER BY e.gravite, e.code)
        FROM public.fiches_ecarts e WHERE e.fiche_id = f.id AND e.controle_no = f.controle_no), '[]'::jsonb));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_feuille(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_feuille(uuid) TO authenticated;

-- Numero tape ou scanne : identifiant de la fiche (perimetre et droit de lecture).
CREATE OR REPLACE FUNCTION public.trouver_fiche(p_numero text)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT f.id FROM public.fiches_terrain f
   WHERE upper(btrim(f.numero)) = upper(btrim(coalesce(p_numero, '')))
     AND public.site_permis(f.site_id)
     AND (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin())
   LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.trouver_fiche(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.trouver_fiche(text) TO authenticated;

-- =====================================================================
-- 4. Scan joint a la fiche (D-083)
-- =====================================================================
DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pieces_jointes'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%objet_type%' LOOP
    EXECUTE format('ALTER TABLE public.pieces_jointes DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_objet_type_check
  CHECK (objet_type IN ('voyage', 'ticket_pesee_cbg', 'releve_compteur', 'releve_cbg',
                        'livraison_carburant_cbg', 'document',
                        'pneu', 'pneu_inspection', 'pneu_intervention', 'cachet', 'fiche'));

-- =====================================================================
-- 5. Saisie de la FR en un geste (gabarit unique), rien ne compte avant
--    validation
-- =====================================================================
-- Une ligne par rotation : {rang, trip_id, etapes: {cle: heure}, km_depart,
-- km_arrivee, ticket_cbg, observations}. Les cles d'etapes sont celles des
-- colonnes « heure » du gabarit. Aucun poids : le poids officiel vient du
-- releve CBG. Les lignes sont rangees sur la fiche (fiches_rotations_lignes)
-- sans toucher au voyage ; la fiche passe ensuite au controle.
CREATE OR REPLACE FUNCTION public.saisir_fiche_rotation(
  p_fiche_id uuid, p_lignes jsonb, p_observations text DEFAULT NULL, p_motif text DEFAULT NULL,
  p_version integer DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_fiche_id, 'rotations', p_version);
  g jsonb := public.fiche_gabarit('rotations');
  v_cles text[]; x jsonb; k text; v_q timestamptz; v_prec timestamptz; v_etapes jsonb; v_rang integer;
  v_rangs integer[] := '{}'; v_ticket text; v_tickets text[] := '{}'; v_km text; v_ecarts integer;
  num CONSTANT text := '^\s*\d+([.,]\d+)?\s*$';
BEGIN
  IF f.etat IN ('saisie_terminee', 'a_controler') THEN
    RAISE EXCEPTION 'Fiche % deja saisie, en attente de validation : le valideur la renvoie a corriger si besoin', f.numero
      USING ERRCODE = '22023';
  END IF;
  IF f.etat IN ('validee', 'archivee', 'annulee') THEN
    RAISE EXCEPTION 'Fiche % (%) : protegee, aucune saisie', f.numero, public.fiche_etat_visible(f.etat) USING ERRCODE = '22023';
  END IF;
  IF f.etat IN ('a_preparer', 'a_imprimer') THEN
    RAISE EXCEPTION 'Fiche % non imprimee : imprimer la feuille avant de la saisir', f.numero USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(p_lignes) IS DISTINCT FROM 'array' OR jsonb_array_length(p_lignes) = 0 THEN
    RAISE EXCEPTION 'Au moins une rotation a saisir' USING ERRCODE = '22023';
  END IF;
  SELECT array_agg(c ->> 'cle') INTO v_cles FROM public.fiche_gabarit_colonnes('rotations', 'heure') c;
  -- Retour de la feuille (geste 3) : la saisie vaut retour.
  IF f.etat IN ('preparee', 'imprimee', 'a_remettre', 'remise_agent', 'en_utilisation') THEN
    PERFORM public.suivre_fiche(p_fiche_id, 'retournee', NULL, now());
  END IF;
  FOR x IN SELECT e FROM jsonb_array_elements(p_lignes) AS q(e) LOOP
    IF jsonb_typeof(x) <> 'object' THEN
      RAISE EXCEPTION 'Rotation attendue sous forme d''objet' USING ERRCODE = '22023';
    END IF;
    IF x ?| ARRAY['brut', 'tare', 'net', 'poids', 'tonnage'] THEN
      RAISE EXCEPTION 'Aucune pesee KOGON : le poids officiel vient du releve CBG, la FR porte le seul numero du ticket'
        USING ERRCODE = '22023';
    END IF;
    IF coalesce(x ->> 'rang', '') !~ '^\d+$' OR (x ->> 'rang')::integer <= 0 THEN
      RAISE EXCEPTION 'Numero de rotation entier positif requis' USING ERRCODE = '22023';
    END IF;
    v_rang := (x ->> 'rang')::integer;
    IF v_rang = ANY (v_rangs) THEN
      RAISE EXCEPTION 'Rotation % en double sur la saisie', v_rang USING ERRCODE = '22023';
    END IF;
    v_rangs := v_rangs || v_rang;
    IF jsonb_typeof(coalesce(x -> 'etapes', '{}'::jsonb)) <> 'object' THEN
      RAISE EXCEPTION 'Rotation % : etapes attendues sous forme d''objet', v_rang USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_object_keys(coalesce(x -> 'etapes', '{}'::jsonb)) AS o(cle) WHERE o.cle <> ALL (v_cles)) THEN
      RAISE EXCEPTION 'Rotation % : etape inconnue du gabarit FR', v_rang USING ERRCODE = '22023';
    END IF;
    v_etapes := jsonb_build_array(jsonb_build_object('gabarit', g ->> 'code', 'version', (g ->> 'version')::integer));
    v_prec := NULL;
    FOREACH k IN ARRAY v_cles LOOP
      IF nullif(btrim(coalesce(x -> 'etapes' ->> k, '')), '') IS NOT NULL THEN
        BEGIN
          v_q := (x -> 'etapes' ->> k)::timestamptz;
        EXCEPTION WHEN others THEN
          RAISE EXCEPTION 'Rotation % : heure illisible (%)', v_rang, k USING ERRCODE = '22023';
        END;
        IF v_q > now() + interval '5 minutes' THEN
          RAISE EXCEPTION 'Rotation % : heure dans le futur (%)', v_rang, k USING ERRCODE = '22023';
        END IF;
        IF v_prec IS NOT NULL AND v_q < v_prec THEN
          RAISE EXCEPTION 'Rotation % : heures dans le desordre (% avant l''etape precedente)', v_rang, k USING ERRCODE = '22023';
        END IF;
        v_prec := v_q;
        v_etapes := v_etapes || jsonb_build_object('cle', k, 'quand', v_q);
      END IF;
    END LOOP;
    FOREACH k IN ARRAY ARRAY['km_depart', 'km_arrivee'] LOOP
      v_km := nullif(btrim(coalesce(x ->> k, '')), '');
      IF v_km IS NOT NULL AND v_km !~ num THEN
        RAISE EXCEPTION 'Rotation % : compteur illisible (%)', v_rang, k USING ERRCODE = '22023';
      END IF;
    END LOOP;
    v_ticket := nullif(btrim(coalesce(x ->> 'ticket_cbg', '')), '');
    IF v_ticket IS NOT NULL THEN
      IF upper(v_ticket) = ANY (v_tickets) THEN
        RAISE EXCEPTION 'Ticket CBG % porte deux fois sur la fiche', v_ticket USING ERRCODE = '23505';
      END IF;
      v_tickets := v_tickets || upper(v_ticket);
    END IF;
    PERFORM public.saisir_ligne_rotation(p_fiche_id, v_rang, jsonb_strip_nulls(jsonb_build_object(
      'trip_id', nullif(x ->> 'trip_id', ''),
      'etapes', v_etapes,
      'depart_le', (SELECT min((e ->> 'quand')::timestamptz) FROM jsonb_array_elements(v_etapes) e WHERE e ? 'quand'),
      'arrivee_le', (SELECT max((e ->> 'quand')::timestamptz) FROM jsonb_array_elements(v_etapes) e WHERE e ? 'quand'),
      'km_depart', replace(nullif(btrim(coalesce(x ->> 'km_depart', '')), ''), ',', '.'),
      'km_arrivee', replace(nullif(btrim(coalesce(x ->> 'km_arrivee', '')), ''), ',', '.'),
      'ticket_cbg', v_ticket,
      'observations', nullif(btrim(coalesce(x ->> 'observations', '')), ''))), p_motif);
  END LOOP;
  PERFORM public.terminer_saisie_fiche(p_fiche_id, p_observations);
  PERFORM public.soumettre_fiche_controle(p_fiche_id, NULL);
  v_ecarts := public.controler_fiche(p_fiche_id);
  RETURN jsonb_build_object('fiche_id', p_fiche_id, 'numero', f.numero, 'etat_visible', 'saisie', 'ecarts', v_ecarts);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_fiche_rotation(uuid, jsonb, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_fiche_rotation(uuid, jsonb, text, text, integer) TO authenticated;

-- Ecarts d'une ligne FR au gabarit unique avec ce que SIGTB connait.
-- Ecrit dans pg_temp.ecarts_fiche (cree par controler_fiche) ; ne corrige rien.
CREATE OR REPLACE FUNCTION public.fiche_rotation_ecarts_socle(p_fiche_id uuid, p_ligne_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  l public.fiches_rotations_lignes; t public.trips; c jsonb; v_q timestamptz; v_ev timestamptz;
  v_val numeric; v_km numeric; v_autre text; v_immat text;
BEGIN
  SELECT * INTO l FROM public.fiches_rotations_lignes WHERE id = p_ligne_id;
  SELECT * INTO t FROM public.trips WHERE id = l.trip_id;
  IF NOT FOUND THEN RETURN; END IF;
  -- Ticket : numero seul, jamais de poids.
  IF l.ticket_cbg IS NOT NULL THEN
    SELECT x.ticket INTO v_autre FROM (
      SELECT k.ticket FROM public.v_tickets_pesee_cbg_effectifs k WHERE k.trip_id = t.id
      UNION ALL
      SELECT r.ticket FROM public.releves_terrain_kogon r
       WHERE r.trip_id = t.id AND r.client_id <> l.id AND r.ticket IS NOT NULL
         AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon r2 WHERE r2.remplace_id = r.id)) x
     WHERE upper(btrim(x.ticket)) <> upper(btrim(l.ticket_cbg)) LIMIT 1;
    IF v_autre IS NOT NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_different', 'alerte', 'Ticket CBG de la fiche different du ticket connu du voyage',
        t.reference, v_autre, l.ticket_cbg);
    END IF;
    v_autre := NULL;
    SELECT tr.reference INTO v_autre FROM public.trips tr
     WHERE tr.id <> t.id AND (
           EXISTS (SELECT 1 FROM public.tickets_pesee_cbg k WHERE k.trip_id = tr.id AND upper(btrim(k.ticket)) = upper(btrim(l.ticket_cbg)))
        OR EXISTS (SELECT 1 FROM public.releves_terrain_kogon r WHERE r.trip_id = tr.id AND upper(btrim(r.ticket)) = upper(btrim(l.ticket_cbg))
                     AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon r2 WHERE r2.remplace_id = r.id))
        OR EXISTS (SELECT 1 FROM public.fiches_rotations_lignes y JOIN public.fiches_terrain fy ON fy.id = y.fiche_id AND fy.etat <> 'annulee'
                    WHERE y.trip_id = tr.id AND upper(btrim(y.ticket_cbg)) = upper(btrim(l.ticket_cbg))))
     LIMIT 1;
    IF v_autre IS NOT NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_autre_voyage', 'alerte', 'Ticket CBG deja porte par un autre voyage',
        t.reference, v_autre, l.ticket_cbg);
    END IF;
    SELECT v.registration INTO v_immat FROM public.vehicles v WHERE v.id = t.vehicle_id;
    SELECT x.immatriculation INTO v_autre FROM public.releves_cbg_lignes x JOIN public.releves_cbg r ON r.id = x.releve_id AND r.statut <> 'annule'
     WHERE upper(btrim(x.ticket)) = upper(btrim(l.ticket_cbg)) AND x.immatriculation IS NOT NULL
       AND public.normaliser_immatriculation(x.immatriculation) IS DISTINCT FROM public.normaliser_immatriculation(v_immat)
     LIMIT 1;
    IF v_autre IS NOT NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_cbg_autre_camion', 'alerte', 'Le releve CBG porte ce ticket pour un autre camion',
        t.reference, v_immat, v_autre);
    END IF;
  ELSIF public.fiche_ligne_heure(l.etapes, 'dechargement') IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM public.v_tickets_pesee_cbg_effectifs k WHERE k.trip_id = t.id) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_non_note', 'alerte', 'Rotation dechargee sans numero de ticket CBG sur la fiche',
      t.reference, NULL, NULL);
  END IF;
  -- Compteurs : confrontes au releve existant ; sans heure, pas d'application possible.
  FOR c IN SELECT * FROM public.fiche_gabarit_colonnes('rotations', 'km') LOOP
    v_val := (to_jsonb(l) ->> (c ->> 'cle'))::numeric;
    CONTINUE WHEN v_val IS NULL;
    v_q := public.fiche_ligne_heure(l.etapes, c ->> 'heure');
    v_km := NULL;
    SELECT r.valeur_km INTO v_km FROM public.v_releves_compteur r
     WHERE r.trip_id = t.id AND r.moment = c ->> 'moment' ORDER BY r.releve_le DESC LIMIT 1;
    IF v_km IS NOT NULL AND v_km <> v_val THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ((c ->> 'cle') || '_different', 'alerte', (c ->> 'libelle') || ' different du releve SIGTB',
        t.reference, v_km::text, v_val::text);
    ELSIF v_km IS NULL AND v_q IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_releve_absente', 'alerte', (c ->> 'libelle') || ' sans heure d''etape : releve non applicable',
        t.reference, c ->> 'heure', v_val::text);
    END IF;
  END LOOP;
  -- Heures : confrontees au journal physique du voyage (jamais appliquees).
  FOR c IN SELECT * FROM public.fiche_gabarit_colonnes('rotations', 'heure') x WHERE x ? 'etat_voyage' LOOP
    v_q := public.fiche_ligne_heure(l.etapes, c ->> 'cle');
    CONTINUE WHEN v_q IS NULL;
    v_ev := NULL;
    SELECT e.survenu_le INTO v_ev FROM public.trip_events e
     WHERE e.trip_id = t.id AND e.etat_apres = c ->> 'etat_voyage' ORDER BY e.survenu_le DESC LIMIT 1;
    IF v_ev IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('etape_non_suivie', 'info', (c ->> 'libelle') || ' : etape absente du suivi du voyage',
        t.reference, NULL, v_q::text);
    ELSIF date_trunc('minute', v_ev) <> date_trunc('minute', v_q) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('etape_heure_differente', 'info', (c ->> 'libelle') || ' : heure differente du suivi du voyage',
        t.reference, v_ev::text, v_q::text);
    END IF;
  END LOOP;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_rotation_ecarts_socle(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Application a la validation (geste 4) : compteurs et numero de ticket, par
-- les fonctions metier ; une valeur deja connue n'est jamais ecrasee (l'ecart
-- a ete liste au controle). L'etat physique du voyage n'est pas touche.
CREATE OR REPLACE FUNCTION public.fiche_appliquer_rotation(p_fiche_id uuid)
RETURNS integer LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_rotations_lignes; t public.trips; c jsonb;
  v_val numeric; v_q timestamptz; v_id uuid; v_appl jsonb; v_site uuid; v_res jsonb; n integer := 0;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  FOR l IN SELECT * FROM public.fiches_rotations_lignes
            WHERE fiche_id = p_fiche_id AND trip_id IS NOT NULL AND public.fiche_ligne_socle(etapes) ORDER BY rang LOOP
    SELECT * INTO t FROM public.trips WHERE id = l.trip_id;
    v_appl := '[]'::jsonb;
    FOR c IN SELECT * FROM public.fiche_gabarit_colonnes('rotations', 'km') LOOP
      v_val := (to_jsonb(l) ->> (c ->> 'cle'))::numeric;
      v_q := public.fiche_ligne_heure(l.etapes, c ->> 'heure');
      IF v_val IS NOT NULL AND v_q IS NOT NULL
         AND NOT EXISTS (SELECT 1 FROM public.v_releves_compteur r WHERE r.trip_id = t.id AND r.moment = c ->> 'moment') THEN
        v_id := public.saisir_releve_compteur(t.vehicle_id, t.id, c ->> 'moment', v_val, v_q, 'fiche', f.numero);
        v_appl := v_appl || jsonb_build_object('releve_compteur', v_id, 'moment', c ->> 'moment');
      END IF;
    END LOOP;
    IF l.ticket_cbg IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.v_tickets_pesee_cbg_effectifs k WHERE k.trip_id = t.id)
       AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon r WHERE r.trip_id = t.id AND r.ticket IS NOT NULL
                          AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon r2 WHERE r2.remplace_id = r.id)) THEN
      PERFORM public.controler_ticket_cbg_libre(l.ticket_cbg, t.id);
      IF EXISTS (SELECT 1 FROM public.releves_terrain_kogon r WHERE r.trip_id IS DISTINCT FROM t.id
                    AND upper(btrim(r.ticket)) = upper(btrim(l.ticket_cbg))
                    AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon r2 WHERE r2.remplace_id = r.id)) THEN
        RAISE EXCEPTION 'Ticket CBG % deja releve pour une autre rotation : renvoyer la fiche % a corriger', l.ticket_cbg, f.numero
          USING ERRCODE = '23505';
      END IF;
      v_site := CASE WHEN f.site_id IN (t.departure_site_id, t.arrival_site_id) THEN f.site_id ELSE t.departure_site_id END;
      v_res := public.saisir_releve_terrain_kogon(l.id, v_site, t.id, jsonb_strip_nulls(jsonb_build_object(
        'ticket', l.ticket_cbg, 'agent', f.agent, 'observations', 'Fiche ' || f.numero || ' validee (numero de ticket seul)')));
      v_appl := v_appl || jsonb_build_object('releve_kogon', v_res ->> 'id');
    END IF;
    IF jsonb_array_length(v_appl) > 0 THEN
      n := n + 1;
      PERFORM public.fiche_journaliser(p_fiche_id, 'application', f.etat, NULL,
        jsonb_build_object('rang', l.rang, 'trip_id', t.id, 'ecritures', v_appl));
    END IF;
  END LOOP;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_appliquer_rotation(uuid) FROM PUBLIC, anon, authenticated;

-- piece_resoudre_objet : reprise de 20261129110000, type fiche ajoute.
CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire_ligne public.tires;
BEGIN
  trouve := false; permis := false; module := NULL; site_id := NULL;
  IF p_objet_type = 'voyage' THEN
    SELECT t.departure_site_id, t.arrival_site_id INTO v_dep, v_arr FROM public.trips t WHERE t.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; site_id := coalesce(v_arr, v_dep);
      permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    SELECT t.departure_site_id, t.arrival_site_id, k.site_id INTO v_dep, v_arr, site_id
      FROM public.tickets_pesee_cbg k JOIN public.trips t ON t.id = k.trip_id WHERE k.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'releve_compteur' THEN
    SELECT v.site_id INTO site_id FROM public.releves_compteur r JOIN public.vehicles v ON v.id = r.vehicle_id WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'releve_cbg' THEN
    SELECT r.site_id INTO site_id FROM public.releves_cbg r WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    SELECT l.site_id INTO site_id FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'fuel'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'pneu' THEN
    SELECT * INTO v_tire_ligne FROM public.tires WHERE id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_inspection' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_inspections d JOIN public.tires tr ON tr.id = d.tire_id WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_intervention' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_interventions i JOIN public.tires tr ON tr.id = i.tire_id WHERE i.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'document' THEN
    SELECT d.site_id, d.module INTO site_id, module FROM public.documents d WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.document_permis(p_objet_id); END IF;
  ELSIF p_objet_type = 'cachet' THEN
    SELECT c.id INTO site_id FROM public.documents_cachets c WHERE c.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; site_id := NULL; permis := public.is_admin(); END IF;
  ELSIF p_objet_type = 'fiche' THEN
    -- D-138 : scan ou photo de la feuille papier, joint a la fiche elle-meme.
    SELECT f.site_id, public.fiche_module(f.type) INTO site_id, module FROM public.fiches_terrain f WHERE f.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.site_permis(site_id); END IF;
  END IF;
  permis := coalesce(permis, false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) TO service_role;


-- piece_objet_lisible : reprise de 20261130090000, type fiche ajoute.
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
  ELSIF p_objet_type = 'fiche' THEN
    RETURN EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = p_objet_id AND public.site_permis(f.site_id)
                    AND (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin()));
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;


-- =====================================================================
-- 6. Origine d'une fiche et lien voyage -> FR
-- =====================================================================
-- v_fiches_origine : reprise de 20261130090000, colonnes ajoutees en fin.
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
       f.poste_id, po.date_poste AS poste_date,
       -- D-138 : etat visible, destinataire et objet d'origine de l'impression,
       -- scans joints, dernier renvoi en correction.
       public.fiche_etat_visible(f.etat) AS etat_visible,
       coalesce(imp.donnees ->> 'agent', f.agent) AS imprimee_pour,
       imp.donnees ->> 'objet_type' AS impression_objet_type,
       (imp.donnees ->> 'objet_id')::uuid AS impression_objet_id,
       (SELECT count(*)::integer FROM public.pieces_jointes pj
         WHERE pj.objet_type = 'fiche' AND pj.objet_id = f.id AND pj.statut = 'deposee' AND pj.annule_le IS NULL) AS scans,
       f.nb_ecarts, rv.motif AS motif_renvoi, rv.survenu_le AS renvoyee_le
  FROM public.fiches_terrain f
  LEFT JOIN public.sites s ON s.id = f.site_id
  LEFT JOIN LATERAL (
    SELECT j.auteur, j.survenu_le, j.donnees FROM public.fiches_journal j
     WHERE j.fiche_id = f.id AND (j.action IN ('impression', 'reimpression') OR j.etat_apres = 'imprimee')
     ORDER BY j.survenu_le, j.id LIMIT 1) imp ON true
  LEFT JOIN LATERAL (
    SELECT j.motif, j.survenu_le FROM public.fiches_journal j
     WHERE j.fiche_id = f.id AND j.action = 'renvoi_correction'
     ORDER BY j.survenu_le DESC, j.id DESC LIMIT 1) rv ON true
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


-- Fiche FR de chaque voyage : la ligne saisie qui le porte, sinon la FR
-- active du camion pour le jour et le shift (feuille imprimee, pas encore
-- saisie). Droits et perimetre du lecteur.
CREATE OR REPLACE VIEW public.v_voyages_fiches WITH (security_invoker = true) AS
SELECT DISTINCT ON (t.id) t.id AS trip_id, f.id AS fiche_id, f.numero, f.etat,
       public.fiche_etat_visible(f.etat) AS etat_visible, x.rang, (x.id IS NOT NULL) AS ligne_saisie
  FROM public.trips t
  JOIN public.fiches_terrain f ON f.type = 'rotations' AND f.etat <> 'annulee'
   AND f.vehicle_id = t.vehicle_id AND f.date_fiche = t.planned_date
   AND (f.shift_id IS NULL OR t.shift_id IS NULL OR f.shift_id = t.shift_id)
  LEFT JOIN public.fiches_rotations_lignes x ON x.fiche_id = f.id AND x.trip_id = t.id
 ORDER BY t.id, (x.id IS NULL), f.numero;
REVOKE ALL ON public.v_voyages_fiches FROM PUBLIC, anon;
GRANT SELECT ON public.v_voyages_fiches TO authenticated, service_role;

-- =====================================================================
-- 7. Fonctions reprises de leur derniere definition
-- =====================================================================
-- controler_fiche (20261121215000) : une ligne FR au gabarit unique est
-- confrontee par fiche_rotation_ecarts_socle ; les autres lignes gardent
-- les controles d'origine.
CREATE OR REPLACE FUNCTION public.controler_fiche(p_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_id, NULL, NULL);
  v_no integer; n integer; l record; t public.trips; v_ticket text; v_km numeric; p record; a jsonb; i record;
  v_du timestamptz; v_au timestamptz; v_periode numeric; v_dispo numeric; e record; v_solde numeric; c record;
BEGIN
  IF f.etat <> 'a_controler' THEN
    RAISE EXCEPTION 'Fiche % a l''etat % : seule une fiche soumise se controle', f.numero, f.etat USING ERRCODE = '22023';
  END IF;
  v_no := f.controle_no + 1;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.ecarts_fiche (code text, gravite text, libelle text, objet text, attendu text, constate text)
    ON COMMIT DROP;
  DELETE FROM pg_temp.ecarts_fiche;

  IF f.type = 'rotations' THEN
    FOR l IN SELECT * FROM public.fiches_rotations_lignes WHERE fiche_id = f.id ORDER BY rang LOOP
      IF l.trip_id IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('rotation_sans_voyage', 'alerte', 'Rotation declaree sans voyage SIGTB',
          'ligne ' || l.rang, NULL, NULL);
        CONTINUE;
      END IF;
      SELECT * INTO t FROM public.trips WHERE id = l.trip_id;
      IF t.planned_date IS DISTINCT FROM f.date_fiche THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_autre_date', 'alerte', 'Voyage date d''un autre jour que la fiche',
          t.reference, f.date_fiche::text, t.planned_date::text);
      END IF;
      IF coalesce(l.driver_id, f.driver_id) IS NOT NULL AND t.driver_id IS DISTINCT FROM coalesce(l.driver_id, f.driver_id) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('chauffeur_different', 'alerte', 'Chauffeur de la fiche different du voyage',
          t.reference, t.driver_id::text, coalesce(l.driver_id, f.driver_id)::text);
      END IF;
      IF t.etat NOT IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'REJECTED', 'DISPUTED', 'CANCELLED') THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_non_termine', 'alerte', 'Voyage SIGTB non termine',
          t.reference, 'DELIVERED', t.etat);
      END IF;
      IF l.chargement_site_id IS NOT NULL AND l.chargement_site_id IS DISTINCT FROM t.departure_site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('site_chargement_different', 'alerte', 'Lieu de chargement different du voyage',
          t.reference, t.departure_site_id::text, l.chargement_site_id::text);
      END IF;
      IF l.destination_site_id IS NOT NULL AND l.destination_site_id IS DISTINCT FROM t.arrival_site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('destination_differente', 'alerte', 'Destination differente du voyage',
          t.reference, t.arrival_site_id::text, l.destination_site_id::text);
      END IF;
      -- D-138 : ligne au gabarit unique (FR v3) : ticket et compteurs ne sont
      -- appliques qu'a la validation ; on confronte a ce que SIGTB connait.
      IF public.fiche_ligne_socle(l.etapes) THEN
        PERFORM public.fiche_rotation_ecarts_socle(f.id, l.id);
      ELSE
        SELECT k.ticket INTO v_ticket FROM public.tickets_pesee_cbg k WHERE k.trip_id = t.id;
        IF l.ticket_cbg IS NOT NULL AND v_ticket IS NULL THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_absent_sigtb', 'alerte', 'Ticket CBG note sur la fiche, non integre a SIGTB',
            t.reference, NULL, l.ticket_cbg);
        ELSIF l.ticket_cbg IS NOT NULL AND upper(btrim(l.ticket_cbg)) <> upper(btrim(v_ticket)) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_different', 'alerte', 'Ticket CBG de la fiche different du ticket integre',
            t.reference, v_ticket, l.ticket_cbg);
        ELSIF l.ticket_cbg IS NULL AND v_ticket IS NOT NULL THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_non_reporte', 'info', 'Ticket CBG integre mais non reporte sur la fiche',
            t.reference, v_ticket, NULL);
        END IF;
        IF l.km_depart IS NOT NULL THEN
          SELECT r.valeur_km INTO v_km FROM public.v_releves_compteur r
           WHERE r.trip_id = t.id AND r.moment = 'depart_charge' ORDER BY r.releve_le DESC LIMIT 1;
          IF v_km IS NULL THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('releve_km_absent', 'info', 'Releve kilometrique de depart absent de SIGTB',
              t.reference, NULL, l.km_depart::text);
          ELSIF v_km <> l.km_depart THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('km_depart_different', 'alerte', 'Compteur de depart different du releve SIGTB',
              t.reference, v_km::text, l.km_depart::text);
          END IF;
        END IF;
        IF l.km_arrivee IS NOT NULL THEN
          v_km := NULL;
          SELECT r.valeur_km INTO v_km FROM public.v_releves_compteur r
           WHERE r.trip_id = t.id AND r.moment = 'arrivee_depot' ORDER BY r.releve_le DESC LIMIT 1;
          IF v_km IS NULL THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('releve_km_absent', 'info', 'Releve kilometrique d''arrivee absent de SIGTB',
              t.reference, NULL, l.km_arrivee::text);
          ELSIF v_km <> l.km_arrivee THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('km_arrivee_different', 'alerte', 'Compteur d''arrivee different du releve SIGTB',
              t.reference, v_km::text, l.km_arrivee::text);
          END IF;
        END IF;
      END IF;
    END LOOP;
    -- Voyages du camion, du jour (et du shift) absents de la fiche.
    FOR t IN SELECT * FROM public.trips x
      WHERE x.vehicle_id = f.vehicle_id AND x.planned_date = f.date_fiche AND x.etat <> 'CANCELLED'
        AND (f.shift_id IS NULL OR x.shift_id = f.shift_id)
        AND NOT EXISTS (SELECT 1 FROM public.fiches_rotations_lignes y WHERE y.fiche_id = f.id AND y.trip_id = x.id)
        AND NOT EXISTS (SELECT 1 FROM public.trip_events ev WHERE ev.trip_id = x.id AND ev.donnees ->> 'fiche' = f.numero)
      ORDER BY x.reference LOOP
      INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_sans_ligne', 'alerte', 'Voyage SIGTB du camion absent de la fiche',
        t.reference, t.etat, NULL);
    END LOOP;

  ELSIF f.type = 'pointage_engins' THEN
    IF f.vehicle_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pointages_engins WHERE fiche_id = f.id AND vehicle_id = f.vehicle_id) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pointage_absent', 'alerte', 'Engin de la fiche sans pointage', f.vehicle_id::text, NULL, NULL);
    END IF;
    FOR p IN SELECT * FROM public.pointages_engins WHERE fiche_id = f.id LOOP
      IF p.heures_productives IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_absentes', 'info',
          'Heures productives non renseignees (heures moteur seules)', p.vehicle_id::text, NULL, p.heures_marche::text);
      END IF;
      SELECT max(pe.index_fin) INTO v_km FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
       WHERE pe.vehicle_id = p.vehicle_id AND pe.fiche_id <> f.id AND fi.etat <> 'annulee' AND fi.date_fiche < f.date_fiche;
      IF v_km IS NOT NULL AND p.index_debut < v_km THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_regression', 'alerte',
          'Index de debut inferieur au dernier index connu', p.vehicle_id::text, v_km::text, p.index_debut::text);
      ELSIF v_km IS NOT NULL AND p.index_debut > v_km THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_saut', 'info',
          'Index de debut superieur au dernier index connu (heures hors fiche)', p.vehicle_id::text, v_km::text, p.index_debut::text);
      END IF;
      FOR a IN SELECT x FROM jsonb_array_elements(p.arrets) AS q(x) LOOP
        IF NOT EXISTS (SELECT 1 FROM public.immobilisations im
                        WHERE im.vehicle_id = p.vehicle_id AND im.statut <> 'annulee'
                          AND im.debut < (a ->> 'fin')::timestamptz AND coalesce(im.fin, now()) > (a ->> 'debut')::timestamptz) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_sans_immobilisation', 'alerte',
            'Arret releve sur la fiche sans immobilisation declaree', p.vehicle_id::text, NULL,
            (a ->> 'debut') || ' / ' || (a ->> 'fin') || ' (' || (a ->> 'cause') || ')');
        END IF;
      END LOOP;
      v_du := coalesce(p.periode_debut, f.periode_debut, f.date_fiche::timestamptz);
      v_au := coalesce(p.periode_fin, f.periode_fin, (f.date_fiche + 1)::timestamptz);
      FOR i IN SELECT * FROM public.immobilisations im
        WHERE im.vehicle_id = p.vehicle_id AND im.statut <> 'annulee' AND im.debut < v_au AND coalesce(im.fin, now()) > v_du
          AND im.description NOT LIKE '%(fiche ' || f.numero || ')%' LOOP
        IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p.arrets) q(x)
                        WHERE (x ->> 'debut')::timestamptz < coalesce(i.fin, now()) AND (x ->> 'fin')::timestamptz > i.debut) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_sans_arret', 'alerte',
            'Immobilisation SIGTB sur la periode sans arret porte sur la fiche', p.vehicle_id::text,
            i.debut::text || ' / ' || coalesce(i.fin::text, 'en cours'), NULL);
        END IF;
      END LOOP;
      -- Engagement de disponibilite du contrat de l'engin (D-031, D-033).
      FOR e IN SELECT ce.* FROM public.contrat_tarifs ct
          JOIN public.contrat_versions cv ON cv.id = ct.version_id
          JOIN public.contrats co ON co.id = cv.contrat_id AND co.statut = 'actif'
          JOIN public.contrat_engagements ce ON ce.version_id = cv.id
         WHERE ct.engin = p.vehicle_id AND ce.indicateur = 'disponibilite' AND ce.periodicite IN ('jour', 'shift')
           AND cv.id = (SELECT v2.id FROM public.contrat_versions v2 WHERE v2.contrat_id = co.id AND v2.date_effet <= f.date_fiche
                         ORDER BY v2.date_effet DESC, v2.numero DESC LIMIT 1) LOOP
        IF p.periode_debut IS NULL OR p.periode_fin IS NULL OR lower(e.unite) NOT IN ('%', 'pct', 'pourcent', 'pourcentage') THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('engagement_non_evaluable', 'info',
            'Engagement « ' || e.libelle || ' » non evaluable (periode ou unite)', p.vehicle_id::text, e.seuil::text || ' ' || e.unite, NULL);
        ELSE
          v_periode := extract(epoch FROM p.periode_fin - p.periode_debut) / 3600.0;
          v_dispo := round(100 * (v_periode - coalesce(p.heures_arret, 0)) / v_periode, 1);
          IF (e.sens = 'minimum' AND v_dispo < e.seuil) OR (e.sens = 'maximum' AND v_dispo > e.seuil) THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('engagement_disponibilite', 'alerte',
              'Disponibilite hors engagement « ' || e.libelle || ' »', p.vehicle_id::text, e.sens || ' ' || e.seuil::text, v_dispo::text);
          END IF;
        END IF;
      END LOOP;
    END LOOP;

  ELSE
    FOR l IN SELECT x.*, v.site_id AS site_engin FROM public.fiches_carburant_lignes x
               JOIN public.vehicles v ON v.id = x.vehicle_id WHERE x.fiche_id = f.id ORDER BY x.rang LOOP
      IF l.stockage_id IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_cuve', 'alerte', 'Distribution sans cuve source (hors registre)',
          'ligne ' || l.rang, NULL, NULL);
      END IF;
      IF NOT l.destinataire_confirme THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('destinataire_non_confirme', 'alerte', 'Reception non confirmee par le destinataire',
          'ligne ' || l.rang, NULL, NULL);
      END IF;
      IF l.index_pompe_debut IS NOT NULL AND l.index_pompe_fin IS NOT NULL
         AND abs((l.index_pompe_fin - l.index_pompe_debut) - l.litres) > 0.5 THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('index_pompe_ecart', 'alerte', 'Litres differents de l''ecart d''index de la pompe',
          'ligne ' || l.rang, (l.index_pompe_fin - l.index_pompe_debut)::text, l.litres::text);
      END IF;
      IF l.distribue_le IS NOT NULL AND (l.distribue_le AT TIME ZONE 'UTC')::date <> f.date_fiche THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('date_distribution', 'alerte', 'Distribution datee d''un autre jour que la fiche',
          'ligne ' || l.rang, f.date_fiche::text, l.distribue_le::text);
      END IF;
      IF l.site_engin IS NOT NULL AND l.site_engin <> f.site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_hors_site', 'info', 'Engin rattache a un autre site', 'ligne ' || l.rang,
          f.site_id::text, l.site_engin::text);
      END IF;
    END LOOP;
    FOR c IN SELECT x.stockage_id, sc.code, sum(x.litres) AS litres FROM public.fiches_carburant_lignes x
               JOIN public.stockages_carburant sc ON sc.id = x.stockage_id
              WHERE x.fiche_id = f.id AND x.fuel_transaction_id IS NULL GROUP BY 1, 2 LOOP
      v_solde := public.solde_stockage_carburant(c.stockage_id);
      IF v_solde IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_sans_donnees', 'info', 'Solde de la cuve inconnu (aucun inventaire valide)',
          c.code, NULL, c.litres::text);
      ELSIF v_solde < c.litres THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_insuffisant', 'alerte', 'Litres distribues superieurs au solde valide de la cuve',
          c.code, v_solde::text, c.litres::text);
      END IF;
    END LOOP;
  END IF;

  INSERT INTO public.fiches_ecarts (fiche_id, controle_no, code, gravite, libelle, objet, attendu, constate)
  SELECT f.id, v_no, x.code, x.gravite, x.libelle, x.objet, x.attendu, x.constate FROM pg_temp.ecarts_fiche x;
  GET DIAGNOSTICS n = ROW_COUNT;
  UPDATE public.fiches_terrain SET controle_no = v_no, controle_par = auth.uid(), controle_le = clock_timestamp(), nb_ecarts = n
   WHERE id = p_id;
  PERFORM public.fiche_journaliser(p_id, 'controle', f.etat, NULL,
    jsonb_build_object('controle_no', v_no, 'ecarts', n,
      'alertes', (SELECT count(*) FROM pg_temp.ecarts_fiche x WHERE x.gravite = 'alerte')));
  RETURN n;
END;
$$;



-- valider_fiche (20261121215000) : application FR a la validation (D-138).
CREATE OR REPLACE FUNCTION public.valider_fiche(p_id uuid, p_motif text DEFAULT NULL, p_version integer DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_id, NULL, NULL);
  v_module text := public.fiche_module(f.type); l public.fiches_carburant_lignes; s public.stockages_carburant;
  v_tx uuid; v_mvt uuid; v_ref text; n integer := 0; v_appliquees integer := 0;
BEGIN
  IF f.etat IN ('validee', 'archivee') THEN
    RETURN f.etat;
  END IF;
  IF p_version IS NOT NULL AND p_version <> f.version THEN
    RAISE EXCEPTION 'Fiche % modifiee entre-temps (version % attendue, % en base) : recharger', f.numero, p_version, f.version
      USING ERRCODE = '40001';
  END IF;
  IF f.etat <> 'a_controler' THEN
    RAISE EXCEPTION 'Fiche % a l''etat % : validation prematuree refusee (saisie terminee, soumise et controlee requises)',
      f.numero, f.etat USING ERRCODE = '22023';
  END IF;
  IF f.controle_le IS NULL OR (f.donnees_modifiees_le IS NOT NULL AND f.controle_le < f.donnees_modifiees_le) THEN
    RAISE EXCEPTION 'Fiche % : controle absent ou anterieur a la derniere saisie, controle a refaire', f.numero USING ERRCODE = '22023';
  END IF;
  IF public.separation_violee(f.saisie_par, v_module, v_module, f.saisie_le)
     OR EXISTS (SELECT 1 FROM public.fiches_journal j
                 WHERE j.fiche_id = f.id AND j.auteur IS NOT NULL
                   AND j.action IN ('saisie', 'saisie_anticipee', 'correction', 'brouillon', 'fin_saisie', 'debut_saisie')
                   AND public.separation_violee(j.auteur, v_module, v_module, j.survenu_le)) THEN
    RAISE EXCEPTION 'separation_violee : la validation revient a une autre personne que les auteurs de la saisie de la fiche %',
      f.numero USING ERRCODE = '42501';
  END IF;
  IF coalesce(f.nb_ecarts, 0) > 0 AND nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Fiche % : % ecart(s) au controle, motif de validation obligatoire', f.numero, f.nb_ecarts USING ERRCODE = '22023';
  END IF;
  IF f.type = 'carburant' THEN
    FOR l IN SELECT * FROM public.fiches_carburant_lignes WHERE fiche_id = f.id AND fuel_transaction_id IS NULL ORDER BY rang FOR UPDATE LOOP
      IF l.stockage_id IS NULL THEN
        RAISE EXCEPTION 'Ligne % sans cuve source : distribution hors registre refusee', l.rang USING ERRCODE = '22023';
      END IF;
      s := public.stockage_ecrivable(l.stockage_id);
      v_ref := f.numero || '-' || lpad(l.rang::text, 2, '0');
      IF EXISTS (SELECT 1 FROM public.fuel_transactions WHERE reference = v_ref) THEN
        RAISE EXCEPTION 'Sortie de stock % deja ecrite : double sortie refusee', v_ref USING ERRCODE = '23505';
      END IF;
      INSERT INTO public.fuel_transactions (transaction_date, vehicle_id, driver_id, volume_liters, quantity, unit_price,
        total_cost, total_amount, transaction_type, supplier, reference, site_id, odometer_reading, notes, created_by)
      VALUES ((l.distribue_le AT TIME ZONE 'UTC')::date, l.vehicle_id, l.driver_id, l.litres, l.litres, NULL, NULL, NULL,
        'refuel', 'CBG', v_ref, f.site_id, l.compteur_km, 'Fiche ' || f.numero, coalesce(l.saisi_par, auth.uid()))
      RETURNING id INTO v_tx;
      INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reference_piece,
        fuel_transaction_id, note, saisi_par)
      VALUES (s.id, 'distribution', -l.litres, l.distribue_le, v_ref, v_tx, 'Fiche ' || f.numero || ' validee',
        coalesce(l.saisi_par, auth.uid()))
      RETURNING id INTO v_mvt;
      UPDATE public.fiches_carburant_lignes SET fuel_transaction_id = v_tx, mouvement_id = v_mvt, comptabilise_le = now()
       WHERE id = l.id;
      n := n + 1;
    END LOOP;
  END IF;
  -- D-138 : FR au gabarit unique : compteurs et numero de ticket appliques
  -- a la validation seulement, par les fonctions metier (aucune pesee KOGON).
  IF f.type = 'rotations' THEN
    v_appliquees := public.fiche_appliquer_rotation(f.id);
  END IF;
  UPDATE public.fiches_terrain SET valide_par = auth.uid(), valide_le = now(),
         motif_validation = nullif(btrim(coalesce(p_motif, '')), '') WHERE id = p_id;
  PERFORM public.fiche_passer(p_id, 'validee', 'validation', p_motif,
    jsonb_build_object('controle_no', f.controle_no, 'ecarts', f.nb_ecarts, 'sorties_stock', n, 'lignes_appliquees', v_appliquees));
  RETURN 'validee';
END;
$$;


-- rapprocher_pesees (20261121180000) : ticket de FR validee sans poids KOGON.
CREATE OR REPLACE FUNCTION public.rapprocher_pesees(p_releve_id uuid)
RETURNS TABLE (classe text, nombre integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.releves_cbg; l public.releves_cbg_lignes; k public.releves_terrain_kogon;
  v_passe uuid; v_numero integer; v_classes text[]; v_notes text[]; v_reserve boolean;
  v_net_cbg numeric; v_net_kogon numeric; v_ecart numeric; v_pct numeric;
  v_tol record; v_candidats uuid[]; v_trips uuid[]; v_trip uuid; v_site uuid; v_immat_ref text;
  v_rang integer; v_rp uuid; v_c text;
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.releves_cbg WHERE id = p_releve_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(r.site_id) THEN
    RAISE EXCEPTION 'Releve introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF r.statut = 'annule' THEN RAISE EXCEPTION 'Releve annule : aucun rapprochement' USING ERRCODE = '22023'; END IF;
  SELECT coalesce(max(p.numero), 0) + 1 INTO v_numero FROM public.passes_rapprochement_pesee p WHERE p.releve_id = r.id;
  INSERT INTO public.passes_rapprochement_pesee (releve_id, numero, lance_par) VALUES (r.id, v_numero, auth.uid())
  RETURNING id INTO v_passe;

  FOR l IN SELECT * FROM public.releves_cbg_lignes WHERE releve_id = r.id ORDER BY rang LOOP
    v_classes := '{}'; v_notes := '{}'; v_reserve := false; v_trip := NULL; v_trips := '{}'; k := NULL;
    v_net_kogon := NULL; v_ecart := NULL; v_pct := NULL; v_immat_ref := NULL; v_site := r.site_id;
    v_net_cbg := coalesce(l.net, l.brut - l.tare);
    IF v_net_cbg <= 0 OR l.brut <= 0 OR l.tare < 0 THEN v_net_cbg := NULL; END IF;
    SELECT * INTO v_tol FROM public.tolerance_pesee_applicable(r.site_id);
    IF l.ticket IS NULL OR v_net_cbg IS NULL OR l.date_pesee IS NULL THEN
      v_classes := v_classes || 'donnees_incompletes'::text;
      v_notes := v_notes || format('Ligne %s du releve CBG : %s', l.rang, concat_ws(', ',
        CASE WHEN l.ticket IS NULL THEN 'ticket absent' END, CASE WHEN v_net_cbg IS NULL THEN 'poids absent ou non positif' END,
        CASE WHEN l.date_pesee IS NULL THEN 'date absente' END));
    END IF;
    IF l.ticket IS NOT NULL THEN
      SELECT min(l2.rang) INTO v_rang FROM public.releves_cbg_lignes l2
       WHERE l2.releve_id = r.id AND l2.rang < l.rang AND upper(btrim(l2.ticket)) = upper(btrim(l.ticket));
      IF v_rang IS NOT NULL OR l.doublon_releve_id IS NOT NULL
         OR EXISTS (SELECT 1 FROM public.releves_cbg_lignes l3 JOIN public.releves_cbg r3 ON r3.id = l3.releve_id
                     WHERE r3.statut <> 'annule' AND r3.id <> r.id AND upper(btrim(l3.ticket)) = upper(btrim(l.ticket))) THEN
        v_classes := v_classes || 'ticket_duplique'::text;
        v_notes := v_notes || CASE WHEN v_rang IS NOT NULL THEN format('Ticket %s deja present ligne %s du releve', l.ticket, v_rang)
                                   ELSE format('Ticket %s present dans un autre releve CBG', l.ticket) END;
      END IF;
    END IF;
    -- Doublon dans le meme releve : la ligne n'est pas confrontee une deuxieme fois,
    -- mais les voyages des releves KOGON de ce ticket sont designes (blocage en reconciliation).
    IF l.ticket IS NOT NULL AND v_rang IS NOT NULL THEN
      SELECT coalesce(array_agg(DISTINCT x.trip_id), '{}') INTO v_trips FROM public.releves_kogon_perimetre(r.site_id) x
       WHERE upper(btrim(x.ticket)) = upper(btrim(l.ticket)) AND x.trip_id IS NOT NULL;
    END IF;
    IF l.ticket IS NOT NULL AND v_rang IS NULL THEN
      SELECT coalesce(array_agg(x.id ORDER BY x.saisi_le), '{}') INTO v_candidats FROM public.releves_kogon_perimetre(r.site_id) x
       WHERE upper(btrim(x.ticket)) = upper(btrim(l.ticket));
      IF cardinality(v_candidats) = 0 THEN
        v_classes := v_classes || 'ticket_sans_fiche'::text;
        v_notes := v_notes || format('Ticket %s sans releve terrain KOGON', l.ticket);
        -- Rotation recherchee par camion et date (recommandation, jamais rattachee d'office).
        SELECT coalesce(array_agg(t.id ORDER BY t.reference), '{}') INTO v_trips
          FROM public.trips t JOIN public.vehicles ve ON ve.id = t.vehicle_id
         WHERE l.immatriculation IS NOT NULL AND l.date_pesee IS NOT NULL
           AND public.normaliser_immatriculation(ve.registration) = public.normaliser_immatriculation(l.immatriculation)
           AND t.planned_date = l.date_pesee AND public.voyage_permis(t.id)
           AND (r.site_id IS NULL OR r.site_id IN (t.departure_site_id, t.arrival_site_id));
        IF cardinality(v_trips) = 0 THEN
          v_classes := v_classes || 'rotation_non_retrouvee'::text;
          v_notes := v_notes || text 'Aucune rotation du camion a cette date';
        ELSIF cardinality(v_trips) > 1 THEN
          v_classes := v_classes || 'a_examiner'::text;
          v_notes := v_notes || format('%s rotations candidates : choix humain requis', cardinality(v_trips));
        ELSE
          v_notes := v_notes || text 'Une rotation candidate (a confirmer)';
        END IF;
      ELSIF cardinality(v_candidats) > 1 THEN
        v_classes := v_classes || 'a_examiner'::text;
        v_notes := v_notes || format('%s releves KOGON portent le ticket %s : aucun rapprochement automatique', cardinality(v_candidats), l.ticket);
        SELECT coalesce(array_agg(DISTINCT x.trip_id), '{}') INTO v_trips FROM public.releves_kogon_perimetre(r.site_id) x
         WHERE x.id = ANY (v_candidats) AND x.trip_id IS NOT NULL;
      ELSE
        SELECT * INTO k FROM public.releves_kogon_perimetre(r.site_id) x WHERE x.id = v_candidats[1];
        v_trip := k.trip_id;
        v_site := coalesce(k.site_id, r.site_id);
        SELECT * INTO v_tol FROM public.tolerance_pesee_applicable(v_site);
        IF v_trip IS NULL THEN
          v_classes := v_classes || 'rotation_non_retrouvee'::text;
          v_notes := v_notes || text 'Releve KOGON non rattache a une rotation';
        END IF;
        v_net_kogon := coalesce(k.net, k.brut - k.tare);
        IF v_net_kogon IS NULL AND public.releve_kogon_de_fiche(k.client_id) THEN
          -- D-138 : ticket note sur une FR validee, sans pesee KOGON : le poids CBG fait foi.
          v_notes := v_notes || text 'Ticket de la fiche FR validee : poids officiel CBG retenu';
        ELSIF v_net_kogon IS NULL THEN
          IF NOT ('donnees_incompletes' = ANY (v_classes)) THEN v_classes := v_classes || 'donnees_incompletes'::text; END IF;
          v_notes := v_notes || text 'Poids absent du releve KOGON';
        ELSIF v_net_cbg IS NOT NULL THEN
          v_ecart := v_net_cbg - v_net_kogon;
          v_pct := CASE WHEN v_net_cbg > 0 THEN round(v_ecart / v_net_cbg * 100, 3) END;
          IF NOT public.ecart_dans_tolerance(v_ecart, v_net_cbg, v_tol.tolerance_t, v_tol.tolerance_pct) THEN
            v_classes := v_classes || 'ecart_poids'::text;
            v_notes := v_notes || format('Net CBG %s t, releve KOGON %s t, ecart %s t', v_net_cbg, v_net_kogon, v_ecart);
          ELSIF v_ecart <> 0 THEN
            v_reserve := true;
            v_notes := v_notes || format('Ecart %s t dans la tolerance', v_ecart);
          END IF;
        END IF;
        v_immat_ref := coalesce(k.immatriculation_observee,
          (SELECT ve.registration FROM public.trips t JOIN public.vehicles ve ON ve.id = t.vehicle_id WHERE t.id = v_trip));
        IF l.date_pesee IS NOT NULL AND k.heure_pesee_observee IS NOT NULL
           AND l.date_pesee <> (k.heure_pesee_observee AT TIME ZONE 'Africa/Conakry')::date THEN
          v_reserve := true;
          v_notes := v_notes || format('Date CBG %s, date KOGON %s', l.date_pesee, (k.heure_pesee_observee AT TIME ZONE 'Africa/Conakry')::date);
        END IF;
        IF k.anomalie_signalee THEN
          v_reserve := true;
          v_notes := v_notes || ('Anomalie signalee par l''agent : ' || k.anomalie_texte);
        END IF;
      END IF;
      -- Camion : inconnu de la flotte, ou different de celui de la source KOGON.
      IF l.immatriculation IS NOT NULL THEN
        IF NOT EXISTS (SELECT 1 FROM public.vehicles ve
                        WHERE public.normaliser_immatriculation(ve.registration) = public.normaliser_immatriculation(l.immatriculation)) THEN
          v_classes := v_classes || 'camion_non_reconnu'::text;
          v_notes := v_notes || format('Camion %s inconnu de la flotte', l.immatriculation);
        ELSIF v_immat_ref IS NOT NULL
              AND public.normaliser_immatriculation(v_immat_ref) IS DISTINCT FROM public.normaliser_immatriculation(l.immatriculation) THEN
          v_classes := v_classes || 'camion_non_reconnu'::text;
          v_notes := v_notes || format('Camion CBG %s, camion KOGON %s', l.immatriculation, v_immat_ref);
        END IF;
      END IF;
    END IF;
    IF cardinality(v_classes) = 0 THEN
      v_classes := ARRAY[CASE WHEN v_reserve THEN 'concordant_avec_reserve' ELSE 'concordant' END];
    END IF;
    INSERT INTO public.rapprochements_pesee (passe_id, releve_id, ligne_id, releve_kogon_id, trip_id, trips_candidats, site_id,
      ticket, date_cbg, immatriculation_cbg, net_cbg, heure_kogon, immatriculation_kogon, net_kogon, ecart_t, ecart_pct,
      tolerance_t, tolerance_pct, source_tolerance, classes, detail)
    VALUES (v_passe, r.id, l.id, k.id, v_trip, coalesce(v_trips, '{}'), v_site, l.ticket, l.date_pesee, l.immatriculation, v_net_cbg,
      k.heure_pesee_observee, k.immatriculation_observee, v_net_kogon, v_ecart, v_pct,
      v_tol.tolerance_t, v_tol.tolerance_pct, v_tol.source, v_classes, nullif(array_to_string(v_notes, ' ; '), ''));
  END LOOP;

  -- Releves KOGON de la periode sans ligne CBG de meme ticket.
  FOR k IN SELECT x.* FROM public.releves_kogon_perimetre(r.site_id) x
            WHERE (coalesce(x.heure_pesee_observee, x.saisi_le) AT TIME ZONE 'Africa/Conakry')::date BETWEEN r.periode_debut AND r.periode_fin
              AND NOT EXISTS (SELECT 1 FROM public.releves_cbg_lignes l2
                               WHERE l2.releve_id = r.id AND x.ticket IS NOT NULL AND upper(btrim(l2.ticket)) = upper(btrim(x.ticket)))
            ORDER BY x.heure_pesee_observee NULLS LAST, x.saisi_le LOOP
    SELECT * INTO v_tol FROM public.tolerance_pesee_applicable(k.site_id);
    v_classes := ARRAY['fiche_sans_ticket'];
    v_notes := ARRAY[CASE WHEN k.ticket IS NULL THEN 'Releve KOGON sans numero de ticket'
                          ELSE format('Ticket %s releve par KOGON, absent du releve CBG', k.ticket) END];
    IF k.trip_id IS NULL THEN v_classes := v_classes || 'rotation_non_retrouvee'::text; END IF;
    IF (coalesce(k.net, k.brut - k.tare) IS NULL AND NOT public.releve_kogon_de_fiche(k.client_id)) OR k.ticket IS NULL THEN v_classes := v_classes || 'donnees_incompletes'::text; END IF;
    INSERT INTO public.rapprochements_pesee (passe_id, releve_id, releve_kogon_id, trip_id, site_id, ticket, heure_kogon,
      immatriculation_kogon, net_kogon, tolerance_t, tolerance_pct, source_tolerance, classes, detail)
    VALUES (v_passe, r.id, k.id, k.trip_id, k.site_id, k.ticket, k.heure_pesee_observee, k.immatriculation_observee,
      coalesce(k.net, k.brut - k.tare), v_tol.tolerance_t, v_tol.tolerance_pct, v_tol.source, v_classes, array_to_string(v_notes, ' ; '));
  END LOOP;

  -- Une anomalie par constat. Un constat deja actif n'est pas recree ; un constat
  -- clos est rouvert (nouvelle anomalie) si les valeurs comparees ont change.
  FOR v_rp, v_c IN SELECT rp.id, c FROM public.rapprochements_pesee rp, unnest(rp.classes) c
                    WHERE rp.passe_id = v_passe AND c <> 'concordant' LOOP
    INSERT INTO public.anomalies_pesee (cle, releve_id, rapprochement_id, ligne_id, releve_kogon_id, trip_id, trips_concernes, site_id,
      categorie, gravite, description, sources, valeurs)
    SELECT x.* FROM (SELECT concat_ws(':', rp.releve_id, coalesce('l' || rp.ligne_id::text, 'k' || rp.releve_kogon_id::text), v_c) AS cle,
      rp.releve_id, rp.id, rp.ligne_id, rp.releve_kogon_id, rp.trip_id,
      ARRAY(SELECT DISTINCT u FROM unnest(array_append(rp.trips_candidats, rp.trip_id)) u WHERE u IS NOT NULL),
      rp.site_id, v_c, public.gravite_anomalie_pesee(v_c),
      coalesce(rp.detail, v_c),
      array_remove(ARRAY[CASE WHEN rp.ligne_id IS NOT NULL THEN 'cbg' END, CASE WHEN rp.releve_kogon_id IS NOT NULL THEN 'kogon' END,
                         CASE WHEN rp.trip_id IS NOT NULL THEN 'rotation' END], NULL),
      jsonb_strip_nulls(jsonb_build_object('ticket', rp.ticket, 'net_cbg', rp.net_cbg, 'net_kogon', rp.net_kogon, 'ecart_t', rp.ecart_t,
        'ecart_pct', rp.ecart_pct, 'tolerance_t', rp.tolerance_t, 'tolerance_pct', rp.tolerance_pct, 'source_tolerance', rp.source_tolerance,
        'immatriculation_cbg', rp.immatriculation_cbg, 'immatriculation_kogon', rp.immatriculation_kogon, 'date_cbg', rp.date_cbg,
        'trips_candidats', CASE WHEN cardinality(rp.trips_candidats) > 0 THEN to_jsonb(rp.trips_candidats) END)) AS valeurs
      FROM public.rapprochements_pesee rp WHERE rp.id = v_rp) x
     WHERE NOT EXISTS (SELECT 1 FROM public.anomalies_pesee a WHERE a.cle = x.cle AND a.statut <> 'cloturee')
       AND NOT EXISTS (SELECT 1 FROM public.anomalies_pesee a WHERE a.cle = x.cle AND a.statut = 'cloturee' AND a.valeurs = x.valeurs);
  END LOOP;
  INSERT INTO public.journal_anomalies_pesee (anomalie_id, action, statut_avant, statut_apres, nouvelle_valeur, auteur)
  SELECT a.id, 'creation', NULL, a.statut, a.valeurs, auth.uid()
    FROM public.anomalies_pesee a
    JOIN public.rapprochements_pesee rp ON rp.id = a.rapprochement_id
   WHERE rp.passe_id = v_passe;

  UPDATE public.releves_cbg SET rapproche_pesees_le = now(),
    statut = CASE WHEN statut = 'importe' THEN 'rapproche' ELSE statut END,
    rapproche_le = coalesce(rapproche_le, now())
   WHERE id = r.id;
  RETURN QUERY SELECT c, count(*)::integer FROM public.rapprochements_pesee rp, unnest(rp.classes) c
                WHERE rp.passe_id = v_passe GROUP BY c ORDER BY c;
END;
$$;


-- actualiser_reconciliation (20261121180000) : ticket de FR validee, poids du releve CBG.
CREATE OR REPLACE FUNCTION public.actualiser_reconciliation(p_id uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r public.reconciliations; n integer;
BEGIN
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.reconciliations WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Reconciliation introuvable' USING ERRCODE = 'P0002'; END IF;
  IF r.statut <> 'ouverte' THEN RAISE EXCEPTION 'Reconciliation cloturee : elle ne change plus' USING ERRCODE = '22023'; END IF;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.calcul_reconciliation (LIKE public.reconciliation_lignes) ON COMMIT DROP;
  DELETE FROM pg_temp.calcul_reconciliation;
  INSERT INTO pg_temp.calcul_reconciliation (id, reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat,
    tonnage_charge, tonnage_recu, tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id)
  SELECT gen_random_uuid(), r.id, t.id, t.reference, t.planned_date, t.vehicle_id, t.etat,
    coalesce(t.net_weight, t.load_weight),
    -- Recu : releve officiel CBG s'il est connu ; sinon releve KOGON, signale par sans_releve_cbg
    -- (bloquant) ; releve ambigu : aucun (base absente, non forcable).
    rv.recu, t.accepted_tonnage,
    p.net, cb.net,
    bs.base,
    coalesce(p.ticket, fr.ticket, tk.ticket), coalesce(fi.fiche, fr.numero),
    array_remove(ARRAY[
      CASE WHEN coalesce(t.net_weight, t.load_weight, p.net, t.net_weight_reception, cb.net) IS NULL THEN 'sans_pesee' END,
      CASE WHEN bs.base IS NULL THEN 'base_absente' END,
      CASE WHEN coalesce(t.net_weight, t.load_weight) > 0 AND rv.recu IS NOT NULL
        AND abs(rv.recu - coalesce(t.net_weight, t.load_weight)) / coalesce(t.net_weight, t.load_weight) * 100
          > r.tolerance_ecart_pct THEN 'ecart_hors_tolerance' END,
      CASE WHEN p.trip_id IS NULL AND fr.ticket IS NULL THEN 'sans_ticket_cbg' END,
      CASE WHEN p.est_rectifie THEN 'ticket_rectifie' END,
      -- m4 : ticket KOGON ou valeur facturee au-dessus de la capacite du camion.
      CASE WHEN veh.capacity_tonnes > 0 AND (p.net > veh.capacity_tonnes OR bs.base > veh.capacity_tonnes) THEN 'net_superieur_capacite' END,
      CASE WHEN t.etat = 'DISPUTED' THEN 'litige' END,
      CASE WHEN t.etat = 'REJECTED' THEN 'rejet' END,
      CASE WHEN r.base_tonnage = 'accepte' AND t.etat = 'DELIVERED' THEN 'non_accepte' END,
      CASE WHEN coalesce(p.ticket, fr.ticket, tk.ticket) IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.trip_events e2 WHERE e2.donnees ? 'ticket'
          AND upper(btrim(e2.donnees ->> 'ticket')) = upper(btrim(coalesce(p.ticket, fr.ticket, tk.ticket))) AND e2.trip_id <> t.id) THEN 'ticket_double' END,
      CASE WHEN fi.fiche IS NULL AND fr.numero IS NULL THEN 'sans_fiche' END,
      -- D-081 : deux sources. Sans ligne du releve officiel : signale, jamais confondu.
      CASE WHEN (p.trip_id IS NOT NULL OR fr.ticket IS NOT NULL) AND coalesce(cb.nombre, 0) = 0 THEN 'sans_releve_cbg' END,
      CASE WHEN cb.nombre > 1 THEN 'releve_cbg_ambigu' END,
      CASE WHEN cb.nombre >= 1 AND cb.non_rapproche THEN 'releve_non_rapproche' END,
      CASE WHEN cb.net IS NOT NULL AND p.net IS NOT NULL
        AND NOT public.ecart_dans_tolerance(cb.net - p.net, cb.net, tol.tolerance_t, tol.tolerance_pct) THEN 'ecart_releve_cbg' END,
      CASE WHEN EXISTS (SELECT 1 FROM public.anomalies_pesee ap
                         WHERE (ap.trip_id = t.id OR t.id = ANY (ap.trips_concernes)) AND ap.statut <> 'cloturee') THEN 'anomalie_pesee_ouverte' END
    ], NULL), p.brut, p.tare, p.document_ref, coalesce(p.est_rectifie, false), cb.ligne_id
  FROM public.trips t
  LEFT JOIN public.vehicles veh ON veh.id = t.vehicle_id
  LEFT JOIN public.v_tickets_pesee_cbg_effectifs p ON p.trip_id = t.id
  -- D-138 : numero de ticket note sur une FR validee (aucune pesee KOGON) ;
  -- le poids vient de la ligne du releve officiel CBG de meme ticket.
  LEFT JOIN LATERAL (
    SELECT fl.ticket_cbg AS ticket, fx.numero FROM public.fiches_rotations_lignes fl
      JOIN public.fiches_terrain fx ON fx.id = fl.fiche_id AND fx.etat IN ('validee', 'archivee')
     WHERE fl.trip_id = t.id AND fl.ticket_cbg IS NOT NULL AND public.fiche_ligne_socle(fl.etapes)
     ORDER BY fx.valide_le DESC NULLS LAST, fx.numero LIMIT 1) fr ON true
  -- Ligne(s) du releve officiel CBG portant le meme ticket : une seule valeur retenue,
  -- plusieurs valeurs differentes = ambigu (aucune choisie).
  LEFT JOIN LATERAL (
    SELECT count(DISTINCT coalesce(l.net, l.brut - l.tare))::integer AS nombre,
           CASE WHEN count(DISTINCT coalesce(l.net, l.brut - l.tare)) = 1 THEN min(coalesce(l.net, l.brut - l.tare)) END AS net,
           CASE WHEN count(DISTINCT coalesce(l.net, l.brut - l.tare)) = 1
                THEN (array_agg(l.id ORDER BY rc.importe_le DESC, l.rang))[1] END AS ligne_id,
           coalesce(bool_or(rc.rapproche_pesees_le IS NULL), false) AS non_rapproche
      FROM public.releves_cbg_lignes l JOIN public.releves_cbg rc ON rc.id = l.releve_id AND rc.statut <> 'annule'
     WHERE coalesce(p.ticket, fr.ticket) IS NOT NULL AND upper(btrim(l.ticket)) = upper(btrim(coalesce(p.ticket, fr.ticket)))
       AND coalesce(l.net, l.brut - l.tare) > 0 AND coalesce(l.brut, 1) > 0 AND coalesce(l.tare, 0) >= 0) cb ON true
  LEFT JOIN LATERAL (SELECT CASE WHEN cb.nombre > 1 THEN NULL ELSE coalesce(cb.net, p.net, t.net_weight_reception) END AS recu) rv ON true
  LEFT JOIN LATERAL (SELECT CASE r.base_tonnage WHEN 'accepte' THEN t.accepted_tonnage WHEN 'recu' THEN rv.recu
                                ELSE coalesce(t.net_weight, t.load_weight) END AS base) bs ON true
  LEFT JOIN LATERAL (SELECT * FROM public.tolerance_pesee_applicable(t.arrival_site_id)) tol ON true
  LEFT JOIN LATERAL (
    SELECT e.donnees ->> 'ticket' AS ticket FROM public.trip_events e
    WHERE e.trip_id = t.id AND e.etat_apres = 'WEIGHED_IN' AND e.donnees ? 'ticket'
    ORDER BY e.survenu_le DESC LIMIT 1) tk ON true
  LEFT JOIN LATERAL (
    SELECT coalesce(e.donnees ->> 'fiche', substring(e.note FROM 'Fiche ([A-Z]{2}-\d{6}-\d+)')) AS fiche
    FROM public.trip_events e WHERE e.trip_id = t.id AND (e.donnees ? 'fiche' OR e.note LIKE 'Fiche %')
    ORDER BY e.survenu_le LIMIT 1) fi ON true
  WHERE t.planned_date BETWEEN r.periode_debut AND r.periode_fin
    AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'REJECTED')
    AND (r.site_depart_id IS NULL OR t.departure_site_id = r.site_depart_id)
    AND (r.site_arrivee_id IS NULL OR t.arrival_site_id = r.site_arrivee_id);
  DELETE FROM public.reconciliation_lignes l WHERE l.reconciliation_id = r.id
    AND NOT EXISTS (SELECT 1 FROM pg_temp.calcul_reconciliation c WHERE c.trip_id = l.trip_id);
  INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat,
    tonnage_charge, tonnage_recu, tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id)
  SELECT reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat, tonnage_charge, tonnage_recu,
    tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id
  FROM pg_temp.calcul_reconciliation
  ON CONFLICT (reconciliation_id, trip_id) DO UPDATE SET
    reference = EXCLUDED.reference, date_voyage = EXCLUDED.date_voyage, vehicle_id = EXCLUDED.vehicle_id,
    etat = EXCLUDED.etat, tonnage_charge = EXCLUDED.tonnage_charge, tonnage_recu = EXCLUDED.tonnage_recu,
    tonnage_accepte = EXCLUDED.tonnage_accepte, tonnage_kogon = EXCLUDED.tonnage_kogon, tonnage_cbg = EXCLUDED.tonnage_cbg,
    tonnage_base = EXCLUDED.tonnage_base, ticket = EXCLUDED.ticket, fiche = EXCLUDED.fiche, anomalies = EXCLUDED.anomalies,
    ticket_brut = EXCLUDED.ticket_brut, ticket_tare = EXCLUDED.ticket_tare,
    ticket_document_ref = EXCLUDED.ticket_document_ref, ticket_rectifie = EXCLUDED.ticket_rectifie,
    releve_cbg_ligne_id = EXCLUDED.releve_cbg_ligne_id,
    -- Repris de J1 final (20261121160000), etendu (M1) : une decision
    -- « facturable » perimee est invalidee, la ligne repasse a examiner.
    decision = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decision END,
    motif_decision = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.motif_decision END,
    decide_par = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decide_par END,
    decide_le = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decide_le END;
  SELECT count(*) INTO n FROM public.reconciliation_lignes WHERE reconciliation_id = r.id;
  UPDATE public.reconciliations SET actualisee_le = now() WHERE id = r.id;
  RETURN n;
END;
$$;


-- controles_avant_affectation (20261127000000) : concurrence physique seulement.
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
           public.habilitations_manquantes(p_driver, t.planned_date) AS habilitations_manquantes
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = p_vehicle
      LEFT JOIN public.drivers d ON d.id = p_driver
      LEFT JOIN public.contrats c ON c.id = v.contrat_id
     WHERE t.id = p_trip AND public.voyage_permis(t.id)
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
  )
  SELECT c.code, c.libelle, c.ok, c.bloquant, c.detail, c.source
    FROM controles c
   WHERE EXISTS (SELECT 1 FROM contexte)
   ORDER BY c.bloquant DESC, c.code;
$$;

