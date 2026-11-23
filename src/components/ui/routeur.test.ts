import { describe, expect, it } from 'vitest';
import {
  adresseCanonique, ecrireRoute, lireRoute, memoriserRequeteListe, poserAnnonce, prendreAnnonce,
  routeAction, routeDetail, routeListe, routeModifier, routeNouveau,
} from './routeur';

describe('routeur v2 sans # (lot T4, KD-11)', () => {
  it('lit les cinq formes de route sur les adresses francaises', () => {
    expect(lireRoute('/admin/sites')).toEqual({ vue: 'sites', mode: 'liste', requete: {} });
    expect(lireRoute('/admin/sites/nouveau')).toEqual({ vue: 'sites', mode: 'nouveau', requete: {} });
    expect(lireRoute('/admin/sites/abc')).toEqual({ vue: 'sites', mode: 'detail', id: 'abc', requete: {} });
    expect(lireRoute('/admin/sites/abc/modifier')).toEqual({ vue: 'sites', mode: 'modifier', id: 'abc', requete: {} });
    expect(lireRoute('/flotte/engins/abc/remettre-en-service')).toEqual({ vue: 'vehicles', mode: 'action', id: 'abc', action: 'remettre-en-service', requete: {} });
  });

  it('la racine ouvre Mon travail, la racine d\'un pilier sa premiere entree, un chemin inconnu la page introuvable', () => {
    expect(lireRoute('/').vue).toBe('mon-travail');
    expect(lireRoute('').vue).toBe('mon-travail');
    expect(lireRoute('/flotte').vue).toBe('vehicles');
    expect(lireRoute('/n-existe/pas')).toEqual({ vue: 'introuvable', mode: 'liste', requete: { adresse: '/n-existe/pas' } });
  });

  it('le plus long prefixe gagne (analyses) et les alias fixent leur requete', () => {
    expect(lireRoute('/pilotage/analyses/cout-tonne').vue).toBe('tco-analysis');
    expect(lireRoute('/pilotage/analyses/flotte?onglet=fiabilite')).toEqual({ vue: 'fleet-health', mode: 'liste', requete: { onglet: 'fiabilite' } });
    expect(lireRoute('/operations/rotations/t1')).toEqual({ vue: 'trips', mode: 'detail', id: 't1', requete: {} });
    // Administration et Dispatch decoupes en pages (lot T4 restes).
    expect(lireRoute('/admin/utilisateurs')).toEqual({ vue: 'admin-utilisateurs', mode: 'liste', requete: {} });
    expect(lireRoute('/admin/utilisateurs/u1/desactiver')).toEqual({ vue: 'admin-utilisateurs', mode: 'action', id: 'u1', action: 'desactiver', requete: {} });
    expect(lireRoute('/operations/dispatch/supervision')).toEqual({ vue: 'dispatch-supervision', mode: 'liste', requete: {} });
    expect(lireRoute('/operations/dispatch/shift/preparer')).toEqual({ vue: 'dispatch-shift', mode: 'detail', id: 'preparer', requete: {} });
    expect(lireRoute('/operations/dispatch/t1/modifiee')).toEqual({ vue: 'dispatch', mode: 'action', id: 't1', action: 'modifiee', requete: {} });
  });

  it('lit la requete et tolere un segment mal encode', () => {
    expect(lireRoute('/admin/sites?q=mine%20nimba&f.statut=actif').requete).toEqual({ q: 'mine nimba', 'f.statut': 'actif' });
    expect(lireRoute('/admin/sites/%E0').id).toBe('%E0');
  });

  it('ecrit puis relit la meme route (aller-retour), valeurs vides omises', () => {
    const r = { vue: 'drivers', mode: 'detail' as const, id: 'd 1', requete: { onglet: 'historique', vide: '' } };
    const adresse = ecrireRoute(r);
    expect(adresse).toBe('/flotte/chauffeurs/d%201?onglet=historique');
    expect(lireRoute(adresse)).toEqual({ vue: 'drivers', mode: 'detail', id: 'd 1', requete: { onglet: 'historique' } });
  });

  it('refuse une route detail ou action sans identifiant', () => {
    expect(() => ecrireRoute({ vue: 'sites', mode: 'detail' })).toThrow();
    expect(() => ecrireRoute({ vue: 'sites', mode: 'action', id: 'a' })).toThrow();
  });

  it('un ecran absent de la table donne la page introuvable, jamais une page blanche', () => {
    expect(ecrireRoute({ vue: 'ecran-inconnu', mode: 'liste' })).toBe('/introuvable?ecran=ecran-inconnu');
  });

  it('raccourcis de route et retour a la liste avec les filtres memorises', () => {
    expect(routeNouveau('sites')).toBe('/admin/sites/nouveau');
    expect(routeDetail('sites', 's1')).toBe('/admin/sites/s1');
    expect(routeDetail('sites', 's1', 'relations')).toBe('/admin/sites/s1?onglet=relations');
    expect(routeModifier('sites', 's1')).toBe('/admin/sites/s1/modifier');
    expect(routeAction('sites', 's1', 'desactiver')).toBe('/admin/sites/s1/desactiver');
    expect(routeListe('vehicles')).toBe('/flotte/engins');
    memoriserRequeteListe('vehicles', { q: 'cam', 'f.statut': 'suspendu' });
    expect(lireRoute(routeListe('vehicles')).requete).toEqual({ q: 'cam', 'f.statut': 'suspendu' });
  });

  it('annonce lue une seule fois', () => {
    poserAnnonce('Site désactivé.');
    expect(prendreAnnonce()).toBe('Site désactivé.');
    expect(prendreAnnonce()).toBe('');
  });
});

describe('anciennes adresses #/ (favoris, liens du serveur, courriels)', () => {
  it('lit encore la forme D-090 et la convertit', () => {
    expect(lireRoute('#/sites')).toEqual({ vue: 'sites', mode: 'liste', requete: {} });
    expect(lireRoute('#/vehicles/abc/remettre-en-service')).toEqual({ vue: 'vehicles', mode: 'action', id: 'abc', action: 'remettre-en-service', requete: {} });
    expect(lireRoute('#sites/x').id).toBe('x');
    expect(adresseCanonique('#/vehicles/v1?onglet=tare')).toBe('/flotte/engins/v1?onglet=tare');
    expect(adresseCanonique('#/invoices/f1')).toBe('/finance/factures/f1');
    expect(adresseCanonique('#/alerts/regles/nouveau?code=x')).toBe('/pilotage/controle/regles/nouveau?code=x');
    expect(adresseCanonique('/finance/factures/f1')).toBe('/finance/factures/f1');
  });

  it('redirige les vues retirees (D-139) vers l\'ecran equivalent', () => {
    expect(adresseCanonique('#/op-planification')).toBe('/operations/planification');
    expect(adresseCanonique('#/fiches')).toBe('/validations');
    expect(adresseCanonique('#/fiches/f1')).toBe('/operations/fiches/f1');
    expect(adresseCanonique('#/catalogue-fiches')).toBe('/admin/catalogue-fiches');
    expect(adresseCanonique('#/operations?date=2026-11-23')).toBe('/pilotage/commandement?date=2026-11-23&onglet=operations');
    expect(adresseCanonique('#/mon-poste')).toBe('/mon-travail');
  });

  it('chaque vue des liens produits par les migrations SQL est convertie (grep de #/ dans supabase/migrations)', () => {
    for (const vue of ['alerts', 'fiches', 'invoices', 'kilometrage', 'reconciliation', 'reports', 'tickets-cbg', 'trips', 'vehicles']) {
      const adresse = adresseCanonique(`#/${vue}/x1`);
      expect(adresse.startsWith('/introuvable'), vue).toBe(false);
      expect(adresse.startsWith('/'), vue).toBe(true);
    }
  });
});
