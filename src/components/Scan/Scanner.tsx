import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react';
import { Camera, X } from 'lucide-react';
import { classesBouton } from '../ui/classesBouton';
import { naviguer } from '../ui/routeur';
import { analyserCode, cheminFiche, planifier, restreindre, type ObjetScan, type PlanScan } from './codesScan';
import { executerPlan, type ResultatRecherche } from './rechercheScan';

// Bouton « Scanner » (D-219, lot mobile M6) : camera du telephone
// (getUserMedia) et API BarcodeDetector du navigateur quand elle existe ;
// sinon, ou si la camera est refusee, saisie manuelle du code imprime sous
// le QR. Une fiche ne s'ouvre qu'apres verification du code par le serveur
// (jamais de faux succes) ; un code inconnu donne un message explicite.
// Mode selection (D-233) : `surTrouve` recoit l'objet verifie au lieu
// d'ouvrir sa fiche (preselection du camion dans la distribution de
// carburant) ; `acceptes` limite les objets reconnus.

/** Objet trouve et verifie par le serveur, rendu au mode selection. */
export type Trouve = Extract<ResultatRecherche, { id: string }> & { objet: ObjetScan };

interface OptionsScanner {
  contexte: ObjetScan;
  /** Mode selection : appele avec l'objet verifie ; la fenetre se ferme. */
  surTrouve?: (t: Trouve) => void;
  /** Objets acceptes (par defaut : tous). */
  acceptes?: readonly ObjetScan[];
  /**
   * Recherche dans la copie de lecture du poste (D-241), utilisee seulement
   * hors connexion : le resultat n'est pas verifie par le serveur, l'ecran
   * appelant le dit.
   */
  rechercheLocale?: (plan: PlanScan) => ResultatRecherche;
}

interface CodeDetecte { rawValue: string }
interface Detecteur { detect: (source: HTMLVideoElement) => Promise<CodeDetecte[]> }
interface ConstructeurDetecteur {
  new (options?: { formats?: string[] }): Detecteur;
  getSupportedFormats?: () => Promise<string[]>;
}

// QR des etiquettes SIGTB et codes-barres usuels des fabricants (douchette, emballages).
const FORMATS_VOULUS = ['qr_code', 'data_matrix', 'code_128', 'code_39', 'ean_13', 'ean_8', 'upc_a', 'upc_e', 'itf'];

type EtatCamera = 'arret' | 'demarrage' | 'active' | 'indisponible';

const LIBELLE_CONTEXTE: Record<ObjetScan, string> = { pneu: 'un pneu', article: 'un article', engin: 'un engin' };
const AIDE_SAISIE: Record<ObjetScan, string> = {
  pneu: 'PN-000123, numéro de série ou adresse du QR', article: 'Code article ou adresse du QR', engin: 'Immatriculation exacte ou adresse du QR',
};

const lireConstructeur = (): ConstructeurDetecteur | null => {
  const w = window as unknown as { BarcodeDetector?: ConstructeurDetecteur };
  return typeof w.BarcodeDetector === 'function' ? w.BarcodeDetector : null;
};

export const BoutonScanner = ({ libelle = 'Scanner', desactive = false, ...options }: OptionsScanner & { libelle?: string; desactive?: boolean }) => {
  const [ouvert, setOuvert] = useState(false);
  return (
    <>
      <button type="button" onClick={() => setOuvert(true)} disabled={desactive} className={classesBouton('secondaire')} aria-haspopup="dialog">
        <Camera className="h-4 w-4" aria-hidden /> {libelle}
      </button>
      {ouvert && <FenetreScanner {...options} fermer={() => setOuvert(false)} />}
    </>
  );
};

const FenetreScanner = ({ contexte, surTrouve, acceptes, rechercheLocale, fermer }: OptionsScanner & { fermer: () => void }) => {
  const video = useRef<HTMLVideoElement>(null);
  const flux = useRef<MediaStream | null>(null);
  const minuterie = useRef<number | null>(null);
  // Chaque arret invalide un demarrage en cours (camera ouverte apres fermeture).
  const generation = useRef(0);
  const champ = useRef<HTMLInputElement>(null);
  const [camera, setCamera] = useState<EtatCamera>('arret');
  const [avis, setAvis] = useState('');
  const [saisie, setSaisie] = useState('');
  const [message, setMessage] = useState('');
  const [recherche, setRecherche] = useState(false);

  const arreterCamera = useCallback(() => {
    generation.current += 1;
    if (minuterie.current !== null) { window.clearInterval(minuterie.current); minuterie.current = null; }
    flux.current?.getTracks().forEach((t) => t.stop());
    flux.current = null;
  }, []);

  const traiter = useCallback(async (code: string) => {
    setMessage('');
    setRecherche(true);
    const brut = planifier(analyserCode(code), contexte);
    const plan = acceptes ? restreindre(brut, acceptes) : brut;
    const r = plan.action !== 'message' && rechercheLocale && !navigator.onLine
      ? { ...rechercheLocale(plan), objet: plan.objet }
      : await executerPlan(plan);
    setRecherche(false);
    if ('id' in r && r.objet) {
      arreterCamera();
      fermer();
      if (surTrouve) surTrouve({ ...r, objet: r.objet });
      else naviguer(cheminFiche(r.objet, r.id));
      return;
    }
    setMessage('message' in r ? r.message : 'Code non reconnu.');
  }, [contexte, acceptes, rechercheLocale, surTrouve, arreterCamera, fermer]);

  const demarrer = useCallback(async () => {
    setMessage('');
    const Constructeur = lireConstructeur();
    if (!Constructeur) {
      setCamera('indisponible');
      setAvis('Ce navigateur ne sait pas lire les codes par la caméra (par exemple Safari sur iPhone ou Firefox). Saisissez le code imprimé sous le QR.');
      return;
    }
    if (!window.isSecureContext || !navigator.mediaDevices?.getUserMedia) {
      setCamera('indisponible');
      setAvis('Caméra inaccessible : la page doit être ouverte en HTTPS. Saisissez le code imprimé sous le QR.');
      return;
    }
    setCamera('demarrage');
    const g = generation.current;
    try {
      const pris = Constructeur.getSupportedFormats ? await Constructeur.getSupportedFormats() : FORMATS_VOULUS;
      const formats = FORMATS_VOULUS.filter((f) => pris.includes(f));
      if (!formats.includes('qr_code')) throw new Error('lecture des QR codes non prise en charge par ce navigateur');
      const detecteur = new Constructeur({ formats });
      const f = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: 'environment' } }, audio: false });
      if (g !== generation.current) { f.getTracks().forEach((t) => t.stop()); return; }
      flux.current = f;
      const v = video.current;
      if (!v) { arreterCamera(); return; }
      v.srcObject = f;
      await v.play();
      setCamera('active');
      setAvis('');
      let occupe = false;
      minuterie.current = window.setInterval(async () => {
        if (occupe || v.readyState < 2) return;
        occupe = true;
        try {
          const codes = await detecteur.detect(v);
          const lu = codes.find((c) => c.rawValue.trim())?.rawValue;
          if (lu) {
            arreterCamera();
            setCamera('arret');
            setSaisie(lu.trim());
            await traiter(lu);
          }
        } catch { /* image illisible : on continue de viser */ } finally { occupe = false; }
      }, 300);
    } catch (e) {
      if (g !== generation.current) return;
      arreterCamera();
      setCamera('indisponible');
      const nom = e instanceof DOMException ? e.name : '';
      setAvis(nom === 'NotAllowedError'
        ? 'Accès à la caméra refusé. Autorisez la caméra pour ce site, ou saisissez le code imprimé sous le QR.'
        : nom === 'NotFoundError'
          ? 'Aucune caméra détectée sur cet appareil. Saisissez le code imprimé sous le QR.'
          : `Caméra indisponible (${e instanceof Error ? e.message : String(e)}). Saisissez le code imprimé sous le QR.`);
    }
  }, [arreterCamera, traiter]);

  useEffect(() => {
    demarrer();
    return arreterCamera;
  }, [demarrer, arreterCamera]);

  useEffect(() => { if (camera === 'indisponible') champ.current?.focus(); }, [camera]);

  useEffect(() => {
    const echap = (e: KeyboardEvent) => { if (e.key === 'Escape') { arreterCamera(); fermer(); } };
    window.addEventListener('keydown', echap);
    return () => window.removeEventListener('keydown', echap);
  }, [arreterCamera, fermer]);

  const valider = (e: FormEvent) => {
    e.preventDefault();
    if (!recherche) traiter(saisie);
  };

  return (
    <div className="fixed inset-0 z-50 flex items-end justify-center bg-black/50 p-0 sm:items-center sm:p-4">
      <div role="dialog" aria-modal="true" aria-label="Scanner un code" className="max-h-full w-full max-w-lg overflow-y-auto rounded-t-2xl bg-surface p-4 shadow-xl sm:rounded-2xl">
        <div className="mb-3 flex items-start justify-between gap-3">
          <div>
            <h2 className="text-lg font-bold text-texte">Scanner {LIBELLE_CONTEXTE[contexte]}</h2>
            <p className="text-sm text-texte-3">Visez le QR de l’étiquette SIGTB ou un code-barres.</p>
          </div>
          <button type="button" onClick={() => { arreterCamera(); fermer(); }} className={classesBouton('fantome', 'sm')} aria-label="Fermer le scanner">
            <X className="h-4 w-4" aria-hidden />
          </button>
        </div>

        <div className={camera === 'active' || camera === 'demarrage' ? 'mb-3' : 'hidden'}>
          <video ref={video} muted playsInline aria-label="Image de la caméra" className="aspect-square w-full rounded-xl bg-stone-900 object-cover" />
          <p role="status" className="mt-1 text-xs text-texte-3">{camera === 'demarrage' ? 'Ouverture de la caméra…' : 'Caméra active : présentez le code devant l’objectif.'}</p>
        </div>
        {avis && <p role="status" className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">{avis}</p>}
        {camera === 'arret' && !avis && (
          <button type="button" onClick={demarrer} className={`${classesBouton('secondaire')} mb-3 w-full`}>
            <Camera className="h-4 w-4" aria-hidden /> Scanner à nouveau
          </button>
        )}

        <form onSubmit={valider} aria-label="Saisie manuelle du code" className="space-y-2">
          <label className="block text-sm font-medium text-texte-2" htmlFor="scan-saisie">
            Code saisi à la main
          </label>
          <input id="scan-saisie" ref={champ} value={saisie} onChange={(e) => setSaisie(e.target.value)} autoComplete="off"
            placeholder={AIDE_SAISIE[contexte]}
            className="w-full rounded-lg border border-bordure-forte px-3 py-2 text-sm" />
          <button type="submit" disabled={recherche || !saisie.trim()} className={`${classesBouton('principal')} w-full`}>
            {recherche ? 'Recherche…' : surTrouve ? `Choisir ${LIBELLE_CONTEXTE[contexte]}` : 'Ouvrir la fiche'}
          </button>
        </form>
        {message && <p role="alert" className="mt-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{message}</p>}
      </div>
    </div>
  );
};
