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
 *   un conflit a arbitrer reste affiche jusqu'a son abandon par la personne ;
 * - abandon (T6-07) : jamais de suppression ; l'operation passe a l'etat
 *   « abandonne », n'est plus envoyee et reste tracee sur le poste ;
 * - correction (D-210) : une operation refusee ou a arbitrer se corrige par
 *   une NOUVELLE operation (nouvel identifiant client) qui porte le lien
 *   `corrigeDe` vers l'originale, transmis au serveur (`corrige_client_id`) ;
 *   l'originale garde ses valeurs et son motif, passe a l'etat « remplacee »
 *   et reste tracee sur le poste ;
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
 * abandonne : abandon explicite de la personne (T6-07) ; jamais envoyee, conservee pour la trace.
 * remplacee : corrigee par une nouvelle saisie (D-210) ; jamais renvoyee, conservee pour la trace.
 */
export type StatutFile = 'en_attente' | 'envoye' | 'refuse' | 'a_arbitrer' | 'abandonne' | 'remplacee';

/** Etats dont l'abandon est permis : rien n'est parti, ou le serveur a deja repondu. */
export const ABANDON_PERMIS: readonly StatutFile[] = ['en_attente', 'refuse', 'a_arbitrer'];

export type ResultatAbandon = { ok: true } | { ok: false; motif: string };

/** Etats dont la correction est permise : le serveur a repondu par un refus (D-210). */
export const CORRECTION_PERMISE: readonly StatutFile[] = ['refuse', 'a_arbitrer'];

/** Codes d'accuse pour lesquels une correction n'a pas de sens : l'operation elle-meme est mal formee. */
export const CODES_SANS_CORRECTION: readonly string[] = ['operation_invalide'];

/** Vrai si la saisie peut etre corrigee (D-210) : refus ou arbitrage du serveur, hors operation mal formee. */
export const peutCorriger = (t: Pick<OfflineTransaction, 'status' | 'codeRefus'>): boolean =>
  CORRECTION_PERMISE.includes(t.status) && !(t.codeRefus && CODES_SANS_CORRECTION.includes(t.codeRefus));

export type ResultatCorrection = { ok: true; correction: OfflineTransaction } | { ok: false; motif: string };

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
  /** Abandon explicite (T6-07) : horodatage local et etat au moment de l'abandon. */
  abandonneLe?: number;
  statutAvantAbandon?: StatutFile;
  /** Compte (auth.uid) qui a saisi l'operation (TD-13). Absent : reprise d'une file anterieure, rattachee au premier compte connecte. */
  compte?: string;
  /** Code de l'accuse de refus (D-210), ex. operation_invalide, correction_invalide, SQLSTATE. */
  codeRefus?: string;
  /** Correction (D-210) : identifiant client de l'operation corrigee. */
  corrigeDe?: string;
  /** Operation corrigee (D-210) : identifiant client de sa correction, heure et etat au moment de la correction. */
  remplaceePar?: string;
  remplaceeLe?: number;
  statutAvantRemplacement?: StatutFile;
}

/**
 * Copie locale de la liste blanche serveur `sync_operations_autorisees`
 * (migrations 20261202100000 et 20261203110000), utilisee avant le premier
 * chargement de la liste serveur. Un test vitest verifie qu'elle egale la
 * liste des migrations, hors fonctions reservees a l'appareil Android
 * (emetteur `appareil` seul, D-221), que la porte des comptes refuse.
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
  'declarer_evenement_compte',
  // D-230 (espaces par metier) : saisies terrain des espaces « Mon travail ».
  'saisir_fiche_rotation',
  'saisir_fiche_generique',
  'saisir_fiche_pesee_agent',
  'saisir_releve_compteur',
  'soumettre_fiche_fkm_voyage',
  'inspecter_pneu_detail',
  // D-231 : debut ou fin d'arret declare par un compte.
  'declarer_arret_compte',
  // D-241 (lot M8) : carburant, magasin par scan et pneus, idempotents par p_cle_client.
  'receptionner_livraison_cbg_terrain',
  'saisir_inventaire_carburant_terrain',
  'transferer_carburant_terrain',
  'mouvement_stock_terrain',
  'monter_pneu',
  'demonter_pneu',
  'permuter_pneu_terrain',
  // D-240 : demande d'intervention interne a l'atelier KOGON.
  'creer_demande_atelier',
  // D-283 (R6) : saisies d'agent hors connexion (base vie, prise de poste HSE, controle avant depart).
  'pointer_base_vie',
  'enregistrer_prise_poste_hse',
  'enregistrer_controle_depart',
];

export const TAILLE_LOT = 50;

export interface OperationEnvoyee {
  client_id: string;
  fonction: string;
  args: Record<string, unknown>;
  capture_le: string;
  /** Lien de correction (D-210), controle par le serveur. */
  corrige_client_id?: string;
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

  /** Operations du compte encore en cours (hors abandons et saisies corrigees, conserves pour la trace). */
  private actives(): OfflineTransaction[] {
    return this.miennes().filter((t) => t.status !== 'abandonne' && t.status !== 'remplacee');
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
    const etat = { enLigne: this.enLigne, fileActive: this.actives().length > 0 };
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
          ...(t.corrigeDe ? { corrige_client_id: t.corrigeDe } : {}),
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
          const code = parClient.get(t.clientId)?.code;
          if (code) t.codeRefus = code; else delete t.codeRefus;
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
    const miennes = this.actives();
    const n = (s: StatutFile) => miennes.filter((t) => t.status === s).length;
    return {
      total: miennes.length,
      enAttente: n('en_attente'),
      envoye: n('envoye'),
      refuse: n('refuse'),
      aArbitrer: n('a_arbitrer'),
      abandonnees: this.miennes().filter((t) => t.status === 'abandonne').length,
      remplacees: this.miennes().filter((t) => t.status === 'remplacee').length,
      confirmeesSession: this.confirmeesSession,
      isOnline: this.enLigne,
      isSyncing: this.enEnvoi,
      fileActive: miennes.length > 0,
    };
  }

  /** File en cours du compte (sans les abandons). */
  public getQueue(): OfflineTransaction[] {
    return this.actives().map((t) => ({ ...t }));
  }

  /** Toutes les operations du compte sur ce poste, abandons compris (page des saisies hors connexion). */
  public getJournal(): OfflineTransaction[] {
    return this.miennes().map((t) => ({ ...t, args: { ...t.args } }));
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

  /**
   * Abandon explicite d'une operation du compte (T6-07), apres confirmation
   * dans l'interface. Jamais de suppression : l'operation reste sur le poste a
   * l'etat « abandonne » et n'est plus envoyee. Refuse pour une operation
   * partie sans accuse (le serveur a pu l'enregistrer) et pendant un envoi.
   */
  public async abandonner(id: string): Promise<ResultatAbandon> {
    await this.pret;
    const t = this.miennes().find((x) => x.id === id);
    if (!t) return { ok: false, motif: 'Saisie introuvable dans la file de ce compte.' };
    if (t.status === 'abandonne') return { ok: false, motif: 'Saisie deja abandonnee.' };
    if (!ABANDON_PERMIS.includes(t.status)) {
      return { ok: false, motif: "Saisie envoyee sans accuse : le serveur a pu l'enregistrer. Attendez l'accuse avant de l'abandonner." };
    }
    if (this.enEnvoi) return { ok: false, motif: "Envoi en cours : reessayez a la fin de l'envoi." };
    t.statutAvantAbandon = t.status;
    t.status = 'abandonne';
    t.abandonneLe = this.maintenant();
    await this.persister([t]);
    return { ok: true };
  }

  /** Operation du compte (abandons et saisies corrigees compris), ou null. */
  public trouver(id: string): OfflineTransaction | null {
    const t = this.miennes().find((x) => x.id === id);
    return t ? { ...t, args: JSON.parse(JSON.stringify(t.args)) as Record<string, unknown> } : null;
  }

  /**
   * Correction d'une operation refusee ou a arbitrer (D-210, doc 22 section
   * 11) : nouvelle operation, nouvel identifiant client, meme fonction, lien
   * `corrigeDe` vers l'originale. L'originale n'est jamais reecrite ni
   * supprimee : ses valeurs et son motif restent, elle passe a l'etat
   * « remplacee ». La correction est ecrite AVANT l'originale : une coupure
   * entre les deux laisse l'originale refusee (corrigeable a nouveau, le
   * serveur refuserait une seconde correction) et jamais une originale
   * remplacee sans correction.
   */
  public async corriger(id: string, args: Record<string, unknown>): Promise<ResultatCorrection> {
    await this.pret;
    const t = this.miennes().find((x) => x.id === id);
    if (!t) return { ok: false, motif: 'Saisie introuvable dans la file de ce compte.' };
    if (!peutCorriger(t)) {
      return { ok: false, motif: t.status === 'remplacee'
        ? 'Saisie déjà corrigée : corriger la saisie qui la remplace.'
        : CORRECTION_PERMISE.includes(t.status)
          ? 'Saisie mal formée (identifiant client ou fonction absent) : elle ne se corrige pas, l\'abandonner.'
          : 'Seule une saisie refusée ou à arbitrer par le serveur se corrige.' };
    }
    if (!this.listeBlanche.has(t.fonction)) return { ok: false, motif: `Saisie hors ligne non autorisee : ${t.fonction}` };
    if (this.enEnvoi) return { ok: false, motif: "Envoi en cours : reessayez a la fin de l'envoi." };
    const clientId = this.nouvelId();
    const argumentsCorrection = JSON.parse(JSON.stringify(args)) as Record<string, unknown>;
    if (t.fonction === 'soumettre_fiche_fkm_voyage') argumentsCorrection.p_client_id = clientId;
    const correction: OfflineTransaction = {
      id: clientId, clientId, timestamp: this.maintenant(), fonction: t.fonction, args: argumentsCorrection,
      status: 'en_attente', retryCount: 0, compte: t.compte, corrigeDe: t.clientId,
    };
    const m = await this.deps.magasin;
    await m.ecrire([correction]);
    this.toutes.push(correction);
    t.statutAvantRemplacement = t.status;
    t.status = 'remplacee';
    t.remplaceePar = clientId;
    t.remplaceeLe = this.maintenant();
    await this.persister([t]);
    if (this.enLigne) void this.syncQueue();
    return { ok: true, correction: { ...correction } };
  }

  public onConnectionChange(callback: (etat: EtatConnexion) => void) {
    this.listeners.add(callback);
    callback({ enLigne: this.enLigne, fileActive: this.actives().length > 0 });
    return () => { this.listeners.delete(callback); };
  }

  public onSyncUpdate(callback: (queue: OfflineTransaction[]) => void) {
    this.syncListeners.add(callback);
    callback(this.getQueue());
    return () => { this.syncListeners.delete(callback); };
  }
}
