/*
  # Carburant par QR camion : compteur exige a chaque distribution (D-233)

  Voies actuelles d'une distribution de carburant (lignes `origine = 'cycle'`
  de fiches_carburant_lignes) : `saisir_fiche_carburant` (fiche FC au
  gabarit unique, ecran web) et `saisir_ligne_carburant` (file hors ligne,
  telephone). La saisie directe D-028 (`saisir_carburant`, origine
  `saisir_carburant`) n'est plus appelee par l'interface (D-140) : elle
  n'est pas modifiee.

  1. Garde `fiches_carburant_lignes_garde_compteur` (BEFORE INSERT OR UPDATE,
     lignes du cycle) : une NOUVELLE distribution porte le compteur de
     l'engin, dans son unite :
       - chargeuse ou pelle (`loader`, `excavator`, meme regle que
         saisir_fiche_carburant) : horametre (heures) ;
       - tout autre engin, ou engin inconnu de SIGTB lu sur la feuille :
         compteur kilometrique.
     Valeur absente = refus (22023) avec un message clair ; aucune valeur
     n'est jamais deduite ni estimee. Valeur negative refusee. Une ligne
     existante n'est controlee que si son engin ou son compteur change
     (validation, rattachement au registre : inchanges) ; une ligne saisie
     avant D-233 sans compteur se corrige sans l'exiger, mais un compteur
     deja releve ne s'efface plus.
     Compteur inferieur au precedent : jamais refuse ni corrige ; il reste
     signale comme ecart au controle de la fiche (compteur_recul,
     horametre_recul, fiche_carburant_ecarts_socle, D-140).
  2. Lecture `dernier_compteur_engin(engin, avant)` : dernier releve connu de
     l'engin dans son unite (valeur la plus haute, comme le controle), avec
     sa source et sa date, pour que l'ecran avertisse le pompiste d'un recul
     AVANT l'envoi. Perimetre : lecture du module carburant et engin du
     perimetre (vehicule_permis). Aucun releve = valeur nulle, jamais zero.

  Additive et idempotente.
*/

-- =====================================================================
-- 1. Garde : compteur exige pour une nouvelle distribution
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiches_carburant_lignes_garde_compteur()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_type text; v_immat text; v_horaire boolean; v_libelle text;
BEGIN
  IF NEW.origine IS DISTINCT FROM 'cycle' THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'UPDATE' THEN
    IF (NEW.vehicle_id, NEW.engin_saisi, NEW.compteur_km, NEW.horametre)
       IS NOT DISTINCT FROM (OLD.vehicle_id, OLD.engin_saisi, OLD.compteur_km, OLD.horametre) THEN
      RETURN NEW;
    END IF;
    -- Ligne anterieure a D-233 sans compteur : la correction ne l'exige pas.
    IF OLD.compteur_km IS NULL AND OLD.horametre IS NULL
       AND NEW.compteur_km IS NULL AND NEW.horametre IS NULL THEN
      RETURN NEW;
    END IF;
  END IF;
  IF NEW.compteur_km < 0 OR NEW.horametre < 0 THEN
    RAISE EXCEPTION 'Ligne % : compteur de l''engin negatif, illisible', NEW.rang USING ERRCODE = '22023';
  END IF;
  IF NEW.vehicle_id IS NOT NULL THEN
    SELECT v.vehicle_type::text, v.registration INTO v_type, v_immat FROM public.vehicles v WHERE v.id = NEW.vehicle_id;
  END IF;
  v_horaire := coalesce(v_type IN ('loader', 'excavator'), false);
  v_libelle := coalesce(v_immat, nullif(btrim(coalesce(NEW.engin_saisi, '')), ''), 'non identifie');
  IF v_horaire AND NEW.horametre IS NULL THEN
    RAISE EXCEPTION 'Ligne % : horametre de l''engin % requis a chaque distribution (heures lues au tableau de bord, jamais estimees)',
      NEW.rang, v_libelle USING ERRCODE = '22023';
  END IF;
  IF NOT v_horaire AND NEW.compteur_km IS NULL THEN
    RAISE EXCEPTION 'Ligne % : compteur kilometrique de l''engin % requis a chaque distribution (km lus au tableau de bord, jamais estimes)',
      NEW.rang, v_libelle USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiches_carburant_lignes_garde_compteur() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS fiches_carburant_lignes_garde_compteur ON public.fiches_carburant_lignes;
CREATE TRIGGER fiches_carburant_lignes_garde_compteur
  BEFORE INSERT OR UPDATE ON public.fiches_carburant_lignes
  FOR EACH ROW EXECUTE FUNCTION public.fiches_carburant_lignes_garde_compteur();

-- =====================================================================
-- 2. Dernier compteur connu d'un engin (avertissement avant l'envoi)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.dernier_compteur_engin(p_vehicle_id uuid, p_avant timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v public.vehicles; v_avant timestamptz := coalesce(p_avant, now()); v_unite text;
  v_val numeric; v_le timestamptz; v_source text;
BEGIN
  IF NOT public.has_module_view('fuel') THEN
    RAISE EXCEPTION 'Lecture du module carburant requise' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = p_vehicle_id;
  IF NOT FOUND OR NOT public.vehicule_permis(v.id) THEN
    RAISE EXCEPTION 'Engin introuvable dans votre perimetre' USING ERRCODE = '42501';
  END IF;
  v_unite := CASE WHEN v.vehicle_type::text IN ('loader', 'excavator') THEN 'heures' ELSE 'km' END;
  IF v_unite = 'km' THEN
    SELECT x.val, x.le, x.source INTO v_val, v_le, v_source FROM (
      SELECT y.compteur_km AS val, y.distribue_le AS le, 'distribution de carburant' AS source
        FROM public.fiches_carburant_lignes y JOIN public.fiches_terrain fy ON fy.id = y.fiche_id
       WHERE y.vehicle_id = v.id AND fy.etat <> 'annulee' AND y.compteur_km IS NOT NULL AND y.distribue_le < v_avant
      UNION ALL
      SELECT ft.odometer_reading, ft.transaction_date::timestamptz, 'plein enregistre'
        FROM public.fuel_transactions ft
       WHERE ft.vehicle_id = v.id AND ft.odometer_reading IS NOT NULL AND ft.transaction_date <= (v_avant AT TIME ZONE 'UTC')::date
      UNION ALL
      SELECT rc.valeur_km, rc.releve_le, 'releve kilometrique'
        FROM public.v_releves_compteur rc
       WHERE rc.vehicle_id = v.id AND rc.valeur_km IS NOT NULL AND rc.releve_le < v_avant) x
     ORDER BY x.val DESC, x.le DESC LIMIT 1;
  ELSE
    SELECT x.val, x.le, x.source INTO v_val, v_le, v_source FROM (
      SELECT y.horametre AS val, y.distribue_le AS le, 'distribution de carburant' AS source
        FROM public.fiches_carburant_lignes y JOIN public.fiches_terrain fy ON fy.id = y.fiche_id
       WHERE y.vehicle_id = v.id AND fy.etat <> 'annulee' AND y.horametre IS NOT NULL AND y.distribue_le < v_avant
      UNION ALL
      SELECT pe.index_fin, fp.date_fiche::timestamptz, 'pointage horametre'
        FROM public.pointages_engins pe JOIN public.fiches_terrain fp ON fp.id = pe.fiche_id
       WHERE pe.vehicle_id = v.id AND fp.etat <> 'annulee' AND pe.index_fin IS NOT NULL
         AND fp.date_fiche <= (v_avant AT TIME ZONE 'UTC')::date) x
     ORDER BY x.val DESC, x.le DESC LIMIT 1;
  END IF;
  RETURN jsonb_build_object('vehicle_id', v.id, 'registration', v.registration, 'unite', v_unite,
    'valeur', v_val, 'releve_le', v_le, 'source', v_source);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dernier_compteur_engin(uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.dernier_compteur_engin(uuid, timestamptz) TO authenticated;
