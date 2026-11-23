import { useEffect, useMemo, useState } from 'react';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { routeListe } from '../ui/routeur';
import { supabase } from '../../lib/supabase';

// Comite de contrat en pleine page (lot T4 restes : PageFormulaire et garde
// des changements non enregistres ; /finance/comites/nouveau et
// /finance/comites/<id>/modifier). Ecriture par definir_comite (D-031) ; un
// comite deja tenu ou annule exige un motif, conserve au journal du contrat
// (D-195 proposee), saisi dans la page et non plus par window.prompt.

export interface Comite {
  id: string; contrat_id: string; date_comite: string; objet: string; ordre_du_jour: string | null;
  participants: string | null; proces_verbal: string | null; statut: 'prevu' | 'tenu' | 'annule';
}

type Saisie = Pick<Comite, 'contrat_id' | 'date_comite' | 'objet' | 'statut'> & { ordre_du_jour: string; participants: string; proces_verbal: string };

export const PageComite = ({ comite, contrats, chargement, erreurChargement }: {
  comite?: Comite;
  contrats: { id: string; reference: string; contrepartie: string }[];
  chargement?: boolean;
  erreurChargement?: string;
}) => {
  const origine = useMemo<Saisie>(() => ({
    contrat_id: comite?.contrat_id ?? contrats[0]?.id ?? '',
    date_comite: comite?.date_comite ?? new Date().toISOString().slice(0, 10),
    objet: comite?.objet ?? '',
    statut: comite?.statut ?? 'prevu',
    ordre_du_jour: comite?.ordre_du_jour ?? '',
    participants: comite?.participants ?? '',
    proces_verbal: comite?.proces_verbal ?? '',
  }), [comite, contrats]);
  const [s, setS] = useState<Saisie>(origine);
  const [motif, setMotif] = useState('');
  useEffect(() => { setS(origine); }, [origine]);
  const maj = (partiel: Partial<Saisie>) => setS((x) => ({ ...x, ...partiel }));

  const motifExige = Boolean(comite && comite.statut !== 'prevu');
  const modifie = JSON.stringify(s) !== JSON.stringify(origine) || motif.trim() !== '';
  const erreurs: string[] = [];
  if (!s.contrat_id) erreurs.push('Contrat obligatoire.');
  if (!s.date_comite) erreurs.push('Date obligatoire.');
  if (!s.objet.trim()) erreurs.push('Objet obligatoire.');
  if (motifExige && !motif.trim()) erreurs.push('Motif obligatoire : comité déjà tenu ou annulé.');

  const enregistrer = async (): Promise<{ erreur: string } | { vers: string }> => {
    const ligne = {
      contrat_id: s.contrat_id, date_comite: s.date_comite, objet: s.objet.trim(),
      ordre_du_jour: s.ordre_du_jour || null, participants: s.participants || null,
      proces_verbal: s.proces_verbal || null, statut: s.statut,
    };
    const { error } = await supabase.rpc('definir_comite', { p_id: comite?.id ?? null, p_donnees: ligne, p_motif: motifExige ? motif.trim() : null });
    return error ? { erreur: error.message } : { vers: routeListe('comites') };
  };

  return (
    <PageFormulaire vue="comites" module="Comités de contrat" titre={comite ? 'Modifier le comité' : 'Nouveau comité'}
      modifie={modifie} erreurs={erreurs} onSoumettre={enregistrer} libelleSoumettre="Enregistrer"
      chargement={chargement} erreurChargement={erreurChargement}>
      <SectionFormulaire titre="Comité">
        <ChampPage libelle="Contrat *">
          <select value={s.contrat_id} onChange={(e) => maj({ contrat_id: e.target.value })} className={CHAMP_FENETRE}>
            {contrats.map((c) => <option key={c.id} value={c.id}>{c.reference} · {c.contrepartie}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Date *"><input type="date" value={s.date_comite} onChange={(e) => maj({ date_comite: e.target.value })} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Objet *" className="sm:col-span-2"><input value={s.objet} onChange={(e) => maj({ objet: e.target.value })} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Statut">
          <select value={s.statut} onChange={(e) => maj({ statut: e.target.value as Comite['statut'] })} className={CHAMP_FENETRE}>
            <option value="prevu">Prévu</option><option value="tenu">Tenu</option><option value="annule">Annulé</option>
          </select>
        </ChampPage>
        <ChampPage libelle="Participants"><input value={s.participants} onChange={(e) => maj({ participants: e.target.value })} className={CHAMP_FENETRE} /></ChampPage>
      </SectionFormulaire>
      <SectionFormulaire titre="Contenu">
        <ChampPage libelle="Ordre du jour" className="sm:col-span-2"><textarea rows={3} value={s.ordre_du_jour} onChange={(e) => maj({ ordre_du_jour: e.target.value })} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Procès-verbal" className="sm:col-span-2"><textarea rows={4} value={s.proces_verbal} onChange={(e) => maj({ proces_verbal: e.target.value })} className={CHAMP_FENETRE} /></ChampPage>
        {motifExige && (
          <ChampPage libelle="Motif de la modification *" className="sm:col-span-2" aide="Comité déjà tenu ou annulé : le motif est conservé au journal du contrat.">
            <textarea rows={2} value={motif} onChange={(e) => setMotif(e.target.value)} className={CHAMP_FENETRE} />
          </ChampPage>
        )}
      </SectionFormulaire>
    </PageFormulaire>
  );
};
