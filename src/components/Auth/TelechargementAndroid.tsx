import { useEffect, useState } from 'react';
import { Smartphone, Download, ChevronDown, ChevronUp } from 'lucide-react';
import { classesBouton } from '../ui/classesBouton';
import { ADRESSE_APK, ADRESSE_FICHE, lireFiche, type FicheApk } from './telechargement';

// Lien de telechargement de l'application Android de terrain (D-207).
// Le fichier et sa fiche sont servis par le serveur hors des releases du site
// (/telechargements/). Rien n'est affiche si la fiche est absente : aucune
// version ni taille n'est supposee.

export const TelechargementAndroid = () => {
  const [fiche, setFiche] = useState<FicheApk | null>(null);
  const [ouvert, setOuvert] = useState(false);

  useEffect(() => {
    let actif = true;
    fetch(ADRESSE_FICHE, { cache: 'no-store' })
      .then((r) => (r.ok ? r.json() : null))
      .then((j) => { if (actif) setFiche(lireFiche(j)); })
      .catch(() => { if (actif) setFiche(null); });
    return () => { actif = false; };
  }, []);

  if (!fiche) return null;
  const mo = (fiche.taille_octets / 1048576).toLocaleString('fr-FR', { maximumFractionDigits: 1 });
  const date = new Date(fiche.publie_le).toLocaleDateString('fr-FR');

  return (
    <div className="mt-6 rounded-xl border border-stone-200 bg-stone-50 p-4 text-sm text-stone-700">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <span className="flex items-center gap-2 font-semibold text-stone-900">
          <Smartphone className="h-5 w-5" aria-hidden="true" /> Application Android de terrain
        </span>
        <a href={ADRESSE_APK} download="sigtb-terrain.apk"
          className={classesBouton('principal', 'md')}>
          <Download className="h-4 w-4" aria-hidden="true" /> Télécharger l'APK
        </a>
      </div>
      <p className="mt-2 text-stone-600">
        Version {fiche.version} du {date}, {mo} Mo{fiche.android_minimum ? `, Android ${fiche.android_minimum} ou plus récent` : ''}.
        {fiche.signature ? ` Version d'essai (${fiche.signature}).` : ''}
      </p>
      <button type="button" onClick={() => setOuvert(!ouvert)} aria-expanded={ouvert}
        className="mt-2 flex items-center gap-1 text-stone-700 underline-offset-2 hover:underline">
        {ouvert ? <ChevronUp className="h-4 w-4" /> : <ChevronDown className="h-4 w-4" />} Comment l'installer
      </button>
      {ouvert && (
        <ol className="mt-2 list-decimal space-y-1 pl-5 text-stone-600">
          <li>Ouvrez ce lien sur le téléphone ou la tablette, puis téléchargez le fichier.</li>
          <li>Ouvrez le fichier téléchargé ; Android demande d'autoriser l'installation depuis ce navigateur : acceptez pour ce fichier.</li>
          <li>Au premier lancement, autorisez la localisation (« toujours ») et les notifications.</li>
          <li>Associez l'appareil avec le code d'invitation fourni par l'administrateur (Flotte, Appareils).</li>
        </ol>
      )}
      <p className="mt-2 break-all text-xs text-stone-500">Empreinte SHA-256 : {fiche.sha256}</p>
    </div>
  );
};
