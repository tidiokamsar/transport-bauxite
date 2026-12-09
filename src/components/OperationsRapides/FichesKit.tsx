import { ArrowRight, ClipboardCheck, GraduationCap, NotebookPen, Scale, ShieldAlert, ShieldCheck, Truck } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';

// Fiches terrain du kit de recentrage, en version numerique (D-286, R2, R8).
// Chaque carte dit qui remplit, quand, ou la fiche s'enregistre et ce qu'elle
// alimente dans les autres modules. Une fiche pas encore construite est
// annoncee comme telle : aucun bouton, aucune donnee simulee.

type Etat = 'en_service' | 'partiel' | 'a_venir';

interface FicheKit {
  code: string;
  titre: string;
  Icone: LucideIcon;
  qui: string;
  quand: string;
  vers?: string;
  enregistre: string;
  alimente: { libelle: string; vers: string }[];
  etat: Etat;
  remarque?: string;
}

const FICHES_KIT: FicheKit[] = [
  {
    code: 'HSEC 1', titre: 'Prise de poste conducteur', Icone: ShieldCheck, qui: 'Agent HSEC', quand: 'Avant chaque prise de poste',
    vers: '#/prises-poste', enregistre: 'Prises de poste HSE (EPI, alcoolémie, stupéfiants, fatigue, aptitude calculée)',
    alimente: [{ libelle: 'Dispatch : un conducteur inapte ou non contrôlé ne peut pas être affecté', vers: '#/dispatch' }],
    etat: 'en_service',
  },
  {
    code: 'HSEC 2', titre: 'Inspection pré-opérationnelle', Icone: ClipboardCheck, qui: 'Conducteur ou agent HSEC', quand: 'Avant le premier départ du camion',
    vers: '#/controles-depart', enregistre: 'Contrôles avant départ (points par famille d\'engin, défauts bloquants)',
    alimente: [
      { libelle: 'Dispatch et départ : camion non conforme bloqué', vers: '#/dispatch' },
      { libelle: 'Maintenance : un défaut se lève par une autre personne', vers: '#/maintenance' },
    ],
    etat: 'en_service',
  },
  {
    code: 'Pointage', titre: 'Pointage chargement', Icone: Truck, qui: 'Pointeur', quand: 'Arrivée et départ de chaque camion à la zone de chargement',
    vers: '#/saisie-chargement', enregistre: 'Étapes du voyage (heure du téléphone, observation, photo)',
    alimente: [
      { libelle: 'Voyages et rotations', vers: '#/trips' },
      { libelle: 'Cycles et files d\'attente', vers: '#/cycles' },
    ],
    etat: 'en_service',
    remarque: 'Une immobilisation ou panne se déclare par « Signaler une panne ».',
  },
  {
    code: 'Pesage', titre: 'Pesage pont-bascule', Icone: Scale, qui: 'Pointeur au pont-bascule', quand: 'À chaque passage chargé',
    vers: '#/saisie-dechargement', enregistre: 'Ticket CBG du voyage (numéro, poids brut et net, photo), écart signalé',
    alimente: [
      { libelle: 'Pesée CBG et rapprochement', vers: '#/tickets-cbg' },
      { libelle: 'Réconciliation puis facture CBG', vers: '#/reconciliation' },
    ],
    etat: 'en_service',
  },
  {
    code: 'HSEC 3', titre: 'Déclaration d\'événement', Icone: ShieldAlert, qui: 'Tout agent', quand: 'Dès qu\'un incident, presque-accident ou constat survient',
    vers: '#/incidents', enregistre: 'Incidents (registre existant)',
    alimente: [{ libelle: 'Immobilisations et centre des décisions', vers: '#/alerts' }],
    etat: 'partiel',
    remarque: 'Le registre des incidents existe ; la fiche HSEC 3 complète (classement, gravité, actions) arrive avec le lot R8.',
  },
  {
    code: 'HSEC 4', titre: 'Journal de fin de quart', Icone: NotebookPen, qui: 'Agent HSEC', quand: 'À la fin de chaque quart',
    enregistre: 'Conditions du quart, toolbox, JSA, eau d\'arrosage, déchets, arrêts',
    alimente: [{ libelle: 'Rapport de poste et indicateurs HSE (heures travaillées, LTIFR)', vers: '#/reports' }],
    etat: 'a_venir', remarque: 'Lot R8, en cours de construction.',
  },
  {
    code: 'HSEC 5', titre: 'Formation, exercice, audit', Icone: GraduationCap, qui: 'Agent ou responsable HSEC', quand: 'À chaque activité',
    enregistre: 'Type d\'activité, participants, durée, écarts, actions correctives, photo',
    alimente: [{ libelle: 'Suivi des actions correctives et indicateurs HSE', vers: '#/hse-prevention' }],
    etat: 'a_venir', remarque: 'Lot R8, en cours de construction.',
  },
];

const PASTILLE: Record<Etat, { texte: string; classe: string }> = {
  en_service: { texte: 'En service', classe: 'bg-succes-doux text-succes-texte' },
  partiel: { texte: 'Partiel', classe: 'bg-attention-doux text-attention-texte' },
  a_venir: { texte: 'À venir', classe: 'bg-surface-2 text-texte-3' },
};

export const FichesKit = () => (
  <section aria-labelledby="titre-fiches-kit" className="space-y-3">
    <div>
      <h2 id="titre-fiches-kit" className="text-lg font-bold text-texte">Fiches terrain numériques</h2>
      <p className="text-sm text-texte-3">Les fiches papier et Kobo du kit, remplies ici. Chaque fiche dit où elle s'enregistre et ce qu'elle alimente.</p>
    </div>
    <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
      {FICHES_KIT.map((f) => {
        const p = PASTILLE[f.etat];
        return (
          <article key={f.code} className="flex flex-col rounded-2xl border border-bordure bg-surface p-4 shadow-carte" aria-label={`${f.code} ${f.titre}`}>
            <header className="flex items-start gap-3">
              <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-action-doux text-action" aria-hidden="true"><f.Icone className="h-5 w-5" /></span>
              <div className="min-w-0 flex-1">
                <p className="text-xs font-bold uppercase tracking-wide text-texte-3">{f.code}</p>
                <h3 className="font-bold leading-snug text-texte">{f.titre}</h3>
              </div>
              <span className={`shrink-0 rounded-full px-2 py-0.5 text-xs font-semibold ${p.classe}`}>{p.texte}</span>
            </header>
            <dl className="mt-3 space-y-1 text-sm">
              <div><dt className="inline font-semibold text-texte-2">Qui : </dt><dd className="inline text-texte-3">{f.qui}</dd></div>
              <div><dt className="inline font-semibold text-texte-2">Quand : </dt><dd className="inline text-texte-3">{f.quand}</dd></div>
              <div><dt className="inline font-semibold text-texte-2">S'enregistre dans : </dt><dd className="inline text-texte-3">{f.enregistre}</dd></div>
            </dl>
            <div className="mt-2 text-sm">
              <p className="font-semibold text-texte-2">Alimente :</p>
              <ul className="mt-1 space-y-1">
                {f.alimente.map((a) => (
                  <li key={a.vers + a.libelle}><a href={a.vers} className="text-lien underline-offset-2 hover:underline">{a.libelle}</a></li>
                ))}
              </ul>
            </div>
            {f.remarque && <p className="mt-2 text-xs text-texte-3">{f.remarque}</p>}
            <div className="mt-auto pt-3">
              {f.vers
                ? <a href={f.vers} className="inline-flex items-center gap-2 rounded-xl bg-action px-4 py-2 text-sm font-semibold text-action-texte shadow-sm hover:opacity-90">Remplir la fiche <ArrowRight className="h-4 w-4" aria-hidden="true" /></a>
                : <span className="inline-flex rounded-xl border border-dashed border-bordure px-4 py-2 text-sm text-texte-3">Pas encore disponible</span>}
            </div>
          </article>
        );
      })}
    </div>
  </section>
);
