import { CAUSES } from '../../Maintenance/immobilisations';
import { CodeBarres } from './CodeBarres';
import {
  champsFormulaire, champsSection, dateFr, dateHeureFr, grilleDe, heureEtape, isoVersHeure, sectionDe, totalLitres,
  type ColonneGabarit, type Feuille, type LigneSaisie,
} from './socle';

// Feuille A4 d'une fiche (D-138) : SEUL rendu papier des fiches. Tout vient
// du gabarit unique (fiche_gabarit) et de fiche_feuille : memes cases, meme
// ordre, memes libelles que l'ecran de saisie. Lignes prevues = voyages du
// camion connus de SIGTB ; des lignes libres restent pour les imprevus. Une
// copie (reimpression) porte les valeurs deja saisies. FC (D-140) : cuve,
// pompiste, index de la pompe (section « releves ») et totaux. FRET (D-143) :
// immobilisation et intervention Neemba en en-tete, section « formulaire »
// (un seul objet : cases a remplir, decision a cocher).

const ENTETE: Record<string, string> = {
  fiche: 'Fiche', date: 'Date', site: 'Site', poste: 'Poste', engin: 'Camion ou engin', chauffeur: 'Chauffeur', agent: 'Agent destinataire',
  cuve: 'Cuve source', pompiste: 'Pompiste', immobilisation: 'Immobilisation', intervention: 'Intervention Neemba',
  // D-173 : cuve de reception (FCL) et cuve jaugee (FJC).
  cuve_reception: 'Cuve de réception', cuve_jaugee: 'Cuve jaugée',
};

const valeurEntete = (f: Feuille['fiche'], champ: string): string => {
  switch (champ) {
    case 'fiche': return f.numero;
    case 'date': return dateFr(f.date_fiche);
    case 'site': return f.site ?? '';
    case 'poste': return [f.shift && `Shift ${f.shift}`, f.poste_date && `poste du ${dateFr(f.poste_date)}`].filter(Boolean).join(' · ');
    case 'engin': return f.engin ?? '';
    case 'chauffeur': return f.chauffeur ?? '';
    case 'agent': case 'pompiste': return f.agent ?? '';
    case 'cuve': case 'cuve_reception': case 'cuve_jaugee': return f.cuve ?? '';
    case 'immobilisation': return f.immobilisation_debut
      ? [CAUSES[f.immobilisation_cause as keyof typeof CAUSES] ?? f.immobilisation_cause, `depuis le ${dateHeureFr(f.immobilisation_debut)}`, f.immobilisation_description].filter(Boolean).join(' · ')
      : '';
    case 'intervention': return [f.intervention_numero, f.intervention_travaux].filter(Boolean).join(' · ') || (f.immobilisation_id ? 'aucune' : '');
    default: return '';
  }
};

const valeurCellule = (c: ColonneGabarit, rang: number, reference: string, l: LigneSaisie | undefined, generique = false): string => {
  if (c.type === 'rang') return String(rang);
  if (c.type === 'voyage') return l?.reference ?? reference;
  // D-170 : feuille vierge du moteur generique : choix fermes et cases a cocher imprimes.
  const vierge = () => (generique && c.options?.length ? c.options.map((o) => `☐ ${o.libelle}`).join('  ') : generique && c.type === 'case' ? '☐' : '');
  if (!l) return vierge();
  if (generique) {
    const v = (l as unknown as Record<string, unknown>)[c.cle];
    // D-171, D-172 : ligne imprimee depuis le parametrage ou preremplie : les autres cases restent a remplir.
    if (v === null || v === undefined || v === '') return vierge();
    if (typeof v === 'boolean') return v ? '☒' : '☐';
    const o = c.options?.find((x) => x.valeur === v);
    return o ? o.libelle : v === null || v === undefined ? '' : String(v);
  }
  if (c.type === 'heure') return isoVersHeure(heureEtape(l, c.cle));
  if (c.type === 'signature') return l.signature === 'oui' ? 'signé' : '';
  const v = (l as unknown as Record<string, unknown>)[c.cle];
  return v === null || v === undefined ? '' : String(v);
};

export const FeuilleFiche = ({ feuille, rang, total }: { feuille: Feuille; rang: number; total: number }) => {
  const { fiche: f, gabarit: g, societe: s } = feuille;
  const grille = grilleDe(g);
  const entete = (sectionDe(g, 'entete')?.champs ?? ['fiche', 'date', 'site']).filter((c): c is string => typeof c === 'string');
  const releves = sectionDe(g, 'releves');
  const totaux = champsSection(sectionDe(g, 'totaux'));
  const generique = feuille.generique ?? null;
  const valeurReleve = (cle: string) => {
    const v = generique ? generique.entete[cle] : (f as unknown as Record<string, unknown>)[cle];
    if (typeof v === 'boolean') return v ? 'oui' : '';
    return v === null || v === undefined ? '' : String(v);
  };
  const valeurTotal = (cle: string): string => {
    if (!feuille.lignes.length) return '';
    if (cle === 'total_litres') return String(totalLitres(feuille.lignes.map((l) => l.litres)) ?? '');
    if (cle === 'nombre_pesees') return String(feuille.lignes.length);
    if (cle === 'total_net') return String(totalLitres(feuille.lignes.map((l) => l.net ?? (l.brut != null && l.tare != null ? Number(l.brut) - Number(l.tare) : null))) ?? '');
    if (cle === 'ecart_index' && f.index_pompe_debut != null && f.index_pompe_fin != null) return String(Number(f.index_pompe_fin) - Number(f.index_pompe_debut));
    return '';
  };
  const formulaire = sectionDe(g, 'formulaire');
  const remise: Record<string, unknown> | null = generique ? (generique.lignes[0] ?? null) : feuille.remise ?? null;
  const datesHeures = new Set(champsFormulaire(formulaire).filter((c) => c.type === 'date_heure').map((c) => c.cle));
  const valeurRemise = (cle: string) => {
    const v = remise?.[cle];
    if (v === null || v === undefined || v === '') return '';
    if (cle === 'fin_travaux' || datesHeures.has(cle)) return dateHeureFr(String(v));
    return String(v);
  };
  const observations = sectionDe(g, 'observations');
  const consignes = sectionDe(g, 'consignes');
  const signatures = sectionDe(g, 'signatures')?.cases ?? [{ role: 'agent', libelle: 'Agent' }, { role: 'chef', libelle: 'Visa du chef' }];
  const paysage = g?.orientation === 'paysage';
  const exemplaire = f.nb_impressions <= 1 ? 'Original' : `Copie n° ${f.nb_impressions - 1}`;
  // Lignes : saisies (copie), sinon prevues ; puis lignes libres.
  const lignes: { rang: number; reference: string; l?: LigneSaisie; parametree?: boolean }[] = generique?.lignes.length
    ? generique.lignes.map((l) => ({ rang: l.rang, reference: '', l: l as unknown as LigneSaisie }))
    : generique && feuille.lignes_parametrees?.length
    ? feuille.lignes_parametrees.map((l, i) => ({ rang: i + 1, reference: '', l: l as unknown as LigneSaisie, parametree: true }))
    : generique && feuille.preremplies?.length
    ? feuille.preremplies.map((l, i) => ({ rang: i + 1, reference: '', l: l as unknown as LigneSaisie }))
    : feuille.lignes.length
    ? feuille.lignes.map((l) => ({ rang: l.rang, reference: l.reference ?? '', l }))
    : feuille.prevues.map((p, i) => ({ rang: i + 1, reference: p.reference }));
  const libres = grille?.lignes_libres ?? 0;
  for (let i = 0; i < libres; i += 1) lignes.push({ rang: lignes.length + 1, reference: '' });

  return (
    <article aria-label={`Fiche ${f.numero}`}
      className={`mx-auto mb-6 bg-white p-8 text-black shadow ${paysage ? 'page-paysage max-w-[297mm]' : 'max-w-[210mm]'} ${rang < total ? 'saut-page' : ''}`}>
      <header className="grid grid-cols-[1fr_auto_auto] items-start gap-4 border-b-2 border-black pb-2">
        <div>
          <p className="text-sm font-black">{s?.raison_sociale ?? ''}</p>
          <p className="text-[10px]">{[s?.adresse, s?.ville, s?.rccm && `RCCM ${s.rccm}`, s?.nif && `NIF ${s.nif}`, s?.telephone].filter(Boolean).join(' · ')}</p>
        </div>
        <div className="text-center">
          <p className="text-base font-black uppercase">{g?.nom ?? f.type}</p>
          <p className="text-[10px]">Modèle {g?.code ?? '—'} version {g?.version ?? '—'} · {exemplaire}</p>
        </div>
        <div className="text-right">
          <p className="font-mono text-lg font-bold">N° {f.numero}</p>
          <CodeBarres valeur={f.numero} hauteur={34} module={1.2} />
        </div>
      </header>

      <dl className="my-3 grid grid-cols-3 gap-x-4 gap-y-1 text-[11px]">
        {entete.filter((c) => c !== 'fiche').map((c) => (
          <div key={c}><dt className="inline font-bold">{ENTETE[c] ?? c} : </dt><dd className="inline">{valeurEntete(f, c) || '……………………'}</dd></div>
        ))}
      </dl>

      {releves && (
        <section className="mb-3 text-[11px]" aria-label={releves.titre ?? 'Relevés'}>
          <p className="font-bold">{releves.titre}</p>
          <div className="grid grid-cols-2 gap-3">
            {champsSection(releves).map((c) => (
              <div key={c.cle} className="border border-black p-1"><span className="font-bold">{c.libelle} : </span>{valeurReleve(c.cle) || '……………………'}</div>
            ))}
          </div>
        </section>
      )}

      {formulaire && (
        <section className="mb-3 space-y-2 text-[11px]" aria-label={formulaire.titre ?? 'Formulaire'}>
          {formulaire.titre && <p className="font-bold">{formulaire.titre}</p>}
          {champsFormulaire(formulaire).filter((c) => !c.saisie_seule).map((c) => (
            <div key={c.cle} className={`border border-black p-1 ${c.type === 'texte_long' ? 'min-h-14' : ''}`}>
              <span className="font-bold">{c.libelle} : </span>
              {c.type === 'choix' ? (
                <span className="inline-flex flex-wrap gap-4">{(c.options ?? []).map((o) => (
                  <span key={o.valeur}>{remise?.[c.cle] === o.valeur ? '☒' : '☐'} {o.libelle}</span>
                ))}</span>
              ) : c.type === 'case' ? (
                <span>{remise?.[c.cle] === true ? '☒' : '☐'} oui · Observation : {(c.observation && valeurRemise(c.observation)) || '……………………………………'}</span>
              ) : (valeurRemise(c.cle) || '……………………………………')}
            </div>
          ))}
        </section>
      )}

      {grille && (
        <table className="w-full border-collapse">
          <thead><tr>{grille.colonnes?.map((c) => (
            <th key={c.cle} className="border border-black bg-surface-2 px-1 py-1 text-left text-[10px] font-bold">{c.libelle}</th>
          ))}</tr></thead>
          <tbody>{lignes.map((x) => (
            <tr key={x.rang}>{grille.colonnes?.map((c) => (
              <td key={c.cle} className={`border border-black px-1 py-2 align-top text-[11px] ${c.type === 'texte' ? 'w-40' : ''}`}>
                {valeurCellule(c, x.rang, x.reference, x.l, !!generique)}
              </td>
            ))}</tr>
          ))}</tbody>
        </table>
      )}

      {generique && !generique.lignes.length && feuille.notePreremplissage && <p className="mt-1 text-[10px]">{feuille.notePreremplissage}</p>}

      {totaux.length > 0 && (
        <div className="mt-2 grid grid-cols-2 gap-3 text-[11px]">
          {totaux.map((c) => <div key={c.cle} className="border border-black p-1"><span className="font-bold">{c.libelle} : </span>{valeurTotal(c.cle) || '……………………'}</div>)}
        </div>
      )}

      {observations && (
        <div className="mt-3 h-16 border border-black p-1 text-[11px]">
          <p className="font-bold">{observations.libelle ?? 'Observations'}</p>
          <p>{f.note ?? ''}</p>
        </div>
      )}
      {consignes?.texte && <p className="mt-2 text-[10px]">{consignes.texte}</p>}

      <section className="mt-4 grid gap-4 text-[11px]" style={{ gridTemplateColumns: `repeat(${signatures.length}, minmax(0, 1fr))` }}>
        {signatures.map((c) => (
          <div key={c.role} className="h-20 border border-black p-1"><p className="font-bold">{c.libelle}</p><p>Nom, date, signature</p></div>
        ))}
      </section>

      <footer className="mt-3 flex justify-between border-t border-black pt-1 text-[9px]">
        <span>Réf. {f.numero} · {g?.code ?? ''} v{g?.version ?? ''} · {exemplaire}{f.imprime_le ? ` · imprimée le ${dateHeureFr(f.imprime_le)}` : ''}</span>
        <span>Feuille {rang} / {total}</span>
      </footer>
    </article>
  );
};
