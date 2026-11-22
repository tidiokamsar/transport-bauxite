import { CodeBarres } from './CodeBarres';
import { dateFr, dateHeureFr, grilleDe, heureEtape, isoVersHeure, sectionDe, type ColonneGabarit, type Feuille, type LigneSaisie } from './socle';

// Feuille A4 d'une fiche (D-138) : SEUL rendu papier des fiches. Tout vient
// du gabarit unique (fiche_gabarit) et de fiche_feuille : memes cases, meme
// ordre, memes libelles que l'ecran de saisie. Lignes prevues = voyages du
// camion connus de SIGTB ; des lignes libres restent pour les imprevus. Une
// copie (reimpression) porte les valeurs deja saisies.

const ENTETE: Record<string, string> = {
  fiche: 'Fiche', date: 'Date', site: 'Site', poste: 'Poste', engin: 'Camion ou engin', chauffeur: 'Chauffeur', agent: 'Agent destinataire',
};

const valeurEntete = (f: Feuille['fiche'], champ: string): string => {
  switch (champ) {
    case 'fiche': return f.numero;
    case 'date': return dateFr(f.date_fiche);
    case 'site': return f.site ?? '';
    case 'poste': return [f.shift && `Shift ${f.shift}`, f.poste_date && `poste du ${dateFr(f.poste_date)}`].filter(Boolean).join(' · ');
    case 'engin': return f.engin ?? '';
    case 'chauffeur': return f.chauffeur ?? '';
    case 'agent': return f.agent ?? '';
    default: return '';
  }
};

const valeurCellule = (c: ColonneGabarit, rang: number, reference: string, l: LigneSaisie | undefined): string => {
  if (c.type === 'rang') return String(rang);
  if (c.type === 'voyage') return l?.reference ?? reference;
  if (!l) return '';
  if (c.type === 'heure') return isoVersHeure(heureEtape(l, c.cle));
  const v = (l as unknown as Record<string, unknown>)[c.cle];
  return v === null || v === undefined ? '' : String(v);
};

export const FeuilleFiche = ({ feuille, rang, total }: { feuille: Feuille; rang: number; total: number }) => {
  const { fiche: f, gabarit: g, societe: s } = feuille;
  const grille = grilleDe(g);
  const entete = sectionDe(g, 'entete')?.champs ?? ['fiche', 'date', 'site'];
  const observations = sectionDe(g, 'observations');
  const consignes = sectionDe(g, 'consignes');
  const signatures = sectionDe(g, 'signatures')?.cases ?? [{ role: 'agent', libelle: 'Agent' }, { role: 'chef', libelle: 'Visa du chef' }];
  const paysage = g?.orientation === 'paysage';
  const exemplaire = f.nb_impressions <= 1 ? 'Original' : `Copie n° ${f.nb_impressions - 1}`;
  // Lignes : saisies (copie), sinon prevues ; puis lignes libres.
  const lignes: { rang: number; reference: string; l?: LigneSaisie }[] = feuille.lignes.length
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

      {grille && (
        <table className="w-full border-collapse">
          <thead><tr>{grille.colonnes?.map((c) => (
            <th key={c.cle} className="border border-black bg-stone-100 px-1 py-1 text-left text-[10px] font-bold">{c.libelle}</th>
          ))}</tr></thead>
          <tbody>{lignes.map((x) => (
            <tr key={x.rang}>{grille.colonnes?.map((c) => (
              <td key={c.cle} className={`border border-black px-1 py-2 align-top text-[11px] ${c.type === 'texte' ? 'w-40' : ''}`}>
                {valeurCellule(c, x.rang, x.reference, x.l)}
              </td>
            ))}</tr>
          ))}</tbody>
        </table>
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
