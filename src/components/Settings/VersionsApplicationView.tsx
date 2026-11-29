import { useCallback, useEffect, useState } from 'react';
import { RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { VERSION_PWA, comparerVersions, rangVersion } from '../../lib/versionApplication';
import { ADRESSE_FICHE, lireFiche } from '../Auth/telechargement';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { Bandeau, Chargement, MessageErreur } from '../ui/Etats';
import { BOUTON_PRINCIPAL, CHAMP_FENETRE } from '../ui/Fenetre';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';

// Version minimale d'application (D-210). Lecture `versions_application_minimales`
// (vide tant que rien n'est saisi : aucun blocage), ecriture par
// `definir_version_minimale` (administrateur, motif obligatoire), journal
// append-only. Aucune valeur proposee par defaut : l'administrateur saisit
// la version, l'ecran rappelle la version diffusee de chaque plateforme.

interface Minimum { plateforme: string; version_minimale: string | null; motif: string; modifie_le: string }
interface EntreeJournal { id: number; plateforme: string; avant: string | null; apres: string | null; motif: string; auteur: string | null; le: string }

const PLATEFORMES: Record<string, string> = { pwa: 'Application web (PWA)', android: 'Application Android de terrain' };
const CHAMP = `mt-1 ${CHAMP_FENETRE}`;

export const VersionsApplicationView = () => {
  const { profile } = useAuth();
  const estAdmin = profile?.role === 'admin';
  const [minimums, setMinimums] = useState<Minimum[] | null>(null);
  const [journal, setJournal] = useState<EntreeJournal[] | null>(null);
  const [versionApk, setVersionApk] = useState<string | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [edition, setEdition] = useState<{ plateforme: string; version: string; motif: string } | null>(null);
  const [busy, setBusy] = useState(false);

  const charger = useCallback(async () => {
    const [m, j] = await Promise.all([
      supabase.from('versions_application_minimales').select('plateforme, version_minimale, motif, modifie_le').order('plateforme'),
      supabase.from('versions_application_minimales_journal').select('id, plateforme, avant, apres, motif, auteur, le').order('le', { ascending: false }).limit(200),
    ]);
    setErreur(m.error?.message ?? j.error?.message ?? '');
    setMinimums(m.error ? null : ((m.data ?? []) as Minimum[]));
    setJournal(j.error ? null : ((j.data ?? []) as EntreeJournal[]));
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);
  useEffect(() => {
    let actif = true;
    fetch(ADRESSE_FICHE, { cache: 'no-store' }).then((r) => (r.ok ? r.json() : null))
      .then((j) => { if (actif) setVersionApk(lireFiche(j)?.version ?? null); })
      .catch(() => { if (actif) setVersionApk(null); });
    return () => { actif = false; };
  }, []);

  const diffusee = (p: string) => (p === 'pwa' ? VERSION_PWA : versionApk);
  const versionSaisie = edition?.version.trim() ?? '';
  const formatValide = versionSaisie === '' || /^[0-9]{1,6}(\.[0-9]{1,6}){0,3}$/.test(versionSaisie);
  const auDessus = !!edition && versionSaisie !== '' && formatValide && !!diffusee(edition.plateforme)
    && comparerVersions(diffusee(edition.plateforme), versionSaisie) < 0;
  const pret = !!edition && formatValide && edition.motif.trim().length >= 3;

  const enregistrer = async () => {
    if (!edition || !pret) return;
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('definir_version_minimale', {
      p_plateforme: edition.plateforme, p_version: versionSaisie || null, p_motif: edition.motif.trim(),
    });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage(versionSaisie ? `Version minimale ${versionSaisie} enregistrée (${PLATEFORMES[edition.plateforme]}).` : `Version minimale retirée (${PLATEFORMES[edition.plateforme]}) : aucun blocage.`);
    setEdition(null);
    await charger();
  };

  return (
    <div className="space-y-5">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-2xl font-black text-texte">Versions minimales d'application</h2>
          <p className="text-sm text-texte-3">Seule la synchronisation des saisies hors connexion est bloquée pour une application plus ancienne que le minimum : elle affiche « Mettre à jour » et garde ses saisies sur l'appareil. Le serveur accepte encore les positions GPS, l'inventaire de l'appareil et les pièces jointes, mais une tablette refusée arrête elle-même la collecte et l'envoi de ses positions jusqu'à sa mise à jour : la trace de ses camions est perdue pendant ce temps. Ne fixez un minimum Android qu'après avoir installé la nouvelle version sur les tablettes.</p>
        </div>
        <button onClick={charger} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
      </header>
      {!estAdmin && <Bandeau niveau="info">Lecture seule : seul l'administrateur fixe une version minimale.</Bandeau>}
      <Bandeau niveau="attention" role="note">Aucune valeur par défaut : sans version saisie, aucune application n'est bloquée. Une application trop ancienne pour envoyer son numéro de version est refusée dès qu'un minimum est fixé pour sa plateforme. Un minimum web supérieur à la version de votre propre application est refusé par le serveur.</Bandeau>
      <MessageErreur>{erreur}</MessageErreur>
      {message && <Bandeau niveau="succes">{message}</Bandeau>}

      {edition && (
        <Panneau titre={`Version minimale : ${PLATEFORMES[edition.plateforme]}`}>
          <div role="form" aria-label="Saisie de la version minimale" className="grid gap-3 sm:grid-cols-3">
            <label className="text-sm">Version minimale (ex. 1.2.0 ; vide = retirer le minimum)
              <input value={edition.version} onChange={(e) => setEdition({ ...edition, version: e.target.value })} className={CHAMP} />
              {!formatValide && <span className="mt-1 block text-xs text-danger-texte">Format attendu : nombres séparés par des points (1 à 4).</span>}
            </label>
            <label className="text-sm sm:col-span-2">Motif * (3 caractères au moins, inscrit au journal)
              <input value={edition.motif} onChange={(e) => setEdition({ ...edition, motif: e.target.value })} className={CHAMP} />
            </label>
          </div>
          {auDessus && (
            <p className="mt-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">
              Ce minimum est supérieur à la version diffusée ({diffusee(edition.plateforme)}) : tous les appareils de cette plateforme seront bloqués jusqu'à la diffusion d'une version plus récente.
            </p>
          )}
          <div className="mt-3 flex gap-2">
            <button disabled={busy || !pret} onClick={enregistrer} className={BOUTON_PRINCIPAL}>Enregistrer</button>
            <button onClick={() => setEdition(null)} className="rounded-lg border border-bordure-forte px-4 py-2 text-sm">Annuler</button>
          </div>
        </Panneau>
      )}

      <Panneau titre="Par plateforme">
        {minimums === null && !erreur ? <Chargement /> : (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead><tr className="border-b text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Plateforme</th><th className={ENTETE_COLONNE}>Version diffusée</th><th className={ENTETE_COLONNE}>Version minimale</th><th className={ENTETE_COLONNE}>Motif</th><th className={ENTETE_COLONNE} />
              </tr></thead>
              <tbody>
                {Object.entries(PLATEFORMES).map(([p, libelle]) => {
                  const m = (minimums ?? []).find((x) => x.plateforme === p);
                  return (
                    <tr key={p} className={LIGNE_TABLEAU}>
                      <td className={CELLULE}>{libelle}</td>
                      <td className={`${CELLULE} font-mono`}>{diffusee(p) ?? <span className="text-texte-3">inconnue</span>}</td>
                      <td className={`${CELLULE} font-mono`}>{m?.version_minimale ?? <span className="text-texte-3">aucune (aucun blocage)</span>}</td>
                      <td className={CELLULE}>{m ? `${m.motif} (${new Date(m.modifie_le).toLocaleString('fr-FR')})` : '—'}</td>
                      <td className={CELLULE}>
                        {estAdmin && (
                          <button onClick={() => { setMessage(''); setEdition({ plateforme: p, version: '', motif: '' }); }}
                            aria-label={`Modifier la version minimale : ${libelle}`} className="rounded border border-bordure-forte px-2 py-0.5 text-xs">Modifier</button>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="versions_application_minimales ; version web de cette construction ; fiche /telechargements/sigtb-terrain.json" heure={heure} />
      </Panneau>

      <Panneau titre="Journal des modifications">
        {journal === null ? (erreur ? null : <Chargement />) : journal.length === 0 ? <SansDonnees message="Aucune modification" detail="Chaque version minimale saisie ou retirée est inscrite ici avec son motif et son auteur." /> : (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead><tr className="border-b text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Date</th><th className={ENTETE_COLONNE}>Plateforme</th><th className={ENTETE_COLONNE}>Avant</th><th className={ENTETE_COLONNE}>Après</th><th className={ENTETE_COLONNE}>Motif</th>
              </tr></thead>
              <tbody>
                {journal.map((l) => (
                  <tr key={l.id} className={LIGNE_TABLEAU}>
                    <td className={`${CELLULE} text-xs`}>{new Date(l.le).toLocaleString('fr-FR')}</td>
                    <td className={CELLULE}>{PLATEFORMES[l.plateforme] ?? l.plateforme}</td>
                    <td className={`${CELLULE} font-mono`}>{l.avant ?? 'aucune'}</td>
                    <td className={`${CELLULE} font-mono`}>{l.apres ?? 'aucune'}</td>
                    <td className={CELLULE}>{l.motif}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Panneau>
      <p className="text-xs text-texte-3">Comparaison numérique : 1.10 est supérieure à 1.9 ; version de cette application web : {VERSION_PWA} ({rangVersion(VERSION_PWA)?.join('.')}).</p>
    </div>
  );
};
