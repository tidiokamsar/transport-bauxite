// Une réponse perdue doit pouvoir être redemandée après rechargement de
// l'onglet sans conserver les références bancaires ni les notes en clair.
export async function soumissionEncaissement(auteur: string, contenu: string,
  stockage: Pick<Storage, 'getItem' | 'setItem' | 'removeItem'> = sessionStorage) {
  const octets = new TextEncoder().encode(JSON.stringify([auteur, contenu]));
  const empreinte = new Uint8Array(await crypto.subtle.digest('SHA-256', octets));
  const nom = 'encaissement:' + Array.from(empreinte, x => x.toString(16).padStart(2, '0')).join('');
  const cle = stockage.getItem(nom) ?? crypto.randomUUID();
  stockage.setItem(nom, cle);
  return {
    cle,
    confirmer() {
      if (stockage.getItem(nom) === cle) stockage.removeItem(nom);
    },
  };
}
