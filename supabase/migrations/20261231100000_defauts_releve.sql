/*
  # Defauts du controle avant depart et fiche de releve camion (D-232, lot B)

  Existant verifie avant creation (cartographie, CDC 33) :
  - Aucune table de defaut d'engin : `controles_depart_points` (20261117120000_hse,
    D-054) garde les reponses de chaque controle, sans suite d'un controle a
    l'autre ; `defauts` n'apparait que dans des noms de colonnes sans rapport
    (pneus, fournisseurs). Aucune table de releve entre chauffeurs :
    `releves_compteur` (20261115150000) est le releve kilometrique du cycle
    voyage (facturation) et l'evenement `releve_compteur` (D-221) un fait a
    qualifier ; ni l'un ni l'autre ne porte niveau de carburant, defauts et
    remarque de passation.
  - Controle : regle commune `controle_depart_creer` (20261230110000, D-217) ;
    les lignes non conformes passent toutes par `controles_depart_points`
    (bureau, fiche FAV, tablette).
  - Tablette : `appareil_points_controle_depart` et `appareil_listes_terrain`
    (derniere definition 20261230110000), porte `appareil_synchroniser`,
    `terrain_saisie_existante`, `terrain_nombre_fini`, `gps_service_appareil_a`.
  - Pieces D-083 : contrainte de type, `piece_resoudre_objet` et
    `piece_objet_lisible` (derniere definition 20261229090000).
  - Rattachement : `immobilisations` (vehicle_id, statut) et
    `maintenance_orders` (vehicle_id).

  1. `defauts_vehicule` : un point non conforme d'un controle ouvre un defaut
     du camion (declencheur sur `controles_depart_points`, toutes sources) ; un
     defaut deja ouvert pour le meme camion et le meme point est reconstate
     (compteur, dernier controle), jamais duplique. Un point de nouveau conforme
     ne leve rien : il est consigne au journal ; la levee reste une decision.
  2. `lever_defaut_vehicule` (ecriture maintenance ou vehicles, ou
     administrateur ; perimetre du camion ; motif de 5 caracteres au moins ;
     preuve facultative = piece D-083 deposee sur le defaut).
     `rattacher_defaut_vehicule` : immobilisation ou ordre de travail du meme
     camion, a la main, motif exige. Aucune suppression ; journal
     `defauts_vehicule_journal` append-only.
  3. `releves_camion` : fiche de releve de passation, objet metier dedie et
     DECLARATIF (compteur et niveau de carburant estimes par le chauffeur
     sortant, defauts ouverts constates, remarque), jamais recopie dans
     `releves_compteur` ni dans le carburant. `appareil_declarer_releve` (porte
     `appareil_synchroniser`, liste blanche emetteur appareil, idempotence) ;
     evenement `releve_camion` au statut `non_requise` pour la trace terrain.
  4. Lecture par la tablette : `appareil_derniere_releve()` ; les defauts
     ouverts et la derniere releve s'ajoutent a `appareil_points_controle_depart`
     et `appareil_listes_terrain` sans retirer de champ.

  SECURITY DEFINER, search_path vide. Additive et idempotente.
  Retour arriere : revert de la PR, puis
  `UPDATE public.sync_operations_autorisees SET actif = false WHERE decision = 'D-232'` ;
  les tables restent (aucune suppression de donnees).
*/

-- 1. Defauts ouverts ------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.defauts_vehicule (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  site_id uuid REFERENCES public.sites(id),
  point_id uuid NOT NULL REFERENCES public.points_controle_depart(id),
  libelle text NOT NULL,
  bloquant boolean NOT NULL,
  observation text NOT NULL,
  controle_id uuid NOT NULL REFERENCES public.controles_depart(id),
  controle_point_id uuid NOT NULL UNIQUE REFERENCES public.controles_depart_points(id),
  source text NOT NULL,
  constate_le timestamptz NOT NULL,
  nb_constats integer NOT NULL DEFAULT 1 CHECK (nb_constats >= 1),
  dernier_controle_id uuid NOT NULL REFERENCES public.controles_depart(id),
  dernier_constat_le timestamptz NOT NULL,
  derniere_observation text NOT NULL,
  statut text NOT NULL DEFAULT 'ouvert' CHECK (statut IN ('ouvert', 'leve')),
  leve_le timestamptz,
  leve_par uuid REFERENCES auth.users(id),
  motif_levee text,
  piece_levee_id uuid REFERENCES public.pieces_jointes(id),
  immobilisation_id uuid REFERENCES public.immobilisations(id),
  ordre_travail_id uuid REFERENCES public.maintenance_orders(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT defauts_vehicule_levee CHECK (
    (statut = 'ouvert' AND leve_le IS NULL AND leve_par IS NULL AND motif_levee IS NULL AND piece_levee_id IS NULL)
    OR (statut = 'leve' AND leve_le IS NOT NULL AND leve_par IS NOT NULL AND char_length(btrim(coalesce(motif_levee, ''))) >= 5))
);
COMMENT ON TABLE public.defauts_vehicule IS
  'D-232 : defaut ouvert d''un camion, ne d''un point non conforme d''un controle avant depart (D-054) ; visible aux controles suivants jusqu''a sa levee motivee ; jamais supprime.';
CREATE UNIQUE INDEX IF NOT EXISTS defauts_vehicule_un_ouvert ON public.defauts_vehicule (vehicle_id, point_id) WHERE statut = 'ouvert';
CREATE INDEX IF NOT EXISTS defauts_vehicule_vehicule ON public.defauts_vehicule (vehicle_id, statut);

CREATE TABLE IF NOT EXISTS public.defauts_vehicule_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  defaut_id uuid NOT NULL REFERENCES public.defauts_vehicule(id),
  action text NOT NULL CHECK (action IN ('ouverture', 'reconstat', 'controle_conforme', 'releve_constate', 'levee', 'rattachement')),
  controle_id uuid REFERENCES public.controles_depart(id),
  donnees jsonb NOT NULL DEFAULT '{}'::jsonb,
  motif text,
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS defauts_vehicule_journal_defaut ON public.defauts_vehicule_journal (defaut_id, le);

ALTER TABLE public.defauts_vehicule ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.defauts_vehicule_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.defauts_vehicule, public.defauts_vehicule_journal FROM anon, authenticated;
GRANT SELECT ON public.defauts_vehicule, public.defauts_vehicule_journal TO authenticated;
GRANT ALL ON public.defauts_vehicule, public.defauts_vehicule_journal TO service_role;

-- Lecture : exploitation, flotte ou maintenance, dans le perimetre du camion.
CREATE OR REPLACE FUNCTION public.defaut_vehicule_lisible(p_vehicle uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT (public.has_module_view('trips') OR public.has_module_view('vehicles') OR public.has_module_view('maintenance') OR public.is_admin())
     AND public.vehicule_permis(p_vehicle);
$$;
REVOKE EXECUTE ON FUNCTION public.defaut_vehicule_lisible(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.defaut_vehicule_lisible(uuid) TO authenticated, service_role;

DROP POLICY IF EXISTS lecture ON public.defauts_vehicule;
CREATE POLICY lecture ON public.defauts_vehicule FOR SELECT TO authenticated
  USING (public.defaut_vehicule_lisible(vehicle_id));
DROP POLICY IF EXISTS lecture ON public.defauts_vehicule_journal;
CREATE POLICY lecture ON public.defauts_vehicule_journal FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.defauts_vehicule d WHERE d.id = defaut_id));

-- Gardes : aucune suppression ; journal immuable ; identite du defaut figee, pas de reouverture.
CREATE OR REPLACE FUNCTION public.garde_defauts_vehicule()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Suppression interdite (D-232) : un defaut se leve avec motif' USING ERRCODE = '42501';
  END IF;
  IF TG_TABLE_NAME = 'defauts_vehicule_journal' THEN
    RAISE EXCEPTION 'Journal des defauts immuable (D-232)' USING ERRCODE = '42501';
  END IF;
  IF NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id OR NEW.point_id IS DISTINCT FROM OLD.point_id
     OR NEW.controle_id IS DISTINCT FROM OLD.controle_id OR NEW.controle_point_id IS DISTINCT FROM OLD.controle_point_id
     OR NEW.constate_le IS DISTINCT FROM OLD.constate_le OR NEW.observation IS DISTINCT FROM OLD.observation
     OR NEW.libelle IS DISTINCT FROM OLD.libelle OR NEW.bloquant IS DISTINCT FROM OLD.bloquant THEN
    RAISE EXCEPTION 'Constat d''origine d''un defaut non modifiable (D-232)' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut = 'leve' AND (NEW.statut <> 'leve' OR NEW.leve_le IS DISTINCT FROM OLD.leve_le
                              OR NEW.motif_levee IS DISTINCT FROM OLD.motif_levee OR NEW.leve_par IS DISTINCT FROM OLD.leve_par) THEN
    RAISE EXCEPTION 'Defaut deja leve : un nouveau constat ouvre un nouveau defaut (D-232)' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS garde_defauts_vehicule ON public.defauts_vehicule;
CREATE TRIGGER garde_defauts_vehicule BEFORE UPDATE OR DELETE ON public.defauts_vehicule
  FOR EACH ROW EXECUTE FUNCTION public.garde_defauts_vehicule();
DROP TRIGGER IF EXISTS garde_defauts_vehicule_journal ON public.defauts_vehicule_journal;
CREATE TRIGGER garde_defauts_vehicule_journal BEFORE UPDATE OR DELETE ON public.defauts_vehicule_journal
  FOR EACH ROW EXECUTE FUNCTION public.garde_defauts_vehicule();

-- Un point non conforme ouvre (ou reconstate) le defaut du camion ; un point conforme sur un
-- defaut ouvert est seulement consigne. Toutes sources : bureau, fiche FAV, tablette.
CREATE OR REPLACE FUNCTION public.defauts_depuis_controle()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c public.controles_depart; v_site uuid; d public.defauts_vehicule; v_auteur uuid;
BEGIN
  IF NEW.resultat = 'sans_objet' THEN
    RETURN NEW;
  END IF;
  SELECT * INTO c FROM public.controles_depart WHERE id = NEW.controle_id;
  SELECT v.site_id INTO v_site FROM public.vehicles v WHERE v.id = c.vehicle_id;
  v_auteur := c.saisi_par;
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.defaut.' || c.vehicle_id::text || '.' || NEW.point_id::text, 0));
  SELECT * INTO d FROM public.defauts_vehicule
   WHERE vehicle_id = c.vehicle_id AND point_id = NEW.point_id AND statut = 'ouvert' FOR UPDATE;

  IF NEW.resultat = 'non_conforme' THEN
    IF d.id IS NULL THEN
      INSERT INTO public.defauts_vehicule (vehicle_id, site_id, point_id, libelle, bloquant, observation, controle_id, controle_point_id,
        source, constate_le, dernier_controle_id, dernier_constat_le, derniere_observation)
      VALUES (c.vehicle_id, v_site, NEW.point_id, NEW.libelle, NEW.bloquant, NEW.observation, c.id, NEW.id,
        c.source, c.effectue_le, c.id, c.effectue_le, NEW.observation)
      RETURNING * INTO d;
      INSERT INTO public.defauts_vehicule_journal (defaut_id, action, controle_id, donnees, auteur)
      VALUES (d.id, 'ouverture', c.id, jsonb_build_object('observation', NEW.observation, 'source', c.source, 'effectue_le', c.effectue_le), v_auteur);
    ELSE
      -- Controles arrives dans le desordre (file hors ligne) : le plus recent reste le dernier constat.
      UPDATE public.defauts_vehicule
         SET nb_constats = nb_constats + 1,
             dernier_controle_id = CASE WHEN c.effectue_le >= d.dernier_constat_le THEN c.id ELSE d.dernier_controle_id END,
             derniere_observation = CASE WHEN c.effectue_le >= d.dernier_constat_le THEN NEW.observation ELSE d.derniere_observation END,
             dernier_constat_le = greatest(d.dernier_constat_le, c.effectue_le)
       WHERE id = d.id;
      INSERT INTO public.defauts_vehicule_journal (defaut_id, action, controle_id, donnees, auteur)
      VALUES (d.id, 'reconstat', c.id, jsonb_build_object('observation', NEW.observation, 'source', c.source, 'effectue_le', c.effectue_le), v_auteur);
    END IF;
  ELSIF d.id IS NOT NULL THEN
    INSERT INTO public.defauts_vehicule_journal (defaut_id, action, controle_id, donnees, auteur)
    VALUES (d.id, 'controle_conforme', c.id, jsonb_build_object('source', c.source, 'effectue_le', c.effectue_le,
      'note', 'Point declare conforme ; le defaut reste ouvert jusqu''a sa levee'), v_auteur);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.defauts_depuis_controle() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS defauts_depuis_controle ON public.controles_depart_points;
CREATE TRIGGER defauts_depuis_controle AFTER INSERT ON public.controles_depart_points
  FOR EACH ROW EXECUTE FUNCTION public.defauts_depuis_controle();

-- 2. Pieces D-083 : type defaut_vehicule (preuve de levee) -----------------------------------------------
DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pieces_jointes'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%objet_type%' LOOP
    EXECUTE format('ALTER TABLE public.pieces_jointes DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_objet_type_check
  CHECK (objet_type IN ('voyage', 'ticket_pesee_cbg', 'releve_compteur', 'releve_cbg',
                        'livraison_carburant_cbg', 'document',
                        'pneu', 'pneu_inspection', 'pneu_intervention', 'cachet', 'fiche', 'evenement_operationnel',
                        'plan_site',
                        'facture', 'facture_fournisseur', 'paiement_fournisseur', 'ordre_travail',
                        'defaut_vehicule'));

-- piece_resoudre_objet : reprise de 20261229090000, type defaut_vehicule (D-232) ajoute.
CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire_ligne public.tires; v_veh uuid; v_statut text;
BEGIN
  trouve := false; permis := false; module := NULL; site_id := NULL;
  IF p_objet_type = 'voyage' THEN
    SELECT t.departure_site_id, t.arrival_site_id INTO v_dep, v_arr FROM public.trips t WHERE t.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; site_id := coalesce(v_arr, v_dep);
      permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    SELECT t.departure_site_id, t.arrival_site_id, k.site_id INTO v_dep, v_arr, site_id
      FROM public.tickets_pesee_cbg k JOIN public.trips t ON t.id = k.trip_id WHERE k.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'releve_compteur' THEN
    SELECT v.site_id INTO site_id FROM public.releves_compteur r JOIN public.vehicles v ON v.id = r.vehicle_id WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'releve_cbg' THEN
    SELECT r.site_id INTO site_id FROM public.releves_cbg r WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    SELECT l.site_id INTO site_id FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'fuel'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'pneu' THEN
    SELECT * INTO v_tire_ligne FROM public.tires WHERE id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_inspection' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_inspections d JOIN public.tires tr ON tr.id = d.tire_id WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_intervention' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_interventions i JOIN public.tires tr ON tr.id = i.tire_id WHERE i.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'document' THEN
    SELECT d.site_id, d.module INTO site_id, module FROM public.documents d WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.document_permis(p_objet_id); END IF;
  ELSIF p_objet_type = 'cachet' THEN
    SELECT c.id INTO site_id FROM public.documents_cachets c WHERE c.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; site_id := NULL; permis := public.is_admin(); END IF;
  ELSIF p_objet_type = 'fiche' THEN
    SELECT f.site_id, public.fiche_module(f.type) INTO site_id, module FROM public.fiches_terrain f WHERE f.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'evenement_operationnel' THEN
    -- D-159 : photo d'un evenement ; compte : perimetre site et camion.
    SELECT e.site_id, e.module, e.vehicle_id INTO site_id, module, v_veh FROM public.evenements_operationnels e WHERE e.id = p_objet_id;
    IF FOUND THEN trouve := true;
      permis := public.site_permis(site_id) AND (v_veh IS NULL OR public.vehicule_permis(v_veh)); END IF;
  ELSIF p_objet_type = 'plan_site' THEN
    -- D-206 : image d'un plan de site ; depot seulement sur un brouillon.
    SELECT ps.site_id, ps.statut INTO site_id, v_statut FROM public.plans_site ps WHERE ps.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; permis := public.site_permis(site_id) AND v_statut = 'brouillon'; END IF;
  ELSIF p_objet_type = 'facture' THEN
    -- D-254 : facture ou avoir CBG ; site = celui de la reconciliation (avoir : celle de la facture d'origine).
    SELECT coalesce(r.site_arrivee_id, r.site_depart_id) INTO site_id
      FROM public.factures f
      LEFT JOIN public.factures o ON o.id = f.facture_origine_id
      LEFT JOIN public.reconciliations r
        ON r.id = CASE WHEN f.type = 'avoir' THEN o.reconciliation_id ELSE f.reconciliation_id END
     WHERE f.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'invoices'; permis := public.facture_site_permise(p_objet_id); END IF;
  ELSIF p_objet_type = 'facture_fournisseur' THEN
    -- D-254 : facture du loueur ; aucun site fiable (D-225) : profils globaux.
    PERFORM 1 FROM public.factures_fournisseur ff WHERE ff.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'contracts'; site_id := NULL;
      permis := public.facture_fournisseur_site_permise(p_objet_id); END IF;
  ELSIF p_objet_type = 'paiement_fournisseur' THEN
    -- D-254 : preuve de paiement (ordre de virement, recu) ; perimetre D-225.
    SELECT p.facture_fournisseur_id, p.purchase_order_id INTO v_dep, v_arr
      FROM public.paiements_fournisseur p WHERE p.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'invoices'; site_id := NULL;
      permis := public.paiement_fournisseur_site_permis(v_dep, v_arr); END IF;
  ELSIF p_objet_type = 'ordre_travail' THEN
    -- D-254 : ordre de travail de maintenance ; perimetre site et engin.
    SELECT m.site_id, m.vehicle_id INTO site_id, v_veh FROM public.maintenance_orders m WHERE m.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance'; permis := public.ordre_travail_permis(site_id, v_veh); END IF;
  ELSIF p_objet_type = 'defaut_vehicule' THEN
    -- D-232 : preuve de la levee d'un defaut ; module ecrit par l'appelant (maintenance, sinon vehicles).
    SELECT dv.site_id, dv.vehicle_id INTO site_id, v_veh FROM public.defauts_vehicule dv WHERE dv.id = p_objet_id;
    IF FOUND THEN trouve := true;
      module := CASE WHEN public.has_module_write('maintenance') THEN 'maintenance' ELSE 'vehicles' END;
      permis := public.vehicule_permis(v_veh); END IF;
  END IF;
  permis := coalesce(permis, false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) TO service_role;

-- piece_objet_lisible : reprise de 20261229090000, type defaut_vehicule (D-232) ajoute.
CREATE OR REPLACE FUNCTION public.piece_objet_lisible(p_objet_type text, p_objet_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF p_objet_type = 'voyage' THEN
    RETURN (public.has_module_view('trips') OR public.is_admin()) AND public.voyage_permis(p_objet_id)
       AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id = p_objet_id);
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.tickets_pesee_cbg k WHERE k.id = p_objet_id AND public.voyage_permis(k.trip_id));
  ELSIF p_objet_type = 'releve_compteur' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('contracts'))
       AND EXISTS (SELECT 1 FROM public.releves_compteur r WHERE r.id = p_objet_id AND public.vehicule_permis(r.vehicle_id));
  ELSIF p_objet_type = 'releve_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.releves_cbg r WHERE r.id = p_objet_id AND public.site_permis(r.site_id));
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    RETURN (public.has_module_view('fuel') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id AND public.site_permis(l.site_id));
  ELSIF p_objet_type = 'document' THEN
    RETURN public.document_permis(p_objet_id);
  ELSIF p_objet_type = 'pneu' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.tires t WHERE t.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_inspection' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_inspections d JOIN public.tires t ON t.id = d.tire_id
                    WHERE d.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_intervention' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_interventions i JOIN public.tires t ON t.id = i.tire_id
                    WHERE i.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'cachet' THEN
    RETURN public.is_admin()
        OR EXISTS (SELECT 1 FROM public.documents_cachets c WHERE c.id = p_objet_id AND c.responsable = auth.uid());
  ELSIF p_objet_type = 'fiche' THEN
    RETURN EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = p_objet_id AND public.site_permis(f.site_id)
                    AND (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin()));
  ELSIF p_objet_type = 'evenement_operationnel' THEN
    RETURN public.evenement_id_lisible(p_objet_id);
  ELSIF p_objet_type = 'plan_site' THEN
    -- D-206 : lisible si le plan l'est (politique de plans_site).
    RETURN EXISTS (SELECT 1 FROM public.plans_site ps WHERE ps.id = p_objet_id AND public.plan_site_lisible(ps.site_id, ps.statut));
  ELSIF p_objet_type = 'facture' THEN
    -- D-254 : meme regle que la politique de lecture de factures (module et D-225).
    RETURN (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.factures f WHERE f.id = p_objet_id)
       AND public.facture_site_permise(p_objet_id);
  ELSIF p_objet_type = 'facture_fournisseur' THEN
    RETURN (public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.factures_fournisseur ff WHERE ff.id = p_objet_id)
       AND public.facture_fournisseur_site_permise(p_objet_id);
  ELSIF p_objet_type = 'paiement_fournisseur' THEN
    RETURN (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.paiements_fournisseur p WHERE p.id = p_objet_id
                    AND public.paiement_fournisseur_site_permis(p.facture_fournisseur_id, p.purchase_order_id));
  ELSIF p_objet_type = 'ordre_travail' THEN
    RETURN (public.has_module_view('maintenance') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.maintenance_orders m WHERE m.id = p_objet_id
                    AND public.ordre_travail_permis(m.site_id, m.vehicle_id));
  ELSIF p_objet_type = 'defaut_vehicule' THEN
    -- D-232 : meme regle que la politique de lecture de defauts_vehicule.
    RETURN EXISTS (SELECT 1 FROM public.defauts_vehicule dv WHERE dv.id = p_objet_id AND public.defaut_vehicule_lisible(dv.vehicle_id));
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;

-- 3. Levee et rattachement (bureau) ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.defaut_vehicule_ecriture_permise()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.has_module_write('maintenance') OR public.has_module_write('vehicles') OR public.is_admin();
$$;
REVOKE EXECUTE ON FUNCTION public.defaut_vehicule_ecriture_permise() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.defaut_vehicule_ecriture_permise() TO authenticated, service_role;

-- Levee motivee ; preuve facultative : piece deposee (D-083) sur ce defaut, non annulee.
CREATE OR REPLACE FUNCTION public.lever_defaut_vehicule(p_defaut uuid, p_motif text, p_piece uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.defauts_vehicule;
  v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF NOT public.defaut_vehicule_ecriture_permise() THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la maintenance ou la flotte requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.defauts_vehicule WHERE id = p_defaut FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Defaut introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.vehicule_permis(d.vehicle_id) THEN
    RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF d.statut <> 'ouvert' THEN
    RAISE EXCEPTION 'Defaut deja leve le %', to_char(d.leve_le, 'DD/MM/YYYY HH24:MI') USING ERRCODE = '22023';
  END IF;
  IF char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif de levee de 5 caracteres au moins requis' USING ERRCODE = '22023';
  END IF;
  IF p_piece IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.pieces_jointes pj
        WHERE pj.id = p_piece AND pj.objet_type = 'defaut_vehicule' AND pj.objet_id = p_defaut
          AND pj.statut = 'deposee' AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Preuve : piece deposee sur ce defaut et non annulee attendue' USING ERRCODE = '22023';
  END IF;
  UPDATE public.defauts_vehicule
     SET statut = 'leve', leve_le = now(), leve_par = auth.uid(), motif_levee = v_motif, piece_levee_id = p_piece
   WHERE id = p_defaut;
  INSERT INTO public.defauts_vehicule_journal (defaut_id, action, donnees, motif, auteur)
  VALUES (p_defaut, 'levee', jsonb_strip_nulls(jsonb_build_object('piece_id', p_piece)), v_motif, auth.uid());
  RETURN p_defaut;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.lever_defaut_vehicule(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.lever_defaut_vehicule(uuid, text, uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.lever_defaut_vehicule(uuid, text, uuid) IS
  'D-232 : levee motivee d''un defaut ouvert (maintenance ou flotte en ecriture, ou administrateur ; perimetre du camion) ; preuve facultative deposee sur le defaut.';

-- Rattachement manuel a une immobilisation et/ou un ordre de travail du meme camion.
CREATE OR REPLACE FUNCTION public.rattacher_defaut_vehicule(
  p_defaut uuid, p_immobilisation uuid DEFAULT NULL, p_ordre_travail uuid DEFAULT NULL, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.defauts_vehicule;
  v_motif text;
BEGIN
  IF NOT public.defaut_vehicule_ecriture_permise() THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la maintenance ou la flotte requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.defauts_vehicule WHERE id = p_defaut FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Defaut introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.vehicule_permis(d.vehicle_id) THEN
    RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_immobilisation IS NULL AND p_ordre_travail IS NULL THEN
    RAISE EXCEPTION 'Immobilisation ou ordre de travail a rattacher requis' USING ERRCODE = '22023';
  END IF;
  v_motif := public.motif_obligatoire(p_motif, 'rattacher un defaut');
  IF p_immobilisation IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.immobilisations i WHERE i.id = p_immobilisation AND i.vehicle_id = d.vehicle_id) THEN
    RAISE EXCEPTION 'Immobilisation d''un autre engin ou introuvable' USING ERRCODE = '22023';
  END IF;
  IF p_ordre_travail IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.maintenance_orders m WHERE m.id = p_ordre_travail AND m.vehicle_id = d.vehicle_id) THEN
    RAISE EXCEPTION 'Ordre de travail d''un autre engin ou introuvable' USING ERRCODE = '22023';
  END IF;
  UPDATE public.defauts_vehicule
     SET immobilisation_id = coalesce(p_immobilisation, immobilisation_id),
         ordre_travail_id = coalesce(p_ordre_travail, ordre_travail_id)
   WHERE id = p_defaut;
  INSERT INTO public.defauts_vehicule_journal (defaut_id, action, donnees, motif, auteur)
  VALUES (p_defaut, 'rattachement', jsonb_build_object(
    'avant', jsonb_build_object('immobilisation_id', d.immobilisation_id, 'ordre_travail_id', d.ordre_travail_id),
    'apres', jsonb_build_object('immobilisation_id', coalesce(p_immobilisation, d.immobilisation_id),
                                'ordre_travail_id', coalesce(p_ordre_travail, d.ordre_travail_id))), v_motif, auth.uid());
  RETURN p_defaut;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rattacher_defaut_vehicule(uuid, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rattacher_defaut_vehicule(uuid, uuid, uuid, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.rattacher_defaut_vehicule(uuid, uuid, uuid, text) IS
  'D-232 : rattachement manuel d''un defaut a une immobilisation ou un ordre de travail du meme camion ; jamais automatique.';

-- Defauts ouverts d'un camion, objets lus par la tablette (constat le plus ancien d'abord).
CREATE OR REPLACE FUNCTION public.terrain_defauts_ouverts(p_camion uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'point_id', d.point_id, 'libelle', d.libelle, 'bloquant', d.bloquant,
           'observation', d.observation, 'constate_le', d.constate_le,
           'derniere_observation', d.derniere_observation, 'dernier_constat_le', d.dernier_constat_le,
           'nb_constats', d.nb_constats) ORDER BY d.constate_le, d.libelle), '[]'::jsonb)
    FROM public.defauts_vehicule d
   WHERE d.vehicle_id = p_camion AND d.statut = 'ouvert';
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_defauts_ouverts(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_defauts_ouverts(uuid) TO service_role;

-- 4. Fiche de releve camion (passation entre chauffeurs) -----------------------------------------------
CREATE TABLE IF NOT EXISTS public.releves_camion (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  site_id uuid REFERENCES public.sites(id),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  service_id uuid NOT NULL REFERENCES public.services_appareil(id),
  appareil_id uuid NOT NULL REFERENCES public.iot_devices(id),
  capture_le timestamptz NOT NULL,
  recu_le timestamptz NOT NULL DEFAULT now(),
  compteur_valeur numeric NOT NULL CHECK (compteur_valeur >= 0),
  compteur_unite text NOT NULL CHECK (compteur_unite IN ('km', 'heure')),
  niveau_carburant text CHECK (niveau_carburant IN ('reserve', 'quart', 'moitie', 'trois_quarts', 'plein')),
  defauts_constates uuid[] NOT NULL DEFAULT '{}',
  defauts_deja_leves uuid[] NOT NULL DEFAULT '{}',
  remarque text CHECK (remarque IS NULL OR char_length(remarque) <= 2000),
  incoherences jsonb NOT NULL DEFAULT '[]'::jsonb,
  evenement_id uuid REFERENCES public.evenements_operationnels(id),
  emetteur text NOT NULL,
  client_id text NOT NULL,
  UNIQUE (emetteur, client_id)
);
COMMENT ON TABLE public.releves_camion IS
  'D-232 : fiche de releve de passation declaree par le chauffeur sortant sur la tablette ; DECLARATIF (compteur et niveau de carburant estimes) : jamais source de facturation, de releve kilometrique ni de stock carburant.';
COMMENT ON COLUMN public.releves_camion.niveau_carburant IS
  'D-232 : niveau estime a la jauge par le chauffeur (reserve, quart, moitie, trois_quarts, plein) ; declaratif, jamais converti en litres.';
CREATE INDEX IF NOT EXISTS releves_camion_vehicule ON public.releves_camion (vehicle_id, capture_le DESC);

ALTER TABLE public.releves_camion ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.releves_camion FROM anon, authenticated;
GRANT SELECT ON public.releves_camion TO authenticated;
GRANT ALL ON public.releves_camion TO service_role;
DROP POLICY IF EXISTS lecture ON public.releves_camion;
CREATE POLICY lecture ON public.releves_camion FOR SELECT TO authenticated
  USING ((public.has_module_view('trips') OR public.has_module_view('vehicles') OR public.is_admin())
         AND public.vehicule_permis(vehicle_id));

CREATE OR REPLACE FUNCTION public.garde_releves_camion()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'Releve camion immuable (D-232) : une nouvelle releve fait foi' USING ERRCODE = '42501';
END;
$$;
DROP TRIGGER IF EXISTS garde_releves_camion ON public.releves_camion;
CREATE TRIGGER garde_releves_camion BEFORE UPDATE OR DELETE ON public.releves_camion
  FOR EACH ROW EXECUTE FUNCTION public.garde_releves_camion();

INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision, declaration_libre) VALUES
  ('releve_camion', 'Releve de passation du camion declaree sur la tablette', ARRAY['chauffeur'], 'trips', 'information', false, true, 'D-232', false)
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, decision = EXCLUDED.decision, declaration_libre = EXCLUDED.declaration_libre;

-- Objet lu par la tablette : derniere releve du camion (toutes tablettes), etiquetee declarative.
CREATE OR REPLACE FUNCTION public.terrain_derniere_releve(p_camion uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
           'id', r.id, 'capture_le', r.capture_le, 'recu_le', r.recu_le,
           'chauffeur', jsonb_build_object('id', r.driver_id, 'nom', dr.name),
           'compteur', jsonb_build_object('valeur', r.compteur_valeur, 'unite', r.compteur_unite),
           'niveau_carburant', r.niveau_carburant, 'declaratif', true,
           'defauts_constates', to_jsonb(r.defauts_constates), 'remarque', r.remarque, 'incoherences', r.incoherences)
    FROM public.releves_camion r
    LEFT JOIN public.drivers dr ON dr.id = r.driver_id
   WHERE r.vehicle_id = p_camion
   ORDER BY r.capture_le DESC, r.recu_le DESC
   LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_derniere_releve(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_derniere_releve(uuid) TO service_role;

-- Declaration par la tablette : camion de l'association a l'heure de capture, chauffeur du
-- service ouvert (refus sans service) ; idempotence par (emetteur, client_id).
-- Rend { releve_id, evenement_id, deja_recu, incoherences, defauts_deja_leves }.
CREATE OR REPLACE FUNCTION public.appareil_declarer_releve(
  p_client_id uuid, p_capture_le timestamptz, p_compteur numeric, p_unite_compteur text,
  p_niveau_carburant text DEFAULT NULL, p_defauts_constates uuid[] DEFAULT NULL, p_remarque text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_emetteur text := 'appareil:' || d.id::text;
  v_ev uuid; v_id uuid := gen_random_uuid(); v_camion uuid; v_site uuid; s public.services_appareil;
  v_unite text := lower(btrim(coalesce(p_unite_compteur, '')));
  v_niveau text := nullif(lower(btrim(coalesce(p_niveau_carburant, ''))), '');
  v_remarque text := nullif(btrim(coalesce(p_remarque, '')), '');
  v_defauts uuid[] := coalesce((SELECT array_agg(DISTINCT x) FROM unnest(p_defauts_constates) x WHERE x IS NOT NULL), '{}');
  v_leves uuid[]; v_ouverts uuid[]; v_prec numeric; v_incoherences jsonb := '[]'::jsonb; r public.releves_camion;
BEGIN
  IF p_client_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : client_id requis' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.releve_camion.' || v_emetteur || '.' || p_client_id::text, 0));
  v_ev := public.terrain_saisie_existante(p_client_id, 'releve_camion');
  IF v_ev IS NOT NULL THEN
    SELECT * INTO r FROM public.releves_camion WHERE emetteur = v_emetteur AND client_id = p_client_id::text;
    RETURN jsonb_build_object('releve_id', r.id, 'evenement_id', v_ev, 'deja_recu', true,
      'incoherences', r.incoherences, 'defauts_deja_leves', to_jsonb(r.defauts_deja_leves));
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_unite NOT IN ('km', 'heure') THEN
    RAISE EXCEPTION 'corps_invalide : unite du compteur km ou heure requise' USING ERRCODE = '22023';
  END IF;
  IF p_compteur IS NULL OR NOT public.terrain_nombre_fini(p_compteur) OR p_compteur < 0 THEN
    RAISE EXCEPTION 'valeur_invalide : compteur requis, fini, positif ou nul' USING ERRCODE = '22023';
  END IF;
  IF v_niveau IS NOT NULL AND v_niveau NOT IN ('reserve', 'quart', 'moitie', 'trois_quarts', 'plein') THEN
    RAISE EXCEPTION 'corps_invalide : niveau de carburant inconnu (%)', p_niveau_carburant USING ERRCODE = '22023';
  END IF;
  IF v_remarque IS NOT NULL AND char_length(v_remarque) > 2000 THEN
    RAISE EXCEPTION 'corps_invalide : remarque de 2000 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF cardinality(v_defauts) > 100 THEN
    RAISE EXCEPTION 'corps_invalide : 100 defauts au plus' USING ERRCODE = '22023';
  END IF;

  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  s := public.gps_service_appareil_a(d.id, p_capture_le);
  IF s.id IS NULL THEN
    RAISE EXCEPTION 'service_non_ouvert : aucun service chauffeur ouvert sur la tablette a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_defauts) x
              WHERE NOT EXISTS (SELECT 1 FROM public.defauts_vehicule dv WHERE dv.id = x AND dv.vehicle_id = v_camion)) THEN
    RAISE EXCEPTION 'corps_invalide : defaut inconnu ou d''un autre camion' USING ERRCODE = '22023';
  END IF;
  -- Defaut leve entre la copie de la tablette et la reception : conserve, signale, jamais refuse.
  SELECT coalesce(array_agg(dv.id) FILTER (WHERE dv.statut = 'leve'), '{}'), coalesce(array_agg(dv.id) FILTER (WHERE dv.statut = 'ouvert'), '{}')
    INTO v_leves, v_ouverts
    FROM public.defauts_vehicule dv WHERE dv.id = ANY (v_defauts);
  SELECT v.site_id INTO v_site FROM public.vehicles v WHERE v.id = v_camion;

  -- Compteur inferieur a la releve precedente de meme unite : consigne, jamais corrige.
  SELECT rc.compteur_valeur INTO v_prec FROM public.releves_camion rc
   WHERE rc.vehicle_id = v_camion AND rc.compteur_unite = v_unite AND rc.capture_le <= p_capture_le
   ORDER BY rc.capture_le DESC LIMIT 1;
  IF v_prec IS NOT NULL AND p_compteur < v_prec THEN
    v_incoherences := v_incoherences || jsonb_build_object('code', 'compteur_inferieur_a_la_releve_precedente', 'valeur_precedente', v_prec);
  END IF;
  IF s.vehicle_id IS DISTINCT FROM v_camion THEN
    v_incoherences := v_incoherences || jsonb_build_object('code', 'service_sur_un_autre_camion', 'vehicle_id_service', s.vehicle_id);
  END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, service_id, appareil_id,
    site_id, description, donnees, capture_le, auteur, emetteur, client_id, statut, source_table, source_id)
  VALUES ('releve_camion', 'chauffeur', 'information', 'trips', v_camion, s.driver_id, s.id, d.id, v_site, v_remarque,
    jsonb_build_object('compteur', p_compteur, 'unite', v_unite, 'niveau_carburant', v_niveau, 'declaratif', true,
                       'defauts_constates', to_jsonb(v_defauts), 'incoherences', v_incoherences),
    p_capture_le, NULL, v_emetteur, p_client_id::text, 'non_requise', 'releves_camion', v_id::text)
  RETURNING id INTO v_ev;
  INSERT INTO public.releves_camion (id, vehicle_id, site_id, driver_id, service_id, appareil_id, capture_le, compteur_valeur, compteur_unite,
    niveau_carburant, defauts_constates, defauts_deja_leves, remarque, incoherences, evenement_id, emetteur, client_id)
  VALUES (v_id, v_camion, v_site, s.driver_id, s.id, d.id, p_capture_le, p_compteur, v_unite,
    v_niveau, v_defauts, v_leves, v_remarque, v_incoherences, v_ev, v_emetteur, p_client_id::text)
  RETURNING id INTO v_id;
  PERFORM public.evenement_journaliser(v_ev, 'creation', NULL,
    jsonb_build_object('type', 'releve_camion', 'source', 'chauffeur', 'appareil_id', d.id, 'vehicle_id', v_camion,
                       'releve_id', v_id, 'capture_le', p_capture_le), NULL);
  INSERT INTO public.defauts_vehicule_journal (defaut_id, action, donnees)
  SELECT x, 'releve_constate', jsonb_build_object('releve_id', v_id, 'driver_id', s.driver_id, 'capture_le', p_capture_le)
    FROM unnest(v_ouverts) x;
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN jsonb_build_object('releve_id', v_id, 'evenement_id', v_ev, 'deja_recu', false,
    'incoherences', v_incoherences, 'defauts_deja_leves', to_jsonb(v_leves));
END;
$$;
-- Aucun appel RPC direct : seulement par appareil_synchroniser.
REVOKE EXECUTE ON FUNCTION public.appareil_declarer_releve(uuid, timestamptz, numeric, text, text, uuid[], text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_declarer_releve(uuid, timestamptz, numeric, text, text, uuid[], text) TO service_role;
COMMENT ON FUNCTION public.appareil_declarer_releve(uuid, timestamptz, numeric, text, text, uuid[], text) IS
  'D-232 : fiche de releve de passation (compteur et niveau de carburant declaratifs, defauts ouverts constates, remarque) ; camion et chauffeur derives par le serveur ; porte appareil_synchroniser seulement.';

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('appareil_declarer_releve', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Fiche de releve du camion a la passation entre chauffeurs (declarative)', 'D-232', ARRAY['appareil'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- 5. Lectures de la tablette -----------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.terrain_niveaux_carburant()
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT jsonb_build_array(jsonb_build_object('code', 'reserve', 'libelle', 'Reserve'),
                           jsonb_build_object('code', 'quart', 'libelle', '1/4'),
                           jsonb_build_object('code', 'moitie', 'libelle', '1/2'),
                           jsonb_build_object('code', 'trois_quarts', 'libelle', '3/4'),
                           jsonb_build_object('code', 'plein', 'libelle', 'Plein'));
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_niveaux_carburant() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_niveaux_carburant() TO service_role;

-- Derniere releve et defauts ouverts du camion de la tablette (chauffeur entrant).
CREATE OR REPLACE FUNCTION public.appareil_derniere_releve()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  v public.vehicles;
BEGIN
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = v_camion;
  RETURN jsonb_build_object(
    'serveur_le', now(),
    'vehicule', jsonb_build_object('id', v.id, 'immatriculation', v.registration, 'type', v.vehicle_type),
    'derniere_releve', public.terrain_derniere_releve(v_camion),
    'defauts_ouverts', public.terrain_defauts_ouverts(v_camion));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_derniere_releve() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_derniere_releve() TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_derniere_releve() IS
  'D-232 : derniere releve de passation (declarative) et defauts ouverts du camion associe a la tablette ; jeton exige.';

-- Reprise de 20261230110000 : champ defauts_ouverts ajoute, aucun retire.
CREATE OR REPLACE FUNCTION public.appareil_points_controle_depart()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  v public.vehicles;
BEGIN
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = v_camion;
  RETURN jsonb_build_object(
    'serveur_le', now(),
    'vehicule', jsonb_build_object('id', v.id, 'immatriculation', v.registration, 'type', v.vehicle_type),
    'controle_depart_exige', public.terrain_controle_depart_exige(),
    'points', public.terrain_points_controle_depart(v_camion),
    'dernier_controle_du_jour', (SELECT jsonb_build_object('id', c.id, 'effectue_le', c.effectue_le, 'resultat', c.resultat, 'source', c.source)
                                   FROM public.controles_depart c
                                  WHERE c.vehicle_id = v_camion AND c.effectue_le::date = current_date
                                  ORDER BY c.effectue_le DESC, c.saisi_le DESC LIMIT 1),
    -- D-232 : defauts ouverts du camion, rappeles a chaque controle.
    'defauts_ouverts', public.terrain_defauts_ouverts(v_camion));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_points_controle_depart() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_points_controle_depart() TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_points_controle_depart() IS
  'D-217, D-232 : points de controle avant depart applicables au type du camion associe a la tablette, exigence au depart, dernier controle du jour et defauts ouverts ; jeton exige.';

-- Reprise de 20261230110000 : trois champs ajoutes (defauts_ouverts, derniere_releve, niveaux_carburant), aucun retire.
CREATE OR REPLACE FUNCTION public.appareil_listes_terrain()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  v public.vehicles;
BEGIN
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = v_camion;
  RETURN jsonb_build_object(
    'serveur_le', now(),
    'vehicule', jsonb_build_object('id', v.id, 'immatriculation', v.registration, 'type', v.vehicle_type),
    'causes_immobilisation', (SELECT jsonb_agg(jsonb_build_object('code', c.code, 'libelle', c.libelle))
                                FROM public.terrain_causes_immobilisation() c),
    'unites_compteur', jsonb_build_array(jsonb_build_object('code', 'km', 'libelle', 'Kilometres'),
                                         jsonb_build_object('code', 'heure', 'libelle', 'Heures moteur')),
    'moments_releve', jsonb_build_array(jsonb_build_object('code', 'prise_de_poste', 'libelle', 'Prise de poste'),
                                        jsonb_build_object('code', 'fin_de_poste', 'libelle', 'Fin de poste'),
                                        jsonb_build_object('code', 'plein_carburant', 'libelle', 'Plein de carburant'),
                                        jsonb_build_object('code', 'autre', 'libelle', 'Autre')),
    'unites_poids', jsonb_build_array(jsonb_build_object('code', 't', 'libelle', 'Tonnes'),
                                      jsonb_build_object('code', 'kg', 'libelle', 'Kilogrammes')),
    'voyages', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.id, 'reference', x.reference, 'etat', x.etat,
                                                             'date_prevue', x.planned_date) ORDER BY x.created_at DESC)
                           FROM (SELECT tr.id, tr.reference, tr.etat, tr.planned_date, tr.created_at
                                   FROM public.trips tr
                                  WHERE tr.vehicle_id = v_camion AND tr.planned_date >= current_date - 1
                                  ORDER BY tr.created_at DESC NULLS LAST LIMIT 20) x), '[]'::jsonb),
    -- D-217 : controle avant depart hors ligne.
    'points_controle_depart', public.terrain_points_controle_depart(v_camion),
    'controle_depart_exige', public.terrain_controle_depart_exige(),
    -- D-232 : defauts ouverts, derniere releve de passation (declarative), niveaux de carburant.
    'defauts_ouverts', public.terrain_defauts_ouverts(v_camion),
    'derniere_releve', public.terrain_derniere_releve(v_camion),
    'niveaux_carburant', public.terrain_niveaux_carburant());
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_listes_terrain() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_listes_terrain() TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_listes_terrain() IS
  'D-221, D-217, D-232 : listes de choix de la tablette (causes d''immobilisation, unites, moments, voyages recents, points de controle avant depart, exigence au depart, defauts ouverts, derniere releve, niveaux de carburant), avec l''heure du serveur ; jeton exige.';
