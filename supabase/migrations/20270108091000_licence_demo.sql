/*
  # SIGTB ENTERPRISE — Lot 5 (suite) : licence de l'organisation de demonstration

  L'organisation « ... (exemple) » du jeu de demonstration doit rester pleinement
  utilisable une fois la porte de licence activee : on lui pose une licence
  ENTERPRISE active et signee, code LIC-DEMO-EXEMPLE. Idempotent ; no-op si
  l'organisation de demonstration est absente (production).
*/
DO $$
DECLARE
  v_org uuid;
  v_formule uuid;
  v_licence uuid;
BEGIN
  SELECT id INTO v_org FROM public.organisations
   WHERE raison_sociale LIKE '%(exemple)%' LIMIT 1;
  IF v_org IS NULL THEN
    RAISE NOTICE 'licence demonstration : organisation exemple absente, no-op';
    RETURN;
  END IF;
  IF EXISTS (SELECT 1 FROM public.licences WHERE organisation = v_org) THEN
    RETURN;
  END IF;

  SELECT id INTO v_formule FROM public.formules_editeur WHERE code = 'ENTERPRISE';
  IF v_formule IS NULL THEN
    RAISE EXCEPTION 'licence demonstration : formule ENTERPRISE absente';
  END IF;

  INSERT INTO public.licences (code, organisation, contrat, formule, modules,
                               valide_du, valide_au, grace_jours, statut)
  VALUES ('LIC-DEMO-EXEMPLE', v_org, NULL, v_formule,
          (SELECT array_agg(code) FROM public.modules_catalogue
            WHERE commercialisable AND code <> 'editeur'),
          DATE '2026-11-28', DATE '2099-12-31', 30, 'active')
  RETURNING id INTO v_licence;

  PERFORM public.signer_licence(v_licence);
  PERFORM public.journaliser_licence(v_licence, 'ACTIVATION',
    jsonb_build_object('note', 'Licence de l''organisation de demonstration'));
END $$;
