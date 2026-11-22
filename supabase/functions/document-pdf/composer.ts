// Composition du PDF d'un document (D-177). Fonction pure : elle ne lit que
// le contenu fige rendu par document_pdf_contenu (donnees figees a la
// generation, circuit, signatures, cachets) et ne calcule aucune valeur
// metier. Polices standard PDF (Helvetica, codage WinAnsi, qui couvre le
// francais) : tout caractere hors WinAnsi est remplace, jamais omis sans
// trace. Mise en page fidele a l'apercu imprimable (DocumentImprimable) :
// en-tete de la societe, reference et code-barres, mention ORIGINAL ou
// COPIE n° x, contenu, visas et signatures, cachets, pied de page repete
// avec les empreintes et la pagination.
import { degrees, PDFDocument, type PDFFont, type PDFPage, rgb, StandardFonts } from 'npm:pdf-lib@1.17.1';

export interface Colonne { cle: string; libelle: string }
interface Section { type: string; colonnes?: Colonne[]; champs?: Colonne[] }
interface Societe {
  raison_sociale?: string | null; rccm?: string | null; nif?: string | null; adresse?: string | null;
  ville?: string | null; pays?: string | null; telephone?: string | null; email?: string | null;
}
interface Donnees {
  vierge?: boolean;
  entete?: { libelle: string; valeur: unknown }[] | null;
  tableaux?: { cle: string; titre: string; colonnes: Colonne[]; lignes: Record<string, unknown>[] }[] | null;
  totaux?: Record<string, unknown> | null;
  description?: string | null; observations?: string | null; notes?: string[] | null; mois?: string | null;
  emetteur?: { nom: string | null; role: string | null } | null;
  societe?: Societe | null;
  fiche?: {
    numero: string; type: string; date_fiche: string; etat: string; agent: string | null; site: string | null;
    shift: string | null; camion: string | null; chauffeur: string | null; lignes?: Record<string, unknown>[] | null;
  } | null;
  voyage?: {
    reference: string; date: string; etat: string; camion: string | null; chauffeur: string | null;
    depart: string | null; arrivee: string | null; net: number | null; ticket: string | null; ticket_net: number | null;
  } | null;
}
interface Etape {
  ordre: number; groupe: number; libelle: string; role: string; type: string; cachet: string;
  cachet_organisation: string | null; cachet_service: string | null; obligatoire: boolean;
}
interface Signature {
  ordre: number; action: string; type_preuve: string; signataire: string | null; role: string | null;
  motif: string | null; par_delegation: boolean; pour_le_compte_de: string | null; le: string;
}
interface CachetAppose { ordre: number | null; libelle: string; organisation: string | null; service: string | null; type_cachet: string; le: string }

export interface ContenuPdf {
  id: string; reference: string | null; version: number; statut: string; famille: string; orientation: string;
  genere_le: string; site: string | null; periode: { debut: string; fin: string } | null;
  hash_contenu: string | null; hash_final: string | null;
  modele: { code: string; version: number; nom: string | null; objectif: string | null; type_fiche: string | null; sections: Section[] | null };
  donnees: Donnees;
  circuit: Etape[]; signatures: Signature[]; cachets: CachetAppose[];
}
export type Mention = { type: 'original' } | { type: 'copie'; numero: number };

// ---------------------------------------------------------------------
// Libelles (alignes sur src/components/Documents/documents.ts)
// ---------------------------------------------------------------------
const FAMILLES: Record<string, string> = { collecte: 'Collecte terrain', controle: 'Contrôle et validation', officiel: 'Document officiel' };
const ROLES: Record<string, string> = {
  admin: 'Administrateur', director: 'Directeur général', operations_manager: "Chef d'exploitation",
  fleet_manager: 'Responsable du parc', maintenance_chief: 'Chef de maintenance', logistician: 'Logisticien',
  accountant: 'Comptable', contract_manager: 'Chargé de contrats et facturation', driver: 'Chauffeur',
};
const PREUVES: Record<string, string> = {
  visa_interne: 'Visa interne (compte)', signature_manuscrite_papier: 'Signature manuscrite sur papier',
  image_signature: 'Image de signature (non qualifiée)', signature_electronique_interne: 'Signature électronique interne',
  signature_electronique_qualifiee: 'Signature électronique qualifiée', cachet_physique: 'Cachet physique apposé',
  cachet_electronique: 'Cachet électronique interne',
};
const STATUTS: Record<string, string> = {
  genere: 'généré', en_signature: 'en signature', signe: 'signé', attente_retour: 'signé, retour du papier attendu',
  retourne: 'retour reçu', controle: 'retour contrôlé', archive: 'archivé', a_corriger: 'à corriger',
  remplace: 'remplacé', annule: 'annulé',
};
const LIBELLES: Record<string, string> = {
  rang: 'N°', trip_reference: 'Voyage', depart_le: 'Départ', arrivee_le: 'Arrivée', km_depart: 'Km départ',
  km_arrivee: 'Km arrivée', ticket_cbg: 'Ticket CBG', engin: 'Engin', index_debut: 'Index début', index_fin: 'Index fin',
  heures_marche: 'Heures marche', arrets: 'Arrêts', observations: 'Observations', litres: 'Litres',
  index_pompe: 'Index pompe', compteur: 'Compteur', destinataire: 'Destinataire',
};
const COLONNES_CONNUES = ['rang', 'trip_reference', 'depart_le', 'arrivee_le', 'km_depart', 'km_arrivee', 'ticket_cbg', 'engin', 'litres', 'index_debut', 'index_fin', 'heures_marche', 'arrets', 'index_pompe', 'compteur', 'destinataire', 'observations'];
const COLONNES_TYPE: Record<string, string[]> = {
  rotations: ['rang', 'trip_reference', 'depart_le', 'arrivee_le', 'km_depart', 'km_arrivee', 'ticket_cbg', 'observations'],
  pointage_engins: ['engin', 'index_debut', 'index_fin', 'heures_marche', 'arrets', 'observations'],
  carburant: ['engin', 'litres', 'index_pompe', 'compteur', 'destinataire'],
};
const COLONNES_DEFAUT = ['designation', 'quantite', 'observation'];
const COLONNES_TECHNIQUES =['id', 'fiche_id', 'cree_le', 'modifie_le', 'saisi_par', 'saisi_le', 'origine', 'modifie_par'];
const libelleRole = (r: string | null | undefined) => (r ? ROLES[r] ?? r : '—');

// ---------------------------------------------------------------------
// Texte : codage WinAnsi, nombres et dates
// ---------------------------------------------------------------------
// Caracteres 0x80-0x9F de WinAnsi (le reste est Latin-1 imprimable).
const WINANSI_SPECIAUX = new Set('€‚ƒ„…†‡ˆ‰Š‹ŒŽ‘’“”•–—˜™š›œžŸ');
export const winAnsi = (s: string): string => {
  let r = '';
  for (const ch of s.normalize('NFC')) {
    const c = ch.codePointAt(0) ?? 0;
    if (ch === '\n' || ch === '\r' || ch === '\t' || c === 0x202f || c === 0x2009 || c === 0x00a0) r += ' ';
    else if ((c >= 0x20 && c <= 0x7e) || (c >= 0xa1 && c <= 0xff) || WINANSI_SPECIAUX.has(ch)) r += ch;
    else if (c === 0x2212 || c === 0x2010 || c === 0x2011) r += '-';
    else if (c === 0x2264) r += '<=';
    else if (c === 0x2265) r += '>=';
    else r += '?';
  }
  return r;
};

const groupe = (entier: string) => entier.replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
export const formaterNombre = (n: number): string => {
  if (!Number.isFinite(n)) return String(n);
  const arrondi = Math.round(n * 1000) / 1000;
  const [e, d] = Math.abs(arrondi).toString().split('.');
  const entier = e.includes('e') ? e : groupe(e);
  return `${arrondi < 0 ? '-' : ''}${entier}${d ? `,${d}` : ''}`;
};

const deux = (n: number) => String(n).padStart(2, '0');
// Les heures sont rendues en UTC, heure legale de la Guinee.
export const formaterDate = (v: string | null | undefined): string => {
  if (!v) return '—';
  const jour = /^(\d{4})-(\d{2})-(\d{2})$/.exec(v);
  if (jour) return `${jour[3]}/${jour[2]}/${jour[1]}`;
  const t = new Date(v);
  if (Number.isNaN(t.getTime())) return v;
  return `${deux(t.getUTCDate())}/${deux(t.getUTCMonth() + 1)}/${t.getUTCFullYear()} ${deux(t.getUTCHours())}:${deux(t.getUTCMinutes())} UTC`;
};

const valeur = (v: unknown): string => {
  if (v === null || v === undefined || v === '') return '';
  if (typeof v === 'number') return formaterNombre(v);
  if (typeof v === 'boolean') return v ? 'oui' : 'non';
  if (typeof v === 'string') {
    if (/^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?)?$/.test(v)) return formaterDate(v);
    return v;
  }
  return JSON.stringify(v);
};

// ---------------------------------------------------------------------
// Code-barres Code 39 (A-Z, 0-9, - . espace), n = etroit, w = large ;
// 9 elements par caractere (barre, espace, ...), 2 barres et 1 espace larges.
// ---------------------------------------------------------------------
export const CODE39: Record<string, string> = {
  '0': 'nnnwwnwnn', '1': 'wnnwnnnnw', '2': 'nnwwnnnnw', '3': 'wnwwnnnnn', '4': 'nnnwwnnnw',
  '5': 'wnnwwnnnn', '6': 'nnwwwnnnn', '7': 'nnnwnnwnw', '8': 'wnnwnnwnn', '9': 'nnwwnnwnn',
  A: 'wnnnnwnnw', B: 'nnwnnwnnw', C: 'wnwnnwnnn', D: 'nnnnwwnnw', E: 'wnnnwwnnn', F: 'nnwnwwnnn',
  G: 'nnnnnwwnw', H: 'wnnnnwwnn', I: 'nnwnnwwnn', J: 'nnnnwwwnn', K: 'wnnnnnnww', L: 'nnwnnnnww',
  M: 'wnwnnnnwn', N: 'nnnnwnnww', O: 'wnnnwnnwn', P: 'nnwnwnnwn', Q: 'nnnnnnwww', R: 'wnnnnnwwn',
  S: 'nnwnnnwwn', T: 'nnnnwnwwn', U: 'wwnnnnnnw', V: 'nwwnnnnnw', W: 'wwwnnnnnn', X: 'nwnnwnnnw',
  Y: 'wwnnwnnnn', Z: 'nwwnwnnnn', '-': 'nwnnnnwnw', '.': 'wwnnnnwnn', ' ': 'nwwnnnwnn', '*': 'nwnnwnwnn',
};
export const code39Encodable = (s: string) => s.length > 0 && [...s].every((c) => c !== '*' && c in CODE39);

// ---------------------------------------------------------------------
// Mise en page
// ---------------------------------------------------------------------
const NOIR = rgb(0, 0, 0);
const GRIS = rgb(0.35, 0.35, 0.35);
const FOND = rgb(0.93, 0.93, 0.93);
const BLEU = rgb(0.12, 0.23, 0.54);
const MARGE = 40;
const BAS = 62; // reserve au pied de page

class Mise {
  page!: PDFPage;
  y = 0;
  constructor(
    readonly doc: PDFDocument, readonly n: PDFFont, readonly g: PDFFont, readonly i: PDFFont,
    readonly taille: [number, number],
  ) {}
  get largeur() { return this.taille[0] - 2 * MARGE; }
  nouvellePage() { this.page = this.doc.addPage(this.taille); this.y = this.taille[1] - MARGE; }
  besoin(h: number) { if (this.y - h < BAS) this.nouvellePage(); }

  couper(texte: string, police: PDFFont, corps: number, max: number): string[] {
    const lignes: string[] = [];
    for (const brut of texte.split(/\r?\n/)) {
      const paragraphe = winAnsi(brut);
      let courante = '';
      for (const mot of paragraphe.split(' ')) {
        const essai = courante ? `${courante} ${mot}` : mot;
        if (police.widthOfTextAtSize(essai, corps) <= max) { courante = essai; continue; }
        if (courante) lignes.push(courante);
        // Mot plus long que la largeur : coupe au caractere.
        let reste = mot;
        while (police.widthOfTextAtSize(reste, corps) > max && reste.length > 1) {
          let k = reste.length - 1;
          while (k > 1 && police.widthOfTextAtSize(reste.slice(0, k), corps) > max) k--;
          lignes.push(reste.slice(0, k));
          reste = reste.slice(k);
        }
        courante = reste;
      }
      lignes.push(courante);
    }
    return lignes.length ? lignes : [''];
  }

  ecrire(texte: string, x: number, y: number, corps: number, police: PDFFont = this.n, couleur = NOIR) {
    this.page.drawText(winAnsi(texte), { x, y, size: corps, font: police, color: couleur });
  }

  // Paragraphe sur toute la largeur (ou dans un cadre), avec saut de page.
  paragraphe(texte: string, corps: number, police: PDFFont = this.n, opts: { centre?: boolean; cadre?: boolean; retrait?: number } = {}) {
    const pad = opts.cadre ? 4 : 0;
    const x0 = MARGE + (opts.retrait ?? 0);
    const max = this.largeur - (opts.retrait ?? 0) - 2 * pad;
    const lignes = this.couper(texte, police, corps, max);
    const hl = corps * 1.25;
    if (opts.cadre) this.besoin(Math.min(lignes.length, 4) * hl + 2 * pad);
    let debut = this.y;
    for (const l of lignes) {
      if (this.y - hl < BAS) {
        if (opts.cadre) this.cadre(x0, this.y, this.largeur - (opts.retrait ?? 0), debut - this.y);
        this.nouvellePage(); debut = this.y;
      }
      const lx = opts.centre ? MARGE + (this.largeur - police.widthOfTextAtSize(l, corps)) / 2 : x0 + pad;
      this.ecrire(l, lx, this.y - pad - corps, corps, police);
      this.y -= hl;
    }
    if (opts.cadre) { this.y -= 2 * pad; this.cadre(x0, this.y, this.largeur - (opts.retrait ?? 0), debut - this.y); }
  }

  cadre(x: number, y: number, l: number, h: number, epaisseur = 0.6) {
    this.page.drawRectangle({ x, y, width: l, height: h, borderColor: NOIR, borderWidth: epaisseur });
  }

  // Grille « libelle valeur » en n colonnes, dans un cadre.
  grille(elements: [string, string][], colonnes: number, epaisseur = 0.6, titre?: string) {
    if (elements.length === 0 && !titre) return;
    const corps = 7.5; const hl = corps * 1.3; const pad = 4;
    const lc = (this.largeur - 2 * pad) / colonnes;
    const rangs: { lignes: string[]; label: string }[][] = [];
    for (let k = 0; k < elements.length; k += colonnes) {
      rangs.push(elements.slice(k, k + colonnes).map(([label, v]) => ({
        label, lignes: this.couper(`${label} ${v || '—'}`, this.n, corps, lc - 4),
      })));
    }
    const hTitre = titre ? hl : 0;
    const hRangs = rangs.map((r) => Math.max(...r.map((c) => c.lignes.length)) * hl);
    const total = hTitre + hRangs.reduce((a, b) => a + b, 0) + 2 * pad;
    this.besoin(Math.min(total, 200));
    let debut = this.y;
    this.y -= pad;
    if (titre) { this.ecrire(titre.toUpperCase(), MARGE + pad, this.y - corps, corps, this.g); this.y -= hl; }
    rangs.forEach((rang, k) => {
      if (this.y - hRangs[k] < BAS) {
        this.cadre(MARGE, this.y, this.largeur, debut - this.y, epaisseur);
        this.nouvellePage(); debut = this.y; this.y -= pad;
      }
      rang.forEach((c, j) => {
        const x = MARGE + pad + j * lc;
        c.lignes.forEach((l, m) => {
          const yy = this.y - corps - m * hl;
          if (m === 0 && l.startsWith(winAnsi(c.label))) {
            const lab = winAnsi(c.label);
            this.ecrire(lab, x, yy, corps, this.g);
            this.ecrire(l.slice(lab.length), x + this.g.widthOfTextAtSize(lab, corps), yy, corps);
          } else this.ecrire(l, x, yy, corps);
        });
      });
      this.y -= hRangs[k];
    });
    this.y -= pad;
    this.cadre(MARGE, this.y, this.largeur, debut - this.y, epaisseur);
    this.y -= 8;
  }

  // Tableau : largeurs proportionnelles au contenu, texte coupe, en-tete
  // repete apres chaque saut de page, nombres alignes a droite.
  tableau(colonnes: Colonne[], lignes: Record<string, unknown>[], titre?: string) {
    if (colonnes.length === 0) return;
    const corps = colonnes.length > 10 ? 6 : 7; const hl = corps * 1.2; const pad = 2;
    const W = this.largeur;
    const naturelles = colonnes.map((c) => {
      let m = this.g.widthOfTextAtSize(winAnsi(c.libelle), corps);
      for (const l of lignes.slice(0, 300)) m = Math.max(m, this.n.widthOfTextAtSize(winAnsi(valeur(l[c.cle])), corps));
      return Math.min(Math.max(m + 2 * pad + 1, 24), W * 0.4);
    });
    const somme = naturelles.reduce((a, b) => a + b, 0);
    const largeurs = naturelles.map((l) => (l * W) / somme);
    const entete = colonnes.map((c, j) => this.couper(c.libelle, this.g, corps, largeurs[j] - 2 * pad));
    const hEntete = Math.max(...entete.map((e) => e.length)) * hl + 2 * pad;
    const dessinerEntete = () => {
      let x = MARGE;
      colonnes.forEach((_, j) => {
        this.page.drawRectangle({ x, y: this.y - hEntete, width: largeurs[j], height: hEntete, color: FOND, borderColor: NOIR, borderWidth: 0.5 });
        entete[j].forEach((l, m) => this.ecrire(l, x + pad, this.y - pad - corps - m * hl + 1, corps, this.g));
        x += largeurs[j];
      });
      this.y -= hEntete;
    };
    if (titre) { this.besoin(hl + hEntete + 2 * hl); this.ecrire(titre.toUpperCase(), MARGE, this.y - 8, 8, this.g); this.y -= 12; }
    this.besoin(hEntete + 2 * hl);
    dessinerEntete();
    if (lignes.length === 0) {
      const h = hl + 2 * pad;
      this.page.drawRectangle({ x: MARGE, y: this.y - h, width: W, height: h, borderColor: NOIR, borderWidth: 0.5 });
      this.ecrire('Sans données', MARGE + pad, this.y - pad - corps + 1, corps, this.i);
      this.y -= h + 8;
      return;
    }
    for (const l of lignes) {
      const cellules = colonnes.map((c, j) => this.couper(valeur(l[c.cle]), this.n, corps, largeurs[j] - 2 * pad));
      const h = Math.max(...cellules.map((c) => c.length)) * hl + 2 * pad;
      if (this.y - h < BAS) { this.nouvellePage(); dessinerEntete(); }
      let x = MARGE;
      colonnes.forEach((c, j) => {
        this.page.drawRectangle({ x, y: this.y - h, width: largeurs[j], height: h, borderColor: NOIR, borderWidth: 0.5 });
        const droite = j > 0 && typeof l[c.cle] === 'number';
        cellules[j].forEach((t, m) => {
          const tx = droite ? x + largeurs[j] - pad - this.n.widthOfTextAtSize(t, corps) : x + pad;
          this.ecrire(t, tx, this.y - pad - corps - m * hl + 1, corps);
        });
        x += largeurs[j];
      });
      this.y -= h;
    }
    this.y -= 8;
  }

  codeBarres(texte: string, xDroite: number, yHaut: number, hauteur: number) {
    const etroit = 0.75; const large = 1.9;
    const motif = `*${texte}*`;
    const largeurTotale = [...motif].reduce((a, c) => a + [...CODE39[c]].reduce((s, e) => s + (e === 'w' ? large : etroit), 0) + etroit, 0) - etroit;
    let x = xDroite - largeurTotale;
    for (const c of motif) {
      [...CODE39[c]].forEach((e, k) => {
        const l = e === 'w' ? large : etroit;
        if (k % 2 === 0) this.page.drawRectangle({ x, y: yHaut - hauteur, width: l, height: hauteur, color: NOIR });
        x += l;
      });
      x += etroit;
    }
  }
}

// ---------------------------------------------------------------------
// Composition
// ---------------------------------------------------------------------
export async function composerPdf(c: ContenuPdf, mention: Mention, produit: { le: Date; par: string | null }): Promise<Uint8Array> {
  const doc = await PDFDocument.create();
  const n = await doc.embedFont(StandardFonts.Helvetica);
  const g = await doc.embedFont(StandardFonts.HelveticaBold);
  const i = await doc.embedFont(StandardFonts.HelveticaOblique);
  const A4: [number, number] = c.orientation === 'paysage' ? [841.89, 595.28] : [595.28, 841.89];
  const m = new Mise(doc, n, g, i, A4);
  const d = c.donnees ?? {};
  const soc = d.societe ?? null;
  const raison = soc?.raison_sociale?.trim() || 'Société : fiche non renseignée';
  const reference = c.reference ?? 'sans numéro';
  const libelleMention = mention.type === 'original' ? 'ORIGINAL' : `COPIE n° ${mention.numero}`;

  doc.setTitle(`${reference} - ${c.modele.nom ?? c.modele.code}`);
  doc.setSubject(`${libelleMention} - ${c.modele.code} v${c.modele.version}`);
  doc.setAuthor(raison);
  doc.setCreator('SIGTB');
  doc.setProducer('SIGTB document-pdf (pdf-lib 1.17.1)');
  doc.setLanguage('fr-FR');
  doc.setCreationDate(produit.le);
  doc.setModificationDate(produit.le);

  m.nouvellePage();
  const haut = m.y;
  const xDroite = A4[0] - MARGE;

  // En-tete : societe a gauche, reference et mention a droite.
  m.ecrire(raison.toUpperCase(), MARGE, haut - 13, 13, g);
  const ident = `RCCM ${soc?.rccm || 'non renseigné'} · NIF ${soc?.nif || 'non renseigné'}`;
  m.ecrire(ident, MARGE, haut - 25, 7.5);
  const adresse = [soc?.adresse, soc?.ville, soc?.pays].filter(Boolean).join(', ');
  const contact = [soc?.telephone, soc?.email].filter(Boolean).join(' · ');
  if (adresse) m.ecrire(adresse, MARGE, haut - 35, 7.5);
  if (contact) m.ecrire(contact, MARGE, haut - 45, 7.5);

  const droite: [string, PDFFont, number][] = [
    [FAMILLES[c.famille] ?? c.famille, g, 8],
    [`Réf. ${reference}`, g, 9],
    [libelleMention, g, 11],
    ...(c.version > 1 ? [[`Version ${c.version} du document`, n, 7.5] as [string, PDFFont, number]] : []),
    [`Modèle ${c.modele.code} v${c.modele.version}`, n, 7.5],
    [`Généré le ${formaterDate(c.genere_le)}`, n, 7.5],
  ];
  let yd = haut;
  for (const [t, police, corps] of droite) {
    yd -= corps + 2.5;
    m.ecrire(t, xDroite - police.widthOfTextAtSize(winAnsi(t), corps), yd, corps, police);
  }
  m.y = Math.min(haut - 50, yd - 4);

  // Code-barres de la reference (Code 39) et reference lisible dessous.
  const codeRef = (c.reference ?? '').toUpperCase();
  if (code39Encodable(codeRef)) {
    m.codeBarres(codeRef, xDroite, m.y, 24);
    m.y -= 24 + 9;
    m.ecrire(codeRef, xDroite - n.widthOfTextAtSize(codeRef, 7), m.y, 7);
    m.y -= 4;
  }
  m.page.drawLine({ start: { x: MARGE, y: m.y }, end: { x: xDroite, y: m.y }, thickness: 1.6, color: NOIR });
  m.y -= 14;

  if (d.vierge) m.paragraphe('FORMULAIRE VIERGE', 8, g, { centre: true });
  m.paragraphe((c.modele.nom ?? c.modele.code).toUpperCase(), 12, g, { centre: true });
  if (c.modele.objectif) m.paragraphe(c.modele.objectif, 7.5, i, { centre: true });
  const contexte = [
    c.site ? `Site : ${c.site}` : 'Site : tous',
    c.periode ? `Période du ${formaterDate(c.periode.debut)} au ${formaterDate(c.periode.fin)}` : null,
    `État : ${STATUTS[c.statut] ?? c.statut}`,
  ].filter(Boolean).join(' · ');
  m.paragraphe(contexte, 7.5, n, { centre: true });
  m.y -= 6;

  if (d.fiche) {
    const f = d.fiche;
    m.grille([
      ['Fiche', f.numero], ['Date', formaterDate(f.date_fiche)], ['Site', f.site ?? ''], ['Shift', f.shift ?? ''],
      ['Camion', f.camion ?? ''], ['Chauffeur', f.chauffeur ?? ''], ['Agent', f.agent ?? ''], ['État', f.etat],
    ], 4);
  }
  if (d.voyage) {
    const v = d.voyage;
    m.grille([
      ['Voyage', v.reference], ['Date', formaterDate(v.date)], ['Camion', v.camion ?? ''], ['Chauffeur', v.chauffeur ?? ''],
      ['Départ', v.depart ?? ''], ['Arrivée', v.arrivee ?? ''], ['Net', v.net === null || v.net === undefined ? '' : `${formaterNombre(v.net)} t`],
      ['Ticket CBG', `${v.ticket ?? '—'}${v.ticket_net === null || v.ticket_net === undefined ? '' : ` (${formaterNombre(v.ticket_net)} t)`}`],
    ], 4);
  }
  const entete: [string, string][] = (d.entete ?? []).map((e) => [e.libelle, valeur(e.valeur)]);
  if (d.mois) entete.push(['Mois', d.mois]);
  if (d.emetteur) entete.push(['Établi par', d.emetteur.nom ?? '']);
  if ((d.entete?.length ?? 0) > 0) m.grille(entete, 3);
  if (d.description) { m.paragraphe(d.description, 7.5, n, { cadre: true }); m.y -= 6; }
  for (const t of d.tableaux ?? []) m.tableau(t.colonnes ?? [], t.lignes ?? [], t.titre);
  if (d.totaux) {
    const champs = c.modele.sections?.find((s) => s.type === 'totaux')?.champs
      ?? Object.keys(d.totaux).map((k) => ({ cle: k, libelle: k }));
    m.grille(champs.map((ch) => [ch.libelle, valeur(d.totaux?.[ch.cle])]), 3, 1.4, 'Totaux');
  }
  for (const note of d.notes ?? []) m.paragraphe(`• ${note}`, 7, n, { retrait: 6 });
  if ((d.notes?.length ?? 0) > 0) m.y -= 4;
  if (d.observations) { m.paragraphe(`Observations : ${d.observations}`, 7.5, n, { cadre: true }); m.y -= 6; }

  // Lignes d'une fiche (documents de collecte et de controle).
  const horsFiche = (d.tableaux?.length ?? 0) > 0 || (d.entete?.length ?? 0) > 0;
  const lignes = d.fiche?.lignes ?? [];
  if (!horsFiche && d.fiche) {
    const grilleModele = c.modele.sections?.find((s) => s.type === 'grille')?.colonnes ?? null;
    let colonnes: Colonne[];
    if (grilleModele) colonnes = grilleModele;
    else if (lignes.length > 0) {
      const cles = Object.keys(lignes[0]).filter((k) => !COLONNES_TECHNIQUES.includes(k));
      const connues = COLONNES_CONNUES.filter((k) => cles.includes(k));
      colonnes = [...connues, ...cles.filter((k) => !connues.includes(k))].slice(0, 9).map((k) => ({ cle: k, libelle: LIBELLES[k] ?? k }));
    } else {
      // Fiche sans ligne : grille attendue du type, lignes « Sans données ».
      colonnes = (COLONNES_TYPE[d.fiche.type ?? c.modele.type_fiche ?? ''] ?? COLONNES_DEFAUT).map((k) => ({ cle: k, libelle: LIBELLES[k] ?? k }));
    }
    m.tableau(colonnes, lignes, 'Lignes de la fiche');
  }

  // Visas et signatures : une case par etape du circuit fige.
  m.y -= 4;
  m.besoin(40);
  m.ecrire('VISAS, SIGNATURES ET CACHETS', MARGE, m.y - 9, 9, g);
  m.y -= 16;
  const signee = (ordre: number) => [...c.signatures].reverse().find((s) => s.ordre === ordre && s.action === 'signe') ?? null;
  for (const e of c.circuit) {
    const s = signee(e.ordre);
    const lignesCase: [string, PDFFont, number][] = [
      [`${e.ordre}. ${e.libelle} (${e.type === 'visa' ? 'visa' : 'signature'})${e.obligatoire ? '' : ' - facultative'}`, g, 8],
      [`Rôle attendu : ${libelleRole(e.role)} · ${s ? 'fait' : 'en attente'}`, n, 7.5],
    ];
    if (s) {
      lignesCase.push([`Nom : ${s.signataire ?? '—'} · Rôle : ${libelleRole(s.role)}`, n, 7.5]);
      lignesCase.push([`Date : ${formaterDate(s.le)} · Preuve : ${PREUVES[s.type_preuve] ?? s.type_preuve}`, n, 7.5]);
      if (s.par_delegation) lignesCase.push([`Par délégation${s.pour_le_compte_de ? `, pour le compte de ${s.pour_le_compte_de}` : ''}`, i, 7.5]);
      if (s.motif) lignesCase.push([`Motif : ${s.motif}`, n, 7.5]);
    }
    const apposes = c.cachets.filter((k) => k.ordre === e.ordre);
    if (e.cachet === 'physique') {
      lignesCase.push(['Cachet physique exigé : apposé sur l\'original papier, contrôlé au retour du document.', i, 7.5]);
      for (const k of apposes) lignesCase.push([`Cachet « ${k.libelle} »${k.service ? ` (${k.service})` : ''} déclaré le ${formaterDate(k.le)}`, n, 7.5]);
    } else if (e.cachet === 'electronique_interne' && apposes.length === 0) {
      lignesCase.push(['Cachet électronique interne exigé : non apposé.', i, 7.5]);
    }
    const tampons = e.cachet === 'electronique_interne' ? apposes : [];
    const pad = 5;
    const largeurTexte = m.largeur - 2 * pad - (tampons.length ? 150 : 0);
    const decoupe = lignesCase.map(([t, police, corps]) => ({ police, corps, lignes: m.couper(t, police, corps, largeurTexte) }));
    const hTexte = decoupe.reduce((a, x) => a + x.lignes.length * x.corps * 1.3, 0);
    const h = Math.max(hTexte, tampons.length ? tampons.length * 58 : 0) + 2 * pad;
    m.besoin(h + 6);
    const yHaut = m.y;
    let yy = yHaut - pad;
    for (const x of decoupe) for (const l of x.lignes) { m.ecrire(l, MARGE + pad, yy - x.corps, x.corps, x.police); yy -= x.corps * 1.3; }
    tampons.forEach((k, j) => {
      // Empreinte du cachet electronique interne : organisation, service,
      // date d'apposition et reference, comme cachet_svg.
      const lx = xDroite - pad - 140; const ly = yHaut - pad - (j + 1) * 56;
      m.page.drawRectangle({ x: lx, y: ly, width: 140, height: 52, borderColor: BLEU, borderWidth: 1.4 });
      m.page.drawRectangle({ x: lx + 3, y: ly + 3, width: 134, height: 46, borderColor: BLEU, borderWidth: 0.5 });
      const textes = [
        [(k.organisation ?? raison).toUpperCase(), g, 6.5], [k.service ?? k.libelle, g, 7],
        ['CACHET ÉLECTRONIQUE INTERNE', n, 5.5], [`Apposé le ${formaterDate(k.le)}`, n, 5.5], [reference, n, 5.5],
      ] as [string, PDFFont, number][];
      let ty = ly + 52 - 10;
      for (const [t, police, corps] of textes) {
        const tt = m.couper(t, police, corps, 130)[0];
        m.page.drawText(tt, { x: lx + 70 - police.widthOfTextAtSize(tt, corps) / 2, y: ty, size: corps, font: police, color: BLEU });
        ty -= corps + 3;
      }
    });
    m.cadre(MARGE, yHaut - h, m.largeur, h);
    m.y = yHaut - h - 6;
  }
  if (c.circuit.length === 0) m.paragraphe('Aucune étape de visa ou de signature.', 7.5, i);

  // Pied de page sur chaque page : identification, mention, empreintes, pagination.
  const pages = doc.getPages();
  const pied1 = `${raison} · ${c.modele.nom ?? c.modele.code} · Réf. ${reference} · ${libelleMention}`;
  const pied2 = `Empreinte du contenu figé (SHA-256) : ${c.hash_contenu ?? 'sans objet'}`;
  const pied3 = `Empreinte finale (contenu et signatures) : ${c.hash_final ?? 'circuit incomplet'}`;
  const pied4 = `PDF produit par SIGTB le ${formaterDate(produit.le.toISOString())}${produit.par ? ` (demandé par ${produit.par})` : ''}, à partir des données figées en base ; il ne remplace pas les données métier.`;
  pages.forEach((p, k) => {
    const { width: lp, height: hp } = p.getSize();
    p.drawLine({ start: { x: MARGE, y: 50 }, end: { x: lp - MARGE, y: 50 }, thickness: 0.6, color: NOIR });
    const num = winAnsi(`Page ${k + 1} / ${pages.length}`);
    const largeurPied = lp - 2 * MARGE - n.widthOfTextAtSize(num, 7) - 8;
    p.drawText(m.couper(pied1, n, 7, largeurPied)[0], { x: MARGE, y: 42, size: 7, font: n, color: NOIR });
    p.drawText(num, { x: lp - MARGE - n.widthOfTextAtSize(num, 7), y: 42, size: 7, font: n, color: NOIR });
    p.drawText(winAnsi(pied2), { x: MARGE, y: 33, size: 6, font: n, color: GRIS });
    p.drawText(winAnsi(pied3), { x: MARGE, y: 25, size: 6, font: n, color: GRIS });
    p.drawText(m.couper(pied4, n, 6, lp - 2 * MARGE)[0], { x: MARGE, y: 17, size: 6, font: n, color: GRIS });
    if (mention.type === 'copie') {
      const t = winAnsi(libelleMention);
      p.drawText(t, { x: lp / 2 - 150, y: hp / 2 - 60, size: 60, font: g, color: GRIS, opacity: 0.12, rotate: degrees(35) });
    }
  });

  return await doc.save();
}
