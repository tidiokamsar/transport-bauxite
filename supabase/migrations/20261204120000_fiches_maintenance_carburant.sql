/*
  # Lot C des fiches (D-173) : FIMM, FM, FCL, FJC, FTC au moteur generique

  Sur le moteur generique D-170 (20261204090000), sans redefinir les
  fonctions du cycle (controler_fiche, valider_fiche, fiche_feuille,
  saisir_fiche_generique, saisir_ligne_fiche restent celles de D-170).
  Migration additive et idempotente.

  1. Gabarits : une nouvelle version par code (version la plus haute + 1,
     marquee « (D-173) » dans l'objectif ; circuit recopie de la version
     precedente ; l'ancienne version reste telle quelle). FIMM, FM, FCL et
     FJC : section « formulaire » (un seul objet) ; FTC : grille. Aucun prix
     sur une fiche terrain, aucune valeur par defaut.
  2. Fonctions de ligne (appelees a la validation seulement) :
     - FIMM : declarer_immobilisation (D-022, D-025) ; cause et imputation
       lues sur la feuille, sans defaut ;
     - FM : demander_intervention_loueur (D-049), immobilisation portee par
       la fiche (imprimee depuis l'immobilisation) ; heure et canal lus,
       sans defaut (l'ancienne correspondance mettait « maintenant » et
       « telephone ») ;
     - FCL : receptionner_livraison_cbg (D-041) sur la livraison CBG deja
       enregistree avec le prix du bon (enregistrer_livraison_cbg exige un
       prix positif ; l'agent terrain ne le note pas) : livraison absente =
       validation refusee avec un message explicite, jamais de prix invente ;
     - FJC : saisir_inventaire_carburant (D-041) ;
     - FTC : transferer_carburant (D-041) ; stock de la cuve source controle
       au serveur (solde valide moins sorties en attente) ; un transfert
       n'est jamais une consommation.
     Les pieces du registre carburant (reception, inventaire, transfert)
     naissent « a valider » et se decident au registre par une autre
     personne que leur auteur (le valideur de la fiche), regle D-041
     inchangee.
  3. Fonctions de controle par type (ecarts signales, jamais corriges).
  4. Registre fiches_types_generiques : FIMM, FM, FCL mis a jour ; FJC et
     FTC inscrits.
  5. Impression depuis le module : imprimer_fiche_intervention_loueur
     (depuis une immobilisation ouverte, une seule FM active par
     immobilisation, reimpression = copie) et imprimer_fiche_cuve (FCL,
     FJC, FTC rattachees a la cuve ; FCL : une feuille par livraison).
     FIMM s'imprime par imprimer_fiche (engin obligatoire a l'ecran).
  6. Catalogue : les cinq codes passent « operationnel ».
*/

-- =====================================================================
-- 0. Une seule FM active par immobilisation
-- =====================================================================
CREATE UNIQUE INDEX IF NOT EXISTS fiches_terrain_fm_active
  ON public.fiches_terrain (immobilisation_id)
  WHERE type = 'intervention_loueur' AND immobilisation_id IS NOT NULL AND etat NOT IN ('annulee', 'validee', 'archivee');

-- =====================================================================
-- 1. Gabarits (nouvelle version de chaque code, circuit recopie)
-- =====================================================================
WITH nouveaux(code, nom, orientation, objectif, sections) AS (VALUES
 ('FIMM', 'Immobilisation', 'portrait',
  'Declarer l''arret d''un engin : debut, cause, imputation, constat ; l''immobilisation n''est ouverte qu''a la validation dans SIGTB par une autre personne (D-173).',
  '[{"type":"entete","champs":["fiche","date","site","engin","agent"]},
    {"type":"formulaire","titre":"Arrêt de l''engin","champs":[
      {"cle":"debut","libelle":"Date et heure du début de l''arrêt","type":"date_heure","obligatoire":true},
      {"cle":"cause","libelle":"Cause","type":"choix","obligatoire":true,"options":[
        {"valeur":"panne","libelle":"Panne"},{"valeur":"maintenance_planifiee","libelle":"Maintenance planifiée"},
        {"valeur":"pneumatique","libelle":"Pneumatique"},{"valeur":"accident","libelle":"Accident"},
        {"valeur":"attente_piece","libelle":"Attente de pièce"},{"valeur":"autre","libelle":"Autre"}]},
      {"cle":"imputation","libelle":"Imputation","type":"choix","obligatoire":true,"options":[
        {"valeur":"loueur","libelle":"Neemba (loueur)"},{"valeur":"exploitant","libelle":"KOGON (exploitant)"},
        {"valeur":"a_determiner","libelle":"À déterminer"}]},
      {"cle":"description","libelle":"Constat : panne, symptôme ou motif de l''arrêt","type":"texte_long","obligatoire":true},
      {"cle":"lieu","libelle":"Lieu de l''arrêt","type":"texte"},
      {"cle":"compteur","libelle":"Compteur (km) ou horamètre (h) à l''arrêt","type":"compteur"},
      {"cle":"reference_loueur","libelle":"Référence Neemba (si connue)","type":"texte"},
      {"cle":"signale_par","libelle":"Signalé par (conducteur ou opérateur)","type":"texte"}]},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Une feuille par arrêt d''engin. Heure réelle du début de l''arrêt. Cocher une seule cause et une seule imputation ; « À déterminer » si elle n''est pas connue. L''engin n''est déclaré immobilisé qu''à la validation dans SIGTB. Ne rien effacer : barrer et parapher."},
    {"type":"signatures","cases":[{"role":"conducteur","libelle":"Conducteur ou opérateur"},{"role":"chef_maintenance","libelle":"Visa du chef de maintenance"}]}]'),
 ('FM', 'Demande d''intervention à Neemba', 'portrait',
  'Tracer la demande d''intervention adressee a Neemba pour un engin immobilise ; la demande n''est enregistree qu''a la validation dans SIGTB par une autre personne (D-173).',
  '[{"type":"entete","champs":["fiche","date","site","engin","immobilisation","intervention"]},
    {"type":"formulaire","titre":"Demande d''intervention","champs":[
      {"cle":"quand","libelle":"Date et heure de la demande","type":"date_heure","obligatoire":true},
      {"cle":"canal","libelle":"Canal","type":"choix","obligatoire":true,"options":[
        {"valeur":"telephone","libelle":"Téléphone"},{"valeur":"courriel","libelle":"Courriel"},{"valeur":"courrier","libelle":"Courrier"},
        {"valeur":"portail","libelle":"Portail Neemba"},{"valeur":"sur_place","libelle":"Sur place"}]},
      {"cle":"interlocuteur","libelle":"Interlocuteur Neemba joint","type":"texte"},
      {"cle":"description","libelle":"Panne constatée et intervention demandée","type":"texte_long","obligatoire":true},
      {"cle":"reference","libelle":"Référence Neemba de la demande (n° d''appel ou de ticket)","type":"texte"},
      {"cle":"delai_contractuel_heures","libelle":"Délai contractuel de prise en charge (h), s''il est fixé au contrat","type":"compteur"}]},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Imprimée depuis l''immobilisation ouverte. Noter l''heure réelle de la demande et le canal utilisé. Le délai contractuel se recopie du contrat Neemba ; s''il n''est pas connu, laisser vide (le retard ne sera pas évalué). La demande n''est enregistrée qu''à la validation dans SIGTB."},
    {"type":"signatures","cases":[{"role":"demandeur","libelle":"Demandeur (chef de maintenance)"},{"role":"neemba","libelle":"Accusé Neemba (si sur place)"}]}]'),
 ('FCL', 'Livraison CBG et réception en cuve', 'portrait',
  'Constater la reception en cuve d''une livraison de carburant CBG : bon, litres annonces, jauges, litres mesures et acceptes ; aucun prix sur la fiche (prix du bon CBG saisi sur la livraison) ; reception enregistree a la validation (D-173).',
  '[{"type":"entete","champs":["fiche","date","site","cuve_reception","agent"]},
    {"type":"formulaire","titre":"Réception de la livraison CBG","champs":[
      {"cle":"bon_livraison","libelle":"N° du bon de livraison CBG","type":"texte","obligatoire":true},
      {"cle":"citerne","libelle":"Camion-citerne CBG (immatriculation)","type":"texte"},
      {"cle":"livreur","libelle":"Chauffeur CBG (nom)","type":"texte"},
      {"cle":"reception_le","libelle":"Date et heure de la réception","type":"date_heure","obligatoire":true},
      {"cle":"scelles","libelle":"Scellés intacts à l''arrivée","type":"case","observation":"scelles_observation"},
      {"cle":"litres_annonces","libelle":"Litres annoncés sur le bon","type":"compteur","obligatoire":true},
      {"cle":"jauge_avant","libelle":"Jauge de la cuve avant dépotage (L)","type":"compteur"},
      {"cle":"jauge_apres","libelle":"Jauge de la cuve après dépotage (L)","type":"compteur"},
      {"cle":"temperature","libelle":"Température (°C), si notée","type":"compteur"},
      {"cle":"methode","libelle":"Mesure des litres reçus","type":"choix","obligatoire":true,"options":[
        {"valeur":"jauge","libelle":"Jauge"},{"valeur":"pige","libelle":"Pige"},{"valeur":"compteur","libelle":"Compteur"},{"valeur":"autre","libelle":"Autre"}]},
      {"cle":"litres_mesures","libelle":"Litres mesurés reçus en cuve","type":"compteur","obligatoire":true},
      {"cle":"litres_acceptes","libelle":"Litres acceptés","type":"compteur","obligatoire":true},
      {"cle":"motif_ecart","libelle":"Motif de l''écart (si litres mesurés ou acceptés différents du bon)","type":"texte_long"}]},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Une feuille par livraison. Aucun prix sur la fiche : le prix vient du bon CBG, saisi dans « Livraisons et factures CBG ». Jauger avant et après le dépotage. Litres acceptés au plus égaux aux litres mesurés ; tout écart avec le bon se motive. La réception n''entre au registre qu''à la validation dans SIGTB."},
    {"type":"signatures","cases":[{"role":"livreur","libelle":"Chauffeur CBG"},{"role":"receptionnaire","libelle":"Réceptionnaire KOGON"},{"role":"logisticien","libelle":"Visa du logisticien"}]}]'),
 ('FJC', 'Inventaire de cuve', 'portrait',
  'Mesurer le volume reel d''une cuve (methode, hauteur, volume) ; l''inventaire n''entre au registre qu''a la validation et l''ecart ne s''ajuste qu''a la decision du registre (D-041, D-173).',
  '[{"type":"entete","champs":["fiche","date","site","poste","cuve_jaugee","agent"]},
    {"type":"formulaire","titre":"Jaugeage de la cuve","champs":[
      {"cle":"mesure_le","libelle":"Date et heure de la mesure","type":"date_heure","obligatoire":true},
      {"cle":"methode","libelle":"Méthode","type":"choix","obligatoire":true,"options":[
        {"valeur":"jauge","libelle":"Jauge"},{"valeur":"pige","libelle":"Pige"},{"valeur":"compteur","libelle":"Compteur"},{"valeur":"autre","libelle":"Autre"}]},
      {"cle":"hauteur","libelle":"Hauteur lue (cm)","type":"compteur"},
      {"cle":"volume","libelle":"Volume mesuré (L)","type":"compteur","obligatoire":true},
      {"cle":"temperature","libelle":"Température (°C), si notée","type":"compteur"},
      {"cle":"index_pompe","libelle":"Index de la pompe au moment de la mesure","type":"compteur"},
      {"cle":"distribution_arretee","libelle":"Distribution arrêtée pendant la mesure","type":"case"}]},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Une feuille par cuve et par mesure. Arrêter la distribution pendant la mesure. Noter la hauteur lue et le volume correspondant (barème de la cuve). Aucune correction de stock sur le terrain : l''écart est constaté puis décidé au registre."},
    {"type":"signatures","cases":[{"role":"agent","libelle":"Agent qui mesure"},{"role":"temoin","libelle":"Témoin"},{"role":"logisticien","libelle":"Visa du logisticien"}]}]'),
 ('FTC', 'Transfert entre cuves', 'paysage',
  'Consigner chaque transfert de carburant depuis la cuve source : cuve destination, index de la pompe, litres ; un transfert n''est jamais une consommation ; entre au registre a la validation (D-173).',
  '[{"type":"entete","champs":["fiche","date","site","poste","cuve","agent"]},
    {"type":"grille","cle":"transferts","titre":"Transferts","colonnes":[
      {"cle":"rang","libelle":"N°","type":"rang"},
      {"cle":"heure","libelle":"Heure","type":"heure","obligatoire":true},
      {"cle":"destination","libelle":"Cuve destination (code)","type":"texte","obligatoire":true},
      {"cle":"index_debut","libelle":"Index pompe début","type":"compteur"},
      {"cle":"index_fin","libelle":"Index pompe fin","type":"compteur"},
      {"cle":"litres","libelle":"Litres transférés","type":"litres","obligatoire":true},
      {"cle":"signature","libelle":"Visa du receveur","type":"signature"},
      {"cle":"observation","libelle":"Observation","type":"texte"}],"lignes_libres":6},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Une ligne par transfert depuis la cuve source. Écrire le code de la cuve destination. Relever l''index de la pompe avant et après. Le transfert n''est pas une consommation. Il n''entre au registre qu''à la validation dans SIGTB."},
    {"type":"signatures","cases":[{"role":"agent","libelle":"Agent"},{"role":"logisticien","libelle":"Visa du logisticien"}]}]')
),
derniere AS (
  SELECT DISTINCT ON (m.code) m.* FROM public.documents_modeles m
    JOIN nouveaux n ON n.code = m.code
   ORDER BY m.code, m.version DESC
)
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT d.code, d.version + 1, n.nom, d.famille, d.module, n.orientation, n.objectif, n.sections::jsonb,
       d.cachet_physique_requis, d.type_fiche, d.objet_type, d.jeu_donnees, d.periodique, d.etats_source
  FROM nouveaux n JOIN derniere d ON d.code = n.code
 WHERE NOT EXISTS (SELECT 1 FROM public.documents_modeles x WHERE x.code = n.code AND x.objectif LIKE '%(D-173)%')
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT c.modele_code, m.version, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
  FROM public.documents_modeles m
  JOIN public.documents_circuits c ON c.modele_code = m.code AND c.modele_version = m.version - 1 AND c.actif
 WHERE m.code IN ('FIMM', 'FM', 'FCL', 'FJC', 'FTC') AND m.objectif LIKE '%(D-173)%'
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- =====================================================================
-- 2. Aides de controle : lecture sans erreur (un ecart, jamais un echec)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_mc_num(p_ligne jsonb, p_cle text)
RETURNS numeric LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
BEGIN
  RETURN public.fiche_val_num(p_ligne, p_cle);
EXCEPTION WHEN others THEN
  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_mc_instant(p_date date, p_ligne jsonb, p_cle text)
RETURNS timestamptz LANGUAGE plpgsql STABLE SET search_path = '' AS $$
BEGIN
  RETURN public.fiche_val_instant(p_date, p_ligne, p_cle);
EXCEPTION WHEN others THEN
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_mc_num(jsonb, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.fiche_mc_instant(date, jsonb, text) FROM PUBLIC, anon, authenticated;

-- Valeur presente sur la ligne mais illisible : ecart d'alerte.
CREATE OR REPLACE FUNCTION public.fiche_mc_illisible(p_ligne jsonb, p_cles text[], p_objet text)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE k text;
BEGIN
  FOREACH k IN ARRAY p_cles LOOP
    IF public.fiche_val_texte(p_ligne, k) IS NOT NULL
       AND public.fiche_mc_num(p_ligne, k) IS NULL AND public.fiche_mc_instant(current_date, p_ligne, k) IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('valeur_illisible', 'alerte', 'Valeur illisible : ' || k, p_objet, NULL, p_ligne ->> k);
    END IF;
  END LOOP;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_mc_illisible(jsonb, text[], text) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 3. FIMM : immobilisation (declarer_immobilisation, D-022, D-025)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ligne_immobilisation(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_engin uuid := public.fiche_val_engin(p_fiche, l);
  v_debut timestamptz := coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'debut'),
                                  public.fiche_val_instant(p_fiche.date_fiche, l, 'heure'));
  v_cause text := public.fiche_val_texte(l, 'cause');
  v_imputation text := public.fiche_val_texte(l, 'imputation');
  v_constat text := public.fiche_val_texte(l, 'description');
  v_details text;
BEGIN
  IF v_engin IS NULL THEN
    RAISE EXCEPTION 'Engin non indique : imprimer la fiche pour l''engin arrete' USING ERRCODE = '22023';
  END IF;
  IF v_debut IS NULL THEN
    RAISE EXCEPTION 'Debut de l''arret non lu sur la feuille' USING ERRCODE = '22023';
  END IF;
  IF v_cause IS NULL OR v_cause NOT IN ('panne', 'maintenance_planifiee', 'pneumatique', 'accident', 'attente_piece', 'autre') THEN
    RAISE EXCEPTION 'Cause de l''arret requise (une seule case cochee)' USING ERRCODE = '22023';
  END IF;
  IF v_imputation IS NULL OR v_imputation NOT IN ('loueur', 'exploitant', 'a_determiner') THEN
    RAISE EXCEPTION 'Imputation requise, sans valeur par defaut : loueur, exploitant ou a determiner' USING ERRCODE = '22023';
  END IF;
  IF v_constat IS NULL THEN
    RAISE EXCEPTION 'Constat de l''arret requis' USING ERRCODE = '22023';
  END IF;
  v_details := concat_ws(' ; ', 'lieu : ' || public.fiche_val_texte(l, 'lieu'),
    'compteur : ' || public.fiche_val_texte(l, 'compteur'), 'signale par : ' || public.fiche_val_texte(l, 'signale_par'));
  RETURN public.declarer_immobilisation(v_engin, v_debut, v_cause, v_imputation,
    v_constat || CASE WHEN v_details <> '' THEN ' (' || v_details || ')' ELSE '' END || ' (fiche ' || p_fiche.numero || ')',
    public.fiche_val_texte(l, 'reference_loueur'));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_immobilisation(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_lignes_generiques; v_engin uuid; v_debut timestamptz; i public.immobilisations;
  v_objet text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'immobilisation ' || l.rang;
    BEGIN
      v_engin := public.fiche_val_engin(f, l.donnees);
    EXCEPTION WHEN others THEN
      v_engin := NULL;
    END;
    IF v_engin IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_absent', 'alerte', 'Engin non reconnu : la validation sera refusee', v_objet, NULL,
        coalesce(l.donnees ->> 'engin', l.donnees ->> 'vehicle_id'));
    END IF;
    v_debut := coalesce(public.fiche_mc_instant(f.date_fiche, l.donnees, 'debut'), public.fiche_mc_instant(f.date_fiche, l.donnees, 'heure'));
    PERFORM public.fiche_mc_illisible(l.donnees, ARRAY['debut'], v_objet);
    IF v_debut IS NOT NULL AND v_debut > now() + interval '5 minutes' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('debut_futur', 'alerte', 'Debut de l''arret dans le futur : la validation sera refusee',
        v_objet, NULL, v_debut::text);
    END IF;
    IF v_debut IS NOT NULL AND ((v_debut AT TIME ZONE 'UTC')::date > f.date_fiche OR (v_debut AT TIME ZONE 'UTC')::date < f.date_fiche - 1) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('debut_hors_date', 'info', 'Debut de l''arret eloigne de la date de la fiche',
        v_objet, f.date_fiche::text, v_debut::text);
    END IF;
    IF v_engin IS NOT NULL THEN
      SELECT * INTO i FROM public.immobilisations WHERE vehicle_id = v_engin AND statut = 'ouverte' LIMIT 1;
      IF i.id IS NOT NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_deja_ouverte', 'alerte',
          'L''engin a deja une immobilisation ouverte : la validation sera refusee', v_objet, i.debut::text, v_debut::text);
      ELSIF v_debut IS NOT NULL AND EXISTS (SELECT 1 FROM public.immobilisations x
              WHERE x.vehicle_id = v_engin AND x.statut <> 'annulee' AND tstzrange(x.debut, x.fin) && tstzrange(v_debut, NULL)) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_chevauchement', 'alerte',
          'Periode en chevauchement avec une immobilisation deja connue de l''engin : la validation sera refusee', v_objet, NULL, v_debut::text);
      END IF;
    END IF;
    IF public.fiche_val_texte(l.donnees, 'imputation') = 'a_determiner' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('imputation_a_trancher', 'info',
        'Imputation a determiner : a trancher avant le rapprochement des heures avec Neemba', v_objet, NULL, NULL);
    END IF;
  END LOOP;
END;
$$;

-- =====================================================================
-- 4. FM : demande d'intervention a Neemba (demander_intervention_loueur, D-049)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ligne_intervention_loueur(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_immo uuid := coalesce(p_fiche.immobilisation_id, nullif(l ->> 'immobilisation_id', '')::uuid);
  v_quand timestamptz := public.fiche_val_instant(p_fiche.date_fiche, l, 'quand');
  v_canal text := public.fiche_val_texte(l, 'canal');
  v_description text := public.fiche_val_texte(l, 'description');
BEGIN
  IF v_immo IS NULL THEN
    RAISE EXCEPTION 'Demande sans immobilisation : imprimer la FM depuis l''immobilisation ouverte' USING ERRCODE = '22023';
  END IF;
  IF v_quand IS NULL THEN
    RAISE EXCEPTION 'Heure de la demande non lue sur la feuille' USING ERRCODE = '22023';
  END IF;
  IF v_canal IS NULL OR v_canal NOT IN ('telephone', 'courriel', 'courrier', 'portail', 'sur_place') THEN
    RAISE EXCEPTION 'Canal de la demande requis (une seule case cochee)' USING ERRCODE = '22023';
  END IF;
  IF v_description IS NULL THEN
    RAISE EXCEPTION 'Intervention demandee non decrite' USING ERRCODE = '22023';
  END IF;
  RETURN public.demander_intervention_loueur(v_immo, v_quand, v_canal,
    v_description || coalesce(' (interlocuteur Neemba : ' || public.fiche_val_texte(l, 'interlocuteur') || ')', '')
      || ' (fiche ' || p_fiche.numero || ')',
    public.fiche_val_texte(l, 'reference'), public.fiche_val_num(l, 'delai_contractuel_heures'));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_intervention_loueur(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_lignes_generiques; v_immo uuid; i public.immobilisations;
  v_quand timestamptz; v_active text; v_objet text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'demande ' || l.rang;
    BEGIN
      v_immo := coalesce(f.immobilisation_id, nullif(l.donnees ->> 'immobilisation_id', '')::uuid);
    EXCEPTION WHEN others THEN
      v_immo := NULL;
    END;
    v_quand := public.fiche_mc_instant(f.date_fiche, l.donnees, 'quand');
    PERFORM public.fiche_mc_illisible(l.donnees, ARRAY['quand', 'delai_contractuel_heures'], v_objet);
    IF v_immo IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_immobilisation', 'alerte',
        'Fiche sans immobilisation : la validation sera refusee (imprimer la FM depuis l''immobilisation)', v_objet, NULL, NULL);
      CONTINUE;
    END IF;
    SELECT * INTO i FROM public.immobilisations WHERE id = v_immo;
    IF i.id IS NULL OR i.statut <> 'ouverte' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_fermee', 'alerte',
        'Immobilisation non ouverte : la validation sera refusee', v_objet, 'ouverte', i.statut);
    END IF;
    IF i.imputation = 'exploitant' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('imputation_exploitant', 'alerte',
        'Immobilisation imputee a l''exploitant : pas d''intervention Neemba, la validation sera refusee', v_objet, NULL, i.imputation);
    END IF;
    SELECT x.numero INTO v_active FROM public.interventions_loueur x WHERE x.immobilisation_id = v_immo AND x.statut <> 'remise_validee' LIMIT 1;
    IF v_active IS NOT NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('intervention_en_cours', 'alerte',
        'Une intervention Neemba est deja en cours pour cette immobilisation : la validation sera refusee', v_objet, v_active, NULL);
    END IF;
    IF v_quand IS NOT NULL AND i.debut IS NOT NULL AND v_quand < i.debut THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('demande_avant_arret', 'alerte',
        'Demande anterieure au debut de l''immobilisation : la validation sera refusee', v_objet, i.debut::text, v_quand::text);
    END IF;
    IF v_quand IS NOT NULL AND v_quand > now() + interval '5 minutes' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('demande_future', 'alerte', 'Demande datee dans le futur : la validation sera refusee',
        v_objet, NULL, v_quand::text);
    END IF;
    IF public.fiche_mc_num(l.donnees, 'delai_contractuel_heures') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('delai_non_renseigne', 'info',
        'Delai contractuel non renseigne : le retard de Neemba ne sera pas evalue', v_objet, NULL, NULL);
    END IF;
  END LOOP;
END;
$$;

-- =====================================================================
-- 5. FCL : reception en cuve d'une livraison CBG (receptionner_livraison_cbg, D-041)
-- =====================================================================
-- Livraison CBG du bon lu sur la feuille (reference exacte d'abord).
CREATE OR REPLACE FUNCTION public.fiche_mc_livraison(p_reference text)
RETURNS public.livraisons_carburant_cbg LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT x.* FROM public.livraisons_carburant_cbg x
   WHERE upper(btrim(x.reference)) = upper(btrim(p_reference))
   ORDER BY (x.reference = btrim(p_reference)) DESC LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_mc_livraison(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.fiche_ligne_livraison_carburant(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_bon text := public.fiche_val_texte(l, 'bon_livraison');
  v_liv public.livraisons_carburant_cbg;
  v_quand timestamptz := public.fiche_val_instant(p_fiche.date_fiche, l, 'reception_le');
  v_mesure numeric := public.fiche_val_num(l, 'litres_mesures');
  v_accepte numeric := public.fiche_val_num(l, 'litres_acceptes');
  v_methode text := public.fiche_val_texte(l, 'methode');
BEGIN
  IF p_fiche.stockage_id IS NULL THEN
    RAISE EXCEPTION 'Fiche sans cuve de reception : l''imprimer depuis la cuve' USING ERRCODE = '22023';
  END IF;
  IF v_bon IS NULL THEN
    RAISE EXCEPTION 'Numero du bon de livraison CBG non lu sur la feuille' USING ERRCODE = '22023';
  END IF;
  v_liv := public.fiche_mc_livraison(v_bon);
  -- Le prix vient du bon CBG, saisi sur la livraison (enregistrer_livraison_cbg
  -- l'exige) ; la fiche terrain n'en porte pas : aucune livraison n'est creee ici.
  IF v_liv.id IS NULL THEN
    RAISE EXCEPTION 'Livraison CBG « % » non enregistree : la saisir avec le prix du bon dans « Livraisons et factures CBG », puis valider la fiche', v_bon
      USING ERRCODE = '22023';
  END IF;
  IF v_quand IS NULL OR v_mesure IS NULL OR v_accepte IS NULL OR v_methode IS NULL THEN
    RAISE EXCEPTION 'Heure de reception, mesure, litres mesures et litres acceptes requis' USING ERRCODE = '22023';
  END IF;
  RETURN public.receptionner_livraison_cbg(v_liv.id, p_fiche.stockage_id, v_quand, v_mesure, v_accepte, v_methode,
    public.fiche_val_texte(l, 'motif_ecart'));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_livraison_carburant(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_lignes_generiques; s public.stockages_carburant; v_liv public.livraisons_carburant_cbg;
  v_annonces numeric; v_mesure numeric; v_accepte numeric; v_avant numeric; v_apres numeric; v_quand timestamptz; v_objet text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT * INTO s FROM public.stockages_carburant WHERE id = f.stockage_id;
  IF s.id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_cuve', 'alerte', 'Fiche sans cuve de reception : la validation sera refusee', f.numero, NULL, NULL);
  END IF;
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := coalesce(public.fiche_val_texte(l.donnees, 'bon_livraison'), 'livraison ' || l.rang);
    PERFORM public.fiche_mc_illisible(l.donnees,
      ARRAY['reception_le', 'litres_annonces', 'jauge_avant', 'jauge_apres', 'temperature', 'litres_mesures', 'litres_acceptes'], v_objet);
    v_annonces := public.fiche_mc_num(l.donnees, 'litres_annonces');
    v_mesure := public.fiche_mc_num(l.donnees, 'litres_mesures');
    v_accepte := public.fiche_mc_num(l.donnees, 'litres_acceptes');
    v_avant := public.fiche_mc_num(l.donnees, 'jauge_avant');
    v_apres := public.fiche_mc_num(l.donnees, 'jauge_apres');
    v_quand := public.fiche_mc_instant(f.date_fiche, l.donnees, 'reception_le');
    v_liv := NULL;
    IF public.fiche_val_texte(l.donnees, 'bon_livraison') IS NOT NULL THEN
      v_liv := public.fiche_mc_livraison(public.fiche_val_texte(l.donnees, 'bon_livraison'));
    END IF;
    IF v_liv.id IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('livraison_non_enregistree', 'alerte',
        'Livraison CBG non enregistree dans SIGTB (bon et prix) : la saisir dans « Livraisons et factures CBG » avant la validation',
        v_objet, NULL, l.donnees ->> 'bon_livraison');
    ELSE
      IF EXISTS (SELECT 1 FROM public.receptions_carburant r WHERE r.livraison_id = v_liv.id) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('livraison_deja_receptionnee', 'alerte',
          'Livraison deja receptionnee : la validation sera refusee', v_objet, NULL, NULL);
      END IF;
      IF s.id IS NOT NULL AND v_liv.site_id <> s.site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('livraison_autre_site', 'alerte',
          'Livraison d''un autre site que la cuve : la validation sera refusee', v_objet, v_liv.site_id::text, s.site_id::text);
      END IF;
      IF v_annonces IS NOT NULL AND v_annonces <> v_liv.volume_litres THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('bon_different', 'alerte',
          'Litres annonces sur la fiche differents de la livraison enregistree', v_objet, v_liv.volume_litres::text, v_annonces::text);
      END IF;
      IF ((v_mesure IS NOT NULL AND v_mesure <> v_liv.volume_litres) OR (v_accepte IS NOT NULL AND v_accepte <> v_liv.volume_litres))
         AND public.fiche_val_texte(l.donnees, 'motif_ecart') IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('motif_ecart_absent', 'alerte',
          'Ecart avec le bon CBG sans motif : la validation sera refusee', v_objet, v_liv.volume_litres::text,
          concat_ws(' / ', 'mesure ' || v_mesure, 'accepte ' || v_accepte));
      END IF;
    END IF;
    IF v_annonces IS NOT NULL AND v_mesure IS NOT NULL AND v_annonces <> v_mesure THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ecart_bon_mesure', 'info', 'Litres mesures differents des litres annonces sur le bon',
        v_objet, v_annonces::text, v_mesure::text);
    END IF;
    IF v_avant IS NOT NULL AND v_apres IS NOT NULL AND v_mesure IS NOT NULL AND abs((v_apres - v_avant) - v_mesure) > 0.5 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('jauge_ecart', 'alerte', 'Litres mesures differents de l''ecart des jauges avant et apres',
        v_objet, (v_apres - v_avant)::text, v_mesure::text);
    END IF;
    IF v_accepte IS NOT NULL AND v_mesure IS NOT NULL AND v_accepte > v_mesure THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('accepte_superieur', 'alerte',
        'Litres acceptes superieurs aux litres mesures : la validation sera refusee', v_objet, v_mesure::text, v_accepte::text);
    END IF;
    IF s.id IS NOT NULL AND v_apres IS NOT NULL AND v_apres > s.capacite_litres THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('capacite_depassee', 'alerte', 'Jauge apres depotage superieure a la capacite de la cuve',
        s.code, s.capacite_litres::text, v_apres::text);
    END IF;
    IF v_quand IS NOT NULL AND v_quand > now() + interval '5 minutes' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('reception_future', 'alerte', 'Reception datee dans le futur : la validation sera refusee',
        v_objet, NULL, v_quand::text);
    END IF;
  END LOOP;
END;
$$;

-- =====================================================================
-- 6. FJC : inventaire de cuve (saisir_inventaire_carburant, D-041)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ligne_inventaire_cuve(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_quand timestamptz := public.fiche_val_instant(p_fiche.date_fiche, l, 'mesure_le');
  v_volume numeric := public.fiche_val_num(l, 'volume');
  v_methode text := public.fiche_val_texte(l, 'methode');
BEGIN
  IF p_fiche.stockage_id IS NULL THEN
    RAISE EXCEPTION 'Fiche sans cuve : l''imprimer depuis la cuve' USING ERRCODE = '22023';
  END IF;
  IF v_quand IS NULL OR v_volume IS NULL OR v_methode IS NULL THEN
    RAISE EXCEPTION 'Heure de la mesure, methode et volume mesure requis' USING ERRCODE = '22023';
  END IF;
  RETURN public.saisir_inventaire_carburant(p_fiche.stockage_id, v_quand, v_volume, v_methode,
    concat_ws(' ; ', 'Fiche ' || p_fiche.numero, 'hauteur ' || public.fiche_val_texte(l, 'hauteur') || ' cm',
      'temperature ' || public.fiche_val_texte(l, 'temperature') || ' C', 'index pompe ' || public.fiche_val_texte(l, 'index_pompe')));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_inventaire_cuve(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_lignes_generiques; s public.stockages_carburant; v_volume numeric; v_solde numeric;
  v_quand timestamptz;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT * INTO s FROM public.stockages_carburant WHERE id = f.stockage_id;
  IF s.id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_cuve', 'alerte', 'Fiche sans cuve : la validation sera refusee', f.numero, NULL, NULL);
    RETURN;
  END IF;
  IF EXISTS (SELECT 1 FROM public.inventaires_carburant i WHERE i.stockage_id = s.id AND i.statut = 'a_valider') THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('inventaire_en_attente', 'alerte',
      'Un inventaire de la cuve attend deja une decision au registre : la validation sera refusee', s.code, NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.mouvements_carburant m WHERE m.stockage_id = s.id AND m.statut = 'a_valider') THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('mouvements_en_attente', 'alerte',
      'Des mouvements de la cuve attendent une decision au registre : les traiter avant de valider l''inventaire', s.code, NULL, NULL);
  END IF;
  v_solde := public.solde_stockage_carburant(s.id);
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    PERFORM public.fiche_mc_illisible(l.donnees, ARRAY['mesure_le', 'hauteur', 'volume', 'temperature', 'index_pompe'], s.code);
    v_volume := public.fiche_mc_num(l.donnees, 'volume');
    v_quand := public.fiche_mc_instant(f.date_fiche, l.donnees, 'mesure_le');
    IF v_volume IS NOT NULL AND (v_volume < 0 OR v_volume > s.capacite_litres) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('volume_hors_capacite', 'alerte',
        'Volume mesure hors de la capacite de la cuve : la validation sera refusee', s.code, s.capacite_litres::text, v_volume::text);
    END IF;
    IF v_quand IS NOT NULL AND v_quand > now() + interval '5 minutes' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('mesure_future', 'alerte', 'Mesure datee dans le futur : la validation sera refusee',
        s.code, NULL, v_quand::text);
    END IF;
    IF v_solde IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('inventaire_ouverture', 'info',
        'Aucun inventaire valide : cette mesure ouvrira le stock de la cuve', s.code, NULL, v_volume::text);
    ELSIF v_volume IS NOT NULL AND v_volume <> v_solde THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ecart_inventaire', 'info',
        'Volume mesure different du stock valide du registre (ajustement a la decision du registre)', s.code, v_solde::text, v_volume::text);
    END IF;
    IF public.fiche_val_texte(l.donnees, 'methode') IN ('jauge', 'pige') AND public.fiche_val_texte(l.donnees, 'hauteur') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('hauteur_absente', 'info', 'Hauteur lue non reportee', s.code, NULL, NULL);
    END IF;
  END LOOP;
END;
$$;

-- =====================================================================
-- 7. FTC : transfert entre cuves (transferer_carburant, D-041)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_mc_cuve(p_code text)
RETURNS public.stockages_carburant LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT s.* FROM public.stockages_carburant s WHERE upper(btrim(s.code)) = upper(btrim(p_code)) LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_mc_cuve(text) FROM PUBLIC, anon, authenticated;

-- Litres disponibles d'une cuve : solde valide moins les sorties en attente
-- de decision ; NULL si la cuve n'est pas ouverte (aucun inventaire valide).
CREATE OR REPLACE FUNCTION public.fiche_mc_disponible(p_stockage_id uuid)
RETURNS numeric LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT public.solde_stockage_carburant(p_stockage_id)
       + coalesce((SELECT sum(m.variation) FROM public.mouvements_carburant m
                    WHERE m.stockage_id = p_stockage_id AND m.statut = 'a_valider' AND m.variation < 0), 0);
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_mc_disponible(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.fiche_ligne_transfert_cuves(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  src public.stockages_carburant; dst public.stockages_carburant;
  v_code text := public.fiche_val_texte(l, 'destination');
  v_litres numeric := public.fiche_val_num(l, 'litres');
  v_quand timestamptz := public.fiche_val_instant(p_fiche.date_fiche, l, 'heure');
  v_dispo numeric;
BEGIN
  SELECT * INTO src FROM public.stockages_carburant WHERE id = p_fiche.stockage_id;
  IF src.id IS NULL THEN
    RAISE EXCEPTION 'Fiche sans cuve source : l''imprimer depuis la cuve' USING ERRCODE = '22023';
  END IF;
  IF v_code IS NULL OR v_litres IS NULL OR v_quand IS NULL THEN
    RAISE EXCEPTION 'Heure, cuve destination et litres requis' USING ERRCODE = '22023';
  END IF;
  dst := public.fiche_mc_cuve(v_code);
  IF dst.id IS NULL THEN
    RAISE EXCEPTION 'Cuve destination « % » inconnue de SIGTB', v_code USING ERRCODE = '22023';
  END IF;
  -- Stock source suffisant : solde valide moins les sorties deja en attente
  -- (dont les lignes precedentes de la fiche).
  v_dispo := public.fiche_mc_disponible(src.id);
  IF v_dispo IS NULL THEN
    RAISE EXCEPTION 'Cuve source % non ouverte : valider d''abord son inventaire (FJC)', src.code USING ERRCODE = '22023';
  END IF;
  IF v_litres > v_dispo THEN
    RAISE EXCEPTION 'Stock insuffisant dans la cuve % : % L disponibles (stock valide moins sorties en attente), % L transferes',
      src.code, v_dispo, v_litres USING ERRCODE = '22023';
  END IF;
  RETURN public.transferer_carburant(src.id, dst.id, v_litres, v_quand, p_fiche.numero,
    concat_ws(' ; ', 'Fiche ' || p_fiche.numero || ' vers ' || dst.code,
      'index pompe ' || public.fiche_val_texte(l, 'index_debut') || ' a ' || public.fiche_val_texte(l, 'index_fin')));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_transfert_cuves(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_lignes_generiques; src public.stockages_carburant; dst public.stockages_carburant;
  v_litres numeric; v_debut numeric; v_fin numeric; v_total numeric := 0; v_dispo numeric; v_solde_dst numeric; v_objet text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT * INTO src FROM public.stockages_carburant WHERE id = f.stockage_id;
  IF src.id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_cuve', 'alerte', 'Fiche sans cuve source : la validation sera refusee', f.numero, NULL, NULL);
    RETURN;
  END IF;
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'transfert ' || l.rang;
    PERFORM public.fiche_mc_illisible(l.donnees, ARRAY['heure', 'index_debut', 'index_fin', 'litres'], v_objet);
    v_litres := public.fiche_mc_num(l.donnees, 'litres');
    v_debut := public.fiche_mc_num(l.donnees, 'index_debut');
    v_fin := public.fiche_mc_num(l.donnees, 'index_fin');
    dst := NULL;
    IF public.fiche_val_texte(l.donnees, 'destination') IS NOT NULL THEN
      dst := public.fiche_mc_cuve(public.fiche_val_texte(l.donnees, 'destination'));
    END IF;
    IF dst.id IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('cuve_inconnue', 'alerte', 'Cuve destination inconnue de SIGTB : la validation sera refusee',
        v_objet, NULL, l.donnees ->> 'destination');
    ELSIF dst.id = src.id THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('cuve_identique', 'alerte', 'Cuve destination identique a la cuve source : la validation sera refusee',
        v_objet, NULL, dst.code);
    ELSE
      IF NOT dst.actif THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('cuve_inactive', 'alerte', 'Cuve destination inactive : la validation sera refusee', v_objet, NULL, dst.code);
      END IF;
      IF dst.site_id <> src.site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('cuve_autre_site', 'info', 'Cuve destination sur un autre site', v_objet, src.site_id::text, dst.site_id::text);
      END IF;
      v_solde_dst := public.solde_stockage_carburant(dst.id);
      IF v_solde_dst IS NOT NULL AND v_litres IS NOT NULL AND v_solde_dst + v_litres > dst.capacite_litres THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('capacite_destination', 'alerte', 'Transfert superieur a la place libre de la cuve destination',
          dst.code, (dst.capacite_litres - v_solde_dst)::text, v_litres::text);
      END IF;
    END IF;
    IF v_litres IS NOT NULL AND v_litres <= 0 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('litres_non_positifs', 'alerte', 'Litres transferes nuls ou negatifs : la validation sera refusee',
        v_objet, NULL, v_litres::text);
    END IF;
    IF v_debut IS NOT NULL AND v_fin IS NOT NULL AND v_litres IS NOT NULL AND abs((v_fin - v_debut) - v_litres) > 0.5 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('index_pompe_ecart', 'alerte', 'Litres differents de l''ecart d''index de la pompe',
        v_objet, (v_fin - v_debut)::text, v_litres::text);
    END IF;
    v_total := v_total + coalesce(v_litres, 0);
  END LOOP;
  v_dispo := public.fiche_mc_disponible(src.id);
  IF v_dispo IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('source_non_ouverte', 'alerte',
      'Cuve source sans inventaire valide : la validation sera refusee (valider d''abord un inventaire FJC)', src.code, NULL, v_total::text);
  ELSIF v_total > v_dispo THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_insuffisant', 'alerte',
      'Litres transferes superieurs au stock disponible de la cuve source : la validation sera refusee', src.code, v_dispo::text, v_total::text);
  END IF;
END;
$$;

-- Fonctions de ligne et de controle : appelees par valider_fiche et
-- controler_fiche seulement.
DO $$
DECLARE fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'fiche_ligne_immobilisation(public.fiches_terrain, jsonb)', 'fiche_ligne_intervention_loueur(public.fiches_terrain, jsonb)',
    'fiche_ligne_livraison_carburant(public.fiches_terrain, jsonb)', 'fiche_ligne_inventaire_cuve(public.fiches_terrain, jsonb)',
    'fiche_ligne_transfert_cuves(public.fiches_terrain, jsonb)',
    'fiche_ecarts_immobilisation(uuid)', 'fiche_ecarts_intervention_loueur(uuid)', 'fiche_ecarts_livraison_carburant(uuid)',
    'fiche_ecarts_inventaire_cuve(uuid)', 'fiche_ecarts_transfert_cuves(uuid)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', fn);
  END LOOP;
END $$;

-- =====================================================================
-- 8. Registre du moteur generique
-- =====================================================================
INSERT INTO public.fiches_types_generiques (type, fonction_ligne, fonction_ecarts, objet_type, libelle_ligne, note) VALUES
  ('immobilisation', 'public.fiche_ligne_immobilisation', 'public.fiche_ecarts_immobilisation', 'immobilisation', 'immobilisation',
   'FIMM (D-173), declarer_immobilisation'),
  ('intervention_loueur', 'public.fiche_ligne_intervention_loueur', 'public.fiche_ecarts_intervention_loueur', 'intervention_loueur', 'demande',
   'FM (D-173), demander_intervention_loueur, imprimee depuis l''immobilisation'),
  ('livraison_carburant', 'public.fiche_ligne_livraison_carburant', 'public.fiche_ecarts_livraison_carburant', 'reception_carburant', 'livraison',
   'FCL (D-173), receptionner_livraison_cbg sur la livraison CBG enregistree avec le prix du bon'),
  ('inventaire_cuve', 'public.fiche_ligne_inventaire_cuve', 'public.fiche_ecarts_inventaire_cuve', 'inventaire_carburant', 'mesure',
   'FJC (D-173), saisir_inventaire_carburant'),
  ('transfert_cuves', 'public.fiche_ligne_transfert_cuves', 'public.fiche_ecarts_transfert_cuves', 'transfert_carburant', 'transfert',
   'FTC (D-173), transferer_carburant, stock source controle')
ON CONFLICT (type) DO UPDATE SET fonction_ligne = EXCLUDED.fonction_ligne, fonction_ecarts = EXCLUDED.fonction_ecarts,
  objet_type = EXCLUDED.objet_type, libelle_ligne = EXCLUDED.libelle_ligne, actif = true, note = EXCLUDED.note;

-- =====================================================================
-- 9. Impression depuis le module
-- =====================================================================
-- FM : depuis une immobilisation ouverte imputee au loueur ou a determiner ;
-- une seule FM active par immobilisation (reimpression = copie, meme numero).
CREATE OR REPLACE FUNCTION public.imprimer_fiche_intervention_loueur(
  p_immobilisation_id uuid, p_agent text DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  i public.immobilisations; v public.vehicles; v_id uuid; v_numero text; v_creee boolean := false; v_copie integer; v_active text;
BEGIN
  IF NOT public.has_module_write('maintenance') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la maintenance requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO i FROM public.immobilisations WHERE id = p_immobilisation_id FOR UPDATE;
  IF NOT FOUND OR NOT public.vehicule_permis(i.vehicle_id) THEN
    RAISE EXCEPTION 'Immobilisation introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  SELECT f.id, f.numero INTO v_id, v_numero FROM public.fiches_terrain f
   WHERE f.type = 'intervention_loueur' AND f.immobilisation_id = i.id AND f.etat NOT IN ('annulee', 'validee', 'archivee')
   LIMIT 1;
  IF v_id IS NULL THEN
    IF i.statut <> 'ouverte' THEN
      RAISE EXCEPTION 'Immobilisation % : une demande d''intervention ne s''imprime que pour une immobilisation ouverte', i.statut
        USING ERRCODE = '22023';
    END IF;
    IF i.imputation = 'exploitant' THEN
      RAISE EXCEPTION 'Immobilisation imputee a l''exploitant : pas d''intervention Neemba' USING ERRCODE = '22023';
    END IF;
    SELECT x.numero INTO v_active FROM public.interventions_loueur x WHERE x.immobilisation_id = i.id AND x.statut <> 'remise_validee' LIMIT 1;
    IF v_active IS NOT NULL THEN
      RAISE EXCEPTION 'Intervention % deja demandee pour cette immobilisation' , v_active USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.fiches_catalogue c WHERE c.code = 'FM' AND c.active) THEN
      RAISE EXCEPTION 'Fiche FM desactivee au catalogue' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v FROM public.vehicles WHERE id = i.vehicle_id;
    IF v.site_id IS NULL THEN
      RAISE EXCEPTION 'Engin % sans site : le rattacher a un site avant d''imprimer sa fiche', v.registration USING ERRCODE = '22023';
    END IF;
    IF NOT public.site_permis(v.site_id) THEN
      RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
    END IF;
    -- Origine « preparation » comme la FRET : l'unicite est celle de
    -- l'immobilisation (fiches_terrain_fm_active), pas engin x jour.
    v_numero := public.fiche_numero_suivant('intervention_loueur', current_date);
    INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, vehicle_id, agent, note, origine, etat, immobilisation_id)
    VALUES (v_numero, 'intervention_loueur', current_date, v.site_id, i.vehicle_id, nullif(btrim(coalesce(p_agent, '')), ''),
            'Demande d''intervention Neemba, immobilisation du ' || to_char(i.debut, 'DD/MM/YYYY HH24:MI'), 'preparation', 'preparee', i.id)
    RETURNING id INTO v_id;  -- journal de creation : declencheur fiches_terrain_creation_journal
    v_creee := true;
  END IF;
  v_copie := public.tracer_impression_fiche(v_id, p_agent, NULL, 'immobilisation', i.id, p_motif);
  RETURN jsonb_build_object('fiche_id', v_id, 'numero', v_numero, 'exemplaire', v_copie, 'creee', v_creee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.imprimer_fiche_intervention_loueur(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.imprimer_fiche_intervention_loueur(uuid, text, text) TO authenticated;

-- FCL, FJC, FTC : feuille rattachee a la cuve (stockage_ecrivable : droit
-- carburant, site, cuve active). FCL : une feuille par livraison (toujours
-- un nouveau numero). FJC, FTC : la feuille active non encore saisie de la
-- cuve pour ce jour et ce shift ressort en copie, meme numero.
CREATE OR REPLACE FUNCTION public.imprimer_fiche_cuve(
  p_type text, p_stockage_id uuid, p_date date DEFAULT NULL, p_shift_id uuid DEFAULT NULL,
  p_agent text DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  s public.stockages_carburant; v_date date := coalesce(p_date, current_date); v_poste uuid;
  v_id uuid; v_numero text; v_creee boolean := false; v_copie integer;
BEGIN
  IF p_type IS NULL OR p_type NOT IN ('livraison_carburant', 'inventaire_cuve', 'transfert_cuves') THEN
    RAISE EXCEPTION 'Type de fiche de cuve inconnu : %', p_type USING ERRCODE = '22023';
  END IF;
  s := public.stockage_ecrivable(p_stockage_id);
  IF v_date > current_date THEN
    RAISE EXCEPTION 'Date de la fiche dans le futur' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fiches_catalogue c WHERE c.code = public.fiche_code(p_type) AND c.active) THEN
    RAISE EXCEPTION 'Fiche % desactivee au catalogue', public.fiche_code(p_type) USING ERRCODE = '22023';
  END IF;
  IF p_shift_id IS NOT NULL THEN
    SELECT p.id INTO v_poste FROM public.postes p WHERE p.date_poste = v_date AND p.site_id = s.site_id AND p.shift_id = p_shift_id;
  END IF;
  IF p_type <> 'livraison_carburant' THEN
    SELECT f.id, f.numero INTO v_id, v_numero FROM public.fiches_terrain f
     WHERE f.type = p_type AND f.stockage_id = s.id AND f.date_fiche = v_date
       AND f.shift_id IS NOT DISTINCT FROM p_shift_id
       AND f.etat IN ('preparee', 'a_imprimer', 'imprimee', 'a_remettre', 'remise_agent', 'en_utilisation')
     ORDER BY f.numero LIMIT 1;
  END IF;
  IF v_id IS NULL THEN
    v_numero := public.fiche_numero_suivant(p_type, v_date);
    INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, shift_id, poste_id, stockage_id, agent, note, origine, etat)
    VALUES (v_numero, p_type, v_date, s.site_id, p_shift_id, v_poste, s.id, nullif(btrim(coalesce(p_agent, '')), ''),
            NULL, 'preparation', 'preparee')
    RETURNING id INTO v_id;  -- journal de creation : declencheur fiches_terrain_creation_journal
    v_creee := true;
  END IF;
  v_copie := public.tracer_impression_fiche(v_id, p_agent, NULL, 'cuve', s.id, p_motif);
  RETURN jsonb_build_object('fiche_id', v_id, 'numero', v_numero, 'exemplaire', v_copie, 'creee', v_creee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.imprimer_fiche_cuve(text, uuid, date, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.imprimer_fiche_cuve(text, uuid, date, uuid, text, text) TO authenticated;

-- =====================================================================
-- 10. Catalogue : impression, saisie, controle et validation branches
-- =====================================================================
UPDATE public.fiches_catalogue SET etat_integration = 'operationnel'
 WHERE code IN ('FIMM', 'FM', 'FCL', 'FJC', 'FTC') AND active AND etat_integration <> 'operationnel';
UPDATE public.fiches_catalogue
   SET note = 'D-173 : reception en cuve de la livraison CBG enregistree avec le prix du bon (receptionner_livraison_cbg) ; aucun prix sur la fiche.'
 WHERE code = 'FCL' AND active AND note IS DISTINCT FROM
   'D-173 : reception en cuve de la livraison CBG enregistree avec le prix du bon (receptionner_livraison_cbg) ; aucun prix sur la fiche.';
