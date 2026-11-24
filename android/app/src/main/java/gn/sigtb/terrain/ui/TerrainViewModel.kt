package gn.sigtb.terrain.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import gn.sigtb.terrain.PhotoPrete
import gn.sigtb.terrain.SigtbTerrainApp
import gn.sigtb.terrain.coeur.AccuseLocal
import gn.sigtb.terrain.coeur.ArretEnCours
import gn.sigtb.terrain.coeur.Arrets
import gn.sigtb.terrain.coeur.Choix
import gn.sigtb.terrain.coeur.PhaseArret
import gn.sigtb.terrain.coeur.ControleDuJour
import gn.sigtb.terrain.coeur.PointControle
import gn.sigtb.terrain.coeur.ReponsePoint
import gn.sigtb.terrain.coeur.EtapeVoyage
import gn.sigtb.terrain.coeur.MotifAssistance
import gn.sigtb.terrain.coeur.MiseAJourIntegree
import gn.sigtb.terrain.coeur.SituationEtapes
import gn.sigtb.terrain.coeur.Profil
import gn.sigtb.terrain.coeur.TypeDeclaration
import gn.sigtb.terrain.coeur.TypeSaisie
import gn.sigtb.terrain.donnees.DeclarationLocale
import gn.sigtb.terrain.donnees.EtatLocal
import gn.sigtb.terrain.localisation.Capteurs
import gn.sigtb.terrain.localisation.ServiceCollecte
import gn.sigtb.terrain.reseau.ChauffeurAffecte
import gn.sigtb.terrain.sync.Planificateur
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/** Lecture instantanee de la tablette, rafraichie toutes les 5 s tant qu'un ecran l'observe. */
data class Instantane(
    val maintenantMs: Long = System.currentTimeMillis(),
    val batteriePct: Int? = null,
    val enCharge: Boolean = false,
    val reseau: String = "inconnu",
    val gpsActive: Boolean = false,
    val localisationActive: Boolean = false,
    val permissionPrecise: Boolean = false,
    val permissionArrierePlan: Boolean = false,
    val permissionNotifications: Boolean = false,
    val batterieNonOptimisee: Boolean = false,
)

@OptIn(ExperimentalCoroutinesApi::class)
class TerrainViewModel(app: Application) : AndroidViewModel(app) {

    val terrain = (app as SigtbTerrainApp).terrain
    val etat: StateFlow<EtatLocal> = terrain.etat.etat

    private val appareil = etat.map { it.appareilId }.distinctUntilChanged()

    val positionsEnAttente: StateFlow<Int> = appareil
        .flatMapLatest { id -> if (id == null) flowOf(0) else terrain.base.positions().compterEnAttente(id) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)

    val plusAncienneEnAttente: StateFlow<Long?> = appareil
        .flatMapLatest { id -> if (id == null) flowOf(null) else terrain.base.positions().plusAncienneEnAttente(id) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    val positionsAncienAppareil: StateFlow<Int> = appareil
        .flatMapLatest { id -> if (id == null) flowOf(0) else terrain.base.positions().compterAncienAppareil(id) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)

    val positionsRejetees: StateFlow<Int> = terrain.base.positions().compterRejetees()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)

    val declarationsEnAttente: StateFlow<Int> = terrain.base.declarations().compterEnAttente()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)

    val declarationsEnErreur: StateFlow<Int> = terrain.base.declarations().compterEnErreur()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)

    val declarationsRecentes: StateFlow<List<DeclarationLocale>> = terrain.base.declarations().recentes()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    /** Voyage engage, etat confirme et etapes en attente de confirmation (D-213). */
    val situationEtapes: StateFlow<SituationEtapes?> = combine(etat, terrain.base.declarations().recentes()) { e, l ->
        terrain.situationEtapes(e, l)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    /** Accuses de lecture des consignes encore dans la file locale (D-215). */
    val accusesLocaux: StateFlow<List<AccuseLocal>> = terrain.base.declarations().recentes()
        .map { terrain.accusesLocaux(it) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    /** Controles avant depart de la file locale (D-217) : dernier du jour et mise en avant. */
    val controlesLocaux: StateFlow<List<ControleDuJour>> = terrain.base.declarations().recentes()
        .map { terrain.controlesLocaux(it) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    /** Arret en cours (D-231) : lecture du serveur et file locale. */
    val arretEnCours: StateFlow<ArretEnCours?> = combine(etat, terrain.base.declarations().recentes()) { e, l ->
        Arrets.enCours(e.codesArret, terrain.arretsLocaux(l))
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    val instantane: StateFlow<Instantane> = flow {
        while (true) {
            val c = getApplication<Application>()
            emit(
                Instantane(
                    maintenantMs = System.currentTimeMillis(),
                    batteriePct = Capteurs.batteriePct(c),
                    enCharge = Capteurs.enCharge(c),
                    reseau = Capteurs.reseau(c),
                    gpsActive = Capteurs.gpsActive(c),
                    localisationActive = Capteurs.localisationSystemeActive(c),
                    permissionPrecise = Capteurs.permissionPrecise(c),
                    permissionArrierePlan = Capteurs.permissionArrierePlan(c),
                    permissionNotifications = Capteurs.permissionNotifications(c),
                    batterieNonOptimisee = Capteurs.optimisationBatterieIgnoree(c),
                ),
            )
            delay(5_000)
        }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), Instantane())

    private val _occupe = MutableStateFlow(false)
    val occupe: StateFlow<Boolean> = _occupe.asStateFlow()

    private val _message = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = _message.asStateFlow()

    fun effacerMessage() { _message.value = null }

    /** Message affiche a l'accueil (ex. aucun navigateur pour ouvrir le lien de l'APK). */
    fun signalerErreur(texte: String) { _message.value = texte }

    private fun lancer(action: suspend () -> String?) {
        if (_occupe.value) return
        _occupe.value = true
        viewModelScope.launch {
            try {
                _message.value = action()
            } finally {
                _occupe.value = false
            }
        }
    }

    fun enregistrer(code: String, numeroSerie: String) = lancer {
        terrain.enregistrer(code, numeroSerie) ?: run {
            Planificateur.installerSurveillance(getApplication())
            "Tablette enregistree. En attente de validation par l'administrateur."
        }
    }

    private val _chauffeurs = MutableStateFlow<List<ChauffeurAffecte>>(emptyList())
    val chauffeurs: StateFlow<List<ChauffeurAffecte>> = _chauffeurs.asStateFlow()

    fun chargerChauffeurs() = lancer {
        val (liste, erreur) = terrain.chauffeursAffectes()
        _chauffeurs.value = liste
        erreur
    }

    fun ouvrirService(chauffeur: ChauffeurAffecte, code: String) = lancer {
        terrain.ouvrirService(chauffeur, code) ?: "Service ouvert : ${chauffeur.nom}"
    }

    fun fermerService() = lancer {
        terrain.fermerService() ?: "Service ferme"
    }

    /** Declaration libre (D-216) ; `fait(vrai)` si elle est dans la file (le formulaire se vide alors). */
    fun declarer(type: TypeDeclaration, observation: String, photos: List<PhotoPrete>, positionPneu: String? = null, fait: (Boolean) -> Unit) = lancer {
        val erreur = terrain.creerDeclaration(type, observation, photos, positionPneu = positionPneu)
        fait(erreur == null)
        erreur ?: "« ${type.libelle} » enregistre sur la tablette avec l'heure et la position. Envoi des que le reseau le permet."
    }

    /** Lecture en ligne des points du controle avant depart (D-217). */
    fun actualiserControleDepart(silencieux: Boolean = false) = lancer {
        val ok = terrain.actualiserControleDepart()
        when {
            silencieux -> null
            ok -> "Points de controle recus du serveur"
            else -> "Points non recus : ${terrain.etat.courant.controlePointsErreur ?: "voir le diagnostic"}"
        }
    }

    /** Controle avant depart (D-217) ; `fait(vrai)` s'il est dans la file. */
    fun enregistrerControleDepart(
        points: List<PointControle>, reponses: Map<String, ReponsePoint>, compteurKm: String, note: String,
        photos: List<PhotoPrete>, fait: (Boolean) -> Unit,
    ) = lancer {
        val erreur = terrain.creerControleDepart(points, reponses, compteurKm, note, photos)
        fait(erreur == null)
        erreur ?: "Controle avant depart enregistre sur la tablette. Le resultat sera calcule par le serveur a l'envoi."
    }

    // ------------------------------------------------------------------ arrets, releve, messages (0.6.0)

    /** Codes d'arret et arret en cours lus du serveur (D-231). */
    fun actualiserArrets(silencieux: Boolean = false) = lancer {
        val ok = terrain.actualiserCodesArret()
        when {
            silencieux -> null
            ok -> "Liste des arrets recue du serveur"
            else -> "Liste des arrets non recue : ${terrain.etat.courant.codesArretErreur ?: "voir le diagnostic"}"
        }
    }

    /** Debut d'arret (D-231) ; `fait(vrai)` s'il est dans la file. */
    fun debuterArret(code: String?, description: String, fait: (Boolean) -> Unit) = lancer {
        val erreur = terrain.creerArret(PhaseArret.DEBUT, code, description, terrain.base.declarations().recentes().first())
        fait(erreur == null)
        erreur ?: "Debut d'arret enregistre avec l'heure. Appuyer sur « Fin de l'arret » a la reprise."
    }

    /** Fin de l'arret en cours (D-231). */
    fun finirArret(description: String, fait: (Boolean) -> Unit) = lancer {
        val erreur = terrain.creerArret(PhaseArret.FIN, null, description, terrain.base.declarations().recentes().first())
        fait(erreur == null)
        erreur ?: "Fin de l'arret enregistree. Envoi des que le reseau le permet."
    }

    /** Derniere releve et defauts ouverts du camion (D-232). */
    fun actualiserReleve(silencieux: Boolean = false) = lancer {
        val ok = terrain.actualiserReleve()
        when {
            silencieux -> null
            ok -> "Derniere releve recue du serveur"
            else -> "Releve non recue : ${terrain.etat.courant.lectureReleveErreur ?: "voir le diagnostic"}"
        }
    }

    /** Releve de fin de service (D-232) ; `fait(vrai)` si elle est dans la file. */
    fun enregistrerReleve(compteur: String, unite: String?, niveau: String?, defauts: List<String>, remarque: String, fait: (Boolean) -> Unit) = lancer {
        val erreur = terrain.creerReleve(compteur, unite, niveau, defauts, remarque)
        fait(erreur == null)
        erreur ?: "Releve enregistree sur la tablette. Elle sera montree au chauffeur suivant apres l'envoi."
    }

    /** Message court (D-234) : un appui = un envoi (mis en file). */
    fun envoyerMessageCourt(message: Choix) = lancer {
        terrain.creerMessageCourt(message) ?: "« ${message.libelle} » enregistre. Envoi au bureau des que le reseau le permet."
    }

    /** Declare l'etape suivante du voyage engage (D-213) : en file, a confirmer par le pointeur. */
    fun declarerEtape(etape: EtapeVoyage) = lancer {
        terrain.creerEtapeVoyage(etape, terrain.base.declarations().recentes().first())
            ?: "« ${etape.libelleEtat} » enregistre sur la tablette. En attente de confirmation par le pointeur."
    }

    /** « J'ai lu » une consigne du dispatch (D-215) : accuse en file, envoye des que possible. */
    fun accuserLecture(consigneId: String) = lancer {
        terrain.creerLectureConsigne(consigneId, terrain.base.declarations().recentes().first())
            ?: "Consigne marquee lue. Le bureau le verra a l'envoi."
    }

    /** Demande d'aide (D-215) ; `fait(vrai)` si la demande est dans la file. */
    fun demanderAssistance(motif: MotifAssistance?, description: String, photos: List<PhotoPrete>, fait: (Boolean) -> Unit) = lancer {
        val erreur = terrain.creerDemandeAssistance(motif, description, photos)
        fait(erreur == null)
        erreur ?: "Demande d'aide enregistree. Elle part vers le bureau des que le reseau le permet."
    }

    fun actualiser() = lancer {
        if (terrain.rafraichirConfiguration()) "Configuration recue du serveur" else "Configuration non recue (voir le diagnostic)"
    }

    // ------------------------------------------------------------------ profil, saisies, corrections (D-221)

    fun choisirProfil(profil: Profil?) { terrain.etat.maj { it.copy(profil = profil?.code) } }

    /** Enregistre la saisie dans la file ; `vrai` si elle y est (le formulaire se vide alors). */
    fun saisir(
        type: TypeSaisie, champs: Map<String, String>, observation: String, photos: List<PhotoPrete>,
        corrige: String?, fait: (Boolean) -> Unit,
    ) = lancer {
        val erreur = terrain.creerSaisie(type, champs, observation, photos, corrige)
        fait(erreur == null)
        erreur ?: if (corrige != null) "Correction enregistree sur la tablette : elle part des que le reseau le permet."
        else "${type.libelle} enregistre sur la tablette. Envoi des que le reseau le permet."
    }

    fun corrigerDeclaration(
        type: TypeDeclaration, observation: String, photos: List<PhotoPrete>, corrige: String, positionPneu: String? = null, fait: (Boolean) -> Unit,
    ) = lancer {
        val erreur = terrain.creerDeclaration(type, observation, photos, corrige, positionPneu)
        fait(erreur == null)
        erreur ?: "Correction enregistree sur la tablette : elle part des que le reseau le permet."
    }

    fun actualiserListes() = lancer {
        if (terrain.actualiserListes()) "Listes recues du serveur"
        else "Listes non recues : ${terrain.etat.courant.listesErreur ?: "voir le diagnostic"}"
    }

    // ------------------------------------------------------------------ mise a jour integree (D-221)

    private val installateur = (app as SigtbTerrainApp).installateur

    private val _progression = MutableStateFlow<Pair<Long, Long>?>(null)
    /** Octets recus et attendus pendant le telechargement ; null hors telechargement. */
    val progression: StateFlow<Pair<Long, Long>?> = _progression.asStateFlow()

    fun verifierMiseAJour() = lancer { terrain.verifierMiseAJour() ?: terrain.etat.courant.majMessage }

    fun installationAutorisee(): Boolean = installateur.installationAutorisee()

    /**
     * Telecharge, controle (taille, SHA-256, paquet, signature) puis lance l'installation par-dessus.
     * Rien n'est installe si un controle echoue ; la file des saisies n'est pas touchee.
     */
    fun installerMiseAJour() = lancer {
        val e = terrain.etat.courant
        val fiche = e.majFiche
        val adresse = e.majAdresse
        if (fiche == null || adresse == null) return@lancer "Aucune mise a jour proposee : verifier d'abord"
        if (!installateur.installationAutorisee()) return@lancer "Autoriser d'abord SIGTB Terrain a installer des applications"
        try {
            val apk = installateur.telecharger(MiseAJourIntegree.Proposition(fiche, adresse)) { recu, total -> _progression.value = recu to total }
                ?: return@lancer terrain.etat.courant.majMessage
            installateur.installer(apk) ?: "Confirmer l'installation sur l'ecran d'Android"
        } finally {
            _progression.value = null
        }
    }

    init {
        // A l'ouverture : fiche de version relue si la derniere lecture date de plus de 6 h (sans message).
        viewModelScope.launch {
            val e = terrain.etat.courant
            val v = e.majVerifieeMs
            if (e.enregistree && (v == null || System.currentTimeMillis() - v > 6 * 3_600_000L)) terrain.verifierMiseAJour()
        }
    }

    fun demarrerService() {
        terrain.etat.maj { it.copy(serviceDemande = true) }
        ServiceCollecte.demarrer(getApplication(), origine = "ecran")
    }

    fun arreterService() {
        ServiceCollecte.arreter(getApplication())
    }

    fun envoyerMaintenant() {
        Planificateur.envoyerBientot(getApplication())
        _message.value = "Envoi demande (attend le reseau)"
    }
}
