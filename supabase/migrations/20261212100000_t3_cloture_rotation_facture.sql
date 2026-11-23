-- Lot T3, ticket T3-03 (KD-06, option par defaut ; doc 05 P04-b) : la
-- cloture d'une rotation (etat CLOSED) est liee a la facture emise.
--
-- Regle la plus sure retenue (regle non negociable 4 : le systeme recommande,
-- l'humain decide) : aucune cloture automatique a l'emission. La cloture
-- reste un geste humain, trace dans trip_events, et le serveur la refuse tant
-- que la facture qui porte la ligne de reconciliation du voyage n'est pas
-- emise :
--   ACCEPTED -> CLOSED : exige une facture `emise` (type facture) portant une
--     ligne facturable du voyage ; l'identifiant de la facture est ajoute a
--     l'evenement (donnees.facture) ;
--   REJECTED -> CLOSED : rejet motive, motif obligatoire (aucune facture).
-- La garde est posee sur l'insertion de l'evenement de transition
-- (trip_events), seul passage de toute cloture : `avancer_voyage` n'est pas
-- redefinie. Le refus annule la transition entiere (meme transaction).
-- Proposition : `cloturer_rotations_facture(facture, motif)` cloture en un
-- geste les voyages ACCEPTED d'une facture emise (un evenement par voyage) ;
-- la page Mes validations propose ce geste (migration 20261212110000).
-- Facture plus emise : impossible. Une facture emise ne s'annule pas
-- (avancer_facture n'annule qu'un brouillon ou une facture a signer) et un
-- avoir est une piece distincte qui laisse la facture d'origine `emise` : un
-- voyage accepte d'une facture emise reste donc toujours cloturable. Un voyage
-- accepte dont la facture n'est jamais emise reste « validee » dans
-- v_rotations_statut, visible, jamais clos en silence (revue PR #187).
-- Migration additive et idempotente. Retour arriere : DROP TRIGGER
-- garde_cloture_facture ON trip_events ; la fonction de cloture groupee reste
-- sans appelant.

-- Facture emise qui porte une ligne facturable du voyage (la premiere emise).
CREATE OR REPLACE FUNCTION public.voyage_facture_emise(p_trip uuid)
RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT f.id
    FROM public.reconciliation_lignes l
    JOIN public.factures f ON f.reconciliation_id = l.reconciliation_id AND f.type = 'facture' AND f.statut = 'emise'
   WHERE l.trip_id = p_trip AND public.statut_ligne(l.decision, l.anomalies) = 'facturable'
   ORDER BY f.emise_le, f.id
   LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.voyage_facture_emise(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.voyage_facture_emise(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.garde_cloture_voyage()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_facture uuid;
BEGIN
  IF NEW.etat_apres IS DISTINCT FROM 'CLOSED' OR NEW.etat_avant IS NULL OR NEW.etat_avant = 'CLOSED' THEN
    RETURN NEW;
  END IF;
  IF NEW.etat_avant = 'REJECTED' THEN
    IF nullif(btrim(coalesce(NEW.note, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Cloture d''un voyage rejete : motif obligatoire' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;
  v_facture := public.voyage_facture_emise(NEW.trip_id);
  IF v_facture IS NULL THEN
    RAISE EXCEPTION 'Cloture refusee : facture non emise. Un voyage accepte se cloture apres l''emission de la facture qui porte sa ligne de reconciliation (KD-06)'
      USING ERRCODE = '22023';
  END IF;
  NEW.donnees := coalesce(NEW.donnees, '{}'::jsonb)
    || jsonb_build_object('facture', v_facture, 'facture_numero', (SELECT f.numero FROM public.factures f WHERE f.id = v_facture));
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_cloture_voyage() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS garde_cloture_facture ON public.trip_events;
CREATE TRIGGER garde_cloture_facture BEFORE INSERT ON public.trip_events
  FOR EACH ROW WHEN (NEW.etat_apres = 'CLOSED') EXECUTE FUNCTION public.garde_cloture_voyage();

-- Cloture groupee des voyages ACCEPTED d'une facture emise : geste humain
-- (droit d'ecriture sur la facturation), un evenement trip_events par voyage,
-- dans le perimetre de site de l'appelant. Les voyages de la facture a un autre
-- etat (DELIVERED facturable sans decision, deja CLOSED) ne changent pas.
CREATE OR REPLACE FUNCTION public.cloturer_rotations_facture(p_facture uuid, p_motif text DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.factures; t record; n integer := 0; v_dernier timestamptz;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  IF NOT (public.has_module_write('invoices') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis pour cloturer les rotations d''une facture' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO f FROM public.factures WHERE id = p_facture;
  IF NOT FOUND THEN RAISE EXCEPTION 'Facture introuvable' USING ERRCODE = 'P0002'; END IF;
  IF f.type <> 'facture' OR f.statut <> 'emise' OR f.reconciliation_id IS NULL THEN
    RAISE EXCEPTION 'Seule une facture emise issue d''une reconciliation cloture ses rotations (facture %, etat %)',
      coalesce(f.numero, 'sans numero'), f.statut USING ERRCODE = '22023';
  END IF;
  FOR t IN
    SELECT v.id, v.etat
      FROM public.reconciliation_lignes l
      JOIN public.trips v ON v.id = l.trip_id
     WHERE l.reconciliation_id = f.reconciliation_id
       AND public.statut_ligne(l.decision, l.anomalies) = 'facturable'
       AND v.etat = 'ACCEPTED'
       AND (public.site_permis(v.departure_site_id) OR public.site_permis(v.arrival_site_id))
     ORDER BY v.planned_date, v.reference
       FOR UPDATE OF v
  LOOP
    SELECT max(e.survenu_le) INTO v_dernier FROM public.trip_events e WHERE e.trip_id = t.id AND e.etat_avant IS NOT NULL;
    PERFORM set_config('sigtb.transition_voyage', 'on', true);
    UPDATE public.trips SET etat = 'CLOSED', etat_modifie_le = now() WHERE id = t.id;
    INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, auteur, note, donnees)
    VALUES (t.id, 'ACCEPTED', 'CLOSED', greatest(now(), coalesce(v_dernier, now())), auth.uid(),
            coalesce(v_motif, 'Cloture apres emission de la facture ' || f.numero),
            jsonb_build_object('cloture_groupee', true));
    PERFORM set_config('sigtb.transition_voyage', 'off', true);
    n := n + 1;
  END LOOP;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cloturer_rotations_facture(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cloturer_rotations_facture(uuid, text) TO authenticated, service_role;
