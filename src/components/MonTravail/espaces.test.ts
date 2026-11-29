import { describe, expect, it } from 'vitest';
import { lireRoute } from '../ui/routeur';
import { routeDeVue } from '../../routes/catalogue';
import { ESPACES, choisirEspace, espacesDisponibles, tuilesVisibles, type Droits } from './espaces';

// Espaces par metier (D-230) : proposes selon les droits, tuiles vers des ecrans existants.

const droits = (lecture: string[], ecriture: string[] = [], approbation: string[] = []): Droits => ({
  peutLire: (vue) => {
    const d = routeDeVue(vue)?.droit;
    return d === 'connecte' || (Array.isArray(d) && d.some((m) => lecture.includes(m)));
  },
  a: (m, action) => (action === 'view' ? lecture.includes(m) : action === 'create' ? ecriture.includes(m) : approbation.includes(m)),
});

describe('espaces par metier', () => {
  it('chaque tuile ouvre une route connue du catalogue', () => {
    for (const e of ESPACES) {
      for (const t of e.tuiles) {
        expect(routeDeVue(t.vue), `${e.id}/${t.id}`).toBeDefined();
        if (t.vers) expect(lireRoute(t.vers).vue, `${e.id}/${t.id}`).toBe(t.vue);
        expect(t.compteur || t.sansCompteur, `${e.id}/${t.id} : compteur ou motif`).toBeTruthy();
      }
    }
  });

  it('aucun espace sans droit de lecture', () => {
    expect(espacesDisponibles(droits(['dashboard']))).toEqual([]);
  });

  it('pointeur : production seule ; le chef de poste exige l\'approbation', () => {
    const lecteur = espacesDisponibles(droits(['trips', 'dashboard'], ['trips'])).map((e) => e.id);
    expect(lecteur).toEqual(['production']);
    const chef = espacesDisponibles(droits(['trips', 'dashboard'], ['trips'], ['trips'])).map((e) => e.id);
    expect(chef).toEqual(['production', 'chef-poste']);
  });

  it('saisies masquees sans droit d\'ecriture', () => {
    const e = ESPACES.find((x) => x.id === 'carburant')!;
    expect(tuilesVisibles(e, droits(['fuel']))).toEqual([]);
    expect(espacesDisponibles(droits(['fuel']))).toEqual([]);
    expect(tuilesVisibles(e, droits(['fuel'], ['fuel'])).map((t) => t.id)).toEqual(['fc', 'reception', 'inventaire', 'transfert', 'terrain']);
  });

  it('choix : demande, sinon defaut memorise, sinon premier', () => {
    const dispo = espacesDisponibles(droits(['fuel', 'stock', 'vehicles'], ['fuel', 'stock', 'vehicles']));
    expect(dispo.map((e) => e.id)).toEqual(['carburant', 'magasin', 'pneus']);
    expect(choisirEspace(dispo, 'magasin', 'pneus')?.id).toBe('magasin');
    expect(choisirEspace(dispo, 'maintenance', 'pneus')?.id).toBe('pneus');
    expect(choisirEspace(dispo, null, 'inconnu')?.id).toBe('carburant');
    expect(choisirEspace([], null, null)).toBeNull();
  });
});
