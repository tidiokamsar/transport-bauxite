// Confirmation commune (lot T4, doc 20 section 2.5) : remplace window.confirm
// et window.alert. Reservee aux confirmations simples sans saisie ; toute
// decision metier avec motif, controle ou consequence financiere est une page
// d'action (PageAction). L'affichage est fait par un seul hote
// (HoteConfirmation, monte par l'application).

export interface OptionsConfirmation {
  titre?: string;
  message: string;
  confirmer?: string;
  annuler?: string;
  /** Action irreversible ou destructive : bouton rouge. */
  danger?: boolean;
  /** Simple information (remplace window.alert) : un seul bouton. */
  information?: boolean;
}

export interface DemandeConfirmation extends OptionsConfirmation { repondre: (ok: boolean) => void }

let afficher: ((d: DemandeConfirmation) => void) | null = null;

/** Branche l'hote d'affichage (null au demontage). */
export const brancherHoteConfirmation = (f: ((d: DemandeConfirmation) => void) | null) => { afficher = f; };

/**
 * Demande une confirmation ; resolue a true si l'utilisateur confirme.
 * Sans hote monte (tests unitaires), la reponse est false : rien n'est
 * execute sans accord explicite.
 */
export const demanderConfirmation = (options: OptionsConfirmation): Promise<boolean> =>
  new Promise((resolve) => {
    if (!afficher) { resolve(false); return; }
    afficher({ ...options, repondre: resolve });
  });

/** Message d'information (remplace window.alert). */
export const informer = (message: string, titre = 'Information'): Promise<boolean> =>
  demanderConfirmation({ titre, message, information: true });
