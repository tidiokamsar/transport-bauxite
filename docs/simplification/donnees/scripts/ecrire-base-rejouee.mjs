// Mise en forme des extractions de extraire-base-rejouee.sh (appele par lui).
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { ecrireJson } from './outils.mjs';

const [tmp, bilan, nbFichiers, dernierFichier, sha] = process.argv.slice(2);
const lire = (nom) => JSON.parse(readFileSync(join(tmp, nom), 'utf-8'));
const source = `base rejouee dans un conteneur jetable (scripts/rejeu-migrations.sh) ; bilan du rejeu : ${bilan} ; depot : ${nbFichiers} fichiers de migration, dernier ${dernierFichier}, commit ${sha}`;
const extrait_le = new Date().toISOString();

const matrice = {
  source: `${source} ; table public.role_permissions et enum public.user_role`,
  extrait_le,
  roles: lire('roles.json'),
  roles_presents_dans_la_matrice: lire('roles_matrice.json'),
  modules: lire('modules.json'),
  droits: lire('droits.json'),
};
console.log(`${matrice.roles.length} roles, ${matrice.modules.length} modules, ${matrice.droits.length} lignes -> ${ecrireJson('matrice-roles.json', matrice)}`);

const gabarits = lire('gabarits.json');
if (gabarits === null) {
  console.log('v_fiches_gabarits absente a ce stade du rejeu : gabarits-fiches.json non ecrit');
} else {
  // Champs a saisir par gabarit : champs des sections « releves » et « formulaire »,
  // colonnes des grilles (hors colonne de rang), lignes prevues par la feuille.
  const resume = gabarits.map((g) => {
    const sections = Array.isArray(g.sections) ? g.sections : [];
    const grilles = sections.filter((s) => s.type === 'grille');
    const colonnes = grilles.flatMap((s) => (s.colonnes ?? []).filter((c) => c.type !== 'rang'));
    const entete = sections.filter((s) => s.type === 'entete').flatMap((s) => s.champs ?? []);
    const releves = sections.filter((s) => s.type === 'releves').flatMap((s) => s.champs ?? []);
    const formulaire = sections.filter((s) => s.type === 'formulaire').flatMap((s) => s.champs ?? []);
    return {
      code: g.code, type_fiche: g.type_fiche, version: g.version, nom: g.nom,
      types_de_sections: sections.map((s) => s.type),
      champs_entete_preremplis: entete.length,
      champs_releves: releves.length,
      champs_formulaire: formulaire.length,
      colonnes_par_ligne: colonnes.length,
      marques_obligatoires: [...colonnes, ...releves, ...formulaire].filter((c) => c.obligatoire).length,
      libelles_colonnes: colonnes.map((c) => c.libelle),
      libelles_formulaire: formulaire.map((c) => c.libelle),
      lignes_libres: grilles.map((s) => s.lignes_libres ?? null),
      observations: sections.some((s) => s.type === 'observations'),
    };
  });
  console.log(`${gabarits.length} gabarits -> ${ecrireJson('gabarits-fiches.json', { source: `${source} ; vue public.v_fiches_gabarits`, extrait_le, resume, gabarits })}`);
}
