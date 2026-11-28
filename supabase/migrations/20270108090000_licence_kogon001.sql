/*
  # SIGTB ENTERPRISE — Lot 5 : licence historique KOGON-001

  KOGON MINING SARL devient le premier client officiellement licencie.
  La licence reprend le PERIMETRE EXISTANT (aucune restriction avant validation
  contractuelle) : tous les modules commercialisables, sans limite de comptes,
  c'est-a-dire exactement le comportement d'aujourd'hui — la porte de licence
  dans has_module_view ne change donc rien pour KOGON.

  La licence est creee ACTIVE et SIGNEE par les fonctions officielles
  (signature HMAC du coffre). Le contrat editeur est pose avec un numero
  stable (CONT-KOGON-001) et la formule ENTERPRISE. La creation est
  idempotente (ON CONFLICT) pour un rejeu sans doublon.

  Fonctionne sur tout environnement : l'organisation reelle 'Kogon Mining
  SARL' est cherchee par raison sociale ; si absente (base de demonstration
  vierge), rien n'est cree et un NOTICE est emis.
*/

DO $$
DECLARE
  v_org uuid;
  v_formule uuid;
  v_contrat uuid;
  v_licence uuid;
  v_code text;
BEGIN
  SELECT id INTO v_org FROM public.organisations
   WHERE raison_sociale = 'Kogon Mining SARL' LIMIT 1;
  IF v_org IS NULL THEN
    RAISE NOTICE 'licence KOGON-001 : organisation reelle absente, rien a semer ici';
    RETURN;
  END IF;

  SELECT id INTO v_formule FROM public.formules_editeur WHERE code = 'ENTERPRISE';
  IF v_formule IS NULL THEN
    RAISE EXCEPTION 'licence KOGON-001 : formule ENTERPRISE absente du catalogue';
  END IF;

  INSERT INTO public.contrats_editeur (organisation, numero, formule, debut, statut, notes)
  VALUES (v_org, 'CONT-KOGON-001', v_formule, DATE '2026-11-28', 'actif',
          'Premier client historique : perimetre repris a l''identique de l''existant, sans restriction, avant validation contractuelle.')
  ON CONFLICT (numero) DO UPDATE SET formule = EXCLUDED.formule
  RETURNING id INTO v_contrat;

  SELECT id INTO v_licence FROM public.licences WHERE code = 'KOGON-001';
  IF v_licence IS NULL THEN
    INSERT INTO public.licences (code, organisation, contrat, formule, modules,
                                 valide_du, valide_au, grace_jours, statut)
    VALUES ('KOGON-001', v_org, v_contrat, v_formule,
            (SELECT array_agg(code) FROM public.modules_catalogue
              WHERE commercialisable AND code <> 'editeur'),
            DATE '2026-11-28', DATE '2027-11-28', 30, 'active')
    RETURNING id INTO v_licence;
  END IF;

  PERFORM public.signer_licence(v_licence);
  IF NOT EXISTS (SELECT 1 FROM public.journal_licences
                  WHERE licence = v_licence AND evenement = 'ACTIVATION') THEN
    PERFORM public.journaliser_licence(v_licence, 'ACTIVATION',
      jsonb_build_object('installation', 'historique', 'note',
        'Licence historique : perimetre = droits existants au 2026-11-28'));
  END IF;
END $$;
