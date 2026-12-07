/*
  R2 remediation: a correction must not change historical HSE eligibility
  before the server recorded it. Keep effectue_le as the declared event time
  for the audit trail; a correction becomes effective at the later of that
  time and saisi_le (database clock). A late positive aptitude never grants
  retrospective clearance. An inaptitude keeps its declared event time so a
  late report can still identify a past unsafe departure during review.

  Also require a correction's declared event time to be strictly later than
  the row it replaces. The effective-time rule below remains authoritative
  even when a delayed correction reports a later event time.
*/

CREATE OR REPLACE FUNCTION public.garde_prise_poste_antidate() RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.remplace_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.hse_prises_poste p
                  WHERE p.id = NEW.remplace_id
                    AND (NEW.effectue_le <= p.effectue_le OR NEW.saisi_le <= p.saisi_le)) THEN
    RAISE EXCEPTION 'Correction de prise de poste : heure reelle strictement posterieure a la ligne remplacee requise'
      USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.garde_prise_poste_antidate() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.garde_prise_poste_antidate() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.hse_aptitude_calculee(
  p_driver uuid, p_date date, p_shift uuid, p_a timestamptz DEFAULT NULL
) RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH parametres AS (
    SELECT coalesce(p_a, statement_timestamp()) AS a
  ), lignes AS (
    SELECT p.shift_id, p.decision, p.remplace_id,
           CASE WHEN p.decision = 'apte'
                THEN greatest(p.effectue_le, p.saisi_le)
                ELSE p.effectue_le END AS effet_le,
           NOT EXISTS (SELECT 1 FROM public.hse_prises_poste n WHERE n.remplace_id = p.id) AS courante,
           NOT EXISTS (SELECT 1 FROM public.hse_prises_poste n CROSS JOIN parametres q
                        WHERE n.remplace_id = p.id
                          AND (CASE WHEN n.decision = 'apte'
                                    THEN greatest(n.effectue_le, n.saisi_le)
                                    ELSE n.effectue_le END) <= q.a) AS courante_a
      FROM public.hse_prises_poste p
     WHERE p.driver_id = p_driver AND p.date_poste = p_date
  ), comptees AS (
    SELECT l.shift_id, l.decision
      FROM lignes l CROSS JOIN parametres q
     WHERE l.courante_a
       AND ((l.decision = 'inapte' AND (l.effet_le <= q.a OR l.courante))
         OR (l.decision = 'apte' AND l.effet_le <= q.a))
  )
  SELECT CASE WHEN p_driver IS NULL OR p_date IS NULL THEN NULL
              WHEN EXISTS (SELECT 1 FROM comptees c WHERE (p_shift IS NULL OR c.shift_id = p_shift) AND c.decision = 'inapte') THEN 'inapte'
              WHEN EXISTS (SELECT 1 FROM comptees c WHERE (p_shift IS NULL OR c.shift_id = p_shift) AND c.decision = 'apte') THEN 'apte'
              WHEN p_shift IS NOT NULL AND EXISTS (SELECT 1 FROM comptees c WHERE c.decision = 'inapte') THEN 'inapte'
              ELSE 'en_attente' END;
$$;

REVOKE EXECUTE ON FUNCTION public.hse_aptitude_calculee(uuid, date, uuid, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.hse_aptitude_calculee(uuid, date, uuid, timestamptz) TO service_role;
COMMENT ON FUNCTION public.hse_aptitude_calculee(uuid, date, uuid, timestamptz) IS
  'D-279 : aptitude du conducteur (apte, inapte, en_attente) selon les prises de poste. Une aptitude apte, initiale ou corrective, devient effective au plus tot a son enregistrement serveur (max(effectue_le, saisi_le)); une inaptitude conserve son heure declaree pour la revue retrospective des departs dangereux. Interne : gardes et Dispatch.';
