/**
 * Coeur de la file de saisie hors ligne (D-100, D-154, T6-04, TD-13), sans
 * acces direct au reseau ni au navigateur : les dependances sont injectees
 * (stockage, envoi du lot, liste blanche, verrou entre onglets), ce qui
 * permet de le tester sous vitest. Le raccordement au navigateur et a
 * Supabase est fait dans `offline.ts`.
 *
 * Regles non negociees :
 * - une operation filee n'est JAMAIS presentee comme validee ;
 * - chaque operation garde son identifiant client jusqu'a l'accuse serveur ;
 *   un renvoi reutilise le meme identifiant (« deja_recu » cote serveur) ;
 * - une operation n'est retiree qu'apres un accuse « accepte » ; un refus ou
 *   un conflit a arbitrer reste affiche jusqu'au retrait par la personne ;
 * - TD-13 : chaque operation est rattachee au compte qui l'a saisie. Seul ce
 *   compte la voit et l'envoie ; a la deconnexion, la file est conservee sur
 *   le poste et repart a la prochaine connexion du meme compte.
 */

import { interpreterAccuse, type AccuseSync } from './accusesSync';
import type { MagasinFile } from './stockageHorsLigne';

/**
 * en_attente : enregistree sur ce poste, pas encore envoyee.
 * envoye : lot parti, accuse pas encore recu (renvoye tel quel si la reponse se perd).
 * refuse, a_arbitrer : accuse serveur, motif conserve.
 */
export type StatutFile = 'en_attente' | 'envoye' | 'refuse' | 'a_arbitrer';

export interface OfflineTransaction {
  id: string;
  clientId: string;
  timestamp: number;
  fonction: string;
  args: Record<string, unknown>;
  status: StatutFile;
  retryCount: number;
  error?: string;
  envoyeLe?: number;
  accuseLe?: number;
  /** Compte (auth.uid) qui a saisi l'operation (TD-13). Absent : reprise d'une file anterieure, rattachee au premier compte connecte. */
  compte?: string;
}

/**
 * Copie locale de la liste blanche serveur `sync_operations_autorisees`
 * (migrations 20261202100000 et 20261203110000), utilisee avant le premier
 * chargement de la liste serveur. Un test vitest verifie qu'elle egale la
 * liste des migrations.
 */
export const LISTE_BLANCHE_INITIALE: readonly string[] = [
  'saisir_ligne_rotation',
  'saisir_pointage_fiche',
  'saisir_ligne_carburant',
  'saisir_ligne_fiche',
  'enregistrer_brouillon_fiche',
  'saisir_releve_terrain_kogon',
  'declarer_evenement_terrain',
  'declarer_pause',
  'declarer_arrivee',
];

export const TAILLE_LOT = 50;

export interface OperationEnvoyee {
  client_id: string;
  fonction: string;
  args: Record<string, unknown>;
  capture_le: string;
}

export interface DependancesFile {
  magasin: Promise<MagasinFile>;
  /** Appelle la porte `synchroniser_saisies_mobile` ; leve une erreur si le lot n'a pas d'accuse. */
  envoyerLot: (operations: OperationEnvoyee[]) => Promise<AccuseSync[]>;
  /** Liste blanche serveur, ou null si illisible (hors ligne). */
  chargerListe: () => Promise<string[] | null>;
  maintenant?: () => number;
  nouvelId?: () => string;
  /** Execute `fn` si le verrou entre onglets est obtenu ; renvoie false sinon. */
  verrou?: (fn: () => Promise<void>) => Promise<boolean>;
  /** Previent les autres onglets qu'il faut relire le stockage. */
  diffuser?: () => void;
}

export interface EtatConnexion { enLigne: boolean; fileActive: boolean }

export interface DiagnosticFile {
  compte: string | null;
  stockage: MagasinFile['nature'] | 'chargement';
  /** Dernier lot accuse par le serveur pour ce compte (horodatage local). */
  derniereSynchro: number | null;
  /** Dernier contact reussi avec le serveur dans cette page (donnees affichees au plus tard de cette heure). */
  dernierContact: number | null;
  /** Saisies non envoyees d'autres comptes, conservees sur ce poste (aucun detail visible). */
  autresComptes: number;
}

export class FileHorsLigne {
  private toutes: OfflineTransaction[] = [];
  private compte: string | null = null;
  private enLigne: boolean;
  private enEnvoi = false;
  private envoiEnCours: Promise<void> | null = null;
  private confirmeesSession = 0;
  private listeBlanche = new Set<string>(LISTE_BLANCHE_INITIALE);
  private stockage: DiagnosticFile['stockage'] = 'chargement';
  private derniereSynchro: Record<string, number> = {};
  private dernierContact: number | null = null;
  private listeners = new Set<(etat: EtatConnexion) => void>();
  private syncListeners = new Set<(queue: OfflineTransaction[]) => void>();
  private readonly maintenant: () => number;
  private readonly nouvelId: () => string;
  public readonly pret: Promise<void>;

  constructor(private readonly deps: DependancesFile, enLigne: boolean) {
    this.enLigne = enLigne;
    this.maintenant = deps.maintenant ?? (() => Date.now());
    this.nouvelId = deps.nouvelId ?? (() => crypto.randomUUID());
    if (enLigne) this.dernierContact = this.maintenant();
    this.pret = this.charger();
  }

  private async charger(): Promise<void> {
    const m = await this.deps.magasin;
    this.stockage = m.nature;
    this.toutes = (await m.lireTout()).filter((t) => !!t && typeof t.id === 'string' && typeof t.fonction === 'string');
    const liste = await m.lireMeta<unknown>('liste_blanche');
    if (Array.isArray(liste) && liste.length > 0 && liste.every((f) => typeof f === 'string')) this.listeBlanche = new Set(liste as string[]);
    const synchros = await m.lireMeta<Record<string, number>>('derniere_synchro');
    if (synchros && typeof synchros === 'object') this.derniereSynchro = { ...synchros };
    await this.rattacherSansCompte();
    this.publier();
  }

  /** Relit le stockage (modification par un autre onglet). */
  public async recharger(): Promise<void> {
    await this.pret;
    const m = await this.deps.magasin;
    this.toutes = await m.lireTout();
    this.publier();
  }

  private async rattacherSansCompte(): Promise<void> {
    if (!this.compte) return;
    const orphelines = this.toutes.filter((t) => !t.compte);
    if (orphelines.length === 0) return;
    orphelines.forEach((t) => { t.compte = this.compte ?? undefined; });
    await (await this.deps.magasin).ecrire(orphelines);
  }

  /** Compte connecte (null a la deconnexion : la file est conservee mais masquee). */
  public async definirCompte(compte: string | null): Promise<void> {
    await this.pret;
    if (compte === this.compte) return;
    this.compte = compte;
    await this.rattacherSansCompte();
    this.publier();
    if (compte && this.enLigne) void this.syncQueue();
  }

  public definirEnLigne(enLigne: boolean): void {
    this.enLigne = enLigne;
    if (enLigne) this.dernierContact = this.maintenant();
    this.notifier();
    if (enLigne) void this.syncQueue();
  }

  /** Une reponse du serveur vient d'etre recue. */
  public marquerContact(): void {
    this.dernierContact = this.maintenant();
  }

  private miennes(): OfflineTransaction[] {
    return this.compte ? this.toutes.filter((t) => t.compte === this.compte) : [];
  }

  private aEnvoyer(): OfflineTransaction[] {
    return this.miennes().filter((t) => t.status === 'en_attente' || t.status === 'envoye');
  }

  private publier() {
    const q = this.getQueue();
    this.syncListeners.forEach((cb) => cb(q));
    this.notifier();
  }

  private notifier() {
    const etat = { enLigne: this.enLigne, fileActive: this.miennes().length > 0 };
    this.listeners.forEach((cb) => cb(etat));
  }

  private async persister(ecrites: OfflineTransaction[], retirees: string[] = []): Promise<void> {
    const m = await this.deps.magasin;
    try {
      await m.ecrire(ecrites);
      await m.retirer(retirees);
    } finally {
      this.publier();
      this.deps.diffuser?.();
    }
  }

  public estHorsLigne(): boolean {
    return !this.enLigne;
  }

  public estAutorisee(fonction: string): boolean {
    return this.listeBlanche.has(fonction);
  }

  /** Recharge la liste blanche depuis le serveur (source unique, D-154). */
  public async chargerListeBlanche(): Promise<void> {
    const liste = await this.deps.chargerListe().catch(() => null);
    if (!liste || liste.length === 0) return;
    this.listeBlanche = new Set(liste);
    this.marquerContact();
    await (await this.deps.magasin).ecrireMeta('liste_blanche', [...this.listeBlanche]).catch(() => undefined);
  }

  /**
   * Met en file un appel RPC. Refuse toute fonction hors liste blanche et
   * toute saisie sans compte connecte. L'operation est ecrite dans le
   * stockage AVANT d'etre annoncee : une fermeture du navigateur juste apres
   * ne la perd pas.
   */
  public async fileRpc(fonction: string, args: Record<string, unknown>): Promise<OfflineTransaction> {
    await this.pret;
    if (!this.listeBlanche.has(fonction)) throw new Error(`Saisie hors ligne non autorisee : ${fonction}`);
    if (!this.compte) throw new Error('Saisie hors ligne impossible sans compte connecte sur ce poste.');
    const clientId = this.nouvelId();
    const t: OfflineTransaction = {
      id: clientId, clientId, timestamp: this.maintenant(), fonction, args, status: 'en_attente', retryCount: 0, compte: this.compte,
    };
    await (await this.deps.magasin).ecrire([t]);
    this.toutes.push(t);
    this.publier();
    this.deps.diffuser?.();
    return { ...t };
  }

  /**
   * Envoie la file du compte par lots ; une operation n'est retiree qu'apres
   * accuse « accepte ». Un appel pendant un envoi renvoie l'envoi en cours.
   */
  public syncQueue(): Promise<void> {
    if (this.envoiEnCours) return this.envoiEnCours;
    this.envoiEnCours = this.envoyer().finally(() => { this.envoiEnCours = null; });
    return this.envoiEnCours;
  }

  private async envoyer(): Promise<void> {
    await this.pret;
    if (!this.enLigne || !this.compte) return;
    this.enEnvoi = true;
    this.notifier();
    try {
      const executer = async () => {
        // Un autre onglet a pu ajouter ou accuser des operations.
        this.toutes = await (await this.deps.magasin).lireTout();
        if (this.aEnvoyer().length === 0) return;
        void this.chargerListeBlanche();
        await this.envoyerLots();
      };
      if (this.deps.verrou) await this.deps.verrou(executer);
      else await executer();
    } finally {
      this.enEnvoi = false;
      this.publier();
    }
  }

  private async envoyerLots(): Promise<void> {
    const compte = this.compte;
    let lot = this.aEnvoyer().slice(0, TAILLE_LOT);
    const dejaEnvoyes = new Set<string>();
    while (lot.length > 0 && compte && compte === this.compte) {
      const depart = this.maintenant();
      lot.forEach((t) => { t.status = 'envoye'; t.envoyeLe = depart; dejaEnvoyes.add(t.id); });
      await this.persister(lot);
      let accuses: AccuseSync[];
      try {
        accuses = await this.deps.envoyerLot(lot.map((t) => ({
          client_id: t.clientId, fonction: t.fonction, args: t.args, capture_le: new Date(t.timestamp).toISOString(),
        })));
      } catch (e) {
        // Reponse perdue ou lot refuse en bloc : les operations restent
        // « envoye » et repartiront avec le meme identifiant client.
        const message = e instanceof Error ? e.message : 'Erreur inconnue';
        lot.forEach((t) => { t.retryCount++; t.error = `Accuse non recu : ${message}`; });
        await this.persister(lot);
        return;
      }
      this.marquerContact();
      const parClient = new Map(accuses.filter((a) => a.client_id).map((a) => [a.client_id as string, a]));
      const retirees: string[] = [];
      const gardees: OfflineTransaction[] = [];
      for (const t of lot) {
        const decision = interpreterAccuse(parClient.get(t.clientId));
        t.accuseLe = this.maintenant();
        if (decision.action === 'retirer') {
          retirees.push(t.id);
          this.confirmeesSession++;
        } else if (decision.action === 'garder') {
          t.status = decision.status;
          t.error = decision.motif;
          gardees.push(t);
        } else {
          t.status = 'en_attente';
          t.retryCount++;
          t.error = decision.motif;
          gardees.push(t);
        }
      }
      this.toutes = this.toutes.filter((t) => !retirees.includes(t.id));
      this.derniereSynchro[compte] = this.maintenant();
      await (await this.deps.magasin).ecrireMeta('derniere_synchro', { ...this.derniereSynchro }).catch(() => undefined);
      await this.persister(gardees, retirees);
      // Seules les operations jamais parties dans cette passe repartent ; les autres attendent le prochain declencheur.
      lot = this.aEnvoyer().filter((t) => !dejaEnvoyes.has(t.id)).slice(0, TAILLE_LOT);
    }
  }

  public getQueueStatus() {
    const miennes = this.miennes();
    const n = (s: StatutFile) => miennes.filter((t) => t.status === s).length;
    return {
      total: miennes.length,
      enAttente: n('en_attente'),
      envoye: n('envoye'),
      refuse: n('refuse'),
      aArbitrer: n('a_arbitrer'),
      confirmeesSession: this.confirmeesSession,
      isOnline: this.enLigne,
      isSyncing: this.enEnvoi,
      fileActive: miennes.length > 0,
    };
  }

  public getQueue(): OfflineTransaction[] {
    return this.miennes().map((t) => ({ ...t }));
  }

  public diagnostic(): DiagnosticFile {
    return {
      compte: this.compte,
      stockage: this.stockage,
      derniereSynchro: this.compte ? this.derniereSynchro[this.compte] ?? null : null,
      dernierContact: this.dernierContact,
      autresComptes: this.toutes.filter((t) => t.compte && t.compte !== this.compte
        && (t.status === 'en_attente' || t.status === 'envoye')).length,
    };
  }

  /** Retire une operation refusee ou a arbitrer du compte, sur action explicite de la personne. */
  public async retirer(id: string): Promise<void> {
    const t = this.miennes().find((x) => x.id === id);
    if (!t || (t.status !== 'refuse' && t.status !== 'a_arbitrer')) return;
    this.toutes = this.toutes.filter((x) => x.id !== id);
    await this.persister([], [id]);
  }

  public onConnectionChange(callback: (etat: EtatConnexion) => void) {
    this.listeners.add(callback);
    callback({ enLigne: this.enLigne, fileActive: this.miennes().length > 0 });
    return () => { this.listeners.delete(callback); };
  }

  public onSyncUpdate(callback: (queue: OfflineTransaction[]) => void) {
    this.syncListeners.add(callback);
    callback(this.getQueue());
    return () => { this.syncListeners.delete(callback); };
  }
}
