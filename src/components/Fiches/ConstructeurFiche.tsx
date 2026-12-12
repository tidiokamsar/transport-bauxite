import { useState } from 'react';
import { supabase } from '../../lib/supabase';
import { TexteErreur } from '../ui/Etats';
import { Panneau } from '../ui/Panneau';
import { TYPES_CHAMP_FICHE, champsVisibles, deplacerChamp, optionsChamp, typeAvecOptions, typeNumerique, verifierDefinition, type ChampDefinitionFiche } from './definitionFiche';

const CHAMP = 'block w-full rounded-lg border border-bordure bg-surface px-3 py-2';
const BOUTON = 'rounded-lg border border-bordure bg-surface px-3 py-2 text-sm disabled:opacity-50';

const nouveauChamp = (): ChampDefinitionFiche => ({
  id: crypto.randomUUID(), libelle: '', type: 'texte', aide: '', section: '', obligatoire: false, options: '',
});
const TYPES_ENTREE = { date: 'date', heure: 'time', dateHeure: 'datetime-local' } as const;
const MODELE_FKM: ChampDefinitionFiche[] = [
  { ...{ section: 'Voyage', aide: '', obligatoire: true, options: '' }, id: 'vehicle_id', libelle: 'Identifiant de l’engin', type: 'texte' },
  { ...{ section: 'Voyage', aide: '', obligatoire: true, options: '' }, id: 'trip_id', libelle: 'Identifiant du voyage', type: 'texte' },
  { ...{ section: 'Relevé', aide: '', obligatoire: true }, id: 'moment', libelle: 'Moment du relevé', type: 'choix', options: 'depart_charge\narrivee_depot\nfin_rotation' },
  { ...{ section: 'Relevé', aide: '', obligatoire: true, options: '' }, id: 'valeur_km', libelle: 'Compteur kilométrique', type: 'kilometres' },
  { ...{ section: 'Relevé', aide: '', obligatoire: true, options: '' }, id: 'quand', libelle: 'Date et heure du relevé', type: 'dateHeure' },
];

interface Definition {
  code: string;
  version: number;
  revision: string;
  nom: string;
  champs: ChampDefinitionFiche[];
}

export function ConstructeurFiche() {
  const [code, setCode] = useState('');
  const [revision, setRevision] = useState<string | null>(null);
  const [contenuEnregistre, setContenuEnregistre] = useState('');
  const [versions, setVersions] = useState<Definition[]>([]);
  const [version, setVersion] = useState('');
  const [reponses, setReponses] = useState<Record<string, string>>({});
  const [occupation, setOccupation] = useState(false);
  const [message, setMessage] = useState('');
  const [erreur, setErreur] = useState('');
  const [nom, setNom] = useState('');
  const [champs, setChamps] = useState<ChampDefinitionFiche[]>([]);
  const [format, setFormat] = useState('ordinateur');
  const [verifier, setVerifier] = useState(false);
  const erreurs = verifier ? verifierDefinition(nom, champs) : [];
  const modifier = (id: string, modification: Partial<ChampDefinitionFiche>) =>
    setChamps((courants) => courants.map((champ) => champ.id === id ? { ...champ, ...modification } : champ));
  const codeNormalise = code.trim().toUpperCase();
  const codeValide = /^[A-Z][A-Z0-9_-]{1,39}$/.test(codeNormalise);
  const contenu = JSON.stringify([nom, champs]);

  const charger = async () => {
    setOccupation(true);
    setErreur('');
    setMessage('');
    try {
      const r = await supabase.from('definitions_fiches').select('code, version, revision, nom, champs')
        .eq('code', codeNormalise).order('version', { ascending: false });
      if (r.error) throw r.error;
      const lignes = (r.data ?? []) as Definition[];
      const brouillon = lignes.find((ligne) => ligne.version === 0);
      const publiees = lignes.filter((ligne) => ligne.version > 0);
      const source = brouillon ?? publiees[0];
      setRevision(brouillon?.revision ?? null);
      setContenuEnregistre(brouillon ? JSON.stringify([brouillon.nom, brouillon.champs]) : '');
      setVersions(publiees);
      setVersion('');
      setReponses({});
      setNom(source?.nom ?? '');
      setChamps(source?.champs ?? []);
      setMessage(brouillon ? 'Brouillon rouvert.' : source ? 'Dernière version copiée dans l’éditeur.' : 'Nouveau code de fiche.');
    } catch (cause) {
      setErreur((cause as { message: string }).message);
    } finally {
      setOccupation(false);
    }
  };

  const enregistrer = async (publier: boolean) => {
    setOccupation(true);
    setErreur('');
    setMessage('');
    try {
      const r = await supabase.rpc('enregistrer_definition_fiche', {
        p_code: codeNormalise, p_nom: nom, p_champs: champs, p_revision: revision, p_publier: publier,
      });
      if (r.error) throw r.error;
      const ligne = r.data as Definition;
      setRevision(publier ? null : ligne.revision);
      setContenuEnregistre(publier ? '' : contenu);
      if (publier) setVersions((courantes) => [ligne, ...courantes]);
      setMessage(publier ? `Version ${ligne.version} publiée dans le constructeur.` : 'Brouillon enregistré.');
    } catch (cause) {
      setErreur((cause as { message: string }).message);
    } finally {
      setOccupation(false);
    }
  };

  const historique = versions.find((ligne) => String(ligne.version) === version);
  const apercu = champsVisibles(historique?.champs ?? champs, reponses);

  return <div className="grid gap-4 xl:grid-cols-2">
    <Panneau titre="Constructeur de fiches">
      <p className="mb-3 text-sm text-texte-3">La publication conserve une version du formulaire. Son raccordement à un registre métier est une étape distincte.</p>
      <fieldset disabled={occupation} className="space-y-3">
      <label>Code de la fiche<input maxLength={40} className={CHAMP} value={code} onChange={(e) => {
        setCode(e.target.value); setRevision(null); setContenuEnregistre(''); setVersions([]); setVersion(''); setMessage(''); setErreur('');
      }} /></label>
      <div className="flex flex-wrap gap-2">
        {!nom && champs.length === 0 && !revision && <button type="button" className={BOUTON} onClick={() => {
          setCode('FKM-VOYAGE'); setNom('Relevé kilométrique de voyage'); setChamps(MODELE_FKM);
          setVersions([]); setVersion(''); setMessage(''); setErreur(''); setReponses({});
        }}>Charger le modèle kilométrique</button>}
        <button type="button" className={BOUTON} disabled={!codeValide} onClick={charger}>Rouvrir par code</button>
        <button type="button" className={BOUTON} disabled={!codeValide} onClick={() => enregistrer(false)}>Enregistrer le brouillon</button>
        <button type="button" className={BOUTON} disabled={!revision || !codeValide || contenu !== contenuEnregistre || verifierDefinition(nom, champs).length > 0}
          onClick={() => enregistrer(true)}>Publier la version enregistrée</button>
      </div>
      {erreur && <p role="alert"><TexteErreur>{erreur}</TexteErreur></p>}
      {message && <p role="status">{message}</p>}
      <label>Nom de la fiche<input className={CHAMP} value={nom} onChange={(e) => setNom(e.target.value)} /></label>
      {champs.map((champ, index) => <fieldset key={champ.id} className="my-3 space-y-2 rounded-lg border border-bordure p-3">
        <legend>Question {index + 1}</legend>
        <label>Libellé<input className={CHAMP} value={champ.libelle} onChange={(e) => modifier(champ.id, { libelle: e.target.value })} /></label>
        <label>Type<select className={CHAMP} value={champ.type} onChange={(e) => modifier(champ.id, { type: e.target.value as ChampDefinitionFiche['type'], valeurDefaut: '' })}>
          {Object.entries(TYPES_CHAMP_FICHE).map(([type, libelle]) => <option key={type} value={type}>{libelle}</option>)}
        </select></label>
        <label>Section<input className={CHAMP} value={champ.section} onChange={(e) => modifier(champ.id, { section: e.target.value })} /></label>
        <label>Aide<input className={CHAMP} value={champ.aide} onChange={(e) => modifier(champ.id, { aide: e.target.value })} /></label>
        {typeAvecOptions(champ.type) && <label>Options, une par ligne<textarea className={CHAMP} value={champ.options} onChange={(e) => modifier(champ.id, { options: e.target.value })} /></label>}
        {!['booleen', 'photo', 'document', 'multiple', 'cases'].includes(champ.type) && <label>Valeur par défaut<input className={CHAMP} value={champ.valeurDefaut ?? ''} onChange={(e) => modifier(champ.id, { valeurDefaut: e.target.value })} /></label>}
        <label className="flex gap-2"><input type="checkbox" checked={champ.obligatoire} onChange={(e) => modifier(champ.id, { obligatoire: e.target.checked })} /> Obligatoire</label>
        {(index > 0 || champ.afficherSi) && <label>Afficher selon la réponse à<select className={CHAMP} value={champ.afficherSi?.source ?? ''}
          onChange={(e) => modifier(champ.id, { afficherSi: e.target.value ? { source: e.target.value, valeur: '' } : undefined })}>
          <option value="">Toujours afficher</option>
          {champs.slice(0, index).map((c, i) => <option key={c.id} value={c.id}>{c.libelle || `Question ${i + 1}`}</option>)}
        </select></label>}
        {champ.afficherSi && <label>Comparaison<select className={CHAMP} value={champ.afficherSi.operateur ?? 'egal'}
          onChange={(e) => modifier(champ.id, { afficherSi: { ...champ.afficherSi!, operateur: e.target.value as 'egal' | 'superieur' | 'renseigne' } })}>
          <option value="egal">Égale à</option>
          <option value="superieur">Supérieure à</option>
          <option value="renseigne">Est renseignée</option>
        </select></label>}
        {champ.afficherSi && champ.afficherSi.operateur !== 'renseigne' && <label>Valeur de comparaison<input className={CHAMP} value={champ.afficherSi.valeur}
          onChange={(e) => modifier(champ.id, { afficherSi: { ...champ.afficherSi!, valeur: e.target.value } })} /></label>}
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
      </fieldset>
    </Panneau>
    <Panneau titre="Aperçu">
      {versions.length > 0 && <label>Version affichée<select className={CHAMP} value={version} onChange={(e) => { setVersion(e.target.value); setReponses({}); }}>
        <option value="">Brouillon courant</option>
        {versions.map((ligne) => <option key={ligne.version} value={ligne.version}>Version {ligne.version}</option>)}
      </select></label>}
      <label>Format<select className={CHAMP} value={format} onChange={(e) => setFormat(e.target.value)}>
        <option value="ordinateur">Ordinateur</option><option value="tablette">Tablette</option><option value="mobile">Mobile</option>
      </select></label>
      <div className={`mx-auto mt-4 space-y-3 ${format === 'mobile' ? 'max-w-xs' : format === 'tablette' ? 'max-w-lg' : ''}`}>
        <h3 className="text-lg font-bold">{(historique?.nom ?? nom).trim() || 'Fiche sans nom'}</h3>
        {apercu.map((champ, index) => <div key={champ.id}>
          {champ.section.trim() && champ.section !== apercu[index - 1]?.section && <h4 className="mb-2 font-semibold">{champ.section}</h4>}
          {champ.type === 'radio' || champ.type === 'cases' ? (
            <fieldset className="space-y-1">
              <legend>{champ.libelle.trim() || `Question ${index + 1}`}{champ.obligatoire && ' *'}</legend>
              {optionsChamp(champ).map((option) => {
                const radio = champ.type === 'radio';
                const selection = (reponses[champ.id] ?? champ.valeurDefaut ?? '').split('\n');
                return <label key={option} className="flex items-center gap-2">
                  <input type={radio ? 'radio' : 'checkbox'} name={champ.id} value={option}
                    checked={selection.includes(option)} onChange={(e) => {
                      const coche = e.currentTarget.checked;
                      setReponses((courantes) => {
                        const valeurs = (courantes[champ.id] ?? champ.valeurDefaut ?? '').split('\n');
                        const valeur = radio ? option : optionsChamp(champ)
                          .filter((choix) => choix === option ? coche : valeurs.includes(choix)).join('\n');
                        return { ...courantes, [champ.id]: valeur };
                      });
                    }} />
                  {option}
                </label>;
              })}
            </fieldset>
          ) : <label key={JSON.stringify([champ.type, champ.valeurDefaut])} onChange={(e) => {
            const champSaisi = e.target as HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement;
            const valeur = champSaisi instanceof HTMLSelectElement && champSaisi.multiple
              ? [...champSaisi.selectedOptions].map((option) => option.value).join('\n') : champSaisi.value;
            setReponses((courantes) => ({ ...courantes, [champ.id]: valeur }));
          }}>{champ.libelle.trim() || `Question ${index + 1}`}{champ.obligatoire && ' *'}
            {champ.type === 'paragraphe' ? <textarea className={CHAMP} defaultValue={champ.valeurDefaut} />
              : champ.type === 'multiple' ? <select className={CHAMP} multiple>
                {optionsChamp(champ).map((option) => <option key={option}>{option}</option>)}
              </select>
              : champ.type === 'photo' || champ.type === 'document' ? <input className={CHAMP} type="file" accept={champ.type === 'photo' ? 'image/*' : undefined} />
              : typeAvecOptions(champ.type) || champ.type === 'booleen' ? <select className={CHAMP} defaultValue={champ.valeurDefaut ?? ''}>
                <option value="">Sélectionner</option>
                {(champ.type === 'booleen' ? ['Oui', 'Non'] : optionsChamp(champ)).map((option) => <option key={option}>{option}</option>)}
              </select> : <input className={CHAMP} defaultValue={champ.valeurDefaut}
                type={typeNumerique(champ.type) ? 'number' : TYPES_ENTREE[champ.type as keyof typeof TYPES_ENTREE] ?? 'text'}
                min={['kilometres', 'heures'].includes(champ.type) ? 0 : undefined}
                step={typeNumerique(champ.type) && champ.type !== 'entier' ? 'any' : undefined} />}
          </label>}
          {champ.aide && <p className="text-sm text-texte-3">{champ.aide}</p>}
        </div>)}
      </div>
    </Panneau>
  </div>;
}
