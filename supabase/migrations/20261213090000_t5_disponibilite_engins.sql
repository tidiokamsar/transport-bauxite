/*
  # T5-01, T5-02 : causes d'arret classees, disponibilite mecanique et
  # operationnelle, MTBF et MTTR sur heures de marche (D-197 proposee)

  Constat (doc 12 K-30, K-31, K-41 ; doc 11 « NON CONFORME AU METIER ») :
  `fiabilite_engins` divise les arrets par les heures calendaires de la
  periode, compte toutes les causes dans une seule disponibilite et calcule
  le MTBF sur les heures calendaires moins les arrets.

  1. `classes_causes_arret` : classement technique / non technique de chaque
     cause d'immobilisation (`immobilisations.cause`, valeurs inchangees),
     versionne et immuable. AUCUNE valeur inseree : le classement est a
     parametrer par l'administrateur (`definir_classe_cause_arret`), apres
     avis de la maintenance et de Neemba. Une cause sans classe est
     « non classee » : exclue de la DM et comptee.
  2. `disponibilite_engins(debut, fin, site)` : par engin,
     - heures requises = union des intervalles des postes (`postes` et
       horaires de `work_shifts`) du site de l'engin, bornee a l'heure
       actuelle (regle a valider avec la maintenance et Neemba, T5-02) ;
     - arrets = immobilisations non annulees intersectees avec ces heures
       (jamais les heures calendaires), par classe et par imputation ;
     - DM = 1 - arrets techniques / heures requises ; DO = 1 - arrets toutes
       causes / heures requises ; indisponibilite imputable au loueur ;
     - heures de marche = pointages des fiches validees ou archivees ;
       utilisation = heures de marche / (heures requises - arrets) ;
     - MTBF = heures de marche / pannes (cause « panne » seulement : une
       attente de piece prolonge une panne, une maintenance planifiee n'est
       pas une defaillance) commencees dans la periode ; MTTR = duree moyenne
       de ces pannes cloturees ;
     - sans lecture des immobilisations (maintenance, administrateur) :
       arrets, DM, DO, utilisation, MTBF et MTTR NULL, fiabilite
       `sans_donnees`, raison dite (revue de la PR #192) ;
     - periode, source, fiabilite (`mesure`, `partielle`, `sans_donnees`),
       raison et heure de calcul sur chaque ligne.
     SECURITY INVOKER : RLS et perimetre (`site_permis`) du lecteur. Un poste
     non lisible rend les heures requises inconnues (raison affichee), jamais 0.
  3. `fiabilite_engins` est conservee (lue par `realise_engagements` et les
     rapports de contrat) ; son commentaire signale qu'elle ne mesure pas la
     DM. L'ecran de fiabilite lit la nouvelle fonction.

  Additive et idempotente. Retour arriere : DROP FUNCTION
  disponibilite_engins, definir_classe_cause_arret ; table conservee.
*/

-- 1. Referentiel de classement des causes d'arret
CREATE TABLE IF NOT EXISTS public.classes_causes_arret (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cause text NOT NULL CHECK (cause IN ('panne', 'maintenance_planifiee', 'pneumatique', 'accident', 'attente_piece', 'autre')),
  classe text NOT NULL CHECK (classe IN ('technique', 'non_technique')),
  version integer NOT NULL CHECK (version >= 1),
  motif text NOT NULL CHECK (btrim(motif) <> ''),
  defini_par uuid REFERENCES auth.users(id),
  defini_le timestamptz NOT NULL DEFAULT now(),
  UNIQUE (cause, version)
);
COMMENT ON TABLE public.classes_causes_arret IS
  'Classement technique / non technique des causes d''immobilisation (T5-01, D-197). Versionne, immuable ; aucune valeur par defaut. Ecriture : definir_classe_cause_arret (administrateur).';

ALTER TABLE public.classes_causes_arret ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.classes_causes_arret FROM anon, authenticated;
GRANT SELECT ON public.classes_causes_arret TO authenticated;
GRANT ALL ON public.classes_causes_arret TO service_role;
DROP POLICY IF EXISTS lecture ON public.classes_causes_arret;
CREATE POLICY lecture ON public.classes_causes_arret FOR SELECT TO authenticated
  USING (public.has_module_view('maintenance') OR public.has_module_view('reports') OR public.is_admin());

CREATE OR REPLACE FUNCTION public.classes_causes_arret_immuable()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'Classement des causes d''arret immuable : definir une nouvelle version' USING ERRCODE = '42501';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.classes_causes_arret_immuable() FROM PUBLIC, anon;
DROP TRIGGER IF EXISTS classes_causes_arret_immuable ON public.classes_causes_arret;
CREATE TRIGGER classes_causes_arret_immuable BEFORE UPDATE OR DELETE ON public.classes_causes_arret
  FOR EACH ROW EXECUTE FUNCTION public.classes_causes_arret_immuable();

-- Classe en vigueur : derniere version de chaque cause.
CREATE OR REPLACE VIEW public.v_classes_causes_arret WITH (security_invoker = true) AS
SELECT DISTINCT ON (c.cause) c.cause, c.classe, c.version, c.motif, c.defini_par, c.defini_le
  FROM public.classes_causes_arret c
 ORDER BY c.cause, c.version DESC;
REVOKE ALL ON public.v_classes_causes_arret FROM anon;
GRANT SELECT ON public.v_classes_causes_arret TO authenticated;

CREATE OR REPLACE FUNCTION public.definir_classe_cause_arret(p_cause text, p_classe text, p_motif text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_version integer;
  v_courante text;
  v_id uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Classement des causes d''arret reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_cause IS NULL OR p_cause NOT IN ('panne', 'maintenance_planifiee', 'pneumatique', 'accident', 'attente_piece', 'autre') THEN
    RAISE EXCEPTION 'Cause inconnue : %', p_cause USING ERRCODE = '22023';
  END IF;
  IF p_classe IS NULL OR p_classe NOT IN ('technique', 'non_technique') THEN
    RAISE EXCEPTION 'Classe inconnue : % (technique ou non_technique)', p_classe USING ERRCODE = '22023';
  END IF;
  IF p_motif IS NULL OR btrim(p_motif) = '' THEN
    RAISE EXCEPTION 'Motif requis' USING ERRCODE = '22023';
  END IF;
  -- Verrou par cause : deux definitions simultanees ne prennent pas la meme version.
  PERFORM pg_advisory_xact_lock(hashtext('classes_causes_arret:' || p_cause));
  SELECT c.classe, c.version INTO v_courante, v_version
    FROM public.classes_causes_arret c WHERE c.cause = p_cause ORDER BY c.version DESC LIMIT 1;
  IF v_courante = p_classe THEN
    RAISE EXCEPTION 'La cause % est deja classee %', p_cause, p_classe USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.classes_causes_arret (cause, classe, version, motif, defini_par)
  VALUES (p_cause, p_classe, coalesce(v_version, 0) + 1, btrim(p_motif), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_classe_cause_arret(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_classe_cause_arret(text, text, text) TO authenticated, service_role;

-- Heures d'un ensemble d'intervalles (multirange) ; NULL reste NULL.
CREATE OR REPLACE FUNCTION public.heures_intervalles(p tstzmultirange)
RETURNS numeric LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE WHEN p IS NULL THEN NULL
              ELSE coalesce((SELECT sum(extract(epoch FROM upper(r) - lower(r))) FROM unnest(p) r), 0)::numeric / 3600 END;
$$;
REVOKE EXECUTE ON FUNCTION public.heures_intervalles(tstzmultirange) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.heures_intervalles(tstzmultirange) TO authenticated, service_role;

-- 2. Disponibilite par engin
CREATE OR REPLACE FUNCTION public.disponibilite_engins(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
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
  fiabilite text, raison text, periode text, source text, calcule_le timestamptz)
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
  v_lit_maint boolean := public.has_module_view('maintenance') OR public.is_admin();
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
         now()
    FROM calc c
   ORDER BY c.registration;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.disponibilite_engins(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.disponibilite_engins(date, date, uuid) TO authenticated, service_role;

COMMENT ON FUNCTION public.fiabilite_engins(timestamptz, timestamptz) IS
  'Heritee (D-030) : heures calendaires, toutes causes. Ne mesure ni la DM ni la DO (doc 12 K-30, K-31) ; conservee pour realise_engagements et les rapports de contrat. Disponibilite : disponibilite_engins (T5-02, D-197).';
