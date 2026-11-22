/*
  # Fiches des postes, des achats et des stocks au moteur generique (D-174 ;
  # socle D-138, moteur D-170, catalogue D-144)

  Migration additive et idempotente. Aucune migration existante modifiee ;
  controler_fiche, valider_fiche, fiche_feuille, saisir_fiche_generique et
  saisir_ligne_fiche ne sont pas touchees : tout passe par le registre
  fiches_types_generiques. Rien n'est applique avant la validation par une
  autre personne (D-138).

  1. Gabarits : nouvelle version de chaque modele, sections exploitables
     (FCS v3, FPR v2, FDEM v3, FRE v3, FST v3, FRS v2, FTR v3, FINV v3) ;
     circuit recopie de la version precedente ; anciennes versions laissees.
     Aucun prix sur une fiche terrain.
  2. Postes (module planning) :
     - imprimer_fiche_poste : FCS et FPR imprimees depuis le poste
       (site, date, shift, poste et chef de poste preremplis) ; une fiche
       active par poste et par type, reimpression = copie.
     - FPR (presence_poste, nouveau au registre) : une ligne par personne ;
       chauffeur reconnu : affecter_au_poste s'il manque a l'equipe, puis
       pointer_presence (D-048) ; autre personnel : la presence reste sur la
       fiche validee (aucune table de presence pour lui, rien n'est invente).
     - FCS (cloture_poste) : cloturer_shift (D-087, motif des voyages non
       termines) qui appelle cloturer_poste ; evenements, engins immobilises
       et passation reportes au rapport du poste.
  3. Achats : FDEM est une DEMANDE, pas un bon de commande. Aucune table de
     demande n'existait : demandes_approvisionnement (numerotee DA-AAAA-NNNNN,
     journal append-only), enregistrer_demande_approvisionnement (appelee a
     la validation de la fiche seulement), traiter_demande_approvisionnement
     (l'acheteur la rattache a un bon de commande, la sert par le stock ou la
     refuse, avec motif). Jamais supprimee.
  4. Stocks (registre D-044, achats D-053, D-067) :
     - FRE : receptionner_bon_commande (une reception par fiche, toutes ses
       lignes, lots et numeros de pneus) ;
     - FST : mouvement_stock sortie (engin, ordre de travail, reservation,
       lots) ; reference de la piece = numero de fiche et ligne ;
     - FRS (retour_stock, nouveau au registre) : retours_stock et
       enregistrer_retour_stock ; retour rattache a la sortie d'origine,
       jamais au-dela de la quantite sortie ; un article hors d'usage est
       trace, sans mouvement : il ne revient pas en stock disponible ;
     - FTR : mouvement_stock transfert ;
     - FINV : inventorier_stock ou inventorier_lot_stock ; ecarts signales
       au controle, motif de validation exige par valider_fiche.
     Correction de D-170 : fiche_ligne_mouvement_magasin passait 'entree',
     'sortie', 'transfert' a mouvement_stock, qui attend 'entry', 'exit',
     'transfer' : les fonctions de ligne FRE, FST et FTR sont redefinies.
  5. Fonctions de controle par type (ecarts signales, jamais corriges).
  6. Registre et catalogue (etat_integration = operationnel).
*/

-- =====================================================================
-- 0. Aides de lecture propres aux magasins et aux postes
-- =====================================================================
-- Valeur d'en-tete saisie (section « releves » du gabarit). Le contenu d'une
-- fiche creee par creer_fiche_metier vaut '[]' (defaut de la colonne) :
-- saisir_fiche_generique y ajoute alors l'en-tete comme element de tableau
-- (un element par saisie). On lit l'objet, sinon le dernier element portant
-- l'en-tete.
CREATE OR REPLACE FUNCTION public.fiche_entete_texte(p_fiche public.fiches_terrain, p_cle text)
RETURNS text LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT nullif(btrim(coalesce(
    CASE WHEN jsonb_typeof(p_fiche.contenu) = 'object' THEN p_fiche.contenu -> 'entete' ->> p_cle
         WHEN jsonb_typeof(p_fiche.contenu) = 'array' THEN
           (SELECT e.v -> 'entete' ->> p_cle FROM jsonb_array_elements(p_fiche.contenu) WITH ORDINALITY AS e(v, n)
             WHERE jsonb_typeof(e.v) = 'object' AND e.v ? 'entete' ORDER BY e.n DESC LIMIT 1) END, '')), '');
$$;

-- Magasin lu (code ou nom exact), de preference du site de la fiche ; NULL si inconnu.
CREATE OR REPLACE FUNCTION public.fiche_depot_lu(p_site uuid, p_texte text)
RETURNS uuid LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT w.id FROM public.warehouses w
   WHERE nullif(btrim(coalesce(p_texte, '')), '') IS NOT NULL
     AND (upper(btrim(w.code)) = upper(btrim(p_texte)) OR lower(btrim(w.name)) = lower(btrim(p_texte)))
   ORDER BY (w.site_id = p_site) DESC NULLS LAST, (upper(btrim(w.code)) = upper(btrim(p_texte))) DESC, w.code
   LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.fiche_val_depot(p_fiche public.fiches_terrain, p_cle text)
RETURNS uuid LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE v text := public.fiche_entete_texte(p_fiche, p_cle); v_id uuid;
BEGIN
  IF v IS NULL THEN
    RAISE EXCEPTION 'Magasin (%) non renseigne sur la fiche %', p_cle, p_fiche.numero USING ERRCODE = '22023';
  END IF;
  v_id := public.fiche_depot_lu(p_fiche.site_id, v);
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'Magasin « % » inconnu de SIGTB (Stocks, onglet Depots)', v USING ERRCODE = '22023';
  END IF;
  RETURN v_id;
END;
$$;

-- Article lu : code exact, sinon designation exacte si elle est unique ; NULL si inconnu.
CREATE OR REPLACE FUNCTION public.fiche_article_lu(p_texte text)
RETURNS uuid LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT coalesce(
    (SELECT a.id FROM public.stock_items a WHERE upper(btrim(a.item_code)) = upper(btrim(p_texte)) ORDER BY a.item_code LIMIT 1),
    (SELECT min(a.id::text)::uuid FROM public.stock_items a WHERE lower(btrim(a.name)) = lower(btrim(p_texte)) HAVING count(*) = 1));
$$;

CREATE OR REPLACE FUNCTION public.fiche_val_article(p_ligne jsonb, p_cle text DEFAULT 'article')
RETURNS uuid LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE v text := public.fiche_val_texte(p_ligne, p_cle); v_id uuid;
BEGIN
  IF nullif(p_ligne ->> 'article_id', '') IS NOT NULL THEN
    SELECT id INTO v_id FROM public.stock_items WHERE id = (p_ligne ->> 'article_id')::uuid;
  ELSIF v IS NOT NULL THEN
    v_id := public.fiche_article_lu(v);
  ELSE
    RAISE EXCEPTION 'Article non renseigne' USING ERRCODE = '22023';
  END IF;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'Article « % » inconnu du magasin (code ou designation exacte)', coalesce(v, p_ligne ->> 'article_id')
      USING ERRCODE = '22023';
  END IF;
  RETURN v_id;
END;
$$;

-- Quantite entiere positive (stocks) ; erreur sinon.
CREATE OR REPLACE FUNCTION public.fiche_val_quantite(p_ligne jsonb, p_cle text, p_zero_admis boolean DEFAULT false)
RETURNS integer LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
DECLARE v numeric := public.fiche_val_num(p_ligne, p_cle);
BEGIN
  IF v IS NULL OR v <> trunc(v) OR v < 0 OR (v = 0 AND NOT p_zero_admis) THEN
    RAISE EXCEPTION 'Quantite entiere % requise (%)', CASE WHEN p_zero_admis THEN 'positive ou nulle' ELSE 'positive' END, p_cle
      USING ERRCODE = '22023';
  END IF;
  RETURN v::integer;
END;
$$;

-- Lots ou numeros de serie lus (« A12 » ; « A12=3 ; B07=2 » ; « S1, S2, S3 ») :
-- un seul code sans quantite prend la quantite de la ligne, plusieurs codes
-- sans quantite valent une unite chacun. NULL si vide. Le registre
-- (controler_lots_mouvement) reste seul juge.
CREATE OR REPLACE FUNCTION public.fiche_lots_lus(p_texte text, p_quantite integer)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
DECLARE
  v text := nullif(btrim(coalesce(p_texte, '')), ''); v_parts text[]; x text; v_res jsonb := '[]'::jsonb; v_n integer;
BEGIN
  IF v IS NULL THEN RETURN NULL; END IF;
  v_parts := array_remove(regexp_split_to_array(v, '\s*[;,\n]\s*'), '');
  v_n := cardinality(v_parts);
  FOREACH x IN ARRAY v_parts LOOP
    x := btrim(x);
    CONTINUE WHEN x = '';
    IF x ~ '^.+?\s*[=:]\s*\d+$' THEN
      v_res := v_res || jsonb_build_array(jsonb_build_object('code', btrim(regexp_replace(x, '\s*[=:]\s*\d+$', '')),
        'quantite', substring(x FROM '(\d+)$')::integer));
    ELSE
      v_res := v_res || jsonb_build_array(jsonb_build_object('code', x, 'quantite', CASE WHEN v_n = 1 THEN p_quantite ELSE 1 END));
    END IF;
  END LOOP;
  RETURN v_res;
END;
$$;

-- Rang de la ligne en cours d'application (premiere ligne non appliquee de
-- meme contenu : fiche_appliquer_generique les parcourt dans l'ordre).
CREATE OR REPLACE FUNCTION public.fiche_rang_ligne(p_fiche_id uuid, p_ligne jsonb)
RETURNS integer LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT x.rang FROM public.fiches_lignes_generiques x
   WHERE x.fiche_id = p_fiche_id AND x.appliquee_le IS NULL AND x.donnees = p_ligne
   ORDER BY x.rang LIMIT 1;
$$;

-- Nombre lu pour un controle : NULL si vide ; illisible = ecart, jamais d'erreur.
CREATE OR REPLACE FUNCTION public.fiche_nombre_controle(p_ligne jsonb, p_cle text, p_objet text)
RETURNS numeric LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v text := nullif(btrim(coalesce(p_ligne ->> p_cle, '')), '');
BEGIN
  IF v IS NULL THEN RETURN NULL; END IF;
  IF replace(v, ' ', '') !~ '^-?\d+([.,]\d+)?$' THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('valeur_illisible', 'alerte', 'Valeur illisible : ' || p_cle, p_objet, NULL, v);
    RETURN NULL;
  END IF;
  RETURN replace(replace(v, ' ', ''), ',', '.')::numeric;
END;
$$;

-- Heure lisible (HH:MM ou horodatage complet).
CREATE OR REPLACE FUNCTION public.fiche_heure_lisible(p_ligne jsonb, p_cle text)
RETURNS boolean LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE v text := nullif(btrim(coalesce(p_ligne ->> p_cle, '')), ''); t timestamptz;
BEGIN
  IF v IS NULL THEN RETURN false; END IF;
  IF v ~ '^\d{1,2}[:hH]\d{2}$' THEN
    RETURN split_part(replace(replace(v, 'h', ':'), 'H', ':'), ':', 1)::integer < 24
       AND split_part(replace(replace(v, 'h', ':'), 'H', ':'), ':', 2)::integer < 60;
  END IF;
  t := v::timestamptz;
  RETURN true;
EXCEPTION WHEN others THEN
  RETURN false;
END;
$$;

-- Ligne de bon de commande correspondant a l'article lu (code de l'article
-- ou designation de la ligne) : nombre de correspondances et ligne unique.
CREATE OR REPLACE FUNCTION public.fiche_lignes_bon_lues(p_bon uuid, p_texte text)
RETURNS SETOF public.purchase_order_items LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT x.* FROM public.purchase_order_items x
    LEFT JOIN public.stock_items a ON a.id = x.stock_item_id
   WHERE x.purchase_order_id = p_bon AND nullif(btrim(coalesce(p_texte, '')), '') IS NOT NULL
     AND (upper(btrim(a.item_code)) = upper(btrim(p_texte)) OR lower(btrim(x.item_description)) = lower(btrim(p_texte)));
$$;

-- Sortie de stock d'origine d'un retour : numero de mouvement (MVT-...),
-- reference de la piece (numero de fiche FST et ligne : FST-...-NN ou
-- FST-.../N), pour le meme article ; NULL si inconnue ou ambigue.
CREATE OR REPLACE FUNCTION public.fiche_sortie_origine_lue(p_article uuid, p_texte text)
RETURNS uuid LANGUAGE sql STABLE SET search_path = '' AS $$
  WITH t AS (SELECT upper(btrim(p_texte)) AS v,
                    CASE WHEN btrim(p_texte) ~ '/\s*\d+$'
                         THEN upper(regexp_replace(btrim(p_texte), '\s*/\s*\d+$', '')) || '-'
                              || lpad(substring(btrim(p_texte) FROM '/\s*(\d+)$'), 2, '0') END AS v2),
       c AS (SELECT m.id FROM public.stock_movements m, t
              WHERE m.movement_type = 'exit' AND m.stock_item_id = p_article AND t.v <> ''
                AND (upper(m.movement_number) = t.v OR upper(btrim(m.reference_piece)) = t.v
                     OR (t.v2 IS NOT NULL AND upper(btrim(m.reference_piece)) = t.v2)))
  SELECT CASE WHEN (SELECT count(*) FROM c) = 1 THEN (SELECT id FROM c) END;
$$;

DO $$
DECLARE fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY['fiche_entete_texte(public.fiches_terrain, text)', 'fiche_depot_lu(uuid, text)',
    'fiche_val_depot(public.fiches_terrain, text)', 'fiche_article_lu(text)', 'fiche_val_article(jsonb, text)',
    'fiche_val_quantite(jsonb, text, boolean)', 'fiche_lots_lus(text, integer)', 'fiche_rang_ligne(uuid, jsonb)',
    'fiche_nombre_controle(jsonb, text, text)', 'fiche_heure_lisible(jsonb, text)', 'fiche_lignes_bon_lues(uuid, text)',
    'fiche_sortie_origine_lue(uuid, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', fn);
  END LOOP;
END $$;

-- =====================================================================
-- 1. Gabarits : nouvelle version de chaque modele (circuit recopie)
-- =====================================================================
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, x.version, x.nom, m.famille, m.module, x.orientation, x.objectif, x.sections::jsonb,
       m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM (VALUES
    ('FCS', 3, 2, 'Clôture et passation de poste', 'portrait',
     'Clore le poste et transmettre ses consignes au poste suivant ; appliquée au poste à la validation dans SIGTB par une autre personne.',
     '[{"type":"entete","champs":["fiche","date","site","poste","agent"]},
       {"type":"formulaire","titre":"Clôture et passation du poste","champs":[
         {"cle":"evenements","libelle":"Événements du poste (heure, nature, engin)","type":"texte_long"},
         {"cle":"engins_immobilises","libelle":"Engins immobilisés en fin de poste (immatriculation, cause)","type":"texte_long"},
         {"cle":"consignes_sortie","libelle":"Consignes pour le poste suivant (même « rien à signaler »)","type":"texte_long","obligatoire":true},
         {"cle":"rapport","libelle":"Rapport du chef de poste","type":"texte_long"},
         {"cle":"motif_voyages_non_termines","libelle":"Voyages non terminés à la clôture : motif","type":"texte_long"},
         {"cle":"chef_sortant","libelle":"Chef de poste sortant (nom)","type":"texte","saisie_seule":true},
         {"cle":"chef_sortant_signe","libelle":"Signature du chef de poste sortant","type":"signature","saisie_seule":true},
         {"cle":"chef_entrant","libelle":"Chef de poste entrant (nom)","type":"texte","saisie_seule":true},
         {"cle":"chef_entrant_signe","libelle":"Signature du chef de poste entrant (passation reçue)","type":"signature","saisie_seule":true}]},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Remplie par le chef de poste sortant, signée par le chef de poste entrant à la passation. La présence de l''équipe se pointe d''abord par la feuille de présence (FPR). Voyages non terminés : écrire le motif. Le poste n''est clos qu''à la validation dans SIGTB par une autre personne. Ne rien effacer : barrer et parapher."},
       {"type":"signatures","cases":[{"role":"chef_sortant","libelle":"Chef de poste sortant"},{"role":"chef_entrant","libelle":"Chef de poste entrant (passation)"}]}]'),
    ('FPR', 2, 1, 'Feuille de présence du poste', 'paysage',
     'Consigner les personnes présentes sur le poste : arrivées, départs, absences et remplacements, lus sur la feuille signée.',
     '[{"type":"entete","champs":["fiche","date","site","poste","agent"]},
       {"type":"grille","cle":"presence","titre":"Présence","colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"nom","libelle":"Nom et prénom","type":"texte","obligatoire":true},
         {"cle":"fonction","libelle":"Fonction","type":"texte","options":[
           {"valeur":"chauffeur","libelle":"Chauffeur"},{"valeur":"conducteur_engin","libelle":"Conducteur d''engin"},
           {"valeur":"agent","libelle":"Agent"},{"valeur":"mecanicien","libelle":"Mécanicien"},{"valeur":"autre","libelle":"Autre"}]},
         {"cle":"arrivee","libelle":"Heure d''arrivée","type":"heure"},
         {"cle":"depart","libelle":"Heure de départ","type":"heure"},
         {"cle":"absent","libelle":"Absent","type":"case"},
         {"cle":"motif_absence","libelle":"Motif d''absence","type":"texte"},
         {"cle":"remplace","libelle":"Remplace (nom)","type":"texte"},
         {"cle":"signature","libelle":"Signature","type":"signature"}],"lignes_libres":20},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Une ligne par personne. Heures lues, jamais déduites. Absent : cocher et écrire le motif. Remplacement : écrire le nom de la personne remplacée. Visée par le chef de poste ; rien ne compte avant la validation dans SIGTB."},
       {"type":"signatures","cases":[{"role":"chef_poste","libelle":"Visa du chef de poste"}]}]'),
    ('FDEM', 3, 2, 'Demande de matériel ou d''approvisionnement', 'portrait',
     'Exprimer un besoin de matériel ou d''approvisionnement ; l''acheteur la transforme en bon de commande dans le module Achats. Aucun prix.',
     '[{"type":"entete","champs":["fiche","date","site","agent"]},
       {"type":"releves","titre":"Demandeur","champs":[
         {"cle":"service_demandeur","libelle":"Service ou engin demandeur","type":"texte"},
         {"cle":"demandeur","libelle":"Demandeur (nom)","type":"texte"}]},
       {"type":"grille","cle":"demandes","titre":"Articles demandés","colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"article","libelle":"Article (code ou désignation)","type":"texte","obligatoire":true},
         {"cle":"quantite","libelle":"Quantité","type":"compteur","obligatoire":true},
         {"cle":"unite","libelle":"Unité","type":"texte"},
         {"cle":"engin","libelle":"Engin concerné","type":"engin"},
         {"cle":"besoin","libelle":"Besoin ou motif","type":"texte","obligatoire":true},
         {"cle":"delai","libelle":"Délai souhaité","type":"texte"}],"lignes_libres":10},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Aucun prix sur la demande : l''acheteur établit le bon de commande. Un article disponible en magasin se sert par une sortie de stock (FST)."},
       {"type":"signatures","cases":[{"role":"demandeur","libelle":"Demandeur"},{"role":"chef_service","libelle":"Visa du chef de service"}]}]'),
    ('FRE', 3, 2, 'Réception de commande', 'portrait',
     'Constater la réception d''un bon de commande : quantités reçues et refusées, lots ; entrée en stock à la validation.',
     '[{"type":"entete","champs":["fiche","date","site","agent"]},
       {"type":"releves","titre":"Commande reçue","champs":[
         {"cle":"bon_commande","libelle":"N° du bon de commande","type":"texte"},
         {"cle":"bon_livraison","libelle":"N° du bon de livraison","type":"texte"},
         {"cle":"fournisseur","libelle":"Fournisseur (lu sur le bon de livraison)","type":"texte"}]},
       {"type":"grille","cle":"reception","titre":"Articles reçus","colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"article","libelle":"Article (code ou désignation du bon)","type":"texte","obligatoire":true},
         {"cle":"recue","libelle":"Quantité reçue","type":"compteur"},
         {"cle":"refusee","libelle":"Quantité refusée","type":"compteur"},
         {"cle":"motif_refus","libelle":"Motif du refus","type":"texte"},
         {"cle":"lots","libelle":"Lots, n° de série ou n° des pneus","type":"texte"}],"lignes_libres":12},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Compter avant de signer. Aucun prix : il vient du bon de commande. Refus : quantité et motif. Article suivi : un lot ou un numéro de série par unité (A12=3 ; S1, S2). Pneus : un numéro par pneu."},
       {"type":"signatures","cases":[{"role":"magasinier","libelle":"Magasinier (réception)"},{"role":"livreur","libelle":"Livreur"}]}]'),
    ('FST', 3, 2, 'Sortie de stock', 'paysage',
     'Consigner chaque sortie de magasin : article, quantité, engin ou ordre de travail destinataire, receveur ; sortie inscrite au registre à la validation.',
     '[{"type":"entete","champs":["fiche","date","site","agent"]},
       {"type":"releves","titre":"Magasin","champs":[{"cle":"magasin","libelle":"Magasin (code)","type":"texte"}]},
       {"type":"grille","cle":"sorties","titre":"Sorties","colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"heure","libelle":"Heure","type":"heure"},
         {"cle":"article","libelle":"Article (code)","type":"texte","obligatoire":true},
         {"cle":"quantite","libelle":"Quantité","type":"compteur","obligatoire":true},
         {"cle":"engin","libelle":"Engin destinataire","type":"engin"},
         {"cle":"ordre_travail","libelle":"Ordre de travail","type":"texte"},
         {"cle":"reservation","libelle":"Réservation (n°)","type":"texte"},
         {"cle":"beneficiaire","libelle":"Remis à (nom)","type":"texte"},
         {"cle":"lots","libelle":"Lots ou n° de série","type":"texte"},
         {"cle":"signature","libelle":"Signature du receveur","type":"signature"}],"lignes_libres":12},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Une ligne par article sorti. Engin ou ordre de travail : sans eux, la pièce ne s''impute à aucun coût. Le receveur signe. Rien ne sort du registre avant la validation dans SIGTB."},
       {"type":"signatures","cases":[{"role":"magasinier","libelle":"Magasinier"},{"role":"chef","libelle":"Visa du chef"}]}]'),
    ('FRS', 2, 1, 'Retour en stock', 'paysage',
     'Consigner le retour en magasin d''un article sorti et non consommé, rattaché à sa sortie d''origine ; un article hors d''usage n''est pas remis en stock disponible.',
     '[{"type":"entete","champs":["fiche","date","site","agent"]},
       {"type":"releves","titre":"Magasin","champs":[{"cle":"magasin","libelle":"Magasin de retour (code)","type":"texte"}]},
       {"type":"grille","cle":"retours","titre":"Retours","colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"article","libelle":"Article (code)","type":"texte","obligatoire":true},
         {"cle":"quantite","libelle":"Quantité","type":"compteur","obligatoire":true},
         {"cle":"sortie_origine","libelle":"Sortie d''origine (n° FST et ligne, ou n° de mouvement)","type":"texte","obligatoire":true},
         {"cle":"etat","libelle":"État de l''article","type":"texte","obligatoire":true,"options":[
           {"valeur":"reutilisable","libelle":"Réutilisable"},{"valeur":"hors_usage","libelle":"Hors d''usage"}]},
         {"cle":"engin","libelle":"Engin d''origine","type":"engin"},
         {"cle":"lots","libelle":"Lots ou n° de série","type":"texte"},
         {"cle":"rapporte_par","libelle":"Rapporté par (nom)","type":"texte"},
         {"cle":"signature","libelle":"Signature","type":"signature"}],"lignes_libres":10},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Chaque retour cite sa sortie d''origine (ex. FST-261122-001/2). Hors d''usage : l''article est tracé, il ne revient pas en stock disponible. Rien n''entre au registre avant la validation dans SIGTB."},
       {"type":"signatures","cases":[{"role":"magasinier","libelle":"Magasinier"},{"role":"rapporteur","libelle":"Personne qui rapporte"}]}]'),
    ('FTR', 3, 2, 'Transfert entre magasins', 'portrait',
     'Consigner un transfert d''articles d''un magasin vers un autre ; inscrit au registre à la validation.',
     '[{"type":"entete","champs":["fiche","date","site","agent"]},
       {"type":"releves","titre":"Magasins","champs":[
         {"cle":"magasin_source","libelle":"Magasin expéditeur (code)","type":"texte"},
         {"cle":"magasin_destination","libelle":"Magasin destinataire (code)","type":"texte"}]},
       {"type":"grille","cle":"transferts","titre":"Articles transférés","colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"article","libelle":"Article (code)","type":"texte","obligatoire":true},
         {"cle":"quantite","libelle":"Quantité","type":"compteur","obligatoire":true},
         {"cle":"lots","libelle":"Lots ou n° de série","type":"texte"},
         {"cle":"observation","libelle":"Observation","type":"texte"}],"lignes_libres":12},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Le magasinier expéditeur et le magasinier destinataire signent. Rien ne bouge au registre avant la validation dans SIGTB."},
       {"type":"signatures","cases":[{"role":"expediteur","libelle":"Magasinier expéditeur"},{"role":"destinataire","libelle":"Magasinier destinataire"}]}]'),
    ('FINV', 3, 2, 'Inventaire de magasin', 'portrait',
     'Compter le stock réel d''un magasin, article par article ; les écarts avec le registre sont signalés au contrôle et ajustés à la validation.',
     '[{"type":"entete","champs":["fiche","date","site","agent"]},
       {"type":"releves","titre":"Magasin","champs":[{"cle":"magasin","libelle":"Magasin compté (code)","type":"texte"}]},
       {"type":"grille","cle":"comptage","titre":"Comptage","colonnes":[
         {"cle":"rang","libelle":"N°","type":"rang"},
         {"cle":"article","libelle":"Article (code)","type":"texte","obligatoire":true},
         {"cle":"lot","libelle":"Lot ou n° de série (article suivi)","type":"texte"},
         {"cle":"quantite_comptee","libelle":"Quantité comptée","type":"compteur","obligatoire":true},
         {"cle":"observation","libelle":"Observation","type":"texte"}],"lignes_libres":20},
       {"type":"observations","libelle":"Observations"},
       {"type":"consignes","texte":"Compter sans regarder le registre. Article suivi : une ligne par lot ou numéro de série. Les écarts sont calculés par SIGTB au contrôle et ne sont ajustés qu''à la validation par une autre personne, avec motif."},
       {"type":"signatures","cases":[{"role":"compteur","libelle":"Compteur"},{"role":"controleur","libelle":"Contrôleur"}]}]')
  ) AS x(code, version, version_source, nom, orientation, objectif, sections)
  JOIN public.documents_modeles m ON m.code = x.code AND m.version = x.version_source
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT c.modele_code, x.version, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
  FROM (VALUES ('FCS', 3, 2), ('FPR', 2, 1), ('FDEM', 3, 2), ('FRE', 3, 2), ('FST', 3, 2), ('FRS', 2, 1), ('FTR', 3, 2), ('FINV', 3, 2))
       AS x(code, version, version_source)
  JOIN public.documents_circuits c ON c.modele_code = x.code AND c.modele_version = x.version_source AND c.actif
 WHERE EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = x.code AND m.version = x.version)
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- =====================================================================
-- 2. Postes : impression depuis le poste (FCS, FPR)
-- =====================================================================
-- Une fiche active par poste et par type ; reimpression = copie identifiee.
-- L'agent destinataire est le chef de poste (responsable du poste) sauf
-- autre nom donne.
CREATE OR REPLACE FUNCTION public.imprimer_fiche_poste(
  p_type text, p_poste_id uuid, p_agent text DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  p public.postes; v_id uuid; v_numero text; v_creee boolean := false; v_copie integer;
  v_agent text := nullif(btrim(coalesce(p_agent, '')), ''); v_profil uuid;
BEGIN
  IF p_type IS NULL OR p_type NOT IN ('cloture_poste', 'presence_poste') THEN
    RAISE EXCEPTION 'Fiche de poste attendue : cloture (FCS) ou presence (FPR)' USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(public.fiche_module(p_type)) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis sur %', public.fiche_module(p_type) USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fiches_catalogue c WHERE c.code = public.fiche_code(p_type) AND c.active) THEN
    RAISE EXCEPTION 'Fiche % hors catalogue actif', public.fiche_code(p_type) USING ERRCODE = '22023';
  END IF;
  SELECT * INTO p FROM public.postes WHERE id = p_poste_id;
  IF NOT FOUND OR NOT public.site_permis(p.site_id) THEN
    RAISE EXCEPTION 'Poste introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.fiche_poste.' || p_type || '.' || p.id::text));
  SELECT f.id, f.numero INTO v_id, v_numero FROM public.fiches_terrain f
   WHERE f.type = p_type AND f.poste_id = p.id AND f.etat NOT IN ('annulee', 'validee', 'archivee')
   ORDER BY f.numero LIMIT 1;
  IF v_id IS NULL THEN
    IF p.statut NOT IN ('planifie', 'ouvert', 'en_cours') THEN
      RAISE EXCEPTION 'Poste % : une fiche de poste ne s''imprime que pour un poste planifie, ouvert ou en cours', p.statut
        USING ERRCODE = '22023';
    END IF;
    IF v_agent IS NULL AND p.responsable_id IS NOT NULL THEN
      SELECT nullif(btrim(coalesce(pr.full_name, '')), '') INTO v_agent FROM public.profiles pr WHERE pr.id = p.responsable_id;
      v_profil := p.responsable_id;
    END IF;
    v_numero := public.fiche_numero_suivant(p_type, p.date_poste);
    -- Journal de creation : declencheur fiches_terrain_creation_journal.
    INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, shift_id, poste_id, agent, agent_profile_id, origine, etat)
    VALUES (v_numero, p_type, p.date_poste, p.site_id, p.shift_id, p.id, v_agent, v_profil, 'preparation', 'preparee')
    RETURNING id INTO v_id;
    v_creee := true;
  END IF;
  v_copie := public.tracer_impression_fiche(v_id, v_agent, NULL, 'poste', p.id, p_motif);
  RETURN jsonb_build_object('fiche_id', v_id, 'numero', v_numero, 'exemplaire', v_copie, 'creee', v_creee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.imprimer_fiche_poste(text, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.imprimer_fiche_poste(text, uuid, text, text) TO authenticated;

-- =====================================================================
-- 3. Achats : demandes d'approvisionnement (FDEM)
-- =====================================================================
CREATE SEQUENCE IF NOT EXISTS public.demandes_approvisionnement_numero_seq;
REVOKE ALL ON SEQUENCE public.demandes_approvisionnement_numero_seq FROM PUBLIC, anon, authenticated;
GRANT ALL ON SEQUENCE public.demandes_approvisionnement_numero_seq TO service_role;

CREATE TABLE IF NOT EXISTS public.demandes_approvisionnement (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  numero text NOT NULL UNIQUE,
  site_id uuid NOT NULL REFERENCES public.sites(id),
  fiche_id uuid REFERENCES public.fiches_terrain(id),
  fiche_rang integer,
  stock_item_id uuid REFERENCES public.stock_items(id),
  designation text NOT NULL CHECK (btrim(designation) <> ''),
  quantite numeric NOT NULL CHECK (quantite > 0),
  unite text,
  vehicle_id uuid REFERENCES public.vehicles(id),
  service_demandeur text,
  demandeur text,
  besoin text NOT NULL CHECK (btrim(besoin) <> ''),
  delai text,
  statut text NOT NULL DEFAULT 'a_traiter' CHECK (statut IN ('a_traiter', 'commandee', 'servie_stock', 'refusee')),
  purchase_order_id uuid REFERENCES public.purchase_orders(id),
  motif_traitement text,
  enregistre_par uuid REFERENCES auth.users(id),
  enregistre_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  traite_par uuid REFERENCES auth.users(id),
  traite_le timestamptz,
  UNIQUE (fiche_id, fiche_rang),
  CHECK (statut <> 'commandee' OR purchase_order_id IS NOT NULL),
  CHECK (statut NOT IN ('servie_stock', 'refusee') OR nullif(btrim(coalesce(motif_traitement, '')), '') IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_demandes_approvisionnement_statut ON public.demandes_approvisionnement (statut, site_id);

CREATE TABLE IF NOT EXISTS public.demandes_approvisionnement_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  demande_id uuid NOT NULL REFERENCES public.demandes_approvisionnement(id),
  action text NOT NULL,
  statut_avant text,
  statut_apres text NOT NULL,
  motif text,
  donnees jsonb NOT NULL DEFAULT '{}'::jsonb,
  auteur uuid REFERENCES auth.users(id),
  survenu_le timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS idx_demandes_approvisionnement_journal ON public.demandes_approvisionnement_journal (demande_id, survenu_le);

-- Jamais de suppression ; le journal est immuable.
CREATE OR REPLACE FUNCTION public.garde_demandes_approvisionnement()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Une demande d''approvisionnement ne se supprime pas : la refuser avec un motif' USING ERRCODE = '42501';
  END IF;
  IF TG_TABLE_NAME = 'demandes_approvisionnement_journal' THEN
    RAISE EXCEPTION 'Journal des demandes immuable' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_demandes_approvisionnement() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_demandes_approvisionnement ON public.demandes_approvisionnement;
CREATE TRIGGER garde_demandes_approvisionnement BEFORE DELETE ON public.demandes_approvisionnement
  FOR EACH ROW EXECUTE FUNCTION public.garde_demandes_approvisionnement();
DROP TRIGGER IF EXISTS garde_demandes_approvisionnement_journal ON public.demandes_approvisionnement_journal;
CREATE TRIGGER garde_demandes_approvisionnement_journal BEFORE UPDATE OR DELETE ON public.demandes_approvisionnement_journal
  FOR EACH ROW EXECUTE FUNCTION public.garde_demandes_approvisionnement();

ALTER TABLE public.demandes_approvisionnement ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.demandes_approvisionnement_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.demandes_approvisionnement, public.demandes_approvisionnement_journal FROM anon, authenticated;
GRANT SELECT ON public.demandes_approvisionnement, public.demandes_approvisionnement_journal TO authenticated;
GRANT ALL ON public.demandes_approvisionnement, public.demandes_approvisionnement_journal TO service_role;
DROP POLICY IF EXISTS lecture ON public.demandes_approvisionnement;
CREATE POLICY lecture ON public.demandes_approvisionnement FOR SELECT TO authenticated
  USING (public.is_admin() OR ((public.has_module_view('purchases') OR public.has_module_view('stock')) AND public.site_permis(site_id)));
DROP POLICY IF EXISTS lecture ON public.demandes_approvisionnement_journal;
CREATE POLICY lecture ON public.demandes_approvisionnement_journal FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.demandes_approvisionnement d WHERE d.id = demande_id));

-- Enregistrement d'une demande : appele a la validation d'une FDEM seulement
-- (rien ne compte avant la validation, D-138) ; idempotent par ligne de fiche.
CREATE OR REPLACE FUNCTION public.enregistrer_demande_approvisionnement(
  p_site uuid, p_designation text, p_quantite numeric, p_besoin text, p_article uuid DEFAULT NULL, p_unite text DEFAULT NULL,
  p_vehicle_id uuid DEFAULT NULL, p_service text DEFAULT NULL, p_demandeur text DEFAULT NULL, p_delai text DEFAULT NULL,
  p_fiche_id uuid DEFAULT NULL, p_fiche_rang integer DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid; v_numero text;
BEGIN
  IF NOT (public.has_module_write('purchases') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les achats requis' USING ERRCODE = '42501';
  END IF;
  IF p_site IS NULL OR NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  IF p_vehicle_id IS NOT NULL AND NOT public.vehicule_permis(p_vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501';
  END IF;
  IF nullif(btrim(coalesce(p_designation, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Article ou designation requis' USING ERRCODE = '22023';
  END IF;
  IF p_quantite IS NULL OR p_quantite <= 0 THEN
    RAISE EXCEPTION 'Quantite positive requise' USING ERRCODE = '22023';
  END IF;
  IF nullif(btrim(coalesce(p_besoin, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Besoin ou motif de la demande requis' USING ERRCODE = '22023';
  END IF;
  IF p_fiche_id IS NOT NULL THEN
    SELECT id INTO v_id FROM public.demandes_approvisionnement WHERE fiche_id = p_fiche_id AND fiche_rang = p_fiche_rang;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;
  v_numero := 'DA-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.demandes_approvisionnement_numero_seq')::text, 5, '0');
  INSERT INTO public.demandes_approvisionnement (numero, site_id, fiche_id, fiche_rang, stock_item_id, designation, quantite, unite,
    vehicle_id, service_demandeur, demandeur, besoin, delai, enregistre_par)
  VALUES (v_numero, p_site, p_fiche_id, p_fiche_rang, p_article, btrim(p_designation), p_quantite, nullif(btrim(coalesce(p_unite, '')), ''),
    p_vehicle_id, nullif(btrim(coalesce(p_service, '')), ''), nullif(btrim(coalesce(p_demandeur, '')), ''), btrim(p_besoin),
    nullif(btrim(coalesce(p_delai, '')), ''), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.demandes_approvisionnement_journal (demande_id, action, statut_avant, statut_apres, donnees, auteur)
  VALUES (v_id, 'enregistrement', NULL, 'a_traiter', jsonb_build_object('fiche_id', p_fiche_id, 'rang', p_fiche_rang), auth.uid());
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_demande_approvisionnement(uuid, text, numeric, text, uuid, text, uuid, text, text, text, uuid, integer)
  FROM PUBLIC, anon, authenticated;

-- Traitement par l'acheteur : rattachee a un bon de commande (commandee),
-- servie par le stock ou refusee (motif) ; une seule decision.
CREATE OR REPLACE FUNCTION public.traiter_demande_approvisionnement(
  p_id uuid, p_decision text, p_bon_commande uuid DEFAULT NULL, p_motif text DEFAULT NULL
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.demandes_approvisionnement; po public.purchase_orders; v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  IF NOT (public.has_module_write('purchases') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les achats requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.demandes_approvisionnement WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(d.site_id) THEN
    RAISE EXCEPTION 'Demande introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF d.statut <> 'a_traiter' THEN
    RAISE EXCEPTION 'Demande % deja traitee (%)', d.numero, d.statut USING ERRCODE = '22023';
  END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('commandee', 'servie_stock', 'refusee') THEN
    RAISE EXCEPTION 'Decision attendue : commandee, servie_stock ou refusee' USING ERRCODE = '22023';
  END IF;
  IF p_decision = 'commandee' THEN
    IF p_bon_commande IS NULL THEN
      RAISE EXCEPTION 'Bon de commande requis pour une demande commandee' USING ERRCODE = '22023';
    END IF;
    po := public.bon_commande_ecrivable(p_bon_commande, 'purchases');
    IF po.status = 'cancelled' THEN
      RAISE EXCEPTION 'Bon de commande % annule', po.po_number USING ERRCODE = '22023';
    END IF;
  ELSIF v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif requis' USING ERRCODE = '22023';
  END IF;
  UPDATE public.demandes_approvisionnement
     SET statut = p_decision, purchase_order_id = CASE WHEN p_decision = 'commandee' THEN p_bon_commande END,
         motif_traitement = v_motif, traite_par = auth.uid(), traite_le = clock_timestamp()
   WHERE id = d.id;
  INSERT INTO public.demandes_approvisionnement_journal (demande_id, action, statut_avant, statut_apres, motif, donnees, auteur)
  VALUES (d.id, 'traitement', d.statut, p_decision, v_motif,
          jsonb_build_object('bon_commande', CASE WHEN p_decision = 'commandee' THEN po.po_number END), auth.uid());
  RETURN p_decision;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.traiter_demande_approvisionnement(uuid, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.traiter_demande_approvisionnement(uuid, text, uuid, text) TO authenticated;

-- =====================================================================
-- 4. Stocks : retours en stock (FRS)
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.retours_stock (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sortie_id uuid NOT NULL REFERENCES public.stock_movements(id),
  stock_item_id uuid NOT NULL REFERENCES public.stock_items(id),
  quantite integer NOT NULL CHECK (quantite > 0),
  etat text NOT NULL CHECK (etat IN ('reutilisable', 'hors_usage')),
  warehouse_id uuid REFERENCES public.warehouses(id),
  mouvement_id uuid UNIQUE REFERENCES public.stock_movements(id),
  fiche_id uuid REFERENCES public.fiches_terrain(id),
  fiche_rang integer,
  reference text,
  note text,
  enregistre_par uuid REFERENCES auth.users(id),
  enregistre_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (fiche_id, fiche_rang),
  -- Un article reutilisable rentre au registre ; hors d'usage, jamais.
  CHECK ((etat = 'reutilisable') = (mouvement_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_retours_stock_sortie ON public.retours_stock (sortie_id);

CREATE OR REPLACE FUNCTION public.garde_retours_stock()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'Retour en stock immuable : une erreur se corrige par annulation du mouvement au registre' USING ERRCODE = '42501';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_retours_stock() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_retours_stock ON public.retours_stock;
CREATE TRIGGER garde_retours_stock BEFORE UPDATE OR DELETE ON public.retours_stock
  FOR EACH ROW EXECUTE FUNCTION public.garde_retours_stock();

ALTER TABLE public.retours_stock ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.retours_stock FROM anon, authenticated;
GRANT SELECT ON public.retours_stock TO authenticated;
GRANT ALL ON public.retours_stock TO service_role;
DROP POLICY IF EXISTS lecture ON public.retours_stock;
CREATE POLICY lecture ON public.retours_stock FOR SELECT TO authenticated
  USING (public.is_admin() OR (public.has_module_view('stock') AND EXISTS (
    SELECT 1 FROM public.stock_movements m JOIN public.warehouses w ON w.id = m.from_warehouse_id
     WHERE m.id = sortie_id AND public.site_permis(w.site_id))));

-- Retour d'un article sorti : rattache a sa sortie, jamais au-dela de la
-- quantite sortie (retours deja faits deduits) ; reutilisable : retour au
-- registre par mouvement_stock (meme engin, ordre de travail encore ouvert,
-- prix de la sortie s'il existe) ; hors d'usage : trace sans mouvement.
-- Appele a la validation d'une FRS seulement ; idempotent par ligne de fiche.
CREATE OR REPLACE FUNCTION public.enregistrer_retour_stock(
  p_sortie uuid, p_quantite integer, p_etat text, p_depot uuid DEFAULT NULL, p_date timestamptz DEFAULT now(),
  p_lots jsonb DEFAULT NULL, p_reference text DEFAULT NULL, p_note text DEFAULT NULL,
  p_fiche_id uuid DEFAULT NULL, p_fiche_rang integer DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE s public.stock_movements; v_rendu integer; v_mvt uuid; v_id uuid; v_ordre uuid;
BEGIN
  IF NOT public.has_module_write('stock') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les stocks requis' USING ERRCODE = '42501';
  END IF;
  IF p_etat IS NULL OR p_etat NOT IN ('reutilisable', 'hors_usage') THEN
    RAISE EXCEPTION 'Etat de l''article requis : reutilisable ou hors d''usage' USING ERRCODE = '22023';
  END IF;
  IF p_quantite IS NULL OR p_quantite <= 0 THEN
    RAISE EXCEPTION 'Quantite positive requise' USING ERRCODE = '22023';
  END IF;
  IF p_fiche_id IS NOT NULL THEN
    SELECT id INTO v_id FROM public.retours_stock WHERE fiche_id = p_fiche_id AND fiche_rang = p_fiche_rang;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.retour_stock.' || coalesce(p_sortie::text, '')));
  SELECT * INTO s FROM public.stock_movements WHERE id = p_sortie;
  IF NOT FOUND OR s.movement_type <> 'exit' THEN
    RAISE EXCEPTION 'Sortie de stock d''origine introuvable' USING ERRCODE = '22023';
  END IF;
  PERFORM public.depot_ecrivable(s.from_warehouse_id);
  IF EXISTS (SELECT 1 FROM public.stock_movements a WHERE a.annule_mouvement_id = s.id) THEN
    RAISE EXCEPTION 'Sortie % annulee : aucun retour possible', s.movement_number USING ERRCODE = '22023';
  END IF;
  SELECT coalesce(sum(r.quantite), 0) INTO v_rendu FROM public.retours_stock r WHERE r.sortie_id = s.id;
  IF v_rendu + p_quantite > s.quantity THEN
    RAISE EXCEPTION 'Retour superieur a la sortie % : % sorti(s), % deja rendu(s), % de plus refuse(s)',
      s.movement_number, s.quantity, v_rendu, p_quantite USING ERRCODE = '22023';
  END IF;
  IF p_etat = 'reutilisable' THEN
    IF p_depot IS NULL THEN
      RAISE EXCEPTION 'Magasin de retour requis pour un article reutilisable' USING ERRCODE = '22023';
    END IF;
    SELECT o.id INTO v_ordre FROM public.maintenance_orders o
     WHERE o.id = s.maintenance_order_id AND o.status::text IN ('open', 'in_progress');
    v_mvt := public.mouvement_stock(s.stock_item_id, 'return', p_quantite, NULL, p_depot, coalesce(p_date, now()), s.unit_price,
      coalesce(nullif(btrim(coalesce(p_reference, '')), ''), s.reference_piece), s.vehicle_id, v_ordre,
      concat_ws(' · ', 'Retour de ' || s.movement_number, nullif(btrim(coalesce(p_note, '')), '')), p_lots, NULL);
  ELSIF p_depot IS NOT NULL THEN
    PERFORM public.depot_ecrivable(p_depot);
  END IF;
  INSERT INTO public.retours_stock (sortie_id, stock_item_id, quantite, etat, warehouse_id, mouvement_id, fiche_id, fiche_rang,
    reference, note, enregistre_par)
  VALUES (s.id, s.stock_item_id, p_quantite, p_etat, p_depot, v_mvt, p_fiche_id, p_fiche_rang,
    nullif(btrim(coalesce(p_reference, '')), ''), nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_retour_stock(uuid, integer, text, uuid, timestamptz, jsonb, text, text, uuid, integer)
  FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 5. Fonctions de ligne (appelees a la validation seulement)
-- =====================================================================
-- FCS : cloture du poste de la fiche par cloturer_shift (motif des voyages
-- non termines, D-087) puis cloturer_poste ; le rapport du poste reprend
-- evenements, engins immobilises et passation lus sur la feuille.
CREATE OR REPLACE FUNCTION public.fiche_ligne_cloture_poste(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_poste uuid := coalesce(nullif(l ->> 'poste_id', '')::uuid, p_fiche.poste_id); v_rapport text;
BEGIN
  IF v_poste IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans poste : imprimer la fiche de cloture depuis le poste', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  v_rapport := nullif(concat_ws(E'\n',
    'Evenements du poste : ' || public.fiche_val_texte(l, 'evenements'),
    'Engins immobilises : ' || public.fiche_val_texte(l, 'engins_immobilises'),
    public.fiche_val_texte(l, 'rapport'),
    'Passation : ' || nullif(concat_ws(' a ', public.fiche_val_texte(l, 'chef_sortant'), public.fiche_val_texte(l, 'chef_entrant')), ''),
    'Fiche ' || p_fiche.numero), '');
  PERFORM public.cloturer_shift(v_poste, public.fiche_val_texte(l, 'consignes_sortie'), v_rapport,
    public.fiche_val_texte(l, 'motif_voyages_non_termines'), NULL);
  RETURN v_poste;
END;
$$;

-- FPR : une personne par ligne. Chauffeur reconnu : membre de l'equipe du
-- poste (affecte s'il est present et manque a l'equipe), presence pointee
-- par pointer_presence, retard compte depuis l'heure de debut du shift.
-- Autre personnel : la presence reste sur la fiche validee.
CREATE OR REPLACE FUNCTION public.fiche_ligne_presence_poste(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  p public.postes; v_driver uuid; v_membre uuid; v_arrivee timestamptz; v_debut time; v_min integer; v_retard integer;
  v_absent boolean := coalesce(public.fiche_val_bool(l, 'absent'), false);
BEGIN
  IF p_fiche.poste_id IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans poste : imprimer la feuille de presence depuis le poste', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  -- Droit, perimetre et etat du poste (ouvert ou en cours), pour toute ligne.
  p := public.poste_ecrivable(p_fiche.poste_id, 'trips', 'ouvert');
  v_arrivee := public.fiche_val_instant(p_fiche.date_fiche, l, 'arrivee');
  IF v_absent AND v_arrivee IS NOT NULL THEN
    RAISE EXCEPTION '« % » marque absent avec une heure d''arrivee : renvoyer a corriger', l ->> 'nom' USING ERRCODE = '22023';
  END IF;
  IF NOT v_absent AND v_arrivee IS NULL THEN
    RAISE EXCEPTION '« % » : ni heure d''arrivee ni absence', l ->> 'nom' USING ERRCODE = '22023';
  END IF;
  v_driver := public.fiche_val_chauffeur(p_fiche, l, 'nom');
  IF v_driver IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT e.id INTO v_membre FROM public.postes_equipe e
   WHERE e.poste_id = p.id AND e.driver_id = v_driver ORDER BY (e.vehicle_id IS NULL) DESC LIMIT 1;
  IF v_membre IS NULL THEN
    IF v_absent THEN RETURN NULL; END IF;
    v_membre := public.affecter_au_poste(p.id, v_driver, NULL);
  END IF;
  IF NOT v_absent THEN
    SELECT w.start_time INTO v_debut FROM public.work_shifts w WHERE w.id = p.shift_id;
    IF v_debut IS NOT NULL THEN
      v_min := ((floor(extract(epoch FROM ((v_arrivee AT TIME ZONE 'UTC')::time - v_debut)) / 60)::integer % 1440) + 1440) % 1440;
      v_retard := CASE WHEN v_min BETWEEN 1 AND 720 THEN v_min ELSE 0 END;
    END IF;
  END IF;
  PERFORM public.pointer_presence(v_membre, NOT v_absent, v_retard,
    CASE WHEN v_absent THEN public.fiche_val_texte(l, 'motif_absence') END);
  RETURN v_membre;
END;
$$;

-- FDEM : une demande d'approvisionnement par ligne.
CREATE OR REPLACE FUNCTION public.fiche_ligne_demande_approvisionnement(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_texte text := public.fiche_val_texte(l, 'article');
BEGIN
  RETURN public.enregistrer_demande_approvisionnement(p_fiche.site_id, v_texte, public.fiche_val_num(l, 'quantite'),
    public.fiche_val_texte(l, 'besoin'), CASE WHEN v_texte IS NOT NULL THEN public.fiche_article_lu(v_texte) END,
    public.fiche_val_texte(l, 'unite'),
    CASE WHEN public.fiche_val_texte(l, 'engin') IS NOT NULL OR nullif(l ->> 'vehicle_id', '') IS NOT NULL
         THEN public.fiche_val_engin(p_fiche, l) END,
    public.fiche_entete_texte(p_fiche, 'service_demandeur'), public.fiche_entete_texte(p_fiche, 'demandeur'),
    public.fiche_val_texte(l, 'delai'), p_fiche.id, public.fiche_rang_ligne(p_fiche.id, l));
END;
$$;

-- FRE : une reception du bon de commande pour toute la fiche
-- (receptionner_bon_commande) ; la premiere ligne appliquee porte la
-- reception, les suivantes la reprennent.
CREATE OR REPLACE FUNCTION public.fiche_ligne_entree_magasin(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_deja uuid; po public.purchase_orders; v_bc text := public.fiche_entete_texte(p_fiche, 'bon_commande');
  v_lignes jsonb := '[]'::jsonb; g record; i public.purchase_order_items; v_n integer; v_recue integer; v_refusee integer;
  v_lots jsonb; v_vus uuid[] := '{}';
BEGIN
  SELECT x.objet_id INTO v_deja FROM public.fiches_lignes_generiques x
   WHERE x.fiche_id = p_fiche.id AND x.appliquee_le IS NOT NULL AND x.objet_id IS NOT NULL LIMIT 1;
  IF v_deja IS NOT NULL THEN RETURN v_deja; END IF;
  IF v_bc IS NULL THEN
    RAISE EXCEPTION 'Numero du bon de commande non renseigne sur la fiche %', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  SELECT * INTO po FROM public.purchase_orders WHERE upper(btrim(po_number)) = upper(v_bc);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bon de commande « % » inconnu de SIGTB', v_bc USING ERRCODE = '22023';
  END IF;
  FOR g IN SELECT x.rang, x.donnees FROM public.fiches_lignes_generiques x
            WHERE x.fiche_id = p_fiche.id AND x.appliquee_le IS NULL ORDER BY x.rang LOOP
    SELECT count(*) INTO v_n FROM public.fiche_lignes_bon_lues(po.id, public.fiche_val_texte(g.donnees, 'article'));
    IF v_n = 0 THEN
      RAISE EXCEPTION 'Ligne % : article « % » absent du bon %', g.rang, g.donnees ->> 'article', po.po_number USING ERRCODE = '22023';
    ELSIF v_n > 1 THEN
      RAISE EXCEPTION 'Ligne % : plusieurs lignes du bon % correspondent a « % » : ecrire le code de l''article', g.rang,
        po.po_number, g.donnees ->> 'article' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO i FROM public.fiche_lignes_bon_lues(po.id, public.fiche_val_texte(g.donnees, 'article'));
    IF i.id = ANY (v_vus) THEN
      RAISE EXCEPTION 'Ligne % : ligne du bon « % » deja portee sur la fiche', g.rang, i.item_description USING ERRCODE = '22023';
    END IF;
    v_vus := v_vus || i.id;
    v_recue := coalesce(public.fiche_val_num(g.donnees, 'recue'), 0)::integer;
    v_refusee := coalesce(public.fiche_val_num(g.donnees, 'refusee'), 0)::integer;
    v_lots := public.fiche_lots_lus(public.fiche_val_texte(g.donnees, 'lots'), v_recue);
    v_lignes := v_lignes || jsonb_build_array(
      jsonb_build_object('ligne', i.id, 'recue', v_recue, 'refusee', v_refusee, 'motif_refus', public.fiche_val_texte(g.donnees, 'motif_refus'))
      || CASE WHEN i.pneu_marque IS NOT NULL THEN
                jsonb_build_object('pneus', (SELECT jsonb_agg(jsonb_build_object('numero', e ->> 'code')) FROM jsonb_array_elements(coalesce(v_lots, '[]'::jsonb)) e))
              WHEN v_lots IS NOT NULL THEN jsonb_build_object('lots', v_lots)
              ELSE '{}'::jsonb END);
  END LOOP;
  RETURN public.receptionner_bon_commande(po.id, v_lignes, public.fiche_entete_texte(p_fiche, 'bon_livraison'),
    LEAST(now(), p_fiche.date_fiche::timestamptz), 'Fiche ' || p_fiche.numero);
END;
$$;

-- FST : sortie du magasin de la fiche (mouvement_stock).
CREATE OR REPLACE FUNCTION public.fiche_ligne_sortie_magasin(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_depot uuid := public.fiche_val_depot(p_fiche, 'magasin'); v_article uuid := public.fiche_val_article(l);
  v_q integer := public.fiche_val_quantite(l, 'quantite'); v_rang integer := public.fiche_rang_ligne(p_fiche.id, l);
  v_ot text := public.fiche_val_texte(l, 'ordre_travail'); v_res_txt text := public.fiche_val_texte(l, 'reservation');
  v_ordre uuid; v_res uuid;
BEGIN
  IF v_ot IS NOT NULL THEN
    SELECT o.id INTO v_ordre FROM public.maintenance_orders o WHERE upper(btrim(o.work_order_number)) = upper(v_ot);
    IF v_ordre IS NULL THEN
      RAISE EXCEPTION 'Ordre de travail « % » inconnu de SIGTB', v_ot USING ERRCODE = '22023';
    END IF;
  END IF;
  IF v_res_txt IS NOT NULL THEN
    SELECT r.id INTO v_res FROM public.reservations_stock r WHERE upper(btrim(r.numero)) = upper(v_res_txt);
    IF v_res IS NULL THEN
      RAISE EXCEPTION 'Reservation « % » inconnue de SIGTB', v_res_txt USING ERRCODE = '22023';
    END IF;
  END IF;
  RETURN public.mouvement_stock(v_article, 'exit', v_q, v_depot, NULL,
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'heure'), p_fiche.date_fiche::timestamptz), NULL,
    p_fiche.numero || '-' || lpad(v_rang::text, 2, '0'),
    CASE WHEN public.fiche_val_texte(l, 'engin') IS NOT NULL OR nullif(l ->> 'vehicle_id', '') IS NOT NULL
         THEN public.fiche_val_engin(p_fiche, l) END,
    v_ordre,
    concat_ws(' · ', 'Fiche ' || p_fiche.numero || ' ligne ' || v_rang, 'remis a ' || public.fiche_val_texte(l, 'beneficiaire')),
    public.fiche_lots_lus(public.fiche_val_texte(l, 'lots'), v_q), v_res);
END;
$$;

-- FRS : retour rattache a la sortie d'origine (enregistrer_retour_stock).
CREATE OR REPLACE FUNCTION public.fiche_ligne_retour_stock(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_article uuid := public.fiche_val_article(l); v_q integer := public.fiche_val_quantite(l, 'quantite');
  v_etat text := lower(public.fiche_val_texte(l, 'etat')); v_rang integer := public.fiche_rang_ligne(p_fiche.id, l);
  v_sortie uuid; v_depot uuid;
BEGIN
  v_sortie := public.fiche_sortie_origine_lue(v_article, public.fiche_val_texte(l, 'sortie_origine'));
  IF v_sortie IS NULL THEN
    RAISE EXCEPTION 'Sortie d''origine « % » introuvable ou ambigue pour cet article', coalesce(l ->> 'sortie_origine', '')
      USING ERRCODE = '22023';
  END IF;
  IF v_etat = 'reutilisable' OR public.fiche_entete_texte(p_fiche, 'magasin') IS NOT NULL THEN
    v_depot := public.fiche_val_depot(p_fiche, 'magasin');
  END IF;
  RETURN public.enregistrer_retour_stock(v_sortie, v_q, v_etat, v_depot,
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'heure'), p_fiche.date_fiche::timestamptz),
    public.fiche_lots_lus(public.fiche_val_texte(l, 'lots'), v_q), p_fiche.numero || '-' || lpad(v_rang::text, 2, '0'),
    concat_ws(' · ', 'Fiche ' || p_fiche.numero || ' ligne ' || v_rang, 'rapporte par ' || public.fiche_val_texte(l, 'rapporte_par')),
    p_fiche.id, v_rang);
END;
$$;

-- FTR : transfert du magasin expediteur vers le magasin destinataire.
CREATE OR REPLACE FUNCTION public.fiche_ligne_transfert_magasin(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_source uuid := public.fiche_val_depot(p_fiche, 'magasin_source');
  v_destination uuid := public.fiche_val_depot(p_fiche, 'magasin_destination');
  v_article uuid := public.fiche_val_article(l); v_q integer := public.fiche_val_quantite(l, 'quantite');
  v_rang integer := public.fiche_rang_ligne(p_fiche.id, l);
BEGIN
  RETURN public.mouvement_stock(v_article, 'transfer', v_q, v_source, v_destination, p_fiche.date_fiche::timestamptz, NULL,
    p_fiche.numero || '-' || lpad(v_rang::text, 2, '0'), NULL, NULL,
    concat_ws(' · ', 'Fiche ' || p_fiche.numero || ' ligne ' || v_rang, public.fiche_val_texte(l, 'observation')),
    public.fiche_lots_lus(public.fiche_val_texte(l, 'lots'), v_q), NULL);
END;
$$;

-- FINV : comptage d'un article (ou d'un lot) dans le magasin de la fiche ;
-- l'ajustement porte l'observation, sinon la reference du comptage. Le
-- branchement carburant de D-170 est conserve (cuve : FJC).
CREATE OR REPLACE FUNCTION public.fiche_ligne_inventaire(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_depot uuid; v_article uuid; a public.stock_items; v_q integer; v_ecart integer; v_id uuid; v_motif text;
BEGIN
  IF l ? 'stockage_id' THEN
    RETURN public.saisir_inventaire_carburant((l ->> 'stockage_id')::uuid,
      coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'date'), p_fiche.date_fiche::timestamptz),
      public.fiche_val_num(l, 'volume_mesure'), coalesce(public.fiche_val_texte(l, 'methode'), 'jauge'), l ->> 'note');
  END IF;
  v_depot := public.fiche_val_depot(p_fiche, 'magasin');
  v_article := public.fiche_val_article(l);
  v_q := public.fiche_val_quantite(l, 'quantite_comptee', true);
  v_motif := coalesce(public.fiche_val_texte(l, 'observation'),
    'Comptage de la fiche ' || p_fiche.numero || ' du ' || to_char(p_fiche.date_fiche, 'DD/MM/YYYY'));
  SELECT * INTO a FROM public.stock_items WHERE id = v_article;
  IF a.suivi = 'aucun' THEN
    v_ecart := public.inventorier_stock(v_article, v_depot, v_q, v_motif);
  ELSE
    IF public.fiche_val_texte(l, 'lot') IS NULL THEN
      RAISE EXCEPTION 'Article % suivi par lot ou numero de serie : une ligne par lot', a.item_code USING ERRCODE = '22023';
    END IF;
    v_ecart := public.inventorier_lot_stock(v_article, v_depot, public.fiche_val_texte(l, 'lot'), v_q, v_motif);
  END IF;
  IF coalesce(v_ecart, 0) = 0 THEN
    RETURN NULL;
  END IF;
  SELECT m.id INTO v_id FROM public.stock_movements m
   WHERE m.stock_item_id = v_article AND m.movement_type = 'adjustment' AND m.to_warehouse_id = v_depot
   ORDER BY m.enregistre_le DESC LIMIT 1;
  RETURN v_id;
END;
$$;

-- =====================================================================
-- 6. Controles propres aux types (ecarts signales, jamais corriges)
-- =====================================================================
-- FCS : poste, presence de l'equipe, voyages non termines, immobilisations, signatures.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_cloture_poste(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE f public.fiches_terrain; p public.postes; l jsonb; n integer; v_objet text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT x.donnees INTO l FROM public.fiches_lignes_generiques x WHERE x.fiche_id = f.id ORDER BY x.rang LIMIT 1;
  l := coalesce(l, '{}'::jsonb);
  IF f.poste_id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_poste', 'alerte', 'Fiche sans poste : la cloture sera refusee (imprimer depuis le poste)',
      f.numero, NULL, NULL);
    RETURN;
  END IF;
  SELECT * INTO p FROM public.postes WHERE id = f.poste_id;
  v_objet := 'poste du ' || to_char(p.date_poste, 'DD/MM/YYYY');
  IF p.statut NOT IN ('ouvert', 'en_cours') THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('poste_non_ouvert', 'alerte', 'Poste non ouvert ou deja clos : la cloture sera refusee',
      v_objet, 'ouvert', p.statut);
  END IF;
  SELECT count(*) INTO n FROM public.postes_equipe e WHERE e.poste_id = p.id AND e.present IS NULL;
  IF n > 0 THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('presence_non_pointee', 'alerte',
      'Membre(s) de l''equipe sans presence pointee : valider d''abord la feuille de presence (FPR)', v_objet, '0', n::text);
  END IF;
  n := public.voyages_non_termines_poste(p.id);
  IF n > 0 AND public.fiche_val_texte(l, 'motif_voyages_non_termines') IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('voyages_non_termines', 'alerte',
      'Voyage(s) non termine(s) sans motif sur la fiche : la cloture sera refusee', v_objet, '0', n::text);
  ELSIF n > 0 THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('voyages_non_termines_motives', 'info', 'Voyage(s) non termine(s), motif porte sur la fiche',
      v_objet, '0', n::text);
  END IF;
  SELECT count(*) INTO n FROM public.immobilisations im JOIN public.vehicles v ON v.id = im.vehicle_id
   WHERE im.statut = 'ouverte' AND v.site_id = p.site_id;
  IF n > 0 AND public.fiche_val_texte(l, 'engins_immobilises') IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisations_non_citees', 'info',
      'Engin(s) immobilise(s) dans SIGTB sur le site, aucun cite sur la fiche', v_objet, n::text, NULL);
  END IF;
  IF NOT coalesce(public.fiche_val_bool(l, 'chef_sortant_signe'), false) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('signature_absente', 'info', 'Signature du chef de poste sortant non relevee', v_objet, NULL, NULL);
  END IF;
  IF NOT coalesce(public.fiche_val_bool(l, 'chef_entrant_signe'), false) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('passation_non_signee', 'info', 'Passation non signee par le chef de poste entrant', v_objet, NULL, NULL);
  END IF;
END;
$$;

-- FPR : coherence de chaque ligne, chauffeurs reconnus, equipe absente de la feuille.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_presence_poste(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; p public.postes; x public.fiches_lignes_generiques; v_objet text; v_absent boolean; v_arrivee boolean;
  v_driver uuid; v_vus uuid[] := '{}'; e record;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  IF f.poste_id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_poste', 'alerte', 'Fiche sans poste : la presence ne pourra pas etre pointee',
      f.numero, NULL, NULL);
    RETURN;
  END IF;
  SELECT * INTO p FROM public.postes WHERE id = f.poste_id;
  IF p.statut NOT IN ('ouvert', 'en_cours') THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('poste_non_ouvert', 'alerte', 'Poste non ouvert ou deja clos : la validation sera refusee',
      'poste du ' || to_char(p.date_poste, 'DD/MM/YYYY'), 'ouvert', p.statut);
  END IF;
  FOR x IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'personne ' || x.rang || coalesce(' (' || public.fiche_val_texte(x.donnees, 'nom') || ')', '');
    v_absent := coalesce(public.fiche_val_bool(x.donnees, 'absent'), false);
    v_arrivee := public.fiche_heure_lisible(x.donnees, 'arrivee');
    IF public.fiche_val_texte(x.donnees, 'arrivee') IS NOT NULL AND NOT v_arrivee THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure d''arrivee illisible (HH:MM)', v_objet, NULL, x.donnees ->> 'arrivee');
    END IF;
    IF public.fiche_val_texte(x.donnees, 'depart') IS NOT NULL AND NOT public.fiche_heure_lisible(x.donnees, 'depart') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure de depart illisible (HH:MM)', v_objet, NULL, x.donnees ->> 'depart');
    END IF;
    IF v_absent AND public.fiche_val_texte(x.donnees, 'arrivee') IS NOT NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('presence_incoherente', 'alerte', 'Marque absent avec une heure d''arrivee', v_objet, NULL, NULL);
    ELSIF NOT v_absent AND public.fiche_val_texte(x.donnees, 'arrivee') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('presence_non_renseignee', 'alerte', 'Ni heure d''arrivee ni absence', v_objet, NULL, NULL);
    END IF;
    IF v_absent AND public.fiche_val_texte(x.donnees, 'motif_absence') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('absence_sans_motif', 'alerte', 'Absence sans motif', v_objet, NULL, NULL);
    END IF;
    IF NOT v_absent AND NOT coalesce(public.fiche_val_bool(x.donnees, 'signature'), false) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('signature_absente', 'info', 'Signature de la personne non relevee', v_objet, NULL, NULL);
    END IF;
    v_driver := public.fiche_val_chauffeur(f, x.donnees, 'nom');
    IF v_driver IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('hors_referentiel', 'info',
        'Personne non reconnue parmi les chauffeurs : presence conservee sur la fiche seulement', v_objet, NULL, NULL);
      CONTINUE;
    END IF;
    IF v_driver = ANY (v_vus) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('personne_en_double', 'alerte', 'Chauffeur porte deux fois sur la feuille', v_objet, NULL, NULL);
    END IF;
    v_vus := v_vus || v_driver;
    IF NOT EXISTS (SELECT 1 FROM public.postes_equipe pe WHERE pe.poste_id = p.id AND pe.driver_id = v_driver) THEN
      IF v_absent THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('absent_hors_equipe', 'info', 'Chauffeur absent, hors equipe du poste : rien a pointer',
          v_objet, NULL, NULL);
      ELSIF EXISTS (SELECT 1 FROM public.postes_equipe pe JOIN public.postes o ON o.id = pe.poste_id
                     WHERE pe.driver_id = v_driver AND o.date_poste = p.date_poste AND o.shift_id = p.shift_id AND o.id <> p.id) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('chauffeur_autre_poste', 'alerte',
          'Chauffeur affecte a un autre poste du meme shift : la validation sera refusee', v_objet, NULL, NULL);
      ELSE
        INSERT INTO pg_temp.ecarts_fiche VALUES ('ajout_equipe', 'info', 'Chauffeur present hors equipe : ajoute a l''equipe a la validation',
          v_objet, NULL, NULL);
      END IF;
    END IF;
  END LOOP;
  FOR e IN SELECT d.name FROM public.postes_equipe pe JOIN public.drivers d ON d.id = pe.driver_id
            WHERE pe.poste_id = p.id AND pe.present IS NULL AND NOT (pe.driver_id = ANY (v_vus)) ORDER BY d.name LOOP
    INSERT INTO pg_temp.ecarts_fiche VALUES ('membre_absent_feuille', 'alerte',
      'Chauffeur de l''equipe absent de la feuille : sa presence restera a pointer (cloture du poste refusee)', e.name, NULL, NULL);
  END LOOP;
END;
$$;

-- FDEM : article hors referentiel, quantite, disponibilite en magasin.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_demande_approvisionnement(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE f public.fiches_terrain; x public.fiches_lignes_generiques; v_objet text; v_article uuid; v_q numeric; v_libre numeric;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  IF public.fiche_entete_texte(f, 'service_demandeur') IS NULL AND public.fiche_entete_texte(f, 'demandeur') IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('demandeur_absent', 'info', 'Ni service ni demandeur portes sur la fiche', f.numero, NULL, NULL);
  END IF;
  FOR x IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'demande ' || x.rang;
    v_q := public.fiche_nombre_controle(x.donnees, 'quantite', v_objet);
    IF v_q IS NOT NULL AND v_q <= 0 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('quantite_invalide', 'alerte', 'Quantite positive requise', v_objet, NULL, v_q::text);
    END IF;
    IF public.fiche_val_texte(x.donnees, 'article') IS NULL THEN CONTINUE; END IF;
    v_article := public.fiche_article_lu(public.fiche_val_texte(x.donnees, 'article'));
    IF v_article IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('article_hors_referentiel', 'info',
        'Article hors referentiel du magasin : demande enregistree en designation libre', v_objet, NULL, x.donnees ->> 'article');
      CONTINUE;
    END IF;
    SELECT sum(d.libre) INTO v_libre FROM public.v_stock_disponibilite d JOIN public.warehouses w ON w.id = d.warehouse_id
     WHERE d.stock_item_id = v_article AND w.site_id = f.site_id;
    IF coalesce(v_libre, 0) > 0 AND v_q IS NOT NULL AND v_libre >= v_q THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('disponible_en_stock', 'info',
        'Article disponible en magasin sur le site : le servir par une sortie de stock (FST) plutot qu''un achat', v_objet,
        v_libre::text, v_q::text);
    END IF;
  END LOOP;
END;
$$;

-- FRE : bon de commande, lignes du bon, quantites, refus, lots et pneus.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_entree_magasin(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; po public.purchase_orders; x public.fiches_lignes_generiques; i public.purchase_order_items;
  v_bc text; v_objet text; v_n integer; v_recue numeric; v_refusee numeric; v_lots jsonb; v_vus uuid[] := '{}'; r record;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  v_bc := public.fiche_entete_texte(f, 'bon_commande');
  IF public.fiche_entete_texte(f, 'bon_livraison') IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('bon_livraison_absent', 'info', 'Numero du bon de livraison non porte', f.numero, NULL, NULL);
  END IF;
  IF v_bc IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('bon_commande_absent', 'alerte', 'Numero du bon de commande non porte : la reception sera refusee',
      f.numero, NULL, NULL);
    RETURN;
  END IF;
  SELECT * INTO po FROM public.purchase_orders WHERE upper(btrim(po_number)) = upper(v_bc);
  IF NOT FOUND THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('bon_commande_inconnu', 'alerte', 'Bon de commande inconnu de SIGTB', f.numero, NULL, v_bc);
    RETURN;
  END IF;
  IF po.status NOT IN ('approved', 'partially_received') THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('bon_non_receptionnable', 'alerte', 'Bon de commande non approuve ou deja solde : reception refusee',
      po.po_number, 'approved', po.status);
  END IF;
  FOR x IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'article ' || x.rang;
    SELECT count(*) INTO v_n FROM public.fiche_lignes_bon_lues(po.id, public.fiche_val_texte(x.donnees, 'article'));
    IF v_n <> 1 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES (CASE WHEN v_n = 0 THEN 'article_hors_bon' ELSE 'article_ambigu' END, 'alerte',
        CASE WHEN v_n = 0 THEN 'Article absent du bon de commande' ELSE 'Plusieurs lignes du bon correspondent : ecrire le code' END,
        v_objet, po.po_number, x.donnees ->> 'article');
      CONTINUE;
    END IF;
    SELECT * INTO i FROM public.fiche_lignes_bon_lues(po.id, public.fiche_val_texte(x.donnees, 'article'));
    IF i.id = ANY (v_vus) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ligne_bon_en_double', 'alerte', 'Ligne du bon portee deux fois', v_objet, NULL, i.item_description);
    END IF;
    v_vus := v_vus || i.id;
    v_recue := coalesce(public.fiche_nombre_controle(x.donnees, 'recue', v_objet), 0);
    v_refusee := coalesce(public.fiche_nombre_controle(x.donnees, 'refusee', v_objet), 0);
    IF v_recue < 0 OR v_refusee < 0 OR v_recue <> trunc(v_recue) OR v_refusee <> trunc(v_refusee) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('quantite_invalide', 'alerte', 'Quantites entieres positives requises', v_objet, NULL,
        v_recue::text || ' / ' || v_refusee::text);
    ELSIF v_recue + v_refusee = 0 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('quantite_absente', 'alerte', 'Ni quantite recue ni quantite refusee', v_objet, NULL, NULL);
    END IF;
    IF coalesce(i.quantity_received, 0) + v_recue > i.quantity THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('depasse_commande', 'alerte', 'Quantite recue superieure au reste a recevoir du bon', v_objet,
        (i.quantity - coalesce(i.quantity_received, 0))::text, v_recue::text);
    END IF;
    IF v_refusee > 0 AND public.fiche_val_texte(x.donnees, 'motif_refus') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('refus_sans_motif', 'alerte', 'Refus sans motif', v_objet, NULL, v_refusee::text);
    END IF;
    v_lots := public.fiche_lots_lus(public.fiche_val_texte(x.donnees, 'lots'), v_recue::integer);
    IF i.pneu_marque IS NOT NULL AND v_recue > 0 AND coalesce(jsonb_array_length(v_lots), 0) <> v_recue THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('numeros_pneus', 'alerte', 'Un numero par pneu recu', v_objet, v_recue::text,
        coalesce(jsonb_array_length(v_lots), 0)::text);
    ELSIF i.stock_item_id IS NOT NULL AND v_recue > 0 AND v_lots IS NULL
          AND EXISTS (SELECT 1 FROM public.stock_items a WHERE a.id = i.stock_item_id AND a.suivi <> 'aucun') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('lots_absents', 'alerte', 'Article suivi par lot ou numero de serie : lots requis', v_objet, NULL, NULL);
    END IF;
  END LOOP;
  FOR r IN SELECT y.item_description, y.quantity - coalesce(y.quantity_received, 0) AS reste FROM public.purchase_order_items y
            WHERE y.purchase_order_id = po.id AND coalesce(y.quantity_received, 0) < y.quantity AND NOT (y.id = ANY (v_vus)) LOOP
    INSERT INTO pg_temp.ecarts_fiche VALUES ('reception_partielle', 'info', 'Ligne du bon non recue sur cette fiche', r.item_description,
      r.reste::text, '0');
  END LOOP;
END;
$$;

-- Controle commun des lignes de magasin : article connu, quantite entiere
-- positive, lots d'un article suivi ; renvoie l'article (NULL si inconnu).
CREATE OR REPLACE FUNCTION public.fiche_controle_ligne_magasin(p_ligne jsonb, p_objet text, p_cle_quantite text, p_cle_lots text,
  p_zero_admis boolean DEFAULT false, OUT article uuid, OUT quantite integer)
LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_q numeric; a public.stock_items;
BEGIN
  v_q := public.fiche_nombre_controle(p_ligne, p_cle_quantite, p_objet);
  IF v_q IS NOT NULL AND (v_q <> trunc(v_q) OR v_q < 0 OR (v_q = 0 AND NOT p_zero_admis)) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('quantite_invalide', 'alerte', 'Quantite entiere positive requise', p_objet, NULL, v_q::text);
  ELSIF v_q IS NOT NULL THEN
    quantite := v_q::integer;
  END IF;
  IF public.fiche_val_texte(p_ligne, 'article') IS NULL THEN RETURN; END IF;
  article := public.fiche_article_lu(public.fiche_val_texte(p_ligne, 'article'));
  IF article IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('article_inconnu', 'alerte', 'Article inconnu du magasin : la validation sera refusee',
      p_objet, NULL, p_ligne ->> 'article');
    RETURN;
  END IF;
  SELECT * INTO a FROM public.stock_items WHERE id = article;
  IF NOT coalesce(a.active, true) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('article_archive', 'alerte', 'Article archive', p_objet, NULL, a.item_code);
  END IF;
  IF a.suivi <> 'aucun' AND public.fiche_val_texte(p_ligne, p_cle_lots) IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('lots_absents', 'alerte', 'Article suivi par lot ou numero de serie : lot requis', p_objet, NULL, a.item_code);
  ELSIF a.suivi = 'aucun' AND public.fiche_val_texte(p_ligne, p_cle_lots) IS NOT NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('lot_inutile', 'alerte', 'Article sans suivi par lot : ne pas porter de lot', p_objet, NULL, a.item_code);
  END IF;
END;
$$;

-- Magasin d'en-tete connu ; NULL et ecart sinon.
CREATE OR REPLACE FUNCTION public.fiche_controle_magasin(p_fiche public.fiches_terrain, p_cle text, p_libelle text)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v text := public.fiche_entete_texte(p_fiche, p_cle); v_id uuid;
BEGIN
  IF v IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('magasin_absent', 'alerte', p_libelle || ' non porte sur la fiche : la validation sera refusee',
      p_fiche.numero, NULL, NULL);
    RETURN NULL;
  END IF;
  v_id := public.fiche_depot_lu(p_fiche.site_id, v);
  IF v_id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('magasin_inconnu', 'alerte', p_libelle || ' inconnu de SIGTB', p_fiche.numero, NULL, v);
  END IF;
  RETURN v_id;
END;
$$;

-- FST : stock libre du magasin, ordre de travail, reservation, imputation, signature.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_sortie_magasin(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; x public.fiches_lignes_generiques; v_depot uuid; v_objet text; c record; r record; v_libre integer;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  v_depot := public.fiche_controle_magasin(f, 'magasin', 'Magasin');
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.fiche_sorties (article uuid, quantite integer, reservee boolean) ON COMMIT DROP;
  DELETE FROM pg_temp.fiche_sorties;
  FOR x IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'sortie ' || x.rang;
    SELECT * INTO c FROM public.fiche_controle_ligne_magasin(x.donnees, v_objet, 'quantite', 'lots');
    IF public.fiche_val_texte(x.donnees, 'ordre_travail') IS NOT NULL AND NOT EXISTS (
         SELECT 1 FROM public.maintenance_orders o WHERE upper(btrim(o.work_order_number)) = upper(public.fiche_val_texte(x.donnees, 'ordre_travail'))) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ordre_inconnu', 'alerte', 'Ordre de travail inconnu de SIGTB', v_objet, NULL, x.donnees ->> 'ordre_travail');
    END IF;
    IF public.fiche_val_texte(x.donnees, 'reservation') IS NOT NULL AND NOT EXISTS (
         SELECT 1 FROM public.reservations_stock rs WHERE upper(btrim(rs.numero)) = upper(public.fiche_val_texte(x.donnees, 'reservation'))) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('reservation_inconnue', 'alerte', 'Reservation inconnue de SIGTB', v_objet, NULL, x.donnees ->> 'reservation');
    END IF;
    IF public.fiche_val_texte(x.donnees, 'engin') IS NULL AND public.fiche_val_texte(x.donnees, 'ordre_travail') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('sortie_sans_imputation', 'info', 'Sortie sans engin ni ordre de travail : imputee a aucun cout',
        v_objet, NULL, NULL);
    END IF;
    IF NOT coalesce(public.fiche_val_bool(x.donnees, 'signature'), false) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('signature_absente', 'info', 'Signature du receveur non relevee', v_objet, NULL, NULL);
    END IF;
    IF public.fiche_val_texte(x.donnees, 'heure') IS NOT NULL AND NOT public.fiche_heure_lisible(x.donnees, 'heure') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure illisible (HH:MM)', v_objet, NULL, x.donnees ->> 'heure');
    END IF;
    IF c.article IS NOT NULL AND c.quantite IS NOT NULL THEN
      INSERT INTO pg_temp.fiche_sorties VALUES (c.article, c.quantite, public.fiche_val_texte(x.donnees, 'reservation') IS NOT NULL);
    END IF;
  END LOOP;
  IF v_depot IS NULL THEN RETURN; END IF;
  FOR r IN SELECT s.article, sum(s.quantite)::integer AS q, a.item_code FROM pg_temp.fiche_sorties s
             JOIN public.stock_items a ON a.id = s.article WHERE NOT s.reservee GROUP BY s.article, a.item_code LOOP
    SELECT coalesce(sum(d.libre), 0)::integer INTO v_libre FROM public.v_stock_disponibilite d
     WHERE d.stock_item_id = r.article AND d.warehouse_id = v_depot;
    IF r.q > v_libre THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_insuffisant', 'alerte', 'Sorties superieures au stock libre du magasin (hors reservations)',
        r.item_code, v_libre::text, r.q::text);
    END IF;
  END LOOP;
END;
$$;

-- FRS : sortie d'origine, quantite deja rendue, etat de l'article.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_retour_stock(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; x public.fiches_lignes_generiques; v_objet text; c record; v_sortie uuid; s public.stock_movements;
  v_rendu integer; v_fiche integer; v_engin uuid;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  IF EXISTS (SELECT 1 FROM public.fiches_lignes_generiques y WHERE y.fiche_id = f.id AND lower(coalesce(y.donnees ->> 'etat', '')) = 'reutilisable')
     OR public.fiche_entete_texte(f, 'magasin') IS NOT NULL THEN
    PERFORM public.fiche_controle_magasin(f, 'magasin', 'Magasin de retour');
  END IF;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.fiche_retours (sortie uuid, quantite integer) ON COMMIT DROP;
  DELETE FROM pg_temp.fiche_retours;
  FOR x IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'retour ' || x.rang;
    SELECT * INTO c FROM public.fiche_controle_ligne_magasin(x.donnees, v_objet, 'quantite', 'lots');
    IF lower(coalesce(x.donnees ->> 'etat', '')) = 'hors_usage' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('hors_usage', 'info', 'Article hors d''usage : trace, non remis en stock disponible', v_objet, NULL, NULL);
    END IF;
    IF c.article IS NULL OR public.fiche_val_texte(x.donnees, 'sortie_origine') IS NULL THEN CONTINUE; END IF;
    v_sortie := public.fiche_sortie_origine_lue(c.article, public.fiche_val_texte(x.donnees, 'sortie_origine'));
    IF v_sortie IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('sortie_origine_introuvable', 'alerte',
        'Sortie d''origine introuvable ou ambigue pour cet article : la validation sera refusee', v_objet, NULL, x.donnees ->> 'sortie_origine');
      CONTINUE;
    END IF;
    SELECT * INTO s FROM public.stock_movements WHERE id = v_sortie;
    IF EXISTS (SELECT 1 FROM public.stock_movements a WHERE a.annule_mouvement_id = s.id) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('sortie_annulee', 'alerte', 'Sortie d''origine annulee : aucun retour possible', v_objet,
        NULL, s.movement_number);
      CONTINUE;
    END IF;
    IF c.quantite IS NOT NULL THEN
      INSERT INTO pg_temp.fiche_retours VALUES (v_sortie, c.quantite);
      SELECT coalesce(sum(r.quantite), 0) INTO v_rendu FROM public.retours_stock r WHERE r.sortie_id = s.id;
      SELECT coalesce(sum(t.quantite), 0) INTO v_fiche FROM pg_temp.fiche_retours t WHERE t.sortie = s.id;
      IF v_rendu + v_fiche > s.quantity THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('retour_superieur_sortie', 'alerte', 'Retours superieurs a la quantite sortie', v_objet,
          (s.quantity - v_rendu)::text, v_fiche::text);
      END IF;
    END IF;
    IF public.fiche_val_texte(x.donnees, 'engin') IS NOT NULL THEN
      SELECT ve.id INTO v_engin FROM public.vehicles ve
       WHERE public.normaliser_immatriculation(ve.registration) = public.normaliser_immatriculation(public.fiche_val_texte(x.donnees, 'engin'))
       LIMIT 1;
      IF v_engin IS DISTINCT FROM s.vehicle_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_different', 'info', 'Engin de la fiche different de celui de la sortie d''origine', v_objet,
          (SELECT ve.registration FROM public.vehicles ve WHERE ve.id = s.vehicle_id), x.donnees ->> 'engin');
      END IF;
    END IF;
  END LOOP;
END;
$$;

-- FTR : magasins, stock libre du magasin expediteur.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_transfert_magasin(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; x public.fiches_lignes_generiques; v_source uuid; v_destination uuid; c record; r record; v_libre integer;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  v_source := public.fiche_controle_magasin(f, 'magasin_source', 'Magasin expediteur');
  v_destination := public.fiche_controle_magasin(f, 'magasin_destination', 'Magasin destinataire');
  IF v_source IS NOT NULL AND v_source = v_destination THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('magasins_identiques', 'alerte', 'Magasin expediteur et destinataire identiques', f.numero, NULL, NULL);
  END IF;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.fiche_transferts (article uuid, quantite integer) ON COMMIT DROP;
  DELETE FROM pg_temp.fiche_transferts;
  FOR x IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    SELECT * INTO c FROM public.fiche_controle_ligne_magasin(x.donnees, 'article ' || x.rang, 'quantite', 'lots');
    IF c.article IS NOT NULL AND c.quantite IS NOT NULL THEN
      INSERT INTO pg_temp.fiche_transferts VALUES (c.article, c.quantite);
    END IF;
  END LOOP;
  IF v_source IS NULL THEN RETURN; END IF;
  FOR r IN SELECT t.article, sum(t.quantite)::integer AS q, a.item_code FROM pg_temp.fiche_transferts t
             JOIN public.stock_items a ON a.id = t.article GROUP BY t.article, a.item_code LOOP
    SELECT coalesce(sum(d.libre), 0)::integer INTO v_libre FROM public.v_stock_disponibilite d
     WHERE d.stock_item_id = r.article AND d.warehouse_id = v_source;
    IF r.q > v_libre THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_insuffisant', 'alerte', 'Transfert superieur au stock libre du magasin expediteur',
        r.item_code, v_libre::text, r.q::text);
    END IF;
  END LOOP;
END;
$$;

-- FINV : ecart compte / registre par article (ou lot), doublons, articles non comptes.
CREATE OR REPLACE FUNCTION public.fiche_ecarts_inventaire(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; x public.fiches_lignes_generiques; v_depot uuid; v_objet text; c record; a public.stock_items;
  v_registre integer; v_lot text; v_vus text[] := '{}'; v_cle text; r record;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  v_depot := public.fiche_controle_magasin(f, 'magasin', 'Magasin compte');
  FOR x IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'article ' || x.rang;
    SELECT * INTO c FROM public.fiche_controle_ligne_magasin(x.donnees, v_objet, 'quantite_comptee', 'lot', true);
    IF c.article IS NULL THEN CONTINUE; END IF;
    SELECT * INTO a FROM public.stock_items WHERE id = c.article;
    v_lot := upper(public.fiche_val_texte(x.donnees, 'lot'));
    v_cle := c.article::text || '|' || coalesce(v_lot, '');
    IF v_cle = ANY (v_vus) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('compte_deux_fois', 'alerte', 'Article ou lot compte deux fois sur la fiche', v_objet, NULL, a.item_code);
    END IF;
    v_vus := v_vus || v_cle;
    IF v_depot IS NULL OR c.quantite IS NULL THEN CONTINUE; END IF;
    IF a.suivi = 'aucun' THEN
      SELECT coalesce(sum(d.quantite), 0)::integer INTO v_registre FROM public.v_stock_disponibilite d
       WHERE d.stock_item_id = a.id AND d.warehouse_id = v_depot;
    ELSIF v_lot IS NOT NULL THEN
      SELECT coalesce(sum(sl.quantite), 0)::integer INTO v_registre FROM public.v_stock_lots sl
       WHERE sl.stock_item_id = a.id AND sl.warehouse_id = v_depot AND upper(sl.code) = v_lot;
    ELSE
      CONTINUE;
    END IF;
    IF c.quantite <> v_registre THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ecart_inventaire', 'alerte', 'Ecart entre le comptage et le registre (ajuste a la validation)',
        a.item_code || coalesce(' lot ' || v_lot, ''), v_registre::text, c.quantite::text);
    END IF;
  END LOOP;
  IF v_depot IS NULL THEN RETURN; END IF;
  FOR r IN SELECT si.item_code, d.quantite FROM public.v_stock_disponibilite d JOIN public.stock_items si ON si.id = d.stock_item_id
            WHERE d.warehouse_id = v_depot AND d.quantite <> 0
              AND NOT EXISTS (SELECT 1 FROM unnest(v_vus) u WHERE split_part(u, '|', 1) = si.id::text)
            ORDER BY si.item_code LOOP
    INSERT INTO pg_temp.ecarts_fiche VALUES ('article_non_compte', 'info', 'Article en stock au registre, absent du comptage', r.item_code,
      r.quantite::text, NULL);
  END LOOP;
END;
$$;

-- Les fonctions de ligne et de controle ne s'appellent que par le cycle
-- (valider_fiche, controler_fiche).
DO $$
DECLARE fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'fiche_ligne_cloture_poste(public.fiches_terrain, jsonb)', 'fiche_ligne_presence_poste(public.fiches_terrain, jsonb)',
    'fiche_ligne_demande_approvisionnement(public.fiches_terrain, jsonb)', 'fiche_ligne_entree_magasin(public.fiches_terrain, jsonb)',
    'fiche_ligne_sortie_magasin(public.fiches_terrain, jsonb)', 'fiche_ligne_retour_stock(public.fiches_terrain, jsonb)',
    'fiche_ligne_transfert_magasin(public.fiches_terrain, jsonb)', 'fiche_ligne_inventaire(public.fiches_terrain, jsonb)',
    'fiche_ecarts_cloture_poste(uuid)', 'fiche_ecarts_presence_poste(uuid)', 'fiche_ecarts_demande_approvisionnement(uuid)',
    'fiche_ecarts_entree_magasin(uuid)', 'fiche_ecarts_sortie_magasin(uuid)', 'fiche_ecarts_retour_stock(uuid)',
    'fiche_ecarts_transfert_magasin(uuid)', 'fiche_ecarts_inventaire(uuid)',
    'fiche_controle_ligne_magasin(jsonb, text, text, text, boolean)', 'fiche_controle_magasin(public.fiches_terrain, text, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', fn);
  END LOOP;
END $$;

-- =====================================================================
-- 7. Registre du moteur generique et catalogue
-- =====================================================================
INSERT INTO public.fiches_types_generiques (type, fonction_ligne, fonction_ecarts, objet_type, libelle_ligne, actif, note) VALUES
  ('cloture_poste', 'public.fiche_ligne_cloture_poste', 'public.fiche_ecarts_cloture_poste', 'poste', 'cloture', true,
   'FCS, cloturer_shift puis cloturer_poste (D-048, D-087, D-174)'),
  ('presence_poste', 'public.fiche_ligne_presence_poste', 'public.fiche_ecarts_presence_poste', 'membre_poste', 'personne', true,
   'FPR, affecter_au_poste et pointer_presence (D-048, D-174)'),
  ('demande_approvisionnement', 'public.fiche_ligne_demande_approvisionnement', 'public.fiche_ecarts_demande_approvisionnement',
   'demande_approvisionnement', 'demande', true, 'FDEM, enregistrer_demande_approvisionnement (D-174)'),
  ('entree_magasin', 'public.fiche_ligne_entree_magasin', 'public.fiche_ecarts_entree_magasin', 'reception_achat', 'article', true,
   'FRE, receptionner_bon_commande (D-053, D-067, D-174)'),
  ('sortie_magasin', 'public.fiche_ligne_sortie_magasin', 'public.fiche_ecarts_sortie_magasin', 'mouvement_stock', 'sortie', true,
   'FST, mouvement_stock sortie (D-044, D-067, D-174)'),
  ('retour_stock', 'public.fiche_ligne_retour_stock', 'public.fiche_ecarts_retour_stock', 'retour_stock', 'retour', true,
   'FRS, enregistrer_retour_stock et mouvement_stock retour (D-174)'),
  ('transfert_magasin', 'public.fiche_ligne_transfert_magasin', 'public.fiche_ecarts_transfert_magasin', 'mouvement_stock', 'article', true,
   'FTR, mouvement_stock transfert (D-044, D-174)'),
  ('inventaire', 'public.fiche_ligne_inventaire', 'public.fiche_ecarts_inventaire', 'mouvement_stock', 'article', true,
   'FINV, inventorier_stock ou inventorier_lot_stock (D-044, D-067, D-174)')
ON CONFLICT (type) DO UPDATE
  SET fonction_ligne = EXCLUDED.fonction_ligne, fonction_ecarts = EXCLUDED.fonction_ecarts, objet_type = EXCLUDED.objet_type,
      libelle_ligne = EXCLUDED.libelle_ligne, actif = EXCLUDED.actif, note = EXCLUDED.note;

UPDATE public.fiches_catalogue SET etat_integration = 'operationnel'
 WHERE code IN ('FCS', 'FPR', 'FDEM', 'FRE', 'FST', 'FRS', 'FTR', 'FINV') AND active AND etat_integration <> 'operationnel';
