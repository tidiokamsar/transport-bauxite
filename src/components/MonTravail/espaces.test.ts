import { describe, expect, it } from 'vitest';
import { lireRoute } from '../ui/routeur';
import { routeDeVue } from '../../routes/catalogue';
import { ESPACE_PAR_ROLE, ROLES_CONNUS } from '../../routes/niveaux';
import { A_AFFECTER } from '../Dispatch/recommandation';
import { ESPACES, ETATS_A_AFFECTER, choisirEspace, espacesDisponibles, lienDispatchVoyage, tuilesVisibles, type Droits } from './espaces';

// Espaces par metier (D-230) : proposes selon les droits, tuiles vers des ecrans existants.
// Lot S1 (D-258 proposee) : espaces Dispatch, Parc, Finance, Direction ;
// espace d'arrivee du role ; chef de poste propose aux roles d'exploitation.

const droits = (lecture: string[], ecriture: string[] = [], approbation: string[] = [], role: string | null = null): Droits => ({
  peutLire: (vue) => {
    const d = routeDeVue(vue)?.droit;
    return d === 'connecte' || (Array.isArray(d) && d.some((m) => lecture.includes(m)));
  },
  a: (m, action) => (action === 'view' ? lecture.includes(m) : action === 'create' ? ecriture.includes(m) : approbation.includes(m)),
  role,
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

  it('pointeur : production et dispatch ; le chef de poste exige l\'approbation', () => {
    const lecteur = espacesDisponibles(droits(['trips', 'dashboard'], ['trips'])).map((e) => e.id);
    expect(lecteur).toEqual(['production', 'dispatch']);
    const chef = espacesDisponibles(droits(['trips', 'dashboard'], ['trips'], ['trips'])).map((e) => e.id);
    expect(chef).toEqual(['production', 'chef-poste', 'dispatch']);
  });

  it('chef de poste propose au responsable d\'exploitation sans droit d\'approbation (S1)', () => {
    const exploitation = espacesDisponibles(droits(['trips', 'dashboard'], ['trips'], [], 'operations_manager')).map((e) => e.id);
    expect(exploitation).toContain('chef-poste');
    // Le chef de parc a la meme matrice, mais n'est pas un role d'exploitation.
    const parc = espacesDisponibles(droits(['trips', 'dashboard'], ['trips'], [], 'fleet_manager')).map((e) => e.id);
    expect(parc).not.toContain('chef-poste');
  });

  it('espace Direction : direction et administrateur seulement', () => {
    const tout = ['dashboard', 'trips', 'invoices', 'reports', 'maintenance'];
    expect(espacesDisponibles(droits(tout, [], [], 'director')).map((e) => e.id)).toContain('direction');
    expect(espacesDisponibles(droits(tout, [], [], 'admin')).map((e) => e.id)).toContain('direction');
    expect(espacesDisponibles(droits(tout, [], [], 'accountant')).map((e) => e.id)).not.toContain('direction');
  });

  it('saisies masquees sans droit d\'ecriture ; le stock des cuves reste consultable', () => {
    const e = ESPACES.find((x) => x.id === 'carburant')!;
    expect(tuilesVisibles(e, droits(['fuel'])).map((t) => t.id)).toEqual(['stock-cuves']);
    expect(tuilesVisibles(e, droits(['fuel'], ['fuel'])).map((t) => t.id)).toEqual(['fc', 'reception', 'inventaire', 'transfert', 'terrain', 'stock-cuves']);
  });

  it('choix : demande, sinon defaut memorise, sinon espace du role, sinon premier', () => {
    const dispo = espacesDisponibles(droits(['fuel', 'stock', 'vehicles'], ['fuel', 'stock', 'vehicles']));
    expect(dispo.map((e) => e.id)).toEqual(['flotte', 'carburant', 'magasin', 'pneus']);
    expect(choisirEspace(dispo, 'magasin', 'pneus')?.id).toBe('magasin');
    expect(choisirEspace(dispo, 'maintenance', 'pneus')?.id).toBe('pneus');
    expect(choisirEspace(dispo, null, 'inconnu')?.id).toBe('flotte');
    expect(choisirEspace(dispo, null, null, 'carburant')?.id).toBe('carburant');
    expect(choisirEspace(dispo, null, 'magasin', 'carburant')?.id).toBe('magasin');
    expect(choisirEspace(dispo, null, null, 'finance')?.id).toBe('flotte');
    expect(choisirEspace([], null, null)).toBeNull();
  });

  it('espace du role : un espace declare pour chaque role connu', () => {
    for (const r of ROLES_CONNUS) expect(ESPACES.some((e) => e.id === ESPACE_PAR_ROLE[r]), r).toBe(true);
  });

  it('affecter un camion : memes etats que le Dispatch, lien sur le voyage du jour', () => {
    expect(ETATS_A_AFFECTER).toEqual(A_AFFECTER);
    const lien = lienDispatchVoyage({ id: 't1', planned_date: '2026-11-29', departure_site_id: 's1', shift_id: 'h1' });
    const r = lireRoute(lien);
    expect(r.vue).toBe('dispatch');
    expect(r.requete).toMatchObject({ date: '2026-11-29', site: 's1', shift: 'h1', voyage: 't1' });
    // Valeur absente : parametre omis, jamais une valeur vide.
    expect(lireRoute(lienDispatchVoyage({ id: 't2', planned_date: '2026-11-29', departure_site_id: null, shift_id: null })).requete).toEqual({ date: '2026-11-29', voyage: 't2' });
  });
});
