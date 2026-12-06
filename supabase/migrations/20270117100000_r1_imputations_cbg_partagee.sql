/*
  # Lot R1 du recentrage : imputations d'immobilisation CBG et partagee (D-278)

  Existant verifie avant ecriture (cartographie, CDC 33) :
  - `immobilisations.imputation` : contrainte `immobilisations_imputation_check`
    (loueur, exploitant, a_determiner), D-022 ; ecriture par
    `declarer_immobilisation` et `corriger_immobilisation`, qui s'en remettent
    a la contrainte (aucune liste en dur).
  - Listes en dur : `fiche_ligne_immobilisation` (FIMM, 20261206120000) ;
    `demander_intervention_loueur` (20261120104000) ;
    `imprimer_fiche_intervention_loueur` (FM, 20261206120000) ; gabarit FIMM
    v3 (20261206120000), options d'imputation ; regle de validation de la FM
    au catalogue des fiches.
  - Lectures par imputation : `rapport_loueur` (20261118090000),
    `etat_neemba_donnees` et modele ETAT-NEEMBA v2 (20261206140000),
    `disponibilite_engins` (20270116100000), `controler_facture_fournisseur`
    (20261225100000, heures d'arret loueur en information),
    `fiche_ecarts_immobilisation` et `fiche_ecarts_intervention_loueur`
    (20261206120000). `fiabilite_engins` et `indicateurs_exploitation` ne
    comptent que `loueur` : inchanges (un arret partage n'est pas compte au
    loueur).
  - Les codes temps (D-231) ont leur propre echelle d'imputation (kogon,
    neemba, cbg, externe) : non concernes.

  1. Contrainte elargie : loueur, exploitant, cbg, partagee, a_determiner.
  2. Nouvelles versions des modeles FIMM (deux options) et ETAT-NEEMBA (deux
     colonnes et deux totaux), circuits recopies de la version precedente ;
     les fiches et documents deja crees gardent leur version.
  3. FIMM : les deux valeurs acceptees a la validation ; ecart d'information
     pour l'arret partage.
  4. FM (impression, controle) et demande d'intervention : un arret partage
     admet une intervention du loueur ; un arret imputable a CBG, comme a
     l'exploitant, non. La demande controle le perimetre avant l'imputation.
  5. Rapport loueur, etat Neemba et disponibilite : heures CBG et partagees a
     part (la disponibilite gagne deux colonnes en fin : DROP puis CREATE,
     droits reemis).
  6. Controle des factures du loueur : constat d'information pour les heures
     partagees de la periode de la facture, quelle que soit l'unite du tarif,
     un seul par ligne ; aucune part n'est calculee, deduite ni ajoutee aux
     heures d'arret loueur. Aucun montant ne change.

  La repartition d'un arret partage n'est jamais calculee : elle se decide
  au rapprochement avec Neemba (le systeme recommande, l'humain decide).
  Additive et idempotente (contrainte supprimee puis recreee, versions de
  modele inserees une fois, CREATE OR REPLACE, DROP FUNCTION IF EXISTS).
  Retour arriere : revert, puis migration de retour : reprise des
  definitions citees ci-dessus (la disponibilite par DROP puis CREATE),
  versions de modele D-278 desactivees (actif = false), contrainte
  retablie seulement si aucune immobilisation ne porte cbg ou partagee
  (sinon correction prealable par `corriger_immobilisation`, motivee).
*/

-- 1. Contrainte elargie -----------------------------------------------------------------
ALTER TABLE public.immobilisations DROP CONSTRAINT IF EXISTS immobilisations_imputation_check;
ALTER TABLE public.immobilisations ADD CONSTRAINT immobilisations_imputation_check
  CHECK (imputation IN ('loueur', 'exploitant', 'cbg', 'partagee', 'a_determiner'));
COMMENT ON COLUMN public.immobilisations.imputation IS
  'D-022, D-278 : a qui l''arret est imputable : loueur (Neemba), exploitant (KOGON), cbg (client), partagee (repartition decidee au rapprochement, jamais calculee) ou a_determiner.';

-- 2. Nouvelles versions des modeles FIMM et ETAT-NEEMBA (circuits recopies) --------------
WITH derniere AS (
  SELECT DISTINCT ON (m.code) m.* FROM public.documents_modeles m
   WHERE m.code IN ('FIMM', 'ETAT-NEEMBA') AND m.actif
   ORDER BY m.code, m.version DESC
), nouvelle AS (
  SELECT d.*,
         CASE d.code
           WHEN 'FIMM' THEN replace(d.sections::text,
             '{"valeur": "exploitant", "libelle": "KOGON (exploitant)"}',
             '{"valeur": "exploitant", "libelle": "KOGON (exploitant)"}, {"valeur": "cbg", "libelle": "CBG (client)"}, '
             || '{"valeur": "partagee", "libelle": "Partagée (part à arbitrer au rapprochement)"}')
           ELSE replace(d.sections::text,
             '{"cle": "heures_immo_exploitant", "libelle": "Arret imputable exploitant (h)"}',
             '{"cle": "heures_immo_exploitant", "libelle": "Arret imputable exploitant (h)"}, '
             || '{"cle": "heures_immo_cbg", "libelle": "Arret imputable CBG (h)"}, '
             || '{"cle": "heures_immo_partagee", "libelle": "Arret partage, part a arbitrer (h)"}')
         END AS sections_d278
    FROM derniere d
)
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT n.code, (SELECT max(x.version) FROM public.documents_modeles x WHERE x.code = n.code) + 1, n.nom, n.famille, n.module, n.orientation,
       n.objectif || ' Imputations CBG et partagee (D-278).', n.sections_d278::jsonb,
       n.cachet_physique_requis, n.type_fiche, n.objet_type, n.jeu_donnees, n.periodique, n.etats_source
  FROM nouvelle n
 WHERE n.sections_d278 <> n.sections::text
   AND NOT EXISTS (SELECT 1 FROM public.documents_modeles x WHERE x.code = n.code AND x.objectif LIKE '%(D-278)%')
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire, delai_heures, module_requis, cachet_organisation, cachet_service)
SELECT c.modele_code, m.version, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet,
       c.obligatoire, c.delai_heures, c.module_requis, c.cachet_organisation, c.cachet_service
  FROM public.documents_modeles m
  JOIN public.documents_circuits c ON c.modele_code = m.code AND c.actif
   AND c.modele_version = (SELECT max(x.version) FROM public.documents_modeles x
                            WHERE x.code = m.code AND x.version < m.version AND x.actif AND x.objectif NOT LIKE '%(D-278)%')
 WHERE m.code IN ('FIMM', 'ETAT-NEEMBA') AND m.objectif LIKE '%(D-278)%'
   -- premiere version portant le marqueur : une version future qui en herite n'est pas visee
   AND NOT EXISTS (SELECT 1 FROM public.documents_modeles y
                    WHERE y.code = m.code AND y.version < m.version AND y.objectif LIKE '%(D-278)%')
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- Les deux nouvelles versions doivent exister (sinon le texte du gabarit a change : a reprendre a la main).
DO $$
BEGIN
  IF (SELECT count(DISTINCT code) FROM public.documents_modeles WHERE code IN ('FIMM', 'ETAT-NEEMBA') AND objectif LIKE '%(D-278)%') <> 2 THEN
    RAISE EXCEPTION 'D-278 : nouvelles versions FIMM et ETAT-NEEMBA non creees (texte du gabarit different de celui attendu)';
  END IF;
END $$;

-- Catalogue des fiches : regle de validation de la FM (documentation, idempotent).
UPDATE public.fiches_catalogue c SET regles_validation = (
  SELECT jsonb_agg(CASE WHEN t.e = to_jsonb('imputation loueur/exploitant exigee'::text)
                        THEN to_jsonb('pas d''intervention pour un arret impute a l''exploitant ou a CBG ; arret partage admis, repartition decidee au rapprochement (D-278)'::text)
                        ELSE t.e END ORDER BY t.o)
    FROM jsonb_array_elements(c.regles_validation) WITH ORDINALITY t(e, o))
 WHERE c.code = 'FM' AND c.regles_validation ? 'imputation loueur/exploitant exigee';

-- 3. FIMM : imputations acceptees a la validation (reprise de 20261206120000) -------------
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
  IF v_imputation IS NULL OR v_imputation NOT IN ('loueur', 'exploitant', 'cbg', 'partagee', 'a_determiner') THEN
    RAISE EXCEPTION 'Imputation requise, sans valeur par defaut : loueur, exploitant, cbg, partagee ou a determiner' USING ERRCODE = '22023';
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

-- 4. FIMM : ecart d'information pour l'arret partage (reprise de 20261206120000) ---------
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
    -- D-278 : la repartition d'un arret partage n'est jamais calculee par le systeme.
    IF public.fiche_val_texte(l.donnees, 'imputation') = 'partagee' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('imputation_partagee', 'info',
        'Imputation partagee : la part du loueur se decide au rapprochement des heures avec Neemba', v_objet, NULL, NULL);
    END IF;
  END LOOP;
END;
$$;

-- 5. FM : alerte pour un arret imputable a CBG (reprise de 20261206120000) ---------------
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
    ELSIF i.imputation = 'cbg' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('imputation_cbg', 'alerte',
        'Immobilisation imputee a CBG : pas d''intervention Neemba, la validation sera refusee', v_objet, NULL, i.imputation);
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

-- 6. Demande d'intervention au loueur (reprise de 20261120104000) -------------------------
CREATE OR REPLACE FUNCTION public.demander_intervention_loueur(
  p_immobilisation_id uuid, p_quand timestamptz, p_canal text, p_description text,
  p_reference text DEFAULT NULL, p_delai_contractuel_heures numeric DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE m public.immobilisations; v_id uuid;
BEGIN
  IF NOT public.has_module_write('maintenance') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la maintenance requis' USING ERRCODE = '42501';
  END IF;
  -- Verrou : une annulation ou une cloture concurrente attend, puis voit
  -- l'intervention (et la refuse), ou bien la demande voit l'immobilisation fermee.
  SELECT * INTO m FROM public.immobilisations WHERE id = p_immobilisation_id FOR UPDATE;
  IF NOT FOUND OR m.statut <> 'ouverte' THEN
    RAISE EXCEPTION 'Immobilisation ouverte introuvable' USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(m.vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501';
  END IF;
  -- D-278 : arret partage, intervention possible ; arret imputable a CBG, comme a l'exploitant, non.
  IF m.imputation NOT IN ('loueur', 'partagee', 'a_determiner') THEN
    RAISE EXCEPTION 'Immobilisation imputee % : pas d''intervention du loueur',
      CASE m.imputation WHEN 'cbg' THEN 'a CBG' ELSE 'a l''exploitant' END USING ERRCODE = '22023';
  END IF;
  IF p_quand IS NULL OR p_quand > now() + interval '5 minutes' OR p_quand < m.debut THEN
    RAISE EXCEPTION 'Heure de la demande requise, apres le debut de l''immobilisation et pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.interventions_loueur WHERE immobilisation_id = m.id AND statut <> 'remise_validee') THEN
    RAISE EXCEPTION 'Une intervention est deja en cours pour cette immobilisation' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.interventions_loueur (numero, immobilisation_id, vehicle_id, demande_le, canal, reference_demande, description,
    delai_contractuel_heures, demande_par)
  VALUES ('INT-' || to_char(p_quand, 'YYYY') || '-' || lpad(nextval('public.interventions_loueur_numero_seq')::text, 5, '0'),
    m.id, m.vehicle_id, p_quand, p_canal, nullif(btrim(coalesce(p_reference, '')), ''), btrim(coalesce(p_description, '')),
    p_delai_contractuel_heures, auth.uid())
  RETURNING id INTO v_id;
  PERFORM public.journaliser_intervention(v_id, 'demande', NULL, 'demandee', NULL);
  RETURN v_id;
END;
$$;

-- 6 bis. Impression de la FM (reprise de 20261206120000) : refus pour un arret CBG -------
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
    -- D-278 : arret imputable a CBG, comme a l'exploitant : pas de demande au loueur.
    IF i.imputation IN ('exploitant', 'cbg') THEN
      RAISE EXCEPTION 'Immobilisation imputee % : pas d''intervention Neemba',
        CASE i.imputation WHEN 'cbg' THEN 'a CBG' ELSE 'a l''exploitant' END USING ERRCODE = '22023';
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

-- 7. Rapport loueur (reprise de 20261118090000) : heures CBG et partagees -----------------
CREATE OR REPLACE FUNCTION public.rapport_loueur(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (rang integer, section text, indicateur text, valeur numeric, unite text, manquants integer, source text, remarque text)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH dr AS (
    SELECT (a OR ((public.has_module_view('maintenance') OR public.has_module_view('contracts'))
                  AND (public.has_module_view('trips') OR public.has_module_view('maintenance') OR public.has_module_view('fuel')))) AS pointages,
           (a OR public.has_module_view('maintenance')) AS maint,
           (a OR public.has_module_view('maintenance') OR public.has_module_view('contracts')) AS interventions,
           (a OR public.has_module_view('contracts')) AS factures
      FROM (SELECT public.is_admin() AS a) x
  ),
  b AS (SELECT p_debut::timestamptz AS du, (p_fin + 1)::timestamptz AS au),
  pt AS (
    SELECT sum(pe.heures_marche) AS heures, count(DISTINCT pe.vehicle_id) AS engins, count(DISTINCT fi.id) AS fiches
      FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
     WHERE fi.date_fiche BETWEEN p_debut AND p_fin AND fi.statut <> 'annulee' AND (p_site IS NULL OR fi.site_id = p_site)
  ),
  im AS (
    SELECT count(*) FILTER (WHERE m.debut >= b.du AND m.debut < b.au) AS declarees,
           count(*) FILTER (WHERE m.fin IS NULL OR m.fin >= least(b.au, now())) AS en_cours,
           round(sum(h), 1) AS heures,
           round(sum(h) FILTER (WHERE m.imputation = 'loueur'), 1) AS h_loueur,
           round(sum(h) FILTER (WHERE m.imputation = 'exploitant'), 1) AS h_exploitant,
           round(sum(h) FILTER (WHERE m.imputation = 'a_determiner'), 1) AS h_a_determiner,
           round(sum(h) FILTER (WHERE m.imputation = 'cbg'), 1) AS h_cbg,
           round(sum(h) FILTER (WHERE m.imputation = 'partagee'), 1) AS h_partagee
      FROM public.immobilisations m, b,
           LATERAL (SELECT greatest(0, extract(epoch FROM least(coalesce(m.fin, now()), b.au, now()) - greatest(m.debut, b.du)) / 3600) AS h) x
     WHERE m.statut <> 'annulee' AND m.debut < b.au AND (m.fin IS NULL OR m.fin > b.du)
       AND (p_site IS NULL OR public.site_engin(m.vehicle_id) = p_site)
  ),
  iv AS (
    SELECT count(*) AS demandees,
           count(*) FILTER (WHERE i.statut = 'demandee') AS en_attente,
           count(*) FILTER (WHERE i.statut IN ('terminee', 'remise_validee')) AS terminees,
           count(*) FILTER (WHERE i.statut = 'remise_validee') AS validees,
           round(avg(extract(epoch FROM i.prise_en_charge_le - i.demande_le) / 3600) FILTER (WHERE i.prise_en_charge_le IS NOT NULL), 1) AS delai_moyen,
           count(*) FILTER (WHERE i.delai_contractuel_heures IS NOT NULL
                              AND extract(epoch FROM coalesce(i.prise_en_charge_le, now()) - i.demande_le) / 3600 > i.delai_contractuel_heures) AS hors_delai,
           count(*) FILTER (WHERE i.delai_contractuel_heures IS NULL) AS sans_delai
      FROM public.interventions_loueur i, b
     WHERE i.demande_le >= b.du AND i.demande_le < b.au
       AND (p_site IS NULL OR public.site_engin(i.vehicle_id) = p_site)
  ),
  ff AS (
    SELECT f.devise, count(*) AS n,
           count(*) FILTER (WHERE f.statut = 'saisie') AS non_controlees,
           sum(f.montant_ht_facture) AS facture,
           sum(f.montant_attendu) AS attendu,
           sum(f.ecart_total) AS ecart,
           sum(f.montant_reclame) AS reclame
      FROM public.factures_fournisseur f
     WHERE f.periode_debut <= p_fin AND f.periode_fin >= p_debut
     GROUP BY f.devise
  ),
  lignes AS (
    SELECT l.* FROM dr, pt, im, iv, LATERAL (VALUES
      (10, 'Heures pointées', 'Heures de marche pointées', pt.heures, 'h', NULL::integer, 'pointages des fiches terrain (D-028)', NULL::text, dr.pointages),
      (11, 'Heures pointées', 'Engins pointés', pt.engins::numeric, 'engins', NULL, 'pointages des fiches terrain (D-028)', NULL, dr.pointages),
      (12, 'Heures pointées', 'Fiches de pointage', pt.fiches::numeric, 'fiches', NULL, 'fiches terrain (D-028)', NULL, dr.pointages),
      (20, 'Immobilisations', 'Immobilisations déclarées', im.declarees::numeric, 'immobilisations', NULL, 'immobilisations (D-022)', NULL, dr.maint),
      (21, 'Immobilisations', 'En cours à la fin de la période', im.en_cours::numeric, 'engins', NULL, 'immobilisations (D-022)', NULL, dr.maint),
      (22, 'Immobilisations', 'Heures d''immobilisation', im.heures, 'h', NULL, 'immobilisations (D-022)', 'Bornées à la période et à l''heure actuelle', dr.maint),
      (23, 'Immobilisations', 'Dont imputables au loueur', im.h_loueur, 'h', NULL, 'immobilisations (D-022)', NULL, dr.maint),
      (24, 'Immobilisations', 'Dont imputables à l''exploitant', im.h_exploitant, 'h', NULL, 'immobilisations (D-022)', NULL, dr.maint),
      (25, 'Immobilisations', 'Dont imputation à déterminer', im.h_a_determiner, 'h', NULL, 'immobilisations (D-022)', NULL, dr.maint),
      (26, 'Immobilisations', 'Dont imputables à CBG', im.h_cbg, 'h', NULL, 'immobilisations (D-022, D-278)', NULL, dr.maint),
      (27, 'Immobilisations', 'Dont imputation partagée', im.h_partagee, 'h', NULL, 'immobilisations (D-022, D-278)',
           'Part du loueur à arbitrer au rapprochement, jamais calculée', dr.maint),
      (30, 'Interventions', 'Interventions demandées', iv.demandees::numeric, 'interventions', NULL, 'interventions_loueur (D-049)', NULL, dr.interventions),
      (31, 'Interventions', 'En attente de prise en charge', iv.en_attente::numeric, 'interventions', NULL, 'interventions_loueur (D-049)', NULL, dr.interventions),
      (32, 'Interventions', 'Terminées', iv.terminees::numeric, 'interventions', NULL, 'interventions_loueur (D-049)', NULL, dr.interventions),
      (33, 'Interventions', 'Remises en service validées', iv.validees::numeric, 'interventions', NULL, 'interventions_loueur (D-049)', NULL, dr.interventions),
      (34, 'Interventions', 'Délai moyen de prise en charge', iv.delai_moyen, 'h', NULL, 'interventions_loueur (D-049)', NULL, dr.interventions),
      (35, 'Interventions', 'Hors délai contractuel', iv.hors_delai::numeric, 'interventions', iv.sans_delai::integer, 'interventions_loueur (D-049)',
           CASE WHEN iv.sans_delai > 0 THEN iv.sans_delai || ' intervention(s) sans délai contractuel saisi' END, dr.interventions)
    ) AS l(rang, section, indicateur, valeur, unite, manquants, source, remarque, visible)
    UNION ALL
    SELECT 40 + (row_number() OVER (ORDER BY ff.devise))::integer * 10 + k.r, 'Factures du loueur', k.libelle || ' (' || ff.devise || ')', k.v, k.u,
           k.m, 'factures_fournisseur (D-032)', k.rq, dr.factures
      FROM ff, dr, LATERAL (VALUES
        (0, 'Factures reçues', ff.n::numeric, 'factures', NULL::integer, 'Toutes les factures de la période, sans ventilation par site'),
        (1, 'Montant facturé HT', ff.facture, ff.devise, NULL, NULL::text),
        (2, 'Montant attendu au contrôle', ff.attendu, ff.devise, ff.non_controlees::integer,
            CASE WHEN ff.non_controlees > 0 THEN ff.non_controlees || ' facture(s) non contrôlée(s)' END),
        (3, 'Écart constaté', ff.ecart, ff.devise, ff.non_controlees::integer, NULL),
        (4, 'Montant réclamé', ff.reclame, ff.devise, NULL, NULL)
      ) AS k(r, libelle, v, u, m, rq)
    UNION ALL
    SELECT 50, 'Factures du loueur', 'Factures reçues', NULL::numeric, 'factures', NULL::integer, 'factures_fournisseur (D-032)', NULL, dr.factures
      FROM dr WHERE NOT EXISTS (SELECT 1 FROM ff)
  )
  SELECT l.rang, l.section, l.indicateur,
         CASE WHEN l.visible THEN l.valeur END, l.unite, CASE WHEN l.visible THEN l.manquants END, l.source,
         CASE WHEN NOT l.visible THEN 'Non visible avec vos droits de lecture'
              ELSE coalesce(l.remarque, CASE WHEN l.valeur IS NULL THEN 'Sans données' END) END
    FROM lignes l
   ORDER BY l.rang;
$$;

-- 8. Etat contradictoire Neemba (reprise de 20261206140000) : heures CBG et partagees -----
CREATE OR REPLACE FUNCTION public.etat_neemba_donnees(
  p_site uuid, p_du date, p_au date, p_sections jsonb,
  OUT o_corps jsonb, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_t0 timestamptz := (p_du::timestamp AT TIME ZONE 'UTC');
  v_t1 timestamptz := ((p_au + 1)::timestamp AT TIME ZONE 'UTC');
  v_engins jsonb; v_tot jsonb; v_immo jsonb; v_interv jsonb; v_fact jsonb;
  v_nb_loues integer; v_ids uuid[];
BEGIN
  SELECT coalesce(array_agg(v.id), '{}'::uuid[]) INTO v_ids
    FROM public.vehicles v
    LEFT JOIN public.contrats c ON c.id = v.contrat_id
   WHERE (v.propriete = 'loue' OR c.nature = 'location')
     AND (p_site IS NULL OR v.site_id = p_site);
  v_nb_loues := cardinality(v_ids);

  WITH h AS (
    SELECT p.vehicle_id,
           sum(p.heures_marche) FILTER (WHERE fi.etat IN ('validee', 'archivee')) AS valides,
           sum(p.heures_marche) FILTER (WHERE fi.etat NOT IN ('validee', 'archivee')) AS non_valides
      FROM public.pointages_engins p
      JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
     WHERE fi.date_fiche BETWEEN p_du AND p_au
       AND p.vehicle_id = ANY (v_ids)
     GROUP BY p.vehicle_id),
  im AS (
    SELECT x.vehicle_id,
           sum(x.episodes)::integer AS episodes,
           sum(x.heures) FILTER (WHERE x.imputation = 'loueur') AS h_loueur,
           sum(x.heures) FILTER (WHERE x.imputation = 'exploitant') AS h_exploitant,
           sum(x.heures) FILTER (WHERE x.imputation = 'a_determiner') AS h_a_determiner,
           sum(x.heures) FILTER (WHERE x.imputation = 'cbg') AS h_cbg,
           sum(x.heures) FILTER (WHERE x.imputation = 'partagee') AS h_partagee
      FROM public.heures_immobilisation(v_t0, v_t1) x
     WHERE x.vehicle_id = ANY (v_ids)
     GROUP BY x.vehicle_id),
  it AS (
    SELECT i.vehicle_id, count(*)::integer AS demandes,
           count(*) FILTER (WHERE i.statut = 'remise_validee')::integer AS remises_validees
      FROM public.interventions_loueur i
     WHERE i.demande_le >= v_t0 AND i.demande_le < v_t1
       AND i.vehicle_id = ANY (v_ids)
     GROUP BY i.vehicle_id),
  l AS (
    SELECT e.registration, h.valides, h.non_valides, im.episodes, im.h_loueur, im.h_exploitant, im.h_a_determiner,
           im.h_cbg, im.h_partagee,
           it.demandes, it.remises_validees,
           (h.valides IS NOT NULL OR im.episodes IS NOT NULL OR it.demandes IS NOT NULL) AS actif,
           jsonb_build_object(
             'engin', e.registration, 'contrat', c.reference,
             'heures_marche', h.valides, 'heures_non_validees', h.non_valides,
             'immobilisations', im.episodes, 'heures_immo_loueur', im.h_loueur,
             'heures_immo_exploitant', im.h_exploitant, 'heures_immo_a_determiner', im.h_a_determiner,
             'heures_immo_cbg', im.h_cbg, 'heures_immo_partagee', im.h_partagee,
             'interventions', it.demandes, 'interventions_remises', it.remises_validees) AS j
      FROM public.vehicles e
      LEFT JOIN public.contrats c ON c.id = e.contrat_id
      LEFT JOIN h ON h.vehicle_id = e.id
      LEFT JOIN im ON im.vehicle_id = e.id
      LEFT JOIN it ON it.vehicle_id = e.id
     WHERE e.id = ANY (v_ids))
  SELECT coalesce(jsonb_agg(l.j ORDER BY l.registration), '[]'::jsonb),
         jsonb_build_object(
           'engins_loues', count(*), 'engins_actifs', count(*) FILTER (WHERE l.actif),
           'heures_marche', sum(l.valides), 'heures_non_validees', sum(l.non_valides),
           'immobilisations', sum(l.episodes), 'heures_immo_loueur', sum(l.h_loueur),
           'heures_immo_exploitant', sum(l.h_exploitant), 'heures_immo_a_determiner', sum(l.h_a_determiner),
           'heures_immo_cbg', sum(l.h_cbg), 'heures_immo_partagee', sum(l.h_partagee),
           'interventions', sum(l.demandes), 'interventions_remises', sum(l.remises_validees)),
         count(*) FILTER (WHERE l.actif)::integer
    INTO v_engins, v_tot, o_nb
    FROM l;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'engin', e.registration,
           'debut', to_char(i.debut AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'fin', to_char(i.fin AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'cause', i.cause, 'imputation', i.imputation, 'statut', i.statut,
           'reference_loueur', i.reference_loueur,
           'heures_periode', round((extract(epoch FROM least(coalesce(i.fin, now()), v_t1) - greatest(i.debut, v_t0)) / 3600)::numeric, 2))
           ORDER BY i.debut, e.registration), '[]'::jsonb)
    INTO v_immo
    FROM public.immobilisations i
    JOIN public.vehicles e ON e.id = i.vehicle_id AND e.id = ANY (v_ids)
   WHERE i.statut <> 'annulee' AND i.debut < v_t1 AND coalesce(i.fin, now()) > v_t0
     AND least(coalesce(i.fin, now()), v_t1) > greatest(i.debut, v_t0);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'numero', i.numero, 'engin', e.registration,
           'demande_le', to_char(i.demande_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'prise_en_charge_le', to_char(i.prise_en_charge_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'fin_le', to_char(i.fin_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'remise_validee_le', to_char(i.remise_validee_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'delai_contractuel_h', i.delai_contractuel_heures,
           'delai_prise_en_charge_h', CASE WHEN i.prise_en_charge_le IS NOT NULL
             THEN round((extract(epoch FROM i.prise_en_charge_le - i.demande_le) / 3600)::numeric, 2) END,
           'statut', i.statut)
           ORDER BY i.demande_le, i.numero), '[]'::jsonb)
    INTO v_interv
    FROM public.interventions_loueur i
    JOIN public.vehicles e ON e.id = i.vehicle_id AND e.id = ANY (v_ids)
   WHERE i.demande_le >= v_t0 AND i.demande_le < v_t1;

  -- Factures du loueur controlees (D-032) qui chevauchent la periode, pour
  -- les contrats des engins du perimetre.
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'numero', f.numero_fournisseur, 'contrat', c.reference,
           'periode', to_char(f.periode_debut, 'DD/MM/YYYY') || ' au ' || to_char(f.periode_fin, 'DD/MM/YYYY'),
           'montant_facture', f.montant_ht_facture, 'montant_attendu', f.montant_attendu,
           'ecart', f.ecart_total, 'statut', f.statut)
           ORDER BY f.periode_debut, f.numero_fournisseur), '[]'::jsonb)
    INTO v_fact
    FROM public.factures_fournisseur f
    JOIN public.contrats c ON c.id = f.contrat_id
   WHERE f.statut <> 'saisie'
     AND f.periode_debut <= p_au AND f.periode_fin >= p_du
     AND f.contrat_id IN (SELECT e.contrat_id FROM public.vehicles e WHERE e.id = ANY (v_ids) AND e.contrat_id IS NOT NULL);

  o_corps := jsonb_build_object(
    'tableaux', jsonb_build_array(
      jsonb_build_object('cle', 'engins', 'titre', 'Par engin loue',
        'colonnes', public.document_colonnes(p_sections, 'engins'), 'lignes', v_engins),
      jsonb_build_object('cle', 'immobilisations', 'titre', 'Immobilisations sur la periode',
        'colonnes', public.document_colonnes(p_sections, 'immobilisations'), 'lignes', v_immo),
      jsonb_build_object('cle', 'interventions', 'titre', 'Interventions demandees au loueur',
        'colonnes', public.document_colonnes(p_sections, 'interventions'), 'lignes', v_interv),
      jsonb_build_object('cle', 'factures', 'titre', 'Factures du loueur controlees (D-032)',
        'colonnes', public.document_colonnes(p_sections, 'factures'), 'lignes', v_fact)),
    'totaux', v_tot,
    'engins_loues', v_nb_loues,
    'notes', jsonb_build_array(
      'Engins loues : registre Flotte (propriete loue ou contrat de location) ; un engin non renseigne au registre n''apparait pas.',
      'Heures de marche : pointages des fiches validees de la periode ; heures non validees pour information, jamais comptees.',
      'Immobilisations : hors annulees, heures comprises dans la periode (UTC) par imputation ; une immobilisation ouverte compte jusqu''a l''heure de generation.',
      'Interventions : demandes au loueur de la periode, tous etats ; delai de prise en charge mesure entre la demande et la prise en charge.',
      'Factures : factures du loueur controlees (hors saisie) qui chevauchent la periode ; ecart = facture moins attendu (D-032).'),
    'sources', jsonb_build_array('vehicles (propriete, contrat_id), contrats', 'pointages_engins, fiches_terrain (validee, archivee)',
      'heures_immobilisation, immobilisations', 'interventions_loueur', 'factures_fournisseur'));
END;
$$;

-- 9. Disponibilite des engins (reprise de 20270116100000) : deux colonnes en fin ----------
DROP FUNCTION IF EXISTS public.disponibilite_engins(date, date, uuid);
CREATE FUNCTION public.disponibilite_engins(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (
  vehicle_id uuid, registration text, categorie text, site_id uuid,
  postes integer, heures_requises numeric,
  heures_arret_technique numeric, heures_arret_non_technique numeric, heures_arret_non_classees numeric,
  arrets_non_classes integer, heures_arret_total numeric,
  heures_arret_loueur numeric, heures_arret_exploitant numeric, heures_arret_a_determiner numeric,
  dm_pct numeric, do_pct numeric, indisponibilite_loueur_pct numeric,
  pointages integer, heures_marche numeric, utilisation_pct numeric,
  pannes integer, mtbf_heures numeric, arrets_techniques_clos integer, mttr_heures numeric,
  causes_non_classees text[],
  fiabilite text, raison text, periode text, source text, calcule_le timestamptz,
  heures_arret_cbg numeric, heures_arret_partagee numeric)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_t0 timestamptz := p_debut::timestamp AT TIME ZONE 'UTC';
  v_t1 timestamptz := least((p_fin + 1)::timestamp AT TIME ZONE 'UTC', now());
  -- Revue PR #192 : sans lecture des immobilisations (RLS maintenance), aucun
  -- arret n'est visible ; DM et DO seraient de 100 % a tort. Tout ce qui
  -- depend des arrets est alors NULL, avec la raison.
  -- D-276 : les immobilisations sont aussi lisibles par le module contrats
  -- (politique lecture_contrats) ; le drapeau suit la RLS, sinon le MTTR
  -- sortirait calcule alors que le reste serait declare non lisible.
  v_lit_maint boolean := public.has_module_view('maintenance') OR public.has_module_view('contracts') OR public.is_admin();
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
  WITH engins AS (
    SELECT v.id, v.registration, v.vehicle_type, v.site_id
      FROM public.vehicles v
     WHERE v.status::text <> 'sold' AND (p_site IS NULL OR v.site_id = p_site)
  ),
  -- Intervalles des postes, bornes a la periode et a l'heure actuelle.
  intervalles_postes AS (
    SELECT p.site_id,
           tstzrange(greatest(d.debut, v_t0), least(d.debut + d.duree, v_t1)) AS r
      FROM public.postes p
      JOIN public.work_shifts ws ON ws.id = p.shift_id,
      LATERAL (SELECT (p.date_poste + ws.start_time) AT TIME ZONE 'UTC' AS debut,
                      CASE WHEN ws.end_time > ws.start_time THEN ws.end_time - ws.start_time
                           ELSE ws.end_time - ws.start_time + interval '24 hours' END AS duree) d
     WHERE p.date_poste BETWEEN p_debut - 1 AND p_fin
       AND d.debut < v_t1 AND d.debut + d.duree > v_t0
  ),
  requis AS (
    SELECT ip.site_id, count(*)::integer AS nb, range_agg(ip.r) AS mr
      FROM intervalles_postes ip WHERE NOT isempty(ip.r) GROUP BY ip.site_id
  ),
  classes AS (SELECT c.cause, c.classe FROM public.v_classes_causes_arret c),
  immo AS (
    SELECT i.id, i.vehicle_id, i.cause, i.imputation, i.debut, i.fin, i.statut,
           coalesce(cl.classe, 'non_classee') AS classe,
           tstzrange(i.debut, coalesce(i.fin, now())) AS r
      FROM public.immobilisations i
      JOIN engins e ON e.id = i.vehicle_id
      LEFT JOIN classes cl ON cl.cause = i.cause
     WHERE i.statut <> 'annulee' AND i.debut < v_t1 AND coalesce(i.fin, now()) > v_t0
  ),
  arrets AS (
    SELECT im.vehicle_id,
           range_agg(im.r) AS tout,
           range_agg(im.r) FILTER (WHERE im.classe = 'technique') AS tech,
           range_agg(im.r) FILTER (WHERE im.classe = 'non_technique') AS non_tech,
           range_agg(im.r) FILTER (WHERE im.classe = 'non_classee') AS non_cl,
           range_agg(im.r) FILTER (WHERE im.imputation = 'loueur') AS loueur,
           range_agg(im.r) FILTER (WHERE im.imputation = 'exploitant') AS exploitant,
           range_agg(im.r) FILTER (WHERE im.imputation = 'a_determiner') AS a_det,
           range_agg(im.r) FILTER (WHERE im.imputation = 'cbg') AS cbg,
           range_agg(im.r) FILTER (WHERE im.imputation = 'partagee') AS partagee,
           count(*) FILTER (WHERE im.classe = 'non_classee')::integer AS nb_non_cl,
           array_agg(DISTINCT im.cause) FILTER (WHERE im.classe = 'non_classee') AS causes_nc,
           count(*) FILTER (WHERE im.cause = 'panne' AND im.debut >= v_t0)::integer AS pannes,
           count(*) FILTER (WHERE im.cause = 'panne' AND im.debut >= v_t0 AND im.statut = 'cloturee')::integer AS clos,
           avg(extract(epoch FROM im.fin - im.debut) / 3600)
             FILTER (WHERE im.cause = 'panne' AND im.debut >= v_t0 AND im.statut = 'cloturee') AS mttr
      FROM immo im GROUP BY im.vehicle_id
  ),
  marche AS (
    SELECT pe.vehicle_id, count(*)::integer AS nb, sum(pe.heures_marche) AS heures
      FROM public.pointages_engins pe
      JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
      JOIN engins e ON e.id = pe.vehicle_id
     WHERE fi.etat IN ('validee', 'archivee') AND fi.date_fiche BETWEEN p_debut AND p_fin
     GROUP BY pe.vehicle_id
  ),
  calc AS (
    SELECT e.id, e.registration, e.vehicle_type, e.site_id, rq.nb,
           public.heures_intervalles(rq.mr) AS h_req,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.tech), 0) END AS h_tech,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.non_tech), 0) END AS h_non_tech,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.non_cl), 0) END AS h_non_cl,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.tout), 0) END AS h_tout,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.loueur), 0) END AS h_loueur,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.exploitant), 0) END AS h_exploitant,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.a_det), 0) END AS h_a_det,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.cbg), 0) END AS h_cbg,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.partagee), 0) END AS h_partagee,
           coalesce(a.nb_non_cl, 0) AS nb_non_cl, a.causes_nc,
           CASE WHEN v_lit_maint THEN coalesce(a.pannes, 0) END AS pannes,
           CASE WHEN v_lit_maint THEN coalesce(a.clos, 0) END AS clos, a.mttr,
           coalesce(m.nb, 0) AS nb_pt, m.heures AS h_marche
      FROM engins e
      LEFT JOIN requis rq ON rq.site_id = e.site_id
      LEFT JOIN arrets a ON a.vehicle_id = e.id
      LEFT JOIN marche m ON m.vehicle_id = e.id
  )
  SELECT c.id, c.registration, c.vehicle_type, c.site_id,
         coalesce(c.nb, 0), round(c.h_req, 2),
         round(c.h_tech, 2), round(c.h_non_tech, 2), round(c.h_non_cl, 2), c.nb_non_cl, round(c.h_tout, 2),
         round(c.h_loueur, 2), round(c.h_exploitant, 2), round(c.h_a_det, 2),
         CASE WHEN c.h_req > 0 AND c.h_tech IS NOT NULL THEN round(greatest(0, 1 - c.h_tech / c.h_req) * 100, 1) END,
         CASE WHEN c.h_req > 0 AND c.h_tout IS NOT NULL THEN round(greatest(0, 1 - c.h_tout / c.h_req) * 100, 1) END,
         CASE WHEN c.h_req > 0 AND c.h_loueur IS NOT NULL THEN round(c.h_loueur / c.h_req * 100, 1) END,
         c.nb_pt, round(c.h_marche, 2),
         CASE WHEN c.h_marche IS NOT NULL AND c.h_req - c.h_tout > 0 THEN round(c.h_marche / (c.h_req - c.h_tout) * 100, 1) END,
         c.pannes,
         CASE WHEN c.pannes > 0 AND c.h_marche IS NOT NULL THEN round(c.h_marche / c.pannes, 1) END,
         c.clos,
         round(c.mttr::numeric, 1),
         coalesce(c.causes_nc, ARRAY[]::text[]),
         CASE WHEN NOT v_lit_maint OR NOT coalesce(c.h_req > 0, false) THEN 'sans_donnees'
              WHEN c.nb_non_cl > 0 OR c.h_marche IS NULL THEN 'partielle'
              ELSE 'mesure' END,
         nullif(concat_ws(' ; ',
           CASE WHEN NOT v_lit_maint THEN 'immobilisations non lisibles avec vos droits : arrets, DM, DO, utilisation, MTBF et MTTR non calculables' END,
           CASE WHEN c.site_id IS NULL THEN 'engin sans site : aucun poste de rattachement, DM et DO non calculables'
                WHEN NOT coalesce(c.h_req > 0, false) THEN 'aucun poste sur le site de l''engin dans la periode (non saisi ou non lisible avec vos droits) : DM et DO non calculables' END,
           CASE WHEN c.nb_non_cl > 0 THEN c.nb_non_cl || ' arret(s) de cause non classee (' || array_to_string(c.causes_nc, ', ')
                || ') exclu(s) de la DM : classement a parametrer' END,
           CASE WHEN c.h_marche IS NULL THEN 'aucun pointage valide : heures de marche, utilisation et MTBF non calculables' END,
           CASE WHEN c.h_marche IS NOT NULL AND c.pannes = 0 THEN 'aucune panne (cause panne) commencee dans la periode : MTBF non calculable' END,
           CASE WHEN c.clos = 0 AND c.pannes > 0 THEN 'aucune panne cloturee : MTTR non calculable' END), ''),
         to_char(p_debut, 'DD/MM/YYYY') || ' au ' || to_char(p_fin, 'DD/MM/YYYY'),
         'postes et work_shifts (heures requises) ; immobilisations et classes_causes_arret (arrets) ; pointages_engins des fiches validees (heures de marche)',
         now(),
         round(c.h_cbg, 2), round(c.h_partagee, 2)
    FROM calc c
   ORDER BY c.registration;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.disponibilite_engins(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.disponibilite_engins(date, date, uuid) TO authenticated, service_role;

-- 10. Controle des factures du loueur (reprise de 20261225100000) : constat partage -------
CREATE OR REPLACE FUNCTION public.controler_facture_fournisseur(p_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  f public.factures_fournisseur;
  v_version uuid;
  l public.factures_fournisseur_lignes;
  v_quantite numeric;
  v_unite text;
  v_taux numeric;
  v_arret numeric;
  v_partage numeric;
  v_constat text;
  v_unite_facturee text;
  v_retour boolean;
  v_livres integer;
  v_valides integer;
  v_charge numeric;
  v_retour_km numeric;
  v_sans_retour integer;
  v_hors numeric;
  -- T1-09, T1-11 (D-192) : ventilation par version du contrat en vigueur.
  s record;
  v_q_seg numeric;
  v_montant numeric;
  v_taux_ref numeric;
  v_taux_varie boolean;
  v_unite_ref text;
  v_unite_varie boolean;
  v_seg integer;
  v_sans_hp integer;
  v_tol numeric;
  v_pointe boolean;
  v_livres_total integer;
BEGIN
  -- D-226 : garde de site (facture Neemba controlee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.facture_fournisseur_site_permise(p_id));
  IF NOT public.has_module_write('contracts') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO f FROM public.factures_fournisseur WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR f.statut NOT IN ('saisie', 'controlee') THEN
    RAISE EXCEPTION 'Facture introuvable ou deja notifiee' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.factures_fournisseur_lignes WHERE facture_id = p_id) THEN
    RAISE EXCEPTION 'Saisir les lignes de la facture avant le controle' USING ERRCODE = '22023';
  END IF;
  -- Tolerance d'ecart (pourcentage du montant attendu) : sans valeur valide,
  -- tout ecart non nul reste reclame (aucune valeur supposee).
  SELECT CASE WHEN (s2.value ->> 'value') ~ '^\d+(\.\d+)?$' THEN (s2.value ->> 'value')::numeric END
    INTO v_tol FROM public.settings s2 WHERE s2.key = 'tolerance_controle_loueur_pct';

  FOR l IN SELECT * FROM public.factures_fournisseur_lignes WHERE facture_id = p_id LOOP
    v_constat := NULL;
    v_quantite := NULL;
    v_unite := NULL;
    v_taux := NULL;
    v_arret := NULL;
    v_retour := NULL;
    -- Lignes v1 : quantite non renseignee mais heures presentes = heures.
    v_unite_facturee := coalesce(l.unite_facturee,
                                 CASE WHEN l.quantite_facturee IS NOT NULL THEN NULL ELSE 'heure' END);
    IF l.vehicle_id IS NULL THEN
      v_constat := 'Ligne sans engin : non controlee';
    ELSE
      -- Segments de la periode par version du contrat en vigueur (T1-09) :
      -- chaque jour suit la version dont la date d'effet est la plus recente.
      v_quantite := NULL; v_montant := NULL; v_taux_ref := NULL; v_taux_varie := false;
      v_unite_ref := NULL; v_unite_varie := false; v_seg := 0; v_hors := NULL; v_arret := NULL; v_pointe := false; v_livres_total := 0;
      FOR s IN
        WITH jours AS (
          SELECT d::date AS jour, public.version_contrat_applicable(f.contrat_id, d::date) AS version_id
            FROM generate_series(f.periode_debut::timestamp, f.periode_fin::timestamp, interval '1 day') d
        )
        SELECT version_id, min(jour) AS debut, max(jour) AS fin FROM jours GROUP BY version_id ORDER BY min(jour)
      LOOP
        v_seg := v_seg + 1;
        v_taux := NULL; v_unite := NULL; v_retour := NULL; v_q_seg := NULL;
        IF s.version_id IS NULL THEN
          -- Revue : un segment sans version ne bloque la ligne que s'il porte
          -- une activite de l'engin (pointage ou voyage livre) ; sinon il
          -- compte pour 0 et reste signale.
          IF EXISTS (SELECT 1 FROM public.pointages_engins p JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
                      WHERE p.vehicle_id = l.vehicle_id AND fi.date_fiche BETWEEN s.debut AND s.fin)
             OR EXISTS (SELECT 1 FROM public.trips t WHERE t.vehicle_id = l.vehicle_id
                         AND t.planned_date BETWEEN s.debut AND s.fin
                         AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('Activite sans version du contrat en vigueur du %s au %s : non verifiable', to_char(s.debut, 'DD/MM/YYYY'), to_char(s.fin, 'DD/MM/YYYY')));
            v_montant := NULL; v_quantite := NULL; v_taux_ref := NULL;
            EXIT;
          END IF;
          v_constat := concat_ws(' ; ', v_constat,
            format('Aucune version du contrat du %s au %s (aucune activite de l''engin)', to_char(s.debut, 'DD/MM/YYYY'), to_char(s.fin, 'DD/MM/YYYY')));
          CONTINUE;
        END IF;
        -- Tarif de l'engin : par engin d'abord, puis categorie (D-033).
        SELECT t.prix, t.unite, t.km_retour_vide_facturable INTO v_taux, v_unite, v_retour
          FROM public.contrat_tarifs t
         WHERE t.version_id = s.version_id
           AND (t.engin = l.vehicle_id
                OR (t.engin IS NULL AND t.categorie_materiel IS NOT NULL
                    AND l.categorie_materiel IS NOT NULL
                    AND lower(t.categorie_materiel) = lower(l.categorie_materiel)))
         ORDER BY (t.engin IS NOT DISTINCT FROM l.vehicle_id) DESC, t.ordre
         LIMIT 1;
        IF v_taux IS NULL THEN
          -- Tarif unique de la version (sans engin ni categorie) : retenu
          -- seulement s'il est seul, pour ne pas choisir arbitrairement.
          SELECT CASE WHEN count(*) = 1 THEN max(prix) END,
                 CASE WHEN count(*) = 1 THEN max(unite) END,
                 CASE WHEN count(*) = 1 THEN bool_and(km_retour_vide_facturable) END
            INTO v_taux, v_unite, v_retour
            FROM public.contrat_tarifs
           WHERE version_id = s.version_id AND engin IS NULL AND categorie_materiel IS NULL;
        END IF;
        IF v_taux IS NULL THEN
          v_constat := concat_ws(' ; ', v_constat, 'Tarif du contrat introuvable pour cet engin');
          v_montant := NULL; v_quantite := NULL; v_taux_ref := NULL;
          EXIT;
        END IF;
        IF v_unite_ref IS NULL THEN v_unite_ref := v_unite; ELSIF v_unite_ref <> v_unite THEN v_unite_varie := true; END IF;
        IF v_taux_ref IS NULL THEN v_taux_ref := v_taux; ELSIF v_taux_ref <> v_taux THEN v_taux_varie := true; END IF;

        IF v_unite = 'heure' THEN
          -- T1-11 : heures productives des fiches validees (D-033 : heure
          -- productive eligible), plus les heures de marche. Un pointage
          -- valide sans heures productives rend la quantite non verifiable.
          SELECT sum(p.heures_productives) FILTER (WHERE fi.etat IN ('validee', 'archivee')),
                 (count(*) FILTER (WHERE fi.etat IN ('validee', 'archivee') AND p.heures_productives IS NULL))::integer,
                 sum(p.heures_marche) FILTER (WHERE fi.etat NOT IN ('validee', 'archivee'))
            INTO v_q_seg, v_sans_hp, v_hors
            FROM public.pointages_engins p
            JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
           WHERE p.vehicle_id = l.vehicle_id AND fi.date_fiche BETWEEN s.debut AND s.fin;
          v_arret := coalesce(v_arret, 0) + coalesce((SELECT sum(heures) FROM public.heures_immobilisation(s.debut::timestamptz, (s.fin + 1)::timestamptz) h
            WHERE h.vehicle_id = l.vehicle_id AND h.imputation = 'loueur'), 0);
          IF v_sans_hp > 0 THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s pointage(s) valide(s) sans heures productives : a completer, heures non verifiables', v_sans_hp));
            v_q_seg := NULL;
          ELSIF v_q_seg IS NULL THEN
            v_q_seg := 0;  -- segment sans pointage valide ; constat global apres la boucle
          ELSE
            v_pointe := true;
          END IF;
          IF v_hors IS NOT NULL THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s h pointees sur des fiches non validees ou annulees : non comptees', round(v_hors, 2)));
          END IF;
        ELSIF v_unite = 'km' THEN
          -- Distances facturables des voyages livres (D-043) : rien n'est
          -- estime si une distance validee ou la regle du retour manque.
          SELECT count(*)::integer, count(d.trip_id)::integer, sum(d.validee_charge_km), sum(d.validee_retour_km),
                 (count(*) FILTER (WHERE d.trip_id IS NOT NULL AND d.validee_retour_km IS NULL))::integer
            INTO v_livres, v_valides, v_charge, v_retour_km, v_sans_retour
            FROM public.trips t LEFT JOIN public.v_distances_voyage d ON d.trip_id = t.id
           WHERE t.vehicle_id = l.vehicle_id AND t.planned_date BETWEEN s.debut AND s.fin
             AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED');
          v_livres_total := v_livres_total + v_livres;
          IF v_livres = 0 THEN
            v_q_seg := 0;
          ELSIF v_valides < v_livres THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s voyage(s) livre(s) sans distance validee : kilometres non verifiables', v_livres - v_valides));
          ELSIF v_retour IS NULL THEN
            v_constat := concat_ws(' ; ', v_constat, 'Regle du retour a vide non renseignee au tarif : kilometres non verifiables');
          ELSIF v_retour AND v_sans_retour > 0 THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s voyage(s) sans distance de retour validee : kilometres non verifiables', v_sans_retour));
          ELSE
            v_q_seg := v_charge + CASE WHEN v_retour THEN coalesce(v_retour_km, 0) ELSE 0 END;
          END IF;
        ELSE
          v_constat := concat_ws(' ; ', v_constat,
            format('Unite %s du tarif : controle automatique non prevu', v_unite));
        END IF;

        IF v_q_seg IS NULL THEN
          v_quantite := NULL; v_montant := NULL;
          EXIT;
        END IF;
        v_quantite := coalesce(v_quantite, 0) + v_q_seg;
        v_montant := coalesce(v_montant, 0) + v_q_seg * v_taux;
      END LOOP;

      IF v_unite_varie THEN
        v_constat := concat_ws(' ; ', v_constat, 'Unite du tarif differente selon la version : quantites non additionnables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      IF v_unite_ref = 'heure' AND v_quantite IS NOT NULL AND NOT v_pointe THEN
        v_constat := concat_ws(' ; ', v_constat, 'Aucun pointage valide sur la periode : heures non verifiables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      IF v_unite_ref = 'km' AND v_livres_total = 0 AND v_quantite IS NOT NULL THEN
        v_constat := concat_ws(' ; ', v_constat, 'Aucun voyage livre sur la periode : kilometres non verifiables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      v_unite := v_unite_ref;
      v_taux := CASE WHEN v_taux_varie THEN NULL ELSE v_taux_ref END;
      IF v_taux_varie AND v_montant IS NOT NULL THEN
        v_constat := concat_ws(' ; ', v_constat,
          format('Tarif ventile sur %s versions du contrat : montant attendu par periode de version', v_seg));
      END IF;

      IF v_unite_facturee IS NOT NULL AND v_unite IS NOT NULL AND v_unite_facturee <> v_unite THEN
        v_constat := concat_ws(' ; ', v_constat,
          format('Facturee en %s, contrat en %s : quantites non comparables', v_unite_facturee, v_unite));
      END IF;
      -- D-278 : arret partage sur la periode de la facture, quelle que soit l'unite du tarif,
      -- un seul constat par ligne ; information seulement : aucune part n'est calculee,
      -- deduite ni ajoutee aux heures d'arret loueur, aucun montant ne change.
      SELECT sum(h.heures) INTO v_partage
        FROM public.heures_immobilisation(f.periode_debut::timestamptz, (f.periode_fin + 1)::timestamptz) h
       WHERE h.vehicle_id = l.vehicle_id AND h.imputation = 'partagee';
      IF v_partage > 0 THEN
        v_constat := concat_ws(' ; ', v_constat,
          format('%s h d''immobilisation a imputation partagee : part du loueur a arbitrer (hors heures d''arret loueur)', round(v_partage, 2)));
      END IF;
    END IF;

    UPDATE public.factures_fournisseur_lignes SET
      quantite_attendue = round(v_quantite, 2),
      unite_attendue = v_unite,
      heures_attendues = CASE WHEN v_unite = 'heure' THEN round(v_quantite, 2) END,
      taux_attendu = v_taux, heures_arret_loueur = round(v_arret, 2),
      montant_attendu = round(v_montant, 2),
      ecart = CASE WHEN v_montant IS NOT NULL THEN round(l.montant_facture - v_montant, 2) END,
      constat = v_constat
    WHERE id = l.id;
  END LOOP;

  UPDATE public.factures_fournisseur SET
    statut = 'controlee', controle_le = now(), controle_par = auth.uid(),
    montant_attendu = (SELECT sum(montant_attendu) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id),
    ecart_total = (SELECT sum(ecart) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id),
    -- Ecart dans la tolerance parametree : signale, non reclame (T1-11).
    montant_reclame = (SELECT coalesce(sum(ecart) FILTER (WHERE ecart > 0
                         AND (v_tol IS NULL OR ecart > v_tol / 100 * montant_attendu)), 0)
                         FROM public.factures_fournisseur_lignes WHERE facture_id = p_id)
  WHERE id = p_id;
  RETURN (SELECT montant_reclame FROM public.factures_fournisseur WHERE id = p_id);
END;
$function$;
