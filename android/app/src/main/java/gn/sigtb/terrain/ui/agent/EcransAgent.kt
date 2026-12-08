package gn.sigtb.terrain.ui.agent

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import gn.sigtb.terrain.BuildConfig
import gn.sigtb.terrain.coeur.agent.DeclarationProbleme
import gn.sigtb.terrain.coeur.agent.DeclarationArret
import gn.sigtb.terrain.coeur.agent.DemandeAtelier
import gn.sigtb.terrain.coeur.agent.PointageBaseVie
import gn.sigtb.terrain.coeur.agent.Geste
import gn.sigtb.terrain.coeur.agent.StatutHistorique
import gn.sigtb.terrain.donnees.AgentLocal
import gn.sigtb.terrain.donnees.SaisieAgent
import gn.sigtb.terrain.ui.ActionsSysteme
import gn.sigtb.terrain.ui.Bandeau
import gn.sigtb.terrain.ui.BoutonSecondaire
import gn.sigtb.terrain.ui.GRIS
import gn.sigtb.terrain.ui.GrosBouton
import gn.sigtb.terrain.ui.Ligne
import gn.sigtb.terrain.ui.ORANGE
import gn.sigtb.terrain.ui.ROUGE
import gn.sigtb.terrain.ui.VERT
import gn.sigtb.terrain.ui.heure

/** Onglets de la barre basse (R6, conception section 3). */
private enum class Onglet(val libelle: String) { ACCUEIL("Accueil"), SCANNER("Scanner"), TACHES("Mes taches"), HISTORIQUE("Historique"), COMPTE("Compte") }

/**
 * Application des agents (R6, D-283) : choix de l'agent, connexion ou code, puis espace de
 * l'agent. Cibles de 56 dp au moins, texte grand, actions principales en bas.
 */
@Composable
fun ApplicationAgents(vm: AgentsViewModel, actions: ActionsSysteme) {
    MaterialTheme(colorScheme = lightColorScheme(primary = Color(0xFF1F4E79))) {
        val actif by vm.actif.collectAsStateWithLifecycle()
        val message by vm.message.collectAsStateWithLifecycle()
        var ecran by rememberSaveable { mutableStateOf("choix") }
        var emailPropose by rememberSaveable { mutableStateOf("") }
        var agentCode by rememberSaveable { mutableStateOf<String?>(null) }
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(Modifier.fillMaxSize()) {
                if (BuildConfig.SIGTB_ANON_KEY.isBlank()) {
                    Bandeau("Build sans cle publique : aucun appel serveur ne peut aboutir.", ROUGE)
                }
                message?.let { m ->
                    Card(Modifier.fillMaxWidth().padding(8.dp)) {
                        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(m, Modifier.weight(1f), fontSize = 18.sp)
                            TextButton(onClick = vm::effacerMessage, modifier = Modifier.height(56.dp)) { Text("OK", fontSize = 18.sp) }
                        }
                    }
                }
                val a = actif
                if (a != null) {
                    EspaceAgent(vm, actions, a)
                } else {
                    Column(
                        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        when (ecran) {
                            "connexion" -> EcranConnexionAgent(vm, emailPropose) { ecran = "choix" }
                            "code" -> agentCode?.let { id -> EcranCode(vm, id, oublie = { e -> emailPropose = e; ecran = "connexion" }) { ecran = "choix" } }
                            else -> EcranChoixAgent(vm, ouvrir = { id -> agentCode = id; ecran = "code" }) { emailPropose = ""; ecran = "connexion" }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Titre(texte: String) {
    Text(texte, Modifier.semantics { heading() }, fontSize = 26.sp, fontWeight = FontWeight.Bold)
}

@Composable
private fun EcranChoixAgent(vm: AgentsViewModel, ouvrir: (String) -> Unit, connecter: () -> Unit) {
    val agents by vm.agents.collectAsStateWithLifecycle()
    Row(verticalAlignment = Alignment.CenterVertically) {
        Titre("SIGTB Terrain")
        Text("  v${BuildConfig.VERSION_NAME}", fontSize = 16.sp, color = GRIS)
    }
    Text("Chaque agent travaille avec son propre compte. Choisissez votre nom.", fontSize = 18.sp)
    if (agents.isEmpty()) Text("Aucun agent connecte sur cette tablette.", fontSize = 18.sp, color = GRIS)
    agents.forEach { a ->
        OutlinedButton(onClick = { ouvrir(a.id) }, modifier = Modifier.fillMaxWidth().height(72.dp)) {
            Column(Modifier.fillMaxWidth()) {
                Text(a.nom ?: a.email, fontSize = 20.sp, fontWeight = FontWeight.SemiBold)
                Text(if (a.reconnexionRequise) "Reconnexion en ligne requise" else a.email, fontSize = 15.sp,
                    color = if (a.reconnexionRequise) ROUGE else GRIS)
            }
        }
    }
    GrosBouton("Se connecter avec mon compte", onClick = connecter)
}

@Composable
private fun EcranCode(vm: AgentsViewModel, agentId: String, oublie: (String) -> Unit, retour: () -> Unit) {
    val agents by vm.agents.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val a = agents.firstOrNull { it.id == agentId } ?: return
    var code by rememberSaveable { mutableStateOf("") }
    BackHandler(onBack = retour)
    Titre(a.nom ?: a.email)
    if (a.reconnexionRequise) {
        Bandeau("Reconnexion en ligne requise (code trop de fois faux ou session expiree).", ORANGE)
        GrosBouton("Se reconnecter avec le mot de passe") { oublie(a.email) }
    } else {
        OutlinedTextField(
            value = code, onValueChange = { v -> code = v.filter { it.isDigit() }.take(12) },
            label = { Text("Code de deverrouillage", fontSize = 18.sp) }, singleLine = true,
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
            modifier = Modifier.fillMaxWidth(), textStyle = MaterialTheme.typography.headlineSmall,
        )
        GrosBouton("Ouvrir mon espace", actif = !occupe && code.length >= 6) { vm.deverrouiller(agentId, code) { code = "" } }
        BoutonSecondaire("Code oublie : se connecter en ligne") { oublie(a.email) }
    }
    BoutonSecondaire("Retour", onClick = retour)
}

@Composable
private fun EcranConnexionAgent(vm: AgentsViewModel, emailInitial: String, retour: () -> Unit) {
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    var email by rememberSaveable { mutableStateOf(emailInitial) }
    var mdp by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    var confirmation by rememberSaveable { mutableStateOf("") }
    var connu by rememberSaveable { mutableStateOf(false) }
    var changerCode by rememberSaveable { mutableStateOf(emailInitial.isNotBlank()) }
    LaunchedEffect(email) { connu = email.isNotBlank() && vm.connuSurTablette(email) }
    val demanderCode = !connu || changerCode
    BackHandler(onBack = retour)
    Titre("Connexion de l'agent")
    Text("Adresse et mot de passe de votre compte SIGTB. Le mot de passe n'est pas garde sur la tablette.", fontSize = 16.sp, color = GRIS)
    OutlinedTextField(email, { email = it.trim() }, label = { Text("Adresse e-mail", fontSize = 18.sp) }, singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email), modifier = Modifier.fillMaxWidth())
    OutlinedTextField(mdp, { mdp = it }, label = { Text("Mot de passe", fontSize = 18.sp) }, singleLine = true,
        visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
        modifier = Modifier.fillMaxWidth())
    if (connu) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(changerCode, { changerCode = it })
            Text("Choisir un nouveau code de deverrouillage", fontSize = 17.sp)
        }
    }
    if (demanderCode) {
        Text("Code de deverrouillage de cette tablette : 6 a 12 chiffres, a ne pas partager.", fontSize = 16.sp)
        OutlinedTextField(code, { v -> code = v.filter { it.isDigit() }.take(12) }, label = { Text("Code", fontSize = 18.sp) }, singleLine = true,
            visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
            modifier = Modifier.fillMaxWidth())
        OutlinedTextField(confirmation, { v -> confirmation = v.filter { it.isDigit() }.take(12) }, label = { Text("Confirmer le code", fontSize = 18.sp) },
            singleLine = true, visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword), modifier = Modifier.fillMaxWidth())
    }
    GrosBouton("Se connecter", actif = !occupe && email.isNotBlank() && mdp.isNotEmpty()) {
        vm.connecter(email, mdp, if (demanderCode) code else null, if (demanderCode) confirmation else null) { mdp = ""; code = ""; confirmation = "" }
    }
    BoutonSecondaire("Retour", onClick = retour)
}

@Composable
private fun EspaceAgent(vm: AgentsViewModel, actions: ActionsSysteme, a: AgentLocal) {
    var onglet by rememberSaveable { mutableStateOf(Onglet.ACCUEIL) }
    var geste by rememberSaveable { mutableStateOf<String?>(null) }
    val enFile by vm.enFile.collectAsStateWithLifecycle()
    BackHandler(enabled = geste != null || onglet != Onglet.ACCUEIL) { if (geste != null) geste = null else onglet = Onglet.ACCUEIL }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(a.nom ?: a.email, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                Text(if (enFile > 0) "$enFile saisie(s) en attente d'envoi" else "Aucune saisie en attente", fontSize = 15.sp,
                    color = if (enFile > 0) ORANGE else GRIS)
            }
            OutlinedButton(onClick = vm::finDePoste, modifier = Modifier.height(56.dp)) { Text("Fin de poste", fontSize = 17.sp) }
        }
        if (a.reconnexionRequise) Bandeau("Session expiree : vos saisies restent en attente. Reconnectez-vous en ligne (Compte).", ORANGE)
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            when {
                geste == Geste.DECLARER_PROBLEME.code -> FormulaireProbleme(vm) { geste = null; onglet = Onglet.HISTORIQUE }
                geste == Geste.DEMANDE_ATELIER.code -> FormulaireAtelier(vm) { geste = null; onglet = Onglet.HISTORIQUE }
                geste == Geste.BASE_VIE.code -> FormulaireBaseVie(vm) { geste = null; onglet = Onglet.HISTORIQUE }
                geste == Geste.ARRET.code -> FormulaireArret(vm) { geste = null; onglet = Onglet.HISTORIQUE }
                onglet == Onglet.ACCUEIL -> Accueil(vm, a) { geste = it.code }
                onglet == Onglet.SCANNER -> Scanner(vm, actions, a) { geste = it.code }
                onglet == Onglet.TACHES -> MesTaches(vm, a)
                onglet == Onglet.HISTORIQUE -> Historique(vm)
                onglet == Onglet.COMPTE -> Compte(vm, actions, a)
            }
        }
        Row(Modifier.fillMaxWidth().padding(4.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Onglet.entries.forEach { o ->
                val choisi = o == onglet && geste == null
                Button(
                    onClick = { geste = null; onglet = o },
                    modifier = Modifier.weight(1f).height(64.dp),
                    colors = if (choisi) ButtonDefaults.buttonColors() else ButtonDefaults.outlinedButtonColors(),
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(2.dp),
                ) { Text(o.libelle, fontSize = 14.sp, fontWeight = if (choisi) FontWeight.Bold else FontWeight.Normal) }
            }
        }
    }
}

@Composable
private fun Accueil(vm: AgentsViewModel, a: AgentLocal, ouvrir: (Geste) -> Unit) {
    Titre("Que souhaitez-vous faire ?")
    val gestes = vm.gestesPermis(a)
    when {
        a.modulesLusLe == null -> Text("Vos droits n'ont pas encore ete lus : Compte, puis Actualiser (reseau requis).", fontSize = 18.sp, color = ORANGE)
        gestes.isEmpty() -> Text("Aucun geste de cette version n'est ouvert a votre compte. Utilisez SIGTB sur le web pour vos autres taches.", fontSize = 18.sp)
        else -> gestes.forEach { g -> GrosBouton(g.libelle) { ouvrir(g) } }
    }
    a.modulesLusLe?.let { Text("Droits lus le ${heure(it)}", fontSize = 14.sp, color = GRIS) }
}

@Composable
private fun Scanner(vm: AgentsViewModel, actions: ActionsSysteme, a: AgentLocal, ouvrir: (Geste) -> Unit) {
    val scanne by vm.enginScanne.collectAsStateWithLifecycle()
    val engins by vm.engins.collectAsStateWithLifecycle()
    var saisi by rememberSaveable { mutableStateOf("") }
    Titre("Scanner")
    Text("Etiquette QR d'un engin, ou immatriculation saisie.", fontSize = 18.sp)
    GrosBouton("Scanner une etiquette") { actions.scannerBrut { brut -> vm.codeScanne(brut) } }
    OutlinedTextField(saisi, { saisi = it }, label = { Text("Immatriculation", fontSize = 18.sp) }, singleLine = true, modifier = Modifier.fillMaxWidth())
    BoutonSecondaire("Chercher") { vm.codeScanne(saisi) }
    val e = engins?.first?.firstOrNull { it.id == scanne }
    if (e != null) {
        Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFE8F0FA))) {
            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Engin ${e.immatriculation}", fontSize = 20.sp, fontWeight = FontWeight.Bold)
                e.modele?.let { Text(it, fontSize = 16.sp, color = GRIS) }
                val gestes = vm.gestesPermis(a)
                if (gestes.isEmpty()) Text("Aucun geste ouvert a votre compte sur cet engin.", fontSize = 17.sp)
                gestes.forEach { g -> GrosBouton(g.libelle) { ouvrir(g) } }
            }
        }
    }
}

@Composable
private fun FormulaireProbleme(vm: AgentsViewModel, fini: () -> Unit) {
    val engins by vm.engins.collectAsStateWithLifecycle()
    val scanne by vm.enginScanne.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    var type by rememberSaveable { mutableStateOf<String?>(null) }
    var vehicule by rememberSaveable { mutableStateOf(scanne) }
    var description by rememberSaveable { mutableStateOf("") }
    Titre("Declarer un probleme")
    Text("1. Type de probleme", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    DeclarationProbleme.TYPES.groupBy { it.groupe }.forEach { (groupe, types) ->
        Text(groupe, fontSize = 16.sp, color = GRIS)
        types.forEach { t ->
            val choisi = type == t.code
            Button(onClick = { type = t.code }, modifier = Modifier.fillMaxWidth().height(56.dp),
                colors = if (choisi) ButtonDefaults.buttonColors() else ButtonDefaults.outlinedButtonColors()) {
                Text(t.libelle, fontSize = 18.sp)
            }
        }
    }
    Text("2. Camion concerne", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    ChoixEngin(engins, vehicule) { vehicule = it }
    val requise = type in DeclarationProbleme.DESCRIPTION_REQUISE
    Text("3. Description" + if (requise) " (obligatoire)" else " (facultative)", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    OutlinedTextField(description, { description = it.take(DeclarationProbleme.DESCRIPTION_MAX) }, minLines = 3, modifier = Modifier.fillMaxWidth())
    Text("Heure enregistree : maintenant, a l'enregistrement.", fontSize = 15.sp, color = GRIS)
    GrosBouton("Enregistrer", actif = !occupe && type != null && vehicule != null, couleur = VERT) {
        vm.declarerProbleme(type, vehicule, description) { vm.oublierEnginScanne(); fini() }
    }
    BoutonSecondaire("Annuler", onClick = fini)
}

@Composable
private fun MesTaches(vm: AgentsViewModel, a: AgentLocal) {
    val historique by vm.historique.collectAsStateWithLifecycle()
    Titre("Mes taches")
    if (a.reconnexionRequise) Text("Vous reconnecter en ligne pour envoyer vos saisies en attente.", fontSize = 18.sp, color = ROUGE)
    val aCorriger = historique.filter { it.statut == StatutHistorique.A_CORRIGER.code }
    val aQualifier = historique.filter { it.statut == StatutHistorique.A_QUALIFIER.code }
    if (aCorriger.isEmpty() && aQualifier.isEmpty() && !a.reconnexionRequise) {
        Text("Rien a traiter sur la tablette.", fontSize = 18.sp)
    }
    if (aCorriger.isNotEmpty()) {
        Text("Refusees par SIGTB : refaire une saisie corrigee depuis l'accueil", fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = ROUGE)
        aCorriger.forEach { CarteSaisie(it) }
    }
    if (aQualifier.isNotEmpty()) {
        Text("A qualifier par le bureau (aucune action de votre part)", fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = ORANGE)
        aQualifier.forEach { CarteSaisie(it) }
    }
    Text("Les taches attribuees par le bureau se consultent dans SIGTB sur le web (Mon travail).", fontSize = 15.sp, color = GRIS)
}

@Composable
private fun Historique(vm: AgentsViewModel) {
    val historique by vm.historique.collectAsStateWithLifecycle()
    Titre("Historique")
    if (historique.isEmpty()) Text("Aucune saisie sur cette tablette.", fontSize = 18.sp)
    historique.forEach { CarteSaisie(it) }
}

@Composable
private fun CarteSaisie(s: SaisieAgent) {
    val st = StatutHistorique.depuisCode(s.statut)
    val couleur = when (st) {
        StatutHistorique.RECU, StatutHistorique.VALIDE -> VERT
        StatutHistorique.REJETE, StatutHistorique.A_CORRIGER, StatutHistorique.ILLISIBLE -> ROUGE
        StatutHistorique.A_QUALIFIER, StatutHistorique.EN_ATTENTE, StatutHistorique.TRANSMIS -> ORANGE
        else -> GRIS
    }
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp)) {
            Text(s.resume, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            Text(st?.libelle ?: s.statut, fontSize = 17.sp, color = couleur, fontWeight = FontWeight.Medium)
            Text("Saisie le ${heure(s.captureLe)}" + (s.accuseLe?.let { " ; accuse le ${heure(it)}" } ?: ""), fontSize = 14.sp, color = GRIS)
            s.motif?.let { Text(it, fontSize = 15.sp) }
        }
    }
}

@Composable
private fun Compte(vm: AgentsViewModel, actions: ActionsSysteme, a: AgentLocal) {
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val engins by vm.engins.collectAsStateWithLifecycle()
    val anciennes by vm.anciennesEnAttente.collectAsStateWithLifecycle()
    Titre("Compte")
    Ligne("Agent", a.nom ?: "-")
    Ligne("Adresse", a.email)
    Ligne("Role", a.role ?: "-")
    Ligne("Site", a.siteId ?: "tous (profil global)")
    Ligne("Modules en ecriture", a.modulesEcriture?.ifBlank { "aucun" } ?: "non lus")
    Ligne("Droits lus le", heure(a.modulesLusLe))
    Ligne("Engins lus le", heure(engins?.second))
    Ligne("Version", BuildConfig.VERSION_NAME)
    GrosBouton("Actualiser droits et engins", actif = !occupe, onClick = vm::actualiser)
    BoutonSecondaire("Envoyer maintenant", onClick = vm::envoyerMaintenant)
    BoutonSecondaire("Changer d'agent (verrouiller)", onClick = vm::verrouiller)
    MiseAJourAgent(vm, actions)
    if (anciennes > 0) {
        Text("$anciennes ancienne(s) saisie(s) de la tablette camion non envoyee(s) : conservees sur la tablette, sans auteur, " +
            "plus envoyees (parcours retire, D-264).", fontSize = 15.sp, color = GRIS)
    }
}

/** Mise a jour integree (D-221), reprise de l'ecran du mode camion : rien n'est installe sans une personne. */
@Composable
private fun MiseAJourAgent(vm: AgentsViewModel, actions: ActionsSysteme) {
    val e by vm.etatTablette.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val progression by vm.progression.collectAsStateWithLifecycle()
    val fiche = e.majFiche
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Mise a jour de l'application", fontSize = 20.sp, fontWeight = FontWeight.Bold)
            Ligne("Version installee", "${BuildConfig.VERSION_NAME} (code ${BuildConfig.VERSION_CODE})")
            Ligne("Version publiee", fiche?.version ?: "aucune plus recente connue")
            Ligne("Derniere verification", heure(e.majVerifieeMs))
            e.majMessage?.let { Ligne("Etat", it) }
            BoutonSecondaire(if (occupe && progression == null) "Verification..." else "Verifier maintenant", onClick = vm::verifierMiseAJour)
            if (fiche != null) {
                if (!vm.installationAutorisee()) {
                    Text("Autorisation necessaire une fois : activer « Autoriser depuis cette source » pour SIGTB Terrain, puis revenir.", fontSize = 16.sp)
                    BoutonSecondaire("Autoriser l'installation", actions.ouvrirAutorisationInstallation)
                }
                progression?.let { (recu, total) ->
                    val f = if (total > 0) (recu.toFloat() / total).coerceIn(0f, 1f) else 0f
                    Text("Telechargement : ${(f * 100).toInt()} %", fontSize = 18.sp)
                }
                GrosBouton("Telecharger et installer ${fiche.version}", actif = !occupe, couleur = VERT, onClick = vm::installerMiseAJour)
                Text("Le fichier est verifie (taille, empreinte, application et signature) avant toute installation ; " +
                    "les saisies en attente restent sur la tablette.", fontSize = 15.sp, color = GRIS)
            }
        }
    }
}

/** Choix d'un engin dans la copie datee des engins lisibles par l'agent. */
@Composable
private fun ChoixEngin(engins: Pair<List<gn.sigtb.terrain.reseau.EnginAgent>, Long>?, vehicule: String?, choisir: (String) -> Unit) {
    val liste = engins?.first.orEmpty()
    if (liste.isEmpty()) Text("Liste des engins non lue : Compte, puis Actualiser (reseau requis), ou scanner l'etiquette.", fontSize = 17.sp, color = ORANGE)
    liste.forEach { e -> BoutonChoix(e.immatriculation, vehicule == e.id) { choisir(e.id) } }
    engins?.second?.let { Text("Liste lue le ${heure(it)}", fontSize = 14.sp, color = GRIS) }
}

@Composable
private fun BoutonChoix(texte: String, choisi: Boolean, onClick: () -> Unit) {
    Button(onClick = onClick, modifier = Modifier.fillMaxWidth().height(56.dp),
        colors = if (choisi) ButtonDefaults.buttonColors() else ButtonDefaults.outlinedButtonColors()) { Text(texte, fontSize = 18.sp) }
}

@Composable
private fun FormulaireAtelier(vm: AgentsViewModel, fini: () -> Unit) {
    val engins by vm.engins.collectAsStateWithLifecycle()
    val scanne by vm.enginScanne.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    var vehicule by rememberSaveable { mutableStateOf(scanne) }
    var categorie by rememberSaveable { mutableStateOf<String?>(null) }
    var gravite by rememberSaveable { mutableStateOf<String?>(null) }
    var immobilisant by rememberSaveable { mutableStateOf(false) }
    var description by rememberSaveable { mutableStateOf("") }
    Titre("Demande a l'atelier")
    Text("1. Camion", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    ChoixEngin(engins, vehicule) { vehicule = it }
    Text("2. Categorie", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    DemandeAtelier.CATEGORIES.forEach { (c, l) -> BoutonChoix(l, categorie == c) { categorie = c } }
    Text("3. Gravite", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    DemandeAtelier.GRAVITES.forEach { (g, l) -> BoutonChoix(l, gravite == g) { gravite = g } }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Checkbox(immobilisant, { immobilisant = it })
        Text("Le camion ne peut plus rouler", fontSize = 18.sp)
    }
    Text("4. Description (${DemandeAtelier.DESCRIPTION_MIN} caracteres au moins)", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    OutlinedTextField(description, { description = it.take(DemandeAtelier.DESCRIPTION_MAX) }, minLines = 3, modifier = Modifier.fillMaxWidth())
    Text("Heure du constat : maintenant, a l'enregistrement.", fontSize = 15.sp, color = GRIS)
    GrosBouton("Enregistrer", actif = !occupe && vehicule != null && categorie != null && gravite != null, couleur = VERT) {
        vm.demanderAtelier(vehicule, categorie, gravite, description, immobilisant) { vm.oublierEnginScanne(); fini() }
    }
    BoutonSecondaire("Annuler", onClick = fini)
}

@Composable
private fun FormulaireBaseVie(vm: AgentsViewModel, fini: () -> Unit) {
    val engins by vm.engins.collectAsStateWithLifecycle()
    val scanne by vm.enginScanne.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    var vehicule by rememberSaveable { mutableStateOf(scanne) }
    var type by rememberSaveable { mutableStateOf<String?>(null) }
    var note by rememberSaveable { mutableStateOf("") }
    Titre("Base vie")
    Text("1. Sortie ou retour", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    PointageBaseVie.TYPES.forEach { (t, l) -> BoutonChoix(l, type == t) { type = t } }
    Text("2. Camion", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    ChoixEngin(engins, vehicule) { vehicule = it }
    OutlinedTextField(note, { note = it.take(PointageBaseVie.NOTE_MAX) }, label = { Text("Note (facultative)", fontSize = 17.sp) }, modifier = Modifier.fillMaxWidth())
    Text("Heure du pointage : maintenant. Le serveur verifie le poste ouvert et l'etat du camion a l'envoi.", fontSize = 15.sp, color = GRIS)
    GrosBouton("Enregistrer", actif = !occupe && vehicule != null && type != null, couleur = VERT) {
        vm.pointerBaseVie(vehicule, type, note) { vm.oublierEnginScanne(); fini() }
    }
    BoutonSecondaire("Annuler", onClick = fini)
}

@Composable
private fun FormulaireArret(vm: AgentsViewModel, fini: () -> Unit) {
    val engins by vm.engins.collectAsStateWithLifecycle()
    val codes by vm.codesArret.collectAsStateWithLifecycle()
    val scanne by vm.enginScanne.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    var vehicule by rememberSaveable { mutableStateOf(scanne) }
    var phase by rememberSaveable { mutableStateOf<String?>(null) }
    var code by rememberSaveable { mutableStateOf<String?>(null) }
    var description by rememberSaveable { mutableStateOf("") }
    Titre("Debut ou fin d'arret")
    Text("1. Debut ou fin", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    DeclarationArret.PHASES.forEach { (p, l) -> BoutonChoix(l, phase == p) { phase = p; if (p == "fin") code = null } }
    Text("2. Camion", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    ChoixEngin(engins, vehicule) { vehicule = it }
    if (phase == "debut") {
        Text("3. Motif de l'arret", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
        val liste = codes?.first.orEmpty()
        if (liste.isEmpty()) Text("Motifs non lus : Compte, puis Actualiser (reseau requis).", fontSize = 17.sp, color = ORANGE)
        liste.forEach { c -> BoutonChoix(c.libelle, code == c.code) { code = c.code } }
        codes?.second?.let { Text("Motifs lus le ${heure(it)}", fontSize = 14.sp, color = GRIS) }
    } else if (phase == "fin") {
        Text("Le serveur reprend le motif de l'arret en cours de ce camion.", fontSize = 15.sp, color = GRIS)
    }
    OutlinedTextField(description, { description = it.take(DeclarationArret.DESCRIPTION_MAX) },
        label = { Text("Observation (facultative)", fontSize = 17.sp) }, modifier = Modifier.fillMaxWidth())
    Text("Heure : maintenant, a l'enregistrement.", fontSize = 15.sp, color = GRIS)
    GrosBouton("Enregistrer", actif = !occupe && vehicule != null && phase != null && (phase == "fin" || code != null), couleur = VERT) {
        vm.declarerArret(vehicule, phase, code, description) { vm.oublierEnginScanne(); fini() }
    }
    BoutonSecondaire("Annuler", onClick = fini)
}
