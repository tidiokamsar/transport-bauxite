# Documents et signatures (lot D-255) : compte rendu court

Livraison interrompue sur ordre du proprietaire (budget). Branche `transfo/documents-signatures`.

## Cartographie (existant, D-131 a D-137, D-141, D-177, D-225)

Deja en place et fonctionnel : modeles versionnes, fiches vierges numerotees (cycle D-089), documents preremplis, PDF produit par le serveur, impression A4, visa interne trace (compte, role, delegation, horodatage, empreinte, immuable : `signer_document`), circuits parametrables (role, module, groupe, cachet, delegation), cachets (registre, image, responsable, types, validite, usage journalise), retour du papier signe et controle, versionnement (`corriger_document`), archivage, reimpression en copie, journal, perimetre D-225 (`document_permis`, `document_perimetre_finance`).

Manquait : signature tracee a l'ecran, scan liant une etape (le serveur l'acceptait, l'ecran ne passait pas la piece), fonctions autorisees des cachets, recherche documentaire.

## Ajouts (migration `20261228090000_documents_signatures.sql`, pgTAP `310`)

- Table `documents_preuves_etapes` (RLS, lecture si le document est lisible, D-225 compris ; immuable) : piece, etape, empreinte du fichier, du contenu signe et de la signature, mention.
- SECURITY DEFINER `search_path=''` : `preparer_preuve_etape` (depot reserve a qui tient l'etape ouverte ; PNG pour le trace, PDF/image pour le scan ; SHA-256 obligatoire), `signer_etape_avec_piece` (passe par `signer_document`), `definir_roles_cachet` (administrateur, journalise), declencheur `documents_cachets_garde_role` ; internes `document_etape_pour_moi`, `document_mention_preuve`.
- SECURITY INVOKER : `rechercher_documents` (numero, objet, type, famille, etat, periode, signataire), bornee par la RLS des documents.
- Ecran : `PreuveEtape` (trace a l'ecran ou scan) dans `ActionsDocument`, avec la mention « signature manuscrite numerisee, sans valeur de signature electronique qualifiee ».

## Non fait

Rejeu des migrations et pgTAP 310 non executes ; e2e, lint, vitest non lances ; ecran de recherche et edition des fonctions de cachet dans `CachetsAdmin` non construits ; aucune revue independante. Signature electronique qualifiee non commencee (extension a declencheur).

## A fournir par le proprietaire

Images des cachets physiques, liste des signataires par fonction et service, cadre juridique de la signature electronique.

## Decision proposee D-255

Preuves d'etape (trace a l'ecran, scan) liees a l'etape avec empreintes, fonctions autorisees des cachets et recherche documentaire bornee par D-225, sans valeur de signature qualifiee. A fusionner seulement apres rejeu vert et revue independante (SECURITY DEFINER).
