/*
  D-212 (2026-11-24) : note d'information de geolocalisation facultative.

  Decision du proprietaire : « pas besoin dans l'application ». L'information
  des chauffeurs reste de la responsabilite de KOGON, hors application ; la
  note n'est plus une condition d'ouverture de service sur tablette.

  - Reglage `geoloc_note_exigee` ({"value": "false"}) pose une seule fois
    (ON CONFLICT DO NOTHING : un reglage deja present n'est jamais reecrit).
    Sans reglage, la note reste exigee (comportement D-151 inchange).
  - `geoloc_note_exigee()` : lisible par tout utilisateur connecte (l'ecran
    Chauffeurs masque alors le bandeau et la colonne).
  - `chauffeur_note_geoloc_valide(driver)` signifie desormais « condition de
    note satisfaite » : vrai si la note n'est pas exigee, sinon la regle D-151.
    Les deux gardes qui l'appellent (appareil_controler_chauffeur,
    appareil_ouvrir_service) ne sont pas reecrites.
  - La table des notes et l'ecran d'enregistrement restent : une note signee
    peut toujours etre conservee.
*/
INSERT INTO public.settings (key, value, category, description)
VALUES ('geoloc_note_exigee', '{"value": "false"}'::jsonb, 'serveur',
        'Note d''information de geolocalisation exigee pour ouvrir un service sur tablette (D-151, rendue facultative par D-212)')
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.geoloc_note_exigee()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce((SELECT lower(s.value ->> 'value') <> 'false' FROM public.settings s WHERE s.key = 'geoloc_note_exigee'), true);
$$;
REVOKE EXECUTE ON FUNCTION public.geoloc_note_exigee() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.geoloc_note_exigee() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.chauffeur_note_geoloc_valide(p_driver uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT NOT public.geoloc_note_exigee() OR EXISTS (
    SELECT 1 FROM public.notes_information_geoloc n
     WHERE n.driver_id = p_driver AND n.annulee_le IS NULL AND n.signee_le <= current_date
       AND n.version_note = coalesce((SELECT s.value ->> 'value' FROM public.settings s
                                       WHERE s.key = 'geoloc_note_version_en_vigueur'), n.version_note));
$$;
