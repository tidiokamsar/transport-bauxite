# Fond de carte du site servi par SIGTB (T6-14)

Redige le 2026-11-23 (`date -u`), branche `transfo/t6-mobilite`. Etat : **procedure documentee, non deployee**. Aucune tuile n'est generee ni servie par cette branche ; la configuration Caddy du serveur n'est pas modifiee.

## 1. Pourquoi

- Les cartes de SIGTB (Jumeau, Georeperage, carte de flotte du tableau de bord) chargent aujourd'hui les tuiles publiques `tile.openstreetmap.org` tant qu'aucune source n'est configuree (`urlTuiles`, `src/components/Carte/carte.ts`).
- La politique d'usage des tuiles de la fondation OpenStreetMap (OSMF, Tile Usage Policy) reserve ce service a un usage modere : pas de telechargement en masse, pas de mise en cache massive, pas de pre-chargement de zones. Une application d'exploitation utilisee toute la journee doit servir son propre fond.
- Le service worker de SIGTB **ne met jamais en cache** les tuiles (autre origine, et aucune regle pour `/tuiles/` meme servi par SIGTB) : voir `public/sw.js`. Hors ligne, le fond ne se charge pas (zone grise) et le bandeau « Hors connexion » date les donnees affichees ; une carte hors ligne sur la tablette reste le ticket conditionnel T6-15 (decision A3, non par defaut).

## 2. Ce qui est deja en place dans le code

| Element | Reference |
|---|---|
| URL du fond, ordre de priorite : variable de build `VITE_CARTE_TUILES_URL`, puis reglage serveur `carte_tuiles_url` (table `settings`, lu par `carte_parametres`), puis OSM public | `urlTuiles`, `src/components/Carte/carte.ts` |
| Seules les URL `https://` sont acceptees (une URL `http://` est ignoree) | idem, test `carte.test.ts` |
| Attribution : OSM conservee pour un fond auto-heberge genere depuis OSM (licence ODbL) | `attributionTuiles`, `carte.ts` |
| Cadrage initial sur la zone de Sangaredi | `CENTRE_REFERENCE`, `carte.ts` |

## 3. Donnees et licence

- Source : donnees OpenStreetMap (ODbL 1.0). Les tuiles rendues sont une « oeuvre produite » : l'attribution « © OpenStreetMap » doit rester visible sur la carte (fait par `attributionTuiles`).
- **Ne pas** aspirer les tuiles de `tile.openstreetmap.org` (interdit par la politique OSMF) : les tuiles sont **rendues** a partir d'un extrait de donnees.
- Extrait : fichier `.osm.pbf` de la Guinee publie par Geofabrik (page Afrique de `download.geofabrik.de`). Verifier l'adresse exacte, la date de l'extrait et son empreinte MD5 publiee au moment du telechargement.
- Fond aerien : seulement si KOGON fournit une image et sa licence (decision du lot T6, section 3).

## 4. Emprise

Emprise **proposee, a confirmer par KOGON** (zone de la mine et trajets vers les installations de CBG) :

| Bord | Valeur |
|---|---|
| Ouest | -14.75 |
| Est | -13.55 |
| Sud | 10.55 |
| Nord | 11.30 |

Volume calcule pour cette emprise (nombre de tuiles 256 px par niveau, formule standard des tuiles « slippy map ») :

| Niveaux | Tuiles cumulees |
|---|---|
| 8 a 13 | 699 |
| 8 a 14 | 2 715 |
| 8 a 15 | 10 525 |
| 8 a 16 | 41 325 |

Recommandation : niveaux 8 a 15 sur toute l'emprise, niveau 16 seulement sur des emprises reduites (fosse, aires de chargement, pont-bascule) quand elles seront saisies dans le georeperage. La taille reelle est **a mesurer a la generation** (elle depend du rendu) ; aucune valeur n'est avancee ici.

## 5. Generation (poste de travail, pas le VPS de production)

Le rendu demande de la memoire et du disque : il se fait sur un poste de travail ou une machine jetable, jamais sur le VPS partage.

1. Telecharger l'extrait Guinee (section 3) et verifier son empreinte.
2. Decouper l'emprise avec `osmium` (osmium-tool) :
   `osmium extract -b -14.75,10.55,-13.55,11.30 guinea-latest.osm.pbf -o sangaredi.osm.pbf`
3. Rendre les tuiles raster avec une pile de rendu OSM standard (Mapnik et le style OSM Carto), par exemple l'image Docker communautaire `overv/openstreetmap-tile-server` : import de `sangaredi.osm.pbf`, puis pre-rendu des niveaux retenus. Lire la documentation de l'image (version, commandes d'import et de pre-rendu) avant usage : ce document n'en fixe pas la syntaxe.
4. Exporter les tuiles en arborescence de fichiers `z/x/y.png` (format attendu par Leaflet, sans `{s}`).
5. Controler : nombre de fichiers par niveau conforme a la section 4, quelques tuiles ouvertes a l'oeil (route, fleuve, localites), taille totale mesuree et consignee.
6. Archiver l'arborescence avec son empreinte (`sha256sum`) et la date de l'extrait OSM.

## 6. Mise en service sur le serveur (procedure D-069, a executer plus tard)

Prerequis : sauvegarde verifiee, accord selon la table d'autonomie en vigueur (apres la premiere saisie reelle, deploiement = « toujours demander »).

1. Copier l'arborescence dans `/opt/sigtb/tuiles/<date-extrait>/` puis un lien `/opt/sigtb/tuiles/current` vers ce dossier (retour arriere par changement de lien).
2. **Copier** la configuration avant modification : `cp /etc/caddy/sigtb.caddy /etc/caddy/sigtb.caddy.avant-tuiles`.
3. Ajouter dans `deploy/vps/sigtb.caddy` (dans le depot, par PR), **avant** le bloc `handle` final de l'interface :

   ```caddy
   # Fond de carte du site (T6-14) : tuiles statiques generees depuis OSM (ODbL).
   handle_path /tuiles/* {
   	root * /opt/sigtb/tuiles/current
   	file_server
   	header Cache-Control "public, max-age=604800"
   }
   ```

4. Copier le fichier sur le serveur, **tester la syntaxe** : `caddy validate --config /etc/caddy/Caddyfile`, puis `systemctl reload caddy` (jamais `restart` : le Caddy sert six autres applications).
5. **Verifier les autres sites** du serveur (code HTTP de leur page d'accueil) et `https://sigtb.infranetgn.com/tuiles/11/<x>/<y>.png` (200, `image/png`).
6. Pointer SIGTB sur le fond :
   - soit le reglage serveur `carte_tuiles_url` = `https://sigtb.infranetgn.com/tuiles/{z}/{x}/{y}.png` (Parametres, sans rebuild) ;
   - soit la variable publique `VITE_CARTE_TUILES_URL` dans le `.env` de build, puis rebuild et deploiement de l'interface.
7. Controle apres mise en service : ouvrir le Jumeau et le Georeperage, onglet reseau du navigateur : **aucune** requete vers `tile.openstreetmap.org` ; attribution « Fond de carte SIGTB, donnees © OpenStreetMap » visible.

## 7. Retour arriere

- Au moindre ecart sur un autre site : `cp /etc/caddy/sigtb.caddy.avant-tuiles /etc/caddy/sigtb.caddy`, `caddy validate`, `systemctl reload caddy`.
- Cote SIGTB : vider `carte_tuiles_url` (ou la variable de build) : les cartes reviennent au fond par defaut.
- Les tuiles elles-memes ne sont jamais supprimees sans accord (dossier date conserve).

## 8. Mise a jour du fond

Regenerer depuis un extrait recent quand le reseau routier change (nouvelle piste, deviation) ; nouveau dossier date, bascule du lien `current`, ancien dossier conserve jusqu'au controle.
