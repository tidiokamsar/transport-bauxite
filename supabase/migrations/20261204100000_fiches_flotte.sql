/*
  # Fiches de la flotte au moteur generique : FP, FAV, FKM (D-171 ; socle D-138, moteur D-170)

  Migration additive et idempotente. Les fonctions reprises le sont depuis
  leur DERNIERE definition (fichier cite en tete de chaque bloc).

  1. Gabarits version 3 (nouvelle version, circuit recopie de la version 2,
     anciennes versions laissees telles quelles) :
     - FP  pointage d'un engin de chargement, une feuille par engin et par
           poste : index d'horametre, heures productives si notees, arrets
           (debut, fin, cause), operateur ;
     - FAV controle avant utilisation, une feuille par engin : points de
           controle du parametrage (points_controle_depart, D-054, D-142),
           imprimes sur la feuille par l'ecran ; sans parametrage, lignes
           libres « point / resultat / observation » (aucune liste inventee) ;
     - FKM releve kilometrique hors rotation, une feuille par camion : heure,
           compteur, contexte (atelier, repositionnement, autre).
  2. FP : les gardes de saisir_pointage_fiche (20261121215000) sont
     factorisees dans pointage_engin_verifier ; saisir_pointage_fiche garde
     son comportement (ancien ecran, synchronisation mobile) ; la fonction de
     ligne ecrit le pointage A LA VALIDATION seulement, avec les memes gardes.
     Le controle des factures Neemba (controler_facture_fournisseur,
     20261201170000) ne compte deja que les pointages des fiches validees ou
     archivees : un pointage FP au moteur generique n'existe qu'apres
     validation, il est donc compte des sa creation.
  3. FAV : enregistrer_controle_depart (20261120102000) appele une fois par
     fiche, avec tous les points lus sur la feuille.
  4. FKM : saisir_releve_compteur (20261120100000), moment « autre » (seul
     moment sans voyage admis par la fonction), source « fiche ».
  5. Fonctions de controle propres a chaque type ; inscription au registre ;
     FAV et FKM operationnelles au catalogue. FP reste « connecte_incomplet » :
     controler_fiche (non modifiable par ce lot) traite encore pointage_engins
     par sa branche historique, avant la branche generique (voir D-171).
*/

-- =====================================================================
-- 1. Gabarits version 3
-- =====================================================================
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, 3, 'Pointage d''engin', m.famille, m.module, 'paysage',
  'Relever, pour un engin de chargement et un poste, l''horametre, les heures productives et les arrets ; le pointage ne compte (controle des factures Neemba) qu''apres validation par une autre personne.',
  '[{"type":"entete","champs":["fiche","date","site","poste","engin","agent"]},
    {"type":"grille","cle":"pointage","titre":"Horamètre et arrêts de l''engin","colonnes":[
      {"cle":"rang","libelle":"N°","type":"rang"},
      {"cle":"operateur","libelle":"Opérateur","type":"texte"},
      {"cle":"index_debut","libelle":"Index horamètre début (h)","type":"compteur"},
      {"cle":"index_fin","libelle":"Index horamètre fin (h)","type":"compteur"},
      {"cle":"heures_productives","libelle":"Heures productives (si notées)","type":"compteur"},
      {"cle":"arret_debut","libelle":"Arrêt : début","type":"heure"},
      {"cle":"arret_fin","libelle":"Arrêt : fin","type":"heure"},
      {"cle":"arret_cause","libelle":"Cause de l''arrêt","type":"texte"},
      {"cle":"observations","libelle":"Observations","type":"texte"}],"lignes_libres":5},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Ligne 1 : opérateur, index de l''horamètre au début et à la fin du poste, heures productives si elles sont notées, premier arrêt. Lignes suivantes : un arrêt par ligne (heure de début, heure de fin, cause), sans index. Un seul engin par feuille. Ne rien effacer : barrer et parapher. Le pointage ne compte qu''après validation dans SIGTB."},
    {"type":"signatures","cases":[{"role":"operateur","libelle":"Opérateur"},{"role":"chef_poste","libelle":"Visa du chef de poste"}]}]'::jsonb,
  m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.code = 'FP' AND m.version = (SELECT max(x.version) FROM public.documents_modeles x WHERE x.code = 'FP' AND x.version < 3)
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, 3, 'Contrôle avant utilisation', m.famille, m.module, 'portrait',
  'Controler un engin ou un camion a la prise de poste, point par point selon la liste parametree ; le controle n''est enregistre qu''apres validation par une autre personne.',
  '[{"type":"entete","champs":["fiche","date","site","engin","agent"]},
    {"type":"releves","titre":"Prise de poste","champs":[
      {"cle":"heure","libelle":"Heure du contrôle (HH:MM)","type":"texte"},
      {"cle":"conducteur","libelle":"Conducteur ou opérateur","type":"texte"},
      {"cle":"compteur_km","libelle":"Compteur (km, camion)","type":"compteur"},
      {"cle":"horametre","libelle":"Horamètre (h, engin)","type":"compteur"}]},
    {"type":"grille","cle":"points","titre":"Points de contrôle","prevues":"points_controle_depart","colonnes":[
      {"cle":"rang","libelle":"N°","type":"rang"},
      {"cle":"point","libelle":"Point de contrôle","type":"texte","obligatoire":true},
      {"cle":"resultat","libelle":"Résultat","type":"texte","obligatoire":true,"options":[
        {"valeur":"conforme","libelle":"Conforme"},{"valeur":"non_conforme","libelle":"Non conforme"},{"valeur":"sans_objet","libelle":"Sans objet"}]},
      {"cle":"observation","libelle":"Observation (obligatoire si non conforme)","type":"texte"}],"lignes_libres":4},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Contrôler chaque point avant de prendre le poste. Non conforme : écrire l''observation. Un point bloquant non conforme interdit le départ : prévenir le chef de poste. Ne rien effacer : barrer et parapher."},
    {"type":"signatures","cases":[{"role":"conducteur","libelle":"Conducteur ou opérateur"},{"role":"chef_poste","libelle":"Visa du chef de poste"}]}]'::jsonb,
  m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.code = 'FAV' AND m.version = (SELECT max(x.version) FROM public.documents_modeles x WHERE x.code = 'FAV' AND x.version < 3)
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, 3, 'Relevé kilométrique hors rotation', m.famille, m.module, 'portrait',
  'Relever le compteur d''un camion en dehors d''une rotation (atelier, repositionnement) ; le releve n''est enregistre qu''apres validation par une autre personne.',
  '[{"type":"entete","champs":["fiche","date","site","engin","chauffeur","agent"]},
    {"type":"grille","cle":"releves","titre":"Relevés du compteur hors rotation","colonnes":[
      {"cle":"rang","libelle":"N°","type":"rang"},
      {"cle":"heure","libelle":"Heure","type":"heure","obligatoire":true},
      {"cle":"compteur","libelle":"Compteur (km)","type":"km","obligatoire":true},
      {"cle":"contexte","libelle":"Contexte","type":"texte","obligatoire":true,"options":[
        {"valeur":"atelier","libelle":"Atelier"},{"valeur":"repositionnement","libelle":"Repositionnement"},{"valeur":"autre","libelle":"Autre"}]},
      {"cle":"observation","libelle":"Observation","type":"texte"}],"lignes_libres":8},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Un relevé par ligne, dans l''ordre des heures : heure, compteur lu au tableau de bord, contexte. Les relevés d''une rotation se notent sur la fiche de rotation (FR), pas ici. Ne rien effacer : barrer et parapher."},
    {"type":"signatures","cases":[{"role":"chauffeur","libelle":"Chauffeur"},{"role":"chef_poste","libelle":"Visa du chef de poste"}]}]'::jsonb,
  m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.code = 'FKM' AND m.version = (SELECT max(x.version) FROM public.documents_modeles x WHERE x.code = 'FKM' AND x.version < 3)
ON CONFLICT (code, version) DO NOTHING;

-- Circuit de visa recopie de la version precedente (D-137).
INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT c.modele_code, 3, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
  FROM public.documents_circuits c
 WHERE c.modele_code IN ('FP', 'FAV', 'FKM') AND c.actif
   AND c.modele_version = (SELECT max(x.version) FROM public.documents_modeles x WHERE x.code = c.modele_code AND x.version < 3)
   AND EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = c.modele_code AND m.version = 3)
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- =====================================================================
-- 2. Heure lue sur la feuille, rapportee au poste de la fiche
-- =====================================================================
-- Comme fiche_val_instant ; en plus, pour un poste qui passe minuit, une
-- heure anterieure au debut du poste est rapportee au lendemain.
CREATE OR REPLACE FUNCTION public.fiche_instant_poste(p_fiche public.fiches_terrain, p_ligne jsonb, p_cle text)
RETURNS timestamptz LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  v timestamptz := public.fiche_val_instant(p_fiche.date_fiche, p_ligne, p_cle);
  t text := btrim(coalesce(p_ligne ->> p_cle, '')); w public.work_shifts;
BEGIN
  IF v IS NULL OR t !~ '^\d{1,2}[:hH]\d{2}$' OR p_fiche.shift_id IS NULL THEN
    RETURN v;
  END IF;
  SELECT * INTO w FROM public.work_shifts WHERE id = p_fiche.shift_id;
  IF w.end_time < w.start_time AND (v AT TIME ZONE 'UTC')::time < w.start_time THEN
    RETURN v + interval '1 day';
  END IF;
  RETURN v;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_instant_poste(public.fiches_terrain, jsonb, text) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 3. FP : gardes du pointage factorisees
-- =====================================================================
-- Gardes reprises telles quelles de saisir_pointage_fiche (20261121215000) ;
-- renvoie les heures d'arret. Utilisees par la saisie historique et par la
-- validation d'une FP au moteur generique.
CREATE OR REPLACE FUNCTION public.pointage_engin_verifier(
  f public.fiches_terrain, p_vehicle_id uuid, p_index_debut numeric, p_index_fin numeric,
  p_heures_productives numeric, p_periode_debut timestamptz, p_periode_fin timestamptz, p_arrets jsonb
) RETURNS numeric LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE a jsonb; v_arret numeric := 0; v_arrets jsonb := coalesce(p_arrets, '[]'::jsonb); v_deb timestamptz; v_fin timestamptz;
BEGIN
  IF p_vehicle_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle_id) THEN
    RAISE EXCEPTION 'Engin introuvable' USING ERRCODE = '22023';
  END IF;
  IF f.vehicle_id IS NOT NULL AND f.vehicle_id <> p_vehicle_id THEN
    RAISE EXCEPTION 'Mauvais engin : la fiche % porte sur un autre engin', f.numero USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(p_vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501';
  END IF;
  IF p_index_debut IS NULL OR p_index_fin IS NULL OR p_index_debut < 0 OR p_index_fin < p_index_debut THEN
    RAISE EXCEPTION 'Index d''horametre incoherents (fin inferieure au debut)' USING ERRCODE = '22023';
  END IF;
  IF p_heures_productives IS NOT NULL AND (p_heures_productives < 0 OR p_heures_productives > p_index_fin - p_index_debut) THEN
    RAISE EXCEPTION 'Heures productives (%) superieures aux heures moteur (%)', p_heures_productives, p_index_fin - p_index_debut
      USING ERRCODE = '22023';
  END IF;
  v_deb := coalesce(p_periode_debut, f.periode_debut); v_fin := coalesce(p_periode_fin, f.periode_fin);
  IF v_deb IS NOT NULL AND v_fin IS NOT NULL AND v_fin <= v_deb THEN
    RAISE EXCEPTION 'Periode incoherente (fin avant le debut)' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(v_arrets) <> 'array' THEN
    RAISE EXCEPTION 'Arrets attendus sous forme de liste' USING ERRCODE = '22023';
  END IF;
  FOR a IN SELECT x FROM jsonb_array_elements(v_arrets) AS t(x) LOOP
    IF nullif(a ->> 'debut', '') IS NULL OR nullif(a ->> 'fin', '') IS NULL
       OR (a ->> 'fin')::timestamptz <= (a ->> 'debut')::timestamptz OR nullif(btrim(coalesce(a ->> 'cause', '')), '') IS NULL THEN
      RAISE EXCEPTION 'Arret : debut, fin posterieure et cause requis' USING ERRCODE = '22023';
    END IF;
    v_arret := v_arret + extract(epoch FROM (a ->> 'fin')::timestamptz - (a ->> 'debut')::timestamptz) / 3600.0;
  END LOOP;
  IF v_deb IS NOT NULL AND v_fin IS NOT NULL AND p_heures_productives IS NOT NULL
     AND p_heures_productives + v_arret > extract(epoch FROM v_fin - v_deb) / 3600.0 + 0.01 THEN
    RAISE EXCEPTION 'Heures productives et arrets superieurs a la duree de la periode' USING ERRCODE = '22023';
  END IF;
  RETURN v_arret;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.pointage_engin_verifier(public.fiches_terrain, uuid, numeric, numeric, numeric, timestamptz, timestamptz, jsonb)
  FROM PUBLIC, anon, authenticated;

-- saisir_pointage_fiche : reprise de 20261121215000 ; les gardes passent
-- par pointage_engin_verifier, le comportement est inchange.
CREATE OR REPLACE FUNCTION public.saisir_pointage_fiche(
  p_fiche_id uuid, p_vehicle_id uuid, p_index_debut numeric, p_index_fin numeric,
  p_heures_productives numeric DEFAULT NULL, p_periode_debut timestamptz DEFAULT NULL, p_periode_fin timestamptz DEFAULT NULL,
  p_arrets jsonb DEFAULT '[]'::jsonb, p_operateur text DEFAULT NULL, p_agent text DEFAULT NULL,
  p_observations text DEFAULT NULL, p_motif_correction text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain := public.fiche_saisissable(p_fiche_id, 'pointage_engins');
  p public.pointages_engins; v_arret numeric; v_arrets jsonb := coalesce(p_arrets, '[]'::jsonb);
  v_deb timestamptz; v_fin timestamptz; v_id uuid;
BEGIN
  v_arret := public.pointage_engin_verifier(f, p_vehicle_id, p_index_debut, p_index_fin, p_heures_productives,
    p_periode_debut, p_periode_fin, v_arrets);
  v_deb := coalesce(p_periode_debut, f.periode_debut); v_fin := coalesce(p_periode_fin, f.periode_fin);

  SELECT * INTO p FROM public.pointages_engins WHERE fiche_id = p_fiche_id AND vehicle_id = p_vehicle_id;
  IF FOUND THEN
    IF (p.index_debut, p.index_fin, p.heures_productives, p.periode_debut, p.periode_fin, p.arrets, p.operateur, p.agent, p.observations)
       IS NOT DISTINCT FROM
       (p_index_debut, p_index_fin, p_heures_productives, v_deb, v_fin, v_arrets,
        nullif(btrim(coalesce(p_operateur, '')), ''), nullif(btrim(coalesce(p_agent, '')), ''),
        nullif(btrim(coalesce(p_observations, '')), '')) THEN
      RETURN p.id;
    END IF;
    IF nullif(btrim(coalesce(p_motif_correction, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Engin deja pointe sur cette fiche : motif de correction obligatoire' USING ERRCODE = '22023';
    END IF;
    UPDATE public.pointages_engins SET index_debut = p_index_debut, index_fin = p_index_fin,
      heures_productives = p_heures_productives, periode_debut = v_deb, periode_fin = v_fin, arrets = v_arrets,
      heures_arret = round(v_arret, 2), operateur = nullif(btrim(coalesce(p_operateur, '')), ''),
      agent = nullif(btrim(coalesce(p_agent, '')), ''), observations = nullif(btrim(coalesce(p_observations, '')), ''),
      modifie_par = auth.uid(), modifie_le = now()
     WHERE id = p.id;
    PERFORM public.fiche_marquer_saisie(p_fiche_id, 'correction_pointage',
      jsonb_build_object('vehicle_id', p_vehicle_id, 'avant', to_jsonb(p) - ARRAY['id', 'fiche_id'], 'motif', btrim(p_motif_correction)));
    PERFORM public.fiche_journaliser(p_fiche_id, 'correction', NULL, p_motif_correction, jsonb_build_object('vehicle_id', p_vehicle_id));
    RETURN p.id;
  END IF;
  INSERT INTO public.pointages_engins (fiche_id, vehicle_id, operateur, index_debut, index_fin, observations, saisi_par,
    heures_productives, periode_debut, periode_fin, arrets, heures_arret, agent, origine)
  VALUES (p_fiche_id, p_vehicle_id, nullif(btrim(coalesce(p_operateur, '')), ''), p_index_debut, p_index_fin,
    nullif(btrim(coalesce(p_observations, '')), ''), auth.uid(), p_heures_productives, v_deb, v_fin, v_arrets,
    round(v_arret, 2), nullif(btrim(coalesce(p_agent, '')), ''), 'cycle')
  RETURNING id INTO v_id;
  PERFORM public.fiche_marquer_saisie(p_fiche_id, 'saisie_pointage', jsonb_build_object('vehicle_id', p_vehicle_id));
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_pointage_fiche(uuid, uuid, numeric, numeric, numeric, timestamptz, timestamptz, jsonb, text, text, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_pointage_fiche(uuid, uuid, numeric, numeric, numeric, timestamptz, timestamptz, jsonb, text, text, text, text)
  TO authenticated, service_role;

-- =====================================================================
-- 4. FP : application a la validation et controle
-- =====================================================================
-- Toutes les lignes de la feuille d'un seul engin forment UN pointage : la
-- ligne portant les index, plus un arret par ligne. Le premier appel ecrit
-- le pointage, les suivants renvoient le meme (lignes appliquees par rang).
CREATE OR REPLACE FUNCTION public.fiche_ligne_pointage_engins(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_id uuid; x record; n integer := 0; v_index jsonb; v_arrets jsonb := '[]'::jsonb; v_arret numeric;
  v_deb numeric; v_fin numeric; v_hp numeric; v_saisi_par uuid;
BEGIN
  IF NOT public.has_module_write(public.fiche_module(p_fiche.type)) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis sur %', public.fiche_module(p_fiche.type) USING ERRCODE = '42501';
  END IF;
  IF NOT public.site_permis(p_fiche.site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site de la fiche non autorise' USING ERRCODE = '42501';
  END IF;
  IF p_fiche.vehicle_id IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans engin : la FP s''imprime pour un engin', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  SELECT y.objet_id INTO v_id FROM public.fiches_lignes_generiques y
   WHERE y.fiche_id = p_fiche.id AND y.appliquee_le IS NOT NULL AND y.objet_id IS NOT NULL ORDER BY y.rang LIMIT 1;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF EXISTS (SELECT 1 FROM public.pointages_engins pe WHERE pe.fiche_id = p_fiche.id AND pe.vehicle_id = p_fiche.vehicle_id) THEN
    RAISE EXCEPTION 'Pointage deja ecrit sur la fiche % par l''ancienne saisie : renvoyer la fiche ou l''annuler', p_fiche.numero
      USING ERRCODE = '22023';
  END IF;
  FOR x IN SELECT y.rang, y.donnees, y.saisi_par FROM public.fiches_lignes_generiques y WHERE y.fiche_id = p_fiche.id ORDER BY y.rang LOOP
    IF public.fiche_val_texte(x.donnees, 'index_debut') IS NOT NULL OR public.fiche_val_texte(x.donnees, 'index_fin') IS NOT NULL THEN
      n := n + 1; v_index := x.donnees; v_saisi_par := x.saisi_par;
    END IF;
    IF public.fiche_val_texte(x.donnees, 'arret_debut') IS NOT NULL OR public.fiche_val_texte(x.donnees, 'arret_fin') IS NOT NULL
       OR public.fiche_val_texte(x.donnees, 'arret_cause') IS NOT NULL THEN
      v_arrets := v_arrets || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        'debut', public.fiche_instant_poste(p_fiche, x.donnees, 'arret_debut'),
        'fin', public.fiche_instant_poste(p_fiche, x.donnees, 'arret_fin'),
        'cause', public.fiche_val_texte(x.donnees, 'arret_cause'), 'ligne', x.rang)));
    END IF;
  END LOOP;
  IF n = 0 THEN
    RAISE EXCEPTION 'Fiche % : index de l''horametre non saisis', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  IF n > 1 THEN
    RAISE EXCEPTION 'Fiche % : index portes sur % lignes, un seul pointage par feuille', p_fiche.numero, n USING ERRCODE = '22023';
  END IF;
  v_deb := public.fiche_val_num(v_index, 'index_debut');
  v_fin := public.fiche_val_num(v_index, 'index_fin');
  v_hp := public.fiche_val_num(v_index, 'heures_productives');
  v_arret := public.pointage_engin_verifier(p_fiche, p_fiche.vehicle_id, v_deb, v_fin, v_hp, NULL, NULL, v_arrets);
  INSERT INTO public.pointages_engins (fiche_id, vehicle_id, operateur, index_debut, index_fin, observations, saisi_par,
    heures_productives, periode_debut, periode_fin, arrets, heures_arret, agent, origine)
  VALUES (p_fiche.id, p_fiche.vehicle_id, public.fiche_val_texte(v_index, 'operateur'), v_deb, v_fin,
    public.fiche_val_texte(v_index, 'observations'), coalesce(v_saisi_par, auth.uid()), v_hp, p_fiche.periode_debut, p_fiche.periode_fin, v_arrets,
    round(v_arret, 2), nullif(btrim(coalesce(p_fiche.agent, '')), ''), 'cycle')
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Ecarts de la FP (ecrits dans pg_temp.ecarts_fiche) ; rien n'est corrige.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_pointage_engins(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; x record; i record; w public.work_shifts; n integer := 0; v_index jsonb; v_ligne text;
  v_deb numeric; v_fin numeric; v_hp numeric; v_dernier numeric; a_deb timestamptz; a_fin timestamptz;
  v_arrets jsonb := '[]'::jsonb; v_du timestamptz; v_au timestamptz;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  IF f.vehicle_id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('fiche_sans_engin', 'alerte', 'Fiche sans engin : la validation sera refusee', f.numero, NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.pointages_engins pe WHERE pe.fiche_id = f.id) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('pointage_ancienne_saisie', 'alerte',
      'Pointage deja ecrit par l''ancienne saisie : la validation sera refusee', f.numero, NULL, NULL);
  END IF;
  FOR x IN SELECT y.rang, y.donnees FROM public.fiches_lignes_generiques y WHERE y.fiche_id = f.id ORDER BY y.rang LOOP
    v_ligne := 'ligne ' || x.rang;
    IF public.fiche_val_texte(x.donnees, 'index_debut') IS NOT NULL OR public.fiche_val_texte(x.donnees, 'index_fin') IS NOT NULL THEN
      n := n + 1; v_index := x.donnees;
    END IF;
    IF public.fiche_val_texte(x.donnees, 'arret_debut') IS NOT NULL OR public.fiche_val_texte(x.donnees, 'arret_fin') IS NOT NULL
       OR public.fiche_val_texte(x.donnees, 'arret_cause') IS NOT NULL THEN
      BEGIN
        a_deb := public.fiche_instant_poste(f, x.donnees, 'arret_debut');
        a_fin := public.fiche_instant_poste(f, x.donnees, 'arret_fin');
      EXCEPTION WHEN others THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure d''arret illisible (HH:MM)', v_ligne, NULL,
          concat_ws(' / ', x.donnees ->> 'arret_debut', x.donnees ->> 'arret_fin'));
        CONTINUE;
      END;
      IF a_deb IS NULL OR a_fin IS NULL OR public.fiche_val_texte(x.donnees, 'arret_cause') IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_incomplet', 'alerte', 'Arret sans debut, fin ou cause : la validation sera refusee',
          v_ligne, NULL, NULL);
      ELSIF a_fin <= a_deb THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_incoherent', 'alerte', 'Fin d''arret anterieure au debut : la validation sera refusee',
          v_ligne, NULL, (x.donnees ->> 'arret_debut') || ' / ' || (x.donnees ->> 'arret_fin'));
      ELSE
        v_arrets := v_arrets || jsonb_build_array(jsonb_build_object('debut', a_deb, 'fin', a_fin));
        IF f.vehicle_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.immobilisations im
             WHERE im.vehicle_id = f.vehicle_id AND im.statut <> 'annulee' AND im.debut < a_fin AND coalesce(im.fin, now()) > a_deb) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_sans_immobilisation', 'alerte',
            'Arret releve sur la fiche sans immobilisation declaree', v_ligne, NULL,
            (x.donnees ->> 'arret_debut') || ' / ' || (x.donnees ->> 'arret_fin') || ' (' || (x.donnees ->> 'arret_cause') || ')');
        END IF;
      END IF;
    ELSIF public.fiche_val_texte(x.donnees, 'index_debut') IS NULL AND public.fiche_val_texte(x.donnees, 'index_fin') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ligne_sans_objet', 'info', 'Ligne sans index ni arret', v_ligne, NULL, NULL);
    END IF;
  END LOOP;
  IF n = 0 THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('index_absents', 'alerte', 'Index de l''horametre non saisis : la validation sera refusee',
      f.numero, NULL, NULL);
    RETURN;
  ELSIF n > 1 THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('index_plusieurs_lignes', 'alerte',
      'Index portes sur plusieurs lignes : un seul pointage par feuille, la validation sera refusee', f.numero, '1', n::text);
    RETURN;
  END IF;
  BEGIN
    v_deb := public.fiche_val_num(v_index, 'index_debut');
    v_fin := public.fiche_val_num(v_index, 'index_fin');
    v_hp := public.fiche_val_num(v_index, 'heures_productives');
  EXCEPTION WHEN others THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('valeur_illisible', 'alerte', 'Index ou heures illisibles : la validation sera refusee',
      f.numero, NULL, concat_ws(' / ', v_index ->> 'index_debut', v_index ->> 'index_fin', v_index ->> 'heures_productives'));
    RETURN;
  END;
  IF v_deb IS NULL OR v_fin IS NULL OR v_fin < v_deb THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_incoherent', 'alerte',
      'Index de debut et de fin requis, fin superieure ou egale au debut : la validation sera refusee', f.numero, NULL,
      concat_ws(' / ', v_deb::text, v_fin::text));
    RETURN;
  END IF;
  IF v_hp IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_absentes', 'info',
      'Heures productives non renseignees (heures moteur seules)', f.numero, NULL, (v_fin - v_deb)::text);
  ELSIF v_hp > v_fin - v_deb THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_excessives', 'alerte',
      'Heures productives superieures aux heures moteur : la validation sera refusee', f.numero, (v_fin - v_deb)::text, v_hp::text);
  END IF;
  -- Dernier index connu de l'engin (fiches anterieures non annulees).
  SELECT max(pe.index_fin) INTO v_dernier FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
   WHERE pe.vehicle_id = f.vehicle_id AND pe.fiche_id <> f.id AND fi.etat <> 'annulee' AND fi.date_fiche <= f.date_fiche;
  IF v_dernier IS NOT NULL AND v_deb < v_dernier THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_regression', 'alerte',
      'Index de debut inferieur au dernier index connu', f.numero, v_dernier::text, v_deb::text);
  ELSIF v_dernier IS NOT NULL AND v_deb > v_dernier THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_saut', 'info',
      'Index de debut superieur au dernier index connu (heures hors fiche)', f.numero, v_dernier::text, v_deb::text);
  END IF;
  -- Immobilisations SIGTB sur le poste (ou le jour) sans arret porte sur la fiche.
  IF f.shift_id IS NOT NULL THEN
    SELECT * INTO w FROM public.work_shifts WHERE id = f.shift_id;
    v_du := (f.date_fiche + w.start_time) AT TIME ZONE 'UTC';
    v_au := ((CASE WHEN w.end_time <= w.start_time THEN f.date_fiche + 1 ELSE f.date_fiche END) + w.end_time) AT TIME ZONE 'UTC';
  ELSE
    v_du := f.date_fiche::timestamptz; v_au := (f.date_fiche + 1)::timestamptz;
  END IF;
  FOR i IN SELECT * FROM public.immobilisations im
    WHERE im.vehicle_id = f.vehicle_id AND im.statut <> 'annulee' AND im.debut < v_au AND coalesce(im.fin, now()) > v_du LOOP
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_arrets) q(a)
                    WHERE (a ->> 'debut')::timestamptz < coalesce(i.fin, now()) AND (a ->> 'fin')::timestamptz > i.debut) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_sans_arret', 'alerte',
        'Immobilisation SIGTB sur le poste sans arret porte sur la fiche', f.numero,
        i.debut::text || ' / ' || coalesce(i.fin::text, 'en cours'), NULL);
    END IF;
  END LOOP;
END;
$$;

-- =====================================================================
-- 5. FAV : application a la validation et controle
-- =====================================================================
-- Fonction de ligne : reprise de 20261204090000 (D-170), cles du gabarit v3.
-- Toutes les lignes de la feuille forment UN controle (un point par ligne),
-- enregistre au premier appel ; les suivants renvoient le meme controle.
-- Un point absent de la liste parametree est garde dans la note du controle.
CREATE OR REPLACE FUNCTION public.fiche_ligne_controle_avant_depart(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  e jsonb := coalesce(p_fiche.contenu -> 'entete', '{}'::jsonb); x record; v_id uuid; v_point uuid;
  v_points jsonb := '[]'::jsonb; v_hors text[] := '{}'; v_quand timestamptz; v_libelle text; v_conducteur text;
BEGIN
  IF p_fiche.vehicle_id IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans engin : la FAV s''imprime pour un engin', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  SELECT y.objet_id INTO v_id FROM public.fiches_lignes_generiques y
   WHERE y.fiche_id = p_fiche.id AND y.appliquee_le IS NOT NULL AND y.objet_id IS NOT NULL ORDER BY y.rang LIMIT 1;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  v_quand := public.fiche_instant_poste(p_fiche, e, 'heure');
  IF v_quand IS NULL THEN
    RAISE EXCEPTION 'Fiche % : heure du controle non saisie (prise de poste)', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  FOR x IN SELECT y.rang, y.donnees FROM public.fiches_lignes_generiques y WHERE y.fiche_id = p_fiche.id ORDER BY y.rang LOOP
    v_libelle := public.fiche_val_texte(x.donnees, 'point');
    v_point := NULL;
    SELECT pc.id INTO v_point FROM public.points_controle_depart pc
     WHERE pc.actif AND lower(btrim(pc.libelle)) = lower(coalesce(v_libelle, '')) ORDER BY pc.ordre LIMIT 1;
    IF v_point IS NULL THEN
      v_hors := v_hors || concat_ws(' : ', coalesce(v_libelle, 'ligne ' || x.rang),
        concat_ws(', ', public.fiche_val_texte(x.donnees, 'resultat'), public.fiche_val_texte(x.donnees, 'observation')));
      CONTINUE;
    END IF;
    IF v_points @> jsonb_build_array(jsonb_build_object('point', v_point)) THEN
      RAISE EXCEPTION 'Point « % » porte deux fois sur la fiche %', v_libelle, p_fiche.numero USING ERRCODE = '22023';
    END IF;
    v_points := v_points || jsonb_build_array(jsonb_build_object('point', v_point,
      'resultat', lower(coalesce(public.fiche_val_texte(x.donnees, 'resultat'), '')),
      'observation', public.fiche_val_texte(x.donnees, 'observation')));
  END LOOP;
  v_conducteur := public.fiche_val_texte(e, 'conducteur');
  RETURN public.enregistrer_controle_depart(p_fiche.vehicle_id, v_points,
    CASE WHEN v_conducteur IS NULL THEN p_fiche.driver_id ELSE public.fiche_val_chauffeur(p_fiche, e, 'conducteur') END,
    NULL, v_quand, public.fiche_val_num(e, 'compteur_km'),
    concat_ws(' ; ', 'Fiche ' || p_fiche.numero,
      CASE WHEN v_conducteur IS NOT NULL THEN 'Conducteur : ' || v_conducteur END,
      CASE WHEN public.fiche_val_texte(e, 'horametre') IS NOT NULL THEN 'Horametre : ' || public.fiche_val_texte(e, 'horametre') END,
      CASE WHEN cardinality(v_hors) > 0 THEN 'Points hors liste : ' || array_to_string(v_hors, ' | ') END));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_controle_avant_depart(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; e jsonb; x record; p record; v_res text; v_quand timestamptz; v_ligne text; v_vus uuid[] := '{}'; v_point uuid;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  e := coalesce(f.contenu -> 'entete', '{}'::jsonb);
  IF NOT EXISTS (SELECT 1 FROM public.points_controle_depart WHERE actif) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('points_non_parametres', 'alerte',
      'Aucun point de controle parametre : la validation sera refusee (l''administrateur definit la liste)', f.numero, NULL, NULL);
  END IF;
  BEGIN
    v_quand := public.fiche_instant_poste(f, e, 'heure');
    IF v_quand IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_absente', 'alerte', 'Heure du controle non saisie : la validation sera refusee',
        f.numero, NULL, NULL);
    END IF;
  EXCEPTION WHEN others THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure du controle illisible (HH:MM)', f.numero, NULL, e ->> 'heure');
  END;
  FOR x IN SELECT y.rang, y.donnees FROM public.fiches_lignes_generiques y WHERE y.fiche_id = f.id ORDER BY y.rang LOOP
    v_ligne := 'ligne ' || x.rang;
    v_res := lower(coalesce(public.fiche_val_texte(x.donnees, 'resultat'), ''));
    v_point := NULL;
    SELECT pc.id INTO v_point FROM public.points_controle_depart pc
     WHERE pc.actif AND lower(btrim(pc.libelle)) = lower(coalesce(public.fiche_val_texte(x.donnees, 'point'), '')) ORDER BY pc.ordre LIMIT 1;
    IF v_res NOT IN ('conforme', 'non_conforme', 'sans_objet') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('resultat_inconnu', 'alerte', 'Resultat attendu : conforme, non conforme ou sans objet',
        v_ligne, NULL, x.donnees ->> 'resultat');
    END IF;
    IF v_res = 'non_conforme' AND public.fiche_val_texte(x.donnees, 'observation') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('observation_absente', 'alerte',
        'Point non conforme sans observation : la validation sera refusee', v_ligne, NULL, x.donnees ->> 'point');
    END IF;
    IF v_point IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('point_hors_liste', 'info',
        'Point absent de la liste parametree : garde dans la note du controle', v_ligne, NULL, x.donnees ->> 'point');
    ELSIF v_point = ANY (v_vus) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('point_en_double', 'alerte', 'Point porte deux fois : la validation sera refusee',
        v_ligne, NULL, x.donnees ->> 'point');
    ELSE
      v_vus := v_vus || v_point;
      IF v_res = 'non_conforme' AND EXISTS (SELECT 1 FROM public.points_controle_depart pc WHERE pc.id = v_point AND pc.bloquant) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('point_bloquant_non_conforme', 'alerte',
          'Point bloquant non conforme : controle non conforme, depart a refuser', v_ligne, NULL, x.donnees ->> 'point');
      END IF;
    END IF;
  END LOOP;
  FOR p IN SELECT pc.id, pc.libelle FROM public.points_controle_depart pc WHERE pc.actif AND pc.id <> ALL (v_vus) ORDER BY pc.ordre, pc.libelle LOOP
    INSERT INTO pg_temp.ecarts_fiche VALUES ('point_manquant', 'alerte', 'Point parametre absent de la fiche : la validation sera refusee',
      f.numero, p.libelle, NULL);
  END LOOP;
END;
$$;

-- =====================================================================
-- 6. FKM : application a la validation et controle
-- =====================================================================
-- Fonction de ligne : reprise de 20261204090000 (D-170), cles du gabarit v3.
-- Releve hors rotation : moment « autre », sans voyage ; le contexte lu sur
-- la feuille accompagne la reference de la piece (numero de fiche).
CREATE OR REPLACE FUNCTION public.fiche_ligne_releve_kilometrique(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_contexte text := lower(coalesce(public.fiche_val_texte(l, 'contexte'), ''));
BEGIN
  IF v_contexte NOT IN ('atelier', 'repositionnement', 'autre') THEN
    RAISE EXCEPTION 'Contexte requis : atelier, repositionnement ou autre' USING ERRCODE = '22023';
  END IF;
  RETURN public.saisir_releve_compteur(public.fiche_val_engin(p_fiche, l), NULL, 'autre', public.fiche_val_num(l, 'compteur'),
    public.fiche_instant_poste(p_fiche, l, 'heure'), 'fiche', p_fiche.numero || ' · ' || v_contexte);
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_releve_kilometrique(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; x record; v_ligne text; v_quand timestamptz; v_km numeric; v_prec record; v_suiv record;
  v_der_quand timestamptz; v_der_km numeric;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  IF f.vehicle_id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('fiche_sans_engin', 'alerte', 'Fiche sans camion : la validation sera refusee', f.numero, NULL, NULL);
    RETURN;
  END IF;
  FOR x IN SELECT y.rang, y.donnees FROM public.fiches_lignes_generiques y WHERE y.fiche_id = f.id ORDER BY y.rang LOOP
    v_ligne := 'ligne ' || x.rang;
    IF lower(coalesce(public.fiche_val_texte(x.donnees, 'contexte'), '')) NOT IN ('atelier', 'repositionnement', 'autre') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('contexte_inconnu', 'alerte', 'Contexte attendu : atelier, repositionnement ou autre',
        v_ligne, NULL, x.donnees ->> 'contexte');
    END IF;
    BEGIN
      v_quand := public.fiche_instant_poste(f, x.donnees, 'heure');
      v_km := public.fiche_val_num(x.donnees, 'compteur');
    EXCEPTION WHEN others THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('valeur_illisible', 'alerte', 'Heure ou compteur illisible : la validation sera refusee',
        v_ligne, NULL, concat_ws(' / ', x.donnees ->> 'heure', x.donnees ->> 'compteur'));
      CONTINUE;
    END;
    IF v_quand IS NULL OR v_km IS NULL THEN
      CONTINUE; -- champ obligatoire deja signale par les ecarts communs
    END IF;
    IF v_der_quand IS NOT NULL AND v_quand >= v_der_quand AND v_km < v_der_km THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('compteur_decroissant', 'alerte',
        'Compteur inferieur a celui d''une ligne plus ancienne de la fiche', v_ligne, v_der_km::text, v_km::text);
    END IF;
    v_der_quand := v_quand; v_der_km := v_km;
    SELECT r.valeur_km, r.releve_le INTO v_prec FROM public.v_releves_compteur r
     WHERE r.vehicle_id = f.vehicle_id AND r.releve_le <= v_quand ORDER BY r.releve_le DESC LIMIT 1;
    IF FOUND AND v_km < v_prec.valeur_km THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('compteur_inferieur_precedent', 'alerte',
        'Compteur inferieur au releve precedent connu : la validation sera refusee', v_ligne,
        v_prec.valeur_km::text || ' km le ' || to_char(v_prec.releve_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'), v_km::text);
    END IF;
    SELECT r.valeur_km, r.releve_le INTO v_suiv FROM public.v_releves_compteur r
     WHERE r.vehicle_id = f.vehicle_id AND r.releve_le > v_quand ORDER BY r.releve_le ASC LIMIT 1;
    IF FOUND AND v_km > v_suiv.valeur_km THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('compteur_superieur_suivant', 'alerte',
        'Compteur superieur au releve suivant connu : la validation sera refusee', v_ligne,
        v_suiv.valeur_km::text || ' km le ' || to_char(v_suiv.releve_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'), v_km::text);
    END IF;
  END LOOP;
END;
$$;

-- Fonctions de ligne et de controle : appelees par valider_fiche et
-- controler_fiche seulement.
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_pointage_engins(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_controle_avant_depart(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_releve_kilometrique(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.fiche_ecarts_pointage_engins(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.fiche_ecarts_controle_avant_depart(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.fiche_ecarts_releve_kilometrique(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 7. Registre et catalogue
-- =====================================================================
INSERT INTO public.fiches_types_generiques (type, fonction_ligne, fonction_ecarts, objet_type, libelle_ligne, note) VALUES
  ('pointage_engins', 'public.fiche_ligne_pointage_engins', 'public.fiche_ecarts_pointage_engins', 'pointage_engin', 'ligne',
   'FP, pointage_engins (gardes de saisir_pointage_fiche) ; D-171'),
  ('controle_avant_depart', 'public.fiche_ligne_controle_avant_depart', 'public.fiche_ecarts_controle_avant_depart', 'controle_depart', 'point',
   'FAV, enregistrer_controle_depart (un controle par fiche) ; D-171'),
  ('releve_kilometrique', 'public.fiche_ligne_releve_kilometrique', 'public.fiche_ecarts_releve_kilometrique', 'releve_compteur', 'releve',
   'FKM, saisir_releve_compteur (moment autre) ; D-171')
ON CONFLICT (type) DO UPDATE SET fonction_ligne = EXCLUDED.fonction_ligne, fonction_ecarts = EXCLUDED.fonction_ecarts,
  objet_type = EXCLUDED.objet_type, libelle_ligne = EXCLUDED.libelle_ligne, actif = true, note = EXCLUDED.note;

-- Impression depuis le module, saisie au gabarit, controle et validation en
-- place. FP attend la branche generique de controler_fiche (D-171).
UPDATE public.fiches_catalogue SET etat_integration = 'operationnel'
 WHERE code IN ('FAV', 'FKM') AND active AND etat_integration <> 'operationnel';
