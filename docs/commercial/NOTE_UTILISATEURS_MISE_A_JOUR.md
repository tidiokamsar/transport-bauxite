# SIGTB — Note utilisateurs : voir la nouvelle version (PWA)

**Une page, à transmettre à tous les utilisateurs après chaque déploiement.**

---

## Vous ne voyez pas la nouvelle version ? Deux minutes suffisent.

L'application SIGTB s'installe dans votre navigateur (mode application, fonctionne aussi hors connexion). Quand une nouvelle version est publiée, votre navigateur continue d'afficher **l'ancienne copie enregistrée** jusqu'à la mise à jour. C'est voulu : jamais de bascule de version en pleine saisie sur le terrain.

### Méthode 1 — le bandeau (la plus simple)
1. Rechargez la page (F5) ;
2. Un bandeau orange apparaît en haut : **« Nouvelle version disponible »** ;
3. Cliquez **« Mettre à jour »** : l'application se recharge seule sur la nouvelle version.

### Méthode 2 — la plus fiable (si le bandeau n'apparaît pas)
1. Appuyez **F12** (outils de développement) ;
2. Onglet **Application** → **Service Workers** → cliquez **Unregister** ;
3. Toujours dans Application → **Stockage** → **Effacer les données du site** ;
4. Rechargez la page (F5).

### Comment vérifier que vous avez la bonne version
En bas à gauche de l'écran : le code de construction affiché doit correspondre à la version annoncée par le support (ex. `71de0c1`). S'il affiche un code plus ancien, refaites la méthode 2.

### Vos données ne sont jamais perdues
La mise à jour du navigateur ne touche pas aux données : tout ce qui est saisi reste enregistré sur le serveur. Les saisies faites hors connexion partent vers le serveur dès que la connexion revient, avant toute bascule de version.

---

*SIGTB · Kogon Mining SARL — sigtb.infranetgn.com*
