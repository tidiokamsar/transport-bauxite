/*
  # Saisie directe des pleins et des pointages sur telephone, validee par la fiche (D-263)

  Decision du proprietaire du 2026-11-29 : « autoriser la saisie directe des
  pleins et des pointages sur telephone, mais a faire valider par la fiche si
  tout est correct ». Cartographie et regles : docs/simplification/05_SAISIE_DIRECTE.md.

  Principe : une saisie directe n'ecrit qu'une LIGNE de fiche, par la fonction
  existante de saisie d'une ligne, sur la fiche du jour (creee si absente).
  Aucune fonction de comptage n'est modifiee : rien ne compte avant la
  validation de la fiche par une autre personne, parce que
  - plein : la ligne est rangee dans fiches_carburant_lignes ; le stock des
    cuves, le CMUP (D-237), couts_engin et les consommations lisent
    mouvements_carburant et fuel_transactions, ecrits par valider_fiche
    seulement (D-089 (5), D-140) ;
  - pointage : la ligne est rangee dans fiches_lignes_generiques (FP au moteur
    generique, D-170, D-171) ; la ligne de pointages_engins n'existe qu'apres
    la validation (fiche_ligne_pointage_engins). Jamais saisir_pointage_fiche,
    qui ecrit pointages_engins des la saisie (plusieurs lecteurs de
    pointages_engins ne filtrent pas l'etat de la fiche).

  1. Fiche du jour. Plein : fiche FC de la cuve, du jour et du poste ;
     pointage : fiche FP de l'engin, du jour et du poste (une feuille par engin
     et par poste, un seul pointage par feuille, gabarit FP v3). Meme regle de
     doublon que creer_fiche, sous verrou consultatif. Une fiche papier deja
     ouverte pour la meme cuve (ou le meme engin) et le meme poste n'est jamais
     melangee a des saisies directes : refus, le plein ou le pointage se note
     sur la feuille. Fiche creee par creer_fiche (numero CODE-AAMMJJ-NNN par
     max + 1 sous verrou, dans la transaction : une saisie refusee ne
     consomme aucun numero), marquee `saisie_directe`.
  2. Derogation D-263 au cycle D-089 : la fiche nait preparee et passe
     directement en saisie (preparee -> saisie_en_cours, transition deja
     admise par le graphe), sans impression, remise ni retour. Journal :
     « debut_saisie_directe ». Apres chaque ligne, la fiche est close,
     soumise et controlee par l'auteur de la ligne : elle attend la validation
     (a_controler), visible dans « Mes validations ». Un nouveau plein sur une
     fiche qui attend la validation la fait revenir en saisie (a_controler ->
     a_corriger -> saisie_en_cours, journal « reprise_saisie_directe »), puis
     elle est de nouveau soumise et controlee : la version de la fiche change,
     un valideur qui avait ouvert l'ancienne version recoit 40001. Refus : fiche
     du poste validee, archivee, ou renvoyee a corriger par le valideur.
  3. Saisie : `saisir_plein_terrain` (engin, litres, compteur, cuve, heure,
     beneficiaire) par saisir_ligne_carburant ; la ligne recoit la version du
     gabarit FC en vigueur (controle fiche_carburant_ecarts_socle : engin
     immobilise, compteur en recul, reservoir, signature ; validation = decision
     du registre quand la cuve est ouverte, comme la FC papier).
     `saisir_pointage_terrain` (engin, index de l'horametre debut et fin,
     heures productives, arrets debut/fin/motif) par saisir_ligne_fiche ;
     pointage_engin_verifier est appele AVANT la creation de la fiche (regle
     D-193 : heures productives exigees si le tarif applicable est a l'heure,
     jamais deduites des heures moteur ; refus si superieures aux heures moteur).
     Site deduit de l'objet : la cuve pour un plein ; le poste (ou le site
     choisi) pour un pointage ; jamais vehicles.site_id. Droits du module
     (fuel, maintenance), site_permis, vehicule_permis. Valeur impossible
     (NaN, Infinity, negative, nulle pour des litres) : 22023. Compteur
     inferieur au precedent et plein sur engin immobilise : signales (ecart du
     controle et reponse), jamais bloques ni corriges.
  4. Idempotence par cle client (D-241) : cles_client_terrain, meme
     mecanisme que les fonctions *_terrain ; la cle archive la ligne creee.
  5. Separation des taches par ligne : sur une fiche de saisie directe, la
     validation est refusee (42501, separation_violee) a l'auteur ou au
     correcteur de CHAQUE ligne, en plus de la regle existante (saisie_par et
     auteurs du journal).
  6. Liste blanche hors ligne : emetteur `compte` seul (jamais le jeton
     d'appareil, D-221).

  Additive et idempotente. Retour arriere :
  UPDATE public.sync_operations_autorisees SET actif = false WHERE decision = 'D-263';
  REVOKE EXECUTE ON FUNCTION public.saisir_plein_terrain(...), public.saisir_pointage_terrain(...) FROM authenticated;
*/

-- =====================================================================
-- 1. Marqueur des fiches de saisie directe
-- =====================================================================
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS saisie_directe boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.fiches_terrain.saisie_directe IS
  'D-263 : fiche du jour creee par une saisie directe sur telephone (saisir_plein_terrain, saisir_pointage_terrain) ; ses lignes ne comptent qu''apres validation par une autre personne.';
CREATE INDEX IF NOT EXISTS idx_fiches_terrain_saisie_directe ON public.fiches_terrain (etat, site_id) WHERE saisie_directe;

-- =====================================================================
-- 2. Poste et date d'operation d'une saisie directe
-- =====================================================================
-- Poste donne, ou deduit de l'heure (un seul poste actif dont les horaires
-- contiennent l'heure). Date d'operation : jour de l'heure, sauf poste de nuit
-- (fin <= debut) apres minuit : veille (meme regle que fiche_instant_poste).
-- Heures en UTC, comme les fiches (Guinee : UTC+0).
CREATE OR REPLACE FUNCTION public.saisie_directe_poste(p_heure timestamptz, p_shift_id uuid, p_dans_le_poste boolean DEFAULT true)
RETURNS TABLE (o_shift_id uuid, o_date date)
LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  w public.work_shifts; n integer;
  t time := (p_heure AT TIME ZONE 'UTC')::time;
  d date := (p_heure AT TIME ZONE 'UTC')::date;
  v_dedans boolean;
BEGIN
  IF p_shift_id IS NOT NULL THEN
    SELECT * INTO w FROM public.work_shifts WHERE id = p_shift_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Poste introuvable' USING ERRCODE = '22023';
    END IF;
  ELSE
    SELECT count(*) INTO n FROM public.work_shifts ws
     WHERE coalesce(ws.is_active, true)
       AND CASE WHEN ws.end_time > ws.start_time THEN t >= ws.start_time AND t < ws.end_time
                ELSE t >= ws.start_time OR t < ws.end_time END;
    IF n = 0 THEN
      RAISE EXCEPTION 'Aucun poste ne couvre l''heure % : choisir le poste', to_char(t, 'HH24:MI') USING ERRCODE = '22023';
    ELSIF n > 1 THEN
      RAISE EXCEPTION 'Plusieurs postes couvrent l''heure % : choisir le poste', to_char(t, 'HH24:MI') USING ERRCODE = '22023';
    END IF;
    SELECT * INTO w FROM public.work_shifts ws
     WHERE coalesce(ws.is_active, true)
       AND CASE WHEN ws.end_time > ws.start_time THEN t >= ws.start_time AND t < ws.end_time
                ELSE t >= ws.start_time OR t < ws.end_time END;
  END IF;
  v_dedans := CASE WHEN w.end_time > w.start_time THEN t >= w.start_time AND t < w.end_time
                   ELSE t >= w.start_time OR t < w.end_time END;
  IF p_dans_le_poste AND NOT v_dedans THEN
    RAISE EXCEPTION 'Heure % hors du poste % (% - %)', to_char(t, 'HH24:MI'), w.display_name,
      to_char(w.start_time, 'HH24:MI'), to_char(w.end_time, 'HH24:MI') USING ERRCODE = '22023';
  END IF;
  o_shift_id := w.id;
  o_date := CASE WHEN w.end_time <= w.start_time AND t < w.end_time THEN d - 1 ELSE d END;
  RETURN NEXT;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisie_directe_poste(timestamptz, uuid, boolean) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 3. Reponse d'une saisie directe (aussi rendue au rejeu d'une cle)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.saisie_directe_resultat(p_genre text, p_ligne uuid, p_rejouee boolean)
RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE f public.fiches_terrain; v_fiche uuid; v_rang integer; v_signalements jsonb;
BEGIN
  IF p_genre = 'plein' THEN
    SELECT l.fiche_id, l.rang INTO v_fiche, v_rang FROM public.fiches_carburant_lignes l WHERE l.id = p_ligne;
  ELSE
    SELECT g.fiche_id, g.rang INTO v_fiche, v_rang FROM public.fiches_lignes_generiques g WHERE g.id = p_ligne;
  END IF;
  SELECT * INTO f FROM public.fiches_terrain WHERE id = v_fiche;
  IF f.id IS NULL THEN
    RAISE EXCEPTION 'Saisie directe introuvable' USING ERRCODE = 'P0002';
  END IF;
  -- Ecarts du dernier controle qui concernent la ligne (plein : « ligne N ... » ;
  -- pointage : la feuille ne porte qu'un pointage, tous ses ecarts).
  SELECT coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('code', e.code, 'libelle', e.libelle,
           'attendu', e.attendu, 'constate', e.constate)) ORDER BY e.code), '[]'::jsonb)
    INTO v_signalements
    FROM public.fiches_ecarts e
   WHERE e.fiche_id = f.id AND e.controle_no = f.controle_no AND e.gravite = 'alerte'
     AND (p_genre <> 'plein' OR e.objet LIKE 'ligne ' || v_rang || ' %' OR e.objet = 'ligne ' || v_rang);
  RETURN jsonb_build_object(
    'genre', p_genre, 'ligne_id', p_ligne, 'rang', v_rang, 'fiche_id', f.id, 'numero', f.numero,
    'date_fiche', f.date_fiche, 'shift_id', f.shift_id, 'site_id', f.site_id, 'etat_fiche', f.etat,
    'etat', CASE WHEN f.etat IN ('validee', 'archivee') THEN 'validee' WHEN f.etat = 'annulee' THEN 'annulee' ELSE 'a_valider' END,
    'signalements', v_signalements, 'rejouee', p_rejouee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisie_directe_resultat(text, uuid, boolean) FROM PUBLIC, anon, authenticated;

-- Fin d'une saisie directe : la fiche est close, soumise et controlee par
-- l'auteur de la ligne ; elle attend la validation par une autre personne.
CREATE OR REPLACE FUNCTION public.saisie_directe_soumettre(p_fiche uuid)
RETURNS void
LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  PERFORM public.terminer_saisie_fiche(p_fiche, NULL);
  PERFORM public.soumettre_fiche_controle(p_fiche, NULL);
  PERFORM public.controler_fiche(p_fiche);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisie_directe_soumettre(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 4. Plein saisi sur telephone
-- =====================================================================
CREATE OR REPLACE FUNCTION public.saisir_plein_terrain(
  p_cle_client text, p_vehicle_id uuid, p_litres numeric, p_compteur numeric, p_stockage_id uuid,
  p_heure timestamptz DEFAULT NULL, p_shift_id uuid DEFAULT NULL, p_beneficiaire text DEFAULT NULL,
  p_beneficiaire_confirme boolean DEFAULT false, p_observations text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_ligne uuid; v_heure timestamptz := coalesce(p_heure, now()); v public.vehicles; s public.stockages_carburant;
  v_shift uuid; v_date date; f public.fiches_terrain; v_fiche uuid; v_rang integer; v_poste uuid;
  v_benef text := nullif(btrim(coalesce(p_beneficiaire, '')), ''); v_driver uuid; v_horaire boolean; v_nom text;
  v_papier text;
BEGIN
  v_ligne := public.cle_terrain_rejouee(p_cle_client, 'saisir_plein_terrain');
  IF v_ligne IS NOT NULL THEN
    RETURN public.saisie_directe_resultat('plein', v_ligne, true);
  END IF;
  -- Valeurs impossibles : refusees, jamais corrigees.
  IF NOT public.terrain_nombre_fini(p_litres) OR NOT public.terrain_nombre_fini(p_compteur) THEN
    RAISE EXCEPTION 'Valeur impossible (NaN ou infini) : litres et compteur sont des nombres finis' USING ERRCODE = '22023';
  END IF;
  IF p_litres IS NULL OR p_litres <= 0 THEN
    RAISE EXCEPTION 'Quantite en litres positive requise' USING ERRCODE = '22023';
  END IF;
  IF p_compteur IS NULL OR p_compteur < 0 THEN
    RAISE EXCEPTION 'Compteur de l''engin requis (km ou heures lus au tableau de bord, jamais estimes)' USING ERRCODE = '22023';
  END IF;
  IF v_heure > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Heure du plein dans le futur' USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write('fuel') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le carburant requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = p_vehicle_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Engin introuvable' USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(v.id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501';
  END IF;
  IF p_stockage_id IS NULL THEN
    RAISE EXCEPTION 'Cuve source requise : le plein passe par le registre carburant' USING ERRCODE = '22023';
  END IF;
  -- Site deduit de la cuve (jamais du site de l'engin) ; droit et perimetre controles.
  s := public.stockage_ecrivable(p_stockage_id);
  SELECT x.o_shift_id, x.o_date INTO v_shift, v_date FROM public.saisie_directe_poste(v_heure, p_shift_id, true) x;
  SELECT p.id INTO v_poste FROM public.postes p WHERE p.site_id = s.site_id AND p.date_poste = v_date AND p.shift_id = v_shift;

  -- Fiche du jour de la cuve et du poste (regle de doublon de creer_fiche).
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.saisie_directe.carburant:' || s.id::text || ':' || v_date::text || ':' || v_shift::text));
  SELECT string_agg(fi.numero, ', ' ORDER BY fi.numero) INTO v_papier FROM public.fiches_terrain fi
   WHERE fi.type = 'carburant' AND fi.date_fiche = v_date AND fi.stockage_id = s.id AND fi.etat <> 'annulee'
     AND (fi.shift_id IS NULL OR fi.shift_id = v_shift) AND NOT fi.saisie_directe;
  IF v_papier IS NOT NULL THEN
    RAISE EXCEPTION 'Fiche papier % ouverte pour la cuve % et ce poste : noter le plein sur la feuille', v_papier, s.code
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO f FROM public.fiches_terrain fi
   WHERE fi.type = 'carburant' AND fi.date_fiche = v_date AND fi.stockage_id = s.id AND fi.etat <> 'annulee'
     AND (fi.shift_id IS NULL OR fi.shift_id = v_shift) AND fi.saisie_directe
   ORDER BY fi.numero LIMIT 1 FOR UPDATE;
  IF f.id IS NULL THEN
    v_nom := (SELECT nullif(btrim(pr.full_name), '') FROM public.profiles pr WHERE pr.id = auth.uid());
    v_fiche := public.creer_fiche('carburant', v_date, s.site_id, v_shift, NULL, NULL, s.id, v_poste, NULL, v_nom);
    UPDATE public.fiches_terrain SET saisie_directe = true WHERE id = v_fiche;
    PERFORM public.fiche_passer(v_fiche, 'saisie_en_cours', 'debut_saisie_directe',
      'Fiche du poste creee par la saisie directe sur telephone (D-263) : impression, remise et retour sans objet',
      jsonb_build_object('genre', 'plein', 'cuve', s.code));
  ELSE
    v_fiche := f.id;
    IF f.etat IN ('validee', 'archivee') THEN
      RAISE EXCEPTION 'Fiche % du poste deja validee : un nouveau plein se saisit au poste suivant ou sur une fiche papier', f.numero
        USING ERRCODE = '22023';
    ELSIF f.etat = 'a_corriger' THEN
      RAISE EXCEPTION 'Fiche % renvoyee a corriger par le valideur : faire corriger la fiche avant un nouveau plein', f.numero
        USING ERRCODE = '22023';
    ELSIF f.etat = 'a_controler' THEN
      PERFORM public.fiche_passer(v_fiche, 'a_corriger', 'reprise_saisie_directe',
        'Nouveau plein saisi sur telephone : la fiche revient en saisie avant une nouvelle soumission');
      PERFORM public.fiche_passer(v_fiche, 'saisie_en_cours', 'reprise_saisie_directe');
    ELSIF f.etat IN ('saisie_terminee', 'preparee') THEN
      PERFORM public.fiche_passer(v_fiche, 'saisie_en_cours', 'reprise_saisie_directe');
    ELSIF f.etat <> 'saisie_en_cours' THEN
      RAISE EXCEPTION 'Fiche % a l''etat % : saisie directe impossible', f.numero, f.etat USING ERRCODE = '22023';
    END IF;
  END IF;

  -- Ligne : fonction existante de saisie d'une ligne FC (D-089).
  SELECT coalesce(max(l.rang), 0) + 1 INTO v_rang FROM public.fiches_carburant_lignes l WHERE l.fiche_id = v_fiche;
  v_horaire := v.vehicle_type::text IN ('loader', 'excavator');
  IF v_benef IS NOT NULL THEN
    SELECT min(d.id::text)::uuid INTO v_driver FROM public.drivers d WHERE lower(btrim(d.name)) = lower(v_benef) HAVING count(*) = 1;
  END IF;
  v_ligne := public.saisir_ligne_carburant(v_fiche, v_rang, jsonb_strip_nulls(jsonb_build_object(
    'vehicle_id', v.id, 'driver_id', v_driver, 'stockage_id', s.id, 'distribue_le', v_heure, 'litres', p_litres,
    'compteur_km', CASE WHEN v_horaire THEN NULL ELSE p_compteur END,
    'horametre', CASE WHEN v_horaire THEN p_compteur END,
    'destinataire_confirme', coalesce(p_beneficiaire_confirme, false), 'destinataire_nom', v_benef,
    'agent_distributeur', (SELECT nullif(btrim(pr.full_name), '') FROM public.profiles pr WHERE pr.id = auth.uid()),
    'observations', nullif(btrim(coalesce(p_observations, '')), ''))));
  -- Controles de la FC au gabarit en vigueur (D-140) et validation = decision du registre.
  UPDATE public.fiches_carburant_lignes SET gabarit_version = (public.fiche_gabarit('carburant') ->> 'version')::integer
   WHERE id = v_ligne;
  PERFORM public.fiche_journaliser(v_fiche, 'saisie_directe', NULL, NULL,
    jsonb_build_object('genre', 'plein', 'rang', v_rang, 'ligne_id', v_ligne, 'heure', v_heure));
  PERFORM public.saisie_directe_soumettre(v_fiche);
  PERFORM public.cle_terrain_memoriser(p_cle_client, 'saisir_plein_terrain', v_ligne);
  RETURN public.saisie_directe_resultat('plein', v_ligne, false);
END;
$$;
COMMENT ON FUNCTION public.saisir_plein_terrain(text, uuid, numeric, numeric, uuid, timestamptz, uuid, text, boolean, text) IS
  'D-263 : plein saisi sur telephone, ligne a valider sur la fiche FC du jour de la cuve et du poste (creee si absente) ; ne compte qu''apres validation de la fiche par une autre personne ; idempotent par p_cle_client.';

-- =====================================================================
-- 5. Pointage d'engin saisi sur telephone
-- =====================================================================
-- p_arrets : liste [{debut, fin, cause}] ; debut et fin en heure HH:MM du poste
-- ou en instant ISO. Heures d'arret calculees de ces bornes, jamais saisies
-- comme une duree sans bornes (controle contre les immobilisations, D-171).
CREATE OR REPLACE FUNCTION public.saisir_pointage_terrain(
  p_cle_client text, p_vehicle_id uuid, p_index_debut numeric, p_index_fin numeric,
  p_heures_productives numeric DEFAULT NULL, p_arrets jsonb DEFAULT '[]'::jsonb, p_site_id uuid DEFAULT NULL,
  p_poste_id uuid DEFAULT NULL, p_shift_id uuid DEFAULT NULL, p_date_poste date DEFAULT NULL,
  p_operateur text DEFAULT NULL, p_observations text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_ligne uuid; v public.vehicles; p public.postes; v_site uuid; v_shift uuid; v_date date; v_poste uuid;
  f public.fiches_terrain; v_fiche uuid; v_existe text; v_dir boolean; a jsonb; v_arrets jsonb := '[]'::jsonb;
  v_lignes jsonb := '[]'::jsonb; v_deb timestamptz; v_fin timestamptz; v_cause text; v_premiere jsonb; i integer := 0;
  v_module text := public.fiche_module('pointage_engins'); v_nom text;
BEGIN
  v_ligne := public.cle_terrain_rejouee(p_cle_client, 'saisir_pointage_terrain');
  IF v_ligne IS NOT NULL THEN
    RETURN public.saisie_directe_resultat('pointage', v_ligne, true);
  END IF;
  IF NOT public.terrain_nombre_fini(p_index_debut) OR NOT public.terrain_nombre_fini(p_index_fin)
     OR NOT public.terrain_nombre_fini(p_heures_productives) THEN
    RAISE EXCEPTION 'Valeur impossible (NaN ou infini) : index et heures sont des nombres finis' USING ERRCODE = '22023';
  END IF;
  IF p_index_debut IS NULL OR p_index_fin IS NULL THEN
    RAISE EXCEPTION 'Index de l''horametre au debut et a la fin requis : la fiche de pointage ne se valide pas sans eux'
      USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(v_module) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis pour pointer un engin' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = p_vehicle_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Engin introuvable' USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(v.id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501';
  END IF;
  -- Site, poste et date : du poste ouvert si donne, sinon du site choisi et du
  -- poste (donne ou deduit de l'heure presente) ; jamais du site de l'engin.
  IF p_poste_id IS NOT NULL THEN
    SELECT * INTO p FROM public.postes WHERE id = p_poste_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Poste introuvable' USING ERRCODE = '22023';
    END IF;
    IF (p_site_id IS NOT NULL AND p_site_id <> p.site_id) OR (p_shift_id IS NOT NULL AND p_shift_id <> p.shift_id)
       OR (p_date_poste IS NOT NULL AND p_date_poste <> p.date_poste) THEN
      RAISE EXCEPTION 'Poste d''un autre site, d''un autre horaire ou d''une autre date' USING ERRCODE = '22023';
    END IF;
    v_site := p.site_id; v_shift := p.shift_id; v_date := p.date_poste; v_poste := p.id;
  ELSE
    IF p_site_id IS NULL THEN
      RAISE EXCEPTION 'Site du pointage requis (site choisi ou poste ouvert)' USING ERRCODE = '22023';
    END IF;
    v_site := p_site_id;
    SELECT x.o_shift_id, x.o_date INTO v_shift, v_date FROM public.saisie_directe_poste(now(), p_shift_id, p_shift_id IS NULL) x;
    v_date := coalesce(p_date_poste, v_date);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sites si WHERE si.id = v_site) THEN
    RAISE EXCEPTION 'Site introuvable' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  IF v_date > (now() AT TIME ZONE 'UTC')::date THEN
    RAISE EXCEPTION 'Date du poste dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_poste IS NULL THEN
    SELECT po.id INTO v_poste FROM public.postes po WHERE po.site_id = v_site AND po.date_poste = v_date AND po.shift_id = v_shift;
  END IF;

  -- Fiche du jour de l'engin et du poste : une feuille, un pointage.
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.saisie_directe.pointage:' || v.id::text || ':' || v_date::text || ':' || v_shift::text));
  SELECT fi.numero, fi.saisie_directe INTO v_existe, v_dir FROM public.fiches_terrain fi
   WHERE fi.type = 'pointage_engins' AND fi.vehicle_id = v.id AND fi.date_fiche = v_date AND fi.etat <> 'annulee'
     AND (fi.shift_id IS NULL OR fi.shift_id = v_shift)
   ORDER BY fi.numero LIMIT 1;
  IF v_existe IS NOT NULL AND v_dir THEN
    RAISE EXCEPTION 'Engin % deja pointe pour ce poste (fiche %) : une correction passe par la fiche', v.registration, v_existe
      USING ERRCODE = '23505';
  ELSIF v_existe IS NOT NULL THEN
    RAISE EXCEPTION 'Fiche de pointage papier % ouverte pour l''engin % et ce poste : saisir la feuille', v_existe, v.registration
      USING ERRCODE = '23505';
  END IF;

  -- Arrets : bornes lues comme sur la feuille FP (heure du poste ou instant).
  f.id := NULL; f.numero := 'nouvelle fiche'; f.date_fiche := v_date; f.shift_id := v_shift; f.vehicle_id := v.id; f.site_id := v_site;
  IF jsonb_typeof(coalesce(p_arrets, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'Arrets attendus sous forme de liste' USING ERRCODE = '22023';
  END IF;
  FOR a IN SELECT x FROM jsonb_array_elements(coalesce(p_arrets, '[]'::jsonb)) AS q(x) LOOP
    IF jsonb_typeof(a) <> 'object' THEN
      RAISE EXCEPTION 'Arret attendu sous forme d''objet (debut, fin, cause)' USING ERRCODE = '22023';
    END IF;
    v_deb := public.fiche_instant_poste(f, a, 'debut');
    v_fin := public.fiche_instant_poste(f, a, 'fin');
    v_cause := nullif(btrim(coalesce(a ->> 'cause', '')), '');
    IF v_deb IS NULL OR v_fin IS NULL OR v_cause IS NULL THEN
      RAISE EXCEPTION 'Arret : debut, fin et motif requis' USING ERRCODE = '22023';
    END IF;
    v_arrets := v_arrets || jsonb_build_array(jsonb_build_object('debut', v_deb, 'fin', v_fin, 'cause', v_cause));
  END LOOP;
  -- Regle D-193 avant toute ecriture : heures productives exigees si le tarif
  -- applicable a l'engin a la date est a l'heure, jamais deduites des heures
  -- moteur, refusees au-dela ; arrets coherents.
  PERFORM public.pointage_engin_verifier(f, v.id, p_index_debut, p_index_fin, p_heures_productives, NULL, NULL, v_arrets);

  v_nom := (SELECT nullif(btrim(pr.full_name), '') FROM public.profiles pr WHERE pr.id = auth.uid());
  v_fiche := public.creer_fiche('pointage_engins', v_date, v_site, v_shift, v.id, NULL, NULL, v_poste, NULL, v_nom);
  UPDATE public.fiches_terrain SET saisie_directe = true WHERE id = v_fiche;
  PERFORM public.fiche_passer(v_fiche, 'saisie_en_cours', 'debut_saisie_directe',
    'Fiche du poste creee par la saisie directe sur telephone (D-263) : impression, remise et retour sans objet',
    jsonb_build_object('genre', 'pointage', 'engin', v.registration));

  -- Ligne 1 : operateur, index, heures productives (si notees), premier arret ;
  -- lignes suivantes : un arret par ligne (gabarit FP v3).
  v_premiere := jsonb_strip_nulls(jsonb_build_object(
    'operateur', nullif(btrim(coalesce(p_operateur, '')), ''),
    'index_debut', p_index_debut::text, 'index_fin', p_index_fin::text,
    'heures_productives', p_heures_productives::text,
    'observations', nullif(btrim(coalesce(p_observations, '')), '')));
  FOR a IN SELECT x FROM jsonb_array_elements(v_arrets) AS q(x) LOOP
    i := i + 1;
    IF i = 1 THEN
      v_premiere := v_premiere || jsonb_build_object('arret_debut', a ->> 'debut', 'arret_fin', a ->> 'fin', 'arret_cause', a ->> 'cause');
    ELSE
      v_lignes := v_lignes || jsonb_build_array(jsonb_build_object('arret_debut', a ->> 'debut', 'arret_fin', a ->> 'fin', 'arret_cause', a ->> 'cause'));
    END IF;
  END LOOP;
  v_ligne := public.saisir_ligne_fiche(v_fiche, 1, v_premiere, NULL);
  i := 1;
  FOR a IN SELECT x FROM jsonb_array_elements(v_lignes) AS q(x) LOOP
    i := i + 1;
    PERFORM public.saisir_ligne_fiche(v_fiche, i, a, NULL);
  END LOOP;
  PERFORM public.fiche_journaliser(v_fiche, 'saisie_directe', NULL, NULL,
    jsonb_build_object('genre', 'pointage', 'lignes', i, 'ligne_id', v_ligne));
  PERFORM public.saisie_directe_soumettre(v_fiche);
  PERFORM public.cle_terrain_memoriser(p_cle_client, 'saisir_pointage_terrain', v_ligne);
  RETURN public.saisie_directe_resultat('pointage', v_ligne, false);
END;
$$;
COMMENT ON FUNCTION public.saisir_pointage_terrain(text, uuid, numeric, numeric, numeric, jsonb, uuid, uuid, uuid, date, text, text) IS
  'D-263 : pointage d''engin saisi sur telephone, fiche FP du jour de l''engin et du poste creee, lignes a valider ; heures productives selon D-193, jamais deduites des heures moteur ; rien n''est ecrit dans pointages_engins avant la validation par une autre personne ; idempotent par p_cle_client.';

REVOKE EXECUTE ON FUNCTION public.saisir_plein_terrain(text, uuid, numeric, numeric, uuid, timestamptz, uuid, text, boolean, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.saisir_pointage_terrain(text, uuid, numeric, numeric, numeric, jsonb, uuid, uuid, uuid, date, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_plein_terrain(text, uuid, numeric, numeric, uuid, timestamptz, uuid, text, boolean, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.saisir_pointage_terrain(text, uuid, numeric, numeric, numeric, jsonb, uuid, uuid, uuid, date, text, text) TO authenticated, service_role;

-- =====================================================================
-- 6. Separation des taches par ligne sur les fiches de saisie directe
-- =====================================================================
-- En plus de valider_fiche (saisie_par et auteurs du journal) : la validation
-- d'une fiche de saisie directe est refusee a l'auteur ou au correcteur de
-- chacune de ses lignes (delegations comprises, separation_violee).
CREATE OR REPLACE FUNCTION public.fiches_terrain_separation_lignes()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_module text := public.fiche_module(NEW.type); v_rang integer;
BEGIN
  IF auth.uid() IS NULL OR NOT NEW.saisie_directe THEN
    RETURN NEW;
  END IF;
  SELECT x.rang INTO v_rang FROM (
    SELECT l.rang, a.auteur, a.le FROM public.fiches_carburant_lignes l
      CROSS JOIN LATERAL (VALUES (l.saisi_par, l.saisi_le), (l.modifie_par, l.modifie_le)) AS a(auteur, le)
     WHERE l.fiche_id = NEW.id
    UNION ALL
    SELECT g.rang, a.auteur, a.le FROM public.fiches_lignes_generiques g
      CROSS JOIN LATERAL (VALUES (g.saisi_par, g.saisi_le), (g.modifie_par, g.modifie_le)) AS a(auteur, le)
     WHERE g.fiche_id = NEW.id) x
   WHERE x.auteur IS NOT NULL AND public.separation_violee(x.auteur, v_module, v_module, x.le)
   ORDER BY x.rang LIMIT 1;
  IF v_rang IS NOT NULL THEN
    RAISE EXCEPTION 'separation_violee : la ligne % de la fiche % a ete saisie ou corrigee par vous ; la validation revient a une autre personne',
      v_rang, NEW.numero USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiches_terrain_separation_lignes() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS fiches_terrain_separation_lignes ON public.fiches_terrain;
CREATE TRIGGER fiches_terrain_separation_lignes
  BEFORE UPDATE OF etat ON public.fiches_terrain
  FOR EACH ROW WHEN (NEW.etat = 'validee' AND OLD.etat IS DISTINCT FROM 'validee')
  EXECUTE FUNCTION public.fiches_terrain_separation_lignes();

-- =====================================================================
-- 7. Liste blanche hors ligne (emetteur compte seul, jamais l'appareil)
-- =====================================================================
INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('saisir_plein_terrain', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Plein saisi sur le telephone, ligne a valider sur la fiche FC du jour de la cuve et du poste : idempotent par p_cle_client ; ne compte qu''apres validation de la fiche', 'D-263', ARRAY['compte']),
  ('saisir_pointage_terrain', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Pointage d''engin saisi sur le telephone, fiche FP du jour de l''engin et du poste : idempotent par p_cle_client ; heures productives selon D-193 ; ne compte qu''apres validation', 'D-263', ARRAY['compte'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision,
  emetteurs = EXCLUDED.emetteurs, actif = true;
