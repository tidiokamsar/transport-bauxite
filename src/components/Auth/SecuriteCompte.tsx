import { useCallback, useEffect, useState } from 'react';
import { demanderConfirmation } from '../ui/confirmation';
import { KeyRound, ShieldCheck, ShieldOff, Trash2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Puce } from '../ui/Panneau';
import { codeValide, nettoyerCode, urlQrCode } from './mfa';
import { Delegations } from '../Settings/Delegations';
import { TexteErreur } from '../ui/Etats';

// Securite du compte (D-045) : inscription d'un facteur TOTP, liste et
// retrait des facteurs. L'administrateur active ensuite l'exigence aal2 pour
// les operations sensibles (reglage settings mfa_exige, garde serveur D-040).
// Ecriture par definir_reglage (lot T2, D-200 proposee) : administrateur,
// motif obligatoire, journal ; l'activation n'est acceptee que d'une session
// deja verifiee en deux etapes (aal2). L'activation est une decision du
// proprietaire (KD-17, « toujours demander »).

interface Facteur { id: string; friendly_name?: string; factor_type: string; status: string; created_at: string }
interface Inscription { id: string; qr: string; secret: string }

export const SecuriteCompte = () => {
  const { profile } = useAuth();
  const estAdmin = profile?.role === 'admin';
  const [facteurs, setFacteurs] = useState<Facteur[] | null>(null);
  const [niveau, setNiveau] = useState<string | null>(null);
  const [inscription, setInscription] = useState<Inscription | null>(null);
  const [code, setCode] = useState('');
  const [mfaExige, setMfaExige] = useState<boolean | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [motifExigence, setMotifExigence] = useState('');

  const charger = useCallback(async () => {
    const [f, a] = await Promise.all([supabase.auth.mfa.listFactors(), supabase.auth.mfa.getAuthenticatorAssuranceLevel()]);
    if (f.error) setErreur(f.error.message);
    setFacteurs(((f.data?.all ?? []) as Facteur[]).filter((x) => x.factor_type === 'totp'));
    setNiveau(a.data?.currentLevel ?? null);
    if (estAdmin) {
      const { data } = await supabase.from('settings').select('value').eq('key', 'mfa_exige').maybeSingle();
      setMfaExige((data?.value as { value?: string } | null)?.value === 'true');
    }
  }, [estAdmin]);
  useEffect(() => { charger(); }, [charger]);

  const verifies = (facteurs ?? []).filter((f) => f.status === 'verified');

  const commencer = async () => {
    setEnCours(true); setErreur(''); setMessage('');
    // Un facteur non verifie d'une tentative precedente est retire d'abord.
    for (const f of (facteurs ?? []).filter((x) => x.status !== 'verified')) await supabase.auth.mfa.unenroll({ factorId: f.id });
    const { data, error } = await supabase.auth.mfa.enroll({ factorType: 'totp', issuer: 'SIGTB', friendlyName: `SIGTB ${new Date().toLocaleDateString('fr-FR')}` });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setInscription({ id: data.id, qr: data.totp.qr_code, secret: data.totp.secret });
    setCode('');
  };
  const confirmer = async () => {
    if (!inscription) return;
    setEnCours(true); setErreur('');
    const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId: inscription.id, code: nettoyerCode(code) });
    setEnCours(false);
    if (error) { setErreur('Code refusé : vérifiez l\'heure de votre téléphone et réessayez.'); return; }
    setInscription(null); setMessage('Double authentification activée pour votre compte.');
    await charger();
  };
  const retirer = async (f: Facteur) => {
    if (!await demanderConfirmation({ titre: 'Retirer le facteur', message: 'Retirer ce facteur ? Votre compte ne sera plus protégé par la double authentification.', confirmer: 'Retirer', danger: true })) return;
    const { error } = await supabase.auth.mfa.unenroll({ factorId: f.id });
    if (error) { setErreur(`Retrait impossible : ${error.message}. Reconnectez-vous avec votre code puis réessayez.`); return; }
    setMessage('Facteur retiré.'); await charger();
  };
  const basculerExigence = async (actif: boolean) => {
    const texte = actif
      ? 'Exiger la double authentification pour les droits, les rectifications de tickets et la signature des factures ? Les comptes concernés doivent avoir inscrit leur facteur, sinon ces opérations leur seront refusées.'
      : 'Lever l\'exigence de double authentification pour les opérations sensibles ?';
    if (!await demanderConfirmation({ titre: 'Double authentification', message: texte, confirmer: actif ? 'Exiger' : 'Lever l\'exigence' })) return;
    const { error } = await supabase.rpc('definir_reglage', { p_cle: 'mfa_exige', p_valeur: String(actif), p_motif: motifExigence.trim() });
    if (error) { setErreur(error.message); return; }
    setMotifExigence('');
    setMessage(actif ? 'Exigence activée.' : 'Exigence levée.'); await charger();
  };

  return <div className="space-y-5">
    <header>
      <h2 className="text-2xl font-black text-texte">Sécurité du compte</h2>
      <p className="text-sm text-texte-3">Double authentification par application (Google Authenticator, Microsoft Authenticator, Authy…).</p>
    </header>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

    <Panneau titre="Double authentification">
      <p className="mb-3 text-sm">État : {verifies.length > 0 ? <Puce teinte="vert">Activée</Puce> : <Puce teinte="orange">Non activée</Puce>}
        <span className="ml-2 text-texte-3">Session actuelle : {niveau === 'aal2' ? 'vérifiée en deux étapes' : 'mot de passe seul'}</span></p>
      {facteurs && verifies.length > 0 && <ul className="mb-3 divide-y divide-bordure text-sm">{verifies.map((f) => <li key={f.id} className="flex items-center justify-between py-2">
        <span className="flex items-center gap-2"><KeyRound className="h-4 w-4 text-texte-3" /> {f.friendly_name ?? 'Application d\'authentification'} · inscrit le {new Date(f.created_at).toLocaleDateString('fr-FR')}</span>
        <button onClick={() => retirer(f)} className="flex items-center gap-1 rounded border border-bordure-forte px-2 py-1 text-xs"><Trash2 className="h-3 w-3" /> Retirer</button></li>)}</ul>}
      {!inscription && verifies.length === 0 && <button disabled={enCours || facteurs === null} onClick={commencer} className="flex items-center gap-2 rounded-lg bg-action px-4 py-2 text-sm font-bold text-action-texte disabled:opacity-50"><ShieldCheck className="h-4 w-4" /> Activer la double authentification</button>}
      {inscription && <div className="space-y-3">
        <ol className="list-decimal space-y-1 pl-5 text-sm text-texte-2">
          <li>Scannez ce code avec votre application d'authentification.</li>
          <li>Saisissez le code à 6 chiffres qu'elle affiche.</li>
        </ol>
        <img src={urlQrCode(inscription.qr)} alt="QR code d'inscription" className="h-48 w-48 rounded border border-bordure" />
        <label className="block text-xs text-texte-3">Clé à saisir si le scan est impossible
          <input type="password" readOnly value={inscription.secret} onFocus={(e) => { e.currentTarget.type = 'text'; }} className="mt-1 w-full max-w-sm rounded border border-bordure-forte px-3 py-2 font-mono text-sm" /></label>
        <div className="flex items-end gap-2">
          <label className="text-sm">Code<input aria-label="Code de confirmation" inputMode="numeric" autoComplete="one-time-code" value={code} onChange={(e) => setCode(e.target.value)} className="mt-1 w-36 rounded border border-bordure-forte px-3 py-2 font-mono" /></label>
          <button disabled={enCours || !codeValide(code)} onClick={confirmer} className="rounded-lg bg-action px-4 py-2 text-sm font-bold text-action-texte disabled:opacity-50">Confirmer</button>
          <button onClick={() => setInscription(null)} className="rounded-lg border border-bordure-forte px-4 py-2 text-sm">Annuler</button>
        </div>
      </div>}
    </Panneau>

    {estAdmin && <Panneau titre="Exigence pour les opérations sensibles (administrateur)">
      <p className="mb-3 text-sm text-texte-2">Quand l'exigence est active, le serveur refuse sans session vérifiée en deux étapes : la modification des droits par utilisateur, la rectification d'un ticket de pesée CBG et la signature d'une facture. Activez-la après l'inscription du facteur de chaque compte concerné (administrateur, directeur, chargé de contrats).</p>
      <p className="mb-3 text-sm text-attention-texte">L'activation est une décision du propriétaire : elle n'est acceptée que depuis une session déjà vérifiée en deux étapes, avec un motif conservé au journal.</p>
      <p className="mb-3 text-sm">État : {mfaExige === null ? '…' : mfaExige ? <Puce teinte="vert">Exigée</Puce> : <Puce teinte="gris">Non exigée</Puce>}</p>
      {mfaExige !== null && <label className="mb-3 block text-sm">Motif *
        <input aria-label="Motif du changement d'exigence" value={motifExigence} onChange={(e) => setMotifExigence(e.target.value)} className="mt-1 w-full max-w-lg rounded border border-bordure-forte px-3 py-2 text-sm" /></label>}
      {mfaExige === false && <button onClick={() => basculerExigence(true)} disabled={verifies.length === 0 || niveau !== 'aal2' || !motifExigence.trim()} title={verifies.length === 0 ? 'Activez d\'abord la double authentification de votre compte' : niveau !== 'aal2' ? 'Reconnectez-vous avec votre second facteur' : !motifExigence.trim() ? 'Motif obligatoire' : undefined} className="flex items-center gap-2 rounded-lg bg-texte px-4 py-2 text-sm font-bold text-surface disabled:opacity-50"><ShieldCheck className="h-4 w-4" /> Exiger</button>}
      {mfaExige && <button onClick={() => basculerExigence(false)} disabled={!motifExigence.trim()} title={!motifExigence.trim() ? 'Motif obligatoire' : undefined} className="flex items-center gap-2 rounded-lg border border-bordure-forte px-4 py-2 text-sm disabled:opacity-50"><ShieldOff className="h-4 w-4" /> Lever l'exigence</button>}
    </Panneau>}

    <Delegations />
  </div>;
};
