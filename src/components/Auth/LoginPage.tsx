import { useState } from 'react';
import { useAuth } from '../../contexts/AuthContext';
import {
  LogIn, AlertCircle, Eye, EyeOff, Mail, Lock, CalendarDays, Route, Scale, Receipt, ShieldCheck, HelpCircle,
} from 'lucide-react';
import { Embleme, NOM_PRODUIT, DESCRIPTION_PRODUIT } from '../Brand/Marque';
import { TelechargementAndroid } from './TelechargementAndroid';
import { CLE_SOUVENIR, supabase } from '../../lib/supabase';
import { versionAffichee } from '../../lib/versionAffichee';

// Page de connexion (refonte visuelle, D-222 proposee ; maquette du
// proprietaire du 2026-11-09, D-018) : panneau graphite de la marque avec la
// photo de chantier, formulaire sur carte claire. La chaine decrite est
// celle du jalon J1, sans promesse de « temps reel » ni chiffre affiche.
// La connexion Microsoft 365 n'apparait que si elle est configuree cote
// serveur (fournisseur Azure de GoTrue) : VITE_AUTH_MICROSOFT=true.

const CHAINE = [
  { icone: CalendarDays, texte: 'Planning, postes et dispatch' },
  { icone: Route, texte: 'Rotations et relevés kilométriques' },
  { icone: Scale, texte: 'Tickets de pesée et rapprochement' },
  { icone: Receipt, texte: 'Facturation justifiée par pièce' },
];

const MICROSOFT_ACTIF = import.meta.env.VITE_AUTH_MICROSOFT === 'true';

const lireSouvenir = () => {
  try {
    return localStorage.getItem(CLE_SOUVENIR) !== '0';
  } catch {
    return true;
  }
};

const LogoMicrosoft = () => (
  <svg viewBox="0 0 21 21" className="h-5 w-5" aria-hidden="true">
    <rect x="1" y="1" width="9" height="9" fill="#f25022" />
    <rect x="11" y="1" width="9" height="9" fill="#7fba00" />
    <rect x="1" y="11" width="9" height="9" fill="#00a4ef" />
    <rect x="11" y="11" width="9" height="9" fill="#ffb900" />
  </svg>
);

const champ =
  'min-h-12 w-full rounded-md border border-bordure-forte bg-surface py-3 pl-11 text-texte shadow-sm placeholder:text-texte-3 transition focus:border-focus focus:outline-none focus:ring-2 focus:ring-focus/25';

export const LoginPage = () => {
  const { signIn } = useAuth();
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [souvenir, setSouvenir] = useState(lireSouvenir);
  const [aide, setAide] = useState<'oubli' | 'aide' | null>(null);
  const [formData, setFormData] = useState({ email: '', password: '' });
  const version = versionAffichee();

  const enregistrerSouvenir = () => {
    try {
      localStorage.setItem(CLE_SOUVENIR, souvenir ? '1' : '0');
    } catch {
      // Stockage indisponible : la session reste en memoire.
    }
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    setLoading(true);
    enregistrerSouvenir();
    try {
      await signIn(formData.email, formData.password);
    } catch {
      setError('Échec de la connexion : email ou mot de passe incorrect.');
    } finally {
      setLoading(false);
    }
  };

  const connexionMicrosoft = async () => {
    enregistrerSouvenir();
    const { error: erreur } = await supabase.auth.signInWithOAuth({
      provider: 'azure',
      options: { scopes: 'email', redirectTo: window.location.origin },
    });
    if (erreur) setError('Connexion Microsoft 365 indisponible.');
  };

  return (
    <div className="flex min-h-screen flex-col bg-fond lg:flex-row">
      {/* Panneau de marque : graphite, photo de chantier assombrie. */}
      <section className="relative overflow-hidden bg-menu-haut text-white lg:flex lg:w-[46%] lg:flex-col xl:w-1/2">
        <img
          src="/images/connexion-tombereau.webp"
          alt=""
          aria-hidden="true"
          className="absolute inset-0 h-full w-full object-cover object-left-bottom opacity-35"
        />
        <div className="absolute inset-0 bg-gradient-to-b from-menu-haut/70 via-menu-haut/60 to-menu-bas" aria-hidden="true" />
        <div className="absolute inset-x-0 top-0 h-1 bg-menu-accent" aria-hidden="true" />

        <div className="relative z-10 flex flex-1 flex-col px-6 py-6 sm:px-10 lg:px-12 lg:py-10">
          <div className="flex items-center gap-3">
            <Embleme className="h-11 w-11 rounded-lg sm:h-12 sm:w-12" />
            <div>
              <p className="text-2xl font-bold tracking-tight">{NOM_PRODUIT}</p>
              <p className="text-xs font-semibold uppercase tracking-[0.14em] text-menu-texte-2">Transport de bauxite</p>
            </div>
          </div>

          <div className="mt-10 hidden max-w-xl lg:block">
            <p className="text-3xl font-bold leading-tight tracking-tight xl:text-4xl">{DESCRIPTION_PRODUIT}</p>
            <p className="mt-4 text-base text-menu-texte">
              De la planification du poste à l'encaissement : chaque tonne et chaque montant remontent à leurs rotations, relevés et tickets.
            </p>
            <ul className="mt-8 space-y-3">
              {CHAINE.map(({ icone: Icone, texte }) => (
                <li key={texte} className="flex items-center gap-3 text-sm text-menu-texte">
                  <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-md bg-white/10 text-menu-accent">
                    <Icone className="h-[18px] w-[18px]" strokeWidth={1.8} aria-hidden="true" />
                  </span>
                  {texte}
                </li>
              ))}
            </ul>
          </div>

          <p className="mt-auto hidden pt-10 font-mono text-xs text-menu-texte-2 lg:block" title={version.detail}>v{version.court}</p>
        </div>
      </section>

      {/* Formulaire */}
      <section className="flex flex-1 items-start justify-center px-4 py-8 sm:items-center sm:px-8 lg:py-12">
        <div className="w-full max-w-md">
          <div className="rounded-xl border border-bordure bg-surface px-6 py-8 shadow-flottant sm:px-9">
            <h1 className="text-2xl font-bold tracking-tight text-texte">Connexion à {NOM_PRODUIT}</h1>
            <p className="mt-1 text-sm text-texte-3">Accédez à votre espace d'exploitation.</p>

            {error && (
              <div role="alert" className="mt-5 flex items-start gap-3 rounded-lg bg-danger-doux p-3 ring-1 ring-inset ring-danger-point/30">
                <AlertCircle className="mt-0.5 h-5 w-5 flex-shrink-0 text-danger-texte" aria-hidden="true" />
                <p className="text-sm font-medium text-danger-texte">{error}</p>
              </div>
            )}

            <form onSubmit={handleSubmit} className="mt-6 space-y-5">
              <div>
                <label htmlFor="connexion-email" className="mb-1.5 block text-sm font-semibold text-texte-2">
                  Adresse e-mail
                </label>
                <div className="relative">
                  <Mail className="pointer-events-none absolute left-3.5 top-1/2 h-5 w-5 -translate-y-1/2 text-texte-3" aria-hidden="true" />
                  <input
                    id="connexion-email"
                    type="email"
                    required
                    value={formData.email}
                    onChange={(e) => setFormData({ ...formData, email: e.target.value })}
                    className={`${champ} pr-4`}
                    placeholder="votre@email.com"
                    autoComplete="email"
                  />
                </div>
              </div>

              <div>
                <label htmlFor="connexion-mdp" className="mb-1.5 block text-sm font-semibold text-texte-2">
                  Mot de passe
                </label>
                <div className="relative">
                  <Lock className="pointer-events-none absolute left-3.5 top-1/2 h-5 w-5 -translate-y-1/2 text-texte-3" aria-hidden="true" />
                  <input
                    id="connexion-mdp"
                    type={showPassword ? 'text' : 'password'}
                    required
                    value={formData.password}
                    onChange={(e) => setFormData({ ...formData, password: e.target.value })}
                    className={`${champ} pr-12`}
                    placeholder="••••••••"
                    autoComplete="current-password"
                  />
                  <button
                    type="button"
                    onClick={() => setShowPassword(!showPassword)}
                    aria-label={showPassword ? 'Masquer le mot de passe' : 'Afficher le mot de passe'}
                    className="absolute right-1.5 top-1/2 flex h-10 w-10 -translate-y-1/2 items-center justify-center rounded-md text-texte-3 hover:bg-surface-2 hover:text-texte"
                  >
                    {showPassword ? <Eye className="h-5 w-5" /> : <EyeOff className="h-5 w-5" />}
                  </button>
                </div>
              </div>

              <div className="flex flex-wrap items-center justify-between gap-3 text-sm">
                <label className="flex min-h-10 cursor-pointer items-center gap-2 text-texte-2">
                  <input
                    type="checkbox"
                    checked={souvenir}
                    onChange={(e) => setSouvenir(e.target.checked)}
                    className="h-5 w-5 rounded accent-action"
                  />
                  Se souvenir de moi
                </label>
                <button
                  type="button"
                  onClick={() => setAide(aide === 'oubli' ? null : 'oubli')}
                  aria-expanded={aide === 'oubli'}
                  className="min-h-10 font-medium text-lien underline underline-offset-2 hover:text-action-survol"
                >
                  Mot de passe oublié ?
                </button>
              </div>

              {aide === 'oubli' && (
                <p className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
                  La réinitialisation par e-mail n'est pas encore activée. Demandez à l'administrateur de la
                  plateforme de vous attribuer un nouveau mot de passe.
                </p>
              )}

              <button
                type="submit"
                disabled={loading}
                className="flex min-h-12 w-full items-center justify-center gap-3 rounded-md bg-action px-6 py-3 text-base font-bold text-action-texte shadow-sm transition hover:bg-action-survol disabled:cursor-not-allowed disabled:opacity-60"
              >
                {loading ? (
                  <>
                    <span className="h-5 w-5 animate-spin rounded-full border-2 border-white border-t-transparent" aria-hidden="true" />
                    <span>Connexion en cours...</span>
                  </>
                ) : (
                  <>
                    <LogIn className="h-5 w-5" aria-hidden="true" />
                    <span>Se connecter</span>
                  </>
                )}
              </button>
            </form>

            {MICROSOFT_ACTIF && (
              <>
                <div className="my-5 flex items-center gap-4 text-sm text-texte-3">
                  <span className="h-px flex-1 bg-bordure" />ou<span className="h-px flex-1 bg-bordure" />
                </div>
                <button
                  type="button"
                  onClick={connexionMicrosoft}
                  className="flex min-h-12 w-full items-center justify-center gap-3 rounded-md border border-bordure-forte bg-surface px-6 py-3 font-semibold text-texte transition hover:bg-surface-2"
                >
                  <LogoMicrosoft /> Se connecter avec Microsoft 365
                </button>
              </>
            )}

            <div className="mt-6 flex flex-wrap items-center justify-center gap-x-4 gap-y-2 border-t border-bordure pt-5 text-sm text-texte-3">
              <span className="flex items-center gap-1.5">
                <ShieldCheck className="h-4 w-4 text-succes-texte" aria-hidden="true" /> Connexion sécurisée (HTTPS)
              </span>
              <button type="button" onClick={() => setAide(aide === 'aide' ? null : 'aide')} aria-expanded={aide === 'aide'}
                className="flex min-h-10 items-center gap-1.5 hover:text-texte">
                <HelpCircle className="h-4 w-4" aria-hidden="true" /> Besoin d'aide ?
              </button>
            </div>
            {aide === 'aide' && (
              <p className="mt-3 rounded-lg bg-surface-2 p-3 text-center text-sm text-texte-2">
                Les comptes sont créés par l'administrateur de la plateforme. En cas de problème d'accès,
                contactez-le.
              </p>
            )}
            <TelechargementAndroid />
          </div>
          <p className="mt-4 text-center font-mono text-xs text-texte-3 lg:hidden" title={version.detail}>v{version.court}</p>
        </div>
      </section>
    </div>
  );
};
