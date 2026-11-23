import { useEffect, useMemo, useState } from 'react';
import { Eye, EyeOff } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { routeListe } from '../ui/routeur';
import { libelleModule } from './organisation';

// Compte utilisateur en pleine page (lot T4 restes, remplace UserModal) :
// /admin/utilisateurs/nouveau et /admin/utilisateurs/<id>/modifier. Memes
// ecritures qu'avant : fonction admin-utilisateurs (creation, mot de passe),
// modifier_profil_utilisateur, changer_role_compte, definir_site_compte et
// definir_droit_module, chacune avec son motif (D-036, D-079, D-200
// proposee). Garde des changements non enregistres par PageFormulaire.

const VUE = 'admin-utilisateurs';

interface Saisie {
  email: string;
  password: string;
  full_name: string;
  phone: string;
  role: string;
  department: string;
  photo_url: string;
  status: string;
  site: string;
  /** Perimetre global (tous les sites) : choix explicite et motive (D-079). */
  global: boolean;
  motifGlobal: string;
  motifDroits: string;
  /** Motif d'une modification du profil ou du role d'un compte existant (lot T2, D-200 proposee). */
  motifProfil: string;
}

const VIDE: Saisie = {
  email: '', password: '', full_name: '', phone: '', role: 'driver', department: 'Opérations', photo_url: '',
  status: 'active', site: '', global: false, motifGlobal: '', motifDroits: '', motifProfil: '',
};

type ChampsProfil = Pick<Saisie, 'full_name' | 'phone' | 'department' | 'photo_url' | 'role'>;
const PROFIL_VIDE: ChampsProfil = { full_name: '', phone: '', department: '', photo_url: '', role: '' };

// Roles de l'enum user_role (D-010, D-012) ; les droits de chacun sont
// ceux de la matrice role_permissions, appliques par le serveur (D-021).
const ROLES = [
  { value: 'admin', label: 'Administrateur' },
  { value: 'director', label: 'Directeur' },
  { value: 'operations_manager', label: 'Responsable des opérations' },
  { value: 'fleet_manager', label: 'Responsable de flotte' },
  { value: 'maintenance_chief', label: 'Chef de maintenance' },
  { value: 'logistician', label: 'Logisticien' },
  { value: 'accountant', label: 'Comptable' },
  { value: 'contract_manager', label: 'Chargé de contrats et facturation' },
  { value: 'driver', label: 'Chauffeur' },
];

const DEPARTEMENTS = ['Direction', 'Opérations', 'Maintenance', 'Comptabilité', 'Ressources Humaines', 'Logistique', 'Sécurité'];

const LONGUEUR_MOT_DE_PASSE = 12;

interface DroitModule {
  module: string;
  role_lecture: boolean;
  role_ecriture: boolean;
  niveau_attribue: string | null;
}

const libelleNiveauRole = (droit: DroitModule) => {
  if (droit.role_ecriture) return 'Rôle : lecture et écriture';
  if (droit.role_lecture) return 'Rôle : lecture';
  return 'Rôle : aucun accès';
};

/** Appel de la fonction serveur de gestion des comptes (admin seulement). */
const gererCompte = async (corps: Record<string, unknown>) => {
  const { data, error } = await supabase.functions.invoke('admin-utilisateurs', { body: corps });
  if (error) {
    let message = 'Opération refusée par le serveur';
    try {
      const detail = await (error as { context?: Response }).context?.json();
      if (detail?.erreur) message = detail.erreur;
    } catch {
      // Reponse sans corps JSON : message generique.
    }
    throw new Error(message);
  }
  return data as { id: string };
};

export const PageCompte = ({ id }: { id?: string }) => {
  const [chargement, setChargement] = useState(Boolean(id));
  const [erreurChargement, setErreurChargement] = useState('');
  const [voirMotDePasse, setVoirMotDePasse] = useState(false);
  const [droitsModules, setDroitsModules] = useState<DroitModule[]>([]);
  const [choixDroits, setChoixDroits] = useState<Record<string, string>>({});
  const [sites, setSites] = useState<{ id: string; name: string }[]>([]);
  const [erreurSites, setErreurSites] = useState('');
  const [siteInitial, setSiteInitial] = useState('');
  const [profilInitial, setProfilInitial] = useState<ChampsProfil>(PROFIL_VIDE);
  const [origine, setOrigine] = useState<Saisie>(VIDE);
  const [saisie, setSaisie] = useState<Saisie>(VIDE);
  const maj = (partiel: Partial<Saisie>) => setSaisie((s) => ({ ...s, ...partiel }));

  useEffect(() => {
    supabase.from('sites').select('id, name, is_active').order('name')
      .then(({ data, error }) => {
        if (error) setErreurSites(`Sites indisponibles : ${error.message}`);
        setSites(((data as { id: string; name: string; is_active: boolean | null }[] | null) ?? [])
          .filter((s) => s.is_active !== false));
      });
  }, []);

  useEffect(() => {
    if (!id) return;
    let actif = true;
    (async () => {
      const { data, error } = await supabase.from('profiles').select('*').eq('id', id).maybeSingle();
      if (!actif) return;
      if (error) { setErreurChargement(`Compte indisponible : ${error.message}`); setChargement(false); return; }
      if (!data) { setErreurChargement('Compte introuvable ou hors de votre périmètre.'); setChargement(false); return; }
      const lue: Saisie = {
        ...VIDE,
        email: data.email || '', full_name: data.full_name || '', phone: data.phone || '', role: data.role || 'driver',
        department: data.department || 'Opérations', photo_url: data.photo_url || '', status: data.status || 'active',
        site: data.site_id || '', global: !data.site_id,
      };
      setSaisie(lue);
      setOrigine(lue);
      setSiteInitial(data.site_id || '');
      setProfilInitial({ full_name: lue.full_name, phone: lue.phone, department: lue.department, photo_url: lue.photo_url, role: lue.role });
      const { data: droits, error: erreurDroits } = await supabase
        .from('v_droits_modules')
        .select('module, role_lecture, role_ecriture, niveau_attribue')
        .eq('utilisateur', id)
        .order('module');
      if (!actif) return;
      if (erreurDroits) { setErreurChargement(`Droits indisponibles : ${erreurDroits.message}`); setChargement(false); return; }
      const liste = (droits as DroitModule[] | null) ?? [];
      setDroitsModules(liste);
      setChoixDroits(Object.fromEntries(liste.map((d) => [d.module, d.niveau_attribue ?? 'defaut'])));
      setChargement(false);
    })();
    return () => { actif = false; };
  }, [id]);

  // Droits specifiques (D-036) : seuls les modules changes partent.
  const changementsDroits = Object.entries(choixDroits).filter(([module, niveau]) => {
    const droit = droitsModules.find((d) => d.module === module);
    return niveau !== (droit?.niveau_attribue ?? 'defaut');
  });
  const perimetreChange = saisie.global ? siteInitial !== '' : saisie.site !== siteInitial;
  const profilChange = Boolean(id) && (['full_name', 'phone', 'department', 'photo_url'] as const)
    .some((k) => saisie[k].trim() !== profilInitial[k].trim());
  const roleChange = Boolean(id) && saisie.role !== profilInitial.role;
  const modifie = JSON.stringify(saisie) !== JSON.stringify(origine) || changementsDroits.length > 0;

  const erreurs = useMemo(() => {
    const e: string[] = [];
    if (!id && !saisie.email.trim()) e.push('Email obligatoire.');
    if (!id && saisie.password.length < LONGUEUR_MOT_DE_PASSE) e.push(`Mot de passe : ${LONGUEUR_MOT_DE_PASSE} caractères au moins.`);
    if (id && saisie.password && saisie.password.length < LONGUEUR_MOT_DE_PASSE) e.push(`Nouveau mot de passe : ${LONGUEUR_MOT_DE_PASSE} caractères au moins.`);
    if (!saisie.full_name.trim()) e.push('Nom complet obligatoire.');
    // Perimetre : un site, ou le global explicite et motive (D-079).
    if (saisie.global) {
      if ((!id || perimetreChange) && !saisie.motifGlobal.trim()) e.push('Compte global : motif obligatoire.');
    } else if (!saisie.site) e.push("Site d'affectation obligatoire (ou cocher « compte global » avec un motif).");
    if (changementsDroits.length > 0 && !saisie.motifDroits.trim()) e.push('Motif du changement de droits obligatoire.');
    if ((profilChange || roleChange) && !saisie.motifProfil.trim()) e.push('Motif de la modification du compte obligatoire (conservé au journal).');
    return e;
  }, [id, saisie, perimetreChange, changementsDroits.length, profilChange, roleChange]);

  const enregistrer = async (): Promise<{ erreur: string } | { vers: string }> => {
    try {
      if (id) {
        // Profil, role, statut et site : chacun sa fonction serveur (motif et
        // journal) ; rien ne part sans changement.
        if (profilChange) {
          const { error } = await supabase.rpc('modifier_profil_utilisateur', {
            p_utilisateur: id,
            p_donnees: { full_name: saisie.full_name, phone: saisie.phone, department: saisie.department, photo_url: saisie.photo_url },
            p_motif: saisie.motifProfil.trim(),
          });
          if (error) throw error;
        }
        if (roleChange) {
          const { error } = await supabase.rpc('changer_role_compte', { p_utilisateur: id, p_role: saisie.role, p_motif: saisie.motifProfil.trim() });
          if (error) throw error;
        }
        if (perimetreChange) {
          const { error } = await supabase.rpc('definir_site_compte', {
            p_utilisateur: id,
            p_site: saisie.global ? null : saisie.site,
            p_motif: saisie.global ? saisie.motifGlobal.trim() : null,
          });
          if (error) throw error;
        }
        if (saisie.password) await gererCompte({ action: 'mot_de_passe', user_id: id, password: saisie.password });
        await supabase.rpc('log_user_activity', {
          p_action: 'user_updated',
          p_details: { user_id: id, changes: { ...saisie, password: undefined }, mot_de_passe_change: !!saisie.password },
        });
        // Chaque changement de droit part par la fonction serveur qui journalise.
        for (const [module, niveau] of changementsDroits) {
          const { error } = await supabase.rpc('definir_droit_module', {
            p_utilisateur: id, p_module: module, p_niveau: niveau, p_motif: saisie.motifDroits.trim(),
          });
          if (error) throw error;
        }
      } else {
        const cree = await gererCompte({
          action: 'creer',
          email: saisie.email,
          password: saisie.password,
          full_name: saisie.full_name,
          phone: saisie.phone,
          role: saisie.role,
          department: saisie.department,
          site_id: saisie.global ? null : saisie.site,
          global: saisie.global,
          motif_global: saisie.global ? saisie.motifGlobal.trim() : null,
        });
        await supabase.rpc('log_user_activity', {
          p_action: 'user_created',
          p_details: { user_id: cree.id, email: saisie.email, role: saisie.role, site_id: saisie.global ? null : saisie.site },
        });
      }
      return { vers: routeListe(VUE) };
    } catch (error) {
      const message = error && typeof error === 'object' && 'message' in error
        ? String((error as { message: unknown }).message) : 'erreur inconnue';
      return { erreur: message };
    }
  };

  return (
    <PageFormulaire
      vue={VUE}
      module="Utilisateurs"
      titre={id ? 'Modifier le compte' : 'Nouveau compte'}
      reference={id ? (origine.full_name || origine.email || 'Compte') : undefined}
      id={id}
      description={id ? 'Chaque changement part par sa fonction serveur, avec son motif, et reste au journal des comptes.' : 'Le compte est créé par la fonction serveur d\'administration ; il ne lit que son site, sauf compte global motivé.'}
      modifie={modifie}
      erreurs={erreurs}
      onSoumettre={enregistrer}
      libelleSoumettre={id ? 'Mettre à jour' : 'Créer'}
      chargement={chargement}
      erreurChargement={erreurChargement}
    >
      <SectionFormulaire titre="Identité">
        {!id && (
          <ChampPage libelle="Email *">
            <input type="email" value={saisie.email} onChange={(e) => maj({ email: e.target.value })} className={CHAMP_FENETRE} placeholder="utilisateur@exemple.com" autoComplete="off" />
          </ChampPage>
        )}
        <div>
          <ChampPage libelle={id ? 'Nouveau mot de passe (facultatif)' : 'Mot de passe *'} aide={`${LONGUEUR_MOT_DE_PASSE} caractères minimum.`}>
            <input type={voirMotDePasse ? 'text' : 'password'} value={saisie.password} onChange={(e) => maj({ password: e.target.value })}
              className={CHAMP_FENETRE} placeholder={id ? 'Laisser vide pour ne pas le changer' : '12 caractères minimum'} autoComplete="new-password" />
          </ChampPage>
          <button type="button" onClick={() => setVoirMotDePasse(!voirMotDePasse)} className="mt-1 inline-flex items-center gap-1 text-xs text-texte-3 hover:text-texte">
            {voirMotDePasse ? <EyeOff className="h-3.5 w-3.5" aria-hidden="true" /> : <Eye className="h-3.5 w-3.5" aria-hidden="true" />}
            {voirMotDePasse ? 'Masquer le mot de passe' : 'Afficher le mot de passe'}
          </button>
        </div>
        <ChampPage libelle="Nom complet *">
          <input type="text" value={saisie.full_name} onChange={(e) => maj({ full_name: e.target.value })} className={CHAMP_FENETRE} placeholder="Jean Dupont" />
        </ChampPage>
        <ChampPage libelle="Téléphone">
          <input type="tel" value={saisie.phone} onChange={(e) => maj({ phone: e.target.value })} className={CHAMP_FENETRE} placeholder="+224 XXX XX XX XX" />
        </ChampPage>
        <ChampPage libelle="Photo URL">
          <input type="url" value={saisie.photo_url} onChange={(e) => maj({ photo_url: e.target.value })} className={CHAMP_FENETRE} placeholder="https://exemple.com/photo.jpg" />
        </ChampPage>
      </SectionFormulaire>

      <SectionFormulaire titre="Rôle et périmètre">
        <ChampPage libelle="Rôle *">
          <select value={saisie.role} onChange={(e) => maj({ role: e.target.value })} className={CHAMP_FENETRE}>
            {ROLES.map((r) => <option key={r.value} value={r.value}>{r.label}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Département *">
          <select value={saisie.department} onChange={(e) => maj({ department: e.target.value })} className={CHAMP_FENETRE}>
            {DEPARTEMENTS.map((d) => <option key={d} value={d}>{d}</option>)}
          </select>
        </ChampPage>
        <div>
          <ChampPage libelle={`Site d'affectation (D-038)${saisie.global ? '' : ' *'}`} erreur={erreurSites || null}>
            <select value={saisie.global ? '' : saisie.site} disabled={saisie.global} onChange={(e) => maj({ site: e.target.value })} className={`${CHAMP_FENETRE} disabled:bg-surface-2`}>
              <option value="">{saisie.global ? 'Tous les sites (compte global)' : 'Choisir un site'}</option>
              {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
            </select>
          </ChampPage>
          <label className="mt-2 flex items-center gap-2 text-sm text-texte-2">
            <input type="checkbox" checked={saisie.global} onChange={(e) => maj({ global: e.target.checked })} />
            Compte global (lit tous les sites)
          </label>
        </div>
        {saisie.global && (!id || perimetreChange) && (
          <ChampPage libelle="Motif du périmètre global *" aide="Un compte global lit les données de tous les sites : le choix est journalisé avec ce motif.">
            <input value={saisie.motifGlobal} onChange={(e) => maj({ motifGlobal: e.target.value })} className={CHAMP_FENETRE} placeholder="Ex. direction générale, supervision de tous les sites" />
          </ChampPage>
        )}
        {(profilChange || roleChange) && (
          <ChampPage libelle="Motif de la modification du compte *" aide="Conservé au journal des comptes (noms des champs modifiés, ancien et nouveau rôle).">
            <input value={saisie.motifProfil} onChange={(e) => maj({ motifProfil: e.target.value })} className={CHAMP_FENETRE} placeholder="Ex. changement de poste, correction du nom" />
          </ChampPage>
        )}
        {id && (
          <p className="text-sm text-texte-2 sm:col-span-2">
            Statut : <b>{saisie.status === 'active' ? 'Actif' : saisie.status === 'suspended' ? 'Suspendu' : 'Inactif'}</b>
            {' '}(se change par « Désactiver » ou « Réactiver » dans la liste des comptes, avec un motif).
          </p>
        )}
      </SectionFormulaire>

      {id && droitsModules.length > 0 && (
        <fieldset className="min-w-0 rounded-2xl border border-bordure bg-surface p-4 shadow-carte sm:p-5">
          <legend className="px-1 font-bold text-texte">Droits d'accès aux modules</legend>
          <p className="mb-2 text-xs text-texte-3">
            Les droits du rôle s'appliquent par défaut ; une attribution spécifique prime sur lui (D-036).
            Chaque changement est journalisé par le serveur avec son motif.
          </p>
          <div className="max-h-96 divide-y divide-bordure overflow-y-auto rounded-lg border border-bordure">
            {droitsModules.map((droit) => (
              <div key={droit.module} className="flex items-center justify-between gap-3 px-3 py-2">
                <div>
                  <div className="text-sm text-texte">{libelleModule(droit.module)}</div>
                  <div className="text-xs text-texte-3">{libelleNiveauRole(droit)}</div>
                </div>
                <select aria-label={`Droits ${libelleModule(droit.module)}`} value={choixDroits[droit.module] ?? 'defaut'}
                  onChange={(e) => setChoixDroits({ ...choixDroits, [droit.module]: e.target.value })}
                  className="rounded-lg border border-bordure-forte bg-surface px-3 py-1.5 text-sm text-texte">
                  <option value="defaut">Défaut du rôle</option>
                  <option value="lecture">Lecture</option>
                  <option value="ecriture">Écriture</option>
                  <option value="aucun">Aucun accès</option>
                </select>
              </div>
            ))}
          </div>
          {changementsDroits.length > 0 && (
            <ChampPage libelle="Motif du changement de droits *" className="mt-3">
              <input value={saisie.motifDroits} onChange={(e) => maj({ motifDroits: e.target.value })} className={CHAMP_FENETRE} placeholder="Ex. remplacement pendant un congé" />
            </ChampPage>
          )}
        </fieldset>
      )}
    </PageFormulaire>
  );
};
