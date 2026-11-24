package gn.sigtb.terrain.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Create
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.List
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import gn.sigtb.terrain.BuildConfig
import gn.sigtb.terrain.PhotoPrete
import gn.sigtb.terrain.coeur.ControleDepart
import gn.sigtb.terrain.coeur.ControleDuJour
import gn.sigtb.terrain.coeur.EspaceAgent
import gn.sigtb.terrain.coeur.FamilleDeclaration
import gn.sigtb.terrain.coeur.ReponsePoint
import gn.sigtb.terrain.coeur.ResultatPoint
import gn.sigtb.terrain.coeur.TypeDeclaration

// ---------------------------------------------------------------------------- declarations (D-216)

internal fun couleurFamille(f: FamilleDeclaration): Color = when (f) {
    FamilleDeclaration.TECHNIQUE -> ORANGE
    FamilleDeclaration.SECURITE -> ROUGE
    FamilleDeclaration.EXPLOITATION -> Color(0xFF1F4E79)
}

/** Icone d'appoint ; le libelle reste toujours ecrit en clair. */
internal fun iconeDeclaration(t: TypeDeclaration): ImageVector = when (t) {
    TypeDeclaration.PANNE, TypeDeclaration.PROBLEME_MOTEUR -> Icons.Filled.Build
    TypeDeclaration.PROBLEME_PNEUMATIQUE, TypeDeclaration.PROBLEME_ELECTRIQUE -> Icons.Filled.Settings
    TypeDeclaration.PROBLEME_FREINAGE, TypeDeclaration.PROBLEME_DIRECTION, TypeDeclaration.FUITE,
    TypeDeclaration.ACCIDENT, TypeDeclaration.ANOMALIE_SECURITE -> Icons.Filled.Warning
    TypeDeclaration.IMMOBILISATION_SIGNALEE -> Icons.Filled.Lock
    TypeDeclaration.PROBLEME_CHARGEMENT -> Icons.Filled.List
    TypeDeclaration.ANOMALIE -> Icons.Filled.Info
    TypeDeclaration.OBSERVATION -> Icons.Filled.Create
    TypeDeclaration.PAUSE_DEBUT -> Icons.Filled.DateRange
    TypeDeclaration.PAUSE_FIN -> Icons.Filled.PlayArrow
    TypeDeclaration.ARRIVEE -> Icons.Filled.Place
}

private fun titreFamille(f: FamilleDeclaration): String = when (f) {
    FamilleDeclaration.TECHNIQUE -> "Probleme technique du camion"
    FamilleDeclaration.SECURITE -> "Securite"
    FamilleDeclaration.EXPLOITATION -> "Exploitation, pauses, arrivee"
}

/** Grille de gros boutons avec icone, par famille (D-216). */
@Composable
fun GrilleDeclarations(choisir: (TypeDeclaration) -> Unit) {
    FamilleDeclaration.entries.forEach { f ->
        val types = TypeDeclaration.entries.filter { it.famille == f }
        if (types.isEmpty()) return@forEach
        Text(titreFamille(f), fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
        types.chunked(2).forEach { paire ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                paire.forEach { t ->
                    Button(
                        onClick = { choisir(t) },
                        modifier = Modifier.weight(1f).height(112.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = couleurFamille(t.famille)),
                    ) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Icon(iconeDeclaration(t), contentDescription = null, modifier = Modifier.size(36.dp))
                            Text(t.libelle, fontSize = 19.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
                        }
                    }
                }
                if (paire.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
}

// ---------------------------------------------------------------------------- controle avant depart (D-217)

private fun libelleOrigine(c: ControleDuJour): String = when (c.origine) {
    "bureau" -> "saisi au bureau"
    "serveur" -> "recu par le serveur"
    else -> "sur la tablette"
}

/** Ligne « dernier controle du jour » (serveur ou file locale), jamais inventee. */
@Composable
fun LigneDernierControle(dernier: ControleDuJour?) {
    if (dernier == null) {
        Text("Aucun controle avant depart aujourd'hui.", fontSize = 17.sp, color = GRIS)
        return
    }
    val couleur = when (dernier.resultat) {
        "conforme" -> VERT
        "non_conforme" -> ROUGE
        null -> ORANGE
        else -> ORANGE
    }
    Text("Dernier controle du jour : ${heure(dernier.heureMs)} (${libelleOrigine(dernier)})", fontSize = 17.sp)
    Text(ControleDepart.libelleResultat(dernier.resultat), fontSize = 17.sp, color = couleur, fontWeight = FontWeight.Medium)
}

/**
 * Bouton du controle a l'accueil chauffeur : mis en avant (gros bouton orange) quand le depart
 * exige un controle du jour et qu'aucun n'est connu, ou que le dernier est non conforme.
 */
@Composable
fun BoutonControleAccueil(vm: TerrainViewModel, ouvrir: () -> Unit) {
    val e by vm.etat.collectAsStateWithLifecycle()
    val locaux by vm.controlesLocaux.collectAsStateWithLifecycle()
    val inst by vm.instantane.collectAsStateWithLifecycle()
    val lecture = e.controlePoints
    val exige = ControleDepart.exige(lecture, e.listes)
    val dernier = ControleDepart.dernierDuJour(lecture?.dernierDuJour, lecture?.recueLeMs, locaux, inst.maintenantMs)
    if (ControleDepart.aMettreEnAvant(exige, dernier)) {
        GrosBouton("Controle avant depart a faire", couleur = ORANGE, onClick = ouvrir)
        Text("Exige avant le depart au chargement.", fontSize = 16.sp, color = ORANGE)
    } else {
        BoutonSecondaire(ControleDepart.LIBELLE + (dernier?.let { " (fait a ${heure(it.heureMs)})" } ?: ""), ouvrir)
    }
}

/**
 * Controle avant depart : pour chaque point applicable au camion, Conforme / Non conforme / Sans
 * objet en gros boutons, observation obligatoire si non conforme ; photo, compteur et note
 * facultatifs. Le controle part dans la file (hors ligne possible) ; le serveur calcule le
 * resultat avec la regle du bureau (D-054).
 */
@Composable
fun EcranControleDepart(vm: TerrainViewModel, actions: ActionsSysteme, retour: () -> Unit) {
    val e by vm.etat.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val locaux by vm.controlesLocaux.collectAsStateWithLifecycle()
    val inst by vm.instantane.collectAsStateWithLifecycle()
    val reponses = remember { mutableStateMapOf<String, ResultatPoint>() }
    val observations = remember { mutableStateMapOf<String, String>() }
    var compteur by rememberSaveable { mutableStateOf("") }
    var note by rememberSaveable { mutableStateOf("") }
    val photos = remember { mutableStateListOf<PhotoPrete>() }

    LaunchedEffect(Unit) { vm.actualiserControleDepart(silencieux = true) }

    Text(ControleDepart.LIBELLE, fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    val lecture = e.controlePoints
    val points = ControleDepart.points(lecture, e.listes)
    val source = when {
        lecture != null && (e.listes == null || lecture.recueLeMs >= e.listes!!.recueLeMs) -> "lus le ${heure(lecture.recueLeMs)}"
        e.listes?.pointsControleDepart != null -> "copie hors ligne du ${heure(e.listes!!.recueLeMs)}"
        else -> null
    }
    LigneDernierControle(ControleDepart.dernierDuJour(lecture?.dernierDuJour, lecture?.recueLeMs, locaux, inst.maintenantMs))
    // Defauts ouverts du camion (D-232) : rappel en lecture seule avant de controler.
    CarteDefautsOuverts(gn.sigtb.terrain.coeur.Releve.defautsOuverts(lecture, e.listes, e.lectureReleve))
    if (ControleDepart.exige(lecture, e.listes)) {
        Text("Controle exige avant le depart au chargement.", fontSize = 17.sp, color = ORANGE, fontWeight = FontWeight.SemiBold)
    }
    if (!e.serviceOuvert) {
        Bandeau("Ouvrir d'abord le service du chauffeur : le controle est rattache au chauffeur en service.", ORANGE)
        BoutonSecondaire("Retour", retour)
        return
    }
    if (source == null) {
        Text("Points de controle pas encore recus du serveur : se connecter au reseau puis actualiser.", fontSize = 18.sp, color = ORANGE)
        BoutonSecondaire(if (occupe) "Lecture..." else "Actualiser les points") { vm.actualiserControleDepart() }
        BoutonSecondaire("Retour", retour)
        return
    }
    if (points.isEmpty()) {
        Text("Aucun point de controle parametre pour ce camion : rien a remplir. Le chef de parc definit la liste dans SIGTB " +
            "(RH et Securite > Controles avant depart).", fontSize = 18.sp, color = ORANGE)
        Text("Points $source.", fontSize = 15.sp, color = GRIS)
        BoutonSecondaire(if (occupe) "Lecture..." else "Actualiser les points") { vm.actualiserControleDepart() }
        BoutonSecondaire("Retour", retour)
        return
    }
    Text("${points.size} point(s) a verifier, $source. Camion ${e.immatriculation ?: e.listes?.immatriculation ?: "associe"}.",
        fontSize = 16.sp, color = GRIS)

    points.forEach { p ->
        val r = reponses[p.id]
        Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(
            containerColor = if (r == ResultatPoint.NON_CONFORME) Color(0xFFFDECEA) else MaterialTheme.colorScheme.surfaceVariant,
        )) {
            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(p.libelle + if (p.bloquant) " (bloquant)" else "", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
                p.categorie?.let { Text(it, fontSize = 15.sp, color = GRIS) }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ResultatPoint.entries.forEach { choix ->
                        val actif = r == choix
                        val couleur = when (choix) {
                            ResultatPoint.CONFORME -> VERT
                            ResultatPoint.NON_CONFORME -> ROUGE
                            ResultatPoint.SANS_OBJET -> GRIS
                        }
                        if (actif) {
                            Button(onClick = { reponses[p.id] = choix }, modifier = Modifier.weight(1f).height(72.dp),
                                colors = ButtonDefaults.buttonColors(containerColor = couleur)) {
                                Text(choix.libelle, fontSize = 17.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                            }
                        } else {
                            OutlinedButton(onClick = { reponses[p.id] = choix }, modifier = Modifier.weight(1f).height(72.dp)) {
                                Text(choix.libelle, fontSize = 17.sp, color = couleur, textAlign = TextAlign.Center)
                            }
                        }
                    }
                }
                if (r == ResultatPoint.NON_CONFORME) {
                    OutlinedTextField(
                        value = observations[p.id].orEmpty(),
                        onValueChange = { observations[p.id] = it.take(ControleDepart.OBSERVATION_MAX) },
                        label = { Text("Observation (obligatoire)") },
                        modifier = Modifier.fillMaxWidth(),
                        isError = observations[p.id].isNullOrBlank(),
                    )
                }
            }
        }
    }

    OutlinedTextField(
        value = compteur, onValueChange = { compteur = it.filter { c -> c.isDigit() || c == ',' || c == '.' }.take(12) },
        label = { Text("Compteur km (facultatif)") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
    )
    OutlinedTextField(
        value = note, onValueChange = { note = it.take(ControleDepart.NOTE_MAX) },
        label = { Text("Note (facultatif)") }, modifier = Modifier.fillMaxWidth().height(110.dp),
    )
    ZonePhotos(photos, actions, conseil = "facultatif")

    val reponsesPoints = points.mapNotNull { p -> reponses[p.id]?.let { r ->
        p.id to ReponsePoint(p.id, r, observations[p.id].takeIf { ControleDepart.observationObligatoire(r) })
    } }.toMap()
    val erreur = ControleDepart.valider(points, reponsesPoints, compteur, note)
    GrosBouton(if (occupe) "Enregistrement..." else "Enregistrer le controle", actif = erreur == null && !occupe, couleur = VERT) {
        vm.enregistrerControleDepart(points, reponsesPoints, compteur, note, photos.toList()) { ok ->
            if (ok) { reponses.clear(); observations.clear(); compteur = ""; note = ""; photos.clear(); retour() }
        }
    }
    erreur?.let { Text(it, fontSize = 16.sp, color = ORANGE) }
    BoutonSecondaire("Annuler") { photos.forEach { it.fichier.delete() }; photos.clear(); retour() }
}

// ---------------------------------------------------------------------------- espace agent (D-214)

/**
 * « Me connecter (espace agent) » : ouvre l'application web SIGTB du serveur configure dans le
 * navigateur du telephone (pas de WebView). L'agent s'y connecte avec son compte ; la PWA gere
 * ses droits et le hors ligne. Le mode camion de la tablette n'est pas touche.
 */
@Composable
fun CarteEspaceAgent(actions: ActionsSysteme) {
    val adresse = EspaceAgent.adresse(BuildConfig.SIGTB_URL)
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(onClick = { adresse?.let(actions.ouvrirLien) }, enabled = adresse != null,
                modifier = Modifier.fillMaxWidth().height(60.dp)) {
                Text(EspaceAgent.LIBELLE, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
            }
            Text(EspaceAgent.EXPLICATION, fontSize = 15.sp, color = GRIS)
            Text(adresse ?: "Adresse du serveur invalide dans cette version", fontSize = 14.sp, color = if (adresse == null) ROUGE else GRIS)
        }
    }
}
