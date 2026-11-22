/*
  # Pilote 3 du socle des fiches (D-143) : FRET, remise en service

  Sur le socle D-138 (20261130100000) et apres le pilote FC (D-140,
  20261130110000), sans les recopier :
  1. Gabarit FRET version 3 dans `documents_modeles` (circuit repris de la
     v2 : visa du chef de maintenance) : engin, immobilisation d'origine
     (cause, debut), intervention Neemba liee si elle existe (reference,
     nature des travaux), fin des travaux, compteur ou horametre a la remise,
     essais (case et observation), pieces remplacees, reserves, decision
     (apte, apte avec reserves, inapte), signatures du technicien Neemba et
     visa du chef de maintenance. Section `formulaire` (fiche a un seul
     objet, pas de grille). Aucune valeur inventee.
  2. Impression : `imprimer_fiche_remise_service(immobilisation)` depuis une
     immobilisation OUVERTE (fiche de l'immobilisation, fiche de l'engin) :
     une seule FRET active par immobilisation (index unique), reimpression =
     copie, meme numero. `tracer_impression_fiche` admet l'objet
     d'origine « immobilisation ».
  3. Saisie en un geste : `saisir_fiche_remise_service` ; les donnees sont
     rangees sur la fiche (`fiches_remise_service`) ; rien n'est applique
     avant validation.
  4. Controle `fiche_remise_service_ecarts_socle` : fin des travaux avant le
     debut de l'immobilisation, compteur ou horametre en recul, intervention
     Neemba non terminee, immobilisation deja cloturee, essais non realises,
     signature ou visa absent. Ecarts listes, jamais corriges.
  5. Validation (`valider_fiche`) par le chef d'exploitation (role
     operations_manager ou director), autre que le saisisseur et que le chef
     de maintenance viseur quand il est reconnu (separation_violee) :
     apte ou apte avec reserves = `cloturer_immobilisation` existante (fin =
     fin des travaux ; l'engin redevient actif par cette fonction, ce que
     lisent garde_dispatch_disponibilite et garde_depart_ressources D-142) ;
     intervention Neemba terminee = la validation vaut validation de la
     remise en service (meme garde de session que valider_remise_en_service,
     separation avec l'auteur de la fin d'intervention) ; intervention non
     terminee = validation refusee ; inapte ou immobilisation deja cloturee
     = constat valide, aucune cloture. Refus : `renvoyer_fiche_correction`.
  6. `fiche_feuille` porte l'immobilisation, l'intervention et la saisie.
  7. Vue `v_remises_service` (lecture) pour la fiche de l'engin et de
     l'immobilisation (numero, decision, reserves).

  Additive et idempotente. Fonctions reprises de leur derniere definition :
  tracer_impression_fiche (20261130100000), controler_fiche, valider_fiche,
  fiche_feuille (20261130110000). Aucun declencheur des immobilisations
  n'est redefini (garde_depart_ressources et alerter_voyages_engin_immobilise
  restent ceux de D-142). `cloturer_immobilisation`, `valider_remise_en_service`
  et `saisir_ligne_fiche` (synchronisation mobile D-103) restent ; l'ecran de
  l'immobilisation ne cloture plus directement.
*/

-- =====================================================================
-- 1. Rattachement de la fiche a l'immobilisation ; donnees de la FRET
-- =====================================================================
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS immobilisation_id uuid REFERENCES public.immobilisations(id);
CREATE UNIQUE INDEX IF NOT EXISTS fiches_terrain_fret_active
  ON public.fiches_terrain (immobilisation_id)
  WHERE type = 'retour_atelier' AND immobilisation_id IS NOT NULL AND etat NOT IN ('annulee', 'validee', 'archivee');

CREATE TABLE IF NOT EXISTS public.fiches_remise_service (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  fiche_id uuid NOT NULL UNIQUE REFERENCES public.fiches_terrain(id),
  immobilisation_id uuid NOT NULL REFERENCES public.immobilisations(id),
  intervention_id uuid REFERENCES public.interventions_loueur(id),
  fin_travaux timestamptz NOT NULL,
  compteur numeric CHECK (compteur IS NULL OR compteur >= 0),
  compteur_unite text CHECK (compteur_unite IS NULL OR compteur_unite IN ('km', 'h')),
  essais_realises boolean NOT NULL DEFAULT false,
  essais_observation text,
  pieces_remplacees text,
  reserves text,
  decision text NOT NULL CHECK (decision IN ('apte', 'apte_reserves', 'inapte')),
  technicien text,
  technicien_signe boolean NOT NULL DEFAULT false,
  chef_maintenance text,
  visa_chef boolean NOT NULL DEFAULT false,
  visa_par uuid REFERENCES auth.users(id),
  gabarit_version integer,
  saisi_par uuid REFERENCES auth.users(id),
  saisi_le timestamptz NOT NULL DEFAULT now(),
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz,
  applique_le timestamptz,
  application text CHECK (application IS NULL OR application IN ('cloture', 'constat_inapte', 'constat_deja_cloturee')),
  CONSTRAINT fiches_remise_service_reserves CHECK (decision <> 'apte_reserves' OR nullif(btrim(coalesce(reserves, '')), '') IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_fiches_remise_service_immo ON public.fiches_remise_service (immobilisation_id);

ALTER TABLE public.fiches_remise_service ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.fiches_remise_service FROM anon, authenticated;
GRANT SELECT ON public.fiches_remise_service TO authenticated;
GRANT ALL ON public.fiches_remise_service TO service_role;
DROP POLICY IF EXISTS lecture_module ON public.fiches_remise_service;
CREATE POLICY lecture_module ON public.fiches_remise_service FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = fiche_id));

-- Donnees figees des que la fiche est validee, archivee ou annulee ; aucune
-- suppression. Contexte interne sans JWT (purge de demonstration) : passe.
CREATE OR REPLACE FUNCTION public.garde_fiches_remise_service()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Remise en service : aucune suppression, corriger par une nouvelle saisie motivee' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = OLD.fiche_id AND f.etat IN ('validee', 'archivee', 'annulee')) THEN
    RAISE EXCEPTION 'Fiche de remise en service protegee : aucune modification' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_fiches_remise_service() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_fiches_remise_service ON public.fiches_remise_service;
CREATE TRIGGER garde_fiches_remise_service BEFORE UPDATE OR DELETE ON public.fiches_remise_service
  FOR EACH ROW EXECUTE FUNCTION public.garde_fiches_remise_service();

-- =====================================================================
-- 2. Gabarit FRET version 3 (circuit repris de la version 2)
-- =====================================================================
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, 3, 'Remise en service', m.famille, m.module, 'portrait',
  'Constater la fin des travaux sur un engin immobilise et decider de sa remise en service ; validee dans SIGTB par le chef d''exploitation.',
  '[{"type":"entete","champs":["fiche","date","site","engin","immobilisation","intervention"]},
    {"type":"formulaire","titre":"Remise en service","champs":[
      {"cle":"fin_travaux","libelle":"Date et heure de fin des travaux","type":"date_heure"},
      {"cle":"compteur","libelle":"Compteur (km) ou horamètre (h) à la remise","type":"compteur"},
      {"cle":"essais_realises","libelle":"Essais réalisés","type":"case","observation":"essais_observation"},
      {"cle":"pieces_remplacees","libelle":"Pièces remplacées","type":"texte_long"},
      {"cle":"reserves","libelle":"Réserves éventuelles","type":"texte_long"},
      {"cle":"decision","libelle":"Décision","type":"choix","options":[
        {"valeur":"apte","libelle":"Apte"},{"valeur":"apte_reserves","libelle":"Apte avec réserves"},{"valeur":"inapte","libelle":"Inapte"}]},
      {"cle":"technicien","libelle":"Technicien Neemba (nom)","type":"texte","saisie_seule":true},
      {"cle":"technicien_signe","libelle":"Signature du technicien Neemba","type":"signature","saisie_seule":true},
      {"cle":"chef_maintenance","libelle":"Chef de maintenance (nom)","type":"texte","saisie_seule":true},
      {"cle":"visa_chef","libelle":"Visa du chef de maintenance","type":"signature","saisie_seule":true}]},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Remplie par le technicien Neemba et le chef de maintenance, visée par le chef de maintenance. Heure de fin réelle des travaux. Relever le compteur ou l''horamètre à la remise. « Apte avec réserves » : écrire les réserves. L''engin ne redevient disponible qu''après validation dans SIGTB par le chef d''exploitation. Ne rien effacer : barrer et parapher."},
    {"type":"signatures","cases":[{"role":"technicien_neemba","libelle":"Technicien Neemba"},{"role":"chef_maintenance","libelle":"Visa du chef de maintenance"}]}]'::jsonb,
  m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.code = 'FRET' AND m.version = 2
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT c.modele_code, 3, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
  FROM public.documents_circuits c
 WHERE c.modele_code = 'FRET' AND c.modele_version = 2 AND c.actif
   AND EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = 'FRET' AND m.version = 3)
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- =====================================================================
-- 3. Impression depuis une immobilisation ouverte
-- =====================================================================
-- tracer_impression_fiche : reprise de 20261130100000 ; objet d'origine
-- « immobilisation » admis (D-143). Le reste est inchange.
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
  IF p_objet_type IS NOT NULL AND p_objet_type NOT IN ('voyage', 'poste', 'engin', 'cuve', 'dispatch', 'fiche', 'immobilisation') THEN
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

-- Une seule FRET active par immobilisation : reprise (copie, meme numero)
-- ou creation pour une immobilisation ouverte, rattachee a son engin et au
-- site de l'engin. Aucune donnee de remise en service n'est ecrite ici.
CREATE OR REPLACE FUNCTION public.imprimer_fiche_remise_service(
  p_immobilisation_id uuid, p_agent text DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  i public.immobilisations; v public.vehicles; v_id uuid; v_numero text; v_creee boolean := false; v_copie integer;
BEGIN
  IF NOT public.has_module_write('maintenance') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la maintenance requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO i FROM public.immobilisations WHERE id = p_immobilisation_id FOR UPDATE;
  IF NOT FOUND OR NOT public.vehicule_permis(i.vehicle_id) THEN
    RAISE EXCEPTION 'Immobilisation introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  SELECT f.id, f.numero INTO v_id, v_numero FROM public.fiches_terrain f
   WHERE f.type = 'retour_atelier' AND f.immobilisation_id = i.id AND f.etat NOT IN ('annulee', 'validee', 'archivee')
   LIMIT 1;
  IF v_id IS NULL THEN
    IF i.statut <> 'ouverte' THEN
      RAISE EXCEPTION 'Immobilisation % : une fiche de remise en service ne s''imprime que pour une immobilisation ouverte', i.statut
        USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v FROM public.vehicles WHERE id = i.vehicle_id;
    IF v.site_id IS NULL THEN
      RAISE EXCEPTION 'Engin % sans site : le rattacher a un site avant d''imprimer sa fiche', v.registration USING ERRCODE = '22023';
    END IF;
    IF NOT public.site_permis(v.site_id) THEN
      RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
    END IF;
    -- Meme creation que creer_fiche_metier, rattachee a l'immobilisation.
    -- Origine « preparation » : l'unicite engin x jour (ux_fiches_terrain_cycle_engin)
    -- ne s'applique pas ; l'unicite est celle de l'immobilisation
    -- (fiches_terrain_fret_active), deux arrets du meme engin le meme jour restant possibles.
    v_numero := public.fiche_numero_suivant('retour_atelier', current_date);
    INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, vehicle_id, agent, note, origine, etat, immobilisation_id)
    VALUES (v_numero, 'retour_atelier', current_date, v.site_id, i.vehicle_id, nullif(btrim(coalesce(p_agent, '')), ''),
            'Remise en service de l''immobilisation du ' || to_char(i.debut, 'DD/MM/YYYY HH24:MI'), 'preparation', 'preparee', i.id)
    RETURNING id INTO v_id;  -- journal de creation : declencheur fiches_terrain_creation_journal
    v_creee := true;
  END IF;
  v_copie := public.tracer_impression_fiche(v_id, p_agent, NULL, 'immobilisation', i.id, p_motif);
  RETURN jsonb_build_object('fiche_id', v_id, 'numero', v_numero, 'exemplaire', v_copie, 'creee', v_creee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.imprimer_fiche_remise_service(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.imprimer_fiche_remise_service(uuid, text, text) TO authenticated;

-- Intervention Neemba de l'immobilisation : l'active, sinon la derniere.
CREATE OR REPLACE FUNCTION public.intervention_de_immobilisation(p_immobilisation_id uuid)
RETURNS public.interventions_loueur LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT x.* FROM public.interventions_loueur x WHERE x.immobilisation_id = p_immobilisation_id
   ORDER BY (x.statut <> 'remise_validee') DESC, x.demande_le DESC LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.intervention_de_immobilisation(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 4. Saisie de la FRET en un geste ; rien n'est applique avant validation
-- =====================================================================
-- p_remise : {fin_travaux (instant), compteur, essais_realises (booleen),
-- essais_observation, pieces_remplacees, reserves, decision (apte,
-- apte_reserves, inapte), technicien, technicien_signe (booleen),
-- chef_maintenance, visa_chef (booleen)}. Le chef de maintenance est
-- reconnu parmi les comptes SIGTB par son nom s'il est unique (separation
-- a la validation).
CREATE OR REPLACE FUNCTION public.saisir_fiche_remise_service(
  p_fiche_id uuid, p_remise jsonb, p_observations text DEFAULT NULL, p_motif text DEFAULT NULL,
  p_version integer DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_fiche_id, 'retour_atelier', p_version);
  g jsonb := public.fiche_gabarit('retour_atelier');
  num CONSTANT text := '^\s*\d+([.,]\d+)?\s*$';
  i public.immobilisations; iv public.interventions_loueur; v public.vehicles; r public.fiches_remise_service;
  v_fin timestamptz; v_compteur numeric; v_txt text; v_decision text; v_reserves text; v_chef text; v_visa_par uuid;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), ''); v_ecarts integer; v_corrigee boolean := false;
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
  IF f.immobilisation_id IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans immobilisation d''origine : imprimer la fiche de remise en service depuis l''immobilisation', f.numero
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO i FROM public.immobilisations WHERE id = f.immobilisation_id;
  IF NOT public.vehicule_permis(i.vehicle_id) THEN
    RAISE EXCEPTION 'Engin d''un autre site, hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = i.vehicle_id;
  IF jsonb_typeof(p_remise) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Saisie de la remise en service attendue sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  -- Fin des travaux.
  BEGIN
    v_fin := nullif(btrim(coalesce(p_remise ->> 'fin_travaux', '')), '')::timestamptz;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'Date et heure de fin des travaux illisibles' USING ERRCODE = '22023';
  END;
  IF v_fin IS NULL THEN
    RAISE EXCEPTION 'Date et heure de fin des travaux requises' USING ERRCODE = '22023';
  END IF;
  IF v_fin > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Fin des travaux dans le futur' USING ERRCODE = '22023';
  END IF;
  -- Compteur ou horametre a la remise (facultatif).
  v_txt := nullif(btrim(coalesce(p_remise ->> 'compteur', '')), '');
  IF v_txt IS NOT NULL AND v_txt !~ num THEN
    RAISE EXCEPTION 'Compteur ou horametre illisible' USING ERRCODE = '22023';
  END IF;
  v_compteur := replace(v_txt, ',', '.')::numeric;
  -- Decision.
  v_decision := nullif(btrim(coalesce(p_remise ->> 'decision', '')), '');
  IF v_decision IS NULL OR v_decision NOT IN ('apte', 'apte_reserves', 'inapte') THEN
    RAISE EXCEPTION 'Decision requise : apte, apte avec reserves ou inapte' USING ERRCODE = '22023';
  END IF;
  v_reserves := nullif(btrim(coalesce(p_remise ->> 'reserves', '')), '');
  IF v_decision = 'apte_reserves' AND v_reserves IS NULL THEN
    RAISE EXCEPTION 'Decision « apte avec reserves » : recopier les reserves de la feuille' USING ERRCODE = '22023';
  END IF;
  IF f.etat = 'a_corriger' AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Fiche % renvoyee a corriger : motif de la correction obligatoire', f.numero USING ERRCODE = '22023';
  END IF;
  v_chef := nullif(btrim(coalesce(p_remise ->> 'chef_maintenance', '')), '');
  IF v_chef IS NOT NULL THEN
    SELECT min(p.id::text)::uuid INTO v_visa_par FROM public.profiles p WHERE lower(btrim(p.full_name)) = lower(v_chef)
    HAVING count(*) = 1;
  END IF;
  iv := public.intervention_de_immobilisation(i.id);

  -- Retour de la feuille : la saisie vaut retour.
  IF f.etat IN ('preparee', 'imprimee', 'a_remettre', 'remise_agent', 'en_utilisation') THEN
    PERFORM public.suivre_fiche(p_fiche_id, 'retournee', NULL, now());
  END IF;
  PERFORM public.fiche_marquer_saisie(p_fiche_id, 'saisie_fiche_remise_service',
    jsonb_build_object('decision', v_decision, 'modele', g ->> 'code', 'modele_version', (g ->> 'version')::integer));

  SELECT * INTO r FROM public.fiches_remise_service WHERE fiche_id = p_fiche_id;
  IF r.id IS NOT NULL THEN
    IF (r.fin_travaux, r.compteur, r.essais_realises, r.essais_observation, r.pieces_remplacees, r.reserves, r.decision,
        r.technicien, r.technicien_signe, r.chef_maintenance, r.visa_chef, r.intervention_id)
       IS DISTINCT FROM
       (v_fin, v_compteur, coalesce((nullif(p_remise ->> 'essais_realises', ''))::boolean, false),
        nullif(btrim(coalesce(p_remise ->> 'essais_observation', '')), ''),
        nullif(btrim(coalesce(p_remise ->> 'pieces_remplacees', '')), ''), v_reserves, v_decision,
        nullif(btrim(coalesce(p_remise ->> 'technicien', '')), ''),
        coalesce((nullif(p_remise ->> 'technicien_signe', ''))::boolean, false), v_chef,
        coalesce((nullif(p_remise ->> 'visa_chef', ''))::boolean, false), iv.id) THEN
      IF v_motif IS NULL THEN
        RAISE EXCEPTION 'Remise en service deja saisie : motif de correction obligatoire' USING ERRCODE = '22023';
      END IF;
      UPDATE public.fiches_remise_service SET
        intervention_id = iv.id, fin_travaux = v_fin, compteur = v_compteur,
        compteur_unite = CASE WHEN v_compteur IS NULL THEN NULL WHEN v.vehicle_type IN ('loader', 'excavator') THEN 'h' ELSE 'km' END,
        essais_realises = coalesce((nullif(p_remise ->> 'essais_realises', ''))::boolean, false),
        essais_observation = nullif(btrim(coalesce(p_remise ->> 'essais_observation', '')), ''),
        pieces_remplacees = nullif(btrim(coalesce(p_remise ->> 'pieces_remplacees', '')), ''),
        reserves = v_reserves, decision = v_decision,
        technicien = nullif(btrim(coalesce(p_remise ->> 'technicien', '')), ''),
        technicien_signe = coalesce((nullif(p_remise ->> 'technicien_signe', ''))::boolean, false),
        chef_maintenance = v_chef, visa_chef = coalesce((nullif(p_remise ->> 'visa_chef', ''))::boolean, false),
        visa_par = v_visa_par, gabarit_version = (g ->> 'version')::integer, modifie_par = auth.uid(), modifie_le = now()
       WHERE id = r.id;
      PERFORM public.fiche_journaliser(p_fiche_id, 'correction', NULL, v_motif,
        jsonb_build_object('avant', to_jsonb(r) - ARRAY['id', 'fiche_id']));
      v_corrigee := true;
    END IF;
  ELSE
    INSERT INTO public.fiches_remise_service (fiche_id, immobilisation_id, intervention_id, fin_travaux, compteur, compteur_unite,
      essais_realises, essais_observation, pieces_remplacees, reserves, decision, technicien, technicien_signe,
      chef_maintenance, visa_chef, visa_par, gabarit_version, saisi_par)
    VALUES (p_fiche_id, i.id, iv.id, v_fin, v_compteur,
      CASE WHEN v_compteur IS NULL THEN NULL WHEN v.vehicle_type IN ('loader', 'excavator') THEN 'h' ELSE 'km' END,
      coalesce((nullif(p_remise ->> 'essais_realises', ''))::boolean, false),
      nullif(btrim(coalesce(p_remise ->> 'essais_observation', '')), ''),
      nullif(btrim(coalesce(p_remise ->> 'pieces_remplacees', '')), ''), v_reserves, v_decision,
      nullif(btrim(coalesce(p_remise ->> 'technicien', '')), ''),
      coalesce((nullif(p_remise ->> 'technicien_signe', ''))::boolean, false), v_chef,
      coalesce((nullif(p_remise ->> 'visa_chef', ''))::boolean, false), v_visa_par, (g ->> 'version')::integer, auth.uid());
  END IF;
  PERFORM public.terminer_saisie_fiche(p_fiche_id, p_observations);
  PERFORM public.soumettre_fiche_controle(p_fiche_id, NULL);
  v_ecarts := public.controler_fiche(p_fiche_id);
  RETURN jsonb_build_object('fiche_id', p_fiche_id, 'numero', f.numero, 'etat_visible', 'saisie', 'ecarts', v_ecarts,
    'decision', v_decision, 'corrigee', v_corrigee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_fiche_remise_service(uuid, jsonb, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_fiche_remise_service(uuid, jsonb, text, text, integer) TO authenticated;

-- =====================================================================
-- 5. Controle d'une FRET : ecarts listes, rien de corrige
-- =====================================================================
-- Ecrit dans pg_temp.ecarts_fiche (cree par controler_fiche).
CREATE OR REPLACE FUNCTION public.fiche_remise_service_ecarts_socle(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; r public.fiches_remise_service; i public.immobilisations; iv public.interventions_loueur;
  v public.vehicles; v_prec numeric; v_objet text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT * INTO r FROM public.fiches_remise_service WHERE fiche_id = p_fiche_id;
  IF r.id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('remise_non_saisie', 'alerte', 'Remise en service non saisie', 'fiche ' || f.numero, NULL, NULL);
    RETURN;
  END IF;
  SELECT * INTO i FROM public.immobilisations WHERE id = r.immobilisation_id;
  SELECT * INTO v FROM public.vehicles WHERE id = i.vehicle_id;
  v_objet := coalesce(v.registration, 'engin');
  IF i.statut <> 'ouverte' THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_deja_cloturee', 'alerte',
      'Immobilisation deja cloturee ou annulee : la validation vaudra constat, sans cloture', v_objet, 'ouverte', i.statut);
  END IF;
  IF r.fin_travaux <= i.debut THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('fin_avant_debut', 'alerte', 'Fin des travaux anterieure au debut de l''immobilisation',
      v_objet, i.debut::text, r.fin_travaux::text);
  END IF;
  -- Intervention Neemba liee.
  iv := public.intervention_de_immobilisation(i.id);
  IF iv.id IS NOT NULL AND iv.statut IN ('demandee', 'prise_en_charge') THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('intervention_non_terminee', 'alerte',
      'Intervention Neemba non cloturee : sa fin n''est pas saisie, la validation sera refusee', iv.numero, 'terminee', iv.statut);
  ELSIF iv.id IS NOT NULL AND iv.statut = 'terminee' THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('intervention_a_valider', 'info',
      'Intervention Neemba terminee : la validation de la fiche vaudra validation de la remise en service', iv.numero, NULL, iv.statut);
    IF iv.fin_le IS NOT NULL AND abs(extract(epoch FROM (iv.fin_le - r.fin_travaux))) > 3600 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('fin_intervention_differente', 'info',
        'Fin des travaux de la fiche differente de la fin saisie dans l''intervention (plus d''une heure)', iv.numero,
        iv.fin_le::text, r.fin_travaux::text);
    END IF;
  END IF;
  -- Compteur ou horametre en recul par rapport au dernier releve connu.
  IF r.compteur IS NOT NULL AND r.compteur_unite = 'km' THEN
    SELECT max(x.val) INTO v_prec FROM (
      SELECT rc.valeur_km AS val FROM public.v_releves_compteur rc WHERE rc.vehicle_id = i.vehicle_id AND rc.releve_le < r.fin_travaux
      UNION ALL
      SELECT y.compteur_km FROM public.fiches_carburant_lignes y JOIN public.fiches_terrain fy ON fy.id = y.fiche_id
       WHERE y.vehicle_id = i.vehicle_id AND fy.etat <> 'annulee' AND y.distribue_le < r.fin_travaux
      UNION ALL
      SELECT z.compteur FROM public.fiches_remise_service z JOIN public.fiches_terrain fz ON fz.id = z.fiche_id
       WHERE z.id <> r.id AND z.compteur_unite = 'km' AND fz.vehicle_id = i.vehicle_id AND fz.etat IN ('validee', 'archivee')
         AND z.fin_travaux < r.fin_travaux) x;
    IF v_prec IS NOT NULL AND r.compteur < v_prec THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('compteur_recul', 'alerte', 'Compteur a la remise inferieur au dernier releve connu',
        v_objet, v_prec::text, r.compteur::text);
    END IF;
  ELSIF r.compteur IS NOT NULL AND r.compteur_unite = 'h' THEN
    SELECT max(x.val) INTO v_prec FROM (
      SELECT pe.index_fin AS val FROM public.pointages_engins pe JOIN public.fiches_terrain fp ON fp.id = pe.fiche_id
       WHERE pe.vehicle_id = i.vehicle_id AND fp.etat <> 'annulee' AND fp.date_fiche <= (r.fin_travaux AT TIME ZONE 'UTC')::date
      UNION ALL
      SELECT y.horametre FROM public.fiches_carburant_lignes y JOIN public.fiches_terrain fy ON fy.id = y.fiche_id
       WHERE y.vehicle_id = i.vehicle_id AND fy.etat <> 'annulee' AND y.distribue_le < r.fin_travaux
      UNION ALL
      SELECT z.compteur FROM public.fiches_remise_service z JOIN public.fiches_terrain fz ON fz.id = z.fiche_id
       WHERE z.id <> r.id AND z.compteur_unite = 'h' AND fz.vehicle_id = i.vehicle_id AND fz.etat IN ('validee', 'archivee')
         AND z.fin_travaux < r.fin_travaux) x;
    IF v_prec IS NOT NULL AND r.compteur < v_prec THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_recul', 'alerte', 'Horametre a la remise inferieur au dernier releve connu',
        v_objet, v_prec::text, r.compteur::text);
    END IF;
  ELSIF r.compteur IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('compteur_absent', 'info', 'Compteur ou horametre a la remise non releve', v_objet, NULL, NULL);
  END IF;
  IF r.decision <> 'inapte' AND NOT r.essais_realises THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('essais_non_realises', 'alerte', 'Engin declare apte sans essais realises', v_objet, NULL, NULL);
  END IF;
  IF NOT r.technicien_signe THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('technicien_non_signe', 'alerte', 'Fiche non signee par le technicien Neemba', v_objet, NULL, r.technicien);
  END IF;
  IF NOT r.visa_chef THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('visa_absent', 'alerte', 'Fiche non visee par le chef de maintenance', v_objet, NULL, r.chef_maintenance);
  ELSIF r.chef_maintenance IS NOT NULL AND r.visa_par IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('viseur_non_reconnu', 'info',
      'Chef de maintenance viseur non reconnu parmi les comptes SIGTB : separation non verifiable sur le visa', v_objet, NULL, r.chef_maintenance);
  END IF;
  IF r.decision = 'inapte' THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('decision_inapte', 'info',
      'Engin declare inapte : la validation vaudra constat, l''immobilisation reste ouverte', v_objet, NULL, 'inapte');
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_remise_service_ecarts_socle(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 6. Application a la validation (appelee par valider_fiche seulement)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_appliquer_remise_service(p_fiche_id uuid)
RETURNS text LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; r public.fiches_remise_service; i public.immobilisations; iv public.interventions_loueur;
  v_role text; v_application text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT p.role::text INTO v_role FROM public.profiles p WHERE p.id = auth.uid();
  IF v_role IS NULL OR v_role NOT IN ('operations_manager', 'director') THEN
    RAISE EXCEPTION 'La fiche de remise en service % se valide par le chef d''exploitation', f.numero USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.fiches_remise_service WHERE fiche_id = p_fiche_id FOR UPDATE;
  IF r.id IS NULL THEN
    RAISE EXCEPTION 'Fiche % : remise en service non saisie', f.numero USING ERRCODE = '22023';
  END IF;
  IF r.visa_par IS NOT NULL AND public.separation_violee(r.visa_par, 'maintenance', 'maintenance', NULL) THEN
    RAISE EXCEPTION 'separation_violee : la validation revient a une autre personne que le chef de maintenance qui a vise la fiche %',
      f.numero USING ERRCODE = '42501';
  END IF;
  SELECT * INTO i FROM public.immobilisations WHERE id = r.immobilisation_id FOR UPDATE;
  IF r.decision = 'inapte' THEN
    v_application := 'constat_inapte';
  ELSIF i.statut <> 'ouverte' THEN
    v_application := 'constat_deja_cloturee';
  ELSE
    iv := public.intervention_de_immobilisation(i.id);
    IF iv.id IS NOT NULL AND iv.statut IN ('demandee', 'prise_en_charge') THEN
      RAISE EXCEPTION 'Intervention Neemba % non terminee (%) : saisir sa fin dans Interventions Neemba, ou renvoyer la fiche % a corriger',
        iv.numero, iv.statut, f.numero USING ERRCODE = '22023';
    END IF;
    IF iv.id IS NOT NULL AND iv.statut = 'terminee' THEN
      -- La validation de la FRET vaut validation de la remise en service de
      -- l'intervention (meme garde que valider_remise_en_service).
      IF public.separation_violee(iv.fin_saisie_par, 'maintenance', 'maintenance', NULL) THEN
        RAISE EXCEPTION 'separation_violee : la remise en service est validee par une autre personne que celle qui a saisi la fin de l''intervention %',
          iv.numero USING ERRCODE = '42501';
      END IF;
      PERFORM set_config('sigtb.remise_en_service', i.id::text, true);
      PERFORM public.cloturer_immobilisation(i.id, r.fin_travaux,
        'Remise en service, fiche ' || f.numero || ' (' || r.decision || '), intervention ' || iv.numero);
      PERFORM set_config('sigtb.remise_en_service', '', true);
      UPDATE public.interventions_loueur SET statut = 'remise_validee', remise_validee_le = now(), valide_par = auth.uid()
       WHERE id = iv.id;
      PERFORM public.journaliser_intervention(iv.id, 'remise_validee', 'terminee', 'remise_validee', 'Fiche ' || f.numero || ' validee');
    ELSE
      PERFORM public.cloturer_immobilisation(i.id, r.fin_travaux, 'Remise en service, fiche ' || f.numero || ' (' || r.decision || ')');
    END IF;
    v_application := 'cloture';
  END IF;
  UPDATE public.fiches_remise_service SET applique_le = now(), application = v_application WHERE id = r.id;
  RETURN v_application;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_appliquer_remise_service(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 7. Lecture : remises en service par engin et par immobilisation
-- =====================================================================
CREATE OR REPLACE VIEW public.v_remises_service WITH (security_invoker = true) AS
SELECT f.id AS fiche_id, f.numero, f.etat, public.fiche_etat_visible(f.etat) AS etat_visible, f.vehicle_id,
       f.immobilisation_id, f.date_fiche, f.valide_le,
       r.fin_travaux, r.compteur, r.compteur_unite, r.decision, r.reserves, r.pieces_remplacees, r.application, r.applique_le
  FROM public.fiches_terrain f
  LEFT JOIN public.fiches_remise_service r ON r.fiche_id = f.id
 WHERE f.type = 'retour_atelier' AND f.immobilisation_id IS NOT NULL;
REVOKE ALL ON public.v_remises_service FROM PUBLIC, anon;
GRANT SELECT ON public.v_remises_service TO authenticated, service_role;

-- =====================================================================
-- 8. Fonctions reprises de leur derniere definition (20261130110000)
-- =====================================================================
-- controler_fiche : reprise de 20261130110000 ; FRET confrontee par
-- fiche_remise_service_ecarts_socle (D-143) ; le reste est inchange.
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

  ELSIF f.type = 'retour_atelier' THEN
    -- D-143 : FRET au gabarit unique : immobilisation, intervention Neemba,
    -- compteur, essais, signature et visa confrontes ; rien n'est corrige.
    PERFORM public.fiche_remise_service_ecarts_socle(f.id);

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



-- valider_fiche : reprise de 20261130110000 ; FRET (D-143) : cloture de
-- l'immobilisation par cloturer_immobilisation, ou constat (inapte, deja
-- cloturee), par le chef d'exploitation. Le reste est inchange.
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
  v_remise text;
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
  -- D-143 : FRET : remise en service appliquee a la validation seulement.
  IF f.type = 'retour_atelier' THEN
    v_remise := public.fiche_appliquer_remise_service(f.id);
  END IF;
  UPDATE public.fiches_terrain SET valide_par = auth.uid(), valide_le = now(),
         motif_validation = nullif(btrim(coalesce(p_motif, '')), '') WHERE id = p_id;
  PERFORM public.fiche_passer(p_id, 'validee', 'validation', p_motif,
    jsonb_build_object('controle_no', f.controle_no, 'ecarts', f.nb_ecarts, 'sorties_stock', n, 'sorties_validees_registre', v_decides, 'lignes_appliquees', v_appliquees, 'remise_service', v_remise));
  RETURN 'validee';
END;
$$;



-- fiche_feuille : reprise de 20261130110000 ; FRET (D-143) : immobilisation,
-- intervention Neemba liee et saisie de la remise en service.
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
      'index_pompe_debut', f.index_pompe_debut, 'index_pompe_fin', f.index_pompe_fin,
      -- D-143 : immobilisation d'origine et intervention Neemba liee (FRET).
      'immobilisation_id', f.immobilisation_id,
      'immobilisation_debut', (SELECT im.debut FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_cause', (SELECT im.cause FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_statut', (SELECT im.statut FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_description', (SELECT im.description FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'intervention_numero', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT concat_ws(' · ', x.numero, x.reference_demande) FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END,
      'intervention_travaux', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT concat_ws(' · ', x.description, x.rapport) FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END,
      'intervention_statut', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT x.statut FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END),
    -- D-143 : saisie de la remise en service (FRET).
    'remise', (SELECT to_jsonb(r) - ARRAY['id', 'fiche_id', 'saisi_par', 'modifie_par', 'visa_par']
                 FROM public.fiches_remise_service r WHERE r.fiche_id = f.id),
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

