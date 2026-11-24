package gn.sigtb.terrain.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import gn.sigtb.terrain.coeur.Arrets
import gn.sigtb.terrain.coeur.Choix
import gn.sigtb.terrain.coeur.DefautsLus
import gn.sigtb.terrain.coeur.Mission
import gn.sigtb.terrain.coeur.PneusPosition
import gn.sigtb.terrain.coeur.PositionPneu
import gn.sigtb.terrain.coeur.PositionsPneus
import gn.sigtb.terrain.coeur.Releve
import gn.sigtb.terrain.coeur.UniteReleve

// ---------------------------------------------------------------------------- arrets (D-231)

/** Bouton de l'accueil : arret en cours mis en avant avec sa duree, sinon « J'ai un arret ». */
@Composable
fun BoutonArretAccueil(vm: TerrainViewModel, ouvrir: () -> Unit) {
    val enCours by vm.arretEnCours.collectAsStateWithLifecycle()
    val inst by vm.instantane.collectAsStateWithLifecycle()
    val a = enCours
    if (a == null) {
        GrosBouton(Arrets.LIBELLE, onClick = ouvrir)
    } else {
        GrosBouton("Arret en cours (${Arrets.duree(a.debutLeMs, inst.maintenantMs) ?: "duree inconnue"}) : fin", couleur = ORANGE, onClick = ouvrir)
        Text("${a.libelle ?: a.code ?: "Motif non transmis"} depuis ${heure(a.debutLeMs)}", fontSize = 16.sp, color = ORANGE)
    }
}

/**
 * « J'ai un arret » : sans arret en cours, gros boutons des motifs du catalogue (lus du serveur,
 * copie datee hors ligne) puis une description facultative ; avec un arret en cours, son motif,
 * son heure de debut, sa duree et un seul gros bouton « Fin de l'arret ».
 */
@Composable
fun EcranArret(vm: TerrainViewModel, retour: () -> Unit) {
    val e by vm.etat.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val enCours by vm.arretEnCours.collectAsStateWithLifecycle()
    val inst by vm.instantane.collectAsStateWithLifecycle()
    var code by rememberSaveable { mutableStateOf<String?>(null) }
    var description by rememberSaveable { mutableStateOf("") }

    LaunchedEffect(Unit) { vm.actualiserArrets(silencieux = true) }

    Text(Arrets.LIBELLE, fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    if (!e.serviceOuvert) {
        Bandeau("Ouvrir d'abord le service du chauffeur : l'arret est rattache au chauffeur en service.", ORANGE)
        BoutonSecondaire("Retour", retour)
        return
    }
    val lecture = e.codesArret
    val a = enCours
    if (a != null) {
        Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFFFF4E5))) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Arret en cours", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = ORANGE)
                Text(a.libelle ?: a.code ?: "Motif non transmis", fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
                Text("Depuis ${heure(a.debutLeMs)} : ${Arrets.duree(a.debutLeMs, inst.maintenantMs) ?: "duree inconnue"}", fontSize = 19.sp)
                if (a.enAttente) Text("Declare sur la tablette, pas encore confirme par le serveur.", fontSize = 16.sp, color = GRIS)
            }
        }
        OutlinedTextField(
            value = description, onValueChange = { description = it.take(Arrets.DESCRIPTION_MAX) },
            label = { Text("Remarque a la reprise (facultatif)") }, modifier = Modifier.fillMaxWidth().height(110.dp),
        )
        GrosBouton(if (occupe) "Enregistrement..." else "Fin de l'arret", actif = !occupe, couleur = VERT) {
            vm.finirArret(description) { ok -> if (ok) { description = ""; retour() } }
        }
        BoutonSecondaire("Retour", retour)
        return
    }
    if (lecture == null) {
        Text("Liste des arrets pas encore recue du serveur : se connecter au reseau puis actualiser.", fontSize = 18.sp, color = ORANGE)
        BoutonSecondaire(if (occupe) "Lecture..." else "Actualiser la liste") { vm.actualiserArrets() }
        BoutonSecondaire("Retour", retour)
        return
    }
    Text("Liste du ${heure(lecture.recueLeMs)}" + (e.codesArretErreur?.let { " (derniere lecture echouee : $it)" } ?: ""),
        fontSize = 15.sp, color = GRIS)
    if (lecture.codes.isEmpty()) {
        Text("Aucun motif d'arret parametre pour le chauffeur. Le bureau definit la liste dans SIGTB.", fontSize = 18.sp, color = ORANGE)
        BoutonSecondaire(if (occupe) "Lecture..." else "Actualiser la liste") { vm.actualiserArrets() }
        BoutonSecondaire("Retour", retour)
        return
    }
    val choisi = lecture.codes.firstOrNull { it.code == code }
    if (choisi == null) {
        Text("Pourquoi etes-vous arrete ?", fontSize = 20.sp)
        lecture.codes.chunked(2).forEach { paire ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                paire.forEach { c ->
                    Button(onClick = { code = c.code }, modifier = Modifier.weight(1f).heightIn(min = 88.dp)) {
                        Text(c.libelle, fontSize = 19.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
                    }
                }
                if (paire.size == 1) Spacer(Modifier.weight(1f))
            }
        }
        BoutonSecondaire(if (occupe) "Lecture..." else "Actualiser la liste") { vm.actualiserArrets() }
        BoutonSecondaire("Retour", retour)
        return
    }
    Text(choisi.libelle, fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
    Text("L'heure et la position de la tablette sont ajoutees automatiquement.", fontSize = 16.sp, color = GRIS)
    OutlinedTextField(
        value = description, onValueChange = { description = it.take(Arrets.DESCRIPTION_MAX) },
        label = { Text("Precision (facultatif)") }, modifier = Modifier.fillMaxWidth().height(110.dp),
    )
    GrosBouton(if (occupe) "Enregistrement..." else "Debut de l'arret", actif = !occupe, couleur = ORANGE) {
        vm.debuterArret(choisi.code, description) { ok -> if (ok) { code = null; description = "" } }
    }
    BoutonSecondaire("Changer de motif") { code = null }
}

// ---------------------------------------------------------------------------- defauts et releve (D-232)

/** Defauts ouverts du camion, liste courte en lecture seule ; rien si aucune source ne les a fournis. */
@Composable
fun CarteDefautsOuverts(lus: DefautsLus?, max: Int = 5) {
    if (lus == null) return
    if (lus.defauts.isEmpty()) {
        Text("Aucun defaut ouvert sur ce camion (lu le ${heure(lus.recueLeMs)}).", fontSize = 16.sp, color = GRIS)
        return
    }
    Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color(0xFFFDECEA))) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Defauts ouverts du camion (${lus.defauts.size})", fontSize = 19.sp, fontWeight = FontWeight.Bold, color = ROUGE)
            lus.defauts.take(max).forEach { d ->
                val obs = d.derniereObservation ?: d.observation
                Text("- ${d.libelle}" + (if (d.bloquant) " (bloquant)" else "") + (obs?.let { " : $it" } ?: ""), fontSize = 17.sp)
            }
            if (lus.defauts.size > max) Text("et ${lus.defauts.size - max} autre(s)", fontSize = 16.sp, color = GRIS)
            Text("Lus le ${heure(lus.recueLeMs)}. Levee au bureau seulement.", fontSize = 15.sp, color = GRIS)
        }
    }
}

/** Derniere releve du camion (chauffeur precedent), valeurs declaratives telles que recues. */
@Composable
fun CarteDerniereReleve(vm: TerrainViewModel) {
    val e by vm.etat.collectAsStateWithLifecycle()
    LaunchedEffect(Unit) { vm.actualiserReleve(silencieux = true) }
    val (r, recue) = Releve.derniere(e.lectureReleve, e.listes) ?: run {
        Text("Derniere releve du camion : pas encore lue du serveur.", fontSize = 16.sp, color = GRIS)
        return
    }
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("Derniere releve du camion", fontSize = 19.sp, fontWeight = FontWeight.Bold)
            if (r == null) {
                Text("Aucune releve enregistree pour ce camion.", fontSize = 17.sp, color = GRIS)
            } else {
                Ligne("Le", heure(r.captureLeMs))
                Ligne("Par", Mission.texte(r.chauffeurNom))
                Ligne("Compteur", Releve.libelleCompteur(r.compteur, r.uniteCompteur))
                Ligne("Carburant", Releve.libelleNiveau(r.niveauCarburant))
                if (r.defautsConstates.isNotEmpty()) Ligne("Defauts constates", "${r.defautsConstates.size}")
                r.remarque?.let { Ligne("Remarque", it) }
                Text("Declare par le chauffeur precedent, non verifie.", fontSize = 15.sp, color = GRIS)
            }
            Text("Lue le ${heure(recue)}" + (e.lectureReleveErreur?.let { " (derniere lecture echouee : $it)" } ?: ""), fontSize = 15.sp, color = GRIS)
        }
    }
}

/**
 * Releve de fin de service : compteur et unite (obligatoires), niveau de carburant estime, defauts
 * ouverts constates (cases), remarque. Declarative : ni facturation ni carburant.
 */
@Composable
fun EcranReleve(vm: TerrainViewModel, retour: () -> Unit) {
    val e by vm.etat.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    val precedente = Releve.derniere(e.lectureReleve, e.listes)?.first
    var compteur by rememberSaveable { mutableStateOf("") }
    // Unite pre-choisie seulement d'apres la releve precedente du meme camion (donnee reelle).
    var unite by rememberSaveable { mutableStateOf(UniteReleve.depuisCode(precedente?.uniteCompteur)?.code) }
    var niveau by rememberSaveable { mutableStateOf<String?>(null) }
    var remarque by rememberSaveable { mutableStateOf("") }
    val defauts = remember { mutableStateListOf<String>() }

    LaunchedEffect(Unit) { vm.actualiserReleve(silencieux = true) }

    Text(Releve.LIBELLE, fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    if (!e.serviceOuvert) {
        Bandeau("Ouvrir d'abord le service du chauffeur : la releve est faite par le chauffeur en service.", ORANGE)
        BoutonSecondaire("Retour", retour)
        return
    }
    Text("Pour le chauffeur suivant. Valeurs declarees, sans effet sur la facturation ni le carburant.", fontSize = 16.sp, color = GRIS)
    Text("Compteur", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    ChoixBoutons(UniteReleve.entries.map { Choix(it.code, it.libelle) }, unite) { unite = it }
    OutlinedTextField(
        value = compteur, onValueChange = { compteur = it.filter { c -> c.isDigit() || c == ',' || c == '.' }.take(12) },
        label = { Text("Compteur (obligatoire)") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
    )
    precedente?.compteur?.let { Text("Releve precedente : ${Releve.libelleCompteur(it, precedente.uniteCompteur)}", fontSize = 15.sp, color = GRIS) }
    Text("Niveau de carburant (estimation, facultatif)", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    ChoixBoutons(Releve.niveaux(e.listes), niveau) { niveau = if (niveau == it) null else it }

    val lus = Releve.defautsOuverts(e.controlePoints, e.listes, e.lectureReleve)
    if (lus != null && lus.defauts.isNotEmpty()) {
        Text("Defauts ouverts constates (facultatif)", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
        lus.defauts.forEach { d ->
            val coche = d.id in defauts
            Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).semantics { selected = coche }, verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked = coche, onCheckedChange = { v -> if (v) defauts.add(d.id) else defauts.remove(d.id) })
                Text(d.libelle + if (d.bloquant) " (bloquant)" else "", fontSize = 18.sp)
            }
        }
    }
    OutlinedTextField(
        value = remarque, onValueChange = { remarque = it.take(Releve.REMARQUE_MAX) },
        label = { Text("Remarque (facultatif)") }, modifier = Modifier.fillMaxWidth().height(110.dp),
    )
    val erreur = Releve.valider(compteur, unite, niveau, defauts, remarque)
    GrosBouton(if (occupe) "Enregistrement..." else "Enregistrer la releve", actif = erreur == null && !occupe, couleur = VERT) {
        vm.enregistrerReleve(compteur, unite, niveau, defauts.toList(), remarque) { ok ->
            if (ok) { compteur = ""; niveau = null; remarque = ""; defauts.clear(); retour() }
        }
    }
    erreur?.let { Text(it, fontSize = 16.sp, color = ORANGE) }
    BoutonSecondaire("Annuler", retour)
}

// ---------------------------------------------------------------------------- messages courts (D-234)

/** Grille des messages du catalogue : un appui = un message mis en file pour le bureau. */
@Composable
fun EcranMessages(vm: TerrainViewModel, retour: () -> Unit) {
    val e by vm.etat.collectAsStateWithLifecycle()
    val occupe by vm.occupe.collectAsStateWithLifecycle()
    Text("Message au bureau", fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
    val messages = e.listes?.messagesCourts
    if (messages == null) {
        Text("Messages pas encore recus du serveur : se connecter au reseau puis actualiser.", fontSize = 18.sp, color = ORANGE)
        BoutonSecondaire(if (occupe) "Lecture..." else "Actualiser les listes") { vm.actualiserListes() }
        BoutonSecondaire("Retour", retour)
        return
    }
    if (messages.isEmpty()) {
        Text("Aucun message parametre par le bureau.", fontSize = 18.sp, color = ORANGE)
        BoutonSecondaire("Retour", retour)
        return
    }
    Text("Un appui envoie le message (heure ajoutee). Liste du ${heure(e.listes?.recueLeMs)}.", fontSize = 16.sp, color = GRIS)
    if (!e.serviceOuvert) Bandeau("Aucun service ouvert : le message partira sans nom de chauffeur.", ORANGE)
    messages.chunked(2).forEach { paire ->
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            paire.forEach { m ->
                Button(onClick = { vm.envoyerMessageCourt(m) }, enabled = !occupe, modifier = Modifier.weight(1f).heightIn(min = 96.dp)) {
                    Text(m.libelle, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
                }
            }
            if (paire.size == 1) Spacer(Modifier.weight(1f))
        }
    }
    BoutonSecondaire("Retour", retour)
}

// ---------------------------------------------------------------------------- position du pneu (D-234)

@Composable
private fun BoutonPosition(p: PositionPneu, valeur: String?, modifier: Modifier, choisir: (String?) -> Unit) {
    val choisi = PneusPosition.normaliser(p.code) == PneusPosition.normaliser(valeur)
    Button(
        onClick = { choisir(if (choisi) null else p.code) },
        modifier = modifier.heightIn(min = 64.dp).semantics { selected = choisi },
        colors = if (choisi) ButtonDefaults.buttonColors(containerColor = VERT)
        else ButtonDefaults.buttonColors(containerColor = Color(0xFFE3E8EF), contentColor = Color(0xFF1B1B1F)),
    ) { Text((if (choisi) "[x] " else "") + p.code, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center) }
}

/**
 * Choix de la position du pneu : schema par essieu (gauche, droite) si le plan du camion le
 * permet, sinon liste ; camion sans plan : saisie libre, non verifiee ; tout est facultatif.
 */
@Composable
fun ChoixPositionPneu(plan: PositionsPneus?, valeur: String?, choisir: (String?) -> Unit) {
    Text("Position du pneu (facultatif)", fontSize = 19.sp, fontWeight = FontWeight.SemiBold)
    if (plan == null) {
        Text("Plan d'essieux pas encore recu du serveur : position libre, non verifiee.", fontSize = 15.sp, color = GRIS)
    }
    if (plan == null || plan.positions.isEmpty()) {
        plan?.note?.let { Text(it, fontSize = 15.sp, color = GRIS) }
        OutlinedTextField(
            value = valeur.orEmpty(), onValueChange = { v -> choisir(v.take(PneusPosition.POSITION_MAX).ifBlank { null }) },
            label = { Text("Position (ex. avant gauche)") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
        )
        return
    }
    val schema = PneusPosition.schema(plan)
    if (schema != null) {
        Text("Avant du camion en haut ; gauche et droite vues du siege du chauffeur.", fontSize = 15.sp, color = GRIS)
        schema.forEach { ess ->
            Text("Essieu ${ess.numero ?: "?"}", fontSize = 16.sp, color = GRIS)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                ess.gauche.forEach { p -> BoutonPosition(p, valeur, Modifier.weight(1f), choisir) }
                if (ess.gauche.isEmpty()) Spacer(Modifier.weight(1f))
                ess.autres.forEach { p -> BoutonPosition(p, valeur, Modifier.weight(1f), choisir) }
                Spacer(Modifier.weight(0.4f))
                if (ess.droite.isEmpty()) Spacer(Modifier.weight(1f))
                ess.droite.forEach { p -> BoutonPosition(p, valeur, Modifier.weight(1f), choisir) }
            }
        }
    } else {
        plan.positions.filter { !it.secours }.chunked(2).forEach { paire ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                paire.forEach { p -> BoutonPosition(p, valeur, Modifier.weight(1f), choisir) }
                if (paire.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
    PneusPosition.secours(plan).forEach { p -> BoutonPosition(p, valeur, Modifier.fillMaxWidth(), choisir) }
    val choisie = plan.positions.firstOrNull { PneusPosition.normaliser(it.code) == PneusPosition.normaliser(valeur) }
    Text(choisie?.let { "Choisi : ${it.libelle}" } ?: "Aucune position choisie", fontSize = 16.sp, color = if (choisie != null) VERT else GRIS)
}
