import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { ROUTES, VUE_ACCUEIL, droitDeVue, routeDeVue } from './catalogue';
import {
  ADMINISTRATION_ET_AVANCE, QUOTIDIEN_PAR_ROLE, ROLES_CONNUS, SUIVI_ET_CONTROLE, VUE_TOUS_LES_MODULES,
  ecransDuCatalogue, estEcranEditeur, libelleRole, menuParNiveaux, niveauDeVue, quotidienDuRole,
} from './niveaux';

// Navigation par niveaux (lot S1, D-260 proposee) : classement seulement,
// aucun droit change ; tout ecran du menu d'origine garde une place.

interface Droit { role: string; module: string; can_view: boolean }
const MATRICE = JSON.parse(readFileSync(join(__dirname, '..', '..', 'docs', 'simplification', 'donnees', 'matrice-roles.json'), 'utf-8')) as { roles: string[]; droits: Droit[] };

/** Lecture d'un ecran par un role, d'apres la matrice extraite de la base rejouee (logique de canAccessModule). */
const lit = (role: string) => (vue: string) => {
  if (role === 'admin') return true;
  const droit = droitDeVue(vue);
  if (!droit) return false;
  if (droit === 'connecte') return true;
  return droit.some((m) => MATRICE.droits.some((d) => d.role === role && d.module === m && d.can_view));
};

const AU_MENU = ROUTES.filter((r) => !r.horsMenu).map((r) => r.vue);
const CLASSES = [...SUIVI_ET_CONTROLE, ...ADMINISTRATION_ET_AVANCE].flatMap((g) => g.vues);

describe('navigation par niveaux (S1)', () => {
  it('chaque entree du menu d\'origine est classee une seule fois (niveau 2 ou 3), Mon travail en tete', () => {
    expect(AU_MENU).toContain(VUE_ACCUEIL);
    for (const v of AU_MENU.filter((x) => x !== VUE_ACCUEIL)) {
      expect(CLASSES.filter((c) => c === v), v).toHaveLength(1);
    }
    for (const c of CLASSES) expect(AU_MENU, c).toContain(c);
  });

  it('les roles de l\'enum sont ceux de la matrice rejouee', () => {
    expect([...ROLES_CONNUS].sort()).toEqual([...MATRICE.roles].sort());
  });

  it('niveau 1 : 4 a 8 ecrans quotidiens declares et lisibles par chaque role', () => {
    for (const role of ROLES_CONNUS) {
      const q = QUOTIDIEN_PAR_ROLE[role];
      expect(new Set(q).size, role).toBe(q.length);
      expect(q.length, role).toBeGreaterThanOrEqual(4);
      expect(q.length, role).toBeLessThanOrEqual(8);
      for (const v of q) {
        expect(routeDeVue(v), `${role} : ${v}`).toBeDefined();
        expect(lit(role)(v), `${role} lit ${v}`).toBe(true);
      }
      expect(menuParNiveaux(role, lit(role)).niveau1).toHaveLength(q.length + 1);
    }
  });

  it('un ecran quotidien sort des niveaux 2 et 3 ; tout ecran lisible reste au menu', () => {
    for (const role of ROLES_CONNUS) {
      const m = menuParNiveaux(role, lit(role));
      const n23 = [...m.niveau2, ...m.niveau3].flatMap((g) => g.vues);
      for (const v of m.niveau1) expect(n23, `${role} : ${v}`).not.toContain(v);
      const lisibles = AU_MENU.filter(lit(role));
      for (const v of lisibles) expect([...m.niveau1, ...n23], `${role} : ${v}`).toContain(v);
      expect(m.niveau2.every((g) => g.vues.length > 0) && m.niveau3.every((g) => g.vues.length > 0)).toBe(true);
    }
  });

  it('les ecrans editeur ne s\'affichent que si voitEcran les accepte', () => {
    const sansEditeur = (v: string) => !estEcranEditeur(v);
    const m = menuParNiveaux('admin', sansEditeur);
    expect(m.niveau3.some((g) => g.id === 'editeur')).toBe(false);
    expect(ecransDuCatalogue(sansEditeur).some((r) => r.pilier === 'editeur')).toBe(false);
    expect(menuParNiveaux('admin', () => true).niveau3.some((g) => g.id === 'editeur')).toBe(true);
  });

  it('Tous les modules : menu et ecrans ouverts depuis Mon travail, sans les ecrans « plus tard »', () => {
    const vues = ecransDuCatalogue(() => true).map((r) => r.vue);
    for (const v of ['mon-poste-chef', 'demandes-atelier', 'carte-evenements', 'terrain-carburant', 'terrain-magasin', 'terrain-pneus', 'previsions', 'quick-actions']) {
      expect(vues, v).toContain(v);
    }
    expect(vues).not.toContain('iot-dashboard');
    expect(vues).not.toContain('introuvable');
    expect(vues).not.toContain(VUE_TOUS_LES_MODULES);
    expect(routeDeVue(VUE_TOUS_LES_MODULES)?.droit).toBe('connecte');
  });

  it('niveau d\'un ecran et role inconnu', () => {
    expect(niveauDeVue('dispatch', 'operations_manager')).toBe(1);
    expect(niveauDeVue('dispatch', 'accountant')).toBe(2);
    expect(niveauDeVue('settings', 'accountant')).toBe(3);
    expect(niveauDeVue('mon-poste-chef', 'accountant')).toBeNull();
    expect(quotidienDuRole('inconnu')).toEqual(['mes-validations', 'dashboard']);
    expect(libelleRole('fleet_manager')).toBe('Responsable de flotte');
    expect(libelleRole(null)).toBe('Profil sans rôle connu');
  });
});

describe('D-269 : modules hors menu operationnel', () => {
  const HORS_MENU = ['contrats', 'purchases', 'moyens-generaux', 'budgets', 'hr-payroll'];
  it('aucun role ne les voit au menu ; adresse conservee', () => {
    for (const role of ROLES_CONNUS) {
      const m = menuParNiveaux(role, lit(role));
      const tout = [...m.niveau1, ...[...m.niveau2, ...m.niveau3].flatMap((g) => g.vues)];
      for (const v of HORS_MENU) expect(tout, `${role} : ${v}`).not.toContain(v);
    }
    for (const v of HORS_MENU) expect(routeDeVue(v), v).toBeDefined();
  });
  it('Tarifs et couts remplace Contrats pour le charge de contrats', () => {
    expect(QUOTIDIEN_PAR_ROLE.contract_manager).toContain('tarifs-couts');
    expect(QUOTIDIEN_PAR_ROLE.contract_manager).not.toContain('contrats');
  });
});
