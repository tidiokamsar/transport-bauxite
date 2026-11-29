import { useEffect, useState } from 'react';
import { createPortal } from 'react-dom';
import { Printer, X } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { FAMILLES, imageCachet } from './documents';
import { cheminSvgQr, matriceQr } from '../Scan/qr';
import { TexteErreur } from '../ui/Etats';

// Rendu imprimable d'un document (D-131). Le contenu vient de
// document_payload : donnees figees au moment de la generation, aucune
// valeur inventee. L'impression et l'export PDF passent par le navigateur
// (A4 portrait ou paysage) ; un seul composant de rendu pour tous les
// documents officiels (D-146) : en-tete de la societe, reference, version du
// modele, site, periode, emetteur, tableaux, totaux, zones de visa, de
// signature et de cachet, pied de page repete avec reference et pagination,
// mention COPIE n° x pour une reimpression. Rendu dans document.body pour
// que l'impression ne sorte que le document, sur autant de pages que
// necessaire.

interface Colonne { cle: string; libelle: string }
interface Signature { ordre: number; action: string; type_preuve: string; signataire: string | null; fonction: string | null; motif: string | null; le: string }
interface Etape { ordre: number; libelle: string; role: string; type: string; cachet_requis: boolean; cachet?: string; etat: string }
// Cachet appose (D-141) : empreinte lue par cachets_apposes_document.
interface CachetAppose { ordre: number | null; libelle: string; type_cachet: string; le: string; image_svg: string | null }
export interface Payload {
  id: string | null; reference: string | null; copies?: number; version?: number; statut: string; famille: string; orientation: 'portrait' | 'paysage';
  hash_contenu: string | null; hash_final: string | null; genere_le: string;
  modele: { code: string; version: number; nom: string; objectif: string | null; type_fiche?: string | null; sections?: { type: string; colonnes?: Colonne[]; champs?: Colonne[] }[] };
  donnees: {
    vierge?: boolean;
    entete?: { libelle: string; valeur: unknown }[];
    tableaux?: { cle: string; titre: string; colonnes: Colonne[]; lignes: Record<string, unknown>[] }[];
    totaux?: Record<string, unknown> | null;
    description?: string | null; observations?: string | null;
    notes?: string[] | null;
    mois?: string | null;
    emetteur?: { nom: string | null; role: string | null } | null;
    societe: { raison_sociale: string; rccm: string | null; nif: string | null; adresse: string | null; ville: string | null; telephone: string | null } | null;
    fiche: { numero: string; type: string; date_fiche: string; etat: string; agent: string | null; site: string | null; shift: string | null; camion: string | null; chauffeur: string | null; lignes: Record<string, unknown>[] } | null;
    voyage: { reference: string; date: string; etat: string; camion: string | null; chauffeur: string | null; depart: string | null; arrivee: string | null; net: number | null; tonnes_acceptees: number | null; tare: number | null; ticket: string | null; ticket_net: number | null } | null;
  };
  circuit: Etape[];
  signatures: Signature[];
  pieces: { id: string; nom: string; depose_le: string }[];
}

const date = (d: string | null | undefined) => (d ? new Date(d.length === 10 ? `${d}T00:00:00` : d).toLocaleDateString('fr-FR') : '—');
const dateHeure = (d: string | null | undefined) => (d ? new Date(d).toLocaleString('fr-FR') : '—');
const nombre = (v: unknown) => (v === null || v === undefined || v === ''
  ? '' : typeof v === 'number' ? v.toLocaleString('fr-FR', { maximumFractionDigits: 3 }) : String(v));

// Texte du pied de page imprime : chaine CSS echappee (aucune autre regle injectee).
const piedDePage = (texte: string) => {
  const t = texte.replace(/[\\"]/g, (c) => `\\${c}`).replace(/[\r\n<>]/g, ' ');
  return `@media print { @page doc { @bottom-left { content: "${t}"; font-size: 8pt; } } @page doc-paysage { @bottom-left { content: "${t}"; font-size: 8pt; } } }`;
};

const COLONNES_CONNUES = ['rang', 'trip_reference', 'depart_le', 'arrivee_le', 'km_depart', 'km_arrivee', 'ticket_cbg', 'engin', 'litres', 'index_debut', 'index_fin', 'heures_marche', 'arrets', 'index_pompe', 'compteur', 'destinataire', 'observations'];

const LIBELLES: Record<string, string> = {
  rang: 'N°', trip_reference: 'Voyage', depart_le: 'Départ', arrivee_le: 'Arrivée',
  km_depart: 'Km départ', km_arrivee: 'Km arrivée', ticket_cbg: 'Ticket CBG',
  engin: 'Engin', index_debut: 'Index début', index_fin: 'Index fin',
  heures_marche: 'Heures marche', arrets: 'Arrêts', observations: 'Observations',
  litres: 'Litres', index_pompe: 'Index pompe', compteur: 'Compteur', destinataire: 'Destinataire',
};

// Grille attendue par type de fiche : un document vierge reste utilisable.
const COLONNES_TYPE: Record<string, string[]> = {
  rotations: ['rang', 'trip_reference', 'depart_le', 'arrivee_le', 'km_depart', 'km_arrivee', 'ticket_cbg', 'observations'],
  pointage_engins: ['engin', 'index_debut', 'index_fin', 'heures_marche', 'arrets', 'observations'],
  carburant: ['engin', 'litres', 'index_pompe', 'compteur', 'destinataire'],
};
const COLONNES_DEFAUT = ['designation', 'quantite', 'observation'];

// `vierge` : gabarit de secours rendu par tracer_impression_vierge (aucun
// document, aucun numero) ; sinon le document est lu par son identifiant.
export const DocumentImprimable = ({ documentId, vierge, copie, onFermer }: { documentId?: string | null; vierge?: Payload | null; copie?: number | null; onFermer: () => void }) => {
  const [payload, setPayload] = useState<Payload | null>(vierge ?? null);
  const [erreur, setErreur] = useState('');
  const [cachets, setCachets] = useState<CachetAppose[]>([]);

  useEffect(() => {
    if (!documentId) return;
    supabase.rpc('cachets_apposes_document', { p_document: documentId }).then(({ data, error }) => {
      setCachets(error ? [] : ((data ?? []) as CachetAppose[]));
    });
    supabase.rpc('document_payload', { p_document: documentId }).then(({ data, error }) => {
      setErreur(error ? error.message : '');
      setPayload(error ? null : ((data ?? null) as Payload | null));
    });
  }, [documentId]);

  const journaliser = async (action: 'impression' | 'telechargement') => {
    if (documentId) await supabase.rpc('journaliser_document', { p_document: documentId, p_action: action });
    window.print();
  };

  const signatureDe = (ordre: number) => [...(payload?.signatures ?? [])].reverse().find((s) => s.ordre === ordre && s.action === 'signe') ?? null;
  const lignes = payload?.donnees.fiche?.lignes ?? [];
  const typeFiche = payload?.donnees.fiche?.type ?? payload?.modele.type_fiche ?? '';
  const grille = payload?.modele.sections?.find((x) => x.type === 'grille')?.colonnes ?? null;
  const horsFiche = (payload?.donnees.tableaux?.length ?? 0) > 0 || (payload?.donnees.entete?.length ?? 0) > 0;
  const colonnes = horsFiche ? [] : grille ? grille.map((c) => c.cle) : lignes.length > 0
    ? (() => {
        const cles = Object.keys(lignes[0]).filter((k) => !['id', 'fiche_id', 'cree_le', 'modifie_le', 'saisi_par', 'saisi_le', 'origine', 'modifie_par', 'modifie_le'].includes(k));
        const connues = COLONNES_CONNUES.filter((k) => cles.includes(k));
        return [...connues, ...cles.filter((k) => !connues.includes(k))].slice(0, 9);
      })()
    : (COLONNES_TYPE[typeFiche] ?? COLONNES_DEFAUT);
  const lignesAffichees: Record<string, unknown>[] = lignes.length > 0 ? lignes : Array.from({ length: 6 }, () => ({}));
  const libelle = (c: string) => grille?.find((x) => x.cle === c)?.libelle ?? LIBELLES[c] ?? c;

  const mentionEtat = payload?.statut === 'annule' ? 'DOCUMENT ANNULÉ' : payload?.statut === 'remplace' ? 'DOCUMENT REMPLACÉ PAR UNE NOUVELLE VERSION' : null;

  return createPortal(
    <div className="document-officiel fixed inset-0 z-[950] overflow-y-auto bg-stone-200/95 p-6">
      <div className="pas-imprime sticky top-0 z-10 mx-auto mb-4 flex max-w-[297mm] flex-wrap items-center justify-between gap-2 rounded-xl bg-stone-200/95 py-2">
        <p className="text-sm font-semibold text-stone-700">{payload?.reference ?? (payload?.donnees.vierge ? 'Gabarit vierge' : 'Document')} · {payload?.modele.nom ?? ''}</p>
        <div className="flex gap-2">
          <button onClick={() => journaliser('impression')} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white">
            <Printer className="h-4 w-4" /> Imprimer / PDF
          </button>
          <button onClick={() => journaliser('telechargement')} className="rounded-xl border border-stone-300 bg-white px-4 py-2 text-sm font-medium text-stone-700">
            Télécharger
          </button>
          <button onClick={onFermer} className="flex items-center gap-2 rounded-xl bg-white px-4 py-2 text-sm font-medium text-stone-700">
            <X className="h-4 w-4" /> Fermer
          </button>
        </div>
      </div>

      {erreur && <p role="alert" className="mx-auto max-w-[210mm] rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      {!payload && !erreur && <p className="mx-auto max-w-[210mm] text-sm text-stone-600">Chargement du document…</p>}

      {payload && (
        <article className={`mx-auto bg-white p-8 text-black shadow ${payload.orientation === 'paysage' ? 'page-doc-paysage max-w-[297mm]' : 'page-doc max-w-[210mm]'}`} aria-label={`Document ${payload.reference ?? payload.modele.code}`}>
          <header className="flex items-start justify-between border-b-2 border-black pb-2">
            <div>
              <p className="text-lg font-black uppercase">{payload.donnees.societe?.raison_sociale ?? 'KOGON MINING SARL'}</p>
              <p className="text-[10px]">RCCM {payload.donnees.societe?.rccm ?? 'non renseigné'} · NIF {payload.donnees.societe?.nif ?? 'non renseigné'}</p>
              <p className="text-[10px]">{payload.donnees.societe?.adresse ?? ''} {payload.donnees.societe?.ville ?? ''} {payload.donnees.societe?.telephone ?? ''}</p>
            </div>
            <div className="text-right text-[10px]">
              {payload.reference && (() => {
                // QR de verification : pointe vers la page publique, la reference
                // dans l'URL. Un echec de calcul (reference trop longue) n'empeche
                // jamais l'impression du document lui-meme.
                try {
                  const m = matriceQr(`${location.origin}/verifier.html?numero=${encodeURIComponent(payload.reference)}`);
                  const cote = m.taille + 8;
                  return (
                    <svg viewBox={`0 0 ${cote} ${cote}`} className="ml-auto mb-1 h-16 w-16" aria-hidden="true">
                      <path d={cheminSvgQr(m)} fill="black" />
                    </svg>
                  );
                } catch { return null; }
              })()}
              <p className="font-bold">{FAMILLES[payload.famille] ?? payload.famille}</p>
              <p>Réf. <b>{payload.reference ?? 'sans numéro'}</b></p>
              {copie ? <p className="font-bold">COPIE n° {copie}</p> : null}
              {(payload.version ?? 1) > 1 ? <p>Version {payload.version} du document</p> : null}
              <p>Modèle {payload.modele.code} v{payload.modele.version}</p>
              <p>Généré le {dateHeure(payload.genere_le)}</p>
            </div>
          </header>

          {payload.donnees.vierge && <p className="mt-1 text-center text-[10px] font-semibold">FORMULAIRE VIERGE</p>}
          {mentionEtat && <p className="mt-1 border-2 border-black text-center text-xs font-black">{mentionEtat}</p>}
          <h1 className="mt-3 text-center text-base font-black uppercase">{payload.modele.nom}</h1>
          {payload.modele.objectif && <p className="mt-1 text-center text-[10px] italic">{payload.modele.objectif}</p>}

          {payload.donnees.fiche && (
            <section className="mt-3 grid grid-cols-4 gap-x-3 gap-y-1 border border-black p-2 text-[10px]">
              <p><b>Fiche</b> {payload.donnees.fiche.numero}</p>
              <p><b>Date</b> {date(payload.donnees.fiche.date_fiche)}</p>
              <p><b>Site</b> {payload.donnees.fiche.site ?? '—'}</p>
              <p><b>Shift</b> {payload.donnees.fiche.shift ?? '—'}</p>
              <p><b>Camion</b> {payload.donnees.fiche.camion ?? '—'}</p>
              <p><b>Chauffeur</b> {payload.donnees.fiche.chauffeur ?? '—'}</p>
              <p><b>Agent</b> {payload.donnees.fiche.agent ?? '—'}</p>
              <p><b>État</b> {payload.donnees.fiche.etat}</p>
            </section>
          )}

          {payload.donnees.voyage && (
            <section className="mt-3 grid grid-cols-4 gap-x-3 gap-y-1 border border-black p-2 text-[10px]">
              <p><b>Voyage</b> {payload.donnees.voyage.reference}</p>
              <p><b>Date</b> {date(payload.donnees.voyage.date)}</p>
              <p><b>Camion</b> {payload.donnees.voyage.camion ?? '—'}</p>
              <p><b>Chauffeur</b> {payload.donnees.voyage.chauffeur ?? '—'}</p>
              <p><b>Départ</b> {payload.donnees.voyage.depart ?? '—'}</p>
              <p><b>Arrivée</b> {payload.donnees.voyage.arrivee ?? '—'}</p>
              <p><b>Net</b> {payload.donnees.voyage.net ?? '—'} t</p>
              <p><b>Ticket CBG</b> {payload.donnees.voyage.ticket ?? '—'} ({payload.donnees.voyage.ticket_net ?? '—'} t)</p>
            </section>
          )}

          {(payload.donnees.entete?.length ?? 0) > 0 && (
            <section className="mt-3 grid grid-cols-3 gap-x-3 gap-y-1 border border-black p-2 text-[10px]">
              {payload.donnees.entete!.map((e) => <p key={e.libelle}><b>{e.libelle}</b> {nombre(e.valeur) || '—'}</p>)}
              {payload.donnees.mois && <p><b>Mois</b> {payload.donnees.mois}</p>}
              {payload.donnees.emetteur && <p><b>Établi par</b> {payload.donnees.emetteur.nom ?? '—'}</p>}
            </section>
          )}
          {payload.donnees.description && <p className="mt-3 border border-black p-2 text-[10px]">{payload.donnees.description}</p>}
          {(payload.donnees.tableaux ?? []).map((t) => (
            <section key={t.cle} className="mt-3">
              <p className="text-[10px] font-bold uppercase">{t.titre}</p>
              <table className="w-full border-collapse text-[9px]">
                <thead><tr>{t.colonnes.map((c) => <th key={c.cle} className="border border-black bg-stone-100 px-1 py-1 text-left">{c.libelle}</th>)}</tr></thead>
                <tbody>{t.lignes.length === 0
                  ? <tr><td colSpan={t.colonnes.length} className="border border-black px-1 py-1 italic">Sans données</td></tr>
                  : t.lignes.map((l, i) => (
                    <tr key={i}>{t.colonnes.map((c, j) => <td key={c.cle} className={`border border-black px-1 py-1 align-top ${j > 0 && typeof l[c.cle] === 'number' ? 'text-right' : ''}`}>{nombre(l[c.cle])}</td>)}</tr>
                  ))}</tbody>
              </table>
            </section>
          ))}
          {payload.donnees.totaux && (
            <section className="mt-2 grid grid-cols-3 gap-x-3 gap-y-1 border-2 border-black p-2 text-[10px]">
              <p className="col-span-3 font-bold uppercase">Totaux</p>
              {(payload.modele.sections?.find((x) => x.type === 'totaux')?.champs ?? Object.keys(payload.donnees.totaux).map((k) => ({ cle: k, libelle: k })))
                .map((c) => <p key={c.cle}><b>{c.libelle}</b> {nombre(payload.donnees.totaux?.[c.cle]) || '—'}</p>)}
            </section>
          )}
          {(payload.donnees.notes?.length ?? 0) > 0 && (
            <ul className="mt-2 list-disc pl-4 text-[9px]">{payload.donnees.notes!.map((n) => <li key={n}>{n}</li>)}</ul>
          )}
          {payload.donnees.observations && <p className="mt-2 border border-black p-2 text-[10px]"><b>Observations</b> {payload.donnees.observations}</p>}

          {colonnes.length > 0 && (
            <table className="mt-3 w-full border-collapse text-[9px]">
              <thead><tr>{colonnes.map((c) => <th key={c} className="border border-black bg-stone-100 px-1 py-1 text-left">{libelle(c)}</th>)}</tr></thead>
              <tbody>{lignesAffichees.map((l, i) => (
                <tr key={String(l.id ?? i)}>{colonnes.map((c) => <td key={c} className="border border-black px-1 py-3 align-top">{nombre(l[c])}</td>)}</tr>
              ))}</tbody>
            </table>
          )}

          <section className="mt-4 grid grid-cols-2 gap-3 text-[10px]">
            {payload.circuit.map((e) => {
              const s = signatureDe(e.ordre);
              return (
                <div key={e.ordre} className={`bloc-signature border border-black p-2 ${e.cachet_requis ? 'col-span-2' : ''}`}>
                  <p className="font-bold uppercase">{e.libelle} ({e.type === 'visa' ? 'visa' : 'signature'})</p>
                  <p className="text-[9px]">Rôle attendu : {e.role} · {e.etat === 'signe' ? 'signé' : e.etat === 'refuse' ? 'refusé' : 'en attente'}</p>
                  <div className="mt-2 grid grid-cols-2 gap-2">
                    <p>Nom : {s?.signataire ?? ''}</p>
                    <p>Fonction : {s?.fonction ?? ''}</p>
                    <p>Date : {s ? dateHeure(s.le) : ''}</p>
                    <p>Preuve : {s?.type_preuve ?? ''}</p>
                  </div>
                  <div className="mt-3 flex gap-3">
                    <div className="h-14 flex-1 border border-dashed border-stone-500 p-1 text-[8px] text-stone-500">Signature</div>
                    {e.cachet_requis && (() => {
                      // Cachet electronique interne appose : son empreinte ; cachet physique : emplacement vide sur le papier.
                      const appose = e.cachet === 'electronique_interne'
                        ? cachets.find((c) => c.ordre === e.ordre && c.type_cachet === 'electronique_interne' && c.image_svg) : undefined;
                      return appose?.image_svg
                        ? <img src={imageCachet(appose.image_svg)} alt={`${appose.libelle}, apposé le ${dateHeure(appose.le)}`} className="h-24 w-24" />
                        : <div className="h-14 w-40 border border-dashed border-stone-500 p-1 text-[8px] text-stone-500">{e.cachet === 'electronique_interne' ? 'Cachet électronique interne (non apposé)' : e.cachet === 'physique' ? 'Cachet physique' : 'Cachet'}</div>;
                    })()}
                  </div>
                </div>
              );
            })}
          </section>

          <footer className="mt-4 border-t border-black pt-1 text-[8px] text-stone-700">
            <p>{payload.reference ?? 'Gabarit vierge, sans numéro'}{copie ? ` · COPIE n° ${copie}` : ''} · empreinte {payload.hash_final ?? payload.hash_contenu ?? 'sans objet'} · pièces jointes : {payload.pieces.length}</p>
            <p>Document généré par SIGTB à partir des données autorisées ; il ne remplace pas les données métier.</p>
          </footer>
          {/* Pied de page repete sur chaque page imprimee (marge basse) ; le numero de page vient de index.css. */}
          <style>{piedDePage(`${payload.donnees.societe?.raison_sociale ?? 'KOGON MINING SARL'} · ${payload.modele.nom} · Réf. ${payload.reference ?? 'sans numéro'}${copie ? ` · COPIE n° ${copie}` : ''}`)}</style>
        </article>
      )}
    </div>,
    document.body,
  );
};
