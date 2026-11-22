/*
  # Pilote 2 du socle des fiches (D-140) : FC, distribution de carburant

  Sur le socle D-138 (migration 20261130100000), sans le recopier :
  1. Gabarit FC version 3 dans `documents_modeles` (lu par fiche_gabarit) :
     en-tete (site, cuve source, date, poste, pompiste), index du compteur de
     la pompe en debut et fin de poste, grille (heure, engin, chauffeur ou
     operateur, compteur ou horametre, litres, signature du beneficiaire),
     totaux, observations, signatures du pompiste et visa du chef de poste.
     Aucun prix : les prix viennent des documents de livraison CBG.
  2. Impression : `imprimer_fiche('carburant', ..., p_stockage_id, ...)`
     existante (une feuille par cuve et par poste, reimpression = copie, meme
     numero). Aucun changement serveur.
  3. Saisie en un geste : `saisir_fiche_carburant` (retour, index de la
     pompe, lignes, fin de saisie, soumission, controle). Rien ne compte
     avant validation : aucune transaction ni aucun mouvement carburant.
  4. Controle : `fiche_carburant_ecarts_socle` (total des litres contre
     ecart d'index de la pompe, engin inconnu, immobilise ou indisponible,
     compteur en recul, litres au-dela du reservoir quand il est connu,
     beneficiaire non signataire) ; le solde de la cuve reste controle par
     `controler_fiche`. Ecarts listes, jamais corriges.
  5. Validation (`valider_fiche`, separation_violee) : chaque ligne devient
     UNE transaction et UN mouvement de distribution (voie D-089 existante),
     jamais deux (reference de ligne, transaction et mouvement uniques) ;
     quand la cuve est ouverte par un inventaire, la validation vaut
     decision du registre (`decider_mouvement_carburant`). Refus :
     `renvoyer_fiche_correction` (motif).
  6. `fiche_feuille` porte les lignes FC, la cuve et les index de la pompe.

  Colonnes ajoutees : fiches_terrain.index_pompe_debut et index_pompe_fin ;
  fiches_carburant_lignes.engin_saisi (immatriculation lue sur la feuille,
  engin inconnu de SIGTB) et gabarit_version (ligne au gabarit unique) ;
  fiches_carburant_lignes.vehicle_id devient facultatif quand engin_saisi
  est porte (contrainte : l'un ou l'autre).

  Additive et idempotente. Fonctions reprises de leur derniere definition
  (20261130100000) : controler_fiche, valider_fiche, fiche_feuille.
  `saisir_plein`, `saisir_carburant` et `saisir_ligne_carburant` restent
  (demonstration, synchronisation mobile) ; l'interface ne les appelle plus.
*/

-- =====================================================================
-- 1. Colonnes
-- =====================================================================
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS index_pompe_debut numeric;
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS index_pompe_fin numeric;
ALTER TABLE public.fiches_carburant_lignes ADD COLUMN IF NOT EXISTS engin_saisi text;
ALTER TABLE public.fiches_carburant_lignes ADD COLUMN IF NOT EXISTS gabarit_version integer;
ALTER TABLE public.fiches_carburant_lignes ALTER COLUMN vehicle_id DROP NOT NULL;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fiches_terrain_index_pompe_check'
                    AND conrelid = 'public.fiches_terrain'::regclass) THEN
    ALTER TABLE public.fiches_terrain ADD CONSTRAINT fiches_terrain_index_pompe_check
      CHECK ((index_pompe_debut IS NULL OR index_pompe_debut >= 0)
         AND (index_pompe_fin IS NULL OR index_pompe_debut IS NULL OR index_pompe_fin >= index_pompe_debut));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fiches_carburant_lignes_engin_check'
                    AND conrelid = 'public.fiches_carburant_lignes'::regclass) THEN
    ALTER TABLE public.fiches_carburant_lignes ADD CONSTRAINT fiches_carburant_lignes_engin_check
      CHECK (vehicle_id IS NOT NULL OR nullif(btrim(coalesce(engin_saisi, '')), '') IS NOT NULL);
  END IF;
END $$;

-- =====================================================================
-- 2. Gabarit FC version 3 (circuit repris de la version 2)
-- =====================================================================
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, 3, m.nom, m.famille, m.module, 'paysage', m.objectif,
  '[{"type":"entete","champs":["fiche","date","site","cuve","poste","pompiste"]},
    {"type":"releves","titre":"Compteur de la pompe","champs":[
      {"cle":"index_pompe_debut","libelle":"Index pompe en début de poste","type":"index"},
      {"cle":"index_pompe_fin","libelle":"Index pompe en fin de poste","type":"index"}]},
    {"type":"grille","cle":"distributions","titre":"Distributions aux engins","lignes_libres":14,"colonnes":[
      {"cle":"rang","libelle":"N°","type":"rang"},
      {"cle":"heure","libelle":"Heure","type":"heure"},
      {"cle":"engin","libelle":"Engin (immatriculation)","type":"engin"},
      {"cle":"beneficiaire","libelle":"Chauffeur ou opérateur","type":"texte"},
      {"cle":"compteur","libelle":"Compteur (km) ou horamètre (h)","type":"compteur"},
      {"cle":"litres","libelle":"Litres","type":"litres"},
      {"cle":"signature","libelle":"Signature du bénéficiaire","type":"signature"}]},
    {"type":"totaux","champs":[
      {"cle":"total_litres","libelle":"Total des litres distribués"},
      {"cle":"ecart_index","libelle":"Index fin moins index début"}]},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Une ligne par plein. Heure au format HH:MM. Chaque bénéficiaire signe sa ligne. Relever l''index de la pompe au début et à la fin du poste. Aucun prix sur la fiche : les prix viennent des bons de livraison. Ne rien effacer : barrer et parapher."},
    {"type":"signatures","cases":[{"role":"pompiste","libelle":"Pompiste"},{"role":"chef_poste","libelle":"Visa du chef de poste"}]}]'::jsonb,
  m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.code = 'FC' AND m.version = 2
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT c.modele_code, 3, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
  FROM public.documents_circuits c
 WHERE c.modele_code = 'FC' AND c.modele_version = 2 AND c.actif
   AND EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = 'FC' AND m.version = 3)
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- =====================================================================
-- 3. Saisie de la FC en un geste ; rien ne compte avant validation
-- =====================================================================
-- p_entete : {index_pompe_debut, index_pompe_fin}. p_lignes : une ligne par
-- plein {rang, heure (instant), vehicle_id ou engin (immatriculation lue),
-- beneficiaire, compteur, litres, signature (booleen), observations}. Aucun
-- prix. Les lignes sont rangees sur la fiche (fiches_carburant_lignes) sans
-- transaction ni mouvement ; la fiche passe ensuite au controle.
CREATE OR REPLACE FUNCTION public.saisir_fiche_carburant(
  p_fiche_id uuid, p_entete jsonb, p_lignes jsonb, p_observations text DEFAULT NULL, p_motif text DEFAULT NULL,
  p_version integer DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_fiche_id, 'carburant', p_version);
  g jsonb := public.fiche_gabarit('carburant');
  num CONSTANT text := '^\s*\d+([.,]\d+)?\s*$';
  prix CONSTANT text[] := ARRAY['prix', 'prix_litre', 'prix_unitaire', 'unit_price', 'montant', 'total_cost', 'total_amount', 'cout'];
  s public.stockages_carburant; x jsonb; v public.vehicles; l public.fiches_carburant_lignes;
  v_rang integer; v_rangs integer[] := '{}'; v_q timestamptz; v_litres numeric; v_compteur numeric; v_txt text;
  v_engin text; v_benef text; v_driver uuid; v_signe boolean; v_obs text; v_debut numeric; v_fin numeric;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), ''); v_ecarts integer; v_corrigees integer := 0;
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
  IF f.stockage_id IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans cuve source : imprimer la fiche de distribution depuis la cuve', f.numero USING ERRCODE = '22023';
  END IF;
  s := public.stockage_ecrivable(f.stockage_id);
  IF EXISTS (SELECT 1 FROM public.fiches_carburant_lignes y WHERE y.fiche_id = f.id
                AND (y.origine = 'saisir_carburant' OR y.fuel_transaction_id IS NOT NULL)) THEN
    RAISE EXCEPTION 'Fiche % : distributions deja au registre, aucune nouvelle saisie', f.numero USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(coalesce(p_entete, '{}'::jsonb)) <> 'object' THEN
    RAISE EXCEPTION 'En-tete attendu sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(p_lignes) IS DISTINCT FROM 'array' OR jsonb_array_length(p_lignes) = 0 THEN
    RAISE EXCEPTION 'Au moins une distribution a saisir' USING ERRCODE = '22023';
  END IF;
  IF coalesce(p_entete, '{}'::jsonb) ?| prix THEN
    RAISE EXCEPTION 'Aucun prix sur la fiche FC : les prix viennent des documents de livraison' USING ERRCODE = '22023';
  END IF;
  -- Index du compteur de la pompe (en-tete).
  FOREACH v_txt IN ARRAY ARRAY['index_pompe_debut', 'index_pompe_fin'] LOOP
    IF nullif(btrim(coalesce(p_entete ->> v_txt, '')), '') IS NOT NULL AND (p_entete ->> v_txt) !~ num THEN
      RAISE EXCEPTION 'Index de la pompe illisible (%)', v_txt USING ERRCODE = '22023';
    END IF;
  END LOOP;
  v_debut := replace(nullif(btrim(coalesce(p_entete ->> 'index_pompe_debut', '')), ''), ',', '.')::numeric;
  v_fin := replace(nullif(btrim(coalesce(p_entete ->> 'index_pompe_fin', '')), ''), ',', '.')::numeric;
  IF v_debut IS NOT NULL AND v_fin IS NOT NULL AND v_fin < v_debut THEN
    RAISE EXCEPTION 'Index de la pompe incoherents : fin (%) inferieure au debut (%)', v_fin, v_debut USING ERRCODE = '22023';
  END IF;
  IF f.etat = 'a_corriger' AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Fiche % renvoyee a corriger : motif de la correction obligatoire', f.numero USING ERRCODE = '22023';
  END IF;
  -- Retour de la feuille (geste 3) : la saisie vaut retour.
  IF f.etat IN ('preparee', 'imprimee', 'a_remettre', 'remise_agent', 'en_utilisation') THEN
    PERFORM public.suivre_fiche(p_fiche_id, 'retournee', NULL, now());
  END IF;
  PERFORM public.fiche_marquer_saisie(p_fiche_id, 'saisie_fiche_carburant',
    jsonb_build_object('lignes', jsonb_array_length(p_lignes), 'modele', g ->> 'code', 'modele_version', (g ->> 'version')::integer));
  UPDATE public.fiches_terrain SET index_pompe_debut = v_debut, index_pompe_fin = v_fin WHERE id = p_fiche_id
     AND (index_pompe_debut IS DISTINCT FROM v_debut OR index_pompe_fin IS DISTINCT FROM v_fin);

  FOR x IN SELECT e FROM jsonb_array_elements(p_lignes) AS q(e) LOOP
    IF jsonb_typeof(x) <> 'object' THEN
      RAISE EXCEPTION 'Distribution attendue sous forme d''objet' USING ERRCODE = '22023';
    END IF;
    IF x ?| prix THEN
      RAISE EXCEPTION 'Aucun prix sur la fiche FC : les prix viennent des documents de livraison' USING ERRCODE = '22023';
    END IF;
    IF coalesce(x ->> 'rang', '') !~ '^\d+$' OR (x ->> 'rang')::integer <= 0 THEN
      RAISE EXCEPTION 'Numero de ligne entier positif requis' USING ERRCODE = '22023';
    END IF;
    v_rang := (x ->> 'rang')::integer;
    IF v_rang = ANY (v_rangs) THEN
      RAISE EXCEPTION 'Ligne % en double sur la saisie', v_rang USING ERRCODE = '22023';
    END IF;
    v_rangs := v_rangs || v_rang;
    -- Heure du plein.
    BEGIN
      v_q := nullif(btrim(coalesce(x ->> 'heure', '')), '')::timestamptz;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'Ligne % : heure illisible', v_rang USING ERRCODE = '22023';
    END;
    IF v_q IS NULL THEN
      RAISE EXCEPTION 'Ligne % : heure du plein requise', v_rang USING ERRCODE = '22023';
    END IF;
    IF v_q > now() + interval '5 minutes' THEN
      RAISE EXCEPTION 'Ligne % : heure dans le futur', v_rang USING ERRCODE = '22023';
    END IF;
    -- Litres.
    v_txt := nullif(btrim(coalesce(x ->> 'litres', '')), '');
    IF v_txt IS NULL OR v_txt !~ num OR replace(v_txt, ',', '.')::numeric <= 0 THEN
      RAISE EXCEPTION 'Ligne % : quantite en litres positive requise', v_rang USING ERRCODE = '22023';
    END IF;
    v_litres := replace(v_txt, ',', '.')::numeric;
    -- Compteur ou horametre de l'engin (si disponible).
    v_txt := nullif(btrim(coalesce(x ->> 'compteur', '')), '');
    IF v_txt IS NOT NULL AND v_txt !~ num THEN
      RAISE EXCEPTION 'Ligne % : compteur illisible', v_rang USING ERRCODE = '22023';
    END IF;
    v_compteur := replace(v_txt, ',', '.')::numeric;
    -- Engin : identifiant, sinon immatriculation lue sur la feuille ; un
    -- engin inconnu de SIGTB est garde tel quel et signale au controle.
    v := NULL; v_engin := nullif(btrim(coalesce(x ->> 'engin', '')), '');
    IF nullif(x ->> 'vehicle_id', '') IS NOT NULL THEN
      SELECT * INTO v FROM public.vehicles WHERE id = (x ->> 'vehicle_id')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'Ligne % : engin introuvable', v_rang USING ERRCODE = '22023'; END IF;
    ELSIF v_engin IS NOT NULL THEN
      SELECT * INTO v FROM public.vehicles ve
       WHERE public.normaliser_immatriculation(ve.registration) = public.normaliser_immatriculation(v_engin)
       ORDER BY (ve.site_id = f.site_id) DESC NULLS LAST, ve.registration LIMIT 1;
    ELSE
      RAISE EXCEPTION 'Ligne % : engin requis (immatriculation lue sur la feuille)', v_rang USING ERRCODE = '22023';
    END IF;
    IF v.id IS NOT NULL AND NOT public.vehicule_permis(v.id) THEN
      RAISE EXCEPTION 'Ligne % : engin d''un autre site, hors de votre perimetre', v_rang USING ERRCODE = '42501';
    END IF;
    -- Beneficiaire : nom lu ; chauffeur reconnu s'il est unique.
    v_benef := nullif(btrim(coalesce(x ->> 'beneficiaire', '')), '');
    v_driver := NULL;
    IF v_benef IS NOT NULL THEN
      SELECT min(d.id::text)::uuid INTO v_driver FROM public.drivers d WHERE lower(btrim(d.name)) = lower(v_benef)
      HAVING count(*) = 1;
    END IF;
    v_signe := coalesce((nullif(x ->> 'signature', ''))::boolean, false);
    v_obs := nullif(btrim(coalesce(x ->> 'observations', '')), '');

    l := NULL;
    SELECT * INTO l FROM public.fiches_carburant_lignes WHERE fiche_id = p_fiche_id AND rang = v_rang;
    IF l.id IS NOT NULL THEN
      IF (l.vehicle_id, l.engin_saisi, l.distribue_le, l.litres, l.compteur_km, l.horametre, l.destinataire_confirme,
          l.destinataire_nom, l.driver_id, l.observations, l.stockage_id)
         IS DISTINCT FROM
         (v.id, CASE WHEN v.id IS NULL THEN v_engin END, v_q, v_litres,
          CASE WHEN v.vehicle_type IN ('loader', 'excavator') THEN NULL ELSE v_compteur END,
          CASE WHEN v.vehicle_type IN ('loader', 'excavator') THEN v_compteur END, v_signe, v_benef, v_driver, v_obs, s.id) THEN
        IF v_motif IS NULL THEN
          RAISE EXCEPTION 'Ligne % deja saisie : motif de correction obligatoire', v_rang USING ERRCODE = '22023';
        END IF;
        UPDATE public.fiches_carburant_lignes SET vehicle_id = v.id, engin_saisi = CASE WHEN v.id IS NULL THEN v_engin END,
          distribue_le = v_q, litres = v_litres,
          compteur_km = CASE WHEN v.vehicle_type IN ('loader', 'excavator') THEN NULL ELSE v_compteur END,
          horametre = CASE WHEN v.vehicle_type IN ('loader', 'excavator') THEN v_compteur END,
          destinataire_confirme = v_signe, destinataire_nom = v_benef, driver_id = v_driver, observations = v_obs,
          stockage_id = s.id, agent_distributeur = f.agent, gabarit_version = (g ->> 'version')::integer,
          modifie_par = auth.uid(), modifie_le = now()
         WHERE id = l.id;
        PERFORM public.fiche_journaliser(p_fiche_id, 'correction', NULL, v_motif,
          jsonb_build_object('rang', v_rang, 'avant', to_jsonb(l) - ARRAY['id', 'fiche_id']));
        v_corrigees := v_corrigees + 1;
      END IF;
    ELSE
      INSERT INTO public.fiches_carburant_lignes (fiche_id, rang, vehicle_id, engin_saisi, driver_id, stockage_id, distribue_le,
        litres, agent_distributeur, compteur_km, horametre, destinataire_confirme, destinataire_nom, observations, origine,
        gabarit_version, saisi_par)
      VALUES (p_fiche_id, v_rang, v.id, CASE WHEN v.id IS NULL THEN v_engin END, v_driver, s.id, v_q, v_litres, f.agent,
        CASE WHEN v.vehicle_type IN ('loader', 'excavator') THEN NULL ELSE v_compteur END,
        CASE WHEN v.vehicle_type IN ('loader', 'excavator') THEN v_compteur END,
        v_signe, v_benef, v_obs, 'cycle', (g ->> 'version')::integer, auth.uid());
    END IF;
  END LOOP;
  -- Une ligne deja saisie ne disparait pas : elle se corrige (aucune suppression).
  IF EXISTS (SELECT 1 FROM public.fiches_carburant_lignes y WHERE y.fiche_id = p_fiche_id AND y.rang <> ALL (v_rangs)) THEN
    RAISE EXCEPTION 'Une ligne deja saisie manque a la saisie : la corriger, elle ne se supprime pas' USING ERRCODE = '22023';
  END IF;
  PERFORM public.terminer_saisie_fiche(p_fiche_id, p_observations);
  PERFORM public.soumettre_fiche_controle(p_fiche_id, NULL);
  v_ecarts := public.controler_fiche(p_fiche_id);
  RETURN jsonb_build_object('fiche_id', p_fiche_id, 'numero', f.numero, 'etat_visible', 'saisie', 'ecarts', v_ecarts,
    'lignes', cardinality(v_rangs), 'corrigees', v_corrigees);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_fiche_carburant(uuid, jsonb, jsonb, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_fiche_carburant(uuid, jsonb, jsonb, text, text, integer) TO authenticated;

-- =====================================================================
-- 4. Controle d'une FC au gabarit unique : ecarts listes, rien de corrige
-- =====================================================================
-- Ecrit dans pg_temp.ecarts_fiche (cree par controler_fiche).
CREATE OR REPLACE FUNCTION public.fiche_carburant_ecarts_socle(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l record; v_total numeric; v_prec numeric; v_cap numeric; v_objet text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT sum(x.litres) INTO v_total FROM public.fiches_carburant_lignes x WHERE x.fiche_id = f.id AND x.gabarit_version IS NOT NULL;
  -- Litres totaux contre ecart d'index de la pompe.
  IF f.index_pompe_debut IS NULL OR f.index_pompe_fin IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('index_pompe_absent', 'alerte',
      'Index de la pompe en debut ou en fin de poste non releve : total non verifiable', 'fiche ' || f.numero, NULL, v_total::text);
  ELSIF abs((f.index_pompe_fin - f.index_pompe_debut) - v_total) > 0.5 THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('index_pompe_ecart', 'alerte',
      'Total des litres distribues different de l''ecart d''index de la pompe', 'fiche ' || f.numero,
      (f.index_pompe_fin - f.index_pompe_debut)::text, v_total::text);
  END IF;
  FOR l IN SELECT x.*, v.registration, v.site_id AS site_engin, v.status::text AS statut_engin, v.statut_admin, v.vehicle_type
             FROM public.fiches_carburant_lignes x LEFT JOIN public.vehicles v ON v.id = x.vehicle_id
            WHERE x.fiche_id = f.id AND x.gabarit_version IS NOT NULL ORDER BY x.rang LOOP
    IF l.vehicle_id IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_inconnu', 'alerte',
        'Engin inconnu de SIGTB : aucune distribution possible avant correction', 'ligne ' || l.rang, NULL, l.engin_saisi);
      CONTINUE;
    END IF;
    v_objet := 'ligne ' || l.rang || ' (' || l.registration || ')';
    -- Engin immobilise ou indisponible a l'heure du plein.
    IF EXISTS (SELECT 1 FROM public.immobilisations im WHERE im.vehicle_id = l.vehicle_id AND im.statut <> 'annulee'
                  AND im.debut <= l.distribue_le AND (im.fin IS NULL OR im.fin > l.distribue_le)) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_immobilise', 'alerte', 'Engin immobilise a l''heure du plein',
        v_objet, NULL, l.distribue_le::text);
    ELSIF l.statut_engin IN ('immobilized', 'sold') OR l.statut_admin = 'reforme' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_indisponible', 'alerte', 'Engin immobilise, reforme ou sorti de la flotte',
        v_objet, 'active', coalesce(l.statut_admin, l.statut_engin));
    END IF;
    IF l.site_engin IS NOT NULL AND l.site_engin <> f.site_id THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_hors_site', 'info', 'Engin rattache a un autre site', v_objet,
        f.site_id::text, l.site_engin::text);
    END IF;
    -- Compteur ou horametre en recul par rapport au dernier releve connu.
    v_prec := NULL;
    IF l.compteur_km IS NOT NULL THEN
      SELECT max(x.val) INTO v_prec FROM (
        SELECT y.compteur_km AS val FROM public.fiches_carburant_lignes y JOIN public.fiches_terrain fy ON fy.id = y.fiche_id
         WHERE y.vehicle_id = l.vehicle_id AND y.id <> l.id AND fy.etat <> 'annulee' AND y.distribue_le < l.distribue_le
        UNION ALL
        SELECT ft.odometer_reading FROM public.fuel_transactions ft
         WHERE ft.vehicle_id = l.vehicle_id AND ft.transaction_date < (l.distribue_le AT TIME ZONE 'UTC')::date
           AND NOT EXISTS (SELECT 1 FROM public.fiches_carburant_lignes z WHERE z.fuel_transaction_id = ft.id)
        UNION ALL
        SELECT r.valeur_km FROM public.v_releves_compteur r WHERE r.vehicle_id = l.vehicle_id AND r.releve_le < l.distribue_le) x;
      IF v_prec IS NOT NULL AND l.compteur_km < v_prec THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('compteur_recul', 'alerte', 'Compteur de l''engin inferieur au dernier releve connu',
          v_objet, v_prec::text, l.compteur_km::text);
      END IF;
    ELSIF l.horametre IS NOT NULL THEN
      SELECT max(x.val) INTO v_prec FROM (
        SELECT y.horametre AS val FROM public.fiches_carburant_lignes y JOIN public.fiches_terrain fy ON fy.id = y.fiche_id
         WHERE y.vehicle_id = l.vehicle_id AND y.id <> l.id AND fy.etat <> 'annulee' AND y.distribue_le < l.distribue_le
        UNION ALL
        SELECT pe.index_fin FROM public.pointages_engins pe JOIN public.fiches_terrain fp ON fp.id = pe.fiche_id
         WHERE pe.vehicle_id = l.vehicle_id AND fp.etat <> 'annulee' AND fp.date_fiche < (l.distribue_le AT TIME ZONE 'UTC')::date) x;
      IF v_prec IS NOT NULL AND l.horametre < v_prec THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_recul', 'alerte', 'Horametre de l''engin inferieur au dernier releve connu',
          v_objet, v_prec::text, l.horametre::text);
      END IF;
    END IF;
    -- Litres au-dela de la capacite du reservoir, quand elle est connue
    -- (seule source en base : les capteurs de niveau, iot_fuel_readings).
    v_cap := NULL;
    SELECT r.tank_capacity_liters INTO v_cap FROM public.iot_fuel_readings r
     WHERE r.vehicle_id = l.vehicle_id AND r.tank_capacity_liters > 0 ORDER BY r.reading_timestamp DESC LIMIT 1;
    IF v_cap IS NOT NULL AND l.litres > v_cap THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('litres_superieurs_reservoir', 'alerte', 'Litres servis superieurs a la capacite du reservoir',
        v_objet, v_cap::text, l.litres::text);
    END IF;
    IF NOT l.destinataire_confirme THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('beneficiaire_non_signe', 'alerte', 'Ligne non signee par le beneficiaire',
        v_objet, NULL, l.destinataire_nom);
    END IF;
    IF abs((l.distribue_le AT TIME ZONE 'UTC')::date - f.date_fiche) > 1 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('date_distribution', 'alerte', 'Plein date d''un autre jour que la fiche',
        v_objet, f.date_fiche::text, l.distribue_le::text);
    END IF;
  END LOOP;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_carburant_ecarts_socle(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 5. Fonctions reprises de leur derniere definition (20261130100000)
-- =====================================================================
-- controler_fiche : lignes FC au gabarit unique confrontees par
-- fiche_carburant_ecarts_socle (D-140) ; le reste est inchange.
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
    -- D-140 : lignes FC au gabarit unique (v3) : index de la pompe, engin,
    -- compteur, reservoir et signature confrontes par fiche_carburant_ecarts_socle ;
    -- les lignes anterieures gardent les controles d'origine.
    IF EXISTS (SELECT 1 FROM public.fiches_carburant_lignes x WHERE x.fiche_id = f.id AND x.gabarit_version IS NOT NULL) THEN
      PERFORM public.fiche_carburant_ecarts_socle(f.id);
    END IF;
    FOR l IN SELECT x.*, v.site_id AS site_engin FROM public.fiches_carburant_lignes x
               JOIN public.vehicles v ON v.id = x.vehicle_id
              WHERE x.fiche_id = f.id AND x.gabarit_version IS NULL ORDER BY x.rang LOOP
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



-- valider_fiche : application FC au gabarit unique (D-140) : engin connu
-- requis, sortie unique par ligne, decision du registre si la cuve est ouverte.
CREATE OR REPLACE FUNCTION public.valider_fiche(p_id uuid, p_motif text DEFAULT NULL, p_version integer DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_id, NULL, NULL);
  v_module text := public.fiche_module(f.type); l public.fiches_carburant_lignes; s public.stockages_carburant;
  v_tx uuid; v_mvt uuid; v_ref text; n integer := 0; v_appliquees integer := 0; v_decides integer := 0;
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
      -- D-140 : un engin inconnu de SIGTB ne recoit aucune distribution.
      IF l.vehicle_id IS NULL THEN
        RAISE EXCEPTION 'Ligne % : engin « % » inconnu de SIGTB : renvoyer la fiche % a corriger', l.rang, l.engin_saisi, f.numero
          USING ERRCODE = '22023';
      END IF;
      s := public.stockage_ecrivable(l.stockage_id);
      v_ref := f.numero || '-' || lpad(l.rang::text, 2, '0');
      -- Jamais deux sorties de stock pour une meme ligne (transaction ou mouvement deja ecrit).
      IF EXISTS (SELECT 1 FROM public.fuel_transactions WHERE reference = v_ref)
         OR EXISTS (SELECT 1 FROM public.mouvements_carburant WHERE reference_piece = v_ref) THEN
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
      -- D-140 : ligne FC au gabarit unique : la validation par une autre
      -- personne que le saisisseur vaut decision du registre quand la cuve est
      -- ouverte (decider_mouvement_carburant, separation controlee) ; sinon la
      -- sortie reste a valider au registre.
      IF l.gabarit_version IS NOT NULL AND public.solde_stockage_carburant(s.id) IS NOT NULL THEN
        PERFORM public.decider_mouvement_carburant(v_mvt, true, 'Fiche ' || f.numero || ' validee');
        v_decides := v_decides + 1;
      END IF;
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
    jsonb_build_object('controle_no', f.controle_no, 'ecarts', f.nb_ecarts, 'sorties_stock', n, 'sorties_validees_registre', v_decides, 'lignes_appliquees', v_appliquees));
  RETURN 'validee';
END;
$$;



-- fiche_feuille : lignes FC, cuve, index de la pompe et engins du site (D-140).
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
      'peut_ecrire', public.has_module_write(v_module),
      -- D-140 : cuve source et index de la pompe (FC).
      'stockage_id', f.stockage_id,
      'cuve', (SELECT st.code || ' · ' || st.libelle FROM public.stockages_carburant st WHERE st.id = f.stockage_id),
      'index_pompe_debut', f.index_pompe_debut, 'index_pompe_fin', f.index_pompe_fin),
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
        FROM public.fiches_rotations_lignes l WHERE l.fiche_id = f.id), '[]'::jsonb)
      -- D-140 : lignes FC aux cles du gabarit (heure dans etapes, comme la FR).
      WHEN f.type = 'carburant' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'rang', l.rang, 'vehicle_id', l.vehicle_id,
               'etapes', CASE WHEN l.distribue_le IS NULL THEN '[]'::jsonb
                              ELSE jsonb_build_array(jsonb_build_object('cle', 'heure', 'quand', l.distribue_le)) END,
               'engin', coalesce(v.registration, l.engin_saisi),
               'beneficiaire', coalesce(l.destinataire_nom, d.name),
               'compteur', coalesce(l.compteur_km, l.horametre), 'litres', l.litres,
               'signature', CASE WHEN l.destinataire_confirme THEN 'oui' ELSE '' END,
               'observations', l.observations, 'socle', l.gabarit_version IS NOT NULL,
               'comptabilisee', l.fuel_transaction_id IS NOT NULL)
             ORDER BY l.rang)
        FROM public.fiches_carburant_lignes l
        LEFT JOIN public.vehicles v ON v.id = l.vehicle_id
        LEFT JOIN public.drivers d ON d.id = l.driver_id
       WHERE l.fiche_id = f.id), '[]'::jsonb) ELSE '[]'::jsonb END,
    -- D-140 : engins du site de la fiche (aide a la saisie de l'immatriculation).
    'engins', CASE WHEN f.type = 'carburant' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', v.id, 'registration', v.registration) ORDER BY v.registration)
        FROM public.vehicles v
       WHERE (v.site_id = f.site_id OR v.site_id IS NULL) AND v.status::text <> 'sold'), '[]'::jsonb) ELSE '[]'::jsonb END,
    'ecarts', coalesce((SELECT jsonb_agg(jsonb_build_object('code', e.code, 'gravite', e.gravite, 'libelle', e.libelle,
                 'objet', e.objet, 'attendu', e.attendu, 'constate', e.constate) ORDER BY e.gravite, e.code)
        FROM public.fiches_ecarts e WHERE e.fiche_id = f.id AND e.controle_no = f.controle_no), '[]'::jsonb));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_feuille(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_feuille(uuid) TO authenticated;

