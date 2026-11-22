import { useEffect, useRef, useState, type FormEvent } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, CHAMP_FENETRE } from '../ui/Fenetre';
import { FilAriane } from '../ui/PageDetail';
import { ChampPage } from '../ui/PageFormulaire';
import { SansDonnees } from '../ui/Panneau';
import { arianeModule } from '../ui/pages';
import { routeListe } from '../ui/routeur';
import { VUE_APPAREILS } from './appareils';

// Invitation d'enregistrement (D-152) : le serveur cree un code a usage
// unique, valable peu de temps, et n'en garde que le hachage. Le code est
// affiche une seule fois ici ; il se saisit dans l'application, qui
// l'echange contre son jeton d'appareil.

interface Site { id: string; name: string }
interface Resultat { code: string; expire_le: string }

export const InvitationAppareil = () => {
  const { hasPermission } = useAuth();
  const [sites, setSites] = useState<Site[] | null>(null);
  const [type, setType] = useState('tablette');
  const [site, setSite] = useState('');
  const [libelle, setLibelle] = useState('');
  const [duree, setDuree] = useState('');
  const [erreur, setErreur] = useState('');
  const [resultat, setResultat] = useState<Resultat | null>(null);
  const [enCours, setEnCours] = useState(false);
  const verrou = useRef(false);

  useEffect(() => {
    supabase.from('sites').select('id, name').eq('is_active', true).order('name').then(({ data }) => setSites((data as Site[] | null) ?? []));
  }, []);

  const dureeValide = duree === '' || (/^\d+$/.test(duree) && Number(duree) >= 1 && Number(duree) <= 1440);

  const creer = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (verrou.current || !dureeValide) return;
    verrou.current = true;
    setEnCours(true);
    setErreur('');
    try {
      const { data, error } = await supabase.rpc('appareil_creer_invitation', {
        p_type: type, p_site: site || null, p_libelle: libelle.trim() || null, p_duree_minutes: duree ? Number(duree) : null,
      });
      if (error) { setErreur(error.message); return; }
      const ligne = (Array.isArray(data) ? data[0] : data) as Resultat | null;
      if (ligne) setResultat(ligne);
    } finally {
      verrou.current = false;
      setEnCours(false);
    }
  };

  return (
    <div className="max-w-3xl space-y-5">
      <FilAriane elements={arianeModule(VUE_APPAREILS, 'Appareils', { libelle: 'Inviter un appareil' })} />
      <h1 className="text-2xl font-black text-stone-900">Inviter un appareil</h1>
      {!hasPermission('vehicles', 'edit') ? (
        <SansDonnees message="Action impossible" detail="Droit d'écriture sur la flotte requis (administrateur ou chef de parc)." />
      ) : resultat ? (
        <section aria-label="Code d'invitation" className="space-y-4 rounded-2xl border border-stone-200/70 bg-white p-5 shadow-carte">
          <p className="text-sm text-stone-600">Saisissez ce code dans l'application de l'appareil. Il ne sera plus jamais affiché : seul son hachage est conservé.</p>
          <p className="select-all text-center font-mono text-3xl font-black tracking-widest text-stone-900">{resultat.code}</p>
          <p className="text-center text-sm text-stone-600">Usage unique, valable jusqu'au {new Date(resultat.expire_le).toLocaleString('fr-FR')}.</p>
          <div className="flex justify-end gap-2">
            <button type="button" className={BOUTON_SECONDAIRE} onClick={() => { setResultat(null); setLibelle(''); }}>Nouvelle invitation</button>
            <a href={routeListe(VUE_APPAREILS)} className={BOUTON_PRINCIPAL}>Retour aux appareils</a>
          </div>
        </section>
      ) : (
        <form aria-label="Inviter un appareil" onSubmit={creer} aria-busy={enCours || undefined} className="space-y-4 rounded-2xl border border-stone-200/70 bg-white p-4 shadow-carte sm:p-5">
          {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">Invitation refusée par le serveur : {erreur}</p>}
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            <ChampPage libelle="Type d'appareil *">
              <select value={type} onChange={(e) => setType(e.target.value)} className={CHAMP_FENETRE}>
                <option value="tablette">Tablette</option>
                <option value="boitier_gps">Boîtier GPS</option>
                <option value="traceur">Traceur</option>
              </select>
            </ChampPage>
            <ChampPage libelle="Site" aide="Un compte limité à un site ne peut inviter que pour ce site.">
              <select value={site} onChange={(e) => setSite(e.target.value)} className={CHAMP_FENETRE}>
                <option value="">{sites === null ? 'Chargement…' : 'Sans site (compte global)'}</option>
                {(sites ?? []).map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
              </select>
            </ChampPage>
            <ChampPage libelle="Libellé" aide="Repère libre, par exemple le numéro collé au dos de la tablette.">
              <input value={libelle} onChange={(e) => setLibelle(e.target.value)} maxLength={120} className={CHAMP_FENETRE} />
            </ChampPage>
            <ChampPage libelle="Validité (minutes)" aide="Vide = paramètre du serveur (15 min par défaut) ; 1 à 1440." erreur={dureeValide ? null : 'Entre 1 et 1440 minutes.'}>
              <input inputMode="numeric" value={duree} onChange={(e) => setDuree(e.target.value)} className={CHAMP_FENETRE} />
            </ChampPage>
          </div>
          <div className="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
            <a href={routeListe(VUE_APPAREILS)} className={`${BOUTON_SECONDAIRE} text-center`}>Annuler</a>
            <button type="submit" disabled={enCours || !dureeValide} className={BOUTON_PRINCIPAL}>{enCours ? 'En cours…' : 'Créer l\'invitation'}</button>
          </div>
        </form>
      )}
    </div>
  );
};
