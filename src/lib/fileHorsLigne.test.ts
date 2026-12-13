import { readFileSync, readdirSync } from 'node:fs';
import { describe, expect, it, vi } from 'vitest';
import type { AccuseSync } from './accusesSync';
import { FileHorsLigne, LISTE_BLANCHE_INITIALE, TAILLE_LOT, type DependancesFile, type OperationEnvoyee } from './fileHorsLigne';
import { magasinMemoire, type MagasinFile } from './stockageHorsLigne';

const A = 'compte-a';
const B = 'compte-b';

const fabriquer = (options: Partial<DependancesFile> & { magasinPret?: MagasinFile; enLigne?: boolean } = {}) => {
  const magasin = options.magasinPret ?? magasinMemoire();
  let n = 0;
  const envoyerLot = vi.fn(options.envoyerLot ?? (async (ops: OperationEnvoyee[]) =>
    ops.map((o): AccuseSync => ({ client_id: o.client_id, accuse: 'accepte' }))));
  const file = new FileHorsLigne({
    magasin: Promise.resolve(magasin),
    envoyerLot,
    chargerListe: options.chargerListe ?? (async () => null),
    maintenant: () => 1_700_000_000_000,
    nouvelId: () => `id-${++n}`,
    verrou: options.verrou,
  }, options.enLigne ?? false);
  return { file, magasin, envoyerLot };
};

describe('FileHorsLigne : enregistrement (T6-04, TD-13)', () => {
  it('attribue une identité métier neuve à une correction FKM', async () => {
    const magasinPret = magasinMemoire([{ id: 'original', clientId: 'original', timestamp: 1,
      fonction: 'soumettre_fiche_fkm_voyage', args: { p_client_id: 'recu-original' },
      compte: A, status: 'a_arbitrer', retryCount: 0 }]);
    const { file } = fabriquer({ magasinPret });
    await file.definirCompte(A);
    expect((await file.corriger('original', { p_client_id: 'recu-original', p_valeur: 1020 })).ok).toBe(true);
    expect(await magasinPret.lireTout()).toContainEqual(expect.objectContaining({
      clientId: 'id-1', corrigeDe: 'original', args: { p_client_id: 'id-1', p_valeur: 1020 },
    }));
  });
  it('reprend le relevé FKM versionné depuis le stockage après réouverture', async () => {
    const initiale = fabriquer();
    await initiale.file.definirCompte(A);
    const args = { p_version: 2, p_client_id: 'fkm-stable', p_valeur: 1020 };
    const saisie = await initiale.file.fileRpc('soumettre_fiche_fkm_voyage', args);
    const reprise = fabriquer({ magasinPret: initiale.magasin });
    await reprise.file.definirCompte(A);
    reprise.file.definirEnLigne(true);
    await reprise.file.syncQueue();
    expect(reprise.envoyerLot).toHaveBeenCalledTimes(1);
    expect(reprise.envoyerLot).toHaveBeenCalledWith([expect.objectContaining({
      client_id: saisie.clientId, fonction: 'soumettre_fiche_fkm_voyage', args,
    })]);
    expect(await reprise.magasin.lireTout()).toHaveLength(0);
  });
  it('refuse une fonction hors liste blanche', async () => {
    const { file } = fabriquer();
    await file.definirCompte(A);
    await expect(file.fileRpc('signer_facture', {})).rejects.toThrow('non autorisee');
  });

  it('refuse une saisie sans compte connecte', async () => {
    const { file } = fabriquer();
    await expect(file.fileRpc('saisir_ligne_rotation', {})).rejects.toThrow('sans compte');
  });

  it('ecrit dans le stockage avant de rendre la main, rattachee au compte', async () => {
    const { file, magasin } = fabriquer();
    await file.definirCompte(A);
    const t = await file.fileRpc('saisir_ligne_rotation', { p_rang: 1 });
    const stockees = await magasin.lireTout();
    expect(stockees).toHaveLength(1);
    expect(stockees[0]).toMatchObject({ clientId: t.clientId, compte: A, status: 'en_attente' });
  });

  it('une file d\'un autre compte reste sur le poste, invisible et non envoyee', async () => {
    const { file, envoyerLot } = fabriquer();
    await file.definirCompte(A);
    await file.fileRpc('saisir_ligne_rotation', { p_rang: 1 });
    await file.definirCompte(null); // deconnexion
    expect(file.getQueue()).toHaveLength(0);
    await file.definirCompte(B);
    expect(file.getQueue()).toHaveLength(0);
    expect(file.diagnostic().autresComptes).toBe(1);
    file.definirEnLigne(true);
    await file.syncQueue();
    expect(envoyerLot).not.toHaveBeenCalled();
    await file.definirCompte(A);
    await file.syncQueue();
    expect(envoyerLot).toHaveBeenCalledTimes(1);
    expect(file.getQueue()).toHaveLength(0);
  });

  it('rattache une saisie reprise sans compte au premier compte connecte', async () => {
    const magasin = magasinMemoire([{ id: 'x', clientId: 'x', timestamp: 1, fonction: 'saisir_ligne_rotation', args: {}, status: 'en_attente', retryCount: 0 }]);
    const { file } = fabriquer({ magasinPret: magasin });
    await file.definirCompte(A);
    expect(file.getQueue()).toHaveLength(1);
    expect((await magasin.lireTout())[0].compte).toBe(A);
  });
});

describe('FileHorsLigne : envoi et accuses (D-154)', () => {
  it('retire les acceptees, garde a_arbitrer avec son motif', async () => {
    const envoyerLot = vi.fn(async (ops: OperationEnvoyee[]) => ops.map((o, i): AccuseSync => (
      i === 0 ? { client_id: o.client_id, accuse: 'accepte' } : { client_id: o.client_id, accuse: 'a_arbitrer', motif: 'Fiche deja validee' })));
    const { file, magasin } = fabriquer({ envoyerLot });
    await file.definirCompte(A);
    await file.fileRpc('saisir_ligne_rotation', { p_rang: 1 });
    await file.fileRpc('saisir_ligne_rotation', { p_rang: 2 });
    file.definirEnLigne(true);
    await file.syncQueue();
    const reste = await magasin.lireTout();
    expect(reste).toHaveLength(1);
    expect(reste[0]).toMatchObject({ status: 'a_arbitrer', error: 'Fiche deja validee' });
    expect(file.getQueueStatus()).toMatchObject({ aArbitrer: 1, confirmeesSession: 1 });
    expect(file.diagnostic().derniereSynchro).toBe(1_700_000_000_000);
  });

  it('reponse perdue : reste « envoye » et repart avec le meme identifiant client', async () => {
    const envois: string[][] = [];
    let echec = true;
    const envoyerLot = vi.fn(async (ops: OperationEnvoyee[]) => {
      envois.push(ops.map((o) => o.client_id));
      if (echec) throw new Error('Failed to fetch');
      return ops.map((o): AccuseSync => ({ client_id: o.client_id, accuse: 'deja_recu', statut_origine: 'accepte' }));
    });
    const { file, magasin } = fabriquer({ envoyerLot });
    await file.definirCompte(A);
    const t = await file.fileRpc('saisir_ligne_carburant', {});
    file.definirEnLigne(true);
    await file.syncQueue();
    expect((await magasin.lireTout())[0]).toMatchObject({ status: 'envoye', retryCount: 1 });
    echec = false;
    await file.syncQueue();
    expect(envois).toEqual([[t.clientId], [t.clientId]]);
    expect(await magasin.lireTout()).toHaveLength(0);
  });

  it(`envoie par lots de ${TAILLE_LOT}`, async () => {
    const { file, envoyerLot } = fabriquer();
    await file.definirCompte(A);
    for (let i = 0; i < 120; i++) await file.fileRpc('saisir_ligne_rotation', { p_rang: i });
    file.definirEnLigne(true);
    await file.syncQueue();
    expect(envoyerLot.mock.calls.map((c) => (c[0] as OperationEnvoyee[]).length)).toEqual([50, 50, 20]);
    expect(file.getQueue()).toHaveLength(0);
  });

  it('n\'envoie rien hors ligne ni sans le verrou entre onglets', async () => {
    const verrou = vi.fn(async () => false);
    const { file, envoyerLot } = fabriquer({ verrou });
    await file.definirCompte(A);
    await file.fileRpc('saisir_ligne_rotation', {});
    await file.syncQueue();
    expect(verrou).not.toHaveBeenCalled();
    file.definirEnLigne(true);
    await file.syncQueue();
    expect(verrou).toHaveBeenCalled();
    expect(envoyerLot).not.toHaveBeenCalled();
    expect(file.getQueueStatus().enAttente).toBe(1);
  });

  it('relit le stockage avant l\'envoi (saisie d\'un autre onglet)', async () => {
    const magasin = magasinMemoire();
    const { file, envoyerLot } = fabriquer({ magasinPret: magasin });
    await file.definirCompte(A);
    await magasin.ecrire([{ id: 'autre-onglet', clientId: 'autre-onglet', timestamp: 1, fonction: 'declarer_pause', args: {}, status: 'en_attente', retryCount: 0, compte: A }]);
    file.definirEnLigne(true);
    await file.syncQueue();
    expect((envoyerLot.mock.calls[0][0] as OperationEnvoyee[])[0].client_id).toBe('autre-onglet');
  });

  it("abandon trace : jamais de suppression, plus d'envoi, conserve dans le journal (T6-07)", async () => {
    const magasin = magasinMemoire();
    const envoyerLot = vi.fn(async (ops: OperationEnvoyee[]) => ops.map((o): AccuseSync => ({ client_id: o.client_id, accuse: 'refuse', motif: 'x' })));
    const { file } = fabriquer({ envoyerLot, magasinPret: magasin });
    await file.definirCompte(A);
    const t = await file.fileRpc('saisir_ligne_rotation', {});
    expect(await file.abandonner(t.id)).toEqual({ ok: true });
    expect(file.getQueue()).toHaveLength(0);
    expect(file.getQueueStatus()).toMatchObject({ total: 0, fileActive: false, abandonnees: 1 });
    const journal = file.getJournal();
    expect(journal).toHaveLength(1);
    expect(journal[0]).toMatchObject({ status: 'abandonne', statutAvantAbandon: 'en_attente' });
    expect((await magasin.lireTout())[0].status).toBe('abandonne');
    file.definirEnLigne(true);
    await file.syncQueue();
    expect(envoyerLot).not.toHaveBeenCalled();
    expect((await file.abandonner(t.id)).ok).toBe(false);
  });

  it('abandon refuse pour une saisie envoyee sans accuse, permis apres un refus', async () => {
    let echec = true;
    const envoyerLot = vi.fn(async (ops: OperationEnvoyee[]) => {
      if (echec) throw new Error('Failed to fetch');
      return ops.map((o): AccuseSync => ({ client_id: o.client_id, accuse: 'refuse', motif: 'x' }));
    });
    const { file } = fabriquer({ envoyerLot });
    await file.definirCompte(A);
    const t = await file.fileRpc('saisir_ligne_rotation', {});
    file.definirEnLigne(true);
    await file.syncQueue();
    expect(file.getQueue()[0].status).toBe('envoye');
    const refus = await file.abandonner(t.id);
    expect(refus.ok).toBe(false);
    echec = false;
    await file.syncQueue();
    expect(file.getQueue()[0].status).toBe('refuse');
    expect(await file.abandonner(t.id)).toEqual({ ok: true });
    expect(file.getJournal()[0].statutAvantAbandon).toBe('refuse');
  });

  it("le journal ne montre aucune saisie d'un autre compte", async () => {
    const { file } = fabriquer();
    await file.definirCompte(A);
    await file.fileRpc('saisir_ligne_rotation', {});
    await file.definirCompte(B);
    expect(file.getJournal()).toHaveLength(0);
    const autre = await file.fileRpc('declarer_pause', {});
    await file.definirCompte(A);
    expect(file.getJournal().map((t) => t.fonction)).toEqual(['saisir_ligne_rotation']);
    expect((await file.abandonner(autre.id)).ok).toBe(false);
  });
});

describe('Liste blanche locale alignee sur le serveur (T6-06)', () => {
  it('egale les fonctions inserees dans sync_operations_autorisees par les migrations', () => {
    const dossier = new URL('../../supabase/migrations/', import.meta.url);
    const serveur = new Set<string>();
    for (const nom of readdirSync(dossier).filter((f) => f.endsWith('.sql')).sort()) {
      const sql = readFileSync(new URL(nom, dossier), 'utf8');
      const re = /INSERT INTO public\.sync_operations_autorisees[^;]*?VALUES([\s\S]*?)ON CONFLICT/g;
      for (const bloc of sql.matchAll(re)) {
        const lignes = [...bloc[1].matchAll(/^\s*\('([a-z_]+)'/gm)];
        lignes.forEach((m, i) => {
          const texte = bloc[1].slice(m.index, i + 1 < lignes.length ? lignes[i + 1].index : bloc[1].length);
          // Fonctions reservees a l'appareil (D-221, emetteurs = appareil seul) : la porte des
          // comptes les refuse, elles n'entrent donc pas dans la file de la PWA.
          if (/ARRAY\['appareil'\]/.test(texte)) return;
          serveur.add(m[1]);
        });
      }
      for (const m of sql.matchAll(/UPDATE public\.sync_operations_autorisees SET actif = false WHERE fonction = '([a-z_]+)'/g)) serveur.delete(m[1]);
    }
    expect(serveur.size).toBeGreaterThan(0);
    expect([...LISTE_BLANCHE_INITIALE].sort()).toEqual([...serveur].sort());
  });
});
