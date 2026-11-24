package gn.sigtb.terrain.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import gn.sigtb.terrain.BuildConfig
import gn.sigtb.terrain.PhotoPrete
import gn.sigtb.terrain.coeur.ActionAccueil
import gn.sigtb.terrain.coeur.Codes
import gn.sigtb.terrain.coeur.EtapesVoyage
import gn.sigtb.terrain.coeur.Mission
import gn.sigtb.terrain.coeur.Profil
import gn.sigtb.terrain.coeur.PneusPosition
import gn.sigtb.terrain.coeur.Releve
import gn.sigtb.terrain.coeur.TypeSaisie
import gn.sigtb.terrain.coeur.Diagnostic
import gn.sigtb.terrain.coeur.MiseAJour
import gn.sigtb.terrain.coeur.Niveau
import gn.sigtb.terrain.coeur.StatutDeclaration
import gn.sigtb.terrain.reseau.ChauffeurAffecte
import gn.sigtb.terrain.coeur.TypeDeclaration
import gn.sigtb.terrain.donnees.EtatLocal
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

enum class Ecran {
    ACCUEIL, DECLARER, DIAGNOSTIC, PARAMETRES, CONNEXION, REENREGISTRER,
    SAISIE, IMMOBILISATION, MES_SAISIES, MISE_A_JOUR, ASSISTANCE, CONTROLE_DEPART,
    ARRET, RELEVE, MESSAGES,
}

// Contrastes sur fond blanc (texte normal, WCAG AA 4,5:1) : vert 5,6:1, orange 5,9:1, rouge 6,5:1, gris 6,0:1.
internal val VERT = Color(0xFF1B7F3B)
internal val ORANGE = Color(0xFF8A5100)
internal val ROUGE = Color(0xFFB3261E)
internal val GRIS = Color(0xFF5F6368)

@Composable
fun ApplicationTerrain(vm: TerrainViewModel, actions: ActionsSysteme) {
    MaterialTheme(colorScheme = lightColorScheme(primary = Color(0xFF1F4E79))) {
        val etat by vm.etat.collectAsStateWithLifecycle()
        val message by vm.message.collectAsStateWithLifecycle()
        val inst by vm.instantane.collectAsStateWithLifecycle()
        val enAttente by vm.declarationsEnAttente.collectAsStateWithLifecycle()
        val enErreur by vm.declarationsEnErreur.collectAsStateWithLifecycle()
        var ecran by rememberSaveable { mutableStateOf(Ecran.ACCUEIL) }
        // Saisie ouverte (code TypeSaisie) et saisie refusee a corriger (client_id), conserves a la rotation.
        var saisieCode by rememberSaveable { mutableStateOf<String?>(null) }
        var origineId by rememberSaveable { mutableStateOf<String?>(null) }
        BackHandler(enabled = ecran != Ecran.ACCUEIL) { ecran = Ecran.ACCUEIL; origineId = null }
        val aller: (Ecran) -> Unit = { ecran = it; if (it == Ecran.ACCUEIL || it == Ecran.MES_SAISIES) origineId = null }
        val ouvrirSaisie: (TypeSaisie, String?) -> Unit = { t, origine -> saisieCode = t.code; origineId = origine; ecran = Ecran.SAISIE }
        val corrigerDeclaration: (String) -> Unit = { origine -> origineId = origine; ecran = Ecran.DECLARER }

        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("SIGTB Terrain", Modifier.weight(1f).semantics { heading() }, fontSize = 28.sp, fontWeight = FontWeight.Bold)
                    Text("v${BuildConfig.VERSION_NAME}", fontSize = 16.sp, color = GRIS)
                }
                if (BuildConfig.SIGTB_ANON_KEY.isBlank()) {
                    Bandeau("Build sans cle publique : aucun appel serveur ne peut aboutir (voir la spec, section 9).", ROUGE)
                }
                if (etat.revoque) {
                    Bandeau("Jeton refuse par le serveur (tablette revoquee, suspendue, remplacee ou jeton expire) : " +
                        "plus aucun envoi ni collecte. Contacter l'administrateur.", ROUGE)
                }
                if (etat.enregistree && inst.reseau == "aucun") {
                    Bandeau("Hors connexion : les saisies restent sur la tablette ($enAttente en attente) et partiront au retour du reseau.", ORANGE)
                }
                if (etat.enregistree && enErreur > 0 && ecran != Ecran.MES_SAISIES) {
                    Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFFDECEA))) {
                        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("$enErreur saisie(s) refusee(s) par le serveur : a corriger", Modifier.weight(1f), fontSize = 18.sp, color = ROUGE,
                                fontWeight = FontWeight.SemiBold)
                            TextButton(onClick = { aller(Ecran.MES_SAISIES) }) { Text("Voir", fontSize = 18.sp) }
                        }
                    }
                }
                MiseAJour.contenu(etat.versionMinRequise, BuildConfig.VERSION_NAME, BuildConfig.SIGTB_URL)?.let { c ->
                    CarteMiseAJour(c, installer = { aller(Ecran.MISE_A_JOUR) }) { actions.ouvrirLien(c.lien) }
                }
                if (etat.versionMinRequise == null && etat.majFiche != null && ecran != Ecran.MISE_A_JOUR) {
                    Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFE8F0FA))) {
                        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("Nouvelle version ${etat.majFiche?.version} disponible", Modifier.weight(1f), fontSize = 18.sp,
                                fontWeight = FontWeight.SemiBold)
                            TextButton(onClick = { aller(Ecran.MISE_A_JOUR) }) { Text("Installer", fontSize = 18.sp) }
                        }
                    }
                }
                message?.let { m ->
                    Card(Modifier.fillMaxWidth()) {
                        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(m, Modifier.weight(1f), fontSize = 18.sp)
                            TextButton(onClick = vm::effacerMessage) { Text("OK", fontSize = 18.sp) }
                        }
                    }
                }
                when {
                    !etat.enregistree || ecran == Ecran.REENREGISTRER -> EcranEnregistrement(vm, actions) {
                        ecran = Ecran.ACCUEIL
                    }
                    ecran == Ecran.DECLARER -> EcranDeclarer(vm, actions, origineId) { aller(if (origineId != null) Ecran.MES_SAISIES else Ecran.ACCUEIL) }
                    ecran == Ecran.DIAGNOSTIC -> EcranDiagnostic(vm, aller) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.PARAMETRES -> EcranParametres(vm, actions) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.CONNEXION -> EcranConnexion(vm, faireReleve = { aller(Ecran.RELEVE) }) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.SAISIE && TypeSaisie.depuisCode(saisieCode.orEmpty()) != null ->
                        EcranSaisie(vm, actions, TypeSaisie.depuisCode(saisieCode.orEmpty())!!, origineId) {
                            aller(if (origineId != null) Ecran.MES_SAISIES else Ecran.ACCUEIL)
                        }
                    ecran == Ecran.IMMOBILISATION -> EcranImmobilisation(ouvrirSaisie) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.MES_SAISIES -> EcranMesSaisies(vm, ouvrirSaisie, corrigerDeclaration) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.MISE_A_JOUR -> EcranMiseAJour(vm, actions) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.ASSISTANCE -> EcranAssistance(vm, actions) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.CONTROLE_DEPART -> EcranControleDepart(vm, actions) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.ARRET -> EcranArret(vm) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.RELEVE -> EcranReleve(vm) { aller(Ecran.ACCUEIL) }
                    ecran == Ecran.MESSAGES -> EcranMessages(vm) { aller(Ecran.ACCUEIL) }
                    else -> EcranAccueil(vm, actions, ouvrirSaisie, aller)
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------- composants

@Composable
fun GrosBouton(texte: String, actif: Boolean = true, couleur: Color? = null, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        enabled = actif,
        modifier = Modifier.fillMaxWidth().height(76.dp),
        colors = if (couleur != null) ButtonDefaults.buttonColors(containerColor = couleur) else ButtonDefaults.buttonColors(),
    ) { Text(texte, fontSize = 22.sp, fontWeight = FontWeight.SemiBold) }
}

@Composable
fun BoutonSecondaire(texte: String, onClick: () -> Unit) {
    OutlinedButton(onClick = onClick, modifier = Modifier.fillMaxWidth().height(60.dp)) { Text(texte, fontSize = 18.sp) }
}

/**
 * Etat « Mise a jour requise » (D-210) : motif du serveur, consigne de conservation. Bouton
 * principal : mise a jour integree par-dessus (D-221) ; le lien du navigateur reste en secours.
 */
@Composable
fun CarteMiseAJour(c: MiseAJour.Contenu, installer: () -> Unit, ouvrir: () -> Unit) {
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().background(ROUGE).padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(c.titre, color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
            Text(c.motif, color = Color.White, fontSize = 18.sp)
            Text(c.consigne, color = Color.White, fontSize = 16.sp)
            Button(
                onClick = installer, modifier = Modifier.fillMaxWidth().height(60.dp),
                colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = ROUGE),
            ) { Text("Installer la mise a jour", fontSize = 18.sp, fontWeight = FontWeight.Bold) }
            OutlinedButton(onClick = ouvrir, modifier = Modifier.fillMaxWidth()) {
                Text("${c.libelleLien} (navigateur)", fontSize = 16.sp, color = Color.White)
            }
            Text(c.lien, color = Color.White, fontSize = 14.sp)
        }
    }
}

@Composable
fun Bandeau(texte: String, couleur: Color) {
    Text(
        texte,
        Modifier.fillMaxWidth().background(couleur).padding(12.dp),
        color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.SemiBold,
    )
}

@Composable
fun Ligne(libelle: String, valeur: String, couleur: Color = Color.Unspecified) {
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        Text(libelle, Modifier.weight(0.45f), fontSize = 17.sp, color = GRIS)
        Text(valeur, Modifier.weight(0.55f), fontSize = 17.sp, color = couleur, fontWeight = FontWeight.Medium)
    }
}

private val formatHeure = SimpleDateFormat("dd/MM HH:mm:ss", Locale.FRANCE)

fun heure(ms: Long?): String = ms?.let { formatHeure.format(Date(it)) } ?: "jamais"

fun age(ms: Long?, maintenant: Long): String {
    if (ms == null) return "jamais"
    val s = (maintenant - ms) / 1000
    return when {
        s < 0 -> "dans le futur (horloge ?)"
        s < 60 -> "il y a $s s"
        s < 3600 -> "il y a ${s / 60} min"
        else -> "il y a ${s / 3600} h ${(s % 3600) / 60} min"
    }
}

// ---------------------------------------------------------------------------- synthese (T6)

private fun couleurNiveau(n: Niveau): Color = when (n) {
    Niveau.BON -> VERT
    Niveau.ATTENTION -> ORANGE
    Niveau.ALERTE -> ROUGE
}

/** Trois voyants : derniere synchronisation, file en attente, etat GPS (aucune valeur inventee). */
@Composable
fun CarteSynthese(vm: TerrainViewModel) {
    val e by vm.etat.collectAsStateWithLifecycle()
    val i by vm.instantane.collectAsStateWithLifecycle()
    val positions by vm.positionsEnAttente.collectAsStateWithLifecycle()
    val ancienne by vm.plusAncienneEnAttente.collectAsStateWithLifecycle()
    val declarations by vm.declarationsEnAttente.collectAsStateWithLifecycle()
    val declErreur by vm.declarationsEnErreur.collectAsStateWithLifecycle()
    val dernierEnvoi = listOfNotNull(e.dernierEnvoiPositionsMs, e.dernierEnvoiDeclarationsMs).maxOrNull()
    val s = Diagnostic.synthese(
        maintenantMs = i.maintenantMs,
        dernierEnvoiMs = dernierEnvoi,
        positionsEnAttente = positions,
        declarationsEnAttente = declarations,
        declarationsEnErreur = declErreur,
        plusAncienneEnAttenteMs = ancienne,
        localisationActive = i.localisationActive,
        gpsActif = i.gpsActive,
        collecteActive = e.collecteActive,
        derniereCaptureMs = e.derniereCaptureMs,
    )
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp)) {
            Text("Etat de la tablette", fontSize = 19.sp, fontWeight = FontWeight.Bold)
            listOf(s.synchro, s.file, s.gps).forEach { v -> Ligne(v.titre, v.detail, couleurNiveau(v.niveau)) }
        }
    }
}

// ---------------------------------------------------------------------------- enregistrement

@Composable
fun EcranEnregistrement(vm: TerrainViewModel, actions: ActionsSysteme, retour: () -> Unit) {
    val etat by vm.etat.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    var code by rememberSaveable { mutableStateOf("") }
    var serie by rememberSaveable { mutableStateOf("") }
    Text("Enregistrement de la tablette", fontSize = 24.sp, fontWeight = FontWeight.Bold)
    Text(
        "Reserve au chef de parc. Saisir ou scanner le code d'invitation a usage unique cree dans SIGTB. " +
            "Le code expire apres quelques minutes.",
        fontSize = 17.sp,
    )
    OutlinedTextField(
        value = code, onValueChange = { code = Codes.formaterSaisieInvitation(it) },
        label = { Text("Code d'invitation (XXXX-XXXX-XXXX)") },
        singleLine = true, modifier = Modifier.fillMaxWidth(),
        textStyle = MaterialTheme.typography.headlineSmall,
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters),
    )
    BoutonSecondaire("Scanner le code QR") {
        actions.scannerCode { lu -> if (lu != null) code = lu }
    }
    OutlinedTextField(
        value = serie, onValueChange = { serie = it.take(60) },
        label = { Text("Numero de serie (etiquette de la tablette, facultatif)") },
        singleLine = true, modifier = Modifier.fillMaxWidth(),
    )
    GrosBouton(if (occupe) "Enregistrement..." else "Enregistrer la tablette", actif = !occupe && Codes.invitation(code) != null) {
        vm.enregistrer(code, serie)
    }
    if (etat.enregistree) BoutonSecondaire("Annuler", retour)
}

// ---------------------------------------------------------------------------- accueil

/**
 * Accueil par profil (D-221) : chauffeur, pointeur ou peseur choisit une fois son profil sur la
 * tablette ; seuls l'ordre et le choix des gros boutons changent (aucun droit en plus).
 */
@Composable
fun EcranAccueil(vm: TerrainViewModel, actions: ActionsSysteme, ouvrirSaisie: (TypeSaisie, String?) -> Unit, aller: (Ecran) -> Unit) {
    val etat by vm.etat.collectAsStateWithLifecycle()
    val inst by vm.instantane.collectAsStateWithLifecycle()
    val positions by vm.positionsEnAttente.collectAsStateWithLifecycle()
    val declarations by vm.declarationsEnAttente.collectAsStateWithLifecycle()

    CarteEtat(etat)

    val manque = !inst.permissionPrecise || !inst.permissionArrierePlan || !inst.permissionNotifications ||
        !inst.batterieNonOptimisee || !inst.localisationActive
    if (manque && !etat.revoque) CartePermissions(inst, actions)

    if (etat.revoque) {
        GrosBouton("Reenregistrer avec un nouveau code") { aller(Ecran.REENREGISTRER) }
        BoutonSecondaire("Diagnostic") { aller(Ecran.DIAGNOSTIC) }
        return
    }
    if (!etat.serviceActif) {
        GrosBouton("Demarrer le service terrain", actif = inst.permissionPrecise, couleur = VERT) { vm.demarrerService() }
    }

    val profil = Profil.depuisCode(etat.profil)
    if (profil == null) {
        ChoixProfil { vm.choisirProfil(it) }
    } else {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Profil : ${profil.libelle}", Modifier.weight(1f), fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
            TextButton(onClick = { vm.choisirProfil(null) }) { Text("Changer de profil", fontSize = 16.sp) }
        }
        // Defauts ouverts du camion (D-232) : liste courte, lecture seule.
        Releve.defautsOuverts(etat.controlePoints, etat.listes, etat.lectureReleve)?.takeIf { it.defauts.isNotEmpty() }?.let {
            CarteDefautsOuverts(it, max = 3)
        }
        profil.actions.forEach { a ->
            when (a) {
                ActionAccueil.SERVICE -> if (!etat.serviceOuvert) {
                    GrosBouton("Ouvrir mon service (chauffeur)", couleur = VERT) { aller(Ecran.CONNEXION) }
                } else {
                    BoutonSecondaire("Fermer le service de ${etat.chauffeurServeur ?: "ce chauffeur"}") { aller(Ecran.CONNEXION) }
                }
                ActionAccueil.CONTROLE -> BoutonControleAccueil(vm) { aller(Ecran.CONTROLE_DEPART) }
                ActionAccueil.ETAPE -> CarteEtapeVoyage(vm)
                ActionAccueil.ARRET -> BoutonArretAccueil(vm) { aller(Ecran.ARRET) }
                ActionAccueil.MESSAGES -> GrosBouton(a.libelle) { aller(Ecran.MESSAGES) }
                ActionAccueil.RELEVE -> BoutonSecondaire(a.libelle) { aller(Ecran.RELEVE) }
                ActionAccueil.CONSIGNES -> CarteConsignes(vm)
                ActionAccueil.AIDE -> GrosBouton(a.libelle, couleur = ROUGE) { aller(Ecran.ASSISTANCE) }
                ActionAccueil.IMMOBILISATION -> GrosBouton(a.libelle) { aller(Ecran.IMMOBILISATION) }
                ActionAccueil.DECLARER -> GrosBouton(a.libelle) { aller(Ecran.DECLARER) }
                ActionAccueil.MES_SAISIES -> BoutonSecondaire(a.libelle) { aller(Ecran.MES_SAISIES) }
                else -> a.saisie?.let { t -> GrosBouton(a.libelle) { ouvrirSaisie(t, null) } }
            }
        }
    }
    BoutonSecondaire("Diagnostic") { aller(Ecran.DIAGNOSTIC) }
    // Espace agent (D-214) : hors service chauffeur seulement, pour ne pas distraire le conducteur.
    if (!etat.serviceOuvert) CarteEspaceAgent(actions)
    CarteSynthese(vm)
    Text(
        "En attente d'envoi : $positions position(s), $declarations saisie(s) ou declaration(s)",
        fontSize = 17.sp, color = if (positions + declarations > 0) ORANGE else GRIS,
    )
    TextButton(onClick = { aller(Ecran.MISE_A_JOUR) }) { Text("Mise a jour de l'application", fontSize = 16.sp) }
    TextButton(onClick = { aller(Ecran.PARAMETRES) }) { Text("Parametres (reserve au technicien)", fontSize = 16.sp) }
}

/**
 * Ma mission (D-213, etendue par D-215) : voyage engage detaille (reference, camion, chargement,
 * destination, poste, chargeuse ; « non renseigne » si le serveur ne l'a pas), etat confirme et
 * etape suivante, puis les voyages suivants du poste. Etape suivante : un gros bouton au libelle
 * clair, seulement service ouvert ; la declaration part dans la file (hors ligne possible) avec
 * l'heure et la position ; le voyage n'avance que lorsque le pointeur la confirme.
 */
@Composable
fun CarteEtapeVoyage(vm: TerrainViewModel) {
    val etat by vm.etat.collectAsStateWithLifecycle()
    val sit by vm.situationEtapes.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val s = sit
    Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFEFF6EF))) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Ma mission", fontSize = 21.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
            if (s?.tripId == null) {
                Text("Aucun voyage affecte a ce camion pour le moment.", fontSize = 18.sp, color = GRIS)
                Text("Etat lu ${age(etat.serviceRecuMs, System.currentTimeMillis())}", fontSize = 15.sp, color = GRIS)
                VoyagesSuivants(etat.voyagesSuivants)
                return@Column
            }
            // Mission lue avec l'objet service ; absente d'un serveur anterieur : seules les lignes connues.
            val m = etat.mission?.takeIf { it.tripId == s.tripId }
            Ligne("Voyage", m?.reference ?: etat.tripReference ?: "en cours")
            if (m != null) {
                Ligne("Camion", Mission.texte(m.immatriculation ?: etat.immatriculation))
                Ligne("Chargement", Mission.texte(m.siteChargement))
                Ligne("Destination", Mission.texte(m.destination))
                Ligne("Poste", Mission.texte(m.posteLibelle) + (m.ordre?.let { " (voyage n° $it)" } ?: ""))
                Ligne("Chargeuse", Mission.texte(m.chargeuse))
                Ligne("Distance", Mission.distance(m.distancePrevueKm))
            }
            Ligne("Etat confirme", EtapesVoyage.libelleEtat(s.etatConfirme))
            Text("Etat lu ${age(etat.serviceRecuMs, System.currentTimeMillis())}", fontSize = 15.sp, color = GRIS)
            if (s.enAttente.isNotEmpty()) {
                Text(
                    "En attente de confirmation par le pointeur : " +
                        s.enAttente.joinToString(", ") { EtapesVoyage.libelleEtat(it) },
                    fontSize = 18.sp, color = ORANGE, fontWeight = FontWeight.SemiBold,
                )
            }
            s.rejet?.let { r ->
                Text(
                    "Refusee par le pointeur : ${EtapesVoyage.libelleEtat(r.etape)}${r.motif?.let { " (motif : $it)" } ?: ""}",
                    fontSize = 17.sp, color = ROUGE,
                )
            }
            val suivante = s.suivante
            if (suivante != null && !etat.serviceOuvert) {
                Text("Ouvrir le service pour declarer les etapes du voyage.", fontSize = 17.sp, color = GRIS)
            } else if (suivante != null) {
                GrosBouton(suivante.bouton, actif = !occupe, couleur = VERT) { vm.declarerEtape(suivante) }
            } else {
                Text(
                    when (s.etatEffectif) {
                        "DELIVERED" -> "Livraison declaree : rotation terminee pour la tablette."
                        else -> "Etape suivante au bureau (pesee ou decision du pointeur)."
                    },
                    fontSize = 17.sp, color = GRIS,
                )
            }
            VoyagesSuivants(etat.voyagesSuivants)
        }
    }
}

@Composable
fun CarteEtat(etat: EtatLocal) {
    val (texteCollecte, couleur) = when {
        etat.revoque -> "Arretee : jeton refuse" to ROUGE
        etat.collecteActive -> "Active" to VERT
        !etat.serviceActif -> "Service arrete" to GRIS
        else -> "Arretee : ${etat.motifBlocage ?: "en attente"}" to ORANGE
    }
    val shift: String = etat.posteLibelle ?: when {
        etat.enService == true -> "Ouvert"
        etat.configurationRecueMs == null -> "Inconnu (configuration non recue)"
        else -> "Aucun shift ouvert"
    }
    Card(
        Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = Color(0xFFF2F5F9)),
    ) {
        Column(Modifier.padding(16.dp)) {
            Ligne("Camion", etat.immatriculation ?: if (etat.vehicleId != null) "Associe" else "Non associe")
            Ligne("Chauffeur", if (etat.serviceOuvert) etat.chauffeurServeur ?: "Service ouvert" else "Aucun service ouvert")
            Ligne("Shift", shift)
            Ligne("Note d'information", when (etat.noteInformationSignee) { true -> "Signee"; false -> "Non signee"; null -> "Inconnue" },
                if (etat.noteInformationSignee == true) VERT else ORANGE)
            Ligne("Tablette", etat.etatAppareil ?: "Inconnu")
            Spacer(Modifier.height(8.dp))
            Text("Collecte GPS : $texteCollecte", fontSize = 21.sp, fontWeight = FontWeight.Bold, color = couleur)
        }
    }
}

@Composable
fun CartePermissions(inst: Instantane, actions: ActionsSysteme) {
    Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFFFF4E5))) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Reglages necessaires", fontSize = 20.sp, fontWeight = FontWeight.Bold)
            Text(
                "La position du camion n'est enregistree que pendant le service (shift ouvert, note d'information signee). " +
                    "Elle sert au suivi des rotations et n'est visible que par l'exploitation, la direction et l'administrateur.",
                fontSize = 16.sp,
            )
            if (!inst.localisationActive) BoutonSecondaire("Activer la localisation de la tablette", actions.ouvrirReglagesLocalisation)
            if (!inst.permissionPrecise) BoutonSecondaire("Autoriser la position precise", actions.demanderLocalisation)
            if (inst.permissionPrecise && !inst.permissionArrierePlan) {
                Text("Choisir « Toujours autoriser » : la collecte continue ecran verrouille.", fontSize = 16.sp)
                BoutonSecondaire("Autoriser la position en permanence", actions.demanderArrierePlan)
            }
            if (!inst.permissionNotifications) {
                Text("La notification permanente signale que la collecte est en cours.", fontSize = 16.sp)
                BoutonSecondaire("Autoriser les notifications", actions.demanderNotifications)
            }
            if (!inst.batterieNonOptimisee) {
                Text("Sans cette exemption, Android peut suspendre la collecte et l'envoi.", fontSize = 16.sp)
                BoutonSecondaire("Desactiver l'optimisation de batterie", actions.demanderBatterie)
            }
        }
    }
}

// ---------------------------------------------------------------------------- connexion

/**
 * Ouverture du service : le chauffeur choisit son nom parmi les chauffeurs affectes au camion,
 * puis tape son code personnel a 6 chiffres (decision du proprietaire du 2026-11-22, contrats 3.7).
 * Ni e-mail ni mot de passe ; le code n'est jamais conserve sur la tablette.
 */
@Composable
fun EcranConnexion(vm: TerrainViewModel, faireReleve: () -> Unit = {}, retour: () -> Unit) {
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val etat by vm.etat.collectAsStateWithLifecycle()
    val chauffeurs by vm.chauffeurs.collectAsStateWithLifecycle()
    var choisi by remember { mutableStateOf<ChauffeurAffecte?>(null) }
    var code by remember { mutableStateOf("") }
    var confirmerFermeture by remember { mutableStateOf(false) }

    if (etat.serviceOuvert) {
        Text("Service ouvert : ${etat.chauffeurServeur ?: "chauffeur"}", fontSize = 22.sp, fontWeight = FontWeight.Bold)
        etat.posteLibelle?.let { Text("Shift : $it", fontSize = 18.sp) }
        CarteDerniereReleve(vm)
        // Releve de fin de service proposee avant la fermeture (D-232).
        GrosBouton(Releve.LIBELLE, actif = !occupe, onClick = faireReleve)
        GrosBouton("Fermer mon service", couleur = ROUGE, actif = !occupe) { confirmerFermeture = true }
        BoutonSecondaire("Retour", retour)
        if (confirmerFermeture) {
            AlertDialog(
                onDismissRequest = { confirmerFermeture = false },
                title = { Text("Fermer le service ?") },
                text = {
                    Text("Avez-vous fait la releve de fin de service (compteur, carburant, defauts) pour le chauffeur suivant ? " +
                        "La collecte de position s'arrete jusqu'a l'ouverture d'un nouveau service.")
                },
                confirmButton = { TextButton(onClick = { confirmerFermeture = false; vm.fermerService() }) { Text("Fermer le service") } },
                dismissButton = {
                    Row {
                        TextButton(onClick = { confirmerFermeture = false; faireReleve() }) { Text("Faire la releve") }
                        TextButton(onClick = { confirmerFermeture = false }) { Text("Annuler") }
                    }
                },
            )
        }
        return
    }

    Text("Ouvrir mon service", fontSize = 24.sp, fontWeight = FontWeight.Bold)
    // Chauffeur entrant : releve du chauffeur precedent et defauts ouverts (D-232).
    CarteDerniereReleve(vm)
    CarteDefautsOuverts(Releve.defautsOuverts(etat.controlePoints, etat.listes, etat.lectureReleve), max = 3)
    val selection = choisi
    if (selection == null) {
        Text("Choisir son nom :", fontSize = 18.sp)
        if (chauffeurs.isEmpty()) {
            GrosBouton(if (occupe) "Chargement..." else "Afficher les chauffeurs du camion", actif = !occupe) { vm.chargerChauffeurs() }
        } else {
            chauffeurs.forEach { c -> GrosBouton(c.nom) { choisi = c; code = "" } }
            BoutonSecondaire("Actualiser la liste") { vm.chargerChauffeurs() }
        }
        BoutonSecondaire("Retour", retour)
        return
    }
    Text(selection.nom, fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
    OutlinedTextField(
        value = code,
        onValueChange = { v -> code = v.filter { it in '0'..'9' }.take(Codes.LONGUEUR_CODE_CHAUFFEUR) },
        label = { Text("Code chauffeur (6 chiffres)") },
        singleLine = true, modifier = Modifier.fillMaxWidth(),
        textStyle = MaterialTheme.typography.headlineMedium,
        visualTransformation = PasswordVisualTransformation(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
    )
    GrosBouton(if (occupe) "Verification..." else "Ouvrir mon service", couleur = VERT,
        actif = !occupe && Codes.codeChauffeurValide(code)) {
        vm.ouvrirService(selection, code)
        code = ""
    }
    BoutonSecondaire("Ce n'est pas moi") { choisi = null; code = "" }
}

// ---------------------------------------------------------------------------- declarer

@Composable
fun EcranDeclarer(vm: TerrainViewModel, actions: ActionsSysteme, origineId: String?, retour: () -> Unit) {
    val etat by vm.etat.collectAsStateWithLifecycle()
    val recentes by vm.declarationsRecentes.collectAsStateWithLifecycle()
    val origine = origineId?.let { id -> recentes.firstOrNull { it.clientId == id } }
    var type by rememberSaveable(origineId) { mutableStateOf(origine?.let { TypeDeclaration.depuisCode(it.type) }) }
    var observation by rememberSaveable(origineId, origine?.clientId) { mutableStateOf(origine?.observation.orEmpty()) }
    var positionPneu by rememberSaveable(origineId, origine?.clientId) { mutableStateOf(PneusPosition.positionDe(origine?.valeurs)) }
    val photos = remember { mutableStateListOf<PhotoPrete>() }

    if (origineId != null) {
        // Correction (D-210) : meme type que l'originale, nouvelle saisie liee ; l'originale reste conservee.
        Text("Corriger une declaration refusee", fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
        if (origine == null) {
            Text(if (recentes.isEmpty()) "Lecture de la saisie d'origine..." else "Saisie d'origine introuvable sur la tablette.", fontSize = 18.sp, color = ROUGE)
            BoutonSecondaire("Retour", retour)
            return
        }
        CarteOrigine(origine)
        val t = type ?: TypeDeclaration.depuisCode(origine.type)
        if (t == null) { BoutonSecondaire("Retour", retour); return }
        Text(t.libelle, fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
        OutlinedTextField(
            value = observation, onValueChange = { observation = it.take(1000) },
            label = { Text("Observation") }, modifier = Modifier.fillMaxWidth().height(140.dp),
            textStyle = MaterialTheme.typography.bodyLarge,
        )
        if (t == TypeDeclaration.PROBLEME_PNEUMATIQUE) ChoixPositionPneu(etat.listes?.positionsPneus, positionPneu) { positionPneu = it }
        ZonePhotos(photos, actions)
        GrosBouton("Enregistrer la correction", couleur = VERT) {
            vm.corrigerDeclaration(t, observation, photos.toList(), origineId, positionPneu) { ok -> if (ok) { photos.clear(); retour() } }
        }
        BoutonSecondaire("Annuler") { photos.forEach { it.fichier.delete() }; photos.clear(); retour() }
        return
    }

    Text("Declarer", fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    if (!etat.serviceOuvert) {
        Bandeau("Aucun service ouvert : la declaration sera enregistree sans chauffeur.", ORANGE)
    }
    val choisi = type
    if (choisi == null) {
        GrilleDeclarations { type = it }
        BoutonSecondaire("Retour", retour)
    } else {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(iconeDeclaration(choisi), contentDescription = null, modifier = Modifier.size(40.dp), tint = couleurFamille(choisi.famille))
            Text(choisi.libelle, fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
        }
        Text("L'heure et la position de la tablette sont ajoutees automatiquement.", fontSize = 16.sp, color = GRIS)
        OutlinedTextField(
            value = observation, onValueChange = { observation = it.take(1000) },
            label = { Text(if (choisi.descriptionObligatoire) "Description courte (obligatoire)" else "Description courte (facultatif)") },
            modifier = Modifier.fillMaxWidth().height(140.dp),
            textStyle = MaterialTheme.typography.bodyLarge,
        )
        if (choisi == TypeDeclaration.PROBLEME_PNEUMATIQUE) ChoixPositionPneu(etat.listes?.positionsPneus, positionPneu) { positionPneu = it }
        ZonePhotos(photos, actions)
        val erreur = TypeDeclaration.valider(choisi, observation)
            ?: if (choisi == TypeDeclaration.PROBLEME_PNEUMATIQUE) PneusPosition.valider(positionPneu, etat.listes?.positionsPneus) else null
        GrosBouton("Enregistrer la declaration", actif = erreur == null, couleur = VERT) {
            vm.declarer(choisi, observation, photos.toList(), positionPneu) { ok -> if (ok) { type = null; observation = ""; positionPneu = null; photos.clear() } }
        }
        erreur?.let { Text(it, fontSize = 16.sp, color = ORANGE) }
        BoutonSecondaire("Annuler") {
            photos.forEach { it.fichier.delete() }
            type = null; observation = ""; positionPneu = null; photos.clear()
        }
    }

    val declarations = recentes.filter { TypeDeclaration.depuisCode(it.type) != null }.take(10)
    if (declarations.isNotEmpty()) {
        Text("Dernieres declarations", fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
        declarations.forEach { d -> CarteLigne(d, corriger = null) }
    }
}

// ---------------------------------------------------------------------------- diagnostic

@Composable
fun EcranDiagnostic(vm: TerrainViewModel, aller: (Ecran) -> Unit, retour: () -> Unit) {
    val e by vm.etat.collectAsStateWithLifecycle()
    val i by vm.instantane.collectAsStateWithLifecycle()
    val positions by vm.positionsEnAttente.collectAsStateWithLifecycle()
    val ancienne by vm.plusAncienneEnAttente.collectAsStateWithLifecycle()
    val rejetees by vm.positionsRejetees.collectAsStateWithLifecycle()
    val ancienAppareil by vm.positionsAncienAppareil.collectAsStateWithLifecycle()
    val declarations by vm.declarationsEnAttente.collectAsStateWithLifecycle()
    val declErreur by vm.declarationsEnErreur.collectAsStateWithLifecycle()
    val now = i.maintenantMs

    Text("Diagnostic", fontSize = 24.sp, fontWeight = FontWeight.Bold)
    CarteSynthese(vm)
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp)) {
            Text("File locale", fontSize = 19.sp, fontWeight = FontWeight.Bold)
            Ligne("Positions en attente", "$positions", if (positions > 0) ORANGE else VERT)
            Ligne("Plus ancienne en attente", age(ancienne, now))
            Ligne("Positions rejetees (conservees)", "$rejetees", if (rejetees > 0) ROUGE else Color.Unspecified)
            if (ancienAppareil > 0) Ligne("Positions d'un ancien enregistrement", "$ancienAppareil (non transmissibles)", ROUGE)
            Ligne("Declarations en attente", "$declarations", if (declarations > 0) ORANGE else VERT)
            Ligne("Declarations refusees ou en erreur", "$declErreur", if (declErreur > 0) ROUGE else Color.Unspecified)
            Ligne("Dernier envoi de positions", "${heure(e.dernierEnvoiPositionsMs)} (${age(e.dernierEnvoiPositionsMs, now)})")
            Ligne("Dernier envoi de declarations", heure(e.dernierEnvoiDeclarationsMs))
            Ligne("Derniere sante envoyee", heure(e.derniereSanteMs))
            Ligne("Derniere erreur", e.derniereErreur?.let { "$it (${heure(e.derniereErreurMs)})" } ?: "aucune",
                if (e.derniereErreur != null) ROUGE else Color.Unspecified)
        }
    }
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp)) {
            Text("GPS", fontSize = 19.sp, fontWeight = FontWeight.Bold)
            Ligne("Localisation systeme", if (i.localisationActive) "Activee" else "Desactivee", if (i.localisationActive) VERT else ROUGE)
            Ligne("Recepteur GPS", if (i.gpsActive) "Actif" else "Inactif", if (i.gpsActive) VERT else ROUGE)
            Ligne("Collecte", if (e.collecteActive) "Active" else "Arretee : ${e.motifBlocage ?: "-"}", if (e.collecteActive) VERT else ORANGE)
            Ligne("Source", e.fournisseurLocalisation ?: "-")
            Ligne("Deplacement", e.etatDeplacement ?: "Inconnu")
            Ligne("Intervalle de collecte", e.intervalleS?.let { "$it s" } ?: "-")
            Ligne("Derniere position (capture)", "${heure(e.derniereCaptureMs)} (${age(e.derniereCaptureMs, now)})")
            Ligne("Precision", e.dernierePrecisionM?.let { "%.0f m".format(it) } ?: "-")
        }
    }
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp)) {
            Text("Tablette", fontSize = 19.sp, fontWeight = FontWeight.Bold)
            Ligne("Reseau", i.reseau, if (i.reseau == "aucun") ORANGE else VERT)
            Ligne("Batterie", i.batteriePct?.let { "$it %" + if (i.enCharge) " (en charge)" else "" } ?: "inconnue")
            Ligne("Optimisation batterie", if (i.batterieNonOptimisee) "Desactivee (bien)" else "Active (risque d'arret)",
                if (i.batterieNonOptimisee) VERT else ROUGE)
            Ligne("Permission precise", if (i.permissionPrecise) "Oui" else "Non", if (i.permissionPrecise) VERT else ROUGE)
            Ligne("Permission permanente", if (i.permissionArrierePlan) "Oui" else "Non", if (i.permissionArrierePlan) VERT else ROUGE)
            Ligne("Notifications", if (i.permissionNotifications) "Oui" else "Non")
            Ligne("Service", if (e.serviceActif) "En cours" else "Arrete")
            Ligne("Dernier demarrage", heure(e.dernierDemarrageServiceMs))
            Ligne("Dernier arret", heure(e.dernierArretServiceMs))
            Ligne("Derive d'horloge (serveur - tablette)", e.deriveHorlogeMs?.let { "${it / 1000} s" } ?: "inconnue")
            Ligne("Configuration recue", "${heure(e.configurationRecueMs)} (${age(e.configurationRecueMs, now)})")
            Ligne("Version", "${BuildConfig.VERSION_NAME} (code ${BuildConfig.VERSION_CODE})")
            Ligne("Listes de choix", e.listes?.let { "copie du ${heure(it.serveurLeMs ?: it.recueLeMs)}" } ?: "jamais recues",
                if (e.listes == null) ORANGE else Color.Unspecified)
            e.listesErreur?.let { Ligne("Derniere lecture des listes", it, ORANGE) }
            Ligne("Derniere verification de version", "${heure(e.majVerifieeMs)}${e.majMessage?.let { m -> " : $m" } ?: ""}")
        }
    }
    GrosBouton("Envoyer maintenant") { vm.envoyerMaintenant() }
    BoutonSecondaire("Mes saisies et leur etat") { aller(Ecran.MES_SAISIES) }
    BoutonSecondaire("Actualiser les listes de choix") { vm.actualiserListes() }
    BoutonSecondaire("Retour", retour)
}

// ---------------------------------------------------------------------------- parametres

@Composable
fun EcranParametres(vm: TerrainViewModel, actions: ActionsSysteme, retour: () -> Unit) {
    val e by vm.etat.collectAsStateWithLifecycle()
    var confirmerArret by remember { mutableStateOf(false) }
    Text("Parametres (reserve au technicien)", fontSize = 24.sp, fontWeight = FontWeight.Bold)
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp)) {
            Ligne("Serveur", BuildConfig.SIGTB_URL)
            Ligne("Appareil", e.appareilId ?: "-")
            Ligne("Etat", e.etatAppareil ?: "-")
            Ligne("Expiration du jeton", heure(e.jetonExpireMs))
            val f = e.parametresFrequence()
            Ligne("Frequences (s)", "mouvement ${f.mouvementS}, lent ${f.lentS}, arret ${f.arretS}, immobilisation ${f.immobilisationS}")
            Ligne("Origine des frequences", if (e.frequences != null) "Serveur" else "Valeurs initiales du CDC")
            Ligne("Taille de lot", "${e.lotReduit ?: e.lotMax ?: 200}")
        }
    }
    GrosBouton("Actualiser la configuration") { vm.actualiser() }
    CarteEspaceAgent(actions)
    BoutonSecondaire("Reglages de localisation", actions.ouvrirReglagesLocalisation)
    BoutonSecondaire("Reglages de l'application", actions.ouvrirReglagesApplication)
    BoutonSecondaire("Optimisation de batterie", actions.demanderBatterie)
    if (e.serviceActif) {
        Button(
            onClick = { confirmerArret = true },
            modifier = Modifier.fillMaxWidth().height(60.dp),
            colors = ButtonDefaults.buttonColors(containerColor = ROUGE),
        ) { Text("Arreter le service terrain", fontSize = 18.sp) }
    }
    BoutonSecondaire("Retour", retour)
    if (confirmerArret) {
        AlertDialog(
            onDismissRequest = { confirmerArret = false },
            title = { Text("Arreter le service ?") },
            text = { Text("Plus aucune position ne sera collectee jusqu'au redemarrage du service. Les donnees en attente sont conservees.") },
            confirmButton = { TextButton(onClick = { confirmerArret = false; vm.arreterService() }) { Text("Arreter") } },
            dismissButton = { TextButton(onClick = { confirmerArret = false }) { Text("Annuler") } },
        )
    }
}
