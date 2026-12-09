import { useEffect, useMemo, useState } from 'react';
import { Download } from 'lucide-react';
import { PeseeRelevesCbg } from './PeseeRelevesCbg';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { adresseCanonique } from '../ui/routeur';
import { CarteIndicateur } from '../ui/CarteIndicateur';
import { Fenetre } from '../ui/Fenetre';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { CLASSES } from './pesee';
import { CHAMP, nombre, type ContextePesee } from './peseeContexte';
import { etatLigne, indicateursPesee, lendemain, libelleEtat, moisDe, type LignePesee } from './peseeEnsemble';

// R7-1 (PLAN_DE_CONTINUITE section 9) : vue d'ensemble de la pesee CBG. Lecture
// seule de la derniere passe de rapprochement de chaque releve, sur une periode
// (mois civil par defaut) ; chaque indicateur dit sa periode, sa source et son
// heure (CDC 8). Le ticket CBG fait foi, la saisie KOGON est un controle.

const SOURCE = 'Relevés officiels CBG importés, dernière passe de rapprochement (v_rapprochements_pesee_courants)';
const TAILLE_PAGE = 500;
const ETATS = { conforme: 'Conformes', a_traiter: 'À traiter', fiche_seule: 'Fiche KOGON sans ticket' } as const;
const dateCourte = (d: string | null) => (d ? new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR') : '—');
const teinteLigne = (l: LignePesee) => {
  const cle = l.classes.find((c) => c !== 'concordant') ?? 'concordant';
  return CLASSES[cle]?.teinte ?? 'gris';
};

export function PeseeVueEnsemble({ ctx, onRapproche }: { ctx: ContextePesee; onRapproche: (releveId: string) => void }) {
  const [periode, setPeriode] = useState(() => moisDe(new Date()));
  const [lignes, setLignes] = useState<LignePesee[] | null>(null);
  const [annules, setAnnules] = useState<Set<string>>(new Set());
  const [luLe, setLuLe] = useState<Date | null>(null);
  const [erreur, setErreur] = useState('');
  const [recherche, setRecherche] = useState('');
  const [etat, setEtat] = useState('');
  const [maximum, setMaximum] = useState(20);
  const [detail, setDetail] = useState<LignePesee | null>(null);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    let actif = true;
    setLignes(null);
    setErreur('');
    void (async () => {
      // Seuls les releves annules servent (leurs lignes sont ecartees) : lecture bornee.
      const releves = await supabase.from('releves_cbg').select('id, statut').eq('statut', 'annule');
      if (!actif) return;
      if (releves.error) { setErreur(releves.error.message); return; }
      setAnnules(new Set((releves.data ?? []).filter((r) => r.statut === 'annule').map((r) => r.id as string)));
      const resultat: LignePesee[] = [];
      for (let debut = 0; ; debut += TAILLE_PAGE) {
        const { data, error } = await supabase.from('v_rapprochements_pesee_courants')
          .select('id,ticket,date_cbg,immatriculation_cbg,releve_id,trip_id,net_cbg,net_kogon,ecart_t,classes')
          // Ligne d'un releve CBG : date CBG dans la periode. Fiche KOGON sans ticket
          // (fiche_sans_ticket, date CBG vide) : jour de la pesee KOGON dans la periode.
          .or(`and(date_cbg.gte.${periode.du},date_cbg.lte.${periode.au}),and(date_cbg.is.null,heure_kogon.gte.${periode.du},heure_kogon.lt.${lendemain(periode.au)})`)
          .order('date_cbg', { ascending: false, nullsFirst: false }).order('heure_kogon', { ascending: false }).order('id')
          .range(debut, debut + TAILLE_PAGE - 1);
        if (!actif) return;
        if (error) { setErreur(error.message); return; }
        resultat.push(...((data ?? []) as LignePesee[]));
        if ((data?.length ?? 0) < TAILLE_PAGE) break;
      }
      setLignes(resultat);
      setLuLe(new Date());
    })();
    return () => { actif = false; };
  }, [periode, version]);

  const rotations = useMemo(() => new Map(ctx.voyages.map((v) => [v.id, v.reference])), [ctx.voyages]);
  const rotation = (l: LignePesee) => (l.trip_id ? rotations.get(l.trip_id) ?? 'Rotation hors liste' : '—');
  const courantes = (lignes ?? []).filter((l) => !annules.has(l.releve_id));
  const filtre = recherche.trim().toLocaleLowerCase();
  const visibles = courantes.filter((l) => (!etat || etatLigne(l) === etat)
    && (!filtre || [l.ticket, l.immatriculation_cbg, rotation(l)].join(' ').toLocaleLowerCase().includes(filtre)));
  const ind = indicateursPesee(visibles);
  const libellePeriode = `du ${dateCourte(periode.du)} au ${dateCourte(periode.au)}`;
  const aTraiter = visibles.filter((l) => etatLigne(l) !== 'conforme');
  const carte = { periode: libellePeriode, source: SOURCE, heure: luLe };

  return <section aria-label="Vue d’ensemble de la pesée" className="space-y-4">
    <div className="flex flex-wrap items-end gap-3">
      <label className="text-sm text-texte-2">Du<input type="date" value={periode.du} max={periode.au}
        onChange={(e) => e.target.value && setPeriode((p) => ({ ...p, du: e.target.value }))} className={CHAMP} /></label>
      <label className="text-sm text-texte-2">Au<input type="date" value={periode.au} min={periode.du}
        onChange={(e) => e.target.value && setPeriode((p) => ({ ...p, au: e.target.value }))} className={CHAMP} /></label>
      <p className="text-xs text-texte-3">Les indicateurs et la liste couvrent la période et les filtres choisis.</p>
    </div>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {!lignes && !erreur && <p role="status" className="text-sm text-texte-3">Chargement des pesées…</p>}
    {lignes && <>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <CarteIndicateur testId="pesee-tickets" libelle="Tickets CBG rapprochés" valeur={ind.tickets} fiabilite="officiel" {...carte}
          detail="Tickets distincts des relevés non annulés : un ticket en double compte une fois." />
        <CarteIndicateur testId="pesee-tonnage" libelle="Tonnage net officiel" valeur={ind.tonnage === null ? null : nombre(ind.tonnage, '')} unite="t" fiabilite="officiel" {...carte}
          detail="Somme des nets CBG, sans doublon de ticket. La saisie KOGON n'y entre pas." />
        <CarteIndicateur testId="pesee-conformes" libelle="Rapprochements conformes" valeur={ind.conformes} fiabilite="calcule" accent="succes" {...carte}
          detail="Lignes dont toutes les classes du rapprochement sont « Concordant »." />
        <CarteIndicateur testId="pesee-a-traiter" libelle="Écarts à traiter" valeur={ind.aTraiter} fiabilite="calcule" accent={ind.aTraiter ? 'attention' : 'aucun'} {...carte}
          detail="Écart de poids, ticket en double, sans fiche, rotation non retrouvée, données incomplètes…" vers={adresseCanonique('#/tickets-cbg/anomalies')} />
      </div>
      <div className="grid gap-4 xl:grid-cols-[minmax(0,1.8fr)_minmax(300px,.85fr)]">
        <Panneau titre="Dernières pesées rapprochées">
          <div className="mb-3 flex flex-wrap items-center gap-2">
            <input aria-label="Rechercher un ticket, un camion ou une rotation" placeholder="Ticket, camion, rotation…" value={recherche}
              onChange={(e) => { setRecherche(e.target.value); setMaximum(20); }} className={`${CHAMP} max-w-xs`} />
            <select aria-label="État du rapprochement" value={etat} onChange={(e) => { setEtat(e.target.value); setMaximum(20); }} className={`${CHAMP} max-w-[14rem]`}>
              <option value="">Tous les états</option>
              {Object.entries(ETATS).map(([v, t]) => <option key={v} value={v}>{t}</option>)}
            </select>
            <button type="button" disabled={!visibles.length} onClick={() => exportToCSV(visibles.map((l) => ({
              ticket: l.ticket, date_cbg: l.date_cbg, camion: l.immatriculation_cbg, rotation: rotation(l), net_cbg_t: l.net_cbg,
              net_kogon_t: l.net_kogon, ecart_t: l.ecart_t, etat: libelleEtat(l),
            })), 'pesees-cbg')}
              className="ml-auto flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm text-texte-2 disabled:opacity-50">
              <Download className="h-4 w-4" aria-hidden="true" /> Exporter la liste</button>
          </div>
          {visibles.length === 0 ? <SansDonnees message="Aucune pesée sur la période et les filtres choisis" /> :
            <div className="overflow-x-auto"><table className="w-full whitespace-nowrap text-left text-sm">
              <thead className="bg-surface-2 text-xs uppercase text-texte-3"><tr>
                {['Ticket CBG / date', 'Camion / rotation', 'Net CBG (t)', 'Net KOGON (t)', 'Écart (t)', 'État', ''].map((h) =>
                  <th key={h} scope="col" className="p-2 font-semibold">{h}</th>)}
              </tr></thead>
              <tbody>{visibles.slice(0, maximum).map((l) => <tr key={l.id} className="border-t border-bordure">
                <td className="p-2 font-semibold text-texte">{l.ticket ?? '—'}<div className="text-xs font-normal text-texte-3">{dateCourte(l.date_cbg)}</div></td>
                <td className="p-2 text-texte-2">{l.immatriculation_cbg ?? '—'}<div className="text-xs text-texte-3">{rotation(l)}</div></td>
                <td className="p-2 tabular-nums">{nombre(l.net_cbg, '')}</td>
                <td className="p-2 tabular-nums text-texte-3">{nombre(l.net_kogon, '')}</td>
                <td className="p-2 tabular-nums">{nombre(l.ecart_t, '')}</td>
                <td className="p-2"><Puce teinte={teinteLigne(l)}>{libelleEtat(l)}</Puce></td>
                <td className="p-2"><button type="button" onClick={() => setDetail(l)} aria-label={`Ouvrir le dossier de pesée ${l.ticket ?? ''}`.trim()} className="text-lien underline">Dossier</button></td>
              </tr>)}</tbody>
            </table></div>}
          {visibles.length > maximum && <button type="button" onClick={() => setMaximum(maximum + 20)} className="mt-2 text-sm text-lien underline">
            Afficher 20 lignes de plus ({visibles.length - maximum} restantes)</button>}
        </Panneau>
        <div className="space-y-4">
          {ctx.peutEcrire && <PeseeRelevesCbg ctx={ctx} importSeul onRapproche={onRapproche} onImporte={() => setVersion((v) => v + 1)} />}
          <Panneau titre="Points nécessitant une action">
            {aTraiter.length === 0 ? <p className="text-sm text-texte-3">Aucune ligne à traiter dans la sélection.</p> : <>
              <p className="mb-2 text-sm text-texte-2">{aTraiter.length} ligne(s) à traiter dans la sélection.</p>
              <ul className="divide-y divide-bordure text-sm">{aTraiter.slice(0, 3).map((l) => <li key={l.id} className="py-2">
                <Puce teinte={teinteLigne(l)}>{libelleEtat(l)}</Puce>
                <p className="mt-1 text-xs text-texte-3">{l.ticket ?? 'Ticket non renseigné'} · {l.immatriculation_cbg ?? 'Camion non renseigné'} · {rotation(l)}</p>
              </li>)}</ul></>}
            <a href={adresseCanonique('#/tickets-cbg/anomalies')} className="mt-2 inline-block text-sm font-semibold text-lien underline">Examiner les anomalies</a>
          </Panneau>
        </div>
      </div>
    </>}
    {detail && <Fenetre titre={`Dossier de pesée ${detail.ticket ?? ''}`.trim()} sousTitre="Le net CBG fait foi ; la saisie KOGON sert de contrôle."
      onFermer={() => setDetail(null)}
      pied={<a href={adresseCanonique(`#/tickets-cbg/pieces?releve=${encodeURIComponent(detail.releve_id)}`)} className="text-sm text-lien underline">Pièces du relevé</a>}>
      <dl className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        {([
          ['Ticket CBG', detail.ticket ?? '—'], ['Date CBG', dateCourte(detail.date_cbg)],
          ['Camion', detail.immatriculation_cbg ?? '—'], ['Rotation', rotation(detail)],
          ['Net officiel CBG', nombre(detail.net_cbg)], ['Net relevé par KOGON', nombre(detail.net_kogon)],
          ['Écart calculé', nombre(detail.ecart_t)], ['Classes', detail.classes.map((c) => CLASSES[c]?.libelle ?? c).join(', ')],
        ] as const).map(([t, v]) => <div key={t} className="rounded-lg border border-bordure p-3">
          <dt className="text-xs text-texte-3">{t}</dt><dd className="mt-1 font-semibold text-texte">{v}</dd></div>)}
      </dl>
    </Fenetre>}
  </section>;
}
