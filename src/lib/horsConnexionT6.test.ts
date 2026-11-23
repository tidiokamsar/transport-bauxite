import { describe, expect, it } from 'vitest';
import { MOTIF_CONNEXION_REQUISE, motifConnexionRequise } from './connexionRequise';
import { CopiesLecture, MAX_LIGNES_COPIE, estCopiable, magasinCopiesMemoire } from './copiesLecture';
import { documentAssistance, etatAffiche, nomFichierAssistance, trierJournal } from './saisiesHorsLigne';
import { LISTE_BLANCHE_INITIALE, type OfflineTransaction } from './fileHorsLigne';

const autorisee = (f: string) => LISTE_BLANCHE_INITIALE.includes(f);

describe('Necessite une connexion (T6-06)', () => {
  it('en ligne : toute action est possible', () => {
    expect(motifConnexionRequise(true, undefined, autorisee)).toBeNull();
  });
  it('hors ligne : action sans fonction de file desactivee avec le motif', () => {
    expect(motifConnexionRequise(false, undefined, autorisee)).toBe(MOTIF_CONNEXION_REQUISE);
    expect(MOTIF_CONNEXION_REQUISE.startsWith('Nécessite une connexion')).toBe(true);
  });
  it('hors ligne : seule une fonction de la liste blanche reste possible', () => {
    expect(motifConnexionRequise(false, 'saisir_pointage_fiche', autorisee)).toBeNull();
    expect(motifConnexionRequise(false, 'emettre_facture', autorisee)).toBe(MOTIF_CONNEXION_REQUISE);
  });
});

describe('Copies de lecture par liste (T6-05)', () => {
  const fabriquer = (t = 1_000) => new CopiesLecture(async () => magasinCopiesMemoire(), () => t);

  it('referentiels seulement : ni factures, ni RH, ni indicateurs', () => {
    expect(['vehicles', 'drivers', 'sites', 'shifts'].every(estCopiable)).toBe(true);
    expect(['invoices', 'hr-employees', 'paiements', 'dashboard', 'centre-pilotage'].some(estCopiable)).toBe(false);
  });

  it('copie datee, rattachee au compte, jamais lue par un autre compte', async () => {
    const c = fabriquer(42);
    expect(await c.enregistrer('a', 'vehicles', [{ id: 1 }])).toBe(true);
    expect(await c.lire('a', 'vehicles')).toEqual({ compte: 'a', vue: 'vehicles', copieLe: 42, lignes: [{ id: 1 }] });
    expect(await c.lire('b', 'vehicles')).toBeNull();
    expect(await c.lire(null, 'vehicles')).toBeNull();
  });

  it('refuse une liste non copiable, sans compte ou trop longue', async () => {
    const c = fabriquer();
    expect(await c.enregistrer('a', 'invoices', [{ id: 1 }])).toBe(false);
    expect(await c.enregistrer(null, 'vehicles', [{ id: 1 }])).toBe(false);
    expect(await c.enregistrer('a', 'vehicles', new Array(MAX_LIGNES_COPIE + 1).fill({}))).toBe(false);
    expect(await c.lire('a', 'vehicles')).toBeNull();
  });

  it('effacement a la deconnexion', async () => {
    const c = fabriquer();
    await c.enregistrer('a', 'drivers', [{ id: 1 }]);
    await c.effacerTout();
    expect(await c.lire('a', 'drivers')).toBeNull();
  });

  it('stockage indisponible : aucune copie, aucune erreur', async () => {
    const c = new CopiesLecture(async () => { throw new Error('quota'); });
    expect(await c.enregistrer('a', 'sites', [])).toBe(false);
    expect(await c.lire('a', 'sites')).toBeNull();
    await expect(c.effacerTout()).resolves.toBeUndefined();
  });
});

const t = (id: string, status: OfflineTransaction['status'], compte = 'a', timestamp = 1): OfflineTransaction =>
  ({ id, clientId: id, timestamp, fonction: 'saisir_ligne_rotation', args: { p_rang: 1 }, status, retryCount: 0, compte });

describe('Page des saisies hors connexion (T6-07)', () => {
  it('etats affiches : en cours d\'envoi seulement pendant un envoi', () => {
    expect(etatAffiche('envoye', true)).toBe('en_cours');
    expect(etatAffiche('envoye', false)).toBe('envoyee');
    expect(etatAffiche('refuse', false)).toBe('refusee');
    expect(etatAffiche('abandonne', false)).toBe('abandonnee');
  });

  it('tri : a traiter d\'abord, abandons a la fin', () => {
    const ordre = trierJournal([t('1', 'abandonne'), t('2', 'en_attente'), t('3', 'a_arbitrer'), t('4', 'refuse')]).map((x) => x.id);
    expect(ordre).toEqual(['3', '4', '2', '1']);
  });

  it('export d\'assistance : seulement le compte connecte, sans compteur des autres comptes', () => {
    const doc = documentAssistance([t('1', 'en_attente'), t('2', 'refuse', 'b')], {
      compte: 'a', stockage: 'indexeddb', derniereSynchro: null, dernierContact: 0, autresComptes: 3,
    }, { maintenant: Date.UTC(2026, 10, 23, 19, 5), enLigne: false });
    expect(doc.saisies.map((s) => s.client_id)).toEqual(['1']);
    expect(doc.compte).toBe('a');
    expect(JSON.stringify(doc)).not.toContain('autres');
    expect(doc.poste.derniere_synchro).toBeNull();
    expect(nomFichierAssistance(Date.UTC(2026, 10, 23, 19, 5))).toBe('sigtb-saisies-hors-ligne-20261123-1905.json');
  });

  it('export sans compte connecte : aucune saisie', () => {
    const doc = documentAssistance([t('1', 'en_attente')], {
      compte: null, stockage: 'indexeddb', derniereSynchro: null, dernierContact: null, autresComptes: 0,
    }, { maintenant: 0, enLigne: true });
    expect(doc.saisies).toHaveLength(0);
  });
});
