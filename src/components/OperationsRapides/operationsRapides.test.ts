import { describe, expect, it } from 'vitest';
import { lireRoute } from '../ui/routeur';
import { routeDeVue } from '../../routes/catalogue';
import { actionsPossibles, type Etat } from '../Trips/cycle';
import {
  CHEMIN, ETAPES, OPERATIONS_RAPIDES, erreursHeures, etapesRestantes, heureEnvoyee, lireCompteur, momentProbable, operationsPermises,
  reculCompteur, routeOperation, voyagesDuCamion,
} from './operationsRapides';

// Saisies rapides (lot S3, D-262 proposee) : deductions de l'ecran, sans
// regle nouvelle. Le serveur (avancer_voyage, saisir_releve_compteur) reste
// seul juge ; ces tests verifient que l'ecran ne propose jamais une etape que
// le cycle refuserait, ni une pesee KOGON.

describe('saisies rapides : routes et droits', () => {
  it('chaque operation a une route declaree, lisible par l\'adresse produite', () => {
    for (const o of OPERATIONS_RAPIDES) {
      expect(routeDeVue(o.vue), o.id).toBeDefined();
      expect(lireRoute(routeOperation(o.id)).vue).toBe(o.vue);
    }
    const r = lireRoute(routeOperation('chargement', { camion: 'v1', voyage: 't4' }));
    expect(r.requete).toEqual({ camion: 'v1', voyage: 't4' });
    // Valeur absente : parametre omis, jamais vide.
    expect(lireRoute(routeOperation('releve-km', { camion: null })).requete).toEqual({});
  });

  it('operations proposees selon les droits du compte', () => {
    const tout = { peutLire: () => true, peutEcrire: () => true, peutLireModule: () => true };
    expect(operationsPermises(tout).map((o) => o.id)).toEqual(['chargement', 'dechargement', 'releve-km', 'panne', 'plein', 'pointage']);
    // Chauffeur : lecture seule ; la panne se signale avec la lecture de la flotte (creer_demande_atelier).
    const lecteur = { peutLire: () => true, peutEcrire: () => false, peutLireModule: (m: string) => m === 'vehicles' };
    expect(operationsPermises(lecteur).map((o) => o.id)).toEqual(['panne']);
    const carburant = { peutLire: () => true, peutEcrire: (m: string) => m === 'fuel', peutLireModule: () => false };
    expect(operationsPermises(carburant).map((o) => o.id)).toEqual(['plein']);
  });
});

describe('saisies rapides : etapes du voyage', () => {
  it('le chemin suit des transitions admises par le cycle, sans pesee KOGON', () => {
    for (let i = 0; i < CHEMIN.length - 1; i += 1) {
      expect(actionsPossibles(CHEMIN[i]).normales, `${CHEMIN[i]} vers ${CHEMIN[i + 1]}`).toContain(CHEMIN[i + 1]);
    }
    expect([...ETAPES.chargement, ...ETAPES.dechargement]).not.toContain('WEIGHED_OUT');
    expect([...ETAPES.chargement, ...ETAPES.dechargement]).not.toContain('WEIGHED_IN');
    expect([...ETAPES.chargement, ...ETAPES.dechargement]).not.toContain('ACCEPTED');
  });

  it('etapes restantes depuis l\'etat du voyage', () => {
    expect(etapesRestantes('ASSIGNED', 'chargement').etapes).toEqual(['AT_LOADING', 'LOADING', 'LOADED']);
    expect(etapesRestantes('AT_LOADING', 'chargement').etapes).toEqual(['LOADING', 'LOADED']);
    expect(etapesRestantes('LOADING', 'chargement').etapes).toEqual(['LOADED']);
    expect(etapesRestantes('LOADED', 'dechargement').etapes).toEqual(['IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'DELIVERED']);
    expect(etapesRestantes('WEIGHED_OUT', 'dechargement').etapes).toEqual(['IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'DELIVERED']);
    expect(etapesRestantes('UNLOADING', 'dechargement').etapes).toEqual(['DELIVERED']);
    expect(etapesRestantes('WEIGHED_IN', 'dechargement').etapes).toEqual(['DELIVERED']);
  });

  it('chaque premiere etape restante est une suite admise de l\'etat (aucune etape sautee)', () => {
    for (const op of ['chargement', 'dechargement'] as const) {
      for (const e of ['ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN'] as Etat[]) {
        const { etapes } = etapesRestantes(e, op);
        if (etapes.length === 0) continue;
        expect(actionsPossibles(e).normales, `${op} depuis ${e}`).toContain(etapes[0]);
      }
    }
  });

  it('refus explique quand rien n\'est a enregistrer', () => {
    expect(etapesRestantes('PLANNED', 'chargement').motif).toMatch(/affectez d'abord/);
    expect(etapesRestantes('LOADED', 'chargement').motif).toMatch(/déjà déclaré/);
    expect(etapesRestantes('ASSIGNED', 'dechargement').motif).toMatch(/pas encore déclaré/);
    expect(etapesRestantes('DELIVERED', 'dechargement').motif).toMatch(/déjà déclaré/);
    expect(etapesRestantes('CANCELLED', 'chargement').motif).toBeTruthy();
    expect(etapesRestantes(null, 'chargement').etapes).toEqual([]);
  });

  it('voyage du camion : le plus avance d\'abord, puis le premier prevu', () => {
    const v = (id: string, etat: string, ref: string, camion = 'c1', date = '2026-11-29') => ({ id, reference: ref, planned_date: date, vehicle_id: camion, etat });
    const liste = [v('a', 'ASSIGNED', 'V-2'), v('b', 'ASSIGNED', 'V-1'), v('c', 'AT_LOADING', 'V-3'), v('d', 'LOADED', 'V-4'), v('e', 'ASSIGNED', 'V-0', 'c2')];
    expect(voyagesDuCamion(liste, 'c1', 'chargement').map((x) => x.id)).toEqual(['c', 'b', 'a']);
    expect(voyagesDuCamion(liste, 'c1', 'dechargement').map((x) => x.id)).toEqual(['d']);
    expect(voyagesDuCamion(liste, 'c3', 'chargement')).toEqual([]);
  });

  it('heures : lisibles, pas dans le futur, dans l\'ordre, pas avant la derniere etape', () => {
    const t = Date.parse('2026-11-29T10:00:00');
    expect(erreursHeures(['2026-11-29T09:00', '2026-11-29T09:30'], null, t)).toEqual([]);
    expect(erreursHeures(['', '2026-11-29T09:30'], null, t)).toHaveLength(1);
    expect(erreursHeures(['2026-11-29T11:00'], null, t)[0]).toMatch(/futur/);
    expect(erreursHeures(['2026-11-29T09:30', '2026-11-29T09:00'], null, t)[0]).toMatch(/précédente/);
    expect(erreursHeures(['2026-11-29T08:00'], new Date('2026-11-29T08:30:00').toISOString(), t)[0]).toMatch(/dernière étape/);
    // Meme minute que la derniere etape : admise (le champ n'a pas les secondes).
    expect(erreursHeures(['2026-11-29T08:30'], new Date('2026-11-29T08:30:40').toISOString(), t)).toEqual([]);
  });

  it('heure envoyee : jamais avant la derniere etape de la meme minute', () => {
    const derniere = new Date('2026-11-29T08:30:40').toISOString();
    expect(heureEnvoyee('2026-11-29T08:30', derniere)).toBe(derniere);
    expect(heureEnvoyee('2026-11-29T08:45', derniere)).toBe(new Date('2026-11-29T08:45').toISOString());
    expect(heureEnvoyee('2026-11-29T08:45', null)).toBe(new Date('2026-11-29T08:45').toISOString());
  });
});

describe('saisies rapides : releve kilometrique', () => {
  it('moment deduit de l\'etat du voyage et des releves deja saisis', () => {
    expect(momentProbable('ASSIGNED', [])).toBe('autre');
    expect(momentProbable('LOADED', [])).toBe('depart_charge');
    expect(momentProbable('IN_TRANSIT', ['depart_charge'])).toBe('autre');
    expect(momentProbable('AT_DESTINATION', ['depart_charge'])).toBe('arrivee_depot');
    expect(momentProbable('DELIVERED', ['depart_charge', 'arrivee_depot'])).toBe('fin_rotation');
    expect(momentProbable('DELIVERED', ['depart_charge', 'arrivee_depot', 'fin_rotation'])).toBe('autre');
    expect(momentProbable(null, [])).toBe('autre');
  });

  it('compteur lu en chiffres, recul signale sans bloquer', () => {
    expect(lireCompteur('12 345')).toBe(12345);
    expect(lireCompteur('12345,5')).toBe(12345.5);
    expect(lireCompteur('-3')).toBeNull();
    expect(lireCompteur('abc')).toBeNull();
    expect(lireCompteur('')).toBeNull();
    expect(reculCompteur(100, 200)).toMatch(/inférieur/);
    expect(reculCompteur(300, 200)).toBeNull();
    expect(reculCompteur(100, null)).toBeNull();
  });
});
