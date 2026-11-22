/*
  # Dispatch recommande : decisions du proprietaire (D-164, 2026-11-22)

  1. Contrat non bloquant : `contrat_exige` passe a 0 (informatif). Un camion
     sans contrat actif reste propose, avec le critere defavorable « aucun
     contrat actif ». A repasser a 1 quand les contrats seront saisis.
  2. Poids par defaut confirmes comme point de depart (disponibilite 25,
     approche 20, capacite 15, tare validee 10, continuite 15, documents 15,
     objectif 60, saturation 40) : la mention « a confirmer » est retiree.
  Chaque changement est journalise. Idempotent : rien n'est ecrit si la
  valeur est deja a jour.
*/
WITH avant AS (
  SELECT code, valeur FROM public.dispatch_reco_parametres WHERE code = 'contrat_exige' AND valeur <> 0
), maj AS (
  UPDATE public.dispatch_reco_parametres p SET valeur = 0, a_confirmer = false, modifie_le = now()
    FROM avant a WHERE p.code = a.code RETURNING p.code, a.valeur AS ancien
)
INSERT INTO public.dispatch_reco_parametres_journal (code, avant, apres, motif)
SELECT code, ancien, 0, 'Decision du proprietaire du 2026-11-22 (D-164) : contrat non bloquant tant qu''aucun contrat n''est saisi' FROM maj;

WITH maj AS (
  UPDATE public.dispatch_reco_parametres SET a_confirmer = false, modifie_le = now()
   WHERE a_confirmer AND code <> 'contrat_exige' RETURNING code, valeur
)
INSERT INTO public.dispatch_reco_parametres_journal (code, avant, apres, motif)
SELECT code, valeur, valeur, 'Poids confirmes comme point de depart par le proprietaire le 2026-11-22 (D-164)' FROM maj;
