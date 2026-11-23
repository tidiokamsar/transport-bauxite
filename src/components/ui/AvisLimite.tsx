import { LIMITE_SERVEUR, messageLimite } from './listeServeur';

// Avertissement d'une lecture bornee (.limit) qui a renvoye exactement sa
// limite (T2-17, R-04) : la liste affichee peut etre incomplete. Jamais de
// troncature silencieuse.

export const AvisLimite = ({ nombre, limite = LIMITE_SERVEUR, quoi }: { nombre: number | null | undefined; limite?: number; quoi?: string }) => {
  const message = messageLimite(nombre, limite, quoi);
  return message ? <p role="status" className="rounded-lg bg-attention-doux p-3 text-sm font-medium text-attention-texte">{message}</p> : null;
};
