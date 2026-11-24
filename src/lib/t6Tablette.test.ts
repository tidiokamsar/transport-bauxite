import { describe, expect, it, vi } from 'vitest';
import type { AccuseSync } from './accusesSync';
import { FileHorsLigne, peutCorriger, type DependancesFile, type OperationEnvoyee } from './fileHorsLigne';
import { magasinMemoire, type MagasinFile } from './stockageHorsLigne';
import { CopiesLecture, MAX_CONTEXTES_COPIES, magasinCopiesMemoire } from './copiesLecture';
import { argsCorriges, champsDepuisArgs, correctionModifiee, valeursInitiales } from './correctionSaisie';
import { documentAssistance, etatAffiche, trierJournal } from './saisiesHorsLigne';
import {
  VERSION_PWA, comparerVersions, onRefusVersion, rangVersion, refusDepuisControle, refusDepuisErreur, signalerRefusVersion,
} from './versionApplication';
import {
  argsCarburant, argsPointage, carburantDepuisArgs, pointageDepuisArgs, type SaisieCarburant, type SaisiePointage,
} from '../components/Fiches/cycleFiche';

// Lot T6 tablette (D-210) : correction d'une saisie refusee, copies de
// lecture bornees, version minimale d'application.

const A = 'compte-a';

const fabriquer = (options: Partial<DependancesFile> & { magasinPret?: MagasinFile } = {}) => {
  const magasin = options.magasinPret ?? magasinMemoire();
  let n = 0;
  let t = 1_700_000_000_000;
  const envoyerLot = vi.fn(options.envoyerLot ?? (async (ops: OperationEnvoyee[]) =>
    ops.map((o): AccuseSync => ({ client_id: o.client_id, accuse: 'refuse', motif: 'Fiche deja validee' }))));
  const file = new FileHorsLigne({
    magasin: Promise.resolve(magasin), envoyerLot, chargerListe: async () => null,
    maintenant: () => t++, nouvelId: () => `id-${++n}`,
  }, false);
  return { file, magasin, envoyerLot };
};

/** Une saisie refusee par le serveur, sur le compte A. */
const saisieRefusee = async () => {
  const f = fabriquer();
  await f.file.definirCompte(A);
  const origine = await f.file.fileRpc('saisir_pointage_fiche', { p_fiche_id: 'f1', p_index_debut: 10, p_index_fin: 5 });
  f.file.definirEnLigne(true);
  await f.file.syncQueue();
  f.file.definirEnLigne(false);
  return { ...f, origine };
};

describe('Correction d\'une saisie refusee (D-210)', () => {
  it('cree une nouvelle saisie liee, l\'originale reste tracee et inchangee', async () => {
    const { file, magasin, origine } = await saisieRefusee();
    const avant = (await magasin.lireTout()).find((x) => x.id === origine.id)!;
    expect(avant.status).toBe('refuse');
    const r = await file.corriger(origine.id, { p_fiche_id: 'f1', p_index_debut: 5, p_index_fin: 10 });
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.correction.clientId).not.toBe(origine.clientId);
    expect(r.correction).toMatchObject({ fonction: 'saisir_pointage_fiche', status: 'en_attente', corrigeDe: origine.clientId, compte: A });
    const stockees = await magasin.lireTout();
    expect(stockees).toHaveLength(2);
    const o = stockees.find((x) => x.id === origine.id)!;
    expect(o).toMatchObject({ status: 'remplacee', statutAvantRemplacement: 'refuse', remplaceePar: r.correction.clientId, error: 'Fiche deja validee' });
    expect(o.args).toEqual(avant.args);
    expect(file.getQueue().map((x) => x.id)).toEqual([r.correction.id]);
    expect(file.getJournal()).toHaveLength(2);
    expect(file.getQueueStatus()).toMatchObject({ remplacees: 1, refuse: 0, enAttente: 1 });
  });

  it('la correction part avec le lien corrige_client_id, l\'originale n\'est jamais renvoyee', async () => {
    const { file, envoyerLot, origine } = await saisieRefusee();
    const r = await file.corriger(origine.id, { p_fiche_id: 'f1', p_index_debut: 5, p_index_fin: 10 });
    if (!r.ok) throw new Error(r.motif);
    file.definirEnLigne(true);
    await file.syncQueue();
    const appels = envoyerLot.mock.calls;
    const dernier = appels[appels.length - 1][0] as OperationEnvoyee[];
    expect(dernier).toEqual([expect.objectContaining({ client_id: r.correction.clientId, corrige_client_id: origine.clientId })]);
  });

  it('refuse de corriger une saisie en attente, abandonnee ou deja corrigee', async () => {
    const { file, origine } = await saisieRefusee();
    const attente = await file.fileRpc('saisir_pointage_fiche', {});
    expect(await file.corriger(attente.id, {})).toMatchObject({ ok: false });
    expect((await file.corriger(origine.id, {})).ok).toBe(true);
    expect(await file.corriger(origine.id, {})).toMatchObject({ ok: false, motif: expect.stringContaining('déjà corrigée') });
    expect(await file.corriger('inconnue', {})).toMatchObject({ ok: false });
  });

  it('une saisie d\'un autre compte ne se corrige pas', async () => {
    const { file, origine } = await saisieRefusee();
    await file.definirCompte('compte-b');
    expect(await file.corriger(origine.id, {})).toMatchObject({ ok: false, motif: expect.stringContaining('introuvable') });
  });

  it('page : etat « corrigee », tri apres les saisies a traiter, export avec le lien', () => {
    const base = { fonction: 'declarer_pause', args: {}, retryCount: 0, compte: A };
    const o = { ...base, id: 'o', clientId: 'o', timestamp: 1, status: 'remplacee' as const, remplaceePar: 'c', remplaceeLe: 5, statutAvantRemplacement: 'refuse' as const };
    const c = { ...base, id: 'c', clientId: 'c', timestamp: 2, status: 'refuse' as const, corrigeDe: 'o' };
    expect(etatAffiche('remplacee', false)).toBe('corrigee');
    expect(trierJournal([o, c]).map((x) => x.id)).toEqual(['c', 'o']);
    const doc = documentAssistance([o, c], { compte: A, stockage: 'memoire', derniereSynchro: null, dernierContact: null, autresComptes: 0 }, { maintenant: 0, enLigne: true });
    expect(doc.saisies.find((s) => s.client_id === 'c')?.corrige_client_id).toBe('o');
    expect(doc.saisies.find((s) => s.client_id === 'o')).toMatchObject({ remplacee_par: 'c', statut_avant_remplacement: 'refuse' });
  });
});

describe('Formulaire pre-rempli (D-210)', () => {
  it('pointage : aller-retour arguments -> formulaire -> arguments identique', () => {
    const args = argsPointage('f1', {
      vehicle_id: 'v1', index_debut: '100', index_fin: '108,5', heures_productives: '7', periode_debut: '2026-11-23T06:00', periode_fin: '',
      operateur: 'Opérateur A', observations: '', motif: '',
    } as SaisiePointage);
    expect(argsPointage('f1', pointageDepuisArgs(args))).toEqual(args);
    expect(pointageDepuisArgs(args)).toMatchObject({ index_fin: '108.5', periode_fin: '', operateur: 'Opérateur A' });
  });

  it('carburant : aller-retour, motif de correction conserve', () => {
    const v: SaisieCarburant = {
      rang: '2', vehicle_id: 'v1', distribue_le: '2026-11-23T07:30', litres: '120', index_pompe_debut: '10', index_pompe_fin: '130',
      compteur_km: '', horametre: '', destinataire_confirme: true, destinataire_nom: 'M. X', observations: '', motif: 'Erreur de rang',
    };
    const args = argsCarburant('f2', v, true);
    const retour = carburantDepuisArgs(args);
    expect(retour.correction).toBe(true);
    expect(argsCarburant('f2', retour.valeurs, retour.correction)).toEqual(args);
    expect(carburantDepuisArgs({}).valeurs.litres).toBe('');
  });

  it('formulaire construit depuis les arguments : identifiants figes, types conserves, vide = null', () => {
    const args = { p_fiche_id: 'f1', p_rang: 1, p_ligne: { trip_id: 't1', km_depart: 1000, ticket_cbg: 'T1', observations: null }, p_motif_correction: null };
    const champs = champsDepuisArgs(args);
    expect(champs.find((c) => c.cle === 'p_fiche_id')?.type).toBe('fige');
    expect(champs.find((c) => c.cle === 'p_ligne.trip_id')?.type).toBe('fige');
    expect(champs.find((c) => c.cle === 'p_ligne.km_depart')?.type).toBe('nombre');
    const v = valeursInitiales(champs);
    expect(argsCorriges(args, champs, v).args).toEqual(args);
    expect(correctionModifiee(args, argsCorriges(args, champs, v).args)).toBe(false);
    const r = argsCorriges(args, champs, { ...v, 'p_ligne.km_depart': '1042,5', 'p_ligne.ticket_cbg': '', p_fiche_id: 'autre' });
    expect(r.args).toEqual({ ...args, p_ligne: { ...args.p_ligne, km_depart: 1042.5, ticket_cbg: null } });
    expect(Object.keys(r.args)).toEqual(Object.keys(args));
    expect(argsCorriges(args, champs, { ...v, p_rang: 'deux' }).erreurs.p_rang).toBe('Nombre attendu');
  });
});

describe('Copies de lecture bornees (D-210)', () => {
  const fabriquerCopies = () => new CopiesLecture(async () => magasinCopiesMemoire(), () => 42);

  it('fiches et postes copiables ; fiches exigent un contexte', async () => {
    const c = fabriquerCopies();
    expect(await c.enregistrer('a', 'postes', [{ id: 1 }], { perimetre: 'global' })).toBe(true);
    expect(await c.enregistrer('a', 'fiches', [{ id: 1 }], { perimetre: 'global' })).toBe(false);
    expect(await c.enregistrer('a', 'fiches', [{ id: 1 }], { perimetre: 's1', contexte: '2026-11-23|s1', libelleContexte: 'fiches du 23/11/2026, Sangaredi' })).toBe(true);
    expect(await c.lire('a', 'fiches', { perimetre: 's1', contexte: '2026-11-23|s1' }))
      .toMatchObject({ copieLe: 42, libelleContexte: 'fiches du 23/11/2026, Sangaredi', lignes: [{ id: 1 }] });
  });

  it('jamais relue pour un autre site du compte, un autre contexte ou un autre compte', async () => {
    const c = fabriquerCopies();
    await c.enregistrer('a', 'fiches', [{ id: 1 }], { perimetre: 's1', contexte: '2026-11-23|s1' });
    expect(await c.lire('a', 'fiches', { perimetre: 's2', contexte: '2026-11-23|s1' })).toBeNull();
    expect(await c.lire('a', 'fiches', { perimetre: 's1', contexte: '2026-11-22|s1' })).toBeNull();
    expect(await c.lire('b', 'fiches', { perimetre: 's1', contexte: '2026-11-23|s1' })).toBeNull();
    await c.enregistrer('a', 'postes', [{ id: 1 }], { perimetre: 's1' });
    expect(await c.lire('a', 'postes', { perimetre: 'global' })).toBeNull();
  });

  it('purge a la deconnexion', async () => {
    const c = fabriquerCopies();
    await c.enregistrer('a', 'postes', [{ id: 1 }], { perimetre: 'global' });
    await c.effacerTout();
    expect(await c.lire('a', 'postes', { perimetre: 'global' })).toBeNull();
  });
});

describe('Version minimale d\'application (D-210)', () => {
  it('comparaison numerique, miroir de version_application_rang', () => {
    expect(rangVersion('0.1.0-debug')).toEqual([0, 1, 0, 0]);
    expect(rangVersion('v1')).toBeNull();
    expect(comparerVersions('1.10', '1.9')).toBe(1);
    expect(comparerVersions('1.2', '1.2.0')).toBe(0);
    expect(comparerVersions(null, '0.0.1')).toBe(-1);
    expect(rangVersion(VERSION_PWA)).not.toBeNull();
  });

  it('refus lu dans l\'erreur de la porte ou dans la reponse du controle', () => {
    expect(refusDepuisErreur('Compte actif requis')).toBeNull();
    expect(refusDepuisErreur('version_application_refusee : Version 1.1 inferieure a la version minimale 1.2.0', 'version_minimale=1.2.0'))
      .toEqual({ motif: 'Version 1.1 inferieure a la version minimale 1.2.0', versionMinimale: '1.2.0', version: VERSION_PWA });
    expect(refusDepuisControle({ accepte: true })).toBeNull();
    expect(refusDepuisControle(null)).toBeNull();
    expect(refusDepuisControle({ accepte: false, motif: 'Mettre a jour', version_minimale: '3.0' })).toMatchObject({ versionMinimale: '3.0' });
  });

  it('publication du refus aux ecrans abonnes, levee par null', () => {
    const vu: unknown[] = [];
    const fin = onRefusVersion((r) => vu.push(r));
    signalerRefusVersion({ motif: 'm', versionMinimale: '9', version: VERSION_PWA });
    signalerRefusVersion(null);
    fin();
    expect(vu).toEqual([null, { motif: 'm', versionMinimale: '9', version: VERSION_PWA }, null]);
  });
});

describe('Revue independante de D-210', () => {
  it('M-3 : une operation mal formee (operation_invalide) ne se corrige pas ; le code d\'accuse est garde', async () => {
    const envoyerLot = vi.fn(async (ops: OperationEnvoyee[]) =>
      ops.map((o): AccuseSync => ({ client_id: o.client_id, accuse: 'refuse', code: 'operation_invalide', motif: 'client_id et fonction requis' })));
    const { file } = fabriquer({ envoyerLot });
    await file.definirCompte(A);
    const t = await file.fileRpc('declarer_pause', {});
    file.definirEnLigne(true);
    await file.syncQueue();
    const stockee = file.trouver(t.id)!;
    expect(stockee).toMatchObject({ status: 'refuse', codeRefus: 'operation_invalide' });
    expect(peutCorriger(stockee)).toBe(false);
    expect(await file.corriger(t.id, {})).toMatchObject({ ok: false, motif: expect.stringContaining('mal formée') });
    expect(peutCorriger({ status: 'refuse', codeRefus: 'P0001' })).toBe(true);
    expect(peutCorriger({ status: 'a_arbitrer' })).toBe(true);
  });

  it('M-2 : copies de fiches bornees aux plus recentes par compte et par liste', async () => {
    let t = 0;
    const c = new CopiesLecture(async () => magasinCopiesMemoire(), () => ++t);
    for (let i = 0; i < MAX_CONTEXTES_COPIES + 5; i++) {
      await c.enregistrer('a', 'fiches', [{ i }], { perimetre: 's1', contexte: `jour-${i}` });
    }
    await c.enregistrer('b', 'fiches', [{ i: 0 }], { perimetre: 's1', contexte: 'jour-0' });
    expect(await c.lire('a', 'fiches', { perimetre: 's1', contexte: 'jour-0' })).toBeNull();
    expect(await c.lire('a', 'fiches', { perimetre: 's1', contexte: 'jour-4' })).toBeNull();
    expect(await c.lire('a', 'fiches', { perimetre: 's1', contexte: 'jour-5' })).not.toBeNull();
    expect(await c.lire('a', 'fiches', { perimetre: 's1', contexte: `jour-${MAX_CONTEXTES_COPIES + 4}` })).not.toBeNull();
    expect(await c.lire('b', 'fiches', { perimetre: 's1', contexte: 'jour-0' })).not.toBeNull();
  });

  it('M-1 : dernier perimetre du profil memorise par compte, efface a la deconnexion', async () => {
    const c = new CopiesLecture(async () => magasinCopiesMemoire(), () => 1);
    await c.memoriserPerimetre('a', 's1');
    expect(await c.perimetreMemorise('a')).toBe('s1');
    expect(await c.perimetreMemorise('b')).toBeNull();
    await c.effacerTout();
    expect(await c.perimetreMemorise('a')).toBeNull();
  });
});
