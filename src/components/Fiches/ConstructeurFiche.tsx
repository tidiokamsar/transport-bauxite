import { useState } from 'react';
import { Panneau } from '../ui/Panneau';
import { TYPES_CHAMP_FICHE, deplacerChamp, optionsChamp, verifierDefinition, type ChampDefinitionFiche } from './definitionFiche';

const CHAMP = 'block w-full rounded-lg border border-bordure bg-surface px-3 py-2';
const BOUTON = 'rounded-lg border border-bordure bg-surface px-3 py-2 text-sm disabled:opacity-50';

const nouveauChamp = (): ChampDefinitionFiche => ({
  id: crypto.randomUUID(), libelle: '', type: 'texte', aide: '', section: '', obligatoire: false, options: '',
});

export function ConstructeurFiche() {
  const [nom, setNom] = useState('');
  const [champs, setChamps] = useState<ChampDefinitionFiche[]>([]);
  const [format, setFormat] = useState('ordinateur');
  const [verifier, setVerifier] = useState(false);
  const erreurs = verifier ? verifierDefinition(nom, champs) : [];
  const modifier = (id: string, modification: Partial<ChampDefinitionFiche>) =>
    setChamps((courants) => courants.map((champ) => champ.id === id ? { ...champ, ...modification } : champ));

  return <div className="grid gap-4 xl:grid-cols-2">
    <Panneau titre="Constructeur de fiches">
      <p className="mb-3 text-sm text-texte-3">Brouillon de session. Les modifications sont perdues à la fermeture de cette page.</p>
      <label>Nom de la fiche<input className={CHAMP} value={nom} onChange={(e) => setNom(e.target.value)} /></label>
      {champs.map((champ, index) => <fieldset key={champ.id} className="my-3 space-y-2 rounded-lg border border-bordure p-3">
        <legend>Question {index + 1}</legend>
        <label>Libellé<input className={CHAMP} value={champ.libelle} onChange={(e) => modifier(champ.id, { libelle: e.target.value })} /></label>
        <label>Type<select className={CHAMP} value={champ.type} onChange={(e) => modifier(champ.id, { type: e.target.value as ChampDefinitionFiche['type'], valeurDefaut: '' })}>
          {Object.entries(TYPES_CHAMP_FICHE).map(([type, libelle]) => <option key={type} value={type}>{libelle}</option>)}
        </select></label>
        <label>Section<input className={CHAMP} value={champ.section} onChange={(e) => modifier(champ.id, { section: e.target.value })} /></label>
        <label>Aide<input className={CHAMP} value={champ.aide} onChange={(e) => modifier(champ.id, { aide: e.target.value })} /></label>
        {champ.type === 'choix' && <label>Options, une par ligne<textarea className={CHAMP} value={champ.options} onChange={(e) => modifier(champ.id, { options: e.target.value })} /></label>}
        {champ.type !== 'booleen' && <label>Valeur par défaut<input className={CHAMP} value={champ.valeurDefaut ?? ''} onChange={(e) => modifier(champ.id, { valeurDefaut: e.target.value })} /></label>}
        <label className="flex gap-2"><input type="checkbox" checked={champ.obligatoire} onChange={(e) => modifier(champ.id, { obligatoire: e.target.checked })} /> Obligatoire</label>
        <div className="flex flex-wrap gap-2">
          <button type="button" className={BOUTON} disabled={index === 0} onClick={() => setChamps(deplacerChamp(champs, index, -1))}>Monter</button>
          <button type="button" className={BOUTON} disabled={index === champs.length - 1} onClick={() => setChamps(deplacerChamp(champs, index, 1))}>Descendre</button>
          <button type="button" className={BOUTON} onClick={() => setChamps([...champs.slice(0, index + 1), { ...champ, id: crypto.randomUUID() }, ...champs.slice(index + 1)])}>Dupliquer</button>
          <button type="button" className={BOUTON} onClick={() => setChamps(champs.filter((c) => c.id !== champ.id))}>Retirer du brouillon</button>
        </div>
      </fieldset>)}
      <div className="mt-3 flex flex-wrap gap-2">
        <button type="button" className={BOUTON} onClick={() => setChamps([...champs, nouveauChamp()])}>Ajouter une question</button>
        <button type="button" className={BOUTON} onClick={() => setVerifier(true)}>Vérifier le brouillon</button>
      </div>
      {verifier && <div role="status" className="mt-3">
        {erreurs.length ? <ul className="list-disc pl-5">{erreurs.map((e) => <li key={e}>{e}</li>)}</ul> : 'Brouillon valide pour l’aperçu.'}
      </div>}
    </Panneau>
    <Panneau titre="Aperçu">
      <label>Format<select className={CHAMP} value={format} onChange={(e) => setFormat(e.target.value)}>
        <option value="ordinateur">Ordinateur</option><option value="tablette">Tablette</option><option value="mobile">Mobile</option>
      </select></label>
      <div className={`mx-auto mt-4 space-y-3 ${format === 'mobile' ? 'max-w-xs' : format === 'tablette' ? 'max-w-lg' : ''}`}>
        <h3 className="text-lg font-bold">{nom.trim() || 'Fiche sans nom'}</h3>
        {champs.map((champ, index) => <div key={champ.id}>
          {champ.section.trim() && champ.section !== champs[index - 1]?.section && <h4 className="mb-2 font-semibold">{champ.section}</h4>}
          <label key={JSON.stringify([champ.type, champ.valeurDefaut])}>{champ.libelle.trim() || `Question ${index + 1}`}{champ.obligatoire && ' *'}
            {champ.type === 'paragraphe' ? <textarea className={CHAMP} defaultValue={champ.valeurDefaut} />
              : champ.type === 'choix' || champ.type === 'booleen' ? <select className={CHAMP} defaultValue={champ.valeurDefaut ?? ''}>
                <option value="">Sélectionner</option>
                {(champ.type === 'booleen' ? ['Oui', 'Non'] : optionsChamp(champ)).map((option) => <option key={option}>{option}</option>)}
              </select> : <input className={CHAMP} defaultValue={champ.valeurDefaut} type={champ.type === 'date' ? 'date' : champ.type === 'heure' ? 'time' : ['entier', 'decimal'].includes(champ.type) ? 'number' : 'text'} step={champ.type === 'decimal' ? 'any' : undefined} />}
          </label>
          {champ.aide && <p className="text-sm text-texte-3">{champ.aide}</p>}
        </div>)}
      </div>
    </Panneau>
  </div>;
}
