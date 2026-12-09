import { useEffect, useRef, useState, type FormEvent } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Bandeau } from '../ui/Etats';
import { BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, CHAMP_FENETRE } from '../ui/Fenetre';
import { FilAriane } from '../ui/PageDetail';
import { ChampPage } from '../ui/PageFormulaire';
import { SansDonnees } from '../ui/Panneau';
import { arianeModule } from '../ui/pages';
import { naviguer, poserAnnonce, routeDetail, routeListe } from '../ui/routeur';
import { VUE_APPAREILS, identifiantTerminalValide } from './appareils';
import { TitreModule } from '../ui/TitreModule';

// Enregistrement d'un boitier GPS ou d'un traceur relie par une passerelle
// (Traccar, R5, D-282) : il ne saisit pas de code d'invitation. Le
// gestionnaire de flotte l'enregistre avec l'identifiant declare dans
// Traccar ; le serveur (gps_enregistrer_terminal) le cree en attente, sans
// jeton, et journalise. Il devient actif a son association a un camion
// (action « Associer » de sa fiche) ; avant, ses messages sont refuses et
// restent au journal brut des passerelles.

interface Site { id: string; name: string }

export const EnregistrementTerminal = () => {
  const { hasPermission } = useAuth();
  const [sites, setSites] = useState<Site[] | null>(null);
  const [identifiant, setIdentifiant] = useState('');
  const [type, setType] = useState('boitier_gps');
  const [site, setSite] = useState('');
  const [modele, setModele] = useState('');
  const [serie, setSerie] = useState('');
  const [motif, setMotif] = useState('');
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);
  const verrou = useRef(false);

  useEffect(() => {
    // Contre-verification R5 (constat 6) : un echec de lecture des sites est affiche.
    supabase.from('sites').select('id, name').eq('is_active', true).order('name').then(({ data, error }) => {
      if (error) setErreur(`Sites illisibles : ${error.message}`);
      setSites((data as Site[] | null) ?? []);
    });
  }, []);

  const pret = identifiantTerminalValide(identifiant) && site !== '' && motif.trim().length >= 3;

  const enregistrer = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (verrou.current || !pret) return;
    verrou.current = true;
    setEnCours(true);
    setErreur('');
    try {
      const { data, error } = await supabase.rpc('gps_enregistrer_terminal', {
        p_identifiant: identifiant.trim(), p_type: type, p_site: site, p_motif: motif.trim(),
        p_modele: modele.trim() || null, p_numero_serie: serie.trim() || null,
      });
      if (error) { setErreur(`Enregistrement refusé par le serveur : ${error.message}`); return; }
      poserAnnonce(`Terminal ${identifiant.trim()} enregistré, en attente : associez-le à son camion pour que ses positions soient acceptées.`);
      naviguer(routeDetail(VUE_APPAREILS, String(data)));
    } finally {
      verrou.current = false;
      setEnCours(false);
    }
  };

  const contenu = () => {
    if (!hasPermission('vehicles', 'edit')) {
      return <SansDonnees message="Action impossible" detail="Droit d'écriture sur la flotte requis (administrateur ou chef de parc)." />;
    }
    return (
      <form aria-label="Enregistrer un terminal relié par Traccar" onSubmit={enregistrer} aria-busy={enCours || undefined}
        className="space-y-4 rounded-2xl border border-bordure/70 bg-surface p-4 shadow-carte sm:p-5">
        {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}
        <Bandeau niveau="info" role="note">
          Pour un boîtier ou un traceur dont les positions arrivent par le serveur Traccar. Une tablette s'enregistre par une
          invitation (code saisi dans l'application). L'identifiant est celui déclaré dans Traccar (champ « Identifiant »,
          uniqueId), en général l'IMEI du boîtier. Le terminal reste en attente jusqu'à son association à un camion.
        </Bandeau>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <ChampPage libelle="Identifiant dans Traccar *" erreur={identifiant === '' || identifiantTerminalValide(identifiant) ? null : '3 à 128 caractères.'}>
            <input aria-label="Identifiant dans Traccar" value={identifiant} onChange={(e) => setIdentifiant(e.target.value)} maxLength={128} className={CHAMP_FENETRE} />
          </ChampPage>
          <ChampPage libelle="Type *">
            <select aria-label="Type de terminal" value={type} onChange={(e) => setType(e.target.value)} className={CHAMP_FENETRE}>
              <option value="boitier_gps">Boîtier GPS</option>
              <option value="traceur">Traceur</option>
            </select>
          </ChampPage>
          <ChampPage libelle="Site *">
            <select aria-label="Site du terminal" value={site} onChange={(e) => setSite(e.target.value)} className={CHAMP_FENETRE}>
              <option value="">{sites === null ? 'Chargement…' : 'Choisir'}</option>
              {(sites ?? []).map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
            </select>
          </ChampPage>
          <ChampPage libelle="Modèle">
            <input aria-label="Modèle du terminal" value={modele} onChange={(e) => setModele(e.target.value)} maxLength={120} className={CHAMP_FENETRE} />
          </ChampPage>
          <ChampPage libelle="Numéro de série">
            <input aria-label="Numéro de série" value={serie} onChange={(e) => setSerie(e.target.value)} maxLength={120} className={CHAMP_FENETRE} />
          </ChampPage>
          <ChampPage libelle="Motif *" aide="Journalisé avec l'enregistrement (3 caractères au moins).">
            <input aria-label="Motif de l'enregistrement" value={motif} onChange={(e) => setMotif(e.target.value)} maxLength={240} className={CHAMP_FENETRE} />
          </ChampPage>
        </div>
        <div className="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
          <a href={routeListe(VUE_APPAREILS)} className={`${BOUTON_SECONDAIRE} text-center`}>Annuler</a>
          <button type="submit" disabled={enCours || !pret} className={BOUTON_PRINCIPAL}>{enCours ? 'En cours…' : 'Enregistrer le terminal'}</button>
        </div>
      </form>
    );
  };

  return (
    <div className="max-w-3xl space-y-5">
      <FilAriane elements={arianeModule(VUE_APPAREILS, 'Appareils', { libelle: 'Terminal relié par Traccar' })} />
      <TitreModule balise="h1" titre="Enregistrer un terminal relié par Traccar" />
      {contenu()}
    </div>
  );
};
