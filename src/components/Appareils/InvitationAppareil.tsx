import { useEffect, useRef, useState, type FormEvent } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Bandeau, Chargement, MessageErreur } from '../ui/Etats';
import { BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, CHAMP_FENETRE } from '../ui/Fenetre';
import { FilAriane } from '../ui/PageDetail';
import { ChampPage } from '../ui/PageFormulaire';
import { SansDonnees } from '../ui/Panneau';
import { lire, trouver } from '../ui/lecture';
import { arianeModule } from '../ui/pages';
import { ecrireRoute, routeDetail, routeListe } from '../ui/routeur';
import {
  COLONNES_APPAREIL, REQUETE_REVOQUES, VUE_APPAREILS, libelleReenregistrement, libelleType, refusReenregistrement, statutAppareil,
  type Appareil,
} from './appareils';
import { TitreModule } from '../ui/TitreModule';

// Invitation d'enregistrement (D-152) : le serveur cree un code a usage
// unique, valable peu de temps, et n'en garde que le hachage. Le code est
// affiche une seule fois ici ; il se saisit dans l'application, qui
// l'echange contre son jeton d'appareil.
//
// Reenregistrement (D-220) : avec `appareilId`, l'invitation est liee a
// l'appareil (`p_appareil`) ; a l'echange, le serveur remet un appareil
// revoque en attente avec un nouveau jeton. Sans elle, un identifiant
// materiel deja connu est refuse (23505) et seul le telephone le voit.

interface Site { id: string; name: string }
interface Resultat { code: string; expire_le: string }
interface InvitationPrecedente { libelle: string | null }

export const InvitationAppareil = ({ appareilId }: { appareilId?: string } = {}) => {
  const { hasPermission } = useAuth();
  const reenr = Boolean(appareilId);
  const [sites, setSites] = useState<Site[] | null>(null);
  const [type, setType] = useState('tablette');
  const [site, setSite] = useState('');
  const [libelle, setLibelle] = useState('');
  const [duree, setDuree] = useState('');
  const [erreur, setErreur] = useState('');
  const [resultat, setResultat] = useState<Resultat | null>(null);
  const [enCours, setEnCours] = useState(false);
  const [appareil, setAppareil] = useState<Appareil | null>(null);
  const [lecture, setLecture] = useState<{ chargement: boolean; erreur: string }>({ chargement: reenr, erreur: '' });
  const verrou = useRef(false);

  useEffect(() => {
    supabase.from('sites').select('id, name').eq('is_active', true).order('name').then(({ data }) => setSites((data as Site[] | null) ?? []));
  }, []);

  useEffect(() => {
    if (!appareilId) return;
    lire<Appareil>(supabase.from('v_appareils').select(COLONNES_APPAREIL).eq('id', appareilId), 'appareil').then(async (r) => {
      const a = trouver(r.lignes, appareilId);
      setAppareil(a);
      setLecture({ chargement: false, erreur: r.erreur || (a ? '' : 'Appareil introuvable ou hors de vos sites autorisés.') });
      if (!a) return;
      setType(a.type_appareil);
      setSite(a.site_id ?? '');
      // Libelle de la derniere invitation de l'appareil (lecture seule) ; a defaut, son identifiant materiel.
      const { data } = await supabase.from('appareils_invitations').select('libelle')
        .or(`appareil_id.eq.${a.id},appareil_enregistre.eq.${a.id}`).order('creee_le', { ascending: false }).limit(1);
      setLibelle(libelleReenregistrement(a, ((data ?? []) as InvitationPrecedente[])[0]?.libelle));
    });
  }, [appareilId]);

  const dureeValide = duree === '' || (/^\d+$/.test(duree) && Number(duree) >= 1 && Number(duree) <= 1440);
  const refus = appareil ? refusReenregistrement(appareil.statut) : null;
  const titre = reenr ? 'Réenregistrer un appareil' : 'Inviter un appareil';
  const ariane = reenr
    ? arianeModule(VUE_APPAREILS, 'Appareils', { libelle: appareil?.identifiant_materiel ?? 'Appareil', vers: routeDetail(VUE_APPAREILS, appareilId ?? '') }, { libelle: 'Réenregistrer' })
    : arianeModule(VUE_APPAREILS, 'Appareils', { libelle: 'Inviter un appareil' });
  const retour = reenr ? routeDetail(VUE_APPAREILS, appareilId ?? '') : routeListe(VUE_APPAREILS);

  const creer = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (verrou.current || !dureeValide || (reenr && (!appareil || refus))) return;
    verrou.current = true;
    setEnCours(true);
    setErreur('');
    try {
      const { data, error } = await supabase.rpc('appareil_creer_invitation', {
        p_type: type, p_site: site || null, p_libelle: libelle.trim() || null, p_duree_minutes: duree ? Number(duree) : null,
        ...(reenr ? { p_appareil: appareilId } : {}),
      });
      if (error) { setErreur(error.message); return; }
      const ligne = (Array.isArray(data) ? data[0] : data) as Resultat | null;
      if (ligne) setResultat(ligne);
    } finally {
      verrou.current = false;
      setEnCours(false);
    }
  };

  const contenu = () => {
    if (!hasPermission('vehicles', 'edit')) {
      return <SansDonnees message="Action impossible" detail="Droit d'écriture sur la flotte requis (administrateur ou chef de parc)." />;
    }
    if (reenr && lecture.chargement) return <Chargement />;
    if (reenr && lecture.erreur) return <MessageErreur>{lecture.erreur}</MessageErreur>;
    if (reenr && refus) {
      return (
        <Bandeau niveau="attention" role="alert" action={<a href={retour} className={BOUTON_SECONDAIRE}>Retour à la fiche</a>}>
          {refus}
        </Bandeau>
      );
    }
    if (resultat) {
      return (
        <section aria-label="Code d'invitation" className="space-y-4 rounded-2xl border border-bordure/70 bg-surface p-5 shadow-carte">
          <p className="text-sm text-texte-2">Saisissez ce code dans l'application de l'appareil. Il ne sera plus jamais affiché : seul son hachage est conservé.</p>
          <p className="select-all text-center font-mono text-3xl font-black tracking-widest text-texte">{resultat.code}</p>
          <p className="text-center text-sm text-texte-2">Usage unique, valable jusqu'au {new Date(resultat.expire_le).toLocaleString('fr-FR')}.</p>
          {reenr && (
            <Bandeau niveau="info" role="note">
              Sur le téléphone : bouton « Reenregistrer avec un nouveau code » de l'application, puis saisie de ce code. Si
              l'application a été réinstallée, saisissez-le directement sur l'écran d'enregistrement. Ce code n'est accepté que
              par cet appareil (identifiant matériel {appareil?.identifiant_materiel}).
            </Bandeau>
          )}
          <div className="flex justify-end gap-2">
            {!reenr && <button type="button" className={BOUTON_SECONDAIRE} onClick={() => { setResultat(null); setLibelle(''); }}>Nouvelle invitation</button>}
            <a href={retour} className={BOUTON_PRINCIPAL}>{reenr ? 'Retour à la fiche' : 'Retour aux appareils'}</a>
          </div>
        </section>
      );
    }
    return (
      <form aria-label={titre} onSubmit={creer} aria-busy={enCours || undefined} className="space-y-4 rounded-2xl border border-bordure/70 bg-surface p-4 shadow-carte sm:p-5">
        {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">Invitation refusée par le serveur : {erreur}</p>}
        {reenr && appareil && (
          <Bandeau niveau="info" role="note">
            Invitation de réenregistrement de l'appareil {appareil.identifiant_materiel} ({libelleType(appareil.type_appareil)}, statut
            « {statutAppareil(appareil.statut).libelle} ») : à l'échange du code, le serveur lui remet un nouveau jeton{appareil.statut === 'revoque' ? ' et le repasse en attente' : ''}.
            L'historique de la fiche est conservé.
          </Bandeau>
        )}
        {!reenr && (
          <Bandeau niveau="info" role="note">
            Ce téléphone a déjà été enregistré (par exemple révoqué, puis à remettre en service) ? Une invitation de nouvel appareil
            sera refusée sur le téléphone. Ouvrez sa fiche et utilisez « Réenregistrer (nouveau code) ».{' '}
            <a href={ecrireRoute({ vue: VUE_APPAREILS, mode: 'liste', requete: REQUETE_REVOQUES })} className="font-semibold underline">Voir les appareils révoqués</a>
          </Bandeau>
        )}
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <ChampPage libelle="Type d'appareil *" aide={reenr ? 'Celui de l\'appareil : le serveur refuse un autre type.' : undefined}>
            <select value={type} onChange={(e) => setType(e.target.value)} disabled={reenr} className={CHAMP_FENETRE}>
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
          <a href={retour} className={`${BOUTON_SECONDAIRE} text-center`}>Annuler</a>
          <button type="submit" disabled={enCours || !dureeValide} className={BOUTON_PRINCIPAL}>
            {enCours ? 'En cours…' : reenr ? 'Créer le code de réenregistrement' : 'Créer l\'invitation'}
          </button>
        </div>
      </form>
    );
  };

  return (
    <div className="max-w-3xl space-y-5">
      <FilAriane elements={ariane} />
      <TitreModule balise="h1" titre={<>{titre}</>} />
      {contenu()}
    </div>
  );
};
